import JavaScriptEventLoop
import JavaScriptKit
import CrossSwiftUIRuntime

#if DEBUG && !CROSS_SWIFTUI_ZERO_FOUNDATION
  private struct HotReloadEnvelope: Codable {
    let version: Int
    let state: String
    let dom: DOMHotReloadState?
  }
#endif

@MainActor private var browserScenes: WebSceneCoordinator?
@MainActor private var hotReloadClosures: [JSClosure] = []
@MainActor private var isUnmounted = false

internal func readBrowserPreferredLanguages() -> [String] {
  var languages: [String] = []
  if let navigator = JSObject.global.navigator.object {
    if let langsObj = navigator.languages.object,
       let length = langsObj.length.number
    {
      for i in 0..<Int(length) {
        if let entry = langsObj[i].string, !entry.isEmpty, !languages.contains(entry) {
          languages.append(entry)
        }
      }
    }
    if let primary = navigator.language.string, !primary.isEmpty, !languages.contains(primary) {
      languages.insert(primary, at: 0)
    }
  }
  return languages
}

@MainActor private func installWebResources(
  manifest overrideManifest: JSObject? = nil,
  resetCatalog: Bool = false
) {
  let browserLanguages = readBrowserPreferredLanguages()
  if !browserLanguages.isEmpty {
    XCStringsCatalog.shared.systemLanguagesProvider = { browserLanguages }
    XCStringsCatalog.shared.preferredLanguage = browserLanguages[0]
    #if CROSS_SWIFTUI_ESSENTIALS || CROSS_SWIFTUI_ZERO_FOUNDATION
      Locale.hostPreferredLanguagesProvider = { browserLanguages }
    #endif
  }

  if let overrideManifest {
    JSObject.global.__crossSwiftUIResources = .object(overrideManifest)
  }

  if resetCatalog {
    XCStringsCatalog.shared.reset()
    BundleLocalizationResolver.shared.resetVirtualTables()
  }

  guard let manifest = overrideManifest ?? JSObject.global.__crossSwiftUIResources.object else {
    if resetCatalog {
      CrossSwiftUIRuntime.Image.assetPathResolver = nil
    }
    return
  }

  if let xcstrings = manifest.xcstrings.object,
     let length = xcstrings.length.number
  {
    for i in 0..<Int(length) {
      if let text = xcstrings[i].string {
        #if CROSS_SWIFTUI_ZERO_FOUNDATION
          let data = CrossSwiftUIRuntime.Data(text.utf8)
        #else
          let data = Data(text.utf8)
        #endif
        _ = XCStringsCatalog.shared.load(data: data, merge: true)
      }
    }
  }

  if let lprojObj = manifest.lproj.object,
     let objectCtor = JSObject.global.Object.object,
     let langKeys = objectCtor.keys!(lprojObj).object,
     let langCount = langKeys.length.number
  {
    for i in 0..<Int(langCount) {
      guard let lang = langKeys[i].string,
            !lang.isEmpty,
            let tablesObj = lprojObj[lang].object,
            let tableKeys = objectCtor.keys!(tablesObj).object,
            let tableCount = tableKeys.length.number
      else { continue }
      for j in 0..<Int(tableCount) {
        guard let tableName = tableKeys[j].string, !tableName.isEmpty else { continue }
        let tableVal = tablesObj[tableName]
        if let rawText = tableVal.string {
          let parsed = StringsFileParser.parse(text: rawText)
          BundleLocalizationResolver.shared.registerVirtualTable(
            parsed,
            tableName: tableName,
            language: lang
          )
          XCStringsCatalog.shared.loadStringsTable(parsed, tableName: tableName, language: lang)
        } else if let entriesObj = tableVal.object,
                  let entryKeys = objectCtor.keys!(entriesObj).object,
                  let entryCount = entryKeys.length.number
        {
          var dict: [String: String] = [:]
          dict.reserveCapacity(Int(entryCount))
          for k in 0..<Int(entryCount) {
            if let key = entryKeys[k].string, let val = entriesObj[key].string {
              dict[key] = val
            }
          }
          BundleLocalizationResolver.shared.registerVirtualTable(
            dict,
            tableName: tableName,
            language: lang
          )
          XCStringsCatalog.shared.loadStringsTable(dict, tableName: tableName, language: lang)
        }
      }
    }
  }

  if let imagesObj = manifest.images.object,
     let objectCtor = JSObject.global.Object.object,
     let keys = objectCtor.keys!(imagesObj).object,
     let length = keys.length.number
  {
    var exactMap: [String: String] = [:]
    var lowerMap: [String: String] = [:]
    for i in 0..<Int(length) {
      guard let key = keys[i].string, let value = imagesObj[key].string else { continue }
      exactMap[key] = value
      lowerMap[key.lowercased()] = value
    }
    if !exactMap.isEmpty {
      CrossSwiftUIRuntime.Image.assetPathResolver = { name, _ in
        exactMap[name] ?? lowerMap[name.lowercased()]
      }
    } else if resetCatalog {
      CrossSwiftUIRuntime.Image.assetPathResolver = nil
    }
  } else if resetCatalog {
    CrossSwiftUIRuntime.Image.assetPathResolver = nil
  }
}

@MainActor private func teardownBrowserApp() {
  guard !isUnmounted else { return }
  isUnmounted = true

  browserScenes?.stop()
  browserScenes = nil
  JSObject.global.__crossSwiftUIHotReload = .undefined
  hotReloadClosures.removeAll()
}

@MainActor private func installHotReloadBridge() {
  #if DEBUG && !CROSS_SWIFTUI_ZERO_FOUNDATION
    let exportState = JSClosure { _ in
      guard !isUnmounted else { return .string("") }
      guard let primary = browserScenes?.primary else { return .string("") }
      let swiftState = primary.renderer.exportHotReloadSnapshotJSON()
      let domState = primary.backend.captureDOMState()
      let envelope = HotReloadEnvelope(version: 1, state: swiftState, dom: domState)
      if let data = try? JSONEncoder().encode(envelope),
         let json = String(data: data, encoding: .utf8)
      {
        return .string(json)
      }
      return .string(swiftState)
    }
  #endif

  let unmount = JSClosure { _ in
    teardownBrowserApp()
    return .undefined
  }

  let reloadResources = JSClosure { args in
    guard !isUnmounted else { return .undefined }
    let manifest = args.first?.object
    installWebResources(manifest: manifest, resetCatalog: true)
    browserScenes?.reloadResources()
    return .undefined
  }

  let openWindow = JSClosure { args in
    guard let id = args.first?.string else { return .boolean(false) }
    return .boolean(browserScenes?.openWindow(id: id) == true)
  }
  #if DEBUG && !CROSS_SWIFTUI_ZERO_FOUNDATION
    hotReloadClosures = [exportState, unmount, reloadResources, openWindow]
    let bridge: JSObject = [
      "exportState": exportState.jsValue,
      "unmount": unmount.jsValue,
      "openWindow": openWindow.jsValue,
      "reloadResources": reloadResources.jsValue,
    ]
  #else
    hotReloadClosures = [unmount, reloadResources, openWindow]
    let bridge: JSObject = [
      "unmount": unmount.jsValue,
      "openWindow": openWindow.jsValue,
      "reloadResources": reloadResources.jsValue,
    ]
  #endif
  JSObject.global.__crossSwiftUIHotReload = .object(bridge)
}

@MainActor public func runApp<A: App>(_ app: A) {
  JavaScriptEventLoop.installGlobalExecutor()
  isUnmounted = false
  installWebResources()

  #if DEBUG && !CROSS_SWIFTUI_ZERO_FOUNDATION
    var pendingDOMState: DOMHotReloadState?
    var didImportHotState = false
    if let rawHotState = JSObject.global.__crossSwiftUIHotState.string, !rawHotState.isEmpty {
      JSObject.global.__crossSwiftUIHotState = .undefined
      if let data = rawHotState.data(using: .utf8),
         let envelope = try? JSONDecoder().decode(HotReloadEnvelope.self, from: data)
      {
        didImportHotState = StateRegistry.shared.importHotReloadSnapshot(envelope.state)
        pendingDOMState = envelope.dom
      } else {
        didImportHotState = StateRegistry.shared.importHotReloadSnapshot(rawHotState)
      }
    }
  #endif

  let scenes = flattenScenes(app.body).compactMap { $0 as? any _WindowScene }
  let document = JSObject.global.document.object!
  guard let host = JSObject.global.__crossSwiftUIRoot.object
    ?? document.getElementById!("swiftui-root").object
  else {
    fatalError("CrossSwiftUI requires a root element")
  }
  let coordinator = WebSceneCoordinator(scenes: scenes, document: document, desktop: host)
  browserScenes = coordinator
  installHotReloadBridge()
  coordinator.start()

  #if DEBUG && !CROSS_SWIFTUI_ZERO_FOUNDATION
    if didImportHotState {
      StateRegistry.shared.finishHotReloadRestore()
    }
    if let domState = pendingDOMState, let primary = coordinator.primary {
      primary.backend.restoreDOMState(domState, renderer: primary.renderer)
      primary.renderer.renderIfNeeded()
    }
  #endif
}

extension App {
  public static func main() {
    runApp(Self())
  }
}
