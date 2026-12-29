#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class Win32GDILabelBaselineTests: XCTestCase {
  private typealias GDIFontMetrics = NativeAPILeafMeasurer.GDIFontMetrics
  private typealias LabelFrameAdjustment = NativeAPILeafMeasurer.LabelFrameAdjustment

  private func makeLabelProps(
    text: String = "Typography",
    font: CrossSwiftUIRuntime.Font? = .system(size: 13),
    lineLimit: Int? = nil,
    lineSpacing: Double = 0,
    tracking: Double = 0,
    background: CrossSwiftUIRuntime.Color? = nil,
    runs: [NativeTextRun] = []
  ) -> NativeNodeProps {
    var props = NativeNodeProps()
    props.text = text
    props.font = font
    props.lineLimit = lineLimit
    props.lineSpacing = lineSpacing
    props.tracking = tracking
    props.background = background
    props.textRuns = runs
    return props
  }

  func testWinUIAndOtherPlatformsAndNonTextNodesAreUnaffected() {
    let props = makeLabelProps(text: "Display glyph", font: .system(size: 13))
    let logical = CrossSwiftUIRuntime.Rect(x: 12, y: 24, width: 120, height: 16)
    var metricsQueried = false

    let winUIAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: props,
      logicalHeight: logical.height,
      scale: 1.5,
      usesWinUI: true,
      fontMetrics: { _ in
        metricsQueried = true
        return GDIFontMetrics(ascent: 15.5, descent: 4.0)
      }
    )
    XCTAssertEqual(winUIAdj, .zero)
    XCTAssertFalse(metricsQueried, "WinUI path must short-circuit before querying GDI font metrics")

    var gdiCalledForWinUI = false
    let winUIFrame = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text,
      logicalRect: logical,
      usesWinUI: true,
      centersNativeLabels: true,
      winUIOverflow: { 2.0 },
      gdiAdjustment: {
        gdiCalledForWinUI = true
        return LabelFrameAdjustment(yOffset: -3.0, heightExpansion: 4.0)
      }
    )
    XCTAssertFalse(gdiCalledForWinUI)
    XCTAssertEqual(winUIFrame.x, 12, accuracy: 1e-6)
    XCTAssertEqual(winUIFrame.y, 22, accuracy: 1e-6)
    XCTAssertEqual(winUIFrame.width, 120, accuracy: 1e-6)
    XCTAssertEqual(winUIFrame.height, 16, accuracy: 1e-6)

    var gdiCalledForCentered = false
    let centeredPlatformFrame = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text,
      logicalRect: logical,
      usesWinUI: false,
      centersNativeLabels: true,
      winUIOverflow: { 1.0 },
      gdiAdjustment: {
        gdiCalledForCentered = true
        return LabelFrameAdjustment(yOffset: -2.5, heightExpansion: 3.5)
      }
    )
    XCTAssertFalse(gdiCalledForCentered)
    XCTAssertEqual(centeredPlatformFrame.y, 23, accuracy: 1e-6)
    XCTAssertEqual(centeredPlatformFrame.height, 16, accuracy: 1e-6)

    let nonTextKinds: [NativeNodeKind] = [.container, .button, .toggle, .textField, .shape]
    for kind in nonTextKinds {
      var gdiCalled = false
      let outset = kind == .shape ? 1.5 : 0.0
      let frame = NativeAPIViewBackend.resolvedNativeFrame(
        kind: kind,
        logicalRect: logical,
        offset: CrossSwiftUIRuntime.Point(x: 2, y: 3),
        outset: outset,
        usesWinUI: false,
        centersNativeLabels: false,
        winUIOverflow: { 5.0 },
        gdiAdjustment: {
          gdiCalled = true
          return LabelFrameAdjustment(yOffset: -3.0, heightExpansion: 4.0)
        }
      )
      XCTAssertFalse(gdiCalled, "Non-text kind \(kind) must not invoke GDI label adjustment")
      XCTAssertEqual(frame.x, logical.origin.x + 2 - outset, accuracy: 1e-6)
      XCTAssertEqual(frame.y, logical.origin.y + 3 - outset, accuracy: 1e-6)
      XCTAssertEqual(frame.width, logical.width + 2 * outset, accuracy: 1e-6)
      XCTAssertEqual(frame.height, logical.height + 2 * outset, accuracy: 1e-6)
    }
  }

  func testNonTargetLabelContentAndInvalidInputsReturnZero() {
    let defaultMetrics: (CrossSwiftUIRuntime.Font) -> GDIFontMetrics? = { _ in
      GDIFontMetrics(ascent: 15.0, descent: 4.0)
    }

    let customFontProps = makeLabelProps(font: .custom("Consolas", size: 13))
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: customFontProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: defaultMetrics),
      .zero
    )

    var italicFont = CrossSwiftUIRuntime.Font.system(size: 13)
    italicFont.isItalic = true
    let italicProps = makeLabelProps(font: italicFont)
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: italicProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: defaultMetrics),
      .zero
    )

    for (outOfRangeFont, height) in [
      (CrossSwiftUIRuntime.Font.system(size: 7), 10.0),
      (CrossSwiftUIRuntime.Font.system(size: 42), 45.0),
    ] {
      let props = makeLabelProps(font: outOfRangeFont)
      XCTAssertEqual(
        NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
          props: props, logicalHeight: height, scale: 1.0, usesWinUI: false,
          fontMetrics: defaultMetrics),
        .zero
      )
    }

    let explicitNewlineProps = makeLabelProps(text: "First\nSecond", font: .system(size: 13))
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: explicitNewlineProps, logicalHeight: 32, scale: 1.5, usesWinUI: false,
        fontMetrics: defaultMetrics),
      .zero
    )

    let standardProps = makeLabelProps(text: "Display", font: .system(size: 13))
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: standardProps, logicalHeight: 22, scale: 1.5, usesWinUI: false,
        fontMetrics: defaultMetrics),
      .zero,
      "Non-integral logical heights must not be shifted unconditionally"
    )

    let opaqueBgProps = makeLabelProps(
      background: CrossSwiftUIRuntime.Color(red: 0.2, green: 0.3, blue: 0.4, opacity: 0.5)
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: opaqueBgProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: defaultMetrics),
      .zero
    )

    let transparentBgProps = makeLabelProps(
      background: CrossSwiftUIRuntime.Color(red: 0, green: 0, blue: 0, opacity: 0)
    )
    XCTAssertNotEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: transparentBgProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: defaultMetrics),
      .zero
    )

    let negativeSpacingProps = makeLabelProps(lineSpacing: -1)
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: negativeSpacingProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: defaultMetrics),
      .zero
    )

    for badScale in [0.0, -1.5, .nan, .infinity] {
      XCTAssertNil(GDIFontMetrics.fromPixels(ascent: 23, descent: 6, scale: badScale))
      XCTAssertEqual(
        NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
          props: standardProps, logicalHeight: 16, scale: badScale, usesWinUI: false,
          fontMetrics: defaultMetrics),
        .zero
      )
    }

    let compactMetrics = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: standardProps,
      logicalHeight: 16,
      scale: 1.0,
      usesWinUI: false,
      fontMetrics: { _ in GDIFontMetrics(ascent: 11.0, descent: 3.0) }
    )
    XCTAssertEqual(compactMetrics, .zero)
  }

  func testSingleLineShiftsYAndExpandsHeightWithoutClippingDescenders() throws {
    let props = makeLabelProps(text: "Typography gyp", font: .system(size: 13))
    let logical = CrossSwiftUIRuntime.Rect(x: 16, y: 40, width: 96, height: 16)
    let scale = 1.5
    let metrics = try XCTUnwrap(GDIFontMetrics.fromPixels(ascent: 23, descent: 6, scale: scale))

    let adjustment = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: props,
      logicalHeight: logical.height,
      scale: scale,
      usesWinUI: false,
      fontMetrics: { _ in metrics }
    )

    let expectedShift = (23.0 / scale) - 13.0
    let expectedExpansion = (29.0 / scale) - 16.0
    XCTAssertEqual(adjustment.yOffset, -expectedShift, accuracy: 1e-6)
    XCTAssertEqual(adjustment.heightExpansion, expectedExpansion, accuracy: 1e-6)
    XCTAssertGreaterThan(
      adjustment.heightExpansion, -adjustment.yOffset,
      "Height expansion must exceed top shift so descenders extending past logical bottom are unclipped"
    )

    var winUICalled = false
    let nativeRect = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text,
      logicalRect: logical,
      usesWinUI: false,
      centersNativeLabels: false,
      winUIOverflow: {
        winUICalled = true
        return 99.0
      },
      gdiAdjustment: { adjustment }
    )
    XCTAssertFalse(winUICalled)
    XCTAssertEqual(nativeRect.x, logical.origin.x, accuracy: 1e-6)
    XCTAssertEqual(nativeRect.width, logical.width, accuracy: 1e-6)
    XCTAssertEqual(nativeRect.y, logical.origin.y - expectedShift, accuracy: 1e-6)
    XCTAssertEqual(nativeRect.height, logical.height + expectedExpansion, accuracy: 1e-6)

    // Verify rendered baseline and descender bottom inside the HWND client rect.
    let renderedBaselineY = nativeRect.y + metrics.ascent
    let targetBaselineY = logical.origin.y + 13.0
    XCTAssertEqual(renderedBaselineY, targetBaselineY, accuracy: 1e-6)
    XCTAssertGreaterThanOrEqual(nativeRect.y + nativeRect.height, renderedBaselineY + metrics.descent - 1e-6)
    XCTAssertGreaterThanOrEqual(nativeRect.y + nativeRect.height, logical.origin.y + logical.height - 1e-6)

    // Even when descent is smaller than logical descent, native bottom never shrinks above logical bottom.
    let shortDescent = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: props,
      logicalHeight: logical.height,
      scale: 1.0,
      usesWinUI: false,
      fontMetrics: { _ in GDIFontMetrics(ascent: 15.0, descent: 2.0) }
    )
    let shortRect = shortDescent.applied(to: logical)
    XCTAssertEqual(shortRect.origin.y, logical.origin.y - 2.0, accuracy: 1e-6)
    XCTAssertEqual(shortRect.origin.y + shortRect.height, logical.origin.y + logical.height, accuracy: 1e-6)
    XCTAssertEqual(shortRect.origin.x, logical.origin.x, accuracy: 1e-6)
    XCTAssertEqual(shortRect.width, logical.width, accuracy: 1e-6)
  }

  func testDifferentFontSizesAndDPIScales() throws {
    struct CaseSpec {
      let font: CrossSwiftUIRuntime.Font
      let logicalLineHeight: Double
      let targetBaseline: Double
      let scale: Double
      let ascentPx: Int
      let descentPx: Int
    }

    let cases: [CaseSpec] = [
      CaseSpec(font: .system(size: 11), logicalLineHeight: 14, targetBaseline: 11, scale: 1.0, ascentPx: 13, descentPx: 4),
      CaseSpec(font: .system(size: 13), logicalLineHeight: 16, targetBaseline: 13, scale: 1.0, ascentPx: 15, descentPx: 4),
      CaseSpec(font: .system(size: 13), logicalLineHeight: 16, targetBaseline: 13, scale: 1.5, ascentPx: 23, descentPx: 6),
      CaseSpec(font: .system(size: 13), logicalLineHeight: 16, targetBaseline: 13, scale: 2.0, ascentPx: 31, descentPx: 8),
      CaseSpec(font: .system(size: 16), logicalLineHeight: 19, targetBaseline: 15, scale: 1.5, ascentPx: 27, descentPx: 8),
      CaseSpec(font: .system(size: 20), logicalLineHeight: 24, targetBaseline: 19, scale: 2.0, ascentPx: 45, descentPx: 12),
      CaseSpec(font: .system(size: 28), logicalLineHeight: 33, targetBaseline: 27, scale: 1.5, ascentPx: 48, descentPx: 13),
    ]

    for spec in cases {
      let props = makeLabelProps(text: "Glyph sample", font: spec.font)
      let metrics = try XCTUnwrap(
        GDIFontMetrics.fromPixels(ascent: spec.ascentPx, descent: spec.descentPx, scale: spec.scale)
      )
      let logical = CrossSwiftUIRuntime.Rect(
        x: 8, y: 30, width: 150, height: spec.logicalLineHeight
      )

      let adj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: props,
        logicalHeight: logical.height,
        scale: spec.scale,
        usesWinUI: false,
        fontMetrics: { _ in metrics }
      )
      let applied = adj.applied(to: logical)

      let expectedTopShift = max(0, metrics.ascent - spec.targetBaseline)
      let expectedHeight = max(spec.logicalLineHeight + expectedTopShift, metrics.cellHeight)
      XCTAssertEqual(adj.yOffset, -expectedTopShift, accuracy: 1e-6)
      XCTAssertEqual(applied.origin.x, logical.origin.x, accuracy: 1e-6)
      XCTAssertEqual(applied.width, logical.width, accuracy: 1e-6)
      XCTAssertEqual(applied.height, expectedHeight, accuracy: 1e-6)
      XCTAssertEqual(applied.origin.y + metrics.ascent, logical.origin.y + spec.targetBaseline, accuracy: 1e-6)
      XCTAssertGreaterThanOrEqual(
        applied.origin.y + applied.height,
        applied.origin.y + metrics.cellHeight - 1e-6
      )
    }
  }

  func testMultilineWrappingLineSpacingAndLineLimit() {
    let metrics = GDIFontMetrics(ascent: 15.0, descent: 4.0, externalLeading: 1.0)
    let wrappedProps = makeLabelProps(
      text: "A wrapping paragraph with descenders like g, y, and p across multiple lines.",
      font: .system(size: 13)
    )

    // 3 lines * 16pt = 48pt logical height, lineSpacing = 0.
    let unspacedAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: wrappedProps,
      logicalHeight: 48,
      scale: 1.5,
      usesWinUI: false,
      fontMetrics: { _ in metrics }
    )
    let expectedUnspacedRender = 2.0 * metrics.lineAdvance + metrics.cellHeight // 40 + 19 = 59
    XCTAssertEqual(unspacedAdj.yOffset, -2.0, accuracy: 1e-6)
    XCTAssertEqual(unspacedAdj.heightExpansion, expectedUnspacedRender - 48.0, accuracy: 1e-6)

    // 3 lines with lineSpacing = 3.5 at 150% DPI -> logical height = 3*16 + 2*3.5 = 55.
    let spacedProps = makeLabelProps(
      text: wrappedProps.text,
      font: .system(size: 13),
      lineSpacing: 3.5
    )
    let scale = 1.5
    let spacedAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: spacedProps,
      logicalHeight: 55.0,
      scale: scale,
      usesWinUI: false,
      fontMetrics: { _ in metrics }
    )
    let spacingDips = (3.5 * scale).rounded() / scale
    let expectedSpacedRender = 2.0 * (metrics.lineAdvance + spacingDips) + metrics.cellHeight
    XCTAssertEqual(spacedAdj.yOffset, -2.0, accuracy: 1e-6)
    XCTAssertEqual(spacedAdj.heightExpansion, expectedSpacedRender - 55.0, accuracy: 1e-6)

    // lineLimit permits exact line count, rejects heights exceeding lineLimit.
    let withinLimitProps = makeLabelProps(text: wrappedProps.text, font: .system(size: 13), lineLimit: 3)
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: withinLimitProps, logicalHeight: 48, scale: scale, usesWinUI: false,
        fontMetrics: { _ in metrics }),
      unspacedAdj
    )
    let exceededLimitProps = makeLabelProps(text: wrappedProps.text, font: .system(size: 13), lineLimit: 2)
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: exceededLimitProps, logicalHeight: 48, scale: scale, usesWinUI: false,
        fontMetrics: { _ in metrics }),
      .zero
    )
  }

  func testFallbackScriptAndMultiRunFontMetrics() {
    let baseFont = CrossSwiftUIRuntime.Font.system(size: 13, weight: .regular)
    let boldFont = CrossSwiftUIRuntime.Font.system(size: 13, weight: .bold)
    let baseMetrics = GDIFontMetrics(ascent: 15.0, descent: 4.0, externalLeading: 0.0)
    let boldMetrics = GDIFontMetrics(ascent: 15.5, descent: 4.5, externalLeading: 0.5)

    // Fallback script: MeasureTextWithGdi returns ceil(height) + 1.0, so 21.5 -> drawn 20.5.
    let fallbackProps = makeLabelProps(text: "中文排版 ygp", font: baseFont)
    let fallbackAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: fallbackProps,
      logicalHeight: 16,
      scale: 1.5,
      usesWinUI: false,
      fontMetrics: { _ in baseMetrics },
      fallbackSingleLineHeight: { 21.5 }
    )
    XCTAssertEqual(fallbackAdj.yOffset, -2.0, accuracy: 1e-6)
    XCTAssertEqual(fallbackAdj.heightExpansion, 20.5 - 16.0, accuracy: 1e-6)

    // Missing fallback single-line probe or multi-line fallback height returns .zero.
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: fallbackProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: { _ in baseMetrics }, fallbackSingleLineHeight: nil),
      .zero
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: fallbackProps, logicalHeight: 32, scale: 1.5, usesWinUI: false,
        fontMetrics: { _ in baseMetrics }, fallbackSingleLineHeight: { 21.5 }),
      .zero
    )

    // Same-size multi-run text merges max ascent/descent/leading across runs.
    let multiRunProps = makeLabelProps(
      text: "Regular Bold",
      font: baseFont,
      runs: [
        NativeTextRun(text: "Regular ", font: baseFont),
        NativeTextRun(text: "Bold", font: boldFont),
      ]
    )
    let multiRunAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: multiRunProps,
      logicalHeight: 16,
      scale: 1.5,
      usesWinUI: false,
      fontMetrics: { font in font.weight == .bold ? boldMetrics : baseMetrics }
    )
    XCTAssertEqual(multiRunAdj.yOffset, -2.5, accuracy: 1e-6)
    XCTAssertEqual(multiRunAdj.heightExpansion, 20.0 - 16.0, accuracy: 1e-6)

    // Explicit non-zero tracking: plain single-run system labels still use desktopLineHeight,
    // whereas fallback scripts and multi-run labels keep native metrics and return .zero.
    let trackedPlainProps = makeLabelProps(text: "Display", font: baseFont, tracking: 1.5)
    let trackedPlainAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: trackedPlainProps,
      logicalHeight: 16,
      scale: 1.5,
      usesWinUI: false,
      fontMetrics: { _ in baseMetrics }
    )
    XCTAssertEqual(trackedPlainAdj.yOffset, -2.0, accuracy: 1e-6)
    XCTAssertEqual(trackedPlainAdj.heightExpansion, 3.0, accuracy: 1e-6)

    let trackedFallbackProps = makeLabelProps(text: "中文排版 ygp", font: baseFont, tracking: 1.5)
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: trackedFallbackProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: { _ in baseMetrics }, fallbackSingleLineHeight: { 21.5 }),
      .zero
    )

    let trackedMultiRunProps = makeLabelProps(
      text: "Regular Bold",
      font: baseFont,
      tracking: 1.5,
      runs: [
        NativeTextRun(text: "Regular ", font: baseFont),
        NativeTextRun(text: "Bold", font: boldFont),
      ]
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: trackedMultiRunProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: { font in font.weight == .bold ? boldMetrics : baseMetrics }),
      .zero
    )

    let runLevelTrackedProps = makeLabelProps(
      text: "Regular Bold",
      font: baseFont,
      runs: [
        NativeTextRun(text: "Regular ", font: baseFont, tracking: 1.0),
        NativeTextRun(text: "Bold", font: boldFont),
      ]
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: runLevelTrackedProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: { font in font.weight == .bold ? boldMetrics : baseMetrics }),
      .zero
    )

    // Mixed font sizes across runs are excluded from desktopLineHeight normalization.
    let mixedSizeRunsProps = makeLabelProps(
      text: "Small Large",
      font: baseFont,
      runs: [
        NativeTextRun(text: "Small ", font: baseFont),
        NativeTextRun(text: "Large", font: .system(size: 16)),
      ]
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: mixedSizeRunsProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
        fontMetrics: { _ in baseMetrics }),
      .zero
    )
  }

  func testDeferredUpdateDetectionAndReuseWithoutCumulativeDrift() {
    let regular = CrossSwiftUIRuntime.Font.system(size: 13, weight: .regular)
    let bold = CrossSwiftUIRuntime.Font.system(size: 13, weight: .bold)
    let custom = CrossSwiftUIRuntime.Font.custom("Consolas", size: 13)
    let metricsFor: (CrossSwiftUIRuntime.Font) -> GDIFontMetrics? = { font in
      switch (Double(font.size), font.weight) {
      case (13.0, .bold): return GDIFontMetrics(ascent: 15.5, descent: 4.5)
      case (20.0, _): return GDIFontMetrics(ascent: 22.5, descent: 6.0)
      default: return GDIFontMetrics(ascent: 15.0, descent: 4.0)
      }
    }

    let regularProps = makeLabelProps(text: "Display", font: regular)
    let boldProps = makeLabelProps(text: "Display", font: bold)
    let customProps = makeLabelProps(text: "Display", font: custom)
    let fallbackProps = makeLabelProps(text: "中文标题", font: regular)
    let bgProps = makeLabelProps(
      text: "Display",
      font: regular,
      background: CrossSwiftUIRuntime.Color(red: 1, green: 1, blue: 1, opacity: 1)
    )

    let regularAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: regularProps, logicalHeight: 16, scale: 1.5, usesWinUI: false, fontMetrics: metricsFor
    )
    let boldAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: boldProps, logicalHeight: 16, scale: 1.5, usesWinUI: false, fontMetrics: metricsFor
    )
    let customAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: customProps, logicalHeight: 16, scale: 1.5, usesWinUI: false, fontMetrics: metricsFor
    )
    let fallbackAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: fallbackProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
      fontMetrics: metricsFor, fallbackSingleLineHeight: { 22.0 }
    )
    let trackedFallbackProps = makeLabelProps(text: "中文标题", font: regular, tracking: 1.5)
    let trackedFallbackAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: trackedFallbackProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
      fontMetrics: metricsFor, fallbackSingleLineHeight: { 22.0 }
    )
    let trackedRegularProps = makeLabelProps(text: "Display", font: regular, tracking: 1.5)
    let trackedRegularAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: trackedRegularProps, logicalHeight: 16, scale: 1.5, usesWinUI: false,
      fontMetrics: metricsFor
    )
    let bgAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: bgProps, logicalHeight: 16, scale: 1.5, usesWinUI: false, fontMetrics: metricsFor
    )

    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: .font,
        previousAdjustment: regularAdj, currentAdjustment: boldAdj
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: .font,
        previousAdjustment: regularAdj, currentAdjustment: customAdj
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: .text,
        previousAdjustment: regularAdj, currentAdjustment: fallbackAdj
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: .text,
        previousAdjustment: fallbackAdj, currentAdjustment: trackedFallbackAdj
      )
    )
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: .text,
        previousAdjustment: regularAdj, currentAdjustment: trackedRegularAdj
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: .background,
        previousAdjustment: regularAdj, currentAdjustment: bgAdj
      )
    )
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: .font,
        previousAdjustment: regularAdj, currentAdjustment: regularAdj
      ),
      "Identical adjustments must not trigger redundant deferred frame updates"
    )
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: false, changed: [.foreground, .opacity, .accessibility],
        previousAdjustment: regularAdj, currentAdjustment: customAdj
      )
    )
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .text, usesWinUI: true, changed: .font,
        previousAdjustment: regularAdj, currentAdjustment: customAdj
      )
    )
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredGDILabelFrameUpdate(
        kind: .button, usesWinUI: false, changed: .font,
        previousAdjustment: regularAdj, currentAdjustment: customAdj
      )
    )

    // Repeated layout passes and label reuse derive directly from logicalRect without drift.
    let logical13 = CrossSwiftUIRuntime.Rect(x: 20, y: 50, width: 110, height: 16)
    let firstPass = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text, logicalRect: logical13, usesWinUI: false, centersNativeLabels: false,
      gdiAdjustment: { regularAdj }
    )
    let secondPass = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text, logicalRect: logical13, usesWinUI: false, centersNativeLabels: false,
      gdiAdjustment: { regularAdj }
    )
    XCTAssertEqual(firstPass.x, secondPass.x, accuracy: 1e-6)
    XCTAssertEqual(firstPass.y, secondPass.y, accuracy: 1e-6)
    XCTAssertEqual(firstPass.width, secondPass.width, accuracy: 1e-6)
    XCTAssertEqual(firstPass.height, secondPass.height, accuracy: 1e-6)

    // Simulate recycling the same label view through custom -> 20pt -> fallback -> 13pt.
    let reusedCustom = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text, logicalRect: logical13, usesWinUI: false, centersNativeLabels: false,
      gdiAdjustment: { customAdj }
    )
    XCTAssertEqual(reusedCustom.y, logical13.origin.y, accuracy: 1e-6)
    XCTAssertEqual(reusedCustom.height, logical13.height, accuracy: 1e-6)

    let logical20 = CrossSwiftUIRuntime.Rect(x: 20, y: 50, width: 160, height: 24)
    let props20 = makeLabelProps(text: "Heading", font: .system(size: 20))
    let adj20 = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: props20, logicalHeight: logical20.height, scale: 1.5, usesWinUI: false,
      fontMetrics: metricsFor
    )
    let reused20 = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text, logicalRect: logical20, usesWinUI: false, centersNativeLabels: false,
      gdiAdjustment: { adj20 }
    )
    XCTAssertEqual(reused20.x, logical20.origin.x, accuracy: 1e-6)
    XCTAssertEqual(reused20.width, logical20.width, accuracy: 1e-6)
    XCTAssertEqual(reused20.y, logical20.origin.y - 3.5, accuracy: 1e-6)
    XCTAssertEqual(reused20.height, 28.5, accuracy: 1e-6)

    let reusedFallback = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text, logicalRect: logical13, usesWinUI: false, centersNativeLabels: false,
      gdiAdjustment: { fallbackAdj }
    )
    XCTAssertEqual(reusedFallback.y, logical13.origin.y - 2.0, accuracy: 1e-6)
    XCTAssertEqual(reusedFallback.height, 21.0, accuracy: 1e-6)

    let reusedBackTo13 = NativeAPIViewBackend.resolvedNativeFrame(
      kind: .text, logicalRect: logical13, usesWinUI: false, centersNativeLabels: false,
      gdiAdjustment: { regularAdj }
    )
    XCTAssertEqual(reusedBackTo13.y, firstPass.y, accuracy: 1e-6)
    XCTAssertEqual(reusedBackTo13.height, firstPass.height, accuracy: 1e-6)
  }

  #if os(Windows)
  func testWindowsLiveGDIFontMetricsInvariantsAndWinUIIsolation() {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = false

    let systemProps = makeLabelProps(text: "Typography gyp", font: .system(size: 13))
    let customProps = makeLabelProps(text: "Typography gyp", font: .custom("Consolas", size: 13))
    let logical = CrossSwiftUIRuntime.Rect(x: 10, y: 20, width: 100, height: 16)

    for scale in [1.0, 1.5, 2.0] {
      measurer.rasterScale = scale
      let adj = measurer.gdiLabelFrameAdjustment(systemProps, height: logical.height)
      let applied = adj.applied(to: logical)
      XCTAssertLessThanOrEqual(adj.yOffset, 0)
      XCTAssertGreaterThanOrEqual(adj.heightExpansion, -adj.yOffset - 1e-6)
      XCTAssertEqual(applied.origin.x, logical.origin.x, accuracy: 1e-6)
      XCTAssertEqual(applied.width, logical.width, accuracy: 1e-6)
      XCTAssertGreaterThanOrEqual(
        applied.origin.y + applied.height,
        logical.origin.y + logical.height - 1e-6
      )
      XCTAssertEqual(measurer.gdiLabelFrameAdjustment(customProps, height: logical.height), .zero)
    }

    measurer.invalidateCaches()
    measurer.usesWinUILabels = true
    XCTAssertEqual(measurer.gdiLabelFrameAdjustment(systemProps, height: logical.height), .zero)
  }
  #endif
}
#endif
