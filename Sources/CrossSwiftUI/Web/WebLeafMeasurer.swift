import CrossSwiftUIRuntime
import JavaScriptKit

/// Browser `LeafMeasurer` backed by an HTML5 Canvas 2D context, delegating
/// bounded two-generation caching (2048 text / 512 control) to `CachedLeafMeasurer`.
final class WebLeafMeasurer: LeafMeasurer {
  private let measureContext: JSObject
  private var lastMeasureFontCSS: String?
  private var cached: CachedLeafMeasurer!

  init(measureContext: JSObject, metrics: TextMetrics = .default) {
    self.measureContext = measureContext
    self.cached = CachedLeafMeasurer(metrics: metrics) { [weak self] text, font in
      guard let self else {
        return Size(width: Double(text.count) * metrics.characterWidth, height: Double(font.size))
      }
      return self.measureSingleLine(text, font)
    }
  }

  func measureText(_ request: TextMeasureRequest) -> Size {
    cached.measureText(request)
  }

  // The DOM uses white-space: pre. Preserve the exact breaks and truncation
  // chosen by the canvas-backed measurer instead of laying out the raw string.
  func renderedText(_ props: NodeProps, width: Double) -> String {
    cached.layoutText(TextMeasureRequest(props: props, maxWidth: width)).text
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    cached.measureControl(request)
  }

  func invalidateCaches() {
    cached.invalidateCaches()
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
