import Foundation

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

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
  static func gap(
    after index: Int,
    totalTracks: Int,
    items: [GridItem],
    defaultSpacing: CGFloat
  ) -> CGFloat {
    guard index + 1 < totalTracks else { return 0 }
    if index < items.count, let itemSpacing = items[index].spacing {
      return itemSpacing
    }
    return defaultSpacing
  }

  static func trackSizes(
    items: [GridItem],
    proposedExtent: CGFloat?,
    defaultSpacing: CGFloat,
    defaultAdaptiveExtent: CGFloat,
    defaultFlexibleTrackExtent: CGFloat = 60
  ) -> [CGFloat] {
    if items.count == 1, case .adaptive(let minimum, let maximum) = items[0].size {
      let extent = proposedExtent ?? defaultAdaptiveExtent
      let trackSpacing = items[0].spacing ?? defaultSpacing
      let count = max(1, Int((extent + trackSpacing) / (minimum + trackSpacing)))
      let size = min(maximum, (extent - CGFloat(count - 1) * trackSpacing) / CGFloat(count))
      return Array(repeating: size, count: count)
    }
    let flexibleCount = items.filter {
      if case .fixed = $0.size { return false }
      return true
    }.count
    let fixedSum = items.reduce(CGFloat(0)) { sum, item in
      if case .fixed(let v) = item.size { return sum + v }
      return sum
    }
    let totalGaps = (0..<max(0, items.count - 1)).reduce(CGFloat(0)) {
      $0 + gap(after: $1, totalTracks: items.count, items: items, defaultSpacing: defaultSpacing)
    }
    let extent = proposedExtent ?? (fixedSum + totalGaps + CGFloat(flexibleCount) * defaultFlexibleTrackExtent)
    let remaining = max(0, extent - fixedSum - totalGaps) / CGFloat(max(1, flexibleCount))
    return items.map {
      switch $0.size {
      case .fixed(let v):
        return v
      case .flexible(let minVal, let maxVal), .adaptive(let minVal, let maxVal):
        return Swift.min(maxVal, Swift.max(minVal, remaining))
      }
    }
  }

  static func estimatedTrackCount(
    items: [GridItem],
    viewportExtent: Double,
    defaultSpacing: CGFloat
  ) -> Int {
    if items.count == 1, case .adaptive(let minExtent, _) = items[0].size {
      let trackSpacing = Double(items[0].spacing ?? defaultSpacing)
      return max(1, Int((viewportExtent + trackSpacing) / (Double(minExtent) + trackSpacing)))
    }
    return max(1, items.count)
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
    let stackKey = AnyHashable(path)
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

  func widths(_ proposal: ProposedViewSize) -> [CGFloat] {
    GridTrackSolver.trackSizes(
      items: columns,
      proposedExtent: proposal.width,
      defaultSpacing: spacing,
      defaultAdaptiveExtent: 500
    )
  }

  func frames(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> (
    slots: [CGRect], measuredSizes: [CGSize], colCount: Int, contentSize: CGSize
  ) {
    let widths = widths(proposal)
    guard !widths.isEmpty else { return ([], [], 1, .zero) }
    var frames: [CGRect] = []
    var measuredSizes: [CGSize] = []
    var y: CGFloat = 0
    var maxX: CGFloat = 0
    frames.reserveCapacity(children.count)
    measuredSizes.reserveCapacity(children.count)
    for start in stride(from: 0, to: children.count, by: widths.count) {
      let end = min(start + widths.count, children.count)
      var height: CGFloat = 0
      for i in start..<end {
        let size = engine.sizeThatFits(
          children[i], proposal: ProposedViewSize(width: widths[i - start], height: nil))
        measuredSizes.append(size)
        height = max(height, size.height)
      }
      var x: CGFloat = 0
      for i in start..<end {
        let col = i - start
        let w = widths[col]
        frames.append(CGRect(x: x, y: y, width: w, height: height))
        maxX = max(maxX, x + w)
        x += w + GridTrackSolver.gap(after: col, totalTracks: widths.count, items: columns, defaultSpacing: spacing)
      }
      y += height + (end < children.count ? spacing : 0)
    }
    var totalTrackWidth: CGFloat = 0
    for col in widths.indices {
      totalTrackWidth += widths[col]
      if col + 1 < widths.count {
        totalTrackWidth += GridTrackSolver.gap(
          after: col, totalTracks: widths.count, items: columns, defaultSpacing: spacing)
      }
    }
    return (frames, measuredSizes, widths.count, CGSize(width: max(maxX, totalTrackWidth), height: y))
  }

  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    let (_, _, _, contentSize) = frames(proposal, children: children, engine: engine)
    if let pw = proposal.width, pw.isFinite {
      return CGSize(width: max(contentSize.width, pw), height: contentSize.height)
    }
    return contentSize
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    let (slots, measuredSizes, colCount, contentSize) = frames(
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
      let col = index % colCount
      let itemAlign = (col < columns.count ? columns[col].alignment : nil) ?? .center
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
    let stackKey = AnyHashable(path)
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
            item.props.fillWidth = true
            let rowIdx = idx - start
            if rowIdx < layout.rows.count, case .fixed(let h) = layout.rows[rowIdx].size {
              var slotProps = NodeProps()
              slotProps.frameHeight = Double(h)
              slotProps.fillWidth = true
              slotProps.alignment = .center
              item = Element(kind: .frame, props: slotProps, children: [item])
            }
            colChildren.append(item)
          }
          var colProps = NodeProps()
          colProps.spacing = rowSpacing
          colProps.horizontalAlignment = .leading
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
      x += width + (end < children.count ? spacing : 0)
    }
    return frames
  }

  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    let boxes = frames(proposal, children: children, engine: engine)
    return CGSize(
      width: boxes.map(\.maxX).max() ?? 0,
      height: proposal.height ?? (boxes.map(\.maxY).max() ?? 0))
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    frames(ProposedViewSize(bounds.size), children: children, engine: engine).map {
      $0.offsetBy(dx: bounds.minX, dy: bounds.minY)
    }
  }
}
