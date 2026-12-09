import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

private final class SpyLeafMeasurer: LeafMeasurer {
  let backing: DeterministicLeafMeasurer
  var textRequests: [TextMeasureRequest] = []
  var controlRequests: [ControlMeasureRequest] = []
  var invalidateCount = 0
  var widthScale: Double = 1.0

  init(metrics: TextMetrics = .default) {
    self.backing = DeterministicLeafMeasurer(metrics: metrics)
  }

  func measureText(_ request: TextMeasureRequest) -> Size {
    textRequests.append(request)
    let base = backing.measureText(request)
    return Size(width: base.width * widthScale, height: base.height)
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    controlRequests.append(request)
    let base = backing.measureControl(request)
    return Size(width: base.width * widthScale, height: base.height)
  }

  func invalidateCaches() {
    invalidateCount += 1
    backing.invalidateCaches()
  }
}

final class LeafMeasurerTests: XCTestCase {
  @MainActor
  func testWidthDrivenTextWrappingAndCacheHit() async {
    let spy = SpyLeafMeasurer()
    let engine = LayoutEngine(leafMeasurer: spy)

    let wide = TextMeasureRequest(
      text: "The quick brown fox jumps over the lazy dog",
      maxWidth: 400
    )
    let narrow = TextMeasureRequest(
      text: "The quick brown fox jumps over the lazy dog",
      maxWidth: 100
    )
    let narrower = TextMeasureRequest(
      text: "The quick brown fox jumps over the lazy dog",
      maxWidth: 60
    )

    let wideSize = engine.measureText(wide)
    let narrowSize = engine.measureText(narrow)
    let narrowerSize = engine.measureText(narrower)

    XCTAssertEqual(spy.textRequests.count, 3)
    // Height-for-width monotonicity: narrowing width never overflows maxWidth and increases height.
    XCTAssertLessThanOrEqual(narrowSize.width, 100)
    XCTAssertLessThanOrEqual(narrowerSize.width, 60)
    XCTAssertGreaterThan(narrowSize.height, wideSize.height)
    XCTAssertGreaterThanOrEqual(narrowerSize.height, narrowSize.height)

    // Repeat identical queries: strictly cached (0 new measurer calls).
    XCTAssertEqual(engine.measureText(wide), wideSize)
    XCTAssertEqual(engine.measureText(narrow), narrowSize)
    XCTAssertEqual(engine.measureText(narrower), narrowerSize)
    XCTAssertEqual(spy.textRequests.count, 3)
  }

  @MainActor
  func testControlMeasurementCacheAndKinds() async {
    StateRegistry.shared.reset()
    let spy = SpyLeafMeasurer()
    let engine = LayoutEngine(leafMeasurer: spy)

    let view = VStack(spacing: 8) {
      Button("Save") {}
        .controlSize(.regular)
      Button("Small") {}
        .controlSize(.small)
      TextField("Search", text: .constant("Query"))
      SecureField("Password", text: .constant("secret"))
      TextField("Notes", text: .constant("Line 1"), axis: .vertical)
    }

    var tree1 = normalize(_render(view, path: ViewPath()))
    resolveEnvironment(&tree1)
    engine.layout(root: &tree1, in: Size(width: 300, height: 400))

    let kinds = Set(spy.controlRequests.map(\.kind))
    XCTAssertTrue(kinds.contains(.button))
    XCTAssertTrue(kinds.contains(.textField))
    XCTAssertTrue(kinds.contains(.secureField))
    XCTAssertTrue(kinds.contains(.textEditor))
    XCTAssertTrue(spy.controlRequests.contains(where: { $0.kind == .button && $0.controlSize == .small }))
    XCTAssertTrue(spy.controlRequests.contains(where: { $0.kind == .button && $0.controlSize == .regular }))

    let countAfterFirst = spy.controlRequests.count
    XCTAssertGreaterThanOrEqual(countAfterFirst, 5)

    // Fresh tree with identical layout props hits the control cache with 0 re-measurements.
    var tree2 = normalize(_render(view, path: ViewPath()))
    resolveEnvironment(&tree2)
    engine.layout(root: &tree2, in: Size(width: 300, height: 400))
    XCTAssertEqual(spy.controlRequests.count, countAfterFirst)
  }

  @MainActor
  func testInvalidateCachesTriggersRemeasurement() async throws {
    StateRegistry.shared.reset()
    let spy = SpyLeafMeasurer()
    let engine = LayoutEngine(leafMeasurer: spy)
    let viewport = Size(width: 240, height: 120)

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(
        VStack(spacing: 4) {
          Text("Dynamic Scale")
          Button("Apply") {}
        }
      ),
      size: viewport,
      layoutEngine: engine
    )
    renderer.mount()

    let initialText = try XCTUnwrap(findNode(in: renderer.tree!, text: "Dynamic Scale"))
    let initialButton = try XCTUnwrap(findNode(in: renderer.tree!, text: "Apply"))
    let textCallsBefore = spy.textRequests.count
    let controlCallsBefore = spy.controlRequests.count
    XCTAssertGreaterThan(textCallsBefore, 0)
    XCTAssertGreaterThan(controlCallsBefore, 0)

    // Simulate display scale / system font scale change.
    spy.widthScale = 1.5
    renderer.resize(to: viewport, invalidateMeasurements: true)

    XCTAssertEqual(spy.invalidateCount, 1)
    XCTAssertGreaterThan(spy.textRequests.count, textCallsBefore)
    XCTAssertGreaterThan(spy.controlRequests.count, controlCallsBefore)

    let resizedText = try XCTUnwrap(findNode(in: renderer.tree!, text: "Dynamic Scale"))
    let resizedButton = try XCTUnwrap(findNode(in: renderer.tree!, text: "Apply"))
    XCTAssertEqual(resizedText.frame.width, initialText.frame.width * 1.5, accuracy: 1e-6)
    XCTAssertEqual(resizedButton.frame.width, initialButton.frame.width * 1.5, accuracy: 1e-6)
  }

  @MainActor
  func testPaintOnlyPropertyUpdatesTriggerStrictlyZeroRemeasurements() async throws {
    StateRegistry.shared.reset()

    struct PaintOnlyToggleView: View {
      @State private var highlighted = false
      var body: some View {
        VStack(spacing: 6) {
          Button("TogglePaint") { highlighted.toggle() }
          Text("Wrapped paragraph text that should never remeasure on recolor")
            .foregroundStyle(highlighted ? Color.red : Color.blue)
            .background(highlighted ? Color.yellow : Color.clear)
            .border(highlighted ? Color.green : Color.gray, width: highlighted ? 2 : 1)
            .shadow(color: .black.opacity(highlighted ? 0.4 : 0.1), radius: highlighted ? 6 : 2)
            .opacity(highlighted ? 0.6 : 1.0)
          Button("Action") {}
            .foregroundStyle(highlighted ? Color.white : Color.black)
            .opacity(highlighted ? 0.8 : 1.0)
          TextField("Hint", text: .constant("Stable"))
            .foregroundStyle(highlighted ? Color.orange : Color.primary)
            .opacity(highlighted ? 0.75 : 1.0)
        }
        .frame(width: 220, height: 300)
      }
    }

    let spy = SpyLeafMeasurer()
    let engine = LayoutEngine(leafMeasurer: spy)
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(PaintOnlyToggleView()),
      size: Size(width: 220, height: 300),
      layoutEngine: engine
    )
    renderer.mount()

    let textCallsAfterMount = spy.textRequests.count
    let controlCallsAfterMount = spy.controlRequests.count
    XCTAssertGreaterThan(textCallsAfterMount, 0)
    XCTAssertGreaterThan(controlCallsAfterMount, 0)

    let toggleBtn = try XCTUnwrap(findNode(in: renderer.tree!, text: "TogglePaint"))
    for _ in 0..<20 {
      renderer.performTap(toggleBtn.id)
    }

    XCTAssertEqual(
      spy.textRequests.count - textCallsAfterMount, 0,
      "Paint-only updates must trigger strictly 0 text re-measurements"
    )
    XCTAssertEqual(
      spy.controlRequests.count - controlCallsAfterMount, 0,
      "Paint-only updates must trigger strictly 0 control re-measurements"
    )

    // Also verify direct fresh-tree layout (new layoutIDs) with different paint properties
    // including attributed NativeTextRuns still triggers strictly 0 re-measurements.
    var runPropsA = NodeProps()
    runPropsA.text = "Hello World"
    runPropsA.textRuns = [
      NativeTextRun(text: "Hello ", font: .body, foreground: .red, background: .yellow, underline: false),
      NativeTextRun(text: "World", font: .body.bold(), foreground: .blue, strikethrough: false),
    ]
    runPropsA.foreground = .red
    runPropsA.background = .white
    runPropsA.borderColor = .gray
    runPropsA.borderWidth = 1
    runPropsA.opacity = 1.0
    runPropsA.shadows = [Shadow(color: .black, radius: 2, x: 0, y: 1)]

    var runPropsB = runPropsA
    runPropsB.textRuns = [
      NativeTextRun(text: "Hello ", font: .body, foreground: .green, background: .clear, underline: true),
      NativeTextRun(text: "World", font: .body.bold(), foreground: .orange, strikethrough: true),
    ]
    runPropsB.foreground = .purple
    runPropsB.background = .black
    runPropsB.borderColor = .blue
    runPropsB.borderWidth = 4
    runPropsB.opacity = 0.5
    runPropsB.shadows = [Shadow(color: .red, radius: 10, x: 3, y: 4)]

    var elA = Element(kind: .text, props: runPropsA)
    var elB = Element(kind: .text, props: runPropsB)
    engine.layout(root: &elA, in: Size(width: 200, height: 100))
    let afterFirstRunMeasure = spy.textRequests.count
    engine.layout(root: &elB, in: Size(width: 200, height: 100))
    XCTAssertEqual(spy.textRequests.count, afterFirstRunMeasure)
    XCTAssertEqual(elA.frame.size, elB.frame.size)
  }

  func testTwoGenerationCacheRespectsTextAndControlLimits() {
    let spy = SpyLeafMeasurer()
    let engine = LayoutEngine(leafMeasurer: spy)

    for i in 0..<2500 {
      _ = engine.measureText(TextMeasureRequest(text: "Text \(i)", maxWidth: 200))
    }
    XCTAssertLessThanOrEqual(engine.textMeasureCacheCount, 2048 * 2)

    for i in 0..<700 {
      _ = engine.measureControl(ControlMeasureRequest(kind: .button, label: "Btn \(i)"))
    }
    XCTAssertLessThanOrEqual(engine.controlMeasureCacheCount, 512 * 2)

    engine.invalidateMeasurements()
    XCTAssertEqual(engine.textMeasureCacheCount, 0)
    XCTAssertEqual(engine.controlMeasureCacheCount, 0)
    XCTAssertEqual(spy.invalidateCount, 1)
  }

  func testDeterministicLeafMeasurerHandlesAllControlKindsAndTruncation() {
    let measurer = DeterministicLeafMeasurer()

    let tail = measurer.layoutText(
      TextMeasureRequest(
        text: "ABCDEFGHIJKLMNOP",
        maxWidth: 48,
        lineLimit: 1,
        truncationMode: .tail
      )
    )
    XCTAssertTrue(tail.text.hasSuffix("…"))
    XCTAssertLessThanOrEqual(tail.size.width, 48)

    let head = measurer.layoutText(
      TextMeasureRequest(
        text: "ABCDEFGHIJKLMNOP",
        maxWidth: 48,
        lineLimit: 1,
        truncationMode: .head
      )
    )
    XCTAssertTrue(head.text.hasPrefix("…"))
    XCTAssertLessThanOrEqual(head.size.width, 48)

    let middle = measurer.layoutText(
      TextMeasureRequest(
        text: "ABCDEFGHIJKLMNOP",
        maxWidth: 48,
        lineLimit: 1,
        truncationMode: .middle
      )
    )
    XCTAssertTrue(middle.text.contains("…"))
    XCTAssertLessThanOrEqual(middle.size.width, 48)

    let controlKinds: [ControlMeasureKind] = [
      .button, .textField, .secureField, .textEditor,
      .toggle, .checkbox, .slider, .picker, .progressIndicator, .stepper, .custom("rating"),
    ]
    for kind in controlKinds {
      let size = measurer.measureControl(ControlMeasureRequest(kind: kind, label: "Item"))
      XCTAssertGreaterThan(size.width, 0, "Expected positive width for \(kind)")
      XCTAssertGreaterThan(size.height, 0, "Expected positive height for \(kind)")
    }
  }
}
