import Foundation
import Dispatch
import Observation
import XCTest

@testable import CrossSwiftUIRuntime

final class ObservationLifetimeTests: XCTestCase {
  @Observable fileprivate final class Model: @unchecked Sendable { var value = 0 }

  @MainActor
  private func drainMainQueue() async {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
  }

  private final class Counter: @unchecked Sendable {
    var count = 0
  }

  private final class Harness {
    let graph = EvaluationGraph()
    let path = ViewPath()
    let invalidations = Counter()

    init() {
      graph.onObservableChange = { [invalidations] in invalidations.count += 1 }
    }

    func evaluate(_ model: Model) {
      graph.markRootDirty()
      _ = graph.evaluateRoot {
        graph.evaluate(type: ObjectIdentifier(Harness.self), path: path) {
          _ = graph.trackObservation { model.value }
          return Element(kind: .frame)
        }
      }
    }
  }

  @MainActor
  func testOnlyCurrentObservationInvalidatesOnceAfterRepeatedEvaluation() async {
    let harness = Harness()
    let old = Model(), current = Model()
    for _ in 0..<100 { harness.evaluate(old) }
    for _ in 0..<100 { harness.evaluate(current) }
    old.value += 1
    await drainMainQueue()
    XCTAssertEqual(harness.invalidations.count, 0, "An old branch should stop invalidating the view")
    current.value += 1
    await drainMainQueue()
    XCTAssertEqual(harness.invalidations.count, 1)
  }

  @MainActor
  func testOuterObserverSeesModelChangeOnly() async {
    let harness = Harness(), model = Model(), outer = Counter()
    harness.evaluate(model)
    withObservationTracking {
      harness.evaluate(model)
    } onChange: { outer.count += 1 }
    harness.evaluate(model)
    XCTAssertEqual(outer.count, 0, "Replacing an internal subscription is not a model change")
    model.value += 1
    XCTAssertEqual(outer.count, 1, "Nested reads must remain observable by the caller")
  }

  @MainActor
  func testResetDoesNotInvalidateOuterObserver() async {
    let harness = Harness(), model = Model(), outer = Counter()
    harness.evaluate(model)
    withObservationTracking {
      harness.evaluate(model)
    } onChange: { outer.count += 1 }
    harness.graph.reset()
    XCTAssertEqual(outer.count, 0)
    model.value += 1
    await drainMainQueue()
    XCTAssertEqual(outer.count, 1)
    XCTAssertEqual(harness.invalidations.count, 0)
  }

  @MainActor
  func testFirstSubscriptionDoesNotRetainModelOrGraph() async {
    weak var oldModel: Model?
    weak var oldGraph: EvaluationGraph?
    let survivor = Model()
    do {
      let harness = Harness(), model = Model()
      oldModel = model
      oldGraph = harness.graph
      harness.evaluate(model)
      harness.evaluate(survivor)
    }
    XCTAssertNil(oldModel)
    XCTAssertNil(oldGraph)
    survivor.value += 1
  }

  @MainActor
  func testRetiredSubscriptionDropsQueuedBackgroundNotification() async {
    let harness = Harness(), old = Model(), current = Model()
    harness.evaluate(old)
    harness.evaluate(old)
    // Hold the main actor until the off-main setter has queued its callback.
    let written = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      old.value += 1
      written.signal()
    }
    XCTAssertEqual(written.wait(timeout: .now() + 2), .success)
    harness.evaluate(current)
    await drainMainQueue()
    XCTAssertEqual(harness.invalidations.count, 0)
    await Task.detached { current.value += 1 }.value
    await drainMainQueue()
    XCTAssertEqual(harness.invalidations.count, 1)
  }

  private struct Row: View {
    let value: Int
    @State var taps = 0
    var body: some View {
      Button("Row \(value) taps \(taps)") { taps += 1 }
    }
  }

  private struct Rows: View {
    let models: [Model]
    var body: some View {
      VStack {
        ForEach(0..<models.count, id: \.self) { index in
          Row(value: models[index].value)
        }
      }
    }
  }

  @MainActor
  func testUpdatingOneRowPreservesOtherBuilderObservations() async throws {
    let models = [Model(), Model()]
    models[1].value = 10
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(Rows(models: models)))
    renderer.mount()
    defer { renderer.unmount() }
    let button = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Row 0 taps 0" }?.key)
    renderer.dispatchTap(button)
    models[1].value = 20
    await drainMainQueue()
    renderer.renderIfNeeded()
    let titles = Set(backend.liveNodes.values.map { $0.props.text })
    XCTAssertTrue(titles.contains("Row 0 taps 1"))
    XCTAssertTrue(titles.contains("Row 20 taps 0"))
  }

  @MainActor
  func testGeometryReevaluationPreservesLatestDependencyOnly() async {
    let harness = Harness(), old = Model(), current = Model()
    var owner = 0
    _ = harness.graph.evaluateRoot {
      harness.graph.evaluate(type: ObjectIdentifier(Harness.self), path: harness.path) {
        owner = harness.graph.currentNodeID
        return Element(kind: .frame)
      }
    }
    for index in 0..<10 {
      _ = harness.graph.evaluateGeometry(
        ownerID: owner, rect: CGRect(x: 0, y: 0, width: index + 1, height: 32), namedOrigins: [:]
      ) {
        _ = harness.graph.trackObservation { index < 9 ? old.value : current.value }
        return Element(kind: .frame)
      }
    }
    old.value += 1
    await drainMainQueue()
    XCTAssertEqual(harness.invalidations.count, 0)
    current.value += 1
    await drainMainQueue()
    XCTAssertEqual(harness.invalidations.count, 1)
  }
}
