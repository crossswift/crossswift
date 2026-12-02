#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
  import Foundation
  import NativeAPI
  import Combine
  import SwiftUIRuntime

  /// Hosts tool views in a separate window with the platform's standard title bar.
  /// Closing hides the window so its renderer and view state survive reopening.
  @MainActor
  public final class CrossHostedWindow {
    private let window: NativeAPI.Window
    private final class ContentModel: ObservableObject {
      @Published var content: AnyView
      init(_ content: AnyView) { self.content = content }
    }
    private struct ContentView: SwiftUIRuntime.View {
      @ObservedObject var model: ContentModel
      var body: some SwiftUIRuntime.View { model.content }
    }
    private let content: ContentModel
    private let onHideCallback: @MainActor () -> Void
    private var lastSize: SwiftUIRuntime.Size
    private var renderer: Renderer?
    private var nativeRenderer: NativeRenderer?
    #if os(Windows)
      private var winuiBackend: WinUIBackend?
    #elseif os(Linux)
      private var gtk4Backend: GTK4Backend?
      private var gtk4Visible = false
    #endif
    private var listener: ListenerId?
    private var applicationListener: ListenerId?

    #if os(Linux)
      private static var prefersGTK4: Bool {
        let raw = ProcessInfo.processInfo.environment["CROSS_SWIFTUI_BACKEND"]?
          .trimmingCharacters(in: .whitespacesAndNewlines)
          .lowercased()
        switch raw {
        case "legacy", "gtk3", "cairo", "linux-drawing", "drawing":
          return false
        case "gtk4":
          return true
        default:
          return GTK4Backend.isAvailable
        }
      }
    #endif

    public init?<Content: SwiftUIRuntime.View>(
      title: String, width: Double, height: Double,
      minimumWidth: Double, minimumHeight: Double,
      resizable: Bool = true,
      minimizable: Bool = true,
      maximizable: Bool = true,
      centered: Bool = false,
      frameless: Bool = false,
      root: Content, onHide: @escaping @MainActor () -> Void = {}
    ) {
      #if os(Windows)
        WinUIBackend.prepareApplication()
      #endif
      guard let window = NativeAPI.Window.create() else { return nil }
      window.setTitle(title)
      window.setResizable(resizable)
      window.setMinimizable(minimizable)
      window.setMaximizable(maximizable)
      if frameless {
        _ = window.setFrameless(true)
      }
      window.setContentSize(NativeAPI.Size(width: width, height: height))
      window.setMinimumSize(NativeAPI.Size(width: minimumWidth, height: minimumHeight))
      if centered { window.center() }

      let content = ContentModel(AnyView(root.id(UUID())))
      let initialSize = SwiftUIRuntime.Size(width: width, height: height)
      self.content = content
      self.onHideCallback = onHide
      self.lastSize = initialSize
      self.window = window

      #if os(Windows)
        guard let backend = WinUIBackend(window: window) else {
          return nil
        }
        let nativeRenderer = NativeRenderer(
          backend: backend,
          root: AnyView(ContentView(model: content)))
        self.winuiBackend = backend
        self.nativeRenderer = nativeRenderer
        backend.onResize = { [weak self, weak nativeRenderer] size in
          guard size.width > 1, size.height > 1 else { return }
          self?.lastSize = size
          nativeRenderer?.resize(to: size)
        }
        nativeRenderer.resize(to: initialSize)
        nativeRenderer.mount()
      #else
        if Self.prefersGTK4,
          let gtk4Backend = GTK4Backend(
            window: window,
            title: title,
            size: initialSize,
            frameless: frameless
          )
        {
          let nativeRenderer = NativeRenderer(
            backend: gtk4Backend,
            root: AnyView(ContentView(model: content)))
          self.gtk4Backend = gtk4Backend
          self.nativeRenderer = nativeRenderer
          gtk4Backend.onResize = { [weak self, weak nativeRenderer] size in
            guard size.width > 1, size.height > 1 else { return }
            self?.lastSize = size
            nativeRenderer?.resize(to: size)
          }
          gtk4Backend.onClose = { [weak self] in
            self?.hide()
            onHide()
          }
          nativeRenderer.resize(to: initialSize)
          nativeRenderer.mount()
        } else {
          guard let backend = LinuxDrawingBackend(window: window) else { return nil }
          let layout = LayoutEngine(textMeasurer: backend.measureText)
          let renderer = Renderer(
            backend: backend, root: AnyView(ContentView(model: content)),
            size: initialSize,
            layoutEngine: layout)
          self.renderer = renderer
          backend.onResize = { [weak self, weak renderer] size in
            guard size.width > 1, size.height > 1 else { return }
            self?.lastSize = size
            renderer?.resize(to: size)
          }
          backend.inputHandler = { [weak renderer] id, event, point, value, modifiers, text in
            renderer?.input(
              id: id, event: event, point: point, value: value, modifiers: modifiers,
              text: text, updatesPressedState: true) ?? false
          }
          backend.interactionHandler = { [weak renderer] id, interaction in
            renderer?.interact(id, interaction)
          }
          renderer.mount()
        }
      #endif

      listener = window.addListener { [weak self] event in
        guard case .closeRequested(_, let request) = event else { return }
        _ = request?.cancel()
        MainActor.assumeIsolated {
          self?.hide()
          onHide()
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
      #if os(Windows)
        winuiBackend = nil
      #elseif os(Linux)
        gtk4Backend?.hide()
        gtk4Backend = nil
        gtk4Visible = false
      #endif
      renderer = nil
      _ = window.close()
    }

    public func show() {
      #if os(Linux)
        if let gtk4Backend {
          gtk4Backend.show()
          gtk4Visible = true
          return
        }
      #endif
      if window.isMinimized { window.restore() }
      window.show()
      window.focus()
      #if os(Windows)
        winuiBackend?.syncSize()
        let shownSize = window.contentSize
        if shownSize.width > 1, shownSize.height > 1 {
          let size = SwiftUIRuntime.Size(width: shownSize.width, height: shownSize.height)
          lastSize = size
          nativeRenderer?.resize(to: size)
        }
      #endif
    }

    public func replaceContent<Content: SwiftUIRuntime.View>(title: String, root: Content) {
      #if os(Linux)
        gtk4Backend?.setTitle(title)
      #endif
      window.setTitle(title)
      content.content = AnyView(root.id(UUID()))
      nativeRenderer?.setNeedsRender()
    }

    public func hide() {
      #if os(Linux)
        if let gtk4Backend {
          gtk4Backend.hide()
          gtk4Visible = false
          return
        }
      #endif
      window.hide()
    }

    #if DEBUG
      public var isVisible: Bool {
        #if os(Linux)
          if gtk4Backend != nil { return gtk4Visible }
        #endif
        return window.isVisible
      }

      public func requestClose() {
        #if os(Linux)
          if gtk4Backend != nil {
            hide()
            onHideCallback()
            return
          }
        #endif
        _ = window.close()
      }

      public func containsText(_ text: String) -> Bool {
        func contains(_ node: Element) -> Bool {
          node.props.text == text || node.children.contains(where: contains)
        }
        if let tree = renderer?.tree {
          return contains(tree)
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
