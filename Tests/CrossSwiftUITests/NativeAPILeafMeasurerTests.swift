#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import NativeAPI
import XCTest

final class NativeAPILeafMeasurerTests: XCTestCase {
  private struct RecordedRunsCall {
    let runs: [NativeAPI.TextRun]
    let options: NativeAPI.TextLayoutOptions
  }

  private static func makeLayoutMetrics(
    valid: Bool = true,
    backend: NativeAPI.ViewBackend = .native,
    scaleFactor: Double = 1.0,
    width: Double = 100.0,
    height: Double = 18.0,
    lineCount: CInt = 1,
    firstBaseline: Double = 14.0,
    lastBaseline: Double? = nil
  ) -> NativeAPI.TextLayoutMetrics {
    let resolvedLast = lastBaseline ?? firstBaseline
    let bounds = NativeAPI.Rectangle(
      x: 0,
      y: 0,
      width: width.isFinite ? max(0, width) : 0,
      height: height.isFinite ? max(0, height) : 0
    )
    let zeroInsets = NativeAPI.EdgeInsets(top: 0, right: 0, bottom: 0, left: 0)
    return NativeAPI.TextLayoutMetrics(
      valid: valid,
      backend: backend,
      scaleFactor: scaleFactor,
      size: NativeAPI.Size(width: width, height: height),
      lineCount: lineCount,
      firstBaseline: firstBaseline,
      lastBaseline: resolvedLast,
      logicalBounds: bounds,
      inkBounds: bounds,
      contentInsets: zeroInsets,
      clipMargins: zeroInsets
    )
  }

  private static func makeFontMatch(
    status: NativeAPI.FontMatchStatus = .resolved,
    isAvailable: Bool = true,
    requestedFamily: String? = nil,
    resolvedFamily: String? = "System Sans",
    fontSize: Double = 13.0,
    requestedWeight: CInt = 400,
    resolvedWeight: CInt = 400,
    italic: Bool = false,
    isVariableFont: Bool = false,
    isSyntheticBold: Bool = false,
    isFamilyFallback: Bool = false,
    isWeightApproximated: Bool = false,
    isGlyphFallback: Bool = false
  ) -> NativeAPI.FontMatchResult {
    NativeAPI.FontMatchResult(
      status: status,
      isAvailable: isAvailable,
      backend: "stub",
      requestedFamily: requestedFamily,
      resolvedFamily: resolvedFamily,
      resolvedFace: resolvedFamily,
      postscriptName: nil,
      fontSize: fontSize,
      requestedWeight: requestedWeight,
      resolvedWeight: resolvedWeight,
      requestedItalic: italic,
      resolvedItalic: italic,
      isVariableFont: isVariableFont,
      isSyntheticBold: isSyntheticBold,
      isSyntheticItalic: false,
      isFamilyFallback: isFamilyFallback,
      isWeightApproximated: isWeightApproximated,
      isGlyphFallback: isGlyphFallback,
      isFallback: isFamilyFallback || isWeightApproximated || isGlyphFallback || isSyntheticBold,
      fallbackGranularity: .glyphRun,
      glyphFallbackFamilies: isGlyphFallback ? ["Fallback"] : []
    )
  }

  private static func makeFontMetrics(
    valid: Bool = true,
    ascent: Double = 14.0,
    descent: Double = 4.0,
    leading: Double = 1.0,
    fontSize: Double = 13.0
  ) -> NativeAPI.FontMetrics {
    NativeAPI.FontMetrics(
      valid: valid,
      isFallback: false,
      resolvedFamily: "System Sans",
      fontSize: fontSize,
      ascent: ascent,
      descent: descent,
      leading: leading,
      lineHeight: ascent + descent + leading,
      capHeight: ascent * 0.72,
      xHeight: ascent * 0.52
    )
  }

  func testMeasureTextRunsLayoutForwardsMixedRunsAndAppliesOpticalLineBox() throws {
    var runsCalls: [RecordedRunsCall] = []
    var plainTextCalls = 0
    let measurer = NativeAPILeafMeasurer(
      nativeTextMeasurer: { _, _ in
        plainTextCalls += 1
        return NativeAPI.Size(width: 200, height: 22)
      },
      nativeTextRunsLayoutMeasurer: { runs, options in
        runsCalls.append(RecordedRunsCall(runs: runs, options: options))
        if options.maxWidth > 0 && options.maxWidth < 120 {
          return Self.makeLayoutMetrics(
            backend: .native,
            scaleFactor: options.scaleFactor,
            width: 95.4,
            height: 36.2,
            lineCount: 2,
            firstBaseline: 14.0,
            lastBaseline: 32.0
          )
        }
        return Self.makeLayoutMetrics(
          backend: .native,
          scaleFactor: options.scaleFactor,
          width: 112.2,
          height: 18.1,
          lineCount: 1,
          firstBaseline: 14.0,
          lastBaseline: 14.0
        )
      }
    )
    #if os(Windows)
      measurer.usesWinUILabels = false
      measurer.rasterScale = 1.5
    #endif

    let baseFont = CrossSwiftUIRuntime.Font.system(size: 13)
    let runs = [
      TextMeasureRun(text: "Hello ", font: baseFont.weight(.bold)),
      TextMeasureRun(text: "world", font: baseFont.italic()),
    ]

    // Unconstrained same-size system runs keep desktopLineHeight (16pt) and single-layout cushion.
    let single = measurer.measureText(
      TextMeasureRequest(text: "Hello world", runs: runs, font: baseFont)
    )
    XCTAssertEqual(plainTextCalls, 0, "Valid measureTextRunsLayout should not fall back to measureText")
    XCTAssertEqual(runsCalls.count, 1)
    let call = try XCTUnwrap(runsCalls.first)
    XCTAssertEqual(call.runs.count, 2)
    XCTAssertEqual(call.runs[0].text, "Hello ")
    XCTAssertEqual(call.runs[0].fontWeight, 700)
    XCTAssertFalse(call.runs[0].italic)
    XCTAssertEqual(call.runs[1].text, "world")
    XCTAssertTrue(call.runs[1].italic)
    // Mixing regular and italic runs must keep base options.italic == false so
    // non-italic runs are not forced into italic by ORing `run.italic || options.italic`.
    XCTAssertFalse(call.options.italic)
    XCTAssertEqual(single.height, 16.0, accuracy: 1e-6)
    #if os(Windows)
      XCTAssertEqual(call.options.scaleFactor, 1.5, accuracy: 1e-6)
      XCTAssertEqual(single.width, 115.0, accuracy: 1e-6) // ceil(112.2) + 2
    #else
      XCTAssertEqual(single.width, 116.0, accuracy: 1e-6) // ceil(112.2) + 3
    #endif

    // Wrapped 2-line same-size system runs normalize via exact lineCount * desktopLineHeight.
    let wrapped = measurer.measureText(
      TextMeasureRequest(text: "Hello world", runs: runs, font: baseFont, maxWidth: 100)
    )
    XCTAssertEqual(wrapped.height, 32.0, accuracy: 1e-6)
    XCTAssertLessThanOrEqual(wrapped.width, 100.0 + 1e-6)

    // Spaced 2-line same-size system runs apply spacedDesktopLineBox (2 * 16 + 4 = 36pt).
    let spaced = measurer.measureText(
      TextMeasureRequest(
        text: "Hello world", runs: runs, font: baseFont, maxWidth: 100, lineSpacing: 4.0)
    )
    XCTAssertEqual(spaced.height, 36.0, accuracy: 1e-6)

    // Mixed font sizes disqualify desktopLineHeight and preserve native runs height.
    let mixedSizes = [
      TextMeasureRun(text: "Small ", font: .system(size: 11)),
      TextMeasureRun(text: "Large", font: .system(size: 20, weight: .semibold)),
    ]
    let mixedResult = measurer.measureText(
      TextMeasureRequest(text: "Small Large", runs: mixedSizes, font: baseFont)
    )
    #if os(Windows)
      XCTAssertEqual(mixedResult.height, 20.0, accuracy: 1e-6) // ceil(18.1) + 1
    #else
      XCTAssertEqual(mixedResult.height, 19.0, accuracy: 1e-6) // ceil(18.1)
    #endif

    // Explicit run-level tracking disables desktopLineHeight and forwards tracking to TextRun.
    runsCalls.removeAll()
    let trackedRuns = [
      TextMeasureRun(text: "Tracked ", font: baseFont, tracking: -0.5),
      TextMeasureRun(text: "runs", font: baseFont, tracking: 1.5),
    ]
    let trackedResult = measurer.measureText(
      TextMeasureRequest(text: "Tracked runs", runs: trackedRuns, font: baseFont, tracking: 0.25)
    )
    let trackedCall = try XCTUnwrap(runsCalls.first)
    XCTAssertEqual(trackedCall.runs[0].tracking, -0.5, accuracy: 1e-6)
    XCTAssertEqual(trackedCall.runs[1].tracking, 1.5, accuracy: 1e-6)
    XCTAssertEqual(trackedCall.options.tracking, 0.25, accuracy: 1e-6)
    #if os(Windows)
      XCTAssertEqual(trackedResult.height, 20.0, accuracy: 1e-6)
    #else
      XCTAssertEqual(trackedResult.height, 19.0, accuracy: 1e-6)
    #endif
  }

  func testInvalidAndUnsupportedRunsLayoutMetricsFallBackSafely() {
    let invalidPayloads: [(name: String, metrics: NativeAPI.TextLayoutMetrics)] = [
      ("invalid-flag", Self.makeLayoutMetrics(valid: false, backend: .native)),
      ("nan-width", Self.makeLayoutMetrics(backend: .native, width: .nan, height: 18)),
      ("nan-height", Self.makeLayoutMetrics(backend: .native, width: 80, height: .nan)),
      ("inf-width", Self.makeLayoutMetrics(backend: .native, width: .infinity, height: 18)),
      ("negative-width", Self.makeLayoutMetrics(backend: .native, width: -12, height: 18)),
      ("negative-height", Self.makeLayoutMetrics(backend: .native, width: 80, height: -4)),
      ("zero-width-non-empty", Self.makeLayoutMetrics(backend: .native, width: 0, height: 18)),
      ("zero-height-non-empty", Self.makeLayoutMetrics(backend: .native, width: 80, height: 0)),
      ("zero-line-count", Self.makeLayoutMetrics(backend: .native, width: 80, height: 18, lineCount: 0)),
      ("nan-baseline", Self.makeLayoutMetrics(backend: .native, firstBaseline: .nan, lastBaseline: 14)),
      ("negative-baseline", Self.makeLayoutMetrics(backend: .native, firstBaseline: -1, lastBaseline: 14)),
      ("inverted-baselines", Self.makeLayoutMetrics(backend: .native, firstBaseline: 20, lastBaseline: 10)),
      ("unsupported-backend", Self.makeLayoutMetrics(backend: .winUi3, width: 80, height: 18)),
    ]

    let font = CrossSwiftUIRuntime.Font.custom("Georgia", size: 14)
    let runs = [
      TextMeasureRun(text: "Alpha ", font: font),
      TextMeasureRun(text: "Beta", font: font.weight(.bold)),
    ]
    let request = TextMeasureRequest(text: "Alpha Beta", runs: runs, font: font)

    for entry in invalidPayloads {
      XCTAssertFalse(
        NativeAPILeafMeasurer.isValidTextLayoutMetrics(
          entry.metrics, expectedBackend: .native, isEmpty: false),
        entry.name
      )
      var fallbackCalls = 0
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { text, _ in
          fallbackCalls += 1
          return NativeAPI.Size(width: Double(text.count) * 7.0, height: 19.0)
        },
        nativeTextRunsLayoutMeasurer: { _, _ in entry.metrics }
      )
      #if os(Windows)
        measurer.usesWinUILabels = false
      #endif
      let measured = measurer.measureText(request)
      XCTAssertGreaterThan(fallbackCalls, 0, "Fallback must run for \(entry.name)")
      XCTAssertTrue(measured.width.isFinite && measured.width > 0, entry.name)
      XCTAssertTrue(measured.height.isFinite && measured.height > 0, entry.name)
      XCTAssertEqual(measured.height, 19.0, accuracy: 1e-6, entry.name)
    }

    // Even if both measureTextRunsLayout and measureText return NaN/negative,
    // DeterministicLeafMeasurer still produces finite positive dimensions.
    let doubleFaultMeasurer = NativeAPILeafMeasurer(
      nativeTextMeasurer: { _, _ in NativeAPI.Size(width: .nan, height: -5) },
      nativeTextRunsLayoutMeasurer: { _, _ in
        Self.makeLayoutMetrics(backend: .native, width: .infinity, height: .nan)
      }
    )
    let safeSize = doubleFaultMeasurer.measureText(request)
    XCTAssertTrue(safeSize.width.isFinite && safeSize.width > 0)
    XCTAssertTrue(safeSize.height.isFinite && safeSize.height > 0)

    // All-empty runs return width 0 and finite positive height without invoking runs layout.
    var emptyRunsInvoked = false
    let emptyMeasurer = NativeAPILeafMeasurer(
      nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 4, height: 17) },
      nativeTextRunsLayoutMeasurer: { _, _ in
        emptyRunsInvoked = true
        return Self.makeLayoutMetrics(backend: .native, width: 0, height: 0, lineCount: 0)
      }
    )
    let emptySize = emptyMeasurer.measureText(
      TextMeasureRequest(text: "", runs: [TextMeasureRun(text: "")], font: font)
    )
    XCTAssertFalse(emptyRunsInvoked)
    XCTAssertEqual(emptySize.width, 0, accuracy: 1e-6)
    XCTAssertEqual(emptySize.height, 17.0, accuracy: 1e-6)
  }

  func testMeasuredTextBaselineUsesNativeRunsAndLayoutWithSafeFallback() {
    let font = CrossSwiftUIRuntime.Font.system(size: 13)
    let runs = [
      TextMeasureRun(text: "Base ", font: font),
      TextMeasureRun(text: "Line", font: font.weight(.bold)),
    ]
    let runsRequest = TextMeasureRequest(text: "Base Line", runs: runs, font: font)
    let plainRequest = TextMeasureRequest(text: "Plain line", font: font)

    let measurer = NativeAPILeafMeasurer(
      nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
      nativeTextRunsLayoutMeasurer: { _, _ in
        Self.makeLayoutMetrics(
          backend: .native,
          width: 72,
          height: 36,
          lineCount: 2,
          firstBaseline: 14.5,
          lastBaseline: 32.5
        )
      },
      nativeTextLayoutMeasurer: { _, _ in
        Self.makeLayoutMetrics(
          backend: .native,
          width: 70,
          height: 18,
          lineCount: 1,
          firstBaseline: 13.75,
          lastBaseline: 13.75
        )
      },
      nativeFontMetricsMeasurer: { _ in Self.makeFontMetrics(ascent: 12.5, descent: 3.5) }
    )
    #if os(Windows)
      measurer.usesWinUILabels = false
    #endif

    XCTAssertEqual(measurer.measuredTextBaseline(runsRequest, last: false) ?? -1, 14.5, accuracy: 1e-6)
    XCTAssertEqual(measurer.measuredTextBaseline(runsRequest, last: true) ?? -1, 32.5, accuracy: 1e-6)
    XCTAssertEqual(measurer.measuredTextBaseline(plainRequest, last: false) ?? -1, 13.75, accuracy: 1e-6)

    // Invalid layout metrics fall back cleanly to measureFontMetrics ascent for first baseline,
    // and return nil for last baseline instead of guessing.
    let fallbackMeasurer = NativeAPILeafMeasurer(
      nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
      nativeTextRunsLayoutMeasurer: { _, _ in
        Self.makeLayoutMetrics(valid: false, backend: .native, firstBaseline: .nan)
      },
      nativeTextLayoutMeasurer: { _, _ in
        Self.makeLayoutMetrics(backend: .winUi3, firstBaseline: 15.0)
      },
      nativeFontMetricsMeasurer: { _ in Self.makeFontMetrics(ascent: 12.5, descent: 3.5) }
    )
    #if os(Windows)
      fallbackMeasurer.usesWinUILabels = false
    #endif
    XCTAssertEqual(
      fallbackMeasurer.measuredTextBaseline(runsRequest, last: false) ?? -1, 12.5, accuracy: 1e-6)
    XCTAssertNil(fallbackMeasurer.measuredTextBaseline(runsRequest, last: true))
    XCTAssertEqual(
      fallbackMeasurer.measuredTextBaseline(plainRequest, last: false) ?? -1, 12.5, accuracy: 1e-6)
  }

  #if os(Windows)
    func testWinUIVsGDIDistinctionsForRunsLayoutBaselinesAndFontResolution() throws {
      var runsCalls: [RecordedRunsCall] = []
      var fallbackTextCalls = 0
      var activeBackend: NativeAPI.ViewBackend = .winUi3
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { text, _ in
          fallbackTextCalls += 1
          return NativeAPI.Size(width: Double(text.count) * 7.0, height: 20.0)
        },
        nativeTextRunsLayoutMeasurer: { runs, options in
          runsCalls.append(RecordedRunsCall(runs: runs, options: options))
          return Self.makeLayoutMetrics(
            backend: activeBackend,
            scaleFactor: options.scaleFactor,
            width: 88.2,
            height: 17.2,
            lineCount: 1,
            firstBaseline: activeBackend == .winUi3 ? 12.2 : 15.0,
            lastBaseline: activeBackend == .winUi3 ? 12.2 : 15.0
          )
        },
        nativeTextLayoutMeasurer: { _, options in
          Self.makeLayoutMetrics(
            backend: activeBackend,
            scaleFactor: options.scaleFactor,
            width: 24,
            height: 19.0,
            lineCount: 1,
            firstBaseline: 15.0,
            lastBaseline: 15.0
          )
        },
        nativeFontMetricsMeasurer: { _ in Self.makeFontMetrics(ascent: 14.0, descent: 4.0, leading: 1.0) },
        nativeFontMatcherSupported: { true },
        nativeFontResolver: { options in
          Self.makeFontMatch(
            requestedFamily: options.fontFamily,
            resolvedFamily: options.fontFamily ?? "Segoe UI Variable Small",
            fontSize: options.fontSize,
            requestedWeight: options.fontWeight,
            resolvedWeight: options.fontWeight,
            italic: options.italic,
            isVariableFont: true,
            isFamilyFallback: false,
            isGlyphFallback: options.sampleText?.contains("°") == true
          )
        },
        nativeFeatureSupportQuery: { backend, feature in
          if feature == .fontWeightResolution {
            return backend == .winUi3 ? .native : .approximate
          }
          return .native
        }
      )

      let font = CrossSwiftUIRuntime.Font.system(size: 13)
      let runs = [
        TextMeasureRun(text: "Status ", font: font),
        TextMeasureRun(text: "OK", font: font.weight(.bold)),
      ]
      let request = TextMeasureRequest(text: "Status OK", runs: runs, font: font)

      // WinUI 3 mode: expects .winUi3, applies 0.5 DIP cushion, resolves optical variable families,
      // and computes signed mixed-run baseline overflow (12.2 - 13.0 = -0.8).
      measurer.usesWinUILabels = true
      activeBackend = .winUi3
      let winUISize = measurer.measureText(request)
      XCTAssertEqual(fallbackTextCalls, 0)
      XCTAssertEqual(winUISize.width, 89.0, accuracy: 1e-6) // ceil(88.2 + 0.5)
      XCTAssertEqual(winUISize.height, 16.0, accuracy: 1e-6) // desktopLineHeight for 13pt
      let winUICall = try XCTUnwrap(runsCalls.last)
      XCTAssertEqual(winUICall.runs[0].fontFamily, "Segoe UI Variable Small")
      XCTAssertEqual(winUICall.runs[0].fontWeight, 510)
      XCTAssertEqual(winUICall.runs[1].fontFamily, "Segoe UI Variable Small")
      XCTAssertEqual(winUICall.runs[1].fontWeight, 700)

      var runProps = NativeNodeProps()
      runProps.text = "Status OK"
      runProps.font = font
      runProps.textRuns = [
        NativeTextRun(text: "Status ", font: font),
        NativeTextRun(text: "OK", font: font.weight(.bold)),
      ]
      XCTAssertEqual(measurer.labelOverflow(runProps, height: 16.0), -0.8, accuracy: 1e-6)
      XCTAssertEqual(measurer.gdiLabelFrameAdjustment(runProps, height: 16.0), .zero)

      // Non-ASCII desktop text that triggers glyph fallback in the optical face keeps composite family.
      XCTAssertEqual(measurer.resolvedLabelFont(font, text: "72°"), font)
      XCTAssertEqual(measurer.resolvedLabelFont(font, text: "Hello").family, "Segoe UI Variable Small")

      // Backend mismatch in WinUI mode (.native returned when .winUi3 expected) falls back safely.
      measurer.invalidateCaches()
      activeBackend = .native
      _ = measurer.measureText(request)
      XCTAssertGreaterThan(fallbackTextCalls, 0)

      // Win32 GDI mode: toggling usesWinUILabels invalidates caches, expects .native, keeps
      // logical system font (no Segoe UI Variable rewrite), applies +2/+1 GDI cushion,
      // and computes non-zero GDI baseline frame adjustment.
      fallbackTextCalls = 0
      runsCalls.removeAll()
      measurer.usesWinUILabels = false
      activeBackend = .native
      let gdiSize = measurer.measureText(request)
      XCTAssertEqual(fallbackTextCalls, 0)
      XCTAssertEqual(gdiSize.width, 91.0, accuracy: 1e-6) // ceil(88.2) + 2
      XCTAssertEqual(gdiSize.height, 16.0, accuracy: 1e-6)
      let gdiCall = try XCTUnwrap(runsCalls.last)
      XCTAssertNotEqual(gdiCall.runs[0].fontFamily, "Segoe UI Variable Small")
      XCTAssertEqual(gdiCall.runs[0].fontWeight, 400)

      let gdiAdj = measurer.gdiLabelFrameAdjustment(runProps, height: 16.0, scale: 1.5)
      XCTAssertEqual(gdiAdj.yOffset, -2.0, accuracy: 1e-6) // -(15.0 - 13.0)
      XCTAssertEqual(gdiAdj.heightExpansion, 3.0, accuracy: 1e-6) // 19.0 - 16.0
    }

    func testWinUIFontResolutionFallsBackWhenOpticalFamilyOrFeatureUnavailable() {
      let font = CrossSwiftUIRuntime.Font.system(size: 14, weight: .semibold)

      // Missing Segoe UI Variable (e.g. Windows 10) reports isFamilyFallback == true -> keep logical font.
      let missingOptical = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 60, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontResolver: { options in
          Self.makeFontMatch(
            requestedFamily: options.fontFamily,
            resolvedFamily: "Segoe UI",
            fontSize: options.fontSize,
            requestedWeight: options.fontWeight,
            resolvedWeight: options.fontWeight,
            isFamilyFallback: true
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )
      missingOptical.usesWinUILabels = true
      XCTAssertEqual(missingOptical.resolvedLabelFont(font, text: "Hello"), font)

      // Unavailable WinUI fontWeightResolution feature (e.g. startup failed) -> keep logical font.
      let unavailableBackend = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 60, height: 18) },
        nativeFeatureSupportQuery: { _, feature in
          feature == .fontWeightResolution ? .unavailable : .unknown
        }
      )
      unavailableBackend.usesWinUILabels = true
      XCTAssertEqual(unavailableBackend.resolvedLabelFont(font, text: "Hello"), font)
    }
  #elseif os(Linux)
    func testLinuxMixedRunsOverflowAndFontWeightResolution() {
      let font = CrossSwiftUIRuntime.Font.system(size: 13)
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeTextRunsLayoutMeasurer: { _, _ in
          Self.makeLayoutMetrics(
            backend: .native,
            width: 74,
            height: 18,
            lineCount: 1,
            firstBaseline: 14.6,
            lastBaseline: 14.6
          )
        },
        nativeFontMatcherSupported: { true },
        nativeFontResolver: { options in
          if options.fontWeight == 500 {
            return Self.makeFontMatch(
              requestedFamily: options.fontFamily,
              resolvedFamily: "Discrete Sans",
              fontSize: options.fontSize,
              requestedWeight: 500,
              resolvedWeight: 400,
              isVariableFont: false,
              isWeightApproximated: true
            )
          }
          return Self.makeFontMatch(
            requestedFamily: options.fontFamily,
            resolvedFamily: "Discrete Sans",
            fontSize: options.fontSize,
            requestedWeight: options.fontWeight,
            resolvedWeight: options.fontWeight,
            isVariableFont: false,
            isWeightApproximated: false
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )

      // Mixed styled runs on Linux use native firstBaseline (14.6) against target baseline (13.0)
      // -> round(14.6 - 13.0) = 2.0.
      var runProps = NativeNodeProps()
      runProps.text = "Hello world"
      runProps.font = font
      runProps.textRuns = [
        NativeTextRun(text: "Hello ", font: font.weight(.bold)),
        NativeTextRun(text: "world", font: font.italic()),
      ]
      XCTAssertEqual(measurer.labelOverflow(runProps, height: 16.0), 2.0, accuracy: 1e-6)

      // Collapsed discrete `.medium` (500 -> 400) promotes to `.semibold` when non-synthetic heavier exists.
      let medium = CrossSwiftUIRuntime.Font.system(size: 13, weight: .medium)
      XCTAssertEqual(measurer.resolvedLabelFont(medium).weight, .semibold)
      XCTAssertEqual(
        measurer.resolvedLabelFont(measurer.resolvedLabelFont(medium)).weight, .semibold)
      let customMedium = CrossSwiftUIRuntime.Font.custom("Georgia", size: 13).weight(.medium)
      XCTAssertEqual(measurer.resolvedLabelFont(customMedium), customMedium)

      // Variable system font preserves `.medium` without promotion.
      let variableMeasurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontResolver: { options in
          Self.makeFontMatch(
            requestedFamily: options.fontFamily,
            resolvedFamily: "Inter Variable",
            fontSize: options.fontSize,
            requestedWeight: options.fontWeight,
            resolvedWeight: options.fontWeight,
            isVariableFont: true,
            isWeightApproximated: false
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )
      XCTAssertEqual(variableMeasurer.resolvedLabelFont(medium).weight, .medium)
    }
  #endif
}
#endif
