import CrossSwiftUIRuntime
import Foundation

@_silgen_name("harmony_measure_text")
private func harmonyMeasureTextNative(
  _ text: UnsafePointer<CChar>, _ family: UnsafePointer<CChar>, _ fontSize: Double,
  _ weight: Int32, _ width: UnsafeMutablePointer<Double>, _ height: UnsafeMutablePointer<Double>
) -> Bool

/// HarmonyOS `LeafMeasurer` backed by ArkUI's native text measurement bridge
/// (`harmony_measure_text`), delegating bounded two-generation caching
/// (2048 text / 512 control) to `CachedLeafMeasurer`.
public final class HarmonyLeafMeasurer: LeafMeasurer {
  public let pixelsPerPoint: Double
  private var cached: CachedLeafMeasurer!

  public init(pixelsPerPoint: Double, metrics: TextMetrics = .default) {
    self.pixelsPerPoint = pixelsPerPoint > 0 ? pixelsPerPoint : 1.0
    self.cached = CachedLeafMeasurer(metrics: metrics) { [weak self] text, font in
      guard let self else {
        return Size(width: Double(text.count) * Double(font.size) * 0.6 + 3, height: Double(font.size))
      }
      return self.measureSingleLine(text, font)
    }
  }

  public func measureText(_ request: TextMeasureRequest) -> Size {
    cached.measureText(request)
  }

  public func measureControl(_ request: ControlMeasureRequest) -> Size {
    cached.measureControl(request)
  }

  public func invalidateCaches() {
    cached.invalidateCaches()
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
