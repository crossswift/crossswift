import CrossSwiftUIRuntime
#if canImport(NativeAPI)
  import NativeAPI
#endif

/// HarmonyOS compatibility host for `CrossHostedWindow`, matching the public
/// contract of `NativeAPI.HostedWindow` (Apple) and Desktop `CrossHostedWindow`
/// (Windows / Linux).
///
/// HarmonyOS hosts its primary SwiftUI tree through `HarmonyHost` inside the
/// ArkTS `UIAbility` surface; secondary native desktop windows are not hosted
/// through `CrossHostedWindow`, so `init?` safely returns `nil` (matching
/// `NativeAPI.HostedWindow` on iOS) and all lifecycle methods are no-ops.
/// Applications can share desktop window controllers on HarmonyOS without
/// defining app-local stub types.
@MainActor
public final class CrossHostedWindow {
  public typealias ChromeStyle = CrossHostedWindowChromeStyle

  #if canImport(NativeAPI)
    /// The underlying `NativeAPI.Window` wrapper when native window hosting is available.
    public let nativeWindow: NativeAPI.Window
  #endif

  /// The chrome style configured for this hosted window.
  public let chromeStyle: ChromeStyle

  /// Whether the hosted view accepts the first mouse-down when inactive.
  public let acceptsFirstMouse: Bool

  /// Called when the window loses focus / resigns key status.
  public var onBlur: (@MainActor () -> Void)?

  /// Called when native full-screen transitions enter or exit.
  public var onFullScreenChanged: (@MainActor (Bool) -> Void)?

  /// Always `false` on HarmonyOS where secondary native desktop windows are unsupported.
  public var isVisible: Bool { false }

  /// Always `false` on HarmonyOS where secondary native desktop windows are unsupported.
  public var isFullScreen: Bool { false }

  /// Always `false` on HarmonyOS where secondary native desktop windows are unsupported.
  public var hasAttachedSheet: Bool { false }

  /// Always returns `nil` on HarmonyOS where secondary native desktop windows are unsupported.
  public init?<Content: CrossSwiftUIRuntime.View>(
    title: String,
    width: Double,
    height: Double,
    minimumWidth: Double = 0,
    minimumHeight: Double = 0,
    resizable: Bool = true,
    minimizable: Bool = true,
    maximizable: Bool = true,
    centered: Bool = true,
    frameless: Bool = false,
    nonActivating: Bool = false,
    acceptsFirstMouse: Bool? = nil,
    chromeStyle: ChromeStyle? = nil,
    root: Content,
    onHide: @escaping @MainActor () -> Void = {}
  ) {
    _ = (
      title, width, height, minimumWidth, minimumHeight,
      resizable, minimizable, maximizable, centered,
      frameless, nonActivating, acceptsFirstMouse, chromeStyle,
      root, onHide
    )
    return nil
  }

  public func show() {}

  public func hide() {}

  public func close() {}

  public func replaceContent<Content: CrossSwiftUIRuntime.View>(title: String, root: Content) {
    _ = (title, root)
  }

  public func resize(width: Double, height: Double) {
    _ = (width, height)
  }

  public func setPosition(x: Double, y: Double) {
    _ = (x, y)
  }

  public func setAlwaysOnTop(_ enabled: Bool) {
    _ = enabled
  }

  public func setAccessibilityTitle(_ title: String) {
    _ = title
  }

  public func setCloseButtonAccessibilityIdentifier(_ identifier: String) {
    _ = identifier
  }

  #if DEBUG
    public func requestClose() {}

    public func containsText(_ text: String) -> Bool {
      _ = text
      return false
    }
  #endif
}

/// Alias matching `NativeAPI.HostedWindow` on Apple platforms.
public typealias HostedWindow = CrossHostedWindow
