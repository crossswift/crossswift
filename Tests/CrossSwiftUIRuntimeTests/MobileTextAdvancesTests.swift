import CrossSwiftUIRuntime
import XCTest

final class MobileTextAdvancesTests: XCTestCase {
  private func withCurrentEnvironment(
    _ environment: EnvironmentValues,
    _ body: () throws -> Void
  ) rethrows {
    let saved = EnvironmentValues.current
    EnvironmentValues.current = environment
    defer { EnvironmentValues.current = saved }
    try body()
  }

  private func explicitIOS27Environment() -> EnvironmentValues {
    var env = EnvironmentValues()
    env.configureAppearance(.iOS27)
    return env
  }

  func testRequiresExplicitIOS27Appearance() throws {
    let font = Font.system(size: 17, weight: .regular)
    let sample = "Settings"

    // Unconfigured default environment must not activate iOS 27 width targets.
    withCurrentEnvironment(EnvironmentValues()) {
      XCTAssertFalse(MobileTextAdvances.supports(sample, font: font))
      XCTAssertNil(MobileTextAdvances.referenceWidth(sample, font: font))
    }
    XCTAssertNil(MobileTextAdvances.referenceWidth(sample, font: font, environment: .default))

    // Explicit macOS 27 appearance must remain inactive.
    var macEnv = EnvironmentValues()
    macEnv.configureAppearance(.macOS27)
    withCurrentEnvironment(macEnv) {
      XCTAssertFalse(MobileTextAdvances.supports(sample, font: font))
      XCTAssertNil(MobileTextAdvances.referenceWidth(sample, font: font))
    }

    var desktopHostEnv = EnvironmentValues()
    desktopHostEnv.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    XCTAssertNil(MobileTextAdvances.referenceWidth(sample, font: font, environment: desktopHostEnv))

    // Explicit iOS 27 via configureAppearance, property assignment, or host env override activates.
    let iosEnv = explicitIOS27Environment()
    try withCurrentEnvironment(iosEnv) {
      XCTAssertTrue(MobileTextAdvances.supports(sample, font: font))
      let width = try XCTUnwrap(MobileTextAdvances.referenceWidth(sample, font: font))
      XCTAssertGreaterThan(width, 0)

      // Verify exact two-argument package signature can be referenced as a function value.
      let fn: (String, Font) -> Double? = MobileTextAdvances.referenceWidth
      XCTAssertEqual(try XCTUnwrap(fn(sample, font)), width, accuracy: 1e-12)
    }

    var propEnv = EnvironmentValues()
    propEnv.crossSwiftUIAppearance = .iOS27
    XCTAssertNotNil(MobileTextAdvances.referenceWidth(sample, font: font, environment: propEnv))
    propEnv.crossSwiftUIAppearance = .macOS27
    XCTAssertNil(MobileTextAdvances.referenceWidth(sample, font: font, environment: propEnv))

    var overrideEnv = EnvironmentValues()
    overrideEnv.configureHostAppearance(
      default: .macOS27,
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
    )
    XCTAssertNotNil(MobileTextAdvances.referenceWidth(sample, font: font, environment: overrideEnv))
  }

  func testAdvanceGroupStatisticsMatchIOS272Measurements() throws {
    let env = explicitIOS27Environment()

    struct FaceExpectation {
      let font: Font
      let lowercase: Double
      let narrow: Double
      let wide: Double
      let uppercase: Double
      let digits: Double
      let punctuation: Double
      let spacedA: Double
      let solidA: Double
    }

    let cases: [FaceExpectation] = [
      FaceExpectation(
        font: .system(size: 15, weight: .regular),
        lowercase: 149.93408203125,
        narrow: 52.91748046875,
        wide: 95.6982421875,
        uppercase: 257.2412109375,
        digits: 88.447265625,
        punctuation: 55.224609375,
        spacedA: 106.875,
        solidA: 78.984375
      ),
      FaceExpectation(
        font: .system(size: 15, weight: .medium),
        lowercase: 153.8660717010498,
        narrow: 55.97524702548981,
        wide: 98.78420948982239,
        uppercase: 262.1857416629791,
        digits: 90.95981776714325,
        punctuation: 57.545127868652344,
        spacedA: 108.55093002319336,
        solidA: 81.56272888183594
      ),
      FaceExpectation(
        font: .system(size: 17, weight: .regular),
        lowercase: 166.93701171875,
        narrow: 57.98095703125,
        wide: 107.1298828125,
        uppercase: 287.2236328125,
        digits: 98.580078125,
        punctuation: 60.927734375,
        spacedA: 118.634765625,
        solidA: 88.1875
      ),
      FaceExpectation(
        font: .system(size: 17, weight: .medium),
        lowercase: 171.39326667785645,
        narrow: 61.446425795555115,
        wide: 110.6273124217987,
        uppercase: 292.82743430137634,
        digits: 101.42763721942902,
        punctuation: 63.557655334472656,
        spacedA: 120.53415298461914,
        solidA: 91.10963439941406
      ),
    ]

    try withCurrentEnvironment(env) {
      for item in cases {
        XCTAssertEqual(
          try XCTUnwrap(MobileTextAdvances.referenceWidth("aegoscdpxbquvhnkyz", font: item.font)),
          item.lowercase,
          accuracy: 0.35
        )
        XCTAssertEqual(
          try XCTUnwrap(MobileTextAdvances.referenceWidth("filijlrttfir", font: item.font)),
          item.narrow,
          accuracy: 0.2
        )
        // Repeating `wm` pairs carry pairwise kerning (~1.0-1.25 pt across 7 pairs).
        XCTAssertEqual(
          try XCTUnwrap(MobileTextAdvances.referenceWidth("wmwmwmwm", font: item.font)),
          item.wide,
          accuracy: 1.35
        )
        XCTAssertEqual(
          try XCTUnwrap(MobileTextAdvances.referenceWidth("ABCDEFGHIJKLMNOPQRSTUVWXYZ", font: item.font)),
          item.uppercase,
          accuracy: 0.01
        )
        XCTAssertEqual(
          try XCTUnwrap(MobileTextAdvances.referenceWidth("0123456789", font: item.font)),
          item.digits,
          accuracy: 0.6
        )
        XCTAssertEqual(
          try XCTUnwrap(MobileTextAdvances.referenceWidth(".,:-_!?/()", font: item.font)),
          item.punctuation,
          accuracy: 0.65
        )

        let modeledSpacedA = try XCTUnwrap(MobileTextAdvances.referenceWidth("A A A A A A A A", font: item.font))
        let modeledSolidA = try XCTUnwrap(MobileTextAdvances.referenceWidth("AAAAAAAA", font: item.font))
        XCTAssertEqual(modeledSpacedA - modeledSolidA, item.spacedA - item.solidA, accuracy: 0.01)
        XCTAssertEqual(modeledSolidA, item.solidA, accuracy: 0.01)
        XCTAssertEqual(modeledSpacedA, item.spacedA, accuracy: 0.01)
      }
    }
  }

  func testHoldoutPhrasesWithinOnePointPerFace() throws {
    let env = explicitIOS27Environment()

    let holdouts: [(Font, [(String, Double)])] = [
      (
        .system(size: 15, weight: .regular),
        [
          ("Settings and Privacy", 140.068359375),
          ("Warnings", 64.248046875),
          ("Continue", 61.70654296875),
          ("Width", 40.53955078125),
          ("Help", 31.7138671875),
          ("Cancel", 47.11669921875),
          ("Restore purchase", 119.97802734375),
          ("Release notes", 95.7568359375),
        ]
      ),
      (
        .system(size: 15, weight: .medium),
        [
          ("Settings and Privacy", 143.9238041639328),
          ("Warnings", 66.02335095405579),
          ("Continue", 63.37978720664978),
          ("Width", 41.70383870601654),
          ("Help", 32.534374594688416),
          ("Cancel", 48.25144350528717),
          ("Restore purchase", 123.15128266811371),
          ("Release notes", 98.09212625026703),
        ]
      ),
      (
        .system(size: 17, weight: .regular),
        [
          ("Settings and Privacy", 155.423828125),
          ("Warnings", 71.486328125),
          ("Continue", 68.60595703125),
          ("Width", 45.11474609375),
          ("Help", 35.2783203125),
          ("Cancel", 52.40283203125),
          ("Restore purchase", 133.31884765625),
          ("Release notes", 106.3662109375),
        ]
      ),
      (
        .system(size: 17, weight: .medium),
        [
          ("Settings and Privacy", 159.79333221912384),
          ("Warnings", 73.49833941459656),
          ("Continue", 70.50230050086975),
          ("Width", 46.43427240848541),
          ("Help", 36.20822870731354),
          ("Cancel", 53.68887555599213),
          ("Restore purchase", 136.91520369052887),
          ("Release notes", 109.0128732919693),
        ]
      ),
    ]

    try withCurrentEnvironment(env) {
      for (font, phrases) in holdouts {
        var maxError = 0.0
        for (phrase, expected) in phrases {
          let predicted = try XCTUnwrap(MobileTextAdvances.referenceWidth(phrase, font: font))
          let error = abs(predicted - expected)
          maxError = max(maxError, error)
          XCTAssertLessThanOrEqual(
            error,
            1.0,
            "\(phrase) at \(font.size)pt weight \(font.weight.value): predicted \(predicted) vs \(expected)"
          )
        }
        XCTAssertLessThanOrEqual(maxError, 1.0)
      }
    }
  }

  func testValidationAgainstMeasuredIOS272LatinSamples() throws {
    let env = explicitIOS27Environment()

    struct SampleValidation {
      let font: Font
      let okWidth: Double
      let settingsWidth: Double
      let formLabelWidth: Double
      let longWidth: Double
    }

    let validations: [SampleValidation] = [
      SampleValidation(
        font: .system(size: 15, weight: .regular),
        okWidth: 20.98388671875,
        settingsWidth: 56.6015625,
        formLabelWidth: 183.5888671875,
        longWidth: 415.8544921875
      ),
      SampleValidation(
        font: .system(size: 15, weight: .medium),
        okWidth: 21.3437819480896,
        settingsWidth: 58.435953855514526,
        formLabelWidth: 187.8928381204605,
        longWidth: 427.01527297496796
      ),
      SampleValidation(
        font: .system(size: 17, weight: .regular),
        okWidth: 23.44970703125,
        settingsWidth: 62.8203125,
        formLabelWidth: 204.0830078125,
        longWidth: 461.8388671875
      ),
      SampleValidation(
        font: .system(size: 17, weight: .medium),
        okWidth: 23.857588291168213,
        settingsWidth: 64.89928936958313,
        formLabelWidth: 208.9608415365219,
        longWidth: 474.4877520799637
      ),
    ]

    try withCurrentEnvironment(env) {
      for v in validations {
        let ok = try XCTUnwrap(MobileTextAdvances.referenceWidth("OK", font: v.font))
        let settings = try XCTUnwrap(MobileTextAdvances.referenceWidth("Settings", font: v.font))
        let formLabel = try XCTUnwrap(
          MobileTextAdvances.referenceWidth("Automatic Updates & Sync", font: v.font)
        )
        let longText = try XCTUnwrap(
          MobileTextAdvances.referenceWidth(
            "Native system font advance measurement without truncation",
            font: v.font
          )
        )

        XCTAssertEqual(ok, v.okWidth, accuracy: 0.01)
        XCTAssertEqual(settings, v.settingsWidth, accuracy: 0.2)
        XCTAssertEqual(formLabel, v.formLabelWidth, accuracy: 0.7)
        // 57-character sentence accumulates ~0.4% pairwise kerning across 56 pairs.
        XCTAssertEqual(longText, v.longWidth, accuracy: 2.2)
      }
    }
  }

  func testGeneralizationAcrossUnseenLatinInputs() throws {
    let env = explicitIOS27Environment()
    let regular15 = Font.system(size: 15, weight: .regular)
    let medium15 = Font.system(size: 15, weight: .medium)
    let regular17 = Font.system(size: 17, weight: .regular)
    let medium17 = Font.system(size: 17, weight: .medium)

    try withCurrentEnvironment(env) {
      // Short words, mixed-case identifiers, short digits, symbols, and whitespace.
      let unseenSamples = [
        "Save",
        "Cancel",
        "Delete",
        "Wi-Fi",
        "AirDrop",
        "iCloud+",
        "CrossSwiftUI",
        "42",
        "2026",
        "12:30",
        "99.9%",
        "$19.99",
        "v2.4.0",
        "Hello World",
        "  Trim  ",
      ]

      for text in unseenSamples {
        let w15r = try XCTUnwrap(MobileTextAdvances.referenceWidth(text, font: regular15))
        let w15m = try XCTUnwrap(MobileTextAdvances.referenceWidth(text, font: medium15))
        let w17r = try XCTUnwrap(MobileTextAdvances.referenceWidth(text, font: regular17))
        let w17m = try XCTUnwrap(MobileTextAdvances.referenceWidth(text, font: medium17))

        XCTAssertGreaterThan(w15r, 0, text)
        XCTAssertLessThan(w15r, w15m, "15 regular < 15 medium for \(text)")
        XCTAssertLessThan(w15m, w17r, "15 medium < 17 regular for \(text)")
        XCTAssertLessThan(w17r, w17m, "17 regular < 17 medium for \(text)")
      }

      // Whitespace-only and word-spacing linearity.
      let space17r = try XCTUnwrap(MobileTextAdvances.referenceWidth(" ", font: regular17))
      let threeSpaces17r = try XCTUnwrap(MobileTextAdvances.referenceWidth("   ", font: regular17))
      XCTAssertEqual(threeSpaces17r, 3 * space17r, accuracy: 1e-9)
      let space15r = try XCTUnwrap(MobileTextAdvances.referenceWidth(" ", font: regular15))
      let space15m = try XCTUnwrap(MobileTextAdvances.referenceWidth(" ", font: medium15))
      let space17m = try XCTUnwrap(MobileTextAdvances.referenceWidth(" ", font: medium17))
      XCTAssertLessThan(space15r, space17r)
      XCTAssertLessThan(space15m, space17m)

      let hello = try XCTUnwrap(MobileTextAdvances.referenceWidth("Hello", font: regular17))
      let world = try XCTUnwrap(MobileTextAdvances.referenceWidth("World", font: regular17))
      let helloWorld = try XCTUnwrap(MobileTextAdvances.referenceWidth("Hello World", font: regular17))
      XCTAssertEqual(helloWorld, hello + space17r + world, accuracy: 1e-9)

      // Composition-sensitive width ordering for equal-length strings proves the model
      // computes from target text glyphs rather than substituting a fixed English sample.
      let narrowStem = try XCTUnwrap(MobileTextAdvances.referenceWidth("ill", font: regular17))
      let narrowCrossbar = try XCTUnwrap(MobileTextAdvances.referenceWidth("fit", font: regular17))
      let normalLower = try XCTUnwrap(MobileTextAdvances.referenceWidth("cat", font: regular17))
      let upper = try XCTUnwrap(MobileTextAdvances.referenceWidth("CAT", font: regular17))
      let wideLower = try XCTUnwrap(MobileTextAdvances.referenceWidth("www", font: regular17))
      XCTAssertLessThan(narrowStem, narrowCrossbar)
      XCTAssertLessThan(narrowCrossbar, normalLower)
      XCTAssertLessThan(normalLower, upper)
      XCTAssertLessThan(upper, wideLower)

      // Repeated digits scale linearly while proportional SF Pro digits distinguish widths.
      let digit1 = try XCTUnwrap(MobileTextAdvances.referenceWidth("1", font: regular15))
      let digit7 = try XCTUnwrap(MobileTextAdvances.referenceWidth("7", font: regular15))
      let digit8 = try XCTUnwrap(MobileTextAdvances.referenceWidth("8", font: regular15))
      let fourSevens = try XCTUnwrap(MobileTextAdvances.referenceWidth("7777", font: regular15))
      XCTAssertLessThan(digit1, digit7)
      XCTAssertLessThan(digit7, digit8)
      XCTAssertEqual(fourSevens, 4 * digit7, accuracy: 1e-9)
    }
  }

  func testRejectsUnsupportedTextAndFonts() {
    let env = explicitIOS27Environment()
    let regular17 = Font.system(size: 17, weight: .regular)

    withCurrentEnvironment(env) {
      // Non-applicable text: empty, CJK, mixed CJK, emoji, non-ASCII Latin/symbols, multiline, tabs/controls.
      let rejectedTexts = [
        "",
        "系统字体宽度测量",
        "中文",
        "日本語",
        "한국어",
        "Hello 世界 · SwiftUI 6.0",
        "Build 🚀✅🎨 100%",
        "🚀",
        "café",
        "naïve",
        "Status · Active",
        "Loading…",
        "Non\u{00A0}Breaking",
        "Line 1\nLine 2",
        "\n",
        "Line 1\r\nLine 2",
        "Col1\tCol2",
        "Null\u{0000}Byte",
        "Del\u{007F}Char",
      ]
      for text in rejectedTexts {
        XCTAssertFalse(MobileTextAdvances.supports(text, font: regular17), "Should reject text: \(text)")
        XCTAssertNil(MobileTextAdvances.referenceWidth(text, font: regular17), "Should return nil for: \(text)")
      }

      // Non-applicable fonts: unsupported sizes, weights, italic, custom families, and non-default designs.
      var italic17 = Font.system(size: 17, weight: .regular)
      italic17.isItalic = true
      var italic15Medium = Font.system(size: 15, weight: .medium)
      italic15Medium.isItalic = true

      let rejectedFonts: [Font] = [
        .system(size: 11, weight: .regular),
        .system(size: 13, weight: .regular),
        .system(size: 14, weight: .regular),
        .system(size: 15.5, weight: .regular),
        .system(size: 16, weight: .medium),
        .system(size: 18, weight: .regular),
        .system(size: 20, weight: .regular),
        .system(size: 0, weight: .regular),
        .system(size: -17, weight: .regular),
        .system(size: .nan, weight: .regular),
        .system(size: .infinity, weight: .regular),
        .system(size: 15, weight: .light),
        .system(size: 15, weight: .semibold),
        .system(size: 15, weight: .bold),
        .system(size: 17, weight: .ultraLight),
        .system(size: 17, weight: .thin),
        .system(size: 17, weight: .light),
        .system(size: 17, weight: .semibold),
        .system(size: 17, weight: .bold),
        .system(size: 17, weight: .heavy),
        .system(size: 17, weight: .black),
        .system(size: 17, weight: Font.Weight(450)),
        italic17,
        italic15Medium,
        .custom("Helvetica", size: 17),
        .custom("SF Pro", size: 15),
        .custom("", size: 17),
        .system(size: 17, weight: .regular, design: .monospaced),
        .system(size: 17, weight: .regular, design: .serif),
        .system(size: 15, weight: .medium, design: .monospaced),
        .system(size: 15, weight: .medium, design: .serif),
      ]
      for font in rejectedFonts {
        XCTAssertFalse(MobileTextAdvances.supports("Settings", font: font), "Should reject font: \(font)")
        XCTAssertNil(MobileTextAdvances.referenceWidth("Settings", font: font), "Should return nil for: \(font)")
      }
    }
  }
}
