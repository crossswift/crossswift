#if !os(macOS)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Injectable abstraction over `NativeAPI.CanvasView`'s antialiasing control
  /// methods so desktop canvas antialiasing logic can be unit-tested without
  /// creating an OS window.
  internal protocol DesktopCanvasAntialiasingTarget: AnyObject {
    static func isAntialiasingControlSupported() -> Bool
    var isAntialiased: Bool { get }
    func setAntialiased(_ isAntialiased: Bool) -> Bool
  }

  extension NativeAPI.CanvasView: DesktopCanvasAntialiasingTarget {}

  /// Cached antialiasing state for a desktop `NativeAPI.CanvasView` node.
  internal struct CanvasAntialiasingState: Equatable, Sendable {
    /// Desired SwiftUI antialiasing setting (`ShapeDrawing.antialiased`, default `true`).
    var antialiased: Bool
    /// `true` when `CanvasView` natively handles `antialiased` for fills and strokes.
    var usesNativeControl: Bool
    /// Non-nil (`rasterScale`) only when `!antialiased && !usesNativeControl` and
    /// axis-aligned path coordinates are snapped via `ShapeDrawing.fillCommands(_:scale:)`.
    var fallbackSnapScale: Double?

    /// Whether fallback axis-aligned pixel snapping is active for this draw.
    var usesPixelSnapFallback: Bool {
      fallbackSnapScale != nil
    }

    /// Whether a display scale-factor change requires rebuilding this canvas's path.
    /// Native antialiasing adapts to device pixels automatically; only fallback
    /// pixel-snapped paths or center-stroked outset rings depend on `rasterScale`.
    func needsRedrawOnScaleChange(stroke: ShapeDrawing.Stroke?) -> Bool {
      fallbackSnapScale != nil || stroke == .center
    }
  }

  /// Coordinates upstream `NativeAPI.CanvasView` antialiasing control for fills,
  /// gradients, and strokes, with automatic fallback to `ShapeDrawing.fillCommands`
  /// pixel-snapping when native antialiasing control is unsupported or declined.
  internal enum NativeAPICanvasAntialiasing {
    static func resolveAndApply<Target: DesktopCanvasAntialiasingTarget>(
      on canvas: Target,
      desired: Bool,
      previous: CanvasAntialiasingState?,
      wasRecycled: Bool,
      rasterScale: Double
    ) -> CanvasAntialiasingState {
      let validScale = (rasterScale.isFinite && rasterScale > 0) ? rasterScale : 1.0

      // Fast path: retained non-recycled canvas whose desired antialiasing flag
      // has not changed since the previous draw.
      if !wasRecycled, let previous, previous.antialiased == desired {
        if previous.usesNativeControl {
          return previous
        }
        return CanvasAntialiasingState(
          antialiased: desired,
          usesNativeControl: false,
          fallbackSnapScale: desired ? nil : validScale
        )
      }

      guard Target.isAntialiasingControlSupported() else {
        return CanvasAntialiasingState(
          antialiased: desired,
          usesNativeControl: false,
          fallbackSnapScale: desired ? nil : validScale
        )
      }

      // Fresh non-recycled CanvasView defaults to antialiased (`true`), matching
      // SwiftUI's default; avoid an unnecessary native mutation on the common path.
      if previous == nil && !wasRecycled && desired {
        return CanvasAntialiasingState(
          antialiased: true,
          usesNativeControl: true,
          fallbackSnapScale: nil
        )
      }

      // On recycled canvases, skip `setAntialiased` if native state already matches.
      if wasRecycled && canvas.isAntialiased == desired {
        return CanvasAntialiasingState(
          antialiased: desired,
          usesNativeControl: true,
          fallbackSnapScale: nil
        )
      }

      if canvas.setAntialiased(desired) {
        return CanvasAntialiasingState(
          antialiased: desired,
          usesNativeControl: true,
          fallbackSnapScale: nil
        )
      }

      return CanvasAntialiasingState(
        antialiased: desired,
        usesNativeControl: false,
        fallbackSnapScale: desired ? nil : validScale
      )
    }

    /// Prepares raw path commands for `CanvasView.setPath(_:evenOdd:)`, applying
    /// `ShapeDrawing.fillCommands(_:scale:)` only when native antialiasing control
    /// is unavailable and aliased rendering was requested.
    static func preparePathCommands(
      _ commands: [Double],
      drawing: ShapeDrawing,
      antialiasing: CanvasAntialiasingState
    ) -> [Double] {
      guard let snapScale = antialiasing.fallbackSnapScale else {
        return commands
      }
      return drawing.fillCommands(commands, scale: snapScale)
    }
  }
#endif
