// Window-scoped floating overlays: one non-activating `NativeAPI.NativeOverlay`
// per window that hangs from the window's top or bottom edge, follows the
// window when it moves or resizes, closes with it, and lets Escape dismiss the
// newest item unless an input method is composing.
//
// The registry hosts content; it draws nothing. A design system supplies the
// toast or banner views and their styling.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Which edge of a window a floating overlay hangs from.
  public enum WindowOverlayPlacement: Equatable, Hashable, Sendable {
    case top
    case bottom
  }

  /// Placement and dismissal policy of a window overlay.
  public struct WindowOverlayConfiguration: Equatable, Sendable {
    public var placement: WindowOverlayPlacement
    /// Distance in points between the overlay's content and the window edge.
    public var edgeInset: Double
    /// Transparent margin kept around the content so a drawn shadow is not
    /// clipped by the overlay window. The content is laid out inside it.
    public var shadowInset: Double
    /// Whether Escape dismisses the newest item through `onEscape`.
    public var dismissOnEscape: Bool

    public init(
      placement: WindowOverlayPlacement = .bottom,
      edgeInset: Double = 16,
      shadowInset: Double = 48,
      dismissOnEscape: Bool = true
    ) {
      self.placement = placement
      self.edgeInset = edgeInset
      self.shadowInset = shadowInset
      self.dismissOnEscape = dismissOnEscape
    }
  }

  /// Owns at most one floating overlay per window, keyed by `WindowId`.
  ///
  /// Overlays never take keyboard focus from the window or its text editor,
  /// stay at the window's level, reposition when the window moves or changes
  /// display scale, re-render when it resizes and are torn down when it closes.
  @MainActor
  public final class WindowOverlayRegistry {
    /// The process-wide registry used by `.windowOverlay`.
    public static let shared = WindowOverlayRegistry()

    private var entries: [NativeAPI.WindowId: _WindowOverlayEntry] = [:]

    public init() {}

    /// Identifiers of the windows that currently present an overlay.
    public var presentedWindowIDs: [NativeAPI.WindowId] {
      entries.keys.sorted()
    }

    /// Whether `window` currently presents an overlay.
    public func isPresented(in window: NativeAPI.Window) -> Bool {
      entries[window.id] != nil
    }

    /// Presents (or updates) the floating overlay of `window`.
    ///
    /// `render` produces the overlay's content including any transparent
    /// margin; its size is measured after each render and the overlay is placed
    /// accordingly. `onEscape` runs when Escape is pressed and no input method
    /// is composing in the window. Returns `false` when the host cannot present
    /// overlays.
    @discardableResult
    public func show(
      in window: NativeAPI.Window,
      configuration: WindowOverlayConfiguration,
      onEscape: (() -> Void)? = nil,
      render: @escaping () -> CrossSwiftUIRuntime.AnyView
    ) -> Bool {
      if let entry = entries[window.id] {
        return entry.sync(parent: window, configuration: configuration, onEscape: onEscape, render: render)
      }
      let entry = _WindowOverlayEntry()
      entry.onClosed = { [weak self, weak entry] in
        guard let self, let entry, self.entries[window.id] === entry else { return }
        self.entries.removeValue(forKey: window.id)
      }
      entries[window.id] = entry
      guard entry.sync(parent: window, configuration: configuration, onEscape: onEscape, render: render)
      else {
        entries.removeValue(forKey: window.id)
        return false
      }
      return true
    }

    /// Re-renders the overlay of `window` from `render` and re-places it.
    public func update(in window: NativeAPI.Window, render: @escaping () -> CrossSwiftUIRuntime.AnyView) {
      entries[window.id]?.update(render: render)
    }

    /// Closes the overlay of `window`.
    public func hide(in window: NativeAPI.Window) {
      entries.removeValue(forKey: window.id)?.teardown()
    }

    /// Closes the overlay of the window with identifier `windowID`.
    public func hide(windowID: NativeAPI.WindowId) {
      guard let entry = entries.removeValue(forKey: windowID) else { return }
      entry.teardown()
    }

    /// Closes every overlay in every window.
    public func hideAll() {
      let all = entries.values
      entries.removeAll()
      for entry in all { entry.teardown() }
    }

    /// The overlay frame for content of `size` hanging from `placement` of
    /// `parentBounds`, centred horizontally and `edgeInset` points from the
    /// edge, with `shadowInset` of margin outside the content.
    public static func overlayFrame(
      parentBounds: NativeAPI.Rectangle,
      contentSize: CGSize,
      placement: WindowOverlayPlacement,
      edgeInset: Double,
      shadowInset: Double
    ) -> NativeAPI.Rectangle {
      let inset = max(0, edgeInset)
      let shadow = max(0, shadowInset)
      let width = max(1, contentSize.width.rounded(.up))
      let height = max(1, contentSize.height.rounded(.up))
      let x = (parentBounds.x + (parentBounds.width - Double(width)) / 2).rounded()
      let y: Double
      switch placement {
      case .bottom:
        y = (parentBounds.y + parentBounds.height - inset + shadow - Double(height)).rounded()
      case .top:
        y = (parentBounds.y + inset - shadow).rounded()
      }
      return NativeAPI.Rectangle(x: x, y: y, width: Double(width), height: Double(height))
    }

    /// The width available to overlay content: `defaultMaxWidth`, narrowed to
    /// the window minus `edgeInset` on both sides, never below 200 points.
    public static func availableContentWidth(
      parentWidth: Double, edgeInset: Double, defaultMaxWidth: Double
    ) -> Double {
      guard parentWidth.isFinite, parentWidth > 0 else { return defaultMaxWidth }
      let usable = max(200, parentWidth - max(0, edgeInset) * 2)
      return min(defaultMaxWidth, usable)
    }

    /// The content rectangle of `window`, or its full bounds before layout.
    public static func effectiveBounds(of window: NativeAPI.Window) -> NativeAPI.Rectangle {
      let content = window.contentBounds
      if content.width > 0 && content.height > 0 { return content }
      return window.bounds
    }
  }

  /// One window's overlay: the `NativeOverlay`, its parent listener, the
  /// Escape recorder and the last measured content size.
  @MainActor
  final class _WindowOverlayEntry {
    private var overlay: NativeOverlay?
    private weak var parent: NativeAPI.Window?
    private var parentListenerID: ListenerId?
    private let escapeRecorder = WindowShortcutRecorder()
    private var onEscape: (() -> Void)?
    private var configuration: WindowOverlayConfiguration?
    private var render: (() -> CrossSwiftUIRuntime.AnyView)?
    private var contentSize: CGSize = .zero
    private var placing = false
    var onClosed: (() -> Void)?

    /// Mounts or updates the overlay. Returns `false` when the host cannot
    /// present overlays.
    @discardableResult
    func sync(
      parent: NativeAPI.Window,
      configuration: WindowOverlayConfiguration,
      onEscape: (() -> Void)?,
      render: @escaping () -> CrossSwiftUIRuntime.AnyView
    ) -> Bool {
      if self.parent?.id != parent.id { teardown() }
      self.parent = parent
      self.configuration = configuration
      self.onEscape = onEscape
      self.render = render

      if let overlay, overlay.isPresented {
        overlay.updateContent { [weak self] in self?.renderedContent() }
        syncEscapeRecorder(in: parent)
        return true
      }

      let bounds = WindowOverlayRegistry.effectiveBounds(of: parent)
      let provisional = NativeOverlayConfiguration(
        frame: NativeAPI.Rectangle(x: bounds.x, y: bounds.y, width: 1, height: 1),
        level: parent.level,
        ignoresMouseEvents: false,
        forwardsMouseMoveWhenIgnoring: false,
        isFocusable: false,
        hasShadow: false,
        enablesInactiveHover: true,
        lightDismiss: false,
        backgroundColor: NativeAPI.Color.fromRgba(0, green: 0, blue: 0, alpha: 0))
      guard
        let created = NativeOverlay.present(
          parent: parent,
          configuration: provisional,
          onClose: { [weak self] in self?.handleOverlayClosed() },
          content: { [weak self] in self?.renderedContent() })
      else {
        teardown()
        return false
      }
      overlay = created
      created.window?.setOpacity(0)
      installParentListener(on: parent)
      syncEscapeRecorder(in: parent)
      return true
    }

    /// Re-renders the content and re-places the overlay.
    func update(render: @escaping () -> CrossSwiftUIRuntime.AnyView) {
      self.render = render
      guard let overlay, overlay.isPresented else { return }
      overlay.updateContent { [weak self] in self?.renderedContent() }
    }

    func teardown() {
      escapeRecorder.stop()
      if let id = parentListenerID { _ = parent?.removeListener(id) }
      parentListenerID = nil
      parent = nil
      onEscape = nil
      configuration = nil
      render = nil
      contentSize = .zero
      let existing = overlay
      overlay = nil
      existing?.close()
    }

    /// The content with its transparent margin and a size probe behind it.
    private func renderedContent() -> CrossSwiftUIRuntime.AnyView {
      let inset = configuration?.shadowInset ?? 0
      return CrossSwiftUIRuntime.AnyView(
        (render?() ?? CrossSwiftUIRuntime.AnyView(CrossSwiftUIRuntime.Color.clear))
          .padding(inset)
          .fixedSize()
          .background(
            GeometryReader { proxy in
              CrossSwiftUIRuntime.Color.clear
                .onAppear { [weak self] in self?.measure(proxy.size) }
                .onChange(of: proxy.size) { [weak self] size in self?.measure(size) }
            })
      )
    }

    private func measure(_ measured: CGSize) {
      let next = CGSize(width: measured.width.rounded(.up), height: measured.height.rounded(.up))
      guard next.width > 0, next.height > 0, contentSize != next else { return }
      contentSize = next
      place()
    }

    private func place() {
      guard !placing, let overlay, overlay.isPresented, let parent, let configuration,
        contentSize.width > 0, contentSize.height > 0
      else { return }
      placing = true
      defer { placing = false }
      var next = overlay.configuration
      next.frame = WindowOverlayRegistry.overlayFrame(
        parentBounds: WindowOverlayRegistry.effectiveBounds(of: parent),
        contentSize: contentSize,
        placement: configuration.placement,
        edgeInset: configuration.edgeInset,
        shadowInset: configuration.shadowInset)
      next.level = parent.level
      if next != overlay.configuration { overlay.update(configuration: next) }
      if overlay.window?.opacity == 0 { overlay.window?.setOpacity(1) }
    }

    private func installParentListener(on parent: NativeAPI.Window) {
      if let id = parentListenerID { _ = self.parent?.removeListener(id) }
      parentListenerID = parent.addListener { [weak self] event in
        guard let self else { return }
        switch event {
        case .moved, .scaleFactorChanged:
          self.place()
        case .resized:
          if let overlay = self.overlay, overlay.isPresented {
            overlay.updateContent { [weak self] in self?.renderedContent() }
          }
          self.place()
        case .closed:
          self.teardown()
        default:
          break
        }
      }
    }

    /// Records Escape while nobody is composing text in `parent`; any other
    /// key stops nothing and is passed through.
    private func syncEscapeRecorder(in parent: NativeAPI.Window) {
      let enabled = configuration?.dismissOnEscape ?? false
      guard enabled, onEscape != nil else {
        escapeRecorder.stop()
        return
      }
      _ = escapeRecorder.start(in: parent, stopOnBlur: false) { [weak self] action in
        guard let self, let onEscape = self.onEscape else { return .passThrough }
        switch action {
        case .cancel where ModalEscapeRule.shouldDismiss(window: parent):
          onEscape()
          return .consume
        default:
          return .passThrough
        }
      }
    }

    private func handleOverlayClosed() {
      escapeRecorder.stop()
      if let id = parentListenerID { _ = parent?.removeListener(id) }
      parentListenerID = nil
      overlay = nil
      parent = nil
      onEscape = nil
      render = nil
      contentSize = .zero
      onClosed?()
    }
  }
#endif

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  extension WindowOverlayRegistry {
    /// Presents `content` in the floating overlay of `window`.
    @discardableResult
    public func show<Content: CrossSwiftUIRuntime.View>(
      in window: NativeAPI.Window,
      configuration: WindowOverlayConfiguration = WindowOverlayConfiguration(),
      onEscape: (() -> Void)? = nil,
      @CrossSwiftUIRuntime.ViewBuilder content: @escaping () -> Content
    ) -> Bool {
      show(
        in: window, configuration: configuration, onEscape: onEscape,
        render: { CrossSwiftUIRuntime.AnyView(content()) })
    }
  }

  /// Each new content value carries a fresh view builder, so the overlay is
  /// re-rendered even when its configuration did not change.
  private final class WindowOverlayRevision: Equatable {
    static func == (lhs: WindowOverlayRevision, rhs: WindowOverlayRevision) -> Bool { lhs === rhs }
  }

  private struct WindowOverlayPortal<Content: CrossSwiftUIRuntime.View>: CrossSwiftUIRuntime.View {
    let configuration: WindowOverlayConfiguration
    let onEscape: () -> Void
    let content: () -> Content

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.State private var presentedIn: NativeAPI.WindowId?
    private let revision = WindowOverlayRevision()

    var body: some CrossSwiftUIRuntime.View {
      CrossSwiftUIRuntime.Color.clear
        .nativeWindowAnchor(anchor)
        .task(id: revision) {
          guard !Task.isCancelled else { return }
          sync()
        }
        .onChange(of: (anchor.window ?? window)?.id) { _ in sync() }
        .onDisappear { hide() }
    }

    private func sync() {
      guard let parent = anchor.window ?? window else {
        hide()
        return
      }
      if WindowOverlayRegistry.shared.show(in: parent, configuration: configuration, onEscape: onEscape, content: content) {
        presentedIn = parent.id
      } else {
        presentedIn = nil
      }
    }

    private func hide() {
      if let id = presentedIn { WindowOverlayRegistry.shared.hide(windowID: id) }
      presentedIn = nil
    }
  }

  private struct WindowOverlayModifier<Content: CrossSwiftUIRuntime.View>: CrossSwiftUIRuntime.ViewModifier {
    @CrossSwiftUIRuntime.Binding var isPresented: Bool
    let configuration: WindowOverlayConfiguration
    let onEscape: (() -> Void)?
    let content: () -> Content

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content.background {
        if isPresented {
          WindowOverlayPortal(
            configuration: configuration,
            onEscape: { if let onEscape { onEscape() } else { isPresented = false } },
            content: content)
        }
      }
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Hosts `content` in the floating overlay of this view's window while
    /// `isPresented`.
    ///
    /// The overlay hangs from the window's `placement` edge, `edgeInset`
    /// points inside it, never takes keyboard focus, follows the window and
    /// closes with it. `shadowInset` is transparent margin around `content`
    /// for a drawn shadow. While `dismissOnEscape` is true, Escape invokes
    /// `onEscape` (or clears `isPresented`) unless an input method is
    /// composing text in the window.
    public func windowOverlay<Content: CrossSwiftUIRuntime.View>(
      isPresented: CrossSwiftUIRuntime.Binding<Bool>,
      placement: WindowOverlayPlacement = .bottom,
      edgeInset: Double = 16,
      shadowInset: Double = 48,
      dismissOnEscape: Bool = true,
      onEscape: (() -> Void)? = nil,
      @CrossSwiftUIRuntime.ViewBuilder content: @escaping () -> Content
    ) -> some CrossSwiftUIRuntime.View {
      modifier(
        WindowOverlayModifier(
          isPresented: isPresented,
          configuration: WindowOverlayConfiguration(
            placement: placement, edgeInset: edgeInset, shadowInset: shadowInset,
            dismissOnEscape: dismissOnEscape),
          onEscape: onEscape, content: content))
    }
  }
#endif
