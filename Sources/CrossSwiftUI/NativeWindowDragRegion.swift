#if (os(macOS) && canImport(SwiftUI) && canImport(NativeAPI)) || ((os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android))
  #if os(macOS)
    import SwiftUI
    private typealias _DragRegionViewColor = SwiftUI.Color
    private typealias _DragRegionViewRectangle = SwiftUI.Rectangle
  #else
    import CrossSwiftUIRuntime
    private typealias _DragRegionViewColor = CrossSwiftUIRuntime.Color
    private typealias _DragRegionViewRectangle = CrossSwiftUIRuntime.Rectangle
  #endif
  import NativeAPI

  // MARK: - View Modifier

  #if os(macOS)
    public extension SwiftUI.View {
      /// Makes a stretch of custom chrome behave like a native window titlebar:
      /// dragging bare space moves the enclosing window and double-clicking
      /// performs the platform's titlebar double-click action
      /// (zoom/minimize/maximize).
      ///
      /// Pass `window` to target an explicit `NativeAPI.Window`, or omit it to
      /// resolve the owning window from `@Environment(\.nativeWindow)` and
      /// `HostWindowAnchor`. Never falls back to global hit-testing or another
      /// application's window.
      func nativeWindowDragRegion(
        window: NativeAPI.Window? = nil
      ) -> some SwiftUI.View {
        background(NativeWindowDragRegion(window: window))
      }
    }
  #else
    public extension CrossSwiftUIRuntime.View {
      /// Makes a stretch of custom chrome behave like a native window titlebar:
      /// dragging bare space moves the enclosing window and double-clicking
      /// performs the platform's titlebar double-click action
      /// (zoom/minimize/maximize).
      ///
      /// Pass `window` to target an explicit `NativeAPI.Window`, or omit it to
      /// resolve the owning window from `@Environment(\.nativeWindow)` and
      /// `HostWindowAnchor`. Never falls back to global hit-testing or another
      /// application's window.
      func nativeWindowDragRegion(
        window: NativeAPI.Window? = nil
      ) -> some CrossSwiftUIRuntime.View {
        background(NativeWindowDragRegion(window: window))
      }
    }
  #endif

  // MARK: - NativeWindowDragRegion

  /// A design-independent, invisible SwiftUI region that hands pointer drags
  /// and titlebar double-clicks to the enclosing `NativeAPI.Window`.
  @MainActor
  public struct NativeWindowDragRegion {
    private enum DragState {
      case idle
      case handled
      case tracking(WindowDragSession)
    }

    private let explicitWindow: NativeAPI.Window?

    // Reset even when the system takes over the drag and consumes the release.
    @Environment(\.nativeWindow) private var environmentWindow
    @StateObject private var anchor = HostWindowAnchor()
    @GestureState private var drag = DragState.idle

    public init(window: NativeAPI.Window? = nil) {
      self.explicitWindow = window
    }

    /// Resolves the target window strictly from the view's own window hierarchy
    /// (explicit parameter -> environment -> `HostWindowAnchor`). Returns `nil`
    /// when unmounted or closed instead of falling back to global hit-testing
    /// or another application's window.
    nonisolated static func selectWindow<W>(
      explicit: W?,
      environment: W?,
      anchor: W?
    ) -> W? {
      explicit ?? environment ?? anchor
    }

    /// Returns whether a drag gesture should start for a window with the given
    /// full-screen state.
    nonisolated static func shouldStartDrag(isFullScreen: Bool) -> Bool {
      !isFullScreen
    }

    /// Computes the pointer anchor offset within the window for a captured drag
    /// session. When `restoredWidth` is provided (unmaximizing on drag), maps
    /// the horizontal grab ratio proportionally onto the restored width and
    /// clamps the vertical offset to `[0, 24]` so the cursor stays in the
    /// titlebar.
    nonisolated static func dragAnchor(
      cursor: NativeAPI.Point,
      bounds: NativeAPI.Rectangle,
      restoredWidth: Double? = nil
    ) -> NativeAPI.Point {
      let raw = NativeAPI.Point(x: cursor.x - bounds.x, y: cursor.y - bounds.y)
      guard let restoredWidth else { return raw }
      let ratio = min(1, max(0, raw.x / max(1, bounds.width)))
      return NativeAPI.Point(x: restoredWidth * ratio, y: min(24, max(0, raw.y)))
    }

    @MainActor
    private func resolvedWindow() -> NativeAPI.Window? {
      Self.selectWindow(
        explicit: explicitWindow,
        environment: environmentWindow,
        anchor: anchor.window
      )
    }

    @MainActor
    private func handleDoubleClick() {
      guard let target = resolvedWindow() else { return }
      _ = target.performTitleBarDoubleClick()
    }

    @MainActor
    private func startDrag() -> DragState {
      guard let window = resolvedWindow(),
        Self.shouldStartDrag(isFullScreen: window.isFullScreen)
      else {
        return .handled
      }

      if WindowDragSession.isRecommendedForCapturedGesture(),
        let session = WindowDragSession.create()
      {
        // Pointer capture can starve the system move loop until button-up.
        // Keep the session alive for the duration of this gesture.
        let cursor = DisplayManager.shared.getCursorPosition()
        let bounds = window.bounds
        let anchorPoint: NativeAPI.Point
        if window.isMaximized {
          window.unmaximize()
          anchorPoint = Self.dragAnchor(
            cursor: cursor,
            bounds: bounds,
            restoredWidth: window.bounds.width
          )
        } else {
          anchorPoint = Self.dragAnchor(cursor: cursor, bounds: bounds)
        }
        if session.start(window, anchor: anchorPoint) {
          return .tracking(session)
        }
      }

      window.startDragging()
      return .handled
    }
  }

  #if os(macOS)
    extension NativeWindowDragRegion: SwiftUI.View {
      @MainActor
      public var body: some SwiftUI.View {
        if #available(macOS 15, *) {
          region.allowsWindowActivationEvents()
        } else {
          region
        }
      }

      @MainActor
      private var region: some SwiftUI.View {
        _DragRegionViewColor.clear
          .nativeWindowAnchor(anchor)
          .contentShape(_DragRegionViewRectangle())
          .onTapGesture(count: 2) {
            handleDoubleClick()
          }
          .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
              .updating($drag) { _, state, _ in
                guard case .idle = state else { return }
                state = startDrag()
              }
          )
      }
    }
  #else
    extension NativeWindowDragRegion: CrossSwiftUIRuntime.View {
      @MainActor
      public var body: some CrossSwiftUIRuntime.View {
        region.allowsWindowActivationEvents()
      }

      @MainActor
      private var region: some CrossSwiftUIRuntime.View {
        _DragRegionViewColor.clear
          .nativeWindowAnchor(anchor)
          .contentShape(_DragRegionViewRectangle())
          .onTapGesture(count: 2) {
            handleDoubleClick()
          }
          .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
              .updating($drag) { _, state, _ in
                guard case .idle = state else { return }
                state = startDrag()
              }
          )
      }
    }
  #endif

  // MARK: - Pointer-Following Drag & Work-Area Clamping

  /// Display geometry snapshot used to keep a dragged window's top edge inside
  /// the display's usable work area.
  struct NativeWindowDragDisplay {
    let bounds: NativeAPI.Rectangle
    let workAreaTop: Double

    init(bounds: NativeAPI.Rectangle, workAreaTop: Double) {
      self.bounds = bounds
      self.workAreaTop = workAreaTop
    }

    /// Returns the downward vertical offset needed so `window`'s top edge sits
    /// at or below the target display's `workAreaTop`.
    ///
    /// Prefers the display just inside the window's top edge. In a gap between
    /// displays, uses the display containing the largest part of the window.
    nonisolated static func topInset(
      for window: NativeAPI.Rectangle,
      on displays: [Self]
    ) -> Double {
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
  }

  /// Coordinates pointer-following window drags with automatic top-edge
  /// work-area clamping on release.
  @MainActor
  public enum NativeWindowPointerDrag {
    // A single primary pointer can move only one window at a time. Starting
    // again retargets the same session without ending the previous drag.
    private static let pointerDragSession: WindowDragSession? = {
      guard let session = WindowDragSession.create() else { return nil }
      session.addListener { event in
        guard case .ended(let windowId, _) = event else { return }
        MainActor.assumeIsolated {
          if let window = WindowManager.shared.get(windowId) {
            keepTopEdgeInWorkArea(window)
          }
        }
      }
      return session
    }()

    /// Whether `window` is currently following the primary pointer.
    public static func isFollowingPointer(_ window: NativeAPI.Window) -> Bool {
      guard let session = pointerDragSession else { return false }
      return session.isActive && session.windowId == window.id
    }

    /// Starts following the primary pointer at its current offset in `window`.
    /// Returns immediately. On release the top edge settles inside the
    /// display's work area. Returns `false` if global pointer tracking is
    /// unavailable.
    @discardableResult
    public static func followPointer(_ window: NativeAPI.Window) -> Bool {
      guard let session = pointerDragSession else { return false }
      let cursor = DisplayManager.shared.getCursorPosition()
      let origin = window.position
      let anchor = NativeAPI.Point(x: cursor.x - origin.x, y: cursor.y - origin.y)
      return session.start(window, anchor: anchor)
    }

    /// Adjusts `window`'s vertical position if its top edge lies above the
    /// target display's work area.
    public static func keepTopEdgeInWorkArea(_ window: NativeAPI.Window) {
      let displays = DisplayManager.shared.getAll().map { display in
        let origin = display.position
        let size = display.size
        return NativeWindowDragDisplay(
          bounds: NativeAPI.Rectangle(
            x: origin.x, y: origin.y, width: size.width, height: size.height
          ),
          workAreaTop: display.workArea.y
        )
      }
      let frame = window.bounds
      let offset = NativeWindowDragDisplay.topInset(for: frame, on: displays)
      guard offset > 0 else { return }
      window.setPosition(NativeAPI.Point(x: frame.x, y: frame.y + offset))
    }
  }
#endif
