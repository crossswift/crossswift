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

  func testVisualParityCoalescingSFSymbolsMasksGlassAndScrollDissolve() {
    MainActor.assumeIsolated {
      struct ParityView: View {
        @State private var canScroll = false
        var body: some View {
          VStack(spacing: 8) {
            // 1. Stroked SF Symbol must not fill interior; filled `.inverse` must fill with EvenOdd.
            HStack(spacing: 4) {
              Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.red)
              Image(systemName: "face.smiling.inverse")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Color.white)
            }

            // 2. Bare Shape (`Capsule()`) must inherit `.foregroundStyle`, never hard-coded `.black`.
            Capsule()
              .frame(width: 14, height: 2)
              .foregroundStyle(Color.red.opacity(0.6))

            // 3. Masked scrim (`CompactBar.scrim`) turns into a filled `.path` with NonZero rule.
            Color.white.opacity(0.55)
              .mask {
                ZStack(alignment: .topLeading) {
                  Capsule().fill(.white).frame(width: 100, height: 40)
                  Circle().fill(.white).frame(width: 40, height: 40).offset(x: 110)
                }
              }
              .frame(width: 200, height: 40)

            // 4. ScrollView with `onScrollGeometryChange` + `GeometryReader` LinearGradient alpha mask
            // (matching Tinycast's `ScrollView { ... }.edgeDissolve()` nested inside `.safeAreaInset`).
            ScrollView {
              Text("Row")
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
              geo.contentSize.height > (geo.containerSize.height - geo.contentInsets.top - geo.contentInsets.bottom)
            } action: { _, new in
              canScroll = new
            }
            .mask(
              GeometryReader { _ in
                LinearGradient(
                  stops: canScroll
                    ? [
                      .init(color: .black.opacity(0), location: 0),
                      .init(color: .black, location: 0.2),
                      .init(color: .black, location: 0.8),
                      .init(color: .black.opacity(0), location: 1),
                    ]
                    : [.init(color: .black, location: 0)],
                  startPoint: .top,
                  endPoint: .bottom
                )
              }
            )
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 56) }
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 52) }
            .frame(width: 300, height: 200)
          }
          .clipShape(RoundedRectangle(cornerRadius: 26).inset(by: 0))
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(ParityView()))
      renderer.resize(to: Size(width: 750, height: 475))
      renderer.mount()

      // Root InsetShape<RoundedRectangle(26)> retains cornerRadius=26 and clipped=true
      let root = backend.liveNodes[backend.rootID!]
      XCTAssertEqual(root?.props.cornerRadius, 26)
      XCTAssertEqual(root?.props.clipped, true)

      let pathNodes = backend.liveNodes.values.filter { $0.kind == .path }
      // Stroked magnifyingglass has borderWidth > 0, borderColor = red, background = nil
      let strokedSym = pathNodes.first {
        $0.props.borderWidth > 0 && ($0.props.borderColor?.red ?? 0) > 0.8
      }
      XCTAssertNotNil(strokedSym, "Stroked SF Symbol must set borderWidth/borderColor")
      XCTAssertNil(strokedSym?.props.background, "Stroked SF Symbol must never set fill background")
      XCTAssertNil(strokedSym?.props.foreground, "Stroked SF Symbol must clear foreground fill fallback")

      // Filled face.smiling.inverse has borderWidth == 0, background = white, pathFillRule == 0 (EvenOdd)
      let filledSym = pathNodes.first {
        $0.props.borderWidth == 0 && ($0.props.background?.red ?? 0) > 0.9 && $0.props.pathFillRule == 0
      }
      XCTAssertNotNil(filledSym, "Filled .inverse SF Symbol must fill with EvenOdd fill rule")

      // Masked scrim has pathFillRule == 1 (NonZero) and non-empty silhouette path
      let scrimPath = pathNodes.first {
        $0.props.borderWidth == 0 && $0.props.pathFillRule == 1 && !$0.props.pathCommands.isEmpty
      }
      XCTAssertNotNil(scrimPath, "Masked Color scrim must coalesce into a NonZero filled .path")

      // Bare Capsule() inherited red@0.6 instead of black
      let capsuleNode = backend.liveNodes.values.first {
        $0.kind == .shape && $0.props.width == 14 && $0.props.height == 2
      }
      XCTAssertNotNil(capsuleNode)
      XCTAssertGreaterThan(capsuleNode?.props.background?.red ?? 0, 0.8)
      XCTAssertEqual(capsuleNode?.props.background?.opacity ?? 0, 0.6, accuracy: 0.02)

      // ScrollView starts with nil alphaMaskGradient (canScroll == false), then updates on geometry change
      guard let scrollID = backend.liveNodes.first(where: { $0.value.kind == .scrollView })?.key else {
        return XCTFail("Expected ScrollView node")
      }
      XCTAssertTrue(backend.liveNodes[scrollID]?.props.hasScrollGeometryHandler ?? false)
      XCTAssertNil(backend.liveNodes[scrollID]?.props.alphaMaskGradient)

      // Simulate native ScrollViewer reporting ExtentHeight=600, ViewportHeight=200
      renderer.dispatchScrollGeometry(
        scrollID,
        offset: Point(x: 0, y: 0),
        contentSize: Size(width: 300, height: 600),
        containerSize: Size(width: 300, height: 200)
      )
      renderer.renderIfNeeded()
      XCTAssertEqual(backend.liveNodes[scrollID]?.props.alphaMaskGradient?.colors.count, 4)
    }
  }

  func testPopoverMenuRowNestedForEachKeyCapsAndSearchAlignment() {
    MainActor.assumeIsolated {
      struct TestChip: View {
        let text: String
        let outline: Bool
        var body: some View {
          let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
          Text(text)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 18)
            .background {
              if outline {
                shape.strokeBorder(Color.gray, lineWidth: 1)
              } else {
                shape.fill(Color.gray)
              }
            }
        }
      }

      struct TestPopover: View {
        @State var query = ""
        let shortcuts = ["↵", "⇧⌘F"]
        var body: some View {
          VStack(spacing: 0) {
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(shortcuts.indices, id: \.self) { idx in
                  Button(action: {}) {
                    HStack(spacing: 8) {
                      Text("Row \(idx)")
                      Spacer(minLength: 6)
                      HStack(spacing: 4) {
                        ForEach(Array(shortcuts[idx].enumerated()), id: \.offset) { _, ch in
                          TestChip(text: String(ch), outline: true)
                        }
                      }
                    }
                    .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32, alignment: .leading)
                  }
                  .buttonStyle(.plain)
                  .id(idx)
                }
              }
            }
            TextField("", text: $query)
              .textFieldStyle(.plain)
              .background(alignment: .leading) {
                if query.isEmpty {
                  Text("Search for actions…")
                }
              }
              .padding(.horizontal, 22)
              .frame(height: 32)
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(TestPopover()))
      renderer.mount()

      // Search placeholder ZStack must preserve `.leading` alignment even after `.frame(height: 32)` folds.
      let placeholderTextID = backend.liveNodes.first { $0.value.props.text == "Search for actions…" }?.key
      XCTAssertNotNil(placeholderTextID)
      let searchZStackEntry = backend.liveNodes.first { id, node in
        node.kind == .zStack && (backend.childrenByParent[id]?.contains(placeholderTextID!) ?? false)
      }
      XCTAssertNotNil(searchZStackEntry)
      XCTAssertEqual(searchZStackEntry?.value.props.horizontalAlignment, .leading)

      // Bind virtual row 1 ("⇧⌘F"): nested ForEach inside HStack must NEVER become a nested VirtualList.
      guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
        return XCTFail("Expected outer VirtualList")
      }
      guard let rowRoot = renderer.bindVirtualRow(listID: listID, slotID: 10, rowIndex: 1) else {
        return XCTFail("Expected bound row root")
      }
      var stack: [NativeNodeID] = [rowRoot]
      var nestedVirtualLists = 0
      var chipTexts: [NativeNodeProps] = []
      while let nid = stack.popLast() {
        guard let node = backend.liveNodes[nid] else { continue }
        if node.kind == .virtualList { nestedVirtualLists += 1 }
        if node.kind == .text && ["⇧", "⌘", "F"].contains(node.props.text) {
          chipTexts.append(node.props)
        }
        stack.append(contentsOf: backend.childrenByParent[nid] ?? [])
      }
      XCTAssertEqual(nestedVirtualLists, 0, "Inner HStack ForEach must not inherit outer LazyVStack virtualization")
      XCTAssertEqual(chipTexts.count, 3, "All three shortcut KeyCapChips must materialize directly inside HStack")
      for props in chipTexts {
        XCTAssertEqual(props.borderWidth, 1.0)
        XCTAssertEqual(props.cornerRadius, 5.0)
        XCTAssertFalse(props.fillWidth, "Outline KeyCapChip must not stretch horizontally")
      }
    }
  }

  func testConcurrentSlotInvalidationDuringFlushIsNotDropped() {
    MainActor.assumeIsolated {
      struct RowView: View {
        let model: NativeEngineTestItemModel
        var body: some View { Text(model.title) }
      }
      struct ListView: View {
        let models: [NativeEngineTestItemModel]
        var body: some View {
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(models.indices, id: \.self) { i in
                RowView(model: models[i])
              }
            }
          }
        }
      }

      final class ReentrantBackend: NativeNodeBackend {
        let inner = FakeNativeBackend()
        var onApply: (([NativeMutation]) -> Void)?
        var onTap: ((NativeNodeID) -> Void)? {
          get { inner.onTap }
          set { inner.onTap = newValue }
        }
        var onHover: ((NativeNodeID, Bool) -> Void)? {
          get { inner.onHover }
          set { inner.onHover = newValue }
        }
        var onTextChanged: ((NativeNodeID, String) -> Void)? {
          get { inner.onTextChanged }
          set { inner.onTextChanged = newValue }
        }
        var onBoolChanged: ((NativeNodeID, Bool) -> Void)? {
          get { inner.onBoolChanged }
          set { inner.onBoolChanged = newValue }
        }
        var onDoubleChanged: ((NativeNodeID, Double) -> Void)? {
          get { inner.onDoubleChanged }
          set { inner.onDoubleChanged = newValue }
        }
        var onIntChanged: ((NativeNodeID, Int) -> Void)? {
          get { inner.onIntChanged }
          set { inner.onIntChanged = newValue }
        }
        var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)? {
          get { inner.onScrollGeometryChanged }
          set { inner.onScrollGeometryChanged = newValue }
        }
        var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)? {
          get { inner.onBindVirtualRow }
          set { inner.onBindVirtualRow = newValue }
        }
        var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)? {
          get { inner.onRecycleVirtualRow }
          set { inner.onRecycleVirtualRow = newValue }
        }
        var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)? {
          get { inner.onTeardownVirtualRow }
          set { inner.onTeardownVirtualRow = newValue }
        }
        var environment: EnvironmentValues { inner.environment }
        func requestRender(_ render: @escaping () -> Void) -> Bool { inner.requestRender(render) }
        func apply(_ mutations: [NativeMutation]) {
          inner.apply(mutations)
          onApply?(mutations)
        }
      }

      let m0 = NativeEngineTestItemModel(id: 0, title: "initial-0")
      let m1 = NativeEngineTestItemModel(id: 1, title: "initial-1")
      let backend = ReentrantBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(ListView(models: [m0, m1])))
      renderer.mount()

      guard let listID = backend.inner.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
        return XCTFail("Expected virtualList")
      }
      let r0 = renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0)
      let r1 = renderer.bindVirtualRow(listID: listID, slotID: 2, rowIndex: 1)
      XCTAssertNotNil(r0)
      XCTAssertNotNil(r1)

      // Mutate m0, and while flushDirtySlots() is actively applying m0's mutation (isRendering == true),
      // mutate m1 synchronously to verify the second slot invalidation is drained instead of stranded.
      var didMutateReentrantly = false
      backend.onApply = { _ in
        if !didMutateReentrantly {
          didMutateReentrantly = true
          XCTAssertTrue(renderer.isRenderingNow)
          m1.title = "loaded-1"
        }
      }
      m0.title = "loaded-0"
      renderer.renderIfNeeded()
      XCTAssertTrue(didMutateReentrantly)
      XCTAssertEqual(backend.inner.liveNodes[r0!]?.props.text, "loaded-0")
      XCTAssertEqual(backend.inner.liveNodes[r1!]?.props.text, "loaded-1")
    }
  }

  func testSettingsSidebarSectionSelectionAndGlassOverlayHitTesting() {
    MainActor.assumeIsolated {
      enum Tab: String, Hashable, Identifiable {
        case general, sync, apps
        var id: String { rawValue }
      }
      struct Sec: Identifiable {
        let id: String
        let tabs: [Tab]
      }
      struct SidebarAndButton: View {
        @State var selected: Tab? = .general
        let sections = [Sec(id: "sec-general", tabs: [.general, .sync]), Sec(id: "sec-launcher", tabs: [.apps])]
        var body: some View {
          VStack(spacing: 8) {
            List(selection: $selected) {
              ForEach(sections) { sec in
                Section(sec.id) {
                  ForEach(sec.tabs) { tab in
                    Label {
                      Text(tab.rawValue)
                    } icon: {
                      Image(systemName: "gear")
                    }
                    .tag(tab)
                  }
                }
              }
            }
            .listStyle(.sidebar)
            .labelStyle(.titleAndIcon)
            Button(action: {}) {
              Text("Menu").frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            Image(systemName: "face.smiling")
              .environment(\.colorScheme, .dark)
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(SidebarAndButton()))
      renderer.resize(to: Size(width: 240, height: 480))
      renderer.mount()

      // Bind the first section virtual row and verify `.tag(Tab.general)` gets selected
      // (accent background) rather than wrapping the whole Section on `sec.id`.
      guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
        return XCTFail("Expected virtualList for Sidebar List")
      }
      let secRoot = renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0)
      XCTAssertNotNil(secRoot)
      XCTAssertNotEqual(
        backend.liveNodes[secRoot!]?.kind, .button,
        "Section container must not be wrapped in a Button by explicitID fallback"
      )
      @MainActor
      func subtreeIDs(from root: NativeNodeID) -> [NativeNodeID] {
        var out: [NativeNodeID] = [root]
        var idx = 0
        while idx < out.count {
          let cur = out[idx]
          idx += 1
          if let kids = backend.childrenByParent[cur] {
            out.append(contentsOf: kids)
          }
        }
        return out
      }
      let secNodes = subtreeIDs(from: secRoot!).compactMap { backend.liveNodes[$0] }
      let selectedSidebarButtons = secNodes.filter {
        $0.kind == .button && $0.props.background == Color.accentColor
      }
      XCTAssertEqual(selectedSidebarButtons.count, 1, "Selected sidebar tab must render an accent highlight button")
      let unselectedSidebarButtons = secNodes.filter {
        $0.kind == .button && $0.props.background != Color.accentColor
      }
      XCTAssertEqual(unselectedSidebarButtons.count, 1, "Unselected sidebar tab must remain clear")

      // Glass effect stroke overlays must never intercept pointer clicks over buttons.
      let blockingOverlays = backend.liveNodes.values.filter {
        $0.kind == .shape && $0.props.borderWidth > 0 && $0.props.hitTesting
      }
      XCTAssertTrue(blockingOverlays.isEmpty, "Glass rim stroke overlays must disable hit testing")

      // Dark-mode `face.smiling` must resolve to the filled `.inverse` path (matching Apple SF Symbols).
      let darkSmiley = backend.liveNodes.values.first {
        $0.kind == .path && $0.props.borderWidth == 0 && $0.props.pathFillRule == 0
      }
      XCTAssertNotNil(darkSmiley, "Dark-mode face.smiling must resolve to a filled EvenOdd path")
    }
  }

  func testEmptyResultsCenteringInsetShapeBorderHierarchicalSymbolAndNavControlGroup() {
    MainActor.assumeIsolated {
      struct ParityFixture: View {
        var body: some View {
          VStack(spacing: 0) {
            ControlGroup {
              Button("Back", systemImage: "chevron.backward") {}
              Button("Forward", systemImage: "chevron.forward") {}
            }
            .controlGroupStyle(.navigation)

            ZStack {
              RoundedRectangle(cornerRadius: 12).strokeBorder(Color.black, lineWidth: 2)
              RoundedRectangle(cornerRadius: 12).inset(by: 2).strokeBorder(Color.white, lineWidth: 1)
            }
            .frame(width: 72, height: 72)

            VStack(spacing: 8) {
              Image(systemName: "magnifyingglass")
                .symbolRenderingMode(.hierarchical)
              Text("Clipboard History is Empty")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(ParityFixture()))
      renderer.resize(to: Size(width: 750, height: 475))
      renderer.mount()

      // EmptyResults `VStack.frame(maxWidth: .infinity, maxHeight: .infinity)` must stay wrapped
      // inside a centered `.container` so WinUI centers it vertically instead of pinning to top.
      let centeredEmptyContainer = backend.liveNodes.values.first {
        $0.kind == .container && $0.props.fillWidth && $0.props.fillHeight
          && $0.props.verticalAlignment == .center
      }
      XCTAssertNotNil(
        centeredEmptyContainer,
        "Intrinsic VStack inside .frame(maxHeight: .infinity) must stay wrapped in a centered container"
      )

      // `shape.inset(by: 2).strokeBorder(...)` must carry a 2pt margin so it renders inside the outer 2pt ring.
      let insetBorderNode = backend.liveNodes.values.first {
        $0.kind == .shape && $0.props.borderWidth == 1 && $0.props.margin == EdgeInsets.all(2)
      }
      XCTAssertNotNil(insetBorderNode, "InsetShape.strokeBorder must inset by 2pt margin")

      // `.symbolRenderingMode(.hierarchical)` must soften symbol opacity below monochrome 1.0.
      let hierarchicalIcon = backend.liveNodes.values.first {
        $0.kind == .path && $0.props.opacity < 0.9
      }
      XCTAssertNotNil(hierarchicalIcon, "Hierarchical SF Symbol should apply softened opacity")

      // Navigation ControlGroup must draw a capsule pill with a center vertical hairline.
      let navHairline = backend.liveNodes.values.first {
        $0.kind == .shape && $0.props.width == 1 && $0.props.height == 14
      }
      XCTAssertNotNil(navHairline, "Navigation ControlGroup should render center divider hairline")
    }
  }
}
