import CrossUICore

/// Deterministic metrics for tests and backends without a text measurer.
/// Windows supplies real font measurement to LayoutEngine instead.

/// Optional refinement for built-in `_LayoutBridge` implementations (such as
/// `GridLayout` / `HGridLayout`) that know their axis-filling behavior in O(1)
/// without probing `measure(...)` three times across all child tiles.
protocol _FillsHintingLayoutBridge: _LayoutBridge {
  func fills(horizontal: Bool) -> Bool?
}

extension _LayoutBridge {
  func fills(horizontal: Bool) -> Bool? {
    (self as? any _FillsHintingLayoutBridge)?.fills(horizontal: horizontal)
  }
}

/// A proposal-based layout shared by deterministic tests and native drawing.
public struct TextMetrics: Equatable {
  public var characterWidth: Double
  public var lineHeight: Double
  public var buttonHorizontalPadding: Double
  public var buttonVerticalPadding: Double

  public init(
    characterWidth: Double = 8,
    lineHeight: Double = 20,
    buttonHorizontalPadding: Double = 12,
    buttonVerticalPadding: Double = 6
  ) {
    self.characterWidth = characterWidth
    self.lineHeight = lineHeight
    self.buttonHorizontalPadding = buttonHorizontalPadding
    self.buttonVerticalPadding = buttonVerticalPadding
  }

  public static let `default` = TextMetrics()
}
public struct LayoutEngine {
  private final class Cache {
    enum Flexibility { case horizontal, vertical, both, neither }
    struct TextKey: Hashable {
      let text: String
      let font: Font?
      let width: Double?
      let limit: Int?
      let spacing: Double
      let tracking: Double
      let truncation: Text.TruncationMode
    }
    struct TextLayout {
      let text: String
      let size: Size
    }
    struct PlacedNode {
      let kind: ElementKind
      let frame: Rect
      let hasOverflow: Bool
      let text: String?
      let renderedText: String?
      let scrollOffset: Point
      let children: [PlacedNode]

      init(_ element: Element) {
        self.kind = element.kind
        self.frame = element.frame
        self.hasOverflow = element.hasOverflow
        self.text = element.kind == .text ? element.props.text : nil
        self.renderedText = element.props.renderedText
        self.scrollOffset = element.props.scrollOffset
        self.children = element.children.map(PlacedNode.init)
      }
    }
    struct Placement {
      let offered: Rect
      let scrollViewport: Rect?
      let layoutContext: [AnyHashable: CGPoint]
      let tree: PlacedNode

      init(offered: Rect, scrollViewport: Rect?, element: Element) {
        self.offered = offered
        self.scrollViewport = scrollViewport
        self.layoutContext = element.layoutContext
        self.tree = PlacedNode(element)
      }
    }
    struct Identity {
      let kind: ElementKind
      let input: Element.PropertySnapshot
      var props: NodeProps {
        _read { yield input.value }
      }
      let children: [Int]
      let id: Int
      let revision: Int
      let virtualListRevision: UInt64
    }
    /// A live layout identity can see indefinitely many distinct proposals
    /// during an interactive resize. Only retain the most recent eight misses.
    struct Measurements {
      var entries: [(ProposedViewSize, Size)] = []
      var nextReplacement: Int?

      func size(for proposal: ProposedViewSize) -> Size? {
        for (existing, size) in entries {
          if existing.width == proposal.width && existing.height == proposal.height {
            return size
          }
        }
        return nil
      }

      mutating func record(_ proposal: ProposedViewSize, size: Size) {
        if entries.count < 8 {
          entries.append((proposal, size))
        } else {
          let slot = nextReplacement ?? 0
          entries[slot] = (proposal, size)
          nextReplacement = (slot + 1) % entries.count
        }
      }
    }
    struct VirtualListMeasureKey: Hashable {
      let sourceKey: AnyHashable
      let revision: UInt64
      let offeredWidth: Double?
      let offeredHeight: Double?
    }
    var nextID = 1
    var identities: [Int: Identity] = [:]
    var measurements: [Int: Measurements] = [:]
    var flexibility: [Int: Flexibility] = [:]
    var placements: [Int: Placement] = [:]
    var geometryContent: [Int: Element] = [:]
    var geometryNormalized: [Int: Element] = [:]
    let text: TwoGenerationCache<TextKey, TextLayout>
    let singleLineText: TwoGenerationCache<TextMetricKey, Size>
    let textMeasure: TwoGenerationCache<TextMeasureRequest, Size>
    let controlMeasure: TwoGenerationCache<ControlMeasureRequest, Size>
    let virtualListMeasure: TwoGenerationCache<VirtualListMeasureKey, Size>
    let fallbackMeasurer: DeterministicLeafMeasurer
    var timings: [String: Double] = [:]
    var passes = 0
    var lastSweptRoot = 0
    var lastSweptNextID = 0
    var sweepCount = 0
    init() {
      text = TwoGenerationCache<TextKey, TextLayout>(generationLimit: 2048)
      singleLineText = TwoGenerationCache<TextMetricKey, Size>(generationLimit: 2048)
      textMeasure = TwoGenerationCache<TextMeasureRequest, Size>(generationLimit: 2048)
      controlMeasure = TwoGenerationCache<ControlMeasureRequest, Size>(generationLimit: 512)
      virtualListMeasure = TwoGenerationCache<VirtualListMeasureKey, Size>(generationLimit: 256)
      fallbackMeasurer = DeterministicLeafMeasurer()
    }
    init(sharingLeafCachesFrom parent: Cache) {
      text = parent.text
      singleLineText = parent.singleLineText
      textMeasure = parent.textMeasure
      controlMeasure = parent.controlMeasure
      virtualListMeasure = parent.virtualListMeasure
      fallbackMeasurer = parent.fallbackMeasurer
    }
    func reset() {
      lastSweptRoot = 0
      lastSweptNextID = 0
      identities.removeAll()
      measurements.removeAll()
      flexibility.removeAll()
      placements.removeAll()
      geometryContent.removeAll()
      geometryNormalized.removeAll()
      text.removeAll()
      singleLineText.removeAll()
      textMeasure.removeAll()
      controlMeasure.removeAll()
      virtualListMeasure.removeAll()
      fallbackMeasurer.invalidateCaches()
    }
  }
  private let cache: Cache
  private final class Pass {
    let animator: LayoutAnimator?
    let evaluations: EvaluationGraph?
    let mountedGeometryChildren: [Int: Element]
    let renderPass: Int
    let now: TimeInterval
    let viewportSize: Size
    var activeSafeAreaInsets: EdgeInsets
    init(
      animator: LayoutAnimator? = nil,
      evaluations: EvaluationGraph? = nil,
      mountedGeometryChildren: [Int: Element] = [:],
      renderPass: Int = 0,
      now: TimeInterval = 0,
      viewportSize: Size = .zero,
      safeAreaInsets: EdgeInsets = .zero
    ) {
      self.animator = animator
      self.evaluations = evaluations
      self.mountedGeometryChildren = mountedGeometryChildren
      self.renderPass = renderPass
      self.now = now
      self.viewportSize = viewportSize
      self.activeSafeAreaInsets = safeAreaInsets
    }
    // IDs are allocated sequentially but never recycled. A bitmap centered on
    // the first live ID handles dense subtrees without hashing. Sparse IDs use
    // a set so capacity depends only on the tree, never the lifetime ID range.
    struct LiveIDs {
      private var base: Int?
      private var bits: [UInt64] = []
      private var sparse: Set<Int> = []

      mutating func reserveCapacity(_ count: Int) {
        // One byte per cached ID allows gaps between neighboring subtrees.
        bits = Array(repeating: 0, count: count / 8 + 1)
      }

      mutating func insert(_ id: Int) {
        let origin = base ?? (id &- (bits.count * 32))
        base = origin
        let offset = id &- origin
        let word = offset >> 6
        if bits.indices.contains(word) {
          bits[word] |= 1 &<< offset
        } else {
          sparse.insert(id)
        }
      }

      func contains(_ id: Int) -> Bool {
        guard let base else { return false }
        let offset = id &- base
        let word = offset >> 6
        if bits.indices.contains(word) { return bits[word] & (1 &<< offset) != 0 }
        return sparse.contains(id)
      }
    }
    var liveViews = LiveIDs()
    var liveMeasurements = LiveIDs()
    var dirtyBoundaries = Set<Int>()
    var boundarySubtreeIDs = Set<Int>()
    var geometryMilliseconds = 0.0
    var activeScrollContentOrigin: CGPoint?
    var activeScrollViewport: Rect?
    var viewportFillingVirtualList: ObjectIdentifier?
    var viewportFillingChainIDs: [Int] = []
    var needsLazyViewportRefinement = false
    var gridWidthChanges = 0
    /// Pass-scoped memoization tables for `boundedFlexMax` and standalone
    /// un-identified `measure(...)` subtrees (negative `layoutID`s).
    var localMeasurements: [Int: Cache.Measurements] = [:]
    var localFlexibility: [Int: Cache.Flexibility] = [:]
    var boundedFlexMaxH: [Int: Double?] = [:]
    var boundedFlexMaxV: [Int: Double?] = [:]
    var nextLocalID: Int = -1
  }
  private var pass: Pass?

  func gridWidthChanged() {
    pass?.gridWidthChanges += 1
    pass?.needsLazyViewportRefinement = true
  }
  public var lastTimings: [String: Double] { cache.timings }
  public var metrics: TextMetrics {
    didSet {
      cache.fallbackMeasurer.metrics = metrics
      cache.reset()
    }
  }
  public var textMeasurer: ((String, Font) -> Size)? {
    didSet {
      cache.fallbackMeasurer.singleLineTextMeasurer = textMeasurer
      cache.reset()
    }
  }
  public var leafMeasurer: (any LeafMeasurer)? {
    didSet { cache.reset() }
  }
  public init(
    metrics: TextMetrics = .default,
    textMeasurer: ((String, Font) -> Size)? = nil,
    leafMeasurer: (any LeafMeasurer)? = nil
  ) {
    self.cache = Cache()
    self.metrics = metrics
    self.textMeasurer = textMeasurer
    self.leafMeasurer = leafMeasurer
    cache.fallbackMeasurer.metrics = metrics
    cache.fallbackMeasurer.singleLineTextMeasurer = textMeasurer
  }
  private init(
    sharingLeafCachesFrom parent: LayoutEngine
  ) {
    self.cache = Cache(sharingLeafCachesFrom: parent.cache)
    self.metrics = parent.metrics
    self.textMeasurer = parent.textMeasurer
    self.leafMeasurer = parent.leafMeasurer
  }
  func makeChildEngineSharingLeafCaches() -> LayoutEngine {
    LayoutEngine(sharingLeafCachesFrom: self)
  }
  public func invalidateMeasurements() {
    cache.reset()
    leafMeasurer?.invalidateCaches()
  }
  /// Measures a structured text request through the active ``LeafMeasurer`` (or
  /// deterministic fallback) backed by a 2048-entry two-generation cache.
  public func measureText(_ request: TextMeasureRequest) -> Size {
    measureTextCached(request, using: leafMeasurer ?? cache.fallbackMeasurer)
  }
  /// Measures a structured native control request through the active ``LeafMeasurer``
  /// (or deterministic fallback) backed by a 512-entry two-generation cache.
  public func measureControl(_ request: ControlMeasureRequest) -> Size {
    measureControlCached(request, using: leafMeasurer ?? cache.fallbackMeasurer)
  }
  var cacheSweepCount: Int { cache.sweepCount }
  var proposalCount: Int {
    cache.measurements.values.reduce(0) { $0 + $1.entries.count }
  }
  package var textMeasureCacheCount: Int { cache.textMeasure.count }
  package var controlMeasureCacheCount: Int { cache.controlMeasure.count }
  public func measuredSize(of element: Element) -> Size { measure(element) }
  public func sizeThatFits(_ element: Element, proposal: ProposedViewSize) -> CGSize {
    let s = measure(element, proposal)
    return CGSize(width: s.width, height: s.height)
  }
  /// Re-run opaque layout placement before retaining translated content. A
  /// custom Layout may depend on bounds.origin; never assume it is invariant.
  func canTranslateScroll(_ element: Element, dx: Double, dy: Double) -> Bool {
    if !element.hasDynamicLayout { return true }
    if element.geometrySnapshot?.dependsOnPosition == true { return false }
    if element.kind == .presentation && element.children.count > 1 { return false }
    if let layout = element.layout, !element.children.isEmpty, !layout.translatesWithBounds {
      var engine = self
      engine.pass = Pass()
      let bounds = CGRect(
        x: element.frame.minX + dx, y: element.frame.minY + dy,
        width: element.frame.width, height: element.frame.height)
      let next = layout.placements(bounds, children: element.children, engine: engine)
      guard next.count == element.customLayoutFrames.count else { return false }
      for (actual, old) in zip(next, element.customLayoutFrames) {
        let expected = old.offsetBy(dx: dx, dy: dy)
        if abs(actual.minX - expected.minX) > 1e-8 || abs(actual.minY - expected.minY) > 1e-8
          || abs(actual.width - expected.width) > 1e-8
          || abs(actual.height - expected.height) > 1e-8
        {
          return false
        }
      }
    }
    return element.children.allSatisfy { canTranslateScroll($0, dx: dx, dy: dy) }
  }
  public func layout(root: inout Element, in size: Size) {
    _ = layout(root: &root, in: size, animator: nil, renderPass: 0, now: 0)
  }
  @discardableResult
  func layout(
    root: inout Element,
    in size: Size,
    safeAreaInsets: EdgeInsets = .zero,
    animator: LayoutAnimator?,
    evaluations: EvaluationGraph? = nil,
    mountedGeometryChildren: [Int: Element] = [:],
    previous: Element? = nil,
    renderPass: Int,
    now: TimeInterval
  ) -> Bool {
    var engine = self
    cache.passes += 1
    // IDs are never recycled. Reclaim obsolete proposals and snapshots in
    // bounded batches instead of rebuilding three dictionaries on every tick.
    engine.pass = Pass(
      animator: animator,
      evaluations: evaluations,
      mountedGeometryChildren: mountedGeometryChildren,
      renderPass: renderPass,
      now: now,
      viewportSize: size,
      safeAreaInsets: safeAreaInsets)
    var started = Date.timeIntervalSinceReferenceDate
    _ = engine.identify(&root, previousGeometry: previous)
    cache.timings["identify"] = (Date.timeIntervalSinceReferenceDate - started) * 1000
    started = Date.timeIntervalSinceReferenceDate
    engine.layoutRoot(root: &root, in: size, safeAreaInsets: safeAreaInsets)
    cache.timings["place"] = (Date.timeIntervalSinceReferenceDate - started) * 1000
    cache.timings["geometry"] = engine.pass?.geometryMilliseconds ?? 0
    started = Date.timeIntervalSinceReferenceDate
    // A static parent's layout identity depends on all child layout IDs.
    // Geometry builders and fixed boundaries can replace descendants without
    // changing that ID. Disable the shortcut until the next full sweep.
    if root.hasDynamicLayout || !engine.pass!.dirtyBoundaries.isEmpty || evaluations == nil {
      cache.lastSweptRoot = 0
    }
    if cache.passes % 8 == 0, let pass = engine.pass,
      cache.lastSweptRoot != root.layoutID || cache.lastSweptNextID != cache.nextID
    {
      cache.sweepCount += 1
      cache.lastSweptRoot = root.hasDynamicLayout || evaluations == nil ? 0 : root.layoutID
      cache.lastSweptNextID = cache.nextID
      pass.liveViews.reserveCapacity(cache.identities.count)
      pass.liveMeasurements.reserveCapacity(cache.measurements.count)
      engine.retainIdentities(root, in: pass)
      for key in cache.identities.keys.filter({ !engine.pass!.liveViews.contains($0) }) {
        cache.identities.removeValue(forKey: key)
      }
      for key in cache.geometryNormalized.keys.filter({ !engine.pass!.liveViews.contains($0) }) {
        cache.geometryNormalized.removeValue(forKey: key)
      }
      for key in cache.measurements.keys.filter({ !engine.pass!.liveMeasurements.contains($0) }) {
        cache.measurements.removeValue(forKey: key)
      }
      for key in cache.flexibility.keys.filter({ !engine.pass!.liveMeasurements.contains($0) }) {
        cache.flexibility.removeValue(forKey: key)
      }
      for key in cache.placements.keys.filter({ !engine.pass!.liveMeasurements.contains($0) }) {
        cache.placements.removeValue(forKey: key)
      }
      for key in cache.geometryContent.keys.filter({ !engine.pass!.liveMeasurements.contains($0) })
      {
        cache.geometryContent.removeValue(forKey: key)
      }
    }
    cache.timings["prune"] = (Date.timeIntervalSinceReferenceDate - started) * 1000
    return engine.pass!.needsLazyViewportRefinement
  }
  private func isFixedRelayoutBoundary(_ element: Element) -> Bool {
    guard !element.children.isEmpty,
      !element.hasDynamicLayout,
      !element.hasPresentation,
      !element.hasPreferences,
      element.layout == nil,
      element.lazyCacheKey == nil,
      element.horizontalGuides.isEmpty,
      element.verticalGuides.isEmpty
    else { return false }
    let p = element.props
    guard let fw = p.frameWidth, let fh = p.frameHeight,
      fw.isFinite, fh.isFinite, fw >= 0, fh >= 0,
      !p.hasAspectConstraint,
      !p.fillWidth,
      !p.fillHeight,
      p.gridUnsizedAxes.isEmpty
    else { return false }
    func subtreeSafe(_ node: Element) -> Bool {
      if node.lazyCacheKey != nil || !node.horizontalGuides.isEmpty || !node.verticalGuides.isEmpty {
        return false
      }
      for child in node.children where !subtreeSafe(child) {
        return false
      }
      return true
    }
    return subtreeSafe(element)
  }
  private func leafMeasuresUnchanged(_ element: Element, previousID: Int) -> Bool {
    guard element.children.isEmpty,
      element.kind == .text || element.kind == .button,
      let record = cache.measurements[previousID],
      // An evicted proposal may still have influenced an ancestor's layout.
      record.nextReplacement == nil,
      !record.entries.isEmpty
    else { return false }
    for (proposal, expected) in record.entries {
      let measured = measureUncached(element, proposal)
      if abs(measured.width - expected.width) > 1e-6 || abs(measured.height - expected.height) > 1e-6 {
        return false
      }
    }
    return true
  }
  @discardableResult
  private func identify(_ element: inout Element, previousGeometry: Element? = nil) -> Bool {
    guard let pass else { return false }
    if element.reusesLayout {
      return false
    }
    let previous = previousGeometry.flatMap { $0.kind == element.kind ? $0 : nil }
    var dynamic =
      element.geometryBuilder != nil
      || (element.kind == .presentation && element.children.count > 1)
      || (!element.children.isEmpty && element.layout?.translatesWithBounds == false)
      || element.scrollTarget != nil || !element.scrollGeometryHandlers.isEmpty
      || !element.geometryChangeHandlers.isEmpty
    var presentation = element.kind == .presentation && element.children.count > 1
    var preferences =
      element.geometryBuilder != nil || !element.preferences.isEmpty
      || !element.anchorPreferences.isEmpty
      || element.preferenceAction != nil || !element.preferenceTransforms.isEmpty
    var lazyCache = element.lazyCacheKey != nil
    var horizontalGuides = !element.horizontalGuides.isEmpty
    var childNeedsLocalPatch = false
    for i in element.children.indices {
      // Reused children already carry their aggregate layout flags and IDs.
      // Avoid materializing a previous Element and opening a mutable array
      // access for each unchanged sibling.
      if !element.children[i].reusesLayout {
        let priorChild = previous.flatMap { i < $0.children.count ? $0.children[i] : nil }
        if identify(&element.children[i], previousGeometry: priorChild) {
          childNeedsLocalPatch = true
        }
      }
      dynamic = dynamic || element.children[i].hasDynamicLayout
      presentation = presentation || element.children[i].hasPresentation
      preferences = preferences || element.children[i].hasPreferences
      lazyCache = lazyCache || element.children[i].hasLazyCache
      horizontalGuides = horizontalGuides || element.children[i].hasHorizontalGuides
    }
    element.hasDynamicLayout = dynamic
    element.hasPresentation = presentation
    element.hasPreferences = preferences
    element.hasLazyCache = lazyCache
    element.hasHorizontalGuides = horizontalGuides
    let opaqueLayout =
      element.layout != nil || element.kind == .hostedView
      || !element.horizontalGuides.isEmpty || !element.verticalGuides.isEmpty
    var needsLocalPatch = childNeedsLocalPatch
    let virtualRev = element.virtualListSource?.revision ?? 0
    if element.evaluationID != 0,
      let previous = cache.identities[element.evaluationID],
      !opaqueLayout || previous.revision == element.evaluationRevision,
      previous.kind == element.kind
    {
      let virtualSourceMatches =
        element.kind != .virtualList || previous.virtualListRevision == virtualRev
      let childrenMatch =
        virtualSourceMatches
        && previous.children.count == element.children.count
        && previous.children.indices.allSatisfy { previous.children[$0] == element.children[$0].layoutID }
      if childrenMatch && sameSizing(previous.props, element.props) {
        element.layoutID = previous.id
      } else if !opaqueLayout && !dynamic && childrenMatch
        && sameSizingIgnoringText(previous.props, element.props)
        && leafMeasuresUnchanged(element, previousID: previous.id)
      {
        element.layoutID = previous.id
        needsLocalPatch = true
        cache.identities[element.evaluationID] = Cache.Identity(
          kind: element.kind, input: Element.PropertySnapshot(element), children: previous.children,
          id: previous.id, revision: element.evaluationRevision,
          virtualListRevision: virtualRev)
      } else if !opaqueLayout && sameSizing(previous.props, element.props)
        && isFixedRelayoutBoundary(element)
      {
        element.layoutID = previous.id
        pass.dirtyBoundaries.insert(previous.id)
        needsLocalPatch = true
        cache.identities[element.evaluationID] = Cache.Identity(
          kind: element.kind, input: Element.PropertySnapshot(element), children: element.children.map(\.layoutID),
          id: previous.id, revision: element.evaluationRevision,
          virtualListRevision: virtualRev)
      } else {
        element.layoutID = cache.nextID
        cache.nextID += 1
        cache.identities[element.evaluationID] = Cache.Identity(
          kind: element.kind, input: Element.PropertySnapshot(element), children: element.children.map(\.layoutID),
          id: element.layoutID, revision: element.evaluationRevision,
          virtualListRevision: virtualRev)
      }
    } else if element.evaluationID == 0, let previous, !opaqueLayout, previous.layoutID != 0 {
      let virtualSourceMatches =
        element.kind != .virtualList
        || previous.virtualListSource?.revision == element.virtualListSource?.revision
      let childrenMatch =
        element.kind == .geometry
        || (virtualSourceMatches
          && previous.children.count == element.children.count
          && previous.children.indices.allSatisfy {
            previous.children[$0].layoutID == element.children[$0].layoutID
          })
      if childrenMatch && sameSizing(previous.props, element.props) {
        element.layoutID = previous.layoutID
      } else if !dynamic && childrenMatch
        && sameSizingIgnoringText(previous.props, element.props)
        && leafMeasuresUnchanged(element, previousID: previous.layoutID)
      {
        element.layoutID = previous.layoutID
        needsLocalPatch = true
      } else if sameSizing(previous.props, element.props) && isFixedRelayoutBoundary(element) {
        element.layoutID = previous.layoutID
        pass.dirtyBoundaries.insert(previous.layoutID)
        needsLocalPatch = true
      } else {
        element.layoutID = cache.nextID
        cache.nextID += 1
      }
    } else {
      element.layoutID = cache.nextID
      cache.nextID += 1
      if element.evaluationID != 0 {
        cache.identities[element.evaluationID] = Cache.Identity(
          kind: element.kind, input: Element.PropertySnapshot(element), children: element.children.map(\.layoutID),
          id: element.layoutID,
          revision: element.evaluationRevision,
          virtualListRevision: virtualRev)
      }
    }
    if needsLocalPatch && element.layoutID != 0 {
      pass.boundarySubtreeIDs.insert(element.layoutID)
    }
    return needsLocalPatch
  }
  private func retainIdentities(_ element: Element, in pass: Pass) {
    pass.liveViews.insert(element.evaluationID)
    pass.liveMeasurements.insert(element.layoutID)
    for child in element.children { retainIdentities(child, in: pass) }
  }
  private func sameSizing(_ a: NodeProps, _ b: NodeProps) -> Bool {
    a.text == b.text && sameSizingIgnoringText(a, b)
  }
  private func sameTextRunsLayout(_ a: [NativeTextRun], _ b: [NativeTextRun]) -> Bool {
    guard a.count == b.count else { return false }
    if a.isEmpty { return true }
    for (lhs, rhs) in zip(a, b) {
      if lhs.text != rhs.text || lhs.font != rhs.font || lhs.tracking != rhs.tracking {
        return false
      }
    }
    return true
  }
  private func sameSizingIgnoringText(_ a: NodeProps, _ b: NodeProps) -> Bool {
    a.font == b.font && a.controlSize == b.controlSize
      && a.lineLimit == b.lineLimit && a.minLineLimit == b.minLineLimit
      && a.lineSpacing == b.lineSpacing && a.truncationMode == b.truncationMode
      && a.tracking == b.tracking && sameTextRunsLayout(a.textRuns, b.textRuns)
      && a.placeholder == b.placeholder && a.plainTextField == b.plainTextField
      && a.hasDesktopFieldChrome == b.hasDesktopFieldChrome
      && a.autoGrowsMultiline == b.autoGrowsMultiline
      && a.secure == b.secure
      && a.frameWidth == b.frameWidth && a.frameHeight == b.frameHeight && a.minWidth == b.minWidth
      && a.minHeight == b.minHeight && a.maxWidth == b.maxWidth && a.maxHeight == b.maxHeight
      && a.idealWidth == b.idealWidth && a.idealHeight == b.idealHeight
      && a.fixedWidth == b.fixedWidth && a.fixedHeight == b.fixedHeight
      && a.fillWidth == b.fillWidth && a.fillHeight == b.fillHeight && a.padding == b.padding
      && a.spacing == b.spacing && a.flex == b.flex && a.spacerMinLength == b.spacerMinLength
      && a.layoutPriority == b.layoutPriority && a.scrollAxes == b.scrollAxes
      && a.gridUnsizedAxes == b.gridUnsizedAxes
      && a.gridColumnSpan == b.gridColumnSpan
      && a.gridColumnAlignment == b.gridColumnAlignment
      && a.visible == b.visible
      && a.multiline == b.multiline && a.offsetX == b.offsetX && a.offsetY == b.offsetY
      && a.scrollOffset == b.scrollOffset && a.scrollContentInsets == b.scrollContentInsets
      && a.alignment == b.alignment
      && a.horizontalAlignment == b.horizontalAlignment
      && a.verticalAlignment == b.verticalAlignment && a.coordinateSpace == b.coordinateSpace
      && a.layerBehind == b.layerBehind
      && a.hasAspectConstraint == b.hasAspectConstraint && a.aspectRatio == b.aspectRatio
      && a.aspectFit == b.aspectFit
      && a.imagePath == b.imagePath
      && a.intrinsicImageWidth == b.intrinsicImageWidth
      && a.intrinsicImageHeight == b.intrinsicImageHeight
      && a.semanticControl?.kind == b.semanticControl?.kind
      && a.semanticControl?.usesComposedContent == b.semanticControl?.usesComposedContent
      && a.semanticControl?.items == b.semanticControl?.items
      && a.semanticControl?.title == b.semanticControl?.title
  }
  private func layoutRoot(root: inout Element, in size: Size, safeAreaInsets: EdgeInsets = .zero) {
    let safeW = max(0, size.width - safeAreaInsets.leading - safeAreaInsets.trailing)
    let safeH = max(0, size.height - safeAreaInsets.top - safeAreaInsets.bottom)
    let safeSize = Size(width: safeW, height: safeH)
    let natural = measure(root, ProposedViewSize(width: safeSize.width, height: safeSize.height))
    let extent =
      root.isContainer
      ? safeSize : Size(width: min(natural.width, safeSize.width), height: min(natural.height, safeSize.height))
    place(
      &root,
      in: Rect(
        x: safeAreaInsets.leading, y: safeAreaInsets.top,
        width: root.props.frameWidth.map(Self.clampNonNegative) ?? extent.width,
        height: root.props.frameHeight.map(Self.clampNonNegative) ?? extent.height))
  }
  private func expandSafeArea(in base: Rect, edges: Edge.Set) -> (Rect, EdgeInsets) {
    guard let pass, !edges.isEmpty, pass.activeSafeAreaInsets != .zero else {
      return (base, pass?.activeSafeAreaInsets ?? .zero)
    }
    let vp = pass.viewportSize
    let cur = pass.activeSafeAreaInsets
    var minX = base.minX
    var minY = base.minY
    var maxX = base.maxX
    var maxY = base.maxY
    var next = cur
    if edges.contains(.leading), cur.leading > 0, abs(minX - cur.leading) < 1.0 {
      minX = 0
      next.leading = 0
    }
    if edges.contains(.top), cur.top > 0, abs(minY - cur.top) < 1.0 {
      minY = 0
      next.top = 0
    }
    if edges.contains(.trailing), cur.trailing > 0, abs(maxX - (vp.width - cur.trailing)) < 1.0 {
      maxX = vp.width
      next.trailing = 0
    }
    if edges.contains(.bottom), cur.bottom > 0, abs(maxY - (vp.height - cur.bottom)) < 1.0 {
      maxY = vp.height
      next.bottom = 0
    }
    return (Rect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY)), next)
  }
  private func measureTextCached(
    _ request: TextMeasureRequest,
    using measurer: any LeafMeasurer
  ) -> Size {
    if let cached = cache.textMeasure.value(forKey: request) {
      return cached
    }
    var unconstrainedWidth: Double? = nil
    if let maxW = request.maxWidth, maxW > 1.0 {
      var unconstrained = request
      unconstrained.maxWidth = nil
      let natural: Size
      if let cachedNatural = cache.textMeasure.value(forKey: unconstrained) {
        natural = cachedNatural
      } else {
        natural = measurer.measureText(unconstrained)
        cache.textMeasure.setValue(natural, forKey: unconstrained)
      }
      unconstrainedWidth = natural.width
      if natural.width <= maxW - 0.5 {
        return natural
      }
    }
    var measured = measurer.measureText(request)
    if request.lineLimit == 1,
      let maxW = request.maxWidth, maxW > 1.0,
      let naturalWidth = unconstrainedWidth,
      naturalWidth.isFinite, naturalWidth > maxW,
      measured.width.isFinite, measured.width < maxW,
      !request.text.isEmpty || !request.runs.isEmpty,
      !request.text.utf8.contains(10), !request.text.utf8.contains(13),
      !request.runs.contains(where: { $0.text.utf8.contains(10) || $0.text.utf8.contains(13) })
    {
      // Single-line overflowing text truncates at character granularity up to
      // the proposed width. Hosts that word-wrap before clamping to one line
      // report a shorter first-word-run width, shrinking the label frame and
      // forcing premature truncation. Preserve the full proposed width budget.
      measured.width = maxW
    }
    cache.textMeasure.setValue(measured, forKey: request)
    return measured
  }
  private func measureControlCached(
    _ request: ControlMeasureRequest,
    using measurer: any LeafMeasurer
  ) -> Size {
    if let cached = cache.controlMeasure.value(forKey: request) {
      return cached
    }
    if let maxW = request.maxWidth, maxW > 1.0 {
      switch request.kind {
      case .button, .toggle, .checkbox, .picker, .stepper:
        var unconstrained = request
        unconstrained.maxWidth = nil
        let natural: Size
        if let cachedNatural = cache.controlMeasure.value(forKey: unconstrained) {
          natural = cachedNatural
        } else {
          natural = measurer.measureControl(unconstrained)
          cache.controlMeasure.setValue(natural, forKey: unconstrained)
        }
        if natural.width <= maxW - 0.5 {
          return natural
        }
      case .textField, .secureField, .textEditor, .slider, .progressIndicator, .custom:
        break
      }
    }
    let measured = measurer.measureControl(request)
    cache.controlMeasure.setValue(measured, forKey: request)
    return measured
  }
  private static func normalizedTracking(_ value: Double) -> Double {
    (value.isFinite && value != 0) ? value : 0
  }
  private static func trackingAdjustment(count: Int, tracking: Double) -> Double {
    guard tracking.isFinite, tracking != 0 else { return 0 }
    if tracking > 0 {
      // Positive tracking budgets trailing letter spacing too so hosts such as
      // ArkUI that apply letterSpacing to the final glyph do not re-wrap.
      guard count > 0 else { return 0 }
      return Double(count) * tracking
    } else {
      guard count > 1 else { return 0 }
      return Double(count - 1) * tracking
    }
  }
  private func applyTracking(_ size: Size, count: Int, tracking: Double) -> Size {
    let delta = Self.trackingAdjustment(count: count, tracking: tracking)
    guard delta != 0 else { return size }
    return Size(width: max(0, size.width + delta), height: size.height)
  }
  private func rawTextSizeUncached(_ text: String, _ font: Font?) -> Size {
    textMeasurer?(text, font ?? .body)
      ?? Size(
        width: Double(text.count) * metrics.characterWidth,
        height: font.map { Double($0.size) } ?? metrics.lineHeight)
  }
  private func rawTextSize(_ text: String, _ font: Font?) -> Size {
    let key = TextMetricKey(text: text, font: font)
    if let cached = cache.singleLineText.value(forKey: key) {
      return cached
    }
    let measured = rawTextSizeUncached(text, font)
    cache.singleLineText.setValue(measured, forKey: key)
    return measured
  }
  private func textSizeUncached(_ text: String, _ font: Font?, tracking: Double = 0) -> Size {
    let base = rawTextSizeUncached(text, font)
    guard tracking != 0 else { return base }
    return applyTracking(base, count: text.count, tracking: tracking)
  }
  private func textSize(_ text: String, _ font: Font?, tracking: Double = 0) -> Size {
    let base = rawTextSize(text, font)
    guard tracking != 0 else { return base }
    return applyTracking(base, count: text.count, tracking: tracking)
  }
  private func textLayout(_ props: NodeProps, width: Double?) -> Cache.TextLayout {
    let effectiveWidth: Double? =
      props.fixedWidth
      ? nil
      : width.flatMap { ($0.isFinite && $0 >= 0) ? ($0 == 0 ? 0 : $0) : nil }
    let tracking = Self.normalizedTracking(props.tracking)
    let lineSpacing = (props.lineSpacing.isFinite && props.lineSpacing != 0) ? props.lineSpacing : 0
    if !props.text.utf8.contains(10) {
      let natural = textSize(props.text, props.font, tracking: tracking)
      if effectiveWidth == nil || natural.width <= effectiveWidth! {
        return Cache.TextLayout(text: props.text, size: natural)
      }
    }
    let key = Cache.TextKey(
      text: props.text, font: props.font, width: effectiveWidth,
      limit: props.lineLimit, spacing: lineSpacing, tracking: tracking,
      truncation: props.truncationMode)
    if let cached = cache.text.value(forKey: key) { return cached }
    let wrapped = lines(props, width: effectiveWidth, tracking: tracking)
    var size = Size(height: Double(max(0, wrapped.count - 1)) * lineSpacing)
    for line in wrapped {
      let measured = textSize(line, props.font, tracking: tracking)
      size.width = max(size.width, measured.width)
      size.height += measured.height
    }
    let result = Cache.TextLayout(text: wrapped.joined(separator: "\n"), size: size)
    cache.text.setValue(result, forKey: key)
    return result
  }
  private func truncateTail(
    _ line: String, width: Double, font: Font?, tracking: Double, checkFullLine: Bool
  ) -> String {
    if checkFullLine {
      if line.hasSuffix("…") { return line }
      let appended = line + "…"
      if textSizeUncached(appended, font, tracking: tracking).width <= width {
        return appended
      }
    }
    let chars = Array(line)
    var lo = 0
    var hi = max(0, chars.count - 1)
    while lo < hi {
      let mid = (lo + hi + 1) / 2
      let candidate = String(chars[..<mid]) + "…"
      if textSizeUncached(candidate, font, tracking: tracking).width <= width {
        lo = mid
      } else {
        hi = mid - 1
      }
    }
    while lo > 0 && chars[lo - 1] == "…" {
      lo -= 1
    }
    return String(chars[..<lo]) + "…"
  }
  private func lines(_ p: NodeProps, width: Double?, tracking: Double) -> [String] {
    var result: [String] = []
    let paragraphs: [String] =
      p.text.utf8.contains(10)
      ? p.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      : [p.text]
    for paragraph in paragraphs {
      guard let width, width > 0, !p.fixedWidth, p.lineLimit != 1,
        textSize(paragraph, p.font, tracking: tracking).width > width
      else {
        result.append(paragraph)
        continue
      }
      var line = ""
      let words = paragraph.split(separator: " ", omittingEmptySubsequences: false)
      for wordSlice in words {
        let word = String(wordSlice)
        let next = line.isEmpty ? word : line + " " + word
        if !line.isEmpty && textSize(next, p.font, tracking: tracking).width > width {
          result.append(line)
          line = word
        } else {
          line = next
        }
        if textMeasurer == nil, tracking >= 0 {
          if textSize(line, p.font, tracking: tracking).width > width {
            wrapUniformWord(
              &line, width: width, characterWidth: metrics.characterWidth + tracking, tracking: 0,
              into: &result)
          }
          continue
        }
        if textSizeUncached(line, p.font, tracking: tracking).width > width && line.count > 1 {
          let chars = Array(line)
          let totalChars = chars.count
          var start = 0
          let charStep = max(1.0, metrics.characterWidth + max(0.0, tracking))
          var estSpan = max(1, Int((width / charStep).rounded(.down)))
          while start < totalChars {
            let remaining = totalChars - start
            if remaining == 1 {
              line = String(chars[start])
              start = totalChars
              break
            }
            if start > 0 {
              let restStr = String(chars[start..<totalChars])
              if textSizeUncached(restStr, p.font, tracking: tracking).width <= width {
                line = restStr
                start = totalChars
                break
              }
            }
            var lo = 1
            var hi = min(remaining - 1, max(1, estSpan))
            if textSizeUncached(
              String(chars[start..<(start + hi)]), p.font, tracking: tracking
            ).width <= width {
              lo = hi
              var step = max(1, hi)
              while hi < remaining - 1 {
                let probe = min(remaining - 1, hi + step)
                if textSizeUncached(
                  String(chars[start..<(start + probe)]), p.font, tracking: tracking
                ).width <= width {
                  lo = probe
                  hi = probe
                  step &*= 2
                } else {
                  hi = probe - 1
                  break
                }
              }
            } else {
              hi -= 1
            }
            while lo < hi {
              let mid = (lo + hi + 1) / 2
              if textSizeUncached(
                String(chars[start..<(start + mid)]), p.font, tracking: tracking
              ).width <= width {
                lo = mid
              } else {
                hi = mid - 1
              }
            }
            estSpan = lo
            result.append(String(chars[start..<(start + lo)]))
            start += lo
            if start >= totalChars {
              line = ""
            }
          }
        }
      }
      result.append(line)
    }
    var truncatedLineOverflow = false
    if let limit = p.lineLimit {
      let effectiveLimit = max(1, limit)
      if result.count > effectiveLimit {
        result = Array(result.prefix(effectiveLimit))
        truncatedLineOverflow = true
      }
    }
    if let width, p.lineLimit != nil, !p.fixedWidth {
      for i in result.indices {
        let line = result[i]
        let isOverflowTailLine =
          truncatedLineOverflow && p.truncationMode == .tail && i == result.count - 1
        if textSize(line, p.font, tracking: tracking).width > width {
          switch p.truncationMode {
          case .head:
            let chars = Array(line)
            var lo = 0
            var hi = max(0, chars.count - 1)
            while lo < hi {
              let mid = (lo + hi + 1) / 2
              let candidate = "…" + String(chars[(chars.count - mid)...])
              if textSizeUncached(candidate, p.font, tracking: tracking).width <= width {
                lo = mid
              } else {
                hi = mid - 1
              }
            }
            result[i] = "…" + String(chars[(chars.count - lo)...])
          case .middle:
            let chars = Array(line)
            var lo = 0
            var hi = max(0, chars.count - 1)
            while lo < hi {
              let mid = (lo + hi + 1) / 2
              let headCount = (mid + 1) / 2
              let tailCount = mid / 2
              let candidate =
                String(chars[..<headCount]) + "…" + String(chars[(chars.count - tailCount)...])
              if textSizeUncached(candidate, p.font, tracking: tracking).width <= width {
                lo = mid
              } else {
                hi = mid - 1
              }
            }
            let headCount = (lo + 1) / 2
            let tailCount = lo / 2
            result[i] =
              String(chars[..<headCount]) + "…" + String(chars[(chars.count - tailCount)...])
          case .tail:
            result[i] = truncateTail(
              line, width: width, font: p.font, tracking: tracking, checkFullLine: false)
          }
        } else if isOverflowTailLine {
          result[i] = truncateTail(
            line, width: width, font: p.font, tracking: tracking, checkFullLine: true)
        }
      }
    } else if truncatedLineOverflow, p.truncationMode == .tail, let lastIndex = result.indices.last,
      !result[lastIndex].hasSuffix("…")
    {
      result[lastIndex] += "…"
    }
    return result
  }
  @inline(__always)
  private static func clampNonNegative(_ value: Double) -> Double {
    value.isFinite ? max(0, value) : 0
  }
  @inline(__always)
  private static func clampExtent(_ value: Double, min minVal: Double?, max maxVal: Double?) -> Double {
    let clamped = Swift.min(maxVal ?? .infinity, Swift.max(minVal ?? 0, value))
    return clamped.isFinite ? Swift.max(0, clamped) : 0
  }
  private static func assignLocalIDs(_ element: inout Element, nextID: inout Int) {
    if element.layoutID == 0 {
      element.layoutID = nextID
      nextID -= 1
    }
    for i in element.children.indices {
      assignLocalIDs(&element.children[i], nextID: &nextID)
    }
  }
  func measure(_ e: Element, _ proposal: ProposedViewSize = .unspecified) -> Size {
    if isViewportFillingVirtualList(e) { return measureUncached(e, proposal) }
    guard let activePass = pass, e.layoutID != 0 else {
      if e.children.isEmpty {
        return measureUncached(e, proposal)
      }
      var engine = self
      if engine.pass == nil {
        engine.pass = Pass()
      }
      var local = e
      Self.assignLocalIDs(&local, nextID: &engine.pass!.nextLocalID)
      return engine.measure(local, proposal)
    }
    if e.layoutID < 0 {
      if let result = activePass.localMeasurements[e.layoutID]?.size(for: proposal) { return result }
      let result = measureUncached(e, proposal)
      activePass.localMeasurements[e.layoutID, default: Cache.Measurements()].record(proposal, size: result)
      return result
    }
    if let result = cache.measurements[e.layoutID]?.size(for: proposal) { return result }
    let result = measureUncached(e, proposal)
    cache.measurements[e.layoutID, default: Cache.Measurements()].record(proposal, size: result)
    return result
  }
  private func measureUncached(_ e: Element, _ proposal: ProposedViewSize) -> Size {
    let p = e.props
    let width: Double? =
      p.frameWidth ?? proposal.width.map {
        min(p.maxWidth ?? .infinity, max(p.minWidth ?? 0, Double($0)))
      } ?? p.idealWidth
    let height: Double? =
      p.frameHeight ?? proposal.height.map {
        min(p.maxHeight ?? .infinity, max(p.minHeight ?? 0, Double($0)))
      } ?? p.idealHeight
    let offer = ProposedViewSize(
      width: (p.fixedWidth ? (p.frameWidth ?? p.idealWidth) : width).map { CGFloat($0) },
      height: (p.fixedHeight ? (p.frameHeight ?? p.idealHeight) : height).map { CGFloat($0) })
    let knownWidth: Double? =
      p.gridUnsizedAxes.contains(.horizontal) ? 0
      : p.frameWidth
        ?? (p.minWidth != nil && p.minWidth == p.maxWidth ? p.minWidth : nil)
        ?? (p.fillWidth
          ? offer.width.flatMap {
            let w = Double($0)
            return w.isFinite ? min(p.maxWidth ?? .infinity, max(p.minWidth ?? 0, w)) : nil
          } : nil)
    let knownHeight: Double? =
      p.gridUnsizedAxes.contains(.vertical) ? 0
      : p.frameHeight
        ?? (p.minHeight != nil && p.minHeight == p.maxHeight ? p.minHeight : nil)
        ?? (p.fillHeight
          ? offer.height.flatMap {
            let h = Double($0)
            return h.isFinite ? min(p.maxHeight ?? .infinity, max(p.minHeight ?? 0, h)) : nil
          } : nil)
    if let knownWidth, let knownHeight {
      return Size(
        width: knownWidth.isFinite ? max(0, knownWidth) : 0,
        height: knownHeight.isFinite ? max(0, knownHeight) : 0)
    }
    if let leafMeasurer, let semantic = p.semanticControl, !semantic.usesComposedContent,
      let controlSize = measureSemanticControl(semantic, props: p, offer: offer, using: leafMeasurer)
    {
      var measured = controlSize
      if p.fillWidth, let width = offer.width, width.isFinite { measured.width = Double(width) }
      if p.fillHeight, let height = offer.height, height.isFinite { measured.height = Double(height) }
      measured.width = p.frameWidth ?? min(p.maxWidth ?? .infinity, max(p.minWidth ?? 0, measured.width))
      measured.height = p.frameHeight ?? min(p.maxHeight ?? .infinity, max(p.minHeight ?? 0, measured.height))
      if p.gridUnsizedAxes.contains(.horizontal) { measured.width = 0 }
      if p.gridUnsizedAxes.contains(.vertical) { measured.height = 0 }
      return Size(
        width: measured.width.isFinite ? max(0, measured.width) : 0,
        height: measured.height.isFinite ? max(0, measured.height) : 0)
    }
    var size = Size.zero
    switch e.kind {
    case .text:
      if let leafMeasurer {
        let request = TextMeasureRequest(props: p, maxWidth: offer.width.map { Double($0) })
        size = measureTextCached(request, using: leafMeasurer)
      } else {
        size = textLayout(p, width: offer.width.map { Double($0) }).size
      }
    case .button:
      if let leafMeasurer {
        let request = ControlMeasureRequest(
          kind: .button,
          label: p.text,
          placeholder: "",
          font: p.font,
          controlSize: p.controlSize,
          maxWidth: offer.width.map { Double($0) }
        )
        size = measureControlCached(request, using: leafMeasurer)
      } else {
        var textProps = p
        if textProps.font == nil, textMeasurer != nil {
          textProps.font = .callout
        }
        size = textLayout(textProps, width: nil).size
        size.width += metrics.buttonHorizontalPadding * 2
        if textMeasurer != nil {
          size.height = max(24, size.height + 10)
        } else {
          size.height += metrics.buttonVerticalPadding * 2
        }
      }
    case .textField:
      if p.autoGrowsMultiline {
        size = measureVerticalTextField(props: p, offer: offer)
      } else if let leafMeasurer {
        let kind: ControlMeasureKind = p.multiline ? .textEditor : (p.secure ? .secureField : .textField)
        let request = ControlMeasureRequest(
          kind: kind,
          label: p.text,
          placeholder: p.placeholder,
          font: p.font,
          controlSize: p.controlSize,
          maxWidth: offer.width.map { Double($0) },
          isPlain: p.plainTextField
        )
        size = measureControlCached(request, using: leafMeasurer)
        if let offeredH = offer.height, offeredH.isFinite {
          if p.multiline {
            size.height = max(0, Double(offeredH))
          } else if p.fillHeight {
            size.height = max(size.height, Double(offeredH))
          } else if offeredH > 0 {
            size.height = min(size.height, Double(offeredH))
          }
        }
      } else {
        size = textSize(p.text.isEmpty ? " " : p.text, p.font)
        size.width = offer.width.map { Double($0) } ?? max(80, size.width)
        #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
        // A default-styled field is 40pt on every host: iOS's native text field
        // already lands there, while Material used to insist on a 56dp touch
        // target. The shared layout now proposes one height so the same source
        // draws the same box; a plain field still sizes to its own text.
        if !p.plainTextField { size.height = max(size.height + 20, 40) }
        #else
        if textMeasurer == nil {
          size.height = max(size.height, p.plainTextField ? 18 : 24)
        } else if !p.plainTextField {
          size.height = max(size.height + 8, 24)
        }
        #endif
        if p.multiline {
          let singleLineH = max(18.0, Double((p.font ?? .body).size) * 1.35)
          let minMultilineH = singleLineH * 3 + 8
          let naturalH = max(minMultilineH, size.height)
          if let offeredH = offer.height, offeredH.isFinite {
            size.height = max(0, Double(offeredH))
          } else if p.plainTextField {
            size.height = textLayout(p, width: size.width).size.height
          } else {
            size.height = naturalH
          }
        } else if let offeredH = offer.height, offeredH.isFinite, offeredH > 0, !p.fillHeight {
          size.height = min(size.height, Double(offeredH))
        }
      }
    case .image:
      if let iw = p.idealWidth ?? p.intrinsicImageWidth,
         let ih = p.idealHeight ?? p.intrinsicImageHeight
      {
        size = Size(width: iw, height: ih)
      } else if p.imagePath.hasPrefix("sf://") {
        let s = Double(p.font?.size ?? 16)
        size = Size(width: s, height: s)
      } else if (p.imagePath.hasSuffix(".svg") || p.imagePath.hasSuffix(".SVG")
                 || p.imagePath.hasSuffix(".pdf") || p.imagePath.hasSuffix(".PDF")),
                let vec = VectorImage.load(p.imagePath), vec.bounds.width > 0, vec.bounds.height > 0
      {
        size = Size(width: Double(vec.bounds.width), height: Double(vec.bounds.height))
      } else {
        size = Size(width: 20, height: 20)
      }
    case .hostedView:
      if let measureFn = e.hostedViewMeasure {
        size = measureFn(offer)
      } else {
        size = Size(width: Double(offer.width ?? 0), height: Double(offer.height ?? 0))
      }
    case .virtualList:
      size = measureVirtualList(e, offer: offer)
    case .padding:
      let child = ProposedViewSize(
        width: offer.width.map { max(0, $0 - p.padding.horizontal) },
        height: offer.height.map { max(0, $0 - p.padding.vertical) })
      size = e.children.first.map { measure($0, child) } ?? .zero
      size.width += p.padding.horizontal
      size.height += p.padding.vertical
    case .frame:
      if p.hasAspectConstraint, let child = e.children.first {
        let constrained = aspectProposal(p, child: child, offer: offer)
        size = measure(child, constrained)
      } else {
        size = e.children.first.map { measure($0, offer) } ?? .zero
      }
    case .presentation, .layer, .styledButton:
      size = e.children.first.map { measure($0, offer) } ?? .zero
    case .zStack:
      let sizes = e.children.map { measure($0, offer) }
      size = Size(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
    case .geometry: size = Size(width: offer.width ?? 10, height: offer.height ?? 10)
    case .grid:
      size = gridLayout(e, width: offer.width).size
    case .customLayout:
      if let layout = e.layout {
        let result = layout.measure(offer, children: e.children, engine: self)
        size = Size(width: result.width, height: result.height)
      }
    case .scroll:
      let primaryVL =
        EnvironmentValues.current.usesNativeScroll
        ? e.children.first.flatMap { primaryMatchingVirtualList(in: $0, scrollAxes: p.scrollAxes) }
        : nil
      let widthKnownWithoutMeasure =
        (offer.width != nil && offer.width!.isFinite && p.fillWidth)
        || (offer.width == nil && p.scrollAxes.contains(.horizontal))
      let heightKnownWithoutMeasure =
        (offer.height != nil && offer.height!.isFinite && p.fillHeight)
        || (offer.height == nil && p.scrollAxes.contains(.vertical))
      if primaryVL != nil && widthKnownWithoutMeasure && heightKnownWithoutMeasure {
        size = Size(
          width: offer.width.map { Double($0) } ?? 10,
          height: offer.height.map { Double($0) } ?? 10)
      } else {
        let content = ProposedViewSize(
          width: p.scrollAxes.contains(.horizontal) ? nil : offer.width,
          height: p.scrollAxes.contains(.vertical) ? nil : offer.height)
        // An unspecified scrolling axis asks for the content's ideal extent.
        // Only a finite viewport constrains it (e.g. a height-capped panel).
        size = e.children.first.map { measure($0, content) } ?? .zero
        if let width = offer.width {
          size.width = min(Double(width), size.width)
        }
        if let height = offer.height {
          size.height = min(Double(height), size.height)
        }
      }
    case .fragment, .container:
      let horizontal = e.kind == .container(.horizontal)
      let childOffer = ProposedViewSize(
        width: horizontal ? nil : offer.width, height: horizontal ? offer.height : nil)
      let children = e.children
      let spacings = Double(max(0, children.count - 1)) * p.spacing
      var measuredChildren = Array(repeating: Size.zero, count: children.count)
      let stackKey = e.lazyCacheKey
      for i in children.indices where !children[i].props.isLazyPlaceholder {
        let child = children[i]
        let sz: Size
        if child.kind == .spacer {
          sz = horizontal
            ? Size(width: child.props.spacerMinLength, height: 0)
            : Size(width: 0, height: child.props.spacerMinLength)
        } else {
          sz = measure(child, childOffer)
        }
        measuredChildren[i] = sz
        if let stackKey, let itemID = child.explicitID {
          LazyHeightCache.shared.record(
            stack: stackKey, item: itemID, height: horizontal ? sz.width : sz.height)
        }
      }
      for i in children.indices where children[i].props.isLazyPlaceholder {
        let child = children[i]
        if let stackKey, let itemID = child.explicitID {
          let est = LazyHeightCache.shared.placeholderExtent(stack: stackKey, item: itemID)
          measuredChildren[i] = horizontal
            ? Size(width: est, height: 0)
            : Size(width: 0, height: est)
        } else {
          measuredChildren[i] = measure(child, childOffer)
        }
      }
      var main =
        measuredChildren.reduce(0) { $0 + (horizontal ? $1.width : $1.height) } + spacings
      if horizontal, let offeredWidth = offer.width, offeredWidth.isFinite {
        let nonFlex = children.indices.filter { i in
          let c = children[i]
          return c.kind != .spacer && c.props.flex <= 0 && !fills(c, horizontal: true)
            && boundedFlexMax(c, horizontal: true) == nil
        }
        let flexIndices = children.indices.filter { i in
          let c = children[i]
          return c.props.flex > 0 || fills(c, horizontal: true)
            || boundedFlexMax(c, horizontal: true) != nil
        }
        let flexMinReserve: (Int) -> Double = { idx in
          let c = children[idx]
          if c.kind == .spacer { return max(0, c.props.spacerMinLength) }
          guard let minW = c.props.minWidth, minW.isFinite, minW > 0 else { return 0 }
          let cap = c.props.maxWidth ?? boundedFlexMax(c, horizontal: true)
          if let cap, cap.isFinite { return max(0, min(minW, cap)) }
          return minW
        }
        let spacerReserve = flexIndices.reduce(0.0) { $0 + flexMinReserve($1) }
        let nonFlexBudget = max(0, Double(offeredWidth) - spacings - spacerReserve)
        let nonFlexNatural = nonFlex.reduce(0.0) { $0 + measuredChildren[$1].width }
        if nonFlexNatural > nonFlexBudget + 0.5 {
          let widths = allocateMainSizes(
            ideals: nonFlex.map { measuredChildren[$0].width },
            priorities: nonFlex.map { children[$0].props.layoutPriority },
            budget: nonFlexBudget)
          for (idx, allocated) in zip(nonFlex, widths)
          where allocated + 0.5 < measuredChildren[idx].width {
            measuredChildren[idx] = measure(
              children[idx],
              ProposedViewSize(width: CGFloat(allocated), height: offer.height))
          }
        }
        if flexIndices.contains(where: { children[$0].kind != .spacer }) {
          let nonFlexUsed = nonFlex.reduce(0.0) { $0 + measuredChildren[$1].width }
          let flexBudget = max(0, Double(offeredWidth) - spacings - nonFlexUsed)
          var flexExtents = [Double](repeating: 0, count: children.count)
          let totalMinReserve = flexIndices.reduce(0.0) { $0 + flexMinReserve($1) }
          let reserveScale = totalMinReserve > flexBudget && totalMinReserve > 1e-6
            ? flexBudget / totalMinReserve : 1.0
          var reservedUsed = 0.0
          for idx in flexIndices {
            let r = flexMinReserve(idx) * reserveScale
            flexExtents[idx] = r
            reservedUsed += r
          }
          var available = max(0, flexBudget - reservedUsed)
          let effectivePriority: (Int) -> Double = { idx in
            let c = children[idx]
            if c.kind == .spacer && c.props.layoutPriority == 0 {
              return -Double.greatestFiniteMagnitude
            }
            return c.props.layoutPriority
          }
          for tierIndices in priorityTiers(flexIndices, priority: effectivePriority) {
            guard available > 1e-6 else { break }
            var active = tierIndices
            while !active.isEmpty && available > 1e-6 {
              let tierFlex = active.reduce(0.0) { $0 + max(1, children[$1].props.flex) }
              var used = 0.0
              var remaining: [Int] = []
              remaining.reserveCapacity(active.count)
              for idx in active {
                let c = children[idx]
                let flexWeight = max(1, c.props.flex)
                let rawShare = available * flexWeight / max(1, tierFlex)
                let maxCap = c.props.maxWidth ?? boundedFlexMax(c, horizontal: true)
                let capped: Double
                if let maxCap, maxCap.isFinite {
                  let headroom = max(0, maxCap - flexExtents[idx])
                  if rawShare >= headroom - 1e-6 {
                    capped = headroom
                  } else {
                    capped = rawShare
                    remaining.append(idx)
                  }
                } else {
                  capped = rawShare
                  remaining.append(idx)
                }
                flexExtents[idx] += capped
                used += capped
              }
              available = max(0, available - used)
              if used <= 1e-6 || remaining.count == active.count {
                break
              }
              active = remaining
            }
            for idx in tierIndices {
              let c = children[idx]
              let shareWidth = flexExtents[idx]
              if c.kind != .spacer {
                measuredChildren[idx] = measure(
                  c, ProposedViewSize(width: CGFloat(shareWidth), height: offer.height))
              } else {
                measuredChildren[idx] = Size(width: shareWidth, height: 0)
              }
            }
          }
        }
        if main > Double(offeredWidth) || flexIndices.contains(where: { children[$0].kind != .spacer }) {
          main = min(Double(offeredWidth), measuredChildren.reduce(0) { $0 + $1.width } + spacings)
        }
      } else if !horizontal, let offeredWidth = offer.width, offeredWidth.isFinite {
        let hAlign = p.horizontalAlignment
        if hAlign.isCustom || e.hasHorizontalGuides
          || (e.layoutID == 0 && children.contains(where: { !$0.horizontalGuides.isEmpty }))
        {
          let resolvedGuides: [Double?] = children.indices.map { i in
            resolveHorizontalGuide(children[i], size: measuredChildren[i], guide: hAlign)
          }
          if hAlign.isCustom || resolvedGuides.contains(where: { $0 != nil }) {
            let guideVals: [Double] = children.indices.map { i in
              if let g = resolvedGuides[i] { return g }
              let dims = ViewDimensions(width: CGFloat(measuredChildren[i].width), height: CGFloat(measuredChildren[i].height))
              return Double(hAlign.defaultValue(in: dims))
            }
            let anchorX = guideVals.max() ?? 0
            var adjustedMain = spacings
            for i in children.indices {
              let shift = max(0, anchorX - guideVals[i])
              if shift > 0.5 && children[i].kind != .spacer {
                let availW = max(0, Double(offeredWidth) - shift)
                if availW + 0.5 < Double(offeredWidth) {
                  measuredChildren[i] = measure(
                    children[i], ProposedViewSize(width: CGFloat(availW), height: nil))
                }
              }
              adjustedMain += measuredChildren[i].height
            }
            main = adjustedMain
          }
        }
      }
      if !horizontal, let height = offer.height, height.isFinite, Double(height) > main {
        // Vertical children are measured with an unspecified height. Reserve
        // room for bounded frames before placement distributes the surplus.
        for index in children.indices {
          if let cap = boundedFlexMax(children[index], horizontal: false) {
            main += min(Double(height) - main, max(0, cap - measuredChildren[index].height))
            if main >= Double(height) { break }
          }
        }
      }
      // Retain the remeasured minimum for a stack that fills via a spacer.
      // Fixed-size siblings cannot shrink below their intrinsic extents.
      if horizontal, EnvironmentValues.current.drawsDesktopControls,
        children.contains(where: { $0.kind == .spacer })
      {
        main = measuredChildren.reduce(spacings) { $0 + $1.width }
      }
      let cross: Double
      if horizontal, let row = baselineRow(e, sizes: measuredChildren) {
        cross = row.height
      } else {
        cross = measuredChildren.map { horizontal ? $0.height : $0.width }.max() ?? 0
      }
      size = horizontal ? Size(width: main, height: cross) : Size(width: cross, height: main)
    case .shape, .path, .gradient: size = Size(width: offer.width ?? 0, height: offer.height ?? 0)
    case .spacer, .empty: break
    }
    if p.fillWidth, let width = offer.width, width.isFinite { size.width = width }
    if p.fillHeight, let height = offer.height, height.isFinite { size.height = height }
    if case .container = e.kind {
      let reservesSpacer = EnvironmentValues.current.drawsDesktopControls
        && e.children.contains { $0.kind == .spacer }
      if let width = offer.width, fills(e, horizontal: true) {
        size.width = reservesSpacer && e.kind == .container(.horizontal) ? max(width, size.width) : width
      }
      if let height = offer.height, fills(e, horizontal: false) {
        size.height = reservesSpacer && e.kind == .container(.vertical) ? max(height, size.height) : height
      }
    }
    size.width = p.frameWidth ?? min(p.maxWidth ?? .infinity, max(p.minWidth ?? 0, size.width))
    size.height = p.frameHeight ?? min(p.maxHeight ?? .infinity, max(p.minHeight ?? 0, size.height))
    if p.gridUnsizedAxes.contains(.horizontal) { size.width = 0 }
    if p.gridUnsizedAxes.contains(.vertical) { size.height = 0 }
    return Size(
      width: size.width.isFinite ? max(0, size.width) : 0,
      height: size.height.isFinite ? max(0, size.height) : 0)
  }
  // A vertical TextField grows with its contents. A TextEditor instead owns
  // a viewport and continues to accept the full proposed height.
  private func measureVerticalTextField(props p: NodeProps, offer: ProposedViewSize) -> Size {
    var sample = p.text.isEmpty ? p.placeholder : p.text
    if sample.utf8.contains(13) {
      // A CRLF pair is one Swift Character.
      sample = String(sample.map { $0.isNewline ? "\n" : $0 })
    }
    // Keep the insertion line even when a native measurer trims empty lines.
    if sample.isEmpty || sample.hasSuffix("\n") { sample.append("A") }
    let width = offer.width.flatMap { $0.isFinite ? max(0, Double($0)) : nil }
      ?? max(80, textSize(sample, p.font).width)

    func editorHeight(_ text: String, width: Double) -> Double {
      if let leafMeasurer {
        let request = ControlMeasureRequest(
          kind: .textEditor, label: text, placeholder: "", font: p.font,
          controlSize: p.controlSize, maxWidth: width, isPlain: true)
        return measureControlCached(request, using: leafMeasurer).height
      }
      var props = p
      props.text = text
      props.lineLimit = nil
      props.lineSpacing = 0
      return textLayout(props, width: width).size.height
    }

    let probeWidth = max(width, 2 * Double((p.font ?? .body).size))
    let first = editorHeight("A", width: probeWidth)
    var height = max(first, editorHeight(sample, width: width))
    let spacing = p.lineSpacing.isFinite ? max(0, p.lineSpacing) : 0
    if p.minLineLimit != nil || p.lineLimit != nil || spacing > 0 {
      // Measure the line advance separately so fixed editor insets count once.
      let advance = editorHeight("A\nA", width: probeWidth) - first
      let step = advance > 0 ? advance : max(1, first)
      func heightForLines(_ count: Int) -> Double {
        first + Double(max(1, count) - 1) * step
      }
      if let minimum = p.minLineLimit { height = max(height, heightForLines(minimum)) }
      if let maximum = p.lineLimit { height = min(height, heightForLines(maximum)) }
      if spacing > 0 { height += ((height - first) / step).rounded() * spacing }
    }
    if let h = offer.height, h.isFinite {
      height = p.fillHeight ? max(height, Double(h)) : min(height, max(0, Double(h)))
    }
    return Size(width: width, height: max(0, height))
  }

  private func measureSemanticControl(
    _ semantic: SemanticControl,
    props p: NodeProps,
    offer: ProposedViewSize,
    using measurer: any LeafMeasurer
  ) -> Size? {
    let offeredW = offer.width.flatMap { $0.isFinite ? Double($0) : nil }
    switch semantic.kind {
    case "switch", "toggle":
      return measureControlCached(
        ControlMeasureRequest(
          kind: .toggle,
          label: "",
          placeholder: "",
          font: p.font,
          controlSize: p.controlSize,
          maxWidth: offeredW
        ),
        using: measurer
      )
    case "checkbox":
      return measureControlCached(
        ControlMeasureRequest(
          kind: .checkbox,
          label: "",
          placeholder: "",
          font: p.font,
          controlSize: p.controlSize,
          maxWidth: offeredW
        ),
        using: measurer
      )
    case "slider":
      return measureControlCached(
        ControlMeasureRequest(
          kind: .slider,
          label: "",
          placeholder: "",
          font: p.font,
          controlSize: p.controlSize,
          maxWidth: offeredW
        ),
        using: measurer
      )
    case "progressLinear", "progress", "progressCircular":
      return measureControlCached(
        ControlMeasureRequest(
          kind: .progressIndicator,
          label: "",
          placeholder: "",
          font: p.font,
          controlSize: p.controlSize,
          maxWidth: offeredW
        ),
        using: measurer
      )
    case "menu":
      guard EnvironmentValues.current.usesNativeMenuPicker else { return nil }
      let widestItem =
        semantic.items.max(by: { $0.count < $1.count })
        ?? (semantic.title.isEmpty ? " " : semantic.title)
      return measureControlCached(
        ControlMeasureRequest(
          kind: .picker,
          label: widestItem,
          placeholder: semantic.title,
          font: p.font,
          controlSize: p.controlSize,
          maxWidth: offeredW
        ),
        using: measurer
      )
    default:
      return nil
    }
  }
  private func isZeroSizedAuxiliary(_ element: Element) -> Bool {
    if element.kind == .empty { return true }
    if element.props.frameWidth == 0 || element.props.frameHeight == 0 { return true }
    if (element.kind == .frame || element.kind == .layer || element.kind == .fragment),
      let first = element.children.first
    {
      return isZeroSizedAuxiliary(first)
    }
    return false
  }
  private func primaryMatchingVirtualList(
    in element: Element,
    scrollAxes: Axis.Set,
    chainIDs: inout [Int]
  ) -> ObjectIdentifier? {
    if element.layoutID != 0 {
      chainIDs.append(element.layoutID)
    }
    switch element.kind {
    case .virtualList:
      guard let source = element.virtualListSource else { return nil }
      let matchesAxis =
        (source.axis == .vertical && scrollAxes.contains(.vertical))
        || (source.axis == .horizontal && scrollAxes.contains(.horizontal))
      guard matchesAxis else { return nil }
      if source.axis == .vertical && element.props.frameHeight != nil { return nil }
      if source.axis == .horizontal && element.props.frameWidth != nil { return nil }
      return ObjectIdentifier(source)
    case .padding:
      guard element.children.count == 1 else { return nil }
      return primaryMatchingVirtualList(
        in: element.children[0], scrollAxes: scrollAxes, chainIDs: &chainIDs)
    case .frame:
      guard element.children.count == 1, !element.props.hasAspectConstraint else { return nil }
      if scrollAxes.contains(.vertical),
        element.props.frameHeight != nil || element.props.maxHeight?.isFinite == true
      {
        return nil
      }
      if scrollAxes.contains(.horizontal),
        element.props.frameWidth != nil || element.props.maxWidth?.isFinite == true
      {
        return nil
      }
      return primaryMatchingVirtualList(
        in: element.children[0], scrollAxes: scrollAxes, chainIDs: &chainIDs)
    case .container(let axis):
      guard element.children.count == 1 else { return nil }
      let matchesAxis =
        (axis == .vertical && scrollAxes.contains(.vertical))
        || (axis == .horizontal && scrollAxes.contains(.horizontal))
      guard matchesAxis else { return nil }
      return primaryMatchingVirtualList(
        in: element.children[0], scrollAxes: scrollAxes, chainIDs: &chainIDs)
    case .fragment:
      guard element.children.count == 1 else { return nil }
      return primaryMatchingVirtualList(
        in: element.children[0], scrollAxes: scrollAxes, chainIDs: &chainIDs)
    case .presentation:
      guard element.children.count == 1 else { return nil }
      return primaryMatchingVirtualList(
        in: element.children[0], scrollAxes: scrollAxes, chainIDs: &chainIDs)
    case .layer:
      guard element.children.count == 2, isZeroSizedAuxiliary(element.children[1]) else {
        return nil
      }
      return primaryMatchingVirtualList(
        in: element.children[0], scrollAxes: scrollAxes, chainIDs: &chainIDs)
    case .zStack:
      var primaryChildIndex: Int?
      for idx in element.children.indices {
        if isZeroSizedAuxiliary(element.children[idx]) { continue }
        if primaryChildIndex != nil { return nil }
        primaryChildIndex = idx
      }
      guard let primaryChildIndex else { return nil }
      return primaryMatchingVirtualList(
        in: element.children[primaryChildIndex], scrollAxes: scrollAxes, chainIDs: &chainIDs)
    default:
      return nil
    }
  }
  private func primaryMatchingVirtualList(
    in element: Element,
    scrollAxes: Axis.Set
  ) -> ObjectIdentifier? {
    var unused: [Int] = []
    return primaryMatchingVirtualList(in: element, scrollAxes: scrollAxes, chainIDs: &unused)
  }
  private func isViewportFillingVirtualList(_ element: Element) -> Bool {
    guard let activeID = pass?.viewportFillingVirtualList,
      element.kind == .virtualList,
      let source = element.virtualListSource
    else { return false }
    return ObjectIdentifier(source) == activeID
  }
  private func measureVirtualList(_ e: Element, offer: ProposedViewSize) -> Size {
    let offeredW = offer.width.flatMap { $0.isFinite ? Double($0) : nil }
    let offeredH = offer.height.flatMap { $0.isFinite ? Double($0) : nil }
    guard let source = e.virtualListSource, source.count > 0 else {
      return Size(width: offeredW ?? 0, height: offeredH ?? 0)
    }
    if isViewportFillingVirtualList(e) {
      return Size(width: offeredW ?? 0, height: offeredH ?? 0)
    }
    // Preserve O(1) zero-eager-evaluation invariant for large virtual lists (> threshold).
    if source.count > ScrollViewportContext.virtualizationThreshold {
      if let w = offeredW, let h = offeredH {
        return Size(width: w, height: h)
      }
      if source.axis == .horizontal {
        let lanes = max(1, source.gridLanes)
        let defaultCross = Double(lanes) * 44.0 + Double(max(0, lanes - 1)) * source.spacing
        return Size(width: offeredW ?? 0, height: offeredH ?? defaultCross)
      }
      return Size(width: offeredW ?? 0, height: offeredH ?? 0)
    }
    let cacheKey = Cache.VirtualListMeasureKey(
      sourceKey: source.key,
      revision: source.revision,
      offeredWidth: source.axis == .vertical ? offeredW : nil,
      offeredHeight: source.axis == .horizontal ? offeredH : nil
    )
    if let cached = cache.virtualListMeasure.value(forKey: cacheKey) {
      return cached
    }
    let lanes: Int
    if source.axis == .vertical && source.gridMinItemExtent > 0, let w = offeredW, w > 0 {
      lanes = max(1, Int((w + source.spacing) / (source.gridMinItemExtent + source.spacing)))
    } else {
      lanes = max(1, source.gridLanes)
    }
    let measuredItems: [Size] = {
      let savedEnv = EnvironmentValues.current
      let savedEvalGraph = EvaluationGraph.active
      let savedGeometrySnapshot = GeometrySnapshot.active
      let savedActiveRoot = LifecycleRegistry.shared.activeRoot
      EnvironmentValues.current = source.capturedEnvironment
      EvaluationGraph.active = nil
      GeometrySnapshot.active = nil
      LifecycleRegistry.shared.activeRoot = nil
      let probeRoot = ViewPath()
      let probeRootID = ObjectIdentifier(probeRoot)
      let stateCountBefore = StateRegistry.shared.values.count
      let appStorageCountBefore = StateRegistry.shared.appStorageBindings.count
      let lifecycleCountBefore = LifecycleRegistry.shared.entries.count
      defer {
        let touchedState =
          StateRegistry.shared.values.count != stateCountBefore
          || StateRegistry.shared.appStorageBindings.count != appStorageCountBefore
        let touchedLifecycle =
          LifecycleRegistry.shared.entries.count != lifecycleCountBefore
          || LifecycleRegistry.shared.liveByRoot[probeRootID] != nil
          || LifecycleRegistry.shared.pendingByRoot[probeRootID] != nil
        if touchedState || touchedLifecycle {
          StateRegistry.shared.removeObserver(probeRoot)
        }
        LifecycleRegistry.shared.activeRoot = savedActiveRoot
        GeometrySnapshot.active = savedGeometrySnapshot
        EvaluationGraph.active = savedEvalGraph
        EnvironmentValues.current = savedEnv
      }
      return ReadTracking.withTracker(nil) {
        let laneW: Double? = offeredW.map {
          max(0, ($0 - Double(lanes - 1) * source.spacing) / Double(lanes))
        }
        let laneH: Double? = offeredH.map {
          max(0, ($0 - Double(lanes - 1) * source.spacing) / Double(lanes))
        }
        var sizes: [Size] = []
        sizes.reserveCapacity(source.count)
        for idx in 0..<source.count {
          let itemPath = probeRoot.appending(id: source.key).appending(index: idx)
          var sample = source.makeRowElement(at: idx, path: itemPath)
          sample = normalize(sample)
          resolveEnvironment(&sample, colorScheme: source.capturedEnvironment.colorScheme)
          if source.axis == .vertical {
            sizes.append(measure(sample, ProposedViewSize(width: laneW.map { CGFloat($0) }, height: nil)))
          } else {
            sizes.append(measure(sample, ProposedViewSize(width: nil, height: laneH.map { CGFloat($0) })))
          }
        }
        return sizes
      }
    }()
    let result: Size
    if source.axis == .vertical {
      let rows = (source.count + lanes - 1) / lanes
      var naturalH = Double(max(0, rows - 1)) * source.spacing
      var maxItemW = 0.0
      for r in 0..<rows {
        let start = r * lanes
        let end = min(source.count, start + lanes)
        var rowH = 0.0
        for i in start..<end {
          rowH = max(rowH, measuredItems[i].height)
          maxItemW = max(maxItemW, measuredItems[i].width)
        }
        naturalH += rowH
      }
      let naturalW =
        Double(lanes) * maxItemW + Double(max(0, lanes - 1)) * source.spacing
      result = Size(width: offeredW ?? naturalW, height: naturalH)
    } else {
      let cols = (source.count + lanes - 1) / lanes
      var naturalW = Double(max(0, cols - 1)) * source.spacing
      var maxItemH = 0.0
      for c in 0..<cols {
        let start = c * lanes
        let end = min(source.count, start + lanes)
        var colW = 0.0
        for i in start..<end {
          colW = max(colW, measuredItems[i].width)
          maxItemH = max(maxItemH, measuredItems[i].height)
        }
        naturalW += colW
      }
      let naturalH =
        Double(lanes) * maxItemH + Double(max(0, lanes - 1)) * source.spacing
      result = Size(width: naturalW, height: offeredH ?? naturalH)
    }
    cache.virtualListMeasure.setValue(result, forKey: cacheKey)
    return result
  }
  private struct GridLayout {
    let size: Size
    let rows: [(height: Double, widths: [Double])]
    let spacing: Double
  }

  /// A row advances by the column span of each cell. Compute the same
  /// proposals for both measurement and placement, including internal gaps.
  private func gridLayout(_ grid: Element, width: CGFloat?) -> GridLayout {
    let available = width.flatMap { $0.isFinite ? max(0, Double($0)) : nil }
    let gap = grid.props.padding.leading
    // Use occupied column boundaries. A large span cannot allocate an
    // unbounded array of empty tracks or create trailing phantom columns.
    var starts = Set<Int>()
    var rows = grid.children.map { row -> [Range<Int>] in
      guard row.kind == .container(.horizontal) else { return [] }
      var cursor = 0
      return row.children.enumerated().map { index, cell in
        let start = cursor
        starts.insert(start)
        let remaining = row.children.count - index - 1
        cursor += min(max(1, cell.props.gridColumnSpan), Int.max - remaining - cursor)
        return start..<cursor
      }
    }
    let count = starts.count
    let boundaries = starts.sorted()
    let indices = Dictionary(uniqueKeysWithValues: boundaries.enumerated().map { ($1, $0) })
    let spacing = count > 1 ? min(gap, (available ?? .infinity) / Double(count - 1)) : 0
    var columns = [Double](repeating: 0, count: count)
    var priorities = columns
    var flexible = Set<Int>()
    var spans: [(Range<Int>, Double)] = []
    var standaloneWidth = 0.0
    func spanWidth(_ range: Range<Int>) -> Double {
      columns[range].reduce(0, +) + Double(max(0, range.count - 1)) * spacing
    }
    func include(_ cell: Element, in range: Range<Int>) {
      guard !cell.props.gridUnsizedAxes.contains(.horizontal) else { return }
      let ideal = measure(cell, .unspecified).width
      if range.count == 1 {
        let i = range.lowerBound
        columns[i] = max(columns[i], ideal)
        priorities[i] = max(priorities[i], cell.props.layoutPriority)
      } else {
        spans.append((range, ideal))
      }
      if fills(cell, horizontal: true) { flexible.formUnion(range) }
    }
    for (i, row) in grid.children.enumerated() {
      if rows[i].isEmpty {
        if count > 0 {
          include(row, in: 0..<count)
        } else if !row.props.gridUnsizedAxes.contains(.horizontal) {
          let proposal = ProposedViewSize(width: width, height: nil)
          standaloneWidth = max(standaloneWidth, measure(row, proposal).width)
        }
        continue
      }
      for j in row.children.indices {
        let logical = rows[i][j]
        let start = indices[logical.lowerBound]!
        let end = indices[logical.upperBound]
          ?? boundaries[(start + 1)...].firstIndex(where: { $0 >= logical.upperBound }) ?? count
        rows[i][j] = start..<end
        include(row.children[j], in: start..<end)
      }
    }
    // Single-column cells set the minimums. A spanning cell only contributes
    // the width missing from the columns it actually covers.
    for (range, ideal) in spans.sorted(by: { $0.0.count < $1.0.count }) {
      let deficit = ideal - spanWidth(range)
      if deficit > 0 {
        for i in range { columns[i] += deficit / Double(range.count) }
      }
    }
    if let available, count > 0 {
      let budget = max(0, available - Double(count - 1) * spacing)
      let extra = budget - columns.reduce(0, +)
      if extra < 0 {
        columns = allocateMainSizes(ideals: columns, priorities: priorities, budget: budget)
      } else if !flexible.isEmpty {
        for i in flexible { columns[i] += extra / Double(flexible.count) }
      }
    }
    let total = count > 0 ? spanWidth(0..<count) : standaloneWidth
    let metrics = grid.children.enumerated().map { i, row -> (Double, [Double]) in
      let widths = rows[i].map(spanWidth)
      if widths.isEmpty {
        return (measure(row, ProposedViewSize(width: total, height: nil)).height, [])
      }
      var height = 0.0
      for (cell, w) in zip(row.children, widths) where !cell.props.gridUnsizedAxes.contains(.vertical) {
        height = max(height, measure(cell, ProposedViewSize(width: w, height: nil)).height)
      }
      return (height, widths)
    }
    let height = metrics.reduce(0.0) { $0 + $1.0 } + Double(max(0, rows.count - 1)) * grid.props.spacing
    return GridLayout(size: Size(width: total, height: height), rows: metrics, spacing: spacing)
  }
  private func fills(_ e: Element, horizontal: Bool) -> Bool {
    if isViewportFillingVirtualList(e) { return true }
    if let chain = pass?.viewportFillingChainIDs, !chain.isEmpty, e.layoutID != 0,
      chain.contains(e.layoutID)
    {
      let p = e.props
      let constrained =
        horizontal
        ? (p.frameWidth != nil || p.fixedWidth || p.maxWidth?.isFinite == true)
        : (p.frameHeight != nil || p.fixedHeight || p.maxHeight?.isFinite == true)
      if !constrained { return true }
    }
    guard let activePass = pass, e.layoutID != 0 else { return fillsUncached(e, horizontal: horizontal) }
    let flexibility: Cache.Flexibility
    if e.layoutID < 0 {
      if let result = activePass.localFlexibility[e.layoutID] {
        flexibility = result
      } else {
        let width = fillsUncached(e, horizontal: true)
        let height = fillsUncached(e, horizontal: false)
        flexibility = width ? (height ? .both : .horizontal) : (height ? .vertical : .neither)
        activePass.localFlexibility[e.layoutID] = flexibility
      }
    } else if let result = cache.flexibility[e.layoutID] {
      flexibility = result
    } else {
      let width = fillsUncached(e, horizontal: true)
      let height = fillsUncached(e, horizontal: false)
      flexibility = width ? (height ? .both : .horizontal) : (height ? .vertical : .neither)
      cache.flexibility[e.layoutID] = flexibility
    }
    return flexibility == .both || flexibility == (horizontal ? .horizontal : .vertical)
  }
  private func aspectProposal(
    _ p: NodeProps, child: Element, offer: ProposedViewSize
  ) -> ProposedViewSize {
    let resolvedRatio: Double?
    if let explicit = p.aspectRatio, explicit.isFinite, explicit > 0 {
      resolvedRatio = explicit
    } else {
      let ideal = measure(child, .unspecified)
      resolvedRatio = (ideal.width > 0 && ideal.height > 0) ? (ideal.width / ideal.height) : nil
    }
    guard let r = resolvedRatio, r > 0 else { return offer }
    let pw = offer.width.flatMap { $0.isFinite ? max(0, Double($0)) : nil }
    let ph = offer.height.flatMap { $0.isFinite ? max(0, Double($0)) : nil }
    let w: Double
    let h: Double
    switch (pw, ph) {
    case let (pw?, ph?):
      if p.aspectFit {
        w = min(pw, ph * r)
        h = w / r
      } else {
        w = max(pw, ph * r)
        h = w / r
      }
    case let (pw?, nil):
      w = pw
      h = pw / r
    case let (nil, ph?):
      h = ph
      w = ph * r
    case (nil, nil):
      let ideal = measure(child, .unspecified)
      if ideal.width > 0 && ideal.height > 0 {
        if p.aspectRatio == nil {
          w = ideal.width
          h = ideal.height
        } else if p.aspectFit {
          w = min(ideal.width, ideal.height * r)
          h = w / r
        } else {
          w = max(ideal.width, ideal.height * r)
          h = w / r
        }
      } else if ideal.width > 0 {
        w = ideal.width
        h = ideal.width / r
      } else if ideal.height > 0 {
        h = ideal.height
        w = ideal.height * r
      } else {
        return offer
      }
    }
    return ProposedViewSize(width: CGFloat(max(0, w)), height: CGFloat(max(0, h)))
  }
  private func boundedFlexMax(_ e: Element, horizontal: Bool) -> Double? {
    if let activePass = pass, e.layoutID != 0 {
      if horizontal {
        if let cached = activePass.boundedFlexMaxH[e.layoutID] { return cached }
      } else {
        if let cached = activePass.boundedFlexMaxV[e.layoutID] { return cached }
      }
      let result = boundedFlexMaxUncached(e, horizontal: horizontal)
      if horizontal {
        activePass.boundedFlexMaxH[e.layoutID] = result
      } else {
        activePass.boundedFlexMaxV[e.layoutID] = result
      }
      return result
    }
    return boundedFlexMaxUncached(e, horizontal: horizontal)
  }
  private func boundedFlexMaxUncached(_ e: Element, horizontal: Bool) -> Double? {
    let p = e.props
    if p.hasAspectConstraint { return nil }
    let fixedRange: Bool = {
      if horizontal {
        guard let minW = p.minWidth, let maxW = p.maxWidth, maxW.isFinite else { return false }
        return minW >= maxW
      } else {
        guard let minH = p.minHeight, let maxH = p.maxHeight, maxH.isFinite else { return false }
        return minH >= maxH
      }
    }()
    if horizontal
      ? (p.frameWidth != nil || p.fixedWidth || fixedRange)
      : (p.frameHeight != nil || p.fixedHeight || fixedRange)
    {
      return nil
    }
    let cap = horizontal ? p.maxWidth : p.maxHeight
    if let cap, cap.isFinite, cap > 0 {
      if horizontal ? p.fillWidth : p.fillHeight {
        return cap
      }
      switch e.kind {
      case .presentation, .padding, .frame, .layer, .styledButton:
        if let first = e.children.first,
          fills(first, horizontal: horizontal) || boundedFlexMax(first, horizontal: horizontal) != nil
        {
          return cap
        }
      default:
        break
      }
      return nil
    }
    switch e.kind {
    case .presentation, .padding, .frame, .layer, .styledButton:
      guard let first = e.children.first,
        let innerCap = boundedFlexMax(first, horizontal: horizontal)
      else { return nil }
      if e.kind == .padding {
        return innerCap + (horizontal ? p.padding.horizontal : p.padding.vertical)
      }
      return innerCap
    default:
      return nil
    }
  }
  private func fillsUncached(_ e: Element, horizontal: Bool) -> Bool {
    let p = e.props
    if p.hasAspectConstraint { return false }
    if horizontal
      ? p.frameWidth != nil || p.fixedWidth || (p.maxWidth?.isFinite == true)
      : p.frameHeight != nil || p.fixedHeight || (p.maxHeight?.isFinite == true)
    {
      return false
    }
    if horizontal ? p.fillWidth : p.fillHeight { return true }
    switch e.kind {
    case .presentation, .padding, .frame, .layer, .styledButton:
      return e.children.first.map { fills($0, horizontal: horizontal) } ?? false
    case .zStack: return e.children.contains { fills($0, horizontal: horizontal) }
    case .customLayout:
      guard let layout = e.layout else { return false }
      if let hinted = layout.fills(horizontal: horizontal) {
        return hinted
      }
      let ideal = layout.measure(.unspecified, children: e.children, engine: self)
      if horizontal {
        let probe = max(1, ideal.width) + 64
        let expanded = layout.measure(
          ProposedViewSize(width: probe, height: nil), children: e.children, engine: self)
        return expanded.width > ideal.width + 0.5
      } else {
        let probe = max(1, ideal.height) + 64
        let expanded = layout.measure(
          ProposedViewSize(width: nil, height: probe), children: e.children, engine: self)
        return expanded.height > ideal.height + 0.5
      }
    case .hostedView:
      guard let measureFn = e.hostedViewMeasure else { return true }
      let ideal = measureFn(.unspecified)
      if horizontal {
        let probe = max(1, ideal.width) + 64
        let expanded = measureFn(ProposedViewSize(width: probe, height: nil))
        return expanded.width > ideal.width + 0.5
      } else {
        let probe = max(1, ideal.height) + 64
        let expanded = measureFn(ProposedViewSize(width: nil, height: probe))
        return expanded.height > ideal.height + 0.5
      }
    case .virtualList:
      guard let source = e.virtualListSource else { return false }
      if source.count > ScrollViewportContext.virtualizationThreshold {
        return true
      }
      return horizontal ? (source.axis == .vertical) : (source.axis == .horizontal)
    case .container(let axis):
      if (axis == .horizontal) == horizontal {
        return e.children.contains { $0.kind == .spacer || fills($0, horizontal: horizontal) }
      }
      return e.children.contains { fills($0, horizontal: horizontal) }
    default: return false
    }
  }
  /// Resolves a `LazyVGrid` cell's placed size inside `slotSize` using its
  /// already-computed `(slotSize.width, nil)` measurement (`widthOnlySize`),
  /// skipping a redundant second subtree measurement when the cell either fills
  /// both axes or is invariant to finite height proposals.
  func gridCellSize(_ e: Element, in slotSize: CGSize, widthOnlySize: CGSize) -> CGSize {
    let p = e.props
    if !p.hasAspectConstraint && p.gridUnsizedAxes.isEmpty {
      let knownWidth: Double? =
        p.frameWidth.map(Self.clampNonNegative)
        ?? (fills(e, horizontal: true)
          ? Self.clampExtent(Double(slotSize.width), min: p.minWidth, max: p.maxWidth) : nil)
      let knownHeight: Double? =
        p.frameHeight.map(Self.clampNonNegative)
        ?? (fills(e, horizontal: false)
          ? Self.clampExtent(Double(slotSize.height), min: p.minHeight, max: p.maxHeight) : nil)
      if let knownWidth, let knownHeight {
        return CGSize(width: knownWidth, height: knownHeight)
      }
      if isHeightProposalInvariant(e) {
        return widthOnlySize
      }
    }
    return sizeThatFits(e, proposal: ProposedViewSize(slotSize))
  }
  private func isHeightProposalInvariant(_ e: Element) -> Bool {
    let p = e.props
    if p.hasAspectConstraint { return false }
    if p.frameHeight != nil { return true }
    if p.fillHeight || (p.minHeight != nil && p.minHeight == p.maxHeight) { return false }
    switch e.kind {
    case .text, .button, .image, .empty, .spacer:
      return true
    case .container(.vertical), .fragment:
      return !fills(e, horizontal: false)
    case .padding, .frame, .layer, .styledButton, .presentation:
      guard let first = e.children.first else { return true }
      return isHeightProposalInvariant(first)
    default:
      return false
    }
  }
  private func fit(_ e: Element, in size: Size) -> Size {
    let p = e.props
    let knownWidth: Double? =
      p.frameWidth.map(Self.clampNonNegative)
      ?? (fills(e, horizontal: true)
        ? Self.clampExtent(size.width, min: p.minWidth, max: p.maxWidth) : nil)
    let knownHeight: Double? =
      p.frameHeight.map(Self.clampNonNegative)
      ?? (fills(e, horizontal: false)
        ? Self.clampExtent(size.height, min: p.minHeight, max: p.maxHeight) : nil)
    if let knownWidth, let knownHeight {
      return Size(width: knownWidth, height: knownHeight)
    }
    let natural = measure(e, ProposedViewSize(width: size.width, height: size.height))
    return Size(width: knownWidth ?? natural.width, height: knownHeight ?? natural.height)
  }
  // Measure and place using the same ascent and descent. A non-text
  // child contributes its bottom edge unless it supplies an alignment guide.
  private func baselineRow(_ stack: Element, sizes: [Size]) -> (height: Double, shifts: [Double])? {
    let guide = stack.props.verticalAlignment
    guard guide == .firstTextBaseline || guide == .lastTextBaseline,
      EnvironmentValues.current.drawsDesktopControls
    else { return nil }
    let values = stack.children.indices.map { i in
      baseline(of: stack.children[i], size: sizes[i], guide: guide)
    }
    let above = values.max() ?? 0
    let below = sizes.indices.map { sizes[$0].height - values[$0] }.max() ?? 0
    return (above + below, values.map { above - $0 })
  }

  private func baseline(of node: Element, size: Size, guide: VerticalAlignment) -> Double {
    let props = node.props
    var value = size.height
    if node.kind == .text, props.textRuns.isEmpty,
      let offset = TextMeasureRequest.desktopBaseline(
        font: props.font, height: size.height, last: guide == .lastTextBaseline)
    {
      value = offset
    } else if let child = node.children.first {
      switch node.kind {
      case .padding:
        let inner = Size(
          width: max(0, size.width - props.padding.horizontal),
          height: max(0, size.height - props.padding.vertical))
        value = props.padding.top + baseline(of: child, size: inner, guide: guide)
      case .frame:
        let inner = fit(child, in: size)
        let origin = aligned(inner, in: Rect(origin: .zero, size: size), alignment: props.alignment)
        value = origin.minY + baseline(of: child, size: inner, guide: guide)
      case .layer, .styledButton, .presentation:
        value = baseline(of: child, size: size, guide: guide)
      default: break
      }
    }
    if let compute = node.verticalGuides[guide] {
      var dimensions = ViewDimensions(width: CGFloat(size.width), height: CGFloat(size.height))
      dimensions.textBaseline = CGFloat(value)
      return Double(compute(dimensions))
    }
    return value
  }

  private func resolveHorizontalGuide(
    _ element: Element, size: Size, guide: HorizontalAlignment
  ) -> Double? {
    if element.layoutID != 0 && !element.hasHorizontalGuides { return nil }
    if let compute = element.horizontalGuides[guide] {
      let dims = ViewDimensions(width: CGFloat(size.width), height: CGFloat(size.height))
      return Double(compute(dims))
    }
    switch element.kind {
    case .container(.horizontal):
      var x = 0.0
      let spacing = element.props.spacing
      for child in element.children {
        let childSize: Size
        if child.kind == .spacer {
          childSize = Size(width: child.props.spacerMinLength, height: 0)
        } else {
          childSize = measure(child, ProposedViewSize(width: nil, height: CGFloat(size.height)))
        }
        if let childGuide = resolveHorizontalGuide(child, size: childSize, guide: guide) {
          return x + childGuide
        }
        x += childSize.width + spacing
      }
      return nil
    case .padding:
      guard let first = element.children.first else { return nil }
      let innerSize = Size(
        width: max(0, size.width - element.props.padding.horizontal),
        height: max(0, size.height - element.props.padding.vertical))
      return resolveHorizontalGuide(first, size: innerSize, guide: guide)
        .map { element.props.padding.leading + $0 }
    case .frame, .layer, .fragment, .styledButton, .presentation:
      guard let first = element.children.first else { return nil }
      return resolveHorizontalGuide(first, size: size, guide: guide)
    default:
      return nil
    }
  }
  private func aligned(
    _ size: Size, in rect: Rect, alignment: Alignment, child: Element? = nil,
    applyHorizontalGuide: Bool = true, applyVerticalGuide: Bool = true
  ) -> Rect {
    let dx =
      alignment.horizontal == .leading || alignment.horizontal.isCustom
      ? 0
      : alignment.horizontal == .trailing ? rect.width - size.width : (rect.width - size.width) / 2
    let dy =
      alignment.vertical == .top
      ? 0
      : alignment.vertical == .bottom ? rect.height - size.height : (rect.height - size.height) / 2
    let dimensions = ViewDimensions(width: CGFloat(size.width), height: CGFloat(size.height))
    let hAdjust: Double =
      applyHorizontalGuide
      ? (child?.horizontalGuides[alignment.horizontal].map {
          Double(dimensions[alignment.horizontal] - $0(dimensions))
        } ?? 0)
      : 0
    let vAdjust: Double =
      applyVerticalGuide
      ? (child?.verticalGuides[alignment.vertical].map {
          Double(dimensions[alignment.vertical] - $0(dimensions))
        } ?? 0)
      : 0
    return Rect(
      x: rect.minX + dx + hAdjust,
      y: rect.minY + dy + vAdjust,
      width: size.width, height: size.height)
  }
  private func place(_ e: inout Element, in baseOffered: Rect) {
    let savedSafeArea = pass?.activeSafeAreaInsets ?? .zero
    let (offered, nextSafeArea) = expandSafeArea(in: baseOffered, edges: e.props.ignoredSafeAreaEdges)
    pass?.activeSafeAreaInsets = nextSafeArea
    defer { pass?.activeSafeAreaInsets = savedSafeArea }
    if e.reusesLayout {
      let origin = Point(x: offered.minX + e.props.offsetX, y: offered.minY + e.props.offsetY)
      let stationary = origin == e.frame.origin && e.layoutContext == GeometryContext.current
      let dx = origin.x - e.frame.minX
      let dy = origin.y - e.frame.minY
      if offered.size == e.frame.size
        && (stationary || e.supportsTranslation || canTranslateScroll(e, dx: dx, dy: dy))
      {
        if e.hasDynamicLayout { retainGeometry(e) }
        if !stationary {
          translate(&e, dx: origin.x - e.frame.minX, dy: origin.y - e.frame.minY)
        }
        return
      }
      e.reusesLayout = false
    }
    if !e.hasDynamicLayout, !e.children.isEmpty, e.layoutID != 0,
      !(pass?.dirtyBoundaries.contains(e.layoutID) == true),
      let previous = cache.placements[e.layoutID],
      (!e.hasLazyCache || previous.scrollViewport == pass?.activeScrollViewport),
      previous.offered.size == offered.size,
      previous.layoutContext == GeometryContext.current,
      sameTreeShape(e, previous.tree)
    {
      let dx = offered.minX - previous.offered.minX
      let dy = offered.minY - previous.offered.minY
      if dx == 0 && dy == 0 && previous.layoutContext == GeometryContext.current {
        applyFrames(&e, from: previous.tree)
        // A size-preserving leaf text patch does not change any cached
        // placement. restorePlacement refreshes rendered text against the
        // stored input. Only a relaid-out fixed boundary changes descendants.
        if let pass, !pass.dirtyBoundaries.isEmpty, pass.boundarySubtreeIDs.contains(e.layoutID) {
          cache.placements[e.layoutID] = Cache.Placement(
            offered: offered, scrollViewport: pass.activeScrollViewport, element: e)
        }
        return
      } else if !e.hasLazyCache && e.supportsTranslation {
        applyFrames(&e, from: previous.tree, dx: dx, dy: dy)
        cache.placements[e.layoutID] = Cache.Placement(
          offered: offered, scrollViewport: pass?.activeScrollViewport, element: e)
        return
      }
    }
    defer {
      if !e.geometryChangeHandlers.isEmpty {
        let snap = GeometrySnapshot(
          rect: CGRect(x: e.frame.minX, y: e.frame.minY, width: e.frame.width, height: e.frame.height),
          namedOrigins: e.layoutContext
        )
        let proxy = GeometryProxy(snapshot: snap)
        let handlers = e.geometryChangeHandlers
        LifecycleRegistry.shared.enqueue {
          for h in handlers { h(proxy) }
        }
      }
      e.updateOverflow()
      e.hasPresentation =
        (e.kind == .presentation && e.children.count > 1)
        || e.children.contains { $0.hasPresentation }
      e.hasLayoutAnimation = e.hasLayoutAnimation || e.children.contains { $0.hasLayoutAnimation }
      e.hasScopedAnimation = e.hasScopedAnimation || e.children.contains { $0.hasScopedAnimation }
      if !e.hasDynamicLayout && !e.children.isEmpty && e.layoutID != 0 {
        cache.placements[e.layoutID] = Cache.Placement(
          offered: offered, scrollViewport: pass?.activeScrollViewport, element: e)
      }
    }
    let rect = Rect(
      x: offered.minX + e.props.offsetX, y: offered.minY + e.props.offsetY, width: offered.width,
      height: offered.height)
    e.frame = rect
    e.layoutContext = GeometryContext.current
    let namedOrigins = GeometryContext.current
    if let name = e.props.coordinateSpace {
      GeometryContext.current[name] = CGPoint(x: rect.minX, y: rect.minY)
    }
    defer { GeometryContext.current = namedOrigins }
    switch e.kind {
    case .text:
      if leafMeasurer != nil {
        e.props.renderedText = e.props.text
      } else {
        e.props.renderedText = textLayout(e.props, width: rect.width).text
      }
    case .frame:
      if !e.children.isEmpty {
        let child = e.children[0]
        let targetSize: Size
        if e.props.hasAspectConstraint {
          let constrained = aspectProposal(
            e.props, child: child,
            offer: ProposedViewSize(width: CGFloat(rect.width), height: CGFloat(rect.height)))
          targetSize = Size(
            width: constrained.width.map { Double($0) } ?? rect.width,
            height: constrained.height.map { Double($0) } ?? rect.height)
        } else if child.hasLazyCache, let limit = e.props.frameWidth ?? e.props.maxWidth,
          limit >= 0, limit < rect.width
        {
          // A scroll view can expand the outer frame to cover its viewport.
          // Keep the width constraint used for measurement when fitting a
          // lazy child whose column count can depend on that width.
          targetSize = Size(width: limit, height: rect.height)
        } else {
          targetSize = rect.size
        }
        var placedSize = fit(child, in: targetSize)
        if child.kind == .textField,
          e.props.frameHeight != nil || (e.props.fillHeight && !child.props.autoGrowsMultiline)
        {
          placedSize.height = max(placedSize.height, targetSize.height)
        }
        place(
          &e.children[0],
          in: aligned(
            placedSize, in: rect, alignment: e.props.alignment, child: child))
      }
    case .padding:
      if !e.children.isEmpty {
        let inner = rect.inset(by: e.props.padding)
        let child = e.children[0]
        let size = child.isContainer ? inner.size : fit(child, in: inner.size)
        place(&e.children[0], in: Rect(origin: inner.origin, size: size))
      }
    case .layer:
      guard e.children.count == 2 else { return }
      place(&e.children[0], in: rect)
      let child = e.children[1]
      place(
        &e.children[1],
        in: aligned(fit(child, in: rect.size), in: rect, alignment: e.props.alignment, child: child)
      )
    case .presentation:
      if !e.children.isEmpty { place(&e.children[0], in: rect) }
      if e.children.count > 1 {
        let savedScrollOrigin = pass?.activeScrollContentOrigin
        let savedScrollViewport = pass?.activeScrollViewport
        pass?.activeScrollContentOrigin = nil
        pass?.activeScrollViewport = nil
        defer {
          pass?.activeScrollContentOrigin = savedScrollOrigin
          pass?.activeScrollViewport = savedScrollViewport
        }
        let panel = e.children[1]
        func unboundedScrollContentHeight(_ node: Element, width: CGFloat) -> Double? {
          if node.props.frameHeight != nil || node.props.idealHeight != nil { return nil }
          if node.kind == .scroll && node.props.scrollAxes.contains(.vertical) {
            return node.children.first.map {
              measure($0, ProposedViewSize(width: width, height: nil)).height
            }
          }
          if node.kind == .frame || node.kind == .padding || node.kind == .layer || node.kind == .fragment {
            let innerW = node.kind == .padding ? max(0, width - CGFloat(node.props.padding.horizontal)) : width
            for child in node.children {
              if let h = unboundedScrollContentHeight(child, width: innerW) {
                return h + (node.kind == .padding ? node.props.padding.vertical : 0)
              }
            }
          }
          return nil
        }
        let explicitW = panel.props.frameWidth ?? panel.props.idealWidth
        // The button is an anchor, not the available width for its popover.
        let viewportWidth = pass?.viewportSize.width ?? 0
        let availW = e.presentationPopoverChrome && viewportWidth > 0 && !EnvironmentValues.current.drawsDesktopControls
          ? viewportWidth : (rect.width > 0 ? rect.width : viewportWidth)
        let availH = rect.height > 0 ? rect.height : (pass?.viewportSize.height ?? 0)
        let isSheet = panel.props.semanticControl?.kind == "sheet"
        let isFullScreenSheet = isSheet && panel.props.semanticControl?.styleName == "fullScreenCover"
        let activeDetent = isSheet ? panel.presentationConfig?.selectedDetent : nil
        let isMobileSheet = isSheet && availW > 0 && availW <= 560
        let defaultW: Double
        if isFullScreenSheet && availW > 0 {
          defaultW = availW
        } else if isMobileSheet {
          #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
          defaultW = activeDetent == nil ? availW : max(1, availW - 16)
          #else
          defaultW = availW
          #endif
        } else {
          defaultW = availW > 0 ? min(640.0, max(240.0, availW - 24.0)) : 640.0
        }
        let proposedW: CGFloat = CGFloat(isFullScreenSheet ? defaultW : (explicitW ?? defaultW))
        let explicitH = panel.props.frameHeight ?? panel.props.idealHeight
        let detentH: Double? =
          isFullScreenSheet
          ? (availH > 0 ? availH : nil)
          : activeDetent.map { active in
            let height = active.resolvedHeight(in: availH)
            guard let config = panel.presentationConfig, config.dragOffset != 0,
              let detents = config.detents else { return height }
            // A single drag moves to an adjacent detent. Relayout the whole sheet,
            // including safeAreaInset and pinned actions, as the finger moves.
            let heights = detents.map { $0.resolvedHeight(in: availH) }
            let lower = heights.filter { $0 < height }.max() ?? min(80, height)
            let upper = heights.filter { $0 > height }.min() ?? height
            return max(lower, min(upper, height - config.dragOffset))
          }
        let proposedH: CGFloat? =
          detentH.map { CGFloat($0) }
          ?? explicitH.map { CGFloat($0) }
          ?? unboundedScrollContentHeight(panel, width: proposedW).map { CGFloat(min(520, max(10, $0))) }
        var size = measure(panel, ProposedViewSize(width: proposedW, height: proposedH))
        if isFullScreenSheet && availW > 0 && availH > 0 {
          size = Size(width: availW, height: availH)
        } else if let detentH {
          if explicitW == nil && availW > 0 {
            size.width = Double(proposedW)
          }
          size.height = detentH
          e.children[1].props.semanticControl?.doubleValue = detentH
        } else {
          if explicitW == nil && availW > 0 && size.width > Double(proposedW) {
            size.width = Double(proposedW)
          }
          if explicitH == nil && size.height > 520 {
            size.height = 520
          }
        }
        place(
          &e.children[1],
          in: Rect(x: rect.minX, y: rect.maxY, width: size.width, height: size.height))
      }
    case .styledButton: if !e.children.isEmpty { place(&e.children[0], in: rect) }
    case .zStack:
      for i in e.children.indices {
        let child = e.children[i]
        let savedChildSafe = pass?.activeSafeAreaInsets ?? .zero
        let (childBounds, nextChildSafe) = expandSafeArea(in: rect, edges: child.props.ignoredSafeAreaEdges)
        pass?.activeSafeAreaInsets = nextChildSafe
        let fitted = fit(child, in: childBounds.size)
        place(
          &e.children[i],
          in: aligned(fitted, in: childBounds, alignment: e.props.alignment, child: child))
        pass?.activeSafeAreaInsets = savedChildSafe
      }
    case .geometry:
      if let builder = e.geometryBuilder {
        let priorMountedChild =
          (e.evaluationID != 0 ? pass?.mountedGeometryChildren[e.evaluationID] : nil)
          ?? e.children.first
        let cgRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        let snapshot = GeometrySnapshot(
          rect: cgRect,
          namedOrigins: GeometryContext.current,
          safeAreaInsets: pass?.activeSafeAreaInsets ?? .zero)
        snapshot.capture {
          let started = Date.timeIntervalSinceReferenceDate
          var child: Element
          if let evaluations = pass?.evaluations, e.evaluationID != 0 {
            child = evaluations.evaluateGeometry(
              ownerID: e.evaluationID,
              rect: cgRect,
              namedOrigins: GeometryContext.current
            ) {
              builder(cgRect)
            }
          } else {
            child = builder(cgRect)
          }
          child = normalize(
            child,
            previous: e.evaluationID != 0 ? cache.geometryNormalized[e.evaluationID] : nil)
          if e.evaluationID != 0 {
            cache.geometryNormalized[e.evaluationID] = child
          }
          pass?.geometryMilliseconds += (Date.timeIntervalSinceReferenceDate - started) * 1000
          resolveEnvironment(
            &child, inheritedForeground: e.props.foreground, inheritedDisabled: !e.props.enabled,
            inheritedOpacity: e.props.opacity, inheritedVisible: e.props.visible,
            inheritedLineLimit: e.props.lineLimit, inheritedLineSpacing: e.props.lineSpacing,
            previous: priorMountedChild, inheritedHitTesting: e.props.hitTesting,
            inheritedMinLineLimit: e.props.minLineLimit)
          if let pass, let animator = pass.animator {
            animator.applyGeometryChild(
              &child,
              geometryID: e.id,
              fallbackPrevious: priorMountedChild,
              renderPass: pass.renderPass,
              now: pass.now)
          }
          identify(&child, previousGeometry: cache.geometryContent[e.layoutID])
          e.children = [child]
          place(&e.children[0], in: rect)
          if e.layoutID != 0 { cache.geometryContent[e.layoutID] = e.children[0] }
        }
        e.geometrySnapshot = snapshot
        e.hasPresentation = e.children.contains { $0.hasPresentation }
        e.hasLayoutAnimation = e.hasLayoutAnimation || e.children.contains { $0.hasLayoutAnimation }
        e.hasScopedAnimation = e.hasScopedAnimation || e.children.contains { $0.hasScopedAnimation }
      }
    case .grid:
      let layout = gridLayout(e, width: rect.width)
      var y = rect.minY
      for (i, row) in layout.rows.enumerated() {
        // Grid places cells directly. Invalidate reused rows even when their
        // own frame is unchanged so rebuilt GeometryReaders receive IDs.
        e.children[i].reusesLayout = false
        let frame = Rect(x: rect.minX, y: y, width: layout.size.width, height: row.height)
        if row.widths.isEmpty {
          place(&e.children[i], in: frame)
        } else {
          e.children[i].frame = frame
          var x = rect.minX
          for (j, width) in row.widths.enumerated() {
            let cell = e.children[i].children[j]
            let alignment = cell.props.gridColumnAlignment ?? e.props.alignment.horizontal
            var cellWidth = width
            if alignment != .center && !fills(cell, horizontal: true)
              && !cell.props.gridUnsizedAxes.contains(.horizontal)
            {
              cellWidth = min(width, measure(cell, .unspecified).width)
            }
            let origin = alignment == .trailing ? x + width - cellWidth : x
            place(&e.children[i].children[j],
              in: Rect(x: origin, y: y, width: cellWidth, height: row.height))
            x += width + layout.spacing
          }
          e.children[i].updateOverflow()
        }
        y += row.height + e.props.spacing
      }
    case .customLayout:
      if let layout = e.layout {
        if let stackKey = e.lazyCacheKey,
          let origin = pass?.activeScrollContentOrigin,
          let vp = pass?.activeScrollViewport
        {
          LazyHeightCache.shared.recordStackViewport(
            stack: stackKey,
            offsetX: max(0, rect.minX - Double(origin.x)),
            offsetY: max(0, rect.minY - Double(origin.y)),
            viewportWidth: vp.width,
            viewportHeight: vp.height)
        }
        let frames = layout.placements(
          CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height),
          children: e.children, engine: self)
        e.customLayoutFrames = frames
        for i in e.children.indices {
          let f = frames[i]
          place(&e.children[i], in: Rect(x: f.minX, y: f.minY, width: f.width, height: f.height))
          if let stackKey = e.lazyCacheKey, let itemID = e.children[i].explicitID,
             !e.children[i].children.isEmpty
          {
            let h = Double(f.height)
            let w = Double(f.width)
            if h > 1 {
              LazyHeightCache.shared.record(stack: stackKey, item: itemID, height: h)
              LazyHeightCache.shared.record(stack: stackKey, item: AnyHashable("__grid_row"), height: h)
            }
            if w > 1 {
              LazyHeightCache.shared.record(stack: stackKey, item: AnyHashable("__grid_col"), height: w)
            }
          }
        }
      }
    case .scroll:
      guard !e.children.isEmpty else { return }
      GeometryContext.current[AnyHashable(ScrollCoordinateSpaceKey.shared)] = CGPoint(
        x: rect.minX, y: rect.minY
      )
      let insets = e.props.scrollContentInsets
      let visibleHeight = max(0, rect.height - insets.top - insets.bottom)
      let visibleWidth = max(0, rect.width - insets.leading - insets.trailing)
      var primaryChainIDs: [Int] = []
      let primaryVL =
        EnvironmentValues.current.usesNativeScroll
        ? primaryMatchingVirtualList(
          in: e.children[0], scrollAxes: e.props.scrollAxes, chainIDs: &primaryChainIDs)
        : nil
      let size: Size
      if primaryVL != nil {
        size = Size(width: visibleWidth, height: visibleHeight)
      } else {
        let natural = measure(
          e.children[0],
          ProposedViewSize(
            width: e.props.scrollAxes.contains(.horizontal) ? nil : rect.width,
            height: e.props.scrollAxes.contains(.vertical) ? nil : visibleHeight))
        size = Size(
          width: e.props.scrollAxes.contains(.horizontal)
            ? natural.width : max(visibleWidth, natural.width),
          height: e.props.scrollAxes.contains(.vertical)
            ? natural.height : max(visibleHeight, natural.height))
      }
      let minX = -insets.leading
      let maxX = max(minX, size.width + insets.trailing - rect.width)
      let minY = -insets.top
      let maxY = max(minY, size.height + insets.bottom - rect.height)
      let offset = Point(
        x: max(minX, min(e.props.scrollOffset.x, maxX)),
        y: max(minY, min(e.props.scrollOffset.y, maxY)))
      func frame(at offset: Point) -> Rect {
        Rect(
          x: rect.minX - offset.x, y: rect.minY - offset.y,
          width: size.width, height: size.height)
      }
      e.props.scrollOffset = offset
      let savedScrollOrigin = pass?.activeScrollContentOrigin
      let savedScrollViewport = pass?.activeScrollViewport
      let savedPrimaryVL = pass?.viewportFillingVirtualList
      let savedPrimaryChain = pass?.viewportFillingChainIDs ?? []
      defer {
        pass?.activeScrollContentOrigin = savedScrollOrigin
        pass?.activeScrollViewport = savedScrollViewport
        pass?.viewportFillingVirtualList = savedPrimaryVL
        pass?.viewportFillingChainIDs = savedPrimaryChain
      }
      if let primaryVL {
        pass?.viewportFillingVirtualList = primaryVL
        pass?.viewportFillingChainIDs = primaryChainIDs
      }
      let initialContentFrame = frame(at: offset)
      pass?.activeScrollContentOrigin = CGPoint(
        x: initialContentFrame.minX, y: initialContentFrame.minY)
      pass?.activeScrollViewport = Rect(x: rect.minX + insets.leading, y: rect.minY + insets.top,
                                        width: visibleWidth, height: visibleHeight)
      let priorGridChanges = pass?.gridWidthChanges
      place(&e.children[0], in: initialContentFrame)
      var finalOffset = offset
      // A provisional grid still groups the target using the previous
      // width. Keep the request pending until the refined placement.
      if let target = e.scrollTarget, pass?.gridWidthChanges == priorGridChanges,
        let match = scrollTargetFrame(target.id, in: e.children[0])
      {
        let anchor = target.anchor ?? .topLeading
        let next = Point(
          x: e.props.scrollAxes.contains(.horizontal)
            ? max(
              minX,
              min(
                maxX,
                offset.x + match.minX - (rect.minX + insets.leading) + anchor.x * (match.width - visibleWidth)))
            : offset.x,
          y: e.props.scrollAxes.contains(.vertical)
            ? max(
              minY,
              min(
                maxY,
                offset.y + match.minY - (rect.minY + insets.top) + anchor.y * (match.height - visibleHeight)))
            : offset.y)
        finalOffset = next
        e.props.scrollOffset = next
        let targetContentFrame = frame(at: next)
        pass?.activeScrollContentOrigin = CGPoint(
          x: targetContentFrame.minX, y: targetContentFrame.minY)
        place(&e.children[0], in: targetContentFrame)
        let scroll = e.scrollAction
        let complete = e.completeScrollTarget
        LifecycleRegistry.shared.enqueue {
          complete?()
          scroll?(next)
        }
      }
      if !e.scrollGeometryHandlers.isEmpty && !EnvironmentValues.current.usesNativeScroll {
        let geo = ScrollGeometry(
          contentOffset: CGPoint(x: finalOffset.x, y: finalOffset.y),
          contentSize: CGSize(width: size.width, height: size.height),
          contentInsets: insets,
          containerSize: CGSize(width: rect.width, height: rect.height)
        )
        let handlers = e.scrollGeometryHandlers
        LifecycleRegistry.shared.enqueue {
          for h in handlers { h(geo) }
        }
      }
    case .container(let axis): placeStack(&e, axis: axis, in: rect)
    case .fragment: placeStack(&e, axis: .vertical, in: rect)
    default: break
    }
  }
  private func scrollTargetFrame(_ id: AnyHashable, in element: Element) -> Rect? {
    if element.explicitID == id { return element.frame }
    for child in element.children {
      if let match = scrollTargetFrame(id, in: child) { return match }
    }
    return nil
  }
  private func placeStack(_ e: inout Element, axis: Axis, in rect: Rect) {
    let vertical = axis == .vertical
    if let stackKey = e.lazyCacheKey,
      let origin = pass?.activeScrollContentOrigin,
      let vp = pass?.activeScrollViewport
    {
      LazyHeightCache.shared.recordStackViewport(
        stack: stackKey,
        offsetX: max(0, rect.minX - Double(origin.x)),
        offsetY: max(0, rect.minY - Double(origin.y)),
        viewportWidth: vp.width,
        viewportHeight: vp.height)
    }
    let indices = e.children.indices
    let mainExtent = vertical ? rect.height : rect.width
    let crossExtent = vertical ? rect.width : rect.height
    let proposal = ProposedViewSize(
      width: vertical ? rect.width : nil, height: vertical ? nil : rect.height)
    let alignment = Alignment(
      horizontal: e.props.horizontalAlignment, vertical: e.props.verticalAlignment)
    let spacings = Double(max(0, indices.count - 1)) * e.props.spacing
    var fixed = spacings
    var sizes: [(natural: Size, flex: Double, flexExtent: Double, priority: Double)] =
      Array(repeating: (.zero, 0, 0, 0), count: indices.count)
    for (pos, i) in indices.enumerated() where !e.children[i].props.isLazyPlaceholder {
      let child = e.children[i]
      let boundedCap = boundedFlexMax(child, horizontal: !vertical)
      let flex =
        child.props.flex > 0 || fills(child, horizontal: !vertical) || boundedCap != nil
        ? max(1, child.props.flex) : 0
      let minFlexReserve: Double = {
        guard flex > 0 else { return 0 }
        if child.kind == .spacer { return max(0, child.props.spacerMinLength) }
        let rawMin = vertical ? child.props.minHeight : child.props.minWidth
        guard let rawMin, rawMin.isFinite, rawMin > 0 else { return 0 }
        let rawMax = (vertical ? child.props.maxHeight : child.props.maxWidth) ?? boundedCap
        if let rawMax, rawMax.isFinite { return max(0, min(rawMin, rawMax)) }
        return rawMin
      }()
      let natural: Size
      if flex > 0 {
        natural = .zero
      } else {
        natural = measure(child, proposal)
      }
      sizes[pos] = (natural, flex, minFlexReserve, child.props.layoutPriority)
      if let stackKey = e.lazyCacheKey, let itemID = child.explicitID, flex == 0
      {
        LazyHeightCache.shared.record(
          stack: stackKey, item: itemID, height: vertical ? natural.height : natural.width)
      }
      if flex > 0 {
        fixed += minFlexReserve
      } else {
        fixed += vertical ? natural.height : natural.width
      }
    }
    for (pos, i) in indices.enumerated() where e.children[i].props.isLazyPlaceholder {
      let natural: Size
      if let stackKey = e.lazyCacheKey, let itemID = e.children[i].explicitID {
        // Measuring visible rows can change a gap after layout identities
        // were assigned. Use the same live estimate as stack measurement.
        let est = LazyHeightCache.shared.placeholderExtent(stack: stackKey, item: itemID)
        if vertical {
          e.children[i].props.frameHeight = est
          natural = Size(width: 0, height: est)
        } else {
          e.children[i].props.frameWidth = est
          natural = Size(width: est, height: 0)
        }
      } else {
        natural = measure(e.children[i], proposal)
      }
      sizes[pos] = (natural, 0, 0, e.children[i].props.layoutPriority)
      fixed += vertical ? natural.height : natural.width
    }
    var cursor = vertical ? rect.minY : rect.minX
    if fixed > mainExtent,
      !vertical || sizes.dropFirst().contains(where: { $0.priority != sizes[0].priority })
    {
      let nonFlexPositions = sizes.indices.filter { sizes[$0].flex == 0 }
      let spacerReserve = sizes.reduce(0.0) { $0 + $1.flexExtent }
      let allocated = allocateMainSizes(
        ideals: nonFlexPositions.map { vertical ? sizes[$0].natural.height : sizes[$0].natural.width },
        priorities: nonFlexPositions.map { sizes[$0].priority },
        budget: max(0, mainExtent - spacings - spacerReserve))
      for (pos, extent) in zip(nonFlexPositions, allocated) {
        let naturalMain = vertical ? sizes[pos].natural.height : sizes[pos].natural.width
        if extent + 0.5 < naturalMain {
          let child = e.children[indices[pos]]
          if vertical {
            let compressed = measure(
              child, ProposedViewSize(width: CGFloat(rect.width), height: CGFloat(extent)))
            sizes[pos].natural = Size(width: compressed.width, height: extent)
          } else {
            let compressed = measure(
              child, ProposedViewSize(width: CGFloat(extent), height: CGFloat(rect.height)))
            sizes[pos].natural = Size(width: extent, height: compressed.height)
          }
        }
      }
      fixed =
        spacings + spacerReserve
        + sizes.reduce(0) { $0 + ($1.flex > 0 ? 0 : (vertical ? $1.natural.height : $1.natural.width)) }
    }
    var available = max(0, mainExtent - fixed)
    let flexPositions = available > 0 ? sizes.indices.filter { sizes[$0].flex > 0 } : []
    if !flexPositions.isEmpty {
      var effectivePriorities = [Double](repeating: 0, count: sizes.count)
      for pos in flexPositions {
        let child = e.children[indices[pos]]
        effectivePriorities[pos] =
          (child.kind == .spacer && sizes[pos].priority == 0)
          ? -Double.greatestFiniteMagnitude
          : sizes[pos].priority
      }
      for tierPositions in priorityTiers(flexPositions, priority: { effectivePriorities[$0] }) {
        guard available > 1e-6 else { break }
        var active = tierPositions
        while !active.isEmpty && available > 1e-6 {
          let tierFlex = active.reduce(0.0) { $0 + sizes[$1].flex }
          var used = 0.0
          var remaining: [Int] = []
          remaining.reserveCapacity(active.count)
          for pos in active {
            let rawShare = available * sizes[pos].flex / max(1, tierFlex)
            let child = e.children[indices[pos]]
            let maxCap = (vertical ? child.props.maxHeight : child.props.maxWidth)
              ?? boundedFlexMax(child, horizontal: !vertical)
            let capped: Double
            if let maxCap, maxCap.isFinite {
              let headroom = max(0, maxCap - sizes[pos].flexExtent)
              if rawShare >= headroom - 1e-6 {
                capped = headroom
              } else {
                capped = rawShare
                remaining.append(pos)
              }
            } else {
              capped = rawShare
              remaining.append(pos)
            }
            sizes[pos].flexExtent += capped
            used += capped
          }
          available = max(0, available - used)
          if used <= 1e-6 || remaining.count == active.count {
            break
          }
          active = remaining
        }
      }
    }
    for (pos, i) in indices.enumerated() where sizes[pos].flex > 0 {
      let child = e.children[i]
      guard child.kind != .spacer, !(child.props.flex > 0 || fills(child, horizontal: vertical))
      else { continue }
      let allocated = sizes[pos].flexExtent
      sizes[pos].natural = measure(
        child,
        vertical
          ? ProposedViewSize(width: CGFloat(rect.width), height: CGFloat(allocated))
          : ProposedViewSize(width: CGFloat(allocated), height: CGFloat(rect.height)))
    }
    var customGuideShifts: [Double]? = nil
    if !vertical, alignment.vertical == .firstTextBaseline || alignment.vertical == .lastTextBaseline,
      let row = baselineRow(e, sizes: sizes.map { $0.natural })
    {
      customGuideShifts = row.shifts.map { $0 + (crossExtent - row.height) / 2 }
    }
    if vertical, alignment.horizontal.isCustom || e.hasHorizontalGuides {
      let hAlign = alignment.horizontal
      let resolved: [Double?] = indices.enumerated().map { pos, i in
        resolveHorizontalGuide(e.children[i], size: sizes[pos].natural, guide: hAlign)
      }
      if hAlign.isCustom || resolved.contains(where: { $0 != nil }) {
        let guideVals: [Double] = indices.enumerated().map { pos, _ in
          if let g = resolved[pos] { return g }
          let nat = sizes[pos].natural
          let dims = ViewDimensions(width: CGFloat(nat.width), height: CGFloat(nat.height))
          return Double(hAlign.defaultValue(in: dims))
        }
        let anchorX = guideVals.max() ?? 0
        var shifts = [Double](repeating: 0, count: indices.count)
        for (pos, i) in indices.enumerated() {
          let shift = max(0, anchorX - guideVals[pos])
          shifts[pos] = shift
          if shift > 0.5 && sizes[pos].flex == 0 && e.children[i].kind != .spacer {
            let availW = max(0, crossExtent - shift)
            if availW + 0.5 < crossExtent {
              sizes[pos].natural = measure(
                e.children[i], ProposedViewSize(width: CGFloat(availW), height: nil))
            }
          }
        }
        customGuideShifts = shifts
      }
    }
    for (pos, i) in indices.enumerated() {
      let child = e.children[i]
      let sizing = sizes[pos]
      let natural = sizing.natural
      let main =
        sizing.flex > 0
        ? sizing.flexExtent : (vertical ? natural.height : natural.width)
      let cross: Double
      if fills(child, horizontal: vertical) || child.props.flex > 0 {
        cross = Self.clampExtent(
          crossExtent,
          min: vertical ? child.props.minWidth : child.props.minHeight,
          max: vertical ? child.props.maxWidth : child.props.maxHeight)
      } else {
        cross = min(crossExtent, vertical ? natural.width : natural.height)
      }
      if let shifts = customGuideShifts, !vertical {
        let childRect = Rect(x: cursor, y: rect.minY + shifts[pos], width: main, height: cross)
        place(&e.children[i], in: childRect)
      } else if let shifts = customGuideShifts, vertical {
        let shift = shifts[pos]
        let availW = max(0, crossExtent - shift)
        let placedW = min(cross, availW)
        let childRect = Rect(x: rect.minX + shift, y: cursor, width: placedW, height: main)
        place(&e.children[i], in: childRect)
      } else {
        let size = vertical ? Size(width: cross, height: main) : Size(width: main, height: cross)
        let slot =
          vertical
          ? Rect(x: rect.minX, y: cursor, width: crossExtent, height: main)
          : Rect(x: cursor, y: rect.minY, width: main, height: crossExtent)
        place(
          &e.children[i],
          in: aligned(
            size, in: slot, alignment: alignment, child: child,
            applyHorizontalGuide: vertical, applyVerticalGuide: !vertical))
      }
      if let stackKey = e.lazyCacheKey, let itemID = child.explicitID,
         !child.props.isLazyPlaceholder
      {
        LazyHeightCache.shared.record(stack: stackKey, item: itemID, height: main)
      }
      if vertical, child.props.isLazyPlaceholder, let viewport = pass?.activeScrollViewport,
        let stack = e.lazyCacheKey,
        cursor < viewport.maxY + ScrollViewportContext.bucketSpan,
        cursor + main > viewport.minY - ScrollViewportContext.bucketSpan,
        LazyHeightCache.shared.canRefineVerticalSelection(stack: stack)
      {
        // The initial selection runs before the scroll view and its rows have
        // been measured. Cover both the clip and translations within its bucket.
        pass?.needsLazyViewportRefinement = true
      }
      cursor += main + e.props.spacing
    }
  }
  /// Cached frames are copied child-for-child, so a cached placement is only
  /// reusable while the subtree still has the same shape. Conditional content
  /// (a selected-state stroke, a badge appearing) changes the child count; the
  /// caller must lay that subtree out fresh instead of indexing stale children.
  private func sameTreeShape(_ element: Element, _ previous: Cache.PlacedNode) -> Bool {
    guard element.kind == previous.kind, element.children.count == previous.children.count else {
      return false
    }
    for i in element.children.indices {
      if !sameTreeShape(element.children[i], previous.children[i]) { return false }
    }
    return true
  }
  // Keep the stationary test small enough to inline in the child loop.
  // Dirty boundaries and refreshed text both mark their complete ancestor chain.
  @inline(__always)
  private func applyFrames(
    _ element: inout Element, from previous: Cache.PlacedNode, dx: Double = 0, dy: Double = 0
  ) {
    let targetFrame =
      (dx == 0 && dy == 0)
      ? previous.frame
      : Rect(
        x: previous.frame.minX + dx, y: previous.frame.minY + dy,
        width: previous.frame.width, height: previous.frame.height)
    // identify() skips a reused subtree. Only visited nodes can acquire
    // a local patch in this pass, so stationary copies need no set lookup.
    if element.reusesLayout, element.frame == targetFrame,
      element.layoutContext == GeometryContext.current
    {
      return
    }
    let hasLocalPatch =
      element.layoutID != 0
      && pass?.boundarySubtreeIDs.contains(element.layoutID) == true
    restorePlacement(&element, from: previous, targetFrame: targetFrame,
      dx: dx, dy: dy, hasLocalPatch: hasLocalPatch)
  }
  private func restorePlacement(
    _ element: inout Element, from previous: Cache.PlacedNode, targetFrame: Rect,
    dx: Double, dy: Double, hasLocalPatch: Bool
  ) {
    if element.layoutID != 0, pass?.dirtyBoundaries.contains(element.layoutID) == true {
      let offered = Rect(
        x: targetFrame.minX - element.props.offsetX,
        y: targetFrame.minY - element.props.offsetY,
        width: targetFrame.width,
        height: targetFrame.height)
      place(&element, in: offered)
      return
    }
    if !hasLocalPatch, element.reusesLayout, element.frame.size == targetFrame.size,
      element.supportsTranslation
    {
      translate(
        &element,
        dx: targetFrame.minX - element.frame.minX,
        dy: targetFrame.minY - element.frame.minY)
      return
    }
    if element.frame.size != targetFrame.size { element.reusesLayout = false }
    element.frame = targetFrame
    element.hasOverflow = previous.hasOverflow
    element.layoutContext = GeometryContext.current
    let savedContext = GeometryContext.current
    if let name = element.props.coordinateSpace {
      GeometryContext.current[name] = CGPoint(x: targetFrame.minX, y: targetFrame.minY)
    }
    if element.kind == .scroll {
      GeometryContext.current[AnyHashable(ScrollCoordinateSpaceKey.shared)] = CGPoint(
        x: targetFrame.minX, y: targetFrame.minY)
    }
    defer { GeometryContext.current = savedContext }
    if element.kind == .text && element.props.text != (previous.text ?? "") {
      if leafMeasurer != nil {
        element.props.renderedText = element.props.text
      } else {
        element.props.renderedText = textLayout(element.props, width: targetFrame.width).text
      }
    } else if element.props.renderedText != previous.renderedText {
      element.props.renderedText = previous.renderedText
    }
    if element.props.scrollOffset != previous.scrollOffset {
      element.props.scrollOffset = previous.scrollOffset
    }
    for i in element.children.indices {
      applyFrames(&element.children[i], from: previous.children[i], dx: dx, dy: dy)
    }
    if hasLocalPatch {
      element.updateOverflow()
      element.hasLayoutAnimation =
        element.hasLayoutAnimation || element.children.contains { $0.hasLayoutAnimation }
      element.hasScopedAnimation =
        element.hasScopedAnimation || element.children.contains { $0.hasScopedAnimation }
    }
  }
  private func translate(_ element: inout Element, dx: Double, dy: Double) {
    element.frame.origin.x += dx
    element.frame.origin.y += dy
    element.customLayoutFrames = element.customLayoutFrames.map { $0.offsetBy(dx: dx, dy: dy) }
    element.layoutContext = GeometryContext.current
    let saved = GeometryContext.current
    if let name = element.props.coordinateSpace {
      GeometryContext.current[name] = CGPoint(x: element.frame.minX, y: element.frame.minY)
    }
    if element.kind == .scroll {
      GeometryContext.current[AnyHashable(ScrollCoordinateSpaceKey.shared)] = CGPoint(
        x: element.frame.minX, y: element.frame.minY)
    }
    defer { GeometryContext.current = saved }
    if let snapshot = element.geometrySnapshot {
      snapshot.rect.origin = CGPoint(x: element.frame.minX, y: element.frame.minY)
      snapshot.namedOrigins = GeometryContext.current
    }
    for i in element.children.indices { translate(&element.children[i], dx: dx, dy: dy) }
  }
  /// Group once instead of scanning every sibling again for every priority.
  /// Preserve input order within each tier for proportional flex allocation.
  private func priorityTiers(_ indices: [Int], priority: (Int) -> Double) -> [[Int]] {
    guard let first = indices.first else { return [] }
    let initial = priority(first)
    if indices.allSatisfy({ priority($0) == initial }) { return [indices] }
    let groups = Dictionary(grouping: indices, by: priority)
    return groups.keys.filter { !$0.isNaN }.sorted(by: >).compactMap { groups[$0] }
  }
  private func allocateMainSizes(
    ideals: [Double], priorities: [Double], budget: Double
  ) -> [Double] {
    guard !ideals.isEmpty else { return [] }
    var allocated = [Double](repeating: 0, count: ideals.count)
    var pool = max(0, budget)
    for tier in priorityTiers(Array(ideals.indices), priority: { priorities[$0] }) {
      guard pool > 1e-6 else { break }
      // Satisfy small ideals first, distributing the rest equally. A sorted
      // prefix lets each child leave the pool once even for skewed sizes.
      let ordered = tier.sorted { ideals[$0] < ideals[$1] }
      var start = 0
      while start < ordered.count {
        let share = pool / Double(ordered.count - start)
        if ideals[ordered[start]] > share + 1e-6 {
          for index in ordered[start...] { allocated[index] = share }
          return allocated
        }
        repeat {
          let index = ordered[start]
          allocated[index] = ideals[index]
          pool = max(0, pool - ideals[index])
          start += 1
        } while start < ordered.count && ideals[ordered[start]] <= share + 1e-6
      }
    }
    return allocated
  }
  private func retainGeometry(_ element: Element) {
    if let snapshot = element.geometrySnapshot {
      snapshot.retain()
      pass?.evaluations?.retainGeometry(ownerID: element.evaluationID)
      for child in element.children where child.hasDynamicLayout { retainGeometry(child) }
      return
    }
    for child in element.children where child.hasDynamicLayout { retainGeometry(child) }
  }
}
