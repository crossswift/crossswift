import XCTest
@testable import CrossSwiftUIRuntime

/// Directly tests `HarmonyMobileTextTracking` (shared by `HarmonyLeafMeasurer`
/// and `HarmonyBackend`), covering explicit `.iOS27` gating, tracking bounds,
/// single-cache reuse, width constraints, protected text shapes, and control
/// isolation without duplicating production logic.
final class HarmonyMobileTextTrackingTests: XCTestCase {
  private func harmonyPhoneEnvironment(
    processEnvironment: [String: String] = [:]
  ) -> EnvironmentValues {
    var env = EnvironmentValues()
    env.configureHostAppearance(
      default: .iOS27,
      processEnvironment: processEnvironment,
      disablesNativeControlOverrides: false
    )
    return env
  }

  private func harmonyDesktopEnvironment(
    processEnvironment: [String: String] = [:]
  ) -> EnvironmentValues {
    var env = EnvironmentValues()
    env.configureHostAppearance(
      default: .macOS27,
      processEnvironment: processEnvironment
    )
    return env
  }

  private func makeTracker(
    environment: EnvironmentValues,
    isEnabled: Bool = true,
    nativeWidthScale: Double = 1.15,
    nativeSucceeds: Bool = true,
    onNativeMeasure: @escaping () -> Void = {}
  ) -> HarmonyMobileTextTracking {
    HarmonyMobileTextTracking(
      environment: environment,
      isEnabled: isEnabled
    ) { text, font in
      onNativeMeasure()
      let logicalWidth = Double(text.count) * Double(font.size) * 0.52 * nativeWidthScale
      let logicalHeight = Double(font.size) * 1.25
      guard nativeSucceeds else {
        return HarmonyMobileTextTracking.NativeLine(
          nativeWidth: nil,
          size: Size(width: Double(text.count) * Double(font.size) * 0.6 + 3, height: Double(font.size))
        )
      }
      return HarmonyMobileTextTracking.NativeLine(
        nativeWidth: (logicalWidth > 0 && logicalHeight > 0) ? logicalWidth : nil,
        size: Size(width: logicalWidth.rounded(.up) + 3, height: logicalHeight.rounded(.up))
      )
    }
  }

  func testExplicitIOS27AppearanceGateMatchesHarmonyHostDefaults() {
    let phoneEnv = harmonyPhoneEnvironment()
    let desktopEnv = harmonyDesktopEnvironment()
    let phoneOverridden = harmonyPhoneEnvironment(
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "macOS27"]
    )
    let unconfigured = EnvironmentValues()

    XCTAssertTrue(phoneEnv.usesConfiguredIOS27Appearance)
    XCTAssertFalse(desktopEnv.usesConfiguredIOS27Appearance)
    XCTAssertFalse(phoneOverridden.usesConfiguredIOS27Appearance)
    XCTAssertFalse(unconfigured.usesConfiguredIOS27Appearance)

    let face = Font.system(size: 17, weight: .regular)
    XCTAssertTrue(MobileTextAdvances.supports("Hello World", font: face, environment: phoneEnv))
    XCTAssertNotNil(MobileTextAdvances.referenceWidth("Hello World", font: face, environment: phoneEnv))
    XCTAssertFalse(MobileTextAdvances.supports("Hello World", font: face, environment: desktopEnv))
    XCTAssertNil(MobileTextAdvances.referenceWidth("Hello World", font: face, environment: desktopEnv))
    XCTAssertFalse(MobileTextAdvances.supports("Hello World", font: face, environment: phoneOverridden))
    XCTAssertFalse(MobileTextAdvances.supports("Hello World", font: face, environment: unconfigured))
  }

  func testTrackingDeltaDeadbandClampingAndInvalidInputs() {
    // Within 0.25 pt deadband -> 0.
    XCTAssertEqual(
      HarmonyMobileTextTracking.trackingDelta(reference: 60.20, measured: 60.0, gaps: 5, size: 17),
      0
    )
    XCTAssertEqual(
      HarmonyMobileTextTracking.trackingDelta(reference: 59.80, measured: 60.0, gaps: 5, size: 17),
      0
    )

    // Moderate negative/positive delta distributed across gaps.
    XCTAssertEqual(
      HarmonyMobileTextTracking.trackingDelta(reference: 60.0, measured: 64.0, gaps: 8, size: 17),
      -0.5,
      accuracy: 1e-12
    )
    XCTAssertEqual(
      HarmonyMobileTextTracking.trackingDelta(reference: 64.0, measured: 60.0, gaps: 8, size: 17),
      0.5,
      accuracy: 1e-12
    )

    // Clamped to +/- 6% of font size.
    XCTAssertEqual(
      HarmonyMobileTextTracking.trackingDelta(reference: 30.0, measured: 80.0, gaps: 4, size: 17),
      -17.0 * 0.06,
      accuracy: 1e-12
    )
    XCTAssertEqual(
      HarmonyMobileTextTracking.trackingDelta(reference: 80.0, measured: 30.0, gaps: 4, size: 15),
      15.0 * 0.06,
      accuracy: 1e-12
    )

    // Negligible per-gap adjustments (< 1e-4 vp) snap to 0 so ArkTS never sees scientific notation.
    XCTAssertEqual(
      HarmonyMobileTextTracking.trackingDelta(reference: 60.3, measured: 60.0, gaps: 10_000, size: 17),
      0
    )

    // Invalid / non-finite / non-positive arguments return 0.
    XCTAssertEqual(HarmonyMobileTextTracking.trackingDelta(reference: 60, measured: 65, gaps: 0, size: 17), 0)
    XCTAssertEqual(HarmonyMobileTextTracking.trackingDelta(reference: .nan, measured: 65, gaps: 5, size: 17), 0)
    XCTAssertEqual(HarmonyMobileTextTracking.trackingDelta(reference: 60, measured: 0, gaps: 5, size: 17), 0)
    XCTAssertEqual(HarmonyMobileTextTracking.trackingDelta(reference: 60, measured: 65, gaps: 5, size: 0), 0)
  }

  func testSingleCacheReusesNativeMetricsAcrossLayoutRenderingAndEnvChanges() {
    let phoneEnv = harmonyPhoneEnvironment()
    let desktopEnv = harmonyDesktopEnvironment()
    var nativeCalls = 0
    let tracker = makeTracker(environment: phoneEnv) { nativeCalls += 1 }
    let engine = LayoutEngine(leafMeasurer: tracker)
    let face = Font.system(size: 17, weight: .regular)

    var props = NodeProps()
    props.text = "Hello World"
    props.font = face
    var element = Element(kind: .text, props: props)
    engine.layout(root: &element, in: Size(width: 390, height: 100))

    XCTAssertEqual(nativeCalls, 1)

    let tracking = tracker.trackingForRenderedText(
      element.props.renderedText ?? element.props.text,
      font: element.props.font,
      tracking: element.props.tracking,
      hasRuns: !element.props.textRuns.isEmpty,
      layoutSize: element.frame.size,
      lineLimit: element.props.lineLimit
    )
    XCTAssertNotEqual(tracking, 0)

    // Per-frame snapshot tracking reads must hit the single cache with 0 native calls.
    for _ in 0..<20 {
      XCTAssertEqual(
        tracker.trackingForRenderedText(
          element.props.renderedText ?? element.props.text,
          font: element.props.font,
          tracking: element.props.tracking,
          hasRuns: !element.props.textRuns.isEmpty,
          layoutSize: element.frame.size,
          lineLimit: element.props.lineLimit
        ),
        tracking
      )
    }
    XCTAssertEqual(nativeCalls, 1)

    // Switching to Harmony desktop / unconfigured disables calibration immediately
    // and reuses cached raw native metrics without re-measuring. Negative tracking
    // never shrinks measured width below the native single-line floor.
    tracker.environment = desktopEnv
    let uncalibratedSize = tracker.measureText(TextMeasureRequest(text: "Hello World", font: face))
    XCTAssertEqual(uncalibratedSize.width, element.frame.width)
    XCTAssertEqual(
      tracker.trackingForRenderedText(
        "Hello World", font: face, tracking: 0, hasRuns: false, layoutSize: uncalibratedSize, lineLimit: nil
      ),
      0
    )
    XCTAssertEqual(nativeCalls, 1)

    // Switching back to iOS 27 restores cached calibration with 0 extra native calls.
    tracker.environment = phoneEnv
    XCTAssertEqual(
      tracker.measureText(TextMeasureRequest(text: "Hello World", font: face)),
      element.frame.size
    )
    XCTAssertEqual(nativeCalls, 1)

    // Explicit invalidation clears the cache and forces a fresh native call.
    tracker.invalidateCaches()
    _ = tracker.measureText(TextMeasureRequest(text: "Hello World", font: face))
    XCTAssertEqual(nativeCalls, 2)
  }

  func testWidthConstraintsWrappingAndTruncationFallBackToZeroTracking() {
    let phoneEnv = harmonyPhoneEnvironment()
    let tracker = makeTracker(environment: phoneEnv)
    let engine = LayoutEngine(leafMeasurer: tracker)
    let face = Font.system(size: 17, weight: .regular)
    let phrase = "Automatic Updates and Sync Status"

    // Wrapped multi-line text inside a narrow container.
    var wrappedProps = NodeProps()
    wrappedProps.text = phrase
    wrappedProps.font = face
    var wrapped = Element(kind: .text, props: wrappedProps)
    engine.layout(root: &wrapped, in: Size(width: 90, height: 200))
    XCTAssertGreaterThan(wrapped.frame.height, 30)
    XCTAssertEqual(
      tracker.trackingForRenderedText(
        wrapped.props.renderedText ?? wrapped.props.text,
        font: wrapped.props.font,
        tracking: wrapped.props.tracking,
        hasRuns: false,
        layoutSize: wrapped.frame.size,
        lineLimit: wrapped.props.lineLimit
      ),
      0
    )

    // Single-line truncated text (`lineLimit == 1`) narrower than calibrated box.
    var truncatedProps = NodeProps()
    truncatedProps.text = phrase
    truncatedProps.font = face
    truncatedProps.lineLimit = 1
    var truncated = Element(kind: .text, props: truncatedProps)
    engine.layout(root: &truncated, in: Size(width: 90, height: 100))
    XCTAssertLessThanOrEqual(truncated.frame.width, 90)
    XCTAssertEqual(
      tracker.trackingForRenderedText(
        truncated.props.renderedText ?? truncated.props.text,
        font: truncated.props.font,
        tracking: truncated.props.tracking,
        hasRuns: false,
        layoutSize: truncated.frame.size,
        lineLimit: truncated.props.lineLimit
      ),
      0
    )
  }

  func testProtectsExplicitTrackingRunsCombiningCharsUnsupportedFacesFallbackAndControls() {
    let phoneEnv = harmonyPhoneEnvironment()
    let calibrated = makeTracker(environment: phoneEnv, isEnabled: true)
    let baseline = makeTracker(environment: phoneEnv, isEnabled: false)
    let face = Font.system(size: 17, weight: .regular)
    let box = Size(width: 400, height: 22)

    // Explicit tracking preserved verbatim.
    let explicitReq = TextMeasureRequest(text: "Hello World", font: face, tracking: 1.25)
    XCTAssertEqual(calibrated.measureText(explicitReq), baseline.measureText(explicitReq))
    XCTAssertEqual(
      calibrated.trackingForRenderedText(
        "Hello World", font: face, tracking: 1.25, hasRuns: false, layoutSize: box, lineLimit: nil
      ),
      1.25
    )

    // Multi-run / rich text preserved.
    let multiRunReq = TextMeasureRequest(
      text: "Hello World",
      runs: [TextMeasureRun(text: "Hello ", font: face), TextMeasureRun(text: "World", font: face)],
      font: face
    )
    XCTAssertEqual(calibrated.measureText(multiRunReq), baseline.measureText(multiRunReq))
    XCTAssertEqual(
      calibrated.trackingForRenderedText(
        "Hello World", font: face, tracking: 0, hasRuns: true, layoutSize: box, lineLimit: nil
      ),
      0
    )

    // Combining characters, single-char, multiline, and non-ASCII protected.
    let protectedStrings = ["A", "Cafe\u{0301}", "Line1\nLine2", "中文文本", "Status 🚀"]
    for text in protectedStrings {
      let req = TextMeasureRequest(text: text, font: face)
      XCTAssertEqual(calibrated.measureText(req), baseline.measureText(req), text)
      XCTAssertEqual(
        calibrated.trackingForRenderedText(
          text, font: face, tracking: 0, hasRuns: false, layoutSize: box, lineLimit: nil
        ),
        0,
        text
      )
    }

    // Unsupported font sizes, weights, italic, and custom families protected.
    var italic17 = face
    italic17.isItalic = true
    let unsupportedFonts: [Font] = [
      .system(size: 14, weight: .regular),
      .system(size: 17, weight: .bold),
      italic17,
      .custom("Helvetica", size: 17),
    ]
    for font in unsupportedFonts {
      let req = TextMeasureRequest(text: "Hello World", font: font)
      XCTAssertEqual(calibrated.measureText(req), baseline.measureText(req))
      XCTAssertEqual(
        calibrated.trackingForRenderedText(
          "Hello World", font: font, tracking: 0, hasRuns: false, layoutSize: box, lineLimit: nil
        ),
        0
      )
    }

    // Failed native measurement (`nativeWidth == nil`) must not calibrate.
    let fallbackTracker = makeTracker(environment: phoneEnv, isEnabled: true, nativeSucceeds: false)
    XCTAssertEqual(
      fallbackTracker.trackingForRenderedText(
        "Hello World", font: face, tracking: 0, hasRuns: false, layoutSize: box, lineLimit: nil
      ),
      0
    )

    // Native controls routed through `measureControl` remain completely unaffected.
    let controls: [ControlMeasureRequest] = [
      ControlMeasureRequest(kind: .button, label: "Continue", font: face),
      ControlMeasureRequest(kind: .textField, label: "Account", placeholder: "Name", font: face),
      ControlMeasureRequest(kind: .toggle, label: "Enabled", font: face),
      ControlMeasureRequest(kind: .picker, label: "Standard", font: face),
    ]
    for control in controls {
      XCTAssertEqual(calibrated.measureControl(control), baseline.measureControl(control))
    }
  }

  func testShortTextFloorNegativeNonShrinkingAndPositiveTrailingSpacing() {
    let phoneEnv = harmonyPhoneEnvironment()
    let face = Font.system(size: 17, weight: .regular)
    let box = Size(width: 400, height: 22)
    let wide = makeTracker(environment: phoneEnv, isEnabled: true, nativeWidthScale: 1.25)
    let wideBase = makeTracker(environment: phoneEnv, isEnabled: false, nativeWidthScale: 1.25)

    for short in ["OK", "Add", "Open", "Reset"] {
      let req = TextMeasureRequest(text: short, font: face)
      XCTAssertEqual(wide.measureText(req), wideBase.measureText(req), short)
      XCTAssertEqual(
        wide.trackingForRenderedText(short, font: face, tracking: 0, hasRuns: false, layoutSize: box, lineLimit: nil),
        0, short
      )
    }

    let text = "Settings and Privacy"
    let negSize = wide.measureText(TextMeasureRequest(text: text, font: face))
    XCTAssertEqual(negSize, wideBase.measureText(TextMeasureRequest(text: text, font: face)))
    XCTAssertLessThan(
      wide.trackingForRenderedText(text, font: face, tracking: 0, hasRuns: false, layoutSize: negSize, lineLimit: nil),
      0
    )

    let narrow = makeTracker(environment: phoneEnv, isEnabled: true, nativeWidthScale: 0.75)
    let narrowBase = makeTracker(environment: phoneEnv, isEnabled: false, nativeWidthScale: 0.75)
    let posSize = narrow.measureText(TextMeasureRequest(text: text, font: face))
    let posTrack = narrow.trackingForRenderedText(
      text, font: face, tracking: 0, hasRuns: false, layoutSize: posSize, lineLimit: nil
    )
    XCTAssertGreaterThan(posTrack, 0)
    XCTAssertEqual(posSize.width, posSize.width.rounded(.up))
    XCTAssertGreaterThan(posSize.width, narrowBase.measureText(TextMeasureRequest(text: text, font: face)).width)
    let rawW = Double(text.count) * Double(face.size) * 0.52 * 0.75
    XCTAssertGreaterThanOrEqual(posSize.width, (rawW + Double(text.count) * posTrack).rounded(.up) + 3)
  }

  func testMakeLayoutEnginePreservesStructuredTextMeasureRequestOverFallbackClosure() {
    let phoneEnv = harmonyPhoneEnvironment()
    let face = Font.system(size: 17, weight: .regular)
    let text = "Settings and Privacy"

    let tracker = makeTracker(environment: phoneEnv, isEnabled: true, nativeWidthScale: 0.75)
    let baseline = makeTracker(environment: phoneEnv, isEnabled: false, nativeWidthScale: 0.75)

    // Mirrors `HarmonyBackend.makeLayoutEngine()` vs legacy `LayoutEngine(textMeasurer: backend.measureText)`.
    let factoryEngine = LayoutEngine(leafMeasurer: tracker)
    let fallbackEngine = LayoutEngine(textMeasurer: { measuredText, measuredFont in
      tracker.measureText(TextMeasureRequest(text: measuredText, font: measuredFont))
    })

    let rawSingleLine = baseline.measureText(TextMeasureRequest(text: text, font: face))
    let calibratedSingleLine = tracker.measureText(TextMeasureRequest(text: text, font: face))
    XCTAssertGreaterThan(calibratedSingleLine.width, rawSingleLine.width)

    // 1. Width constraint narrower than calibrated width: full request falls back to
    //    uncalibrated single-line fit, while closure fallback drops maxWidth and wraps.
    let constrainedWidth = rawSingleLine.width
    let widthConstrainedReq = TextMeasureRequest(text: text, font: face, maxWidth: constrainedWidth)
    let factoryWidthConstrained = factoryEngine.measureText(widthConstrainedReq)
    let fallbackWidthConstrained = fallbackEngine.measureText(widthConstrainedReq)
    XCTAssertEqual(factoryWidthConstrained, rawSingleLine)
    XCTAssertGreaterThan(fallbackWidthConstrained.height, factoryWidthConstrained.height)

    // 2. Line limit with width constraint: full request preserves lineLimit and maxWidth,
    //    while closure fallback loses maxWidth/lineLimit during measurement and wraps to 2 lines.
    let lineLimitedReq = TextMeasureRequest(
      text: text,
      font: face,
      maxWidth: constrainedWidth,
      lineLimit: 2
    )
    let factoryLineLimited = factoryEngine.measureText(lineLimitedReq)
    let fallbackLineLimited = fallbackEngine.measureText(lineLimitedReq)
    XCTAssertEqual(factoryLineLimited, baseline.measureText(lineLimitedReq))
    XCTAssertEqual(factoryLineLimited.height, rawSingleLine.height)
    XCTAssertGreaterThan(fallbackLineLimited.height, factoryLineLimited.height)

    // 3. Explicit +2 pt tracking: full request bypasses calibration and matches baseline,
    //    while closure fallback calibrates first (tracking == 0) and then adds +2 pt again.
    let trackedReq = TextMeasureRequest(text: text, font: face, tracking: 2)
    let factoryTracked = factoryEngine.measureText(trackedReq)
    let fallbackTracked = fallbackEngine.measureText(trackedReq)
    XCTAssertEqual(factoryTracked, baseline.measureText(trackedReq))
    XCTAssertGreaterThan(fallbackTracked.width, factoryTracked.width)
  }
}
