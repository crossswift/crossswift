
public struct ZStack<Content: View>: View, _PrimitiveView {
  public typealias Body = Never
  let content: Content
  let alignment: Alignment
  public init(alignment: Alignment = .center, @ViewBuilder content: () -> Content) {
    self.alignment = alignment
    self.content = content()
  }
  public var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
    let savedLazyKey = EnvironmentValues.current.lazyStackKey
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    defer {
      EnvironmentValues.current.lazyContainerContext = savedLazyCtx
      EnvironmentValues.current.lazyStackKey = savedLazyKey
    }
    var props = NodeProps()
    props.alignment = alignment
    return Element(
      kind: .zStack, props: props, children: flattenChildren(_render(content, path: path)))
  }
}
/// Consecutive offscreen rows share one layout element. Keep unknown heights
/// separate so the first measurement of the visible rows also sizes the gap.
private struct LazyRowGap: Hashable {
  var firstID: AnyHashable?
  var measuredExtent: Double = 0
  var estimatedCount: Int = 0
  var count: Int = 0
  let spacing: Double

  mutating func include<ID: Hashable>(_ id: ID, measuredHeight: Double?) {
    if count == 0 { firstID = AnyHashable(id) }
    count += 1
    if let measuredHeight {
      measuredExtent += measuredHeight
    } else {
      estimatedCount += 1
    }
  }

  func height(average: Double) -> Double {
    measuredExtent + Double(estimatedCount) * average + Double(count - 1) * spacing
  }
}

/// Contiguous offscreen range resolved in `O(log n)` through the stack's
/// prefix-sum extent index.
private struct IndexedLazyRowGap: Hashable {
  let firstID: AnyHashable
  let lower: Int
  let upper: Int
  let spacing: Double

  func extent(cache: LazyHeightCache, stack: ViewPath) -> Double {
    cache.indexedRangeExtent(stack: stack, range: lower..<upper, spacing: spacing)
  }
}

final class LazyHeightCache {
  struct StackViewportMetrics: Equatable {
    var offsetX: Double
    var offsetY: Double
    var viewportWidth: Double
    var viewportHeight: Double
  }
  nonisolated(unsafe) static let shared = LazyHeightCache()
  // Dictionary iteration order changes when storage grows. Keep the first
  // bounded sample stable so a distant scroll cannot shift the viewport by
  // thousands of rows as newly measured items rehash the dictionary.
  private struct HeightSample {
    private var values: [AnyHashable: Double] = [:]
    private var sum = 0.0
    private let initial: Double

    init(initial: Double = 44) { self.initial = initial }
    var average: Double { values.isEmpty ? initial : sum / Double(values.count) }

    mutating func record(_ item: AnyHashable, height: Double) {
      guard values.count < 32 || values[item] != nil else { return }
      let previous = values.updateValue(height, forKey: item) ?? 0
      sum += height - previous
    }
  }
  private struct VerticalSelection {
    let viewport: StackViewportMetrics?
    let measurements: Int
  }

  /// Never retain an unloaded stack (or its path back to the window) just
  /// because it once had a viewport. IDs can be recycled after deallocation,
  /// so a lookup also checks the weak owner.
  private final class Stack {
    weak var owner: ViewPath?
    let rootID: ObjectIdentifier
    var heights: [AnyHashable: Double] = [:]
    var sample = HeightSample()
    var mayHaveMixedHeights = false
    var index: MeasuredExtentIndex?
    var revision = 0
    var selection: VerticalSelection?
    var viewport: StackViewportMetrics?
    var gridLines: GridLineConfiguration?
    var gridWidth: Double?
    var gridWidthChanged = false

    init(owner: ViewPath) {
      self.owner = owner
      rootID = ObjectIdentifier(owner.root)
    }
  }

  private var stacks: [ObjectIdentifier: Stack] = [:]
  private var insertions = 0

  private func storage(_ owner: ViewPath) -> Stack {
    let id = ObjectIdentifier(owner)
    if let stack = stacks[id], stack.owner === owner { return stack }
    insertions += 1
    if insertions == 8 {
      insertions = 0
      for id in stacks.keys.filter({ stacks[$0]?.owner == nil }) {
        stacks.removeValue(forKey: id)
      }
    }
    let stack = Stack(owner: owner)
    stacks[id] = stack
    return stack
  }

  func remove(root: ViewPath) {
    let rootID = ObjectIdentifier(root)
    for id in stacks.keys.filter({ stacks[$0]?.rootID == rootID }) {
      stacks.removeValue(forKey: id)
    }
  }

  func reset() {
    stacks.removeAll()
    insertions = 0
  }

  func record(stack: ViewPath, item: AnyHashable, height: Double) {
    guard height.isFinite, height > 0 else { return }
    let state = storage(stack)
    guard state.heights[item] != height else { return }
    if !state.heights.isEmpty, state.sample.average != height {
      state.mayHaveMixedHeights = true
    }
    state.revision += 1
    state.heights[item] = height
    state.index?.recordMeasured(itemID: item, height: height)
    state.sample.record(item, height: height)
  }

  func prepareExtentIndex(
    stack: ViewPath,
    count: Int,
    spacing: Double,
    firstID: AnyHashable,
    midID: AnyHashable,
    lastID: AnyHashable,
    inputsChanged: Bool = false,
    revalidate: Bool = false,
    itemIDAt: (Int) -> AnyHashable
  ) -> Bool {
    let state = storage(stack)
    var moves: [AnyHashable: Int] = [:]
    if !revalidate, let existing = state.index,
      existing.matchesSignature(
        count: count, spacing: spacing, firstID: firstID, midID: midID, lastID: lastID)
    {
      guard inputsChanged, state.mayHaveMixedHeights else { return true }
      // A permutation of measured rows outside the viewport can preserve
      // the signature and all visible IDs while changing the prefix sum.
      // Probe just the measured positions. An unknown replacement needs the
      // exact scan below to distinguish deletions from moves to unseen rows.
      for item in state.heights.keys {
        guard let position = existing.index(for: item) else { return false }
        let current = itemIDAt(position)
        if current != item {
          guard state.heights[current] != nil else { return false }
          moves[current] = position
        }
      }
      if moves.isEmpty { return true }
    }
    var rebuilt = MeasuredExtentIndex(
      count: count, spacing: spacing, firstID: firstID, midID: midID, lastID: lastID)
    // Appends, prepends and spacing changes can often remap every known
    // measurement without looking at the rest of the collection. Reuse a
    // position only after verifying its ID in the new snapshot.
    let heights = state.heights
    if !heights.isEmpty {
      guard let old = state.index else { return false }
      let shift = count - old.count
      var stale: [AnyHashable] = []
      for (item, height) in heights {
        guard let previous = old.index(for: item) else { return false }
        var position = previous
        if !moves.isEmpty {
          position = moves[item] ?? position
        } else if position >= count || itemIDAt(position) != item {
          position += shift
          guard shift != 0, position >= 0, position < count, itemIDAt(position) == item else {
            // Uniform measurements and estimates contribute identical
            // advances at every position. Discard unverifiable bindings
            // without searching the whole collection for a deleted ID.
            // Mixed measurements require exact remapping in the slow path.
            guard !stale.isEmpty || uniformEstimate(stack: stack) != nil else { return false }
            stale.append(item)
            continue
          }
        }
        guard rebuilt.bind(itemID: item, at: position, measuredHeight: height) else { return false }
      }
      if let first = stale.first, let estimate = heights[first] {
        state.sample = HeightSample(initial: estimate)
        for item in stale { state.heights.removeValue(forKey: item) }
        for (item, height) in state.heights { state.sample.record(item, height: height) }
        state.revision += 1
      }
    }
    state.index = rebuilt
    return true
  }

  func resetExtentIndex(
    stack: ViewPath,
    count: Int,
    spacing: Double,
    firstID: AnyHashable,
    midID: AnyHashable,
    lastID: AnyHashable
  ) {
    storage(stack).index = MeasuredExtentIndex(
      count: count, spacing: spacing, firstID: firstID, midID: midID, lastID: lastID)
  }

  /// A full reindex has seen all surviving measured IDs. Drop samples for
  /// deleted rows so filtering/replacing data cannot accumulate stale IDs.
  func finishExtentRebuild(stack: ViewPath) {
    let state = storage(stack)
    guard let index = state.index,
      state.heights.keys.contains(where: { index.index(for: $0) == nil })
    else { return }
    state.heights = state.heights.filter { index.index(for: $0.key) != nil }
    state.sample = HeightSample()
    for (item, height) in state.heights {
      state.sample.record(item, height: height)
    }
    state.revision += 1
  }

  @discardableResult
  func bindExtentIndex(stack: ViewPath, itemID: AnyHashable, at index: Int) -> Bool {
    let state = storage(stack)
    // Measurements update the bound index in record(). A repeated binding
    // only needs to validate identity, with no map writes or height lookup.
    if let known = state.index?.itemID(at: index) { return known == itemID }
    return state.index?.bind(itemID: itemID, at: index, measuredHeight: state.heights[itemID]) ?? false
  }

  func indexedTotalAdvance(stack: ViewPath) -> Double? {
    guard let index = storage(stack).index else { return nil }
    return index.prefixAdvance(upTo: index.count, average: averageHeight(stack: stack))
  }

  func indexedWindow(
    stack: ViewPath,
    minOffset: Double,
    maxOffset: Double
  ) -> (first: Int, end: Int)? {
    guard let index = storage(stack).index else { return nil }
    let avg = averageHeight(stack: stack)
    let first = index.firstIndex(endingAtOrAfter: minOffset, average: avg)
    let end = index.upperBoundIndex(startingAtOrBefore: maxOffset, average: avg)
    return (first, end)
  }

  func indexedRangeExtent(stack: ViewPath, range: Range<Int>, spacing: Double) -> Double {
    let avg = averageHeight(stack: stack)
    if let index = storage(stack).index {
      return index.rangeExtent(range, average: avg)
    }
    let count = max(0, range.upperBound - range.lowerBound)
    guard count > 0 else { return 0 }
    return avg * Double(count) + Double(count - 1) * spacing
  }

  func hasSamples(stack: ViewPath) -> Bool {
    !storage(stack).heights.isEmpty
  }

  func recordVerticalSelection(stack: ViewPath) {
    let state = storage(stack)
    state.selection = VerticalSelection(viewport: state.viewport, measurements: state.revision)
  }

  func canRefineVerticalSelection(stack: ViewPath) -> Bool {
    let state = storage(stack)
    guard let selection = state.selection else { return false }
    return selection.viewport != state.viewport || selection.measurements != state.revision
  }

  func recordStackViewport(
    stack: ViewPath, offsetX: Double, offsetY: Double,
    viewportWidth: Double, viewportHeight: Double
  ) {
    storage(stack).viewport = StackViewportMetrics(
      offsetX: offsetX, offsetY: offsetY,
      viewportWidth: viewportWidth, viewportHeight: viewportHeight)
  }

  func stackViewport(stack: ViewPath) -> StackViewportMetrics? {
    storage(stack).viewport
  }

  func estimatedHeight(stack: ViewPath, item: AnyHashable) -> Double {
    measuredHeight(stack: stack, item: item) ?? averageHeight(stack: stack)
  }

  /// Unknown rows use the estimate; if every known row agrees, every step
  /// in the estimated stack has exactly the same height, regardless of order.
  func uniformEstimate(stack: ViewPath) -> Double? {
    let heights = storage(stack).heights.values
    guard let first = heights.first else { return 44 }
    return heights.allSatisfy { $0 == first } ? first : nil
  }

  func placeholderExtent(stack: ViewPath, item: AnyHashable) -> Double {
    if let gap = item.base as? IndexedLazyRowGap {
      return gap.extent(cache: self, stack: stack)
    }
    if let gap = item.base as? LazyRowGap {
      return gap.height(average: averageHeight(stack: stack))
    }
    return estimatedHeight(stack: stack, item: item)
  }

  fileprivate func measurements(stack: ViewPath) -> [AnyHashable: Double] {
    storage(stack).heights
  }

  func prepareGridLines(stack: ViewPath, configuration: GridLineConfiguration?) {
    if configuration == nil, stacks[ObjectIdentifier(stack)]?.gridLines == nil { return }
    let state = storage(stack)
    guard state.gridWidthChanged || state.gridLines != configuration else { return }
    // Measured heights of individual cells and of differently grouped
    // lines cannot be remapped by the first cell's ID alone.
    clearMeasurements(stack: stack)
    state.gridLines = configuration
    state.gridWidthChanged = false
  }

  func gridWidth(stack: ViewPath) -> Double? {
    storage(stack).gridWidth
  }

  func recordGridWidth(stack: ViewPath, width: Double) -> Bool {
    guard width.isFinite, width >= 0 else { return false }
    let state = storage(stack)
    guard state.gridWidth != width else { return false }
    // Only adaptive grids use a provisional track count at mount. Later,
    // even a fixed number of flexible tracks can change text wrapping.
    let refine = state.gridWidth != nil || state.gridLines?.adaptive == true
    state.gridWidth = width
    state.gridWidthChanged = refine
    return refine
  }

  fileprivate func clearMeasurements(stack: ViewPath) {
    guard let state = stacks[ObjectIdentifier(stack)], state.owner === stack else { return }
    state.index = nil
    state.heights.removeAll()
    state.sample = HeightSample()
    state.mayHaveMixedHeights = false
    state.selection = nil
  }

  func measuredHeight(stack: ViewPath, item: AnyHashable) -> Double? {
    storage(stack).heights[item]
  }

  func averageHeight(stack: ViewPath) -> Double {
    storage(stack).sample.average
  }
}

struct ScrollViewportContext: Equatable {
  static let bucketSpan: Double = 128.0
  static let virtualizationThreshold = 24
  static func quantize(_ value: Double) -> Double {
    guard value.isFinite else { return 0 }
    return (value / bucketSpan).rounded(.down) * bucketSpan
  }
  var offsetX: Double = 0
  var offsetY: Double = 0
  var viewportWidth: Double = 800
  var viewportHeight: Double = 600
  var targetID: AnyHashable?
}

struct LazyContainerContext: Equatable {
  enum AxisKind: Equatable {
    case verticalStack
    case horizontalStack
    case verticalGrid(columns: Int)
    case horizontalGrid(rows: Int)
  }
  var key: ViewPath
  var axis: AxisKind
  var spacing: Double
  var minItemExtent: Double = 0
  var preferSoftwareWindowing: Bool = false
}

internal protocol _LazySectionView {}

private enum ScrollViewportContextKey: EnvironmentKey {
  static let defaultValue: ScrollViewportContext? = nil
}

private enum LazyStackKeyKey: EnvironmentKey {
  static let defaultValue: ViewPath? = nil
}

private enum LazyContainerContextKey: EnvironmentKey {
  static let defaultValue: LazyContainerContext? = nil
}

extension EnvironmentValues {
  var scrollViewportContext: ScrollViewportContext? {
    get { self[ScrollViewportContextKey.self] }
    set { self[ScrollViewportContextKey.self] = newValue }
  }
  var lazyStackKey: ViewPath? {
    get { self[LazyStackKeyKey.self] }
    set { self[LazyStackKeyKey.self] = newValue }
  }
  var lazyContainerContext: LazyContainerContext? {
    get { self[LazyContainerContextKey.self] }
    set { self[LazyContainerContextKey.self] = newValue }
  }
}

/// A collection can be partitioned into lines by index only when each
/// source item always emits exactly one layout child. In particular, never
/// infer cardinality by looking at a sample of a conditional builder.
protocol SingleCollectionElement {}
extension Text: SingleCollectionElement {}
extension Image: SingleCollectionElement {}
extension Color: SingleCollectionElement {}
extension Divider: SingleCollectionElement {}
extension VStack: SingleCollectionElement {}
extension HStack: SingleCollectionElement {}
extension ZStack: SingleCollectionElement {}
extension ModifiedView: SingleCollectionElement where Content: SingleCollectionElement {}

public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content: View>: View,
  _PrimitiveView
{
  public typealias Body = Never
  let data: Data
  let id: KeyPath<Data.Element, ID>
  let content: (Data.Element) -> Content
  public init(
    _ data: Data, id: KeyPath<Data.Element, ID>,
    @ViewBuilder content: @escaping (Data.Element) -> Content
  ) {
    self.data = data
    self.id = id
    self.content = content
  }
  public init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content)
  where Data.Element: Identifiable, Data.Element.ID == ID {
    self.init(data, id: \.id, content: content)
  }
  public init<C: MutableCollection & RandomAccessCollection>(
    _ data: Binding<C>,
    @ViewBuilder content: @escaping (Binding<C.Element>) -> Content
  ) where Data == Binding<C>, C.Element: Identifiable, ID == C.Element.ID {
    self.init(data, id: \.id, content: content)
  }
  public init<C: MutableCollection & RandomAccessCollection>(
    _ data: Binding<C>,
    id: KeyPath<C.Element, ID>,
    @ViewBuilder content: @escaping (Binding<C.Element>) -> Content
  ) where Data == Binding<C> {
    self.data = data
    self.id = (\Binding<C.Element>.wrappedValue).appending(path: id)
    self.content = content
  }
  public var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    if Content.self is any _LazySectionView.Type,
      !env.isSidebarList,
      env.nativeVirtualRowDecorator == nil
    {
      func renderSection(_ item: Data.Element) -> Element {
        let itemID = AnyHashable(item[keyPath: id])
        let rowPath = path.appending(id: itemID)
        let graph = EvaluationGraph.active
        let view = graph?.trackObservation { content(item) } ?? content(item)
        var child = _render(view, path: rowPath)
        if graph != nil {
          child.setEvaluatedRowID(itemID)
        } else {
          child.explicitID = itemID
        }
        return child
      }
      if env.lazyContainerContext != nil, data.count > 12 {
        EvaluationGraph.active?.recordScrollViewportRead()
        let viewport = env.scrollViewportContext
          ?? ScrollViewportContext(offsetX: 0, offsetY: 0, viewportWidth: 800, viewportHeight: 600, targetID: nil)
        let sectionStride = 400.0
        let localOffsetY = max(0.0, viewport.offsetY)
        let firstSection = max(0, min(data.count - 1, Int(floor((localOffsetY - 260.0) / sectionStride))))
        let visibleCount = max(4, Int(ceil((viewport.viewportHeight + 520.0) / sectionStride)) + 2)
        let lastSection = min(data.count, firstSection + visibleCount)
        var children: [Element] = []
        children.reserveCapacity((lastSection - firstSection) + 2)
        if firstSection > 0 {
          var top = NodeProps()
          top.frameHeight = Double(firstSection) * sectionStride
          top.fillWidth = true
          top.isLazyPlaceholder = true
          top.isGridSectionSpan = true
          children.append(Element(kind: .frame, props: top, explicitID: AnyHashable("__sec_top_\(firstSection)")))
        }
        let lower = data.index(data.startIndex, offsetBy: firstSection)
        let upper = data.index(data.startIndex, offsetBy: lastSection)
        for item in data[lower..<upper] {
          children.append(renderSection(item))
        }
        if lastSection < data.count {
          var bot = NodeProps()
          bot.frameHeight = Double(data.count - lastSection) * sectionStride
          bot.fillWidth = true
          bot.isLazyPlaceholder = true
          bot.isGridSectionSpan = true
          children.append(Element(kind: .frame, props: bot, explicitID: AnyHashable("__sec_bot_\(data.count - lastSection)")))
        }
        var props = NodeProps()
        props.isLazyContainer = true
        return Element(kind: .fragment, props: props, children: children)
      }
      return Element(
        kind: .fragment,
        children: data.map(renderSection)
      )
    }
    let lazyCtx: LazyContainerContext? =
      env.lazyContainerContext
      ?? env.lazyStackKey.map { LazyContainerContext(key: $0, axis: .verticalStack, spacing: 8) }
    let skipGridVirtualization: Bool = {
      guard let lazyCtx else { return false }
      switch lazyCtx.axis {
      case .horizontalGrid:
        return !env.supportsNativeVirtualGrid
          || data.count <= ScrollViewportContext.virtualizationThreshold
      case .verticalGrid:
        return !env.supportsNativeVirtualGrid
      case .verticalStack, .horizontalStack:
        return false
      }
    }()
    if env.usesNativeVirtualization, let lazyCtx, !lazyCtx.preferSoftwareWindowing, !skipGridVirtualization {
      let axis: Axis
      let gridLanes: Int
      switch lazyCtx.axis {
      case .verticalStack:
        axis = .vertical
        gridLanes = 0
      case .horizontalStack:
        axis = .horizontal
        gridLanes = 0
      case .verticalGrid(let columns):
        axis = .vertical
        gridLanes = max(1, columns)
      case .horizontalGrid(let rows):
        axis = .horizontal
        gridLanes = max(1, rows)
      }
      let rowDecorator = env.nativeVirtualRowDecorator
      if rowDecorator != nil {
        EvaluationGraph.active?.recordVirtualRowDecoratorRead()
      }
      var capturedEnv = env
      capturedEnv.lazyContainerContext = nil
      capturedEnv.lazyStackKey = nil
      capturedEnv.nativeVirtualRowDecorator = nil
      let source = NativeVirtualListSource(
        key: lazyCtx.key,
        axis: axis,
        spacing: lazyCtx.spacing,
        gridLanes: gridLanes,
        gridMinItemExtent: lazyCtx.minItemExtent,
        count: data.count,
        capturedEnvironment: capturedEnv,
        itemID: { [data, id] index in
          let idx = data.index(data.startIndex, offsetBy: index)
          return AnyHashable(data[idx][keyPath: id])
        },
        makeRowElement: { [data, id, content, rowDecorator] index, rowPath in
          let idx = data.index(data.startIndex, offsetBy: index)
          let item = data[idx]
          let itemID = AnyHashable(item[keyPath: id])
          let itemView: Content
          if let graph = EvaluationGraph.active {
            itemView = graph.trackObservation { content(item) }
          } else {
            itemView = content(item)
          }
          var child = _render(itemView, path: rowPath)
          child.explicitID = itemID
          rowDecorator?.decorate(&child)
          return child
        }
      )
      var props = NodeProps()
      props.isLazyContainer = true
      props.spacing = lazyCtx.spacing
      props.fillWidth = axis == .vertical
      props.fillHeight = axis == .horizontal
      var el = Element(kind: .virtualList, props: props, explicitID: lazyCtx.key)
      el.virtualListSource = source
      return el
    }
    func makeChild(_ item: Data.Element, id itemID: AnyHashable) -> Element {
      let rowPath = path.appending(id: itemID)
      let graph = EvaluationGraph.active
      var child: Element
      if let cached = graph?.consumeCleanChild(type: ObjectIdentifier(Content.self), path: rowPath) {
        child = cached
      } else {
        let view = graph?.trackObservation { content(item) } ?? content(item)
        child = _render(view, path: rowPath)
      }
      if graph != nil {
        child.setEvaluatedRowID(itemID)
      } else {
        child.explicitID = itemID
      }
      return child
    }

    if let lazyCtx,
      let viewport = env.scrollViewportContext
        ?? (lazyCtx.preferSoftwareWindowing
          ? ScrollViewportContext(offsetX: 0, offsetY: 0, viewportWidth: 800, viewportHeight: 600, targetID: nil)
          : nil),
      data.count > ScrollViewportContext.virtualizationThreshold
    {
      EvaluationGraph.active?.recordScrollViewportRead()
      let stackKey = lazyCtx.key
      let spacing = lazyCtx.spacing
      let stackMetrics = LazyHeightCache.shared.stackViewport(stack: stackKey)
      let seeded = LazyHeightCache.shared.hasSamples(stack: stackKey)
      let vpW = max(120, stackMetrics?.viewportWidth ?? viewport.viewportWidth)
      let vpH = max(120, stackMetrics?.viewportHeight ?? viewport.viewportHeight)
      let localOffsetX = viewport.offsetX - (stackMetrics?.offsetX ?? 0)
      let localOffsetY = viewport.offsetY - (stackMetrics?.offsetY ?? 0)
      let avgExtent = LazyHeightCache.shared.averageHeight(stack: stackKey)
      let approxSpan = Double(data.count) * (avgExtent + spacing)
      let leadingBuffer = 260.0
      let trailingBuffer = ScrollViewportContext.bucketSpan + 260.0
      var children: [Element] = []

      switch lazyCtx.axis {
      case .verticalStack, .horizontalStack:
        let vertical = lazyCtx.axis == .verticalStack
        let cache = LazyHeightCache.shared
        if vertical { cache.recordVerticalSelection(stack: stackKey) }
        let count = data.count
        func itemIDAt(_ index: Int) -> AnyHashable {
          AnyHashable(data[data.index(data.startIndex, offsetBy: index)][keyPath: id])
        }
        let firstItemID = itemIDAt(0)
        let midItemID = itemIDAt(count / 2)
        let lastItemID = itemIDAt(count - 1)
        func prepareIndex(revalidate: Bool) -> Bool {
          cache.prepareExtentIndex(
            stack: stackKey, count: count, spacing: spacing, firstID: firstItemID,
            midID: midItemID, lastID: lastItemID,
            inputsChanged: EvaluationGraph.active?.currentInputsChanged ?? true,
            revalidate: revalidate, itemIDAt: itemIDAt)
        }
        let indexReady = spacing >= 0 && prepareIndex(revalidate: false)
        let span = indexReady ? (cache.indexedTotalAdvance(stack: stackKey) ?? approxSpan) : approxSpan
        let offset = vertical ? localOffsetY : localOffsetX
        let viewportSize = vertical ? vpH : vpW
        let clamped = seeded ? max(0, min(offset, max(0, span - viewportSize))) : max(0, offset)
        let minVisible = clamped - leadingBuffer
        let maxVisible = clamped + viewportSize + trailingBuffer
        func appendPlaceholder(id: AnyHashable, extent: Double) {
          var props = NodeProps()
          props.isLazyPlaceholder = true
          if vertical {
            props.frameHeight = extent
            props.fillWidth = true
          } else {
            props.frameWidth = extent
            props.fillHeight = true
          }
          children.append(Element(kind: .frame, props: props, explicitID: id))
        }

        // Resolve gaps against the live index, including during the first
        // layout when a uniform seed can turn into mixed measurements.
        if indexReady, viewport.targetID == nil, spacing.isFinite, minVisible.isFinite,
          maxVisible.isFinite, let window = cache.indexedWindow(
            stack: stackKey, minOffset: minVisible, maxOffset: maxVisible)
        {
          let end = max(seeded ? 0 : min(14, count), window.end)
          let first = min(window.first, seeded ? end : max(0, end - 14))
          let lower = data.index(data.startIndex, offsetBy: first)
          let upper = data.index(data.startIndex, offsetBy: end)
          // Validate before rendering so a reorder cannot evaluate the
          // leading rows twice when we have to restart with a fresh index.
          var rows: [(Data.Element, AnyHashable)] = []
          rows.reserveCapacity(end - first)
          var revalidated = false
          for item in data[lower..<upper] {
            let itemID = AnyHashable(item[keyPath: id])
            let position = first + rows.count
            if !cache.bindExtentIndex(stack: stackKey, itemID: itemID, at: position) {
              // An interior permutation can preserve all three signature IDs.
              guard !revalidated, prepareIndex(revalidate: true) else { break }
              revalidated = true
              for (offset, row) in rows.enumerated() {
                cache.bindExtentIndex(stack: stackKey, itemID: row.1, at: first + offset)
              }
              guard cache.bindExtentIndex(stack: stackKey, itemID: itemID, at: position) else { break }
            }
            rows.append((item, itemID))
          }
          if rows.count == end - first {
            children.reserveCapacity(rows.count + 2)
            if first > 0 {
              let gap = IndexedLazyRowGap(
                firstID: firstItemID, lower: 0, upper: first, spacing: spacing)
              appendPlaceholder(id: AnyHashable(gap), extent: gap.extent(cache: cache, stack: stackKey))
            }
            for (item, itemID) in rows { children.append(makeChild(item, id: itemID)) }
            if end < count {
              let gap = IndexedLazyRowGap(
                firstID: AnyHashable(data[upper][keyPath: id]),
                lower: end, upper: count, spacing: spacing)
              appendPlaceholder(id: AnyHashable(gap), extent: gap.extent(cache: cache, stack: stackKey))
            }
            break
          }
        }

        // Arbitrary reorders and unindexed explicit scroll targets may
        // require an ID scan. Keep only measured and visible bindings.
        if spacing >= 0 {
          cache.resetExtentIndex(
            stack: stackKey, count: count, spacing: spacing,
            firstID: firstItemID, midID: midItemID, lastID: lastItemID)
        }
        var gap = LazyRowGap(spacing: spacing)
        func appendGap() {
          guard gap.count > 0 else { return }
          appendPlaceholder(id: AnyHashable(gap), extent: gap.height(average: avgExtent))
          gap = LazyRowGap(spacing: spacing)
        }
        // Only a sparse set of rows has measurements in most snapshots.
        // Unbox those keys once instead of boxing every offscreen ID and
        // rechecking the weak stack owner for every row. For dense data the
        // existing map avoids allocating a second, collection-sized table.
        let heights = cache.measurements(stack: stackKey)
        let typed = heights.count < count / 4 ? heights as? [ID: Double] : nil
        let target = viewport.targetID
        var cursor = 0.0
        var index = 0
        for item in data {
          let itemID = item[keyPath: id]
          let measured: Double?
          if let typed { measured = typed[itemID] } else { measured = heights[AnyHashable(itemID)] }
          let extent = measured ?? avgExtent
          var inWindow = (cursor + extent >= minVisible && cursor <= maxVisible)
            || (!seeded && index < 14)
          if let target, AnyHashable(itemID) == target { inWindow = true }
          if spacing >= 0, inWindow || measured != nil {
            cache.bindExtentIndex(stack: stackKey, itemID: AnyHashable(itemID), at: index)
          }
          cursor += extent + spacing
          index += 1
          if inWindow {
            appendGap()
            children.append(makeChild(item, id: AnyHashable(itemID)))
          } else {
            gap.include(itemID, measuredHeight: measured)
            // Overlaps can have negative advance, which a single
            // nonnegative frame cannot represent.
            if spacing < 0 { appendGap() }
          }
        }
        appendGap()
        if spacing >= 0 { cache.finishExtentRebuild(stack: stackKey) }

      case .verticalGrid(let columns):
        let cols = max(1, columns)
        let minVisibleY = localOffsetY - leadingBuffer
        let maxVisibleY = localOffsetY + vpH + trailingBuffer
        let sampleRowH = LazyHeightCache.shared.estimatedHeight(stack: stackKey, item: AnyHashable("__grid_row"))
        if data.count > ScrollViewportContext.virtualizationThreshold {
          let rowStride = max(1.0, sampleRowH + spacing)
          let totalRows = (data.count + cols - 1) / cols
          var firstRow = seeded ? max(0, Int(floor(minVisibleY / rowStride))) : 0
          var lastRow = seeded ? min(totalRows, Int(ceil(maxVisibleY / rowStride)) + 1) : min(totalRows, 8)
          if let target = viewport.targetID,
            let targetIdx = data.firstIndex(where: { AnyHashable($0[keyPath: id]) == target })
          {
            let row = data.distance(from: data.startIndex, to: targetIdx) / cols
            firstRow = min(firstRow, row)
            lastRow = max(lastRow, row + 1)
          }
          firstRow = max(0, min(firstRow, totalRows))
          lastRow = max(firstRow, min(lastRow, totalRows))
          if firstRow > 0 {
            let topH = Double(firstRow) * rowStride
            for c in 0..<cols {
              var top = NodeProps()
              top.frameHeight = topH
              top.fillWidth = true
              top.isLazyPlaceholder = true
              children.append(Element(kind: .frame, props: top, explicitID: AnyHashable("__grid_top_\(firstRow)_\(c)")))
            }
          }
          let firstItem = min(data.count, firstRow * cols)
          let lastItem = min(data.count, lastRow * cols)
          let lower = data.index(data.startIndex, offsetBy: firstItem)
          let upper = data.index(data.startIndex, offsetBy: lastItem)
          for item in data[lower..<upper] {
            children.append(makeChild(item, id: AnyHashable(item[keyPath: id])))
          }
          if lastRow < totalRows {
            let botH = Double(totalRows - lastRow) * rowStride
            for c in 0..<cols {
              var bot = NodeProps()
              bot.frameHeight = botH
              bot.fillWidth = true
              bot.isLazyPlaceholder = true
              children.append(Element(kind: .frame, props: bot, explicitID: AnyHashable("__grid_bot_\(totalRows - lastRow)_\(c)")))
            }
          }
        } else {
          children.reserveCapacity(data.count)
          for (index, item) in data.enumerated() {
            let itemID = AnyHashable(item[keyPath: id])
            let row = index / cols
            let estH = LazyHeightCache.shared.estimatedHeight(stack: stackKey, item: itemID)
            let rowTop = Double(row) * (sampleRowH + spacing)
            let inWindow = (rowTop + estH >= minVisibleY && rowTop <= maxVisibleY)
              || (!seeded && row < 6)
              || itemID == viewport.targetID
            if inWindow {
              children.append(makeChild(item, id: itemID))
            } else {
              var placeholder = NodeProps()
              placeholder.frameHeight = estH
              placeholder.fillWidth = true
              placeholder.isLazyPlaceholder = true
              children.append(Element(kind: .frame, props: placeholder, explicitID: itemID))
            }
          }
        }

      case .horizontalGrid(let rows):
        children.reserveCapacity(data.count)
        let rowCount = max(1, rows)
        let minVisibleX = localOffsetX - leadingBuffer
        let maxVisibleX = localOffsetX + vpW + trailingBuffer
        let sampleColW = LazyHeightCache.shared.estimatedHeight(stack: stackKey, item: AnyHashable("__grid_col"))
        for (index, item) in data.enumerated() {
          let itemID = AnyHashable(item[keyPath: id])
          let col = index / rowCount
          let estW = LazyHeightCache.shared.estimatedHeight(stack: stackKey, item: itemID)
          let colLeft = Double(col) * (sampleColW + spacing)
          let inWindow = (colLeft + estW >= minVisibleX && colLeft <= maxVisibleX)
            || (!seeded && col < 6)
            || itemID == viewport.targetID
          if inWindow {
            children.append(makeChild(item, id: itemID))
          } else {
            var placeholder = NodeProps()
            placeholder.frameWidth = estW
            placeholder.fillHeight = true
            placeholder.isLazyPlaceholder = true
            children.append(Element(kind: .frame, props: placeholder, explicitID: itemID))
          }
        }
      }
      var fragProps = NodeProps()
      fragProps.isLazyContainer = true
      return Element(kind: .fragment, props: fragProps, children: children)
    }

    if let lazyCtx, lazyCtx.key === path, data.count <= ScrollViewportContext.virtualizationThreshold {
      // The direct ForEach has switched to eager layout. Its visible rows
      // will be measured again, and deleted IDs must no longer be retained.
      LazyHeightCache.shared.clearMeasurements(stack: path)
    }
    return Element(
      kind: .fragment,
      children: data.map { makeChild($0, id: AnyHashable($0[keyPath: id])) })
  }
}
extension ForEach where Data == Range<Int>, ID == Int {
  public init(_ data: Range<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
    self.init(data, id: \.self, content: content)
  }
}
public struct ScrollViewProxy {
  let request: (AnyHashable, UnitPoint?) -> Void

  public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {
    request(AnyHashable(id), anchor)
  }
}

public struct ScrollViewReader<Content: View>: View {
  let content: (ScrollViewProxy) -> Content
  @State private var scrollBox = ScrollTargetBox()

  public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) {
    self.content = content
  }

  public var body: some View {
    let box = scrollBox
    content(ScrollViewProxy { box.request(ScrollTarget(id: $0, anchor: $1)) })
      .environment(\.scrollTargetBox, box)
  }
}

struct ScrollTarget: Equatable {
  let request = UUID()
  let id: AnyHashable
  let anchor: UnitPoint?
}

final class ScrollTargetBox: Equatable {
  var pending: ScrollTarget?
  var onRequest: (() -> Void)?

  func request(_ target: ScrollTarget) {
    pending = target
    onRequest?()
  }

  func takePending() -> ScrollTarget? {
    let target = pending
    pending = nil
    return target
  }

  static func == (lhs: ScrollTargetBox, rhs: ScrollTargetBox) -> Bool {
    lhs === rhs
  }
}

private enum ScrollTargetBoxKey: EnvironmentKey {
  static let defaultValue: ScrollTargetBox? = nil
}

extension EnvironmentValues {
  var scrollTargetBox: ScrollTargetBox? {
    get { self[ScrollTargetBoxKey.self] }
    set { self[ScrollTargetBoxKey.self] = newValue }
  }
}

public struct ScrollView<Content: View>: View, _PrimitiveView {
  public typealias Body = Never
  let axes: Axis.Set
  let content: Content
  let showsIndicators: Bool
  @State private var offset = Point.zero
  @State private var legacyScrollTrigger = 0
  @Environment(\.scrollTargetBox) private var scrollTargetBox
  public init(
    _ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> Content
  ) {
    self.axes = axes
    self.content = content()
    self.showsIndicators = showsIndicators
  }
  public var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    if EnvironmentValues.current.usesNativeScroll {
      var p = NodeProps()
      p.scrollAxes = axes
      let dismissMode = EnvironmentValues.current.scrollDismissesKeyboardMode
      p.scrollDismissesKeyboard = dismissMode == .automatic ? nil : dismissMode.wireName
      p.clipped = true
      p.showsScrollIndicators = showsIndicators
      p.fillWidth = true
      p.fillHeight = axes.contains(.vertical)
      p.scrollTargetBox = scrollTargetBox
      let savedViewport = EnvironmentValues.current.scrollViewportContext
      EnvironmentValues.current.scrollViewportContext = ScrollViewportContext(
        offsetX: ScrollViewportContext.quantize(offset.x),
        offsetY: ScrollViewportContext.quantize(offset.y),
        viewportWidth: 800,
        viewportHeight: 600,
        targetID: scrollTargetBox?.pending?.id
      )
      defer { EnvironmentValues.current.scrollViewportContext = savedViewport }
      let child =
        EvaluationGraph.active?.withStoredContent { _render(content, path: path.appending(index: 0)) }
        ?? _render(content, path: path.appending(index: 0))
      var result = Element(kind: .scroll, props: p, children: [child])
      if Self.containsSoftwareLazyContainer(child) {
        result.scrollAction = { next in
          if ScrollViewportContext.quantize(next.y) != ScrollViewportContext.quantize(offset.y)
            || ScrollViewportContext.quantize(next.x) != ScrollViewportContext.quantize(offset.x)
          {
            offset = next
          }
        }
      }
      return result
    }
    _ = legacyScrollTrigger
    if let scrollTargetBox {
      scrollTargetBox.onRequest = {
        legacyScrollTrigger &+= 1
      }
    }
    let pendingTarget = scrollTargetBox?.pending
    var p = NodeProps()
    p.scrollAxes = axes
    p.scrollOffset = offset
    let dismissMode = EnvironmentValues.current.scrollDismissesKeyboardMode
    p.scrollDismissesKeyboard = dismissMode == .automatic ? nil : dismissMode.wireName
    p.clipped = true
    p.showsScrollIndicators = showsIndicators
    p.fillWidth = true
    p.fillHeight = axes.contains(.vertical)
    p.scrollTargetBox = scrollTargetBox
    let savedViewport = EnvironmentValues.current.scrollViewportContext
    EnvironmentValues.current.scrollViewportContext = ScrollViewportContext(
      offsetX: ScrollViewportContext.quantize(offset.x),
      offsetY: ScrollViewportContext.quantize(offset.y),
      viewportWidth: 800,
      viewportHeight: 600,
      targetID: pendingTarget?.id
    )
    defer { EnvironmentValues.current.scrollViewportContext = savedViewport }
    let child =
      EvaluationGraph.active?.withStoredContent { _render(content, path: path.appending(index: 0)) }
      ?? _render(content, path: path.appending(index: 0))
    var result = Element(kind: .scroll, props: p, children: [child])
    result.scrollAction = { offset = $0 }
    if let pendingTarget, let scrollTargetBox {
      result.scrollTarget = pendingTarget
      result.completeScrollTarget = {
        if scrollTargetBox.pending == pendingTarget {
          scrollTargetBox.pending = nil
        }
      }
    }
    result.scrollStateKey = _offset.installedKey
    return result
  }

  private static func containsSoftwareLazyContainer(_ element: Element) -> Bool {
    if element.kind == .virtualList { return false }
    if element.props.isLazyContainer { return true }
    for child in element.children {
      if containsSoftwareLazyContainer(child) { return true }
    }
    return false
  }
}

package struct ScrollCoordinateSpaceKey: Hashable, Sendable {
  package static let shared = ScrollCoordinateSpaceKey()
}

public protocol CoordinateSpaceProtocol {
  var coordinateSpace: CoordinateSpace { get }
}

public struct LocalCoordinateSpace: CoordinateSpaceProtocol, Equatable, Sendable {
  public init() {}
  public var coordinateSpace: CoordinateSpace { .local }
}

public struct GlobalCoordinateSpace: CoordinateSpaceProtocol, Equatable, Sendable {
  public init() {}
  public var coordinateSpace: CoordinateSpace { .global }
}

public struct NamedCoordinateSpace: CoordinateSpaceProtocol, Equatable {
  let name: AnyHashable
  public init(_ name: some Hashable) { self.name = AnyHashable(name) }
  public var coordinateSpace: CoordinateSpace { .named(name) }
}

public struct ScrollViewCoordinateSpace: CoordinateSpaceProtocol, Equatable, Sendable {
  public let axis: Axis?
  public init(axis: Axis? = nil) { self.axis = axis }
  public var coordinateSpace: CoordinateSpace { .named(AnyHashable(ScrollCoordinateSpaceKey.shared)) }
}

extension CoordinateSpaceProtocol where Self == LocalCoordinateSpace {
  public static var local: LocalCoordinateSpace { LocalCoordinateSpace() }
}

extension CoordinateSpaceProtocol where Self == GlobalCoordinateSpace {
  public static var global: GlobalCoordinateSpace { GlobalCoordinateSpace() }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
  public static func named(_ name: some Hashable) -> NamedCoordinateSpace {
    NamedCoordinateSpace(name)
  }
}

extension CoordinateSpaceProtocol where Self == ScrollViewCoordinateSpace {
  public static var scrollView: ScrollViewCoordinateSpace { ScrollViewCoordinateSpace() }
  public static func scrollView(axis: Axis) -> ScrollViewCoordinateSpace {
    ScrollViewCoordinateSpace(axis: axis)
  }
}

public enum CoordinateSpace: CoordinateSpaceProtocol, Equatable {
  case local, global
  case named(AnyHashable)
  public var coordinateSpace: CoordinateSpace { self }
  public static var scrollView: CoordinateSpace {
    .named(AnyHashable(ScrollCoordinateSpaceKey.shared))
  }
}
public struct GeometryProxy {
  let snapshot: GeometrySnapshot
  public var size: CGSize { snapshot.rect.size }
  public var safeAreaInsets: EdgeInsets { snapshot.safeAreaInsets }
  public func frame(in space: CoordinateSpace) -> CGRect {
    switch space {
    case .local: return CGRect(origin: .zero, size: size)
    case .global:
      snapshot.dependsOnPosition = true
      guard let origin = snapshot.namedOrigins[GeometryContext.Root.window] else {
        return snapshot.rect
      }
      return CGRect(
        x: snapshot.rect.minX - origin.x, y: snapshot.rect.minY - origin.y,
        width: size.width, height: size.height)
    case .named(let name):
      snapshot.dependsOnPosition = true
      let anchor = snapshot.namedOrigins[name] ?? .zero
      return CGRect(
        x: snapshot.rect.minX - anchor.x, y: snapshot.rect.minY - anchor.y,
        width: size.width, height: size.height)
    }
  }
  public func frame(in coordinateSpace: some CoordinateSpaceProtocol) -> CGRect {
    frame(in: coordinateSpace.coordinateSpace)
  }
  public func bounds(of coordinateSpace: NamedCoordinateSpace) -> CGRect? {
    frame(in: coordinateSpace.coordinateSpace)
  }
}
public struct GeometryReader<Content: View>: View, _PrimitiveView {
  public typealias Body = Never
  let content: (GeometryProxy) -> Content
  public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) { self.content = content }
  public var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    let environment = EnvironmentValues.current
    var p = NodeProps()
    p.fillWidth = true
    p.fillHeight = true
    var result = Element(kind: .geometry, props: p)
    result.geometryBuilder = { rect in
      let saved = EnvironmentValues.current
      EnvironmentValues.current = environment
      defer { EnvironmentValues.current = saved }
      let snapshot =
        GeometrySnapshot.active
        ?? GeometrySnapshot(rect: rect, namedOrigins: GeometryContext.current)
      let proxy = GeometryProxy(snapshot: snapshot)
      let contentView: Content
      if let graph = EvaluationGraph.active {
        contentView = graph.trackObservation { content(proxy) }
      } else {
        contentView = content(proxy)
      }
      return _render(contentView, path: path.appending(index: 0))
    }
    return result
  }
}

public struct PinnedScrollableViews: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let sectionHeaders = PinnedScrollableViews(rawValue: 1 << 0)
  public static let sectionFooters = PinnedScrollableViews(rawValue: 1 << 1)
}

public struct LazyVStack<Content: View>: View, _PrimitiveView {
  public typealias Body = Never
  public let alignment: HorizontalAlignment
  public let spacing: Double
  public let pinnedViews: PinnedScrollableViews
  public let content: Content

  public init(
    alignment: HorizontalAlignment = .center,
    spacing: CGFloat? = nil,
    pinnedViews: PinnedScrollableViews = [],
    @ViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing.map { Double($0) } ?? 8
    self.pinnedViews = pinnedViews
    self.content = content()
  }

  public var body: Never { fatalError("LazyVStack is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let stackKey = path
    let saved = EnvironmentValues.current.lazyStackKey
    let savedCtx = EnvironmentValues.current.lazyContainerContext
    EnvironmentValues.current.lazyStackKey = stackKey
    EnvironmentValues.current.lazyContainerContext = LazyContainerContext(
      key: stackKey, axis: .verticalStack, spacing: spacing)
    defer {
      EnvironmentValues.current.lazyStackKey = saved
      EnvironmentValues.current.lazyContainerContext = savedCtx
    }
    let contentElement = _render(content, path: path)
    let children = flattenChildren(contentElement)
    var props = NodeProps()
    props.spacing = spacing
    props.horizontalAlignment = alignment
    props.isLazyContainer =
      contentElement.props.isLazyContainer
      || children.count > ScrollViewportContext.virtualizationThreshold
    var el = Element(
      kind: .container(.vertical),
      props: props,
      children: children
    )
    el.lazyCacheKey = stackKey
    return el
  }
}

public struct LazyHStack<Content: View>: View, _PrimitiveView {
  public typealias Body = Never
  public let alignment: VerticalAlignment
  public let spacing: Double
  public let pinnedViews: PinnedScrollableViews
  public let content: Content

  public init(
    alignment: VerticalAlignment = .center,
    spacing: CGFloat? = nil,
    pinnedViews: PinnedScrollableViews = [],
    @ViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing.map { Double($0) } ?? 8
    self.pinnedViews = pinnedViews
    self.content = content()
  }

  public var body: Never { fatalError("LazyHStack is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let stackKey = path
    let saved = EnvironmentValues.current.lazyStackKey
    let savedCtx = EnvironmentValues.current.lazyContainerContext
    EnvironmentValues.current.lazyStackKey = stackKey
    EnvironmentValues.current.lazyContainerContext = LazyContainerContext(
      key: stackKey, axis: .horizontalStack, spacing: spacing)
    defer {
      EnvironmentValues.current.lazyStackKey = saved
      EnvironmentValues.current.lazyContainerContext = savedCtx
    }
    let contentElement = _render(content, path: path)
    let children = flattenChildren(contentElement)
    var props = NodeProps()
    props.spacing = spacing
    props.verticalAlignment = alignment
    props.isLazyContainer =
      contentElement.props.isLazyContainer
      || children.count > ScrollViewportContext.virtualizationThreshold
    var el = Element(
      kind: .container(.horizontal),
      props: props,
      children: children
    )
    el.lazyCacheKey = stackKey
    return el
  }
}
public struct ProposedViewSize {
  public var width: CGFloat?, height: CGFloat?
  public init(width: CGFloat?, height: CGFloat?) {
    self.width = width
    self.height = height
  }
  public init(_ size: CGSize) { self.init(width: size.width, height: size.height) }
  public static let unspecified = ProposedViewSize(width: nil, height: nil)
  public static let zero = ProposedViewSize(.zero)
  public static let infinity = ProposedViewSize(width: .infinity, height: .infinity)
  public func replacingUnspecifiedDimensions(by size: CGSize = CGSize(width: 10, height: 10))
    -> CGSize
  { CGSize(width: width ?? size.width, height: height ?? size.height) }
}
public struct UnitPoint: Equatable, Hashable, Sendable {
  public var x: CGFloat, y: CGFloat
  public init(x: CGFloat, y: CGFloat) {
    self.x = x
    self.y = y
  }
  public static let center = UnitPoint(x: 0.5, y: 0.5), topLeading = UnitPoint(x: 0, y: 0),
    topTrailing = UnitPoint(x: 1, y: 0)
  public static let leading = UnitPoint(x: 0, y: 0.5), trailing = UnitPoint(x: 1, y: 0.5)
  public static let top = UnitPoint(x: 0.5, y: 0), bottom = UnitPoint(x: 0.5, y: 1)
  public static let bottomLeading = UnitPoint(x: 0, y: 1), bottomTrailing = UnitPoint(x: 1, y: 1)
}
public protocol LayoutValueKey {
  associatedtype Value
  static var defaultValue: Value { get }
}

extension View {
  public func layoutValue<K: LayoutValueKey>(key: K.Type, value: K.Value) -> some View {
    TransformView(content: self) { element in
      element.layoutValues[ObjectIdentifier(key)] = value
    }
  }
}

public final class LayoutSubview: Equatable {
  private let values: [ObjectIdentifier: Any]
  public subscript<K: LayoutValueKey>(key: K.Type) -> K.Value {
    values[ObjectIdentifier(key)] as? K.Value ?? K.defaultValue
  }
  let measure: (ProposedViewSize) -> CGSize
  var placement: (CGPoint, UnitPoint, ProposedViewSize)?
  init(values: [ObjectIdentifier: Any] = [:], measure: @escaping (ProposedViewSize) -> CGSize) {
    self.values = values
    self.measure = measure
  }
  public static func == (lhs: LayoutSubview, rhs: LayoutSubview) -> Bool { lhs === rhs }
  public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { measure(proposal) }
  public func place(at point: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize)
  { placement = (point, anchor, proposal) }
}
public typealias LayoutSubviews = [LayoutSubview]
public struct LayoutProperties: Sendable {
  public var stackOrientation: Axis?
  public init() {}
}

public protocol Layout {
  static var layoutProperties: LayoutProperties { get }
  associatedtype Cache = Void
  typealias Subviews = LayoutSubviews
  func makeCache(subviews: Subviews) -> Cache
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache)
}
extension Layout where Cache == Void { public func makeCache(subviews: Subviews) {} }
extension Layout {
  public static var layoutProperties: LayoutProperties { LayoutProperties() }
  public func callAsFunction<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    LayoutContainer(layout: self, content: content())
  }
}
protocol _LayoutBridge {
  var translatesWithBounds: Bool { get }
  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize
  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect]
}
extension _LayoutBridge {
  var translatesWithBounds: Bool { false }
}
struct LayoutBridge<L: Layout>: _LayoutBridge {
  let layout: L
  func subviews(_ children: [Element], engine: LayoutEngine) -> LayoutSubviews {
    children.map { child in
      LayoutSubview(values: child.layoutValues) { p in engine.sizeThatFits(child, proposal: p) }
    }
  }
  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    let views = subviews(children, engine: engine)
    var cache = layout.makeCache(subviews: views)
    return layout.sizeThatFits(proposal: proposal, subviews: views, cache: &cache)
  }
  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    let views = subviews(children, engine: engine)
    var cache = layout.makeCache(subviews: views)
    layout.placeSubviews(
      in: bounds, proposal: ProposedViewSize(bounds.size), subviews: views, cache: &cache)
    return views.map { view in
      guard let (point, anchor, proposal) = view.placement else { return .zero }
      let size = view.sizeThatFits(proposal)
      return CGRect(
        x: point.x - anchor.x * size.width, y: point.y - anchor.y * size.height, width: size.width,
        height: size.height)
    }
  }
}
struct LayoutContainer<L: Layout, Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let layout: L
  let content: Content
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    let previous = EnvironmentValues.current.enclosingStackAxis
    EnvironmentValues.current.enclosingStackAxis = L.layoutProperties.stackOrientation ?? previous
    defer { EnvironmentValues.current.enclosingStackAxis = previous }
    var result = Element(
      kind: .customLayout, children: flattenChildren(_render(content, path: path)))
    result.layout = LayoutBridge(layout: layout)
    return result
  }
}
public struct AnyLayout: Layout {
  let measure: (ProposedViewSize, Subviews) -> CGSize
  let place: (CGRect, ProposedViewSize, Subviews) -> Void
  public init<L: Layout>(_ layout: L) {
    measure = { proposal, views in
      var cache = layout.makeCache(subviews: views)
      return layout.sizeThatFits(proposal: proposal, subviews: views, cache: &cache)
    }
    place = { bounds, proposal, views in
      var cache = layout.makeCache(subviews: views)
      layout.placeSubviews(in: bounds, proposal: proposal, subviews: views, cache: &cache)
    }
  }
  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ())
    -> CGSize
  { measure(proposal, subviews) }
  public func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) { place(bounds, proposal, subviews) }
}
public struct HStackLayout: Layout {
  let alignment: VerticalAlignment
  let spacing: CGFloat
  public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil) {
    self.alignment = alignment
    self.spacing = spacing ?? 8
  }

  private func layoutSizes(
    proposedWidth: CGFloat?,
    proposedHeight: CGFloat?,
    subviews: Subviews
  ) -> [CGSize] {
    let count = subviews.count
    guard count > 0 else { return [] }
    let totalSpacing = CGFloat(max(0, count - 1)) * spacing
    guard let totalWidth = proposedWidth else {
      return subviews.map {
        $0.sizeThatFits(ProposedViewSize(width: nil, height: proposedHeight))
      }
    }
    var remaining = max(0, totalWidth - totalSpacing)
    let order = (0..<count).sorted { a, b in
      let minA = subviews[a].sizeThatFits(ProposedViewSize(width: 0, height: proposedHeight)).width
      let maxA = subviews[a].sizeThatFits(ProposedViewSize(width: .infinity, height: proposedHeight)).width
      let minB = subviews[b].sizeThatFits(ProposedViewSize(width: 0, height: proposedHeight)).width
      let maxB = subviews[b].sizeThatFits(ProposedViewSize(width: .infinity, height: proposedHeight)).width
      let flexA = max(0, maxA - minA)
      let flexB = max(0, maxB - minB)
      return flexA != flexB ? flexA < flexB : a < b
    }
    var sizes = Array(repeating: CGSize.zero, count: count)
    var left = count
    for idx in order {
      let share = left > 0 ? remaining / CGFloat(left) : 0
      let measured = subviews[idx].sizeThatFits(ProposedViewSize(width: share, height: proposedHeight))
      sizes[idx] = measured
      remaining = max(0, remaining - measured.width)
      left -= 1
    }
    return sizes
  }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ())
    -> CGSize
  {
    let sizes = layoutSizes(
      proposedWidth: proposal.width,
      proposedHeight: proposal.height,
      subviews: subviews
    )
    return CGSize(
      width: sizes.reduce(0) { $0 + $1.width } + CGFloat(max(0, sizes.count - 1)) * spacing,
      height: sizes.map { $0.height }.max() ?? 0)
  }

  public func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let sizes = layoutSizes(
      proposedWidth: bounds.width,
      proposedHeight: bounds.height,
      subviews: subviews
    )
    var x = bounds.minX
    for (view, size) in zip(subviews, sizes) {
      let y =
        alignment == .top
        ? bounds.minY
        : alignment == .bottom ? bounds.maxY - size.height : bounds.midY - size.height / 2
      view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
      x += size.width + spacing
    }
  }
}
public struct VStackLayout: Layout {
  let alignment: HorizontalAlignment
  let spacing: CGFloat
  public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil) {
    self.alignment = alignment
    self.spacing = spacing ?? 8
  }

  private func layoutSizes(
    proposedWidth: CGFloat?,
    proposedHeight: CGFloat?,
    subviews: Subviews
  ) -> [CGSize] {
    let count = subviews.count
    guard count > 0 else { return [] }
    let totalSpacing = CGFloat(max(0, count - 1)) * spacing
    guard let totalHeight = proposedHeight else {
      return subviews.map {
        $0.sizeThatFits(ProposedViewSize(width: proposedWidth, height: nil))
      }
    }
    var remaining = max(0, totalHeight - totalSpacing)
    let order = (0..<count).sorted { a, b in
      let minA = subviews[a].sizeThatFits(ProposedViewSize(width: proposedWidth, height: 0)).height
      let maxA = subviews[a].sizeThatFits(ProposedViewSize(width: proposedWidth, height: .infinity)).height
      let minB = subviews[b].sizeThatFits(ProposedViewSize(width: proposedWidth, height: 0)).height
      let maxB = subviews[b].sizeThatFits(ProposedViewSize(width: proposedWidth, height: .infinity)).height
      let flexA = max(0, maxA - minA)
      let flexB = max(0, maxB - minB)
      return flexA != flexB ? flexA < flexB : a < b
    }
    var sizes = Array(repeating: CGSize.zero, count: count)
    var left = count
    for idx in order {
      let share = left > 0 ? remaining / CGFloat(left) : 0
      let measured = subviews[idx].sizeThatFits(ProposedViewSize(width: proposedWidth, height: share))
      sizes[idx] = measured
      remaining = max(0, remaining - measured.height)
      left -= 1
    }
    return sizes
  }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ())
    -> CGSize
  {
    let sizes = layoutSizes(
      proposedWidth: proposal.width,
      proposedHeight: proposal.height,
      subviews: subviews
    )
    return CGSize(
      width: sizes.map { $0.width }.max() ?? 0,
      height: sizes.reduce(0) { $0 + $1.height } + CGFloat(max(0, sizes.count - 1)) * spacing)
  }

  public func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let sizes = layoutSizes(
      proposedWidth: bounds.width,
      proposedHeight: bounds.height,
      subviews: subviews
    )
    var y = bounds.minY
    for (view, size) in zip(subviews, sizes) {
      let x =
        alignment == .leading
        ? bounds.minX
        : alignment == .trailing ? bounds.maxX - size.width : bounds.midX - size.width / 2
      view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
      y += size.height + spacing
    }
  }
}
public struct GridRow<Content: View>: View {
  let alignment: VerticalAlignment
  let content: Content
  public init(alignment: VerticalAlignment = .center, @ViewBuilder content: () -> Content) {
    self.alignment = alignment
    self.content = content()
  }
  public var body: some View { HStack(alignment: alignment, spacing: 0) { content } }
}
public struct Grid<Content: View>: View, _PrimitiveView {
  public typealias Body = Never
  let alignment: Alignment
  let horizontalSpacing: CGFloat
  let verticalSpacing: CGFloat
  let content: Content
  public init(
    alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil,
    verticalSpacing: CGFloat? = nil, @ViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.horizontalSpacing = horizontalSpacing ?? 8
    self.verticalSpacing = verticalSpacing ?? 8
    self.content = content()
  }
  public var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    let savedAxis = EnvironmentValues.current.enclosingStackAxis
    EnvironmentValues.current.enclosingStackAxis = .vertical
    defer { EnvironmentValues.current.enclosingStackAxis = savedAxis }
    var p = NodeProps()
    p.alignment = alignment
    p.spacing = verticalSpacing
    p.padding.leading = horizontalSpacing
    return Element(kind: .grid, props: p, children: flattenChildren(_render(content, path: path)))
  }
}
extension View {
  public func gridCellUnsizedAxes(_ axes: Axis.Set) -> some View {
    TransformView(content: self) { $0.props.gridUnsizedAxes = axes }
  }

  public func gridColumnAlignment(_ alignment: HorizontalAlignment) -> some View {
    TransformView(content: self) {
      $0.props.horizontalAlignment = alignment
      $0.props.gridColumnAlignment = alignment
    }
  }

  public func gridCellColumns(_ count: Int) -> some View {
    TransformView(content: self) { $0.props.gridColumnSpan = max(1, count) }
  }

  public func gridCellAnchor(_ anchor: UnitPoint) -> some View {
    self
  }
}
enum GeometryContext {
  // Keep the window origin in the layout context so position-dependent readers
  // are invalidated when a native list slot moves without resizing.
  enum Root: Hashable { case window }
  static var current: [AnyHashable: CGPoint] = [:]
}
