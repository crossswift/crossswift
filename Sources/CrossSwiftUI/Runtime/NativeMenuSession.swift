// Native menu presentation: one session owns a `NativeAPI.Menu`, its item
// listeners and the tracking loop, and a view modifier opens it anchored to a
// view (or at a point inside it) in the window's client space.
//
// NativeAPI opens synchronously on Windows and asynchronously on macOS/Linux.
// GTK needs an owning window and client coordinates, so the positioning
// strategy is always `relativeWithWindowAndOffset`; the menu follows the
// window and closes with it.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// A selectable row, separator or nested group in a platform menu.
  public enum PlatformMenuEntry {
    /// A row with an optional check mark and an action.
    case item(_ label: String, checked: Bool? = nil, enabled: Bool = true, action: () -> Void)
    /// A horizontal separator.
    case separator
    /// A row that opens a nested menu.
    case submenu(_ title: String, [PlatformMenuEntry])
  }

  extension PlatformMenuEntry: Equatable {
    public static func == (lhs: PlatformMenuEntry, rhs: PlatformMenuEntry) -> Bool {
      switch (lhs, rhs) {
      case (.separator, .separator):
        return true
      case let (.item(l1, c1, e1, _), .item(l2, c2, e2, _)):
        return l1 == l2 && c1 == c2 && e1 == e2
      case let (.submenu(t1, a), .submenu(t2, b)):
        return t1 == t2 && a == b
      default:
        return false
      }
    }
  }

  /// Owns a single popup and every item listener, including nested choices.
  @MainActor
  public final class NativeMenuSession {
    private static var trackingCount = 0

    /// Whether any native menu is currently in its tracking loop. Keyboard
    /// handlers pass events through while a menu is tracking.
    public static var isTracking: Bool { trackingCount > 0 }

    /// The menu, or `nil` when the native backend could not create one.
    public let menu: NativeAPI.Menu?
    private var listeners: [(NativeAPI.MenuItem, NativeAPI.ListenerId)] = []
    private var menuListener: NativeAPI.ListenerId?
    private var keepAlive: NativeMenuSession?
    private var timer: NativeAPI.RunLoopTimer?
    private var requestedOpen = false
    public private(set) var opened = false
    private var finished = false
    public private(set) var cancelled = false
    public private(set) var selected = false
    public private(set) var tracking = false
    /// Runs when the menu has closed, whether an item was chosen or not.
    public var didClose: () -> Void = {}
    /// Runs every 16 ms while the native tracking loop is active, for callers
    /// that need to poll the pointer (switching between menu-bar titles).
    public var whileTracking: (() -> Void)?

    /// Whether the host can present platform menus.
    public static var isSupported: Bool {
      NativeAPI.Menu.isBackendSupported(.native)
    }

    public init(entries: [PlatformMenuEntry]) {
      menu = NativeAPI.Menu.create()
      guard let menu else { return }
      Self.fill(menu, entries: entries) { [weak self] item, action in
        let listener = item.addListener { event in
          guard case .itemClicked = event, let self, !self.cancelled, !self.selected, !self.finished
          else { return }
          self.selected = true
          action()
        }
        self?.listeners.append((item, listener))
      }
      menuListener = menu.addListener { [weak self] event in
        guard let self else { return }
        switch event {
        case .opened:
          self.opened = true
          // A synchronous backend can still be inside the opening timer's
          // callback. Use a separate timer for its nested tracking loop.
          if self.whileTracking != nil {
            self.timer = NativeAPI.RunLoopTimer(milliseconds: 16) { [weak self] in
              guard let self, !self.cancelled, !self.finished else { return }
              self.whileTracking?()
            }
          }
        case .closed:
          self.finish()
        default:
          break
        }
      }
    }

    /// Builds `entries` into `menu`, calling `configure` for every actionable
    /// item so the caller can attach icons or listeners.
    public static func fill(
      _ menu: NativeAPI.Menu, entries: [PlatformMenuEntry],
      configure: (NativeAPI.MenuItem, () -> Void) -> Void
    ) {
      for entry in entries {
        switch entry {
        case .separator:
          menu.addSeparator()
        case let .item(label, checked, enabled, action):
          let type: NativeAPI.MenuItemType = checked == nil ? .normal : .checkbox
          guard let item = NativeAPI.MenuItem.createWithLabelAndType(label, type: type) else { continue }
          item.setEnabled(enabled)
          if let checked { item.setState(checked ? .checked : .unchecked) }
          menu.addItem(item)
          configure(item, action)
        case let .submenu(title, children):
          guard let item = NativeAPI.MenuItem.createWithLabelAndType(title, type: .submenu),
            let submenu = NativeAPI.Menu.create()
          else { continue }
          fill(submenu, entries: children, configure: configure)
          item.setSubmenu(submenu)
          menu.addItem(item)
        }
      }
    }

    /// Maps an anchor side and alignment to the matching NativeAPI placement.
    public static func placement(side: Edge, align: AnchorAlignment) -> NativeAPI.Placement {
      AnchorPlacement.placement(side: side, align: align)
    }

    /// Opens the menu after leaving the current SwiftUI update. Returns
    /// `false` when there is nothing to open or the backend refused.
    @discardableResult
    public func present(strategy: NativeAPI.PositioningStrategy?, placement: NativeAPI.Placement) -> Bool {
      guard !cancelled, !finished, !tracking else { return false }
      guard let menu, menu.itemCount > 0, let strategy else {
        finish()
        return false
      }
      tracking = true
      Self.trackingCount += 1
      keepAlive = self
      timer = NativeAPI.RunLoopTimer(milliseconds: 1) { [weak self] in
        guard let self, !self.finished, !self.cancelled else { return }
        self.timer?.invalidate()
        self.timer = nil
        self.requestedOpen = true
        if !menu.open(strategy, placement: placement) { self.finish() }
      }
      return true
    }

    /// Closes the menu if it opened, or finishes the session if it did not.
    public func cancel() {
      guard !finished else { return }
      cancelled = true
      if requestedOpen { _ = menu?.close() }
      if !opened { finish() }
    }

    private func finish() {
      guard !finished else { return }
      finished = true
      if tracking { Self.trackingCount -= 1 }
      tracking = false
      timer?.invalidate()
      timer = nil
      whileTracking = nil
      didClose()
      keepAlive = nil
    }

    deinit {
      if let menuListener { _ = menu?.removeListener(menuListener) }
      for (item, listener) in listeners { _ = item.removeListener(listener) }
    }
  }

  /// Presents one menu for a view: follows the anchor's window, cancels when
  /// the window closes or resizes under an open menu, and clears the
  /// presentation binding when the menu closes.
  @MainActor
  final class NativeMenuController: ObservableObject {
    private(set) var window: NativeAPI.Window?
    private(set) var session: NativeMenuSession?
    private var listener: NativeAPI.ListenerId?
    private var generation = 0

    /// Opens `entries` at `anchor` (client coordinates of `window`).
    func show(
      in window: NativeAPI.Window, anchor: (offset: NativeAPI.Point, placement: NativeAPI.Placement),
      entries: [PlatformMenuEntry], onDismiss: @escaping () -> Void
    ) {
      if self.window?.id != window.id {
        detach()
        self.window = window
        listener = window.addListener { [weak self] event in
          switch event {
          case .closed:
            guard let self, self.session != nil else { return }
            self.cancel()
            onDismiss()
          case .resized:
            // A host can finish its initial layout before the pending popup opens.
            guard let self, self.session?.opened == true else { return }
            self.cancel()
            onDismiss()
          default:
            break
          }
        }
      }
      guard session == nil else { return }
      generation += 1
      let token = generation
      let session = NativeMenuSession(entries: entries)
      self.session = session
      session.didClose = { [weak self] in
        guard let self, self.generation == token else { return }
        self.session = nil
        onDismiss()
      }
      session.present(
        strategy: NativeAPI.PositioningStrategy.relativeWithWindowAndOffset(window, offset: anchor.offset),
        placement: anchor.placement)
    }

    func cancel() {
      generation += 1
      session?.cancel()
      session = nil
    }

    func detach() {
      cancel()
      if let listener { _ = window?.removeListener(listener) }
      listener = nil
      window = nil
    }

    deinit {
      if let listener { _ = window?.removeListener(listener) }
    }
  }

  private struct NativeMenuAnchorModifier: CrossSwiftUIRuntime.ViewModifier {
    @CrossSwiftUIRuntime.Binding var isPresented: Bool
    let side: Edge
    let align: AnchorAlignment
    let gap: Double
    let point: CGPoint?
    let entries: () -> [PlatformMenuEntry]

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var host = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var controller = NativeMenuController()

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content.background {
        if isPresented {
          CrossSwiftUIRuntime.GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            CrossSwiftUIRuntime.Color.clear
              .nativeWindowAnchor(host)
              .task {
                guard !Task.isCancelled else { return }
                present(frame)
              }
              .onChange(of: host.window?.id ?? window?.id) { _ in present(frame) }
              .onDisappear { controller.detach() }
          }
        }
      }
    }

    private func present(_ frame: CGRect) {
      guard isPresented, controller.session == nil else { return }
      guard NativeMenuSession.isSupported, let target = host.window ?? window else {
        // Nothing can present the menu: do not leave the binding set.
        isPresented = false
        return
      }
      controller.show(
        in: target, anchor: AnchorPlacement.anchor(frame: frame, side: side, align: align, gap: gap, point: point),
        entries: entries(), onDismiss: { if isPresented { isPresented = false } })
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Opens a platform menu anchored to this view while `isPresented`.
    ///
    /// The menu opens `gap` points from the `side` edge of the view, aligned
    /// per `align`, or at `point` (in this view's coordinate space) for a
    /// context menu. It follows the view's window and closes with it; the
    /// binding is cleared when the menu closes. When the host cannot present
    /// platform menus the binding is cleared immediately.
    public func nativeMenu(
      isPresented: CrossSwiftUIRuntime.Binding<Bool>,
      side: Edge = .bottom,
      align: AnchorAlignment = .start,
      gap: Double = 4,
      point: CGPoint? = nil,
      entries: @escaping () -> [PlatformMenuEntry]
    ) -> some CrossSwiftUIRuntime.View {
      modifier(
        NativeMenuAnchorModifier(
          isPresented: isPresented, side: side, align: align, gap: gap, point: point, entries: entries))
    }
  }
#endif
