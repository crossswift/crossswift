#if !os(macOS)
  import CrossSwiftUIRuntime
  import Foundation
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
      let measured = computeTextSize(request)
      textCache.setValue(measured, forKey: request)
      return measured
    }

    public func measureControl(_ request: ControlMeasureRequest) -> CrossSwiftUIRuntime.Size {
      if let cached = controlCache.value(forKey: request) {
        return cached
      }
      let measured = controlMeasurer?(request) ?? fallbackMeasurer.measureControl(request)
      controlCache.setValue(measured, forKey: request)
      return measured
    }

    public func invalidateCaches() {
      textCache.removeAll()
      controlCache.removeAll()
      fallbackMeasurer.invalidateCaches()
    }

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
        for run in request.runs {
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
          if let cached = textCache.value(forKey: runRequest) {
            totalWidth += cached.width
            maxHeight = max(maxHeight, cached.height)
            anyNativeHit = true
          } else if let size = Self.measureSingleLineNative(
            text: run.text,
            font: runFont,
            tracking: runTracking
          ) {
            textCache.setValue(size, forKey: runRequest)
            totalWidth += size.width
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
