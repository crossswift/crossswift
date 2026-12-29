import Foundation
import SwiftUI

/// Interactive layout & responsive-state specimens registered under `GalleryLayoutGroup`,
/// grounded in DesktopUIGallery and MobileUIGallery (excluding mobile liquid glass).
extension GalleryLayoutGroup {
  static let desktopInteractiveTemplate = GalleryPageTemplate(
    slug: "desktop-layout-interactive", title: "Desktop Layout Interactive", platform: .desktop, category: .layout,
    specimens: [
      interRow(.desktop, "zstack.swapOrder", "orangeFront", "Swap Z-Order", "Overlapping ZStack with Swap Z-Order button promoting Blue to zIndex(2)", .zOrderSwap, "Front: Orange", ["desktop/stacks-divider/zstack/swap-z-order"]),
      interRow(.desktop, "lazyVGrid.narrowReflow", "wide4Col", "Grid Reflow", "Adaptive LazyVGrid reflowing between 4 columns (136pt) and 2 columns (76pt)", .lazyVGridReflow, "Width: 136pt · 4 cols", ["desktop/grids/lazy-vgrid/narrow-reflow"]),
      interRow(.desktop, "lazyHGrid.horizontalScroll", "leading", "HGrid Scroll", "2-row LazyHGrid scrolling horizontally to reveal trailing tiles #9...#12", .lazyHGridScroll, "HGrid: #1 (leading)", ["desktop/grids/lazy-hgrid/horizontal-scroll"]),
      interRow(.desktop, "scroll.jumpTo30", "top1", "Jump to #30", "ScrollViewReader jumping 30-row LazyVStack to #1, #15, or #30 bottom anchor", .scrollJump30, "Jump: Row #1 (top)", ["desktop/scroll-lazy/reader/jump-to-30"]),
      interRow(.desktop, "scroll.horizontalCards", "leading", "HStack Scroll", "Horizontal ScrollView with LazyHStack cards scrolling to reveal trailing cards", .horizontalCardsScroll, "Cards: #1 (leading)", ["desktop/scroll-lazy/horizontal-cards/scroll"]),
      interRow(.desktop, "viewThatFits.compactFallback", "compactTarget", "Fits Compact", "Width slider and button shrinking ViewThatFits from Full Status to Compact fallback", .viewThatFitsFallback(targetWidth: 86, targetTitle: "Compact"), "Width: 138pt · Full", ["desktop/adaptive-geometry/view-that-fits/compact-fallback"]),
      interRow(.desktop, "viewThatFits.iconFallback", "iconTarget", "Fits Icon", "Width slider and button shrinking ViewThatFits to icon-only checkmark fallback", .viewThatFitsFallback(targetWidth: 34, targetTitle: "Icon"), "Width: 138pt · Full", ["desktop/adaptive-geometry/view-that-fits/icon-only-fallback"]),
      interRow(.desktop, "timeline.paused", "live", "Timeline Pause", "TimelineView with Pause Timeline button freezing live tick updates", .timelinePause, "Timeline: Live", ["desktop/adaptive-geometry/timeline/paused"]),
      interRow(.desktop, "flowLayout.resizeSpacing", "wideTight", "Flow Reflow", "Custom FlowLayout re-wrapping tags when narrowed with wider spacing", .flowResizeSpacing, "Flow: 138pt · spacing 4", ["desktop/custom-layout/flow-layout/narrow-wide-spacing"]),
      interRow(.desktop, "flowLayout.addTag", "initial3", "Flow Add Tag", "Custom FlowLayout appending Tag #1...#3 and recalculating sizeThatFits", .flowAddTag, "Tags: 3 (Mac)", ["desktop/custom-layout/flow-layout/add-tag"]),
    ]
  )

  static let mobileInteractiveTemplate = GalleryPageTemplate(
    slug: "mobile-layout-interactive", title: "Mobile Layout Interactive", platform: .mobile, category: .layout,
    specimens: [
      interRow(.mobile, "disclosure.collapse", "expanded", "Disclosure Card", "Expanded mobile DisclosureGroup collapsing Release Notes preview on tap", .mobileDisclosure, "Disclosure: Expanded", ["mobile/catalog/cards/disclosure/collapsed"]),
      interRow(.mobile, "lazyVGrid.compactReflow", "regularPortrait", "Grid Compact", "Mobile adaptive LazyVGrid reflowing columns on Compact and Wide toggles", .mobileGridCompactReflow, "Grid: Regular · Portrait (2 cols)", ["mobile/catalog/grids/inspector/compact-reflow"]),
      interRow(.mobile, "motion.landscapeWide", "portrait", "Landscape Reflow", "Mobile viewport toggle switching ViewThatFits to wide bar and LazyVGrid to 4 cols", .mobileLandscapeReflow, "Viewport: Portrait (Compact · 2 cols)", ["mobile/motion/layout/landscape-wide"]),
      interRow(.mobile, "motion.gridBouncy", "springSmooth", "Tile & Bouncy", "Mobile selectable 2-column LazyVGrid paired with Bouncy spring preset", .mobileGridBouncy, "Tile: Spring · Smooth (ζ 0.76)", ["mobile/motion/grid/select-tile-and-bouncy-preset"]),
    ]
  )

  private static func interRow(
    _ platform: GalleryPlatform, _ suffix: String, _ state: String, _ title: String, _ summary: String,
    _ kind: LayoutInteractionKind, _ status: String, _ plans: [String]
  ) -> GallerySpecimen {
    let meta = kind.meta
    let spec = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) { AnyView(LayoutInteractionView(kind: kind, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).layout.\(suffix)", platform: platform, category: .layout,
                           variant: meta.variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(spec))
  }
}

// MARK: - Models & Chrome
private enum LayoutInteractionKind: Equatable, Sendable {
  case zOrderSwap, lazyVGridReflow, lazyHGridScroll, scrollJump30, horizontalCardsScroll
  case viewThatFitsFallback(targetWidth: Double, targetTitle: String), timelinePause, flowResizeSpacing, flowAddTag
  case mobileDisclosure, mobileGridCompactReflow, mobileLandscapeReflow, mobileGridBouncy
  var meta: (kind: String, variant: String) {
    switch self {
    case .zOrderSwap: ("zstack", "zstack.swap"); case .lazyVGridReflow: ("lazyVGrid", "lazyVGrid.reflow")
    case .lazyHGridScroll: ("lazyHGrid", "lazyHGrid.scroll"); case .scrollJump30: ("scrollView", "scroll.readerJump")
    case .horizontalCardsScroll: ("scrollView", "scroll.hCards"); case .viewThatFitsFallback: ("viewThatFits", "viewThatFits.fallback")
    case .timelinePause: ("timelineView", "timeline.pause"); case .flowResizeSpacing: ("customLayout", "flowLayout.resize")
    case .flowAddTag: ("customLayout", "flowLayout.mutate"); case .mobileDisclosure: ("disclosureGroup", "disclosure.interactive")
    case .mobileGridCompactReflow: ("lazyVGrid", "lazyVGrid.compactReflow")
    case .mobileLandscapeReflow: ("adaptiveLayout", "motion.viewportReflow")
    case .mobileGridBouncy: ("lazyVGrid", "motion.gridBouncy")
    }
  }
}
private struct ScrollEvent: Equatable, Sendable { let target: Int; let detail: String; let seq: Int }
private struct PairKey: Equatable, Sendable { let a: Int; let b: Bool }

@MainActor
private enum LayoutChrome {
  static let palette: [Color] = [.blue, .indigo, .purple, .teal, .orange, .pink]
  static func surface(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.16) : Color(red: 0.945, green: 0.95, blue: 0.97) }
  static func border(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08) }
  static func checkIcon(_ color: Color) -> some View {
    Image(systemName: "checkmark.circle.fill").resizable().aspectRatio(contentMode: .fit).foregroundStyle(color).frame(width: 12, height: 12)
  }
  static func header(_ label: String, button: String, width: CGFloat = 138, action: @escaping () -> Void) -> some View {
    HStack(spacing: 4) {
      Text(verbatim: label).font(.system(size: 9, weight: .semibold)).monospacedDigit().lineLimit(1)
      Spacer(minLength: 2); Button(button, action: action).buttonStyle(.bordered).controlSize(.mini)
    }.frame(width: width)
  }
  static func chipToggle(_ title: String, active: Bool, tint: Color = .blue, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(verbatim: title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(active ? Color.white : tint).lineLimit(1)
        .padding(.horizontal, 6).padding(.vertical, 2.5).background(active ? tint : tint.opacity(0.14), in: Capsule())
    }.buttonStyle(.plain)
  }
  static func filledTile(_ text: String, color: Color, height: CGFloat, radius: CGFloat = 4) -> some View {
    Text(verbatim: text).font(.system(size: height <= 14 ? 8.5 : 9, weight: .semibold)).foregroundStyle(Color.white)
      .frame(maxWidth: .infinity).frame(height: height).background(color, in: RoundedRectangle(cornerRadius: radius))
  }
}

// MARK: - Stateful Interaction View
private struct LayoutInteractionView: View {
  private static let bouncyItems: [(String, Color)] = [("Spring", .blue), ("Geometry", .indigo), ("Grid", .mint), ("Fits", .orange)]
  let kind: LayoutInteractionKind; let status: Binding<String>?
  @State private var flag: Bool; @State private var flag2 = false; @State private var width: Double = 138
  @State private var index = 0; @State private var nextTag = 1; @State private var tags: [String]
  @State private var scrollEvent: ScrollEvent; @Environment(\.colorScheme) private var colorScheme

  nonisolated init(kind: LayoutInteractionKind, status: Binding<String>?) {
    self.kind = kind; self.status = status
    self._flag = State(initialValue: kind == .mobileDisclosure)
    self._tags = State(initialValue: kind == .flowAddTag ? ["Swift", "Grid", "Mac"] : ["Swift", "Grid", "UI", "Mac"])
    self._scrollEvent = State(initialValue: ScrollEvent(target: 1, detail: kind == .scrollJump30 ? "top" : "leading", seq: 0))
  }

  var body: some View {
    switch kind {
    case .zOrderSwap: zOrderSwapBody
    case .lazyVGridReflow: lazyVGridReflowBody
    case .lazyHGridScroll: horizontalScrollBody(isGrid: true)
    case .horizontalCardsScroll: horizontalScrollBody(isGrid: false)
    case .scrollJump30: verticalScrollJumpBody
    case .viewThatFitsFallback(let w, let t): viewThatFitsBody(targetWidth: w, targetTitle: t)
    case .timelinePause: timelineBody
    case .flowResizeSpacing: flowBody(addMode: false)
    case .flowAddTag: flowBody(addMode: true)
    case .mobileDisclosure: mobileDisclosureBody
    case .mobileGridCompactReflow: mobileGridCompactBody
    case .mobileLandscapeReflow: mobileLandscapeBody
    case .mobileGridBouncy: mobileGridBouncyBody
    }
  }

  private var zOrderSwapBody: some View {
    let accent: Color = flag ? .blue : .orange
    return VStack(spacing: 5) {
      HStack(spacing: 8) {
        ZStack {
          RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(0.88)).frame(width: 38, height: 22).offset(x: -8, y: -5).zIndex(flag ? 2 : 0)
          RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.92)).frame(width: 38, height: 22).offset(x: 8, y: 5).zIndex(flag ? 0 : 2)
        }.frame(width: 60, height: 36)
        Text(flag ? "Blue" : "Orange").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(accent).lineLimit(1)
          .padding(.horizontal, 6).padding(.vertical, 2).background(accent.opacity(0.14), in: Capsule())
      }
      Button("Swap Z-Order") { flag.toggle() }.buttonStyle(.borderedProminent).controlSize(.mini)
    }.frame(width: 138, height: 68).onChange(of: flag) { status?.wrappedValue = $0 ? "Front: Blue" : "Front: Orange" }
  }

  private var lazyVGridReflowBody: some View {
    let labels = ["T1", "T2", "T3", "T4"]
    return VStack(spacing: 4) {
      LayoutChrome.header(flag ? "76pt · 2C" : "136pt · 4C", button: flag ? "Wide" : "Narrow", width: 136) { flag.toggle() }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 30), spacing: 4)], spacing: 4) {
        ForEach(0..<labels.count, id: \.self) { i in LayoutChrome.filledTile(labels[i], color: LayoutChrome.palette[i], height: 18) }
      }.frame(width: flag ? 76 : 136)
    }.frame(width: 138, height: 66, alignment: .top).onChange(of: flag) { status?.wrappedValue = $0 ? "Width: 76pt · 2 cols" : "Width: 136pt · 4 cols" }
  }

  private func horizontalScrollBody(isGrid: Bool) -> some View {
    let maxID = isGrid ? 12 : 10, prefix = isGrid ? "HGrid" : "Cards"
    return ScrollViewReader { proxy in
      VStack(spacing: 4) {
        HStack(spacing: 3) {
          Text(verbatim: "\(isGrid ? "HGrid" : "Card") #\(scrollEvent.target)").font(.system(size: 9.5, weight: .semibold)).monospacedDigit().lineLimit(1)
          Spacer(minLength: 2)
          Button("#1") { jump(1, .leading, "leading", proxy) }.buttonStyle(.bordered)
          Button("#\(maxID)") { jump(maxID, .trailing, "trailing", proxy) }.buttonStyle(.borderedProminent)
        }.controlSize(.mini).frame(width: 138)
        ScrollView(.horizontal, showsIndicators: false) {
          if isGrid {
            LazyHGrid(rows: [GridItem(.fixed(19), spacing: 3), GridItem(.fixed(19), spacing: 3)], spacing: 4) {
              ForEach(1...12, id: \.self) { i in
                Button { recordScroll(i, "tile") } label: {
                  Text("#\(i)").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.white)
                    .frame(width: 34, height: 18).background(LayoutChrome.palette[(i - 1) % 6], in: RoundedRectangle(cornerRadius: 4))
                }.buttonStyle(.plain).id(i)
              }
            }.padding(.horizontal, 2)
          } else {
            LazyHStack(spacing: 5) {
              ForEach(1...10, id: \.self) { i in
                let colors: [Color] = i == scrollEvent.target ? [.indigo, .purple] : [.blue, .indigo]
                Button { recordScroll(i, "tap") } label: {
                  VStack(alignment: .leading, spacing: 1) {
                    Text("Card \(i)").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color.white)
                    Text(i >= 8 ? "End" : "Lazy").font(.system(size: 8)).foregroundStyle(Color.white.opacity(0.85))
                  }.padding(5).frame(width: 48, height: 38, alignment: .leading)
                    .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).id(i)
              }
            }.padding(.horizontal, 2)
          }
        }.frame(width: 138, height: isGrid ? 44 : 42).clipped()
      }
    }.onChange(of: scrollEvent) { status?.wrappedValue = "\(prefix): #\($0.target) (\($0.detail))" }
  }

  private var verticalScrollJumpBody: some View {
    let bg = LayoutChrome.surface(colorScheme)
    return ScrollViewReader { proxy in
      VStack(spacing: 4) {
        HStack(spacing: 3) {
          Button("#1") { jump(1, .top, "top", proxy) }.buttonStyle(.bordered)
          Button("#15") { jump(15, .center, "center", proxy) }.buttonStyle(.bordered)
          Button("#30") { jump(30, .bottom, "bottom", proxy) }.buttonStyle(.borderedProminent).accessibilityLabel("Jump to #30")
          Spacer(minLength: 2)
          Text(verbatim: "#\(scrollEvent.target)").font(.system(size: 9.5, weight: .semibold)).monospacedDigit().lineLimit(1)
        }.controlSize(.mini).frame(width: 140)
        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(1...30, id: \.self) { row in
              Button { recordScroll(row, "tap") } label: {
                HStack { Text("Row #\(row)").font(.system(size: 9.5, weight: .medium)); Spacer(); Text("\(row)").font(.system(size: 8.5)).foregroundStyle(.secondary) }
                  .padding(.horizontal, 5).padding(.vertical, 2)
                  .background(row == scrollEvent.target ? Color.blue.opacity(0.18) : bg, in: RoundedRectangle(cornerRadius: 4))
              }.buttonStyle(.plain).id(row)
            }
          }
        }.frame(width: 140, height: 46).clipped()
      }
    }.onChange(of: scrollEvent) { status?.wrappedValue = "Jump: Row #\($0.target) (\($0.detail))" }
  }

  private func viewThatFitsBody(targetWidth: Double, targetTitle: String) -> some View {
    let atTarget = abs(width - targetWidth) < 2
    return VStack(alignment: .leading, spacing: 3) {
      LayoutChrome.header("\(Int(width))pt · \(Self.tier(for: width))", button: atTarget ? "Wide" : targetTitle) { width = atTarget ? 138 : targetWidth }
      Slider(value: $width, in: 34...138, step: 4).controlSize(.mini)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 3) { LayoutChrome.checkIcon(.green); Text("Full Status").font(.system(size: 9.5, weight: .semibold)).fixedSize() }.frame(width: 118, alignment: .leading)
        HStack(spacing: 3) { LayoutChrome.checkIcon(.blue); Text("Compact").font(.system(size: 9.5, weight: .semibold)).fixedSize() }.frame(width: 72, alignment: .leading)
        LayoutChrome.checkIcon(.orange)
      }.padding(.horizontal, 5).padding(.vertical, 4).frame(width: CGFloat(width), alignment: .leading)
        .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }.frame(width: 138, height: 70, alignment: .topLeading).onChange(of: width) { status?.wrappedValue = "Width: \(Int($0))pt · \(Self.tier(for: $0))" }
  }

  private var timelineBody: some View {
    let interactive = status != nil
    return VStack(spacing: 6) {
      TimelineView(.animation(minimumInterval: 0.25, paused: !interactive || flag)) { context in
        let sec = !interactive ? 0 : (flag ? index : Int(context.date.timeIntervalSince1970) % 60)
        HStack(spacing: 5) {
          Circle().fill(sec % 2 == 0 ? Color.green : Color.teal).frame(width: 9, height: 9)
          Text(verbatim: "Tick \(sec < 10 ? "0\(sec)" : "\(sec)")s").font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
          Text(flag ? "Paused" : "Live").font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      Button(flag ? "Resume Timeline" : "Pause Timeline") {
        if !flag { index = Int(Date().timeIntervalSince1970) % 60 }
        flag.toggle()
      }.buttonStyle(.bordered).controlSize(.mini)
    }.padding(7).frame(width: 138).background(LayoutChrome.surface(colorScheme), in: RoundedRectangle(cornerRadius: 8))
      .onChange(of: flag) { status?.wrappedValue = $0 ? "Timeline: Paused" : "Timeline: Live" }
  }

  private func flowBody(addMode: Bool) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      if addMode {
        HStack(spacing: 3) {
          Button("Add Tag") { guard tags.count < 6 else { return }; tags.append("Tag #\(nextTag)"); nextTag += 1 }.buttonStyle(.borderedProminent).disabled(tags.count >= 6)
          Button("−") { if tags.count > 2 { tags.removeLast() } }.buttonStyle(.bordered).disabled(tags.count <= 2)
          Spacer(minLength: 2); Text(verbatim: "\(tags.count)").font(.system(size: 9.5, weight: .semibold)).monospacedDigit()
        }.controlSize(.mini).frame(width: 138)
      } else { LayoutChrome.header(flag ? "84pt · g8" : "138pt · g4", button: flag ? "Wide" : "Narrow") { flag.toggle() } }
      CompactFlowLayout(spacing: (!addMode && flag) ? 8 : 4) {
        ForEach(0..<tags.count, id: \.self) { i in
          Text(verbatim: tags[i]).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Color.white)
            .padding(.horizontal, 5).padding(.vertical, 2).background(LayoutChrome.palette[i % 6], in: Capsule())
        }
      }.padding(4).frame(width: (!addMode && flag) ? 84 : 138, alignment: .leading).frame(height: 44, alignment: .top).clipped()
        .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }.frame(width: 138, height: 68, alignment: .topLeading)
      .onChange(of: flag) { if !addMode { status?.wrappedValue = $0 ? "Flow: 84pt · spacing 8" : "Flow: 138pt · spacing 4" } }
      .onChange(of: tags.count) { if addMode { status?.wrappedValue = "Tags: \($0) (\(tags.last ?? ""))" } }
  }

  private var mobileDisclosureBody: some View {
    VStack(alignment: .leading, spacing: 2) {
      DisclosureGroup("Release Notes", isExpanded: $flag) { Text("Grouped card body.").font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1) }.font(.system(size: 10.5, weight: .semibold))
      Text(flag ? "State: Expanded" : "State: Collapsed").font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
    }.padding(.horizontal, 8).padding(.vertical, 5).frame(width: 138).frame(maxHeight: 68).clipped()
      .background(LayoutChrome.surface(colorScheme), in: RoundedRectangle(cornerRadius: 9))
      .onChange(of: flag) { status?.wrappedValue = $0 ? "Disclosure: Expanded" : "Disclosure: Collapsed" }
  }

  private var mobileGridCompactBody: some View {
    let tiles = ["A", "B", "C", "D"], cols = flag ? (flag2 ? 4 : 3) : 2
    return VStack(spacing: 4) {
      HStack(spacing: 4) {
        LayoutChrome.chipToggle("Compact", active: flag) { flag.toggle() }
        LayoutChrome.chipToggle("Wide", active: flag2, tint: .indigo) { flag2.toggle() }
        Spacer(minLength: 2); Text(verbatim: "\(cols)C").font(.system(size: 9, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
      }.frame(width: 138)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: flag ? 31 : 50), spacing: 4)], spacing: 3) {
        ForEach(0..<tiles.count, id: \.self) { i in
          Text(verbatim: tiles[i]).font(.system(size: 9, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 19)
            .background(LayoutChrome.surface(colorScheme), in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(LayoutChrome.border(colorScheme), lineWidth: 1) }
        }
      }.frame(width: flag2 ? 138 : 112)
    }.frame(width: 138, height: 68, alignment: .top).onChange(of: PairKey(a: flag ? 1 : 0, b: flag2)) { next in
      let c = next.a == 1, n = c ? (next.b ? 4 : 3) : 2
      status?.wrappedValue = "Grid: \(c ? "Compact" : "Regular") · \(next.b ? "Wide" : "Portrait") (\(n) cols)"
    }
  }

  private var mobileLandscapeBody: some View {
    let tiles = ["Sp", "Gr", "Ft", "Dr"], boxWidth: CGFloat = flag ? 138 : 82
    return VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 4) {
        Text(flag ? "Wide · 4C" : "Port · 2C").font(.system(size: 9, weight: .semibold)).monospacedDigit().lineLimit(1)
        Spacer(minLength: 2)
        LayoutChrome.chipToggle(flag ? "Tall" : "Wide", active: flag) { flag.toggle() }
      }.frame(width: 138, height: 18)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 3) {
          Image(systemName: "rectangle.split.3x1.fill").font(.system(size: 8.5)).foregroundStyle(Color.blue)
          Text("Wide").font(.system(size: 9, weight: .semibold)).lineLimit(1).fixedSize(); Spacer(minLength: 2)
          Text("4 Col").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color.blue).lineLimit(1).fixedSize()
        }.frame(width: 116, height: 14, alignment: .leading)
        HStack(spacing: 3) {
          Image(systemName: "rectangle.split.2x1.fill").font(.system(size: 8.5)).foregroundStyle(Color.orange)
          Text("Compact").font(.system(size: 9, weight: .semibold)).lineLimit(1).fixedSize()
        }.frame(height: 14).fixedSize()
      }.padding(.horizontal, 4).padding(.vertical, 2).frame(width: boxWidth, height: 18, alignment: .leading)
        .background(LayoutChrome.surface(colorScheme), in: RoundedRectangle(cornerRadius: 5))
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 31), spacing: 4)], spacing: 3) {
        ForEach(0..<tiles.count, id: \.self) { i in LayoutChrome.filledTile(tiles[i], color: LayoutChrome.palette[i], height: 13, radius: 3) }
      }.frame(width: boxWidth)
    }.frame(width: 138, height: 72, alignment: .topLeading)
      .onChange(of: flag) { status?.wrappedValue = $0 ? "Viewport: Landscape (Wide · 4 cols)" : "Viewport: Portrait (Compact · 2 cols)" }
  }

  private var mobileGridBouncyBody: some View {
    let bg = LayoutChrome.surface(colorScheme), border = LayoutChrome.border(colorScheme)
    return VStack(spacing: 4) {
      HStack(spacing: 4) {
        Text(flag ? "Bouncy · ζ 0.55" : "Smooth · ζ 0.76").font(.system(size: 9, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        Spacer(minLength: 2)
        LayoutChrome.chipToggle("Bouncy", active: flag, tint: .indigo) { withAnimation(.spring(response: 0.36, dampingFraction: 0.55)) { flag.toggle() } }
      }.frame(width: 138)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 4)], spacing: 3) {
        ForEach(0..<Self.bouncyItems.count, id: \.self) { i in
          let item = Self.bouncyItems[i], selected = index == i
          Button { withAnimation(.spring(response: flag ? 0.36 : 0.42, dampingFraction: flag ? 0.55 : 0.76)) { index = i } } label: {
            Text(verbatim: item.0).font(.system(size: 9, weight: .semibold)).foregroundStyle(selected ? item.1 : Color.primary).lineLimit(1)
              .frame(maxWidth: .infinity).frame(height: 20).background(bg, in: RoundedRectangle(cornerRadius: 5))
              .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(selected ? item.1 : border, lineWidth: selected ? 1.5 : 1) }
          }.buttonStyle(.plain)
        }
      }.frame(width: 138)
    }.frame(width: 138, height: 66, alignment: .top)
      .onChange(of: PairKey(a: index, b: flag)) { next in status?.wrappedValue = "Tile: \(Self.bouncyItems[next.a].0) · \(next.b ? "Bouncy (ζ 0.55)" : "Smooth (ζ 0.76)")" }
  }

  private func recordScroll(_ id: Int, _ detail: String) { scrollEvent = ScrollEvent(target: id, detail: detail, seq: scrollEvent.seq + 1) }
  private func jump(_ id: Int, _ anchor: UnitPoint, _ detail: String, _ proxy: ScrollViewProxy) { proxy.scrollTo(id, anchor: anchor); recordScroll(id, detail) }
  private static func tier(for w: Double) -> String { w >= 128 ? "Full" : (w >= 82 ? "Compact" : "Icon") }
}
