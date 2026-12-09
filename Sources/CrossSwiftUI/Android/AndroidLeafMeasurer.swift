import CSwiftUIAndroid
import CrossSwiftUIRuntime
import Foundation

/// Android `LeafMeasurer` backed by Jetpack Compose's JNI text measurer, with
/// bounded two-generation caches (2048 text / 512 control) strictly excluding
/// paint-only properties. Measurements performed while no JNI call context is
/// active use an uncached deterministic fallback so pre-JNI queries never poison
/// the native measurement caches.
public final class AndroidLeafMeasurer: LeafMeasurer {
  struct Context {
    let env: SwiftUIJNIEnvironment
    let host: jobject
    let method: jmethodID
  }

  // JNIEnv and the host reference belong to the current JNI call.
  var context: Context?
  var method: jmethodID?

  private let metrics: TextMetrics
  private let textCache = TwoGenerationCache<TextMeasureRequest, Size>(generationLimit: 2048)
  private let controlCache = TwoGenerationCache<ControlMeasureRequest, Size>(generationLimit: 512)
  private let nativeMeasurer: DeterministicLeafMeasurer
  private let uncachedFallback: DeterministicLeafMeasurer

  public init(metrics: TextMetrics = TextMetrics(buttonHorizontalPadding: 16, buttonVerticalPadding: 16)) {
    self.metrics = metrics
    self.nativeMeasurer = DeterministicLeafMeasurer(metrics: metrics)
    self.uncachedFallback = DeterministicLeafMeasurer(metrics: metrics)
    self.nativeMeasurer.singleLineTextMeasurer = { [weak self] text, font in
      guard let self, let context = self.context else {
        return Size(width: Double(text.count) * 8, height: Double(font.size))
      }
      return self.measureSingleLineJNI(text, font: font, context: context)
    }
  }

  public func measureText(_ request: TextMeasureRequest) -> Size {
    guard context != nil else {
      uncachedFallback.invalidateCaches()
      return uncachedFallback.measureText(request)
    }
    if let cached = textCache.value(forKey: request) {
      return cached
    }
    let measured = nativeMeasurer.measureText(request)
    textCache.setValue(measured, forKey: request)
    return measured
  }

  public func measureControl(_ request: ControlMeasureRequest) -> Size {
    guard context != nil else {
      uncachedFallback.invalidateCaches()
      return uncachedFallback.measureControl(request)
    }
    if let cached = controlCache.value(forKey: request) {
      return cached
    }
    let measured = nativeMeasurer.measureControl(request)
    controlCache.setValue(measured, forKey: request)
    return measured
  }

  public func invalidateCaches() {
    textCache.removeAll()
    controlCache.removeAll()
    nativeMeasurer.invalidateCaches()
    uncachedFallback.invalidateCaches()
  }

  private func measureSingleLineJNI(_ text: String, font: Font, context: Context) -> Size {
    let env = context.env
    let jText = Array(text.utf16).withUnsafeBufferPointer {
      swiftui_android_string(env, $0.baseAddress, Int32($0.count))
    }
    let jFamily = Array(font.family.utf16).withUnsafeBufferPointer {
      swiftui_android_string(env, $0.baseAddress, Int32($0.count))
    }
    let packed = UInt64(bitPattern: Int64(swiftui_android_measure_text(
      env,
      context.host,
      context.method,
      jText,
      Double(font.size),
      jFamily,
      Int32(font.weight.value)
    )))
    return Size(
      width: Double(Float(bitPattern: UInt32(packed >> 32))),
      height: Double(Float(bitPattern: UInt32(truncatingIfNeeded: packed)))
    )
  }
}
