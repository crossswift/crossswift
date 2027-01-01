import XCTest
@testable import CrossSwiftUIRuntime

final class DragAndDropTests: XCTestCase {

  // MARK: - Helpers

  private func makeNSStringItemProvider(_ text: String) -> NSItemProvider {
    #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS) || !CROSS_SWIFTUI_ESSENTIALS
      return NSItemProvider(object: text as NSString)
    #else
      return NSItemProvider(object: text)
    #endif
  }

  private func loadTextSync(from provider: NSItemProvider) -> String? {
    let lock = NSLock()
    var result: String?
    let sema = DispatchSemaphore(value: 0)
    #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
      _ = provider.loadObject(ofClass: NSString.self) { item, _ in
        lock.withLock {
          result = (item as? NSString).map(String.init)
        }
        sema.signal()
      }
      _ = sema.wait(timeout: .now() + 2.0)
    #else
      _ = provider.loadObject(ofClass: String.self) { item, _ in
        lock.withLock {
          result = item
        }
        sema.signal()
      }
      _ = sema.wait(timeout: .now() + 2.0)
    #endif
    return lock.withLock { result }
  }

  @MainActor
  private func subtreeDisablesHitTesting(
    under rootID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> Bool {
    guard backend.liveNodes[rootID]?.props.hitTesting == false else {
      return false
    }
    for child in backend.childrenByParent[rootID] ?? [] {
      if !subtreeDisablesHitTesting(under: child, in: backend) {
        return false
      }
    }
    return true
  }

  @MainActor
  private func subtreeContainsText(
    _ text: String,
    under rootID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> Bool {
    if backend.liveNodes[rootID]?.props.text == text {
      return true
    }
    for child in backend.childrenByParent[rootID] ?? [] {
      if subtreeContainsText(text, under: child, in: backend) {
        return true
      }
    }
    return false
  }

  private func elementContainsText(_ text: String, in element: Element) -> Bool {
    if element.props.text == text { return true }
    return element.children.contains { elementContainsText(text, in: $0) }
  }

  private func findElement(
    withAccessibilityIdentifier id: String,
    in element: Element
  ) -> Element? {
    if element.props.accessibilityIdentifier == id { return element }
    for child in element.children {
      if let found = findElement(withAccessibilityIdentifier: id, in: child) {
        return found
      }
    }
    return nil
  }

  // MARK: - 1. NSItemProvider, UTType & DropInfo unit tests

  func testDropInfoAndNSItemProviderTextPayloadConformance() {
    let provider = makeNSStringItemProvider("service.deepl")
    XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(UTType.text.identifier))
    XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier))
    XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))
    XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(UTType.image.identifier))
    XCTAssertEqual(loadTextSync(from: provider), "service.deepl")

    let info = DropInfo(location: CGPoint(x: 12, y: 24), providers: [provider])
    XCTAssertEqual(info.location, CGPoint(x: 12, y: 24))
    XCTAssertTrue(info.hasItemsConforming(to: [.text]))
    XCTAssertTrue(info.hasItemsConforming(to: [.plainText]))
    XCTAssertTrue(info.hasItemsConforming(to: ["public.text"]))
    XCTAssertFalse(info.hasItemsConforming(to: [.image]))
    XCTAssertEqual(info.itemProviders(for: [.text]).count, 1)
    XCTAssertEqual(info.itemProviders(for: ["public.plain-text"]).count, 1)
    XCTAssertTrue(info.itemProviders(for: [.image]).isEmpty)
    XCTAssertTrue(info.itemProviders(for: [UTType]()).isEmpty)

    let proposal = DropProposal(operation: .move)
    XCTAssertEqual(proposal.operation, .move)
    XCTAssertNotEqual(DropProposal(operation: .copy), DropProposal(operation: .forbidden))
  }

  #if !(os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS))
    func testPortableNSItemProviderURLAndDataRepresentations() {
      let url = URL(fileURLWithPath: "/tmp/sample.txt")
      let fileProvider = NSItemProvider(contentsOf: url)
      XCTAssertNotNil(fileProvider)
      XCTAssertEqual(fileProvider?.fileURL, url)
      XCTAssertTrue(fileProvider?.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) == true)
      XCTAssertTrue(fileProvider?.hasItemConformingToTypeIdentifier(UTType.url.identifier) == true)

      let custom = NSItemProvider()
      custom.registerDataRepresentation(forTypeIdentifier: UTType.json.identifier, visibility: .all) {
        completion in
        completion(Data("{\"ok\":true}".utf8), nil)
        return Progress(totalUnitCount: 1)
      }
      XCTAssertTrue(custom.hasItemConformingToTypeIdentifier(UTType.json.identifier))
      XCTAssertTrue(custom.hasItemConformingToTypeIdentifier(UTType.text.identifier))
      XCTAssertFalse(custom.hasItemConformingToTypeIdentifier(UTType.png.identifier))

      final class DataBox: @unchecked Sendable {
        let lock = NSLock()
        var value: Data?
      }
      let loadedBox = DataBox()
      _ = custom.loadDataRepresentation(forTypeIdentifier: UTType.json.identifier) { data, _ in
        loadedBox.lock.withLock { loadedBox.value = data }
      }
      let loadedJSON = loadedBox.lock.withLock { loadedBox.value }
      XCTAssertEqual(loadedJSON.map { String(decoding: $0, as: UTF8.self) }, "{\"ok\":true}")
    }
  #endif

  // MARK: - 2. NativeRenderer list row drag reorder & preview rendering

  @MainActor
  func testNativeRendererListRowDragReorderAndPreviewOverlay() async throws {
    final class EventLog {
      var order: [String] = ["Alpha", "Beta", "Gamma"]
      var draggingId: String? = nil
      var trace: [String] = []
      var tapCount: Int = 0
    }

    struct RowDropDelegate: DropDelegate {
      let targetId: String
      let log: EventLog
      let onReorder: ([String]) -> Void
      let onClearDragging: () -> Void

      func validateDrop(info: DropInfo) -> Bool {
        guard let dragging = log.draggingId, dragging != targetId else { return false }
        return info.hasItemsConforming(to: [.text])
      }

      func dropEntered(info: DropInfo) {
        log.trace.append("enter:\(targetId)")
        guard let dragging = log.draggingId,
          let fromIdx = log.order.firstIndex(of: dragging),
          let toIdx = log.order.firstIndex(of: targetId),
          fromIdx != toIdx
        else { return }
        let moved = log.order.remove(at: fromIdx)
        log.order.insert(moved, at: toIdx)
        onReorder(log.order)
      }

      func dropUpdated(info: DropInfo) -> DropProposal? {
        log.trace.append("update:\(targetId)")
        return DropProposal(operation: .move)
      }

      func dropExited(info: DropInfo) {
        log.trace.append("exit:\(targetId)")
      }

      func performDrop(info: DropInfo) -> Bool {
        log.trace.append("perform:\(targetId)")
        log.draggingId = nil
        onClearDragging()
        return true
      }
    }

    struct ReorderListView: View {
      let log: EventLog
      let makeProvider: (String) -> NSItemProvider
      @State private var items = ["Alpha", "Beta", "Gamma"]
      @State private var activeDragging: String? = nil

      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(items, id: \.self) { item in
            HStack(spacing: 8) {
              Text("::")
                .frame(width: 24, height: 40)
                .simultaneousGesture(
                  TapGesture().onEnded {
                    log.tapCount += 1
                  }
                )
                .onDrag(
                  {
                    log.draggingId = item
                    activeDragging = item
                    return makeProvider(item)
                  },
                  preview: {
                    Text("Preview: \(item)")
                      .frame(width: 120, height: 32)
                  }
                )
              Text(item)
                .frame(width: 160, height: 40)
            }
            .frame(width: 200, height: 40)
            .onDrop(
              of: [.text],
              delegate: RowDropDelegate(
                targetId: item,
                log: log,
                onReorder: { items = $0 },
                onClearDragging: { activeDragging = nil }
              )
            )
          }
        }
        .frame(width: 200, height: 120, alignment: .topLeading)
      }
    }

    let log = EventLog()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ReorderListView(log: log, makeProvider: makeNSStringItemProvider))
    )
    defer { renderer.unmount() }

    renderer.resize(to: Size(width: 300, height: 240))
    renderer.mount()

    // Clicking the drag handle without moving past threshold should trigger tap, not drag.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 12, y: 20), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 12, y: 21), timestamp: 1.05))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 12, y: 21), timestamp: 1.1))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertNil(log.draggingId)
    XCTAssertEqual(log.tapCount, 1)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)

    // Start dragging "Alpha" handle at (12, 20) down past threshold to (12, 26).
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 12, y: 20), timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 12, y: 26), timestamp: 2.05))
    XCTAssertTrue(renderer.isDragSessionActive)
    XCTAssertEqual(log.draggingId, "Alpha")
    XCTAssertEqual(log.tapCount, 1, "Starting a drag must cancel pending tap")

    // Verify drag preview overlay mounted, non-hit-testable, in-window (popupStyle == 0), and renders preview text.
    let previewID = try XCTUnwrap(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(backend.overlayRootIDs.contains(previewID))
    let previewNode = try XCTUnwrap(backend.liveNodes[previewID])
    XCTAssertFalse(previewNode.props.hitTesting, "Drag preview must never intercept drop hit-testing")
    XCTAssertTrue(
      subtreeDisablesHitTesting(under: previewID, in: backend),
      "All drag preview descendants must have hitTesting disabled"
    )
    XCTAssertEqual(previewNode.props.popupStyle, 0, "Drag preview must render as an in-window overlay")
    XCTAssertTrue(subtreeContainsText("Preview: Alpha", under: previewID, in: backend))
    let initialPreviewFrame = try XCTUnwrap(renderer.activeDragPreviewFrame)

    // Move onto Row "Beta" at y = 60 -> triggers enter:Beta and swaps Alpha <-> Beta.
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 12, y: 60), timestamp: 2.1))
    XCTAssertEqual(log.order, ["Beta", "Alpha", "Gamma"])
    XCTAssertTrue(log.trace.contains("enter:Beta"))
    XCTAssertTrue(log.trace.contains("update:Beta"))
    XCTAssertEqual(renderer.pointerArbiter.activeDropProposal, DropProposal(operation: .move))

    let movedPreviewFrame = try XCTUnwrap(renderer.activeDragPreviewFrame)
    XCTAssertGreaterThan(movedPreviewFrame.minY, initialPreviewFrame.minY)

    // Continue dragging onto Row "Gamma" at y = 100 -> exits Beta, enters Gamma, reorders to [Beta, Gamma, Alpha].
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 12, y: 100), timestamp: 2.2))
    XCTAssertEqual(log.order, ["Beta", "Gamma", "Alpha"])
    XCTAssertTrue(log.trace.contains("exit:Beta"))
    XCTAssertTrue(log.trace.contains("enter:Gamma"))

    // Release pointer -> performDrop runs, draggingId clears, preview overlay unmounts.
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 12, y: 100), timestamp: 2.3))
    XCTAssertTrue(log.trace.contains("perform:Gamma"))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertNil(log.draggingId)
    XCTAssertNil(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty, "Drag preview overlay must unmount cleanly after drop")
  }

  // MARK: - 3. Cancellation & cleanup (pointer cancel, Escape, outside drop, forbidden proposal)

  @MainActor
  func testNativeRendererDragCancelAndCleanupPaths() async throws {
    final class Tracker {
      var events: [String] = []
      var dragPhases: [DragSession.Phase] = []
      var dropPhases: [DropSession.Phase] = []
      var proposal: DropProposal? = DropProposal(operation: .copy)
    }

    struct TrackingDropDelegate: DropDelegate {
      let tracker: Tracker
      func validateDrop(info: DropInfo) -> Bool {
        tracker.events.append("validate")
        return info.hasItemsConforming(to: [.text])
      }
      func dropEntered(info: DropInfo) {
        tracker.events.append("enter")
      }
      func dropUpdated(info: DropInfo) -> DropProposal? {
        tracker.events.append("update")
        return tracker.proposal
      }
      func dropExited(info: DropInfo) {
        tracker.events.append("exit")
      }
      func performDrop(info: DropInfo) -> Bool {
        tracker.events.append("perform")
        return true
      }
    }

    struct CancelTestView: View {
      let tracker: Tracker
      let makeProvider: (String) -> NSItemProvider
      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          Text("Source")
            .frame(width: 120, height: 40)
            .onDrag({ makeProvider("item-1") }, preview: { Text("Dragging Item") })
            .onDragSessionUpdated { tracker.dragPhases.append($0.phase) }
          Text("Target")
            .frame(width: 120, height: 40)
            .onDrop(of: [.text], delegate: TrackingDropDelegate(tracker: tracker))
            .onDropSessionUpdated { tracker.dropPhases.append($0.phase) }
        }
        .frame(width: 240, height: 200, alignment: .topLeading)
      }
    }

    let tracker = Tracker()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(CancelTestView(tracker: tracker, makeProvider: makeNSStringItemProvider))
    )
    defer { renderer.unmount() }

    renderer.resize(to: Size(width: 240, height: 200))
    renderer.mount()

    // Case A: Pointer `.cancel` while hovering target delivers `dropExited`, never `performDrop`.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 60), timestamp: 1.1))
    XCTAssertTrue(renderer.isDragSessionActive)
    XCTAssertNotNil(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(tracker.events.contains("enter"))

    renderer.dispatchPointer(PointerEvent(kind: .cancel, location: Point(x: 40, y: 60), timestamp: 1.2))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertNil(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
    XCTAssertTrue(tracker.events.contains("exit"))
    XCTAssertFalse(tracker.events.contains("perform"))
    XCTAssertEqual(tracker.dragPhases, [.initial, .active, .ended])
    XCTAssertEqual(tracker.dropPhases.last, .ended)

    // Case B: Escape key cancels active drag session and cleans up target + preview.
    tracker.events.removeAll()
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 60), timestamp: 2.1))
    XCTAssertTrue(renderer.isDragSessionActive)
    XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .escape)))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertNil(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
    XCTAssertTrue(tracker.events.contains("exit"))
    XCTAssertFalse(tracker.events.contains("perform"))

    // Case C: Releasing outside any drop target exits target cleanly without performing drop.
    tracker.events.removeAll()
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 3.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 60), timestamp: 3.1))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 160), timestamp: 3.2))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 160), timestamp: 3.3))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
    XCTAssertTrue(tracker.events.contains("exit"))
    XCTAssertFalse(tracker.events.contains("perform"))

    // Case D: DropProposal(.forbidden) rejects drop on release and calls dropExited.
    tracker.events.removeAll()
    tracker.proposal = DropProposal(operation: .forbidden)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 4.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 60), timestamp: 4.1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 60), timestamp: 4.2))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
    XCTAssertTrue(tracker.events.contains("exit"))
    XCTAssertFalse(tracker.events.contains("perform"))
  }

  // MARK: - 4. Closure-based onDrop(of:isTargeted:perform:) & type filtering

  @MainActor
  func testClosureBasedOnDropTargetedBindingAndTypeFiltering() async throws {
    final class Box {
      var targetedHistory: [Bool] = []
      var droppedPayload: String?
      var droppedLocation: CGPoint?
      var imageDropCount = 0
    }

    struct DropZoneView: View {
      let box: Box
      let makeProvider: (String) -> NSItemProvider
      let readText: (NSItemProvider) -> String?
      @State private var isTargeted = false

      var body: some View {
        let targetedBinding = Binding<Bool>(
          get: { isTargeted },
          set: { newValue in
            isTargeted = newValue
            box.targetedHistory.append(newValue)
          }
        )
        return VStack(alignment: .leading, spacing: 0) {
          Text("Drag Me")
            .frame(width: 140, height: 40)
            .onDrag { makeProvider("payload-42") }
          Text(isTargeted ? "Highlighted" : "Idle")
            .frame(width: 140, height: 40)
            .onDrop(of: [.text], isTargeted: targetedBinding) { providers, location in
              box.droppedLocation = location
              if let first = providers.first {
                box.droppedPayload = readText(first)
              }
              return true
            }
          Text("Images Only")
            .frame(width: 140, height: 40)
            .onDrop(of: [.image], isTargeted: nil) { _ in
              box.imageDropCount += 1
              return true
            }
        }
        .frame(width: 200, height: 160, alignment: .topLeading)
      }
    }

    let box = Box()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        DropZoneView(box: box, makeProvider: makeNSStringItemProvider, readText: loadTextSync)
      )
    )
    defer { renderer.unmount() }

    renderer.resize(to: Size(width: 200, height: 160))
    renderer.mount()

    // Drag over image-only drop zone (y = 100) -> must NOT match text payload.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 50, y: 100), timestamp: 1.1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 50, y: 100), timestamp: 1.2))
    XCTAssertEqual(box.imageDropCount, 0)
    XCTAssertNil(box.droppedPayload)

    // Drag into text drop zone (y = 60), exit to empty space (y = 140), re-enter at (70, 65), and drop.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 50, y: 20), timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 50, y: 60), timestamp: 2.1))
    XCTAssertEqual(box.targetedHistory, [true])
    // Default single-argument `.onDrag(_:)` should still render a preview overlay of the source view.
    let defaultPreviewID = try XCTUnwrap(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(subtreeContainsText("Drag Me", under: defaultPreviewID, in: backend))

    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 50, y: 140), timestamp: 2.2))
    XCTAssertEqual(box.targetedHistory, [true, false])

    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 70, y: 65), timestamp: 2.3))
    XCTAssertEqual(box.targetedHistory, [true, false, true])

    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 70, y: 65), timestamp: 2.4))
    XCTAssertEqual(box.targetedHistory, [true, false, true, false])
    XCTAssertEqual(box.droppedPayload, "payload-42")
    let loc = try XCTUnwrap(box.droppedLocation)
    XCTAssertEqual(loc.x, 70, accuracy: 0.5)
    XCTAssertEqual(loc.y, 25, accuracy: 0.5, "DropInfo.location must be local to the drop target view")
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
  }

  // MARK: - 5. Renderer & WebBackend input path (legacy input + preview overlay + Escape/cancel)

  @MainActor
  func testRendererInputDragDropReorderPreviewAndEscapeCancel() async throws {
    final class StateBox {
      var order = ["First", "Second"]
      var dragging: String?
      var exitedTargets: [String] = []
      var performedTargets: [String] = []
    }

    struct WebReorderDelegate: DropDelegate {
      let target: String
      let box: StateBox
      let onReorder: ([String]) -> Void

      func validateDrop(info: DropInfo) -> Bool {
        guard let d = box.dragging, d != target else { return false }
        return info.hasItemsConforming(to: [.text])
      }
      func dropEntered(info: DropInfo) {
        guard let d = box.dragging,
          let from = box.order.firstIndex(of: d),
          let to = box.order.firstIndex(of: target),
          from != to
        else { return }
        let item = box.order.remove(at: from)
        box.order.insert(item, at: to)
        onReorder(box.order)
      }
      func dropExited(info: DropInfo) {
        box.exitedTargets.append(target)
      }
      func performDrop(info: DropInfo) -> Bool {
        box.performedTargets.append(target)
        box.dragging = nil
        return true
      }
    }

    struct WebListView: View {
      let box: StateBox
      let makeProvider: (String) -> NSItemProvider
      @State private var rows = ["First", "Second"]

      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(rows, id: \.self) { row in
            Text(row)
              .frame(width: 160, height: 40)
              .onDrag(
                {
                  box.dragging = row
                  return makeProvider(row)
                },
                preview: {
                  Text("Ghost \(row)")
                    .frame(width: 100, height: 28)
                }
              )
              .onDrop(
                of: [.text],
                delegate: WebReorderDelegate(
                  target: row,
                  box: box,
                  onReorder: { rows = $0 }
                )
              )
          }
        }
        .frame(width: 160, height: 80, alignment: .topLeading)
      }
    }

    let box = StateBox()
    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(WebListView(box: box, makeProvider: makeNSStringItemProvider)),
      size: Size(width: 240, height: 160)
    )
    defer { renderer.unmount() }
    renderer.mount()

    // Drive through Renderer.input(...) just like WebBackend does.
    renderer.input(event: 2, point: CGPoint(x: 40, y: 20))
    renderer.input(event: 1, point: CGPoint(x: 40, y: 28))
    XCTAssertTrue(renderer.isDragSessionActive)
    let treeDuringDrag = try XCTUnwrap(renderer.tree)
    let previewEl = try XCTUnwrap(
      findElement(withAccessibilityIdentifier: "CrossSwiftUI.DragPreview", in: treeDuringDrag)
    )
    XCTAssertFalse(previewEl.props.hitTesting)
    XCTAssertTrue(elementContainsText("Ghost First", in: previewEl))

    // Move onto "Second" row at y = 60 -> reorders immediately.
    renderer.input(event: 1, point: CGPoint(x: 40, y: 60))
    XCTAssertEqual(box.order, ["Second", "First"])

    // Release -> performs drop and removes preview element.
    renderer.input(event: 3, point: CGPoint(x: 40, y: 60))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertEqual(box.performedTargets, ["Second"])
    let treeAfterDrop = try XCTUnwrap(renderer.tree)
    XCTAssertNil(findElement(withAccessibilityIdentifier: "CrossSwiftUI.DragPreview", in: treeAfterDrop))

    // Start a second drag and cancel with Escape key (value == 27).
    renderer.input(event: 2, point: CGPoint(x: 40, y: 20))
    renderer.input(event: 1, point: CGPoint(x: 40, y: 60))
    XCTAssertTrue(renderer.isDragSessionActive)
    XCTAssertTrue(renderer.input(event: 6, value: 27))
    XCTAssertFalse(renderer.isDragSessionActive)
    XCTAssertFalse(box.exitedTargets.isEmpty)
    let treeAfterEscape = try XCTUnwrap(renderer.tree)
    XCTAssertNil(findElement(withAccessibilityIdentifier: "CrossSwiftUI.DragPreview", in: treeAfterEscape))

    // Start a third drag and cancel via cancelPointer() (e.g. window blur / pointercancel).
    renderer.input(event: 2, point: CGPoint(x: 40, y: 20))
    renderer.input(event: 1, point: CGPoint(x: 40, y: 30))
    XCTAssertTrue(renderer.isDragSessionActive)
    renderer.cancelPointer()
    XCTAssertFalse(renderer.isDragSessionActive)
    let treeAfterCancel = try XCTUnwrap(renderer.tree)
    XCTAssertNil(findElement(withAccessibilityIdentifier: "CrossSwiftUI.DragPreview", in: treeAfterCancel))
  }

  // MARK: - 6. Preview environment inheritance & child DragGesture priority

  @MainActor
  func testDragPreviewInheritsEnvironmentAndInnerDragGestureWinsOverOuterOnDrag() async throws {
    final class Capture {
      var previewScheme: ColorScheme?
      var childDragCount = 0
      var outerDragStarted = false
    }

    struct EnvPreview: View {
      @Environment(\.colorScheme) var scheme
      let capture: Capture
      var body: some View {
        let _ = { capture.previewScheme = scheme }()
        return Text("Scheme: \(scheme == .dark ? "dark" : "light")")
          .frame(width: 120, height: 30)
      }
    }

    struct CoexistenceView: View {
      let capture: Capture
      let makeProvider: (String) -> NSItemProvider
      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          Text("Dark Source")
            .frame(width: 160, height: 40)
            .onDrag(
              { makeProvider("dark") },
              preview: { EnvPreview(capture: capture) }
            )
            .environment(\.colorScheme, .dark)

          VStack(alignment: .leading, spacing: 0) {
            Text("Inner DragGesture")
              .frame(width: 160, height: 40)
              .gesture(
                DragGesture(minimumDistance: 2).onChanged { _ in
                  capture.childDragCount += 1
                }
              )
          }
          .frame(width: 160, height: 40)
          .onDrag {
            capture.outerDragStarted = true
            return makeProvider("outer")
          }
        }
        .frame(width: 200, height: 120, alignment: .topLeading)
      }
    }

    let capture = Capture()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(CoexistenceView(capture: capture, makeProvider: makeNSStringItemProvider))
    )
    defer { renderer.unmount() }

    renderer.resize(to: Size(width: 200, height: 120))
    renderer.mount()

    // Drag "Dark Source" -> preview inherits `.dark` from ancestor environment.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 20), timestamp: 1.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 30), timestamp: 1.1))
    XCTAssertTrue(renderer.isDragSessionActive)
    XCTAssertEqual(capture.previewScheme, .dark)
    let previewID = try XCTUnwrap(renderer.activeDragPreviewNodeID)
    XCTAssertTrue(subtreeContainsText("Scheme: dark", under: previewID, in: backend))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 30), timestamp: 1.2))
    XCTAssertFalse(renderer.isDragSessionActive)

    // Drag inside child with DragGesture -> inner DragGesture wins over outer .onDrag.
    renderer.dispatchPointer(PointerEvent(kind: .down, location: Point(x: 40, y: 60), timestamp: 2.0))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 40, y: 72), timestamp: 2.1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: Point(x: 40, y: 72), timestamp: 2.2))
    XCTAssertGreaterThan(capture.childDragCount, 0)
    XCTAssertFalse(capture.outerDragStarted)
    XCTAssertFalse(renderer.isDragSessionActive)
  }
}
