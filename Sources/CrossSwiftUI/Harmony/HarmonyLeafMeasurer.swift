import CrossSwiftUIRuntime
import Foundation

@_silgen_name("harmony_measure_text")
private func harmonyMeasureTextNative(
  _ text: UnsafePointer<CChar>, _ family: UnsafePointer<CChar>, _ fontSize: Double,
  _ weight: Int32, _ width: UnsafeMutablePointer<Double>, _ height: UnsafeMutablePointer<Double>
) -> Bool

/// HarmonyOS `LeafMeasurer` backed by ArkUI's native text measurement bridge
/// (`harmony_measure_text`), with bounded two-generation caches (2048 text /
/// 512 control) strictly excluding paint-only properties from cache keys.
public final class HarmonyLeafMeasurer: LeafMeasurer {
  public let pixelsPerPoint: Double
  private let textCache = TwoGenerationCache<TextMeasureRequest, Size>(generationLimit: 2048)
  private let controlCache = TwoGenerationCache<ControlMeasureRequest, Size>(generationLimit: 512)
  private let fallbackMeasurer: DeterministicLeafMeasurer

  public init(pixelsPerPoint: Double, metrics: TextMetrics = .default) {
    self.pixelsPerPoint = pixelsPerPoint > 0 ? pixelsPerPoint : 1.0
    self.fallbackMeasurer = DeterministicLeafMeasurer(metrics: metrics)
    self.fallbackMeasurer.singleLineTextMeasurer = { [weak self] text, font in
      guard let self else {
        return Size(width: Double(text.count) * Double(font.size) * 0.6 + 3, height: Double(font.size))
      }
      return self.measureSingleLine(text, font)
    }
  }

  public func measureText(_ request: TextMeasureRequest) -> Size {
    if let cached = textCache.value(forKey: request) {
      return cached
    }
    let measured = fallbackMeasurer.measureText(request)
    textCache.setValue(measured, forKey: request)
    return measured
  }

  public func measureControl(_ request: ControlMeasureRequest) -> Size {
    if let cached = controlCache.value(forKey: request) {
      return cached
    }
    let measured = fallbackMeasurer.measureControl(request)
    controlCache.setValue(measured, forKey: request)
    return measured
  }

  public func invalidateCaches() {
    textCache.removeAll()
    controlCache.removeAll()
    fallbackMeasurer.invalidateCaches()
  }

  private func measureSingleLine(_ text: String, _ font: Font) -> Size {
    var width = 0.0
    var height = 0.0
    let family = Self.mapFontFamily(font)
    let weight = Self.mapFontWeight(font)
    let measured = text.withCString { string in
      family.withCString { fam in
        harmonyMeasureTextNative(
          string,
          fam,
          Double(font.size) * pixelsPerPoint,
          Int32(weight / 100 - 1),
          &width,
          &height
        )
      }
    }
    if measured {
      return Size(
        width: (width / pixelsPerPoint).rounded(.up) + 3,
        height: (height / pixelsPerPoint).rounded(.up)
      )
    }
    return Size(width: Double(text.count) * Double(font.size) * 0.6 + 3, height: Double(font.size))
  }

  static func mapFontFamily(_ font: Font) -> String {
    switch font.family {
    case "Segoe UI", "-apple-system", "system-ui": return ""
    case "Consolas": return "monospace"
    case "Georgia": return "serif"
    default: return font.family
    }
  }

  static func mapFontWeight(_ font: Font) -> Int {
    guard font.weight.value.isFinite else { return 400 }
    return Int((min(900, max(100, font.weight.value)) / 100).rounded()) * 100
  }
}
