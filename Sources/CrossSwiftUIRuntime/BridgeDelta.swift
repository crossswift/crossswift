/// Flattened keyed snapshot entry passed to `SnapshotDeltaTracker` for
/// cross-language incremental bridge synchronization.
public struct SnapshotTreeItem<Key: Hashable, Payload: Equatable>: Equatable {
  public let key: Key
  public let payload: Payload
  public let childKeys: [Key]

  public init(key: Key, payload: Payload, childKeys: [Key] = []) {
    self.key = key
    self.payload = payload
    self.childKeys = childKeys
  }
}

/// Wire batch mode produced by `SnapshotDeltaTracker`.
public enum SnapshotDeltaMode: String, Encodable, Equatable, Sendable {
  case noop
  case full
  case delta
}

/// Incremental diff between two keyed UI snapshot trees.
public struct SnapshotDeltaResult<Key: Hashable, Payload: Equatable> {
  public let mode: SnapshotDeltaMode
  public let sessionGeneration: UInt64
  public let rootOrder: [Key]
  public let rootOrderChanged: Bool
  public let upserts: [(key: Key, payload: Payload)]
  public let childOrders: [(key: Key, children: [Key])]
  public let removes: [Key]

  public init(
    mode: SnapshotDeltaMode,
    sessionGeneration: UInt64 = 1,
    rootOrder: [Key],
    rootOrderChanged: Bool,
    upserts: [(key: Key, payload: Payload)],
    childOrders: [(key: Key, children: [Key])],
    removes: [Key]
  ) {
    self.mode = mode
    self.sessionGeneration = sessionGeneration
    self.rootOrder = rootOrder
    self.rootOrderChanged = rootOrderChanged
    self.upserts = upserts
    self.childOrders = childOrders
    self.removes = removes
  }
}

/// Stateful incremental tree differ for cross-language UI bridges (Android JNI,
/// HarmonyOS N-API, etc.).
///
/// Tracks the previous frame's keyed node payloads and container child orders
/// so subsequent frames serialize and transmit only created/changed nodes,
/// updated child order lists, and removed keys. Falls back to `.full` on the
/// initial frame or when structural churn exceeds `fullRebuildRatio`.
public final class SnapshotDeltaTracker<Key: Hashable, Payload: Equatable> {
  public let fullRebuildRatio: Double
  public private(set) var sessionGeneration: UInt64 = 1
  private var previousPayloads: [Key: Payload] = [:]
  private var previousChildOrders: [Key: [Key]] = [:]
  private var previousRootOrder: [Key] = []
  private var previousKeys: [Key] = []
  private var hasBaseline = false

  public init(fullRebuildRatio: Double = 0.7) {
    self.fullRebuildRatio = max(0.0, min(1.0, fullRebuildRatio))
  }

  public var trackedNodeCount: Int {
    previousPayloads.count
  }

  public func reset() {
    previousPayloads.removeAll(keepingCapacity: true)
    previousChildOrders.removeAll(keepingCapacity: true)
    previousRootOrder.removeAll(keepingCapacity: true)
    previousKeys.removeAll(keepingCapacity: true)
    hasBaseline = false
    sessionGeneration &+= 1
    if sessionGeneration == 0 { sessionGeneration = 1 }
  }

  // Only valid while the retained tree has the same topology. The caller
  // falls back to a full traversal on churn, before any baseline is mutated.
  func diffPayloads(_ candidates: [(key: Key, payload: Payload)]) -> SnapshotDeltaResult<Key, Payload>? {
    guard hasBaseline else { return nil }
    var changed: [(key: Key, payload: Payload)] = []
    for candidate in candidates {
      guard let old = previousPayloads[candidate.key] else { return nil }
      if old != candidate.payload { changed.append(candidate) }
    }
    if previousPayloads.count >= 8 && !changed.isEmpty
      && Double(changed.count) / Double(previousPayloads.count) >= fullRebuildRatio {
      return nil
    }
    for item in changed { previousPayloads[item.key] = item.payload }
    return SnapshotDeltaResult(
      mode: changed.isEmpty ? .noop : .delta,
      sessionGeneration: sessionGeneration,
      rootOrder: previousRootOrder,
      rootOrderChanged: false,
      upserts: changed,
      childOrders: [],
      removes: []
    )
  }

  public func diff(
    rootOrder: [Key],
    items: [SnapshotTreeItem<Key, Payload>],
    forceFull: Bool = false
  ) -> SnapshotDeltaResult<Key, Payload> {
    // Stable preorder proves membership, including the absence of removals.
    // Update only changed entries instead of rehashing every key into new tables.
    if hasBaseline && !forceFull && previousKeys.count == items.count
      && previousPayloads.count == items.count
      && items.indices.allSatisfy({ previousKeys[$0] == items[$0].key })
    {
      var upserts: [(key: Key, payload: Payload)] = []
      var orders: [(key: Key, children: [Key])] = []
      for item in items {
        if previousPayloads[item.key] != item.payload {
          upserts.append((item.key, item.payload))
        }
        if (previousChildOrders[item.key] ?? []) != item.childKeys {
          orders.append((item.key, item.childKeys))
        }
      }
      let rootsChanged = previousRootOrder != rootOrder
      let noop = !rootsChanged && upserts.isEmpty && orders.isEmpty
      if noop || items.count < 8 || Double(upserts.count) / Double(items.count) < fullRebuildRatio {
        for item in upserts { previousPayloads[item.key] = item.payload }
        for item in orders { previousChildOrders[item.key] = item.children.isEmpty ? nil : item.children }
        previousRootOrder = rootOrder
        return SnapshotDeltaResult(
          mode: noop ? .noop : .delta,
          sessionGeneration: sessionGeneration,
          rootOrder: rootOrder,
          rootOrderChanged: rootsChanged,
          upserts: upserts,
          childOrders: orders,
          removes: []
        )
      }
      return diff(rootOrder: rootOrder, items: items, forceFull: true)
    }
    previousKeys = items.map(\.key)
    var nextPayloads: [Key: Payload] = [:]
    nextPayloads.reserveCapacity(items.count)
    var nextChildOrders: [Key: [Key]] = [:]

    if !hasBaseline || forceFull {
      var allUpserts: [(key: Key, payload: Payload)] = []
      allUpserts.reserveCapacity(items.count)
      var allChildOrders: [(key: Key, children: [Key])] = []
      for item in items {
        nextPayloads[item.key] = item.payload
        allUpserts.append((item.key, item.payload))
        if !item.childKeys.isEmpty {
          nextChildOrders[item.key] = item.childKeys
          allChildOrders.append((item.key, item.childKeys))
        }
      }
      previousPayloads = nextPayloads
      previousChildOrders = nextChildOrders
      previousRootOrder = rootOrder
      hasBaseline = true
      return SnapshotDeltaResult(
        mode: .full,
        sessionGeneration: sessionGeneration,
        rootOrder: rootOrder,
        rootOrderChanged: true,
        upserts: allUpserts,
        childOrders: allChildOrders,
        removes: []
      )
    }

    var upserts: [(key: Key, payload: Payload)] = []
    var childOrders: [(key: Key, children: [Key])] = []

    for item in items {
      nextPayloads[item.key] = item.payload
      if previousPayloads[item.key] != item.payload {
        upserts.append((item.key, item.payload))
      }
      if !item.childKeys.isEmpty {
        nextChildOrders[item.key] = item.childKeys
        if previousChildOrders[item.key] != item.childKeys {
          childOrders.append((item.key, item.childKeys))
        }
      } else if previousChildOrders[item.key] != nil {
        childOrders.append((item.key, []))
      }
    }

    var removes: [Key] = []
    for oldKey in previousPayloads.keys where nextPayloads[oldKey] == nil {
      removes.append(oldKey)
    }

    let rootOrderChanged = rootOrder != previousRootOrder

    previousPayloads = nextPayloads
    previousChildOrders = nextChildOrders
    previousRootOrder = rootOrder

    if upserts.isEmpty && childOrders.isEmpty && removes.isEmpty && !rootOrderChanged {
      return SnapshotDeltaResult(
        mode: .noop,
        sessionGeneration: sessionGeneration,
        rootOrder: rootOrder,
        rootOrderChanged: false,
        upserts: [],
        childOrders: [],
        removes: []
      )
    }

    // When a navigation or screen swap replaces most of the tree, a single full
    // payload is smaller and simpler for the host than large delta + remove sets.
    let churn = items.isEmpty ? 0.0 : Double(upserts.count) / Double(items.count)
    if items.count >= 8 && churn >= fullRebuildRatio {
      var fullUpserts: [(key: Key, payload: Payload)] = []
      fullUpserts.reserveCapacity(items.count)
      var fullChildOrders: [(key: Key, children: [Key])] = []
      for item in items {
        fullUpserts.append((item.key, item.payload))
        if !item.childKeys.isEmpty {
          fullChildOrders.append((item.key, item.childKeys))
        }
      }
      return SnapshotDeltaResult(
        mode: .full,
        sessionGeneration: sessionGeneration,
        rootOrder: rootOrder,
        rootOrderChanged: true,
        upserts: fullUpserts,
        childOrders: fullChildOrders,
        removes: []
      )
    }

    return SnapshotDeltaResult(
      mode: .delta,
      sessionGeneration: sessionGeneration,
      rootOrder: rootOrder,
      rootOrderChanged: rootOrderChanged,
      upserts: upserts,
      childOrders: childOrders,
      removes: removes
    )
  }
}

/// Shared value normalization and child-ordering helpers for cross-language
/// snapshot bridge encoders (Android JNI, HarmonyOS N-API, etc.).
public enum SnapshotBridgeHelpers {
  @inline(__always)
  public static func finite(_ value: Double, fallback: Double = 0) -> Double {
    value.isFinite ? value : fallback
  }

  public static func finiteArray(_ values: [Double]) -> [Double] {
    values.map { $0.isFinite ? $0 : 0 }
  }

  @inline(__always)
  public static func argb(_ color: Color) -> UInt32 {
    color.argb
  }

  @inline(__always)
  public static func argb(_ color: Color?) -> UInt32? {
    color?.argb
  }

  @inline(__always)
  public static func clampedCornerRadius(_ radius: Double, width: Double, height: Double) -> Double {
    let clamped = max(0, min(radius, width / 2, height / 2))
    return clamped.isFinite ? clamped : 0
  }

  /// Treats CrossSwiftUIRuntime's placeholder default accent (`#0000FF`) as unset
  /// so native hosts apply their own system accent color.
  public static func resolvedTint(_ color: Color?) -> UInt32? {
    guard let color else { return nil }
    let encoded = color.argb
    return encoded == 0xFF0000FF ? nil : encoded
  }

  /// Returns `element.children` in z-order (respecting `zIndex` and `layerBehind`)
  /// without allocating or sorting when all children have default `zIndex == 0`.
  public static func orderedChildren(of element: Element) -> [Element] {
    let hasCustomZ = element.children.contains(where: { $0.props.zIndex != 0 })
    if hasCustomZ {
      let layerBehind = element.props.layerBehind
      return element.children.enumerated().sorted {
        if $0.element.props.zIndex != $1.element.props.zIndex {
          return $0.element.props.zIndex < $1.element.props.zIndex
        }
        return layerBehind ? $0.offset > $1.offset : $0.offset < $1.offset
      }.map(\.element)
    }
    return element.props.layerBehind ? Array(element.children.reversed()) : element.children
  }
}

/// Content-deduplicating CSS rule registry that assigns compact class names
/// (`cs-0`, `cs-1`, ...) to canonical CSS declaration blocks and batches newly
/// synthesized rules for single-shot stylesheet injection.
///
/// Capacity is strictly bounded by `maxRuleCount` so high-entropy animated
/// properties can never leak unbounded `<style>` rules.
public final class CSSStyleDeduplicator {
  public let classPrefix: String
  public let maxRuleCount: Int
  public private(set) var generation: UInt64 = 1
  public private(set) var didOverflow: Bool = false
  private var didResetSinceLastDrain: Bool = false
  private var classesByDeclaration: [String: String] = [:]
  private var pendingRules: [String] = []
  private var nextIndex: Int = 0

  public init(classPrefix: String = "cs-", maxRuleCount: Int = 4096) {
    self.classPrefix = classPrefix
    self.maxRuleCount = max(1, maxRuleCount)
  }

  public var ruleCount: Int {
    classesByDeclaration.count
  }

  public var isAtCapacity: Bool {
    classesByDeclaration.count >= maxRuleCount
  }

  /// Returns the deduplicated class name for `declarations`, queuing a new CSS
  /// rule only on first sight. Returns `nil` when `declarations` is empty or
  /// when `maxRuleCount` has been reached (caller should fall back to inline styles).
  public func tryClassName(for declarations: String) -> String? {
    guard !declarations.isEmpty else { return nil }
    if let existing = classesByDeclaration[declarations] {
      return existing
    }
    if classesByDeclaration.count >= maxRuleCount {
      didOverflow = true
      return nil
    }
    let name = "\(classPrefix)\(nextIndex)"
    nextIndex += 1
    classesByDeclaration[declarations] = name
    pendingRules.append(".\(name){\(declarations)}")
    return name
  }

  /// Returns the deduplicated class name for `declarations`, queuing a new CSS
  /// rule only on first sight. Returns an empty string for empty declarations
  /// or when `maxRuleCount` has been reached.
  public func className(for declarations: String) -> String {
    tryClassName(for: declarations) ?? ""
  }

  /// Drains CSS rules created since the previous flush.
  public func drainPendingRules() -> [String] {
    didResetSinceLastDrain = false
    guard !pendingRules.isEmpty else { return [] }
    let batch = pendingRules
    pendingRules.removeAll(keepingCapacity: true)
    return batch
  }

  /// Drains pending rules alongside a flag indicating whether `reset()` cleared
  /// previously flushed rules since the last drain.
  public func drainBatch() -> (didReset: Bool, rules: [String]) {
    let wasReset = didResetSinceLastDrain
    didResetSinceLastDrain = false
    guard !pendingRules.isEmpty else { return (wasReset, []) }
    let batch = pendingRules
    pendingRules.removeAll(keepingCapacity: true)
    return (wasReset, batch)
  }

  public func reset() {
    classesByDeclaration.removeAll(keepingCapacity: true)
    pendingRules.removeAll(keepingCapacity: true)
    nextIndex = 0
    didOverflow = false
    didResetSinceLastDrain = true
    generation &+= 1
    if generation == 0 { generation = 1 }
  }
}
