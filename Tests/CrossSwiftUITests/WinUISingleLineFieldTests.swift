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
}
#endif
