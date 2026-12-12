import Dispatch
import XCTest
@testable import CrossSwiftUIRuntime

final class VirtualizationBenchmarks: XCTestCase {
  private final class Probe {
    var reads = 0
    var evaluations = 0
  }

  // Count ID lookups as well as body evaluations. A placeholder for the entire
  // offscreen range must not walk the underlying collection to size itself.
  private struct Rows: RandomAccessCollection {
    let startIndex = 37
    let endIndex: Int
    let probe: Probe

    subscript(index: Int) -> Int {
      probe.reads += 1
      return index - startIndex
    }
  }

  private struct Row: View {
    let index: Int
    let probe: Probe
    let variable: Bool
    @State private var tick = 0

    var body: some View {
      probe.evaluations += 1
      return Button("Row \(index) - \(tick)") { tick += 1 }
        .frame(height: variable && !index.isMultiple(of: 2) ? 52 : 36)
    }
  }

  private struct Stack: View {
    let count: Int
    let variable: Bool
    let probe: Probe

    var body: some View {
      ScrollView {
        LazyVStack(spacing: 4) {
          ForEach(Rows(endIndex: count + 37, probe: probe), id: \.self) { index in
            Row(index: index, probe: probe, variable: variable)
          }
        }
      }
    }
  }

  private func elapsed(_ operation: () -> Void) -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    operation()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
  }

  @MainActor
  func testViewportScaling() async throws {
    try requirePerformanceRun()
    for count in [100, 10_000, 100_000, 1_000_000] {
      for variable in [false, true] {
        let prefix = "lazy.\(variable ? "mixed" : "fixed").\(count)"
        var mounts: [Double] = []
        var reads = 0
        var evals = 0
        for iteration in 0..<21 {
          StateRegistry.shared.reset()
          let probe = Probe()
          let backend = FakeBackend()
          let renderer = Renderer(
            backend: backend, root: AnyView(Stack(count: count, variable: variable, probe: probe)),
            size: Size(width: 320, height: 480))
          defer { renderer.unmount() }
          let mount = elapsed { renderer.mount() }
          if iteration > 0 { mounts.append(mount) }
          reads = max(reads, probe.reads)
          evals = max(evals, probe.evaluations)
          guard iteration == 20 else { continue }

          let id = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: "Row 0 - 0")).id
          probe.evaluations = 0
          probe.reads = 0
          var updates: [Double] = []
          for step in 0..<84 {
            backend.reset()
            let update = elapsed { renderer.performTap(id) }
            if step >= 4 { updates.append(update) }
          }
          XCTAssertNotNil(findNode(in: try XCTUnwrap(renderer.tree), text: "Row 0 - 84"))
          reportPerformance("\(prefix).update", samples: updates,
            counters: ["reads": probe.reads, "evaluations": probe.evaluations])

          let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll)).id
          probe.evaluations = 0
          probe.reads = 0
          var scrolls: [Double] = []
          for step in 1...84 {
            backend.reset()
            let offset = Double(step % 20) * 160
            let ms = elapsed { renderer.scroll(id: scroll, to: Point(x: 0, y: offset)) }
            if step > 4 { scrolls.append(ms) }
          }
          XCTAssertEqual(try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
            .props.scrollOffset.y, 640, accuracy: 0.01)
          reportPerformance("\(prefix).scroll", samples: scrolls,
            counters: ["reads": probe.reads, "evaluations": probe.evaluations])
        }
        reportPerformance("\(prefix).mount", samples: mounts,
          counters: ["maxReads": reads, "maxEvaluations": evals])
      }
    }
  }
}
