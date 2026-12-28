
public struct GridItem: Sendable {
  public enum Size: Sendable {
    case fixed(CGFloat)
    case flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity)
    case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity)
  }
  public let size: Size
  public let spacing: CGFloat?
  public let alignment: Alignment?
  public init(_ size: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {
    self.size = size
    self.spacing = spacing
    self.alignment = alignment
  }
}

/// Shared track-size and gap solver for `LazyVGrid` (columns) and `LazyHGrid` (rows).
private enum GridTrackSolver {
  static func hasStableTrackCount(_ items: [GridItem]) -> Bool {
    !items.contains { item in
      if case .adaptive = item.size { return true }
      return false
    }
  }

  static func gap(
    after index: Int,
    totalTracks: Int,
    items: [GridItem],
    defaultSpacing: CGFloat
  ) -> CGFloat {
    guard index + 1 < totalTracks else { return 0 }
    let raw: CGFloat
    if index < items.count, let itemSpacing = items[index].spacing {
      raw = itemSpacing
    } else {
      raw = defaultSpacing
    }
    return raw.isFinite ? max(0, raw) : 0
  }

  static func trackSizes(
    items: [GridItem],
    proposedExtent: CGFloat?,
    defaultSpacing: CGFloat,
    defaultAdaptiveExtent: CGFloat,
    defaultFlexibleTrackExtent: CGFloat = 60
  ) -> [CGFloat] {
    if items.count == 1, case .adaptive(let minimum, let maximum) = items[0].size {
      let rawExtent = proposedExtent ?? defaultAdaptiveExtent
      let extent = rawExtent.isFinite ? max(0, rawExtent) : defaultAdaptiveExtent
      let rawSpacing = items[0].spacing ?? defaultSpacing
      let trackSpacing = rawSpacing.isFinite ? max(0, rawSpacing) : 0
      let minTrack = minimum.isFinite ? max(0, minimum) : 0
      let maxTrack = maximum.isNaN ? .infinity : max(minTrack, maximum)
      let step = minTrack + trackSpacing
      let count: Int
      if step > 0 && extent.isFinite {
        let ratio = (extent + trackSpacing) / step
        if ratio.isFinite && ratio > 1 {
          count = min(10_000, max(1, Int(ratio)))
        } else {
          count = 1
        }
      } else {
        count = 1
      }
      let computed = (extent - CGFloat(count - 1) * trackSpacing) / CGFloat(count)
      let clamped = computed.isFinite ? max(minTrack, min(maxTrack, computed)) : minTrack
      return Array(repeating: max(0, clamped), count: count)
    }
    let flexibleCount = items.filter {
      if case .fixed = $0.size { return false }
      return true
    }.count
    let fixedSum = items.reduce(CGFloat(0)) { sum, item in
      if case .fixed(let v) = item.size { return sum + (v.isFinite ? max(0, v) : 0) }
      return sum
    }
    let totalGaps = (0..<max(0, items.count - 1)).reduce(CGFloat(0)) {
      let g = gap(after: $1, totalTracks: items.count, items: items, defaultSpacing: defaultSpacing)
      return $0 + (g.isFinite ? max(0, g) : 0)
    }
    let finiteProposed = proposedExtent.flatMap { $0.isFinite ? max(0, $0) : nil }
    let extent = finiteProposed ?? (fixedSum + totalGaps + CGFloat(flexibleCount) * defaultFlexibleTrackExtent)
    let remaining = max(0, extent - fixedSum - totalGaps) / CGFloat(max(1, flexibleCount))
    return items.map {
      switch $0.size {
      case .fixed(let v):
        return v.isFinite ? max(0, v) : 0
      case .flexible(let minVal, let maxVal), .adaptive(let minVal, let maxVal):
        let lo = minVal.isFinite ? max(0, minVal) : 0
        let hi = maxVal.isNaN ? .infinity : max(lo, maxVal)
        return Swift.min(hi, Swift.max(lo, remaining))
      }
    }
  }

  static func estimatedTrackCount(
    items: [GridItem],
    viewportExtent: Double,
    defaultSpacing: CGFloat
  ) -> Int {
    if items.count == 1, case .adaptive(let minExtent, _) = items[0].size {
      let rawSpacing = Double(items[0].spacing ?? defaultSpacing)
      let trackSpacing = rawSpacing.isFinite ? max(0, rawSpacing) : 0
      let minVal = Double(minExtent).isFinite ? max(0, Double(minExtent)) : 0
      let step = minVal + trackSpacing
      guard viewportExtent.isFinite, viewportExtent > 0, step > 0 else { return 1 }
      let ratio = (viewportExtent + trackSpacing) / step
      guard ratio.isFinite, ratio > 1 else { return 1 }
      return min(10_000, max(1, Int(ratio)))
    }
    return max(1, items.count)
  }
}

/// A line ID identifies its first cell. The grouping and width constraints
/// are separate inputs to the measured height of that line.
struct GridLineConfiguration: Equatable {
  let axis: Axis
  let lanes: Int
  let spacing: Double
  let tracks: [GridItem]

  var adaptive: Bool {
    if tracks.count == 1, case .adaptive = tracks[0].size { return true }
    return false
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    guard lhs.axis == rhs.axis, lhs.lanes == rhs.lanes, lhs.spacing == rhs.spacing,
      lhs.tracks.count == rhs.tracks.count
    else { return false }
    for (a, b) in zip(lhs.tracks, rhs.tracks) {
      guard a.spacing == b.spacing else { return false }
      switch (a.size, b.size) {
      case let (.fixed(x), .fixed(y)):
        if x != y { return false }
      case let (.flexible(x, y), .flexible(u, v)), let (.adaptive(x, y), .adaptive(u, v)):
        if x != u || y != v { return false }
      default:
        return false
      }
    }
    return true
  }
}

/// Direct collections with a stable lane count can use the same viewport
/// and sparse extent index as stacks. Keep the existing grid solver for the
/// cross axis and measure the maximum extent of each realized line.
private protocol GridLineProvider {
  @MainActor func gridLines(
    path: ViewPath, lanes: Int, tracks: [GridItem], spacing: Double, axis: Axis, layout: any _LayoutBridge
  ) -> Element?
}

private struct GridLineID: Hashable {
  let firstCell: AnyHashable
}

private struct GridLine<Cells: View>: View, _PrimitiveView {
  typealias Body = Never
  let cells: Cells
  let gridPath: ViewPath
  let layout: any _LayoutBridge
  var body: Never { fatalError("GridLine is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let savedContext = EnvironmentValues.current.lazyContainerContext
    let savedKey = EnvironmentValues.current.lazyStackKey
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    defer {
      EnvironmentValues.current.lazyContainerContext = savedContext
      EnvironmentValues.current.lazyStackKey = savedKey
    }
    // Derive cell state paths from their original IDs, independent of which
    // line currently contains them after an insertion or reorder.
    let children = flattenChildren(_render(cells, path: gridPath))
    var line = Element(kind: .customLayout, children: children)
    line.layout = layout
    return line
  }
}

extension ForEach: GridLineProvider where Content: SingleCollectionElement {
  fileprivate func gridLines(
    path: ViewPath, lanes: Int, tracks: [GridItem], spacing: Double, axis: Axis, layout: any _LayoutBridge
  ) -> Element? {
    guard lanes > 0, spacing >= 0, spacing.isFinite, !data.isEmpty,
      !EnvironmentValues.current.usesNativeVirtualization,
      var viewport = EnvironmentValues.current.scrollViewportContext
    else { return nil }
    let count = (data.count - 1) / lanes + 1
    let configuration = GridLineConfiguration(axis: axis, lanes: lanes, spacing: spacing, tracks: tracks)
    // Adaptive grids can cross the line-count threshold as they resize.
    // Keep their line wrappers stable, letting the grouped ForEach render
    // all lines eagerly while their number is small.
    guard count > ScrollViewportContext.virtualizationThreshold
      || (configuration.adaptive && data.count > ScrollViewportContext.virtualizationThreshold)
    else { return nil }
    LazyHeightCache.shared.prepareGridLines(stack: path, configuration: configuration)
    let lines = (0..<count).lazy.map { line in
      let start = data.index(data.startIndex, offsetBy: line * lanes)
      return (start: start, id: GridLineID(firstCell: AnyHashable(data[start][keyPath: id])))
    }
    let savedViewport = viewport
    let savedContext = EnvironmentValues.current.lazyContainerContext
    let key = path
    if let target = viewport.targetID {
      // Explicit ID navigation already requires a search in a generic
      // collection. Select the enclosing line while keeping the cell's ID
      // as the actual alignment target for the scroll view.
      if let cell = data.firstIndex(where: { AnyHashable($0[keyPath: id]) == target }) {
        let line = data.distance(from: data.startIndex, to: cell) / lanes
        viewport.targetID = AnyHashable(lines[line].id)
      } else {
        viewport.targetID = nil
      }
      EnvironmentValues.current.scrollViewportContext = viewport
    }
    EnvironmentValues.current.lazyContainerContext = LazyContainerContext(
      key: key, axis: axis == .vertical ? .verticalStack : .horizontalStack, spacing: spacing)
    defer {
      EnvironmentValues.current.lazyContainerContext = savedContext
      EnvironmentValues.current.scrollViewportContext = savedViewport
    }
    let grouped = ForEach<_, _, _>(lines, id: \.id) { line in
      let end = data.index(line.start, offsetBy: lanes, limitedBy: data.endIndex) ?? data.endIndex
      let cells = ForEach<Data.SubSequence, ID, Content>(data[line.start..<end], id: id, content: content)
      return GridLine(cells: cells, gridPath: path, layout: layout)
    }
    let result = _render(grouped, path: path)
    var props = NodeProps()
    props.isLazyContainer = true
    props.spacing = spacing
    var stack = Element(kind: .container(axis), props: props, children: flattenChildren(result))
    stack.lazyCacheKey = key
    return stack
  }
}

// MARK: - LazyVGrid

public struct LazyVGrid<Content: View>: View {
  let columns: [GridItem]
  let alignment: HorizontalAlignment
  let spacing: CGFloat
  let content: Content
  public init(
    columns: [GridItem],
    alignment: HorizontalAlignment = .center,
    spacing: CGFloat? = nil,
    pinnedViews: PinnedScrollableViews = [],
    @ViewBuilder content: () -> Content
  ) {
    self.columns = columns
    self.alignment = alignment
    self.spacing = spacing ?? 8
    self.content = content()
  }
  public var body: some View {
    GridContent(
      layout: GridLayout(columns: columns, alignment: alignment, spacing: spacing),
      content: content)
  }
}

private struct GridContent<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let layout: GridLayout
  let content: Content
  var body: Never { fatalError("Grid content is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    if let collection = content as? any GridLineProvider,
      !EnvironmentValues.current.usesNativeVirtualization,
      EnvironmentValues.current.scrollViewportContext != nil
    {
      var lineLayout = layout
      var lanes = 0
      if GridTrackSolver.hasStableTrackCount(layout.columns) {
        lanes = layout.columns.count
        if layout.columns.contains(where: { if case .flexible = $0.size { return true }; return false }) {
          lineLayout.widthKey = path
        }
      } else if layout.columns.count == 1, case .adaptive(let minimum, _) = layout.columns[0].size,
        minimum > 0, minimum.isFinite, (layout.columns[0].spacing ?? layout.spacing) >= 0
      {
        // On first mount use one lane until placement reveals the available
        // width inside frames, padding and surrounding containers.
        lineLayout.widthKey = path
        lanes = GridTrackSolver.estimatedTrackCount(
          items: layout.columns,
          viewportExtent: LazyHeightCache.shared.gridWidth(stack: path) ?? 0,
          defaultSpacing: layout.spacing)
      }
      if let stack = collection.gridLines(
        path: path, lanes: lanes, tracks: layout.columns, spacing: Double(layout.spacing),
        axis: .vertical, layout: lineLayout)
      {
        return stack
      }
    }
    let stackKey = path
    LazyHeightCache.shared.prepareGridLines(stack: path, configuration: nil)
    let savedCtx = EnvironmentValues.current.lazyContainerContext
    if layout.columns.count == 1, case .adaptive = layout.columns[0].size,
      EnvironmentValues.current.scrollViewportContext != nil
    {
      EvaluationGraph.active?.recordScrollViewportRead()
    }
    let vw =
      LazyHeightCache.shared.stackViewport(stack: stackKey)?.viewportWidth
      ?? EnvironmentValues.current.scrollViewportContext?.viewportWidth ?? 600
    let colEstimate = GridTrackSolver.estimatedTrackCount(
      items: layout.columns,
      viewportExtent: vw,
      defaultSpacing: layout.spacing
    )
    let adaptiveMin: Double = {
      if layout.columns.count == 1, case .adaptive(let minExtent, _) = layout.columns[0].size {
        return Double(minExtent)
      }
      return 0
    }()
    EnvironmentValues.current.lazyContainerContext = LazyContainerContext(
      key: stackKey,
      axis: .verticalGrid(columns: colEstimate),
      spacing: Double(layout.spacing),
      minItemExtent: adaptiveMin
    )
    defer { EnvironmentValues.current.lazyContainerContext = savedCtx }
    let contentElement = _render(content, path: path)
    let children = flattenChildren(contentElement)
    if EnvironmentValues.current.usesNativeVirtualization,
      children.count == 1, children[0].kind == .virtualList
    {
      return children[0]
    }
    var props = NodeProps()
    props.isLazyContainer =
      contentElement.props.isLazyContainer
      || children.count > ScrollViewportContext.virtualizationThreshold
    var node = Element(kind: .customLayout, props: props, children: children)
    node.layout = layout
    node.lazyCacheKey = stackKey
    return node
  }
}

private struct GridLayout: _FillsHintingLayoutBridge {
  var translatesWithBounds: Bool { true }
  func fills(horizontal: Bool) -> Bool? { horizontal }
  let columns: [GridItem]
  let alignment: HorizontalAlignment
  let spacing: CGFloat
  var widthKey: ViewPath?

  func widths(_ proposal: ProposedViewSize) -> [CGFloat] {
    GridTrackSolver.trackSizes(
      items: columns,
      proposedExtent: proposal.width,
      defaultSpacing: spacing,
      defaultAdaptiveExtent: 500
    )
  }

  func frames(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> (
    slots: [CGRect], measuredSizes: [CGSize], slotCols: [Int], contentSize: CGSize
  ) {
    let widths = widths(proposal)
    guard !widths.isEmpty else { return ([], [], [], .zero) }
    var totalTrackWidth: CGFloat = 0
    for col in widths.indices {
      totalTrackWidth += widths[col]
      if col + 1 < widths.count {
        totalTrackWidth += GridTrackSolver.gap(
          after: col, totalTracks: widths.count, items: columns, defaultSpacing: spacing)
      }
    }
    let safeRowSpacing: CGFloat = spacing.isFinite ? max(0, spacing) : 0
    var frames: [CGRect] = []
    var measuredSizes: [CGSize] = []
    var slotCols: [Int] = []
    frames.reserveCapacity(children.count)
    measuredSizes.reserveCapacity(children.count)
    slotCols.reserveCapacity(children.count)
    var y: CGFloat = 0
    var maxX: CGFloat = 0
    var col = 0
    var rowStart = 0
    var rowHeight: CGFloat = 0

    func flushRow(hasFollowing: Bool) {
      guard col > 0 else { return }
      var x: CGFloat = 0
      for c in 0..<col {
        let w = widths[c]
        frames.append(CGRect(x: x, y: y, width: w, height: rowHeight))
        maxX = max(maxX, x + w)
        x += w + GridTrackSolver.gap(after: c, totalTracks: widths.count, items: columns, defaultSpacing: spacing)
      }
      y += rowHeight + (hasFollowing ? safeRowSpacing : 0)
      col = 0
      rowHeight = 0
    }

    for i in children.indices {
      if children[i].props.isGridSectionSpan {
        flushRow(hasFollowing: true)
        let size = engine.sizeThatFits(
          children[i], proposal: ProposedViewSize(width: totalTrackWidth, height: nil))
        measuredSizes.append(size)
        slotCols.append(-1)
        frames.append(CGRect(x: 0, y: y, width: totalTrackWidth, height: size.height))
        maxX = max(maxX, totalTrackWidth)
        y += size.height + (i + 1 < children.count ? safeRowSpacing : 0)
      } else {
        if col == 0 {
          rowStart = i
          rowHeight = 0
        }
        let size = engine.sizeThatFits(
          children[i], proposal: ProposedViewSize(width: widths[col], height: nil))
        measuredSizes.append(size)
        slotCols.append(col)
        rowHeight = max(rowHeight, size.height)
        col += 1
        if col == widths.count {
          flushRow(hasFollowing: i + 1 < children.count)
        }
      }
    }
    _ = rowStart
    flushRow(hasFollowing: false)
    return (frames, measuredSizes, slotCols, CGSize(width: max(maxX, totalTrackWidth), height: y))
  }

  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    let (_, _, _, contentSize) = frames(proposal, children: children, engine: engine)
    if let pw = proposal.width, pw.isFinite {
      return CGSize(width: max(contentSize.width, pw), height: contentSize.height)
    }
    return contentSize
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    if let widthKey,
      LazyHeightCache.shared.recordGridWidth(stack: widthKey, width: Double(bounds.width))
    {
      engine.gridWidthChanged()
    }
    let (slots, measuredSizes, slotCols, contentSize) = frames(
      ProposedViewSize(bounds.size), children: children, engine: engine)
    let extraX = max(0, bounds.width - contentSize.width)
    let rowOffsetX: CGFloat =
      switch alignment {
      case .leading: 0
      case .trailing: extraX
      default: extraX * 0.5
      }
    return children.indices.map { index in
      guard index < slots.count else { return .zero }
      let slot = slots[index]
      let col = slotCols[index]
      let itemAlign: Alignment =
        col < 0 ? .leading : ((col < columns.count ? columns[col].alignment : nil) ?? .center)
      let size = engine.gridCellSize(
        children[index], in: slot.size, widthOnlySize: measuredSizes[index])
      let cellDX: CGFloat =
        switch itemAlign.horizontal {
        case .leading: 0
        case .trailing: slot.width - size.width
        default: (slot.width - size.width) * 0.5
        }
      let cellDY: CGFloat =
        switch itemAlign.vertical {
        case .top: 0
        case .bottom: slot.height - size.height
        default: (slot.height - size.height) * 0.5
        }
      return CGRect(
        x: bounds.minX + rowOffsetX + slot.minX + cellDX,
        y: bounds.minY + slot.minY + cellDY,
        width: size.width, height: size.height)
    }
  }
}

// MARK: - LazyHGrid

public struct LazyHGrid<Content: View>: View {
  let rows: [GridItem]
  let spacing: CGFloat
  let content: Content
  public init(
    rows: [GridItem],
    alignment: VerticalAlignment = .center,
    spacing: CGFloat? = nil,
    pinnedViews: PinnedScrollableViews = [],
    @ViewBuilder content: () -> Content
  ) {
    self.rows = rows
    self.spacing = spacing ?? 8
    self.content = content()
  }
  public var body: some View {
    HGridContent(layout: HGridLayout(rows: rows, spacing: spacing), content: content)
  }
}

private struct HGridContent<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let layout: HGridLayout
  let content: Content
  var body: Never { fatalError("HGrid content is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    if let collection = content as? any GridLineProvider,
      GridTrackSolver.hasStableTrackCount(layout.rows),
      let stack = collection.gridLines(
        path: path, lanes: layout.rows.count, tracks: layout.rows, spacing: Double(layout.spacing),
        axis: .horizontal, layout: layout)
    {
      return stack
    }
    let stackKey = path
    LazyHeightCache.shared.prepareGridLines(stack: path, configuration: nil)
    let savedCtx = EnvironmentValues.current.lazyContainerContext
    let vh = EnvironmentValues.current.scrollViewportContext?.viewportHeight ?? 400
    let rowEstimate = GridTrackSolver.estimatedTrackCount(
      items: layout.rows,
      viewportExtent: vh,
      defaultSpacing: layout.spacing
    )
    let adaptiveMinH: Double = {
      if layout.rows.count == 1, case .adaptive(let minExtent, _) = layout.rows[0].size {
        return Double(minExtent)
      }
      return 0
    }()
    EnvironmentValues.current.lazyContainerContext = LazyContainerContext(
      key: stackKey,
      axis: .horizontalGrid(rows: rowEstimate),
      spacing: Double(layout.spacing),
      minItemExtent: adaptiveMinH
    )
    defer { EnvironmentValues.current.lazyContainerContext = savedCtx }
    let contentElement = _render(content, path: path)
    let children = flattenChildren(contentElement)
    if EnvironmentValues.current.usesNativeVirtualization {
      if children.count == 1, children[0].kind == .virtualList {
        return children[0]
      }
      if !children.isEmpty {
        let rowCount = max(1, rowEstimate)
        let rowSpacing = Double(layout.rows.first?.spacing ?? layout.spacing)
        var columns: [Element] = []
        for start in stride(from: 0, to: children.count, by: rowCount) {
          let end = min(start + rowCount, children.count)
          var colChildren: [Element] = []
          for idx in start..<end {
            var item = children[idx]
            let rowIdx = idx - start
            if rowIdx < layout.rows.count, case .fixed(let h) = layout.rows[rowIdx].size {
              var slotProps = NodeProps()
              slotProps.frameHeight = Double(h)
              slotProps.alignment = .center
              item = Element(kind: .frame, props: slotProps, children: [item])
            }
            colChildren.append(item)
          }
          var colProps = NodeProps()
          colProps.spacing = rowSpacing
          colProps.horizontalAlignment = .center
          columns.append(Element(kind: .container(.vertical), props: colProps, children: colChildren))
        }
        var rowProps = NodeProps()
        rowProps.spacing = Double(layout.spacing)
        rowProps.verticalAlignment = .top
        return Element(kind: .container(.horizontal), props: rowProps, children: columns)
      }
    }
    var props = NodeProps()
    props.isLazyContainer =
      contentElement.props.isLazyContainer
      || children.count > ScrollViewportContext.virtualizationThreshold
    var node = Element(kind: .customLayout, props: props, children: children)
    node.layout = layout
    node.lazyCacheKey = stackKey
    return node
  }
}

private struct HGridLayout: _FillsHintingLayoutBridge {
  var translatesWithBounds: Bool { true }
  func fills(horizontal: Bool) -> Bool? { !horizontal }
  let rows: [GridItem]
  let spacing: CGFloat

  func heights(_ proposal: ProposedViewSize) -> [CGFloat] {
    GridTrackSolver.trackSizes(
      items: rows,
      proposedExtent: proposal.height ?? 300,
      defaultSpacing: spacing,
      defaultAdaptiveExtent: 300
    )
  }

  func frames(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> [CGRect] {
    let heights = heights(proposal)
    guard !heights.isEmpty else { return [] }
    var frames: [CGRect] = []
    var x: CGFloat = 0
    frames.reserveCapacity(children.count)
    for start in stride(from: 0, to: children.count, by: heights.count) {
      let end = min(start + heights.count, children.count)
      var width: CGFloat = 0
      for i in start..<end {
        let size = engine.sizeThatFits(
          children[i], proposal: ProposedViewSize(width: nil, height: heights[i - start]))
        width = max(width, size.width)
      }
      var y: CGFloat = 0
      for i in start..<end {
        let row = i - start
        let h = heights[row]
        frames.append(CGRect(x: x, y: y, width: width, height: h))
        y += h + GridTrackSolver.gap(after: row, totalTracks: heights.count, items: rows, defaultSpacing: spacing)
      }
      let safeColSpacing: CGFloat = spacing.isFinite ? max(0, spacing) : 0
      x += width + (end < children.count ? safeColSpacing : 0)
    }
    return frames
  }

  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    let boxes = frames(proposal, children: children, engine: engine)
    let contentH = boxes.map(\.maxY).max() ?? 0
    let resolvedH = proposal.height.flatMap { $0.isFinite ? max(contentH, max(0, $0)) : nil } ?? contentH
    return CGSize(
      width: boxes.map(\.maxX).max() ?? 0,
      height: resolvedH)
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    frames(ProposedViewSize(bounds.size), children: children, engine: engine).map {
      $0.offsetBy(dx: bounds.minX, dy: bounds.minY)
    }
  }
}
