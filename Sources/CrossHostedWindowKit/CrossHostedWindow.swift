// The Apple `CrossHostedWindow`: an `NSWindow` whose lifecycle, geometry and
// chrome options are driven through one `NativeAPI.Window`, so an app's
// window controller uses the same API on macOS as the `CrossSwiftUI` host
// exposes on Windows and Linux (`Sources/CrossSwiftUI/Desktop/HostedWindow.swift`).
//
// Replaces the per-app forks (dazzdesk and beyondtranslate carried ~85%
// identical copies; dazzcal re-implemented it in a window controller).

#if os(macOS)
  import AppKit
  import CrossSwiftUIRuntime
  import NativeAPI
  import SwiftUI

  /// A macOS window hosting a system-SwiftUI view, aligned with the
  /// `CrossHostedWindow` of the CrossSwiftUI desktop host.
  @MainActor
  public final class CrossHostedWindow: NSObject, NSWindowDelegate {
    public typealias ChromeStyle = CrossHostedWindowChromeStyle

    /// The NativeAPI handle for `platformWindow`.
    public let nativeWindow: NativeAPI.Window
    public let chromeStyle: ChromeStyle
    /// Whether a click on the unfocused window acts immediately.
    public let acceptsFirstMouse: Bool

    public var onBlur: (@MainActor () -> Void)?
    public var onFullScreenChanged: (@MainActor (Bool) -> Void)?

    private let window: NSWindow
    private let shouldHideOnClose: @MainActor () -> Bool
    private let onHideCallback: @MainActor () -> Void
    private let onCloseCallback: @MainActor () -> Void

    /// The underlying `NSWindow`, for macOS-only host integrations such as
    /// file drop, sheets and child windows.
    public var platformWindow: NSWindow { window }

    public var isVisible: Bool { nativeWindow.isVisible }
    public var isFullScreen: Bool { nativeWindow.isFullScreen }

    /// Creates a window containing `root`.
    ///
    /// `chromeStyle` selects the frame (see `CrossHostedWindowChromeStyle`);
    /// `frameless` is the shorthand for `.frameless`. `nonActivating` makes
    /// the window a panel that can become key without activating the app.
    /// Closing hides the window while `shouldHideOnClose` returns `true`.
    /// Returns `nil` when NativeAPI cannot wrap the native window.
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
      shouldHideOnClose: @escaping @MainActor () -> Bool = { true },
      onHide: @escaping @MainActor () -> Void = {},
      onClose: @escaping @MainActor () -> Void = {}
    ) {
      let style = chromeStyle ?? (frameless ? .frameless : .standard)
      let firstMouse = acceptsFirstMouse ?? (style != .standard)
      var styleMask: NSWindow.StyleMask
      switch style {
      case .standard:
        styleMask = [.titled, .closable]
      case .frameless:
        styleMask = [.borderless]
      case .hiddenTitlebar, .compactTitlebar:
        styleMask = [.titled, .closable, .fullSizeContentView]
      }
      if resizable { styleMask.insert(.resizable) }
      if minimizable { styleMask.insert(.miniaturizable) }
      if nonActivating { styleMask.insert(.nonactivatingPanel) }

      let size = NSSize(width: width, height: height)
      let rect = NSRect(origin: .zero, size: size)
      let window: NSWindow
      if nonActivating {
        let panel = NonActivatingPanel(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        window = panel
      } else if style == .frameless {
        window = FramelessKeyWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
      } else if style == .compactTitlebar {
        window = DraggableChromeWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
      } else {
        window = NSWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
      }

      guard
        let nativeWindow = NativeAPI.Window.createWithNativeWindow(
          Unmanaged.passUnretained(window).toOpaque())
      else { return nil }

      (window as? DraggableChromeWindow)?.dragWindow = nativeWindow
      nativeWindow.setTitle(title)
      nativeWindow.setMovable(style == .standard)
      if nonActivating { nativeWindow.setNonActivating(true) }
      nativeWindow.setMinimumSize(NativeAPI.Size(width: minimumWidth, height: minimumHeight))
      window.isMovableByWindowBackground = false
      window.isReleasedWhenClosed = false
      window.isRestorable = false
      if !minimizable { window.standardWindowButton(.miniaturizeButton)?.isHidden = true }
      if !maximizable { window.standardWindowButton(.zoomButton)?.isHidden = true }

      if style == .hiddenTitlebar {
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
      } else if style == .compactTitlebar {
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unifiedCompact
        window.titlebarSeparatorStyle = .none
        let toolbar = NSToolbar(identifier: "CrossHostedWindowCompactToolbar")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
      }

      window.contentView = Self.makeContentView(
        root: root, size: size, fullBleed: style != .standard, acceptsFirstMouse: firstMouse)
      window.setFrame(rect, display: false)
      if centered { nativeWindow.center() }

      self.window = window
      self.nativeWindow = nativeWindow
      self.chromeStyle = style
      self.acceptsFirstMouse = firstMouse
      self.shouldHideOnClose = shouldHideOnClose
      self.onHideCallback = onHide
      self.onCloseCallback = onClose
      super.init()
      window.delegate = self
    }

    deinit {
      nativeWindow.dispose()
    }

    /// Shows the window without activating the app.
    public func show() { nativeWindow.show() }

    /// Hides the window and reports it through `onHide`.
    public func hide() {
      nativeWindow.hide()
      onHideCallback()
    }

    /// Closes the window for good.
    public func close() { window.close() }

    /// Sets the content size in points.
    public func resize(width: Double, height: Double) {
      nativeWindow.setContentSize(NativeAPI.Size(width: width, height: height))
    }

    /// Moves the window's top-left corner to (`x`, `y`) in screen points.
    public func setPosition(x: Double, y: Double) {
      nativeWindow.setPosition(NativeAPI.Point(x: x, y: y))
    }

    /// Keeps the window above ordinary windows while enabled.
    public func setAlwaysOnTop(_ enabled: Bool) {
      nativeWindow.setAlwaysOnTop(enabled)
    }

    /// The window title announced to assistive technology.
    public func setAccessibilityTitle(_ title: String) {
      window.setAccessibilityTitle(title)
    }

    /// The accessibility identifier of the close button, for UI tests.
    public func setCloseButtonAccessibilityIdentifier(_ identifier: String) {
      window.standardWindowButton(.closeButton)?.setAccessibilityIdentifier(identifier)
    }

    /// Replaces the hosted root view, reusing the hosting view when the
    /// content type matches.
    public func replaceContent<Content: SwiftUI.View>(title: String, root: Content) {
      nativeWindow.setTitle(title)
      if let hosting = window.contentView as? NSHostingView<Content> {
        hosting.rootView = root
        return
      }
      let size = window.contentView?.bounds.size ?? window.frame.size
      window.contentView = Self.makeContentView(
        root: root, size: size, fullBleed: chromeStyle != .standard, acceptsFirstMouse: acceptsFirstMouse)
    }

    // MARK: - NSWindowDelegate

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
      if shouldHideOnClose() {
        hide()
        return false
      }
      return true
    }

    public func windowWillClose(_ notification: Notification) {
      onCloseCallback()
    }

    public func windowDidResignKey(_ notification: Notification) {
      onBlur?()
    }

    public func window(
      _ window: NSWindow,
      willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions
    ) -> NSApplication.PresentationOptions {
      guard chromeStyle == .compactTitlebar else { return proposedOptions }
      return [.fullScreen, .autoHideMenuBar, .autoHideDock, .autoHideToolbar]
    }

    public func windowWillEnterFullScreen(_ notification: Notification) {
      onFullScreenChanged?(true)
    }

    public func windowDidFailToEnterFullScreen(_ window: NSWindow) {
      onFullScreenChanged?(false)
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
      onFullScreenChanged?(false)
    }

    // MARK: - Content view factory

    private static func makeContentView<Content: SwiftUI.View>(
      root: Content, size: NSSize, fullBleed: Bool, acceptsFirstMouse: Bool
    ) -> NSView {
      let hosting: NSHostingView<Content>
      if fullBleed {
        hosting = FullBleedHostingView(rootView: root, acceptsFirstMouse: acceptsFirstMouse)
      } else {
        hosting = NSHostingView(rootView: root)
      }
      hosting.sizingOptions = []
      hosting.frame = NSRect(origin: .zero, size: size)
      hosting.autoresizingMask = [.width, .height]
      return hosting
    }
  }

  /// A borderless window that can become key and main, so frameless overlays
  /// receive keyboard shortcuts (Escape, Return, arrows) as they do on
  /// Windows and Linux.
  private final class FramelessKeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
  }

  /// A panel that can become key without activating the application or
  /// taking main-window status.
  private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
  }

  /// A titled window with custom chrome: dragging the chrome follows the
  /// pointer through NativeAPI, unconstrained by AppKit's screen clamping
  /// while the drag is active.
  private final class DraggableChromeWindow: NSWindow {
    weak var dragWindow: NativeAPI.Window?

    override func performDrag(with event: NSEvent) {
      guard !styleMask.contains(.fullScreen) else { return }
      dragWindow?.followPointer()
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
      dragWindow?.isFollowingPointer == true
        ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
  }
#endif
