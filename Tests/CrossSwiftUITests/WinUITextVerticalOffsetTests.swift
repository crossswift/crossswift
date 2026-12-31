#if os(Windows)
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import NativeAPI
import XCTest

final class WinUITextVerticalOffsetTests: XCTestCase {
  private static func makeStubMeasurer(
    usesWinUILabels: Bool = true,
    rasterScale: Double = 1.5,
    nativeTextMeasurer: @escaping (String, NativeAPI.TextMeasureOptions) -> NativeAPI.Size
  ) -> NativeAPILeafMeasurer {
    let measurer = NativeAPILeafMeasurer(nativeTextMeasurer: nativeTextMeasurer)
    measurer.usesWinUILabels = usesWinUILabels
    measurer.rasterScale = rasterScale
    return measurer
  }

  func testDisplayRasterRowOffsetStartsAt20ptAndScalesCleanly() throws {
    // Pure scale-aware raster-row offset helper across scales and invalid inputs.
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: 1.0), -1.0, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: 1.25), -0.8, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: 1.5), -1.0 / 1.5, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: 2.0), -0.5, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: 0.0), -1.0, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: -1.5), -1.0, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: .nan), -1.0, accuracy: 1e-6)
    XCTAssertEqual(
      NativeAPILeafMeasurer.winUIDisplayBaselineRowOffset(scale: .infinity), -1.0, accuracy: 1e-6)

    // Existing optical table at 20 pt remains 0; display raster-row compensation applies in labelOverflow.
    XCTAssertEqual(NativeAPILeafMeasurer.winUIVariableBaselineOffset(size: 20), 0, accuracy: 1e-6)

    let measurer = Self.makeStubMeasurer(usesWinUILabels: true, rasterScale: 1.5) { text, options in
      let naturalHeight = (options.fontSize * 1.33).rounded(.up)
      return NativeAPI.Size(width: Double(max(1, text.count)) * options.fontSize * 0.55, height: naturalHeight)
    }

    var props = NativeNodeProps()
    props.text = "Heading"

    // 20 pt semibold & regular get -1 / rasterScale.
    for weight in [CrossSwiftUIRuntime.Font.Weight.regular, .semibold, .bold] {
      props.font = .system(size: 20, weight: weight)
      let line20 = try XCTUnwrap(
        TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
      XCTAssertEqual(measurer.labelOverflow(props, height: line20), -1.0 / 1.5, accuracy: 1e-6)
    }

    // 24 pt and 28 pt keep -1 / rasterScale.
    for size in [24.0, 28.0] {
      props.font = .system(size: CGFloat(size), weight: .bold)
      let line = try XCTUnwrap(
        TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
      XCTAssertEqual(measurer.labelOverflow(props, height: line), -1.0 / 1.5, accuracy: 1e-6)
    }

    // 16..19 pt remain uncompensated (preserving desktop-text-metrics 17 pt).
    for size in [16.0, 17.0, 19.0] {
      props.font = .system(size: CGFloat(size))
      let line = try XCTUnwrap(
        TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
      XCTAssertEqual(measurer.labelOverflow(props, height: line), 0.0, accuracy: 1e-6)
    }

    // Compact/body range offsets remain unchanged.
    props.font = .system(size: 11)
    let line11 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line11), -0.5, accuracy: 1e-6)

    props.font = .system(size: 12)
    let line12 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), -0.4, accuracy: 1e-6)

    props.font = .system(size: 13)
    let line13 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line13), -0.8, accuracy: 1e-6)

    props.font = .system(size: 15)
    let line15 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line15), -1.25, accuracy: 1e-6)

    // Scale change updates 20 pt raster-row offset cleanly.
    measurer.rasterScale = 2.0
    props.font = .system(size: 20, weight: .semibold)
    let line20 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line20), -0.5, accuracy: 1e-6)
  }

  func testExplicitTrackingPreservesWinUIVariableBaselineOffset() throws {
    let measurer = Self.makeStubMeasurer(usesWinUILabels: true, rasterScale: 1.5) { text, options in
      let naturalHeight = (options.fontSize * 1.33).rounded(.up)
      let width = Double(max(1, text.count)) * (options.fontSize * 0.55 + max(0, options.tracking))
      return NativeAPI.Size(width: width, height: naturalHeight)
    }

    // Tracked 12 pt semibold plain Latin text gets the same -0.8 variable-face offset as untracked.
    var props = NativeNodeProps()
    props.text = "HEADING"
    props.font = .system(size: 12, weight: .semibold)
    props.tracking = 2.0
    let line12 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font, tracking: props.tracking).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), -0.8, accuracy: 1e-6)

    // Tracked 12 pt regular standalone keeps -0.4 (matching untracked standalone 12 pt regular).
    props.font = .system(size: 12, weight: .regular)
    props.tracking = 1.5
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), -0.4, accuracy: 1e-6)

    // Negative tracking on 13 pt plain Latin keeps -0.8.
    props.font = .system(size: 13)
    props.tracking = -0.5
    let line13 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font, tracking: props.tracking).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line13), -0.8, accuracy: 1e-6)

    // Tracked 20 pt display gets -1 / rasterScale.
    props.font = .system(size: 20, weight: .semibold)
    props.tracking = 1.0
    let line20 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font, tracking: props.tracking).desktopLineHeight)
    XCTAssertEqual(measurer.labelOverflow(props, height: line20), -1.0 / 1.5, accuracy: 1e-6)

    // Non-finite tracking safely yields 0.
    props.font = .system(size: 12, weight: .semibold)
    props.tracking = .nan
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), 0.0, accuracy: 1e-6)
    props.tracking = .infinity
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), 0.0, accuracy: 1e-6)

    // Hard breaks use the same line box and optical offset as regular
    // text. Changing the spacing between glyphs must not move the baseline.
    props.text = "First line\nSecond line"
    props.font = .system(size: 13)
    for tracking in [-0.5, 0, 2] {
      props.tracking = tracking
      let request = TextMeasureRequest(text: props.text, font: props.font, tracking: tracking)
      XCTAssertEqual(measurer.measureText(request).height, 32)
      XCTAssertEqual(measurer.labelLineHeight(props), 16)
      XCTAssertEqual(measurer.labelOverflow(props, height: 32), -0.8, accuracy: 1e-6)
    }

    // Fallback script with explicit tracking remains 0.
    props.text = "中文排版"
    props.font = .system(size: 13)
    props.tracking = 2.0
    XCTAssertEqual(measurer.labelOverflow(props, height: 16), 0.0, accuracy: 1e-6)

    // Rich text runs with explicit tracking remain 0.
    props.text = "Bold Italic"
    props.textRuns = [
      NativeTextRun(text: "Bold ", font: .system(size: 12, weight: .bold)),
      NativeTextRun(text: "Italic", font: .system(size: 12)),
    ]
    props.font = .system(size: 12)
    props.tracking = 2.0
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), 0.0, accuracy: 1e-6)

    // Classic Win32 GDI (`usesWinUILabels == false`) keeps 0 for tracked text.
    measurer.usesWinUILabels = false
    props.text = "HEADING"
    props.textRuns = []
    props.font = .system(size: 12, weight: .semibold)
    props.tracking = 2.0
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), 0.0, accuracy: 1e-6)
  }

  func testMultilineFallbackLineBoxOverflowAndHeightExpansion() {
    let sample = "Alpha 世界 · テスト 🌐"
    let measurer = Self.makeStubMeasurer(usesWinUILabels: true, rasterScale: 1.5) { text, options in
      if text == sample {
        if options.maxWidth > 0 && options.maxWidth < 140 {
          if options.maxWidth < 80 && (options.lineLimit == 0 || options.lineLimit >= 3) {
            // 3 wrapped lines with per-line ceil rounding (3 * 18.62 = 55.86 -> 56).
            return NativeAPI.Size(width: 72, height: 56)
          }
          if options.lineLimit == 1 {
            return NativeAPI.Size(width: options.maxWidth, height: 19)
          }
          // 2 wrapped lines (2 * 18.62 = 37.24 -> 38).
          return NativeAPI.Size(width: 118, height: 38)
        }
        return NativeAPI.Size(width: 140, height: 19)
      }
      return NativeAPI.Size(width: 30, height: 19)
    }

    // 2-line wrapped fallback text normalizes to 2 * 17 = 34 pt across both initial and tight layout passes.
    let wrappedRequest = TextMeasureRequest(
      text: sample, font: .system(size: 14), maxWidth: 136, lineLimit: 2)
    XCTAssertEqual(
      measurer.measureText(wrappedRequest), CrossSwiftUIRuntime.Size(width: 118, height: 34))

    let secondPassRequest = TextMeasureRequest(
      text: sample, font: .system(size: 14), maxWidth: 118, lineLimit: 2)
    XCTAssertEqual(
      measurer.measureText(secondPassRequest), CrossSwiftUIRuntime.Size(width: 118, height: 34))

    // 3-line wrapped fallback text with slight ceil rounding (56 vs 3 * 19 = 57) normalizes to 3 * 17 = 51 pt.
    let threeLineRequest = TextMeasureRequest(
      text: sample, font: .system(size: 14), maxWidth: 75, lineLimit: nil)
    XCTAssertEqual(
      measurer.measureText(threeLineRequest), CrossSwiftUIRuntime.Size(width: 72, height: 51))

    // Single-line unconstrained fallback continues using single-line fallbackLineBox (17 pt).
    let singleRequest = TextMeasureRequest(text: sample, font: .system(size: 14))
    XCTAssertEqual(
      measurer.measureText(singleRequest), CrossSwiftUIRuntime.Size(width: 140, height: 17))

    var props = NativeNodeProps()
    props.text = sample
    props.font = .system(size: 14)
    props.lineLimit = 2

    // Single-line fallback overflow remains leading + 1 / rasterScale.
    XCTAssertEqual(
      measurer.labelOverflow(props, height: 17, width: 140),
      1.0 + 1.0 / 1.5,
      accuracy: 1e-6
    )

    // Wrapped 2-line fallback gets first-line leading overflow (1.0) and non-clipping height expansion (4.0).
    let overflow = measurer.labelOverflow(props, height: 34, width: 118)
    let expansion = measurer.winUILabelHeightExpansion(props, height: 34, width: 118)
    XCTAssertEqual(overflow, 1.0, accuracy: 1e-6)
    XCTAssertEqual(expansion, 4.0, accuracy: 1e-6)

    // DesktopLabelAlignmentPolicy guarantees zero double-adjustment (native .top + manual frame offset/expansion).
    let placement = DesktopLabelAlignmentPolicy.resolve(
      logicalHeight: 34,
      manualYOffset: -overflow,
      manualHeightExpansion: expansion,
      measuredLayout: nil,
      expectedBackend: .winUi3,
      allowNativeCentering: false
    )
    XCTAssertEqual(placement, .manualOffset(yOffset: -1.0, heightExpansion: 4.0))
    XCTAssertEqual(placement.nativeAlignment, .top)

    // Unwrapped single-line fallback inside a tall 34 pt frame (width >= single.width 140) is NOT treated as wrapped.
    XCTAssertEqual(measurer.labelOverflow(props, height: 34, width: 160), 0.0, accuracy: 1e-6)
    XCTAssertEqual(
      measurer.winUILabelHeightExpansion(props, height: 34, width: 160), 0.0, accuracy: 1e-6)

    // Opaque background suppresses native height expansion so painted background does not bleed past logical frame.
    props.background = CrossSwiftUIRuntime.Color(red: 1, green: 1, blue: 1, opacity: 1)
    XCTAssertEqual(
      measurer.winUILabelHeightExpansion(props, height: 34, width: 118), 0.0, accuracy: 1e-6)
    props.background = nil

    // Line-limit, non-integral height, lineSpacing, tracking, and GDI guards all return 0 / raw height.
    props.lineLimit = 1
    XCTAssertEqual(measurer.labelOverflow(props, height: 34, width: 118), 0.0, accuracy: 1e-6)
    XCTAssertEqual(
      measurer.winUILabelHeightExpansion(props, height: 34, width: 118), 0.0, accuracy: 1e-6)
    props.lineLimit = 2

    XCTAssertEqual(measurer.labelOverflow(props, height: 35, width: 118), 0.0, accuracy: 1e-6)
    XCTAssertEqual(
      measurer.winUILabelHeightExpansion(props, height: 35, width: 118), 0.0, accuracy: 1e-6)

    props.lineSpacing = 2.0
    XCTAssertEqual(measurer.labelOverflow(props, height: 34, width: 118), 0.0, accuracy: 1e-6)
    XCTAssertEqual(
      measurer.winUILabelHeightExpansion(props, height: 34, width: 118), 0.0, accuracy: 1e-6)
    props.lineSpacing = 0.0

    measurer.usesWinUILabels = false
    XCTAssertEqual(
      measurer.measureText(wrappedRequest), CrossSwiftUIRuntime.Size(width: 118, height: 38))
    XCTAssertEqual(
      measurer.winUILabelHeightExpansion(props, height: 34, width: 118), 0.0, accuracy: 1e-6)
  }
}
#endif
