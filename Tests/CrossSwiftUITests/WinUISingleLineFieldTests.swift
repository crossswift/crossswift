#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import XCTest

final class WinUISingleLineFieldTests: XCTestCase {
  func testOnlyAdjustsTheInnerSingleLineEditor() {
    var props = NativeNodeProps()
    func offset() -> Double { NativeAPIViewBackend.winUISingleLineTextFieldYOffset(props) }
    XCTAssertEqual(offset(), 0)
    props.plainTextField = true
    XCTAssertEqual(offset(), 0)
    props.hasDesktopFieldChrome = true
    let placeholder = offset()
    XCTAssertLessThan(placeholder, 0)
    props.secure = true
    XCTAssertEqual(offset(), placeholder)
    props.text = "abc"
    XCTAssertLessThan(offset(), placeholder)
    props.secure = false
    XCTAssertEqual(offset(), placeholder)
    props.multiline = true
    XCTAssertEqual(offset(), 0)
    props.multiline = false
    props.hasDesktopFieldChrome = false
    XCTAssertEqual(offset(), 0)
  }

  func testEditorCorrectionPreservesSizeAndSkipsOtherBackendsAndNodes() {
    let rect = CrossSwiftUIRuntime.Rect(x: 6, y: 3, width: 188, height: 18)
    for kind in [NativeNodeKind.textField, .container] {
      for winUI in [false, true] {
        let frame = NativeAPIViewBackend.resolvedNativeFrame(
          kind: kind, logicalRect: rect, usesWinUI: winUI, centersNativeLabels: winUI,
          winUITextFieldYOffset: { -1.5 })
        XCTAssertEqual(frame.x, 6)
        XCTAssertEqual(frame.y, winUI && kind == .textField ? 1.5 : 3)
        XCTAssertEqual(frame.width, 188)
        XCTAssertEqual(frame.height, 18)
      }
    }
  }

  func testHalfPixelPlaceholderOffsetRequiresPlaceholderAndStaysStableWhileTyping() {
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    props.plainTextField = true
    props.hasDesktopFieldChrome = true
    let biased = 13.0 - 1.0 / 64.0

    XCTAssertEqual(NativeAPIViewBackend.winUIEditorPointSize(props, scale: 1.5), biased)
    XCTAssertEqual(NativeAPIViewBackend.winUISingleLineTextFieldYOffset(props, scale: 1.5), -1.25)

    var typed = props
    typed.text = "a"
    XCTAssertEqual(NativeAPIViewBackend.winUIEditorPointSize(typed, scale: 1.5), biased)
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: props, current: typed, changed: .text, scale: 1.5))

    var withPlaceholder = props
    withPlaceholder.placeholder = "Name"
    XCTAssertEqual(
      NativeAPIViewBackend.winUISingleLineTextFieldYOffset(withPlaceholder, scale: 1.5),
      -1.25 - 1.0 / 1.5,
      accuracy: 1e-9
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: props, current: withPlaceholder, changed: .placeholder, scale: 1.5))

    var filledWithPlaceholder = withPlaceholder
    filledWithPlaceholder.text = "Hello"
    XCTAssertEqual(
      NativeAPIViewBackend.winUIEditorPointSize(filledWithPlaceholder, scale: 1.5), biased)
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: withPlaceholder, current: filledWithPlaceholder, changed: .text, scale: 1.5))

    var moreText = filledWithPlaceholder
    moreText.text = "Hello, world"
    XCTAssertEqual(NativeAPIViewBackend.winUIEditorPointSize(moreText, scale: 1.5), biased)
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: filledWithPlaceholder, current: moreText, changed: .text, scale: 1.5))
  }

  func testFocusRingInsetsAreRoundedBeforeTakingTheDifference() {
    for scale in [1.0, 1.25, 1.5, 1.75, 2.0] {
      XCTAssertEqual(NativeAPIViewBackend.winUIFieldBorderDelta(width: 1, scale: scale), 0)
      let delta = NativeAPIViewBackend.winUIFieldBorderDelta(width: 2, scale: scale)
      XCTAssertEqual(delta * scale, (2 * scale).rounded() - scale.rounded(), accuracy: 1e-9)
    }
    XCTAssertEqual(NativeAPIViewBackend.winUIFieldBorderDelta(width: 2, scale: 1.5), 1 / 1.5)
    XCTAssertEqual(NativeAPIViewBackend.winUIFieldBorderDelta(width: 2, scale: 0), 0)
  }

  func testFocusToggleDoesNotResetFontOrFrame() {
    var base = NativeNodeProps()
    base.font = .system(size: 13)
    base.plainTextField = true
    base.hasDesktopFieldChrome = true
    base.placeholder = "Name"

    var focused = base
    focused.focusRequested = true
    XCTAssertNil(
      NativeAPIViewBackend.winUIEditorPointSizeRefresh(
        previous: base, current: focused, changed: .textFieldFlags, scale: 1.5))
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: base, current: focused, changed: .textFieldFlags, scale: 1.5))

    var secure = base
    secure.secure = true
    XCTAssertEqual(
      NativeAPIViewBackend.winUIEditorPointSizeRefresh(
        previous: base, current: secure, changed: .textFieldFlags, scale: 1.5),
      13.0
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: base, current: secure, changed: .textFieldFlags, scale: 1.5))
  }

  func testScaleAndDynamicFontTransitions() {
    var props = NativeNodeProps()
    props.font = .system(size: 13)
    props.plainTextField = true
    props.hasDesktopFieldChrome = true
    props.placeholder = "Name"
    let biased = 13.0 - 1.0 / 64.0

    XCTAssertEqual(
      NativeAPIViewBackend.winUIEditorPointSizeOnScaleChange(props, from: 1.0, to: 1.5), biased)
    XCTAssertEqual(
      NativeAPIViewBackend.winUIEditorPointSizeOnScaleChange(props, from: 1.5, to: 2.0), 13.0)
    XCTAssertNil(
      NativeAPIViewBackend.winUIEditorPointSizeOnScaleChange(props, from: 1.0, to: 2.0))

    var resized = props
    resized.font = .system(size: 14)
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: props, current: resized, changed: .font, scale: 1.5))

    var larger = resized
    larger.font = .system(size: 16)
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredWinUITextFieldFrameUpdate(
        previous: resized, current: larger, changed: .font, scale: 1.5))
  }
}
#endif
