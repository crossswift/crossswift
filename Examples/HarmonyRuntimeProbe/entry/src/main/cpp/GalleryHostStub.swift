import Foundation
import SwiftUIRuntime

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

@MainActor
private var gallery: Renderer?

@MainActor @_cdecl("swift_mount_gallery")
public func swiftMountGallery(_ context: UnsafeMutableRawPointer, _ update: HarmonyUpdate,
                              _ width: Double, _ height: Double, _ pixelsPerPoint: Double) {
  let backend = HarmonyBackend(context: context, update: update, pixelsPerPoint: pixelsPerPoint)
  let renderer = Renderer(
    backend: backend,
    root: AnyView(CanvasSliceView()),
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
  switch event {
  case 1: gallery.performTap(nodeID)
  case 2, 3: gallery.interact(nodeID, .hover(event == 2))
  case 4, 5: gallery.interact(nodeID, .pressed(event == 4))
  case 11:
    // ArkUI's GalleryElement sends tap as event 11 with a JSON point payload.
    gallery.performTap(nodeID)
  default: break
  }
}

@MainActor @_cdecl("swift_unmount_gallery")
public func swiftUnmountGallery() {
  gallery = nil
}

