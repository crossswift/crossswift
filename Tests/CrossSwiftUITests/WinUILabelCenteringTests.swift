#if os(Windows)
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import XCTest

final class WinUILabelCenteringTests: XCTestCase {
  func testVariableFaceCompensationUsesTheSystemOpticalRanges() {
    let offset = NativeAPILeafMeasurer.winUIVariableBaselineOffset
    XCTAssertEqual(offset(9), 0)
    XCTAssertLessThan(offset(11), 0)
    XCTAssertEqual(offset(12), offset(13))
    XCTAssertLessThan(offset(13), offset(11))
    XCTAssertLessThan(offset(15), offset(13))
    XCTAssertEqual(offset(16), 0)
    XCTAssertEqual(offset(20), 0)
  }

  func testCorrectionIsLimitedToTheDefaultDesktopFace() throws {
    let correction = NativeAPILeafMeasurer.winUIBaselineCorrection
    XCTAssertEqual(correction(.system(size: 11)), 0)
    XCTAssertEqual(correction(.custom("Georgia", size: 17)), 0)
    let body = correction(.system(size: 13))
    XCTAssertGreaterThan(body, 0)
    XCTAssertGreaterThan(correction(.system(size: 17)), body)
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    try XCTSkipUnless(
      measurer.resolvedLabelFont(.system(size: 13)).family == "Segoe UI Variable Small",
      "Segoe UI Variable is not installed on this Windows host"
    )
    XCTAssertEqual(correction(measurer.resolvedLabelFont(.system(size: 13, weight: .thin))), 0)
  }

  func testExplicitBreaksUseTheSameLineBoxAndFaceAsOneLine() {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    let face = measurer.displayFont(text: "Hello", font: props.font, tracking: 0, hasRuns: false)
    for (sample, count) in [("One\nTwo", 2), ("One\r\nTwo", 2), ("One\n\nTwo", 3), ("One\n", 2)] {
      props.text = sample
      XCTAssertEqual(measurer.labelLineHeight(props), 16)
      XCTAssertEqual(
        measurer.displayFont(text: sample, font: props.font, tracking: 0, hasRuns: false), face)
      for spacing in [0.0, 2.0] {
        let request = TextMeasureRequest(text: sample, font: props.font, lineSpacing: spacing)
        let size = measurer.measureText(request)
        XCTAssertEqual(size.height, Double(count * 16) + Double(count - 1) * spacing, accuracy: 0.01)
      }
    }
    let limited = TextMeasureRequest(text: "One\nTwo\nThree", font: props.font, lineLimit: 2)
    XCTAssertEqual(measurer.measureText(limited).height, 32, accuracy: 0.01)
    props.text = "One\n中文"
    XCTAssertEqual(measurer.labelLineHeight(props), 0)
    props.text = "One\nTwo"
    measurer.usesWinUILabels = false
    XCTAssertEqual(measurer.labelLineHeight(props), 0)
  }

  func testButtonTitleOpticsDoNotMoveInlineBaselines() throws {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    measurer.rasterScale = 1.5
    try XCTSkipUnless(
      measurer.resolvedLabelFont(.system(size: 13)).family == "Segoe UI Variable Small",
      "Segoe UI Variable is not installed on this Windows host"
    )
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    props.text = "Submit"
    let inline = measurer.labelOverflow(props, height: 16)
    let title = measurer.labelOverflow(props, height: 16, isButtonTitle: true)
    XCTAssertEqual(inline - title, 1 / 1.5, accuracy: 0.001)
    props.text = "Apply"
    XCTAssertEqual(measurer.labelOverflow(props, height: 16), inline)
    XCTAssertEqual(measurer.labelOverflow(props, height: 16, isButtonTitle: true), inline)
    props.text = "Submit"
    XCTAssertEqual(measurer.labelOverflow(props, height: 32, isButtonTitle: true), inline)
    measurer.invalidateCaches()
    XCTAssertEqual(measurer.labelOverflow(props, height: 16, isButtonTitle: true), title)
  }

  func testPaddedTitleCompensatesOnlyForDownwardRounding() {
    let snap = NativeAPIViewBackend.winUITitleSnap
    XCTAssertEqual(snap(1, 1.5), 1.0 / 3, accuracy: 0.001)
    XCTAssertEqual(snap(2, 1.5), 0)
    XCTAssertEqual(snap(1, 1.25), 0)
    XCTAssertEqual(snap(1, 2), 0)
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    measurer.rasterScale = 1.5
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    for title in ["Automatic", "Bordered", "Prominent", "Save", "Apply"] {
      props.text = title
      let base = measurer.labelOverflow(props, height: 16, isButtonTitle: true)
      let adjusted = measurer.labelOverflow(
        props, height: 16, isButtonTitle: true, titleSnap: snap(1, 1.5))
      let hasShift = base != measurer.labelOverflow(props, height: 16)
      XCTAssertEqual(adjusted - base, hasShift ? 1.0 / 3 : 0, accuracy: 0.001)
    }
  }

  func testButtonTitleOpticsRequireTallAscenders() throws {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    measurer.rasterScale = 1.5
    try XCTSkipUnless(
      measurer.resolvedLabelFont(.system(size: 13)).family == "Segoe UI Variable Small",
      "Segoe UI Variable is not installed on this Windows host"
    )
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    props.text = "Action"
    let inline = measurer.labelOverflow(props, height: 16)
    for tall in ["Action", "Submit", "Bordered"] {
      props.text = tall
      XCTAssertEqual(measurer.labelOverflow(props, height: 16), inline)
      let shifted = measurer.labelOverflow(props, height: 16, isButtonTitle: true)
      XCTAssertEqual(inline - shifted, 1 / 1.5, accuracy: 0.001)
    }
    for capOrLower in ["Save", "OK", "Done", "more"] {
      props.text = capOrLower
      XCTAssertEqual(measurer.labelOverflow(props, height: 16), inline)
      XCTAssertEqual(measurer.labelOverflow(props, height: 16, isButtonTitle: true), inline)
    }
    for blank in ["   ", ""] {
      props.text = blank
      XCTAssertEqual(
        measurer.labelOverflow(props, height: 16, isButtonTitle: true),
        measurer.labelOverflow(props, height: 16)
      )
    }
    props.font = .system(size: 11)
    props.text = "Small"
    let inlineSmall = measurer.labelOverflow(props, height: 14)
    XCTAssertEqual(
      inlineSmall - measurer.labelOverflow(props, height: 14, isButtonTitle: true),
      1 / 1.5,
      accuracy: 0.001
    )
    props.text = "Save"
    XCTAssertEqual(measurer.labelOverflow(props, height: 14, isButtonTitle: true), inlineSmall)
  }

  func testTechnicalSymbolTitleDoesNotMoveFallbackScriptsOrEmoji() {
    let matches = NativeAPILeafMeasurer.isTechnicalSymbolTitle
    XCTAssertTrue(matches("Open (⌘O)"))
    XCTAssertTrue(matches("Remove ⌫"))
    for title in ["Open", "⌘", "打开 (⌘O)", "Open ⏰", "Cafe\u{301} ⌘"] {
      XCTAssertFalse(matches(title), title)
    }
  }

  func testEditorFontIsStableDuringEditingAndSkipsOtherControlTypes() {
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    props.hasDesktopFieldChrome = true
    props.plainTextField = true
    func size(_ scale: Double) -> Double {
      NativeAPIViewBackend.winUIEditorPointSize(props, scale: scale)
    }
    for scale in [1.0, 1.25, 1.75, 2.0] { XCTAssertEqual(size(scale), 13) }
    let fitted = size(1.5)
    XCTAssertLessThan(fitted, 13)
    XCTAssertGreaterThan(fitted, 12.98)
    for text in ["a", "apply", "中文", ""] {
      props.text = text
      XCTAssertEqual(size(1.5), fitted)
    }
    props.secure = true
    XCTAssertEqual(size(1.5), 13)
    props.secure = false
    props.multiline = true
    XCTAssertEqual(size(1.5), 13)
    props.multiline = false
    props.font = .custom("Georgia", size: 13)
    XCTAssertEqual(size(1.5), 13)
  }
}
#endif
