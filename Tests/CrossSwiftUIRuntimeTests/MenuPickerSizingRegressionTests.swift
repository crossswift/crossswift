@testable import CrossSwiftUIRuntime
import XCTest

final class MenuPickerSizingRegressionTests: XCTestCase {
  private final class RecordingLeafMeasurer: LeafMeasurer {
    let measureTextBlock: (TextMeasureRequest) -> Size
    private(set) var measuredTexts: [String] = []

    init(_ measureTextBlock: @escaping (TextMeasureRequest) -> Size) {
      self.measureTextBlock = measureTextBlock
    }

    func measureText(_ request: TextMeasureRequest) -> Size {
      measuredTexts.append(request.text)
      return measureTextBlock(request)
    }

    func measureControl(_ request: ControlMeasureRequest) -> Size {
      Size(width: 80, height: 24)
    }

    func invalidateCaches() {}
  }

  private func binding<T>(_ value: T) -> Binding<T> {
    Binding(get: { value }, set: { _ in })
  }

  @MainActor @preconcurrency
  private func layoutDesktopView<V: View>(
    _ view: V,
    size: Size,
    layoutEngine: LayoutEngine = LayoutEngine()
  ) -> Element {
    let previous = EnvironmentValues.current
    var env = previous
    env.configureAppearance(.macOS27)
    EnvironmentValues.current = env
    defer { EnvironmentValues.current = previous }

    var element = normalize(_render(VStack(spacing: 0) { view }, path: ViewPath()))
    resolveEnvironment(&element, colorScheme: env.colorScheme)
    assignKeys(&element)
    layoutEngine.layout(root: &element, in: size)
    return element
  }

  private func findMenuControl(in root: Element) -> Element? {
    allNodes(root).first { $0.props.semanticControl?.kind == "menu" }
  }

  private func findChevron(in node: Element) -> Element? {
    allNodes(node).first {
      $0.kind == .image && $0.props.imagePath == "sf://chevron.up.chevron.down"
    }
  }

  func testDesktopCompactMenuPickerFitsSystemWithoutTruncation() {
    let widths: [String: Double] = [
      "System": 44.0,
      "Light": 31.0,
      "Dark": 29.0,
      "Theme": 40.0,
    ]
    let engine = LayoutEngine(textMeasurer: { text, font in
      let w = widths[text] ?? Double(text.count) * 7.5
      return Size(width: w, height: Double(font.size))
    })

    let view = Picker("Theme", selection: binding("System")) {
      Text("System").tag("System")
      Text("Light").tag("Light")
      Text("Dark").tag("Dark")
    }
    .pickerStyle(.menu)
    .labelsHidden()

    let tree = layoutDesktopView(view, size: Size(width: 400, height: 120), layoutEngine: engine)
    guard let menu = findMenuControl(in: tree),
      let textNode = findNode(in: menu, text: "System"),
      let chevron = findChevron(in: menu)
    else {
      return XCTFail("Expected menu control, selected title text, and chevron indicator")
    }

    // Regular desktop padding (10 leading + 10 trailing) + measured "System" (44)
    // + gap (16) + chevron (12) = 92pt.
    XCTAssertEqual(menu.frame.width, 44.0 + 16.0 + 12.0 + 20.0, accuracy: 0.5)
    XCTAssertGreaterThanOrEqual(textNode.frame.width, 44.0 - 0.01)
    XCTAssertEqual(textNode.props.renderedText, "System")
    XCTAssertGreaterThanOrEqual(chevron.frame.minX, textNode.frame.maxX + 16.0 - 0.5)
    XCTAssertLessThanOrEqual(chevron.frame.maxX, menu.frame.maxX - 10.0 + 0.5)
  }

  func testDesktopMenuPickerSizesToWidestMeasuredOptionAcrossSelectionsAndGlyphWidths() {
    let proportionalEngine = LayoutEngine(textMeasurer: { text, font in
      let w = text.reduce(0.0) { total, ch in
        switch ch {
        case "W", "M": return total + 13.0
        case "i", "l": return total + 3.0
        default: return total + 7.5
        }
      }
      return Size(width: w, height: Double(font.size))
    })

    let darkSelected = Picker("Theme", selection: binding("Dark")) {
      Text("System").tag("System")
      Text("Light").tag("Light")
      Text("Dark").tag("Dark")
    }
    .pickerStyle(.menu)
    .labelsHidden()

    let systemSelected = Picker("Theme", selection: binding("System")) {
      Text("System").tag("System")
      Text("Light").tag("Light")
      Text("Dark").tag("Dark")
    }
    .pickerStyle(.menu)
    .labelsHidden()

    let darkTree = layoutDesktopView(
      darkSelected, size: Size(width: 400, height: 120), layoutEngine: proportionalEngine)
    let systemTree = layoutDesktopView(
      systemSelected, size: Size(width: 400, height: 120), layoutEngine: proportionalEngine)

    guard let darkMenu = findMenuControl(in: darkTree),
      let systemMenu = findMenuControl(in: systemTree),
      let darkText = findNode(in: darkMenu, text: "Dark")
    else {
      return XCTFail("Expected mounted menu controls")
    }

    // Switching between shorter and longer selections keeps intrinsic width stable.
    XCTAssertEqual(darkMenu.frame.width, systemMenu.frame.width, accuracy: 0.5)
    XCTAssertEqual(darkText.props.renderedText, "Dark")

    // Proportional glyph widths beat character counts: "WWWW" (52pt) > "iiiiiii" (21pt).
    let wideGlyphPicker = Picker("Glyphs", selection: binding("iiiiiii")) {
      Text("iiiiiii").tag("iiiiiii")
      Text("WWWW").tag("WWWW")
    }
    .pickerStyle(.menu)
    .labelsHidden()

    let glyphTree = layoutDesktopView(
      wideGlyphPicker, size: Size(width: 400, height: 120), layoutEngine: proportionalEngine)
    guard let glyphMenu = findMenuControl(in: glyphTree) else {
      return XCTFail("Expected glyph picker menu control")
    }
    XCTAssertEqual(glyphMenu.frame.width, 52.0 + 16.0 + 12.0 + 20.0, accuracy: 0.5)
  }

  func testDesktopMenuPickerRespectsExplicitFrameAndNarrowParentWithTruncation() {
    let longOption = "Very Long Configuration Option Title"
    let picker = Picker("Option", selection: binding(longOption)) {
      Text("Short").tag("Short")
      Text(longOption).tag(longOption)
    }
    .pickerStyle(.menu)
    .labelsHidden()

    // Narrow parent container constrains width and truncates cleanly without overlapping chevron.
    let constrainedTree = layoutDesktopView(
      VStack(alignment: .leading, spacing: 0) { picker }.frame(width: 120),
      size: Size(width: 400, height: 120)
    )
    guard let menu = findMenuControl(in: constrainedTree),
      let textNode = findNode(in: menu, text: longOption),
      let chevron = findChevron(in: menu)
    else {
      return XCTFail("Expected constrained menu control")
    }
    XCTAssertLessThanOrEqual(menu.frame.width, 120.0 + 0.5)
    XCTAssertEqual(menu.frame.width, 120.0, accuracy: 0.5)
    XCTAssertTrue(
      textNode.props.renderedText?.hasSuffix("…") == true,
      "Expected overflowing single-line title to truncate, got: \(String(describing: textNode.props.renderedText))"
    )
    XCTAssertLessThanOrEqual(textNode.frame.maxX, chevron.frame.minX + 0.5)
    XCTAssertLessThanOrEqual(chevron.frame.maxX, menu.frame.maxX + 0.5)

    // Explicit narrower .frame(width:) constrains the picker control without overflow.
    let explicitNarrow = layoutDesktopView(
      picker.frame(width: 84),
      size: Size(width: 400, height: 120)
    )
    guard let narrowMenu = findMenuControl(in: explicitNarrow),
      let narrowText = findNode(in: narrowMenu, text: longOption),
      let narrowChevron = findChevron(in: narrowMenu)
    else {
      return XCTFail("Expected narrow explicit-frame menu control")
    }
    XCTAssertLessThanOrEqual(narrowMenu.frame.width, 84.0 + 0.5)
    XCTAssertLessThanOrEqual(narrowText.frame.maxX, narrowChevron.frame.minX + 0.5)
    XCTAssertLessThanOrEqual(narrowChevron.frame.maxX, narrowMenu.frame.maxX + 0.5)

    // Explicit wider .frame(width:) preserves outer frame while keeping the compact trigger hugging.
    let compactPicker = Picker("Theme", selection: binding("System")) {
      Text("System").tag("System")
      Text("Dark").tag("Dark")
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .frame(width: 240)

    let wideTree = layoutDesktopView(compactPicker, size: Size(width: 400, height: 120))
    guard let wideMenu = findMenuControl(in: wideTree) else {
      return XCTFail("Expected wide explicit-frame menu control")
    }
    XCTAssertEqual(wideTree.children[0].frame.width, 240.0, accuracy: 0.5)
    XCTAssertLessThan(wideMenu.frame.width, 240.0)
    XCTAssertEqual(wideMenu.frame.width, 48.0 + 16.0 + 12.0 + 20.0, accuracy: 0.5)
  }

  func testDesktopMenuPickerWithLabelAndInGroupedForm() {
    let standalone = Picker("Theme", selection: binding("System")) {
      Text("System").tag("System")
      Text("Light").tag("Light")
      Text("Dark").tag("Dark")
    }
    .pickerStyle(.menu)

    let standaloneTree = layoutDesktopView(standalone, size: Size(width: 400, height: 120))
    guard let labelNode = findNode(in: standaloneTree, text: "Theme"),
      let menu = findMenuControl(in: standaloneTree),
      let valueNode = findNode(in: menu, text: "System")
    else {
      return XCTFail("Expected standalone labeled picker nodes")
    }
    XCTAssertEqual(labelNode.props.renderedText, "Theme")
    XCTAssertEqual(valueNode.props.renderedText, "System")
    XCTAssertLessThanOrEqual(labelNode.frame.maxX, menu.frame.minX + 0.5)

    let groupedForm = Form {
      Section {
        Picker("Theme", selection: binding("System")) {
          Text("System").tag("System")
          Text("Light").tag("Light")
          Text("Dark").tag("Dark")
        }
        .pickerStyle(.menu)
      }
    }

    let formTree = layoutDesktopView(groupedForm, size: Size(width: 420, height: 220))
    guard let formLabel = findNode(in: formTree, text: "Theme"),
      let formMenu = findMenuControl(in: formTree),
      let formValue = findNode(in: formMenu, text: "System")
    else {
      return XCTFail("Expected grouped Form picker nodes")
    }
    XCTAssertEqual(formValue.props.renderedText, "System")
    // In grouped Form, menu trigger hugs its natural width on the trailing side instead of filling the row.
    XCTAssertEqual(formMenu.frame.width, 48.0 + 16.0 + 12.0 + 20.0, accuracy: 0.5)
    XCTAssertGreaterThan(formMenu.frame.minX, formLabel.frame.maxX + 8.0)
  }

  func testDesktopMenuPickerControlSizesFallbackAndLeafMeasurerPath() {
    // Unmatched selection with empty options still sizes to selectedTitle.
    let fallbackPicker = Picker("Mode", selection: binding("CustomMode")) {
      EmptyView()
    }
    .pickerStyle(.menu)
    .labelsHidden()

    let fallbackTree = layoutDesktopView(fallbackPicker, size: Size(width: 400, height: 120))
    guard let fallbackMenu = findMenuControl(in: fallbackTree),
      let fallbackText = findNode(in: fallbackMenu, text: "CustomMode")
    else {
      return XCTFail("Expected fallback menu picker")
    }
    XCTAssertEqual(fallbackText.props.renderedText, "CustomMode")
    XCTAssertGreaterThanOrEqual(fallbackText.frame.width, Double("CustomMode".count) * 8.0 - 0.5)

    // .small and .mini control sizes adapt padding/spacing while keeping "System" untruncated.
    let smallPicker = Picker("Theme", selection: binding("System")) {
      Text("System").tag("System")
      Text("Dark").tag("Dark")
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .controlSize(.small)

    let smallTree = layoutDesktopView(smallPicker, size: Size(width: 400, height: 120))
    guard let smallMenu = findMenuControl(in: smallTree),
      let smallText = findNode(in: smallMenu, text: "System")
    else {
      return XCTFail("Expected small menu picker")
    }
    // Small padding (8*2=16) + "System" (48) + small spacing (12) + chevron (12) = 88pt.
    XCTAssertEqual(smallMenu.frame.width, 48.0 + 12.0 + 12.0 + 16.0, accuracy: 0.5)
    XCTAssertEqual(smallText.props.renderedText, "System")

    // Verify LeafMeasurer path measures both selected and non-selected options.
    let measurer = RecordingLeafMeasurer { request in
      Size(width: Double(request.text.count) * 9.0, height: Double((request.font ?? .body).size))
    }
    let leafEngine = LayoutEngine(leafMeasurer: measurer)
    let leafPicker = Picker("Theme", selection: binding("Dark")) {
      Text("System").tag("System")
      Text("Light").tag("Light")
      Text("Dark").tag("Dark")
    }
    .pickerStyle(.menu)
    .labelsHidden()

    let leafTree = layoutDesktopView(
      leafPicker, size: Size(width: 400, height: 120), layoutEngine: leafEngine)
    guard let leafMenu = findMenuControl(in: leafTree) else {
      return XCTFail("Expected leaf-measured menu picker")
    }
    XCTAssertTrue(measurer.measuredTexts.contains("System"))
    XCTAssertTrue(measurer.measuredTexts.contains("Dark"))
    XCTAssertEqual(leafMenu.frame.width, 6.0 * 9.0 + 16.0 + 12.0 + 20.0, accuracy: 0.5)
  }
}
