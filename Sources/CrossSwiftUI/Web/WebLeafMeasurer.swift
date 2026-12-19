import CrossSwiftUIRuntime
#if CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
import JavaScriptKit

/// Browser `LeafMeasurer` backed by an HTML5 Canvas 2D context, with bounded
/// two-generation caches (2048 text / 512 control) that strictly exclude
/// paint-only properties from cache keys.
final class WebLeafMeasurer: LeafMeasurer {
  private let measureContext: JSObject
  private var lastMeasureFontCSS: String?
  private let textCache = TwoGenerationCache<TextMeasureRequest, Size>(generationLimit: 2048)
  private let controlCache = TwoGenerationCache<ControlMeasureRequest, Size>(generationLimit: 512)
  private let fallbackMeasurer: DeterministicLeafMeasurer

  init(measureContext: JSObject, metrics: TextMetrics = .default) {
    self.measureContext = measureContext
    self.fallbackMeasurer = DeterministicLeafMeasurer(metrics: metrics)
    self.fallbackMeasurer.singleLineTextMeasurer = { [weak self] text, font in
      guard let self else {
        return Size(width: Double(text.count) * metrics.characterWidth, height: Double(font.size))
      }
      return self.measureSingleLine(text, font)
    }
  }

  func measureText(_ request: TextMeasureRequest) -> Size {
    if let cached = textCache.value(forKey: request) {
      return cached
    }
    let measured = fallbackMeasurer.measureText(request)
    textCache.setValue(measured, forKey: request)
    return measured
  }

  // The DOM uses white-space: pre. Preserve the exact breaks and truncation
  // chosen by the canvas-backed measurer instead of laying out the raw string.
  func renderedText(_ props: NodeProps, width: Double) -> String {
    fallbackMeasurer.layoutText(TextMeasureRequest(props: props, maxWidth: width)).text
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    if let cached = controlCache.value(forKey: request) {
      return cached
    }
    let measured = fallbackMeasurer.measureControl(request)
    controlCache.setValue(measured, forKey: request)
    return measured
  }

  func invalidateCaches() {
    textCache.removeAll()
    controlCache.removeAll()
    fallbackMeasurer.invalidateCaches()
    lastMeasureFontCSS = nil
  }

  private func measureSingleLine(_ text: String, _ font: Font) -> Size {
    let css = font.css
    if lastMeasureFontCSS != css {
      measureContext.font = .string(css)
      lastMeasureFontCSS = css
    }
    let width = measureContext.measureText!(text).object!.width.number ?? 0
    return Size(width: width, height: font.lineHeight)
  }
}
