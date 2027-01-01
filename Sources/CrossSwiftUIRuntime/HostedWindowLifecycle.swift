/// Window chrome and titlebar presentation style shared by `CrossHostedWindow`
/// across desktop, WASI Web, and HarmonyOS backends.
///
/// Mirrors `NativeAPI.HostedWindow.ChromeStyle` on Apple platforms.
public enum CrossHostedWindowChromeStyle: Sendable, Equatable {
  /// Standard titled window with system frame.
  case standard
  /// Borderless key-capable window with full-bleed hosting (e.g. overlays).
  case frameless
  /// Titled full-size content window with hidden transparent titlebar (no toolbar).
  case hiddenTitlebar
  /// Full-size content window with unified compact transparent toolbar and
  /// auto-hiding full-screen toolbar behavior.
  case compactTitlebar
}

/// Resolved configuration options for `CrossHostedWindow`, aligned with
/// `NativeAPI.HostedWindow` on Apple platforms.
public struct CrossHostedWindowOptions: Sendable, Equatable {
  public let chromeStyle: CrossHostedWindowChromeStyle
  public let nonActivating: Bool
  public let acceptsFirstMouse: Bool

  public init(
    frameless: Bool = false,
    nonActivating: Bool = false,
    acceptsFirstMouse: Bool? = nil,
    chromeStyle: CrossHostedWindowChromeStyle? = nil
  ) {
    let resolvedStyle = chromeStyle ?? (frameless ? .frameless : .standard)
    self.chromeStyle = resolvedStyle
    self.nonActivating = nonActivating
    self.acceptsFirstMouse = acceptsFirstMouse ?? (resolvedStyle == .frameless || nonActivating)
  }
}

/// Platform-independent lifecycle coordinator for `CrossHostedWindow`.
///
/// Encapsulates close-hides semantics (system close hides instead of destroying
/// so mounted view state survives reopening), full-screen event synchronization,
/// blur forwarding, re-entrancy-safe `onHide` delivery, and idempotent teardown
/// on explicit `close()` or application exit.
@MainActor
public final class CrossHostedWindowLifecycle {
  public let options: CrossHostedWindowOptions
  public var onBlur: (@MainActor () -> Void)?
  public var onFullScreenChanged: (@MainActor (Bool) -> Void)?

  private let onHideCallback: @MainActor () -> Void
  private var isInvokingOnHide = false
  private var lastNativeFullScreen: Bool
  private var trackedFullScreen: Bool

  public private(set) var isClosed = false

  public init(
    options: CrossHostedWindowOptions,
    initialFullScreen: Bool = false,
    onHide: @escaping @MainActor () -> Void = {}
  ) {
    self.options = options
    self.lastNativeFullScreen = initialFullScreen
    self.trackedFullScreen = initialFullScreen
    self.onHideCallback = onHide
  }

  /// Resolves the current full-screen state by combining event-driven transitions
  /// with live platform window queries so neither async events nor direct native
  /// toggles become stale.
  public func isFullScreen(nativeFullScreen: @autoclosure () -> Bool) -> Bool {
    guard !isClosed else { return false }
    let live = nativeFullScreen()
    if live != lastNativeFullScreen {
      lastNativeFullScreen = live
      trackedFullScreen = live
    }
    return trackedFullScreen
  }

  /// Hides the window without closing or unmounting its renderer and invokes
  /// `onHide` once (guarded against re-entrant `hide()` calls inside `onHide`).
  public func handleHide(_ hideNativeWindow: () -> Void) {
    guard !isClosed else { return }
    hideNativeWindow()
    guard !isInvokingOnHide else { return }
    isInvokingOnHide = true
    defer { isInvokingOnHide = false }
    onHideCallback()
  }

  /// Handles a system close request by hiding the window so its renderer and
  /// SwiftUI view state survive reopening.
  public func handleCloseRequested(_ hideNativeWindow: () -> Void) {
    handleHide(hideNativeWindow)
  }

  /// Handles a native window blur/resign-key event.
  public func handleBlur() {
    guard !isClosed else { return }
    onBlur?()
  }

  /// Handles a native `enteredFullScreen` (`true`) or `exitedFullScreen` (`false`)
  /// event, updating tracked full-screen state and notifying `onFullScreenChanged`.
  public func handleFullScreenChanged(
    _ entered: Bool,
    nativeFullScreen: @autoclosure () -> Bool
  ) {
    guard !isClosed else { return }
    lastNativeFullScreen = nativeFullScreen()
    trackedFullScreen = entered
    onFullScreenChanged?(entered)
  }

  /// Performs one-time idempotent teardown for explicit `close()` or application
  /// exit cleanup. Subsequent calls and lifecycle events become safe no-ops.
  @discardableResult
  public func handleTeardown(_ performTeardown: () -> Void) -> Bool {
    guard !isClosed else { return false }
    isClosed = true
    trackedFullScreen = false
    lastNativeFullScreen = false
    performTeardown()
    return true
  }
}
