#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class WinUITextTruncationRegressionTests: XCTestCase {
  func testExactFitAndNativeTrimmingMargin() {
    let text = "A👨‍👩‍👧‍👦BC🇺🇸D"
    func render(_ mode: CrossSwiftUIRuntime.Text.TruncationMode, width: Double) -> String {
      DesktopTextTruncation.truncateWinUI(
        text: text, mode: mode, font: .system(size: 13), tracking: 0,
        availableWidth: width,
        measureNativeWidth: { candidate in Double(candidate.count * 10) + 1 })
    }
    for mode in [CrossSwiftUIRuntime.Text.TruncationMode.head, .middle, .tail] {
      XCTAssertEqual(render(mode, width: 60), text)
      XCTAssertEqual(render(mode, width: 0), text)
      XCTAssertEqual(render(mode, width: 5), "…")
    }
    XCTAssertEqual(render(.head, width: 50), "…C🇺🇸D")
    XCTAssertEqual(render(.tail, width: 50), "A👨‍👩‍👧‍👦BC…")
    let middle = render(.middle, width: 51)
    XCTAssertEqual(middle, "A👨‍👩‍👧‍👦…🇺🇸D")
    XCTAssertEqual(render(.middle, width: 80), text)
  }
}
#endif
