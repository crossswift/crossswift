#if !os(macOS)
  #if os(Windows)
    import WinSDK
  #endif
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Desktop `LeafMeasurer` backed by `NativeAPI.View.measureText(_:options:)`
  /// (DirectWrite on Windows, Pango on Linux, ArkUI/platform metrics elsewhere),
  /// with bounded two-generation caches (2048 text / 512 control) that strictly
  /// exclude paint-only properties from cache keys.
  public final class NativeAPILeafMeasurer: LeafMeasurer {
    private let textCache = TwoGenerationCache<TextMeasureRequest, CrossSwiftUIRuntime.Size>(
      generationLimit: 2048
    )
    private let controlCache = TwoGenerationCache<ControlMeasureRequest, CrossSwiftUIRuntime.Size>(
      generationLimit: 512
    )
    private let lineHeights = TwoGenerationCache<Font, Double>(generationLimit: 64)
    private let fallbackLines = TwoGenerationCache<TextMeasureRequest, CrossSwiftUIRuntime.Size>(
      generationLimit: 128
    )
    #if os(Windows)
      var usesWinUILabels = false {
        didSet {
          if oldValue != usesWinUILabels {
            invalidateCaches()
          }
        }
      }
      var rasterScale = 1.0 {
        didSet {
          if oldValue != rasterScale {
            invalidateCaches()
          }
        }
      }
      private struct GDIMetricsCacheKey: Hashable {
        let font: Font
        let scaleMilli: Int
      }
      private let gdiFontMetricsCache = TwoGenerationCache<GDIMetricsCacheKey, GDIFontMetrics>(
        generationLimit: 128)
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      var environment = EnvironmentValues() {
        didSet { invalidateCaches() }
      }
      var mobileTrackingCalibrationEnabled = true {
        didSet {
          if oldValue != mobileTrackingCalibrationEnabled { invalidateCaches() }
        }
      }
    #endif
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      private struct AdvanceKey: Hashable {
        let face: Font
        let paragraph: Bool
      }
      private struct CalibratedLabelSpacing {
        let tracking: Double
        let trim: Double
        let rawSize: CrossSwiftUIRuntime.Size
      }
      private var advances: [AdvanceKey: TextMeasureRequest.DesktopTextAdvances] = [:]
      private let labelSpacing = TwoGenerationCache<TextMetricKey, CalibratedLabelSpacing>(
        generationLimit: 512)
    #endif
    private var paragraphFonts: [Font: Font] = [:]
    private var fittedFonts: [Font: TextMeasureRequest.SystemFontFit] = [:]
    private var paragraphTracking: [Font: Double] = [:]
    private var trackingByFont: [Font: Double] = [:]
    private let fallbackMeasurer: DeterministicLeafMeasurer
    private let controlMeasurer: ((ControlMeasureRequest) -> CrossSwiftUIRuntime.Size?)?

    public init(
      metrics: TextMetrics = .default,
      controlMeasurer: ((ControlMeasureRequest) -> CrossSwiftUIRuntime.Size?)? = nil
    ) {
      self.controlMeasurer = controlMeasurer
      self.fallbackMeasurer = DeterministicLeafMeasurer(
        metrics: metrics,
        singleLineTextMeasurer: { text, font in
          Self.measureSingleLineNative(text: text, font: font, tracking: 0)
            ?? CrossSwiftUIRuntime.Size(
              width: Double(text.count) * metrics.characterWidth,
              height: Double(font.size)
            )
        }
      )
    }

    #if os(Windows)
      // A hard break is a layout boundary, not a change of script. Use the
      // same face and baseline interval on both sides of it.
      private func winUIParagraphLine(_ request: TextMeasureRequest) -> Double? {
        guard usesWinUILabels, request.runs.isEmpty, request.tracking == 0,
          request.lineSpacing.isFinite, request.lineSpacing >= 0,
          request.text.utf8.contains(10) || request.text.utf8.contains(13)
        else { return nil }
        var sample = request
        sample.text = String(request.text.map { $0.isNewline ? " " : $0 })
        return sample.desktopLineHeight
      }
    #endif

    public func measureText(_ request: TextMeasureRequest) -> CrossSwiftUIRuntime.Size {
      if let cached = textCache.value(forKey: request) {
        return cached
      }
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        #if os(Windows)
          if let line = winUIParagraphLine(request) {
            var native = request
            native.font = resolvedLabelFont(request.font ?? .body)
            native.lineSpacing = 0
            let raw = computeTextSize(native)
            if let unit = nativeLineHeight(native.font ?? .body), unit.isFinite, unit > 0,
              raw.height.isFinite, raw.height > 0
            {
              let explicit = request.text.reduce(1) { $0 + ($1.isNewline ? 1 : 0) }
              let count = min(Double(max(1, request.lineLimit ?? Int.max)),
                max(Double(explicit), (raw.height / unit).rounded()))
              let size = CrossSwiftUIRuntime.Size(
                width: raw.width, height: line * count + request.lineSpacing * (count - 1))
              textCache.setValue(size, forKey: request)
              return size
            }
          }
        #endif
        if request.lineSpacing > 0, request.desktopLineHeight != nil {
          var plain = request
          plain.lineSpacing = 0
          if let spaced = request.spacedDesktopLineBox(for: measureText(plain)) {
            textCache.setValue(spaced, forKey: request)
            return spaced
          }
        }
        var nativeRequest = request
        let fitted = displayFont(
          text: request.text, font: request.font, tracking: request.tracking, hasRuns: !request.runs.isEmpty)
        nativeRequest.font = fitted
        let calibrated = desktopTrackingWithRaw(
          text: request.text, font: request.font, fittedFont: fitted,
          tracking: request.tracking, hasRuns: !request.runs.isEmpty)
        nativeRequest.tracking = calibrated.tracking
        #if os(Windows)
          // Restrict the early GDI desktop-box return to explicit caller tracking so internally
          // auto-calibrated default text still flows through computeTextSize and existing normalization.
          if !usesWinUILabels,
            nativeRequest.runs.isEmpty,
            !nativeRequest.text.isEmpty,
            request.tracking != 0,
            nativeRequest.tracking != 0,
            let tracked = measureGDITrackedTextLayout(nativeRequest),
            tracked.size.height > 0
          {
            let measured = Self.normalizedGDITrackedDesktopBox(for: request, layout: tracked)
            textCache.setValue(measured, forKey: request)
            return measured
          }
        #endif
        var raw: CrossSwiftUIRuntime.Size
        if let rawSize = calibrated.rawSize,
          nativeRequest.tracking == 0,
          nativeRequest.runs.isEmpty,
          nativeRequest.maxWidth == nil,
          (nativeRequest.lineLimit == nil || nativeRequest.lineLimit == 1),
          nativeRequest.lineSpacing == 0,
          !nativeRequest.text.isEmpty,
          !nativeRequest.text.utf8.contains(10)
        {
          raw = rawSize
        } else {
          raw = computeTextSize(nativeRequest)
        }
        #if os(Linux) && !CROSS_SWIFTUI_HARMONY
          let face = request.font ?? .body
          if request.runs.isEmpty, request.tracking == 0,
            !MobileTextAdvances.supports(request.text, font: face, environment: environment),
            TextMeasureRequest.usesDesktopMetrics(request.text),
            !TextMeasureRequest.isDesktopParagraph(request.text, font: face),
            let fit = fittedFonts[face]
          {
            let key = TextMetricKey(text: request.text, font: face)
            raw.width = fit.width(
              raw.width, limit: request.maxWidth, labelTrim: labelSpacing.value(forKey: key)?.trim)
          }
        #endif
        let measured: CrossSwiftUIRuntime.Size
        if request.desktopLineHeight == nil,
          let single = fallbackLine(request), let line = request.fallbackLineBox(for: raw, single: single)
        {
          measured = line
        } else {
          measured = request.desktopLineBox(
            for: raw, nativeLineHeight: nativeLineHeight(nativeRequest.font ?? .body))
        }
      #else
        let measured = computeTextSize(request)
      #endif
      textCache.setValue(measured, forKey: request)
      return measured
    }

    public func measureControl(_ request: ControlMeasureRequest) -> CrossSwiftUIRuntime.Size {
      if let cached = controlCache.value(forKey: request) {
        return cached
      }
      let measured: CrossSwiftUIRuntime.Size
      if let control = controlMeasurer?(request) {
        measured = control
      } else if request.kind == .textEditor, request.isPlain, let width = request.maxWidth {
        // Editors use the host font and line boxes directly. Applying the
        // static label's fitted metrics can clip the last wrapped line.
        let sample = request.label.isEmpty ? request.placeholder : request.label
        let text = computeTextSize(TextMeasureRequest(
          text: sample, font: request.font, maxWidth: width))
        // WinUI's transparent editor still needs a point above and below
        // its glyphs. Count these insets once, independent of line count.
        var height = text.height
        #if os(Windows)
          if usesWinUILabels { height += 2 }
        #endif
        measured = CrossSwiftUIRuntime.Size(width: width, height: height)
      } else {
        measured = fallbackMeasurer.measureControl(request)
      }
      controlCache.setValue(measured, forKey: request)
      return measured
    }

    public func invalidateCaches() {
      lineHeights.removeAll()
      #if os(Windows)
        gdiFontMetricsCache.removeAll()
        titleGlyphs.removeAll()
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        baselineOffsets.removeAll()
      #endif
      fallbackLines.removeAll()
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        advances.removeAll()
        labelSpacing.removeAll()
      #endif
      paragraphFonts.removeAll()
      fittedFonts.removeAll()
      paragraphTracking.removeAll()
      trackingByFont.removeAll()
      textCache.removeAll()
      controlCache.removeAll()
      fallbackMeasurer.invalidateCaches()
    }

    private func nativeLineHeight(_ font: Font) -> Double? {
      if let cached = lineHeights.value(forKey: font) { return cached }
      guard let height = Self.measureSingleLineNative(text: "Hgj", font: font, tracking: 0)?.height
      else { return nil }
      lineHeights.setValue(height, forKey: font)
      return height
    }

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      private func fallbackLine(_ request: TextMeasureRequest) -> CrossSwiftUIRuntime.Size? {
        guard request.fallbackLineHeight != nil else { return nil }
        let key = TextMeasureRequest(text: request.text, font: request.font)
        if let cached = fallbackLines.value(forKey: key) { return cached }
        guard let size = Self.measureSingleLineNative(
          text: request.text, font: request.font ?? .body, tracking: 0)
        else { return nil }
        fallbackLines.setValue(size, forKey: key)
        return size
      }

      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        private let baselineOffsets = TwoGenerationCache<Font, Double>(generationLimit: 64)

        private func baselineOffsetFromCenter(_ font: Font) -> Double? {
          if let cached = baselineOffsets.value(forKey: font) { return cached }
          let metrics = NativeAPI.View.measureFontMetrics(.init(
            fontFamily: font.family.isEmpty ? nil : font.family,
            fontSize: Double(font.size), fontWeight: CInt(font.weight.value.rounded()),
            italic: font.isItalic))
          guard metrics.valid, metrics.ascent.isFinite, metrics.ascent > 0,
            metrics.descent.isFinite, metrics.descent >= 0
          else { return nil }
          let offset = (metrics.ascent - metrics.descent) / 2
          baselineOffsets.setValue(offset, forKey: font)
          return offset
        }

        // Older Pango versions store the request but cannot apply it.
        // Check a detached label once, without assuming a toolkit version.
        private lazy var supportsFixedHeight: Bool = {
          // A detached wrapping label can report more than one line
          // at its minimum width. Keep the probe to a single glyph.
          guard let probe = NativeAPI.Label.create("H") else { return false }
          defer { probe.dispose() }
          probe.setFontSize(13)
          probe.setLineLimit(1)
          probe.setLineHeight(40)
          return abs(probe.intrinsicSize.height - 40) < 1
        }()
      #endif

      func labelLineHeight(_ props: NativeNodeProps) -> Double {
        #if os(Windows)
          if props.textRuns.isEmpty, props.tracking == 0,
            let line = winUIParagraphLine(.init(
              text: props.text, font: props.font, lineSpacing: props.lineSpacing))
          {
            return props.lineLimit == 1 ? 0 : line
          }
        #endif
        guard props.lineSpacing >= 0, props.textRuns.isEmpty, props.tracking == 0,
          let line = TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight
        else { return 0 }
        #if os(Windows)
          return props.lineLimit == 1 ? 0 : line
        #else
          // A compact Pango line may paint descenders outside the line box.
          // Retain natural leading when GTK clips or ellipsizes the label.
          guard (props.lineLimit ?? 0) == 0, !props.clipped,
            !props.underline, !props.strikethrough, supportsFixedHeight
          else { return 0 }
          return line
        #endif
      }

      func labelLineSpacing(_ props: NativeNodeProps, face: Font) -> Double {
        #if os(Linux) && !CROSS_SWIFTUI_HARMONY
          if labelLineHeight(props) == 0, props.lineSpacing >= 0, props.lineLimit != 1,
            props.textRuns.isEmpty, props.tracking == 0,
            let line = TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight,
            let natural = nativeLineHeight(face)
          {
            return line + props.lineSpacing - natural
          }
        #endif
        return props.lineSpacing
      }

      // WinUI's fixed baseline interval preserves the first line's natural
      // ascent. Pango's fixed height already centers each line in its box.
      func labelOverflow(
        _ props: NativeNodeProps,
        height: Double,
        isButtonTitle: Bool = false,
        isControlTitle: Bool = false,
        titleSnap: Double = 0
      ) -> Double {
        guard height > 0, props.tracking == 0, props.lineSpacing >= 0 else { return 0 }
        #if os(Linux) && !CROSS_SWIFTUI_HARMONY
          if labelLineHeight(props) > 0 { return 0 }
        #endif
        let request = TextMeasureRequest(
          text: props.text, runs: props.textRuns.map(TextMeasureRun.init), font: props.font,
          lineSpacing: props.lineSpacing)
        #if os(Windows)
          let lineHeight = request.desktopLineHeight ?? winUIParagraphLine(request)
        #else
          let lineHeight = request.desktopLineHeight
        #endif
        guard let line = lineHeight else {
          guard request.fallbackLineHeight == height, let single = fallbackLine(request) else { return 0 }
          #if os(Windows)
            // The system composite fallback sits one raster row below
            // the primary face even after centering its extra leading.
            if usesWinUILabels {
              let leading = ((single.height - height) / 2).rounded()
              // Technical symbols in a Latin title extend the ink below
              // the primary baseline. Keep the measured leading, without
              // the extra raster shift used for fallback-script text.
              if isButtonTitle, Self.isTechnicalSymbolTitle(props.text) {
                return max(0, leading)
              }
              return max(0, leading + 1 / max(1, rasterScale))
            }
          #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
            // Center the primary face in the measured fallback line, leaving
            // any odd pixel of extra leading below the baseline.
            if let offset = baselineOffsetFromCenter(props.font ?? .body),
              let target = TextMeasureRequest.desktopBaseline(font: props.font, height: height, last: false)
            {
              return max(0, (single.height / 2 + offset).rounded(.down) - target)
            }
          #endif
          return max(0, ((single.height - height) / 2).rounded())
        }
        guard height >= line else { return 0 }
        let lines = (height + props.lineSpacing) / (line + props.lineSpacing)
        guard lines.isFinite, lines.rounded() == lines else { return 0 }
        // Explicit line stacking changes the baseline distance, not
        // the first ascent. Center only the natural leading once.
        let face = displayFont(
          text: props.text, font: props.font, tracking: 0, hasRuns: !props.textRuns.isEmpty)
        guard let natural = nativeLineHeight(face), natural.isFinite else { return 0 }
        let leading = max(0, ((natural - line) / 2).rounded())
        #if os(Windows)
          if usesWinUILabels, props.textRuns.isEmpty {
            // The variable faces already include their own leading in
            // the first baseline. Keep it stable across text changes.
            if face.family == "Segoe UI Variable Small" || face.family == "Segoe UI Variable Display" {
              // Large display faces otherwise sit one raster row above
              // smaller text sharing the same first or last baseline.
              if face.size >= 22 { return -1 / max(1, rasterScale) }
              let preserveBaseline = isButtonTitle || isControlTitle || props.isMixedSizeBaselineText
              let logicalFont = props.font ?? .body
              let offset = Self.winUIVariableLabelBaselineOffset(
                size: Double(face.size),
                weight: logicalFont.weight,
                isItalic: face.isItalic,
                lines: lines,
                preserveBaseline: preserveBaseline
              )
              // Only standalone titles with tall ascenders need the extra
              // row. Inline text keeps a stable typographic baseline.
              if isButtonTitle, lines == 1, face.size >= 11, face.size < 15,
                needsOpticalButtonShift(props.text, face: face)
              {
                return offset - 1 / max(1, rasterScale) + titleSnap
              }
              return offset
            }
            if lines == 1 { return leading + Self.winUIBaselineCorrection(face) }
          }
        #endif
        return leading
      }

      #if os(Windows)
        static func isTechnicalSymbolTitle(_ text: String) -> Bool {
          var hasLetter = false
          var hasSymbol = false
          for scalar in text.unicodeScalars {
            switch scalar.value {
            case 65...90, 97...122: hasLetter = true
            case 32...126: continue
            case 0x2300...0x23FF where !scalar.properties.isEmoji: hasSymbol = true
            default: return false
            }
          }
          return hasLetter && hasSymbol
        }

        private struct TitleGlyphMetrics {
          let noDescenders: Set<UInt8>
          let tallAscenders: Set<UInt8>
        }

        // Query outline metrics only, never GDI text layout or rendering.
        // Cache a printable ASCII repertoire per optical face. For shaping,
        // fallback or missing outlines always keep the standard baseline.
        private let titleGlyphs = TwoGenerationCache<Font, TitleGlyphMetrics>(generationLimit: 16)

        private func needsOpticalButtonShift(_ text: String, face: Font) -> Bool {
          guard !text.isEmpty, text.utf8.allSatisfy({ (32...126).contains($0) }) else { return false }
          let metrics: TitleGlyphMetrics
          if let cached = titleGlyphs.value(forKey: face) {
            metrics = cached
          } else {
            guard let measured = Self.measureTitleGlyphMetrics(face: face) else { return false }
            titleGlyphs.setValue(measured, forKey: face)
            metrics = measured
          }
          return text.utf8.allSatisfy(metrics.noDescenders.contains)
            && text.utf8.contains(where: metrics.tallAscenders.contains)
        }

        private static func measureTitleGlyphMetrics(face: Font) -> TitleGlyphMetrics? {
          guard let dc = CreateCompatibleDC(nil) else { return nil }
          defer { _ = DeleteDC(dc) }
          var lf = Self.buildGDILogFont(font: face, scale: 1)
          // A large em keeps small overshoots distinct from descenders and ascenders.
          let em = 128
          lf.lfHeight = -LONG(em)
          guard let font = CreateFontIndirectW(&lf) else { return nil }
          defer { _ = DeleteObject(font) }
          guard let old = SelectObject(dc, font) else { return nil }
          defer { _ = SelectObject(dc, old) }
          var transform = MAT2()
          transform.eM11.value = 1
          transform.eM22.value = 1
          var ascents: [UInt8: Int] = [:]
          var noDescenders: Set<UInt8> = []
          var capAscent = 0
          for i in 32...126 {
            var gm = GLYPHMETRICS()
            let result = GetGlyphOutlineW(dc, UINT(i), UINT(GGO_METRICS), &gm, 0, nil, &transform)
            guard result != UInt32.max else { continue }
            let byte = UInt8(i)
            let ascent = Int(gm.gmptGlyphOrigin.y)
            let descent = Int(gm.gmBlackBoxY) - ascent
            if descent < em / 10 {
              noDescenders.insert(byte)
            }
            if gm.gmBlackBoxX > 0 && gm.gmBlackBoxY > 0 {
              ascents[byte] = ascent
              if (65...90).contains(byte) {
                capAscent = max(capAscent, ascent)
              }
            }
          }
          guard capAscent > 0 else { return nil }
          let tallAscenders = Set(
            ascents.compactMap { byte, ascent in
              ascent > capAscent ? byte : nil
            }
          )
          return TitleGlyphMetrics(noDescenders: noDescenders, tallAscenders: tallAscenders)
        }

        // UIParity single-line measurements. At 15 pt the SwiftUI line
        // box grows by two points before the display range starts at 16.
        static func winUIVariableBaselineOffset(size: Double) -> Double {
          guard size >= 11 && size < 16 else { return 0 }
          // The compact control font needs less leading than body text.
          if size < 12 { return -0.5 }
          return size < 15 ? -0.8 : -1.25
        }

        // Standalone compact text needs less downward compensation
        // than composed control titles (such as menu pickers and buttons), which
        // retain the standard compact control offset.
        static func winUIVariableLabelBaselineOffset(
          size: Double,
          weight: Font.Weight,
          isItalic: Bool,
          lines: Double,
          preserveBaseline: Bool
        ) -> Double {
          if !preserveBaseline, lines == 1, size >= 12, size < 13, weight == .regular, !isItalic {
            return -0.4
          }
          return winUIVariableBaselineOffset(size: size)
        }

        // Residual after centering the default composite's natural line box.
        static func winUIBaselineCorrection(_ face: Font) -> Double {
          guard face.family == Font.body.family, !face.isItalic, face.size >= 12 else { return 0 }
          return face.size < 16 ? 0.65 : 1.25
        }
      #endif

      /// Measured Win32 GDI vertical font metrics in logical DIPs (96-DPI points).
      struct GDIFontMetrics: Equatable, Sendable {
        /// Distance from the top of the GDI character cell to the baseline (`tmAscent / scale`).
        let ascent: Double
        /// Distance from the baseline to the bottom of the GDI character cell (`tmDescent / scale`).
        let descent: Double
        /// Extra inter-line leading (`tmExternalLeading / scale`).
        let externalLeading: Double

        /// Single-line character cell height (`ascent + descent`, matching `tmHeight / scale`).
        var cellHeight: Double { ascent + descent }

        /// Natural baseline-to-baseline line advance (`ascent + descent + externalLeading`).
        var lineAdvance: Double { ascent + descent + externalLeading }

        var isValid: Bool {
          ascent.isFinite && ascent > 0
            && descent.isFinite && descent >= 0
            && externalLeading.isFinite && externalLeading >= 0
        }

        init(ascent: Double, descent: Double, externalLeading: Double = 0) {
          self.ascent = ascent
          self.descent = descent
          self.externalLeading = externalLeading
        }

        /// Converts physical pixel `TEXTMETRICW` values into logical DIPs at `scale`.
        static func fromPixels(
          ascent: Int,
          descent: Int,
          externalLeading: Int = 0,
          scale: Double
        ) -> GDIFontMetrics? {
          guard scale.isFinite, scale > 0, ascent > 0, descent >= 0, externalLeading >= 0 else {
            return nil
          }
          return GDIFontMetrics(
            ascent: Double(ascent) / scale,
            descent: Double(descent) / scale,
            externalLeading: Double(externalLeading) / scale
          )
        }
      }

      /// Vertical adjustment applied to a Win32 GDI label HWND frame relative to
      /// its unmodified logical layout frame.
      struct LabelFrameAdjustment: Equatable, Sendable {
        static let zero = LabelFrameAdjustment(yOffset: 0, heightExpansion: 0)

        /// Signed vertical origin shift in logical DIPs (negative shifts the native
        /// drawing box upward so GDI's `tmAscent` aligns with the target baseline).
        let yOffset: Double
        /// Non-negative height expansion in logical DIPs so the native HWND client
        /// rect accommodates all rendered lines and descenders (`y/g/p`) without clipping.
        let heightExpansion: Double

        /// Applies this vertical adjustment to `logicalRect` while preserving `x` and `width`.
        func applied(to logicalRect: CrossSwiftUIRuntime.Rect) -> CrossSwiftUIRuntime.Rect {
          CrossSwiftUIRuntime.Rect(
            x: logicalRect.origin.x,
            y: logicalRect.origin.y + yOffset,
            width: logicalRect.width,
            height: max(0, logicalRect.height + heightExpansion)
          )
        }
      }

      /// Pure Win32 GDI baseline and descender-clipping adjustment calculator.
      ///
      /// Win32 GDI `STATIC` (`DT_TOP`) and custom `LabelPaintSubclassProc`
      /// (`DrawTextW`/`ExtTextOutW` from `rc.top`) draw the first line's baseline at
      /// `tmAscent` below the HWND top and clip strictly to the HWND client rect.
      /// When `measureText` shortens a system-font label to `desktopLineBox` or
      /// `fallbackLineBox`, this shifts the native frame upward to match the target
      /// baseline and expands native height to cover the full GDI rendered height
      /// without altering logical layout or width.
      static func gdiLabelFrameAdjustment(
        props: NativeNodeProps,
        logicalHeight: Double,
        scale: Double,
        usesWinUI: Bool,
        fontMetrics: (Font) -> GDIFontMetrics?,
        fallbackSingleLineHeight: (() -> Double?)? = nil
      ) -> LabelFrameAdjustment {
        guard !usesWinUI,
          logicalHeight.isFinite, logicalHeight > 0,
          scale.isFinite, scale > 0,
          props.lineSpacing.isFinite, props.lineSpacing >= 0,
          (props.background?.opacity ?? 0) == 0
        else { return .zero }

        let request = TextMeasureRequest(
          text: props.text,
          runs: props.textRuns.map(TextMeasureRun.init),
          font: props.font,
          lineLimit: props.lineLimit,
          lineSpacing: props.lineSpacing,
          tracking: props.tracking
        )

        let lines: Int
        let targetBaseline: Double
        var fallbackDrawnHeight: Double = 0

        if let line = request.desktopLineHeight {
          guard logicalHeight >= line else { return .zero }
          let step = line + props.lineSpacing
          guard step > 0 else { return .zero }
          let rawLines = (logicalHeight + props.lineSpacing) / step
          let roundedLines = rawLines.rounded()
          guard rawLines.isFinite, roundedLines >= 1, abs(rawLines - roundedLines) <= 1e-6 else {
            return .zero
          }
          let count = Int(roundedLines)
          if let limit = props.lineLimit, limit > 0, count > limit {
            return .zero
          }
          guard let baseline = TextMeasureRequest.desktopBaseline(
            font: props.font, height: line, last: false
          ) else { return .zero }
          lines = count
          targetBaseline = baseline
        } else {
          guard let fallbackLine = request.fallbackLineHeight,
            abs(logicalHeight - fallbackLine) <= 1e-6,
            let singleMeasured = fallbackSingleLineHeight?(),
            singleMeasured.isFinite, singleMeasured > 0,
            let baseline = TextMeasureRequest.desktopBaseline(
              font: props.font, height: fallbackLine, last: false
            )
          else { return .zero }
          lines = 1
          targetBaseline = baseline
          // `MeasureTextWithGdi` returns `ceil(height) + 1.0`.
          fallbackDrawnHeight = max(0, singleMeasured - 1.0)
        }

        let baseFont = props.font ?? .body
        guard var resolved = fontMetrics(baseFont), resolved.isValid else {
          return .zero
        }
        if !props.textRuns.isEmpty {
          for run in props.textRuns {
            guard let runFont = run.font, runFont != baseFont,
              let runMetrics = fontMetrics(runFont), runMetrics.isValid
            else { continue }
            resolved = GDIFontMetrics(
              ascent: max(resolved.ascent, runMetrics.ascent),
              descent: max(resolved.descent, runMetrics.descent),
              externalLeading: max(resolved.externalLeading, runMetrics.externalLeading)
            )
          }
        }

        let topShift = max(0.0, resolved.ascent - targetBaseline)
        let renderHeight: Double
        if lines == 1 {
          renderHeight = max(resolved.cellHeight, fallbackDrawnHeight)
        } else {
          // Match `LabelPaintSubclassProc`: `spacing_px = ToPixels(line_spacing, scale)`.
          let spacingDips = props.lineSpacing > 0
            ? (props.lineSpacing * scale).rounded() / scale
            : 0.0
          renderHeight =
            Double(lines - 1) * (resolved.lineAdvance + spacingDips) + resolved.cellHeight
        }

        let requiredHeight = max(logicalHeight + topShift, renderHeight)
        let heightExpansion = max(0.0, requiredHeight - logicalHeight)
        if topShift == 0 && heightExpansion == 0 {
          return .zero
        }
        return LabelFrameAdjustment(yOffset: -topShift, heightExpansion: heightExpansion)
      }

      /// Rounds logical DIPs to Win32 GDI physical pixels using the same
      /// nearest-away-from-zero rule as `ToPixels(value, scale)` in `view_windows.cpp`,
      /// clamping overflowed values to 32-bit GDI pixel bounds.
      static func gdiPixels(_ value: Double, scale: Double) -> Int {
        guard value.isFinite, scale.isFinite, scale > 0 else { return 0 }
        let scaled = value * scale
        guard !scaled.isNaN else { return 0 }
        let rounded = scaled.rounded()
        if rounded >= Double(Int32.max) { return Int(Int32.max) }
        if rounded <= Double(Int32.min) { return Int(Int32.min) }
        return Int(rounded)
      }

      /// Result of Win32 GDI tracked-text layout measurement, pairing the raw GDI
      /// box in logical DIPs with the exact laid-out line count.
      struct GDITrackedTextLayout: Equatable {
        let size: CrossSwiftUIRuntime.Size
        let lineCount: Int
      }

      /// Normalizes a Win32 GDI tracked-text layout box to SwiftUI's desktop system
      /// line box using GDI's actual line count when the request qualifies for
      /// `desktopLineHeight`, avoiding DPI mismatch with `NativeAPI` single-line probes.
      static func normalizedGDITrackedDesktopBox(
        for request: TextMeasureRequest,
        layout: GDITrackedTextLayout
      ) -> CrossSwiftUIRuntime.Size {
        guard let lineHeight = request.desktopLineHeight,
          layout.size.height.isFinite, layout.size.height > 0
        else {
          return layout.size
        }
        if request.maxWidth == nil || request.lineLimit == 1 {
          return CrossSwiftUIRuntime.Size(width: layout.size.width, height: lineHeight)
        }
        guard request.lineSpacing == 0,
          layout.lineCount >= 1,
          request.lineLimit.map({ layout.lineCount <= $0 }) ?? true
        else {
          return layout.size
        }
        return CrossSwiftUIRuntime.Size(
          width: layout.size.width,
          height: lineHeight * Double(layout.lineCount)
        )
      }

      /// Pure Win32 GDI tracked-text layout measurer mirroring `LabelPaintSubclassProc`
      /// (`view_windows.cpp`).
      ///
      /// `MeasureTextWithGdi` measures `tracking != 0` with a single `GetTextExtentPoint32W`
      /// call that ignores explicit `\n`/`\r\n` breaks and estimates wrapping via
      /// `ceil(singleLineWidth / maxWidth)`. At fractional DPI scales (e.g. 1.5x) with
      /// negative tracking (e.g. `-0.5`, which rounds to `-1px` per character), that
      /// single-line width can fall below `maxWidth`, under-reporting 2+ lines as 1 line
      /// and causing `LabelPaintSubclassProc` (`ETO_CLIPPED`) to clip lines below line 1.
      static func gdiTrackedTextLayout(
        text: String,
        maxWidth: Double?,
        lineLimit: Int?,
        lineSpacing: Double,
        tracking: Double,
        scale: Double,
        lineHeightPx: Int,
        measurePiecePx: (_ piece: String, _ extraPx: Int) -> Int
      ) -> GDITrackedTextLayout {
        let safeScale = (scale.isFinite && scale > 0) ? scale : 1.0
        let safeLineHPx = max(1, lineHeightPx)
        let extraPx = tracking != 0 ? gdiPixels(tracking, scale: safeScale) : 0
        let clampedMaxWidth = maxWidth.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        let availWPx = clampedMaxWidth.map { max(1, gdiPixels($0, scale: safeScale)) }
        let safeLineSpacing = (lineSpacing.isFinite && lineSpacing > 0) ? lineSpacing : 0.0

        // Single-line fast path matches `LabelPaintSubclassProc` when `lineLimit == 1`
        // so overflowing single-line labels keep their full available width instead of
        // shrinking to the first wrapped word.
        if lineLimit == 1 {
          var filtered = String.UnicodeScalarView()
          filtered.reserveCapacity(text.unicodeScalars.count)
          for scalar in text.unicodeScalars {
            if scalar == "\r" { continue }
            if scalar == "\n" {
              if safeLineSpacing > 0 { break }
              continue
            }
            filtered.append(scalar)
          }
          let singleLine = String(filtered)
          let widthPx = singleLine.isEmpty ? 0 : max(0, measurePiecePx(singleLine, extraPx))
          let rawWidthDips = Double(widthPx) / safeScale
          var finalWidth = rawWidthDips > 0 ? rawWidthDips.rounded(.up) + 2.0 : 0.0
          if let maxW = clampedMaxWidth, finalWidth > maxW {
            finalWidth = maxW
          }
          let lineHDips = Double(safeLineHPx) / safeScale
          let finalHeight = lineHDips > 0 ? lineHDips.rounded(.up) + 1.0 : 0.0
          return GDITrackedTextLayout(
            size: CrossSwiftUIRuntime.Size(width: max(0, finalWidth), height: max(0, finalHeight)),
            lineCount: 1
          )
        }

        struct LineState {
          var totalWidthPx: Int = 0
          var hasSpans: Bool = false
        }

        var lines: [LineState] = [LineState()]
        let scalars = text.unicodeScalars
        var index = scalars.startIndex
        while index < scalars.endIndex {
          let scalar = scalars[index]
          if scalar == "\r" {
            index = scalars.index(after: index)
            continue
          }
          if scalar == "\n" {
            lines.append(LineState())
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
          let pieceWidthPx = measurePiecePx(piece, extraPx)
          if let availWPx,
            lines[lines.count - 1].hasSpans,
            !isSpace,
            lines[lines.count - 1].totalWidthPx + pieceWidthPx > availWPx
          {
            lines.append(LineState())
          }
          if !lines[lines.count - 1].hasSpans, isSpace, lines.count > 1 {
            continue
          }
          lines[lines.count - 1].hasSpans = true
          lines[lines.count - 1].totalWidthPx += pieceWidthPx
        }

        let effectiveLines: Int
        if let limit = lineLimit, limit > 0, lines.count > limit {
          effectiveLines = limit
        } else {
          effectiveLines = lines.count
        }

        var maxLineWidthPx = 0
        for i in 0..<effectiveLines {
          maxLineWidthPx = max(maxLineWidthPx, max(0, lines[i].totalWidthPx))
        }
        if effectiveLines < lines.count, effectiveLines > 0 {
          let ellW = max(0, measurePiecePx("\u{2026}", extraPx))
          let lastW = max(0, lines[effectiveLines - 1].totalWidthPx) + ellW
          let cappedLastW = availWPx.map { min($0, lastW) } ?? lastW
          maxLineWidthPx = max(maxLineWidthPx, cappedLastW)
        }

        let rawWidthDips = Double(maxLineWidthPx) / safeScale
        var finalWidth = rawWidthDips > 0 ? rawWidthDips.rounded(.up) + 2.0 : 0.0
        if let maxW = clampedMaxWidth, finalWidth > maxW {
          finalWidth = maxW
        }

        let lineHDips = Double(safeLineHPx) / safeScale
        let spacingPx = safeLineSpacing > 0 ? gdiPixels(safeLineSpacing, scale: safeScale) : 0
        let spacingDips = safeLineSpacing > 0
          ? max(safeLineSpacing, Double(spacingPx) / safeScale)
          : 0.0
        let rawHeightDips =
          Double(effectiveLines) * lineHDips
          + Double(max(0, effectiveLines - 1)) * spacingDips
        let finalHeight = rawHeightDips > 0 ? rawHeightDips.rounded(.up) + 1.0 : 0.0
        return GDITrackedTextLayout(
          size: CrossSwiftUIRuntime.Size(width: max(0, finalWidth), height: max(0, finalHeight)),
          lineCount: effectiveLines
        )
      }

      static func gdiTrackedTextSize(
        text: String,
        maxWidth: Double?,
        lineLimit: Int?,
        lineSpacing: Double,
        tracking: Double,
        scale: Double,
        lineHeightPx: Int,
        measurePiecePx: (_ piece: String, _ extraPx: Int) -> Int
      ) -> CrossSwiftUIRuntime.Size {
        gdiTrackedTextLayout(
          text: text,
          maxWidth: maxWidth,
          lineLimit: lineLimit,
          lineSpacing: lineSpacing,
          tracking: tracking,
          scale: scale,
          lineHeightPx: lineHeightPx,
          measurePiecePx: measurePiecePx
        ).size
      }

      #if os(Windows)
        func gdiLabelFrameAdjustment(
          _ props: NativeNodeProps,
          height: Double,
          scale: Double? = nil
        ) -> LabelFrameAdjustment {
          let effectiveScale = scale ?? rasterScale
          return Self.gdiLabelFrameAdjustment(
            props: props,
            logicalHeight: height,
            scale: effectiveScale,
            usesWinUI: usesWinUILabels,
            fontMetrics: { [self] font in
              gdiFontMetrics(for: font, scale: effectiveScale)
            },
            fallbackSingleLineHeight: { [self] in
              let request = TextMeasureRequest(
                text: props.text,
                runs: props.textRuns.map(TextMeasureRun.init),
                font: props.font,
                lineLimit: props.lineLimit,
                lineSpacing: props.lineSpacing,
                tracking: props.tracking
              )
              return fallbackLine(request)?.height
            }
          )
        }

        private func gdiFontMetrics(for font: Font, scale: Double) -> GDIFontMetrics? {
          guard scale.isFinite, scale > 0 else { return nil }
          let key = GDIMetricsCacheKey(font: font, scaleMilli: Int((scale * 1000.0).rounded()))
          if let cached = gdiFontMetricsCache.value(forKey: key) {
            return cached
          }
          let measured = Self.measureGDIFontMetrics(font: font, scale: scale)
            ?? Self.measureDirectWriteFallbackMetrics(font: font)
          guard let measured, measured.isValid else { return nil }
          gdiFontMetricsCache.setValue(measured, forKey: key)
          return measured
        }

        private static let systemMessageLogFont: LOGFONTW = {
          var ncm = NONCLIENTMETRICSW()
          ncm.cbSize = UINT(MemoryLayout<NONCLIENTMETRICSW>.size)
          if SystemParametersInfoW(
            UINT(SPI_GETNONCLIENTMETRICS),
            ncm.cbSize,
            &ncm,
            0
          ) != false {
            return ncm.lfMessageFont
          }
          var lf = LOGFONTW()
          if let stock = GetStockObject(DEFAULT_GUI_FONT) {
            _ = GetObjectW(stock, Int32(MemoryLayout<LOGFONTW>.size), &lf)
          }
          return lf
        }()

        private static func buildGDILogFont(font: Font, scale: Double) -> LOGFONTW {
          var lf = systemMessageLogFont
          let safeScale = scale > 0 ? scale : 1.0
          let size = Double(font.size)
          if size.isFinite, size > 0 {
            lf.lfHeight = -LONG(max(1.0, (size * safeScale).rounded()))
          }
          let weight = Int(font.weight.value.rounded())
          if weight > 0 {
            lf.lfWeight = LONG(min(900, max(100, weight)))
          }
          lf.lfItalic = font.isItalic ? 1 : 0
          lf.lfUnderline = 0
          lf.lfStrikeOut = 0
          if !font.family.isEmpty && font.family != "system-ui" {
            let face: String
            if font.family == "monospace" || font.family == "ui-monospace" {
              face = "Consolas"
            } else if font.family == "serif" || font.family == "ui-serif" {
              face = "Georgia"
            } else if font.family == "sans-serif" {
              face = "Segoe UI"
            } else {
              face = font.family
            }
            let utf16 = Array(face.utf16)
            withUnsafeMutablePointer(to: &lf.lfFaceName) { ptr in
              ptr.withMemoryRebound(to: WCHAR.self, capacity: Int(LF_FACESIZE)) { dst in
                let maxChars = max(0, Int(LF_FACESIZE) - 1)
                let count = min(utf16.count, maxChars)
                for i in 0..<count {
                  dst[i] = utf16[i]
                }
                dst[count] = 0
              }
            }
          }
          return lf
        }

        private static func measureGDIFontMetrics(font: Font, scale: Double) -> GDIFontMetrics? {
          guard scale.isFinite, scale > 0 else { return nil }
          guard let hdc = CreateCompatibleDC(nil) else { return nil }
          defer { _ = DeleteDC(hdc) }
          var lf = buildGDILogFont(font: font, scale: scale)
          guard let hfont = CreateFontIndirectW(&lf) else { return nil }
          let fontObject = UnsafeMutableRawPointer(hfont)
          defer { _ = DeleteObject(fontObject) }
          let previous = SelectObject(hdc, fontObject)
          defer {
            if let previous {
              _ = SelectObject(hdc, previous)
            }
          }
          var tm = TEXTMETRICW()
          guard GetTextMetricsW(hdc, &tm) != false else { return nil }
          return GDIFontMetrics.fromPixels(
            ascent: Int(tm.tmAscent),
            descent: Int(tm.tmDescent),
            externalLeading: Int(tm.tmExternalLeading),
            scale: scale
          )
        }

        private func measureGDITrackedTextLayout(
          _ request: TextMeasureRequest
        ) -> GDITrackedTextLayout? {
          let effectiveScale = (rasterScale.isFinite && rasterScale > 0) ? rasterScale : 1.0
          let font = request.font ?? .body
          guard let hdc = CreateCompatibleDC(nil) else { return nil }
          defer { _ = DeleteDC(hdc) }
          var lf = Self.buildGDILogFont(font: font, scale: effectiveScale)
          guard let hfont = CreateFontIndirectW(&lf) else { return nil }
          let fontObject = UnsafeMutableRawPointer(hfont)
          defer { _ = DeleteObject(fontObject) }
          let previousFont = SelectObject(hdc, fontObject)
          defer {
            if let previousFont {
              _ = SelectObject(hdc, previousFont)
            }
          }
          var tm = TEXTMETRICW()
          let lineHeightPx: Int
          if GetTextMetricsW(hdc, &tm) != false {
            lineHeightPx = max(1, Int(tm.tmHeight) + Int(tm.tmExternalLeading))
          } else {
            let fallbackSize = Double(font.size) > 0 ? Double(font.size) : 13.0
            lineHeightPx = max(1, Self.gdiPixels(fallbackSize, scale: effectiveScale))
          }
          let previousExtra = GetTextCharacterExtra(hdc)
          defer {
            _ = SetTextCharacterExtra(hdc, previousExtra)
          }
          var activeExtra = previousExtra
          return Self.gdiTrackedTextLayout(
            text: request.text,
            maxWidth: request.maxWidth,
            lineLimit: request.lineLimit,
            lineSpacing: request.lineSpacing,
            tracking: request.tracking,
            scale: effectiveScale,
            lineHeightPx: lineHeightPx,
            measurePiecePx: { piece, extraPx in
              let utf16 = Array(piece.utf16)
              guard !utf16.isEmpty else { return 0 }
              let targetExtra = Int32(clamping: extraPx)
              if activeExtra != targetExtra {
                _ = SetTextCharacterExtra(hdc, targetExtra)
                activeExtra = targetExtra
              }
              var ext = WinSDK.SIZE(cx: 0, cy: 0)
              let ok = utf16.withUnsafeBufferPointer { buf in
                GetTextExtentPoint32W(hdc, buf.baseAddress, Int32(utf16.count), &ext)
              }
              return ok != false ? Int(ext.cx) : 0
            }
          )
        }

        private func measureGDITrackedText(
          _ request: TextMeasureRequest
        ) -> CrossSwiftUIRuntime.Size? {
          measureGDITrackedTextLayout(request)?.size
        }

        private static func measureDirectWriteFallbackMetrics(font: Font) -> GDIFontMetrics? {
          let metrics = NativeAPI.View.measureFontMetrics(.init(
            fontFamily: font.family.isEmpty ? nil : font.family,
            fontSize: Double(font.size),
            fontWeight: CInt(font.weight.value.rounded()),
            italic: font.isItalic
          ))
          guard metrics.valid,
            metrics.ascent.isFinite, metrics.ascent > 0,
            metrics.descent.isFinite, metrics.descent >= 0
          else { return nil }
          return GDIFontMetrics(ascent: metrics.ascent, descent: metrics.descent)
        }
      #endif
    #endif

    // Resolve each logical font once, before measuring or drawing it.
    func resolvedLabelFont(_ font: Font, text: String? = nil) -> Font {
      #if os(Windows)
        guard usesWinUILabels,
          font.family.isEmpty || font.family == Font.body.family || font.family == "system-ui"
        else { return font }
        // Keep WinUI's composite family for fallback scripts and mixed text.
        if let text, !TextMeasureRequest.usesDesktopMetrics(text) { return font }

        // UIParity ink-area calibration at the requested point size. WinUI
        // rounds several standard weights to the same glyphs. Use the two
        // optical faces with distinct axes, retaining the composite for black.
        let target: (family: String, weight: Font.Weight)
        switch font.weight {
        case .ultraLight: target = ("Segoe UI Variable Display", .init(325))
        case .thin: target = ("Segoe UI Variable Display", .init(360))
        case .light: target = ("Segoe UI Variable Small", .init(385))
        case .regular: target = ("Segoe UI Variable Small", .init(510))
        case .medium: target = ("Segoe UI Variable Small", .init(625))
        case .semibold: target = ("Segoe UI Variable Small", .init(675))
        case .bold: target = ("Segoe UI Variable Small", .bold)
        case .heavy: target = ("Segoe UI Variable Display", .black)
        default: return font
        }
        var resolved = font
        resolved.family = target.family
        resolved.weight = target.weight
        return resolved
      #else
        return font
      #endif
    }

    // Use the same fitted face for label drawing and wrap decisions.
    func displayFont(text: String, font: Font?, tracking: Double, hasRuns: Bool) -> Font {
      let face = font ?? .body
      #if os(Windows)
        if !hasRuns, tracking == 0, winUIParagraphLine(.init(text: text, font: font)) != nil {
          return resolvedLabelFont(face)
        }
        return resolvedLabelFont(face, text: text)
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        guard !hasRuns, tracking == 0, TextMeasureRequest.usesDesktopMetrics(text),
          !MobileTextAdvances.supports(text, font: face, environment: environment)
        else { return face }
        let prose = TextMeasureRequest.isDesktopParagraph(text, font: face)
        if let cached = prose ? paragraphFonts[face] : fittedFonts[face]?.font { return cached }
        let samples = prose ? TextMeasureRequest.paragraphSamples : TextMeasureRequest.desktopWidthSamples
        func width(_ candidate: Font) -> Double? {
          var sum = 0.0
          for sample in samples {
            guard let size = Self.measureSingleLineNative(text: sample, font: candidate, tracking: 0)
            else { return nil }
            sum += size.width
          }
          return sum
        }
        if prose {
          let result = TextMeasureRequest.fittedParagraphFont(face, width: width)
          if paragraphFonts.count >= 64 { paragraphFonts.removeAll(keepingCapacity: true) }
          paragraphFonts[face] = result
          return result
        }
        let result = TextMeasureRequest.fittedSystemFont(face, removablePadding: 2, width: width)
        if fittedFonts.count >= 64 { fittedFonts.removeAll(keepingCapacity: true) }
        fittedFonts[face] = result
        return result.font
      #else
        return face
      #endif
    }

    // Use identical tracking for native layout and drawing. Preserve explicit
    // tracking, rich text, fallback scripts and custom typefaces.
    func desktopTracking(text: String, font: Font?, tracking: Double, hasRuns: Bool) -> Double {
      desktopTrackingWithRaw(text: text, font: font, fittedFont: nil, tracking: tracking, hasRuns: hasRuns).tracking
    }

    private func desktopTrackingWithRaw(
      text: String,
      font: Font?,
      fittedFont: Font?,
      tracking: Double,
      hasRuns: Bool
    ) -> (tracking: Double, rawSize: CrossSwiftUIRuntime.Size?) {
      #if os(Windows)
        let face = font ?? .body
        guard tracking == 0, !hasRuns, TextMeasureRequest.usesDesktopMetrics(text)
        else { return (tracking, nil) }
        if usesWinUILabels, let spacing = calibratedTracking(text, face: face, fittedFont: fittedFont) {
          return (spacing.tracking, spacing.rawSize)
        }
        let prose = TextMeasureRequest.isDesktopParagraph(text, font: face)
        if let value = prose ? paragraphTracking[face] : trackingByFont[face] { return (value, nil) }
        guard let target = TextMeasureRequest.desktopReferenceWidth(face, paragraph: prose) else {
          return (tracking, nil)
        }
        let sample = prose ? TextMeasureRequest.extendedSample : TextMeasureRequest.desktopSample
        let resolved = fittedFont ?? displayFont(text: text, font: face, tracking: 0, hasRuns: false)
        let options = Self.makeOptions(
          font: resolved, maxWidth: nil, lineLimit: 1, lineSpacing: 0, tracking: 0)
        let width = NativeAPI.View.measureText(sample, options: options).width
        guard width.isFinite, width > 0 else { return (tracking, nil) }
        let delta = (target - width) / Double(sample.utf8.count - 1)
        let limit = Double(face.size) * 0.06
        // WinUI does not measure negative tracking.
        let value = min(limit, max(0, delta))
        if prose {
          paragraphTracking[face] = value
        } else {
          trackingByFont[face] = value
        }
        return (value, nil)
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        guard tracking == 0, !hasRuns else { return (tracking, nil) }
        let face = font ?? .body
        if MobileTextAdvances.supports(text, font: face, environment: environment) {
          if let spacing = mobileCalibratedTracking(text, face: face) {
            return (spacing.tracking, spacing.rawSize)
          }
          return (tracking, nil)
        }
        let paragraph = TextMeasureRequest.isDesktopParagraph(text, font: face)
        if let spacing = calibratedTracking(text, face: face, paragraph: paragraph, fittedFont: fittedFont) {
          return (spacing.tracking, spacing.rawSize)
        }
        return (tracking, nil)
      #else
        return (tracking, nil)
      #endif
    }

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      private func calibratedTracking(
        _ text: String,
        face: Font,
        paragraph: Bool = false,
        fittedFont: Font? = nil
      ) -> CalibratedLabelSpacing? {
        guard TextMeasureRequest.DesktopTextAdvances.supports(text, face: face, paragraph: paragraph)
        else { return nil }
        let key = TextMetricKey(text: text, font: face)
        if let cached = labelSpacing.value(forKey: key) { return cached }
        // Estimate unrounded advances at 8x. GTK adds a three-point cushion.
        // The detached WinUI block rounds up, then reserves one more point.
        var large = resolvedLabelFont(face)
        large.size *= 8
        func advance(_ sample: String) -> Double? {
          guard let width = Self.measureSingleLineNative(text: sample, font: large, tracking: 0)?.width
          else { return nil }
          #if os(Windows)
            return (width - 1.5) / 8
          #else
            return (width - 3) / 8
          #endif
        }
        let fitKey = AdvanceKey(face: face, paragraph: paragraph)
        if advances[fitKey] == nil {
          advances[fitKey] = TextMeasureRequest.DesktopTextAdvances(
            face: face, paragraph: paragraph, advance: advance)
        }
        let fitted = fittedFont ?? displayFont(text: text, font: face, tracking: 0, hasRuns: false)
        guard let estimate = advances[fitKey], let width = advance(text),
          let raw = Self.measureSingleLineNative(text: text, font: fitted, tracking: 0)
        else { return nil }
        #if os(Windows)
          guard let ideal = estimate.idealWidth(text, face: face, advance: width) else { return nil }
          let result = CalibratedLabelSpacing(
            tracking: Self.winUITracking(
              ideal: ideal, measured: raw.width, count: text.utf8.count, size: Double(face.size)),
            trim: 0.0,
            rawSize: raw
          )
        #else
          guard let spaced = estimate.spacing(text, face: face, advance: width, measured: raw.width)
          else { return nil }
          let result = CalibratedLabelSpacing(
            tracking: spaced.tracking,
            trim: spaced.trim,
            rawSize: raw
          )
        #endif
        labelSpacing.setValue(result, forKey: key)
        return result
      }

      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        private func mobileCalibratedTracking(
          _ text: String,
          face: Font
        ) -> CalibratedLabelSpacing? {
          guard mobileTrackingCalibrationEnabled else { return nil }
          let count = text.utf8.count
          guard count >= 2 else { return nil }
          let key = TextMetricKey(text: text, font: face)
          if let cached = labelSpacing.value(forKey: key) { return cached }
          guard let reference = MobileTextAdvances.referenceWidth(
            text, font: face, environment: environment
          ),
            let raw = Self.measureSingleLineNative(text: text, font: face, tracking: 0),
            raw.width.isFinite, raw.width > 3
          else { return nil }
          let tracking = Self.mobileTracking(
            reference: reference,
            measured: raw.width - 3,
            gaps: count - 1,
            size: Double(face.size)
          )
          let result = CalibratedLabelSpacing(
            tracking: tracking,
            trim: 0,
            rawSize: raw
          )
          labelSpacing.setValue(result, forKey: key)
          return result
        }

        // GTK's View::MeasureText adds a three-point clipping cushion to Pango's
        // layout width. Callers pass the un-cushioned advance (`raw.width - 3`)
        // so short labels and already-matched fonts are never over-compressed.
        static func mobileTracking(
          reference: Double,
          measured: Double,
          gaps: Int,
          size: Double
        ) -> Double {
          guard gaps > 0, size.isFinite, size > 0,
            reference.isFinite, reference > 0,
            measured.isFinite, measured > 0
          else { return 0 }
          let delta = reference - measured
          guard abs(delta) > 0.25 else { return 0 }
          let limit = size * 0.06
          let rawTracking = delta / Double(gaps)
          return min(limit, max(-limit, rawTracking))
        }
      #endif
    #endif

    #if os(Windows)
      // CharacterSpacing applies to the last character too. Keep WinUI's
      // clipping allowance and never request unmeasurable negative spacing.
      static func winUITracking(ideal: Double, measured: Double, count: Int, size: Double) -> Double {
        guard count > 0, size > 0, measured > 0, ideal > measured else { return 0 }
        let spacing = (ideal - measured - 0.25) / Double(count)
        return min(size * 0.06, max(0, spacing))
      }
    #endif

    private func computeTextSize(_ request: TextMeasureRequest) -> CrossSwiftUIRuntime.Size {
      if !request.runs.isEmpty {
        return computeRunsSize(request)
      }
      if request.text.isEmpty {
        let fallbackHeight = Double((request.font ?? .body).size)
        let options = Self.makeOptions(
          font: request.font,
          maxWidth: request.maxWidth,
          lineLimit: request.lineLimit,
          lineSpacing: request.lineSpacing,
          tracking: request.tracking
        )
        let native = NativeAPI.View.measureText(" ", options: options)
        let height = native.height > 0 ? native.height : fallbackHeight
        return CrossSwiftUIRuntime.Size(width: 0, height: height)
      }

      #if os(Windows)
        if !usesWinUILabels, request.tracking != 0,
          let tracked = measureGDITrackedText(request), tracked.height > 0
        {
          return tracked
        }
      #endif

      let options = Self.makeOptions(
        font: request.font,
        maxWidth: request.maxWidth,
        lineLimit: request.lineLimit,
        lineSpacing: request.lineSpacing,
        tracking: request.tracking
      )
      let native = NativeAPI.View.measureText(request.text, options: options)
      if native.width > 0 && native.height > 0 {
        return CrossSwiftUIRuntime.Size(width: native.width, height: native.height)
      }
      return fallbackMeasurer.measureText(request)
    }

    private func computeRunsSize(_ request: TextMeasureRequest) -> CrossSwiftUIRuntime.Size {
      let hasNewline = request.runs.contains { $0.text.utf8.contains(10) }
      if !hasNewline {
        var totalWidth = 0.0
        var maxHeight = 0.0
        var anyNativeHit = false
        for (index, run) in request.runs.enumerated() {
          let runFont = resolvedLabelFont(run.font ?? request.font ?? .body, text: run.text)
          let runTracking = run.tracking != 0 ? run.tracking : request.tracking
          let runRequest = TextMeasureRequest(
            text: run.text,
            font: runFont,
            maxWidth: nil,
            lineLimit: 1,
            lineSpacing: 0,
            tracking: runTracking
          )
          // Rich text uses unadjusted host metrics. Do not share entries
          // with standalone labels whose tracking and line boxes may differ.
          if let size = Self.measureSingleLineNative(
            text: run.text, font: runFont, tracking: runTracking
          ) {
            var advance = size.width
            #if os(Windows)
              // A detached WinUI TextBlock trims trailing spaces. Inside
              // Inlines they are visible between runs. Measure them before
              // a neutral sentinel and remove its advance, keeping the
              // host width when it already accounts for the whitespace.
              if index + 1 < request.runs.count, run.text.last == " ",
                let suffix = Self.measureSingleLineNative(text: "|", font: runFont, tracking: runTracking),
                let padded = Self.measureSingleLineNative(
                  text: run.text + "|", font: runFont, tracking: runTracking)
              {
                advance = max(advance, padded.width - suffix.width)
              }
            #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
              // GTK's View::MeasureText adds three points to the Pango
              // layout as a clipping allowance. The label has one layout,
              // so keep that allowance only once across inline runs.
              if totalWidth > 0, !run.text.isEmpty {
                advance = max(0, advance - 3)
              }
            #endif
            totalWidth += advance
            maxHeight = max(maxHeight, size.height)
            anyNativeHit = true
          } else {
            let fallback = fallbackMeasurer.measureText(runRequest)
            totalWidth += fallback.width
            maxHeight = max(maxHeight, fallback.height)
          }
        }
        if anyNativeHit && maxHeight > 0 {
          if let maxW = request.maxWidth, maxW.isFinite && maxW > 0 {
            if totalWidth <= maxW {
              return CrossSwiftUIRuntime.Size(width: totalWidth, height: maxHeight)
            }
          } else {
            return CrossSwiftUIRuntime.Size(width: totalWidth, height: maxHeight)
          }
        } else if request.maxWidth == nil {
          return fallbackMeasurer.measureText(request)
        }
      }

      let joined = request.runs.map(\.text).joined()
      var dominantFont = request.font ?? request.runs.first?.font ?? .body
      for run in request.runs {
        if let rf = run.font {
          if rf.size > dominantFont.size || rf.weight.value > dominantFont.weight.value {
            dominantFont = resolvedLabelFont(rf, text: run.text)
          }
        }
      }

      #if os(Windows)
        if !usesWinUILabels {
          let effectiveTracking = request.tracking != 0
            ? request.tracking
            : (request.runs.first(where: { $0.tracking != 0 })?.tracking ?? 0)
          if effectiveTracking != 0 {
            let joinedRequest = TextMeasureRequest(
              text: joined,
              font: dominantFont,
              maxWidth: request.maxWidth,
              lineLimit: request.lineLimit,
              lineSpacing: request.lineSpacing,
              tracking: effectiveTracking
            )
            if let tracked = measureGDITrackedText(joinedRequest), tracked.height > 0 {
              return tracked
            }
          }
        }
      #endif
      let options = Self.makeOptions(
        font: dominantFont,
        maxWidth: request.maxWidth,
        lineLimit: request.lineLimit,
        lineSpacing: request.lineSpacing,
        tracking: request.tracking
      )
      let native = NativeAPI.View.measureText(joined, options: options)
      if native.width > 0 && native.height > 0 {
        return CrossSwiftUIRuntime.Size(width: native.width, height: native.height)
      }
      return fallbackMeasurer.measureText(request)
    }

    private static func measureSingleLineNative(
      text: String,
      font: Font,
      tracking: Double
    ) -> CrossSwiftUIRuntime.Size? {
      if text.isEmpty {
        let space = NativeAPI.View.measureText(
          " ",
          options: makeOptions(font: font, maxWidth: nil, lineLimit: 1, lineSpacing: 0, tracking: 0)
        )
        guard space.height > 0 else { return nil }
        return CrossSwiftUIRuntime.Size(width: 0, height: space.height)
      }
      let options = makeOptions(
        font: font,
        maxWidth: nil,
        lineLimit: 1,
        lineSpacing: 0,
        tracking: tracking
      )
      let native = NativeAPI.View.measureText(text, options: options)
      guard native.width > 0 && native.height > 0 else { return nil }
      return CrossSwiftUIRuntime.Size(width: native.width, height: native.height)
    }

    private static func makeOptions(
      font: Font?,
      maxWidth: Double?,
      lineLimit: Int?,
      lineSpacing: Double,
      tracking: Double
    ) -> NativeAPI.TextMeasureOptions {
      let resolved = font ?? .body
      let family: String? = resolved.family.isEmpty ? nil : resolved.family
      let clampedMaxWidth = maxWidth.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil } ?? 0.0
      let clampedLimit = lineLimit.flatMap { $0 > 0 ? CInt($0) : nil } ?? 0
      return NativeAPI.TextMeasureOptions(
        fontFamily: family,
        fontSize: Double(resolved.size),
        fontWeight: CInt(resolved.weight.value.rounded()),
        italic: resolved.isItalic,
        maxWidth: clampedMaxWidth,
        lineLimit: clampedLimit,
        lineSpacing: lineSpacing,
        tracking: tracking
      )
    }
  }
#endif
