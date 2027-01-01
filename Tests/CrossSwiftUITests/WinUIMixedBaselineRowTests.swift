#if os(Windows)
@testable import CrossSwiftUI
@testable import CrossSwiftUIRuntime
import XCTest

final class WinUIMixedBaselineRowTests: XCTestCase {
  func testMixedBaselineRowPreservesTypographicBaselineAcrossFontSizes() throws {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    measurer.rasterScale = 1.5
    try XCTSkipUnless(
      measurer.resolvedLabelFont(.system(size: 13)).family == "Segoe UI Variable Small",
      "Segoe UI Variable is not installed on this Windows host"
    )

    // 11 pt and 24 pt mixed-size baseline texts keep their exact variable-face
    // baseline offsets without any extra row shift so both cap-bottoms stay
    // flush (50.667 pt vs macOS 51.000 pt at 150% scale).
    var small = NativeNodeProps()
    small.text = "H"
    small.font = .system(size: 11)
    let line11 = try XCTUnwrap(
      TextMeasureRequest(text: small.text, font: small.font).desktopLineHeight
    )
    let standaloneSmall = measurer.labelOverflow(small, height: line11)
    small.isMixedSizeBaselineText = true
    let mixedSmall = measurer.labelOverflow(small, height: line11)
    XCTAssertEqual(standaloneSmall, -0.5, accuracy: 0.0001)
    XCTAssertEqual(mixedSmall, standaloneSmall, accuracy: 0.0001)

    var large = NativeNodeProps()
    large.text = "H"
    large.font = .system(size: 24)
    let line24 = try XCTUnwrap(
      TextMeasureRequest(text: large.text, font: large.font).desktopLineHeight
    )
    let standaloneLarge = measurer.labelOverflow(large, height: line24)
    large.isMixedSizeBaselineText = true
    let mixedLarge = measurer.labelOverflow(large, height: line24)
    XCTAssertEqual(standaloneLarge, -1.0 / 1.5, accuracy: 0.0001)
    XCTAssertEqual(mixedLarge, standaloneLarge, accuracy: 0.0001)

    // 12 pt regular in a mixed-size baseline row preserves the -0.8 compact
    // typographic baseline instead of taking the standalone -0.4 optical shift.
    var medium = NativeNodeProps()
    medium.text = "H"
    medium.font = .system(size: 12)
    let line12 = try XCTUnwrap(
      TextMeasureRequest(text: medium.text, font: medium.font).desktopLineHeight
    )
    XCTAssertEqual(measurer.labelOverflow(medium, height: line12), -0.4, accuracy: 0.0001)
    medium.isMixedSizeBaselineText = true
    XCTAssertEqual(measurer.labelOverflow(medium, height: line12), -0.8, accuracy: 0.0001)

    // Resolved native frames reflect the preserved baseline offset directly.
    let logical = Rect(x: 10, y: 20, width: 60, height: line11)
    let frame = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text,
      logicalRect: logical,
      usesWinUI: true,
      centersNativeLabels: true,
      winUIOverflow: { measurer.labelOverflow(small, height: logical.height) }
    )
    XCTAssertEqual(frame.y, logical.origin.y - mixedSmall, accuracy: 0.0001)
  }

  func testPlainTextFastPathBailsWhenMixedBaselineFlagChanges() {
    var previous = NativeNodeProps()
    previous.text = "Before"
    previous.font = .system(size: 11)
    previous.isMixedSizeBaselineText = false

    var current = previous
    current.text = "After"
    current.isMixedSizeBaselineText = true

    XCTAssertFalse(
      NativeAPIViewBackend.canUsePlainTextFastPath(
        previous: previous, current: current, changed: .text)
    )
  }
}
#endif
