import XCTest
@testable import CrossSwiftUIRuntime

final class DesktopButtonFillTests: XCTestCase {
  private func resolve(_ scheme: ColorScheme, enabled: Bool, pressed: Bool = false) -> Color.Resolved {
    var env = EnvironmentValues()
    env.configureAppearance(.macOS27)
    env.colorScheme = scheme
    return DesktopButtonMetrics.background(enabled: enabled, pressed: pressed).resolve(in: env)
  }

  private func composite(_ color: Color.Resolved, over backdrop: UInt32) -> UInt32 {
    let a = Double(Int((Double(color.opacity) * 255).rounded())) / 255
    func channel(_ src: Float, _ shift: UInt32) -> UInt32 {
      let dst = Double((backdrop >> shift) & 0xFF)
      return UInt32((Double(src) * 255 * a + dst * (1 - a)).rounded())
    }
    return (channel(color.red, 16) << 16) | (channel(color.green, 8) << 8) | channel(color.blue, 0)
  }

  func testRestingFillsMatchMacOS27OnWhiteAndBlack() {
    let cases: [(ColorScheme, Bool, UInt32, UInt32)] = [
      (.light, true, 0xFFFFFF, 0xECECEC),
      (.light, false, 0xFFFFFF, 0xF5F5F5),
      (.dark, true, 0x000000, 0x131313),
      (.dark, false, 0x000000, 0x0A0A0A),
    ]
    for (scheme, enabled, backdrop, expected) in cases {
      let resolved = resolve(scheme, enabled: enabled)
      XCTAssertEqual(composite(resolved, over: backdrop), expected, "\(scheme) enabled=\(enabled)")
    }
  }

  func testPressedFillsAndDisabledPressSuppression() {
    let pressedCases: [(ColorScheme, Double, UInt32, UInt32)] = [
      (.light, 0.167, 0xFFFFFF, 0xD4D4D4),
      (.dark, 0.166, 0x000000, 0x2A2A2A),
    ]
    for (scheme, expectedAlpha, backdrop, expectedHex) in pressedCases {
      let pressed = resolve(scheme, enabled: true, pressed: true)
      XCTAssertEqual(Double(pressed.opacity), expectedAlpha, accuracy: 1e-5, "\(scheme)")
      XCTAssertEqual(composite(pressed, over: backdrop), expectedHex, "\(scheme)")
      XCTAssertEqual(resolve(scheme, enabled: false, pressed: true), resolve(scheme, enabled: false))
    }
  }

  func testRestingFillsBlendContinuouslyOverCustomBackdrop() {
    let cases: [(ColorScheme, Bool, UInt32, UInt32)] = [
      (.light, true, 0xCC9966, 0xBD8E5E),
      (.light, false, 0xCC9966, 0xC49362),
      (.dark, true, 0x336699, 0x4271A1),
      (.dark, false, 0x336699, 0x3B6C9D),
    ]
    for (scheme, enabled, backdrop, expected) in cases {
      let resolved = resolve(scheme, enabled: enabled)
      XCTAssertGreaterThan(resolved.opacity, 0)
      XCTAssertLessThan(resolved.opacity, 1)
      XCTAssertEqual(composite(resolved, over: backdrop), expected, "\(scheme) enabled=\(enabled)")
    }
  }
}
