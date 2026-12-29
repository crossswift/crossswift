import CrossSwiftUIRuntime

@_silgen_name("harmony_measure_text")
private func harmonyMeasureTextNative(
  _ text: UnsafePointer<CChar>, _ family: UnsafePointer<CChar>, _ fontSize: Double,
  _ weight: Int32, _ width: UnsafeMutablePointer<Double>, _ height: UnsafeMutablePointer<Double>
) -> Bool

/// HarmonyOS `LeafMeasurer` backed by ArkUI's native text measurement bridge
/// (`harmony_measure_text`), delegating bounded caching and iOS 27 single-line
/// ASCII tracking calibration to `HarmonyMobileTextTracking`.
public final class HarmonyLeafMeasurer: LeafMeasurer {
  public let pixelsPerPoint: Double
  private var tracker: HarmonyMobileTextTracking!

  var environment: EnvironmentValues {
    get { tracker.environment }
    set { tracker.environment = newValue }
  }

  var mobileTrackingCalibrationEnabled: Bool {
    get { tracker.isEnabled }
    set { tracker.isEnabled = newValue }
  }

  public init(pixelsPerPoint: Double, metrics: TextMetrics = .default) {
    self.pixelsPerPoint = (pixelsPerPoint.isFinite && pixelsPerPoint > 0) ? pixelsPerPoint : 1.0
    self.tracker = HarmonyMobileTextTracking(metrics: metrics) { [weak self] text, font in
      guard let self else {
        return HarmonyMobileTextTracking.NativeLine(
          nativeWidth: nil,
          size: Size(
            width: Double(text.count) * Double(font.size) * 0.6 + 3,
            height: Double(font.size)
          )
        )
      }
      return self.measureSingleLineNative(text, font)
    }
  }

  public func measureText(_ request: TextMeasureRequest) -> Size {
    tracker.measureText(request)
  }

  public func measureControl(_ request: ControlMeasureRequest) -> Size {
    tracker.measureControl(request)
  }

  public func invalidateCaches() {
    tracker.invalidateCaches()
  }

  func calibratedTextTracking(
    text: String,
    font: Font?,
    tracking: Double,
    hasRuns: Bool,
    layoutSize: Size,
    lineLimit: Int?
  ) -> Double {
    tracker.trackingForRenderedText(
      text,
      font: font,
      tracking: tracking,
      hasRuns: hasRuns,
      layoutSize: layoutSize,
      lineLimit: lineLimit
    )
  }

  private func measureSingleLineNative(
    _ text: String,
    _ font: Font
  ) -> HarmonyMobileTextTracking.NativeLine {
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
    if measured, width.isFinite, height.isFinite {
      let logicalWidth = width / pixelsPerPoint
      let logicalHeight = height / pixelsPerPoint
      return HarmonyMobileTextTracking.NativeLine(
        nativeWidth: (logicalWidth > 0 && logicalHeight > 0) ? logicalWidth : nil,
        size: Size(
          width: logicalWidth.rounded(.up) + 3,
          height: logicalHeight.rounded(.up)
        )
      )
    }
    return HarmonyMobileTextTracking.NativeLine(
      nativeWidth: nil,
      size: Size(width: Double(text.count) * Double(font.size) * 0.6 + 3, height: Double(font.size))
    )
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
