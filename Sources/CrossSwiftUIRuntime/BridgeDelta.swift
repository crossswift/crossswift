#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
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
  public let rootOrder: [Key]
  public let rootOrderChanged: Bool
  public let upserts: [(key: Key, payload: Payload)]
  public let childOrders: [(key: Key, children: [Key])]
  public let removes: [Key]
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
      mode: changed.isEmpty ? .noop : .delta, rootOrder: previousRootOrder,
      rootOrderChanged: false, upserts: changed, childOrders: [], removes: [])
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
          mode: noop ? .noop : .delta, rootOrder: rootOrder, rootOrderChanged: rootsChanged,
          upserts: upserts, childOrders: orders, removes: [])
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
        rootOrder: rootOrder,
        rootOrderChanged: true,
        upserts: fullUpserts,
        childOrders: fullChildOrders,
        removes: []
      )
    }

    return SnapshotDeltaResult(
      mode: .delta,
      rootOrder: rootOrder,
      rootOrderChanged: rootOrderChanged,
      upserts: upserts,
      childOrders: childOrders,
      removes: removes
    )
  }
}

/// Content-deduplicating CSS rule registry that assigns compact class names
/// (`cs-0`, `cs-1`, ...) to canonical CSS declaration blocks and batches newly
/// synthesized rules for single-shot stylesheet injection.
public final class CSSStyleDeduplicator {
  public let classPrefix: String
  private var classesByDeclaration: [String: String] = [:]
  private var pendingRules: [String] = []
  private var nextIndex: Int = 0

  public init(classPrefix: String = "cs-") {
    self.classPrefix = classPrefix
  }

  public var ruleCount: Int {
    classesByDeclaration.count
  }

  /// Returns the deduplicated class name for `declarations`, queuing a new CSS
  /// rule only on first sight. Returns an empty string for empty declarations.
  public func className(for declarations: String) -> String {
    guard !declarations.isEmpty else { return "" }
    if let existing = classesByDeclaration[declarations] {
      return existing
    }
    let name = "\(classPrefix)\(nextIndex)"
    nextIndex += 1
    classesByDeclaration[declarations] = name
    pendingRules.append(".\(name){\(declarations)}")
    return name
  }

  /// Drains CSS rules created since the previous flush.
  public func drainPendingRules() -> [String] {
    guard !pendingRules.isEmpty else { return [] }
    let batch = pendingRules
    pendingRules.removeAll(keepingCapacity: true)
    return batch
  }

  public func reset() {
    classesByDeclaration.removeAll(keepingCapacity: true)
    pendingRules.removeAll(keepingCapacity: true)
    nextIndex = 0
  }
}
