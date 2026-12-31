import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class StringsAndLocaleTests: XCTestCase {
  // MARK: - Apple .strings Text, Escapes, Encodings, Binary & XML Plist

  func testTextStringsParsingWithEscapesCommentsAndShorthand() {
    let source = """
      /* Block comment with "fake" = "pair"; inside */
      // Single-line comment
      "greeting" = "Hello\\nWorld\\t\\"Quoted\\" \\\\ \\'end\\'";
      "url" = "https://example.com/a//b";
      "unicode" = "\\U4F60\\U597D \\u0041";
      "surrogate" = "\\UD83D\\UDE00";
      "octal" = "\\101\\102\\012";
      "controls" = "\\a\\b\\f\\v\\r";
      "continued" = "line1\\\nline2";
      unquoted_key = "unquoted value";
      "shorthand.key";
      """
    let parsed = StringsFileParser.parse(text: source)
    XCTAssertEqual(parsed["greeting"], "Hello\nWorld\t\"Quoted\" \\ 'end'")
    XCTAssertEqual(parsed["url"], "https://example.com/a//b")
    XCTAssertEqual(parsed["unicode"], "你好 A")
    XCTAssertEqual(parsed["surrogate"], "😀")
    XCTAssertEqual(parsed["octal"], "AB\n")
    XCTAssertEqual(parsed["controls"], "\u{0007}\u{0008}\u{000C}\u{000B}\r")
    XCTAssertEqual(parsed["continued"], "line1line2")
    XCTAssertEqual(parsed["unquoted_key"], "unquoted value")
    XCTAssertEqual(parsed["shorthand.key"], "shorthand.key")
    XCTAssertNil(parsed["fake"])
  }

  func testStringsParsingSupportsUTF16LEUTF16BEAndUTF8BOM() {
    let sample = "\"hello\" = \"你好世界\";\n"

    // UTF-8 with BOM
    var utf8BOM = Data([0xEF, 0xBB, 0xBF])
    utf8BOM.append(Data(sample.utf8))
    XCTAssertEqual(StringsFileParser.parse(data: utf8BOM)?["hello"], "你好世界")

    // UTF-16LE with BOM
    var utf16LE = Data([0xFF, 0xFE])
    for unit in sample.utf16 {
      utf16LE.append(UInt8(unit & 0xFF))
      utf16LE.append(UInt8(unit >> 8))
    }
    XCTAssertEqual(StringsFileParser.parse(data: utf16LE)?["hello"], "你好世界")

    // UTF-16BE with BOM
    var utf16BE = Data([0xFE, 0xFF])
    for unit in sample.utf16 {
      utf16BE.append(UInt8(unit >> 8))
      utf16BE.append(UInt8(unit & 0xFF))
    }
    XCTAssertEqual(StringsFileParser.parse(data: utf16BE)?["hello"], "你好世界")

    // BOM-less UTF-16LE ASCII
    let ascii = "\"ok\" = \"Done\";\n"
    var bomlessLE = Data()
    for unit in ascii.utf16 {
      bomlessLE.append(UInt8(unit & 0xFF))
      bomlessLE.append(UInt8(unit >> 8))
    }
    XCTAssertEqual(StringsFileParser.parse(data: bomlessLE)?["ok"], "Done")
  }

  func testBinaryAndXMLPlistStringsParsing() throws {
    let expected: [String: String] = [
      "app.title": "BeyondTranslate",
      "greeting": "你好，世界 😀",
      "long.ascii": String(repeating: "abcde", count: 10),
      "entities": "Tom & Jerry <1> \"ok\" 'yes'",
    ]

    let binaryData = try PropertyListSerialization.data(
      fromPropertyList: expected,
      format: .binary,
      options: 0
    )
    let parsedBinary = try XCTUnwrap(StringsFileParser.parse(data: binaryData))
    XCTAssertEqual(parsedBinary, expected)

    let xmlData = try PropertyListSerialization.data(
      fromPropertyList: expected,
      format: .xml,
      options: 0
    )
    let parsedXML = try XCTUnwrap(StringsFileParser.parse(data: xmlData))
    XCTAssertEqual(parsedXML, expected)

    // Malformed / truncated bplist must return nil without crashing.
    XCTAssertNil(StringsFileParser.parse(data: Data("bplist00short".utf8)))
  }

  // MARK: - .lproj Multi-Language Fallback & Virtual WASI Store

  func testBundleLocalizationResolverDiskFallbackOrderAndCustomTables() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(
      "CrossSwiftLprojTests-\(UUID().uuidString)",
      isDirectory: true
    )
    defer { try? fm.removeItem(at: tmp) }

    let resDir = tmp.appendingPathComponent("Contents/Resources", isDirectory: true)
    let enDir = resDir.appendingPathComponent("en.lproj", isDirectory: true)
    let zhHansDir = resDir.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
    let zhHantDir = resDir.appendingPathComponent("zh-Hant.lproj", isDirectory: true)
    let baseDir = resDir.appendingPathComponent("Base.lproj", isDirectory: true)
    for dir in [enDir, zhHansDir, zhHantDir, baseDir] {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    try """
      "common.save" = "Save";
      "only.en" = "English Only";
      """.write(to: enDir.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)

    let zhHansPlist = try PropertyListSerialization.data(
      fromPropertyList: [
        "common.save": "保存",
      ],
      format: .binary,
      options: 0
    )
    try zhHansPlist.write(to: zhHansDir.appendingPathComponent("Localizable.strings"))

    try """
      "common.save" = "儲存";
      """.write(to: zhHantDir.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)

    try """
      "base.only" = "Base Fallback";
      """.write(to: baseDir.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)

    try """
      "err.timeout" = "请求超时";
      """.write(to: zhHansDir.appendingPathComponent("Errors.strings"), atomically: true, encoding: .utf8)

    let resolver = BundleLocalizationResolver()
    XCTAssertEqual(BundleLocalizationResolver.resolveResourceURL(for: tmp), resDir)

    let discovered = resolver.localizations(inBundleURL: tmp, resourceURL: resDir)
    XCTAssertTrue(discovered.contains("en"))
    XCTAssertTrue(discovered.contains("zh-Hans"))
    XCTAssertTrue(discovered.contains("zh-Hant"))
    XCTAssertTrue(discovered.contains("Base"))

    // zh-CN resolves to zh-Hans (binary plist!), missing keys fall back to en -> Base -> value -> key.
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "common.save",
        value: nil,
        table: nil,
        bundleURL: tmp,
        preferredLanguages: ["zh-CN"]
      ),
      "保存"
    )
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "only.en",
        value: nil,
        table: nil,
        bundleURL: tmp,
        preferredLanguages: ["zh-CN"]
      ),
      "English Only"
    )
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "base.only",
        value: nil,
        table: nil,
        bundleURL: tmp,
        preferredLanguages: ["zh-CN"]
      ),
      "Base Fallback"
    )

    // zh-HK resolves to zh-Hant.
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "common.save",
        value: nil,
        table: nil,
        bundleURL: tmp,
        preferredLanguages: ["zh-HK", "en-US"]
      ),
      "儲存"
    )

    // Custom table name.
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "err.timeout",
        value: "Timeout",
        table: "Errors",
        bundleURL: tmp,
        preferredLanguages: ["zh-Hans-CN"]
      ),
      "请求超时"
    )

    // Missing key returns non-empty value, or key when value is nil or empty (Apple Bundle contract).
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "missing.key",
        value: "Default Text",
        table: nil,
        bundleURL: tmp,
        preferredLanguages: ["en"]
      ),
      "Default Text"
    )
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "missing.key",
        value: "",
        table: nil,
        bundleURL: tmp,
        preferredLanguages: ["en"]
      ),
      "missing.key"
    )

    // Direct .lproj bundle lookup (Bundle(path: ".../zh-Hant.lproj")?.localizedString(...)).
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "common.save",
        value: nil,
        table: nil,
        bundleURL: zhHantDir
      ),
      "儲存"
    )
  }

  func testBundleLocalizationResolverVirtualWASIStoreAndReset() {
    let resolver = BundleLocalizationResolver()
    let root = URL(fileURLWithPath: "/")

    resolver.registerVirtualTable(["save": "Save", "only_en": "Only EN"], language: "en")
    resolver.registerVirtualTable(["save": "保存"], language: "zh-Hans")
    resolver.registerVirtualTable(["save": "保存する"], language: "ja")

    XCTAssertEqual(resolver.virtualLocalizations(), ["en", "ja", "zh-Hans"])
    let zhLproj = resolver.virtualLprojURL(forLanguage: "zh-CN")
    XCTAssertEqual(zhLproj?.path, "/Resources/zh-Hans.lproj")

    // Lookup via main virtual root
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "save",
        value: nil,
        table: nil,
        bundleURL: root,
        preferredLanguages: ["ja-JP"]
      ),
      "保存する"
    )
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "only_en",
        value: nil,
        table: nil,
        bundleURL: root,
        preferredLanguages: ["ja-JP"]
      ),
      "Only EN"
    )

    // Lookup via virtual `.lproj` bundle path
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "save",
        value: nil,
        table: nil,
        bundleURL: URL(fileURLWithPath: "/Resources/zh-Hans.lproj")
      ),
      "保存"
    )

    resolver.resetVirtualTables()
    XCTAssertTrue(resolver.virtualLocalizations().isEmpty)
    XCTAssertEqual(
      resolver.localizedString(
        forKey: "save",
        value: nil,
        table: nil,
        bundleURL: root,
        preferredLanguages: ["ja-JP"]
      ),
      "save"
    )
  }

  // MARK: - Reactive \.locale Updates Without .id(languageCode)

  private struct EquatableLocalizedSubtree: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { true }
    var body: some View {
      VStack {
        Text("title.greeting")
        Button("action.save") {}
      }
    }
  }

  private struct LocaleModifierHost: ViewModifier {
    let languageCode: String
    func body(content: Content) -> some View {
      content.environment(\.locale, Locale(identifier: languageCode))
    }
  }

  private struct DynamicLocaleRoot: View {
    @State private var languageCode = "en"

    var body: some View {
      VStack {
        Button("SwitchLocale") {
          languageCode = (languageCode == "en") ? "zh-Hans" : "en"
        }
        EquatableLocalizedSubtree()
          .modifier(LocaleModifierHost(languageCode: languageCode))
      }
    }
  }

  @MainActor
  func testDynamicLocaleEnvironmentUpdatesSubtreeIncrementallyWithoutIDRebuild() async throws {
    let catalog = XCStringsCatalog.shared
    catalog.reset()
    let previousPreferred = catalog.preferredLanguage
    defer {
      catalog.reset()
      catalog.preferredLanguage = previousPreferred
    }

    catalog.loadStringsTable(
      ["title.greeting": "Hello", "action.save": "Save"],
      language: "en"
    )
    catalog.loadStringsTable(
      ["title.greeting": "你好", "action.save": "保存"],
      language: "zh-Hans"
    )
    // Simulate WASI where navigator.language sets preferredLanguage to zh-Hans
    // while the view explicitly switches \.locale between "en" and "zh-Hans".
    catalog.preferredLanguage = "zh-Hans"

    final class LocaleTestBackend: RenderBackend {
      var tapHandler: ((NodeID) -> Void)?
      var environment: EnvironmentValues
      init() {
        var env = EnvironmentValues()
        env.usesNativeDefaultButton = true
        self.environment = env
      }
      func perform(_ commands: [RenderCommand]) {}
    }

    let backend = LocaleTestBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(DynamicLocaleRoot()),
      size: Size(width: 320, height: 240)
    )
    renderer.mount()
    defer { renderer.unmount() }

    func textNodes() -> [(NodeID, String)] {
      guard let tree = renderer.tree else { return [] }
      return allNodes(tree)
        .filter { $0.kind == .text }
        .map { ($0.id, $0.props.text) }
    }
    func buttonNodes() -> [(NodeID, String)] {
      guard let tree = renderer.tree else { return [] }
      return allNodes(tree)
        .filter { $0.kind == .button }
        .map { ($0.id, $0.props.text) }
    }

    let switchButtonID = try XCTUnwrap(
      buttonNodes().first(where: { $0.1 == "SwitchLocale" })?.0
    )
    let initialText = try XCTUnwrap(textNodes().first(where: { $0.1 == "Hello" }))
    let initialSaveButton = try XCTUnwrap(buttonNodes().first(where: { $0.1 == "Save" }))

    // Switch en -> zh-Hans: text and native default button update in place (same NodeIDs, no .id rebuild).
    renderer.performTap(switchButtonID)
    renderer.renderIfNeeded()
    let zhText = try XCTUnwrap(textNodes().first(where: { $0.1 == "你好" }))
    let zhSaveButton = try XCTUnwrap(buttonNodes().first(where: { $0.1 == "保存" }))
    XCTAssertEqual(zhText.0, initialText.0, "Text node should update incrementally without destroying subtree")
    XCTAssertEqual(zhSaveButton.0, initialSaveButton.0, "Button node should update incrementally without destroying subtree")

    // Switch zh-Hans -> en (even while preferredLanguage == zh-Hans and Locale.current may be en):
    renderer.performTap(switchButtonID)
    renderer.renderIfNeeded()
    let enAgainText = try XCTUnwrap(textNodes().first(where: { $0.1 == "Hello" }))
    let enAgainButton = try XCTUnwrap(buttonNodes().first(where: { $0.1 == "Save" }))
    XCTAssertEqual(enAgainText.0, initialText.0)
    XCTAssertEqual(enAgainButton.0, initialSaveButton.0)
  }
}
