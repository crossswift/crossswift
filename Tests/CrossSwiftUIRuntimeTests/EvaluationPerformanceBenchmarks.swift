import Dispatch
import XCTest

@testable import CrossSwiftUIRuntime

/// Isolate evaluation and registry costs from layout, diff and backend traffic.
final class EvaluationPerformanceBenchmarks: XCTestCase {
  private func measureMilliseconds(_ run: () -> Void) -> [Double] {
    for _ in 0..<4 { run() }
    return (0..<40).map { _ in
      let start = DispatchTime.now().uptimeNanoseconds
      run()
      return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
  }

  func testKeyedEvaluation() throws {
    try requirePerformanceRun()
    let graph = EvaluationGraph()
    let root = ViewPath()
    let type = ObjectIdentifier(Self.self)
    var paths = (0..<4096).map { root.appending(id: $0) }
    var evaluations = 0
    func evaluate() {
      graph.markRootDirty()
      _ = graph.evaluateRoot {
        graph.evaluate(type: type, path: root) {
          for path in paths {
            _ = graph.evaluate(type: type, path: path, equatableView: path) {
              evaluations += 1
              return Element(kind: .text)
            }
          }
          return Element(kind: .frame)
        }
      }
    }
    evaluate()
    reportPerformance("evaluation_ordered_4096", samples: measureMilliseconds(evaluate))
    let reversed = measureMilliseconds {
      paths.reverse()
      evaluate()
    }
    reportPerformance("evaluation_reverse_4096", samples: reversed)
    XCTAssertEqual(evaluations, paths.count)
  }

  func testRegistryCommitAcrossRoots() throws {
    try requirePerformanceRun()
    let state = StateRegistry.shared
    let lifecycle = LifecycleRegistry.shared
    state.reset()
    defer { state.reset() }
    let active = ViewPath()
    let inactive = ViewPath()
    let type = ObjectIdentifier(Self.self)
    func commit(_ root: ViewPath, count: Int) {
      state.begin(root: root)
      lifecycle.begin(root: root)
      for index in 0..<count {
        let key = StateKey(path: root, owner: type, property: index)
        state.install(key, initial: index)
        lifecycle.register(key, value: index, appear: nil, change: nil, disappear: nil, task: nil)
      }
      lifecycle.commit(root: root)
      state.end(root: root)
    }
    for count in [0, 4096] {
      commit(inactive, count: count)
      let samples = measureMilliseconds { commit(active, count: 1) }
      reportPerformance("registry_inactive_\(count)", samples: samples)
      XCTAssertEqual(state.values.count, count + 1)
      XCTAssertEqual(lifecycle.entries.count, count + 1)
    }
  }

  func testDeepStateWrites() throws {
    try requirePerformanceRun()
    let state = StateRegistry.shared
    state.reset()
    defer { state.reset() }
    for depth in [1, 256] {
      let root = ViewPath()
      let path = (0..<depth).reduce(root) { $0.appending(index: $1) }
      let key = StateKey(path: path, owner: ObjectIdentifier(Self.self), property: 0)
      state.install(key, initial: 0)
      let samples = measureMilliseconds {
        for value in 1...100 { state.set(key, value: value) }
      }
      reportPerformance("state_100_writes_depth_\(depth)", samples: samples)
      XCTAssertEqual(state.value(key, initial: 0), 100)
      state.removeObserver(root)
    }
  }
}
