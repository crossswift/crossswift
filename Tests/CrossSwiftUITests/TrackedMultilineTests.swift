#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import NativeAPI
import XCTest

final class TrackedMultilineTests: XCTestCase {
  private struct RecordedMeasureCall {
    let text: String
    let options: NativeAPI.TextMeasureOptions
  }

  /// Deterministic upstream `View.measureText` stub that honors explicit `\n`/`\r\n`
  /// breaks, greedy word wrapping, `lineLimit`, `lineSpacing`, and negative/zero/positive
  /// `tracking`.
  private static func stubMeasureText(
    _ text: String,
    options: NativeAPI.TextMeasureOptions,
    lineHeight: Double = 20.0
  ) -> NativeAPI.Size {
    let charWidth = 8.0
    let spaceWidth = 4.0
    let tracking = options.tracking.isFinite ? options.tracking : 0.0
    let maxWidth = (options.maxWidth.isFinite && options.maxWidth > 0) ? options.maxWidth : nil
    let lineSpacing = (options.lineSpacing.isFinite && options.lineSpacing > 0) ? options.lineSpacing : 0.0

    func advance(_ piece: String) -> Double {
      var total = 0.0
      for scalar in piece.unicodeScalars {
        let base = (scalar == " " || scalar == "\t") ? spaceWidth : charWidth
        total += base + tracking
      }
      return max(0.0, total)
    }

    if options.lineLimit == 1 {
      var filtered = String.UnicodeScalarView()
      for scalar in text.unicodeScalars {
        if scalar == "\r" { continue }
        if scalar == "\n" {
          if lineSpacing > 0 { break }
          continue
        }
        filtered.append(scalar)
      }
      var width = advance(String(filtered))
      if let maxWidth {
        width = min(width, maxWidth)
      }
      return NativeAPI.Size(width: max(1.0, width), height: lineHeight)
    }

    var lineWidths: [Double] = [0.0]
    var lineHasContent: [Bool] = [false]
    let scalars = text.unicodeScalars
    var index = scalars.startIndex
    while index < scalars.endIndex {
      let scalar = scalars[index]
      if scalar == "\r" {
        index = scalars.index(after: index)
        continue
      }
      if scalar == "\n" {
        lineWidths.append(0.0)
        lineHasContent.append(false)
        index = scalars.index(after: index)
        continue
      }
      let isSpace = (scalar == " " || scalar == "\t")
      let start = index
      index = scalars.index(after: index)
      while index < scalars.endIndex {
        let next = scalars[index]
        if next == "\r" || next == "\n" { break }
        if (next == " " || next == "\t") != isSpace { break }
        index = scalars.index(after: index)
      }
      let piece = String(text[start..<index])
      let pieceWidth = advance(piece)
      let last = lineWidths.count - 1
      if let maxWidth, lineHasContent[last], !isSpace, lineWidths[last] + pieceWidth > maxWidth {
        lineWidths.append(0.0)
        lineHasContent.append(false)
      }
      let current = lineWidths.count - 1
      if !lineHasContent[current], isSpace, lineWidths.count > 1 {
        continue
      }
      lineHasContent[current] = true
      lineWidths[current] += pieceWidth
    }

    let effectiveLines: Int
    if options.lineLimit > 0 {
      effectiveLines = min(lineWidths.count, Int(options.lineLimit))
    } else {
      effectiveLines = lineWidths.count
    }

    var widest = 0.0
    for i in 0..<effectiveLines {
      widest = max(widest, lineWidths[i])
    }
    if let maxWidth {
      widest = min(widest, maxWidth)
    }
    let height =
      Double(effectiveLines) * lineHeight
      + Double(max(0, effectiveLines - 1)) * lineSpacing
    return NativeAPI.Size(width: max(1.0, widest), height: height)
  }

  func testMakeOptionsForwardsNegativeTrackingWrappingAndLineSpacing() {
    var customFont = CrossSwiftUIRuntime.Font.system(size: 14).weight(.semibold).italic(true)
    customFont.family = "Segoe UI"
    let negOpts = NativeAPILeafMeasurer.makeOptions(
      font: customFont,
      maxWidth: 180.0,
      lineLimit: 2,
      lineSpacing: 4.5,
      tracking: -0.5
    )
    XCTAssertEqual(negOpts.fontFamily, "Segoe UI")
    XCTAssertEqual(negOpts.fontSize, 14.0, accuracy: 1e-6)
    XCTAssertEqual(negOpts.fontWeight, 600)
    XCTAssertTrue(negOpts.italic)
    XCTAssertEqual(negOpts.maxWidth, 180.0, accuracy: 1e-6)
    XCTAssertEqual(negOpts.lineLimit, 2)
    XCTAssertEqual(negOpts.lineSpacing, 4.5, accuracy: 1e-6)
    XCTAssertEqual(negOpts.tracking, -0.5, accuracy: 1e-6)

    let defaultOpts = NativeAPILeafMeasurer.makeOptions(
      font: nil,
      maxWidth: nil,
      lineLimit: 0,
      lineSpacing: .nan,
      tracking: .infinity
    )
    XCTAssertEqual(defaultOpts.maxWidth, 0.0, accuracy: 1e-6)
    XCTAssertEqual(defaultOpts.lineLimit, 0)
    XCTAssertEqual(defaultOpts.lineSpacing, 0.0, accuracy: 1e-6)
    XCTAssertEqual(defaultOpts.tracking, 0.0, accuracy: 1e-6)

    var emptyFamilyFont = CrossSwiftUIRuntime.Font.system(size: 13)
    emptyFamilyFont.family = ""
    let nonPositiveWidthOpts = NativeAPILeafMeasurer.makeOptions(
      font: emptyFamilyFont,
      maxWidth: -10.0,
      lineLimit: -3,
      lineSpacing: 0.0,
      tracking: 2.0
    )
    XCTAssertNil(nonPositiveWidthOpts.fontFamily)
    XCTAssertEqual(nonPositiveWidthOpts.maxWidth, 0.0, accuracy: 1e-6)
    XCTAssertEqual(nonPositiveWidthOpts.lineLimit, 0)
    XCTAssertEqual(nonPositiveWidthOpts.tracking, 2.0, accuracy: 1e-6)
  }

  func testMeasureTextRoutesTrackedMultilineAndLineBreaksThroughViewMeasureText() throws {
    var calls: [RecordedMeasureCall] = []
    let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { text, options in
      calls.append(RecordedMeasureCall(text: text, options: options))
      return Self.stubMeasureText(text, options: options, lineHeight: 20.0)
    })
    #if os(Windows)
      measurer.usesWinUILabels = false
      measurer.rasterScale = 1.5
    #endif

    let font = CrossSwiftUIRuntime.Font.system(size: 13)
    let sampleLF = "First line\nSecond line"
    let sampleCRLF = "First line\r\nSecond line"
    let maxWidth = 180.0

    let neg = measurer.measureText(
      TextMeasureRequest(text: sampleLF, font: font, maxWidth: maxWidth, tracking: -0.5)
    )
    let zero = measurer.measureText(
      TextMeasureRequest(text: sampleLF, font: font, maxWidth: maxWidth, tracking: 0.0)
    )
    let pos = measurer.measureText(
      TextMeasureRequest(text: sampleLF, font: font, maxWidth: maxWidth, tracking: 2.0)
    )
    let crlf = measurer.measureText(
      TextMeasureRequest(text: sampleCRLF, font: font, maxWidth: maxWidth, tracking: -0.5)
    )
    let unconstrainedNeg = measurer.measureText(
      TextMeasureRequest(text: sampleLF, font: font, maxWidth: nil, tracking: -0.5)
    )

    // Explicit newlines keep exact 2-line upstream height across negative, zero, and positive tracking.
    XCTAssertEqual(neg.height, 40.0, accuracy: 1e-6)
    XCTAssertEqual(zero.height, 40.0, accuracy: 1e-6)
    XCTAssertEqual(pos.height, 40.0, accuracy: 1e-6)
    XCTAssertEqual(crlf, neg)
    XCTAssertEqual(unconstrainedNeg, neg)

    // Preserve real negative/zero/positive tracking widths via View.measureText.
    XCTAssertLessThan(neg.width, zero.width)
    XCTAssertLessThan(zero.width, pos.width)

    // Verify negative tracking and maxWidth were forwarded directly to View.measureText.
    let negCall = try XCTUnwrap(calls.first { $0.text == sampleLF && $0.options.tracking == -0.5 })
    XCTAssertEqual(negCall.options.maxWidth, maxWidth, accuracy: 1e-6)
    XCTAssertEqual(negCall.options.lineLimit, 0)

    // Blank middle line in "A\n\nB" counts as 3 lines.
    let threeLines = measurer.measureText(
      TextMeasureRequest(text: "A\n\nB", font: font, maxWidth: maxWidth, tracking: -0.5)
    )
    XCTAssertEqual(threeLines.height, 60.0, accuracy: 1e-6)

    // Explicit newlines with lineLimit and lineSpacing forward options directly to View.measureText.
    let spacedCapped = measurer.measureText(
      TextMeasureRequest(
        text: "A\nB\nC",
        font: font,
        maxWidth: maxWidth,
        lineLimit: 2,
        lineSpacing: 4.0,
        tracking: -0.5
      )
    )
    XCTAssertEqual(spacedCapped.height, 44.0, accuracy: 1e-6)
    let cappedCall = try XCTUnwrap(calls.first { $0.text == "A\nB\nC" })
    XCTAssertEqual(cappedCall.options.lineLimit, 2)
    XCTAssertEqual(cappedCall.options.lineSpacing, 4.0, accuracy: 1e-6)
    XCTAssertEqual(cappedCall.options.tracking, -0.5, accuracy: 1e-6)
  }

  func testSwiftUILineBoxPoliciesWithTrackedViewMeasureText() throws {
    var calls: [RecordedMeasureCall] = []
    let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { text, options in
      calls.append(RecordedMeasureCall(text: text, options: options))
      return Self.stubMeasureText(text, options: options, lineHeight: 20.0)
    })
    #if os(Windows)
      measurer.usesWinUILabels = false
      measurer.rasterScale = 1.5
    #endif

    let font = CrossSwiftUIRuntime.Font.system(size: 13)

    // Qualified single-line 13pt system text normalizes to 16pt while preserving negative-tracked width.
    let singleConstrained = measurer.measureText(
      TextMeasureRequest(text: "First line", font: font, maxWidth: 220, tracking: -0.5)
    )
    let singleUnconstrained = measurer.measureText(
      TextMeasureRequest(text: "First line", font: font, maxWidth: nil, tracking: -0.5)
    )
    XCTAssertEqual(singleConstrained.height, 16.0, accuracy: 1e-6)
    XCTAssertEqual(singleUnconstrained.height, 16.0, accuracy: 1e-6)
    XCTAssertEqual(singleConstrained.width, singleUnconstrained.width, accuracy: 1e-6)

    // Qualified wrapped multi-line system text normalizes to desktopLineHeight * lineCount (3 * 16 = 48pt).
    let threeWordText = "Alpha01 Bravo02 Charlie"
    let wrapWidth = 80.0
    let wrapped3 = measurer.measureText(
      TextMeasureRequest(text: threeWordText, font: font, maxWidth: wrapWidth, tracking: -0.5)
    )
    XCTAssertEqual(wrapped3.height, 48.0, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(wrapped3.width, wrapWidth + 1e-6)

    // lineLimit == 2 with lineSpacing == 4.0 applies SwiftUI spacedDesktopLineBox (2 * 16 + 4 = 36pt).
    let cappedSpaced = measurer.measureText(
      TextMeasureRequest(
        text: threeWordText,
        font: font,
        maxWidth: wrapWidth,
        lineLimit: 2,
        lineSpacing: 4.0,
        tracking: -0.5
      )
    )
    XCTAssertEqual(cappedSpaced.height, 36.0, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(cappedSpaced.width, wrapWidth + 1e-6)

    // lineLimit == 1 keeps single-line SwiftUI box (16pt) and caps width at maxWidth.
    let singleCapped = measurer.measureText(
      TextMeasureRequest(
        text: threeWordText,
        font: font,
        maxWidth: wrapWidth,
        lineLimit: 1,
        tracking: -0.5
      )
    )
    XCTAssertEqual(singleCapped.height, 16.0, accuracy: 1e-6)
    XCTAssertEqual(singleCapped.width, wrapWidth, accuracy: 1e-6)

    // Explicit newline text does not qualify for desktopLineHeight and keeps raw 2-line height.
    let explicitNewline = measurer.measureText(
      TextMeasureRequest(text: "First line\nSecond line", font: font, maxWidth: 220, tracking: -0.5)
    )
    XCTAssertEqual(explicitNewline.height, 40.0, accuracy: 1e-6)

    // Non-system font, italic font, tracked fallback script, tracked rich runs, and lineLimit == 0
    // stay unnormalized at raw View.measureText height (20pt).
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
      let measured = measurer.measureText(ineligible)
      XCTAssertEqual(measured.height, 20.0, accuracy: 1e-6)
    }

    // Untracked fallback script still qualifies for fallbackLineBox (16pt).
    let untrackedFallback = measurer.measureText(
      TextMeasureRequest(text: "中文测试", font: font, maxWidth: 220, tracking: 0.0)
    )
    XCTAssertEqual(untrackedFallback.height, 16.0, accuracy: 1e-6)

    // Multiline rich text runs with run-level negative tracking forward tracking to View.measureText.
    calls.removeAll()
    let runMultiline = measurer.measureText(
      TextMeasureRequest(
        text: "First line\nSecond line",
        runs: [
          TextMeasureRun(text: "First line\n", font: font, tracking: -0.5),
          TextMeasureRun(text: "Second line", font: font, tracking: -0.5),
        ],
        font: font,
        maxWidth: 220,
        tracking: 0.0
      )
    )
    XCTAssertEqual(runMultiline.height, 40.0, accuracy: 1e-6)
    let joinedRunCall = try XCTUnwrap(calls.first { $0.text == "First line\nSecond line" })
    XCTAssertEqual(joinedRunCall.options.tracking, -0.5, accuracy: 1e-6)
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
      XCTAssertEqual(Int((nativeRect.height * scale).rounded()), 54)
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

    // WinUI3 and opaque-background labels remain untouched.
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

  #if os(Windows)
    func testWinUI3DistinctionForTrackedMultilineAndLineBoxes() throws {
      var calls: [RecordedMeasureCall] = []
      let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: { text, options in
        calls.append(RecordedMeasureCall(text: text, options: options))
        return Self.stubMeasureText(text, options: options, lineHeight: 20.0)
      })
      let font = CrossSwiftUIRuntime.Font.system(size: 13)
      let twoLine = "First line\nSecond line"

      // Win32 GDI (`usesWinUILabels == false`): does not rewrite system font to Segoe UI Variable,
      // and keeps raw View.measureText height for explicit-newline text regardless of tracking.
      measurer.usesWinUILabels = false
      let gdiUntracked = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: 0.0)
      )
      let gdiTracked = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: -0.5)
      )
      XCTAssertEqual(gdiUntracked.height, 40.0, accuracy: 1e-6)
      XCTAssertEqual(gdiTracked.height, 40.0, accuracy: 1e-6)
      XCTAssertLessThan(gdiTracked.width, gdiUntracked.width)
      let gdiCall = try XCTUnwrap(calls.first { $0.text == twoLine && $0.options.tracking == -0.5 })
      XCTAssertNotEqual(gdiCall.options.fontFamily, "Segoe UI Variable Small")

      // WinUI3 (`usesWinUILabels == true`): invalidates caches on toggle, resolves optical
      // Segoe UI Variable face for eligible Latin text and explicit-newline paragraphs
      // (`winUIParagraphLine`), including when explicit kerning/tracking is requested.
      calls.removeAll()
      measurer.usesWinUILabels = true
      let winUISingleTracked = measurer.measureText(
        TextMeasureRequest(text: "First line", font: font, maxWidth: 220, tracking: -0.5)
      )
      let winUIUntracked = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: 0.0)
      )
      let winUISpaced = measurer.measureText(
        TextMeasureRequest(
          text: twoLine,
          font: font,
          maxWidth: 220,
          lineSpacing: 4.0,
          tracking: 0.0
        )
      )
      let winUITracked = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: -0.5)
      )
      let winUIPositiveTracked = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: 2.0)
      )
      XCTAssertEqual(winUISingleTracked.height, 16.0, accuracy: 1e-6)
      XCTAssertEqual(winUIUntracked.height, 32.0, accuracy: 1e-6)
      XCTAssertEqual(winUISpaced.height, 36.0, accuracy: 1e-6)
      XCTAssertEqual(winUITracked.height, 32.0, accuracy: 1e-6)
      XCTAssertEqual(winUIPositiveTracked.height, 32.0, accuracy: 1e-6)

      let winUISingleCall = try XCTUnwrap(
        calls.first { $0.text == "First line" && $0.options.tracking == -0.5 }
      )
      XCTAssertEqual(winUISingleCall.options.fontFamily, "Segoe UI Variable Small")
      XCTAssertEqual(winUISingleCall.options.fontWeight, 510)

      let winUIParagraphCall = try XCTUnwrap(
        calls.first { $0.text == twoLine && $0.options.tracking == 0.0 }
      )
      XCTAssertEqual(winUIParagraphCall.options.fontFamily, "Segoe UI Variable Small")
      XCTAssertEqual(winUIParagraphCall.options.fontWeight, 510)

      let winUITrackedNewlineCall = try XCTUnwrap(
        calls.first { $0.text == twoLine && $0.options.tracking == -0.5 }
      )
      XCTAssertEqual(winUITrackedNewlineCall.options.tracking, -0.5, accuracy: 1e-6)
      XCTAssertEqual(winUITrackedNewlineCall.options.fontFamily, "Segoe UI Variable Small")
      XCTAssertEqual(winUITrackedNewlineCall.options.fontWeight, 510)

      // WinUI3 auto-calibrated tracking remains clamped non-negative.
      XCTAssertEqual(
        NativeAPILeafMeasurer.winUITracking(ideal: 90, measured: 100, count: 10, size: 13),
        0.0,
        accuracy: 1e-6
      )
    }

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
      let twoLineCRLF = "First line\r\nSecond line"
      let neg = measurer.measureText(
        TextMeasureRequest(text: twoLine, font: font, maxWidth: 220, tracking: -0.5)
      )
      let crlf = measurer.measureText(
        TextMeasureRequest(text: twoLineCRLF, font: font, maxWidth: 220, tracking: -0.5)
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
      let threeLine = measurer.measureText(
        TextMeasureRequest(text: "A\n\nB", font: font, maxWidth: 220, tracking: -0.5)
      )

      XCTAssertGreaterThan(neg.height, single.height * 1.6)
      XCTAssertEqual(neg.height, pos.height, accuracy: 1e-6)
      XCTAssertEqual(crlf.height, neg.height, accuracy: 1e-6)
      XCTAssertEqual(negUnconstrained.height, neg.height, accuracy: 1e-6)
      XCTAssertEqual(neg.height, zero.height, accuracy: 4.0)
      XCTAssertGreaterThan(threeLine.height, neg.height)
      XCTAssertLessThan(neg.width, zero.width)
      XCTAssertLessThan(zero.width, pos.width)
    }
  #endif
}
#endif
