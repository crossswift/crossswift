import Dispatch
import XCTest

@testable import CrossSwiftUIRuntime

final class AdaptiveGridBenchmarks: XCTestCase {
  private final class Probe { var reads = 0; var builds = 0 }
  private struct Rows: RandomAccessCollection {
    let startIndex = 17
    let endIndex: Int
    let probe: Probe
    subscript(index: Int) -> Int {
      probe.reads += 1
      return index - startIndex
    }
  }

  @MainActor
  func testAdaptiveGrid() async throws {
    try requirePerformanceRun()
    for count in [1_000, 10_000, 100_000, 1_000_000] {
      var samples: [String: [Double]] = [:]
      var reads: [String: Int] = [:]
      var builds: [String: Int] = [:]
      for iteration in 0..<21 {
        StateRegistry.shared.reset()
        let rows = Rows(endIndex: count + 17, probe: Probe())
        let root = ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
            ForEach(rows, id: \.self) { index in
              rows.probe.builds += 1
              return Text("Item \(index)").frame(width: 80, height: 40)
            }
          }.padding(.horizontal, 16)
        }
        let renderer = Renderer(backend: FakeBackend(), root: AnyView(root),
          size: Size(width: 352, height: 360))
        defer { renderer.unmount() }
        func time(_ name: String, _ operation: () -> Void) {
          rows.probe.reads = 0
          rows.probe.builds = 0
          let start = DispatchTime.now().uptimeNanoseconds
          operation()
          let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
          if iteration > 0 { samples[name, default: []].append(elapsed) }
          reads[name] = max(reads[name, default: 0], rows.probe.reads)
          builds[name] = max(builds[name, default: 0], rows.probe.builds)
        }
        time("mount") { renderer.mount() }
        let scroll = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), kind: .scroll))
        let first = try XCTUnwrap(findNode(in: scroll, text: "Item 0"))
        let second = try XCTUnwrap(findNode(in: scroll, text: "Item 1"))
        let fourth = try XCTUnwrap(findNode(in: scroll, text: "Item 3"))
        XCTAssertEqual(second.frame.minX - first.frame.minX, 328 / 3.0, accuracy: 0.01)
        XCTAssertEqual(fourth.frame.minY - first.frame.minY, 48, accuracy: 0.01)
        time("scroll") {
          renderer.scroll(id: scroll.id, to: Point(x: 0, y: 960))
          renderer.renderIfNeeded()
        }
        time("resize") {
          renderer.resize(to: Size(width: 560, height: 360))
          renderer.renderIfNeeded()
        }
      }
      for name in samples.keys.sorted() {
        reportPerformance("grid.adaptive.\(count).\(name)", samples: samples[name]!,
          counters: ["maxReads": reads[name]!, "maxBuilds": builds[name]!])
      }
    }
  }
}
