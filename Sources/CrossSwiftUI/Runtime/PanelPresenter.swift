// Floating panels: a sheet hosted in a `NativeAPI.NativeOverlay` anchored to a
// view, kept outside clipping containers and following its parent window.
//
// The presenter owns the overlay window, the anchored placement, light-dismiss,
// parent-window tracking (moved/resized/scale/closed), an optional modal shield
// that blocks typing, and the reveal once SwiftUI has measured the content.
// It draws nothing: the caller supplies the panel's appearance.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// How a floating panel treats the pointer and where it may be placed.
  public enum PanelPresentation: Equatable, Sendable {
    /// An interactive sheet: receives pointer events, light-dismisses when the
    /// user clicks elsewhere and is clamped to the monitor work area.
    case panel
    /// A passive label such as a tooltip: click-through, never light-dismisses
    /// and stays inside its parent window's bounds.
    case tooltip
  }

  extension CrossSwiftUIRuntime.View {
    /// Hosts `panel` above this view in a floating overlay anchored to it.
    ///
    /// NativeAPI owns the overlay window, its ownership and light-dismiss. The
    /// panel follows the parent window and closes with it. When `modal` is
    /// true a transparent shield over the parent intercepts presses and
    /// scrolling and blocks typing until the panel closes. `inset` is transparent
    /// margin kept around the panel for a drawn shadow; it is excluded from
    /// placement. When the host cannot present overlays the panel falls back to
    /// a popover anchored to the same view.
    public func floatingPanel<Panel: CrossSwiftUIRuntime.View>(
      isPresented: CrossSwiftUIRuntime.Binding<Bool>,
      side: Edge = .bottom,
      align: AnchorAlignment = .start,
      gap: Double = 4,
      inset: Double = 0,
      modal: Bool = false,
      presentation: PanelPresentation = .panel,
      @CrossSwiftUIRuntime.ViewBuilder panel: @escaping (_ anchorSize: CGSize) -> Panel
    ) -> some CrossSwiftUIRuntime.View {
      modifier(
        FloatingPanelModifier(
          isPresented: isPresented, side: side, align: align, gap: gap, inset: inset,
          modal: modal, presentation: presentation, panel: panel))
    }

    /// A floating panel whose content does not depend on the anchor's size.
    public func floatingPanel<Panel: CrossSwiftUIRuntime.View>(
      isPresented: CrossSwiftUIRuntime.Binding<Bool>,
      side: Edge = .bottom,
      align: AnchorAlignment = .start,
      gap: Double = 4,
      inset: Double = 0,
      modal: Bool = false,
      presentation: PanelPresentation = .panel,
      @CrossSwiftUIRuntime.ViewBuilder panel: @escaping () -> Panel
    ) -> some CrossSwiftUIRuntime.View {
      floatingPanel(
        isPresented: isPresented, side: side, align: align, gap: gap, inset: inset,
        modal: modal, presentation: presentation, panel: { _ in panel() })
    }
  }

  struct FloatingPanelModifier<Panel: CrossSwiftUIRuntime.View>: CrossSwiftUIRuntime.ViewModifier {
    @CrossSwiftUIRuntime.Binding var isPresented: Bool
    let side: Edge
    let align: AnchorAlignment
    let gap: Double
    let inset: Double
    let modal: Bool
    let presentation: PanelPresentation
    let panel: (CGSize) -> Panel

    @CrossSwiftUIRuntime.State private var useFallback = false
    @CrossSwiftUIRuntime.State private var anchorSize: CGSize = .zero

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content
        .background {
          if isPresented {
            CrossSwiftUIRuntime.GeometryReader { proxy in
              let frame = proxy.frame(in: .global)
              FloatingPanelPortal(
                frame: frame, side: side, align: align, gap: gap, inset: inset, modal: modal,
                presentation: presentation,
                dismiss: { isPresented = false },
                fallback: { anchorSize = frame.size; useFallback = true },
                mounted: { if useFallback { useFallback = false } },
                panel: CrossSwiftUIRuntime.AnyView(panel(proxy.size)))
            }
          }
        }
        .popover(
          isPresented: CrossSwiftUIRuntime.Binding(
            get: { useFallback && isPresented && presentation == .panel },
            set: { if !$0 && useFallback { isPresented = false } }),
          attachmentAnchor: .point(align == .center ? .center : align == .end ? .bottomTrailing : .topLeading),
          arrowEdge: side == .top ? .bottom : side == .leading ? .trailing : side == .trailing ? .leading : .top
        ) {
          panel(anchorSize).fixedSize()
        }
        .onChange(of: isPresented) { if !$0 { useFallback = false } }
    }
  }

  /// Each new panel value carries a fresh view builder, even when its anchor
  /// geometry did not change, so the overlay content is refreshed.
  private final class PanelRevision: Equatable {
    static func == (lhs: PanelRevision, rhs: PanelRevision) -> Bool { lhs === rhs }
  }

  private struct FloatingPanelPortal: CrossSwiftUIRuntime.View {
    let frame: CGRect
    let side: Edge
    let align: AnchorAlignment
    let gap: Double
    let inset: Double
    let modal: Bool
    let presentation: PanelPresentation
    let dismiss: () -> Void
    let fallback: () -> Void
    let mounted: () -> Void
    let panel: CrossSwiftUIRuntime.AnyView

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.State private var presenter = PanelPresenter()
    private let revision = PanelRevision()

    var body: some CrossSwiftUIRuntime.View {
      let parent = anchor.window ?? window
      CrossSwiftUIRuntime.Color.clear
        .nativeWindowAnchor(anchor)
        .task(id: revision) {
          guard !Task.isCancelled else { return }
          update(parent)
        }
        .onChange(of: parent?.id) { _ in update(parent) }
        .onDisappear { presenter.close() }
    }

    private func update(_ window: NativeAPI.Window?) {
      guard let parent = window ?? anchor.window else {
        presenter.close()
        fallback()
        return
      }
      let rect = anchor.clientRect() ?? NativeAPI.Rectangle(
        x: Double(frame.minX), y: Double(frame.minY), width: Double(frame.width), height: Double(frame.height))
      if presenter.update(
        parent: parent, anchor: rect,
        placement: AnchorPlacement.placement(side: side, align: align),
        gap: gap, inset: inset, presentation: presentation, modal: modal,
        dismiss: dismiss, content: panel)
      {
        mounted()
      } else {
        fallback()
      }
    }
  }

  /// Presents one floating panel in a `NativeOverlay` and keeps it attached to
  /// its parent window. Design systems drive it through `.floatingPanel`; apps
  /// with their own hosting may call `update(parent:...)` directly.
  @MainActor
  public final class PanelPresenter {
    private var overlay: NativeOverlay?
    private var shield: NativeOverlay?
    private let modalKeys = WindowShortcutRecorder()
    private var parent: NativeAPI.Window?
    private var listener: ListenerId?
    private var size: CGSize = .zero
    private var inset: Double = 0
    private var presentation: PanelPresentation = .panel
    private var content: CrossSwiftUIRuntime.AnyView?
    private var layout: ((CGSize) -> NativeAPI.Rectangle)?
    private var dismiss: (() -> Void)?

    public init() {}

    /// Whether the panel's overlay window is currently open.
    public var isPresented: Bool { overlay?.isPresented == true }

    /// Shows the panel, or updates the one already shown when the parent is
    /// unchanged. `anchor` is in `parent`'s client coordinates.
    ///
    /// Returns `false` when the host cannot present overlays; the caller then
    /// falls back to an in-window presentation.
    @discardableResult
    public func update(
      parent: NativeAPI.Window,
      anchor: NativeAPI.Rectangle,
      placement: NativeAPI.Placement,
      gap: Double,
      inset: Double,
      presentation: PanelPresentation,
      modal: Bool,
      dismiss: @escaping () -> Void,
      content: CrossSwiftUIRuntime.AnyView
    ) -> Bool {
      if self.parent?.id != parent.id || modal != (shield != nil) { close() }
      self.dismiss = dismiss
      self.parent = parent
      self.inset = inset
      self.presentation = presentation
      self.content = content
      let tooltip = presentation == .tooltip
      layout = { size in
        let rect = parent.clientToScreen(anchor)
        let area =
          tooltip
          ? parent.contentBounds
          : AnchorPlacement.workArea(containing: rect, fallback: parent.contentBounds)
        return AnchorPlacement.panelFrame(
          anchor: rect, size: size, placement: placement, gap: gap, inset: inset, workArea: area)
      }
      if let overlay {
        overlay.updateContent { [weak self] in self?.measuredContent() ?? AnyView(Color.clear) }
        place()
        return true
      }

      // A modal panel intercepts presses and scrolling over the parent window.
      if modal {
        guard
          let shield = NativeOverlay.present(
            parent: parent,
            configuration: NativeOverlayConfiguration(frame: parent.contentBounds, hasShadow: false),
            content: {
              CrossSwiftUIRuntime.Color.clear
                .contentShape(CrossSwiftUIRuntime.Rectangle())
                .onTapGesture(perform: dismiss)
            })
        else {
          close()
          return false
        }
        self.shield = shield
        // The non-activating shield leaves the editor focused. Block typing
        // there while letting system shortcuts and NativeAPI's Escape handling through.
        modalKeys.start(in: parent, stopOnBlur: false) { action in
          if NativeMenuSession.isTracking { return .passThrough }
          switch action {
          case .cancel, .other(_, false, _, _): return .passThrough
          case .recorded(let key) where key.modifiers.contains(.meta): return .passThrough
          default: return .consume
          }
        }
      }
      let origin = parent.clientToScreen(NativeAPI.Point(x: anchor.x, y: anchor.y))
      let configuration = NativeOverlayConfiguration(
        frame: NativeAPI.Rectangle(x: origin.x, y: origin.y, width: 1, height: 1),
        ignoresMouseEvents: tooltip,
        isFocusable: !tooltip && !modal,
        hasShadow: false,
        enablesInactiveHover: !tooltip,
        lightDismiss: !tooltip)
      guard
        let overlay = NativeOverlay.present(
          parent: shield?.window ?? parent, configuration: configuration,
          onClose: { [weak self] in self?.didClose() },
          content: { [weak self] in self?.measuredContent() ?? AnyView(Color.clear) })
      else {
        close()
        return false
      }
      self.overlay = overlay
      // Keep the provisional frame invisible until SwiftUI has measured the content.
      overlay.window?.setOpacity(0)
      listener = parent.addListener { [weak self] event in
        switch event {
        case .moved, .resized, .scaleFactorChanged: self?.place()
        case .closed: self?.didClose()
        default: break
        }
      }
      place()
      return true
    }

    /// Records the panel's measured size and re-places it when it changed.
    public func measure(_ measured: CGSize) {
      let next = CGSize(width: measured.width.rounded(.up), height: measured.height.rounded(.up))
      guard size != next else { return }
      size = next
      Task { @MainActor [weak self] in self?.place() }
    }

    /// Closes the panel and its shield without notifying the dismiss callback.
    public func close() {
      dismiss = nil
      modalKeys.stop()
      if let listener { _ = parent?.removeListener(listener) }
      listener = nil
      parent = nil
      layout = nil
      size = .zero
      content = nil
      let panel = overlay
      overlay = nil
      panel?.close()
      shield?.close()
      shield = nil
    }

    private func measuredContent() -> CrossSwiftUIRuntime.AnyView? {
      guard let content else { return nil }
      return AnyView(
        content
          .fixedSize()
          .background {
            CrossSwiftUIRuntime.GeometryReader { proxy in
              CrossSwiftUIRuntime.Color.clear
                .onAppear { measure(proxy.size) }
                .onChange(of: proxy.size) { measure($0) }
            }
          }
          .padding(inset))
    }

    private func place() {
      guard let overlay, let layout, size.width > 0, size.height > 0 else { return }
      if let shield, let parent {
        var configuration = shield.configuration
        configuration.frame = parent.contentBounds
        if configuration != shield.configuration { shield.update(configuration: configuration) }
      }
      var configuration = overlay.configuration
      configuration.frame = layout(size)
      if configuration != overlay.configuration { overlay.update(configuration: configuration) }
      // Fade the panel in only once its final frame is known.
      if overlay.window?.opacity == 0 { overlay.window?.setOpacity(1) }
    }

    private func didClose() {
      let notify = dismiss
      close()
      notify?()
    }
  }
#endif
