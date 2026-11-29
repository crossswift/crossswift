import SwiftUIRuntime

/// Owns native shadow masks, independent of position, tint, and animated opacity.
///
/// Uses a bounded byte- and entry-budgeted LRU policy (high/low watermarks) so
/// working-set churn evicts only cold masks instead of flushing the entire cache.
final class ShadowCache<Value> {
  private struct Key: Hashable {
    let width, height, corner, radius, scale: Double
  }

  private struct Entry {
    let mask: ShadowMask
    let value: Value
    let bytes: Int
    var lastUsed: UInt64
  }

  private let highBytes = 32 * 1024 * 1024
  private let lowBytes = 24 * 1024 * 1024
  private let highEntries = 128
  private let lowEntries = 96

  private var entries: [Key: Entry] = [:]
  private var bytes = 0
  private var clock: UInt64 = 0

  func value(
    width: Double, height: Double, corner: Double, radius: Double, scale: Double,
    create: (ShadowMask) -> Value?
  ) -> (ShadowMask, Value)? {
    guard width.isFinite, height.isFinite, !corner.isNaN, radius.isFinite, scale.isFinite else {
      return nil
    }
    let corner = max(0, min(corner, min(width, height) / 2))
    let key = Key(width: width, height: height, corner: corner, radius: radius, scale: scale)
    clock &+= 1
    if var existing = entries[key] {
      existing.lastUsed = clock
      entries[key] = existing
      return (existing.mask, existing.value)
    }
    guard
      let mask = ShadowMask(
        width: width, height: height, cornerRadius: corner,
        radius: radius, scale: scale),
      let value = create(mask)
    else { return nil }
    // Native surfaces need up to four bytes per pixel in addition to alpha.
    let cost = mask.alpha.count * 5
    entries[key] = Entry(mask: mask, value: value, bytes: cost, lastUsed: clock)
    bytes += cost
    if entries.count > highEntries || bytes > highBytes {
      evict()
    }
    return (mask, value)
  }

  private func evict() {
    let sorted = entries.sorted { $0.value.lastUsed < $1.value.lastUsed }
    for (key, entry) in sorted {
      if entries.count <= lowEntries && bytes <= lowBytes {
        break
      }
      entries.removeValue(forKey: key)
      bytes -= entry.bytes
    }
  }
}
