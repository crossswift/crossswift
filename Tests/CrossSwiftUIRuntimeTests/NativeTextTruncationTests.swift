import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class NativeTextTruncationTests: XCTestCase {
  func testNativeNodePropsDefaultsToTailAndDiffsTextOnTruncationModeOnly() {
    let defaults = NativeNodeProps()
    XCTAssertEqual(defaults.truncationMode, .tail)
    XCTAssertEqual(defaults.changedFields(from: NativeNodeProps()), [])

    var head = defaults
    head.truncationMode = .head
    XCTAssertNotEqual(head, defaults)
    XCTAssertEqual(head.changedFields(from: defaults), [.text])

    var middle = head
    middle.truncationMode = .middle
    XCTAssertEqual(middle.changedFields(from: head), [.text])
    XCTAssertEqual(middle.changedFields(from: middle), [])
  }

  func testCoalescerPropagatesTruncationModeFromTextAndEnclosingWrapper() {
    func makeTextElement(_ text: String, mode: Text.TruncationMode) -> Element {
      var props = NodeProps()
      props.text = text
      props.lineLimit = 1
      props.truncationMode = mode
      return Element(kind: .text, props: props, frame: Rect(x: 0, y: 0, width: 120, height: 20))
    }

    for mode in [Text.TruncationMode.head, .middle, .tail] {
      let coalesced = NativeNodeCoalescer.coalesceEngineLayoutRoot(
        makeTextElement("Sample line", mode: mode),
        viewportSize: Size(width: 200, height: 60)
      ).root
      XCTAssertEqual(coalesced.kind, .text)
      XCTAssertEqual(coalesced.props.truncationMode, mode)
    }

    // Flattened layout wrappers propagate truncationMode to descendant text while inner overrides win.
    var innerOverride = makeTextElement("Inner", mode: .middle)
    innerOverride.frame = Rect(x: 0, y: 20, width: 120, height: 20)
    var outerProps = NodeProps()
    outerProps.truncationMode = .head
    let container = Element(
      kind: .container(.vertical),
      props: outerProps,
      children: [makeTextElement("Inherited", mode: .tail), innerOverride],
      frame: Rect(x: 0, y: 0, width: 120, height: 40)
    )
    let coalescedContainer = NativeNodeCoalescer.coalesceEngineLayoutRoot(
      container,
      viewportSize: Size(width: 200, height: 80)
    ).root
    XCTAssertEqual(coalescedContainer.children.count, 2)
    XCTAssertEqual(coalescedContainer.children[0].props.truncationMode, .head)
    XCTAssertEqual(coalescedContainer.children[1].props.truncationMode, .middle)
  }

  func testRendererDispatchesTextUpdateWhenOnlyTruncationModeChanges() {
    MainActor.assumeIsolated {
      StateRegistry.shared.reset()

      struct TruncationToggleView: View {
        @State private var mode: Text.TruncationMode = .tail
        var body: some View {
          VStack(spacing: 4) {
            Text("Default label")
              .lineLimit(1)
            Text("Long single-line label for truncation updates")
              .lineLimit(1)
              .truncationMode(mode)
              .frame(width: 100)
            Button("Cycle") {
              switch mode {
              case .tail: mode = .head
              case .head: mode = .middle
              case .middle: mode = .tail
              }
            }
          }
        }
      }

      let backend = FakeNativeBackend()
      backend.leafMeasurer = DeterministicLeafMeasurer()
      let renderer = NativeRenderer(backend: backend, root: AnyView(TruncationToggleView()))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 240, height: 120))
      renderer.mount()

      guard
        let defaultTextID = backend.liveNodes.first(where: {
          $0.value.kind == .text && $0.value.props.text == "Default label"
        })?.key,
        let dynamicTextID = backend.liveNodes.first(where: {
          $0.value.kind == .text && $0.value.props.text == "Long single-line label for truncation updates"
        })?.key,
        let buttonID = backend.liveNodes.first(where: { $0.value.kind == .button })?.key
      else {
        return XCTFail("Expected mounted text and button nodes")
      }

      XCTAssertEqual(backend.liveNodes[defaultTextID]?.props.truncationMode, .tail)
      XCTAssertEqual(backend.liveNodes[dynamicTextID]?.props.truncationMode, .tail)

      for expected in [Text.TruncationMode.head, .middle, .tail] {
        backend.resetHistory()
        backend.simulateTap(buttonID)

        XCTAssertEqual(renderer.lastStats.createdCount, 0)
        XCTAssertEqual(renderer.lastStats.removedCount, 0)
        XCTAssertEqual(renderer.lastStats.updatedCount, 1)
        XCTAssertEqual(backend.allMutations.count, 1)

        guard case .updateProps(let id, let changed, let props) = backend.allMutations[0] else {
          return XCTFail("Expected single updateProps mutation, got \(backend.allMutations)")
        }
        XCTAssertEqual(id, dynamicTextID)
        XCTAssertEqual(changed, [.text])
        XCTAssertEqual(props.text, "Long single-line label for truncation updates")
        XCTAssertEqual(props.truncationMode, expected)
        XCTAssertEqual(backend.liveNodes[dynamicTextID]?.props.truncationMode, expected)
      }
    }
  }

  func testRendererDispatchesTextUpdateWhenWrapperTruncationModeChanges() {
    MainActor.assumeIsolated {
      StateRegistry.shared.reset()

      struct WrappedTruncationView: View {
        @State private var mode: Text.TruncationMode = .tail
        var body: some View {
          VStack(spacing: 4) {
            Text("Wrapped truncation label")
              .lineLimit(1)
              .frame(width: 96)
              .truncationMode(mode)
            Button("Toggle") {
              mode = (mode == .tail) ? .head : .tail
            }
          }
        }
      }

      let backend = FakeNativeBackend()
      backend.leafMeasurer = DeterministicLeafMeasurer()
      let renderer = NativeRenderer(backend: backend, root: AnyView(WrappedTruncationView()))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 240, height: 120))
      renderer.mount()

      guard
        let textID = backend.liveNodes.first(where: {
          $0.value.kind == .text && $0.value.props.text == "Wrapped truncation label"
        })?.key,
        let buttonID = backend.liveNodes.first(where: { $0.value.kind == .button })?.key
      else {
        return XCTFail("Expected mounted text and button nodes")
      }

      XCTAssertEqual(backend.liveNodes[textID]?.props.truncationMode, .tail)

      for expected in [Text.TruncationMode.head, .tail] {
        backend.resetHistory()
        backend.simulateTap(buttonID)

        XCTAssertEqual(renderer.lastStats.createdCount, 0)
        XCTAssertEqual(renderer.lastStats.removedCount, 0)
        XCTAssertEqual(renderer.lastStats.updatedCount, 1)
        guard case .updateProps(let id, let changed, let props) = backend.allMutations.first else {
          return XCTFail("Expected updateProps mutation, got \(backend.allMutations)")
        }
        XCTAssertEqual(id, textID)
        XCTAssertEqual(changed, [.text])
        XCTAssertEqual(props.truncationMode, expected)
      }
    }
  }
}
