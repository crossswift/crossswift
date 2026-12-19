#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
/// Compact cross-boundary summary of a mounted native node's visual, content,
/// control, and interaction properties for incremental bridge hosts (Web,
/// Android, HarmonyOS).
public struct NativeBridgePropsSummary: Equatable {
  public var text: String
  public var placeholder: String
  public var font: Font?
  public var foreground: Color?
  public var background: Color?
  public var borderColor: Color?
  public var borderWidth: Double
  public var cornerRadius: Double
  public var opacity: Double
  public var visible: Bool
  public var enabled: Bool
  public var hitTesting: Bool
  public var clipped: Bool
  public var boolValue: Bool
  public var doubleValue: Double
  public var minValue: Double
  public var maxValue: Double
  public var selectedIndex: Int
  public var pickerItems: [String]
  public var imagePath: String
  public var scrollAxes: Axis.Set
  public var virtualListCount: Int
  public var virtualListAxis: Axis
  public var accessibilityLabel: String
  public var hasTapAction: Bool
  public var hasDoubleTapAction: Bool
  public var hasHoverAction: Bool
  public var hasSecondaryAction: Bool
  public var hasDragAction: Bool
  public var hasTextAction: Bool

  public init(props: NativeNodeProps) {
    self.text = props.text
    self.placeholder = props.placeholder
    self.font = props.font
    self.foreground = props.foreground
    self.background = props.background
    self.borderColor = props.borderColor
    self.borderWidth = props.borderWidth
    self.cornerRadius = props.cornerRadius
    self.opacity = props.opacity
    self.visible = props.visible
    self.enabled = props.enabled
    self.hitTesting = props.hitTesting
    self.clipped = props.clipped
    self.boolValue = props.boolValue
    self.doubleValue = props.doubleValue
    self.minValue = props.minValue
    self.maxValue = props.maxValue
    self.selectedIndex = props.selectedIndex
    self.pickerItems = props.pickerItems
    self.imagePath = props.imagePath
    self.scrollAxes = props.scrollAxes
    self.virtualListCount = props.virtualListCount
    self.virtualListAxis = props.virtualListAxis
    self.accessibilityLabel = props.accessibilityLabel
    self.hasTapAction = props.hasTapAction
    self.hasDoubleTapAction = props.hasDoubleTapAction
    self.hasHoverAction = props.hasHoverAction
    self.hasSecondaryAction = props.hasSecondaryAction
    self.hasDragAction = props.hasDragAction
    self.hasTextAction = props.hasTextAction
  }
}

/// Snapshot payload for one mounted node emitted by ``NativeTreeDeltaEncoder``.
public struct NativeBridgeNodeSnapshot: Equatable {
  public var id: NativeNodeID
  public var kind: NativeNodeKind
  public var frame: Rect
  public var scrollContentSize: Size?
  public var props: NativeBridgePropsSummary

  public init(
    id: NativeNodeID,
    kind: NativeNodeKind,
    frame: Rect,
    scrollContentSize: Size? = nil,
    props: NativeBridgePropsSummary
  ) {
    self.id = id
    self.kind = kind
    self.frame = frame
    self.scrollContentSize = scrollContentSize
    self.props = props
  }
}

/// Tri-state incremental wire batch (`noop` / `delta` / `full`) produced from a
/// retained ``NativeTreeSession`` for cross-boundary bridge hosts.
public struct NativeTreeDeltaBatch {
  public let mode: SnapshotDeltaMode
  public let sessionGeneration: UInt64
  public let rootOrder: [NativeNodeID]
  public let rootOrderChanged: Bool
  public let upserts: [NativeBridgeNodeSnapshot]
  public let childOrders: [(id: NativeNodeID, children: [NativeNodeID])]
  public let removes: [NativeNodeID]

  public init(
    mode: SnapshotDeltaMode,
    sessionGeneration: UInt64,
    rootOrder: [NativeNodeID],
    rootOrderChanged: Bool,
    upserts: [NativeBridgeNodeSnapshot],
    childOrders: [(id: NativeNodeID, children: [NativeNodeID])],
    removes: [NativeNodeID]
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

/// Stateful tri-state incremental bridge emitter over `NativeTreeSession`,
/// backed by ``SnapshotDeltaTracker`` (70% high-churn `.full` fallback +
/// session-generation resync per `specs/performance.md` §6.2).
@MainActor
public final class NativeTreeDeltaEncoder {
  private weak var changes: NativeTreeSession.BridgeChanges?
  private let tracker: SnapshotDeltaTracker<NativeNodeID, NativeBridgeNodeSnapshot>

  /// Monotonically increasing session generation for desync detection and resync handshakes.
  public private(set) var sessionGeneration: UInt64 = 1

  public var trackedNodeCount: Int {
    tracker.trackedNodeCount
  }

  public init(fullRebuildRatio: Double = 0.7) {
    self.tracker = SnapshotDeltaTracker(fullRebuildRatio: fullRebuildRatio)
  }

  /// Advances `sessionGeneration` and clears the diff baseline so the next
  /// `encode(...)` emits a `.full` snapshot (e.g. on host mount, reconnect, or desync).
  @discardableResult
  public func bumpSessionGeneration() -> UInt64 {
    sessionGeneration &+= 1
    if sessionGeneration == 0 { sessionGeneration = 1 }
    changes = nil
    tracker.reset()
    return sessionGeneration
  }

  /// Clears the diff baseline without changing `sessionGeneration`.
  public func reset() {
    changes = nil
    tracker.reset()
  }

  /// Encodes the current retained tree in `session` into a tri-state ``NativeTreeDeltaBatch``.
  ///
  /// Passing an `acknowledgedGeneration` that does not match `sessionGeneration`
  /// forces a `.full` resync snapshot.
  func encode(
    session: NativeTreeSession,
    acknowledgedGeneration: UInt64? = nil,
    forceFull: Bool = false
  ) -> NativeTreeDeltaBatch {
    let needsResync = forceFull || (acknowledgedGeneration != nil && acknowledgedGeneration != sessionGeneration)
    if !needsResync, let changes, changes === session.bridgeChanges {
      // Keep the previous depth-first order even after multiple unencoded
      // commits. Virtual slots are not part of the exported snapshot.
      var candidates: [(key: NativeNodeID, payload: NativeBridgeNodeSnapshot)] = []
      for id in changes.dirty where changes.positions[id] != nil {
        if let node = session.node(for: id) { candidates.append((id, node.snapshot)) }
      }
      candidates.sort { changes.positions[$0.key]! < changes.positions[$1.key]! }
      if let delta = tracker.diffPayloads(candidates) {
        changes.dirty.removeAll(keepingCapacity: true)
        return batch(delta)
      }
    }
    let snapshot = session.collectSnapshotTree()
    let journal = NativeTreeSession.BridgeChanges(snapshot.items)
    session.bridgeChanges = journal
    changes = journal
    return batch(tracker.diff(
      rootOrder: snapshot.rootOrder, items: snapshot.items, forceFull: needsResync))
  }

  private func batch(
    _ diff: SnapshotDeltaResult<NativeNodeID, NativeBridgeNodeSnapshot>
  ) -> NativeTreeDeltaBatch {
    return NativeTreeDeltaBatch(
      mode: diff.mode,
      sessionGeneration: sessionGeneration,
      rootOrder: diff.rootOrder,
      rootOrderChanged: diff.rootOrderChanged,
      upserts: diff.upserts.map(\.payload),
      childOrders: diff.childOrders.map { (id: $0.key, children: $0.children) },
      removes: diff.removes
    )
  }
}
