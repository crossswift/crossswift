#if os(macOS) && canImport(AppKit) && canImport(SwiftUI) && canImport(NativeAPI)
  import AppKit
  import CrossSwiftUIRuntime
  import NativeAPI
  import SwiftUI

  /// Apple macOS host for `CrossHostedWindow`, backed directly by
  /// `NativeAPI.HostedWindow` to avoid duplicating AppKit window/panel hosting.
  ///
  /// Closing via the system close button hides the window instead of destroying it,
  /// preserving SwiftUI view state across reopenings until `close()` is called or
  /// the instance is deallocated.
  @MainActor
  public final class CrossHostedWindow {
    public typealias ChromeStyle = CrossHostedWindowChromeStyle

    private final class WeakOwnerBox {
      weak var owner: CrossHostedWindow?
    }

    private let hosted: NativeAPI.HostedWindow
    private let lifecycle: CrossHostedWindowLifecycle
    private var isHidingFromWrapper = false

    /// The underlying `NativeAPI.Window` wrapper.
    public var nativeWindow: NativeAPI.Window { hosted.nativeWindow }

    /// The underlying `NSWindow` for macOS host integrations (sheets, drag/drop, etc.).
    public var platformWindow: NSWindow { hosted.platformWindow }

    /// The chrome style configured for this hosted window.
    public var chromeStyle: ChromeStyle { lifecycle.options.chromeStyle }

    /// Whether the hosted view accepts the first mouse-down when inactive.
    public var acceptsFirstMouse: Bool { lifecycle.options.acceptsFirstMouse }

    /// Called when the window loses focus / resigns key status.
    public var onBlur: (@MainActor () -> Void)? {
      get { lifecycle.onBlur }
      set { lifecycle.onBlur = newValue }
    }

    /// Called when native full-screen transitions enter, fail, or exit.
    public var onFullScreenChanged: (@MainActor (Bool) -> Void)? {
      get { lifecycle.onFullScreenChanged }
      set { lifecycle.onFullScreenChanged = newValue }
    }

    /// Whether the window is currently visible on screen.
    public var isVisible: Bool {
      !lifecycle.isClosed && hosted.isVisible
    }

    /// Whether the window is currently in native full-screen mode.
    public var isFullScreen: Bool {
      lifecycle.isFullScreen(nativeFullScreen: hosted.isFullScreen)
    }

    /// Whether the window currently has an attached modal sheet.
    public var hasAttachedSheet: Bool {
      !lifecycle.isClosed && hosted.hasAttachedSheet
    }

    internal var isClosed: Bool { lifecycle.isClosed }

    /// Creates a hosted macOS window containing `root` via `NativeAPI.HostedWindow`.
    ///
    /// Supports `.standard`, `.frameless`, `.hiddenTitlebar`, and `.compactTitlebar`
    /// chrome styles as well as `nonActivating` floating panels and `acceptsFirstMouse`.
    public init?<Content: SwiftUI.View>(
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
      let options = CrossHostedWindowOptions(
        frameless: frameless,
        nonActivating: nonActivating,
        acceptsFirstMouse: acceptsFirstMouse,
        chromeStyle: chromeStyle
      )
      let ownerBox = WeakOwnerBox()
      guard
        let hosted = NativeAPI.HostedWindow(
          title: title,
          width: width,
          height: height,
          minimumWidth: minimumWidth,
          minimumHeight: minimumHeight,
          resizable: resizable,
          minimizable: minimizable,
          maximizable: maximizable,
          centered: centered,
          frameless: options.chromeStyle == .frameless,
          nonActivating: options.nonActivating,
          acceptsFirstMouse: options.acceptsFirstMouse,
          chromeStyle: Self.nativeChromeStyle(options.chromeStyle),
          root: root,
          onHide: {
            ownerBox.owner?.handleNativeHide()
          }
        )
      else {
        return nil
      }

      self.hosted = hosted
      self.lifecycle = CrossHostedWindowLifecycle(
        options: options,
        initialFullScreen: hosted.isFullScreen,
        onHide: onHide
      )
      ownerBox.owner = self

      hosted.onBlur = { [weak self] in
        self?.lifecycle.handleBlur()
      }
      hosted.onFullScreenChanged = { [weak self] entered in
        guard let self else { return }
        self.lifecycle.handleFullScreenChanged(
          entered,
          nativeFullScreen: self.hosted.isFullScreen
        )
      }
    }

    private func handleNativeHide() {
      guard !isHidingFromWrapper else { return }
      lifecycle.handleCloseRequested {}
    }

    private static func nativeChromeStyle(
      _ style: CrossHostedWindowChromeStyle
    ) -> NativeAPI.HostedWindow.ChromeStyle {
      switch style {
      case .standard: return .standard
      case .frameless: return .frameless
      case .hiddenTitlebar: return .hiddenTitlebar
      case .compactTitlebar: return .compactTitlebar
      }
    }

    /// Shows the hosted window (respecting `nonActivating` policy).
    public func show() {
      guard !lifecycle.isClosed else { return }
      hosted.show()
    }

    /// Hides the hosted window without destroying it and invokes `onHide`.
    public func hide() {
      lifecycle.handleHide {
        self.isHidingFromWrapper = true
        defer { self.isHidingFromWrapper = false }
        self.hosted.hide()
      }
    }

    /// Closes the underlying native window and disposes its `NativeAPI.Window` handle.
    /// Safe to call multiple times.
    public func close() {
      lifecycle.handleTeardown {
        self.hosted.onBlur = nil
        self.hosted.onFullScreenChanged = nil
        self.hosted.close()
      }
    }

    /// Updates the window title and replaces the hosted SwiftUI root view in place.
    public func replaceContent<Content: SwiftUI.View>(title: String, root: Content) {
      guard !lifecycle.isClosed else { return }
      hosted.replaceContent(title: title, root: root)
    }

    /// Resizes the window's content area in logical points.
    public func resize(width: Double, height: Double) {
      guard !lifecycle.isClosed else { return }
      hosted.resize(width: width, height: height)
    }

    /// Moves the window's top-left corner in screen logical points.
    public func setPosition(x: Double, y: Double) {
      guard !lifecycle.isClosed else { return }
      hosted.setPosition(x: x, y: y)
    }

    /// Sets whether this window floats above normal windows.
    public func setAlwaysOnTop(_ enabled: Bool) {
      guard !lifecycle.isClosed else { return }
      hosted.setAlwaysOnTop(enabled)
    }

    /// Sets the accessibility title exposed for this window.
    public func setAccessibilityTitle(_ title: String) {
      guard !lifecycle.isClosed else { return }
      hosted.setAccessibilityTitle(title)
    }

    /// Sets the accessibility identifier on the standard close button.
    public func setCloseButtonAccessibilityIdentifier(_ identifier: String) {
      guard !lifecycle.isClosed else { return }
      hosted.setCloseButtonAccessibilityIdentifier(identifier)
    }
  }

  /// Alias matching `NativeAPI.HostedWindow` on Apple platforms.
  public typealias HostedWindow = CrossHostedWindow
#endif
