import Dispatch
import Foundation
import Observation
@testable import CrossSwiftUIRuntime

// Isolate a burst of old registrations from the cost of the next UI update.
// The model is read before dispatch and never mutated by the main actor.
@Observable final class Model: @unchecked Sendable {
  var value = 0
}

@main
struct ObservationBurst {
  private final class Counter: @unchecked Sendable {
    var value = 0
  }

  private static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

  // Intentionally hold the UI thread until the setter has enqueued all work.
  private static func changeOnWorker(_ model: Model) {
    let written = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      model.value += 1
      written.signal()
    }
    precondition(written.wait(timeout: .now() + 10) == .success)
  }

  @MainActor
  static func main() async {
    for reads in [1, 1000, 10000, 10000, 10000] {
      let graph = EvaluationGraph()
      let path = ViewPath()
      let count = Counter()
      let model = Model()
      graph.onObservableChange = { count.value += 1 }
      for _ in 0..<reads {
        graph.markRootDirty()
        _ = graph.evaluateRoot {
          graph.evaluate(type: ObjectIdentifier(Self.self), path: path) {
            _ = graph.trackObservation { model.value }
            return Element(kind: .frame)
          }
        }
      }
      let start = now()
      changeOnWorker(model)
      let written = now()
      await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
      }
      let end = now()
      precondition(count.value > 0)
      print(reads, count.value, Double(written - start) / 1000, Double(end - written) / 1000)
      graph.reset()
    }
  }
}
