import XCTest
@testable import CrossSwiftUIRuntime

final class TextLineLimitEllipsisTests: XCTestCase {
  private func makeEngine(charWidth: Double = 10, lineHeight: Double = 20) -> LayoutEngine {
    LayoutEngine(textMeasurer: { text, _ in
      Size(width: Double(text.count) * charWidth, height: lineHeight)
    })
  }

  private func makeText(
    _ text: String,
    tracking: Double = 0,
    lineLimit: Int? = 2,
    lineSpacing: Double = 0,
    truncationMode: Text.TruncationMode = .tail
  ) -> Element {
    var props = NodeProps()
    props.text = text
    props.tracking = tracking
    props.lineLimit = lineLimit
    props.lineSpacing = lineSpacing
    props.truncationMode = truncationMode
    return Element(kind: .text, props: props)
  }

  func testTwoLineOverflowTailEllipsis() {
    let engine = makeEngine()

    var fullSecondLine = makeText("Alpha beta gamma12345 delta")
    engine.layout(root: &fullSecondLine, in: Size(width: 100, height: 200))
    XCTAssertEqual(fullSecondLine.props.renderedText, "Alpha beta\ngamma1234…")
    XCTAssertEqual(fullSecondLine.frame.width, 100, accuracy: 1e-6)
    XCTAssertEqual(fullSecondLine.frame.height, 40, accuracy: 1e-6)

    var shortSecondLine = makeText("Alpha beta gamma delta")
    engine.layout(root: &shortSecondLine, in: Size(width: 100, height: 200))
    XCTAssertEqual(shortSecondLine.props.renderedText, "Alpha beta\ngamma…")
    XCTAssertEqual(shortSecondLine.frame.width, 100, accuracy: 1e-6)
    XCTAssertEqual(shortSecondLine.frame.height, 40, accuracy: 1e-6)
  }

  func testWidenRestoresFullTextWithoutEllipsis() {
    let engine = makeEngine()
    let text = "Alpha beta gamma12345 delta"
    var element = makeText(text)

    engine.layout(root: &element, in: Size(width: 100, height: 200))
    XCTAssertEqual(element.props.renderedText, "Alpha beta\ngamma1234…")
    XCTAssertEqual(element.frame.width, 100, accuracy: 1e-6)
    XCTAssertEqual(element.frame.height, 40, accuracy: 1e-6)

    engine.layout(root: &element, in: Size(width: 160, height: 200))
    XCTAssertEqual(element.props.renderedText, "Alpha beta\ngamma12345 delta")
    XCTAssertEqual(element.frame.width, 160, accuracy: 1e-6)
    XCTAssertEqual(element.frame.height, 40, accuracy: 1e-6)

    engine.layout(root: &element, in: Size(width: 300, height: 200))
    XCTAssertEqual(element.props.renderedText, text)
    XCTAssertEqual(element.frame.width, 270, accuracy: 1e-6)
    XCTAssertEqual(element.frame.height, 20, accuracy: 1e-6)
  }

  func testPositiveTrackingTwoLineEllipsis() {
    let engine = makeEngine()
    let text = "Alpha beta12345 gamma"

    // Positive tracking budgets trailing letter spacing (12pt/char): 10 chars = 120 > 119, 9 chars = 108 <= 119.
    var tracked = makeText(text, tracking: 2.0, lineSpacing: 4)
    engine.layout(root: &tracked, in: Size(width: 119, height: 200))
    XCTAssertEqual(tracked.props.renderedText, "Alpha\nbeta1234…")
    XCTAssertEqual(tracked.frame.width, 108, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(tracked.frame.width, 119)
    XCTAssertEqual(tracked.frame.height, 44, accuracy: 1e-6)

    var untracked = makeText(text, tracking: 0, lineSpacing: 4)
    engine.layout(root: &untracked, in: Size(width: 119, height: 200))
    XCTAssertEqual(untracked.props.renderedText, "Alpha\nbeta12345…")
    XCTAssertEqual(untracked.frame.width, 100, accuracy: 1e-6)
    XCTAssertEqual(untracked.frame.height, 44, accuracy: 1e-6)
  }

  func testChineseAndEmojiGraphemeClustersStayIntact() throws {
    let engine = makeEngine()

    var zh = makeText("甲乙丙丁戊己庚辛壬癸")
    engine.layout(root: &zh, in: Size(width: 40, height: 200))
    XCTAssertEqual(zh.props.renderedText, "甲乙丙丁\n戊己庚…")
    XCTAssertEqual(zh.frame.width, 40, accuracy: 1e-6)
    XCTAssertEqual(zh.frame.height, 40, accuracy: 1e-6)

    let clusters: [Character] = ["👨‍👩‍👧‍👦", "👩‍💻", "🇨🇳", "👍🏽", "e\u{0301}", "🚀", "🎉", "🔥", "⭐"]
    var emoji = makeText(String(clusters))
    engine.layout(root: &emoji, in: Size(width: 40, height: 200))
    let rendered = try XCTUnwrap(emoji.props.renderedText)
    XCTAssertEqual(rendered, "👨‍👩‍👧‍👦👩‍💻🇨🇳👍🏽\ne\u{0301}🚀🎉…")
    XCTAssertEqual(emoji.frame.width, 40, accuracy: 1e-6)
    XCTAssertEqual(emoji.frame.height, 40, accuracy: 1e-6)
    let allowed = Set(clusters)
    for ch in rendered where ch != "\n" && ch != "…" {
      XCTAssertTrue(allowed.contains(ch), "Grapheme cluster split in: \(rendered)")
    }
  }

  func testExplicitNewlinesOverflowTailEllipsis() {
    let engine = makeEngine()
    let text = "Line one\nLine two\nLine three"

    var wide = makeText(text)
    engine.layout(root: &wide, in: Size(width: 200, height: 200))
    XCTAssertEqual(wide.props.renderedText, "Line one\nLine two…")
    XCTAssertEqual(wide.frame.width, 90, accuracy: 1e-6)
    XCTAssertEqual(wide.frame.height, 40, accuracy: 1e-6)

    var tight = makeText(text)
    engine.layout(root: &tight, in: Size(width: 80, height: 200))
    XCTAssertEqual(tight.props.renderedText, "Line one\nLine tw…")
    XCTAssertEqual(tight.frame.width, 80, accuracy: 1e-6)
    XCTAssertEqual(tight.frame.height, 40, accuracy: 1e-6)
  }
}
