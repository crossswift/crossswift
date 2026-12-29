@testable import CrossSwiftUIRuntime
import XCTest

final class DesktopCompositingTests: XCTestCase {
  private func byte(_ v: Double) -> Int { Int(max(0, min(255, (v * 255).rounded()))) }

  private func blend(
    _ fill: Color, over backdrop: Color, premultiply: Color.DesktopPremultiply
  ) -> UInt32 {
    let a = byte(fill.opacity)
    func ch(_ src: Double, _ dst: Double) -> Int {
      let s = byte(src), d = byte(dst)
      let pm = premultiply == .nearest ? (s * a + 127) / 255 : ((s * a * 257 + 127) / 255) >> 8
      return min(255, pm + (d * (255 - a) + 127) / 255)
    }
    return UInt32((ch(fill.red, backdrop.red) << 16) | (ch(fill.green, backdrop.green) << 8)
      | ch(fill.blue, backdrop.blue))
  }

  func testDarkAndLightGray08MatchReferenceOnBothHosts() {
    let darkPane = Color(hex: 0x242123)
    let darkGray = Color(hex: 0x98989D, opacity: 0.08)
    let lightGray = Color(hex: 0x8E8E93, opacity: 0.08)
    XCTAssertEqual(lightGray.desktopFill(over: .white, premultiply: .cairo), lightGray)
    for mode: Color.DesktopPremultiply in [.cairo, .nearest] {
      let darkOnPane = darkGray.desktopFill(over: darkPane, premultiply: mode)
      XCTAssertEqual(darkOnPane.opacity, 0.08)
      XCTAssertEqual(blend(darkOnPane, over: darkPane, premultiply: mode), 0x2C2B2D)
      XCTAssertEqual(blend(darkGray.desktopFill(over: .white, premultiply: mode), over: .white, premultiply: mode), 0xF7F7F7)
      XCTAssertEqual(blend(lightGray.desktopFill(over: .white, premultiply: mode), over: .white, premultiply: mode), 0xF6F6F6)
      XCTAssertEqual(blend(lightGray.desktopFill(over: darkPane, premultiply: mode), over: darkPane, premultiply: mode), 0x2C2A2C)
    }
  }

  func testNeutralFillsOverTintedBackdropAndBlackHalfAlpha() {
    let darkPane = Color(hex: 0x242123)
    let primaryDark = Color(white: 1, opacity: 216.0 / 255.0)
    let secondaryDark = Color(white: 1, opacity: 140.0 / 255.0)
    let gray50 = Color(white: 0.5, opacity: 0.5)
    for mode: Color.DesktopPremultiply in [.cairo, .nearest] {
      XCTAssertEqual(blend(primaryDark.desktopFill(over: darkPane, premultiply: mode), over: darkPane, premultiply: mode), 0xDDDDDD)
      XCTAssertEqual(blend(secondaryDark.desktopFill(over: darkPane, premultiply: mode), over: darkPane, premultiply: mode), 0x9C9B9C)
      XCTAssertEqual(blend(gray50.desktopFill(over: darkPane, premultiply: mode), over: darkPane, premultiply: mode), 0x515051)
      let black50 = Color.black.opacity(0.5).desktopFill(over: .white, premultiply: mode)
      XCTAssertEqual(blend(black50, over: .white, premultiply: mode), 0x808080)
    }
  }

  func testHighChromaKeepsContinuousP3AndMidChromaTransitionsSmoothly() {
    for (rgb, opacity, shade, expected) in [
      (0x0088FF as UInt32, 0.85, 0.965, [62.0, 153, 254]),
      (0xFF8D28, 0.90, 0.965, [255.0, 152, 67]),
      (0x0091FF, 0.85, 0.17, [21.0, 130, 223]),
      (0xFF9230, 0.90, 0.17, [234.0, 136, 49]),
    ] {
      let paint = Color(hex: rgb, opacity: opacity)
      for mode: Color.DesktopPremultiply in [.nearest, .cairo] {
        let src = paint.desktopFill(over: Color(white: shade), premultiply: mode)
        XCTAssertEqual(src.opacity, opacity)
        for (c, want) in zip([src.red, src.green, src.blue], expected) {
          XCTAssertEqual((c * opacity + shade * (1 - opacity)) * 255, want, accuracy: 1)
        }
      }
    }
    let mid = Color(red: 0.45, green: 0.50, blue: 0.61, opacity: 0.25)
    let out = mid.desktopFill(over: Color(hex: 0x242123), premultiply: .cairo)
    XCTAssertEqual(out.opacity, 0.25)
    XCTAssertTrue((0...1).contains(out.red) && (0...1).contains(out.green) && (0...1).contains(out.blue))
  }

  func testGuardsAndClamping() {
    let darkPane = Color(hex: 0x242123)
    let dynamicGray = Color.gray.opacity(0.08)
    XCTAssertEqual(dynamicGray.desktopFill(over: darkPane, premultiply: .cairo), dynamicGray)
    let fill = Color(hex: 0x98989D, opacity: 0.08)
    XCTAssertEqual(fill.desktopFill(over: Color(hex: 0x242123, opacity: 0.9), premultiply: .cairo), fill)
    let tinyAlpha = Color(hex: 0x98989D, opacity: 0.001)
    XCTAssertEqual(tinyAlpha.desktopFill(over: darkPane, premultiply: .nearest), tinyAlpha)
    let out = Color(red: -0.2, green: 1.4, blue: 0.5, opacity: 0.2).desktopFill(over: darkPane, premultiply: .cairo)
    XCTAssertTrue(out.red.isFinite && (0...1).contains(out.red))
    XCTAssertTrue(out.green.isFinite && (0...1).contains(out.green))
    XCTAssertTrue(out.blue.isFinite && (0...1).contains(out.blue))
  }
}
