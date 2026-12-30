#if os(Windows)
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import XCTest

final class WinUILabelCenteringTests: XCTestCase {
  func testCorrectionIsLimitedToTheDefaultDesktopFace() {
    let correction = NativeAPILeafMeasurer.winUIBaselineCorrection
    XCTAssertEqual(correction(.system(size: 11)), 0)
    XCTAssertEqual(correction(.custom("Georgia", size: 17)), 0)
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    XCTAssertEqual(correction(measurer.resolvedLabelFont(.system(size: 13, weight: .thin))), 0)
    let body = correction(.system(size: 13))
    XCTAssertGreaterThan(body, 0)
    XCTAssertGreaterThan(correction(.system(size: 17)), body)
  }
}
#endif
