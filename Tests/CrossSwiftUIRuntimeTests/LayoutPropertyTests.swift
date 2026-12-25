import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

// MARK: - Hoisted Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

private indirect enum LayoutSpec {
  case fixed(width: Double, height: Double)
  case flex(minW: Double?, maxW: Double?, minH: Double?, maxH: Double?)
  case spacer(minLength: Double?)
  case text(String)
  case hStack(spacing: Double, children: [LayoutSpec])
  case vStack(spacing: Double, children: [LayoutSpec])
}

private struct SpecView: View {
  let spec: LayoutSpec

  var body: some View {
    switch spec {
    case .fixed(let w, let h):
      Color.blue.frame(width: w, height: h)
    case .flex(let minW, let maxW, let minH, let maxH):
      Color.green.frame(
        minWidth: minW.map { CGFloat($0) },
        maxWidth: maxW.map { CGFloat($0) },
        minHeight: minH.map { CGFloat($0) },
        maxHeight: maxH.map { CGFloat($0) }
      )
    case .spacer(let minLength):
      Spacer(minLength: minLength)
    case .text(let s):
      Text(s)
    case .hStack(let spacing, let children):
      HStack(spacing: spacing) {
        ForEach(Array(children.enumerated()), id: \.offset) { pair in
          SpecView(spec: pair.element)
        }
      }
    case .vStack(let spacing, let children):
      VStack(spacing: spacing) {
        ForEach(Array(children.enumerated()), id: \.offset) { pair in
          SpecView(spec: pair.element)
        }
      }
    }
  }
}

private struct FlexMixRowProbe: View {
  let fixedA: Double
  let fixedRange: Double
  let fixedB: Double
  let boundedMin: Double
  let boundedMax: Double
  let spacing: Double

  var body: some View {
    HStack(spacing: spacing) {
      Color.red.frame(width: fixedA, height: 24)
      Color.yellow.frame(minWidth: fixedRange, maxWidth: fixedRange, minHeight: 24, maxHeight: 24)
      Color.orange.frame(minWidth: boundedMin, maxWidth: boundedMax, minHeight: 24, maxHeight: 24)
      Color.blue.frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
      Color.purple.frame(width: fixedB, height: 24)
    }
  }
}

private struct X5AdaptiveVGridProbe: View {
  let minimum: CGFloat
  let maximum: CGFloat
  let spacing: CGFloat
  let itemCount: Int

  var body: some View {
    LazyVGrid(
      columns: [GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: spacing)],
      spacing: spacing
    ) {
      ForEach(0..<itemCount, id: \.self) { i in
        Text("Item \(i)").frame(height: 24)
      }
    }
  }
}

private struct X5AdaptiveHGridProbe: View {
  let minimum: CGFloat
  let maximum: CGFloat
  let spacing: CGFloat
  let itemCount: Int

  var body: some View {
    LazyHGrid(
      rows: [GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: spacing)],
      spacing: spacing
    ) {
      ForEach(0..<itemCount, id: \.self) { i in
        Text("Cell \(i)").frame(width: 40)
      }
    }
  }
}

private struct X11MinMaxFrameProbe: View {
  let minW: Double
  let maxW: Double
  let minH: Double
  let maxH: Double

  var body: some View {
    Color.blue
      .frame(minWidth: minW, maxWidth: maxW, minHeight: minH, maxHeight: maxH)
  }
}

private struct X11NegativeFrameProbe: View {
  let width: Double?
  let height: Double?

  var body: some View {
    Text("Neg")
      .frame(width: width.map { CGFloat($0) }, height: height.map { CGFloat($0) })
  }
}

private struct WrappingTextProbe: View {
  let text: String

  var body: some View {
    Text(text)
  }
}

private final class PropertyCJKMeasurer: LeafMeasurer {
  private let backing: DeterministicLeafMeasurer

  init() {
    self.backing = DeterministicLeafMeasurer()
    self.backing.singleLineTextMeasurer = { text, font in
      var w = 0.0
      for scalar in text.unicodeScalars {
        let wide =
          (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF)
          || (scalar.value >= 0x3000 && scalar.value <= 0x303F)
          || scalar.value >= 0x1F300
        w += wide ? 14.0 : 7.0
      }
      return Size(width: w, height: max(18.0, Double(font.size) * 1.35))
    }
  }

  func measureText(_ request: TextMeasureRequest) -> Size { backing.measureText(request) }
  func measureControl(_ request: ControlMeasureRequest) -> Size { backing.measureControl(request) }
  func invalidateCaches() { backing.invalidateCaches() }
}

// MARK: - Random Spec Generator

private func randomLayoutSpec(rng: inout SplitMix64, depth: Int) -> LayoutSpec {
  if depth <= 0 {
    switch rng.nextInt(in: 0...3) {
    case 0:
      return .fixed(
        width: rng.nextDouble(in: 8...80).rounded(),
        height: rng.nextDouble(in: 8...60).rounded()
      )
    case 1:
      let minW: Double? = rng.nextBool() ? rng.nextDouble(in: 10...50).rounded() : nil
      let maxW: Double? = rng.nextBool() ? .infinity : (minW.map { $0 + rng.nextDouble(in: 10...80).rounded() })
      let minH: Double? = rng.nextBool() ? rng.nextDouble(in: 10...40).rounded() : nil
      let maxH: Double? = rng.nextBool() ? .infinity : (minH.map { $0 + rng.nextDouble(in: 10...60).rounded() })
      return .flex(minW: minW, maxW: maxW, minH: minH, maxH: maxH)
    case 2:
      return .spacer(minLength: rng.nextBool() ? rng.nextDouble(in: 0...20).rounded() : nil)
    default:
      let words = ["Alpha", "Beta", "Gamma", "Short", "LongerLabel", "中文测试"]
      return .text(rng.nextChoice(words))
    }
  }
  let childCount = rng.nextInt(in: 2...5)
  let spacing = rng.nextDouble(in: 0...12).rounded()
  let children = (0..<childCount).map { _ in
    randomLayoutSpec(rng: &rng, depth: rng.nextBool(probability: 0.35) ? depth - 1 : 0)
  }
  return rng.nextBool()
    ? .hStack(spacing: spacing, children: children)
    : .vStack(spacing: spacing, children: children)
}

@MainActor
private func layoutElement<V: View>(
  _ view: V,
  in size: Size,
  leafMeasurer: (any LeafMeasurer)? = nil
) -> Element {
  var element = normalize(_render(view, path: ViewPath()))
  resolveEnvironment(&element)
  assignKeys(&element)
  LayoutEngine(leafMeasurer: leafMeasurer).layout(root: &element, in: size)
  return element
}

private func verifyStackInvariants(_ node: Element, hint: String, file: StaticString = #filePath, line: UInt = #line) {
  XCTAssertTrue(node.frame.minX.isFinite && node.frame.minY.isFinite, "Non-finite origin \(hint)", file: file, line: line)
  XCTAssertTrue(node.frame.width.isFinite && node.frame.height.isFinite, "Non-finite size \(hint)", file: file, line: line)
  XCTAssertGreaterThanOrEqual(node.frame.width, -1e-6, "Negative width \(hint)", file: file, line: line)
  XCTAssertGreaterThanOrEqual(node.frame.height, -1e-6, "Negative height \(hint)", file: file, line: line)

  let spacing = node.props.spacing
  if node.kind == .container(.horizontal), node.children.count > 1 {
    for i in 0..<(node.children.count - 1) {
      let lhs = node.children[i].frame
      let rhs = node.children[i + 1].frame
      XCTAssertGreaterThanOrEqual(
        rhs.minX + 0.5,
        lhs.maxX + spacing,
        "HStack sibling overlap/spacing violation at \(i): lhs=\(lhs) rhs=\(rhs) spacing=\(spacing) \(hint)",
        file: file,
        line: line
      )
    }
    let span = node.children.last!.frame.maxX - node.children.first!.frame.minX
    let expectedSum = node.children.reduce(0.0) { $0 + $1.frame.width } + spacing * Double(node.children.count - 1)
    XCTAssertEqual(span, expectedSum, accuracy: 1.0, "HStack span conservation failed \(hint)", file: file, line: line)
  } else if node.kind == .container(.vertical), node.children.count > 1 {
    for i in 0..<(node.children.count - 1) {
      let lhs = node.children[i].frame
      let rhs = node.children[i + 1].frame
      XCTAssertGreaterThanOrEqual(
        rhs.minY + 0.5,
        lhs.maxY + spacing,
        "VStack sibling overlap/spacing violation at \(i): lhs=\(lhs) rhs=\(rhs) spacing=\(spacing) \(hint)",
        file: file,
        line: line
      )
    }
    let span = node.children.last!.frame.maxY - node.children.first!.frame.minY
    let expectedSum = node.children.reduce(0.0) { $0 + $1.frame.height } + spacing * Double(node.children.count - 1)
    XCTAssertEqual(span, expectedSum, accuracy: 1.0, "VStack span conservation failed \(hint)", file: file, line: line)
  }

  for child in node.children {
    verifyStackInvariants(child, hint: hint, file: file, line: line)
  }
}

// MARK: - Test Suite

@MainActor
final class LayoutPropertyTests: XCTestCase {
  func testRandomNestedStacksFlexSurplusConservationAndNonOverlap() async {
    await runMainActorProperty(name: "nested-stacks-conservation", iterations: 50) { rng, _, hint in
      let spec = randomLayoutSpec(rng: &rng, depth: 2)
      let container = Size(
        width: rng.nextDouble(in: 120...640).rounded(),
        height: rng.nextDouble(in: 100...480).rounded()
      )
      let root = layoutElement(SpecView(spec: spec), in: container)
      verifyStackInvariants(root, hint: hint)
    }
  }

  func testStackWidthMonotonicity() async {
    await runMainActorProperty(name: "stack-width-monotonicity", iterations: 40) { rng, _, hint in
      let spec = randomLayoutSpec(rng: &rng, depth: 2)
      let w1 = rng.nextDouble(in: 120...320).rounded()
      let w2 = w1 + rng.nextDouble(in: 20...240).rounded()
      let h = rng.nextDouble(in: 160...400).rounded()

      let e1 = layoutElement(SpecView(spec: spec), in: Size(width: w1, height: h))
      let e2 = layoutElement(SpecView(spec: spec), in: Size(width: w2, height: h))

      XCTAssertGreaterThanOrEqual(
        e2.frame.width + 0.5,
        e1.frame.width,
        "Wider proposal shrank root width: w1=\(w1)->\(e1.frame.width), w2=\(w2)->\(e2.frame.width) \(hint)"
      )
    }
  }

  func testFixedRangeFlexChildrenNoSteal() async {
    await runMainActorProperty(name: "fixed-range-no-steal", iterations: 60) { rng, _, hint in
      let fixedA = rng.nextDouble(in: 20...70).rounded()
      let fixedRange = rng.nextDouble(in: 25...65).rounded()
      let fixedB = rng.nextDouble(in: 20...70).rounded()
      let boundedMin = rng.nextDouble(in: 20...50).rounded()
      let boundedMax = boundedMin + rng.nextDouble(in: 20...80).rounded()
      let spacing = rng.nextDouble(in: 0...12).rounded()
      let minRequired = fixedA + fixedRange + fixedB + boundedMin * 2 + spacing * 4
      let containerW = minRequired + rng.nextDouble(in: 10...260).rounded()

      let probe = FlexMixRowProbe(
        fixedA: fixedA,
        fixedRange: fixedRange,
        fixedB: fixedB,
        boundedMin: boundedMin,
        boundedMax: boundedMax,
        spacing: spacing
      )
      let root = layoutElement(probe, in: Size(width: containerW, height: 60))
      guard let stack = findNode(in: root, kind: .container(.horizontal)), stack.children.count == 5 else {
        XCTFail("Expected 5-child HStack \(hint)")
        return
      }

      let wA = stack.children[0].frame.width
      let wFixedRange = stack.children[1].frame.width
      let wBounded = stack.children[2].frame.width
      let wInf = stack.children[3].frame.width
      let wB = stack.children[4].frame.width

      XCTAssertEqual(wA, fixedA, accuracy: 0.5, "Fixed child A was stolen from \(hint)")
      XCTAssertEqual(wFixedRange, fixedRange, accuracy: 0.5, "Fixed-range (min==max) child was stolen from \(hint)")
      XCTAssertEqual(wB, fixedB, accuracy: 0.5, "Fixed child B was stolen from \(hint)")
      XCTAssertGreaterThanOrEqual(wBounded + 0.5, boundedMin, "Bounded flex fell below minWidth \(hint)")
      XCTAssertLessThanOrEqual(wBounded, boundedMax + 0.5, "Bounded flex exceeded maxWidth \(hint)")
      XCTAssertGreaterThanOrEqual(wInf, -0.5, "Infinite flex went negative \(hint)")

      let totalSpan = wA + wFixedRange + wBounded + wInf + wB + spacing * 4
      XCTAssertEqual(totalSpan, containerW, accuracy: 1.0, "Surplus not conserved across HStack \(hint)")
    }
  }

  func testX5LazyGridAdaptiveInfinityAndZeroMinimumNoTrap() async {
    let proposals: [(min: CGFloat, max: CGFloat, spacing: CGFloat, proposal: ProposedViewSize)] = [
      (100, .infinity, 8, .infinity),
      (100, .infinity, 8, ProposedViewSize(width: .infinity, height: 240)),
      (100, .infinity, 8, ProposedViewSize(width: 240, height: .infinity)),
      (0, .infinity, 0, ProposedViewSize(width: 300, height: 200)),
      (-10, 100, 0, ProposedViewSize(width: 300, height: 200)),
      (0, 50, -5, ProposedViewSize(width: 300, height: 200)),
      (.nan, .infinity, 8, ProposedViewSize(width: 300, height: 200)),
      (80, .infinity, .nan, ProposedViewSize(width: 300, height: 200)),
    ]

    let engine = LayoutEngine()
    for (idx, c) in proposals.enumerated() {
      var vEl = normalize(_render(X5AdaptiveVGridProbe(minimum: c.min, maximum: c.max, spacing: c.spacing, itemCount: 6), path: ViewPath()))
      resolveEnvironment(&vEl)
      let vSize = engine.sizeThatFits(vEl, proposal: c.proposal)
      XCTAssertTrue(Double(vSize.width).isFinite && Double(vSize.height).isFinite, "X5 VGrid non-finite sizeThatFits at case \(idx): \(vSize)")
      XCTAssertGreaterThanOrEqual(Double(vSize.width), 0, "X5 VGrid negative width at case \(idx)")
      XCTAssertGreaterThanOrEqual(Double(vSize.height), 0, "X5 VGrid negative height at case \(idx)")

      var hEl = normalize(_render(X5AdaptiveHGridProbe(minimum: c.min, maximum: c.max, spacing: c.spacing, itemCount: 6), path: ViewPath()))
      resolveEnvironment(&hEl)
      let hSize = engine.sizeThatFits(hEl, proposal: c.proposal)
      XCTAssertTrue(Double(hSize.width).isFinite && Double(hSize.height).isFinite, "X5 HGrid non-finite sizeThatFits at case \(idx): \(hSize)")
      XCTAssertGreaterThanOrEqual(Double(hSize.width), 0, "X5 HGrid negative width at case \(idx)")
      XCTAssertGreaterThanOrEqual(Double(hSize.height), 0, "X5 HGrid negative height at case \(idx)")

      if let pw = c.proposal.width, let ph = c.proposal.height, Double(pw).isFinite, Double(ph).isFinite {
        let vRoot = layoutElement(X5AdaptiveVGridProbe(minimum: c.min, maximum: c.max, spacing: c.spacing, itemCount: 6), in: Size(width: Double(pw), height: Double(ph)))
        for node in allNodes(vRoot) {
          XCTAssertTrue(node.frame.width.isFinite && node.frame.height.isFinite, "X5 VGrid non-finite frame at case \(idx)")
          XCTAssertGreaterThanOrEqual(node.frame.width, 0)
          XCTAssertGreaterThanOrEqual(node.frame.height, 0)
        }
      }
    }
  }

  func testX11MinGreaterThanMaxMeasurePlaceParityAndNegativeFrameClamping() async {
    await runMainActorProperty(name: "x11-min-max-parity", iterations: 60) { rng, _, hint in
      let minW = rng.nextDouble(in: 20...180).rounded()
      let maxW = rng.nextDouble(in: 20...180).rounded()
      let minH = rng.nextDouble(in: 20...140).rounded()
      let maxH = rng.nextDouble(in: 20...140).rounded()
      // Give the enclosing VStack enough space so stack compression doesn't mask child fit() vs measure() parity.
      let container = Size(
        width: max(minW, maxW) + rng.nextDouble(in: 10...140).rounded(),
        height: max(minH, maxH) + rng.nextDouble(in: 10...120).rounded()
      )

      // Measure the constrained view directly, and place it as a child of a VStack so `fit(...)`
      // sizes it rather than `layoutRoot` stretching the window root to `container`.
      let probe = X11MinMaxFrameProbe(minW: minW, maxW: maxW, minH: minH, maxH: maxH)
      var rawLeaf = normalize(_render(probe, path: ViewPath()))
      resolveEnvironment(&rawLeaf)
      assignKeys(&rawLeaf)

      let engine = LayoutEngine()
      let proposal = ProposedViewSize(width: container.width, height: container.height)
      let measured = engine.sizeThatFits(rawLeaf, proposal: proposal)

      let placedTree = layoutElement(VStack(spacing: 0) { probe }, in: container)
      guard let stack = findNode(in: placedTree, kind: .container(.vertical)),
        let placedChild = stack.children.first
      else {
        XCTFail("Expected placed child inside VStack \(hint)")
        return
      }

      XCTAssertEqual(
        Double(measured.width),
        placedChild.frame.width,
        accuracy: 0.5,
        "X11 measure/place width mismatch (minW=\(minW), maxW=\(maxW), proposal=\(container.width)) \(hint)"
      )
      XCTAssertEqual(
        Double(measured.height),
        placedChild.frame.height,
        accuracy: 0.5,
        "X11 measure/place height mismatch (minH=\(minH), maxH=\(maxH), proposal=\(container.height)) \(hint)"
      )
      XCTAssertGreaterThanOrEqual(placedChild.frame.width, 0, "X11 negative placed width \(hint)")
      XCTAssertGreaterThanOrEqual(placedChild.frame.height, 0, "X11 negative placed height \(hint)")
    }

    // Explicit X11 counterexample: minWidth=120 > maxWidth=80 and negative frame dimensions.
    let counterexample = X11MinMaxFrameProbe(minW: 120, maxW: 80, minH: 100, maxH: 50)
    var ceEl = normalize(_render(counterexample, path: ViewPath()))
    resolveEnvironment(&ceEl)
    let engine = LayoutEngine()
    let ceMeasured = engine.sizeThatFits(ceEl, proposal: ProposedViewSize(width: 200, height: 200))
    let cePlacedTree = layoutElement(VStack(spacing: 0) { counterexample }, in: Size(width: 200, height: 200))
    let ceChild = findNode(in: cePlacedTree, kind: .container(.vertical))?.children.first
    XCTAssertNotNil(ceChild)
    XCTAssertEqual(Double(ceMeasured.width), ceChild?.frame.width ?? -1, accuracy: 0.5)
    XCTAssertEqual(Double(ceMeasured.height), ceChild?.frame.height ?? -1, accuracy: 0.5)

    for (w, h) in [(-20.0, -15.0), (-0.5, 40.0), (50.0, -100.0)] {
      let negRoot = layoutElement(VStack { X11NegativeFrameProbe(width: w, height: h) }, in: Size(width: 200, height: 100))
      for node in allNodes(negRoot) {
        XCTAssertGreaterThanOrEqual(node.frame.width, 0, "X11 negative frameWidth leaked: \(node.frame)")
        XCTAssertGreaterThanOrEqual(node.frame.height, 0, "X11 negative frameHeight leaked: \(node.frame)")
      }
    }
  }

  func testCJKAndLongWordWrappingMonotonicity() async {
    let measurer = PropertyCJKMeasurer()
    let chunks = ["中文", "日本語", "한국어", "Supercalifragilistic", "🚀🧪", "word", "1234567890"]

    await runMainActorProperty(name: "cjk-wrap-monotonicity", iterations: 40) { rng, _, hint in
      let count = rng.nextInt(in: 3...14)
      var text = ""
      for _ in 0..<count {
        text.append(rng.nextChoice(chunks))
        if rng.nextBool(probability: 0.2) {
          text.append(" ")
        }
      }

      let wNarrow = rng.nextDouble(in: 60...140).rounded()
      let wWide = wNarrow + rng.nextDouble(in: 40...220).rounded()

      let eNarrow = layoutElement(WrappingTextProbe(text: text), in: Size(width: wNarrow, height: 2000), leafMeasurer: measurer)
      let eWide = layoutElement(WrappingTextProbe(text: text), in: Size(width: wWide, height: 2000), leafMeasurer: measurer)

      XCTAssertTrue(eNarrow.frame.width.isFinite && eNarrow.frame.height.isFinite, "Non-finite narrow text \(hint)")
      XCTAssertTrue(eWide.frame.width.isFinite && eWide.frame.height.isFinite, "Non-finite wide text \(hint)")
      XCTAssertGreaterThanOrEqual(
        eNarrow.frame.height + 0.5,
        eWide.frame.height,
        "Narrower text wrapped shorter than wider text: narrow(\(wNarrow))=\(eNarrow.frame.height) vs wide(\(wWide))=\(eWide.frame.height) \(hint)"
      )
    }
  }
}
