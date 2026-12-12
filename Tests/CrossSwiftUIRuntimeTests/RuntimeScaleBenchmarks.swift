import Dispatch
import Foundation
import XCTest
@testable import CrossSwiftUIRuntime

private func elapsedMs(_ operation: () -> Void) -> Double {
  let start = DispatchTime.now().uptimeNanoseconds
  operation()
  return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
}

final class RuntimeScaleBenchmarks: XCTestCase {
  private struct Counter: View {
    @State private var n = 0
    var body: some View {
      Button("Count \(n)") { n += 1 }.frame(width: 120, height: 24)
    }
  }

  private struct Label: View, Equatable {
    let id: Int
    var body: some View { Text("Static \(id)") }
  }

  private struct Stack: View {
    let count: Int
    var body: some View {
      VStack {
        Counter()
        ForEach(0..<count, id: \.self) { Label(id: $0) }
      }
    }
  }

  @MainActor
  func testLocalUpdate() async throws {
    try requirePerformanceRun()
    for count in [0, 100, 1000, 10000, -64] {
      StateRegistry.shared.reset()
      var view = count > 0 ? AnyView(Stack(count: count)) : AnyView(Counter())
      for _ in 0..<max(0, -count) { view = AnyView(view.padding(1)) }
      let backend = FakeBackend()
      let renderer = Renderer(backend: backend, root: view, size: Size(width: 400, height: 700))
      defer { renderer.unmount() }
      renderer.mount()
      let id = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Count 0")).id
      var samples = [Double]()
      var phases = [String: [Double]]()
      let resources = BenchmarkResources()
      for i in 0..<84 {
        backend.reset()
        let ms = elapsedMs { renderer.performTap(id) }
        XCTAssertEqual(backend.updatedIDs, [id])
        XCTAssertTrue(backend.createdIDs.isEmpty && backend.removedIDs.isEmpty)
        if i >= 4 {
          samples.append(ms)
          for (key, value) in renderer.lastTimings where !key.hasPrefix("layout.") {
            phases[key, default: []].append(value)
          }
        }
      }
      XCTAssertNotNil(findNode(in: try XCTUnwrap(renderer.tree), text: "Count 84"))
      let name = count < 0 ? "state.depth.64" : "state.siblings.\(count)"
      reportPerformance(name, samples: samples, counters: resources.changes())
      if count == 10000 {
        for (key, timings) in phases { reportPerformance("\(name).\(key)", samples: timings) }
      }
    }
  }

  private struct Pulse: View {
    @State private var active = false
    var body: some View {
      VStack {
        Button("Pulse") { withAnimation(.linear(duration: 1)) { active.toggle() } }
        ForEach(0..<100, id: \.self) { i in
          Text("Label \(i)").foregroundColor(active ? .red : .blue)
        }
      }
    }
  }

  @MainActor
  func testAnimation() async throws {
    try requirePerformanceRun()
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(Pulse()))
    defer { renderer.unmount() }
    var now = 1.0
    renderer.clock = { now }
    renderer.resize(to: Size(width: 480, height: 720))
    renderer.mount()
    renderer.dispatchTap(try XCTUnwrap(renderer.firstNodeID(of: .button)))
    var samples = [Double]()
    for i in 1...120 {
      backend.resetHistory()
      now = 1 + Double(i) / 120
      samples.append(elapsedMs { _ = renderer.stepAnimations() })
    }
    XCTAssertEqual(backend.liveNodes.values.filter { $0.props.foreground == .red }.count, 100)
    XCTAssertFalse(renderer.stepAnimations())
    reportPerformance("animation.color.100", samples: samples)
  }

  @MainActor
  func testRandomUpdatesAndIdle() async throws {
    try requirePerformanceRun()
    StateRegistry.shared.reset()
    let backends = (0..<4).map { _ in FakeBackend() }
    let windows = backends.map { backend in
      Renderer(backend: backend, root: AnyView(Counter()), size: Size(width: 320, height: 240))
    }
    defer { windows.forEach { $0.unmount() } }
    var ids = [NodeID]()
    var mounts = [Double]()
    for window in windows {
      mounts.append(elapsedMs { window.mount() })
      ids.append(try XCTUnwrap(findNode(in: XCTUnwrap(window.tree), text: "Count 0")).id)
    }
    reportPerformance("roots.mount", samples: mounts)
    let monitor = PerfMonitor()
    for window in windows { window.perfMonitor = monitor }
    var rng: UInt64 = 421
    var counts = Array(repeating: 0, count: 4)
    let rounds = min(86400, max(1, Int(ProcessInfo.processInfo.environment["CROSSSWIFT_SOAK_SECONDS"] ?? "") ?? 1))
    // Keep all phases of the same update together. Only the final 10 s
    // contribute percentiles, while deadline misses cover the entire run.
    let period: UInt64 = 1_000_000
    let capacity = min(10000, 1000 * rounds)
    var samples = [(dispatchLag: UInt64, update: UInt64)]()
    samples.reserveCapacity(capacity)
    var carriedOver = 0
    var wokeLate = 0
    var setupLate = 0
    var finishedLate = 0
    let active = BenchmarkResources()
    var warmed: BenchmarkResources?
    let start = DispatchTime.now().uptimeNanoseconds
    for i in 0..<(1000 * rounds) {
      if i == 30_000 { warmed = BenchmarkResources() }
      rng = rng &* 6364136223846793005 &+ 1
      let index = Int(rng >> 62)
      let deadline = start + UInt64(i) * period
      let now = DispatchTime.now().uptimeNanoseconds
      var resumed = now
      while resumed < deadline {
        try await Task.sleep(nanoseconds: deadline - resumed)
        resumed = DispatchTime.now().uptimeNanoseconds
      }
      backends[index].reset()
      let dispatch = DispatchTime.now().uptimeNanoseconds
      windows[index].performTap(ids[index])
      let end = DispatchTime.now().uptimeNanoseconds
      let cutoff = deadline + period
      if now > cutoff { carriedOver += 1 }
      else if resumed > cutoff { wokeLate += 1 }
      else if dispatch > cutoff { setupLate += 1 }
      else if end > cutoff { finishedLate += 1 }
      counts[index] += 1
      let sample = (dispatchLag: dispatch - deadline, update: end - dispatch)
      if samples.count < capacity { samples.append(sample) } else { samples[i % capacity] = sample }
    }
    let wall = DispatchTime.now().uptimeNanoseconds - start
    for (index, window) in windows.enumerated() {
      XCTAssertNotNil(findNode(in: try XCTUnwrap(window.tree), text: "Count \(counts[index])"))
    }
    let passes = monitor.snapshot().totalPasses
    XCTAssertEqual(passes, 1000 * rounds)
    var counters = active.changes()
    if let warmed {
      for (name, value) in warmed.changes() where ["rssDelta", "heapBytesDelta", "heapBlocksDelta"].contains(name) {
        counters["after30s." + name] = value
      }
    }
    counters["passes"] = passes
    counters["late"] = carriedOver + wokeLate + setupLate + finishedLate
    counters["lateBeforeWait"] = carriedOver
    counters["lateOnResume"] = wokeLate
    counters["lateDuringSetup"] = setupLate
    counters["lateDuringUpdate"] = finishedLate
    counters["wallUs"] = Int(wall / 1000)
    reportPerformance("roots.random.1000hz", samples: samples.map { Double($0.update) / 1e6 },
      counters: counters)
    reportPerformance("roots.random.1000hz.dispatchLag",
      samples: samples.map { Double($0.dispatchLag) / 1e6 })
    reportPerformance("roots.random.1000hz.completionLag",
      samples: samples.map { Double($0.dispatchLag + $0.update) / 1e6 })
    let idleSeconds = min(3600, max(1, Int(ProcessInfo.processInfo.environment["CROSSSWIFT_IDLE_SECONDS"] ?? "") ?? 1))
    let resting = BenchmarkResources()
    let idleStart = DispatchTime.now().uptimeNanoseconds
    try await Task.sleep(nanoseconds: UInt64(idleSeconds) * 1_000_000_000)
    let idle = Double(DispatchTime.now().uptimeNanoseconds - idleStart) / 1e6
    let idlePasses = monitor.snapshot().totalPasses - passes
    XCTAssertEqual(idlePasses, 0)
    var idleCounters = resting.changes()
    idleCounters["passes"] = idlePasses
    reportPerformance("idle.observation", samples: [idle], counters: idleCounters)
  }
}
