#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
  import NativeAPI
  import Combine
  import CrossSwiftUIRuntime

  /// Hosts SwiftUI views in a separate native desktop window driven by `NativeAPI.Window`.
  ///
  /// Closing via the system close button hides the window instead of destroying it,
  /// preserving its renderer and SwiftUI view state across reopenings until `close()`
  /// is called or the application exits.
  ///
  /// Public API and behavior align with `NativeAPI.HostedWindow` on Apple platforms.
  @MainActor
  public final class CrossHostedWindow {
    public typealias ChromeStyle = CrossHostedWindowChromeStyle

    /// The underlying `NativeAPI.Window` wrapper.
    public let nativeWindow: NativeAPI.Window

    /// The chrome style configured for this hosted window.
    public let chromeStyle: ChromeStyle

    /// Whether the hosted view accepts the first mouse-down when inactive.
    public let acceptsFirstMouse: Bool

    /// Called when the window loses focus / resigns key status.
    public var onBlur: (@MainActor () -> Void)? {
      get { lifecycle.onBlur }
      set { lifecycle.onBlur = newValue }
    }

    /// Called when native full-screen transitions enter or exit.
    public var onFullScreenChanged: (@MainActor (Bool) -> Void)? {
      get { lifecycle.onFullScreenChanged }
      set { lifecycle.onFullScreenChanged = newValue }
    }

    private let nonActivating: Bool
    private let lifecycle: CrossHostedWindowLifecycle

    private final class ContentModel: ObservableObject {
      @Published var content: AnyView
      init(_ content: AnyView) { self.content = content }
    }

    private struct ContentView: CrossSwiftUIRuntime.View {
      @ObservedObject var model: ContentModel
      let window: NativeAPI.Window
      let acceptsFirstMouse: Bool
      var body: some CrossSwiftUIRuntime.View {
        model.content
          .environment(\.nativeWindow, window)
          .allowsWindowActivationEvents(acceptsFirstMouse)
      }
    }

    private let content: ContentModel
    #if DEBUG
      private var lastSize: CrossSwiftUIRuntime.Size
    #endif
    private var nativeRenderer: NativeRenderer?
    private var nativeAPIBackend: NativeAPIViewBackend?
    private var listener: ListenerId?
    private var applicationListener: ListenerId?
    private var didClose = false

    internal var isClosed: Bool { lifecycle.isClosed }
    internal var hasMountedRenderer: Bool { nativeRenderer != nil }

    /// Creates a hosted desktop window containing `root`.
    ///
    /// Returns `nil` if the underlying `NativeAPI.Window` or view backend
    /// could not be created.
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
      NativeAPIViewBackend.prepareApplication()
      guard let window = NativeAPI.Window.create() else { return nil }
      let options = CrossHostedWindowOptions(
        frameless: frameless,
        nonActivating: nonActivating,
        acceptsFirstMouse: acceptsFirstMouse,
        chromeStyle: chromeStyle
      )
      let style = options.chromeStyle
      let firstMouse = options.acceptsFirstMouse
      let clampedWidth = max(1, width)
      let clampedHeight = max(1, height)

      window.setTitle(title)
      window.setResizable(resizable)
      window.setMinimizable(minimizable)
      window.setMaximizable(maximizable)
      switch style {
      case .standard:
        break
      case .frameless:
        _ = window.setFrameless(true)
      case .hiddenTitlebar:
        window.setTitleBarStyle(.hidden)
      case .compactTitlebar:
        window.setTitleBarStyle(.compact)
      }
      if nonActivating {
        window.setNonActivating(true)
        window.setVisibleInTaskbar(false)
      }
      window.setContentSize(NativeAPI.Size(width: clampedWidth, height: clampedHeight))
      if minimumWidth > 0 || minimumHeight > 0 {
        window.setMinimumSize(
          NativeAPI.Size(width: max(0, minimumWidth), height: max(0, minimumHeight))
        )
      }
      if centered { window.center() }

      guard let backend = NativeAPIViewBackend(window: window) else {
        _ = window.close()
        window.dispose()
        return nil
      }

      let content = ContentModel(AnyView(root.id(UUID())))
      let initialSize = CrossSwiftUIRuntime.Size(width: clampedWidth, height: clampedHeight)
      self.content = content
      #if DEBUG
        self.lastSize = initialSize
      #endif
      self.nativeWindow = window
      self.chromeStyle = style
      self.acceptsFirstMouse = firstMouse
      self.nonActivating = nonActivating
      self.lifecycle = CrossHostedWindowLifecycle(
        options: options,
        initialFullScreen: window.isFullScreen,
        onHide: onHide
      )

      let nativeRenderer = NativeRenderer(
        backend: backend,
        root: AnyView(
          ContentView(model: content, window: window, acceptsFirstMouse: firstMouse)
        )
      )
      self.nativeAPIBackend = backend
      self.nativeRenderer = nativeRenderer
      backend.onResize = { [weak self, weak nativeRenderer] size in
        guard size.width > 1, size.height > 1 else { return }
        #if DEBUG
          self?.lastSize = size
        #else
          _ = self
        #endif
        nativeRenderer?.resize(to: size)
      }
      #if os(Windows)
        backend.onPreKeyDown = { [weak nativeRenderer] vk, modifiers in
          guard let press = win32KeyPress(forVK: vk, modifiers: modifiers) else {
            return false
          }
          return nativeRenderer?.dispatchKeyPress(press) ?? false
        }
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        backend.onPreKeyDown = { [weak nativeRenderer] rawKeyval, modifiers in
          let keyval = UInt32(truncatingIfNeeded: rawKeyval)
          guard let press = gtk4KeyPress(forKeyval: keyval, modifiers: modifiers) else {
            return false
          }
          return nativeRenderer?.dispatchKeyPress(press) ?? false
        }
      #endif
      nativeRenderer.resize(to: initialSize)
      nativeRenderer.mount()

      listener = window.addListener { [weak self] event in
        switch event {
        case .closeRequested, .blurred, .enteredFullScreen, .exitedFullScreen:
          MainActor.assumeIsolated {
            self?.handleWindowEvent(event)
          }
        default:
          break
        }
      }
      applicationListener = Application.shared.addListener { [weak self] event in
        guard case .exiting = event else { return }
        MainActor.assumeIsolated { self?.shutdown() }
      }
    }

    deinit {
      if let listener { _ = nativeWindow.removeListener(listener) }
      if let applicationListener { _ = Application.shared.removeListener(applicationListener) }
      if !didClose {
        _ = nativeWindow.close()
        nativeWindow.dispose()
      }
    }

    internal func handleWindowEvent(_ event: NativeAPI.WindowEvent) {
      switch event {
      case .closeRequested(_, let request):
        _ = request?.cancel()
        lifecycle.handleCloseRequested {
          self.nativeWindow.hide()
        }
      case .blurred:
        lifecycle.handleBlur()
      case .enteredFullScreen:
        lifecycle.handleFullScreenChanged(true, nativeFullScreen: nativeWindow.isFullScreen)
      case .exitedFullScreen:
        lifecycle.handleFullScreenChanged(false, nativeFullScreen: nativeWindow.isFullScreen)
      default:
        break
      }
    }

    internal func shutdown() {
      teardown(onApplicationExit: true)
    }

    private func teardown(onApplicationExit: Bool) {
      // Singletons retain tool windows past App.main. Release their renderers
      // while NativeAPI's handle table and the native window are still alive;
      // otherwise Windows focus callbacks can access partially destroyed views
      // during C++ static teardown.
      lifecycle.handleTeardown {
        self.didClose = true
        if let listener = self.listener {
          _ = self.nativeWindow.removeListener(listener)
          self.listener = nil
        }
        if let applicationListener = self.applicationListener {
          _ = Application.shared.removeListener(applicationListener)
          self.applicationListener = nil
        }
        self.nativeRenderer?.unmount()
        self.nativeRenderer = nil
        self.nativeAPIBackend = nil
        #if os(Windows)
          if onApplicationExit {
            NativeAPIViewBackend.destroyWindowOnExit(self.nativeWindow)
          } else {
            _ = self.nativeWindow.close()
          }
        #else
          _ = onApplicationExit
          _ = self.nativeWindow.close()
        #endif
        self.nativeWindow.dispose()
      }
    }

    /// Shows the hosted window (respecting `nonActivating` policy).
    public func show() {
      guard !lifecycle.isClosed else { return }
      if nativeWindow.isMinimized { nativeWindow.restore() }
      if nonActivating {
        nativeWindow.showInactive()
      } else {
        nativeWindow.show()
        nativeWindow.focus()
      }
      nativeAPIBackend?.syncSize()
      let shownSize = nativeWindow.contentSize
      if shownSize.width > 1, shownSize.height > 1 {
        let size = CrossSwiftUIRuntime.Size(width: shownSize.width, height: shownSize.height)
        #if DEBUG
          lastSize = size
        #endif
        nativeRenderer?.resize(to: size)
      }
    }

    /// Updates the window title and replaces the hosted SwiftUI root view in place,
    /// preserving the underlying native window, backend, and attached listeners.
    public func replaceContent<Content: CrossSwiftUIRuntime.View>(title: String, root: Content) {
      guard !lifecycle.isClosed else { return }
      nativeWindow.setTitle(title)
      content.content = AnyView(root.id(UUID()))
      nativeRenderer?.setNeedsRender()
    }

    /// Hides the hosted window without destroying it and invokes `onHide`.
    public func hide() {
      lifecycle.handleHide {
        self.nativeWindow.hide()
      }
    }

    /// Closes the underlying native window, unmounts its renderer, and disposes
    /// its `NativeAPI.Window` handle. Safe to call multiple times.
    public func close() {
      teardown(onApplicationExit: false)
    }

    /// Resizes the window's content area in logical points.
    public func resize(width: Double, height: Double) {
      guard !lifecycle.isClosed else { return }
      let w = max(1, width)
      let h = max(1, height)
      nativeWindow.setContentSize(NativeAPI.Size(width: w, height: h))
      let size = CrossSwiftUIRuntime.Size(width: w, height: h)
      #if DEBUG
        lastSize = size
      #endif
      nativeAPIBackend?.syncSize()
      nativeRenderer?.resize(to: size)
    }

    /// Moves the window's top-left corner in screen logical points.
    public func setPosition(x: Double, y: Double) {
      guard !lifecycle.isClosed else { return }
      nativeWindow.setPosition(NativeAPI.Point(x: x, y: y))
    }

    /// Sets whether this window floats above normal windows.
    public func setAlwaysOnTop(_ enabled: Bool) {
      guard !lifecycle.isClosed else { return }
      nativeWindow.setAlwaysOnTop(enabled)
    }

    /// Sets the accessibility title exposed for this window.
    public func setAccessibilityTitle(_ title: String) {
      guard !lifecycle.isClosed else { return }
      nativeWindow.setAccessibilityTitle(title)
    }

    /// Sets the accessibility identifier on the standard close button.
    public func setCloseButtonAccessibilityIdentifier(_ identifier: String) {
      guard !lifecycle.isClosed else { return }
      nativeWindow.setCloseButtonAccessibilityIdentifier(identifier)
    }

    /// Whether the window is currently visible on screen.
    public var isVisible: Bool {
      !lifecycle.isClosed && nativeWindow.isVisible
    }

    /// Whether the window is currently in native full-screen mode.
    public var isFullScreen: Bool {
      lifecycle.isFullScreen(nativeFullScreen: nativeWindow.isFullScreen)
    }

    /// Whether the window currently has an attached modal sheet.
    public var hasAttachedSheet: Bool {
      !lifecycle.isClosed && nativeWindow.hasAttachedSheet
    }

    #if DEBUG
      public func requestClose() {
        guard !lifecycle.isClosed else { return }
        _ = nativeWindow.close()
      }

      public func containsText(_ text: String) -> Bool {
        guard !lifecycle.isClosed else { return false }
        if let nativeRenderer {
          let nodes = nativeRenderer.encodeTreeDelta(forceFull: true).upserts
          if nodes.contains(where: { $0.props.text == text }) {
            return true
          }
        }
        func contains(_ node: Element) -> Bool {
          node.props.text == text || node.children.contains(where: contains)
        }
        let probe = Renderer(
          backend: FakeBackend(),
          root: AnyView(
            ContentView(model: content, window: nativeWindow, acceptsFirstMouse: acceptsFirstMouse)
          ),
          size: lastSize
        )
        probe.mount()
        return probe.tree.map(contains) ?? false
      }
    #endif
  }

  /// Alias matching `NativeAPI.HostedWindow` on Apple platforms.
  public typealias HostedWindow = CrossHostedWindow
#endif
