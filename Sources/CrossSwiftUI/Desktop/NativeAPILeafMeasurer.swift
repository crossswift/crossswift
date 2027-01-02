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
    private let runsLayoutCache = TwoGenerationCache<TextMeasureRequest, NativeAPI.TextLayoutMetrics>(
      generationLimit: 512
    )
    private struct FontMatchCacheKey: Hashable {
      let font: Font
      let sampleText: String?
    }
    private let fontMatchCache = TwoGenerationCache<FontMatchCacheKey, NativeAPI.FontMatchResult>(
      generationLimit: 256
    )
    private var familyCapabilitiesCache: [String: NativeAPI.FontFamilyCapabilities] = [:]
    private var fontManagerListenerId: NativeAPI.ListenerId?
    private let nativeFontListUnregister: ((NativeAPI.ListenerId) -> Void)?
    private struct FeatureSupportCacheKey: Hashable {
      let backendRaw: CInt
      let featureRaw: CInt
    }
    private var featureSupportCache: [FeatureSupportCacheKey: NativeAPI.ViewFeatureSupport] = [:]
    #if os(Windows)
      private var opticalFamilyAvailability: [String: Bool] = [:]
    #endif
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
      private struct LinuxVariableSystemFamily {
        let family: String
        let minWeight: Int
        let maxWeight: Int
        let remapHeavyBlackOnly: Bool
        var opticalPair: (heavy: String, black: String)? = nil

        func mappedWeight(for weight: Font.Weight) -> Font.Weight {
          // Fit the light end to desktop ink coverage. The Ubuntu Sans axis
          // has a much thinner lower range than the macOS system font.
          if family == "Ubuntu Sans", !remapHeavyBlackOnly {
            switch weight {
            case .ultraLight: return .init(150)
            case .thin: return .init(255)
            case .light: return .init(350)
            default: break
            }
          }
          guard maxWeight < 900 else { return weight }
          if weight == .heavy {
            return .init(Double(min(maxWeight, 750)))
          }
          if weight == .black {
            return .init(Double(maxWeight))
          }
          return weight
        }
      }

      private static let linuxVariableSystemFamilyCandidates = [
        "Ubuntu Sans",
        "Inter",
        "Cantarell",
        "Noto Sans",
      ]

      private var linuxVariableSystemFamilyResolved = false
      private var linuxVariableSystemFamily: LinuxVariableSystemFamily?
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
      private let boldRunSpacing = TwoGenerationCache<Font, Double>(generationLimit: 64)
      private let labelSpacing = TwoGenerationCache<TextMetricKey, CalibratedLabelSpacing>(
        generationLimit: 512)
    #endif
    private var paragraphFonts: [Font: Font] = [:]
    private var fittedFonts: [Font: TextMeasureRequest.SystemFontFit] = [:]
    private var paragraphTracking: [Font: Double] = [:]
    private var trackingByFont: [Font: Double] = [:]
    private let fallbackMeasurer: DeterministicLeafMeasurer
    private let controlMeasurer: ((ControlMeasureRequest) -> CrossSwiftUIRuntime.Size?)?
    private let nativeTextMeasurer: (String, NativeAPI.TextMeasureOptions) -> NativeAPI.Size
    private let nativeTextRunsLayoutMeasurer:
      (([NativeAPI.TextRun], NativeAPI.TextLayoutOptions) -> NativeAPI.TextLayoutMetrics)?
    private let nativeTextLayoutMeasurer:
      ((String, NativeAPI.TextLayoutOptions) -> NativeAPI.TextLayoutMetrics)?
    private let nativeFontMetricsMeasurer:
      ((NativeAPI.FontMetricsOptions) -> NativeAPI.FontMetrics)?
    private let nativeFontMatcherSupported: () -> Bool
    private let nativeFontResolver: (NativeAPI.FontMatchOptions) -> NativeAPI.FontMatchResult
    private let nativeFontFamilyCapabilities: (String) -> NativeAPI.FontFamilyCapabilities
    private let nativeFeatureSupportQuery:
      (NativeAPI.ViewBackend, NativeAPI.ViewFeature) -> NativeAPI.ViewFeatureSupport

    public convenience init(
      metrics: CrossSwiftUIRuntime.TextMetrics = .default,
      controlMeasurer: ((ControlMeasureRequest) -> CrossSwiftUIRuntime.Size?)? = nil
    ) {
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        let fontListObserver:
          ((@escaping (NativeAPI.FontManagerEvent) -> Void) -> NativeAPI.ListenerId)? = {
            callback in
            NativeAPI.FontManager.shared.isSupported()
              ? NativeAPI.FontManager.shared.addListener(callback)
              : 0
          }
        let fontListUnregister: ((NativeAPI.ListenerId) -> Void)? = { id in
          if id != 0 {
            _ = NativeAPI.FontManager.shared.removeListener(id)
          }
        }
      #else
        let fontListObserver:
          ((@escaping (NativeAPI.FontManagerEvent) -> Void) -> NativeAPI.ListenerId)? = nil
        let fontListUnregister: ((NativeAPI.ListenerId) -> Void)? = nil
      #endif
      self.init(
        metrics: metrics,
        controlMeasurer: controlMeasurer,
        nativeTextMeasurer: { NativeAPI.View.measureText($0, options: $1) },
        nativeTextRunsLayoutMeasurer: { NativeAPI.View.measureTextRunsLayout($0, options: $1) },
        nativeTextLayoutMeasurer: { NativeAPI.View.measureTextLayout($0, options: $1) },
        nativeFontMetricsMeasurer: { NativeAPI.View.measureFontMetrics($0) },
        nativeFontMatcherSupported: { NativeAPI.FontManager.shared.isFontMatchingSupported() },
        nativeFontResolver: { NativeAPI.FontManager.shared.resolveFont($0) },
        nativeFontFamilyCapabilities: { NativeAPI.FontManager.shared.getFamilyCapabilities($0) },
        nativeFontListObserver: fontListObserver,
        nativeFontListUnregister: fontListUnregister,
        nativeFeatureSupportQuery: { NativeAPI.View.getBackendFeatureSupport($0, feature: $1) }
      )
    }

    init(
      metrics: CrossSwiftUIRuntime.TextMetrics = .default,
      controlMeasurer: ((ControlMeasureRequest) -> CrossSwiftUIRuntime.Size?)? = nil,
      nativeTextMeasurer: @escaping (String, NativeAPI.TextMeasureOptions) -> NativeAPI.Size,
      nativeTextRunsLayoutMeasurer: (([NativeAPI.TextRun], NativeAPI.TextLayoutOptions) -> NativeAPI.TextLayoutMetrics)? = nil,
      nativeTextLayoutMeasurer: ((String, NativeAPI.TextLayoutOptions) -> NativeAPI.TextLayoutMetrics)? = nil,
      nativeFontMetricsMeasurer: ((NativeAPI.FontMetricsOptions) -> NativeAPI.FontMetrics)? = nil,
      nativeFontMatcherSupported: @escaping () -> Bool = { false },
      nativeFontResolver: @escaping (NativeAPI.FontMatchOptions) -> NativeAPI.FontMatchResult = {
        NativeAPI.FontMatchResult(
          status: .unavailable,
          isAvailable: false,
          backend: nil,
          requestedFamily: $0.fontFamily,
          resolvedFamily: nil,
          resolvedFace: nil,
          postscriptName: nil,
          fontSize: $0.fontSize,
          requestedWeight: $0.fontWeight,
          resolvedWeight: 0,
          requestedItalic: $0.italic,
          resolvedItalic: false,
          isVariableFont: false,
          isSyntheticBold: false,
          isSyntheticItalic: false,
          isFamilyFallback: false,
          isWeightApproximated: false,
          isGlyphFallback: false,
          isFallback: false,
          fallbackGranularity: .unavailable,
          glyphFallbackFamilies: []
        )
      },
      nativeFontFamilyCapabilities: @escaping (String) -> NativeAPI.FontFamilyCapabilities = {
        NativeAPI.FontFamilyCapabilities(
          isAvailable: false,
          backend: nil,
          requestedFamily: $0,
          resolvedFamily: nil,
          weightMatchingMode: .unavailable,
          isVariableWeight: false,
          minWeight: 0,
          maxWeight: 0,
          supportsItalic: false,
          fallbackGranularity: .unavailable,
          faceCount: 0,
          faceNames: []
        )
      },
      nativeFontListObserver:
        ((@escaping (NativeAPI.FontManagerEvent) -> Void) -> NativeAPI.ListenerId)? = nil,
      nativeFontListUnregister: ((NativeAPI.ListenerId) -> Void)? = nil,
      nativeFeatureSupportQuery: @escaping (NativeAPI.ViewBackend, NativeAPI.ViewFeature) -> NativeAPI.ViewFeatureSupport = { _, _ in .unknown }
    ) {
      self.controlMeasurer = controlMeasurer
      self.nativeTextMeasurer = nativeTextMeasurer
      self.nativeTextRunsLayoutMeasurer = nativeTextRunsLayoutMeasurer
      self.nativeTextLayoutMeasurer = nativeTextLayoutMeasurer
      self.nativeFontMetricsMeasurer = nativeFontMetricsMeasurer
      self.nativeFontMatcherSupported = nativeFontMatcherSupported
      self.nativeFontResolver = nativeFontResolver
      self.nativeFontFamilyCapabilities = nativeFontFamilyCapabilities
      self.nativeFontListUnregister = nativeFontListUnregister
      self.nativeFeatureSupportQuery = nativeFeatureSupportQuery
      self.fallbackMeasurer = DeterministicLeafMeasurer(
        metrics: metrics,
        singleLineTextMeasurer: { text, font in
          Self.measureSingleLineNative(
            text: text,
            font: font,
            tracking: 0,
            measure: nativeTextMeasurer
          )
            ?? CrossSwiftUIRuntime.Size(
              width: Double(text.count) * metrics.characterWidth,
              height: Double(font.size)
            )
        }
      )
      if let observer = nativeFontListObserver {
        let id = observer { [weak self] _ in
          self?.invalidateCaches()
        }
        self.fontManagerListenerId = id != 0 ? id : nil
      }
    }

    deinit {
      if let listenerId = fontManagerListenerId {
        nativeFontListUnregister?(listenerId)
      }
    }

    var expectedTextBackend: NativeAPI.ViewBackend {
      #if os(Windows)
        return usesWinUILabels ? .winUi3 : .native
      #else
        return .native
      #endif
    }

    func backendFeatureSupport(_ feature: NativeAPI.ViewFeature) -> NativeAPI.ViewFeatureSupport {
      let backend = expectedTextBackend
      let key = FeatureSupportCacheKey(backendRaw: backend.rawValue, featureRaw: feature.rawValue)
      if let cached = featureSupportCache[key] {
        return cached
      }
      let support = nativeFeatureSupportQuery(backend, feature)
      featureSupportCache[key] = support
      return support
    }

    /// Queries `NativeAPI.FontManager` for the platform-resolved face, weight,
    /// variable-axis state, and fallback flags of `font`, returning `nil` when
    /// native font matching is unsupported or unavailable.
    func resolveNativeFont(_ font: Font, sampleText: String? = nil) -> NativeAPI.FontMatchResult? {
      guard nativeFontMatcherSupported() else { return nil }
      let key = FontMatchCacheKey(font: font, sampleText: sampleText)
      if let cached = fontMatchCache.value(forKey: key) {
        return cached
      }
      let result = nativeFontResolver(
        NativeAPI.FontMatchOptions(
          fontFamily: font.family.isEmpty ? nil : font.family,
          fontSize: Double(font.size),
          fontWeight: CInt(font.weight.value.rounded()),
          italic: font.isItalic,
          sampleText: sampleText
        )
      )
      guard result.status == .resolved, result.isAvailable else {
        return nil
      }
      fontMatchCache.setValue(result, forKey: key)
      return result
    }

    /// Queries `NativeAPI.FontManager` for a family's variable-weight and face
    /// capabilities, caching both positive and negative lookups until refresh.
    func familyCapabilities(_ familyName: String) -> NativeAPI.FontFamilyCapabilities? {
      guard nativeFontMatcherSupported() else { return nil }
      if let cached = familyCapabilitiesCache[familyName] {
        return cached.isAvailable ? cached : nil
      }
      let result = nativeFontFamilyCapabilities(familyName)
      if familyCapabilitiesCache.count >= 64 {
        familyCapabilitiesCache.removeAll(keepingCapacity: true)
      }
      familyCapabilitiesCache[familyName] = result
      return result.isAvailable ? result : nil
    }

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      private static func hasCollapsedSystemWeights(
        _ capabilities: NativeAPI.FontFamilyCapabilities
      ) -> Bool {
        guard capabilities.isAvailable else { return false }
        let minWeight = Int(capabilities.minWeight)
        let maxWeight = Int(capabilities.maxWeight)
        if capabilities.isVariableWeight || capabilities.weightMatchingMode == .variableAxis {
          if minWeight > 0 && maxWeight > 0 {
            return minWeight > 100 || maxWeight < 800
          }
          return false
        }
        guard capabilities.faceCount > 0 || (minWeight > 0 && maxWeight > 0) else {
          return false
        }
        if minWeight > 0 && maxWeight > 0 && (minWeight > 100 || maxWeight < 800) {
          return true
        }
        // Discrete families need at least 9 distinct upright faces to cover
        // ultraLight (100) through black (900) without collapsing weights.
        let uprightFaces = capabilities.supportsItalic
          ? capabilities.faceCount / 2
          : capabilities.faceCount
        return uprightFaces < 9
      }

      private static let linuxHeavyOpticalCandidates = [
        "Noto Sans",
        "Nimbus Sans",
        "Liberation Sans",
        "Noto Sans Display",
      ]

      private func isRealDiscreteBoldFamily(
        _ family: String,
        targetWeight: Font.Weight
      ) -> Bool {
        guard let caps = familyCapabilities(family), caps.resolvedFamily == family,
          caps.maxWeight == 700, !caps.isVariableWeight,
          let boldFace = resolveNativeFont(.custom(family, size: Font.body.size).weight(.bold)),
          boldFace.resolvedFamily == family, boldFace.resolvedWeight == 700,
          !boldFace.isFamilyFallback, !boldFace.isSyntheticBold
        else { return false }
        guard let targetFace = resolveNativeFont(
          .custom(family, size: Font.body.size).weight(targetWeight)),
          targetFace.resolvedFamily == family, targetFace.resolvedWeight >= 700,
          !targetFace.isFamilyFallback
        else { return false }
        return true
      }

      // Some Linux installations have a variable family capped at ExtraBold.
      // Look for a complete axis first. On Ubuntu, discrete bold faces have
      // progressively denser strokes than Ubuntu Sans at the axis cap; prefer
      // fuller text-optical bolds for Heavy paired with DejaVu Sans for Black.
      // Use them as a pair only, so a missing Black face cannot invert the ramp.
      private func linuxOpticalWeightPair() -> (heavy: String, black: String)? {
        let blackFamily = "DejaVu Sans"
        guard isRealDiscreteBoldFamily(blackFamily, targetWeight: .black) else {
          return nil
        }
        for heavyFamily in Self.linuxHeavyOpticalCandidates {
          if isRealDiscreteBoldFamily(heavyFamily, targetWeight: .heavy) {
            return (heavy: heavyFamily, black: blackFamily)
          }
        }
        return nil
      }

      private func resolvedLinuxVariableSystemFamily() -> LinuxVariableSystemFamily? {
        if linuxVariableSystemFamilyResolved {
          return linuxVariableSystemFamily
        }
        linuxVariableSystemFamilyResolved = true
        guard let defaultCaps = familyCapabilities("") else {
          linuxVariableSystemFamily = nil
          return nil
        }
        if !Self.hasCollapsedSystemWeights(defaultCaps) {
          let isVariable =
            defaultCaps.isVariableWeight || defaultCaps.weightMatchingMode == .variableAxis
          let minWeight = Int(defaultCaps.minWeight)
          let maxWeight = Int(defaultCaps.maxWeight)
          if isVariable, maxWeight >= 800, maxWeight < 900,
            let resolvedFamily = defaultCaps.resolvedFamily, !resolvedFamily.isEmpty
          {
            let result = LinuxVariableSystemFamily(
              family: resolvedFamily,
              minWeight: minWeight > 0 ? minWeight : 100,
              maxWeight: maxWeight,
              remapHeavyBlackOnly: true
            )
            linuxVariableSystemFamily = result
            return result
          }
          linuxVariableSystemFamily = nil
          return nil
        }
        var capped: LinuxVariableSystemFamily?
        for candidate in Self.linuxVariableSystemFamilyCandidates {
          guard let caps = familyCapabilities(candidate),
            caps.isVariableWeight || caps.weightMatchingMode == .variableAxis
          else { continue }
          let minWeight = Int(caps.minWeight)
          let maxWeight = Int(caps.maxWeight)
          guard minWeight > 0, minWeight <= 100, maxWeight >= 800 else { continue }
          if let resolvedFamily = caps.resolvedFamily, !resolvedFamily.isEmpty,
            resolvedFamily.lowercased() != candidate.lowercased()
          {
            continue
          }
          let familyName = (caps.resolvedFamily?.isEmpty == false)
            ? caps.resolvedFamily!
            : candidate
          let result = LinuxVariableSystemFamily(
            family: familyName,
            minWeight: minWeight,
            maxWeight: maxWeight,
            remapHeavyBlackOnly: false
          )
          if maxWeight >= 900 {
            linuxVariableSystemFamily = result
            return result
          }
          if capped == nil { capped = result }
        }
        if capped?.family == "Ubuntu Sans", capped?.maxWeight == 800 {
          capped?.opticalPair = linuxOpticalWeightPair()
        }
        linuxVariableSystemFamily = capped
        return capped
      }
    #endif

    #if os(Windows)
      // A hard break is a layout boundary, not a change of script. Use the
      // same face and baseline interval on both sides of it.
      private func winUIParagraphLine(_ request: TextMeasureRequest) -> Double? {
        guard usesWinUILabels, request.runs.isEmpty, request.tracking.isFinite,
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
          let supportsTail = usesWinUILabels
        #else
          let supportsTail = !environment.usesConfiguredIOS27Appearance
        #endif
        // Layout can reuse an intrinsic measurement without ever proposing a
        // width. Include the visible paragraph's styled ellipsis at that stage.
        if supportsTail, request.maxWidth == nil, let limit = request.lineLimit, limit > 1,
          request.truncationMode == .tail
        {
          if let display = DesktopTextTruncation.paragraphTail(request.text, limit: limit) {
            var visible = request
            visible.text = display
            visible.runs = DesktopTextTruncation.displayedRuns(request.runs, display: display, text: \.text)
            if request.runs.isEmpty {
              visible.tracking = desktopTracking(
                text: request.text, font: request.font, tracking: request.tracking, hasRuns: false)
            }
            visible.lineLimit = nil
            visible.maxWidth = nil
            var natural = measureText(visible)
            if visible.runs.isEmpty {
              // Retain the trailing rounding guard for the terminal glyph.
              natural.width += 1
            }
            #if os(Linux)
              if visible.runs.isEmpty, display.last?.isNewline == true,
                request.tracking == 0, request.lineSpacing == 0,
                let line = TextMeasureRequest(
                  text: String(display.filter { !$0.isNewline }), font: request.font
                ).desktopLineHeight
              {
                // Empty paragraphs carry the base font’s line box, not
                // another line of fallback glyphs.
                natural.height = line * Double(limit)
              }
              if let metrics = measureTextRunsLayoutMetrics(visible) {
                natural.width = Self.normalizedRunsLayoutSize(
                  from: metrics, maxWidth: nil, usesWinUILabels: false).width
              }
            #endif
            textCache.setValue(natural, forKey: request)
            return natural
          }
        }
        #if os(Windows)
          if let line = winUIParagraphLine(request) {
            var native = request
            native.font = resolvedLabelFont(request.font ?? .body)
            native.lineSpacing = 0
            native.tracking += hardBreakTracking(
              request.text, face: request.font ?? .body, fitted: native.font ?? .body,
              tracking: request.tracking) ?? 0
            let raw = computeTextSize(native)
            if let unit = nativeLineHeight(native.font ?? .body), unit.isFinite, unit > 0,
              raw.height.isFinite, raw.height > 0
            {
              let explicit = request.text.reduce(1) { $0 + ($1.isNewline ? 1 : 0) }
              let count = min(Double(max(1, request.lineLimit ?? Int.max)),
                max(Double(explicit), (raw.height / unit).rounded()))
              let size = CrossSwiftUIRuntime.Size(
                width: raw.width > 1 && (request.maxWidth.map { raw.width < $0 } ?? true)
                  ? raw.width - 1 : raw.width,
                height: line * count + request.lineSpacing * (count - 1))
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
        #if os(Linux) && !CROSS_SWIFTUI_HARMONY
          nativeRequest.tracking += wrapTracking(
            request.text, font: request.font, tracking: request.tracking, limit: request.lineLimit, runs: !request.runs.isEmpty)
        #endif
        var raw: CrossSwiftUIRuntime.Size
        var nativeLineCount: Int? = nil
        if !request.runs.isEmpty {
          let result = computeRunsSize(request)
          raw = result.size
          nativeLineCount = result.lineCount
        } else if let rawSize = calibrated.rawSize,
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
          let padding = linuxLabelPadding(
            request, fitted: fitted, tracking: calibrated.tracking)
          // Pango rounds the total height once, not once per line. Recover
          // actual breaks before applying desktop line height and spacing.
          if !environment.usesConfiguredIOS27Appearance, request.runs.isEmpty,
            request.desktopLineHeight != nil, let limit = request.maxWidth,
            limit.isFinite, limit > 0, request.lineLimit != 1,
            let unit = nativeLineHeight(fitted), raw.height > unit,
            let layout = linuxTextLayout(nativeRequest)
          {
            nativeLineCount = Int(layout.lineCount)
          }
        #elseif os(Windows)
          let face = request.font ?? .body
          // Keep WinUI's point of safety for compact all-letter text
          // where the small optical face has different side bearings.
          let small = face.size < 13 && face.weight == .regular
          let padding = usesWinUILabels && request.runs.isEmpty && request.desktopLineHeight != nil
            && !(small && request.text.allSatisfy(\.isLetter)) ? 1.0 : 0
        #else
          let padding = 0.0
        #endif
        // Shrinking a wrapped, capped label to the widest untrimmed
        // line causes an extra glyph to disappear on the second layout.
        if supportsTail, !request.runs.isEmpty, request.truncationMode == .tail,
          let limit = request.lineLimit, limit > 1,
          let width = request.maxWidth, width.isFinite, width > raw.width
        {
          var full = request
          full.lineLimit = nil
          if let metrics = measureTextRunsLayoutMetrics(full), metrics.lineCount > limit {
            raw.width = width
          }
        }
        // A constrained width may already exclude the native safety margin.
        if raw.width > padding, request.maxWidth.map({ raw.width < $0 }) ?? true {
          raw.width -= padding
        }
        #if os(Windows)
          // XAML can report the width of the longest *untrimmed* line.
          // Measuring the trimmed line again at that width loses another
          // glyph. Keep the proposal only when the line cap hides text.
          if usesWinUILabels, request.runs.isEmpty, request.truncationMode == .tail,
            let limit = request.lineLimit, limit > 1, request.desktopLineHeight != nil,
            let width = request.maxWidth, width.isFinite, width > raw.width,
            raw.width > 0, raw.height.isFinite,
            let unit = nativeLineHeight(fitted), unit.isFinite, unit > 0, raw.height > unit + 1
          {
            var full = nativeRequest
            full.lineLimit = nil
            let fullHeight = computeTextSize(full).height
            // Allow for independent rounding of the two TextBlock heights.
            if fullHeight.isFinite, fullHeight > raw.height + unit * 0.5 { raw.width = width }
          }
        #endif
        let measured: CrossSwiftUIRuntime.Size
        if request.desktopLineHeight == nil, let single = fallbackLine(request) {
          if let line = request.fallbackLineBox(for: raw, single: single) {
            measured = line
          } else {
            #if os(Windows)
              if usesWinUILabels,
                let multiline = Self.winUIMultilineFallbackLineBox(
                  request, measured: raw, single: single)
              {
                measured = multiline
              } else {
                measured = raw
              }
            #else
              measured = raw
            #endif
          }
        } else if let line = request.desktopLineHeight,
          let count = nativeLineCount, count >= 1,
          request.lineSpacing == 0,
          request.lineLimit.map({ count <= $0 }) ?? true
        {
          measured = CrossSwiftUIRuntime.Size(width: raw.width, height: line * Double(count))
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
        #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
          // GTK places editors at whole logical coordinates. Keep multi-line
          // bounds symmetric around the center without rounding each line.
          if !environment.usesConfiguredIOS27Appearance, height.isFinite, height > 0,
            let single = nativeLineHeight(request.font ?? .body), height > single
          {
            height = (height / 2).rounded(.up) * 2
          }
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
      runsLayoutCache.removeAll()
      fontMatchCache.removeAll()
      familyCapabilitiesCache.removeAll()
      featureSupportCache.removeAll()
      #if os(Windows)
        gdiFontMetricsCache.removeAll()
        titleGlyphs.removeAll()
        capitalAscents.removeAll()
        opticalFamilyAvailability.removeAll()
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        linuxFontVerticalMetrics.removeAll()
        linuxTextLayouts.removeAll()
        linuxVariableSystemFamilyResolved = false
        linuxVariableSystemFamily = nil
      #endif
      fallbackLines.removeAll()
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        advances.removeAll()
        labelSpacing.removeAll()
        boldRunSpacing.removeAll()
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
      guard let height = measureSingleLineNative(text: "Hgj", font: font, tracking: 0)?.height
      else { return nil }
      lineHeights.setValue(height, forKey: font)
      return height
    }

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      private func fallbackLine(_ request: TextMeasureRequest) -> CrossSwiftUIRuntime.Size? {
        guard request.fallbackLineHeight != nil else { return nil }
        let key = TextMeasureRequest(text: request.text, font: request.font)
        if let cached = fallbackLines.value(forKey: key) { return cached }
        guard let size = measureSingleLineNative(
          text: request.text, font: request.font ?? .body, tracking: 0)
        else { return nil }
        fallbackLines.setValue(size, forKey: key)
        return size
      }

      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        private struct LinuxFontVerticalMetrics {
          let ascent: Double
          let descent: Double

          var baselineOffsetFromCenter: Double {
            (ascent - descent) / 2
          }
        }

        private let linuxFontVerticalMetrics = TwoGenerationCache<Font, LinuxFontVerticalMetrics>(
          generationLimit: 64)

        private func fontVerticalMetrics(_ font: Font) -> LinuxFontVerticalMetrics? {
          if let cached = linuxFontVerticalMetrics.value(forKey: font) { return cached }
          guard let measureFont = nativeFontMetricsMeasurer else { return nil }
          let metrics = measureFont(.init(
            fontFamily: font.family.isEmpty ? nil : font.family,
            fontSize: Double(font.size), fontWeight: CInt(font.weight.value.rounded()),
            italic: font.isItalic))
          guard metrics.valid, metrics.ascent.isFinite, metrics.ascent > 0,
            metrics.descent.isFinite, metrics.descent >= 0
          else { return nil }
          let resolved = LinuxFontVerticalMetrics(
            ascent: metrics.ascent, descent: metrics.descent)
          linuxFontVerticalMetrics.setValue(resolved, forKey: font)
          return resolved
        }

        private func baselineOffsetFromCenter(_ font: Font) -> Double? {
          fontVerticalMetrics(font)?.baselineOffsetFromCenter
        }

        private func linuxFontAscent(_ font: Font) -> Double? {
          fontVerticalMetrics(font)?.ascent
        }

        private var supportsFixedHeight: Bool {
          backendFeatureSupport(.fixedLineHeight) == .native
        }
      #endif

      /// Resolves how much of GTK's 3pt Pango clipping cushion to trim for a
      /// fitted desktop label without shrinking positively tracked runs or
      /// dropping below the 1pt safety allowance.
      static func linuxLabelWidthTrim(
        fitTrim: Double,
        labelTrim: Double?,
        calibratedTracking: Double
      ) -> Double {
        let safeFit = (fitTrim.isFinite && fitTrim > 0) ? fitTrim : 0
        guard let labelTrim, labelTrim.isFinite, labelTrim >= 0 else { return safeFit }
        // When advance calibration did not widen glyphs via positive tracking,
        // avoid re-injecting right-side dead space beyond the face's fitted trim.
        return calibratedTracking > 0 ? labelTrim : max(safeFit, labelTrim)
      }

      /// Pure Linux GTK label frame adjustment calculator.
      ///
      /// When Pango fixed line-height is disabled (e.g. `lineLimit > 0` or
      /// `underline`/`strikethrough`), GTK4 sets `GTK_OVERFLOW_HIDDEN` on
      /// line-limited labels and `NativeApiFixed::snapshot` clips to the
      /// requested size. Aligning `yOffset` using actual font ascent (rather
      /// than symmetric `(natural - line) / 2` leading) prevents low-ascent
      /// faces like `Ubuntu Sans` 28pt bold from shifting upward, while
      /// expanding `heightExpansion` on unclipped transparent labels prevents
      /// bottom descenders (e.g. 24pt mixed-baseline or 17pt single-line text)
      /// from being clipped at `requestedFrame.height`.
      static func linuxLabelFrameAdjustment(
        props: NativeNodeProps,
        logicalHeight: Double,
        fixedLineHeight: Double,
        fallbackSingleHeight: Double? = nil,
        fallbackBaselineOffsetFromCenter: Double? = nil,
        fallbackFirstBaseline: Double? = nil,
        runsFirstBaseline: Double? = nil,
        runsNaturalHeight: Double? = nil,
        naturalLineHeight: Double? = nil,
        fontAscent: Double? = nil
      ) -> LabelFrameAdjustment {
        guard logicalHeight.isFinite, logicalHeight > 0,
          props.tracking == 0,
          props.lineSpacing.isFinite, props.lineSpacing >= 0
        else { return .zero }
        if fixedLineHeight.isFinite, fixedLineHeight > 0 { return .zero }

        let canExpandHeight = !props.clipped
          && (props.background?.opacity ?? 0) == 0
          && !(props.borderWidth.isFinite && props.borderWidth > 0
            && (props.borderColor?.opacity ?? 0) > 0)

        let request = TextMeasureRequest(
          text: props.text, runs: props.textRuns.map(TextMeasureRun.init), font: props.font,
          lineSpacing: props.lineSpacing)

        guard let line = request.desktopLineHeight else {
          guard request.fallbackLineHeight == logicalHeight,
            let singleHeight = fallbackSingleHeight,
            singleHeight.isFinite, singleHeight > 0
          else { return .zero }
          let overflow: Double
          if let baseline = fallbackFirstBaseline, baseline.isFinite, baseline > 0,
            let target = TextMeasureRequest.desktopBaseline(
              font: props.font, height: logicalHeight, last: false)
          {
            // The actual fallback font can have less ascent as well as more.
            overflow = baseline - target
          } else if let offset = fallbackBaselineOffsetFromCenter, offset.isFinite,
            let target = TextMeasureRequest.desktopBaseline(
              font: props.font, height: logicalHeight, last: false)
          {
            overflow = max(0, (singleHeight / 2 + offset).rounded(.down) - target)
          } else {
            overflow = max(0, ((singleHeight - logicalHeight) / 2).rounded())
          }
          let expansion = canExpandHeight
            ? max(0, singleHeight.rounded(.up) - logicalHeight)
            : 0
          if overflow == 0 && expansion == 0 { return .zero }
          return LabelFrameAdjustment(yOffset: -overflow, heightExpansion: expansion)
        }

        guard logicalHeight >= line else { return .zero }
        let step = line + props.lineSpacing
        guard step > 0 else { return .zero }
        let rawLines = (logicalHeight + props.lineSpacing) / step
        let roundedLines = rawLines.rounded()
        guard rawLines.isFinite, roundedLines >= 1, abs(rawLines - roundedLines) <= 1e-6 else {
          return .zero
        }
        if let limit = props.lineLimit, limit > 0, roundedLines > Double(limit) {
          return .zero
        }

        if !props.textRuns.isEmpty,
          let firstBaseline = runsFirstBaseline,
          firstBaseline.isFinite, firstBaseline > 0,
          let target = TextMeasureRequest.desktopBaseline(
            font: props.font, height: line, last: false)
        {
          // GTK allocates the label in whole logical coordinates. Round once
          // to the nearest baseline so a fractional ascent is not lost.
          let overflow = max(0, (firstBaseline - target).rounded())
          let expansion: Double
          if canExpandHeight, let runsHeight = runsNaturalHeight,
            runsHeight.isFinite, runsHeight > logicalHeight
          {
            expansion = max(0, runsHeight.rounded(.up) - logicalHeight)
          } else if canExpandHeight, let natural = naturalLineHeight,
            natural.isFinite, natural > line
          {
            expansion = max(0, (natural - line).rounded(.up))
          } else {
            expansion = 0
          }
          if overflow == 0 && expansion == 0 { return .zero }
          return LabelFrameAdjustment(yOffset: -overflow, heightExpansion: expansion)
        }

        let overflow: Double
        if let ascent = fontAscent, ascent.isFinite, ascent > 0,
          let target = TextMeasureRequest.desktopBaseline(
            font: props.font, height: line, last: false)
        {
          // GTK allocates whole logical points. Round additional leading
          // outwards once a full point overflows. Keep subpoint adjustments
          // fractional until the frame origin is snapped.
          let excess = max(0, ascent - target)
          overflow = excess >= 1 ? excess.rounded(.up) : excess
        } else if let natural = naturalLineHeight, natural.isFinite {
          overflow = max(0, ((natural - line) / 2).rounded())
        } else {
          overflow = 0
        }

        // Single-line labels need the full natural line height (`ceil(natural)`).
        // Multi-line labels with `fixedLineHeight == 0` use negative `labelLineSpacing`
        // (`line + lineSpacing - natural`), so lines 1...(N-1) advance by `line + lineSpacing`
        // and only the last line extends by `natural - line` past `logicalHeight`.
        let expansion: Double
        if canExpandHeight, let natural = naturalLineHeight, natural.isFinite, natural > line {
          expansion = max(0, (natural - line).rounded(.up))
        } else {
          expansion = 0
        }

        if overflow == 0 && expansion == 0 { return .zero }
        return LabelFrameAdjustment(yOffset: -overflow, heightExpansion: expansion)
      }

      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        // GTK reserves 3 pt to protect trailing ink. Integral upright advances
        // can use the full width. For fractional fits leave a point for rounding.
        private func linuxLabelPadding(
          _ request: TextMeasureRequest, fitted: Font, tracking: Double
        ) -> Double {
          let face = request.font ?? .body
          guard !environment.usesConfiguredIOS27Appearance,
            request.runs.isEmpty || environment.drawsDesktopControls,
            face.family == Font.body.family
              || face.family == Font.system(size: face.size, design: .monospaced).family
          else { return 0 }
          // Only the trailing run can overhang the right edge. Counting
          // interior italic spans shifts the entire centered label.
          if face.isItalic || request.runs.last?.font?.isItalic == true { return 0 }
          let hardBreak = request.text.utf8.contains(10) || request.text.utf8.contains(13)
            || request.runs.contains { $0.text.utf8.contains(10) || $0.text.utf8.contains(13) }
          if request.tracking > 0 || (hardBreak && tracking > 0) { return 0 }
          if request.tracking == 0, request.runs.isEmpty, request.desktopLineHeight != nil,
            fitted.size.rounded() == fitted.size, fitted.weight == .regular
          {
            return 3
          }
          // Keep room for spacing on a mixed-script hard line. The
          // single-line GTK clipping allowance is otherwise fully trimmed.
          if request.tracking == 0, hardBreak, request.runs.isEmpty,
            TextMeasureRequest.DesktopTextAdvances.mixedParagraphAdvance(request.text, face: face) != nil
          { return 1 }
          if tracking == 0, hardBreak || face.weight == .medium { return 3 }
          let key = TextMetricKey(text: request.text, font: face)
          let trim = request.tracking == 0 ? labelSpacing.value(forKey: key)?.trim : nil
          return Self.linuxLabelWidthTrim(
            fitTrim: 2, labelTrim: tracking > 0 ? nil : trim, calibratedTracking: tracking)
        }

        private let linuxTextLayouts = TwoGenerationCache<TextMeasureRequest, NativeAPI.TextLayoutMetrics>(
          generationLimit: 512)

        private func linuxTextLayout(_ request: TextMeasureRequest) -> NativeAPI.TextLayoutMetrics? {
          if let cached = linuxTextLayouts.value(forKey: request) { return cached }
          guard !request.text.isEmpty, request.runs.isEmpty, let measure = nativeTextLayoutMeasurer
          else { return nil }
          let metrics = measure(request.text, makeTextLayoutOptions(for: request))
          guard Self.isValidTextLayoutMetrics(
            metrics, expectedBackend: expectedTextBackend, isEmpty: false), metrics.lineCount > 0
          else { return nil }
          linuxTextLayouts.setValue(metrics, forKey: request)
          return metrics
        }

        func linuxLabelFrameAdjustment(
          _ props: NativeNodeProps,
          height: Double,
          width: Double? = nil
        ) -> LabelFrameAdjustment {
          let fixedHeight = labelLineHeight(props)
          guard height.isFinite, height > 0, fixedHeight == 0,
            props.tracking == 0, props.lineSpacing.isFinite, props.lineSpacing >= 0
          else { return .zero }

          let request = TextMeasureRequest(
            text: props.text, runs: props.textRuns.map(TextMeasureRun.init), font: props.font,
            maxWidth: props.textRuns.isEmpty ? nil : width,
            lineLimit: props.lineLimit, lineSpacing: props.lineSpacing, truncationMode: props.truncationMode)

          if request.desktopLineHeight == nil {
            guard let line = request.fallbackLineHeight, let single = fallbackLine(request)
            else { return .zero }
            if height > line, height > single.height, let width, width.isFinite, width > 0 {
              var constrained = request
              constrained.maxWidth = width
              guard let layout = linuxTextLayout(constrained), layout.lineCount > 1,
                abs(height - layout.size.height) <= 1, layout.firstBaseline > 0,
                let target = TextMeasureRequest.desktopBaseline(font: props.font, height: line, last: false)
              else { return .zero }
              return .init(yOffset: -(layout.firstBaseline - target).rounded(), heightExpansion: 0)
            }
            guard height == line else { return .zero }
            let layout = linuxTextLayout(request)
            return Self.linuxLabelFrameAdjustment(
              props: props,
              logicalHeight: height,
              fixedLineHeight: 0,
              fallbackSingleHeight: single.height,
              fallbackBaselineOffsetFromCenter: baselineOffsetFromCenter(props.font ?? .body),
              fallbackFirstBaseline: layout?.lineCount == 1 ? layout?.firstBaseline : nil
            )
          }

          let runsMetrics = props.textRuns.isEmpty ? nil : measureTextRunsLayoutMetrics(request)
          let face = displayFont(
            text: props.text, font: props.font, tracking: 0, hasRuns: !props.textRuns.isEmpty)
          let natural = nativeLineHeight(face)
          let ascent = props.textRuns.isEmpty ? linuxFontAscent(face) : nil
          return Self.linuxLabelFrameAdjustment(
            props: props,
            logicalHeight: height,
            fixedLineHeight: 0,
            runsFirstBaseline: runsMetrics?.firstBaseline,
            runsNaturalHeight: runsMetrics?.size.height,
            naturalLineHeight: natural,
            fontAscent: ascent
          )
        }
      #endif

      func labelLineHeight(_ props: NativeNodeProps) -> Double {
        #if os(Windows)
          if props.textRuns.isEmpty, props.tracking.isFinite,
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
        titleSnap: Double = 0,
        width: Double? = nil
      ) -> Double {
        #if os(Linux) && !CROSS_SWIFTUI_HARMONY
          return -linuxLabelFrameAdjustment(props, height: height, width: width).yOffset
        #else
          // Plain WinUI3 Latin labels with explicit tracking still measure with
          // `desktopLineHeight` and resolve optical variable faces, so they need
          // the matching variable-face baseline compensation.
          let allowTrackedWinUI =
            usesWinUILabels && props.textRuns.isEmpty && props.tracking.isFinite
          guard height > 0, props.tracking == 0 || allowTrackedWinUI, props.lineSpacing >= 0 else {
            return 0
          }
          let request = TextMeasureRequest(
            text: props.text, runs: props.textRuns.map(TextMeasureRun.init), font: props.font,
            lineSpacing: props.lineSpacing, tracking: props.tracking)
          let lineHeight = request.desktopLineHeight ?? winUIParagraphLine(request)
          guard let line = lineHeight else {
            guard let fallback = request.fallbackLineHeight, let single = fallbackLine(request)
            else {
              return 0
            }
            if height == fallback {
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
              return max(0, ((single.height - height) / 2).rounded())
            }
            if usesWinUILabels,
              Self.winUIMultilineFallbackLineCount(
                fallbackLineHeight: fallback, height: height, lineLimit: props.lineLimit) != nil,
              single.height.isFinite, single.height > fallback,
              Self.winUIIsWrappedFallbackWidth(singleWidth: single.width, logicalWidth: width)
            {
              return max(0, ((single.height - fallback) / 2).rounded())
            }
            return 0
          }
          guard height >= line else { return 0 }
          let lines = (height + props.lineSpacing) / (line + props.lineSpacing)
          guard lines.isFinite, lines.rounded() == lines else { return 0 }
          if !props.textRuns.isEmpty,
            let runsMetrics = measureTextRunsLayoutMetrics(request),
            runsMetrics.firstBaseline > 0,
            let target = TextMeasureRequest.desktopBaseline(
              font: props.font, height: line, last: false)
          {
            if usesWinUILabels {
              return runsMetrics.firstBaseline - target
            }
          }
          // Explicit line stacking changes the baseline distance, not
          // the first ascent. Center only the natural leading once.
          let face = displayFont(
            text: props.text, font: props.font, tracking: props.tracking,
            hasRuns: !props.textRuns.isEmpty)
          guard let natural = nativeLineHeight(face), natural.isFinite else { return 0 }
          let leading = max(0, ((natural - line) / 2).rounded())
          if usesWinUILabels, props.textRuns.isEmpty {
            // The variable faces already include their own leading in
            // the first baseline. Keep it stable across text changes.
            if face.family == "Segoe UI Variable Small"
              || face.family == "Segoe UI Variable Display"
            {
              // At 20 pt and above, Segoe UI Variable's 0.9*size firstBaseline falls
              // at least a full point above SwiftUI's (size - 1) baseline, so large
              // display faces sit one raster row high without compensation.
              if face.size >= 20 { return Self.winUIDisplayBaselineRowOffset(scale: rasterScale) }
              let preserveBaseline =
                isButtonTitle || isControlTitle || props.isMixedSizeBaselineText
              let logicalFont = props.font ?? .body
              let offset = Self.winUIVariableLabelBaselineOffset(
                size: Double(face.size),
                weight: logicalFont.weight,
                isItalic: face.isItalic,
                lines: lines,
                preserveBaseline: preserveBaseline,
                composedTextRole: props.composedTextRole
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
          return leading
        #endif
      }

      #if os(Windows)
        static func winUIDisplayBaselineRowOffset(scale: Double) -> Double {
          let effectiveScale = (scale.isFinite && scale > 0) ? scale : 1.0
          return -1.0 / max(1.0, effectiveScale)
        }

        static func winUIMultilineFallbackLineCount(
          fallbackLineHeight: Double,
          height: Double,
          lineLimit: Int?
        ) -> Int? {
          guard fallbackLineHeight.isFinite, fallbackLineHeight > 0,
            height.isFinite, height > fallbackLineHeight
          else { return nil }
          let rawLines = height / fallbackLineHeight
          let rounded = rawLines.rounded()
          guard rawLines.isFinite, rounded >= 2, abs(rawLines - rounded) <= 1e-6 else {
            return nil
          }
          guard let count = Int(exactly: rounded) else { return nil }
          if let limit = lineLimit, limit > 0, count > limit {
            return nil
          }
          return count
        }

        static func winUIIsWrappedFallbackWidth(
          singleWidth: Double,
          logicalWidth: Double?
        ) -> Bool {
          guard singleWidth.isFinite, singleWidth > 0 else { return false }
          guard let logicalWidth, logicalWidth.isFinite, logicalWidth > 0 else { return true }
          return singleWidth > logicalWidth
        }

        static func winUIMultilineFallbackLineBox(
          _ request: TextMeasureRequest,
          measured: CrossSwiftUIRuntime.Size,
          single: CrossSwiftUIRuntime.Size
        ) -> CrossSwiftUIRuntime.Size? {
          guard let line = request.fallbackLineHeight,
            single.width.isFinite, single.width > 0,
            single.height.isFinite, single.height > line,
            measured.width.isFinite, measured.width > 0,
            measured.height.isFinite, measured.height > single.height,
            let maxWidth = request.maxWidth, maxWidth.isFinite, maxWidth > 0,
            single.width > maxWidth
          else { return nil }
          let lines = (measured.height / single.height).rounded()
          guard lines >= 2,
            request.lineLimit.map({ lines <= Double($0) }) ?? true,
            abs(measured.height - lines * single.height) <= lines
          else { return nil }
          return CrossSwiftUIRuntime.Size(width: measured.width, height: line * lines)
        }

        /// Extra native height needed for wrapped multi-line WinUI3 fallback-script
        /// labels whose logical height was normalized to `fallbackLineHeight * lines`,
        /// ensuring native composite CJK/emoji lines are not clipped by the shorter
        /// SwiftUI logical box.
        func winUILabelHeightExpansion(
          _ props: NativeNodeProps,
          height: Double,
          width: Double? = nil
        ) -> Double {
          guard usesWinUILabels,
            height.isFinite, height > 0,
            props.textRuns.isEmpty, props.tracking == 0, props.lineSpacing == 0,
            (props.background?.opacity ?? 0) == 0
          else { return 0 }
          let request = TextMeasureRequest(
            text: props.text, font: props.font, lineLimit: props.lineLimit,
            lineSpacing: props.lineSpacing, tracking: props.tracking)
          guard request.desktopLineHeight == nil,
            let fallback = request.fallbackLineHeight,
            let lines = Self.winUIMultilineFallbackLineCount(
              fallbackLineHeight: fallback, height: height, lineLimit: props.lineLimit),
            let single = fallbackLine(request),
            single.height.isFinite, single.height > fallback,
            Self.winUIIsWrappedFallbackWidth(singleWidth: single.width, logicalWidth: width)
          else { return 0 }
          return max(0, Double(lines) * single.height - height)
        }
      #endif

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

        private struct TitleInkKey: Hashable {
          let face: Font
          let text: String
        }

        private let titleGlyphs = TwoGenerationCache<TitleInkKey, Bool>(generationLimit: 256)
        private let capitalAscents = TwoGenerationCache<Font, Double>(generationLimit: 16)

        // Measure the shaped title on its actual backend. A large em keeps small
        // overshoots distinct from descenders without drawing a second label.
        private func needsOpticalButtonShift(_ text: String, face: Font) -> Bool {
          guard !text.isEmpty, text.utf8.allSatisfy({ (32...126).contains($0) }) else { return false }
          let key = TitleInkKey(face: face, text: text)
          if let cached = titleGlyphs.value(forKey: key) { return cached }
          let em = 128.0
          let options = NativeAPI.TextMeasureOptions(
            fontFamily: face.family.isEmpty ? nil : face.family,
            fontSize: em, fontWeight: CInt(face.weight.value.rounded()), italic: face.isItalic,
            maxWidth: 0, lineLimit: 1, lineSpacing: 0, tracking: 0, truncationMode: .tail)
          func ink(_ sample: String) -> (ascent: Double, descent: Double)? {
            let metrics = NativeAPI.View.measureTextMetrics(sample, options: options)
            guard metrics.valid, metrics.backend == .winUi3, metrics.hasInk,
              metrics.inkSource == .nativeGlyphBounds, metrics.firstBaseline > 0
            else { return nil }
            let ascent = metrics.firstBaseline - metrics.inkBounds.y
            return (ascent, metrics.inkBounds.height - ascent)
          }
          guard let title = ink(text) else { return false }
          let cap: Double
          if let cached = capitalAscents.value(forKey: face) {
            cap = cached
          } else {
            guard let sample = ink("ABCDEFGHIJKLMNOPQRSTUVWXYZ"), sample.ascent > 0 else { return false }
            cap = sample.ascent
            capitalAscents.setValue(cap, forKey: face)
          }
          let shift = title.descent < em / 10 && title.ascent.rounded() > cap.rounded()
          titleGlyphs.setValue(shift, forKey: key)
          return shift
        }

        // UIParity single-line measurements. At 15 pt the SwiftUI line
        // box grows by two points before the display range starts at 16.
        static func winUIVariableBaselineOffset(size: Double) -> Double {
          guard size >= 11 && size < 16 else { return 0 }
          // The compact control font needs less leading than body text.
          if size < 12 { return -0.5 }
          return size < 15 ? -0.8 : -1.25
        }

        // Standalone 12 pt regular single-line text uses -0.4 to align with
        // macOS without shifting controls. Composed text roles opt into their
        // pair/hierarchy offsets: LabeledContent leading label shifts one
        // physical pixel down (-1.2) to match its trailing value (-0.8) on
        // 150% WinUI 3, and hierarchical VStack descriptions use -0.8.
        static func winUIVariableLabelBaselineOffset(
          size: Double,
          weight: Font.Weight,
          isItalic: Bool,
          lines: Double,
          preserveBaseline: Bool,
          composedTextRole: ComposedTextRole = .none
        ) -> Double {
          let base = winUIVariableBaselineOffset(size: size)
          guard lines == 1, !isItalic, weight == .regular, size >= 12, size < 13 else {
            return base
          }
          if preserveBaseline {
            return base
          }
          switch composedTextRole {
          case .none:
            return -0.4
          case .labeledContentLabel:
            return -1.2
          case .labeledContentValue, .hierarchicalDescription:
            return base
          }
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
          let measured = measureGDIFontMetrics(font: font, scale: scale)
            ?? measureFallbackFontMetrics(font: font)
          guard let measured, measured.isValid else { return nil }
          gdiFontMetricsCache.setValue(measured, forKey: key)
          return measured
        }

        private func measureGDIFontMetrics(font: Font, scale: Double) -> GDIFontMetrics? {
          guard let measureLayout = nativeTextLayoutMeasurer else { return nil }
          let layout = measureLayout(
            "Hg",
            .init(
              fontFamily: font.family.isEmpty ? nil : font.family,
              fontSize: Double(font.size), fontWeight: CInt(font.weight.value.rounded()),
              italic: font.isItalic, maxWidth: 0, lineLimit: 1, lineHeight: 0, lineSpacing: 0,
              tracking: 0, scaleFactor: scale, textAlignment: .start))
          guard layout.valid, layout.backend == .native, layout.lineCount == 1,
            layout.firstBaseline.isFinite, layout.firstBaseline > 0,
            layout.size.height.isFinite, layout.size.height >= layout.firstBaseline
          else { return nil }
          return GDIFontMetrics(
            ascent: layout.firstBaseline, descent: layout.size.height - layout.firstBaseline)
        }

        private func measureFallbackFontMetrics(font: Font) -> GDIFontMetrics? {
          guard let measureFont = nativeFontMetricsMeasurer else { return nil }
          let metrics = measureFont(.init(
            fontFamily: font.family.isEmpty ? nil : font.family,
            fontSize: Double(font.size),
            fontWeight: CInt(font.weight.value.rounded()),
            italic: font.isItalic
          ))
          guard metrics.valid,
            metrics.ascent.isFinite, metrics.ascent > 0,
            metrics.descent.isFinite, metrics.descent >= 0
          else { return nil }
          let leading = (metrics.leading.isFinite && metrics.leading >= 0) ? metrics.leading : 0
          return GDIFontMetrics(
            ascent: metrics.ascent, descent: metrics.descent, externalLeading: leading)
        }
      #endif
    #endif

    // Resolve each logical font once, before measuring or drawing it.
    func resolvedLabelFont(_ font: Font, text: String? = nil) -> Font {
      #if os(Windows)
        guard usesWinUILabels,
          font.family.isEmpty || font.family == Font.body.family || font.family == "system-ui"
        else { return font }
        if backendFeatureSupport(.fontWeightResolution) == .unavailable {
          return font
        }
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
        if nativeFontMatcherSupported() {
          let familyAvailable: Bool
          if let cached = opticalFamilyAvailability[target.family] {
            familyAvailable = cached
          } else if let match = resolveNativeFont(resolved) {
            let available = !match.isFamilyFallback
            opticalFamilyAvailability[target.family] = available
            familyAvailable = available
          } else {
            familyAvailable = true
          }
          guard familyAvailable else { return font }
          if let text, !text.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
            let textMatch = resolveNativeFont(resolved, sampleText: text),
            textMatch.isGlyphFallback
          {
            return font
          }
        }
        return resolved
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        guard font.family.isEmpty || font.family == Font.body.family || font.family == "system-ui"
        else { return font }
        // macOS-style desktop only: leave mobile appearance intact.
        guard !environment.usesConfiguredIOS27Appearance else { return font }
        // Keep the system composite family for fallback scripts and mixed text.
        if let text, !TextMeasureRequest.usesDesktopMetrics(text) { return font }
        guard backendFeatureSupport(.fontWeightResolution) != .unavailable else { return font }

        // Opt into an installed variable sans family (e.g. Ubuntu Sans 100...800)
        // only when the default system family has collapsed weights.
        if let variable = resolvedLinuxVariableSystemFamily() {
          // Preserve the desktop's regular face and its calibrated wrap widths.
          if font.weight == .regular { return font }
          if variable.remapHeavyBlackOnly, font.weight != .heavy, font.weight != .black {
            return font
          }
          var resolved = font
          if let pair = variable.opticalPair, font.weight == .heavy || font.weight == .black {
            resolved.family = font.weight == .heavy ? pair.heavy : pair.black
            // Preserve the requested Heavy (800) / Black (900) weight so the
            // native backend resolves Bold truthfully today and can apply real
            // emboldening when supported.
            resolved.weight = font.weight
          } else {
            resolved.family = variable.family
            resolved.weight = variable.mappedWeight(for: font.weight)
          }
          if let text, !text.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
            let textMatch = resolveNativeFont(resolved, sampleText: text),
            textMatch.isGlyphFallback
          {
            return font
          }
          return resolved
        }

        // Promote collapsed discrete `.medium` (500 -> <=400) to `.semibold`
        // only when native Pango FontManager resolution proves the active
        // family is non-variable and has a distinct heavier non-synthetic face.
        guard font.weight == .medium,
          let match = resolveNativeFont(font),
          !match.isVariableFont,
          match.isWeightApproximated,
          match.resolvedWeight <= 400
        else { return font }
        let heavier = font.weight(.semibold)
        guard let heavierMatch = resolveNativeFont(heavier),
          !heavierMatch.isSyntheticBold,
          heavierMatch.resolvedWeight > match.resolvedWeight
        else { return font }
        return heavier
      #else
        return font
      #endif
    }

    // Use the same fitted face for label drawing and wrap decisions.
    func displayFont(text: String, font: Font?, tracking: Double, hasRuns: Bool) -> Font {
      let face = font ?? .body
      #if os(Windows)
        if !hasRuns, tracking.isFinite, winUIParagraphLine(.init(text: text, font: font)) != nil {
          return resolvedLabelFont(face)
        }
        return resolvedLabelFont(face, text: text)
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        guard !hasRuns, tracking == 0, TextMeasureRequest.usesDesktopMetrics(text),
          !MobileTextAdvances.supports(text, font: face, environment: environment)
        else { return resolvedLabelFont(face, text: text) }
        if !text.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
          !environment.usesConfiguredIOS27Appearance,
          resolvedLabelFont(face) != face,
          resolvedLabelFont(face, text: text) == face
        {
          return face
        }
        let prose = TextMeasureRequest.isDesktopParagraph(text, font: face)
        if let cached = prose ? paragraphFonts[face] : fittedFonts[face]?.font {
          return resolvedLabelFont(cached, text: text)
        }
        let samples = prose ? TextMeasureRequest.paragraphSamples : TextMeasureRequest.desktopWidthSamples
        func width(_ candidate: Font) -> Double? {
          var sum = 0.0
          for sample in samples {
            guard let size = measureSingleLineNative(
              text: sample, font: resolvedLabelFont(candidate, text: sample), tracking: 0)
            else { return nil }
            sum += size.width
          }
          return sum
        }
        if prose {
          let result = TextMeasureRequest.fittedParagraphFont(face, width: width)
          if paragraphFonts.count >= 64 { paragraphFonts.removeAll(keepingCapacity: true) }
          paragraphFonts[face] = result
          return resolvedLabelFont(result, text: text)
        }
        let result = TextMeasureRequest.fittedSystemFont(face, removablePadding: 2, width: width)
        if fittedFonts.count >= 64 { fittedFonts.removeAll(keepingCapacity: true) }
        fittedFonts[face] = result
        return resolvedLabelFont(result.font, text: text)
      #else
        return face
      #endif
    }

    // Use identical tracking for native layout and drawing. Preserve explicit
    // tracking, rich text, fallback scripts and custom typefaces.
    func desktopTracking(text: String, font: Font?, tracking: Double, hasRuns: Bool) -> Double {
      desktopTrackingWithRaw(text: text, font: font, fittedFont: nil, tracking: tracking, hasRuns: hasRuns).tracking
    }

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      // Preserve explicit kerning and compensate only when the host's widest
      // line is narrower. Tracking affects every glyph on WinUI and only
      // the gaps between glyphs on Pango.
      private func hardBreakTracking(
        _ text: String, face: Font, fitted: Font, tracking: Double = 0
      ) -> Double? {
        #if os(Windows)
          guard usesWinUILabels, tracking == 0 || text.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        #else
          guard !environment.usesConfiguredIOS27Appearance else { return nil }
        #endif
        let key = TextMetricKey(text: text, font: face)
        if let cached = labelSpacing.value(forKey: key) { return cached.tracking }
        typealias Advances = TextMeasureRequest.DesktopTextAdvances
        #if os(Windows)
          let target = Advances.widestLine(text, face: face)
            ?? Advances.mixedParagraphAdvance(text, face: face)
        #else
          let target = Advances.widestLine(text, face: face)
        #endif
        guard let line = target else { return nil }
        let raw = computeTextSize(.init(text: text, font: fitted))
        #if os(Windows)
          let advance = raw.width - 1
          let gaps = line.count
        #else
          let advance = raw.width - 3
          let gaps = line.count - 1
        #endif
        guard advance.isFinite, advance > 0 else { return nil }
        let delta = (line.width - advance) / Double(gaps)
        let limit = text.utf8.allSatisfy { $0 < 128 } ? 0.08 : 0.04
        let correction = delta > 0.1 ? min(delta, Double(face.size) * limit) : 0
        labelSpacing.setValue(.init(tracking: correction, trim: 0, rawSize: raw), forKey: key)
        return correction
      }
    #endif

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      // A short, wrapping label has a single-line spacing estimate that
      // includes the GTK clipping margin. Spread that margin over its gaps.
      // Long paragraphs have an independent calibration.
      private func wrapTracking(
        _ text: String, font: Font?, tracking: Double, limit: Int?, runs: Bool
      ) -> Double {
        guard !environment.usesConfiguredIOS27Appearance, tracking == 0, !runs,
          (font ?? .body).family == Font.body.family,
          let limit, limit > 1, text.contains(" "), TextMeasureRequest.usesDesktopMetrics(text),
          text.utf8.count <= TextMeasureRequest.desktopSample.utf8.count
        else { return 0 }
        return min(0.08, 3 / Double(max(1, text.utf8.count - 1)))
      }
    #endif

    // Keep the native line separators in their original runs. An empty
    // paragraph has no glyph advances but still consumes a line box.
    static func hardLines(_ text: String) -> [String] {
      var start = text.startIndex
      var result: [String] = []
      for i in text.indices where text[i].isNewline {
        let end = text.index(after: i)
        result.append(String(text[start..<end]))
        start = end
      }
      if start != text.endIndex { result.append(String(text[start...])) }
      return result
    }

    func usesHardLineRuns(_ props: NativeNodeProps) -> Bool {
      #if os(Windows)
        guard usesWinUILabels else { return false }
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        guard !environment.usesConfiguredIOS27Appearance else { return false }
      #endif
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        let face = props.font ?? .body
        guard props.textRuns.isEmpty, props.lineLimit != 1, props.tracking == 0,
          props.text.utf8.count <= 256, props.text.utf8.contains(10),
          props.lineSpacing.isFinite, props.lineSpacing >= 0,
          face.weight == .regular, !face.isItalic, face.family == Font.body.family,
          (11...16).contains(face.size) else { return false }
        typealias Widths = TextMeasureRequest.DesktopTextAdvances
        return Widths.widestLine(props.text, face: face) != nil
          || Widths.mixedParagraphAdvance(props.text, face: face) != nil
      #else
        return false
      #endif
    }

    func trackingForLine(_ text: String, face: Font, paragraph: String) -> Double {
      let content = text.last?.isNewline == true ? text.dropLast() : Substring(text)
      let literal = String(content.last == "…" ? content.dropLast() : content)
      let base = desktopTracking(text: paragraph, font: face, tracking: 0, hasRuns: false)
      #if os(Windows)
        let ascii = literal.utf8.allSatisfy { $0 < 128 }
        if paragraph.utf8.allSatisfy({ $0 < 128 }) {
          let fitted = resolvedLabelFont(face)
          return hardBreakTracking(literal + "\n", face: face, fitted: fitted) ?? base
        }
        if ascii, let value = hardBreakTracking(literal + "\n", face: face, fitted: face) {
          return min(Double(face.size) * 0.04, value)
        }
        return base
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        guard let target = TextMeasureRequest.DesktopTextAdvances.lineAdvance(content, face: face),
          let raw = measureSingleLineNative(text: literal, font: face, tracking: 0)
        else { return base }
        let delta = target.width - (raw.width - Self.gtkRunMargin)
        let size = Double(face.size)
        if !target.asciiOnly {
          return delta > 0.75 ? min(delta / Double(target.gaps), size * 0.010) : 0
        }
        // Pango rounds the native width up. Subtract only the excess
        // beyond the half-point rounding midpoint, capped at 4% of an em.
        // Never expand a short line more than the paragraph fit allows.
        if delta < -0.75 { return max((delta + 0.5) / Double(target.gaps), -size * 0.04) }
        return delta > 0.75 ? min(delta / Double(target.gaps), base) : 0
      #else
        return base
      #endif
    }

    #if os(Windows)
      /// Compensates WinUI3 synthetic-oblique left bearing shift on leading-aligned
      /// multiline rich text whose hard-broken line begins with a regular system italic run.
      func winUILabelXOffset(_ props: NativeNodeProps) -> Double {
        guard usesWinUILabels,
          props.textAlignment == .leading, props.lineLimit != 1,
          !props.textRuns.isEmpty, props.textRuns.allSatisfy({ $0.tracking == 0 }),
          props.tracking == 0
        else { return 0 }
        let base = props.font ?? .body
        guard props.textRuns.contains(where: { $0.text.contains(where: \.isNewline) }) else {
          return 0
        }
        for (index, run) in props.textRuns.enumerated() {
          let startsLine = index == 0 || props.textRuns[index - 1].text.last?.isNewline == true
          guard startsLine else { continue }
          let face = run.font ?? base
          guard face.isItalic, face.weight == .regular,
            face.family == Font.body.family, (11...16).contains(face.size)
          else { continue }
          let line = run.text.last?.isNewline == true ? run.text.dropLast() : Substring(run.text)
          let endsLine = index == props.textRuns.count - 1 || run.text.last?.isNewline == true
            || props.textRuns[index + 1].text.first?.isNewline == true
          if endsLine, TextMeasureRequest.usesDesktopMetrics(String(line)) {
            return -Double(face.size) * 0.05
          }
        }
        return 0
      }
    #endif

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      private func usesDesktopBodySpacing(_ props: NativeNodeProps) -> Bool {
        #if os(Windows)
          guard usesWinUILabels else { return false }
        #else
          guard !environment.usesConfiguredIOS27Appearance else { return false }
        #endif
        let face = props.font ?? .body
        return props.textRuns.isEmpty
          && props.tracking.isFinite && face.weight == .regular && !face.isItalic
          && (11...16).contains(face.size)
      }

      func usesParagraphSpacing(_ props: NativeNodeProps) -> Bool {
        let face = props.font ?? .body
        return props.lineLimit != 1 && props.tracking == 0 && props.text.utf8.count <= 256
          && face.family == Font.body.family
          && usesDesktopBodySpacing(props)
          && TextMeasureRequest.isDesktopParagraph(props.text, font: face)
          && props.text.utf8.allSatisfy { (32...126).contains($0) }
      }
    #endif

    #if os(Windows)
      // DirectWrite applies character spacing after the last glyph. Keep
      // terminal bearing compensation local to the last word so earlier
      // lines retain their wrap opportunities. Leave native trimming alone.
      func winUIWrappedRuns(_ props: NativeNodeProps, width: Double?) -> [(String, Double)]? {
        guard props.lineLimit == nil, usesParagraphSpacing(props),
          !props.underline, !props.strikethrough,
          let width, width.isFinite, width > 0,
          let space = props.text.lastIndex(of: " "), space != props.text.startIndex,
          props.text.last != " "
        else { return nil }
        let face = props.font ?? .body
        guard measureText(.init(text: props.text, font: face, lineLimit: 1)).width > width
        else { return nil }
        let em = Double(face.size)
        let base = desktopTracking(text: props.text, font: face, tracking: 0, hasRuns: false)
        let word = String(props.text[props.text.index(after: space)...])
        let endSpacing = min(em * 0.009, 0.6 / Double(word.utf8.count))
        return [(String(props.text[...space]), base - em * 0.006),
          (word, base - em * 0.006 - endSpacing)]
      }
    #endif

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      // Pango fills the allocation at a leading/interior ellipsis. Reserve
      // the clipping cushion at the trailing edge and recover the space in
      // the visible glyph gaps so the ellipsis keeps its neighbouring glyph.
      func linuxEllipsisInset(_ props: NativeNodeProps, width: Double?) -> Double {
        let face = props.font ?? .body
        guard props.lineLimit == 1, props.truncationMode != .tail,
          props.textAlignment == .leading, props.tracking == 0,
          usesDesktopBodySpacing(props), face.family == Font.body.family,
          props.text.contains(" "), TextMeasureRequest.usesDesktopMetrics(props.text),
          let width, width.isFinite, width > Double(face.size) * 2,
          measureText(.init(text: props.text, font: face, lineLimit: 1)).width > width
        else { return 0 }
        return Self.gtkRunMargin - 1
      }
    #endif

    func labelTracking(_ props: NativeNodeProps, width: Double?) -> Double {
      let value = desktopTracking(
        text: props.text, font: props.font, tracking: props.tracking, hasRuns: !props.textRuns.isEmpty)
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        if usesDesktopBodySpacing(props), props.lineLimit != 1,
          props.text.utf8.contains(10), props.text.utf8.count <= 256,
          props.text.utf8.allSatisfy({ $0 == 10 || $0 == 13 || (32...126).contains($0) })
        {
          // Explicit tracking and fixed-pitch lines bypass per-line runs.
          // Adjust only the host's residual ink spacing, retaining user tracking.
          let face = props.font ?? .body
          let adjustment = Double(face.size) * 0.006
          if face.family == Font.body.family, props.tracking != 0 {
            return value - adjustment
          }
          #if os(Windows)
            if face.family == Font.system(size: face.size, design: .monospaced).family,
              props.tracking == 0
            {
              return value + adjustment
            }
          #endif
        }
      #endif
      #if os(Windows)
        // WinUI includes trailing character spacing at the ellipsis boundary.
        // Only tighten the final fit when a single line really overflows.
        let face = props.font ?? .body
        if let limit = props.lineLimit, limit > 1, usesParagraphSpacing(props),
          let width, width.isFinite, width > 0,
          measureText(.init(text: props.text, font: face, lineLimit: 1)).width > width
        {
          return value - Double(face.size) * 0.006
        }
        if usesWinUILabels, props.lineLimit == 1, props.truncationMode != .head,
          props.textRuns.isEmpty, props.tracking == 0, face.weight == .regular,
          face.family == Font.body.family, !face.isItalic,
          props.text.contains(" "), TextMeasureRequest.usesDesktopMetrics(props.text),
          let width, width.isFinite, width > 0,
          measureText(.init(text: props.text, font: face, lineLimit: 1)).width > width
        {
          let fitted = displayFont(text: props.text, font: face, tracking: 0, hasRuns: false)
          if props.truncationMode == .middle {
            return (11...16).contains(face.size) ? value + Double(face.size) * 0.004 : value
          }
          return value - Double(fitted.size) * 0.006
        }
      #endif
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        let inset = linuxEllipsisInset(props, width: width)
        if inset > 0, let width {
          let em = Double((props.font ?? .body).size)
          return value - min(0.008 * em, inset * em / (2 * width))
        }
        if usesParagraphSpacing(props), let width, width > 0,
          measureText(.init(text: props.text, font: props.font ?? .body, lineLimit: 1)).width > width
        {
          return value + Double((props.font ?? .body).size) * 0.003
        }
        return value + wrapTracking(
          props.text, font: props.font, tracking: props.tracking, limit: props.lineLimit, runs: !props.textRuns.isEmpty)
      #else
        return value
      #endif
    }

    private func desktopTrackingWithRaw(
      text: String,
      font: Font?,
      fittedFont: Font?,
      tracking: Double,
      hasRuns: Bool
    ) -> (tracking: Double, rawSize: CrossSwiftUIRuntime.Size?) {
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        if !hasRuns, text.utf8.count <= 256, text.utf8.contains(10),
          let delta = hardBreakTracking(
            text, face: font ?? .body, fitted: fittedFont ?? resolvedLabelFont(font ?? .body),
            tracking: tracking)
        { return (tracking + delta, nil) }
      #endif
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
        let width = nativeTextMeasurer(sample, options).width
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
        typealias Advances = TextMeasureRequest.DesktopTextAdvances
        let separated = !paragraph && Advances.supportsSeparatedLabel(text, face: face)
        guard separated || Advances.supports(text, face: face, paragraph: paragraph) else { return nil }
        let key = TextMetricKey(text: text, font: face)
        if let cached = labelSpacing.value(forKey: key) { return cached }
        // Estimate unrounded advances at 8x. GTK adds a three-point cushion.
        // The detached WinUI block rounds up, then reserves one more point.
        var large = resolvedLabelFont(face)
        large.size *= 8
        func advance(_ sample: String) -> Double? {
          guard let width = measureSingleLineNative(text: sample, font: large, tracking: 0)?.width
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
          let raw = measureSingleLineNative(text: text, font: fitted, tracking: 0)
        else { return nil }
        if separated {
          guard let ideal = estimate.separatedLabelWidth(
            text, face: face, advance: width, measure: advance
          ) else { return nil }
          // GTK reserves three points for clipping. WinUI reserves one and
          // applies tracking after the last glyph as well.
          #if os(Windows)
            let measured = raw.width - 1
            let gaps = text.unicodeScalars.count
          #else
            let measured = raw.width - 2.5
            let gaps = text.unicodeScalars.count - 1
          #endif
          let tracking = min(Double(face.size) * 0.04, max(0, (ideal - measured) / Double(gaps)))
          let result = CalibratedLabelSpacing(tracking: tracking, trim: 0, rawSize: raw)
          labelSpacing.setValue(result, forKey: key)
          return result
        }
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
            let raw = measureSingleLineNative(text: text, font: face, tracking: 0),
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
        return computeRunsSize(request).size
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
        let native = nativeTextMeasurer(" ", options)
        let height = (native.height.isFinite && native.height > 0) ? native.height : fallbackHeight
        return CrossSwiftUIRuntime.Size(width: 0, height: height)
      }

      let options = Self.makeOptions(
        font: request.font,
        maxWidth: request.maxWidth,
        lineLimit: request.lineLimit,
        lineSpacing: request.lineSpacing,
        tracking: request.tracking
      )
      let native = nativeTextMeasurer(request.text, options)
      if native.width.isFinite, native.height.isFinite, native.width > 0, native.height > 0 {
        return CrossSwiftUIRuntime.Size(width: native.width, height: native.height)
      }
      return fallbackMeasurer.measureText(request)
    }

    /// Validates `NativeAPI.TextLayoutMetrics` returned by `measureTextRunsLayout`
    /// or `measureTextLayout`, rejecting invalid flags, mismatched/unsupported backends,
    /// non-finite values, negative dimensions, and zero extents or line count on non-empty text.
    static func isValidTextLayoutMetrics(
      _ metrics: NativeAPI.TextLayoutMetrics,
      expectedBackend: NativeAPI.ViewBackend,
      isEmpty: Bool
    ) -> Bool {
      guard metrics.valid else { return false }
      guard metrics.backend == expectedBackend else { return false }
      guard metrics.size.width.isFinite, metrics.size.height.isFinite,
        metrics.size.width >= 0, metrics.size.height >= 0
      else { return false }
      guard metrics.firstBaseline.isFinite, metrics.lastBaseline.isFinite,
        metrics.firstBaseline >= 0, metrics.lastBaseline >= 0
      else { return false }
      if metrics.firstBaseline > 0, metrics.lastBaseline > 0,
        metrics.lastBaseline + 1e-6 < metrics.firstBaseline
      {
        return false
      }
      if isEmpty {
        return metrics.lineCount >= 0
      }
      return metrics.lineCount > 0 && metrics.size.width > 0 && metrics.size.height > 0
    }

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      static let gtkRunMargin = 3.0
    #endif

    /// Applies each desktop backend's single-layout rounding/overhang cushion
    /// to validated `TextLayoutMetrics` so `measureTextRunsLayout` matches
    /// `View.measureText` without double-counting per-run cushions.
    static func normalizedRunsLayoutSize(
      from metrics: NativeAPI.TextLayoutMetrics,
      maxWidth: Double?,
      usesWinUILabels: Bool
    ) -> CrossSwiftUIRuntime.Size {
      let rawWidth = metrics.size.width
      let rawHeight = metrics.size.height
      var finalWidth: Double
      let finalHeight: Double
      #if os(Windows)
        if usesWinUILabels {
          finalWidth = rawWidth > 0 ? (rawWidth + 0.5).rounded(.up) : 0
          finalHeight = rawHeight > 0 ? rawHeight.rounded(.up) : 0
        } else {
          finalWidth = rawWidth > 0 ? rawWidth.rounded(.up) + 2.0 : 0
          finalHeight = rawHeight > 0 ? rawHeight.rounded(.up) + 1.0 : 0
        }
      #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
        finalWidth = rawWidth > 0 ? rawWidth.rounded(.up) + gtkRunMargin : 0
        finalHeight = rawHeight > 0 ? rawHeight.rounded(.up) : 0
      #else
        finalWidth = rawWidth
        finalHeight = rawHeight
      #endif
      if let maxWidth, maxWidth.isFinite, maxWidth > 0, finalWidth > maxWidth {
        finalWidth = maxWidth
      }
      return CrossSwiftUIRuntime.Size(width: max(0, finalWidth), height: max(0, finalHeight))
    }

    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      // Measure the uncapped per-glyph deficit for a bold desktop run face
      // against macOS's reference width. Callers apply their own upper bound
      // and keep this probe separate from labelSpacing.
      private func boldRunDeficit(face: Font, text: String) -> Double? {
        guard face.weight == .bold, let ideal = TextMeasureRequest.desktopReferenceWidth(face)
        else { return nil }
        let fitted = resolvedLabelFont(face, text: text)
        if let cached = boldRunSpacing.value(forKey: fitted) { return cached }
        let sample = TextMeasureRequest.desktopSample
        guard let measured = measureSingleLineNative(text: sample, font: fitted, tracking: 0)
        else { return nil }
        #if os(Windows)
          let advance = measured.width - 1
          let gaps = sample.utf8.count
        #else
          let advance = measured.width - Self.gtkRunMargin
          let gaps = sample.utf8.count - 1
        #endif
        guard advance > 0 else { return nil }
        let delta = max(0, (ideal - advance) / Double(gaps))
        boldRunSpacing.setValue(delta, forKey: fitted)
        return delta
      }
    #endif

    func runTracking(
      _ tracking: Double, font: Font?, text: String, lineLimit: Int?, paragraph: String,
      previous: String? = nil, next: String? = nil
    ) -> Double {
      guard tracking.isFinite else { return 0 }
      #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
        guard tracking == 0, let face = font else { return tracking }
        #if os(Windows)
          guard usesWinUILabels else { return tracking }
        #else
          guard !environment.usesConfiguredIOS27Appearance else { return tracking }
        #endif
        // Match the fixed pitch of standalone monospaced labels.
        if face.family == Font.system(size: face.size, design: .monospaced).family {
          return hardBreakTracking("0000000000\n", face: face, fitted: face) ?? tracking
        }
        #if os(Windows)
          // Complete leading or trailing lines delimited by a hard break can
          // use the same calibration as a plain paragraph across font changes.
          let leading = previous == nil && text.last?.isNewline == true && paragraph.hasPrefix(text)
          let trailing = next == nil && text.first?.isNewline == true && paragraph.hasSuffix(text)
            && !text.contains("…")
            && (lineLimit.map { DesktopTextTruncation.paragraphTail(paragraph, limit: $0) == nil } ?? true)
          if lineLimit != 1, leading || trailing,
            let delta = hardBreakTracking(text, face: face, fitted: resolvedLabelFont(face, text: text))
          {
            return delta
          }
          // A single bold word on its own line can use a larger fraction
          // of the measured deficit than wrapping prose.
          if leading, lineLimit != 1, face.weight == .bold {
            let heading = text.dropLast()
            if (2...256).contains(heading.utf8.count),
              heading.utf8.allSatisfy({ (33...126).contains($0) }),
              let delta = boldRunDeficit(face: face, text: text)
            {
              return min(delta, Double(face.size) * 0.04)
            }
          }
        #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
          if lineLimit != 1, face.family == Font.body.family, text.utf8.count <= 256,
            paragraph.contains(where: \.isNewline)
          {
            // Pango's upright and italic ink differ in opposite directions
            // on standalone lines. Leave inline and fallback runs unaltered.
            let firstBreak = text.first?.isNewline == true
            let lastBreak = text.last?.isNewline == true
            let core = firstBreak ? text.dropFirst() : (lastBreak ? text.dropLast() : text[...])
            if TextMeasureRequest.usesDesktopMetrics(String(core)) {
              let size = Double(face.size)
              if face.weight == .regular, (11...16).contains(face.size) {
                if face.isItalic, previous?.last?.isNewline == true,
                  next == nil || next?.first?.isNewline == true { return size * 0.015 }
                if !face.isItalic, (firstBreak && next == nil) || (lastBreak && previous == nil) {
                  return -size * 0.008
                }
              }
              if face.weight == .bold, !face.isItalic, (17...20).contains(face.size),
                text.last == "…" { return -size * 0.005 }
            }
          }
        #endif
        guard lineLimit != 1, face.family == Font.body.family, (11...16).contains(face.size) else {
          return tracking
        }
        #if os(Windows)
          // WinUI includes italic overhang in a hard-broken line's bounds.
          // Full non-ellipsized italic lines need slightly tighter spacing
          // than ellipsized tails or partial inline runs.
          if face.isItalic, face.weight == .regular, paragraph.contains(where: \.isNewline) {
            let line = text.last?.isNewline == true ? text.dropLast() : Substring(text)
            if TextMeasureRequest.usesDesktopMetrics(String(line)) {
              let fullLine = line.last != "…"
                && (previous == nil || previous?.last?.isNewline == true)
                && (next == nil || next?.first?.isNewline == true || text.last?.isNewline == true)
              if fullLine { return -Double(face.size) * 0.011 }
              if line.last == "…", previous?.last?.isNewline == true { return 0 }
              return -Double(face.size) * 0.01
            }
          }
        #endif
        guard TextMeasureRequest.usesDesktopMetrics(text) else { return tracking }
        if face.weight == .bold, text.utf8.count <= 256,
          text.utf8.split(separator: 32).count > 1,
          let delta = boldRunDeficit(face: face, text: text)
        {
          // Expand only narrow multiword runs. A small cap protects the last
          // line from wrapping.
          #if os(Linux)
            if previous?.last?.isWhitespace == true, next == nil {
              // Pango applies tracking between glyphs. Leave room for
              // the ellipsis when the final bold run reaches the line cap.
              return min(delta, Double(face.size) * (text.last == "…" ? 0.021 : 0.026))
            }
          #endif
          return min(delta, Double(face.size) * 0.015)
        }
      #endif
      return tracking
    }

    func makeTextRuns(for request: TextMeasureRequest) -> [NativeAPI.TextRun] {
      let baseFont = request.font ?? .body
      let runs = request.runs
      return runs.enumerated().map { index, run in
        let resolved = resolvedLabelFont(run.font ?? baseFont, text: run.text)
        let rawTracking = run.tracking != 0 ? run.tracking : request.tracking
        return NativeAPI.TextRun(
          text: run.text,
          fontFamily: resolved.family.isEmpty ? nil : resolved.family,
          fontSize: Double(resolved.size),
          fontWeight: CInt(resolved.weight.value.rounded()),
          italic: resolved.isItalic,
          underline: false,
          strikethrough: false,
          hasForeground: false,
          foreground: .black,
          tracking: runTracking(
            rawTracking, font: run.font ?? baseFont, text: run.text,
            lineLimit: request.lineLimit, paragraph: request.text,
            previous: index > 0 ? runs[index - 1].text : nil,
            next: index + 1 < runs.count ? runs[index + 1].text : nil),
          linkIndex: -1
        )
      }
    }

    func makeTextLayoutOptions(
      for request: TextMeasureRequest,
      lineHeight: Double = 0,
      textAlignment: NativeAPI.TextAlignment = .start
    ) -> NativeAPI.TextLayoutOptions {
      let combinedText = request.runs.isEmpty ? request.text : request.runs.map(\.text).joined()
      let rawBaseFont = request.font ?? .body
      let baseFont = resolvedLabelFont(rawBaseFont, text: combinedText)
      let family: String? = baseFont.family.isEmpty ? nil : baseFont.family
      let clampedMaxWidth = request.maxWidth.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil } ?? 0.0
      let clampedLimit = request.lineLimit.flatMap { $0 > 0 ? CInt($0) : nil } ?? 0
      let clampedLineHeight = (lineHeight.isFinite && lineHeight > 0) ? lineHeight : 0.0
      let clampedSpacing = request.lineSpacing.isFinite ? request.lineSpacing : 0.0
      let clampedTracking = request.tracking.isFinite ? request.tracking : 0.0
      #if os(Windows)
        let effectiveScale = (rasterScale.isFinite && rasterScale > 0) ? rasterScale : 1.0
      #else
        let effectiveScale = 1.0
      #endif
      let baseItalic: Bool
      if request.runs.isEmpty {
        baseItalic = baseFont.isItalic
      } else {
        baseItalic = request.runs.allSatisfy { ($0.font ?? rawBaseFont).isItalic }
      }
      return NativeAPI.TextLayoutOptions(
        fontFamily: family,
        fontSize: Double(baseFont.size),
        fontWeight: CInt(baseFont.weight.value.rounded()),
        italic: baseItalic,
        maxWidth: clampedMaxWidth,
        lineLimit: clampedLimit,
        lineHeight: clampedLineHeight,
        lineSpacing: clampedSpacing,
        tracking: clampedTracking,
        scaleFactor: effectiveScale,
        textAlignment: textAlignment
      )
    }

    func measureTextRunsLayoutMetrics(_ request: TextMeasureRequest) -> NativeAPI.TextLayoutMetrics? {
      guard !request.runs.isEmpty, let measureRuns = nativeTextRunsLayoutMeasurer else {
        return nil
      }
      if let cached = runsLayoutCache.value(forKey: request) {
        return cached
      }
      let isEmpty = request.runs.allSatisfy { $0.text.isEmpty }
      guard !isEmpty else { return nil }
      let nativeRuns = makeTextRuns(for: request)
      let options = makeTextLayoutOptions(for: request)
      let metrics = measureRuns(nativeRuns, options)
      guard Self.isValidTextLayoutMetrics(
        metrics,
        expectedBackend: expectedTextBackend,
        isEmpty: false
      ) else {
        return nil
      }
      runsLayoutCache.setValue(metrics, forKey: request)
      return metrics
    }

    /// Queries native layout baseline (`firstBaseline` or `lastBaseline`) for
    /// mixed styled text runs or plain text, validating backend and numeric bounds
    /// before falling back to font ascent metrics.
    func measuredTextBaseline(_ request: TextMeasureRequest, last: Bool = false) -> Double? {
      if !request.runs.isEmpty {
        if let metrics = measureTextRunsLayoutMetrics(request) {
          let baseline = last ? metrics.lastBaseline : metrics.firstBaseline
          if baseline.isFinite, baseline > 0 {
            return baseline
          }
        }
      } else if !request.text.isEmpty, let measureLayout = nativeTextLayoutMeasurer {
        let options = makeTextLayoutOptions(for: request)
        let metrics = measureLayout(request.text, options)
        if Self.isValidTextLayoutMetrics(
          metrics,
          expectedBackend: expectedTextBackend,
          isEmpty: false
        ) {
          let baseline = last ? metrics.lastBaseline : metrics.firstBaseline
          if baseline.isFinite, baseline > 0 {
            return baseline
          }
        }
      }
      if !last, let measureFont = nativeFontMetricsMeasurer {
        let face = resolvedLabelFont(
          request.font ?? .body,
          text: request.runs.isEmpty ? request.text : nil
        )
        let metrics = measureFont(.init(
          fontFamily: face.family.isEmpty ? nil : face.family,
          fontSize: Double(face.size),
          fontWeight: CInt(face.weight.value.rounded()),
          italic: face.isItalic
        ))
        if metrics.valid, metrics.ascent.isFinite, metrics.ascent > 0 {
          return metrics.ascent
        }
      }
      return nil
    }

    private func computeRunsSize(_ request: TextMeasureRequest) -> (
      size: CrossSwiftUIRuntime.Size,
      lineCount: Int?
    ) {
      let isEmpty = request.runs.allSatisfy { $0.text.isEmpty }
      if isEmpty {
        var emptyRequest = request
        emptyRequest.runs = []
        emptyRequest.text = ""
        return (computeTextSize(emptyRequest), 1)
      }

      if let layout = measureTextRunsLayoutMetrics(request) {
        #if os(Windows)
          let useWinUI = usesWinUILabels
        #else
          let useWinUI = false
        #endif
        let size = Self.normalizedRunsLayoutSize(
          from: layout,
          maxWidth: request.maxWidth,
          usesWinUILabels: useWinUI
        )
        if size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 {
          return (size, Int(layout.lineCount))
        }
      }

      return (computeRunsSizeFallback(request), nil)
    }

    private func computeRunsSizeFallback(_ request: TextMeasureRequest) -> CrossSwiftUIRuntime.Size {
      let hasNewline = request.runs.contains { $0.text.utf8.contains(10) }
      if !hasNewline {
        var totalWidth = 0.0
        var maxHeight = 0.0
        var anyNativeHit = false
        for (index, run) in request.runs.enumerated() {
          let runFont = resolvedLabelFont(run.font ?? request.font ?? .body, text: run.text)
          let spacing = runTracking(
            run.tracking != 0 ? run.tracking : request.tracking, font: run.font ?? request.font ?? .body,
            text: run.text, lineLimit: request.lineLimit, paragraph: request.text)
          let runRequest = TextMeasureRequest(
            text: run.text,
            font: runFont,
            maxWidth: nil,
            lineLimit: 1,
            lineSpacing: 0,
            tracking: spacing
          )
          // Rich text has its own spacing. Do not share entries
          // with standalone labels whose tracking and line boxes may differ.
          if let size = measureSingleLineNative(
            text: run.text, font: runFont, tracking: spacing
          ) {
            var advance = size.width
            #if os(Windows)
              // A detached WinUI TextBlock trims trailing spaces. Inside
              // Inlines they are visible between runs. Measure them before
              // a neutral sentinel and remove its advance, keeping the
              // host width when it already accounts for the whitespace.
              if index + 1 < request.runs.count, run.text.last == " ",
                let suffix = measureSingleLineNative(text: "|", font: runFont, tracking: spacing),
                let padded = measureSingleLineNative(
                  text: run.text + "|", font: runFont, tracking: spacing)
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

      let effectiveTracking = request.tracking != 0
        ? request.tracking
        : (request.runs.first(where: { $0.tracking != 0 })?.tracking ?? 0)
      let options = Self.makeOptions(
        font: dominantFont,
        maxWidth: request.maxWidth,
        lineLimit: request.lineLimit,
        lineSpacing: request.lineSpacing,
        tracking: effectiveTracking
      )
      let native = nativeTextMeasurer(joined, options)
      if native.width.isFinite, native.height.isFinite, native.width > 0, native.height > 0 {
        return CrossSwiftUIRuntime.Size(width: native.width, height: native.height)
      }
      return fallbackMeasurer.measureText(request)
    }

    private func measureSingleLineNative(
      text: String,
      font: Font,
      tracking: Double
    ) -> CrossSwiftUIRuntime.Size? {
      Self.measureSingleLineNative(
        text: text,
        font: font,
        tracking: tracking,
        measure: nativeTextMeasurer
      )
    }

    private static func measureSingleLineNative(
      text: String,
      font: Font,
      tracking: Double,
      measure: (String, NativeAPI.TextMeasureOptions) -> NativeAPI.Size
    ) -> CrossSwiftUIRuntime.Size? {
      if text.isEmpty {
        let space = measure(
          " ",
          makeOptions(font: font, maxWidth: nil, lineLimit: 1, lineSpacing: 0, tracking: 0)
        )
        guard space.height.isFinite, space.height > 0 else { return nil }
        return CrossSwiftUIRuntime.Size(width: 0, height: space.height)
      }
      let options = makeOptions(
        font: font,
        maxWidth: nil,
        lineLimit: 1,
        lineSpacing: 0,
        tracking: tracking
      )
      let native = measure(text, options)
      guard native.width.isFinite, native.height.isFinite, native.width > 0, native.height > 0 else {
        return nil
      }
      return CrossSwiftUIRuntime.Size(width: native.width, height: native.height)
    }

    static func makeOptions(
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
      let clampedSpacing = lineSpacing.isFinite ? lineSpacing : 0.0
      let clampedTracking = tracking.isFinite ? tracking : 0.0
      return NativeAPI.TextMeasureOptions(
        fontFamily: family,
        fontSize: Double(resolved.size),
        fontWeight: CInt(resolved.weight.value.rounded()),
        italic: resolved.isItalic,
        maxWidth: clampedMaxWidth,
        lineLimit: clampedLimit,
        lineSpacing: clampedSpacing,
        tracking: clampedTracking, truncationMode: .tail
      )
    }
  }
#endif
