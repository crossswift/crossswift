import Foundation
#if !os(macOS)
  import NativeAPI
#endif
#if os(Windows)
  import CAppKitWindows
#endif

/// Shared package-internal primitives used by both `CrossAppKit` and `CrossUIKit`.

package struct _CrossWeakBox<Object: AnyObject> {
  package weak var value: Object?
  package init(_ value: Object?) {
    self.value = value
  }
}

package func _crossCurrentThreadKey() -> UInt64 {
  #if os(Windows)
    return UInt64(cak_current_thread_id())
  #else
    return UInt64(UInt(bitPattern: ObjectIdentifier(Thread.current)))
  #endif
}

package func _crossCSSWeight(for rawValue: CGFloat) -> Double {
  switch rawValue {
  case ..<(-0.7): return 100
  case ..<(-0.5): return 200
  case ..<(-0.2): return 300
  case ..<0.15: return 400
  case ..<0.27: return 500
  case ..<0.35: return 600
  case ..<0.50: return 700
  case ..<0.60: return 800
  default: return 900
  }
}

package struct _CrossFontMetrics: Sendable {
  package let ascender: CGFloat
  package let descender: CGFloat
  package let capHeight: CGFloat
  package let xHeight: CGFloat
  package let leading: CGFloat
}

private enum _CrossFontMetricsCache {
  struct Key: Hashable {
    let familyName: String
    let pointSizeBits: UInt64
    let cssWeightBits: UInt64
  }

  static let lock = NSLock()
  nonisolated(unsafe) static var storage: [Key: _CrossFontMetrics] = [:]
}

package func _crossCachedFontMetrics(
  familyName: String,
  pointSize: CGFloat,
  cssWeight: Double
) -> _CrossFontMetrics {
  let key = _CrossFontMetricsCache.Key(
    familyName: familyName,
    pointSizeBits: Double(pointSize).bitPattern,
    cssWeightBits: cssWeight.bitPattern
  )
  _CrossFontMetricsCache.lock.lock()
  if let cached = _CrossFontMetricsCache.storage[key] {
    _CrossFontMetricsCache.lock.unlock()
    return cached
  }
  _CrossFontMetricsCache.lock.unlock()

  let computed: _CrossFontMetrics
  #if os(Windows)
    var asc = 0.0, desc = 0.0, cap = 0.0, xh = 0.0, lead = 0.0
    cak_font_metrics(familyName, Double(pointSize), cssWeight, &asc, &desc, &cap, &xh, &lead)
    computed = _CrossFontMetrics(
      ascender: CGFloat(asc),
      descender: CGFloat(desc),
      capHeight: CGFloat(cap),
      xHeight: CGFloat(xh),
      leading: CGFloat(lead)
    )
  #else
    computed = _CrossFontMetrics(
      ascender: pointSize * 0.85,
      descender: -pointSize * 0.20,
      capHeight: pointSize * 0.70,
      xHeight: pointSize * 0.50,
      leading: pointSize * 0.15
    )
  #endif

  _CrossFontMetricsCache.lock.lock()
  _CrossFontMetricsCache.storage[key] = computed
  _CrossFontMetricsCache.lock.unlock()
  return computed
}

package func _crossSampledFNV1aHash(_ data: Data) -> UInt64 {
  var hash = UInt64(1469598103934665603)
  let step = max(1, data.count / 256)
  data.withUnsafeBytes { raw in
    let bytes = raw.bindMemory(to: UInt8.self)
    var idx = 0
    while idx < bytes.count {
      hash = (hash ^ UInt64(bytes[idx])) &* 1099511628211
      idx += step
    }
    if bytes.count > 1 {
      hash = (hash ^ UInt64(bytes[bytes.count - 1])) &* 1099511628211
    }
  }
  return hash
}

package func _crossParsePNGHeaderDimensions(_ data: Data) -> (width: Int, height: Int)? {
  guard data.count >= 24 else { return nil }
  let sig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
  let header = [UInt8](data.prefix(24))
  guard Array(header[0..<8]) == sig,
        header[12] == 0x49, header[13] == 0x48, header[14] == 0x44, header[15] == 0x52
  else { return nil }
  let w = (Int(header[16]) << 24) | (Int(header[17]) << 16) | (Int(header[18]) << 8) | Int(header[19])
  let h = (Int(header[20]) << 24) | (Int(header[21]) << 16) | (Int(header[22]) << 8) | Int(header[23])
  guard w > 0 && h > 0 else { return nil }
  return (w, h)
}

package func _crossImageDataDimensions(_ data: Data) -> (width: Int, height: Int)? {
  #if os(Windows)
    var w: Int32 = 0, h: Int32 = 0
    let ok = data.withUnsafeBytes { raw in
      cak_image_dimensions(raw.bindMemory(to: UInt8.self).baseAddress, data.count, &w, &h)
    }
    if ok != 0 && w > 0 && h > 0 {
      return (Int(w), Int(h))
    }
  #endif
  return _crossParsePNGHeaderDimensions(data)
}

package func _crossNormalizeDialogFileExtensions(
  _ rawExtensions: [String],
  allowWildcard: Bool = false
) -> [String] {
  var seen = Set<String>()
  var result: [String] = []
  for raw in rawExtensions {
    let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    guard !trimmed.isEmpty else { continue }
    let normalized = (allowWildcard && trimmed == "*") ? "*" : ".\(trimmed.lowercased())"
    if seen.insert(normalized).inserted {
      result.append(normalized)
    }
  }
  return result
}

#if !os(macOS)
  package func _crossNativeColor(
    r: CGFloat,
    g: CGFloat,
    b: CGFloat,
    a: CGFloat
  ) -> NativeAPI.Color {
    NativeAPI.Color(
      r: UInt8(clamping: Int((r * 255).rounded())),
      g: UInt8(clamping: Int((g * 255).rounded())),
      b: UInt8(clamping: Int((b * 255).rounded())),
      a: UInt8(clamping: Int((a * 255).rounded()))
    )
  }
#endif
