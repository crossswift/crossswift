#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import XCTest

final class TrackedMultilineTests: XCTestCase {
  /// Synthetic per-character GDI width helper matching `GetTextExtentPoint32W`
  /// with `SetTextCharacterExtra(hdc, extraPx)` applied to every UTF-16 code unit.
  private static func fixedAdvancePx(
    _ piece: String,
    extraPx: Int,
    charPx: Int = 10,
    spacePx: Int = 5
  ) -> Int {
    var total = 0
    for scalar in piece.unicodeScalars {
      let base = (scalar == " " || scalar == "\t") ? spacePx : charPx
      total += base + extraPx
    }
    return total
  }

  func testGDIPixelsMatchesWin32ToPixelsRoundingAcrossScales() {
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(-0.5, scale: 1.5), -1)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(-0.5, scale: 1.0), -1)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(-0.5, scale: 1.25), -1)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(-0.2, scale: 1.5), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(0.0, scale: 1.5), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(2.0, scale: 1.5), 3)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(13.0, scale: 1.5), 20)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(10.0, scale: 0.0), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(10.0, scale: -1.5), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(.nan, scale: 1.5), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(.infinity, scale: 1.5), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(-.infinity, scale: 1.5), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(10.0, scale: .nan), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(10.0, scale: .infinity), 0)
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(1e30, scale: 1.5), Int(Int32.max))
    XCTAssertEqual(NativeAPILeafMeasurer.gdiPixels(-1e30, scale: 1.5), Int(Int32.min))
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiPixels(.greatestFiniteMagnitude, scale: 2.0),
      Int(Int32.max)
    )
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiPixels(-.greatestFiniteMagnitude, scale: 2.0),
      Int(Int32.min)
    )
  }

  func testExplicitNewlinesPreserveTwoLineHeightAcrossTrackingAt150Percent() {
    let scale = 1.5
    let lineHeightPx = 26
    let sampleLF = "First line\nSecond line"
    let sampleCRLF = "First line\r\nSecond line"
    let maxWidth = 180.0  // 270px: wider than both lines concatenated under -0.5 tracking!

    let expectedTwoLineHeight = (Double(2 * lineHeightPx) / scale).rounded(.up) + 1.0
    XCTAssertEqual(expectedTwoLineHeight, 36.0, accuracy: 1e-6)

    let neg = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: sampleLF,
      maxWidth: maxWidth,
      lineLimit: nil,
      lineSpacing: 0,
      tracking: -0.5,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    let zero = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: sampleLF,
      maxWidth: maxWidth,
      lineLimit: nil,
      lineSpacing: 0,
      tracking: 0.0,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    let pos = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: sampleLF,
      maxWidth: maxWidth,
      lineLimit: nil,
      lineSpacing: 0,
      tracking: 2.0,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    let crlf = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: sampleCRLF,
      maxWidth: maxWidth,
      lineLimit: nil,
      lineSpacing: 0,
      tracking: -0.5,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    let unconstrainedNeg = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: sampleLF,
      maxWidth: nil,
      lineLimit: nil,
      lineSpacing: 0,
      tracking: -0.5,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )

    XCTAssertEqual(neg.height, expectedTwoLineHeight, accuracy: 1e-6)
    XCTAssertEqual(zero.height, expectedTwoLineHeight, accuracy: 1e-6)
    XCTAssertEqual(pos.height, expectedTwoLineHeight, accuracy: 1e-6)
    XCTAssertEqual(crlf, neg)
    XCTAssertEqual(unconstrainedNeg, neg)

    // Preserve real negative/zero/positive tracking widths (no fake widening or stripped tracking).
    XCTAssertLessThan(neg.width, zero.width)
    XCTAssertLessThan(zero.width, pos.width)
    // Width matches the widest line ("Second line": 10 letters + 1 space), not the combined string.
    let secondLineNegPx = 10 * (10 - 1) + 1 * (5 - 1)  // 94px -> ceil(62.67) + 2 = 65.0
    XCTAssertEqual(neg.width, (Double(secondLineNegPx) / scale).rounded(.up) + 2.0, accuracy: 1e-6)

    // Blank middle line in "A\n\nB" counts as 3 lines.
    let threeLines = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: "A\n\nB",
      maxWidth: maxWidth,
      lineLimit: nil,
      lineSpacing: 0,
      tracking: -0.5,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    XCTAssertEqual(threeLines.height, (Double(3 * lineHeightPx) / scale).rounded(.up) + 1.0, accuracy: 1e-6)
  }

  func testGreedyWordWrapLineLimitAndLineSpacingMatchGDIWrapping() {
    let scale = 1.5
    let lineHeightPx = 26

    // Three 7-char words under -0.5 tracking (-1px/char): each word is 7*9 = 63px,
    // space is 4px. Total single-line width = 63*3 + 4*2 = 197px (< 2 * 110px = 220px),
    // yet greedy word-wrap requires 3 lines at maxWidth = 73.33 DIPs (110px) because
    // 63 + 4 + 63 = 130px > 110px.
    let threeWordText = "Alpha01 Bravo02 Charlie"
    let wrapWidth = 110.0 / scale

    let wrapped3 = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: threeWordText,
      maxWidth: wrapWidth,
      lineLimit: nil,
      lineSpacing: 0,
      tracking: -0.5,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    let expectedThreeLineHeight = (Double(3 * lineHeightPx) / scale).rounded(.up) + 1.0
    XCTAssertEqual(wrapped3.height, expectedThreeLineHeight, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(wrapped3.width, wrapWidth + 1e-6)

    // lineLimit == 2 caps height to 2 lines and respects lineSpacing.
    let capped2 = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: threeWordText,
      maxWidth: wrapWidth,
      lineLimit: 2,
      lineSpacing: 4.0,
      tracking: -0.5,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    let expectedCappedHeight = (Double(2 * lineHeightPx) / scale + 4.0).rounded(.up) + 1.0
    XCTAssertEqual(capped2.height, expectedCappedHeight, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(capped2.width, wrapWidth + 1e-6)

    // lineLimit == 1 keeps single-line height and uses full maxWidth when overflowing
    // (does not shrink to the first wrapped word).
    let singleLine = NativeAPILeafMeasurer.gdiTrackedTextSize(
      text: threeWordText,
      maxWidth: wrapWidth,
      lineLimit: 1,
      lineSpacing: 0,
      tracking: -0.5,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    let expectedOneLineHeight = (Double(lineHeightPx) / scale).rounded(.up) + 1.0
    XCTAssertEqual(singleLine.height, expectedOneLineHeight, accuracy: 1e-6)
    XCTAssertEqual(singleLine.width, wrapWidth, accuracy: 1e-6)
  }

  func testSingleLineBaselineAndMultilineGDIFrameAdjustmentDoNotRegress() throws {
    let scale = 1.5
    let metrics = try XCTUnwrap(
      NativeAPILeafMeasurer.GDIFontMetrics.fromPixels(
        ascent: 21,
        descent: 6,
        externalLeading: 0,
        scale: scale
      )
    )
    let font = CrossSwiftUIRuntime.Font.system(size: 13)

    // Single-line baseline alignment must stay identical across -0.5, 0, and +2 tracking.
    for tracking in [-0.5, 0.0, 2.0] {
      var singleProps = NativeNodeProps()
      singleProps.text = "Single line baseline"
      singleProps.font = font
      singleProps.tracking = tracking
      let adj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: singleProps,
        logicalHeight: 16.0,
        scale: scale,
        usesWinUI: false,
        fontMetrics: { _ in metrics }
      )
      XCTAssertEqual(adj.yOffset, -1.0, accuracy: 1e-6)
      XCTAssertEqual(adj.heightExpansion, 2.0, accuracy: 1e-6)
      let applied = adj.applied(to: CrossSwiftUIRuntime.Rect(x: 10, y: 20, width: 120, height: 16))
      XCTAssertEqual(applied.origin.x, 10, accuracy: 1e-6)
      XCTAssertEqual(applied.width, 120, accuracy: 1e-6)
      XCTAssertEqual(applied.origin.y, 19, accuracy: 1e-6)
      XCTAssertEqual(applied.height, 18, accuracy: 1e-6)
    }

    // Two-line normalized box (32pt) expands to cover full 2 * 27px (36 DIPs) for -0.5, 0, +2.
    for tracking in [-0.5, 0.0, 2.0] {
      var twoLineProps = NativeNodeProps()
      twoLineProps.text = "Wrapped tracked two line label"
      twoLineProps.font = font
      twoLineProps.tracking = tracking
      let adj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: twoLineProps,
        logicalHeight: 32.0,
        scale: scale,
        usesWinUI: false,
        fontMetrics: { _ in metrics }
      )
      XCTAssertEqual(adj.yOffset, -1.0, accuracy: 1e-6)
      XCTAssertEqual(adj.heightExpansion, 4.0, accuracy: 1e-6)
      let nativeRect = adj.applied(to: CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 124, height: 32))
      XCTAssertEqual(
        NativeAPILeafMeasurer.gdiPixels(nativeRect.height, scale: scale),
        54
      )
    }

    // Two-line box with lineSpacing == 4.0 (logical 36pt) expands to 40pt (60px == 2*27 + 6).
    var spacedProps = NativeNodeProps()
    spacedProps.text = "Wrapped tracked spaced label"
    spacedProps.font = font
    spacedProps.tracking = -0.5
    spacedProps.lineSpacing = 4.0
    let spacedAdj = NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
      props: spacedProps,
      logicalHeight: 36.0,
      scale: scale,
      usesWinUI: false,
      fontMetrics: { _ in metrics }
    )
    XCTAssertEqual(spacedAdj.yOffset, -1.0, accuracy: 1e-6)
    XCTAssertEqual(spacedAdj.heightExpansion, 4.0, accuracy: 1e-6)

    // Explicit-newline multiline text is never shortened to desktopLineHeight, so adjustment is .zero.
    var newlineProps = NativeNodeProps()
    newlineProps.text = "Line 1\nLine 2"
    newlineProps.font = font
    newlineProps.tracking = -0.5
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: newlineProps,
        logicalHeight: 37.0,
        scale: scale,
        usesWinUI: false,
        fontMetrics: { _ in metrics }
      ),
      .zero
    )

    // WinUI and opaque-background labels remain untouched.
    var opaqueProps = NativeNodeProps()
    opaqueProps.text = "Opaque label"
    opaqueProps.font = font
    opaqueProps.tracking = -0.5
    opaqueProps.background = .white
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: opaqueProps,
        logicalHeight: 16.0,
        scale: scale,
        usesWinUI: false,
        fontMetrics: { _ in metrics }
      ),
      .zero
    )
    opaqueProps.background = nil
    XCTAssertEqual(
      NativeAPILeafMeasurer.gdiLabelFrameAdjustment(
        props: opaqueProps,
        logicalHeight: 16.0,
        scale: scale,
        usesWinUI: true,
        fontMetrics: { _ in metrics }
      ),
      .zero
    )
  }

  func testNormalizedGDITrackedDesktopBoxUsesActualLineCountAndEligibility() {
    let scale = 1.5
    let lineHeightPx = 28  // ceil(28 / 1.5) + 1 = 20.0 (matches 13pt GDI at 150% scale)
    let font = CrossSwiftUIRuntime.Font.system(size: 13)

    // Qualified single-line 13pt system text normalizes to 16pt even when raw GDI height is 20pt.
    let singleRequest = TextMeasureRequest(
      text: "First line",
      font: font,
      maxWidth: 220,
      tracking: -0.5
    )
    let singleLayout = NativeAPILeafMeasurer.gdiTrackedTextLayout(
      text: singleRequest.text,
      maxWidth: singleRequest.maxWidth,
      lineLimit: singleRequest.lineLimit,
      lineSpacing: singleRequest.lineSpacing,
      tracking: singleRequest.tracking,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    XCTAssertEqual(singleLayout.lineCount, 1)
    XCTAssertEqual(singleLayout.size.height, 20.0, accuracy: 1e-6)
    let normalizedSingle = NativeAPILeafMeasurer.normalizedGDITrackedDesktopBox(
      for: singleRequest,
      layout: singleLayout
    )
    XCTAssertEqual(normalizedSingle.height, 16.0, accuracy: 1e-6)
    XCTAssertEqual(normalizedSingle.width, singleLayout.size.width, accuracy: 1e-6)

    // Qualified wrapped multi-line system text normalizes using exact GDI line count (3 * 16 = 48pt).
    let wrapWidth = 110.0 / scale
    let wrappedRequest = TextMeasureRequest(
      text: "Alpha01 Bravo02 Charlie",
      font: font,
      maxWidth: wrapWidth,
      tracking: -0.5
    )
    let wrappedLayout = NativeAPILeafMeasurer.gdiTrackedTextLayout(
      text: wrappedRequest.text,
      maxWidth: wrappedRequest.maxWidth,
      lineLimit: wrappedRequest.lineLimit,
      lineSpacing: wrappedRequest.lineSpacing,
      tracking: wrappedRequest.tracking,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    XCTAssertEqual(wrappedLayout.lineCount, 3)
    let normalizedWrapped = NativeAPILeafMeasurer.normalizedGDITrackedDesktopBox(
      for: wrappedRequest,
      layout: wrappedLayout
    )
    XCTAssertEqual(normalizedWrapped.height, 48.0, accuracy: 1e-6)
    XCTAssertEqual(normalizedWrapped.width, wrappedLayout.size.width, accuracy: 1e-6)

    // Explicit newline text does not qualify for desktopLineHeight and keeps raw two-line GDI height.
    let newlineRequest = TextMeasureRequest(
      text: "First line\nSecond line",
      font: font,
      maxWidth: 220,
      tracking: -0.5
    )
    let newlineLayout = NativeAPILeafMeasurer.gdiTrackedTextLayout(
      text: newlineRequest.text,
      maxWidth: newlineRequest.maxWidth,
      lineLimit: newlineRequest.lineLimit,
      lineSpacing: newlineRequest.lineSpacing,
      tracking: newlineRequest.tracking,
      scale: scale,
      lineHeightPx: lineHeightPx,
      measurePiecePx: { Self.fixedAdvancePx($0, extraPx: $1) }
    )
    XCTAssertEqual(newlineLayout.lineCount, 2)
    XCTAssertEqual(newlineLayout.size.height, 39.0, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.normalizedGDITrackedDesktopBox(
        for: newlineRequest,
        layout: newlineLayout
      ),
      newlineLayout.size
    )

    // Non-system font, italic font, fallback script, tracked rich runs, and lineLimit == 0 stay unnormalized.
    let ineligibleRequests: [TextMeasureRequest] = [
      TextMeasureRequest(
        text: "First line",
        font: font.monospaced(),
        maxWidth: 220,
        tracking: -0.5
      ),
      TextMeasureRequest(
        text: "First line",
        font: font.italic(true),
        maxWidth: 220,
        tracking: -0.5
      ),
      TextMeasureRequest(
        text: "中文测试",
        font: font,
        maxWidth: 220,
        tracking: -0.5
      ),
      TextMeasureRequest(
        text: "First line",
        runs: [TextMeasureRun(text: "First line", font: font, tracking: -0.5)],
        font: font,
        maxWidth: 220,
        tracking: -0.5
      ),
      TextMeasureRequest(
        text: "First line",
        font: font,
        maxWidth: 220,
        lineLimit: 0,
        tracking: -0.5
      ),
    ]
    for ineligible in ineligibleRequests {
      XCTAssertEqual(
        NativeAPILeafMeasurer.normalizedGDITrackedDesktopBox(
          for: ineligible,
          layout: singleLayout
        ),
        singleLayout.size
      )
    }
  }

  #if os(Windows)
    func testLiveWindowsGDITrackedMultilineMeasuresTwoLinesAt150Percent() {
      let measurer = NativeAPILeafMeasurer()
      measurer.usesWinUILabels = false
      measurer.rasterScale = 1.5

      let font = CrossSwiftUIRuntime.Font.system(size: 13)
      let single = measurer.measureText(
        TextMeasureRequest(text: "First line", font: font, maxWidth: 220, tracking: -0.5)
      )
      XCTAssertEqual(single.height, 16.0, accuracy: 1e-6)

      let twoLine = "First line\nSecond line"
      let neg = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: -0.5)
      )
      let zero = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: 0.0)
      )
      let pos = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: 2.0)
      )

      let negUnconstrained = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: nil, tracking: -0.5)
      )

      XCTAssertGreaterThan(neg.height, single.height * 1.6)
      XCTAssertEqual(neg.height, pos.height, accuracy: 1e-6)
      XCTAssertEqual(negUnconstrained.height, neg.height, accuracy: 1e-6)
      XCTAssertEqual(neg.height, zero.height, accuracy: 4.0)
      XCTAssertLessThan(neg.width, zero.width)
      XCTAssertLessThan(zero.width, pos.width)
    }
  #endif
}
#endif
