import CSwiftUIAndroid
import CrossSwiftUIRuntime
import Foundation

/// Android `LeafMeasurer` backed by Jetpack Compose's JNI text measurer,
/// delegating bounded two-generation caching (2048 text / 512 control) to
/// `CachedLeafMeasurer`. Queries issued while no JNI call context is active
/// bypass caches via `isNativeReady` so pre-JNI queries never poison them.
public final class AndroidLeafMeasurer: LeafMeasurer {
  struct Context {
    let env: SwiftUIJNIEnvironment
    let host: jobject
    let method: jmethodID
  }

  // JNIEnv and the host reference belong to the current JNI call.
  var context: Context?
  var method: jmethodID?

  private var cached: CachedLeafMeasurer!

  public init(metrics: TextMetrics = TextMetrics(buttonHorizontalPadding: 16, buttonVerticalPadding: 16)) {
    self.cached = CachedLeafMeasurer(
      metrics: metrics,
      isNativeReady: { [weak self] in self?.context != nil },
      singleLineMeasurer: { [weak self] text, font in
        guard let self, let context = self.context else {
          return Size(width: Double(text.count) * 8, height: Double(font.size))
        }
        return self.measureSingleLineJNI(text, font: font, context: context)
      }
    )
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
