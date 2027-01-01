// Window drag regions: a stretch of custom chrome that moves its window when
// dragged, performs the platform's title-bar action on double-click, and
// keeps the window's top edge inside the display work area after a
// pointer-following drag.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// One display's bounds and the top of its work area.
  public struct WindowDragDisplay: Equatable, Sendable {
    public let bounds: NativeAPI.Rectangle
    public let workAreaTop: Double

    public init(bounds: NativeAPI.Rectangle, workAreaTop: Double) {
      self.bounds = bounds
      self.workAreaTop = workAreaTop
    }

    /// The distance to move `window` down so its top edge sits at or below
    /// the work area of the display under its top edge.
    ///
    /// Prefers the display just inside the window's top edge; in a gap
    /// between displays, uses the one containing the largest part of the
    /// window.
    public static func topInset(for window: NativeAPI.Rectangle, on displays: [Self]) -> Double {
      let x = window.x + window.width / 2
      let y = window.y + 1
      var largestArea = 0.0
      var offset = 0.0
      for display in displays {
        let b = display.bounds
        let inset = max(0, display.workAreaTop - window.y)
        if x >= b.x && x < b.x + b.width && y > b.y && y <= b.y + b.height {
          return inset
        }
        let width = min(window.x + window.width, b.x + b.width) - max(window.x, b.x)
        let height = min(window.y + window.height, b.y + b.height) - max(window.y, b.y)
        let area = max(0, width) * max(0, height)
        if area > largestArea {
          largestArea = area
          offset = inset
        }
      }
      return offset
    }

    /// Every display reported by NativeAPI.
    @MainActor
    public static var all: [WindowDragDisplay] {
      DisplayManager.shared.getAll().map { display in
        let origin = display.position
        let size = display.size
        return WindowDragDisplay(
          bounds: NativeAPI.Rectangle(x: origin.x, y: origin.y, width: size.width, height: size.height),
          workAreaTop: display.workArea.y)
      }
    }
  }

  /// Finds the window a drag started in.
  public enum WindowDragTarget {
    /// The window under the press at `cursor` minus the gesture
    /// `translation`. Falls back to the focused window only when NativeAPI
    /// reports no global pointer coordinates, so a miss never moves an
    /// unrelated window.
    @MainActor
    public static func resolve(
      cursor: NativeAPI.Point, dx: Double = 0, dy: Double = 0
    ) -> NativeAPI.Window? {
      let manager = WindowManager.shared
      let press = NativeAPI.Point(x: cursor.x - dx, y: cursor.y - dy)
      if let window = manager.getWindowAtPoint(press, excludedWindowId: 0) {
        return window
      }
      guard cursor.x == 0, cursor.y == 0, let current = manager.getCurrent(), current.isFocused else {
        return nil
      }
      return current
    }

    /// The pointer offset to drag a window from: the cursor relative to the
    /// window's origin, or, for a maximized window being restored, a point
    /// near the top edge that keeps the cursor's horizontal ratio.
    @MainActor
    public static func dragAnchor(window: NativeAPI.Window, cursor: NativeAPI.Point) -> NativeAPI.Point {
      let bounds = window.bounds
      var anchor = NativeAPI.Point(x: cursor.x - bounds.x, y: cursor.y - bounds.y)
      if window.isMaximized {
        let ratio = min(1, max(0, anchor.x / max(1, bounds.width)))
        window.unmaximize()
        anchor = NativeAPI.Point(x: window.bounds.width * ratio, y: min(24, max(0, anchor.y)))
      }
      return anchor
    }
  }

  @MainActor
  extension NativeAPI.Window {
    // A single primary pointer can move only one window at a time. Starting
    // again retargets the same session without ending the previous drag.
    private static let pointerDragSession: WindowDragSession? = {
      guard let session = WindowDragSession.create() else { return nil }
      session.addListener { event in
        guard case .ended(let windowId, _) = event else { return }
        MainActor.assumeIsolated {
          WindowManager.shared.get(windowId)?.keepTopEdgeInWorkArea()
        }
      }
      return session
    }()

    /// Whether this window is currently following the primary pointer.
    public var isFollowingPointer: Bool {
      guard let session = Self.pointerDragSession else { return false }
      return session.isActive && session.windowId == id
    }

    /// Starts following the primary pointer at its current offset in the
    /// window. Returns immediately; on release the top edge settles inside
    /// the display's work area. Returns `false` when global pointer tracking
    /// is unavailable.
    @discardableResult
    public func followPointer() -> Bool {
      guard let session = Self.pointerDragSession else { return false }
      let cursor = DisplayManager.shared.getCursorPosition()
      let origin = position
      let anchor = NativeAPI.Point(x: cursor.x - origin.x, y: cursor.y - origin.y)
      return session.start(self, anchor: anchor)
    }

    /// Moves the window down so its top edge is inside the work area of the
    /// display it is mostly on.
    public func keepTopEdgeInWorkArea() {
      let frame = bounds
      let offset = WindowDragDisplay.topInset(for: frame, on: WindowDragDisplay.all)
      guard offset > 0 else { return }
      setPosition(NativeAPI.Point(x: frame.x, y: frame.y + offset))
    }
  }
#endif

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  /// An invisible region that hands pointer drags and title-bar double-clicks
  /// to the enclosing native window.
  public struct WindowDragRegion: CrossSwiftUIRuntime.View {
    private enum DragState {
      case idle
      case handled
      case tracking(WindowDragSession)
    }

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.GestureState private var drag = DragState.idle

    public init() {}

    public var body: some CrossSwiftUIRuntime.View {
      CrossSwiftUIRuntime.Color.clear
        .nativeWindowAnchor(anchor)
        .contentShape(CrossSwiftUIRuntime.Rectangle())
        .onTapGesture(count: 2) {
          let cursor = DisplayManager.shared.getCursorPosition()
          let target = window ?? anchor.window ?? WindowDragTarget.resolve(cursor: cursor)
          _ = target?.performTitleBarDoubleClick()
        }
        .gesture(
          CrossSwiftUIRuntime.DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($drag) { value, state, _ in
              guard case .idle = state else { return }
              state = startDrag(translation: value.translation)
            }
        )
    }

    private func startDrag(translation: CGSize) -> DragState {
      let cursor = DisplayManager.shared.getCursorPosition()
      guard
        let target = window ?? anchor.window ?? WindowDragTarget.resolve(
          cursor: cursor, dx: translation.width, dy: translation.height),
        !target.isFullScreen
      else {
        return .handled
      }
      // Pointer capture can starve the system move loop until button-up, so
      // the session is kept alive for the duration of the gesture.
      guard let session = WindowDragSession.create() else { return .handled }
      let dragAnchor = WindowDragTarget.dragAnchor(window: target, cursor: cursor)
      return session.start(target, anchor: dragAnchor) ? .tracking(session) : .handled
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Makes a stretch of custom chrome behave like a native window title
    /// bar: dragging bare space moves the window and double-clicking performs
    /// the platform's title-bar action. After a drag the window's top edge is
    /// kept inside the display work area.
    public func windowDragRegion() -> some CrossSwiftUIRuntime.View {
      background(WindowDragRegion())
    }
  }
#endif
