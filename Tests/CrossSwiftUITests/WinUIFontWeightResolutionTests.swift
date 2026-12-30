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
      XCTAssertEqual(display.isItalic, input.isItalic)
      XCTAssertEqual(display, measurer.resolvedLabelFont(input))
      XCTAssertEqual(display, measurer.resolvedLabelFont(display))
      XCTAssertTrue(faces.insert(display).inserted)
    }
    XCTAssertEqual(faces.count, Self.standardWeights.count)
    XCTAssertEqual(
      measurer.displayFont(text: "Hello", font: nil, tracking: 0, hasRuns: false),
      measurer.resolvedLabelFont(.body)
    )
    for weight in [Font.Weight.ultraLight, .regular, .semibold] {
      var custom = Font.custom("Georgia", size: 16)
      custom.weight = weight
      XCTAssertEqual(measurer.resolvedLabelFont(custom), custom)
    }
    measurer.usesWinUILabels = false
    for weight in Self.standardWeights {
      let input = Font.system(size: 14, weight: weight)
      XCTAssertEqual(measurer.resolvedLabelFont(input), input)
    }
  }

  func testWinUIUsesCompositeFallbackForMixedScripts() {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    for weight in Self.standardWeights {
      let font = Font.system(size: 13, weight: weight)
      for sample in ["汉字", "Latin 与中文", "Emoji 🌍"] {
        XCTAssertEqual(measurer.displayFont(text: sample, font: font, tracking: 0, hasRuns: false), font)
      }
    }
    let other = Font.system(size: 13, weight: .init(450))
    XCTAssertEqual(measurer.resolvedLabelFont(other), other)
  }
}
#endif
