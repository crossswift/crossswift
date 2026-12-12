import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class LocalizedButtonTests: XCTestCase {
  func testFormattingPreservesEscapesPositionsAndUnicode() {
    let catalog = XCStringsCatalog()
    let key: LocalizedStringKey = "⏳ \(7)% of \("résumé")完成"
    XCTAssertEqual(key.key, "⏳ %lld%% of %@完成")
    XCTAssertEqual(catalog.resolve(key: key.key, arguments: key.arguments), "⏳ 7% of résumé完成")
    XCTAssertEqual(catalog.resolve(key: "%2$@ = %1$.2f%%", arguments: [.double(1.25), .string("n")]),
                   "n = 1.25%")
    XCTAssertEqual(catalog.resolve(key: "value %lld extra %@ %", arguments: [.int(-5)]),
                   "value -5 extra  %")
    XCTAssertEqual(catalog.resolve(key: "%\u{301} %@ 📝 %lld", arguments: [.string("x"), .int(42)]),
                   "%\u{301} x 📝 42")
    XCTAssertEqual(catalog.resolve(key: "说明 %% %lf %@", arguments: [.double(3), .string("e\u{301}")]),
                   "说明 % 3 e\u{301}")
  }

  func testSequentialFormatsAndFallbackAfterValidPrefix() {
    let catalog = XCStringsCatalog()
    let args: [LocalizationArg] = [.string("你好"), .int(-7), .double(1.25)]
    let cases = [
      ("%%%@%lld%lf%%", "%你好-71.25%"),
      ("long literal before the first argument %@ / %lld / %lf", "long literal before the first argument 你好 / -7 / 1.25"),
      ("%@ / %2$lld / %3$.2f", "你好 / -7 / 1.25"),
      ("%@ %lld %lf %@", "你好 -7 1.25 "),
      ("%@ %lld %lf %", "你好 -7 1.25 %"),
      ("%@ %lld %lf %ll", "你好 -7 1.25 %ll"),
      ("%@ %% %lld %lf e\u{301}", "你好 % -7 1.25 e\u{301}"),
    ]
    for (format, expected) in cases {
      XCTAssertEqual(catalog.resolve(key: format, arguments: args), expected, format)
    }
  }

  @MainActor
  func testPlainAndCustomButtonEvaluation() async {
    let env = EnvironmentValues.current
    defer { EnvironmentValues.current = env }
    EnvironmentValues.current.usesNativeDefaultButton = true
    EnvironmentValues.current.controlSize = .small
    var taps = 0
    let native = _render(Button("OK", role: .cancel) { taps += 1 }, path: ViewPath())
    XCTAssertEqual(native.kind, .button)
    XCTAssertEqual(native.props.text, "OK")
    XCTAssertEqual(native.props.controlSize, .small)
    XCTAssertEqual(native.props.keyboardShortcut, .cancelAction)
    native.action?()
    XCTAssertEqual(taps, 1)
    let destructive = _render(Button("Delete", role: .destructive) {}, path: ViewPath())
    XCTAssertNotNil(destructive.props.foreground)
    let custom = _render(Button(action: {}) { Text(verbatim: "Custom") }, path: ViewPath())
    XCTAssertEqual(custom.props.text, "Custom")
    let icon = _render(Button(action: {}) { Image(systemName: "plus") }, path: ViewPath())
    XCTAssertEqual(icon.kind, .styledButton)
    let empty = _render(Button("") {}, path: ViewPath())
    XCTAssertEqual(empty.kind, .styledButton)
    let inherited = _render(VStack { Button("OK") {} }.buttonStyle(.plain), path: ViewPath())
    XCTAssertNotNil(findNode(in: inherited, kind: .styledButton))
    EnvironmentValues.current.usesNativeDefaultButton = false
    let styled = _render(Button("OK") {}, path: ViewPath())
    XCTAssertEqual(styled.kind, .styledButton)
  }

  @MainActor
  func testInterpolatedTitlesSurviveLateCatalogLoadAndReset() async throws {
    let env = EnvironmentValues.current
    let catalog = XCStringsCatalog.shared
    catalog.reset()
    defer {
      catalog.reset()
      EnvironmentValues.current = env
    }
    EnvironmentValues.current.configureDesktopControls()
    EnvironmentValues.current.locale = Locale(identifier: "fr")
    catalog.preferredLanguage = "fr"
    let key: LocalizedStringKey = "Row \(3)"
    let label = Text(key, tableName: "Rows")
    let button = Button(key) {}
    func check(_ title: String) {
      XCTAssertEqual(_render(label, path: ViewPath()).props.text, title)
      let rendered = _render(button, path: ViewPath())
      XCTAssertEqual(rendered.joinedText, title)
      XCTAssertEqual(rendered.props.semanticControl?.title, title)
    }
    check("Row 3")
    let json = """
      {"sourceLanguage":"en","strings":{"Row %lld":{"localizations":{
        "fr":{"stringUnit":{"state":"translated","value":"Ligne %lld"}},
        "de":{"stringUnit":{"state":"translated","value":"Zeile %lld"}}
      }}}}
      """
    XCTAssertTrue(catalog.load(data: Data(json.utf8), merge: false))
    check("Ligne 3")
    let translated = Text(key)
    XCTAssertEqual(translated.content, "Ligne 3")
    catalog.preferredLanguage = "de"
    EnvironmentValues.current.locale = Locale(identifier: "de")
    check("Zeile 3")
    XCTAssertEqual(_render(translated, path: ViewPath()).props.text, "Zeile 3")
    catalog.reset()
    check("Row 3")
    XCTAssertEqual(_render(translated, path: ViewPath()).props.text, "Row 3")
    XCTAssertEqual(label.content, "Row 3")
  }

  private struct LocalizedAction: View {
    var body: some View { Button("Action \(7)") {} }
  }

  @MainActor
  func testLocalizedButtonUpdatesOnLanguageSwitch() async throws {
    let catalog = XCStringsCatalog.shared
    catalog.reset()
    defer { catalog.reset() }
    let json = """
      {"sourceLanguage":"en","strings":{"Action %lld":{"localizations":{
        "en":{"stringUnit":{"state":"translated","value":"Action %lld"}},
        "zh-Hans":{"stringUnit":{"state":"translated","value":"操作 %lld"}}
      }}}}
      """
    XCTAssertTrue(catalog.load(data: Data(json.utf8), merge: false))
    catalog.preferredLanguage = "en"
    let renderer = Renderer(backend: FakeBackend(), root: AnyView(LocalizedAction()),
                            size: Size(width: 240, height: 80))
    renderer.mount()
    defer { renderer.unmount() }
    let first = try XCTUnwrap(renderer.tree)
    XCTAssertEqual(first.props.text, "Action 7")
    catalog.preferredLanguage = "zh-Hans"
    renderer.reloadResources()
    let updated = try XCTUnwrap(renderer.tree)
    XCTAssertEqual(updated.props.text, "操作 7")
    XCTAssertEqual(first.id, updated.id)
  }
}
