import Dispatch
import XCTest

@testable import CrossSwiftUIRuntime

final class ObservationAndAnimationBenchmarks: XCTestCase {
  private func sample(_ name: String, _ operation: () -> Void) {
    for _ in 0..<4 { operation() }
    let times = (0..<100).map { _ in
      let start = DispatchTime.now().uptimeNanoseconds
      operation()
      return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }
    reportPerformance(name, samples: times)
  }

  /// A view body still runs in an observation scope when it reads no model.
  func testObservationWithoutDependencies() throws {
    try requirePerformanceRun()
    let graph = EvaluationGraph()
    let path = ViewPath()
    let type = ObjectIdentifier(Self.self)
    var bodies = 0
    sample("observation.4096.empty") {
      graph.markRootDirty()
      _ = graph.evaluateRoot {
        graph.evaluate(type: type, path: path) {
          for _ in 0..<4096 { graph.trackObservation { bodies += 1 } }
          return Element(kind: .frame)
        }
      }
    }
    XCTAssertEqual(bodies, 104 * 4096)
  }

  /// Measure target bookkeeping during an unanimated update, excluding
  /// evaluation, mounting, layout and the frame scheduler.
  func testUnanimatedTargets() throws {
    try requirePerformanceRun()
    let animator = LayoutAnimator()
    var tree = Element(id: NodeID(rawValue: 1), kind: .container(.vertical))
    tree.children = (0..<1000).map { Element(id: NodeID(rawValue: $0 + 2), kind: .text) }
    assignKeys(&tree)
    animator.seed(tree)
    var pass = 0
    sample("animation.unanimated.1000") {
      var incoming = tree
      animator.beginPass()
      pass += 1
      animator.apply(to: &incoming, previous: tree, inheritedAnimation: nil,
        renderPass: pass, now: Double(pass))
    }
    XCTAssertFalse(animator.hasActiveMotions)
    XCTAssertEqual(pass, 104)
  }
}
