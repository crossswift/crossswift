#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Dispatch
import Foundation
import NativeAPI
import XCTest
#if os(Linux)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

/// Compare native and framework buttons in the same viewport in separate processes.
/// Starts at action dispatch, ends at synchronous submission. No display fence.
final class DesktopPerformanceBenchmarks: XCTestCase {
  private struct Counter: CrossSwiftUIRuntime.View {
    @State private var count = 0
    var body: some CrossSwiftUIRuntime.View {
      CrossSwiftUIRuntime.Button("Count \(count)") { count += 1 }
        .frame(width: 160, height: 40)
    }
  }

  // Same application and viewport as NativePerformanceBenchmarks.testHotSidebarSwitch.
  private struct SidebarPage: CrossSwiftUIRuntime.View {
    @State private var selection = 0
    var body: some CrossSwiftUIRuntime.View {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(0..<20, id: \.self) { index in
            CrossSwiftUIRuntime.Button("Section \(index)") { selection = index }
              .foregroundColor(index == selection ? .blue : .gray)
          }
        }
        .frame(width: 180)
        CrossSwiftUIRuntime.ScrollView {
          VStack(alignment: .leading, spacing: 6) {
            Text("Details \(selection)").font(.title)
            ForEach(0..<40, id: \.self) { index in
              HStack(spacing: 8) {
                VStack(alignment: .leading) {
                  Text("Record \(selection)-\(index)")
                  Text("Updated \(index) days ago").foregroundColor(.gray)
                }
                Spacer()
                CrossSwiftUIRuntime.Button("Inspect \(index)") {}
              }
              .padding(6)
              .background(index.isMultiple(of: 2) ? CrossSwiftUIRuntime.Color.gray.opacity(0.1) : CrossSwiftUIRuntime.Color.clear)
            }
          }
          .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }

  @MainActor
  func testHotSidebar() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["CROSSSWIFT_DESKTOP_PERF"] == "1")
    #if os(Windows)
    let savedBackend = NativeAPI.View.getDefaultBackend()
    if ProcessInfo.processInfo.environment["CROSSSWIFT_PERF_WIN32"] == "1" {
      XCTAssertTrue(NativeAPI.View.setDefaultBackend(.native))
    }
    defer { _ = NativeAPI.View.setDefaultBackend(savedBackend) }
    #endif
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    #if os(Windows)
    let actualBackend = try XCTUnwrap(window.contentView).backend
    print("[HOST] default=\(NativeAPI.View.getDefaultBackend()) content=\(actualBackend)")
    #endif
    window.setContentSize(NativeAPI.Size(width: 960, height: 720))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let renderer = NativeRenderer(backend: backend, root: AnyView(SidebarPage()))
    defer { renderer.unmount() }
    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 960, height: 720))
    renderer.mount()
    window.showInactive()
    let nodes = renderer.encodeTreeDelta(forceFull: true).upserts
    let buttons = try (0...1).map { index in
      try XCTUnwrap(nodes.first { $0.kind == .button && $0.props.text == "Section \(index)" }?.id)
    }
    var total = [Double]()
    var phases = [String: [Double]]()
    var changed = 0
    var frames = 0
    var visits = 0
    for step in 1...84 {
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.dispatchTap(buttons[step % 2])
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      if step > 4 {
        total.append(elapsed)
        let stats = renderer.lastStats
        phases["desktop.sidebarCommit", default: []].append(stats.commitMs)
        phases["desktop.sidebarEvaluate", default: []].append(stats.evaluateMs)
        phases["desktop.sidebarNormalizeThroughCoalesce", default: []].append(stats.coalesceMs)
        phases["desktop.sidebarLayout", default: []].append(stats.layoutMs)
        phases["desktop.sidebarReconcile", default: []].append(stats.reconcileMs)
        changed += stats.updatedCount
        frames += stats.frameUpdatesCount
        visits += stats.visitedCount
      }
      XCTAssertGreaterThan(renderer.lastStats.updatedCount, 0)
    }
    // Compare the two actual geometries outside the timing loop. Different
    // fonts can give the same two digits different advances on each host.
    let firstPage = renderer.encodeTreeDelta(forceFull: true).upserts
    XCTAssertTrue(firstPage.contains { $0.props.text == "Record 0-39" })
    renderer.dispatchTap(buttons[1])
    let secondPage = renderer.encodeTreeDelta(forceFull: true).upserts
    XCTAssertTrue(secondPage.contains { $0.props.text == "Record 1-39" })
    let original = Dictionary(uniqueKeysWithValues: firstPage.map { ($0.id, $0) })
    XCTAssertEqual(Set(original.keys), Set(secondPage.map(\.id)))
    var moved = 0
    var resized = 0
    var resizedText = 0
    for item in secondPage {
      let old = try XCTUnwrap(original[item.id])
      if old.frame.origin != item.frame.origin { moved += 1 }
      if old.frame.size != item.frame.size {
        resized += 1
        if old.props.text != item.props.text { resizedText += 1 }
      }
    }
    phases["desktop.sidebar"] = total
    for (name, series) in phases.sorted(by: { $0.key < $1.key }) {
      let s = PerfStat.from(series)
      let result: [String: Any] = [
        "scenario": name, "samples": s.count, "mean": s.mean, "p50": s.p50,
        "p95": s.p95, "p99": series.max()!, "max": s.max,
        "counters": ["updated": changed, "nodes": nodes.count, "frames": frames, "visits": visits,
                     "probeMoved": moved, "probeResized": resized, "probeResizedText": resizedText],
      ]
      let json = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
      print("[BENCH] " + String(decoding: json, as: UTF8.self))
    }
  }

  @MainActor
  func testNativeButton() async throws { try run(direct: true) }

  @MainActor
  func testCrossSwiftButton() async throws { try run(direct: false) }

  @MainActor
  func testNativeFittedButton() async throws { try run(direct: true, fitted: true) }

  @MainActor
  private func run(direct: Bool, fitted: Bool = false) throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["CROSSSWIFT_DESKTOP_PERF"] == "1")
    let start = DispatchTime.now().uptimeNanoseconds
    #if os(Windows)
    let savedBackend = NativeAPI.View.getDefaultBackend()
    if ProcessInfo.processInfo.environment["CROSSSWIFT_PERF_WIN32"] == "1" {
      XCTAssertTrue(NativeAPI.View.setDefaultBackend(.native))
    }
    defer { _ = NativeAPI.View.setDefaultBackend(savedBackend) }
    #endif
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    #if os(Windows)
    let actualBackend = try XCTUnwrap(window.contentView).backend
    print("[HOST] default=\(NativeAPI.View.getDefaultBackend()) content=\(actualBackend)")
    #endif
    window.setContentSize(NativeAPI.Size(width: 160, height: 40))
    var renderer: NativeRenderer?
    defer { renderer?.unmount() }
    let action: () -> Void
    var nativeButton: NativeAPI.Button?
    #if os(Linux)
    var probe: NativeAPI.Button?
    defer { probe?.dispose() }
    #endif
    if direct {
      let button = try XCTUnwrap(NativeAPI.Button.create("Count 0"))
      nativeButton = button
      var lastSize = NativeAPI.Size(width: 0, height: 0)
      // Match the host's sizing policy. A live GTK button picks up window
      // CSS, so measure the title in a detached control just as the host does.
      #if os(Linux)
      if fitted { probe = try XCTUnwrap(NativeAPI.Button.create("Count 0")) }
      #endif
      func fitButton(_ title: String) {
        #if os(Linux)
        guard let probe else { return }
        probe.setText(title)
        let size = probe.intrinsicSize
        #else
        let options = NativeAPI.TextMeasureOptions(
          fontFamily: nil, fontSize: 14, fontWeight: 400, italic: false,
          maxWidth: 0, lineLimit: 1, lineSpacing: 0, tracking: 0, truncationMode: .tail)
        let text = NativeAPI.View.measureText(title, options: options)
        let size = NativeAPI.Size(
          width: text.width > 0 ? max(44, ceil(text.width) + 24) : 80,
          height: text.height > 0 ? max(30, ceil(text.height) + 12) : 32)
        #endif
        guard size.width != lastSize.width || size.height != lastSize.height else { return }
        lastSize = size
        button.setFrame(NativeAPI.Rectangle(
          x: (160 - size.width) / 2, y: (40 - size.height) / 2, width: size.width, height: size.height))
      }
      if fitted {
        let font = CrossSwiftUIRuntime.Font.body
        if !font.family.isEmpty { button.setFontFamily(font.family) }
        button.setFontSize(Double(font.size))
        button.setFontWeight(CInt(font.weight.value.rounded()))
        fitButton("Count 0")
      } else {
        button.setFrame(NativeAPI.Rectangle(x: 0, y: 0, width: 160, height: 40))
      }
      try XCTUnwrap(window.contentView).addSubview(button)
      var count = 0
      action = {
        count += 1
        let title = "Count \(count)"
        button.setText(title)
        if fitted { fitButton(title) }
      }
    } else {
      let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
      let instance = NativeRenderer(backend: backend, root: AnyView(Counter()))
      instance.resize(to: CrossSwiftUIRuntime.Size(width: 160, height: 40))
      instance.mount()
      renderer = instance
      let id = try XCTUnwrap(instance.firstNodeID(of: .button))
      action = { instance.dispatchTap(id) }
    }
    window.show()
    let mount = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    for _ in 0..<20 { action() }
    var samples = [Double]()
    var commits = [Double]()
    samples.reserveCapacity(2000)
    commits.reserveCapacity(2000)
    #if os(Linux)
    let cpu = clock()
    #elseif os(Windows)
    func cpuTime() throws -> UInt64 {
      var created = FILETIME(), exited = FILETIME(), kernel = FILETIME(), user = FILETIME()
      guard GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user) else {
        throw XCTSkip("Process CPU counters unavailable")
      }
      func ticks(_ time: FILETIME) -> UInt64 {
        (UInt64(time.dwHighDateTime) << 32) | UInt64(time.dwLowDateTime)
      }
      return ticks(kernel) + ticks(user)
    }
    let cpu = try cpuTime()
    #endif
    for _ in 0..<2000 {
      let begin = DispatchTime.now().uptimeNanoseconds
      action()
      samples.append(Double(DispatchTime.now().uptimeNanoseconds - begin) / 1e6)
      if let renderer { commits.append(renderer.lastStats.commitMs) }
    }
    var counters: [String: Int] = ["mountUs": Int(mount * 1000)]
    #if os(Linux)
    counters["cpuUs"] = Int(Double(clock() - cpu) * 1e6 / Double(CLOCKS_PER_SEC))
    let status = try String(contentsOfFile: "/proc/self/status", encoding: .utf8)
    for key in ["VmRSS", "VmHWM"] {
      let line = try XCTUnwrap(status.split(separator: "\n").first { $0.hasPrefix(key + ":") })
      counters[key + "KiB"] = Int(line.split(whereSeparator: { $0.isWhitespace })[1])
    }
    #elseif os(Windows)
    counters["cpuUs"] = Int((try cpuTime() - cpu) / 10)
    var usage = PROCESS_MEMORY_COUNTERS()
    let bytes = DWORD(MemoryLayout<PROCESS_MEMORY_COUNTERS>.size)
    usage.cb = bytes
    if K32GetProcessMemoryInfo(GetCurrentProcess(), &usage, bytes) {
      counters["workingSetKiB"] = Int(usage.WorkingSetSize / 1024)
      counters["peakWorkingSetKiB"] = Int(usage.PeakWorkingSetSize / 1024)
    }
    #endif
    if direct {
      XCTAssertEqual(nativeButton?.text, "Count 2020")
      let frame = try XCTUnwrap(nativeButton?.frame)
      counters["width"] = Int(frame.width.rounded())
      counters["height"] = Int(frame.height.rounded())
    } else {
      // One visible title and one accessibility label on the composed button.
      XCTAssertEqual(renderer?.lastStats.updatedCount, 2)
      let mounted = try XCTUnwrap(renderer).encodeTreeDelta(forceFull: true).upserts
      XCTAssertEqual(mounted.filter { $0.kind == .text && $0.props.text == "Count 2020" }.count, 1)
      XCTAssertEqual(mounted.filter {
        $0.kind == .button && $0.props.accessibilityLabel == "Count 2020"
      }.count, 1)
      let id = try XCTUnwrap(renderer?.firstNodeID(of: .button))
      let frame = try XCTUnwrap(renderer?.frame(for: id))
      counters["width"] = Int(frame.width.rounded())
      counters["height"] = Int(frame.height.rounded())
    }
    func emit(_ name: String, _ series: [Double]) throws {
      let s = PerfStat.from(series)
      let result: [String: Any] = [
        "scenario": name, "samples": s.count, "mean": s.mean, "p50": s.p50,
        "p95": s.p95, "p99": series.sorted()[1979], "max": s.max, "counters": counters,
      ]
      let json = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
      print("[BENCH] " + String(decoding: json, as: UTF8.self))
    }
    try emit(fitted ? "desktop.fitted" : (direct ? "desktop.direct" : "desktop.runtime"), samples)
    if !direct { try emit("desktop.commit", commits) }
  }
}
#endif
