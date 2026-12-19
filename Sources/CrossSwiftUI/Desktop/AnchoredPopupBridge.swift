#if !os(macOS)
  import CrossSwiftUIRuntime
  #if CROSS_SWIFTUI_ESSENTIALS
    import FoundationEssentials
  #else
    import Foundation
  #endif
  import NativeAPI

  /// Resolved anchored popup placement produced by Layer 1
  /// (`NativeAPI.PositioningStrategy.computeAnchoredPopupLayout`).
  public struct AnchoredPopupSolution: Equatable {
    /// Logical popup frame in screen coordinates (top-left origin).
    public var screenBounds: CrossSwiftUIRuntime.Rect
    /// Logical popup frame mapped back into the anchor window's client coordinates.
    public var clientBounds: CrossSwiftUIRuntime.Rect
    /// Final Layer-1 placement after flipping/clamping against the monitor work area.
    public var resolvedPlacement: NativeAPI.Placement
    /// Final SwiftUI edge corresponding to `resolvedPlacement`.
    public var resolvedEdge: CrossSwiftUIRuntime.Edge
    /// Arrow anchor offset in logical points along the attached popup edge.
    public var arrowOffset: Double
    /// Whether the popup flipped to the opposite side of the anchor to stay on screen.
    public var flipped: Bool

    public init(
      screenBounds: CrossSwiftUIRuntime.Rect,
      clientBounds: CrossSwiftUIRuntime.Rect,
      resolvedPlacement: NativeAPI.Placement,
      resolvedEdge: CrossSwiftUIRuntime.Edge,
      arrowOffset: Double,
      flipped: Bool
    ) {
      self.screenBounds = screenBounds
      self.clientBounds = clientBounds
      self.resolvedPlacement = resolvedPlacement
      self.resolvedEdge = resolvedEdge
      self.arrowOffset = arrowOffset
      self.flipped = flipped
    }
  }

  /// Shared desktop popup positioning bridge wrapping `NativeAPI.Window.clientToScreen`
  /// and `NativeAPI.PositioningStrategy.computeAnchoredPopupLayout` so Windows and
  /// Linux use the exact same Layer-1 flip/clamp/arrow-offset solver.
  public enum AnchoredPopupBridge {
    /// Maps a SwiftUI `Edge` to the corresponding `NativeAPI.Placement`.
    public static func placement(for edge: CrossSwiftUIRuntime.Edge) -> NativeAPI.Placement {
      switch edge {
      case .top: return .top
      case .bottom: return .bottom
      case .leading: return .left
      case .trailing: return .right
      }
    }

    /// Maps a resolved `NativeAPI.Placement` back to a SwiftUI `Edge`.
    public static func edge(from placement: NativeAPI.Placement) -> CrossSwiftUIRuntime.Edge {
      switch placement {
      case .top, .topStart, .topEnd: return .top
      case .bottom, .bottomStart, .bottomEnd: return .bottom
      case .left, .leftStart, .leftEnd: return .leading
      case .right, .rightStart, .rightEnd: return .trailing
      }
    }

    /// Resolves the screen work area containing `screenPoint`, falling back to the
    /// primary display or a synthetic work area around `fallbackBounds`.
    public static func workArea(
      containing screenPoint: NativeAPI.Point,
      fallbackBounds: NativeAPI.Rectangle
    ) -> NativeAPI.Rectangle {
      let displays = NativeAPI.DisplayManager.shared.getAll()
      for display in displays {
        let wa = display.workArea
        if wa.width > 0 && wa.height > 0
          && screenPoint.x >= wa.x && screenPoint.x <= wa.x + wa.width
          && screenPoint.y >= wa.y && screenPoint.y <= wa.y + wa.height
        {
          return wa
        }
      }
      if let primary = NativeAPI.DisplayManager.shared.getPrimary() {
        let wa = primary.workArea
        if wa.width > 0 && wa.height > 0 {
          return wa
        }
      }
      return fallbackBounds
    }

    /// Computes screen-space and host-client-space bounds for an anchored popup
    /// relative to `anchorClientRect` in `window`.
    public static func solve(
      in window: NativeAPI.Window,
      anchorClientRect: CrossSwiftUIRuntime.Rect,
      popupSize: CrossSwiftUIRuntime.Size,
      preferredEdge: CrossSwiftUIRuntime.Edge = .bottom,
      margin: Double = 8.0,
      gap: Double = 6.0,
      workArea overrideWorkArea: NativeAPI.Rectangle? = nil
    ) -> AnchoredPopupSolution {
      solve(
        in: window,
        anchorClientRect: anchorClientRect,
        popupSize: popupSize,
        preferredPlacement: placement(for: preferredEdge),
        margin: margin,
        gap: gap,
        workArea: overrideWorkArea
      )
    }

    /// Computes screen-space and host-client-space bounds using an explicit
    /// `NativeAPI.Placement`.
    public static func solve(
      in window: NativeAPI.Window,
      anchorClientRect: CrossSwiftUIRuntime.Rect,
      popupSize: CrossSwiftUIRuntime.Size,
      preferredPlacement: NativeAPI.Placement,
      margin: Double = 8.0,
      gap: Double = 6.0,
      workArea overrideWorkArea: NativeAPI.Rectangle? = nil
    ) -> AnchoredPopupSolution {
      let screenOrigin = window.clientToScreen(
        NativeAPI.Point(x: anchorClientRect.origin.x, y: anchorClientRect.origin.y)
      )
      let anchorScreenRect = NativeAPI.Rectangle(
        x: screenOrigin.x,
        y: screenOrigin.y,
        width: max(0, anchorClientRect.width),
        height: max(0, anchorClientRect.height)
      )
      let anchorCenter = NativeAPI.Point(
        x: anchorScreenRect.x + anchorScreenRect.width * 0.5,
        y: anchorScreenRect.y + anchorScreenRect.height * 0.5
      )
      let fallbackArea = NativeAPI.Rectangle(
        x: min(0, anchorScreenRect.x - 1024),
        y: min(0, anchorScreenRect.y - 768),
        width: max(1920, anchorScreenRect.width + popupSize.width * 2 + 256),
        height: max(1080, anchorScreenRect.height + popupSize.height * 2 + 256)
      )
      let resolvedWorkArea =
        overrideWorkArea ?? workArea(containing: anchorCenter, fallbackBounds: fallbackArea)

      let layout = NativeAPI.PositioningStrategy.computeAnchoredPopupLayout(
        anchorScreenRect,
        popupSize: NativeAPI.Size(width: max(0, popupSize.width), height: max(0, popupSize.height)),
        preferredPlacement: preferredPlacement,
        workArea: resolvedWorkArea,
        margin: margin,
        gap: gap
      )

      let clientOrigin = window.screenToClient(
        NativeAPI.Point(x: layout.bounds.x, y: layout.bounds.y)
      )
      let screenBounds = CrossSwiftUIRuntime.Rect(
        x: layout.bounds.x,
        y: layout.bounds.y,
        width: layout.bounds.width,
        height: layout.bounds.height
      )
      let clientBounds = CrossSwiftUIRuntime.Rect(
        x: clientOrigin.x,
        y: clientOrigin.y,
        width: layout.bounds.width,
        height: layout.bounds.height
      )
      return AnchoredPopupSolution(
        screenBounds: screenBounds,
        clientBounds: clientBounds,
        resolvedPlacement: layout.resolvedEdge,
        resolvedEdge: edge(from: layout.resolvedEdge),
        arrowOffset: layout.arrowOffset,
        flipped: layout.flipped
      )
    }

    /// Convenience solver consuming `PopupPresentationMetadata` directly.
    public static func solve(
      in window: NativeAPI.Window,
      metadata: PopupPresentationMetadata,
      margin: Double = 8.0,
      gap: Double? = nil,
      workArea overrideWorkArea: NativeAPI.Rectangle? = nil
    ) -> AnchoredPopupSolution {
      let anchorRect: CrossSwiftUIRuntime.Rect
      if metadata.style == .contextMenu, let pt = metadata.anchorPoint {
        anchorRect = CrossSwiftUIRuntime.Rect(x: Double(pt.x), y: Double(pt.y), width: 0, height: 0)
      } else {
        anchorRect = metadata.anchorRect
      }
      let effectiveGap = gap ?? (metadata.drawsPopoverChrome ? 8.0 : 4.0)
      return solve(
        in: window,
        anchorClientRect: anchorRect,
        popupSize: metadata.contentSize,
        preferredEdge: metadata.preferredEdge,
        margin: margin,
        gap: effectiveGap,
        workArea: overrideWorkArea
      )
    }

    /// Configures a native popup window as an owned, frameless, taskbar-hidden
    /// light-dismiss surface positioned at `solution.screenBounds` and invokes
    /// `onDismiss` when Layer 1 emits `.dismissRequested`.
    @discardableResult
    public static func configurePopupWindow(
      _ popupWindow: NativeAPI.Window,
      owner: NativeAPI.Window,
      solution: AnchoredPopupSolution,
      lightDismiss: Bool = true,
      shadowPadding: Double = 0.0,
      onDismiss: @escaping () -> Void
    ) -> NativeAPI.ListenerId {
      _ = popupWindow.setParentWindow(owner)
      _ = popupWindow.setFrameless(true)
      // Tooltips and floating panels draw their own rounded border and shadow
      // inside a transparent surface; suppress OS window chrome and shadow so
      // Windows 11 DWM does not wrap them in a second outer frame.
      popupWindow.setBackgroundColor(.transparent)
      popupWindow.setHasShadow(false)
      popupWindow.setVisibleInTaskbar(false)
      // Anchored popups (tooltips, menus, selects, popovers) must never steal
      // window activation from the owner window — matching macOS `.nonactivatingPanel`.
      popupWindow.setNonActivating(true)
      // Drop Win32's default SM_CXMINTRACK (~136pt) minimum window width so
      // compact menus, tooltips, and context menus fit tightly with zero blank right strip.
      popupWindow.setMinimumSize(NativeAPI.Size(width: 1, height: 1))
      popupWindow.setContentBounds(
        NativeAPI.Rectangle(
          x: solution.screenBounds.origin.x - shadowPadding,
          y: solution.screenBounds.origin.y - shadowPadding,
          width: solution.screenBounds.width + shadowPadding * 2.0,
          height: solution.screenBounds.height + shadowPadding * 2.0
        )
      )
      _ = popupWindow.setLightDismiss(lightDismiss)
      return popupWindow.addListener { event in
        if lightDismiss, case .dismissRequested = event {
          onDismiss()
        }
      }
    }
  }
#endif
