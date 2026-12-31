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

  private static func makeFamilyCapabilities(
    isAvailable: Bool = true,
    requestedFamily: String? = nil,
    resolvedFamily: String? = "System Sans",
    weightMatchingMode: NativeAPI.FontWeightMatchingMode = .discreteFaces,
    isVariableWeight: Bool = false,
    minWeight: CInt = 400,
    maxWeight: CInt = 700,
    supportsItalic: Bool = true,
    fallbackGranularity: NativeAPI.FontFallbackGranularity = .glyphRun,
    faceCount: CUnsignedLong = 4,
    faceNames: [String] = []
  ) -> NativeAPI.FontFamilyCapabilities {
    NativeAPI.FontFamilyCapabilities(
      isAvailable: isAvailable,
      backend: "stub",
      requestedFamily: requestedFamily,
      resolvedFamily: resolvedFamily,
      weightMatchingMode: weightMatchingMode,
      isVariableWeight: isVariableWeight,
      minWeight: minWeight,
      maxWeight: maxWeight,
      supportsItalic: supportsItalic,
      fallbackGranularity: fallbackGranularity,
      faceCount: faceCount,
      faceNames: faceNames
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

    func testLinuxVariableSystemFamilyAllNineWeightsAndIdempotence() {
      var queriedFamilies: [String] = []
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontFamilyCapabilities: { family in
          queriedFamilies.append(family)
          if family.isEmpty {
            return Self.makeFamilyCapabilities(
              requestedFamily: "",
              resolvedFamily: "DejaVu Sans",
              weightMatchingMode: .discreteFaces,
              isVariableWeight: false,
              minWeight: 400,
              maxWeight: 700,
              faceCount: 4
            )
          }
          if family == "Ubuntu Sans" {
            return Self.makeFamilyCapabilities(
              requestedFamily: family,
              resolvedFamily: "Ubuntu Sans",
              weightMatchingMode: .variableAxis,
              isVariableWeight: true,
              minWeight: 100,
              maxWeight: 800,
              faceCount: 2
            )
          }
          return Self.makeFamilyCapabilities(
            isAvailable: false,
            requestedFamily: family,
            resolvedFamily: nil,
            weightMatchingMode: .unavailable,
            minWeight: 0,
            maxWeight: 0,
            faceCount: 0
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )

      let expected: [(CrossSwiftUIRuntime.Font.Weight, Double)] = [
        (.ultraLight, 150),
        (.thin, 255),
        (.light, 350),
        (.regular, 400),
        (.medium, 500),
        (.semibold, 600),
        (.bold, 700),
        (.heavy, 750),
        (.black, 800),
      ]
      var queryCountAfterFirstWeight: Int?
      for (logicalWeight, expectedValue) in expected {
        let logical = CrossSwiftUIRuntime.Font.system(size: 13, weight: logicalWeight)
        let resolved = measurer.resolvedLabelFont(logical, text: "Hello")
        if queryCountAfterFirstWeight == nil {
          queryCountAfterFirstWeight = queriedFamilies.count
        }
        XCTAssertEqual(resolved.family, logicalWeight == .regular ? logical.family : "Ubuntu Sans")
        XCTAssertEqual(resolved.weight.value, expectedValue, accuracy: 1e-6)
        // Idempotent when resolved a second time, and logical input remains untouched.
        XCTAssertEqual(measurer.resolvedLabelFont(resolved, text: "Hello"), resolved)
        XCTAssertEqual(logical.weight, logicalWeight)
      }
      // Capabilities are cached across all weight queries without duplicate family lookups.
      XCTAssertEqual(queriedFamilies.first, "")
      XCTAssertTrue(queriedFamilies.contains("Ubuntu Sans"))
      XCTAssertEqual(queriedFamilies.count, queryCountAfterFirstWeight)
      XCTAssertEqual(Set(queriedFamilies).count, queriedFamilies.count)

      // Full 100...900 variable candidate preserves 800/900 without compressing heavy/black.
      let fullRangeMeasurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontFamilyCapabilities: { family in
          if family.isEmpty {
            return Self.makeFamilyCapabilities(
              requestedFamily: "",
              resolvedFamily: "DejaVu Sans",
              weightMatchingMode: .discreteFaces,
              isVariableWeight: false,
              minWeight: 400,
              maxWeight: 700,
              faceCount: 4
            )
          }
          if family == "Inter" {
            return Self.makeFamilyCapabilities(
              requestedFamily: family,
              resolvedFamily: "Inter",
              weightMatchingMode: .variableAxis,
              isVariableWeight: true,
              minWeight: 100,
              maxWeight: 900,
              faceCount: 2
            )
          }
          return Self.makeFamilyCapabilities(
            isAvailable: false,
            requestedFamily: family,
            resolvedFamily: nil,
            weightMatchingMode: .unavailable,
            minWeight: 0,
            maxWeight: 0,
            faceCount: 0
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )
      let heavy = CrossSwiftUIRuntime.Font.system(size: 13, weight: .heavy)
      let black = CrossSwiftUIRuntime.Font.system(size: 13, weight: .black)
      XCTAssertEqual(fullRangeMeasurer.resolvedLabelFont(heavy, text: "Hello").family, "Inter")
      XCTAssertEqual(fullRangeMeasurer.resolvedLabelFont(heavy, text: "Hello").weight, .heavy)
      XCTAssertEqual(fullRangeMeasurer.resolvedLabelFont(black, text: "Hello").family, "Inter")
      XCTAssertEqual(fullRangeMeasurer.resolvedLabelFont(black, text: "Hello").weight, .black)
    }

    func testLinuxOpticalPairRequiresTwoRealFacesAndYieldsToFullAxis() {
      func resolved(
        _ weight: CrossSwiftUIRuntime.Font.Weight,
        full: Bool = false,
        synthetic: Bool = false,
        heavyFallback: Bool = false,
        availableFamilies: Set<String>? = nil
      ) -> CrossSwiftUIRuntime.Font {
        let measurer = NativeAPILeafMeasurer(
          nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
          nativeFontMatcherSupported: { true },
          nativeFontResolver: { options in
            let family = options.fontFamily ?? "Noto Sans"
            let isTargetFallback =
              heavyFallback && family == "Noto Sans" && options.fontWeight >= 800
            return Self.makeFontMatch(
              requestedFamily: options.fontFamily,
              resolvedFamily: isTargetFallback ? "Fallback Sans" : family,
              requestedWeight: options.fontWeight,
              resolvedWeight: 700,
              isSyntheticBold: synthetic && family == "DejaVu Sans",
              isFamilyFallback: isTargetFallback
            )
          },
          nativeFontFamilyCapabilities: { family in
            if family == "Ubuntu Sans" || (full && family == "Inter") {
              return Self.makeFamilyCapabilities(
                resolvedFamily: family, weightMatchingMode: .variableAxis, isVariableWeight: true,
                minWeight: 100, maxWeight: family == "Inter" ? 900 : 800)
            }
            if !family.isEmpty, let availableFamilies, !availableFamilies.contains(family) {
              return Self.makeFamilyCapabilities(
                isAvailable: false, requestedFamily: family, resolvedFamily: nil,
                weightMatchingMode: .unavailable, minWeight: 0, maxWeight: 0, faceCount: 0)
            }
            return Self.makeFamilyCapabilities(resolvedFamily: family.isEmpty ? "Noto Sans" : family)
          },
          nativeFeatureSupportQuery: { _, _ in .native })
        return measurer.resolvedLabelFont(.system(size: 16, weight: weight), text: "Hello")
      }

      // Prefers fuller text-optical Noto Sans for Heavy paired with DejaVu Sans for Black,
      // preserving requested weights (800/900) and size.
      let heavy = resolved(.heavy)
      XCTAssertEqual(heavy.family, "Noto Sans")
      XCTAssertEqual(heavy.size, 16)
      XCTAssertEqual(heavy.weight, .heavy)
      let black = resolved(.black)
      XCTAssertEqual(black.family, "DejaVu Sans")
      XCTAssertEqual(black.size, 16)
      XCTAssertEqual(black.weight, .black)

      // Falls through the ordered Heavy candidate list when earlier families are unavailable
      // or family-fallback at Heavy weight.
      XCTAssertEqual(
        resolved(.heavy, availableFamilies: ["Nimbus Sans", "Liberation Sans", "Noto Sans Display", "DejaVu Sans"]).family,
        "Nimbus Sans"
      )
      XCTAssertEqual(
        resolved(.heavy, availableFamilies: ["Liberation Sans", "Noto Sans Display", "DejaVu Sans"]).family,
        "Liberation Sans"
      )
      XCTAssertEqual(
        resolved(.heavy, availableFamilies: ["Noto Sans Display", "DejaVu Sans"]).family,
        "Noto Sans Display"
      )
      XCTAssertEqual(resolved(.heavy, heavyFallback: true).family, "Nimbus Sans")

      // Synthetic Black or missing DejaVu Sans falls back to Ubuntu Sans 750/800.
      XCTAssertEqual(resolved(.heavy, synthetic: true).family, "Ubuntu Sans")
      XCTAssertEqual(resolved(.heavy, synthetic: true).weight.value, 750, accuracy: 1e-6)
      XCTAssertEqual(resolved(.black, synthetic: true).family, "Ubuntu Sans")
      XCTAssertEqual(resolved(.black, synthetic: true).weight.value, 800, accuracy: 1e-6)
      XCTAssertEqual(
        resolved(.heavy, availableFamilies: ["Noto Sans", "Nimbus Sans"]).family,
        "Ubuntu Sans"
      )

      // Full 100...900 variable family takes precedence over any discrete optical pair.
      XCTAssertEqual(resolved(.black, full: true).family, "Inter")
      XCTAssertEqual(resolved(.black, full: true).weight, .black)
    }

    func testLinuxOpticalPairPreservesMonotonicRampExplicitFacesAndMeasurementWeights() {
      var measuredOptions: [(text: String, options: NativeAPI.TextMeasureOptions)] = []
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { text, options in
          measuredOptions.append((text, options))
          return NativeAPI.Size(width: Double(text.utf8.count) * options.fontSize * 0.6 + 3.0, height: options.fontSize * 1.2)
        },
        nativeFontMatcherSupported: { true },
        nativeFontResolver: { options in
          let family = options.fontFamily ?? "Noto Sans"
          let isVariable = family == "Ubuntu Sans"
          let resolvedWeight: CInt = isVariable
            ? min(800, max(100, options.fontWeight))
            : (options.fontWeight >= 600 ? 700 : 400)
          return Self.makeFontMatch(
            requestedFamily: options.fontFamily,
            resolvedFamily: family,
            fontSize: options.fontSize,
            requestedWeight: options.fontWeight,
            resolvedWeight: resolvedWeight,
            isVariableFont: isVariable,
            isSyntheticBold: false,
            isWeightApproximated: resolvedWeight != options.fontWeight
          )
        },
        nativeFontFamilyCapabilities: { family in
          if family == "Ubuntu Sans" {
            return Self.makeFamilyCapabilities(
              requestedFamily: family, resolvedFamily: family,
              weightMatchingMode: .variableAxis, isVariableWeight: true,
              minWeight: 100, maxWeight: 800, faceCount: 2)
          }
          if family.isEmpty || family == "Noto Sans" || family == "DejaVu Sans" {
            return Self.makeFamilyCapabilities(
              requestedFamily: family,
              resolvedFamily: family.isEmpty ? "Noto Sans" : family,
              weightMatchingMode: .discreteFaces, isVariableWeight: false,
              minWeight: 400, maxWeight: 700, faceCount: 4)
          }
          return Self.makeFamilyCapabilities(
            isAvailable: false, requestedFamily: family, resolvedFamily: nil,
            weightMatchingMode: .unavailable, minWeight: 0, maxWeight: 0, faceCount: 0)
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )

      // All 9 weights resolve to distinct (family, weight) pairs, preserve size, and are idempotent.
      let weights: [CrossSwiftUIRuntime.Font.Weight] = [
        .ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black,
      ]
      var seenFaces = Set<String>()
      var resolvedWeights: [Double] = []
      for logicalWeight in weights {
        let logical = CrossSwiftUIRuntime.Font.system(size: 13, weight: logicalWeight)
        let resolved = measurer.resolvedLabelFont(logical, text: "Hgx 18")
        XCTAssertEqual(resolved.size, 13)
        XCTAssertEqual(measurer.resolvedLabelFont(resolved, text: "Hgx 18"), resolved)
        XCTAssertTrue(
          seenFaces.insert("\(resolved.family)#\(Int(resolved.weight.value.rounded()))").inserted,
          "Duplicate resolved face for \(logicalWeight)"
        )
        resolvedWeights.append(resolved.weight.value)
      }
      for index in 1..<resolvedWeights.count {
        XCTAssertGreaterThan(resolvedWeights[index], resolvedWeights[index - 1])
      }

      // Heavy and Black forward requested weights (800/900) and resolved families to native measurement
      // while leaving the logical request untouched.
      measuredOptions.removeAll()
      let heavyReq = TextMeasureRequest(text: "Hgx 18", font: .system(size: 13, weight: .heavy))
      let blackReq = TextMeasureRequest(text: "Hgx 18", font: .system(size: 13, weight: .black))
      _ = measurer.measureText(heavyReq)
      _ = measurer.measureText(blackReq)
      XCTAssertEqual(heavyReq.font?.weight, .heavy)
      XCTAssertEqual(blackReq.font?.weight, .black)
      XCTAssertTrue(
        measuredOptions.contains {
          $0.text == "Hgx 18" && $0.options.fontFamily == "Noto Sans" && $0.options.fontWeight == 800
            && $0.options.fontSize == 13
        }
      )
      XCTAssertTrue(
        measuredOptions.contains {
          $0.text == "Hgx 18" && $0.options.fontFamily == "DejaVu Sans" && $0.options.fontWeight == 900
            && $0.options.fontSize == 13
        }
      )

      // Explicit families and mobile appearance remain completely untouched.
      let explicitNoto = CrossSwiftUIRuntime.Font.custom("Noto Sans", size: 13).weight(.heavy)
      let explicitDejaVu = CrossSwiftUIRuntime.Font.custom("DejaVu Sans", size: 13).weight(.black)
      XCTAssertEqual(measurer.resolvedLabelFont(explicitNoto, text: "Hgx 18"), explicitNoto)
      XCTAssertEqual(measurer.resolvedLabelFont(explicitDejaVu, text: "Hgx 18"), explicitDejaVu)
      var mobileEnv = EnvironmentValues()
      mobileEnv.configureAppearance(.iOS27)
      measurer.environment = mobileEnv
      XCTAssertEqual(
        measurer.resolvedLabelFont(.system(size: 13, weight: .heavy), text: "Hgx 18"),
        .system(size: 13, weight: .heavy)
      )
      XCTAssertEqual(
        measurer.resolvedLabelFont(.system(size: 13, weight: .black), text: "Hgx 18"),
        .system(size: 13, weight: .black)
      )
    }

    func testLinuxVariableSystemFamilyOptInConditionsAndRefreshInvalidation() {
      // 1. Default system family already supports variable 100...900 -> do not switch.
      var fullDefaultQueries: [String] = []
      let fullDefaultMeasurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontFamilyCapabilities: { family in
          fullDefaultQueries.append(family)
          if family.isEmpty {
            return Self.makeFamilyCapabilities(
              requestedFamily: "",
              resolvedFamily: "Inter Variable",
              weightMatchingMode: .variableAxis,
              isVariableWeight: true,
              minWeight: 100,
              maxWeight: 900,
              faceCount: 2
            )
          }
          return Self.makeFamilyCapabilities(
            requestedFamily: family,
            resolvedFamily: "Ubuntu Sans",
            weightMatchingMode: .variableAxis,
            isVariableWeight: true,
            minWeight: 100,
            maxWeight: 800,
            faceCount: 2
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )
      let regular = CrossSwiftUIRuntime.Font.system(size: 13, weight: .regular)
      let heavy = CrossSwiftUIRuntime.Font.system(size: 13, weight: .heavy)
      let black = CrossSwiftUIRuntime.Font.system(size: 13, weight: .black)
      XCTAssertEqual(fullDefaultMeasurer.resolvedLabelFont(regular, text: "Hello"), regular)
      XCTAssertEqual(fullDefaultMeasurer.resolvedLabelFont(heavy, text: "Hello"), heavy)
      XCTAssertEqual(fullDefaultMeasurer.resolvedLabelFont(black, text: "Hello"), black)
      XCTAssertEqual(fullDefaultQueries, [""])

      // 2. Default system family is already variable 100...800 (e.g. Ubuntu Sans default):
      // keep regular..bold untouched, separate heavy (750) and black (800) on that family.
      var cappedDefaultQueries: [String] = []
      let cappedDefaultMeasurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontFamilyCapabilities: { family in
          cappedDefaultQueries.append(family)
          return Self.makeFamilyCapabilities(
            requestedFamily: family,
            resolvedFamily: "Ubuntu Sans",
            weightMatchingMode: .variableAxis,
            isVariableWeight: true,
            minWeight: 100,
            maxWeight: 800,
            faceCount: 2
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )
      XCTAssertEqual(cappedDefaultMeasurer.resolvedLabelFont(regular, text: "Hello"), regular)
      XCTAssertEqual(
        cappedDefaultMeasurer.resolvedLabelFont(heavy, text: "Hello").weight.value, 750,
        accuracy: 1e-6)
      XCTAssertEqual(
        cappedDefaultMeasurer.resolvedLabelFont(black, text: "Hello").weight.value, 800,
        accuracy: 1e-6)
      XCTAssertEqual(cappedDefaultQueries, [""])

      // 3. Complete 9-weight discrete default family -> do not switch.
      let fullDiscreteMeasurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontFamilyCapabilities: { family in
          if family.isEmpty {
            return Self.makeFamilyCapabilities(
              requestedFamily: "",
              resolvedFamily: "Complete Sans",
              weightMatchingMode: .discreteFaces,
              isVariableWeight: false,
              minWeight: 100,
              maxWeight: 900,
              supportsItalic: true,
              faceCount: 18
            )
          }
          return Self.makeFamilyCapabilities(
            requestedFamily: family,
            resolvedFamily: "Ubuntu Sans",
            weightMatchingMode: .variableAxis,
            isVariableWeight: true,
            minWeight: 100,
            maxWeight: 800,
            faceCount: 2
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )
      XCTAssertEqual(fullDiscreteMeasurer.resolvedLabelFont(heavy, text: "Hello"), heavy)

      // 4. Refresh invalidation via invalidateCaches() and FontManager fontListChanged listener.
      var ubuntuInstalled = false
      var capabilityCalls = 0
      var listener: ((NativeAPI.FontManagerEvent) -> Void)?
      var unregisteredIds: [NativeAPI.ListenerId] = []
      do {
        let measurer = NativeAPILeafMeasurer(
          nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
          nativeFontMatcherSupported: { true },
          nativeFontFamilyCapabilities: { family in
            capabilityCalls += 1
            if family.isEmpty {
              return Self.makeFamilyCapabilities(
                requestedFamily: "",
                resolvedFamily: "DejaVu Sans",
                weightMatchingMode: .discreteFaces,
                isVariableWeight: false,
                minWeight: 400,
                maxWeight: 700,
                faceCount: 4
              )
            }
            if family == "Ubuntu Sans", ubuntuInstalled {
              return Self.makeFamilyCapabilities(
                requestedFamily: family,
                resolvedFamily: "Ubuntu Sans",
                weightMatchingMode: .variableAxis,
                isVariableWeight: true,
                minWeight: 100,
                maxWeight: 800,
                faceCount: 2
              )
            }
            return Self.makeFamilyCapabilities(
              isAvailable: false,
              requestedFamily: family,
              resolvedFamily: nil,
              weightMatchingMode: .unavailable,
              minWeight: 0,
              maxWeight: 0,
              faceCount: 0
            )
          },
          nativeFontListObserver: { callback in
            listener = callback
            return 42
          },
          nativeFontListUnregister: { id in
            unregisteredIds.append(id)
          },
          nativeFeatureSupportQuery: { _, _ in .native }
        )

        XCTAssertEqual(measurer.resolvedLabelFont(heavy, text: "Hello"), heavy)
        let callsAfterMiss = capabilityCalls
        XCTAssertEqual(measurer.resolvedLabelFont(black, text: "Hello"), black)
        XCTAssertEqual(capabilityCalls, callsAfterMiss, "negative lookup should be cached")

        ubuntuInstalled = true
        measurer.invalidateCaches()
        let resolvedHeavy = measurer.resolvedLabelFont(heavy, text: "Hello")
        XCTAssertEqual(resolvedHeavy.family, "Ubuntu Sans")
        XCTAssertEqual(resolvedHeavy.weight.value, 750, accuracy: 1e-6)
        XCTAssertGreaterThan(capabilityCalls, callsAfterMiss)

        ubuntuInstalled = false
        listener?(.fontListChanged(addedFamilies: [], removedFamilies: ["Ubuntu Sans"]))
        XCTAssertEqual(measurer.resolvedLabelFont(heavy, text: "Hello"), heavy)
      }
      XCTAssertEqual(unregisteredIds, [42])
    }

    func testLinuxVariableSystemFamilyExcludesMobileExplicitAndFallbackScripts() {
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { _, _ in NativeAPI.Size(width: 80, height: 18) },
        nativeFontMatcherSupported: { true },
        nativeFontResolver: { options in
          let fallback = options.sampleText?.contains("°") ?? false
          return Self.makeFontMatch(
            requestedFamily: options.fontFamily,
            resolvedFamily: options.fontFamily ?? "DejaVu Sans",
            fontSize: options.fontSize,
            requestedWeight: options.fontWeight,
            resolvedWeight: options.fontWeight,
            isVariableFont: options.fontFamily == "Ubuntu Sans",
            isGlyphFallback: fallback
          )
        },
        nativeFontFamilyCapabilities: { family in
          if family.isEmpty {
            return Self.makeFamilyCapabilities(
              requestedFamily: "",
              resolvedFamily: "DejaVu Sans",
              weightMatchingMode: .discreteFaces,
              isVariableWeight: false,
              minWeight: 400,
              maxWeight: 700,
              faceCount: 4
            )
          }
          if family == "Ubuntu Sans" {
            return Self.makeFamilyCapabilities(
              requestedFamily: family,
              resolvedFamily: "Ubuntu Sans",
              weightMatchingMode: .variableAxis,
              isVariableWeight: true,
              minWeight: 100,
              maxWeight: 800,
              faceCount: 2
            )
          }
          return Self.makeFamilyCapabilities(
            isAvailable: false,
            requestedFamily: family,
            resolvedFamily: nil,
            weightMatchingMode: .unavailable,
            minWeight: 0,
            maxWeight: 0,
            faceCount: 0
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )

      let heavy = CrossSwiftUIRuntime.Font.system(size: 13, weight: .heavy)
      let medium = CrossSwiftUIRuntime.Font.system(size: 13, weight: .medium)

      // Explicit families remain untouched.
      let custom = CrossSwiftUIRuntime.Font.custom("Georgia", size: 13).weight(.heavy)
      let mono = CrossSwiftUIRuntime.Font.system(size: 13, weight: .black, design: .monospaced)
      let serif = CrossSwiftUIRuntime.Font.system(size: 13, weight: .heavy, design: .serif)
      let explicitUbuntu = CrossSwiftUIRuntime.Font.custom("Ubuntu Sans", size: 13).weight(.black)
      XCTAssertEqual(measurer.resolvedLabelFont(custom, text: "Hello"), custom)
      XCTAssertEqual(measurer.resolvedLabelFont(mono, text: "Hello"), mono)
      XCTAssertEqual(measurer.resolvedLabelFont(serif, text: "Hello"), serif)
      XCTAssertEqual(measurer.resolvedLabelFont(explicitUbuntu, text: "Hello"), explicitUbuntu)

      // Fallback and mixed scripts remain untouched.
      for fallbackText in ["你好", "Hello 世界", "Hello 🚀", "Line 1\nLine 2"] {
        XCTAssertEqual(measurer.resolvedLabelFont(heavy, text: fallbackText), heavy)
        XCTAssertEqual(
          measurer.displayFont(text: fallbackText, font: heavy, tracking: 0, hasRuns: false),
          heavy)
      }

      // Extended Latin with glyph fallback stays on the system composite; covered Latin uses Ubuntu Sans.
      XCTAssertEqual(measurer.resolvedLabelFont(heavy, text: "72°"), heavy)
      XCTAssertEqual(
        measurer.displayFont(text: "72°", font: heavy, tracking: 0, hasRuns: false), heavy)
      XCTAssertEqual(measurer.resolvedLabelFont(heavy, text: "Café").family, "Ubuntu Sans")

      // Mobile appearance (.iOS27) leaves system labels completely intact.
      var mobileEnv = EnvironmentValues()
      mobileEnv.configureAppearance(.iOS27)
      measurer.environment = mobileEnv
      XCTAssertEqual(measurer.resolvedLabelFont(heavy, text: "Hello"), heavy)
      XCTAssertEqual(measurer.resolvedLabelFont(medium, text: "Hello"), medium)
      XCTAssertEqual(
        measurer.displayFont(text: "Hello", font: heavy, tracking: 0, hasRuns: false), heavy)

      // Switching back to macOS-style desktop restores variable family selection.
      var desktopEnv = EnvironmentValues()
      desktopEnv.configureAppearance(.macOS27)
      measurer.environment = desktopEnv
      let desktopHeavy = measurer.resolvedLabelFont(heavy, text: "Hello")
      XCTAssertEqual(desktopHeavy.family, "Ubuntu Sans")
      XCTAssertEqual(desktopHeavy.weight.value, 750, accuracy: 1e-6)
    }

    func testLinuxDisplayFontCalibrationAndLogicalWeightPreservation() {
      var measuredOptions: [(text: String, options: NativeAPI.TextMeasureOptions)] = []
      let measurer = NativeAPILeafMeasurer(
        nativeTextMeasurer: { text, options in
          measuredOptions.append((text, options))
          // Produce width proportional to character count, size, and slight weight scaling
          // so desktop size-fitting and 8x advance calibration exercise real fitting steps.
          let weightFactor = 1.0 + Double(options.fontWeight - 400) * 0.0004
          let width = Double(text.utf8.count) * options.fontSize * 0.56 * weightFactor + 3.0
          return NativeAPI.Size(width: width, height: options.fontSize * 1.3)
        },
        nativeFontMatcherSupported: { true },
        nativeFontFamilyCapabilities: { family in
          if family.isEmpty {
            return Self.makeFamilyCapabilities(
              requestedFamily: "",
              resolvedFamily: "DejaVu Sans",
              weightMatchingMode: .discreteFaces,
              isVariableWeight: false,
              minWeight: 400,
              maxWeight: 700,
              faceCount: 4
            )
          }
          if family == "Ubuntu Sans" {
            return Self.makeFamilyCapabilities(
              requestedFamily: family,
              resolvedFamily: "Ubuntu Sans",
              weightMatchingMode: .variableAxis,
              isVariableWeight: true,
              minWeight: 100,
              maxWeight: 800,
              faceCount: 2
            )
          }
          return Self.makeFamilyCapabilities(
            isAvailable: false,
            requestedFamily: family,
            resolvedFamily: nil,
            weightMatchingMode: .unavailable,
            minWeight: 0,
            maxWeight: 0,
            faceCount: 0
          )
        },
        nativeFeatureSupportQuery: { _, _ in .native }
      )

      // 1. Fitted ASCII label: calibration probes and both initial + cached displayFont
      // use "Ubuntu Sans" consistently.
      let medium = CrossSwiftUIRuntime.Font.system(size: 13, weight: .medium)
      let firstDisplay = measurer.displayFont(text: "Hello", font: medium, tracking: 0, hasRuns: false)
      XCTAssertEqual(firstDisplay.family, "Ubuntu Sans")
      XCTAssertEqual(firstDisplay.weight, .medium)
      XCTAssertFalse(measuredOptions.isEmpty)
      // Width fitting probes the regular face as a control for medium collisions.
      XCTAssertTrue(measuredOptions.contains { $0.options.fontWeight == 500 })
      XCTAssertTrue(measuredOptions.allSatisfy {
        $0.options.fontFamily == ($0.options.fontWeight == 400 ? medium.family : "Ubuntu Sans")
      })

      let cachedDisplay = measurer.displayFont(text: "World", font: medium, tracking: 0, hasRuns: false)
      XCTAssertEqual(cachedDisplay, firstDisplay)

      // 2. Paragraph prose keeps the regular system face for fitting and wrapping.
      measuredOptions.removeAll()
      let regular = CrossSwiftUIRuntime.Font.system(size: 13, weight: .regular)
      let proseText =
        "This is a longer desktop paragraph of ASCII prose that triggers paragraph font fitting."
      let firstProse = measurer.displayFont(text: proseText, font: regular, tracking: 0, hasRuns: false)
      XCTAssertEqual(firstProse.family, regular.family)
      XCTAssertEqual(firstProse.weight, .regular)
      XCTAssertTrue(measuredOptions.allSatisfy { $0.options.fontFamily == regular.family })
      let cachedProse = measurer.displayFont(text: proseText, font: regular, tracking: 0, hasRuns: false)
      XCTAssertEqual(cachedProse, firstProse)

      // 3. Calibrated tracking & measureText measure consistently with "Ubuntu Sans"
      // while preserving original logical weights on requests.
      measuredOptions.removeAll()
      let mediumRequest = TextMeasureRequest(text: "Settings", font: medium)
      let measuredMedium = measurer.measureText(mediumRequest)
      XCTAssertGreaterThan(measuredMedium.width, 0)
      XCTAssertEqual(mediumRequest.font?.weight, .medium)
      XCTAssertTrue(
        measuredOptions.allSatisfy {
          $0.options.fontFamily == "Ubuntu Sans" && $0.options.fontWeight == 500
        }
      )

      measuredOptions.removeAll()
      let heavy = CrossSwiftUIRuntime.Font.system(size: 13, weight: .heavy)
      let black = CrossSwiftUIRuntime.Font.system(size: 13, weight: .black)
      let heavyRequest = TextMeasureRequest(text: "Heavy", font: heavy)
      let blackRequest = TextMeasureRequest(text: "Black", font: black)
      _ = measurer.measureText(heavyRequest)
      _ = measurer.measureText(blackRequest)
      // Logical request fonts preserve .heavy (800) and .black (900).
      XCTAssertEqual(heavyRequest.font?.weight, .heavy)
      XCTAssertEqual(blackRequest.font?.weight, .black)
      // Native measurement calls receive the real variable-axis weights (750 and 800) on Ubuntu Sans.
      XCTAssertTrue(
        measuredOptions.contains {
          $0.text == "Heavy" && $0.options.fontFamily == "Ubuntu Sans" && $0.options.fontWeight == 750
        }
      )
      XCTAssertTrue(
        measuredOptions.contains {
          $0.text == "Black" && $0.options.fontFamily == "Ubuntu Sans" && $0.options.fontWeight == 800
        }
      )
    }
  #endif
}
#endif
