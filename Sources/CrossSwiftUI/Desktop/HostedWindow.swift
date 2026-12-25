#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
  import NativeAPI
  import Combine
  import CrossSwiftUIRuntime

  /// Hosts tool views in a separate window with the platform's standard title bar.
  /// Closing hides the window so its renderer and view state survive reopening.
  @MainActor
  public final class CrossHostedWindow {
    public enum ChromeStyle: Sendable {
      case standard
      case frameless
      case hiddenTitlebar
      case compactTitlebar
    }

    private let window: NativeAPI.Window
    public var nativeWindow: NativeAPI.Window { window }
    private let nonActivating: Bool
    public var onBlur: (@MainActor () -> Void)?
    private final class ContentModel: ObservableObject {
      @Published var content: AnyView
      init(_ content: AnyView) { self.content = content }
    }
    private struct ContentView: CrossSwiftUIRuntime.View {
      @ObservedObject var model: ContentModel
      var body: some CrossSwiftUIRuntime.View { model.content }
    }
    private let content: ContentModel
    #if DEBUG
      private var lastSize: CrossSwiftUIRuntime.Size
    #endif
    private var nativeRenderer: NativeRenderer?
    private var nativeAPIBackend: NativeAPIViewBackend?
    private var listener: ListenerId?
    private var applicationListener: ListenerId?

    public init?<Content: CrossSwiftUIRuntime.View>(
      title: String, width: Double, height: Double,
      minimumWidth: Double, minimumHeight: Double,
      resizable: Bool = true,
      minimizable: Bool = true,
      maximizable: Bool = true,
      centered: Bool = false,
      frameless: Bool = false,
      nonActivating: Bool = false,
      chromeStyle: ChromeStyle? = nil,
      root: Content, onHide: @escaping @MainActor () -> Void = {}
    ) {
      NativeAPIViewBackend.prepareApplication()
      guard let window = NativeAPI.Window.create() else { return nil }
      let style = chromeStyle ?? (frameless ? .frameless : .standard)
      window.setTitle(title)
      window.setResizable(resizable)
      window.setMinimizable(minimizable)
      window.setMaximizable(maximizable)
      switch style {
      case .standard:
        break
      case .frameless:
        _ = window.setFrameless(true)
      case .hiddenTitlebar, .compactTitlebar:
        window.setTitleBarStyle(.hidden)
      }
      if nonActivating {
        window.setNonActivating(true)
        window.setVisibleInTaskbar(false)
      }
      window.setContentSize(NativeAPI.Size(width: width, height: height))
      window.setMinimumSize(NativeAPI.Size(width: minimumWidth, height: minimumHeight))
      if centered { window.center() }

      let content = ContentModel(AnyView(root.id(UUID())))
      let initialSize = CrossSwiftUIRuntime.Size(width: width, height: height)
      self.content = content
      #if DEBUG
        self.lastSize = initialSize
      #endif
      self.window = window
      self.nonActivating = nonActivating

      guard let backend = NativeAPIViewBackend(window: window) else {
        return nil
      }
      let nativeRenderer = NativeRenderer(
        backend: backend,
        root: AnyView(ContentView(model: content)))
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
        case .closeRequested(_, let request):
          _ = request?.cancel()
          MainActor.assumeIsolated {
            self?.hide()
            onHide()
          }
        case .blurred:
          MainActor.assumeIsolated {
            self?.onBlur?()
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
      if let listener { _ = window.removeListener(listener) }
      if let applicationListener { _ = Application.shared.removeListener(applicationListener) }
    }

    private func shutdown() {
      // Singletons retain tool windows past App.main. Release their renderers
      // while NativeAPI's handle table and the native window are still alive;
      // otherwise Windows focus callbacks can access partially destroyed views
      // during C++ static teardown.
      if let listener { _ = window.removeListener(listener) }
      listener = nil
      nativeRenderer?.unmount()
      nativeRenderer = nil
      nativeAPIBackend = nil
      #if os(Windows)
        NativeAPIViewBackend.destroyWindowOnExit(window)
      #else
        _ = window.close()
      #endif
    }

    public func show() {
      if window.isMinimized { window.restore() }
      if nonActivating {
        window.showInactive()
      } else {
        window.show()
        window.focus()
      }
      nativeAPIBackend?.syncSize()
      let shownSize = window.contentSize
      if shownSize.width > 1, shownSize.height > 1 {
        let size = CrossSwiftUIRuntime.Size(width: shownSize.width, height: shownSize.height)
        #if DEBUG
          lastSize = size
        #endif
        nativeRenderer?.resize(to: size)
      }
    }

    public func replaceContent<Content: CrossSwiftUIRuntime.View>(title: String, root: Content) {
      window.setTitle(title)
      content.content = AnyView(root.id(UUID()))
      nativeRenderer?.setNeedsRender()
    }

    public func hide() {
      window.hide()
    }

    public func resize(width: Double, height: Double) {
      let w = max(1, width)
      let h = max(1, height)
      window.setContentSize(NativeAPI.Size(width: w, height: h))
      let size = CrossSwiftUIRuntime.Size(width: w, height: h)
      #if DEBUG
        lastSize = size
      #endif
      nativeAPIBackend?.syncSize()
      nativeRenderer?.resize(to: size)
    }

    public func setPosition(x: Double, y: Double) {
      window.setPosition(NativeAPI.Point(x: x, y: y))
    }

    public func setAlwaysOnTop(_ alwaysOnTop: Bool) {
      window.setAlwaysOnTop(alwaysOnTop)
    }

    public func setAccessibilityTitle(_ title: String) {
      window.setTitle(title)
    }

    public func setCloseButtonAccessibilityIdentifier(_ identifier: String) {
      _ = identifier
    }

    public var isVisible: Bool {
      window.isVisible
    }

    #if DEBUG
      public func requestClose() {
        _ = window.close()
      }

      public func containsText(_ text: String) -> Bool {
        func contains(_ node: Element) -> Bool {
          node.props.text == text || node.children.contains(where: contains)
        }
        let probe = Renderer(
          backend: FakeBackend(),
          root: AnyView(ContentView(model: content)),
          size: lastSize)
        probe.mount()
        return probe.tree.map(contains) ?? false
      }
    #endif
  }
#endif
