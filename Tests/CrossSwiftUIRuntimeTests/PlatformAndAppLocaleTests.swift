import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class PlatformAndAppLocaleTests: XCTestCase {
  // MARK: - C12: Platform

  func testPlatformCurrentMatchesCompileTarget() {
    #if os(macOS)
      XCTAssertEqual(Platform.current, .macOS)
      XCTAssertTrue(Platform.current.isApple)
      XCTAssertTrue(Platform.current.isDesktop)
      XCTAssertTrue(Platform.isCurrentDesktop)
      XCTAssertFalse(Platform.current.isMobile)
      XCTAssertFalse(Platform.current.isWeb)
      XCTAssertEqual(Platform.primaryModifierSymbol, "⌘")
      XCTAssertEqual(Platform.shortcutLabel("k"), "⌘K")
    #elseif os(Windows)
      XCTAssertEqual(Platform.current, .windows)
      XCTAssertTrue(Platform.current.isDesktop)
      XCTAssertEqual(Platform.primaryModifierSymbol, "Ctrl+")
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      XCTAssertEqual(Platform.current, .linux)
      XCTAssertTrue(Platform.current.isDesktop)
      XCTAssertEqual(Platform.primaryModifierSymbol, "Ctrl+")
    #endif
  }

  func testPlatformCategoriesAndModifierSymbols() {
    XCTAssertTrue(Platform.macOS.isApple)
    XCTAssertTrue(Platform.iOS.isApple)
    XCTAssertFalse(Platform.windows.isApple)
    XCTAssertFalse(Platform.linux.isApple)
    XCTAssertFalse(Platform.android.isApple)
    XCTAssertFalse(Platform.harmony.isApple)
    XCTAssertFalse(Platform.browser.isApple)

    XCTAssertTrue(Platform.macOS.isDesktop)
    XCTAssertTrue(Platform.windows.isDesktop)
    XCTAssertTrue(Platform.linux.isDesktop)
    XCTAssertFalse(Platform.iOS.isDesktop)
    XCTAssertFalse(Platform.android.isDesktop)
    XCTAssertFalse(Platform.harmony.isDesktop)
    XCTAssertFalse(Platform.browser.isDesktop)

    XCTAssertTrue(Platform.iOS.isMobile)
    XCTAssertTrue(Platform.android.isMobile)
    XCTAssertTrue(Platform.harmony.isMobile)
    XCTAssertFalse(Platform.macOS.isMobile)
    XCTAssertTrue(Platform.browser.isWeb)

    XCTAssertEqual(Platform.macOS.primaryModifierSymbol, "⌘")
    XCTAssertEqual(Platform.macOS.secondaryModifierSymbol, "⌥")
    XCTAssertEqual(Platform.macOS.shiftModifierSymbol, "⇧")
    XCTAssertEqual(Platform.macOS.controlModifierSymbol, "⌃")

    XCTAssertEqual(Platform.windows.primaryModifierSymbol, "Ctrl+")
    XCTAssertEqual(Platform.windows.secondaryModifierSymbol, "Alt+")
    XCTAssertEqual(Platform.windows.shiftModifierSymbol, "Shift+")
    XCTAssertEqual(Platform.windows.controlModifierSymbol, "Ctrl+")
    XCTAssertEqual(Platform.harmony.primaryModifierSymbol, "Ctrl+")
    XCTAssertEqual(Platform.browser.primaryModifierSymbol, "Ctrl+")
  }

  func testPlatformShortcutLabelFormatting() {
    XCTAssertEqual(Platform.macOS.shortcutLabel("k"), "⌘K")
    XCTAssertEqual(Platform.macOS.shortcutLabel("p", shift: true), "⇧⌘P")
    XCTAssertEqual(Platform.macOS.shortcutLabel("i", option: true), "⌥⌘I")
    XCTAssertEqual(
      Platform.macOS.shortcutLabel("f", shift: true, option: true, control: true),
      "⌃⌥⇧⌘F"
    )
    XCTAssertEqual(Platform.macOS.shortcutLabel("Enter"), "⌘Enter")

    XCTAssertEqual(Platform.windows.shortcutLabel("k"), "Ctrl+K")
    XCTAssertEqual(Platform.windows.shortcutLabel("p", shift: true), "Ctrl+Shift+P")
    XCTAssertEqual(Platform.windows.shortcutLabel("i", option: true), "Ctrl+Alt+I")
    XCTAssertEqual(
      Platform.linux.shortcutLabel("f", shift: true, option: true, control: true),
      "Ctrl+Alt+Shift+F"
    )
    XCTAssertEqual(Platform.harmony.shortcutLabel("s"), "Ctrl+S")
    XCTAssertEqual(Platform.browser.shortcutLabel(","), "Ctrl+,")
  }

  // MARK: - C13: AppLocale

  func testAppLocaleNormalizeLanguageIdentifier() {
    XCTAssertNil(AppLocale.normalizeLanguageIdentifier(nil))
    XCTAssertNil(AppLocale.normalizeLanguageIdentifier(""))
    XCTAssertNil(AppLocale.normalizeLanguageIdentifier("  system  "))
    XCTAssertNil(AppLocale.normalizeLanguageIdentifier("AUTO"))
    XCTAssertNil(AppLocale.normalizeLanguageIdentifier("default"))

    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("zh_CN"), "zh-Hans")
    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("zh-CN"), "zh-Hans")
    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("zh-Hans-CN"), "zh-Hans")
    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("zh_TW"), "zh-Hant")
    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("zh-HK"), "zh-Hant")
    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("zh-Hant-TW"), "zh-Hant")
    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("en_US"), "en-US")
    XCTAssertEqual(AppLocale.normalizeLanguageIdentifier("ja"), "ja")
  }

  func testAppLocaleUserDefaultsPersistenceAndLegacyMigration() {
    let suiteName = "CrossSwift.AppLocaleTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suiteName) else {
      XCTFail("Failed to create isolated UserDefaults suite")
      return
    }
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let primaryKey = "crossswift.test.appearance.language"
    let legacyKey = "dazzdrop.desktop.appearance.language"
    defaults.set("zh_CN", forKey: legacyKey)

    let catalog = XCStringsCatalog()
    let resolver = BundleLocalizationResolver()
    let appLocale = AppLocale(
      userDefaults: defaults,
      defaultsKey: primaryKey,
      legacyDefaultsKeys: [legacyKey],
      catalog: catalog,
      bundleResolver: resolver
    )

    XCTAssertEqual(appLocale.overrideLanguage, "zh-Hans")
    XCTAssertEqual(defaults.string(forKey: primaryKey), "zh-Hans")
    XCTAssertEqual(catalog.preferredLanguage, "zh-Hans")
    XCTAssertEqual(resolver.preferredLanguage, "zh-Hans")

    // Changing to system clears the override key.
    appLocale.overrideLanguage = "system"
    XCTAssertNil(appLocale.overrideLanguage)
    XCTAssertNil(defaults.string(forKey: primaryKey))
    XCTAssertNil(catalog.preferredLanguage)
    XCTAssertNil(resolver.preferredLanguage)

    // Relaunching AppLocale after an intentional reset must not resurrect the legacy override
    // while leaving the unowned legacy key intact.
    XCTAssertEqual(defaults.string(forKey: legacyKey), "zh_CN")
    let relaunchedCatalog = XCStringsCatalog()
    let relaunchedResolver = BundleLocalizationResolver()
    let relaunchedLocale = AppLocale(
      userDefaults: defaults,
      defaultsKey: primaryKey,
      legacyDefaultsKeys: [legacyKey],
      catalog: relaunchedCatalog,
      bundleResolver: relaunchedResolver
    )
    XCTAssertNil(relaunchedLocale.overrideLanguage)
    XCTAssertNil(defaults.string(forKey: primaryKey))
    XCTAssertNil(relaunchedCatalog.preferredLanguage)
    XCTAssertNil(relaunchedResolver.preferredLanguage)
  }

  func testAppLocaleCatalogAndLprojResolutionAndSwitching() throws {
    let suiteName = "CrossSwift.AppLocaleCatalogTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suiteName) else {
      XCTFail("Failed to create isolated UserDefaults suite")
      return
    }
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let catalog = XCStringsCatalog()
    let xcstringsJSON = """
      {
        "sourceLanguage": "en",
        "strings": {
          "greeting": {
            "localizations": {
              "en": { "stringUnit": { "state": "translated", "value": "Hello, %@!" } },
              "zh-Hans": { "stringUnit": { "state": "translated", "value": "你好，%@！" } },
              "ja": { "stringUnit": { "state": "translated", "value": "こんにちは、%@！" } }
            }
          }
        },
        "version": "1.0"
      }
      """
    XCTAssertTrue(catalog.load(data: Data(xcstringsJSON.utf8)))

    let fm = FileManager.default
    let tmpBundleURL = fm.temporaryDirectory.appendingPathComponent(
      "AppLocaleTestBundle-\(UUID().uuidString).bundle",
      isDirectory: true
    )
    defer { try? fm.removeItem(at: tmpBundleURL) }

    let enDir = tmpBundleURL.appendingPathComponent("en.lproj", isDirectory: true)
    let zhDir = tmpBundleURL.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
    try fm.createDirectory(at: enDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: zhDir, withIntermediateDirectories: true)
    try "\"bundle.only\" = \"From English Bundle\";\n"
      .write(to: enDir.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)
    try "\"bundle.only\" = \"来自中文包\";\n"
      .write(to: zhDir.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)

    let bundle = try XCTUnwrap(Bundle(url: tmpBundleURL))
    let resolver = BundleLocalizationResolver()
    let appLocale = AppLocale(
      userDefaults: defaults,
      defaultsKey: "test.lang",
      catalog: catalog,
      bundleResolver: resolver,
      defaultBundle: bundle
    )
    appLocale.systemLanguagesProvider = { ["en-US"] }

    catalog.loadStringsTable(["custom.title": "Custom EN"], tableName: "Custom", language: "en")
    catalog.loadStringsTable(["custom.title": "自定义中文"], tableName: "Custom", language: "zh-Hans")

    XCTAssertEqual(appLocale.effectiveLanguageIdentifier, "en-US")
    XCTAssertEqual(
      appLocale.localizedString(forKey: "greeting", arguments: [.string("World")]),
      "Hello, World!"
    )
    XCTAssertEqual(appLocale.localizedString(forKey: "custom.title", table: "Custom"), "Custom EN")
    XCTAssertEqual(appLocale.localizedString(forKey: "bundle.only"), "From English Bundle")

    final class CounterBox: @unchecked Sendable {
      var count = 0
    }
    let notifications = CounterBox()
    let token = NotificationCenter.default.addObserver(
      forName: AppLocale.didChangeNotification,
      object: appLocale,
      queue: nil
    ) { _ in
      notifications.count += 1
    }
    defer { NotificationCenter.default.removeObserver(token) }

    appLocale.overrideLanguage = "zh-Hans"
    XCTAssertEqual(notifications.count, 1)
    XCTAssertEqual(
      appLocale.localizedString(forKey: "greeting", arguments: [.string("世界")]),
      "你好，世界！"
    )
    XCTAssertEqual(appLocale.localizedString(forKey: "custom.title", table: "Custom"), "自定义中文")
    XCTAssertEqual(appLocale.localizedString(forKey: "bundle.only"), "来自中文包")
    XCTAssertEqual(
      appLocale.localizedString(forKey: "missing.key", defaultValue: "Fallback"),
      "Fallback"
    )
    XCTAssertEqual(
      appLocale.localizedString(forKey: "missing.key"),
      "missing.key"
    )

    appLocale.overrideLanguage = "ja"
    XCTAssertEqual(notifications.count, 2)
    XCTAssertEqual(
      appLocale.localizedString(forKey: "greeting", arguments: [.string("世界")]),
      "こんにちは、世界！"
    )
  }

  // MARK: - C14: AppLanguage, LocalizationStore, AppLocalizationBridge, L10n

  func testAppLanguageResolveAndDisplayNames() {
    XCTAssertEqual(AppLanguage.resolve(identifier: nil), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "system"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "en-US"), .english)
    XCTAssertEqual(AppLanguage.resolve(identifier: "zh_CN"), .simplifiedChinese)
    XCTAssertEqual(AppLanguage.resolve(identifier: "zh-Hant-TW"), .traditionalChinese)
    XCTAssertEqual(AppLanguage.resolve(identifier: "ja-JP"), .japanese)
    XCTAssertEqual(AppLanguage.resolve(identifier: "ko"), .korean)
    XCTAssertEqual(AppLanguage.resolve(identifier: "fr-FR"), .french)
    XCTAssertEqual(AppLanguage.resolve(identifier: "de"), .german)
    XCTAssertEqual(AppLanguage.resolve(identifier: "es-ES"), .spanish)

    // Real 3-letter ISO 639-2/3 language tags and non-matching prefixes must not
    // falsely match 2-letter primary language subtags.
    XCTAssertEqual(AppLanguage.resolve(identifier: "eng"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "englishish"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "kok"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "kok-IN"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "jam"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "fra"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "deu"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "esp"), .system)
    XCTAssertEqual(AppLanguage.resolve(identifier: "zho"), .system)

    XCTAssertNil(AppLanguage.system.localeIdentifier)
    XCTAssertEqual(AppLanguage.simplifiedChinese.localeIdentifier, "zh-Hans")
    XCTAssertEqual(AppLanguage.simplifiedChinese.nativeDisplayName, "简体中文")
  }

  func testLocalizationStoreBridgeAndL10n() {
    let suiteName = "CrossSwift.LocalizationStoreTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suiteName) else {
      XCTFail("Failed to create isolated UserDefaults suite")
      return
    }
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let catalog = XCStringsCatalog()
    catalog.loadStringsTable(["save": "Save", "items": "%@ items"], language: "en")
    catalog.loadStringsTable(["save": "保存", "items": "%@ 项"], language: "zh-Hans")

    let appLocale = AppLocale(
      userDefaults: defaults,
      defaultsKey: "store.test.lang",
      catalog: catalog,
      bundleResolver: BundleLocalizationResolver()
    )
    appLocale.systemLanguagesProvider = { ["en"] }

    let store = LocalizationStore(appLocale: appLocale)
    let bridge = AppLocalizationBridge(store: store)

    var storeChangeCount = 0
    let unsubscribeStore = store.objectWillChange._subscribe {
      storeChangeCount += 1
    }
    defer { unsubscribeStore() }

    final class Box: @unchecked Sendable {
      var languages: [AppLanguage] = []
    }
    let observed = Box()
    let observerID = bridge.addObserver { lang in
      observed.languages.append(lang)
    }

    XCTAssertEqual(bridge.localizedString(forKey: "save"), "Save")
    bridge.setLanguage(.simplifiedChinese)
    XCTAssertEqual(store.language, .simplifiedChinese)
    XCTAssertEqual(storeChangeCount, 1)
    XCTAssertEqual(observed.languages, [.simplifiedChinese])
    XCTAssertEqual(bridge.localizedString(forKey: "save"), "保存")
    XCTAssertEqual(
      bridge.localizedString(forKey: "items", arguments: [.int(3)]),
      "3 项"
    )

    bridge.removeObserver(observerID)
    bridge.setLanguage(.english)
    XCTAssertEqual(observed.languages, [.simplifiedChinese])
    XCTAssertEqual(bridge.localizedString(forKey: "save"), "Save")

    // Verify L10n facade works with configured shared bridge and restores previous store.
    let previousStore = AppLocalizationBridge.shared.store
    defer { AppLocalizationBridge.shared.configure(store: previousStore) }

    AppLocalizationBridge.shared.configure(store: store)
    L10n.language = .simplifiedChinese
    XCTAssertEqual(L10n.tr("save"), "保存")
    XCTAssertEqual(L10n.tr("items", arguments: [.int(5)]), "5 项")
  }
}
