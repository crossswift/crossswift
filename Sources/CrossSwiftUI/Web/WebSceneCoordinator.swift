import CrossSwiftUIRuntime
import JavaScriptKit
#if NATIVEAPI_WASI_WEB
  import NativeAPI

  private struct NativeWindowKey: EnvironmentKey {
    static let defaultValue: NativeAPI.Window? = nil
  }

  extension EnvironmentValues {
    public var nativeWindow: NativeAPI.Window? {
      get { self[NativeWindowKey.self] }
      set { self[NativeWindowKey.self] = newValue }
    }
  }
#endif

/// Each mounted scene owns its renderer, DOM subscriptions and state root.
/// Frame identity and focus stay with the NativeAPI host.
@MainActor
final class WebSceneCoordinator {
  @MainActor
  final class MountedWindow {
    let sceneID: String?
    let backend: WebBackend
    let renderer: Renderer
    #if NATIVEAPI_WASI_WEB
      var window: NativeAPI.Window?
      var closeListener: NativeAPI.ListenerId?
    #endif

    init(sceneID: String?, backend: WebBackend, root: AnyView) {
      self.sceneID = sceneID
      self.backend = backend
      renderer = Renderer(
        backend: backend, root: root, size: backend.size,
        layoutEngine: LayoutEngine(leafMeasurer: backend.leafMeasurer)
      )
      renderer.usesCustomScrollIndicators = false
    }

    func disconnect() {
      #if NATIVEAPI_WASI_WEB
        if let closeListener { _ = window?.removeListener(closeListener) }
        closeListener = nil
      #endif
      renderer.unmount()
      backend.disconnect()
    }
  }

  private let scenes: [any _WindowScene]
  private let document: JSObject
  private let desktop: JSObject
  private var windows: [UInt32: MountedWindow] = [:]
  private var stopped = false
  private(set) weak var primary: MountedWindow?

  init(scenes: [any _WindowScene], document: JSObject, desktop: JSObject) {
    self.scenes = scenes
    self.document = document
    self.desktop = desktop
  }

  private var presentation: JSObject? { JSObject.global.__crossSwiftUIPresentation.object }

  func start() {
    let initialID = presentation?.initialWindow.string
    guard let scene = resolveWindowScene(in: scenes, id: initialID, value: nil) else {
      fatalError("CrossSwiftUI requires a window scene")
    }
    if presentation?.embedded.boolean != true {
      if !scene._windowTitle.isEmpty {
        document.title = .string(scene._windowTitle)
      } else if (document.title.string ?? "").isEmpty {
        document.title = .string("CrossSwiftUI")
      }
    }
    #if NATIVEAPI_WASI_WEB
      open(scene: scene, value: nil, primary: true)
    #else
      let backend = WebBackend(document: document, host: desktop)
      let main = MountedWindow(sceneID: scene._windowID, backend: backend, root: scene._makeRootView())
      mount(main, key: 0, primary: true)
    #endif
  }

  private func mount(_ item: MountedWindow, key: UInt32, primary: Bool) {
    windows[key] = item
    if primary { self.primary = item }
    item.backend.environment.openURL = OpenURLAction { url in
      _ = JSObject.global.window.object?.open!(url.absoluteString, "_blank", "noopener")
      return .handled
    }
    item.backend.connect(item.renderer)
    item.renderer.mount()
  }

  #if NATIVEAPI_WASI_WEB
    private func open(scene: any _WindowScene, value: Any?, primary: Bool = false) {
      guard !stopped else { return }
      if scene._isSingleInstanceWindow, let id = scene._windowID,
        let existing = windows.values.first(where: { $0.sceneID == id && $0.window?.id != 0 })
      {
        existing.window?.show()
        return
      }

      guard let host = JSObject.global.__crossSwiftUIWindowHost.object,
        let window = NativeAPI.Window.create(), window.id != 0
      else { fatalError("The WASI window host must be attached before Swift main") }
      let key = window.id
      guard let content = host.content!(Double(key)).object else {
        _ = window.close()
        return
      }
      let title = scene._windowTitle.isEmpty ? (document.title.string ?? "") : scene._windowTitle
      window.setTitle(title)
      if primary && presentation?.floating.boolean != true {
        _ = window.setFrameless(true)
        window.setAlwaysOnBottom(true)
        window.maximize()
      } else {
        #if CROSS_SWIFTUI_DEFAULT_IOS27
          let defaultAppearance: CrossSwiftUIAppearance = .iOS27
        #else
          let defaultAppearance: CrossSwiftUIAppearance = .macOS27
        #endif
        let overrideEnv: [String: String] = presentation?.appearance.string.map {
          [CrossSwiftUIAppearance.environmentVariable: $0]
        } ?? [:]
        let appearance = CrossSwiftUIAppearance.resolve(
          default: defaultAppearance,
          environment: overrideEnv
        )
        let (size, hidesTitleBar) = scene.desktopPresentation(for: appearance)
        if hidesTitleBar { window.setTitleBarStyle(.hidden) }
        let width = desktop.clientWidth.number ?? size.width
        let height = (desktop.clientHeight.number ?? size.height) - window.frameInsets.top
        window.setContentSize(NativeAPI.Size(
          width: min(size.width, max(1, width)), height: min(size.height, max(1, height))))
        window.center()
        // Leave a strip of the preceding title bar exposed when opening
        // multiple documents of the same size.
        let bounds = window.bounds
        let siblings = windows.values.filter { $0 !== self.primary && $0.sceneID == scene._windowID }
        let offset = min(Double(siblings.count % 6) * 28, bounds.x, bounds.y)
        if offset > 0 {
          window.setPosition(NativeAPI.Point(x: bounds.x + offset, y: bounds.y + offset))
        }
      }
      // Read clientWidth and clientHeight only once the frame participates in layout.
      window.show()
      let backend = WebBackend(document: document, host: content, windowID: key)
      backend.environment.nativeWindow = window
      backend.environment.openWindow = OpenWindowAction { [weak self] id, value in
        guard let self, let target = resolveWindowScene(in: self.scenes, id: id, value: value)
        else { return }
        self.open(scene: target, value: value)
      }
      backend.environment.dismissWindow = DismissWindowAction { [weak self] id in
        self?.dismiss(id: id, source: key)
      }
      let root = value.flatMap { scene._makeRootView(for: $0) } ?? scene._makeRootView()
      let item = MountedWindow(sceneID: scene._windowID, backend: backend, root: root)
      item.window = window
      item.closeListener = window.addListener { [weak self] event in
        guard case .closed = event else { return }
        // Complete the current event and render transaction before unmounting.
        Task { @MainActor in
          guard let self, !self.stopped else { return }
          self.windows.removeValue(forKey: key)?.disconnect()
          if self.windows.isEmpty { _ = self.presentation?.onEmpty.function?() }
        }
      }
      mount(item, key: key, primary: primary)
    }

    private func dismiss(id: String?, source: UInt32) {
      guard !stopped, let sender = windows[source] else { return }
      if let id, sender.sceneID != id {
        // Match the topmost instance, including a minimized named window.
        let target = NativeAPI.WindowManager.shared.getAll().last { windows[$0.id]?.sceneID == id }
        _ = target?.close()
      } else {
        _ = sender.window?.close()
      }
    }
  #endif

  func openWindow(id: String) -> Bool {
    #if NATIVEAPI_WASI_WEB
      guard !stopped, let scene = resolveWindowScene(in: scenes, id: id, value: nil) else { return false }
      open(scene: scene, value: nil, primary: false)
      return true
    #else
      return false
    #endif
  }

  func reloadResources() {
    for item in windows.values {
      item.renderer.reloadResources()
      item.renderer.renderIfNeeded()
    }
  }

  func stop() {
    stopped = true
    let remaining = windows
    windows.removeAll()
    for item in remaining.values { item.disconnect() }
  }
}
