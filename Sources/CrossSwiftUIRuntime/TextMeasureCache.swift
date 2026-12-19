#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
/// Bounded two-generation cache that preserves hot entries without per-entry
/// linked-list bookkeeping or full-cache eviction cliffs.
///
/// When the active generation reaches `generationLimit`, it becomes the
/// previous generation and a fresh active table starts. Lookups that hit the
/// previous generation are promoted back into the active generation.
public final class TwoGenerationCache<Key: Hashable, Value> {
  public let generationLimit: Int
  private var current: [Key: Value] = [:]
  private var previous: [Key: Value] = [:]

  public init(generationLimit: Int = 1024) {
    // A renderer may never use a particular cache. Let its first generation
    // grow on demand, reserving a full table only after a complete rotation.
    self.generationLimit = max(1, generationLimit)
  }

  public var count: Int {
    current.count + previous.count
  }

  public func value(forKey key: Key) -> Value? {
    if let hit = current[key] {
      return hit
    }
    if let promoted = previous.removeValue(forKey: key) {
      setValue(promoted, forKey: key)
      return promoted
    }
    return nil
  }

  public func setValue(_ value: Value, forKey key: Key) {
    if current.count >= generationLimit && current[key] == nil {
      previous = current
      current = [:]
      current.reserveCapacity(generationLimit)
    }
    current[key] = value
  }

  public func removeAll(keepingCapacity: Bool = true) {
    current.removeAll(keepingCapacity: keepingCapacity)
    previous.removeAll(keepingCapacity: keepingCapacity)
  }
}

/// Shared key for single-line text metric lookups. Excludes paint-only
/// properties (such as foreground color) so recoloring never invalidates
/// text measurements.
public struct TextMetricKey: Hashable, Sendable {
  public let text: String
  public let font: Font?

  public init(text: String, font: Font?) {
    self.text = text
    self.font = font
  }
}
