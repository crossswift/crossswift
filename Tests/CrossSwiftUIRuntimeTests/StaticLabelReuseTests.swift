import Observation
import XCTest
@testable import CrossSwiftUIRuntime

final class StaticLabelReuseTests: XCTestCase {
  @Observable final class Model {
    var suffix = ""
    var tapped = -1
  }

  private struct Labels: View {
    @State private var tick = 0
    @State private var order = [1, 2, 3]
    @State private var tinted = false
    @State private var tall = false
    let model: Model

    var body: some View {
      let capture = tick
      VStack {
        Button("Tick") { tick += 1 }
        Button("Order") { order.reverse() }
        Button("Color") { tinted.toggle() }
        Button("Height") { tall.toggle() }
        ScrollView {
          VStack(spacing: 0) {
            ForEach(order, id: \.self) { i in
              Text("Item \(i)\(model.suffix)")
                .foregroundColor(tinted ? Color.red : Color.blue)
                .frame(height: tall ? 40 : 30)
            }
          }
        }
        VStack {
          Text("Tap").onTapGesture { model.tapped = capture }.frame(height: 30)
        }
      }
    }
  }

  @MainActor
  func testRebuiltStackTracksReadsOrderingStylesAndActionCaptures() async throws {
    let model = Model()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(Labels(model: model)))
    renderer.resize(to: Size(width: 360, height: 480))
    renderer.mount()
    defer { renderer.unmount() }
    func id(_ name: String) throws -> NativeNodeID {
      try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == name }?.key)
    }
    func y(_ name: String) throws -> Double {
      let node = try id(name)
      return try XCTUnwrap(backend.nodeFrames[node]?.minY)
    }
    let first = try id("Item 1")
    let initial = backend.liveNodes[first]?.props.foreground
    XCTAssertEqual(try y("Item 2") - y("Item 1"), 30, accuracy: 0.01)
    for _ in 0..<3 { renderer.dispatchTap(try id("Tick")) }
    renderer.dispatchTap(try id("Tap"))
    XCTAssertEqual(model.tapped, 3)
    XCTAssertEqual(try id("Item 1"), first)
    model.suffix = "!"
    renderer.renderIfNeeded()
    XCTAssertEqual(try id("Item 1!"), first)
    renderer.dispatchTap(try id("Color"))
    XCTAssertNotEqual(backend.liveNodes[first]?.props.foreground, initial)
    renderer.dispatchTap(try id("Height"))
    XCTAssertEqual(try y("Item 2!") - y("Item 1!"), 40, accuracy: 0.01)
    renderer.dispatchTap(try id("Order"))
    XCTAssertEqual(try y("Item 1!") - y("Item 2!"), 40, accuracy: 0.01)
    XCTAssertEqual(try id("Item 1!"), first)
    renderer.dispatchTap(try id("Tick"))
    renderer.dispatchTap(try id("Tap"))
    XCTAssertEqual(model.tapped, 4)
  }
}
