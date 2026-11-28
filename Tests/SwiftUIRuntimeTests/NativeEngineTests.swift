import Foundation
import Observation
import XCTest

@testable import SwiftUIRuntime

@Observable
private final class NativeEngineTestItemModel {
  let id: Int
  var title: String
  init(id: Int, title: String) {
    self.id = id
    self.title = title
  }
}

final class NativeEngineTests: XCTestCase {
  func testModifierCoalescingFoldsSingleChildWrappers() {
    MainActor.assumeIsolated {
    var tapped = false
    struct CardView: View {
      let onTap: () -> Void
      var body: some View {
        Text("Hello")
          .padding(12)
          .background(Color.blue)
          .cornerRadius(8)
          .opacity(0.9)
          .onTapGesture(perform: onTap)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(CardView { tapped = true }))
    renderer.mount()

    XCTAssertEqual(renderer.liveNodeCount, 1, "Modifier chain should collapse into a single native Text node")
    guard let rootID = backend.rootID, let root = backend.liveNodes[rootID] else {
      return XCTFail("Expected mounted root node")
    }
    XCTAssertEqual(root.kind, .text)
    XCTAssertEqual(root.props.text, "Hello")
    XCTAssertEqual(root.props.padding, EdgeInsets.all(12))
    XCTAssertEqual(root.props.background, Color.blue)
    XCTAssertEqual(root.props.cornerRadius, 8)
    XCTAssertEqual(root.props.opacity, 0.9, accuracy: 0.0001)
    XCTAssertTrue(root.props.hasTapAction)

    backend.simulateTap(rootID)
    XCTAssertTrue(tapped)
    }
  }

  func testStateUpdateEmitsMinimalFieldDeltaWithoutRecreatingNodes() {
    MainActor.assumeIsolated {
    struct CounterView: View {
      @State private var count = 0
      var body: some View {
        VStack(spacing: 8) {
          Text("Count: \(count)")
          Button("Increment") {
            count += 1
          }
        }
        .padding(16)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(CounterView()))
    renderer.mount()

    let initialCount = renderer.liveNodeCount
    XCTAssertEqual(initialCount, 3, "VStack + Text + Button should mount with zero padding wrapper")

    guard let buttonID = backend.liveNodes.first(where: { $0.value.kind == .button })?.key,
      let textID = backend.liveNodes.first(where: { $0.value.kind == .text })?.key
    else {
      return XCTFail("Missing button or text node")
    }

    backend.resetHistory()
    backend.simulateTap(buttonID)

    XCTAssertEqual(renderer.lastStats.createdCount, 0)
    XCTAssertEqual(renderer.lastStats.removedCount, 0)
    XCTAssertEqual(renderer.lastStats.updatedCount, 1)
    XCTAssertEqual(backend.allMutations.count, 1)

    guard case .updateProps(let id, let changed, let props) = backend.allMutations[0] else {
      return XCTFail("Expected single updateProps mutation, got \(backend.allMutations)")
    }
    XCTAssertEqual(id, textID)
    XCTAssertEqual(changed, [.text])
    XCTAssertEqual(props.text, "Count: 1")
    }
  }

  func testTenThousandRowVirtualListMountsInConstantTimeAndReusesRecycledSlots() {
    MainActor.assumeIsolated {
    var evaluatedRows: [Int] = []

    struct BigListView: View {
      let onEval: (Int) -> Void
      var body: some View {
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(0..<10_000, id: \.self) { index in
              RowView(index: index, onEval: onEval)
            }
          }
        }
      }
    }

    struct RowView: View {
      let index: Int
      let onEval: (Int) -> Void
      var body: some View {
        let _ = onEval(index)
        return HStack(spacing: 8) {
          Text("Row #\(index)")
          Spacer()
          Text("Detail \(index)")
        }
        .padding(8)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(BigListView { evaluatedRows.append($0) }))
    renderer.mount()

    // Initial mount evaluates ZERO rows — native ItemsRepeater/GtkListView pulls visible rows on demand.
    XCTAssertTrue(evaluatedRows.isEmpty, "Initial mount must not eagerly evaluate 10,000 rows")
    XCTAssertEqual(renderer.liveNodeCount, 2, "Only ScrollView + VirtualList should exist before rows bind")

    guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key,
      let listNode = backend.liveNodes[listID]
    else {
      return XCTFail("Expected virtualList node")
    }
    XCTAssertEqual(listNode.props.virtualListCount, 10_000)
    XCTAssertEqual(listNode.props.virtualListAxis, .vertical)
    XCTAssertEqual(listNode.props.virtualListSpacing, 4)

    // Bind slot #1 to row 0 (initial creation of 1 recycled row subtree: HStack + Text + Spacer + Text = 4 nodes).
    backend.resetHistory()
    let slot1Root = backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 0)
    XCTAssertNotNil(slot1Root)
    XCTAssertEqual(evaluatedRows, [0])
    XCTAssertEqual(renderer.lastStats.createdCount, 4)
    XCTAssertEqual(renderer.lastStats.reusedSlotBinds, 0)

    // Recycle slot #1 and rebind it to row 5000: ZERO node creations, ZERO removals, ONLY text updates!
    backend.simulateRecycleRow(listID: listID, slotID: 1)
    backend.resetHistory()
    let reboundRoot = backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 5_000)

    XCTAssertEqual(reboundRoot, slot1Root, "Recycled slot must keep the exact same native root handle")
    XCTAssertEqual(evaluatedRows, [0, 5_000])
    XCTAssertEqual(renderer.lastStats.createdCount, 0, "Recycling a row must not create new native controls")
    XCTAssertEqual(renderer.lastStats.removedCount, 0, "Recycling a row must not destroy native controls")
    XCTAssertEqual(renderer.lastStats.reusedSlotBinds, 1)
    XCTAssertEqual(backend.allMutations.count, 2, "Only the 2 Text nodes inside the row should update")
    for mutation in backend.allMutations {
      guard case .updateProps(_, let changed, _) = mutation else {
        return XCTFail("Expected only updateProps mutations on recycle, got \(mutation)")
      }
      XCTAssertEqual(changed, [.text])
    }

    // Bind across 200 simulated scroll steps on slot #1 and confirm live node count stays constant.
    let steadyNodeCount = renderer.liveNodeCount
    for row in 5_001..<5_200 {
      backend.simulateRecycleRow(listID: listID, slotID: 1)
      let reused = backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: row)
      XCTAssertEqual(reused, slot1Root)
      XCTAssertEqual(renderer.lastStats.createdCount, 0)
    }
    XCTAssertEqual(renderer.liveNodeCount, steadyNodeCount)

    // Teardown removes the slot cleanly.
    backend.simulateTeardownRow(listID: listID, slotID: 1)
    XCTAssertEqual(renderer.liveNodeCount, 2)
    }
  }

  func testObservableMutationInsideSingleVirtualRowRebindsOnlyThatSlot() async {
    await runObservableSlotTest()
  }

  @MainActor
  private func runObservableSlotTest() async {
    let items = (0..<500).map { NativeEngineTestItemModel(id: $0, title: "Item \($0)") }
    var rootEvalCount = 0
    var rowEvalCounts: [Int: Int] = [:]

    struct ObservableListView: View {
      let items: [NativeEngineTestItemModel]
      let onRootEval: () -> Void
      let onRowEval: (Int) -> Void
      var body: some View {
        let _ = onRootEval()
        return ScrollView {
          LazyVStack {
            ForEach(items, id: \.id) { item in
              ObservableRow(item: item, onEval: onRowEval)
            }
          }
        }
      }
    }

    struct ObservableRow: View {
      let item: NativeEngineTestItemModel
      let onEval: (Int) -> Void
      var body: some View {
        let _ = onEval(item.id)
        return Text(item.title)
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        ObservableListView(
          items: items,
          onRootEval: { rootEvalCount += 1 },
          onRowEval: { rowEvalCounts[$0, default: 0] += 1 }
        )
      )
    )
    renderer.mount()
    XCTAssertEqual(rootEvalCount, 1)

    guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
      return XCTFail("Missing virtualList")
    }

    let slot10 = backend.simulateBindRow(listID: listID, slotID: 10, rowIndex: 10)
    let slot20 = backend.simulateBindRow(listID: listID, slotID: 20, rowIndex: 20)
    XCTAssertNotNil(slot10)
    XCTAssertNotNil(slot20)
    XCTAssertEqual(rowEvalCounts[10], 1)
    XCTAssertEqual(rowEvalCounts[20], 1)

    backend.resetHistory()
    items[10].title = "Updated 10"
    await Task.yield()
    renderer.renderIfNeeded()

    // Root and slot 20 must NOT re-evaluate; ONLY slot 10 updates its Text!
    XCTAssertEqual(rootEvalCount, 1, "Row-local @Observable change must not re-evaluate root")
    XCTAssertEqual(rowEvalCounts[10], 2)
    XCTAssertEqual(rowEvalCounts[20], 1, "Unrelated visible row must not re-evaluate")
    XCTAssertEqual(backend.liveNodes[slot10!]?.props.text, "Updated 10")
  }

  func testPlainListAutomaticallyUsesNativeVirtualList() {
    MainActor.assumeIsolated {
    var evaluated = 0
    struct PlainListView: View {
      let onEval: () -> Void
      var body: some View {
        List {
          ForEach(0..<10_000, id: \.self) { index in
            PlainListRow(index: index, onEval: onEval)
          }
        }
      }
    }
    struct PlainListRow: View {
      let index: Int
      let onEval: () -> Void
      var body: some View {
        let _ = onEval()
        return Text("List item \(index)")
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(PlainListView { evaluated += 1 }))
    renderer.mount()

    XCTAssertEqual(evaluated, 0, "List(0..<10_000) must not eagerly evaluate rows under native virtualization")
    guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
      return XCTFail("Expected List to emit a .virtualList node")
    }
    XCTAssertEqual(backend.liveNodes[listID]?.props.virtualListCount, 10_000)
    let bound = backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 9_999)
    XCTAssertNotNil(bound)
    XCTAssertEqual(evaluated, 1)
    XCTAssertEqual(backend.liveNodes[bound!]?.props.text, "List item 9999")
    }
  }

  func testSemanticControlsGradientPathAndSelectableVirtualList() {
    MainActor.assumeIsolated {
    struct ControlsAndGraphicsView: View {
      @State private var isOn = false
      @State private var level = 0.5
      @State private var choice = 0
      @State private var selectedRow: Int? = 2

      var body: some View {
        VStack(spacing: 8) {
          Toggle("Dark Mode", isOn: $isOn)
          Slider(value: $level, in: 0...1)
          ProgressView()
          Picker("Theme", selection: $choice) {
            Text("Light").tag(0)
            Text("Dark").tag(1)
          }
          LinearGradient(colors: [.red, .blue], startPoint: .leading, endPoint: .trailing)
            .frame(width: 120, height: 24)
          Canvas { ctx, _ in
            var p = Path()
            p.move(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: 20, y: 20))
            p.addLine(to: CGPoint(x: 0, y: 20))
            p.closeSubpath()
            ctx.fill(p, with: .color(.green))
          }
          .frame(width: 24, height: 24)
          List(selection: $selectedRow) {
            ForEach(0..<10_000, id: \.self) { i in
              Text("Selectable \(i)").tag(i)
            }
          }
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(ControlsAndGraphicsView()))
    renderer.mount()

    let toggleID = backend.liveNodes.first(where: { $0.value.kind == .toggle })?.key
    let sliderID = backend.liveNodes.first(where: { $0.value.kind == .slider })?.key
    let progressID = backend.liveNodes.first(where: { $0.value.kind == .progress })?.key
    let pickerID = backend.liveNodes.first(where: { $0.value.kind == .picker })?.key
    let gradientID = backend.liveNodes.first(where: { $0.value.kind == .gradient })?.key
    let pathID = backend.liveNodes.first(where: { $0.value.kind == .path })?.key
    let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key

    XCTAssertNotNil(toggleID, "Toggle should map to native .toggle")
    XCTAssertNotNil(sliderID, "Slider should map to native .slider")
    XCTAssertNotNil(progressID, "ProgressView should map to native .progress")
    XCTAssertNotNil(pickerID, "Picker should map to native .picker")
    XCTAssertNotNil(gradientID, "LinearGradient should map to native .gradient")
    XCTAssertNotNil(pathID, "Path should map to native .path")
    XCTAssertNotNil(listID, "Selectable List(selection:) should map to .virtualList")

    XCTAssertEqual(backend.liveNodes[pickerID!]?.props.pickerItems, ["Light", "Dark"])
    XCTAssertEqual(backend.liveNodes[pickerID!]?.props.selectedIndex, 0)
    XCTAssertEqual(backend.liveNodes[progressID!]?.props.isIndeterminate, true)
    XCTAssertEqual(backend.liveNodes[gradientID!]?.props.gradient?.colors.count, 2)
    XCTAssertFalse(backend.liveNodes[pathID!]?.props.pathCommands.isEmpty ?? true)
    XCTAssertEqual(backend.liveNodes[listID!]?.props.virtualListCount, 10_000)

    // Interactive Picker selection update emits minimal delta
    backend.resetHistory()
    backend.simulateInt(pickerID!, 1)
    XCTAssertEqual(backend.liveNodes[pickerID!]?.props.selectedIndex, 1)

    // Bind row 2 (selected) and row 3 (unselected) in selectable virtual list
    let row2 = backend.simulateBindRow(listID: listID!, slotID: 1, rowIndex: 2)
    let row3 = backend.simulateBindRow(listID: listID!, slotID: 2, rowIndex: 3)
    XCTAssertNotNil(row2)
    XCTAssertNotNil(row3)
    XCTAssertEqual(backend.liveNodes[row2!]?.kind, .button)
    XCTAssertGreaterThan(backend.liveNodes[row2!]?.props.background?.opacity ?? 0, 0.01)
    XCTAssertEqual(backend.liveNodes[row3!]?.props.background?.opacity ?? 0, 0, accuracy: 0.001)

    // Tapping row 3 selects row 3 and rebinds visible slots in place
    backend.simulateTap(row3!)
    XCTAssertGreaterThan(backend.liveNodes[row3!]?.props.background?.opacity ?? 0, 0.01)
    XCTAssertEqual(backend.liveNodes[row2!]?.props.background?.opacity ?? 0, 0, accuracy: 0.001)
    }
  }

  func testGalleryPatternsStaticSidebarSFSymbolAndStrokeOverlay() {
    MainActor.assumeIsolated {
    struct MiniGalleryView: View {
      @State private var selection: String? = "buttons"
      var body: some View {
        NavigationSplitView {
          List(selection: $selection) {
            Section("Controls") {
              HStack(spacing: 8) {
                Image(systemName: "capsule")
                  .foregroundStyle(Color.blue)
                  .frame(width: 16, height: 16)
                Text("Buttons")
              }
              .tag("buttons")
              Text("Toggles").tag("toggles")
            }
          }
        } detail: {
          VStack(alignment: .leading, spacing: 8) {
            Text("Selected: \(selection ?? "none")")
          }
          .padding(16)
          .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
          .overlay {
            RoundedRectangle(cornerRadius: 12)
              .strokeBorder(Color.gray.opacity(0.25), lineWidth: 1)
          }
        }
      }
    }

    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(MiniGalleryView()))
    renderer.mount()

    // SF Symbol resolves directly to a vector `.path` node with non-empty geometry
    let symbolNode = backend.liveNodes.values.first { $0.kind == .path }
    XCTAssertNotNil(symbolNode, "Image(systemName:) should resolve to native vector .path")
    XCTAssertFalse(symbolNode?.props.pathCommands.isEmpty ?? true)

    // Static Section rows inside List(selection:) become clickable styled buttons
    let rowButtons = backend.liveNodes.filter { $0.value.kind == .button }
    XCTAssertEqual(rowButtons.count, 2, "Static List(selection:) rows should be selectable buttons")

    // Clicking the second sidebar row ("toggles") updates detail view text
    let liveNodesSnapshot = backend.liveNodes
    let childrenSnapshot = backend.childrenByParent
    let togglesButton = rowButtons.first { id, _ in
      func containsText(_ nid: NativeNodeID, _ target: String) -> Bool {
        if liveNodesSnapshot[nid]?.props.text == target { return true }
        return (childrenSnapshot[nid] ?? []).contains { containsText($0, target) }
      }
      return containsText(id, "Toggles")
    }?.key
    XCTAssertNotNil(togglesButton)
    backend.simulateTap(togglesButton!)

    let hasUpdatedDetail = backend.liveNodes.values.contains { $0.props.text == "Selected: toggles" }
    XCTAssertTrue(hasUpdatedDetail, "Tapping static sidebar row must update detail view")
    }
  }
}
