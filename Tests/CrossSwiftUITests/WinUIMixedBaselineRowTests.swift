#if os(Windows)
@testable import CrossSwiftUI
@testable import CrossSwiftUIRuntime
import XCTest

final class WinUIMixedBaselineRowTests: XCTestCase {
  func testMixedBaselineRowShiftMovesSingleLineSystemTextsUpByOnePhysicalPixel() {
    var small = NativeNodeProps()
    small.text = "Small"
    small.font = .system(size: 11)
    small.isMixedSizeBaselineText = true

    var large = NativeNodeProps()
    large.text = "Large"
    large.font = .system(size: 24)
    large.isMixedSizeBaselineText = true

    let scale = 1.5
    let expectedShift = 1.0 / scale
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(small, height: 14, isButtonTitle: false, scale: scale),
      expectedShift,
      accuracy: 0.0001
    )
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(large, height: 28, isButtonTitle: false, scale: scale),
      expectedShift,
      accuracy: 0.0001
    )

    let logical = Rect(x: 10, y: 20, width: 60, height: 14)
    let standaloneFrame = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text,
      logicalRect: logical,
      usesWinUI: true,
      centersNativeLabels: true,
      winUIOverflow: { -0.5 }
    )
    let mixedFrame = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text,
      logicalRect: logical,
      usesWinUI: true,
      centersNativeLabels: true,
      winUIOverflow: {
        -0.5 + NativeAPIViewBackend.winUIMixedBaselineRowShift(
          small, height: logical.height, isButtonTitle: false, scale: scale)
      }
    )
    XCTAssertEqual(standaloneFrame.y - mixedFrame.y, expectedShift, accuracy: 0.0001)
  }

  func testMixedBaselineRowShiftIgnoresStandaloneButtonsMultilineAndNonSystemText() {
    let scale = 1.5
    var props = NativeNodeProps()
    props.text = "Sample"
    props.font = .system(size: 11)

    // Standalone text (not in a mixed baseline row)
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(props, height: 14, isButtonTitle: false, scale: scale),
      0
    )

    props.isMixedSizeBaselineText = true
    // Button / control title
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(props, height: 14, isButtonTitle: true, scale: scale),
      0
    )
    // Two-line height
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(props, height: 28, isButtonTitle: false, scale: scale),
      0
    )
    // Custom font
    props.font = .custom("Georgia", size: 11)
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(props, height: 14, isButtonTitle: false, scale: scale),
      0
    )
    // Explicit tracking
    props.font = .system(size: 11)
    props.tracking = 0.5
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(props, height: 14, isButtonTitle: false, scale: scale),
      0
    )
    // Rich text runs
    props.tracking = 0
    props.textRuns = [NativeTextRun(text: "Sample")]
    XCTAssertEqual(
      NativeAPIViewBackend.winUIMixedBaselineRowShift(props, height: 14, isButtonTitle: false, scale: scale),
      0
    )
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
