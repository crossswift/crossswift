/// Single-line ASCII tracking calibration shared by Harmony phone text
/// measurement (`HarmonyLeafMeasurer`) and ArkTS snapshot emission
/// (`HarmonyBackend`), keeping layout boxes and `.letterSpacing` synchronized.
///
/// Active only when explicitly enabled and `EnvironmentValues.usesConfiguredIOS27Appearance`
/// is true (checked via `MobileTextAdvances.supports` / `referenceWidth`).
/// Uses one bounded two-generation cache for native single-line measurements
/// and derived calibration entries alongside `CachedLeafMeasurer`.
package final class HarmonyMobileTextTracking: LeafMeasurer {
  /// Result of a single-line host measurement in logical points (vp).
  package struct NativeLine: Equatable {
    /// Un-cushioned native advance in logical points, or `nil` when host
    /// measurement failed or produced a non-positive box.
    package let nativeWidth: Double?
    /// Cushioned single-line size reported to layout.
    package let size: Size

    package init(nativeWidth: Double?, size: Size) {
      self.nativeWidth = nativeWidth
      self.size = size
    }
  }

  private struct CacheKey: Hashable {
    let text: String
    let font: Font
  }

  private struct Calibration {
    let tracking: Double
    let calibratedSize: Size
  }

  private struct CachedEntry {
    let line: NativeLine
    let calibration: Calibration?
  }

  /// Minimum printable ASCII length for tracking calibration. Very short labels
  /// have few inter-character gaps, amplifying small metric variance into large
  /// per-gap tracking with negligible layout benefit and high wrap risk.
  package static let minimumCalibratedLength = 6

  package var environment: EnvironmentValues
  package var isEnabled: Bool

  private let measureNative: (String, Font) -> NativeLine
  private let lineCache: TwoGenerationCache<CacheKey, CachedEntry>
  private var cached: CachedLeafMeasurer!

  package init(
    metrics: TextMetrics = .default,
    environment: EnvironmentValues = EnvironmentValues(),
    isEnabled: Bool = false,
    cacheLimit: Int = 2048,
    measureNative: @escaping (String, Font) -> NativeLine
  ) {
    self.environment = environment
    self.isEnabled = isEnabled
    self.measureNative = measureNative
    self.lineCache = TwoGenerationCache<CacheKey, CachedEntry>(generationLimit: max(1, cacheLimit))
    self.cached = CachedLeafMeasurer(metrics: metrics) { [weak self] text, font in
      guard let self else {
        return Size(
          width: Double(text.count) * Double(font.size) * 0.6 + 3,
          height: Double(font.size)
        )
      }
      return self.cachedNativeLine(text, font: font).size
    }
  }

  package func measureText(_ request: TextMeasureRequest) -> Size {
    guard request.runs.isEmpty,
      request.tracking == 0,
      let calibration = calibration(for: request.text, font: request.font ?? .body),
      calibration.tracking != 0
    else {
      return cached.measureText(request)
    }

    // Only calibrate when the adjusted single line fits within any finite
    // positive width constraint; otherwise preserve unmodified wrapping and
    // truncation so measurement and ArkUI rendering stay synchronized.
    if let maxWidth = request.maxWidth, maxWidth > 0, calibration.calibratedSize.width > maxWidth {
      return cached.measureText(request)
    }
    return calibration.calibratedSize
  }

  package func measureControl(_ request: ControlMeasureRequest) -> Size {
    cached.measureControl(request)
  }

  package func invalidateCaches() {
    lineCache.removeAll()
    cached.invalidateCaches()
  }

  /// Returns the effective tracking (in logical points / vp) to emit for a
  /// rendered Harmony `text` node so ArkTS `.letterSpacing(snapshot.tracking + 'vp')`
  /// stays synchronized with ``measureText(_:)``.
  package func trackingForRenderedText(
    _ text: String,
    font: Font?,
    tracking: Double,
    hasRuns: Bool,
    layoutSize: Size,
    lineLimit: Int?
  ) -> Double {
    guard tracking == 0,
      !hasRuns,
      layoutSize.width.isFinite,
      layoutSize.height.isFinite,
      layoutSize.width > 0,
      layoutSize.height > 0,
      let calibration = calibration(for: text, font: font ?? .body),
      calibration.tracking != 0
    else {
      return tracking
    }

    // Require the placed frame to hold the calibrated single-line box without
    // wrapping or truncation.
    guard layoutSize.width + 1e-6 >= calibration.calibratedSize.width else {
      return tracking
    }
    if lineLimit != 1,
      calibration.calibratedSize.height > 0,
      layoutSize.height >= calibration.calibratedSize.height * 1.5
    {
      return tracking
    }
    return calibration.tracking
  }

  /// Computes a bounded per-gap tracking adjustment (in vp) from the
  /// un-cushioned native advance toward the iOS 27 reference width.
  package static func trackingDelta(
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
    let clamped = min(limit, max(-limit, delta / Double(gaps)))
    guard clamped.isFinite, abs(clamped) >= 1e-4 else { return 0 }
    return clamped
  }

  private func cachedNativeLine(_ text: String, font: Font) -> NativeLine {
    let key = CacheKey(text: text, font: font)
    if let hit = lineCache.value(forKey: key) {
      return hit.line
    }
    let line = measureNative(text, font)
    if line.nativeWidth != nil {
      lineCache.setValue(CachedEntry(line: line, calibration: nil), forKey: key)
    }
    return line
  }

  private func calibration(for text: String, font: Font) -> Calibration? {
    guard isEnabled,
      text.utf8.count >= Self.minimumCalibratedLength,
      MobileTextAdvances.supports(text, font: font, environment: environment)
    else { return nil }

    let key = CacheKey(text: text, font: font)
    if let hit = lineCache.value(forKey: key) {
      if let existing = hit.calibration {
        return existing
      }
      guard let computed = makeCalibration(text: text, font: font, line: hit.line) else {
        return nil
      }
      lineCache.setValue(CachedEntry(line: hit.line, calibration: computed), forKey: key)
      return computed
    }

    let line = measureNative(text, font)
    guard line.nativeWidth != nil else { return nil }
    let computed = makeCalibration(text: text, font: font, line: line)
    lineCache.setValue(CachedEntry(line: line, calibration: computed), forKey: key)
    return computed
  }

  private func makeCalibration(
    text: String,
    font: Font,
    line: NativeLine
  ) -> Calibration? {
    guard let nativeWidth = line.nativeWidth,
      nativeWidth.isFinite, nativeWidth > 0,
      let reference = MobileTextAdvances.referenceWidth(
        text, font: font, environment: environment
      )
    else { return nil }

    let count = text.utf8.count
    let gaps = count - 1
    let tracking = Self.trackingDelta(
      reference: reference,
      measured: nativeWidth,
      gaps: gaps,
      size: Double(font.size)
    )
    let calibratedWidth: Double
    if tracking > 0 {
      // ArkUI applies letterSpacing to every glyph (including the trailing
      // character); round up to whole vp and preserve the native cushion.
      let cushion = max(0.0, line.size.width - nativeWidth.rounded(.up))
      calibratedWidth = max(
        line.size.width,
        (nativeWidth + Double(count) * tracking).rounded(.up) + cushion
      )
    } else {
      // Never shrink the measured box below the native single-line floor so
      // negative tracking cannot cause ArkUI to wrap the final character.
      calibratedWidth = line.size.width
    }
    return Calibration(
      tracking: tracking,
      calibratedSize: Size(width: calibratedWidth, height: line.size.height)
    )
  }
}
