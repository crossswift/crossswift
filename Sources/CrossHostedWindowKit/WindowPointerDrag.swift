// Pointer-following window drag on Apple platforms, backed by NativeAPI's
// `WindowDragSession` so macOS shares the Windows/Linux behaviour: a drag
// started in custom chrome follows the pointer and the window's top edge
// settles inside the display work area on release.

#if os(macOS)
  import NativeAPI

  /// One display's bounds and the top of its work area.
  public struct WindowDragDisplay: Equatable, Sendable {
    public let bounds: NativeAPI.Rectangle
    public let workAreaTop: Double

    public init(bounds: NativeAPI.Rectangle, workAreaTop: Double) {
      self.bounds = bounds
      self.workAreaTop = workAreaTop
    }

    /// The distance to move a window with bounds `window` down so its top
    /// edge sits at or below the work area of the display under its top
    /// edge. In a gap between displays, uses the one containing the largest
    /// part of the window.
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

  @MainActor
  extension NativeAPI.Window {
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
    /// window. Returns `false` when pointer tracking is unavailable.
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
