#if os(Windows)
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import XCTest

final class WinUIFontWeightResolutionTests: XCTestCase {
  private static let standardWeights: [Font.Weight] = [
    .ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black,
  ]

  func testWinUIResolvesDistinctFacesForMeasurementAndRendering() {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    var faces = Set<Font>()
    for weight in Self.standardWeights {
      let input = Font.system(size: 15, weight: weight)
      let display = measurer.displayFont(text: "Hello", font: input, tracking: 0, hasRuns: false)
      XCTAssertEqual(display.size, input.size)
      XCTAssertEqual(display, measurer.resolvedLabelFont(input))
      XCTAssertEqual(display, measurer.resolvedLabelFont(display))
      XCTAssertTrue(faces.insert(display).inserted)
      if weight == .regular { XCTAssertEqual(display, input) }
    }
    var custom = Font.custom("Georgia", size: 16)
    custom.weight = .ultraLight
    XCTAssertEqual(measurer.resolvedLabelFont(custom), custom)
    measurer.usesWinUILabels = false
    for weight in Self.standardWeights {
      let input = Font.system(size: 14, weight: weight)
      XCTAssertEqual(measurer.resolvedLabelFont(input), input)
    }
  }
}
#endif
