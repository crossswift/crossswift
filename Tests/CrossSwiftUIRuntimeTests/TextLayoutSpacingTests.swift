import XCTest
@testable import CrossSwiftUIRuntime

final class TextLayoutSpacingTests: XCTestCase {
  private final class CountingMeasurer {
    let charWidth: Double
    let lineHeight: Double
    private(set) var calls: [(text: String, font: Font)] = []

    init(charWidth: Double = 10, lineHeight: Double = 20) {
      self.charWidth = charWidth
      self.lineHeight = lineHeight
    }

    var callCount: Int { calls.count }

    func measure(_ text: String, _ font: Font) -> Size {
      calls.append((text, font))
      return Size(width: Double(text.count) * charWidth, height: lineHeight)
    }
  }

  private func makeTextElement(
    _ text: String,
    tracking: Double = 0,
    lineLimit: Int? = nil,
    lineSpacing: Double = 0,
    truncationMode: Text.TruncationMode = .tail,
    fixedWidth: Bool = false
  ) -> Element {
    var props = NodeProps()
    props.text = text
    props.tracking = tracking
    props.lineLimit = lineLimit
    props.lineSpacing = lineSpacing
    props.truncationMode = truncationMode
    props.fixedWidth = fixedWidth
    return Element(kind: .text, props: props)
  }

  private func collectTextNodes(in node: Element) -> [Element] {
    var result: [Element] = []
    if node.kind == .text {
      result.append(node)
    }
    for child in node.children {
      result.append(contentsOf: collectTextNodes(in: child))
    }
    return result
  }

  // (a) Explicit two-line text (\n) with tracking and wrapping
  func testExplicitTwoLineTextRespectsTrackingAndWrapping() {
    let measurer = CountingMeasurer(charWidth: 10, lineHeight: 20)
    let engine = LayoutEngine(textMeasurer: measurer.measure)
    let text = "Alpha beta\nGamma delta"

    // Wide container: both tracking=0 and tracking=2 stay 2 lines, but tracking=2 is wider.
    var wideZero = makeTextElement(text, tracking: 0)
    engine.layout(root: &wideZero, in: Size(width: 200, height: 200))
    XCTAssertEqual(wideZero.props.renderedText, text)
    XCTAssertEqual(wideZero.frame.width, 110, accuracy: 1e-6)
    XCTAssertEqual(wideZero.frame.height, 40, accuracy: 1e-6)

    var widePositive = makeTextElement(text, tracking: 2.0, lineSpacing: 4)
    engine.layout(root: &widePositive, in: Size(width: 200, height: 200))
    XCTAssertEqual(widePositive.props.renderedText, text)
    XCTAssertEqual(widePositive.frame.width, 132, accuracy: 1e-6)
    XCTAssertEqual(widePositive.frame.height, 44, accuracy: 1e-6)

    // Width 115: fits tracking=0 in 2 lines (100, 110), forces tracking=2.0 (120, 132) to wrap into 4 lines.
    var narrowZero = makeTextElement(text, tracking: 0)
    engine.layout(root: &narrowZero, in: Size(width: 115, height: 200))
    XCTAssertEqual(narrowZero.props.renderedText, text)
    XCTAssertEqual(narrowZero.frame.width, 110, accuracy: 1e-6)
    XCTAssertEqual(narrowZero.frame.height, 40, accuracy: 1e-6)

    var narrowPositive = makeTextElement(text, tracking: 2.0)
    engine.layout(root: &narrowPositive, in: Size(width: 115, height: 200))
    XCTAssertEqual(narrowPositive.props.renderedText, "Alpha\nbeta\nGamma\ndelta")
    XCTAssertEqual(narrowPositive.frame.width, 60, accuracy: 1e-6)
    XCTAssertEqual(narrowPositive.frame.height, 80, accuracy: 1e-6)

    // Width 124: tracking=2.0 keeps line 1 (120 <= 124) and wraps line 2 (132 > 124); tracking=-0.5 stays 2 lines.
    var midPositive = makeTextElement(text, tracking: 2.0)
    engine.layout(root: &midPositive, in: Size(width: 124, height: 200))
    XCTAssertEqual(midPositive.props.renderedText, "Alpha beta\nGamma\ndelta")
    XCTAssertEqual(midPositive.frame.width, 120, accuracy: 1e-6)
    XCTAssertEqual(midPositive.frame.height, 60, accuracy: 1e-6)

    var midNegative = makeTextElement(text, tracking: -0.5)
    engine.layout(root: &midNegative, in: Size(width: 124, height: 200))
    XCTAssertEqual(midNegative.props.renderedText, text)
    XCTAssertEqual(midNegative.frame.width, 105, accuracy: 1e-6)
    XCTAssertEqual(midNegative.frame.height, 40, accuracy: 1e-6)
  }

  // (b) Constrained vs unconstrained width (including fixedSize)
  func testConstrainedAndUnconstrainedWidthWithTracking() throws {
    let measurer = CountingMeasurer(charWidth: 10, lineHeight: 20)
    let engine = LayoutEngine(textMeasurer: measurer.measure)
    let text = "One two three" // 13 chars -> 130pt at tracking=0, 156pt at tracking=2.0

    // Unconstrained via wide viewport: stays single line with full tracked width.
    var wide = makeTextElement(text, tracking: 2.0)
    engine.layout(root: &wide, in: Size(width: 400, height: 100))
    XCTAssertEqual(wide.props.renderedText, text)
    XCTAssertEqual(wide.frame.width, 156, accuracy: 1e-6)
    XCTAssertEqual(wide.frame.height, 20, accuracy: 1e-6)

    // Unconstrained via fixedSize inside a narrow frame: never wraps or truncates.
    StateRegistry.shared.reset()
    let fixedView = Text(text)
      .tracking(2.0)
      .fixedSize()
      .frame(width: 100)
    let fixedRenderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(fixedView),
      size: Size(width: 200, height: 100),
      layoutEngine: LayoutEngine(textMeasurer: measurer.measure)
    )
    fixedRenderer.mount()
    let fixedTree = try XCTUnwrap(fixedRenderer.tree)
    let fixedNode = try XCTUnwrap(collectTextNodes(in: fixedTree).first)
    XCTAssertEqual(fixedNode.props.renderedText, text)
    XCTAssertEqual(fixedNode.frame.width, 156, accuracy: 1e-6)
    XCTAssertEqual(fixedNode.frame.height, 20, accuracy: 1e-6)

    // Constrained to 140pt (between untracked 130pt and tracked 156pt):
    // tracking=0 stays single line, tracking=2.0 wraps into 2 lines.
    var constrainedZero = makeTextElement(text, tracking: 0)
    engine.layout(root: &constrainedZero, in: Size(width: 140, height: 100))
    XCTAssertEqual(constrainedZero.props.renderedText, text)
    XCTAssertEqual(constrainedZero.frame.width, 130, accuracy: 1e-6)
    XCTAssertEqual(constrainedZero.frame.height, 20, accuracy: 1e-6)

    var constrainedPositive = makeTextElement(text, tracking: 2.0)
    engine.layout(root: &constrainedPositive, in: Size(width: 140, height: 100))
    XCTAssertEqual(constrainedPositive.props.renderedText, "One two\nthree")
    XCTAssertEqual(constrainedPositive.frame.width, 84, accuracy: 1e-6)
    XCTAssertEqual(constrainedPositive.frame.height, 40, accuracy: 1e-6)

    // Constrained single-line with tracking=2.0 truncates instead of wrapping.
    var constrainedSingle = makeTextElement(
      text, tracking: 2.0, lineLimit: 1, truncationMode: .tail
    )
    engine.layout(root: &constrainedSingle, in: Size(width: 140, height: 100))
    XCTAssertEqual(constrainedSingle.frame.height, 20, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(constrainedSingle.frame.width, 140)
    XCTAssertTrue(constrainedSingle.props.renderedText?.hasSuffix("…") == true)
  }

  // (c) Same text across negative, zero, and positive tracking
  func testSameTextAcrossNegativeZeroAndPositiveTracking() throws {
    let measurer = CountingMeasurer(charWidth: 10, lineHeight: 20)
    let engine = LayoutEngine(textMeasurer: measurer.measure)
    let text = "Tracking" // 8 chars -> base 80pt

    var negative = makeTextElement(text, tracking: -1.5)
    var zero = makeTextElement(text, tracking: 0)
    var positive = makeTextElement(text, tracking: 2.5)
    engine.layout(root: &negative, in: Size(width: 300, height: 100))
    engine.layout(root: &zero, in: Size(width: 300, height: 100))
    engine.layout(root: &positive, in: Size(width: 300, height: 100))

    XCTAssertEqual(negative.frame.width, 69.5, accuracy: 1e-6)
    XCTAssertEqual(zero.frame.width, 80.0, accuracy: 1e-6)
    XCTAssertEqual(positive.frame.width, 100.0, accuracy: 1e-6)
    XCTAssertLessThan(negative.frame.width, zero.frame.width)
    XCTAssertLessThan(zero.frame.width, positive.frame.width)

    // Verify end-to-end Text.kerning modifier through Renderer + LayoutEngine(textMeasurer:).
    StateRegistry.shared.reset()
    let view = VStack(alignment: .leading, spacing: 0) {
      Text(text).kerning(-1.5)
      Text(text).kerning(0)
      Text(text).kerning(2.5)
    }
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(view),
      size: Size(width: 300, height: 200),
      layoutEngine: LayoutEngine(textMeasurer: measurer.measure)
    )
    renderer.mount()
    let nodes = collectTextNodes(in: try XCTUnwrap(renderer.tree))
    XCTAssertEqual(nodes.count, 3)
    XCTAssertEqual(nodes[0].frame.width, 69.5, accuracy: 1e-6)
    XCTAssertEqual(nodes[1].frame.width, 80.0, accuracy: 1e-6)
    XCTAssertEqual(nodes[2].frame.width, 100.0, accuracy: 1e-6)

    // Negative tracking can keep text on one line where zero tracking wraps.
    var tightZero = makeTextElement("Alpha beta", tracking: 0)
    var tightNegative = makeTextElement("Alpha beta", tracking: -1.0)
    engine.layout(root: &tightZero, in: Size(width: 92, height: 100))
    engine.layout(root: &tightNegative, in: Size(width: 92, height: 100))
    XCTAssertEqual(tightZero.props.renderedText, "Alpha\nbeta")
    XCTAssertEqual(tightZero.frame.height, 40, accuracy: 1e-6)
    XCTAssertEqual(tightNegative.props.renderedText, "Alpha beta")
    XCTAssertEqual(tightNegative.frame.width, 91, accuracy: 1e-6)
    XCTAssertEqual(tightNegative.frame.height, 20, accuracy: 1e-6)

    // Single character, empty string, and extreme negative tracking clamping.
    var singleNeg = makeTextElement("X", tracking: -3.0)
    var singlePos = makeTextElement("X", tracking: 3.0)
    var emptyPos = makeTextElement("", tracking: 3.0)
    var clampedNeg = makeTextElement("ABCD", tracking: -50.0)
    engine.layout(root: &singleNeg, in: Size(width: 100, height: 100))
    engine.layout(root: &singlePos, in: Size(width: 100, height: 100))
    engine.layout(root: &emptyPos, in: Size(width: 100, height: 100))
    engine.layout(root: &clampedNeg, in: Size(width: 100, height: 100))
    XCTAssertEqual(singleNeg.frame.width, 10, accuracy: 1e-6)
    XCTAssertEqual(singlePos.frame.width, 13, accuracy: 1e-6)
    XCTAssertEqual(emptyPos.frame.width, 0, accuracy: 1e-6)
    XCTAssertEqual(clampedNeg.frame.width, 0, accuracy: 1e-6)
  }

  // (d) Cache reuse for identical parameters and cache isolation across different tracking values
  func testCacheReuseAndIsolationAcrossTracking() {
    let measurer = CountingMeasurer(charWidth: 10, lineHeight: 20)
    let engine = LayoutEngine(textMeasurer: measurer.measure)
    let text = "Alpha beta\nGamma delta"
    let viewport = Size(width: 115, height: 200)

    // 1. Cold pass with tracking=0 populates cache.text and cache.singleLineText.
    var zeroA = makeTextElement(text, tracking: 0)
    engine.layout(root: &zeroA, in: viewport)
    XCTAssertEqual(zeroA.props.renderedText, text)
    XCTAssertEqual(zeroA.frame.width, 110, accuracy: 1e-6)
    XCTAssertEqual(zeroA.frame.height, 40, accuracy: 1e-6)
    let callsAfterZero = measurer.callCount
    XCTAssertGreaterThan(callsAfterZero, 0)

    // 2. Identical parameters hit cache.text with strictly zero extra measurer calls.
    var zeroB = makeTextElement(text, tracking: 0)
    engine.layout(root: &zeroB, in: viewport)
    XCTAssertEqual(zeroB.props.renderedText, zeroA.props.renderedText)
    XCTAssertEqual(zeroB.frame, zeroA.frame)
    XCTAssertEqual(measurer.callCount, callsAfterZero)

    // 3. Changing tracking on the same engine must not reuse the tracking=0 cache entry.
    var posA = makeTextElement(text, tracking: 2.0)
    engine.layout(root: &posA, in: viewport)
    XCTAssertEqual(posA.props.renderedText, "Alpha\nbeta\nGamma\ndelta")
    XCTAssertEqual(posA.frame.width, 60, accuracy: 1e-6)
    XCTAssertEqual(posA.frame.height, 80, accuracy: 1e-6)
    let callsAfterPos = measurer.callCount

    // 4. Repeating tracking=2.0 hits cache.text with zero extra measurer calls.
    var posB = makeTextElement(text, tracking: 2.0)
    engine.layout(root: &posB, in: viewport)
    XCTAssertEqual(posB.props.renderedText, posA.props.renderedText)
    XCTAssertEqual(posB.frame, posA.frame)
    XCTAssertEqual(measurer.callCount, callsAfterPos)

    // 5. Negative tracking is also isolated from both tracking=0 and tracking=2.0.
    var negA = makeTextElement(text, tracking: -1.0)
    engine.layout(root: &negA, in: viewport)
    XCTAssertEqual(negA.props.renderedText, text)
    XCTAssertEqual(negA.frame.width, 100, accuracy: 1e-6)
    XCTAssertEqual(negA.frame.height, 40, accuracy: 1e-6)
    let callsAfterNeg = measurer.callCount

    var negB = makeTextElement(text, tracking: -1.0)
    engine.layout(root: &negB, in: viewport)
    XCTAssertEqual(negB.props.renderedText, negA.props.renderedText)
    XCTAssertEqual(negB.frame, negA.frame)
    XCTAssertEqual(measurer.callCount, callsAfterNeg)

    // 6. Returning to tracking=0 still hits its cached layout with zero extra calls.
    var zeroC = makeTextElement(text, tracking: 0)
    engine.layout(root: &zeroC, in: viewport)
    XCTAssertEqual(zeroC.props.renderedText, text)
    XCTAssertEqual(zeroC.frame.width, 110, accuracy: 1e-6)
    XCTAssertEqual(zeroC.frame.height, 40, accuracy: 1e-6)
    XCTAssertEqual(measurer.callCount, callsAfterNeg)

    // 7. Invalidation clears the caches and triggers fresh measurement.
    engine.invalidateMeasurements()
    var afterInvalidate = makeTextElement(text, tracking: 0)
    engine.layout(root: &afterInvalidate, in: viewport)
    XCTAssertEqual(afterInvalidate.props.renderedText, text)
    XCTAssertGreaterThan(measurer.callCount, callsAfterNeg)
  }

  // (e) Single-line .head / .middle / .tail truncation (.middle preserves both ends and differs from .tail)
  func testSingleLineHeadMiddleAndTailTruncation() throws {
    let longText = "ABCDEFGHIJKLMNOP" // 16 chars
    let measurer = CountingMeasurer(charWidth: 10, lineHeight: 20)

    StateRegistry.shared.reset()
    let view = VStack(alignment: .leading, spacing: 0) {
      Text(longText).lineLimit(1).truncationMode(.head).frame(width: 80)
      Text(longText).lineLimit(1).truncationMode(.middle).frame(width: 80)
      Text(longText).lineLimit(1).truncationMode(.tail).frame(width: 80)
    }
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(view),
      size: Size(width: 200, height: 120),
      layoutEngine: LayoutEngine(textMeasurer: measurer.measure)
    )
    renderer.mount()

    let nodes = collectTextNodes(in: try XCTUnwrap(renderer.tree))
    XCTAssertEqual(nodes.count, 3)
    let head = try XCTUnwrap(nodes[0].props.renderedText)
    let middle = try XCTUnwrap(nodes[1].props.renderedText)
    let tail = try XCTUnwrap(nodes[2].props.renderedText)

    XCTAssertEqual(head, "…JKLMNOP")
    XCTAssertEqual(middle, "ABCD…NOP")
    XCTAssertEqual(tail, "ABCDEFG…")
    XCTAssertNotEqual(middle, tail)
    XCTAssertNotEqual(middle, head)
    XCTAssertTrue(middle.hasPrefix("A") && middle.hasSuffix("P"))
    XCTAssertFalse(middle.hasPrefix("…"))
    XCTAssertFalse(middle.hasSuffix("…"))

    // Verify truncation with positive tracking=2.0 (12pt per char -> 7 chars = 84pt <= 85pt).
    let engine = LayoutEngine(textMeasurer: measurer.measure)
    var trackedHead = makeTextElement(longText, tracking: 2.0, lineLimit: 1, truncationMode: .head)
    var trackedMiddle = makeTextElement(longText, tracking: 2.0, lineLimit: 1, truncationMode: .middle)
    var trackedTail = makeTextElement(longText, tracking: 2.0, lineLimit: 1, truncationMode: .tail)
    engine.layout(root: &trackedHead, in: Size(width: 85, height: 40))
    engine.layout(root: &trackedMiddle, in: Size(width: 85, height: 40))
    engine.layout(root: &trackedTail, in: Size(width: 85, height: 40))

    XCTAssertEqual(trackedHead.props.renderedText, "…KLMNOP")
    XCTAssertEqual(trackedMiddle.props.renderedText, "ABC…NOP")
    XCTAssertEqual(trackedTail.props.renderedText, "ABCDEF…")
    XCTAssertNotEqual(trackedMiddle.props.renderedText, trackedTail.props.renderedText)
    XCTAssertEqual(trackedMiddle.frame.width, 84, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(trackedMiddle.frame.width, 85)
  }

  // (f) Multi-scalar emoji grapheme clusters and Chinese characters are never split
  func testEmojiGraphemeClustersAndChineseAreNeverSplit() throws {
    let measurer = CountingMeasurer(charWidth: 10, lineHeight: 20)
    let engine = LayoutEngine(textMeasurer: measurer.measure)

    let emojiClusters: [Character] = [
      "👨‍👩‍👧‍👦", "👩‍💻", "🇨🇳", "👍🏽", "e\u{0301}", "🚀", "🎉", "🔥",
    ]
    let emojiSet = Set(emojiClusters)
    let emojiText = String(emojiClusters)
    XCTAssertEqual(emojiText.count, 8)
    XCTAssertGreaterThan("👨‍👩‍👧‍👦".unicodeScalars.count, 1)

    // Single-line truncation with tracking=2.0 in width 62 (5 clusters = 60pt <= 62pt).
    var emojiHead = makeTextElement(emojiText, tracking: 2.0, lineLimit: 1, truncationMode: .head)
    var emojiMiddle = makeTextElement(emojiText, tracking: 2.0, lineLimit: 1, truncationMode: .middle)
    var emojiTail = makeTextElement(emojiText, tracking: 2.0, lineLimit: 1, truncationMode: .tail)
    engine.layout(root: &emojiHead, in: Size(width: 62, height: 40))
    engine.layout(root: &emojiMiddle, in: Size(width: 62, height: 40))
    engine.layout(root: &emojiTail, in: Size(width: 62, height: 40))

    let renderedEmojiHead = try XCTUnwrap(emojiHead.props.renderedText)
    let renderedEmojiMiddle = try XCTUnwrap(emojiMiddle.props.renderedText)
    let renderedEmojiTail = try XCTUnwrap(emojiTail.props.renderedText)

    XCTAssertEqual(renderedEmojiHead, "…e\u{0301}🚀🎉🔥")
    XCTAssertEqual(renderedEmojiMiddle, "👨‍👩‍👧‍👦👩‍💻…🎉🔥")
    XCTAssertEqual(renderedEmojiTail, "👨‍👩‍👧‍👦👩‍💻🇨🇳👍🏽…")
    XCTAssertNotEqual(renderedEmojiMiddle, renderedEmojiTail)
    XCTAssertEqual(emojiMiddle.frame.width, 60, accuracy: 1e-6)

    for rendered in [renderedEmojiHead, renderedEmojiMiddle, renderedEmojiTail] {
      for ch in rendered where ch != "…" {
        XCTAssertTrue(emojiSet.contains(ch), "Grapheme cluster was split in: \(rendered)")
      }
    }

    // Wrapping multi-scalar emoji without spaces preserves every grapheme cluster intact.
    var emojiWrapped = makeTextElement(emojiText, tracking: 2.0)
    engine.layout(root: &emojiWrapped, in: Size(width: 38, height: 200))
    let emojiLines = try XCTUnwrap(emojiWrapped.props.renderedText)
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map(String.init)
    XCTAssertEqual(emojiLines.count, 3)
    XCTAssertEqual(emojiLines.joined(), emojiText)
    XCTAssertEqual(emojiWrapped.frame.width, 36, accuracy: 1e-6)
    XCTAssertEqual(emojiWrapped.frame.height, 60, accuracy: 1e-6)

    // Chinese characters: truncation (.head / .middle / .tail) and wrapping with tracking=2.0.
    let chinese = "甲乙丙丁戊己庚辛壬癸"
    var zhHead = makeTextElement(chinese, tracking: 2.0, lineLimit: 1, truncationMode: .head)
    var zhMiddle = makeTextElement(chinese, tracking: 2.0, lineLimit: 1, truncationMode: .middle)
    var zhTail = makeTextElement(chinese, tracking: 2.0, lineLimit: 1, truncationMode: .tail)
    engine.layout(root: &zhHead, in: Size(width: 74, height: 40))
    engine.layout(root: &zhMiddle, in: Size(width: 74, height: 40))
    engine.layout(root: &zhTail, in: Size(width: 74, height: 40))

    XCTAssertEqual(zhHead.props.renderedText, "…己庚辛壬癸")
    XCTAssertEqual(zhMiddle.props.renderedText, "甲乙丙…壬癸")
    XCTAssertEqual(zhTail.props.renderedText, "甲乙丙丁戊…")
    XCTAssertNotEqual(zhMiddle.props.renderedText, zhTail.props.renderedText)
    XCTAssertEqual(zhMiddle.frame.width, 72, accuracy: 1e-6)

    var zhWrapped = makeTextElement(chinese, tracking: 2.0)
    engine.layout(root: &zhWrapped, in: Size(width: 50, height: 200))
    XCTAssertEqual(zhWrapped.props.renderedText, "甲乙丙丁\n戊己庚辛\n壬癸")
    XCTAssertEqual(zhWrapped.frame.width, 48, accuracy: 1e-6)
    XCTAssertEqual(zhWrapped.frame.height, 60, accuracy: 1e-6)
  }

  // (g) Width recovery: narrow layout then widen restores full layout and renderedText
  func testWidthRecoveryRestoresLayoutAndRenderedText() throws {
    let measurer = CountingMeasurer(charWidth: 10, lineHeight: 20)
    let engine = LayoutEngine(textMeasurer: measurer.measure)
    let multiLine = "Alpha beta\nGamma delta"

    // Direct LayoutEngine recovery on the same element & engine.
    var element = makeTextElement(multiLine, tracking: 2.0)
    engine.layout(root: &element, in: Size(width: 115, height: 200))
    XCTAssertEqual(element.props.renderedText, "Alpha\nbeta\nGamma\ndelta")
    XCTAssertEqual(element.frame.width, 60, accuracy: 1e-6)
    XCTAssertEqual(element.frame.height, 80, accuracy: 1e-6)

    engine.layout(root: &element, in: Size(width: 240, height: 200))
    XCTAssertEqual(element.props.renderedText, multiLine)
    XCTAssertEqual(element.frame.width, 132, accuracy: 1e-6)
    XCTAssertEqual(element.frame.height, 40, accuracy: 1e-6)

    // End-to-end Renderer resize recovery for both middle-truncated single-line and wrapped two-line text.
    StateRegistry.shared.reset()
    let singleLine = "ABCDEFGHIJKLMNOP"
    let view = VStack(alignment: .leading, spacing: 0) {
      Text(singleLine)
        .tracking(2.0)
        .lineLimit(1)
        .truncationMode(.middle)
      Text(multiLine)
        .tracking(2.0)
    }
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(view),
      size: Size(width: 85, height: 200),
      layoutEngine: LayoutEngine(textMeasurer: measurer.measure)
    )
    renderer.mount()

    let narrowNodes = collectTextNodes(in: try XCTUnwrap(renderer.tree))
    XCTAssertEqual(narrowNodes.count, 2)
    XCTAssertEqual(narrowNodes[0].props.renderedText, "ABC…NOP")
    XCTAssertEqual(narrowNodes[0].frame.width, 84, accuracy: 1e-6)
    XCTAssertEqual(narrowNodes[0].frame.height, 20, accuracy: 1e-6)
    XCTAssertEqual(narrowNodes[1].props.renderedText, "Alpha\nbeta\nGamma\ndelta")
    XCTAssertEqual(narrowNodes[1].frame.width, 60, accuracy: 1e-6)
    XCTAssertEqual(narrowNodes[1].frame.height, 80, accuracy: 1e-6)

    // Widen viewport: both nodes recover full untruncated/unwrapped text and tracked dimensions.
    renderer.resize(to: Size(width: 240, height: 200))
    let wideNodes = collectTextNodes(in: try XCTUnwrap(renderer.tree))
    XCTAssertEqual(wideNodes.count, 2)
    XCTAssertEqual(wideNodes[0].props.renderedText, singleLine)
    XCTAssertEqual(wideNodes[0].frame.width, 192, accuracy: 1e-6)
    XCTAssertEqual(wideNodes[0].frame.height, 20, accuracy: 1e-6)
    XCTAssertEqual(wideNodes[1].props.renderedText, multiLine)
    XCTAssertEqual(wideNodes[1].frame.width, 132, accuracy: 1e-6)
    XCTAssertEqual(wideNodes[1].frame.height, 40, accuracy: 1e-6)

    // Narrow again and widen again to confirm repeatable recovery without stale cached placement.
    renderer.resize(to: Size(width: 85, height: 200))
    let narrowAgain = collectTextNodes(in: try XCTUnwrap(renderer.tree))
    XCTAssertEqual(narrowAgain[0].props.renderedText, "ABC…NOP")
    XCTAssertEqual(narrowAgain[1].props.renderedText, "Alpha\nbeta\nGamma\ndelta")

    renderer.resize(to: Size(width: 240, height: 200))
    let wideAgain = collectTextNodes(in: try XCTUnwrap(renderer.tree))
    XCTAssertEqual(wideAgain[0].props.renderedText, singleLine)
    XCTAssertEqual(wideAgain[0].frame.width, 192, accuracy: 1e-6)
    XCTAssertEqual(wideAgain[1].props.renderedText, multiLine)
    XCTAssertEqual(wideAgain[1].frame.width, 132, accuracy: 1e-6)
  }
}
