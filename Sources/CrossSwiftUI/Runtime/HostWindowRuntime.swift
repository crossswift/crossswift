// Generic SwiftUI runtime responsibilities shared by the desktop hosts
// (Windows and Linux): anchored panels, window-scoped overlays, modal
// presentation, editor commands, window drag regions, native menus and
// shortcut recording.
//
// The host renders through `CrossSwiftUIRuntime` and drives NativeAPI
// directly. Apple platforms keep Apple's SwiftUI (specs/swiftui.md), whose
// equivalents live in NativeAPI's own SwiftUI convenience layer, so nothing
// here compiles for them.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Keyboard focus and modifier queries over the application's windows.
  public enum HostWindowInput {
    /// The application window that currently has keyboard focus, if any.
    public static var focusedWindow: NativeAPI.Window? {
      let manager = NativeAPI.WindowManager.shared
      if let current = manager.getCurrent(), current.isFocused { return current }
      return manager.getAll().first(where: \.isFocused)
    }

    /// The modifier keys held right now, read from `window` when it is given,
    /// otherwise from the focused window.
    public static func modifiers(in window: NativeAPI.Window?) -> NativeAPI.ModifierKey {
      NativeAPI.ModifierKey(rawValue: (window ?? focusedWindow)?.currentModifiers ?? 0)
    }
  }

  /// How a panel or menu lines up along the anchor edge it attaches to.
  public enum AnchorAlignment: Equatable, Hashable, Sendable {
    case start
    case center
    case end
  }

  /// Pure placement mapping shared by floating panels and native menus.
  public enum AnchorPlacement {
    /// Maps an anchor side and alignment to the matching NativeAPI placement.
    public static func placement(side: Edge, align: AnchorAlignment) -> NativeAPI.Placement {
      switch (side, align) {
      case (.top, .start): return .topStart
      case (.top, .center): return .top
      case (.top, .end): return .topEnd
      case (.bottom, .start): return .bottomStart
      case (.bottom, .center): return .bottom
      case (.bottom, .end): return .bottomEnd
      case (.leading, .start): return .leftStart
      case (.leading, .center): return .left
      case (.leading, .end): return .leftEnd
      case (.trailing, .start): return .rightStart
      case (.trailing, .center): return .right
      case (.trailing, .end): return .rightEnd
      }
    }

    /// The client-space point a popup opens from, relative to `frame`, and the
    /// placement to use. A `point` (also relative to `frame`) opens a context
    /// menu at the pointer instead of against an edge.
    public static func anchor(
      frame: CGRect, side: Edge, align: AnchorAlignment, gap: Double, point: CGPoint? = nil
    ) -> (offset: NativeAPI.Point, placement: NativeAPI.Placement) {
      if let point {
        return (
          NativeAPI.Point(x: Double(frame.minX + point.x), y: Double(frame.minY + point.y)),
          .bottomStart
        )
      }
      let x = align == .start ? frame.minX : align == .end ? frame.maxX : frame.midX
      let y = align == .start ? frame.minY : align == .end ? frame.maxY : frame.midY
      let offset: NativeAPI.Point
      switch side {
      case .bottom: offset = NativeAPI.Point(x: Double(x), y: Double(frame.maxY))
      case .top: offset = NativeAPI.Point(x: Double(x), y: Double(frame.minY - gap))
      case .leading: offset = NativeAPI.Point(x: Double(frame.minX - gap), y: Double(y))
      case .trailing: offset = NativeAPI.Point(x: Double(frame.maxX + gap), y: Double(y))
      }
      return (offset, placement(side: side, align: align))
    }

    /// The work area of the display containing the centre of `rect`, or
    /// `fallback` when no display claims it.
    public static func workArea(containing rect: NativeAPI.Rectangle, fallback: NativeAPI.Rectangle)
      -> NativeAPI.Rectangle
    {
      let x = rect.x + rect.width / 2
      let y = rect.y + rect.height / 2
      return NativeAPI.DisplayManager.shared.getAll().first { display in
        let p = display.position
        let s = display.size
        return x >= p.x && x < p.x + s.width && y >= p.y && y < p.y + s.height
      }?.workArea ?? fallback
    }

    /// Screen bounds for a popup of `size` attached to `anchorScreenRect`,
    /// grown by `inset` on every side so a shadow drawn inside the overlay's
    /// transparent margin never clips.
    public static func panelFrame(
      anchor: NativeAPI.Rectangle, size: CGSize, placement: NativeAPI.Placement, gap: Double,
      inset: Double, workArea: NativeAPI.Rectangle
    ) -> NativeAPI.Rectangle {
      let result = NativeAPI.PositioningStrategy.computeAnchoredPopupLayout(
        anchor,
        popupSize: NativeAPI.Size(width: Double(size.width), height: Double(size.height)),
        preferredPlacement: placement,
        workArea: workArea,
        margin: 0,
        gap: gap
      )
      return NativeAPI.Rectangle(
        x: result.bounds.x - inset,
        y: result.bounds.y - inset,
        width: Double(size.width) + 2 * inset,
        height: Double(size.height) + 2 * inset
      )
    }
  }

  /// The rule every modal and overlay follows: Escape dismisses the top-most
  /// presentation unless an input method is composing text in the window.
  public enum ModalEscapeRule {
    /// Whether an Escape key event should dismiss the top-most presentation in
    /// `window`. Returns `false` while a text input is composing.
    public static func shouldDismiss(window: NativeAPI.Window) -> Bool {
      !EditorCommand.isComposing(in: window)
    }
  }

  extension NativeAPI.KeyboardAccelerator {
    /// A display label for this accelerator: `⌘⇧K` on macOS, `Ctrl+Shift+K`
    /// elsewhere. Unrecognised modifiers are listed by their symbol.
    public func shortcutLabel(for platform: Platform = .current) -> String {
      var symbols: [String] = []
      if modifiers.contains(.ctrl) { symbols.append(platform.controlModifierSymbol) }
      if modifiers.contains(.alt) { symbols.append(platform.secondaryModifierSymbol) }
      if modifiers.contains(.shift) { symbols.append(platform.shiftModifierSymbol) }
      if modifiers.contains(.meta) { symbols.append(platform.primaryModifierSymbol) }
      return platform.shortcutLabel(modifiers: symbols, key: key ?? "")
    }
  }
#endif
