#if !CROSS_SWIFTUI_ESSENTIALS
  import CrossAppKit
  import CrossUIKit
#endif
#if CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
import NativeAPI
import Observation
import CrossSwiftUIRuntime

#if os(Linux) && !CROSS_SWIFTUI_HARMONY
  import Glibc
#endif

/// Collects `.commands { ... }` providers attached anywhere in the scene hierarchy.
@MainActor
private func collectCommandSections(_ scene: any Scene) -> [_ResolvedCommandSection] {
  var result: [_ResolvedCommandSection] = []
  if let provider = scene as? any _CommandsProvidingScene {
    result.append(contentsOf: provider._makeCommandSections())
    result.append(contentsOf: collectCommandSections(provider._baseScene))
    return result
  }
  if let composite = scene as? any _CompositeScene {
    for child in composite._childScenes {
      result.append(contentsOf: collectCommandSections(child))
    }
    return result
  }
  let body = scene.body
  if !(body is EmptyScene) {
    result.append(contentsOf: collectCommandSections(body))
  }
  return result
}

@MainActor
private func evaluateDetachedTree(_ root: AnyView) -> Element? {
  let renderer = Renderer(
    backend: _HeadlessRenderBackend(),
    root: root,
    size: CrossSwiftUIRuntime.Size(width: 240, height: 400)
  )
  renderer.mount()
  return renderer.tree
}

@MainActor
private func findFirstImagePath(in node: Element?) -> String? {
  guard let node else { return nil }
  if node.kind == .image && !node.props.imagePath.isEmpty {
    return node.props.imagePath
  }
  for child in node.children {
    if let p = findFirstImagePath(in: child) { return p }
  }
  return nil
}

@MainActor
private func findFirstText(in node: Element?) -> String {
  guard let node else { return "" }
  if node.kind == .text && !node.props.text.isEmpty { return node.props.text }
  if !node.props.accessibilityLabel.isEmpty { return node.props.accessibilityLabel }
  for child in node.children {
    let t = findFirstText(in: child)
    if !t.isEmpty { return t }
  }
  return ""
}

#if !CROSS_SWIFTUI_ESSENTIALS
@MainActor
private func populateMenu(_ menu: NSMenu, from content: AnyView) {
  guard let tree = evaluateDetachedTree(content) else { return }
  func walk(_ node: Element) {
    if node.kind == .button || node.kind == .styledButton {
      #if CROSS_SWIFTUI_HARMONY
        guard node.props.enabled else { return }
      #endif
      let title = !node.props.text.isEmpty ? node.props.text : findFirstText(in: node)
      #if CROSS_SWIFTUI_HARMONY
        let keyEq = ""
      #else
        let keyEq = node.props.keyboardShortcut.map { String($0.key.character) } ?? ""
      #endif
      let mi = NSMenuItem(title: title, action: nil, keyEquivalent: keyEq)
      mi.isEnabled = node.props.enabled
      if let act = node.action {
        mi.actionClosure = act
      }
      menu.addItem(mi)
      return
    }
    if node.props.accessibilityIdentifier == "SwiftUI.Divider" {
      menu.addItem(.separator())
      return
    }
    for child in node.children {
      walk(child)
    }
  }
  walk(tree)
}
#endif

/// Manages primary and secondary desktop windows (`WindowGroup`, `Window`, `Settings`)
/// and provides `@Environment(\.openWindow)` / `@Environment(\.dismissWindow)`.
@MainActor
private final class DesktopSceneCoordinator {
  final class ManagedWindow {
    let id: String
    let window: NativeAPI.Window
    let nativeRenderer: NativeRenderer
    let retainBackend: AnyObject
    var closeListener: ListenerId?

    init(
      id: String,
      window: NativeAPI.Window,
      nativeRenderer: NativeRenderer,
      backend: AnyObject
    ) {
      self.id = id
      self.window = window
      self.nativeRenderer = nativeRenderer
      self.retainBackend = backend
    }
  }

  private let windowScenes: [any _WindowScene]
  private var openWindows: [String: ManagedWindow] = [:]
  private var instanceCounter = 0

  init(windowScenes: [any _WindowScene]) {
    self.windowScenes = windowScenes
  }

  #if os(Windows)
    func destroyWindowsOnExit() {
      for managed in openWindows.values {
        NativeAPIViewBackend.destroyWindowOnExit(managed.window)
      }
    }
  #endif

  func open(id: String?, value: Any?) {
    let scene: (any _WindowScene)?
    if let id {
      scene = windowScenes.first(where: { $0._windowID == id })
    } else {
      scene = windowScenes.first(where: { $0._opensAtLaunch }) ?? windowScenes.first
    }
    guard let scene else { return }

    let instanceKey: String
    if scene._isSingleInstanceWindow, let wid = scene._windowID {
      instanceKey = wid
      if let existing = openWindows[instanceKey] {
        existing.window.show()
        existing.window.focus()
        return
      }
    } else {
      instanceCounter += 1
      instanceKey = "\(scene._windowID ?? "window")-\(instanceCounter)"
    }

    let rootView = value.flatMap { scene._makeRootView(for: $0) } ?? scene._makeRootView()
    _ = createAndMountWindow(scene: scene, key: instanceKey, rootView: rootView)
  }

  func dismiss(id: String?, fallbackKey: String) {
    let key = id ?? fallbackKey
    if let managed = openWindows.removeValue(forKey: key) {
      if let listener = managed.closeListener {
        _ = managed.window.removeListener(listener)
      }
      _ = managed.window.close()
    } else if let id, let match = openWindows.first(where: { $0.key == id || $0.key.hasPrefix("\(id)-") }) {
      openWindows.removeValue(forKey: match.key)
      if let listener = match.value.closeListener {
        _ = match.value.window.removeListener(listener)
      }
      _ = match.value.window.close()
    }
  }

  private static func defaultWindowTitle() -> String {
    if let displayName = (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
      ?? (Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String),
      !displayName.isEmpty
    {
      return displayName
    }
    if let bundleName = (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
      ?? (Bundle.main.infoDictionary?["CFBundleName"] as? String),
      !bundleName.isEmpty
    {
      return bundleName
    }
    let rawProcessName = ProcessInfo.processInfo.processName
    let stripped =
      rawProcessName.lowercased().hasSuffix(".exe")
      ? String(rawProcessName.dropLast(4))
      : rawProcessName
    return stripped.isEmpty ? "CrossSwiftUI" : stripped
  }

  @discardableResult
  func createAndMountWindow(
    scene: any _WindowScene,
    key: String,
    rootView: AnyView
  ) -> ManagedWindow {
    guard let window = NativeAPI.Window.create() else {
      fatalError("nativeapi failed to create a window")
    }

    let title = scene._windowTitle
    let windowTitle = title.isEmpty ? Self.defaultWindowTitle() : title
    window.setTitle(windowTitle)

    var initialWidth = scene._defaultSize.width
    var initialHeight = scene._defaultSize.height
    let position = window.position
    let display =
      NativeAPI.DisplayManager.shared.getAll().first {
        let area = $0.workArea
        return position.x >= area.x && position.x < area.x + area.width
          && position.y >= area.y && position.y < area.y + area.height
      } ?? NativeAPI.DisplayManager.shared.getPrimary()
    if let display {
      let available = display.workArea
      if available.width > 0 && available.height > 0 {
        initialWidth = min(initialWidth, max(1, available.width - 32))
        #if os(Linux)
          // Wayland compositors (e.g. Hyprland + Waybar) often report full output
          // height as workArea and GTK 4 CSD adds a ~46px header bar; reserve extra
          // vertical slack so the window opens fully below top panels on 800px screens.
          initialHeight = min(initialHeight, max(1, available.height - 120))
        #else
          initialHeight = min(initialHeight, max(1, available.height - 80))
        #endif
      }
    }
    window.setContentSize(NativeAPI.Size(width: initialWidth, height: initialHeight))
    window.center()

    let openAction = OpenWindowAction { [weak self] targetID, targetValue in
      self?.open(id: targetID, value: targetValue)
    }
    let dismissAction = DismissWindowAction { [weak self] targetID in
      self?.dismiss(id: targetID, fallbackKey: key)
    }

    let hidesTitleBar = scene._hidesTitleBar
    if hidesTitleBar {
      window.setTitleBarStyle(.hidden)
    }
    guard let nativeBackend = NativeAPIViewBackend(window: window) else {
      fatalError("NativeAPIViewBackend failed to initialize for window content view.")
    }
    nativeBackend.environmentTransform = { env in
      // GTK already allocates its header bar within the requested surface.
      // Win32 supplies a client rectangle below the system title bar.
      #if os(Windows)
        if !hidesTitleBar { env.desktopWindowTitle = windowTitle }
      #endif
      env.openWindow = openAction
      env.dismissWindow = dismissAction
    }
    let nativeRenderer = NativeRenderer(
      backend: nativeBackend,
      root: rootView
    )
    nativeBackend.onWindowEnvironmentChanged = { [weak nativeRenderer] in
      nativeRenderer?.setNeedsRender()
    }
    nativeBackend.onResize = { [weak nativeRenderer] size in
      nativeRenderer?.resize(to: size)
    }
    #if os(Windows)
      nativeBackend.onPreKeyDown = { [weak nativeRenderer] vk, modifiers in
        guard let press = win32KeyPress(forVK: vk, modifiers: modifiers) else {
          return false
        }
        return nativeRenderer?.dispatchKeyPress(press) ?? false
      }
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      nativeBackend.onPreKeyDown = { [weak nativeRenderer] rawKeyval, modifiers in
        let keyval = UInt32(truncatingIfNeeded: rawKeyval)
        guard let press = gtk4KeyPress(forKeyval: keyval, modifiers: modifiers) else {
          return false
        }
        return nativeRenderer?.dispatchKeyPress(press) ?? false
      }
    #endif
    nativeRenderer.resize(to: CrossSwiftUIRuntime.Size(width: initialWidth, height: initialHeight))
    nativeRenderer.mount()
    window.show()
    nativeBackend.syncSize()
    let shownSize = window.contentSize
    if shownSize.width > 0 && shownSize.height > 0 {
      nativeRenderer.resize(
        to: CrossSwiftUIRuntime.Size(width: shownSize.width, height: shownSize.height)
      )
    }
    let managed = ManagedWindow(
      id: key,
      window: window,
      nativeRenderer: nativeRenderer,
      backend: nativeBackend
    )
    managed.closeListener = window.addListener { [weak self, weak nativeRenderer] event in
      if case .closed = event {
        Task { @MainActor in
          nativeRenderer?.unmount()
          self?.openWindows.removeValue(forKey: key)
          #if os(Linux)
            if self?.openWindows.isEmpty == true {
              NativeAPI.Application.shared.quit(0)
            }
          #endif
        }
      }
    }
    openWindows[key] = managed
    return managed
  }
}

#if !CROSS_SWIFTUI_ESSENTIALS
/// Installs `.commands { ... }` sections into `NSApplication.shared.mainMenu`.
@MainActor
private func installMainMenuCommands(
  sections: [_ResolvedCommandSection],
  coordinator: DesktopSceneCoordinator,
  hasSettingsScene: Bool
) {
  guard !sections.isEmpty || hasSettingsScene else { return }
  let mainMenu = NSApplication.shared.mainMenu ?? NSMenu(title: "MainMenu")
  var submenusByTitle: [String: NSMenu] = [:]

  func submenu(titled title: String) -> NSMenu {
    if let existing = submenusByTitle[title] { return existing }
    let menu = NSMenu(title: title)
    let topItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    topItem.submenu = menu
    mainMenu.addItem(topItem)
    submenusByTitle[title] = menu
    return menu
  }

  if hasSettingsScene {
    let appMenu = submenu(titled: "App")
    let settingsItem = NSMenuItem(title: "Settings…", action: nil, keyEquivalent: ",")
    settingsItem.actionClosure = { [weak coordinator] in
      coordinator?.open(id: Settings<EmptyView>.windowID, value: nil)
    }
    appMenu.addItem(settingsItem)
  }

  for section in sections {
    let menu = submenu(titled: section.title)
    if !menu.items.isEmpty {
      menu.addItem(.separator())
    }
    populateMenu(menu, from: section.content())
  }
  NSApplication.shared.mainMenu = mainMenu
}

/// Hosts a SwiftUI `MenuBarExtra` scene on a `CrossAppKit.NSStatusItem` (`NativeAPI.TrayIcon`).
@MainActor
private final class MenuBarExtraHost<A: App>: NSMenuDelegate {
  private let app: A
  private let index: Int
  private var statusItem: NSStatusItem?
  private var popoverPanel: NSPanel?

  init(app: A, index: Int) {
    self.app = app
    self.index = index
    refresh()
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    guard let extra = currentExtra() else { return }
    menu.removeAllItems()
    populateMenu(menu, from: extra._makeContentView())
  }

  private func currentExtra() -> (any _MenuBarExtraScene)? {
    let scenes = flattenScenes(app.body).compactMap { $0 as? any _MenuBarExtraScene }
    guard index < scenes.count else { return nil }
    return scenes[index]
  }

  private func togglePopoverWindow(for extra: any _MenuBarExtraScene) {
    if let panel = popoverPanel, panel.isVisible {
      panel.orderOut(nil)
      return
    }
    let hosting = NSHostingView(rootView: extra._makeContentView())
    let intrinsic = hosting.intrinsicContentSize
    let width = max(240, min(520, intrinsic.width > 10 ? Double(intrinsic.width) : 320))
    let height = max(140, min(640, intrinsic.height > 10 ? Double(intrinsic.height) : 280))
    let panel = popoverPanel ?? NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: width, height: height),
      styleMask: [.titled, .closable, .utilityWindow],
      backing: .buffered,
      defer: false
    )
    panel.title = extra._title
    panel.level = .floating
    panel.contentView = hosting
    panel.setContentSize(NSSize(width: width, height: height))
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    popoverPanel = panel
  }

  func refresh() {
    var inserted = true
    var extraSnapshot: (any _MenuBarExtraScene)?
    withObservationTracking {
      if let extra = currentExtra() {
        extraSnapshot = extra
        inserted = extra._isInserted?.wrappedValue ?? true
      } else {
        inserted = false
      }
    } onChange: { [weak self] in
      Task { @MainActor in
        self?.refresh()
      }
    }

    guard inserted, let extra = extraSnapshot else {
      statusItem?.isVisible = false
      popoverPanel?.orderOut(nil)
      return
    }

    if statusItem == nil {
      statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    }
    guard let item = statusItem else { return }

    if extra._style == .window {
      item.menu = nil
      item.onLeftClick = { [weak self] in
        guard let self, let latest = self.currentExtra() else { return }
        self.togglePopoverWindow(for: latest)
      }
    } else {
      item.onLeftClick = nil
      let menu = NSMenu(title: extra._title)
      menu.delegate = self
      populateMenu(menu, from: extra._makeContentView())
      item.menu = menu
    }

    // Evaluate label view to extract icon or text
    let labelTree = evaluateDetachedTree(extra._makeLabelView())
    let labelText = findFirstText(in: labelTree)
    if !labelText.isEmpty {
      item.button?.title = labelText
    } else if !extra._title.isEmpty {
      item.button?.toolTip = extra._title
    }
    if let imgPath = findFirstImagePath(in: labelTree), !imgPath.isEmpty {
      if imgPath.hasPrefix("sf://") {
        let sym = String(imgPath.dropFirst(5))
        if let nsImg = NSImage(systemSymbolName: sym, accessibilityDescription: nil) {
          item.button?.image = nsImg
        }
      } else if let nsImg = NSImage(contentsOfFile: imgPath) {
        item.button?.image = nsImg
      }
    }
    item.isVisible = true
    item.syncButtonAppearance()
  }
}
#else
nonisolated(unsafe) private var didInstallEssentialsResolvers = false

internal func installAssetResolversOnce() {
  guard !didInstallEssentialsResolvers else { return }
  didInstallEssentialsResolvers = true
  #if !os(macOS)
    let fm = FileManager.default
    let exeDir = URL(fileURLWithPath: CommandLine.arguments.first ?? ".").deletingLastPathComponent()
    let resDir = exeDir.appendingPathComponent("Resources", isDirectory: true)
    let xcstrings = resDir.appendingPathComponent("Localizable.xcstrings")
    if fm.fileExists(atPath: xcstrings.path) {
      _ = XCStringsCatalog.shared.load(from: xcstrings)
    }
    let previous = CrossSwiftUIRuntime.Image.assetPathResolver
    CrossSwiftUIRuntime.Image.assetPathResolver = { name, bundle in
      let exts = ["", ".png", ".svg", ".pdf", ".jpg", ".jpeg"]
      for root in [resDir, exeDir] {
        for ext in exts {
          let candidate = root.appendingPathComponent("\(name)\(ext)")
          if fm.fileExists(atPath: candidate.path) {
            return candidate.path
          }
        }
      }
      return previous?(name, bundle)
    }
  #endif
  _ = VectorImage.hasSymbol("circle")
}
#endif

#if CROSS_SWIFTUI_HARMONY
  @MainActor private var retainedHarmonyApps: [Any] = []
#endif

@MainActor
public func runApp<A: App>(_ app: A) {
  installAssetResolversOnce()
  #if !CROSS_SWIFTUI_ESSENTIALS
    NSApplication.shared.ensureSingleInstance()
  #endif

  #if CROSS_SWIFTUI_HARMONY
    retainedHarmonyApps.append(app)
    for child in Mirror(reflecting: app).children {
      if let provider = child.value as? any _ApplicationDelegateProvider {
        provider._installDelegate()
      }
    }
    let rootScene = app.body
    let scenes = flattenScenes(rootScene)
    let allWindowScenes = scenes.compactMap { $0 as? any _WindowScene }
    let primaryWindowScene = allWindowScenes.first(where: { $0._opensAtLaunch }) ?? allWindowScenes.first
    #if !CROSS_SWIFTUI_ESSENTIALS
      NSApplication.shared.finishLaunching()
      UIApplication.shared._notifyFinishLaunchingFromSwiftUI()
      let menuExtras = scenes.compactMap { $0 as? any _MenuBarExtraScene }
      for idx in menuExtras.indices {
        retainedHarmonyApps.append(MenuBarExtraHost(app: app, index: idx))
      }
    #endif
    if let windowScene = primaryWindowScene, windowScene._opensAtLaunch {
      HarmonyHost.mountRootView(windowScene._makeRootView())
    }
    return
  #else
  let rootScene = app.body
  let scenes = flattenScenes(rootScene)
  let allWindowScenes = scenes.compactMap { $0 as? any _WindowScene }
  let primaryWindowScene = allWindowScenes.first(where: { $0._opensAtLaunch }) ?? allWindowScenes.first
  #if os(Windows)
    if let identifier = primaryWindowScene?._applicationIdentifier {
      NativeAPIViewBackend.setApplicationIdentifier(identifier)
    }
  #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
    #if CROSS_SWIFTUI_ESSENTIALS
      exportLinuxApplicationIDIfNeeded(explicitID: primaryWindowScene?._applicationIdentifier)
    #else
      exportLinuxApplicationIDIfNeeded(
        explicitID: primaryWindowScene?._applicationIdentifier
          ?? NSRunningApplication.current.bundleIdentifier
      )
    #endif
  #endif

  let application = NativeAPI.Application.shared
  _ = application.isRunning()

  #if !CROSS_SWIFTUI_ESSENTIALS
    // Install @NSApplicationDelegateAdaptor if present on `app`
    for child in Mirror(reflecting: app).children {
      if let provider = child.value as? any _ApplicationDelegateProvider {
        provider._installDelegate()
      }
    }
  #endif

  let coordinator = DesktopSceneCoordinator(windowScenes: allWindowScenes)
  #if !CROSS_SWIFTUI_ESSENTIALS
    let commandSections = collectCommandSections(rootScene)
    let hasSettings = allWindowScenes.contains(where: { $0._windowID == Settings<EmptyView>.windowID })
    installMainMenuCommands(sections: commandSections, coordinator: coordinator, hasSettingsScene: hasSettings)

    let menuExtras = scenes.enumerated().compactMap { _, s in s as? any _MenuBarExtraScene }
    var menuHosts: [MenuBarExtraHost<A>] = []
    for idx in menuExtras.indices {
      menuHosts.append(MenuBarExtraHost(app: app, index: idx))
    }
  #endif

  if let windowScene = primaryWindowScene, windowScene._opensAtLaunch {
    let primaryKey = windowScene._windowID ?? "primary"
    let primary = coordinator.createAndMountWindow(
      scene: windowScene,
      key: primaryKey,
      rootView: windowScene._makeRootView()
    )
    #if !CROSS_SWIFTUI_ESSENTIALS
      NSApplication.shared._primarySceneWindow = primary.window
    #endif

    if CommandLine.arguments.contains("--smoke") {
      startSmokeTimer()
    }

    #if !CROSS_SWIFTUI_ESSENTIALS
      NSApplication.shared.finishLaunching()
      UIApplication.shared._notifyFinishLaunchingFromSwiftUI()
      withExtendedLifetime((coordinator, primary, menuHosts)) {
        _ = application.runWithWindow(primary.window)
        #if os(Windows)
          coordinator.destroyWindowsOnExit()
        #endif
      }
      UIApplication.shared._notifyWillTerminate()
    #else
      withExtendedLifetime((coordinator, primary)) {
        _ = application.runWithWindow(primary.window)
        #if os(Windows)
          coordinator.destroyWindowsOnExit()
        #endif
      }
    #endif
    return
  }

  // Accessory / MenuBarExtra-only app: run via NSApplication.shared.run()
  if CommandLine.arguments.contains("--smoke") {
    startSmokeTimer()
  }
  #if !CROSS_SWIFTUI_ESSENTIALS
    UIApplication.shared._notifyFinishLaunchingFromSwiftUI()
    withExtendedLifetime((coordinator, menuHosts)) {
      NSApplication.shared.run()
      #if os(Windows)
        coordinator.destroyWindowsOnExit()
      #endif
    }
    UIApplication.shared._notifyWillTerminate()
  #else
    withExtendedLifetime(coordinator) {
      _ = application.run()
      #if os(Windows)
        coordinator.destroyWindowsOnExit()
      #endif
    }
  #endif
  #endif
}

#if os(Windows)
  internal func win32KeyPress(forVK vk: Int, modifiers: EventModifiers) -> KeyPress? {
    let key: KeyEquivalent
    let chars: String
    switch vk {
    case 0x0D: key = .return; chars = "\r"
    case 0x1B: key = .escape; chars = "\u{1B}"
    case 0x09: key = .tab; chars = "\t"
    case 0x20: key = .space; chars = " "
    case 0x08: key = .delete; chars = "\u{08}"
    case 0x2E: key = .deleteForward; chars = "\u{7F}"
    case 0x26: key = .upArrow; chars = "\u{F700}"
    case 0x28: key = .downArrow; chars = "\u{F701}"
    case 0x25: key = .leftArrow; chars = "\u{F702}"
    case 0x27: key = .rightArrow; chars = "\u{F703}"
    case 0x24: key = .home; chars = "\u{F729}"
    case 0x23: key = .end; chars = "\u{F72B}"
    case 0x21: key = .pageUp; chars = "\u{F72C}"
    case 0x22: key = .pageDown; chars = "\u{F72D}"
    case 0xBC: key = KeyEquivalent(","); chars = ","
    case 0xBE: key = KeyEquivalent("."); chars = "."
    case 0xBD: key = KeyEquivalent("-"); chars = "-"
    case 0xBB: key = KeyEquivalent("="); chars = "="
    case 0xDB: key = KeyEquivalent("["); chars = "["
    case 0xDD: key = KeyEquivalent("]"); chars = "]"
    case 0xDC: key = KeyEquivalent("\\"); chars = "\\"
    case 0xBA: key = KeyEquivalent(";"); chars = ";"
    case 0xDE: key = KeyEquivalent("'"); chars = "'"
    case 0xBF: key = KeyEquivalent("/"); chars = "/"
    case 0xC0: key = KeyEquivalent("`"); chars = "`"
    default:
      if vk >= 0x30 && vk <= 0x39, let scalar = UnicodeScalar(vk) {
        let s = String(scalar)
        guard let ch = s.first else { return nil }
        key = KeyEquivalent(ch)
        chars = s
      } else if vk >= 0x41 && vk <= 0x5A, let scalar = UnicodeScalar(vk + 0x20) {
        let s = String(scalar)
        guard let ch = s.first else { return nil }
        key = KeyEquivalent(ch)
        chars = modifiers.contains(.shift) ? s.uppercased() : s
      } else {
        return nil
      }
    }
    return KeyPress(key: key, characters: chars, modifiers: modifiers)
  }
#endif

#if os(Linux) && !CROSS_SWIFTUI_HARMONY
  internal func gtk4KeyPress(forKeyval keyval: UInt32, modifiers: EventModifiers) -> KeyPress? {
    let key: KeyEquivalent
    let chars: String
    switch keyval {
    case 0xFF0D, 0xFF8D: key = .return; chars = "\r"
    case 0xFF1B: key = .escape; chars = "\u{1B}"
    case 0xFF09, 0xFE20: key = .tab; chars = "\t"
    case 0x0020: key = .space; chars = " "
    case 0xFF08: key = .delete; chars = "\u{7F}"
    case 0xFFFF: key = .deleteForward; chars = "\u{F728}"
    case 0xFF52: key = .upArrow; chars = "\u{F700}"
    case 0xFF54: key = .downArrow; chars = "\u{F701}"
    case 0xFF51: key = .leftArrow; chars = "\u{F702}"
    case 0xFF53: key = .rightArrow; chars = "\u{F703}"
    case 0xFF50: key = .home; chars = "\u{F729}"
    case 0xFF57: key = .end; chars = "\u{F72B}"
    case 0xFF55: key = .pageUp; chars = "\u{F72C}"
    case 0xFF56: key = .pageDown; chars = "\u{F72D}"
    default:
      if keyval >= 0x20 && keyval <= 0x7E, let scalar = UnicodeScalar(keyval) {
        let s = String(scalar).lowercased()
        guard let ch = s.first else { return nil }
        key = KeyEquivalent(ch)
        chars = s
      } else {
        return nil
      }
    }
    return KeyPress(key: key, characters: chars, modifiers: modifiers)
  }

  internal func gtk4KeyvalToWin32VK(_ keyval: UInt32) -> Int {
    switch keyval {
    case 0xFF0D, 0xFF8D: return 0x0D
    case 0xFF1B: return 0x1B
    case 0xFF09, 0xFE20: return 0x09
    case 0x0020: return 0x20
    case 0xFF08: return 0x08
    case 0xFFFF: return 0x2E
    case 0xFF52: return 0x26
    case 0xFF54: return 0x28
    case 0xFF51: return 0x25
    case 0xFF53: return 0x27
    case 0xFF50: return 0x24
    case 0xFF57: return 0x23
    case 0xFF55: return 0x21
    case 0xFF56: return 0x22
    case 0x002C: return 0xBC
    case 0x002E: return 0xBE
    case 0x002D: return 0xBD
    case 0x003D: return 0xBB
    default:
      if keyval >= 0x30 && keyval <= 0x39 { return Int(keyval) }
      if keyval >= 0x41 && keyval <= 0x5A { return Int(keyval) }
      if keyval >= 0x61 && keyval <= 0x7A { return Int(keyval - 0x20) }
      return 0
    }
  }
#endif

private func startSmokeTimer() {
  #if CROSS_SWIFTUI_ESSENTIALS
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 3_000_000_000)
      NativeAPI.Application.shared.quit(0)
    }
  #else
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
      NativeAPI.Application.shared.quit(0)
    }
  #endif
}

#if os(Linux) && !CROSS_SWIFTUI_HARMONY
  private func exportLinuxApplicationIDIfNeeded(explicitID: String? = nil) {
    guard getenv("NATIVEAPI_APPLICATION_ID") == nil else { return }
    let bundleID =
      explicitID
      ?? Bundle.main.bundleIdentifier
      ?? (Bundle.main.infoDictionary?["CFBundleIdentifier"] as? String)
    let candidate: String
    if let bundleID, !bundleID.isEmpty, bundleID.contains(".") {
      candidate = bundleID
    } else {
      let raw = ProcessInfo.processInfo.processName
      let slug = String(raw.unicodeScalars.map {
        CharacterSet.alphanumerics.contains($0) ? Character($0) : "_"
      }).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
      candidate = "dev.crossswift.app.\(slug.isEmpty ? "main" : slug.lowercased())"
    }
    _ = setenv("NATIVEAPI_APPLICATION_ID", candidate, 1)
  }
#endif

extension App {
  /// The `@main` entry point. `SwiftUI` re-exports this extension, so an app
  /// only needs `import SwiftUI`.
  public static func main() {
    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      // Export NATIVEAPI_APPLICATION_ID before NSApplication.shared or Self()
      // can initialize NativeAPI.Application / GTK 4 so Wayland xdg_toplevel.app_id
      // matches the installed .desktop file for Dock/taskbar icon binding.
      exportLinuxApplicationIDIfNeeded()
    #endif
    installAssetResolversOnce()
    #if !CROSS_SWIFTUI_ESSENTIALS
      NSApplication.shared.ensureSingleInstance()
    #endif
    runApp(Self())
  }
}
