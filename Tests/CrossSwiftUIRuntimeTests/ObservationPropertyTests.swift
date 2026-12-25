import Foundation
import Observation
import XCTest

@testable import CrossSwiftUIRuntime

// MARK: - Hoisted Models & Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

@Observable
private final class IsolatedObsModel {
  var value: Int = 0
}

private final class IsolatedPubModel: CrossSwiftUIRuntime.ObservableObject, @unchecked Sendable {
  @CrossSwiftUIRuntime.Published var count: Int = 0
  var manualValue: Int = 0
}

private final class EvalCounter {
  var count = 0
  var lastText = ""
}

private struct ObsRootProbe: View {
  let model: IsolatedObsModel
  let counter: EvalCounter

  var body: some View {
    let v = model.value
    let _ = {
      counter.count += 1
      counter.lastText = "Obs \(v)"
    }()
    Text("Obs \(v)")
  }
}

private struct PubRootProbe: View {
  @ObservedObject var model: IsolatedPubModel
  let counter: EvalCounter

  var body: some View {
    let v = model.count
    let m = model.manualValue
    let _ = {
      counter.count += 1
      counter.lastText = "Pub \(v)-\(m)"
    }()
    Text("Pub \(v)-\(m)")
  }
}

private struct X10SafeAreaEquatableLeaf: View, Equatable {
  let tag: Int
  let onEval: (EdgeInsets) -> Void
  @Environment(\.safeAreaInsets) private var safeAreaInsets

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.tag == rhs.tag
  }

  var body: some View {
    let _ = onEval(safeAreaInsets)
    Text("Safe \(Int(safeAreaInsets.top))-\(Int(safeAreaInsets.bottom))")
  }
}

private final class X10SafeAreaHostModel: CrossSwiftUIRuntime.ObservableObject {
  @CrossSwiftUIRuntime.Published var insets = EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
}

private struct X10SafeAreaHostProbe: View {
  @ObservedObject var model: X10SafeAreaHostModel
  let onEval: (EdgeInsets) -> Void

  var body: some View {
    X10SafeAreaEquatableLeaf(tag: 1, onEval: onEval)
      .equatable()
      .environment(\.safeAreaInsets, model.insets)
  }
}

// MARK: - Test Suite

@MainActor
final class ObservationPropertyTests: XCTestCase {
  func testMultiRootObservableAndPublishedIsolation() async {
    await runMainActorProperty(name: "multi-root-observation-isolation", iterations: 15) { rng, _, hint in
      StateRegistry.shared.reset()
      let obsA = IsolatedObsModel()
      let obsB = IsolatedObsModel()
      let pubA = IsolatedPubModel()
      let pubB = IsolatedPubModel()

      let obsCountA = EvalCounter()
      let obsCountB = EvalCounter()
      let pubCountA = EvalCounter()
      let pubCountB = EvalCounter()

      let rObsA = NativeRenderer(backend: FakeNativeBackend(), root: AnyView(ObsRootProbe(model: obsA, counter: obsCountA)))
      let rObsB = NativeRenderer(backend: FakeNativeBackend(), root: AnyView(ObsRootProbe(model: obsB, counter: obsCountB)))
      let rPubA = NativeRenderer(backend: FakeNativeBackend(), root: AnyView(PubRootProbe(model: pubA, counter: pubCountA)))
      let rPubB = NativeRenderer(backend: FakeNativeBackend(), root: AnyView(PubRootProbe(model: pubB, counter: pubCountB)))

      rObsA.mount(); rObsB.mount(); rPubA.mount(); rPubB.mount()
      defer {
        rObsA.unmount(); rObsB.unmount(); rPubA.unmount(); rPubB.unmount()
      }

      for step in 0..<12 {
        let pick = rng.nextInt(in: 0...3)
        let beforeObsA = obsCountA.count
        let beforeObsB = obsCountB.count
        let beforePubA = pubCountA.count
        let beforePubB = pubCountB.count

        switch pick {
        case 0:
          obsA.value += 1
          await Task.yield()
          rObsA.renderIfNeeded(); rObsB.renderIfNeeded()
          XCTAssertGreaterThan(obsCountA.count, beforeObsA, "ObsA did not re-evaluate at step \(step) \(hint)")
          XCTAssertEqual(obsCountB.count, beforeObsB, "ObsB spuriously re-evaluated when ObsA mutated at step \(step) \(hint)")
        case 1:
          obsB.value += 1
          await Task.yield()
          rObsA.renderIfNeeded(); rObsB.renderIfNeeded()
          XCTAssertGreaterThan(obsCountB.count, beforeObsB, "ObsB did not re-evaluate at step \(step) \(hint)")
          XCTAssertEqual(obsCountA.count, beforeObsA, "ObsA spuriously re-evaluated when ObsB mutated at step \(step) \(hint)")
        case 2:
          pubA.count += 1
          await Task.yield()
          rPubA.renderIfNeeded(); rPubB.renderIfNeeded()
          XCTAssertGreaterThan(pubCountA.count, beforePubA, "PubA did not re-evaluate at step \(step) \(hint)")
          XCTAssertEqual(pubCountB.count, beforePubB, "PubB spuriously re-evaluated when PubA mutated at step \(step) \(hint)")
        default:
          pubB.count += 1
          await Task.yield()
          rPubA.renderIfNeeded(); rPubB.renderIfNeeded()
          XCTAssertGreaterThan(pubCountB.count, beforePubB, "PubB did not re-evaluate at step \(step) \(hint)")
          XCTAssertEqual(pubCountA.count, beforePubA, "PubA spuriously re-evaluated when PubB mutated at step \(step) \(hint)")
        }
      }
    }
  }

  func testX4OffThreadPublishedAndObjectWillChangeSendSafety() async {
    StateRegistry.shared.reset()
    let model = IsolatedPubModel()
    let counter = EvalCounter()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(PubRootProbe(model: model, counter: counter)))
    renderer.mount()
    defer { renderer.unmount() }

    let initialCount = counter.count

    // Mutate @Published and fire objectWillChange.send() from detached background tasks (X4).
    let worker = Task.detached {
      for i in 1...25 {
        model.count = i
        if i % 5 == 0 {
          model.manualValue = i
          model.objectWillChange.send()
        }
      }
    }
    await worker.value

    // Pump main-actor hops so queued MainActor notifications deliver cleanly.
    for _ in 0..<10 {
      await Task.yield()
    }
    renderer.renderIfNeeded()

    XCTAssertGreaterThan(counter.count, initialCount, "X4: Off-thread @Published updates failed to notify main actor")
    XCTAssertEqual(counter.lastText, "Pub 25-25", "X4: Final off-thread state did not converge cleanly")
  }

  func testX10SafeAreaInsetsEquatableInvalidation() async {
    // Direct EnvironmentValues.isEquivalent(to:) check.
    let envA = EnvironmentValues()
    var envB = EnvironmentValues()
    XCTAssertTrue(envA.isEquivalent(to: envB))

    envB.safeAreaInsets = EdgeInsets(top: 44, leading: 0, bottom: 34, trailing: 0)
    XCTAssertFalse(
      envA.isEquivalent(to: envB),
      "X10: EnvironmentValues.isEquivalent(to:) must compare safeAreaInsets!"
    )

    // End-to-end Equatable view invalidation when safeAreaInsets changes.
    StateRegistry.shared.reset()
    var observedInsets: [EdgeInsets] = []
    let model = X10SafeAreaHostModel()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(X10SafeAreaHostProbe(model: model) { observedInsets.append($0) })
    )
    renderer.mount()
    defer { renderer.unmount() }

    XCTAssertEqual(observedInsets.count, 1)
    let updated = EdgeInsets(top: 28, leading: 8, bottom: 16, trailing: 8)
    model.insets = updated
    renderer.renderIfNeeded()

    XCTAssertEqual(observedInsets.last, updated, "X10: Equatable view skipped re-render on safeAreaInsets change")
    let texts = backend.liveNodes.values.filter { $0.kind == .text }.map(\.props.text)
    XCTAssertTrue(texts.contains("Safe 28-16"), "X10: Mounted text did not reflect updated safeAreaInsets")
  }

  func testZeroLeakedObserversAfterUnmount() async {
    StateRegistry.shared.reset()
    let obs = IsolatedObsModel()
    let pub = IsolatedPubModel()
    weak var weakRendererObs: NativeRenderer?
    weak var weakRendererPub: NativeRenderer?
    let obsCounter = EvalCounter()
    let pubCounter = EvalCounter()

    do {
      let r1 = NativeRenderer(backend: FakeNativeBackend(), root: AnyView(ObsRootProbe(model: obs, counter: obsCounter)))
      let r2 = NativeRenderer(backend: FakeNativeBackend(), root: AnyView(PubRootProbe(model: pub, counter: pubCounter)))
      weakRendererObs = r1
      weakRendererPub = r2
      r1.mount()
      r2.mount()
      obs.value = 1
      pub.count = 1
      await Task.yield()
      r1.renderIfNeeded()
      r2.renderIfNeeded()
      r1.unmount()
      r2.unmount()
    }

    let obsAfterUnmount = obsCounter.count
    let pubAfterUnmount = pubCounter.count

    for i in 2...10 {
      obs.value = i
      pub.count = i
      pub.objectWillChange.send()
    }
    await Task.yield()

    XCTAssertEqual(obsCounter.count, obsAfterUnmount, "Unmounted @Observable root continued evaluating")
    XCTAssertEqual(pubCounter.count, pubAfterUnmount, "Unmounted @Published root continued evaluating")
    XCTAssertNil(weakRendererObs, "NativeRenderer leaked through @Observable observer retention")
    XCTAssertNil(weakRendererPub, "NativeRenderer leaked through @Published observer retention")
  }
}
