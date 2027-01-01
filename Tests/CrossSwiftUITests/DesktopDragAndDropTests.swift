#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
import CrossSwiftUIRuntime
@testable import CrossSwiftUI
import NativeAPI
import XCTest

final class DesktopDragAndDropTests: XCTestCase {
  @MainActor
  func testDesktopNativeAPIViewBackendDragReorderPreviewAndCleanup() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable for NativeAPI.Window.create()")
    }
    window.setContentSize(NativeAPI.Size(width: 320, height: 240))
    guard let backend = NativeAPIViewBackend(window: window) else {
      _ = window.close()
      throw XCTSkip("NativeAPI.Window.contentView unavailable on this host")
    }

    final class ReorderState {
      var order = ["Row 1", "Row 2", "Row 3"]
      var dragging: String?
      var events: [String] = []
    }

    struct DesktopRowDropDelegate: DropDelegate {
      let target: String
      let state: ReorderState
      let onReorder: ([String]) -> Void

      func validateDrop(info: DropInfo) -> Bool {
        guard let dragging = state.dragging, dragging != target else { return false }
        return info.hasItemsConforming(to: [.text])
      }

      func dropEntered(info: DropInfo) {
        state.events.append("enter:\(target)")
        guard let dragging = state.dragging,
          let from = state.order.firstIndex(of: dragging),
          let to = state.order.firstIndex(of: target),
          from != to
        else { return }
        let moved = state.order.remove(at: from)
        state.order.insert(moved, at: to)
        onReorder(state.order)
      }

      func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
      }

      func dropExited(info: DropInfo) {
        state.events.append("exit:\(target)")
      }

      func performDrop(info: DropInfo) -> Bool {
        state.events.append("perform:\(target)")
        state.dragging = nil
        return true
      }
    }

    struct DesktopListProbe: CrossSwiftUIRuntime.View {
      let state: ReorderState
      @State private var items = ["Row 1", "Row 2", "Row 3"]

      var body: some CrossSwiftUIRuntime.View {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(items, id: \.self) { item in
            Text(item)
              .frame(width: 220, height: 40)
              .onDrag(
                {
                  state.dragging = item
                  return NSItemProvider(object: item)
                },
                preview: {
                  Text("Dragging \(item)")
                    .frame(width: 140, height: 32)
                }
              )
              .onDrop(
                of: [.text],
                delegate: DesktopRowDropDelegate(
                  target: item,
                  state: state,
                  onReorder: { items = $0 }
                )
              )
          }
        }
        .frame(width: 220, height: 120, alignment: .topLeading)
      }
    }

    let state = ReorderState()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(DesktopListProbe(state: state))
    )
    defer {
      renderer.unmount()
      _ = window.close()
    }

    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 320, height: 240))
    renderer.mount()

    // Drag Row 1 onto Row 2 via raw pointer events routed through NativeAPIViewBackend.
    backend.onRawPointer?(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 1.0))
    backend.onRawPointer?(PointerEvent(kind: .move, location: Point(x: 40, y: 60), timestamp: 1.1))

    XCTAssertTrue(renderer.isDragSessionActive)
    XCTAssertEqual(state.order, ["Row 2", "Row 1", "Row 3"])
    let previewID = try XCTUnwrap(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(
      backend.orderedModalOverlayIDs.contains(previewID),
      "Drag preview must mount as an in-window overlay on NativeAPIViewBackend"
    )
    XCTAssertEqual(backend.diagnosticNodeProps(for: previewID)?.hitTesting, false)

    // Release pointer -> performDrop runs and removes the native overlay view.
    backend.onRawPointer?(PointerEvent(kind: .up, location: Point(x: 40, y: 60), timestamp: 1.2))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertNil(state.dragging)
    XCTAssertTrue(state.events.contains("perform:Row 2"))
    XCTAssertFalse(backend.orderedModalOverlayIDs.contains(previewID))

    // Start a second drag and cancel via Escape -> cleans up target and removes overlay.
    state.events.removeAll()
    backend.onRawPointer?(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 2.0))
    backend.onRawPointer?(PointerEvent(kind: .move, location: Point(x: 40, y: 60), timestamp: 2.1))
    XCTAssertTrue(renderer.isDragSessionActive)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .escape)))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertTrue(state.events.contains("exit:Row 1"))
    XCTAssertTrue(backend.orderedModalOverlayIDs.isEmpty)
  }
}
#endif
