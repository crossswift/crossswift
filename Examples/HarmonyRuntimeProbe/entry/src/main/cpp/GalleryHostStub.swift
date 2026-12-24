import Foundation
import CrossSwiftUIRuntime

// The DazzUI gallery needs a private package that is not available in this
// checkout. In CROSS_PROBE_ONLY=1 mode this host mounts a self-contained
// minimal SwiftUI tree instead, so the ArkTS gallery page still exercises the
// real Swift renderer -> HarmonyBackend -> ArkTS tree pipeline.
//
// The view deliberately includes a `nativeSurface` semantic node. It is the
// vertical slice for the question "can a CrossSwift-hosted SwiftUI tree own
// an XComponent canvas on HarmonyOS?". The `revision` of that node is the
// command channel: tapping the button increments it, and the ArkTS host
// observes the change to repaint the XComponent.
// Platform-service request. ArkTS implements the picker and calls
// `engineImportFd`; the Swift view stays free of platform APIs.
@_silgen_name("arkts_platform_open_photo")
private func arktsPlatformOpenPhoto()

@_silgen_name("arkts_platform_open_file")
private func arktsPlatformOpenFile()

// History panel bridge: SwiftUI asks ArkTS to query the engine; ArkTS pushes
// the real labels back through `swift_update_history`.
private var historySink: ((String) -> Void)?

@_silgen_name("arkts_platform_refresh_history")
private func arktsRefreshHistory()

@_silgen_name("arkts_platform_jump_history")
private func arktsJumpHistory(_ index: Int32)

@_cdecl("swift_update_history")
public func swiftUpdateHistory(_ text: UnsafePointer<CChar>?) {
  guard let text else { return }
  historySink?(String(cString: text))
}

// Filter panel bridge: the catalog/status come from ArkTS, apply requests go
// back through a C ABI. The view never touches picker APIs or engine C ABI.
private var filterSink: ((String) -> Void)?

@_silgen_name("arkts_platform_load_filters")
private func arktsLoadFilters()

@_silgen_name("arkts_platform_apply_filter")
private func arktsApplyFilter(_ id: UnsafePointer<CChar>)

@_cdecl("swift_update_filters")
public func swiftUpdateFilters(_ text: UnsafePointer<CChar>?) {
  guard let text else { return }
  filterSink?(String(cString: text))
}

private struct HistoryPanelView: View {
  @State private var lines: [String] = []

  var body: some View {
    VStack(spacing: 8) {
      Text("历史 · CrossSwift 面板")
        .font(.system(size: 18))
      Button("刷新历史") { arktsRefreshHistory() }
      if lines.isEmpty {
        Text("暂无历史，先打开一张图片")
          .font(.system(size: 14))
      } else {
        ForEach(Array(lines.indices), id: \.self) { index in
          Button(lines[index]) { arktsJumpHistory(Int32(index)) }
        }
      }
    }
    .padding(12)
    .onAppear {
      historySink = { text in
        lines = text.components(separatedBy: "\n").filter { !$0.isEmpty }
      }
      arktsRefreshHistory()
    }
  }
}

private struct FilterPanelView: View {
  @State private var status = "等待滤镜目录"
  @State private var selected = ""
  @State private var items: [(id: String, title: String)] = []

  private var rows: [[(id: String, title: String)]] {
    var result: [[(id: String, title: String)]] = []
    var current: [(id: String, title: String)] = []
    for item in items {
      current.append(item)
      if current.count == 2 {
        result.append(current)
        current = []
      }
    }
    if !current.isEmpty { result.append(current) }
    return result
  }

  var body: some View {
    VStack(spacing: 6) {
      Text("滤镜 · CrossSwift 面板")
        .font(.system(size: 18))
      Text(status)
        .font(.system(size: 13))
      ScrollView {
        VStack(spacing: 6) {
          ForEach(Array(rows.indices), id: \.self) { row in
            HStack(spacing: 6) {
              ForEach(Array(rows[row].indices), id: \.self) { column in
                let item = rows[row][column]
                Button(selected == item.id ? "✓ \(item.title)" : item.title) {
                  item.id.withCString { arktsApplyFilter($0) }
                }
                .font(.system(size: 13))
              }
            }
          }
        }
      }
      .frame(height: 150)
    }
    .padding(12)
    .onAppear {
      filterSink = { text in
        var nextStatus: String?
        var nextSelected: String?
        var nextItems: [(id: String, title: String)] = []
        for line in text.components(separatedBy: "\n") {
          let parts = line.components(separatedBy: "|")
          guard parts.count >= 2 else { continue }
          switch parts[0] {
          case "status": nextStatus = parts[1]
          case "selected": nextSelected = parts[1]
          case "filter" where parts.count >= 3:
            nextItems.append((id: parts[1], title: parts[2]))
          default: break
          }
        }
        if let value = nextStatus { status = value }
        if let value = nextSelected { selected = value }
        if !nextItems.isEmpty { items = nextItems }
      }
      arktsLoadFilters()
    }
  }
}

private struct CanvasSliceView: View {
  @State private var revision = 0

  var body: some View {
    VStack(spacing: 16) {
      Text("SwiftUI owns this scene")
        .font(.system(size: 20))
      Text("Paint command #\(revision)")
        .font(.system(size: 16))
      HStack(spacing: 8) {
        Button("Open file") { arktsPlatformOpenFile() }
        Button("Open photo") { arktsPlatformOpenPhoto() }
        Button("Repaint") { revision += 1 }
      }
      Color.clear
        .frame(height: 220)
        ._semanticNativeSurface(token: 1, active: true, revision: revision)
      FilterPanelView()
      HistoryPanelView()
    }
    .padding(16)
  }
}

// MARK: - Component gate
//
// The panel migrations proved data plumbing, not component fidelity. The four
// structures below are what every PhotoCraft editor screen needs: a horizontal
// dock inside a vertical page, a panel layered over the native canvas, a
// two-column parameter grid in a scroll view, and a slider row with a value
// label and a reset control. Each case prints its own state, so `uitest
// dumpLayout` can verify behaviour and not only geometry.

private let gateSurface = Color(red: 0.96, green: 0.96, blue: 0.97)
private let gateTile = Color(red: 0.90, green: 0.90, blue: 0.92)
private let gateInk = Color(red: 0.11, green: 0.11, blue: 0.12)
private let gateScrim = Color(red: 0.15, green: 0.15, blue: 0.18)
private let gateAccent = Color(red: 0.12, green: 0.45, blue: 0.90)
private let gateOnAccent = Color(red: 1.0, green: 1.0, blue: 1.0)

private struct GateSliderRow: View {
  let title: String
  @Binding var value: Double
  let defaultValue: Double

  var body: some View {
    HStack(spacing: 8) {
      Text(title)
        .font(.system(size: 12))
        .frame(width: 44)
      Slider(value: $value, in: 0...100, step: 1)
      Text("\(Int(value))")
        .font(.system(size: 12))
        .frame(width: 32)
      Button("还原") { value = defaultValue }
    }
    .frame(height: 40)
  }
}

/// A copy of `PanelTile` from PhotoCraftMobile/PanelChrome.swift: the tile every
/// second-level panel is built from. Kept as its own type so the gate keeps
/// measuring the product's shape — symbol over a small caption, selection as
/// accent ink plus an underline, a plain-styled button with a rectangular
/// `contentShape`.
private struct GatePanelTile: View {
  let title: String
  let symbol: String
  let isSelected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 4) {
        Image(systemName: symbol)
          .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
          .frame(height: 22)
        Text(title)
          .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
          .lineLimit(1)
      }
      .foregroundColor(isSelected ? gateAccent : gateInk)
      .frame(minWidth: 54, minHeight: 52)
      .contentShape(Rectangle())
      .overlay(alignment: .bottom) {
        if isSelected {
          RoundedRectangle(cornerRadius: 1)
            .fill(gateAccent)
            .frame(width: 18, height: 2)
            .padding(.bottom, 2)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }
}

private struct ComponentGateView: View {
  @State private var dockIndex = -1
  @State private var gridIndex = -1
  @State private var slider = 50.0
  @State private var overlayTaps = 0
  @State private var pageTaps = 0
  @State private var dragX = 0.0

  private var gridRows: [[Int]] { [[0, 1], [2, 3], [4, 5], [6, 7], [8, 9]] }

  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 2) {
        Text("组件闸门").font(.system(size: 13))
        Text("dock \(dockIndex) · grid \(gridIndex) · slider \(Int(slider)) · overlay \(overlayTaps) · page \(pageTaps) · drag \(Int(dragX))")
          .font(.system(size: 11))
      }
      .frame(height: 36)

      ScrollView {
        VStack(spacing: 10) {
          dock
          canvasWithOverlay
          dragPad
          parameterPanel
          pageFiller
        }
        .padding(8)
      }

      bottomBar
    }
  }

  /// Case A: a horizontal scroll view (the dock) inside the vertical page
  /// scroll. The tiles mirror `PanelTile` in PhotoCraftMobile/PanelChrome.swift
  /// — a symbol over a caption in a plain-styled button with a `contentShape`
  /// — because that is the component every second-level panel is built from.
  /// A default-styled composite button would have measured the wrong thing: the
  /// product writes `.buttonStyle(.plain)` here.
  private func dockTile(_ index: Int) -> some View {
    GatePanelTile(
      title: "\(index)",
      symbol: "slider.horizontal.3",
      isSelected: index == dockIndex,
      action: { dockIndex = index }
    )
  }

  private var dock: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        ForEach(Array(0..<10), id: \.self) { index in
          self.dockTile(index)
        }
      }
      .padding(6)
    }
    .frame(height: 66)
  }

  /// Case B: the engine canvas as a `nativeSurface` node, with a panel layered
  /// above it. The tap counter proves the overlay sits on top and still takes
  /// pointer input while the surface below owns the pixels.
  private var canvasWithOverlay: some View {
    ZStack {
      Color.clear
        .frame(height: 170)
        ._semanticNativeSurface(token: 2, active: true, revision: 0)
      VStack(spacing: 6) {
        Text("覆盖层 overlay \(overlayTaps)")
          .font(.system(size: 12))
          .foregroundColor(.white)
        Button("层上按钮") { overlayTaps += 1 }
          .foregroundColor(.white)
      }
      .padding(10)
      .background(RoundedRectangle(cornerRadius: 10).fill(gateScrim))
    }
    .frame(height: 170)
  }

  /// Case E: a DragGesture region. Harmony renders it as a `dragArea` and
  /// streams pointer phases; the readout is the gesture's own translation, so a
  /// tap-shaped event or a missing pointer stream shows up as a stale number.
  private var dragPad: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 12).fill(gateScrim)
      Text("拖拽 drag \(Int(dragX))")
        .font(.system(size: 12))
        .foregroundColor(.white)
    }
    .frame(height: 90)
    .gesture(
      DragGesture(minimumDistance: 2)
        .onChanged { value in dragX = value.translation.width }
    )
  }

  private func gridTile(_ item: Int) -> some View {
    let selected = gridIndex == item
    let fill = selected ? gateAccent : gateTile
    let ink = selected ? gateOnAccent : gateInk
    let title = selected ? "✓ 瓦片 \(item)" : "瓦片 \(item)"
    return Button(action: {
      gridIndex = item
      pageTaps += 1
    }) {
      ZStack {
        RoundedRectangle(cornerRadius: 8).fill(fill)
        Text(title).font(.system(size: 12)).foregroundColor(ink)
      }
      .frame(width: 150, height: 40)
    }
    .buttonStyle(.plain)
  }

  /// Case C and D: the parameter surface — a two-column tile grid inside the
  /// vertical scroll, then slider rows with a numeric label and a reset.
  private var parameterPanel: some View {
    ScrollView {
      VStack(spacing: 8) {
        ForEach(Array(gridRows.indices), id: \.self) { row in
          HStack(spacing: 8) {
            ForEach(Array(gridRows[row].indices), id: \.self) { column in
              self.gridTile(gridRows[row][column])
            }
          }
        }
        GateSliderRow(title: "亮度", value: $slider, defaultValue: 50)
        GateSliderRow(title: "对比度", value: $slider, defaultValue: 50)
        GateSliderRow(title: "曝光", value: $slider, defaultValue: 50)
        filler
      }
      .padding(8)
    }
    .frame(height: 220)
    .background(gateSurface)
  }

  /// Content that makes the page taller than the screen, so the nested-scroll
  /// case is a real one: the page must scroll while a horizontal dock and a
  /// vertical panel scroll independently inside it.
  private var filler: some View {
    VStack(spacing: 8) {
      ForEach(Array(0..<5), id: \.self) { index in
        Text("填充 \(index)")
          .font(.system(size: 12))
          .frame(height: 56)
      }
    }
  }

  private var pageFiller: some View {
    VStack(spacing: 8) {
      ForEach(Array(0..<6), id: \.self) { index in
        ZStack {
          RoundedRectangle(cornerRadius: 10).fill(gateSurface)
          Text("页面 \(index)").font(.system(size: 12))
        }
        .frame(height: 70)
      }
    }
  }

  private var bottomBar: some View {
    HStack(spacing: 10) {
      Button("✕") { pageTaps += 1 }
        .frame(width: 44, height: 44)
      Button("光效") { pageTaps += 1 }
      Button("色彩") { pageTaps += 1 }
      Button("细节") { pageTaps += 1 }
      Button("✓") { pageTaps += 1 }
        .frame(width: 44, height: 44)
    }
    .frame(height: 56)
    .background(gateSurface)
  }
}

/// The probe root: the canvas slice, with a door into the component gate so a
/// run can switch between "does the pipeline work" and "do the components hold".
private struct ProbeRootView: View {
  @State private var showGate = false

  var body: some View {
    VStack(spacing: 0) {
      if showGate {
        ComponentGateView()
      } else {
        Button("组件闸门") { showGate = true }
        CanvasSliceView()
      }
    }
  }
}

@MainActor
private var gallery: Renderer?

@MainActor @_cdecl("swift_mount_gallery")
public func swiftMountGallery(_ context: UnsafeMutableRawPointer, _ update: HarmonyUpdate,
                              _ width: Double, _ height: Double, _ pixelsPerPoint: Double) {
  let backend = HarmonyBackend(context: context, update: update, pixelsPerPoint: pixelsPerPoint)
  let renderer = Renderer(
    backend: backend,
    root: AnyView(ProbeRootView()),
    size: Size(width: width, height: height),
    layoutEngine: LayoutEngine(textMeasurer: backend.measureText))
  gallery = renderer
  renderer.mount()
}

@MainActor @_cdecl("swift_resize_gallery")
public func swiftResizeGallery(_ width: Double, _ height: Double) {
  gallery?.resize(to: Size(width: width, height: height))
}

@MainActor @_cdecl("swift_gallery_event")
public func swiftGalleryEvent(_ id: Int, _ event: Int32, _ text: UnsafePointer<CChar>?) {
  guard let gallery else { return }
  let nodeID = NodeID(rawValue: id)
  let payload = text.map(String.init(cString:)) ?? ""
  // Mirrors the event map the generated product host installs. The stub used
  // to read every event 11 as a tap; ArkUI sends a slider's value that way, so
  // a slider drag did nothing here while the product host handled it. Keep the
  // two maps identical or the probe verifies the wrong thing.
  switch event {
  case 1: gallery.performTap(nodeID)
  case 2, 3: gallery.interact(nodeID, .hover(event == 2))
  case 4, 5: gallery.interact(nodeID, .pressed(event == 4))
  case 7: gallery.input(id: nodeID, event: 7, text: payload)
  case 8, 9: gallery.interact(nodeID, .focus(event == 8))
  case 10: gallery.performBoolInput(nodeID, value: payload == "1" || payload == "true")
  case 11:
    // ArkUI sends a slider's value as a number and a button tap as a JSON point
    // payload. Both arrive as event 11 here, so decide by the payload shape.
    if let value = Double(payload) {
      gallery.performDoubleInput(nodeID, value: value, ended: true)
    } else {
      gallery.performTap(nodeID)
    }
  case 12:
    if let index = Int(payload) { gallery.performIntInput(nodeID, value: index) }
  case 13:
    if let delta = Int(payload) { gallery.performStepInput(nodeID, delta: delta) }
  case 14: gallery.performBackInput(nodeID)
  case 15: gallery.dismissActivePresentation()
  case 16: _ = gallery.input(id: nodeID, event: 6, value: 13)
  case 17:
    if let code = Int(payload) { _ = gallery.input(id: nodeID, event: 6, value: code) }
  case 19:
    // Pointer stream from a drag region: "phase|x|y" in root points.
    let parts = payload.split(separator: "|")
    if parts.count == 3, let phase = Int(parts[0]),
      let px = Double(parts[1]), let py = Double(parts[2])
    {
      _ = gallery.input(id: nodeID, event: phase, point: CGPoint(x: px, y: py))
    }
  default: break
  }
}

@MainActor @_cdecl("swift_unmount_gallery")
public func swiftUnmountGallery() {
  gallery = nil
}

