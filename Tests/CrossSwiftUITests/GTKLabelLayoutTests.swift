#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import NativeAPI
import XCTest

final class GTKLabelLayoutTests: XCTestCase {
  private typealias LabelFrameAdjustment = NativeAPILeafMeasurer.LabelFrameAdjustment

  private func makeLabelProps(
    text: String = "Hgx 18",
    font: CrossSwiftUIRuntime.Font? = .system(size: 13),
    lineLimit: Int? = 1,
    lineSpacing: Double = 0,
    tracking: Double = 0,
    clipped: Bool = false,
    background: CrossSwiftUIRuntime.Color? = nil,
    borderWidth: Double = 0,
    borderColor: CrossSwiftUIRuntime.Color? = nil,
    runs: [NativeTextRun] = []
  ) -> NativeNodeProps {
    var props = NativeNodeProps()
    props.text = text
    props.font = font
    props.lineLimit = lineLimit
    props.lineSpacing = lineSpacing
    props.tracking = tracking
    props.clipped = clipped
    props.background = background
    props.borderWidth = borderWidth
    props.borderColor = borderColor
    props.textRuns = runs
    return props
  }

  // MARK: - Mixed-size baseline descender clipping (24pt + 11pt, 17pt)

  func testMixedSizeBaselineLabelsExpandNativeHeightToPreventDescenderClipping() {
    // 24pt regular Noto Sans in mixed-baseline row: compact line = 28, target baseline = 23,
    // natural Pango height = 33, ascent = 25.65625.
    let largeProps = makeLabelProps(text: "Hgx", font: .system(size: 24), lineLimit: 1)
    let largeAdj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: largeProps,
      logicalHeight: 28,
      fixedLineHeight: 0,
      naturalLineHeight: 33,
      fontAscent: 25.65625
    )
    XCTAssertEqual(largeAdj.yOffset, -3.0, accuracy: 1e-6)
    XCTAssertEqual(largeAdj.heightExpansion, 5.0, accuracy: 1e-6)

    // Native frame expands from 28 -> 33 so GTK4 NativeApiFixed::snapshot does not clip
    // the 24pt descender at y + 28 while preserving top alignment (no double centering).
    let largeLogical = CrossSwiftUIRuntime.Rect(x: 225.5, y: 28, width: 49, height: 28)
    let largeApplied = largeAdj.applied(to: largeLogical)
    let largeSnapped = DesktopPixelRounding.snapLogicalRect(largeApplied, scale: 1.0)
    XCTAssertEqual(largeSnapped.origin.y, 25, accuracy: 1e-6)
    XCTAssertEqual(largeSnapped.height, 33, accuracy: 1e-6)

    let largePlacement = DesktopLabelAlignmentPolicy.resolve(
      logicalHeight: largeLogical.height,
      manualYOffset: largeAdj.yOffset,
      manualHeightExpansion: largeAdj.heightExpansion,
      allowNativeCentering: false
    )
    XCTAssertEqual(largePlacement.nativeAlignment, .top)
    XCTAssertEqual(largePlacement.frameYOffset, largeAdj.yOffset, accuracy: 1e-6)
    XCTAssertEqual(largePlacement.frameHeightExpansion, 5.0, accuracy: 1e-6)

    // 11pt regular Noto Sans companion in the same mixed-baseline row: compact line = 14,
    // target baseline = 11, natural Pango height = 15, ascent = 11.7587890625.
    let smallProps = makeLabelProps(text: "Hgx 18", font: .system(size: 11), lineLimit: 1)
    let smallAdj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: smallProps,
      logicalHeight: 14,
      fixedLineHeight: 0,
      naturalLineHeight: 15,
      fontAscent: 11.7587890625
    )
    XCTAssertEqual(smallAdj.yOffset, -(11.7587890625 - 11.0), accuracy: 1e-6)
    XCTAssertEqual(smallAdj.heightExpansion, 1.0, accuracy: 1e-6)
    let smallSnapped = DesktopPixelRounding.snapLogicalRect(
      smallAdj.applied(to: CrossSwiftUIRuntime.Rect(x: 181.5, y: 40, width: 38, height: 14)),
      scale: 1.0
    )
    XCTAssertEqual(smallSnapped.origin.y, 39, accuracy: 1e-6)
    XCTAssertEqual(smallSnapped.height, 15, accuracy: 1e-6)

    // 11pt and 24pt baselines remain aligned within 0.2pt of each other on the pixel grid.
    let smallBaseline = smallSnapped.origin.y + 11.7587890625
    let largeBaseline = largeSnapped.origin.y + 25.65625
    XCTAssertEqual(smallBaseline, largeBaseline, accuracy: 0.2)
  }

  // MARK: - largeTitle ascent vs symmetric leading

  func testLargeTitleLowAscentFontDoesNotShiftUpwardAndUnclipsNaturalHeight() {
    // 28pt bold Ubuntu Sans: compact line = 33, target baseline = 27,
    // Pango ascent = 26.3203125 (< 27!), descent = 7.2802734375, natural height = 34.
    // Symmetric leading ((34 - 33) / 2).rounded() would shift y up by 1pt (25.5 -> 24.5 -> 25),
    // causing -1.5pt Y error. True ascent alignment yields yOffset == 0 (25.5 -> 26)
    // while expanding height 33 -> 34.
    let props = makeLabelProps(
      text: "Title 28",
      font: .system(size: 28, weight: .bold),
      lineLimit: 1
    )
    let adj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: props,
      logicalHeight: 33,
      fixedLineHeight: 0,
      naturalLineHeight: 34,
      fontAscent: 26.3203125
    )
    XCTAssertEqual(adj.yOffset, 0, accuracy: 1e-6)
    XCTAssertEqual(adj.heightExpansion, 1.0, accuracy: 1e-6)

    let logical = CrossSwiftUIRuntime.Rect(x: 24, y: 25.5, width: 104, height: 33)
    let snapped = DesktopPixelRounding.snapLogicalRect(adj.applied(to: logical), scale: 1.0)
    XCTAssertEqual(snapped.origin.y, 26, accuracy: 1e-6)
    XCTAssertEqual(snapped.height, 34, accuracy: 1e-6)

    // Non-zero heightExpansion keeps native vertical alignment pinned to .top.
    let placement = DesktopLabelAlignmentPolicy.resolve(
      logicalHeight: logical.height,
      manualYOffset: adj.yOffset,
      manualHeightExpansion: adj.heightExpansion,
      allowNativeCentering: false
    )
    XCTAssertEqual(placement.nativeAlignment, .top)
    XCTAssertEqual(placement.frameYOffset, 0, accuracy: 1e-6)
    XCTAssertEqual(placement.frameHeightExpansion, 1.0, accuracy: 1e-6)
  }

  func testWeightsWithNaturalHeightMatchingLineHeightRemainUnchanged() {
    // 13pt Ubuntu Sans weights (ascent 12.22 < target 13, natural 16 == line 16)
    // and 13pt DejaVu Sans Black (ascent 12.07 < target 13, natural 16 == line 16)
    // produce zero adjustment.
    for weight in [
      CrossSwiftUIRuntime.Font.Weight.ultraLight, .thin, .light, .medium, .semibold, .bold, .black,
    ] {
      let props = makeLabelProps(
        text: "Hgx 18", font: .system(size: 13, weight: weight), lineLimit: 1)
      let adj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
        props: props,
        logicalHeight: 16,
        fixedLineHeight: 0,
        naturalLineHeight: 16,
        fontAscent: weight == .black ? 12.065 : 12.22
      )
      XCTAssertEqual(adj, .zero, "Weight \(weight) should not shift when natural == line and ascent <= target")
    }

    // 13pt Noto Sans Heavy (ascent 13.90 > target 13, natural 18 > line 16) shifts by ascent excess
    // and expands height by 2pt without clipping descenders.
    let heavyProps = makeLabelProps(
      text: "Hgx 18", font: .system(size: 13, weight: .heavy), lineLimit: 1)
    let heavyAdj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: heavyProps,
      logicalHeight: 16,
      fixedLineHeight: 0,
      naturalLineHeight: 18,
      fontAscent: 13.8974609375
    )
    XCTAssertEqual(heavyAdj.yOffset, -0.8974609375, accuracy: 1e-6)
    XCTAssertEqual(heavyAdj.heightExpansion, 2.0, accuracy: 1e-6)
  }

  // MARK: - Guards: fixed line height, clipping, opaque background/border, multiline, fallback scripts

  func testFixedLineHeightShortCircuitsToZero() {
    let props = makeLabelProps(text: "Hgx 18", font: .system(size: 13), lineLimit: nil)
    let adj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: props,
      logicalHeight: 16,
      fixedLineHeight: 16,
      naturalLineHeight: 18,
      fontAscent: 13.63
    )
    XCTAssertEqual(adj, .zero)
  }

  func testClippedOpaqueOrBorderedLabelsPreserveBaselineOffsetWithoutExpandingHeight() {
    let font = CrossSwiftUIRuntime.Font.system(size: 24)
    let cases: [NativeNodeProps] = [
      makeLabelProps(text: "Hgx", font: font, lineLimit: 1, clipped: true),
      makeLabelProps(
        text: "Hgx", font: font, lineLimit: 1, background: .init(red: 1, green: 0, blue: 0, opacity: 0.5)),
      makeLabelProps(
        text: "Hgx", font: font, lineLimit: 1, borderWidth: 1,
        borderColor: .init(red: 0, green: 0, blue: 0, opacity: 1)),
    ]
    for props in cases {
      let adj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
        props: props,
        logicalHeight: 28,
        fixedLineHeight: 0,
        naturalLineHeight: 33,
        fontAscent: 25.65625
      )
      XCTAssertEqual(adj.yOffset, -3.0, accuracy: 1e-6)
      XCTAssertEqual(adj.heightExpansion, 0, accuracy: 1e-6)
    }

    // Transparent border (`opacity == 0`) behaves like a transparent background and still expands.
    let clearBorderProps = makeLabelProps(
      text: "Hgx", font: font, lineLimit: 1, borderWidth: 1,
      borderColor: .init(red: 0, green: 0, blue: 0, opacity: 0))
    let clearBorderAdj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: clearBorderProps,
      logicalHeight: 28,
      fixedLineHeight: 0,
      naturalLineHeight: 33,
      fontAscent: 25.65625
    )
    XCTAssertEqual(clearBorderAdj.yOffset, -3.0, accuracy: 1e-6)
    XCTAssertEqual(clearBorderAdj.heightExpansion, 5.0, accuracy: 1e-6)
  }

  func testMultilineCompactedLabelExpandsOnlyBySingleLineNaturalDelta() {
    // 2-line 13pt label with lineLimit(2): logicalHeight = 32 (2 * 16), natural = 18.
    // Negative labelLineSpacing compacts line 1 -> line 2 to 16pt, so only the final line
    // extends by (18 - 16) = 2pt (total 34pt), never exposing a 3rd line.
    let props = makeLabelProps(
      text: "Pack one two three four five", font: .system(size: 13), lineLimit: 2)
    let adj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: props,
      logicalHeight: 32,
      fixedLineHeight: 0,
      naturalLineHeight: 18,
      fontAscent: 13.77
    )
    XCTAssertEqual(adj.yOffset, -0.77, accuracy: 1e-6)
    XCTAssertEqual(adj.heightExpansion, 2.0, accuracy: 1e-6)

    // Non-integral taller container (e.g. .frame(height: 60)) returns .zero so
    // DesktopLabelAlignmentPolicy may handle vertical alignment cleanly.
    let tallAdj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: props,
      logicalHeight: 60,
      fixedLineHeight: 0,
      naturalLineHeight: 18,
      fontAscent: 13.77
    )
    XCTAssertEqual(tallAdj, .zero)

    // Exact-multiple taller frame exceeding lineLimit (e.g. lineLimit(1) inside .frame(height: 32)
    // for 13pt lineHeight 16) must also return .zero so DesktopLabelAlignmentPolicy can center it.
    let singleLineInTallFrame = makeLabelProps(text: "Hgx 18", font: .system(size: 13), lineLimit: 1)
    let tallExactMultipleAdj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: singleLineInTallFrame,
      logicalHeight: 32,
      fixedLineHeight: 0,
      naturalLineHeight: 18,
      fontAscent: 13.63
    )
    XCTAssertEqual(tallExactMultipleAdj, .zero)
  }

  func testFallbackScriptSingleLineExpandsHeightAndKeepsCenteredBaselineOffset() {
    let props = makeLabelProps(text: "中文 Hgx 18", font: .system(size: 13), lineLimit: 1)
    let adj = NativeAPILeafMeasurer.linuxLabelFrameAdjustment(
      props: props,
      logicalHeight: 16,
      fixedLineHeight: 0,
      fallbackSingleHeight: 19,
      fallbackBaselineOffsetFromCenter: (13.90 - 3.81) / 2
    )
    // floor(19 / 2 + 5.045) - 13 = 14 - 13 = 1.0
    XCTAssertEqual(adj.yOffset, -1.0, accuracy: 1e-6)
    XCTAssertEqual(adj.heightExpansion, 3.0, accuracy: 1e-6)
  }

  func testDeferredLinuxFrameUpdateTriggersOnClipBackgroundBorderAndFontChanges() {
    let unclipped = LabelFrameAdjustment(yOffset: -2.66, heightExpansion: 5.0)
    let clipped = LabelFrameAdjustment(yOffset: -2.66, heightExpansion: 0.0)
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredLinuxLabelFrameUpdate(
        kind: .text,
        centersNativeLabels: true,
        changed: .clip,
        previousAdjustment: unclipped,
        currentAdjustment: clipped
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredLinuxLabelFrameUpdate(
        kind: .text,
        centersNativeLabels: true,
        changed: .background,
        previousAdjustment: unclipped,
        currentAdjustment: clipped
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.needsDeferredLinuxLabelFrameUpdate(
        kind: .text,
        centersNativeLabels: true,
        changed: .border,
        previousAdjustment: unclipped,
        currentAdjustment: clipped
      )
    )
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredLinuxLabelFrameUpdate(
        kind: .text,
        centersNativeLabels: true,
        changed: .foreground,
        previousAdjustment: unclipped,
        currentAdjustment: clipped
      )
    )
    XCTAssertFalse(
      NativeAPIViewBackend.needsDeferredLinuxLabelFrameUpdate(
        kind: .container,
        centersNativeLabels: true,
        changed: .clip,
        previousAdjustment: unclipped,
        currentAdjustment: clipped
      )
    )
  }

  // MARK: - Trailing / centered small text width trim invariant

  func testLinuxLabelWidthTrimPreservesFitTrimWithoutShrinkingPositiveTrackedLabels() {
    // Untracked short label where advance calibration chose a smaller trim (1 or 0) than fitTrim (2):
    // keep fitTrim (2) so GTK's 3pt cushion leaves only the 1pt safety allowance.
    XCTAssertEqual(
      NativeAPILeafMeasurer.linuxLabelWidthTrim(fitTrim: 2, labelTrim: 1, calibratedTracking: 0),
      2.0,
      accuracy: 1e-6
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.linuxLabelWidthTrim(fitTrim: 2, labelTrim: 0, calibratedTracking: 0),
      2.0,
      accuracy: 1e-6
    )
    // Negative tracking already trimmed maximally: preserve max(fitTrim, labelTrim).
    XCTAssertEqual(
      NativeAPILeafMeasurer.linuxLabelWidthTrim(fitTrim: 2, labelTrim: 2, calibratedTracking: -0.15),
      2.0,
      accuracy: 1e-6
    )
    // Positively tracked narrow string: preserve labelTrim so widened glyph width is not undercut.
    XCTAssertEqual(
      NativeAPILeafMeasurer.linuxLabelWidthTrim(fitTrim: 2, labelTrim: 0, calibratedTracking: 0.25),
      0.0,
      accuracy: 1e-6
    )
    // Uncalibrated face (fitTrim == 0): preserve labelTrim (or 0 when nil).
    XCTAssertEqual(
      NativeAPILeafMeasurer.linuxLabelWidthTrim(fitTrim: 0, labelTrim: 0, calibratedTracking: 0),
      0.0,
      accuracy: 1e-6
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.linuxLabelWidthTrim(fitTrim: 2, labelTrim: nil, calibratedTracking: 0),
      2.0,
      accuracy: 1e-6
    )
  }

  #if os(Linux) && !CROSS_SWIFTUI_HARMONY
    func testNativeAPILeafMeasurerLinuxIntegrationForMixedBaselineLargeTitleAndFallback() {
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, options in
          if options.fontSize >= 27 {
            return NativeAPI.Size(width: 104, height: 34)
          }
          if options.fontSize >= 23 {
            return NativeAPI.Size(width: 49, height: 33)
          }
          return NativeAPI.Size(width: 45, height: 18)
        },
        nativeFontMetricsMeasurer: { options in
          if options.fontSize >= 27 {
            // Ubuntu Sans 28pt bold: ascent 26.32 < target 27, descent 7.28
            return NativeAPI.FontMetrics(
              valid: true, isFallback: false, resolvedFamily: "Ubuntu Sans",
              fontSize: options.fontSize, ascent: 26.3203125, descent: 7.2802734375,
              leading: 0, lineHeight: 33.6005859375, capHeight: 0, xHeight: 0)
          }
          if options.fontSize >= 23 {
            // Noto Sans 24pt regular: ascent 25.66 > target 23, descent 7.03
            return NativeAPI.FontMetrics(
              valid: true, isFallback: false, resolvedFamily: "Noto Sans",
              fontSize: options.fontSize, ascent: 25.65625, descent: 7.0322265625,
              leading: 0, lineHeight: 32.6884765625, capHeight: 0, xHeight: 0)
          }
          return NativeAPI.FontMetrics(
            valid: true, isFallback: false, resolvedFamily: "Noto Sans",
            fontSize: options.fontSize, ascent: 13.63, descent: 3.74,
            leading: 0, lineHeight: 17.37, capHeight: 0, xHeight: 0)
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )

      // 1. 28pt bold largeTitle: yOffset == 0, heightExpansion == 1.
      let largeTitle = makeLabelProps(
        text: "Title 28", font: .system(size: 28, weight: .bold), lineLimit: 1)
      let titleAdj = measurer.linuxLabelFrameAdjustment(largeTitle, height: 33)
      XCTAssertEqual(titleAdj.yOffset, 0, accuracy: 1e-6)
      XCTAssertEqual(titleAdj.heightExpansion, 1, accuracy: 1e-6)
      XCTAssertEqual(measurer.labelOverflow(largeTitle, height: 33), 0, accuracy: 1e-6)

      // 2. 24pt line-limited mixed-baseline label: yOffset == -3, heightExpansion == 5.
      let large24 = makeLabelProps(text: "Hgx", font: .system(size: 24), lineLimit: 1)
      let adj24 = measurer.linuxLabelFrameAdjustment(large24, height: 28)
      XCTAssertEqual(adj24.yOffset, -3.0, accuracy: 1e-6)
      XCTAssertEqual(adj24.heightExpansion, 5, accuracy: 1e-6)
      XCTAssertEqual(measurer.labelOverflow(large24, height: 28), 3.0, accuracy: 1e-6)

      // 3. Unconstrained 13pt label uses native fixedLineHeight -> zero adjustment.
      let fixed13 = makeLabelProps(text: "Hgx 18", font: .system(size: 13), lineLimit: nil)
      XCTAssertEqual(measurer.linuxLabelFrameAdjustment(fixed13, height: 16), .zero)
    }
  #endif
}
#endif
