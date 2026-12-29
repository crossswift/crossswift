import SwiftUI

/// Layout group: genuine SwiftUI Stack, Spacer, Divider, Alignment, ZStack, Grid, LazyVGrid,
/// LazyHGrid, ScrollView/Lazy stacks, GeometryReader, ViewThatFits, FlowLayout, AnyLayout,
/// and DisclosureGroup specimens for Desktop and Mobile.
enum GalleryLayoutGroup: GalleryGroup {
  static let groupID = "layout"

  static let templates: [GalleryPageTemplate] = [
    .init(slug: "desktop-layout-stacks", title: "Desktop Stacks & Grids", platform: .desktop, category: .layout, specimens: makeDesktopStacks()),
    .init(slug: "desktop-layout-adaptive", title: "Desktop Scroll & Adaptive", platform: .desktop, category: .layout, specimens: makeDesktopAdaptive()),
    .init(slug: "mobile-layout", title: "Mobile Layout & Grids", platform: .mobile, category: .layout, specimens: makeMobile()),
    desktopInteractiveTemplate,
    mobileInteractiveTemplate,
  ]

  private static func makeDesktopStacks() -> [GallerySpecimen] {
    let stacks = ["desktop/stacks-divider/alignments-and-zstack/default"], grids = ["desktop/grids/all-grids/default"]
    return [
      LayoutRow("hstack.spacer", "distributed", "HStack Spacer", "HStack distributing 3 chips with Spacer", .hSpacer(true), status: "Spacers: 2", plans: stacks),
      LayoutRow("hstack.alignment", "bottom", "HStack Align", "HStack vertical alignment across varying heights", .hAlign(2), status: "Align: Bottom"),
      LayoutRow("vstack.leading", "leading", "VStack Leading", "VStack with leading horizontal alignment", .vAlign(.leading, 3), plans: stacks),
      LayoutRow("vstack.center", "center", "VStack Center", "VStack with center horizontal alignment", .vAlign(.center, 4), plans: stacks),
      LayoutRow("vstack.trailing", "trailing", "VStack Trailing", "VStack with trailing horizontal alignment", .vAlign(.trailing, 5), plans: stacks),
      LayoutRow("divider.horizontal", "default", "H Divider", "Horizontal Divider inside a VStack", .divider(false), plans: stacks),
      LayoutRow("divider.vertical", "default", "V Divider", "Vertical Divider inside an HStack", .divider(true)),
      LayoutRow("zstack.orangeFront", "orangeFront", "ZStack Orange", "Overlapping ZStack with Orange at zIndex(2)", .zOrder(false), status: "Front: Orange", plans: stacks),
      LayoutRow("zstack.blueFront", "blueFront", "ZStack Blue", "Overlapping ZStack with Blue at zIndex(2)", .zOrder(true), status: "Front: Blue"),
      LayoutRow("zstack.alignment", "topTrailing", "ZStack Corner", "ZStack alignment placing corner badge", .zCorner(1), status: "Corner: TopTrailing"),
      LayoutRow("grid.matrix", "aligned", "Grid Matrix", "Aligned Grid and GridRow table with Divider", .gridMatrix(false), plans: grids),
      LayoutRow("grid.span", "twoColumn", "Grid Span", "Grid using gridCellColumns(2) and column alignment", .gridSpan),
      LayoutRow("lazyVGrid.adaptive", "threeCol", "LazyVGrid 3-Col", "Adaptive LazyVGrid forming 3 columns", .lazyVGrid(.adaptive3), plans: grids),
      LayoutRow("lazyVGrid.narrow", "twoCol", "LazyVGrid 2-Col", "Narrow adaptive LazyVGrid reflowing to 2 columns", .lazyVGrid(.narrow2)),
      LayoutRow("lazyVGrid.mixed", "fixedFlex", "LazyVGrid Mixed", "LazyVGrid combining fixed and flexible tracks", .lazyVGrid(.fixedFlex)),
      LayoutRow("lazyHGrid.twoRow", "twoRow", "LazyHGrid", "Horizontal 2-row fixed LazyHGrid in ScrollView", .lazyHGrid, plans: grids),
    ].map { $0.build(for: .desktop) }
  }

  private static func makeDesktopAdaptive() -> [GallerySpecimen] {
    let scroll = ["desktop/scroll-lazy/stacks/default"], adaptive = ["desktop/adaptive-geometry/all-containers/default"], flow = ["desktop/custom-layout/flow-layout/default"]
    return [
      LayoutRow("scroll.lazyVStack", "top", "LazyVStack", "ScrollViewReader with vertical LazyVStack", .scrollV(false), status: "Target: Row #1", plans: scroll),
      LayoutRow("scroll.lazyHStack", "leading", "LazyHStack", "Horizontal ScrollView with LazyHStack cards", .scrollH, plans: scroll),
      LayoutRow("geometry.proportional", "proportional", "GeometryReader", "GeometryReader measuring container for proportional bars", .geometry, plans: adaptive),
      LayoutRow("viewThatFits.wide", "wide", "Fits Wide", "ViewThatFits selecting full horizontal banner", .viewThatFits(0), status: "Width: 138pt", plans: adaptive),
      LayoutRow("viewThatFits.compact", "compact", "Fits Compact", "ViewThatFits falling back to compact label", .viewThatFits(1), status: "Width: 84pt"),
      LayoutRow("viewThatFits.iconOnly", "iconOnly", "Fits Icon", "ViewThatFits falling back to icon-only view", .viewThatFits(2), status: "Width: 36pt"),
      LayoutRow("flowLayout.default", "default", "FlowLayout", "Custom FlowLayout wrapping capsule tags", .flowLayout(false), status: "Tags: 5", plans: flow),
      LayoutRow("flowLayout.narrow", "narrow", "Flow Narrow", "Custom FlowLayout reflowing in narrow width", .flowLayout(true), status: "Tags: 4"),
      LayoutRow("anyLayout.horizontal", "horizontal", "AnyLayout H", "AnyLayout rendering horizontal HStackLayout", .anyLayout(false), status: "Axis: Horizontal"),
      LayoutRow("anyLayout.vertical", "vertical", "AnyLayout V", "AnyLayout rendering vertical VStackLayout", .anyLayout(true), status: "Axis: Vertical"),
    ].map { $0.build(for: .desktop) }
  }

  private static func makeMobile() -> [GallerySpecimen] {
    let mGrids = ["mobile/catalog/grids/stage/default"], mCards = ["mobile/catalog/cards/stage/default"], mMotion = ["mobile/motion/layout/portrait-default"]
    return [
      LayoutRow("hstack.spacer", "distributed", "HStack Spacer", "Mobile HStack with Spacer distribution", .hSpacer(true), status: "Spacers: 2"),
      LayoutRow("vstack.leading", "leading", "VStack Leading", "Mobile VStack with leading alignment", .vAlign(.leading, 0)),
      LayoutRow("vstack.trailing", "trailing", "VStack Trailing", "Mobile VStack with trailing alignment", .vAlign(.trailing, 1)),
      LayoutRow("divider.horizontal", "default", "Divider", "Mobile horizontal Divider between rows", .divider(false)),
      LayoutRow("zstack.alignment", "bottomTrailing", "ZStack Corner", "Mobile ZStack corner alignment", .zCorner(2), status: "Corner: BottomTrailing"),
      LayoutRow("grid.matrix", "aligned", "Grid Rows", "Mobile 2-column Grid with GridRow", .gridMatrix(true)),
      LayoutRow("lazyVGrid.catalog", "catalog", "Catalog Grid", "Mobile adaptive LazyVGrid with 4 elevated tiles", .lazyVGrid(.mobileCatalog), plans: mGrids),
      LayoutRow("lazyVGrid.compact", "compact", "Compact Grid", "Mobile compact 3-column adaptive LazyVGrid", .lazyVGrid(.mobileCompact)),
      LayoutRow("lazyVGrid.motionTwoCol", "twoCol", "Motion Grid", "Mobile 2-column selectable adaptive LazyVGrid", .lazyVGrid(.mobileMotion), status: "Selected: Spring", plans: mMotion),
      LayoutRow("lazyHGrid.twoRow", "twoRow", "LazyHGrid", "Mobile horizontal 2-row LazyHGrid", .lazyHGrid),
      LayoutRow("scroll.lazyVStack", "sectioned", "Section List", "Mobile sectioned LazyVStack in ScrollView", .scrollV(true), status: "Target: Row #1", plans: mMotion),
      LayoutRow("scroll.lazyHStack", "leading", "LazyHStack", "Mobile horizontal LazyHStack card strip", .scrollH),
      LayoutRow("cards.metrics", "default", "Metric Cards", "Mobile paired Latency and FPS metric cards", .metricCards, plans: mCards),
      LayoutRow("disclosure.expanded", "expanded", "Disclosure Open", "Expanded mobile DisclosureGroup card", .disclosure(true), status: "State: Expanded", plans: mCards),
      LayoutRow("disclosure.collapsed", "collapsed", "Disclosure Closed", "Collapsed mobile DisclosureGroup card", .disclosure(false), status: "State: Collapsed"),
      LayoutRow("viewThatFits.compact", "compact", "Fits Compact", "Mobile compact ViewThatFits adaptive bar", .viewThatFits(1), status: "Width: 84pt", plans: mMotion),
    ].map { $0.build(for: .mobile) }
  }
}

// MARK: - Composable Models
private struct LayoutRow: Sendable {
  let suffix, state, title, summary: String; let kind: LayoutKind; let status: String?; let plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: LayoutKind, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary; self.kind = kind; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let spec = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) { AnyView(LayoutSpecimenView(kind: viewKind, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).layout.\(suffix)", platform: platform, category: .layout, variant: meta.variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(spec))
  }
}

private enum StackHAlign: Sendable {
  case leading, center, trailing
  var hAlign: HorizontalAlignment { self == .leading ? .leading : (self == .center ? .center : .trailing) }
  var frameAlign: Alignment { self == .leading ? .leading : (self == .center ? .center : .trailing) }
}

private enum LazyGridPreset: Sendable {
  case adaptive3, narrow2, fixedFlex, mobileCatalog, mobileCompact, mobileMotion
  var spec: (labels: [String], filled: Bool, minW: CGFloat?, width: CGFloat, selectable: Bool) {
    switch self {
    case .adaptive3: (["T1", "T2", "T3", "T4", "T5", "T6"], true, 38, 132, false)
    case .narrow2: (["T1", "T2", "T3", "T4"], true, 42, 96, false)
    case .fixedFlex: (["Fix", "Flex 1", "Fix", "Flex 2"], true, nil, 132, false)
    case .mobileCatalog: (["Alpha", "Beta", "Gamma", "Delta"], false, 58, 132, false)
    case .mobileCompact: (["A", "B", "C", "D", "E", "F"], false, 38, 132, false)
    case .mobileMotion: (["Spring", "Grid", "Fits", "Drag"], false, 58, 132, true)
    }
  }
}

private enum LayoutKind: Sendable {
  case hSpacer(Bool), hAlign(Int), vAlign(StackHAlign, Int), divider(Bool), zOrder(Bool), zCorner(Int), gridMatrix(Bool), gridSpan
  case lazyVGrid(LazyGridPreset), lazyHGrid, scrollV(Bool), scrollH, geometry, viewThatFits(Int), flowLayout(Bool), anyLayout(Bool), metricCards, disclosure(Bool)

  var meta: (kind: String, variant: String) {
    switch self {
    case .hSpacer: ("stack", "hstack.spacer")
    case .hAlign: ("stack", "hstack.alignment")
    case .vAlign: ("stack", "vstack.alignment")
    case .divider(let v): ("divider", v ? "divider.vertical" : "divider.horizontal")
    case .zOrder: ("zstack", "zstack.zIndex")
    case .zCorner: ("zstack", "zstack.alignment")
    case .gridMatrix: ("grid", "grid.rows")
    case .gridSpan: ("grid", "grid.span")
    case .lazyVGrid(.fixedFlex): ("lazyVGrid", "lazyVGrid.tracks")
    case .lazyVGrid(.mobileMotion): ("lazyVGrid", "lazyVGrid.pattern")
    case .lazyVGrid: ("lazyVGrid", "lazyVGrid.adaptive")
    case .lazyHGrid: ("lazyHGrid", "lazyHGrid.fixed")
    case .scrollV: ("scrollView", "scroll.lazyVStack")
    case .scrollH: ("scrollView", "scroll.lazyHStack")
    case .geometry: ("geometryReader", "geometry.bars")
    case .viewThatFits: ("viewThatFits", "viewThatFits.horizontal")
    case .flowLayout: ("customLayout", "flowLayout.wrap")
    case .anyLayout: ("anyLayout", "anyLayout.switch")
    case .metricCards: ("stack", "cards.metricPair")
    case .disclosure: ("disclosureGroup", "disclosure.card")
    }
  }

  var initial: (flag: Bool, step: Int) {
    switch self {
    case .hSpacer(let v), .zOrder(let v), .anyLayout(let v), .disclosure(let v): (v, 0)
    case .hAlign(let i), .zCorner(let i), .viewThatFits(let i): (false, i)
    case .flowLayout(let n): (false, n ? 4 : 5)
    default: (false, 0)
    }
  }
}

// MARK: - Stateful Specimen View
private struct LayoutSpecimenView: View {
  let kind: LayoutKind
  let status: Binding<String>?
  @State private var flag: Bool
  @State private var step: Int
  @Environment(\.colorScheme) private var colorScheme

  nonisolated init(kind: LayoutKind, status: Binding<String>?) {
    self.kind = kind; self.status = status
    let s = kind.initial; self._flag = State(initialValue: s.flag); self._step = State(initialValue: s.step)
  }

  private var surface: Color { colorScheme == .dark ? Color(white: 0.16) : Color(red: 0.945, green: 0.95, blue: 0.97) }
  private var border: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08) }
  private static let palette: [Color] = [.blue, .indigo, .purple, .teal, .orange, .pink]

  var body: some View {
    switch kind {
    case .hSpacer:
      Button { flag.toggle(); status?.wrappedValue = flag ? "Spacers: 2" : "Spacers: 1" } label: {
        box(136) { HStack(spacing: 4) { chip("L", .blue); Spacer(minLength: 2); chip("C", .indigo); if flag { Spacer(minLength: 2) }; chip("R", .purple) } }
      }.buttonStyle(.plain)
    case .hAlign:
      let labels = ["Top", "Center", "Bottom"], aligns: [VerticalAlignment] = [.top, .center, .bottom]
      Button { step = (step + 1) % 3; status?.wrappedValue = "Align: \(labels[step])" } label: {
        box(124, height: 54) { HStack(alignment: aligns[step % 3], spacing: 6) { bar(26, 18, .teal); bar(26, 40, .blue); bar(26, 28, .indigo) } }
      }.buttonStyle(.plain)
    case .vAlign(let align, let idx):
      let c = Self.palette[idx % 6]
      box(134, align: align.frameAlign) { VStack(alignment: align.hAlign, spacing: 3) { chip("S", c); chip("Medium", c); chip("Longer Item", c) } }
    case .divider(let vertical):
      box(134) {
        if vertical { HStack(spacing: 8) { Text("Left").font(.system(size: 11, weight: .medium)); Divider().frame(height: 26); Text("Right").font(.system(size: 11, weight: .medium)) } }
        else { VStack(alignment: .leading, spacing: 5) {
          HStack { Text("Top").font(.system(size: 10, weight: .semibold)); Spacer(); Text("1").font(.system(size: 10)).foregroundStyle(.secondary) }
          Divider()
          HStack { Text("Bottom").font(.system(size: 10, weight: .semibold)); Spacer(); Text("2").font(.system(size: 10)).foregroundStyle(.secondary) }
        } }
      }
    case .zOrder:
      Button { flag.toggle(); status?.wrappedValue = flag ? "Front: Blue" : "Front: Orange" } label: {
        ZStack {
          RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.88)).frame(width: 56, height: 34).offset(x: -14, y: -9).zIndex(flag ? 2 : 0)
          RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.92)).frame(width: 56, height: 34).offset(x: 14, y: 9).zIndex(flag ? 0 : 2)
        }.frame(width: 120, height: 60)
      }.buttonStyle(.plain)
    case .zCorner:
      let corners: [(Alignment, String)] = [(.topLeading, "TopLeading"), (.topTrailing, "TopTrailing"), (.bottomTrailing, "BottomTrailing"), (.bottomLeading, "BottomLeading")]
      Button { step = (step + 1) % 4; status?.wrappedValue = "Corner: \(corners[step].1)" } label: {
        ZStack(alignment: corners[step % 4].0) {
          RoundedRectangle(cornerRadius: 9).fill(surface).frame(width: 120, height: 54).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(border, lineWidth: 1) }
          chip("Pin", .blue).padding(5)
        }
      }.buttonStyle(.plain)
    case .gridMatrix(let compact):
      box(134, align: .leading) {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
          if compact {
            GridRow { Text("Tone").foregroundStyle(.secondary); Text("Blue").font(.system(size: 10, weight: .semibold)) }
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow { Text("Size").foregroundStyle(.secondary); Text("Compact").font(.system(size: 10, weight: .semibold)) }
          } else {
            GridRow { Text("OS").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary); Text("State").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary) }
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow { Text("macOS"); Text("Native").foregroundStyle(Color.green) }
            GridRow { Text("Linux"); Text("Native").foregroundStyle(Color.green) }
          }
        }.font(.system(size: 10))
      }
    case .gridSpan:
      box(134) {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
          GridRow { Text("Span 2 Cols").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.white).frame(maxWidth: .infinity).padding(.vertical, 3).background(Color.indigo, in: RoundedRectangle(cornerRadius: 5)).gridCellColumns(2) }
          GridRow {
            Text("Lead").font(.system(size: 10, weight: .medium)).padding(.horizontal, 6).padding(.vertical, 3).background(Color.teal.opacity(0.22), in: RoundedRectangle(cornerRadius: 5))
            Text("Trail").font(.system(size: 10, weight: .medium)).padding(.horizontal, 6).padding(.vertical, 3).background(Color.orange.opacity(0.22), in: RoundedRectangle(cornerRadius: 5)).gridColumnAlignment(.trailing)
          }
        }
      }
    case .lazyVGrid(let preset):
      let s = preset.spec
      let cols: [GridItem] = s.minW.map { [GridItem(.adaptive(minimum: $0), spacing: 4)] } ?? [GridItem(.fixed(36), spacing: 5), GridItem(.flexible(), spacing: 5)]
      LazyVGrid(columns: cols, spacing: 4) {
        ForEach(0..<s.labels.count, id: \.self) { i in
          let bg = s.filled ? (s.minW == nil ? (i % 2 == 0 ? Color.teal : Color.blue) : Self.palette[i % 6]) : surface
          let tile = Text(verbatim: s.labels[i]).font(.system(size: 9, weight: .semibold)).foregroundStyle(s.filled ? Color.white : Color.primary)
            .frame(maxWidth: .infinity).frame(height: s.filled ? 22 : 24).background(bg, in: RoundedRectangle(cornerRadius: 5))
          if s.selectable {
            let selected = step % s.labels.count == i
            Button { step = i; status?.wrappedValue = "Selected: \(s.labels[i])" } label: {
              tile.overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(selected ? Self.palette[i % 6] : border, lineWidth: selected ? 1.5 : 1) }
            }.buttonStyle(.plain)
          } else { tile }
        }
      }.frame(width: s.width)
    case .lazyHGrid:
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHGrid(rows: [GridItem(.fixed(24), spacing: 4), GridItem(.fixed(24), spacing: 4)], spacing: 5) {
          ForEach(0..<8, id: \.self) { i in
            Text("#\(i + 1)").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.white).frame(width: 36, height: 22).background(Self.palette[i % 6], in: RoundedRectangle(cornerRadius: 5))
          }
        }.padding(.horizontal, 4)
      }.frame(width: 136, height: 56).clipped()
    default: containerBody
    }
  }

  @ViewBuilder private var containerBody: some View {
    switch kind {
    case .scrollV(let sectioned):
      ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(alignment: .leading, spacing: 3) {
            if sectioned {
              Text("Section").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).padding(.horizontal, 5).padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading).background(surface, in: RoundedRectangle(cornerRadius: 4))
            }
            ForEach(1...8, id: \.self) { row in
              Button { let next = row < 6 ? 8 : 1; proxy.scrollTo(next, anchor: .top); status?.wrappedValue = "Target: Row #\(next)" } label: {
                HStack { Text("Row #\(row)").font(.system(size: 10, weight: .medium)); Spacer(); Text("\(row)").font(.system(size: 9)).foregroundStyle(.secondary) }
                  .padding(.horizontal, 6).padding(.vertical, 3).background(row % 3 == 0 ? Color.blue.opacity(0.14) : surface, in: RoundedRectangle(cornerRadius: 5))
              }.buttonStyle(.plain).id(row)
            }
          }
        }
      }.frame(width: 136, height: 64).clipped()
    case .scrollH:
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(spacing: 6) { ForEach(1...5, id: \.self) { i in
          VStack(alignment: .leading, spacing: 2) { Text("Card \(i)").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.white); Text("Lazy").font(.system(size: 8)).foregroundStyle(Color.white.opacity(0.85)) }
            .padding(6).frame(width: 50, height: 42, alignment: .leading).background(LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 7))
        } }.padding(.horizontal, 4)
      }.frame(width: 136, height: 50).clipped()
    case .geometry:
      GeometryReader { proxy in
        VStack(alignment: .leading, spacing: 5) {
          Text("\(Int(proxy.size.width)) × \(Int(proxy.size.height)) pt").font(.system(size: 10, weight: .semibold)).monospacedDigit()
          HStack(spacing: 3) { bar(max(8, proxy.size.width * 0.52), 16, .blue); bar(max(8, proxy.size.width * 0.25), 16, .teal); RoundedRectangle(cornerRadius: 4).fill(Color.orange).frame(maxWidth: .infinity).frame(height: 16) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      }.frame(width: 136, height: 48)
    case .viewThatFits:
      let widths: [CGFloat] = [138, 84, 36]
      Button { step = (step + 1) % 3; status?.wrappedValue = "Width: \(Int(widths[step]))pt" } label: {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 4) { checkIcon(.green); Text("All Checks OK").font(.system(size: 10, weight: .semibold)).fixedSize() }.fixedSize()
          HStack(spacing: 4) { checkIcon(.blue); Text("Short").font(.system(size: 10, weight: .semibold)).fixedSize() }.fixedSize()
          checkIcon(.orange)
        }.padding(6).frame(width: widths[step % 3], alignment: .leading).background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
      }.buttonStyle(.plain)
    case .flowLayout(let narrow):
      let allTags = ["Swift", "Grid", "Stack", "Mac", "UI", "Flex"], count = max(3, min(allTags.count, step))
      Button { step = count >= allTags.count ? 3 : count + 1; status?.wrappedValue = "Tags: \(step)" } label: {
        CompactFlowLayout(spacing: narrow ? 6 : 4) {
          ForEach(0..<count, id: \.self) { i in
            Text(verbatim: allTags[i]).font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.white).padding(.horizontal, 6).padding(.vertical, 2).background(Self.palette[i % 6], in: Capsule())
          }
        }.padding(5).frame(width: narrow ? 88 : 136, alignment: .leading).frame(maxHeight: 66, alignment: .top).clipped().background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
      }.buttonStyle(.plain)
    case .anyLayout:
      let layout = flag ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 4))
      Button { flag.toggle(); status?.wrappedValue = flag ? "Axis: Vertical" : "Axis: Horizontal" } label: {
        layout { chip("A", .blue); chip("B", .teal); chip("C", .purple) }.padding(5).background(surface, in: RoundedRectangle(cornerRadius: 8))
      }.buttonStyle(.plain)
    case .metricCards:
      HStack(spacing: 6) { metricTile("Latency", "14 ms", .blue); metricTile("FPS", "120 Hz", .teal) }.frame(width: 136)
    case .disclosure:
      let stateBinding = $flag, statusBinding = status
      let binding = Binding(get: { stateBinding.wrappedValue }, set: { next in stateBinding.wrappedValue = next; statusBinding?.wrappedValue = next ? "State: Expanded" : "State: Collapsed" })
      DisclosureGroup("Notes", isExpanded: binding) { Text("Grouped card body.").font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1) }
        .font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 5).frame(width: 136).frame(maxHeight: 68).clipped().background(surface, in: RoundedRectangle(cornerRadius: 8))
    default: EmptyView()
    }
  }

  private func box<V: View>(_ w: CGFloat, height: CGFloat? = nil, align: Alignment = .center, @ViewBuilder _ content: () -> V) -> some View {
    content().padding(6).frame(width: w, height: height, alignment: align).background(surface, in: RoundedRectangle(cornerRadius: 8))
  }
  private func chip(_ text: String, _ color: Color) -> some View { Text(verbatim: text).font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.white).padding(.horizontal, 6).padding(.vertical, 2).background(color, in: RoundedRectangle(cornerRadius: 4)) }
  private func bar(_ w: CGFloat, _ h: CGFloat, _ color: Color) -> some View { RoundedRectangle(cornerRadius: 4).fill(color).frame(width: w, height: h) }
  private func checkIcon(_ color: Color) -> some View { Image(systemName: "checkmark.circle.fill").resizable().aspectRatio(contentMode: .fit).foregroundStyle(color).frame(width: 12, height: 12) }
  private func metricTile(_ title: String, _ value: String, _ tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: title).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
      Text(verbatim: value).font(.system(size: 12, weight: .bold)).monospacedDigit().foregroundStyle(tint).lineLimit(1)
    }.padding(6).frame(maxWidth: .infinity, alignment: .leading).background(surface, in: RoundedRectangle(cornerRadius: 8))
  }
}

struct CompactFlowLayout: Layout {
  let spacing: CGFloat
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let maxW = proposal.width ?? .infinity; var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, usedW: CGFloat = 0
    for s in subviews { let sz = s.sizeThatFits(.unspecified); if x > 0 && x + sz.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }; usedW = max(usedW, x + sz.width); x += sz.width + spacing; rowH = max(rowH, sz.height) }
    return CGSize(width: usedW, height: y + rowH)
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
    for s in subviews { let sz = s.sizeThatFits(.unspecified); if x > bounds.minX && x + sz.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }; s.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(sz)); x += sz.width + spacing; rowH = max(rowH, sz.height) }
  }
}
