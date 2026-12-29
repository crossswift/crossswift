#if !os(macOS)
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
      var usesWinUILabels = false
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

    public func measureText(_ request: TextMeasureRequest) -> CrossSwiftUIRuntime.Size {
      if let cached = textCache.value(forKey: request) {
        return cached
      }
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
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
        measured = CrossSwiftUIRuntime.Size(width: width, height: text.height)
      } else {
        measured = fallbackMeasurer.measureControl(request)
      }
      controlCache.setValue(measured, forKey: request)
      return measured
    }

    public func invalidateCaches() {
      lineHeights.removeAll()
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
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
      func labelOverflow(_ props: NativeNodeProps, height: Double) -> Double {
        guard height > 0, props.tracking == 0, props.lineSpacing >= 0 else { return 0 }
        #if os(Linux) && !CROSS_SWIFTUI_HARMONY
          if labelLineHeight(props) > 0 { return 0 }
        #endif
        let request = TextMeasureRequest(
          text: props.text, runs: props.textRuns.map(TextMeasureRun.init), font: props.font,
          lineSpacing: props.lineSpacing)
        guard let line = request.desktopLineHeight else {
          guard request.fallbackLineHeight == height, let single = fallbackLine(request) else { return 0 }
          #if os(Linux) && !CROSS_SWIFTUI_HARMONY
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
        return max(0, ((natural - line) / 2).rounded())
      }
    #endif

    // Use the same fitted face for label drawing and wrap decisions.
    func displayFont(text: String, font: Font?, tracking: Double, hasRuns: Bool) -> Font {
      let face = font ?? .body
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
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
        let options = Self.makeOptions(
          font: face, maxWidth: nil, lineLimit: 1, lineSpacing: 0, tracking: 0)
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
        var large = face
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
          let runFont = run.font ?? request.font ?? .body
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
            dominantFont = rf
          }
        }
      }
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
