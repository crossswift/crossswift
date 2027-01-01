import Foundation
import Observation
import XCTest

@testable import CrossSwiftUIRuntime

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
  @MainActor
  private func absFrame(_ id: NativeNodeID, in backend: FakeNativeBackend) -> Rect? {
    guard let local = backend.nodeFrames[id] else { return nil }
    var origin = local.origin
    var current = id
    var guardDepth = 0
    while guardDepth < 256,
      let parentID = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key,
      let parentFrame = backend.nodeFrames[parentID]
    {
      origin.x += parentFrame.origin.x
      origin.y += parentFrame.origin.y
      current = parentID
      guardDepth += 1
    }
    return Rect(origin: origin, size: local.size)

  }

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
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(VStack { CardView { tapped = true } })
    )
    renderer.resize(to: Size(width: 240, height: 120))
    renderer.mount()

    guard let textID = backend.liveNodes.first(where: { $0.value.kind == .text })?.key,
      let textNode = backend.liveNodes[textID]
    else {
      return XCTFail("Expected mounted text node")
    }
    XCTAssertEqual(textNode.props.text, "Hello")
    let styledCard = backend.liveNodes.first {
      $0.value.props.cornerRadius == 8 && $0.value.props.hasTapAction
    }
    XCTAssertNotNil(styledCard, "Card chrome and tap handler must mount cleanly")
    XCTAssertEqual(styledCard?.value.props.opacity ?? 0, 0.9, accuracy: 0.0001)
    let bgShape = backend.liveNodes.first { $0.value.props.background == Color.blue }
    XCTAssertNotNil(bgShape, "Background fill must be emitted")
    if let bgID = bgShape?.key,
      let bgFrame = absFrame(bgID, in: backend),
      let textFrame = absFrame(textID, in: backend)
    {
      XCTAssertEqual(textFrame.minX - bgFrame.minX, 12, accuracy: 0.5)
      XCTAssertEqual(textFrame.minY - bgFrame.minY, 12, accuracy: 0.5)
      XCTAssertEqual(bgFrame.width - textFrame.width, 24, accuracy: 0.5)
      XCTAssertEqual(bgFrame.height - textFrame.height, 24, accuracy: 0.5)
    }

    if let cardID = styledCard?.key {
      backend.simulateTap(cardID)
    }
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

    // Bind slot #1 to row 0 (slot root `.container` + 2 `.text` children; Spacer flattened).
    backend.resetHistory()
    let slot1Root = backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 0)
    XCTAssertNotNil(slot1Root)
    XCTAssertEqual(evaluatedRows, [0])
    XCTAssertEqual(renderer.lastStats.createdCount, 3)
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
    let slot10Text = (backend.childrenByParent[slot10!] ?? [slot10!]).compactMap {
      backend.liveNodes[$0]
    }.first(where: { $0.kind == .text })?.props.text
    XCTAssertEqual(slot10Text, "Updated 10")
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
    let boundText = (backend.childrenByParent[bound!] ?? [bound!]).compactMap {
      backend.liveNodes[$0]
    }.first(where: { $0.kind == .text })?.props.text
    XCTAssertEqual(boundText, "List item 9999")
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

      // Bare Capsule() inherited red@0.6 instead of black and has exact 14x2 frame
      let capsuleEntry = backend.liveNodes.first { id, node in
        guard node.kind == .shape, let f = backend.nodeFrames[id] else { return false }
        return abs(f.width - 14) < 0.5 && abs(f.height - 2) < 0.5
      }
      XCTAssertNotNil(capsuleEntry)
      XCTAssertGreaterThan(capsuleEntry?.value.props.background?.red ?? 0, 0.8)
      XCTAssertEqual(capsuleEntry?.value.props.background?.opacity ?? 0, 0.6, accuracy: 0.02)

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

      // Search placeholder sits leading-aligned with the TextField inside the horizontal padding.
      let placeholderTextID = backend.liveNodes.first { $0.value.props.text == "Search for actions…" }?.key
      let textFieldID = backend.liveNodes.first { $0.value.kind == .textField }?.key
      XCTAssertNotNil(placeholderTextID)
      XCTAssertNotNil(textFieldID)
      if let phID = placeholderTextID, let tfID = textFieldID,
        let phFrame = absFrame(phID, in: backend),
        let tfFrame = absFrame(tfID, in: backend)
      {
        XCTAssertEqual(phFrame.minX, tfFrame.minX, accuracy: 1.0, "Search placeholder must be leading-aligned")
      }

      // Bind virtual row 1 ("⇧⌘F"): nested ForEach inside HStack must NEVER become a nested VirtualList.
      guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
        return XCTFail("Expected outer VirtualList")
      }
      guard let rowRoot = renderer.bindVirtualRow(listID: listID, slotID: 10, rowIndex: 1) else {
        return XCTFail("Expected bound row root")
      }
      var stack: [NativeNodeID] = [rowRoot]
      var nestedVirtualLists = 0
      var chipIDs: [NativeNodeID] = []
      var chipBorders = 0
      while let nid = stack.popLast() {
        guard let node = backend.liveNodes[nid] else { continue }
        if node.kind == .virtualList { nestedVirtualLists += 1 }
        if node.kind == .text && ["⇧", "⌘", "F"].contains(node.props.text) {
          chipIDs.append(nid)
        }
        if node.props.borderWidth == 1.0 && node.props.cornerRadius == 5.0 {
          chipBorders += 1
        }
        stack.append(contentsOf: backend.childrenByParent[nid] ?? [])
      }
      XCTAssertEqual(nestedVirtualLists, 0, "Inner HStack ForEach must not inherit outer LazyVStack virtualization")
      XCTAssertEqual(chipIDs.count, 3, "All three shortcut KeyCapChips must materialize directly inside HStack")
      XCTAssertGreaterThanOrEqual(chipBorders, 3, "Outline KeyCapChips must draw 1pt rounded borders")
      for cid in chipIDs {
        if let f = backend.nodeFrames[cid] {
          XCTAssertLessThan(f.width, 40, "Outline KeyCapChip must keep compact width")
        }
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
      let r0Text = (backend.inner.childrenByParent[r0!] ?? [r0!]).compactMap {
        backend.inner.liveNodes[$0]
      }.first(where: { $0.kind == .text })?.props.text
      let r1Text = (backend.inner.childrenByParent[r1!] ?? [r1!]).compactMap {
        backend.inner.liveNodes[$0]
      }.first(where: { $0.kind == .text })?.props.text
      XCTAssertEqual(r0Text, "loaded-0")
      XCTAssertEqual(r1Text, "loaded-1")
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

      // EmptyResults `VStack.frame(maxWidth: .infinity, maxHeight: .infinity)` is centered vertically.
      guard let emptyTextID = backend.liveNodes.first(where: { $0.value.props.text == "Clipboard History is Empty" })?.key,
        let emptyFrame = absFrame(emptyTextID, in: backend)
      else {
        return XCTFail("Expected Clipboard History is Empty text")
      }
      XCTAssertGreaterThan(emptyFrame.minY, 150, "Empty state inside .frame(maxHeight: .infinity) must center vertically")
      XCTAssertGreaterThan(emptyFrame.minX, 100, "Empty state inside .frame(maxWidth: .infinity) must center horizontally")

      // `shape.inset(by: 2).strokeBorder(...)` has 2pt smaller frame inset inside the outer 72x72 ring.
      let insetBorderEntry = backend.liveNodes.first { id, node in
        guard node.kind == .shape && node.props.borderWidth == 1,
          let f = backend.nodeFrames[id]
        else { return false }
        return abs(f.width - 68) < 1.0 && abs(f.height - 68) < 1.0
      }
      XCTAssertNotNil(insetBorderEntry, "InsetShape.strokeBorder must inset frame by 2pt on each side")

      // `.symbolRenderingMode(.hierarchical)` must soften symbol opacity below monochrome 1.0.
      let hierarchicalIcon = backend.liveNodes.values.first {
        $0.kind == .path && $0.props.opacity < 0.9
      }
      XCTAssertNotNil(hierarchicalIcon, "Hierarchical SF Symbol should apply softened opacity")

      // Navigation ControlGroup must draw a center vertical hairline (1x14).
      let navHairline = backend.liveNodes.first { id, node in
        guard node.kind == .shape, let f = backend.nodeFrames[id] else { return false }
        return abs(f.width - 1) < 0.5 && abs(f.height - 14) < 0.5
      }
      XCTAssertNotNil(navHairline, "Navigation ControlGroup should render center divider hairline")
    }
  }

  func testGridCustomLayoutPresentationHoistingAndEscapeDismissal() {
    MainActor.assumeIsolated {
      struct SimpleFlow: Layout {
        var spacing: CGFloat = 8
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          let maxW = proposal.width ?? 200
          var x: CGFloat = 0
          var y: CGFloat = 0
          var rowH: CGFloat = 0
          for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW {
              x = 0
              y += rowH + spacing
              rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
          }
          return CGSize(width: maxW, height: y + rowH)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          var x = bounds.minX
          var y = bounds.minY
          var rowH: CGFloat = 0
          for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX {
              x = bounds.minX
              y += rowH + spacing
              rowH = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
          }
        }
      }

      struct Fixture: View {
        @State var showPopover = false
        var body: some View {
          VStack(spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
              GridRow {
                Text("Platform")
                Text("Status")
              }
              Divider()
              GridRow {
                Text("Windows")
                Text("Native")
              }
            }

            ViewThatFits(in: .horizontal) {
              Text("Very Wide Banner That Exceeds Small Proposed Width Easily").frame(width: 400, height: 24)
              Text("Compact Fit").frame(width: 120, height: 24)
            }
            .frame(width: 180)

            SimpleFlow(spacing: 8) {
              Text("One").frame(width: 80, height: 20)
              Text("Two").frame(width: 80, height: 20)
              Text("Three").frame(width: 80, height: 20)
            }
            .frame(width: 180)

            Button("Open Popover") { showPopover = true }
              .popover(isPresented: $showPopover, arrowEdge: .bottom) {
                Text("Popover Content")
              }
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 600, height: 500))
      renderer.mount()

      // 1. 2D Grid places column 0 and column 1 at aligned x coordinates and rows stacked vertically.
      guard let platformID = backend.liveNodes.first(where: { $0.value.props.text == "Platform" })?.key,
        let statusID = backend.liveNodes.first(where: { $0.value.props.text == "Status" })?.key,
        let windowsID = backend.liveNodes.first(where: { $0.value.props.text == "Windows" })?.key,
        let nativeID = backend.liveNodes.first(where: { $0.value.props.text == "Native" })?.key,
        let platformF = absFrame(platformID, in: backend),
        let statusF = absFrame(statusID, in: backend),
        let windowsF = absFrame(windowsID, in: backend),
        let nativeF = absFrame(nativeID, in: backend)
      else {
        return XCTFail("Expected Grid cell texts with frames")
      }
      XCTAssertEqual(platformF.minX, windowsF.minX, accuracy: 0.5)
      XCTAssertEqual(statusF.minX, nativeF.minX, accuracy: 0.5)
      XCTAssertGreaterThan(statusF.minX, platformF.maxX + 14)
      XCTAssertGreaterThan(windowsF.minY, platformF.maxY)

      // 2. ViewThatFits emits ONLY the single fitting candidate.
      XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Compact Fit" })
      XCTAssertFalse(backend.liveNodes.values.contains { $0.props.text.contains("Very Wide Banner") })

      // 3. FlowLayout wraps "Three" onto row 2 below "One".
      guard let oneID = backend.liveNodes.first(where: { $0.value.props.text == "One" })?.key,
        let threeID = backend.liveNodes.first(where: { $0.value.props.text == "Three" })?.key,
        let oneF = absFrame(oneID, in: backend),
        let threeF = absFrame(threeID, in: backend)
      else {
        return XCTFail("Expected FlowLayout One and Three nodes")
      }
      XCTAssertGreaterThan(threeF.minY - oneF.minY, 20)

      // 4. Opening popover hoists overlay without replacing root, resolves popupAnchorID, and Escape dismisses it.
      let rootBefore = renderer.rootNodeID
      guard let openBtn = backend.liveNodes.first(where: { $0.value.props.text == "Open Popover" })?.key else {
        return XCTFail("Expected Open Popover button")
      }
      renderer.dispatchTap(openBtn)
      renderer.renderIfNeeded()
      XCTAssertEqual(renderer.rootNodeID, rootBefore, "Popover presentation must not tear down root")
      XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Popover Content" })
      let anchoredBubble = backend.liveNodes.values.first { $0.props.popupAnchorID != nil }
      XCTAssertNotNil(anchoredBubble, "Popover bubble must resolve live popupAnchorID")
      XCTAssertEqual(anchoredBubble?.props.popupEdge, 1, "arrowEdge .bottom maps to edge 1")

      let handledEsc = renderer.dispatchKeyPress(KeyPress(key: .escape, characters: "\u{1B}"))
      XCTAssertTrue(handledEsc, "Escape must dismiss active hoisted popover")
      renderer.renderIfNeeded()
      XCTAssertFalse(backend.liveNodes.values.contains { $0.props.text == "Popover Content" })
    }
  }

  func testLightModeSymbolScalingTransformsZIndexRichTextAndVectorShapes() {
    MainActor.assumeIsolated {
      struct Fixture: View {
        @State var frontBlue = false
        var body: some View {
          VStack(spacing: 12) {
            Image(systemName: "star.fill")
              .frame(width: 48, height: 48)

            (Text("Hello ") + Text("Bold").bold() + Text(" ") + Text("Italic").italic())
              .font(.system(size: 14))

            RoundedRectangle(cornerRadius: 8)
              .fill(Color.purple)
              .frame(width: 40, height: 40)
              .scaleEffect(1.25)
              .rotationEffect(.degrees(45))

            ZStack {
              Text("BlueLayer").zIndex(frontBlue ? 2 : 0)
              Text("OrangeLayer").zIndex(1)
            }

            Ellipse().fill(Color.pink).frame(width: 60, height: 36)
            UnevenRoundedRectangle(
              topLeadingRadius: 14, bottomLeadingRadius: 2,
              bottomTrailingRadius: 14, topTrailingRadius: 2
            )
            .fill(Color.purple)
            .frame(width: 50, height: 40)

            Button("Swap") { frontBlue.toggle() }
          }
          .preferredColorScheme(.light)
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 500, height: 500))
      renderer.mount()

      // 1. Light-mode SF Symbol resolves `.primary` to dark ink (NOT white) and emits vector path commands.
      let symbolEntry = backend.liveNodes.first { _, node in
        node.kind == .path && !node.props.pathCommands.isEmpty
          && ((node.props.background?.red ?? 1.0) < 0.3 || (node.props.borderColor?.red ?? 1.0) < 0.3)
      }
      XCTAssertNotNil(symbolEntry, "Light-mode .primary SF Symbol must emit vector .path with dark ink")

      // 2. Multi-run Text emits a single wrapping `.text` node with native inline `textRuns`
      //    preserving spaces verbatim and resolving bold/italic on the outer 14pt font.
      let richTextNode = backend.liveNodes.values.first {
        $0.kind == .text && !$0.props.textRuns.isEmpty
      }
      XCTAssertNotNil(richTextNode, "Multi-run Text must emit a single native .text node with textRuns")
      let helloRun = richTextNode?.props.textRuns.first { $0.text.hasPrefix("Hello") }
      XCTAssertEqual(helloRun?.text, "Hello ")
      let boldRun = richTextNode?.props.textRuns.first { $0.text.trimmingCharacters(in: .whitespaces) == "Bold" }
      XCTAssertEqual(boldRun?.font?.size, 14)
      XCTAssertEqual(boldRun?.font?.weight, .bold)
      let italicRun = richTextNode?.props.textRuns.first { $0.text.trimmingCharacters(in: .whitespaces) == "Italic" }
      XCTAssertEqual(italicRun?.font?.size, 14)
      XCTAssertEqual(italicRun?.font?.isItalic, true)

      // 3. scaleEffect & rotationEffect propagate onto NativeNodeProps.
      let transformed = backend.liveNodes.values.first {
        abs($0.props.scaleX - 1.25) < 0.01 && abs($0.props.rotationDegrees - 45) < 0.01
      }
      XCTAssertNotNil(transformed, "scaleEffect and rotationEffect must propagate to NativeNodeProps")

      // 4. Ellipse & UnevenRoundedRectangle emit vector `.path` nodes instead of box `.shape`.
      let ellipsePath = backend.liveNodes.first { id, node in
        guard node.kind == .path, let f = backend.nodeFrames[id] else { return false }
        return abs(f.width - 60) < 0.5 && abs(f.height - 36) < 0.5
      }
      let unevenPath = backend.liveNodes.first { id, node in
        guard node.kind == .path, let f = backend.nodeFrames[id] else { return false }
        return abs(f.width - 50) < 0.5 && abs(f.height - 40) < 0.5
      }
      XCTAssertNotNil(ellipsePath, "Ellipse must emit a vector .path node")
      XCTAssertNotNil(unevenPath, "UnevenRoundedRectangle must emit a vector .path node")

      // 5. ZStack orders children by zIndex and reorders when state toggles.
      guard let blueID = backend.liveNodes.first(where: { $0.value.props.text == "BlueLayer" })?.key,
        let orangeID = backend.liveNodes.first(where: { $0.value.props.text == "OrangeLayer" })?.key,
        let parentID = backend.childrenByParent.first(where: { $0.value.contains(blueID) && $0.value.contains(orangeID) })?.key
      else {
        return XCTFail("Expected shared parent container for BlueLayer and OrangeLayer")
      }
      let beforeLayers = (backend.childrenByParent[parentID] ?? [])
        .compactMap { backend.liveNodes[$0]?.props.text }
        .filter { $0 == "BlueLayer" || $0 == "OrangeLayer" }
      XCTAssertEqual(beforeLayers, ["BlueLayer", "OrangeLayer"])

      guard let swapBtn = backend.liveNodes.first(where: { $0.value.props.text == "Swap" })?.key else {
        return XCTFail("Expected Swap button")
      }
      renderer.dispatchTap(swapBtn)
      renderer.renderIfNeeded()
      let afterLayers = (backend.childrenByParent[parentID] ?? [])
        .compactMap { backend.liveNodes[$0]?.props.text }
        .filter { $0 == "BlueLayer" || $0 == "OrangeLayer" }
      XCTAssertEqual(afterLayers, ["OrangeLayer", "BlueLayer"])
    }
  }

  func testOverlayLayerOnFixedWidthButtonDoesNotBecomeFlexibleInHStack() {
    MainActor.assumeIsolated {
      struct AnchorTooltipLayout: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          proposal.replacingUnspecifiedDimensions(by: .zero)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            s.place(
              at: CGPoint(x: bounds.midX - sz.width * 0.5, y: bounds.maxY + 6),
              proposal: ProposedViewSize(sz)
            )
          }
        }
      }

      struct Fixture: View {
        @State var tooltipOpen = false
        var body: some View {
          HStack(spacing: 8) {
            Text("Toolbar Title")
            Spacer()
            Button(action: { tooltipOpen.toggle() }) {
              Text("X")
                .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .overlay {
              AnchorTooltipLayout {
                if tooltipOpen {
                  Text("Close settings panel")
                }
              }
            }
            .zIndex(tooltipOpen ? 1 : 0)
          }
          .frame(height: 40)
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 1000, height: 40))
      renderer.mount()

      // Button stays fixed at 26x26 at trailing edge of the 1000pt toolbar, never becoming flexible.
      guard let btnID = backend.liveNodes.first(where: { $0.value.kind == .button })?.key,
        let btnFrame = absFrame(btnID, in: backend)
      else {
        return XCTFail("Expected plain button node")
      }
      XCTAssertEqual(btnFrame.width, 26, accuracy: 0.5)
      XCTAssertEqual(btnFrame.height, 26, accuracy: 0.5)
      XCTAssertGreaterThan(btnFrame.minX, 950, "Button must stay pinned near trailing edge of 1000pt HStack")

      // When tooltip opens, tooltip text appears anchored below the 26x26 button without resizing it.
      renderer.dispatchTap(btnID)
      renderer.renderIfNeeded()

      guard let tipID = backend.liveNodes.first(where: { $0.value.props.text == "Close settings panel" })?.key,
        let tipFrame = absFrame(tipID, in: backend),
        let btnFrameOpen = absFrame(btnID, in: backend)
      else {
        return XCTFail("Expected Close settings panel tooltip text")
      }
      XCTAssertEqual(btnFrameOpen.width, 26, accuracy: 0.5)
      XCTAssertGreaterThan(tipFrame.minY, btnFrameOpen.maxY)
    }
  }

  func testLazyVGridFillingButtonCardStretchesWhileCompactButtonStaysCompact() {
    MainActor.assumeIsolated {
      let columns = [
        GridItem(.flexible(minimum: 110), spacing: 10),
        GridItem(.flexible(minimum: 110), spacing: 10),
        GridItem(.flexible(minimum: 110), spacing: 10),
      ]

      // 1. Non-virtualized LazyVGrid: filling card Button receives full column width (~233pt),
      // while a compact Button stays unsized (width == nil).
      struct StaticGridFixture: View {
        let columns: [GridItem]
        var body: some View {
          LazyVGrid(columns: columns, spacing: 10) {
            Button(action: {}) {
              VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                  Rectangle().fill(Color.gray).frame(width: 38)
                  VStack { Text("Preview") }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 54)
                HStack {
                  Text("Bright")
                  Spacer(minLength: 0)
                }
              }
            }
            .buttonStyle(.plain)

            Button("Compact") {}
              .buttonStyle(.plain)
          }
          .frame(width: 720)
        }
      }

      let staticBackend = FakeNativeBackend()
      let staticRenderer = NativeRenderer(
        backend: staticBackend,
        root: AnyView(StaticGridFixture(columns: columns))
      )
      staticRenderer.resize(to: Size(width: 720, height: 300))
      staticRenderer.mount()

      let buttonEntries = staticBackend.liveNodes.filter { $0.value.kind == .button }
      XCTAssertEqual(buttonEntries.count, 2)
      let buttonWidths = buttonEntries.compactMap { staticBackend.nodeFrames[$0.key]?.width }.sorted()
      XCTAssertEqual(buttonWidths.count, 2)
      let expectedColW = (720.0 - 20.0) / 3.0
      XCTAssertLessThan(buttonWidths[0], 140, "Compact Button inside LazyVGrid must keep compact intrinsic width")
      XCTAssertEqual(buttonWidths[1], expectedColW, accuracy: 1.5, "Filling card Button inside flexible LazyVGrid must get column slot width")

      // 2. Virtualized LazyVGrid (`ForEach`): preserves 3 grid lanes and binds filling card button cleanly.
      struct VirtualGridFixture: View {
        let columns: [GridItem]
        let names = ["Bright", "Studio", "Frost", "Graphite", "Ember", "Nocturne"]
        var body: some View {
          LazyVGrid(columns: columns, spacing: 10) {
            ForEach(names, id: \.self) { name in
              Button(action: {}) {
                VStack(alignment: .leading, spacing: 6) {
                  HStack {
                    Text(name)
                    Spacer(minLength: 0)
                  }
                }
              }
              .buttonStyle(.plain)
            }
          }
          .frame(width: 720)
        }
      }

      let vBackend = FakeNativeBackend()
      let vRenderer = NativeRenderer(
        backend: vBackend,
        root: AnyView(VirtualGridFixture(columns: columns))
      )
      vRenderer.resize(to: Size(width: 720, height: 300))
      vRenderer.mount()

      guard let listID = vBackend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key,
        let listNode = vBackend.liveNodes[listID]
      else {
        return XCTFail("Expected virtualList for LazyVGrid + ForEach")
      }
      XCTAssertEqual(listNode.props.virtualListGridLanes, 3)
      XCTAssertEqual(listNode.props.virtualListCount, 6)
      guard let rowRoot = vBackend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 0) else {
        return XCTFail("Expected bound virtual grid row")
      }
      XCTAssertEqual(vBackend.liveNodes[rowRoot]?.kind, .button)
      XCTAssertEqual(vBackend.nodeFrames[rowRoot]?.width ?? 0, (720.0 - 20.0) / 3.0, accuracy: 1.5)
    }
  }

  func testSmallCJKSectionHeaderDoesNotClampTextBlockHeight() {
    MainActor.assumeIsolated {
      struct Fixture: View {
        var body: some View {
          VStack(alignment: .leading, spacing: 8) {
            Text("颜色与密度")
              .font(.system(size: 11, weight: .semibold))
              .frame(height: 11)
            Text("Theme")
              .font(.system(size: 11, weight: .semibold))
              .frame(height: 11)
            Text("Tall Header")
              .font(.system(size: 11, weight: .semibold))
              .frame(height: 32)
            Text("Clipped Header")
              .font(.system(size: 11, weight: .semibold))
              .frame(height: 11)
              .clipped()
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 400, height: 200))
      renderer.mount()

      let cjkID = backend.liveNodes.first { $0.value.props.text == "颜色与密度" }?.key
      let asciiID = backend.liveNodes.first { $0.value.props.text == "Theme" }?.key
      let tallID = backend.liveNodes.first { $0.value.props.text == "Tall Header" }?.key
      let clippedID = backend.liveNodes.first { $0.value.props.text == "Clipped Header" }?.key
      XCTAssertNotNil(cjkID)
      XCTAssertNotNil(asciiID)
      XCTAssertNotNil(tallID)
      XCTAssertNotNil(clippedID)
      XCTAssertGreaterThanOrEqual(backend.nodeFrames[cjkID!]?.height ?? 0, 11)
      XCTAssertGreaterThanOrEqual(backend.nodeFrames[asciiID!]?.height ?? 0, 11)
      if let tallF = absFrame(tallID!, in: backend), let clipF = absFrame(clippedID!, in: backend) {
        XCTAssertGreaterThanOrEqual(clipF.minY - tallF.minY, 28, "32pt frame around Tall Header must reserve vertical space")
      }

      // Verify CJK text measurement in custom Layout has extra vertical headroom over Latin text.
      struct RowMeasureLayout: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
          return CGSize(
            width: sizes.reduce(0) { $0 + $1.width },
            height: sizes.map(\.height).max() ?? 0
          )
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          var y = bounds.minY
          for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            s.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(sz))
            y += sz.height
          }
        }
      }

      struct MeasureFixture: View {
        var body: some View {
          VStack {
            RowMeasureLayout {
              Text("颜色与密度").font(.system(size: 11))
              Text("AfterCJK").font(.system(size: 11))
            }
            RowMeasureLayout {
              Text("Color").font(.system(size: 11))
              Text("AfterASCII").font(.system(size: 11))
            }
          }
        }
      }

      let mBackend = FakeNativeBackend()
      let mRenderer = NativeRenderer(backend: mBackend, root: AnyView(MeasureFixture()))
      mRenderer.resize(to: Size(width: 300, height: 100))
      mRenderer.mount()

      guard let cjkTextID = mBackend.liveNodes.first(where: { $0.value.props.text == "颜色与密度" })?.key,
        let afterCJKID = mBackend.liveNodes.first(where: { $0.value.props.text == "AfterCJK" })?.key,
        let asciiTextID = mBackend.liveNodes.first(where: { $0.value.props.text == "Color" })?.key,
        let afterASCIIID = mBackend.liveNodes.first(where: { $0.value.props.text == "AfterASCII" })?.key,
        let cjkF = absFrame(cjkTextID, in: mBackend),
        let afterCJKF = absFrame(afterCJKID, in: mBackend),
        let asciiF = absFrame(asciiTextID, in: mBackend),
        let afterASCIIF = absFrame(afterASCIIID, in: mBackend)
      else {
        return XCTFail("Expected CJK and ASCII measurement nodes")
      }
      XCTAssertGreaterThanOrEqual(
        afterCJKF.minY - cjkF.minY,
        afterASCIIF.minY - asciiF.minY,
        "CJK text measurement must allocate at least as much vertical line height as ASCII"
      )
    }
  }

  func testCustomMenuPickerMenuLayoutBorderlessStyleAndPlainTextEditor() {
    MainActor.assumeIsolated {
      @MainActor
      final class CustomMenuBackend: NativeNodeBackend {
        let inner = FakeNativeBackend()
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
        var environment: EnvironmentValues {
          var env = inner.environment
          env.usesNativeMenuPicker = false
          return env
        }
        func apply(_ mutations: [NativeMutation]) { inner.apply(mutations) }
        func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) { inner.batchSetFrames(updates) }
        func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) { inner.setScrollContentSize(scrollID, size: size) }
      }

      struct Fixture: View {
        @State var theme = "System"
        @State var plainNotes = "plain-notes"
        @State var borderedNotes = "bordered-notes"

        var body: some View {
          VStack(alignment: .leading, spacing: 12) {
            Picker("Theme", selection: $theme) {
              Text("System").tag("System")
              Text("Light").tag("Light")
              Text("Dark").tag("Dark")
            }
            .pickerStyle(.menu)
            Text("Selected: \(theme)")

            Menu("Actions") {
              Button("New File") {}
              Divider()
              Button("Delete", role: .destructive) {}
            }

            Menu("Borderless") {
              Button("Only Option") {}
            }
            .menuStyle(.borderlessButton)

            TextEditor(text: $plainNotes)
              .scrollContentBackground(.hidden)
            TextEditor(text: $borderedNotes)
          }
        }
      }

      let backend = CustomMenuBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 600, height: 500))
      renderer.mount()

      @MainActor
      func subtreeIDs(from root: NativeNodeID) -> [NativeNodeID] {
        var out: [NativeNodeID] = [root]
        var idx = 0
        while idx < out.count {
          let cur = out[idx]
          idx += 1
          if let kids = backend.inner.childrenByParent[cur] {
            out.append(contentsOf: kids)
          }
        }
        return out
      }

      @MainActor
      func buttonID(containingText title: String) -> NativeNodeID? {
        backend.inner.liveNodes.first { id, entry in
          entry.kind == .button && (
            entry.props.text == title
            || subtreeIDs(from: id).contains { backend.inner.liveNodes[$0]?.props.text == title }
          )
        }?.key
      }

      // 1. With `usesNativeMenuPicker == false`, Picker(.menu) never emits a native `.picker`.
      XCTAssertFalse(
        backend.inner.liveNodes.values.contains { $0.kind == .picker },
        "Custom menu backend must not emit native .picker ComboBox nodes"
      )
      XCTAssertTrue(backend.inner.liveNodes.values.contains { $0.props.text == "Selected: System" })

      // 2. Tapping custom Picker trigger opens hoisted menu popover; selecting an option updates binding & closes.
      guard let pickerBtn = buttonID(containingText: "System") else {
        return XCTFail("Expected custom Picker(.menu) trigger button")
      }
      renderer.dispatchTap(pickerBtn)
      renderer.renderIfNeeded()
      XCTAssertTrue(backend.inner.liveNodes.values.contains { $0.props.text == "Light" })
      guard let darkOptionBtn = buttonID(containingText: "Dark") else {
        return XCTFail("Expected Dark menu option button inside custom Picker popover")
      }
      renderer.dispatchTap(darkOptionBtn)
      renderer.renderIfNeeded()
      XCTAssertTrue(backend.inner.liveNodes.values.contains { $0.props.text == "Selected: Dark" })
      XCTAssertFalse(backend.inner.liveNodes.values.contains { $0.props.text == "Light" })

      // Re-open custom Picker popover and confirm Escape dismisses it cleanly.
      guard let pickerBtnAfter = buttonID(containingText: "Dark") else {
        return XCTFail("Expected updated custom Picker trigger button showing Dark")
      }
      renderer.dispatchTap(pickerBtnAfter)
      renderer.renderIfNeeded()
      XCTAssertTrue(backend.inner.liveNodes.values.contains { $0.props.text == "Light" })
      XCTAssertTrue(renderer.dispatchKeyPress(KeyPress(key: .escape, characters: "\u{1B}")))
      renderer.renderIfNeeded()
      XCTAssertFalse(backend.inner.liveNodes.values.contains { $0.props.text == "Light" })

      // 3. `.menuStyle(.borderlessButton)` suppresses resting border/fill chrome vs `.automatic`.
      guard let borderedMenuBtn = buttonID(containingText: "Actions"),
        let borderlessMenuBtn = buttonID(containingText: "Borderless")
      else {
        return XCTFail("Expected Actions and Borderless Menu trigger buttons")
      }
      let borderedSubtree = subtreeIDs(from: borderedMenuBtn).compactMap { backend.inner.liveNodes[$0] }
      let borderlessSubtree = subtreeIDs(from: borderlessMenuBtn).compactMap { backend.inner.liveNodes[$0] }
      XCTAssertTrue(
        borderedSubtree.contains { $0.kind != .path && $0.props.borderWidth > 0 },
        "Default Menu trigger must draw border chrome"
      )
      XCTAssertFalse(
        borderlessSubtree.contains { $0.kind != .path && $0.props.borderWidth > 0 },
        "Borderless Menu trigger must omit resting border chrome"
      )
      XCTAssertFalse(
        borderlessSubtree.contains { $0.kind != .path && ($0.props.background?.opacity ?? 0) > 0.01 },
        "Borderless Menu trigger must keep a transparent resting background"
      )

      // 4. Open `Menu("Actions")`: menu items render inside a hoisted popover with leading-aligned labels and a divider.
      renderer.dispatchTap(borderedMenuBtn)
      renderer.renderIfNeeded()
      guard let newFileID = backend.inner.liveNodes.first(where: { $0.value.props.text == "New File" })?.key,
        let newFileFrame = absFrame(newFileID, in: backend.inner)
      else {
        return XCTFail("Expected New File menu item after opening Actions menu")
      }
      XCTAssertLessThan(newFileFrame.minX, 30, "Menu row label must sit leading-aligned inside menu popover")
      let menuOverlayIDs = backend.inner.overlayRootIDs
      XCTAssertFalse(menuOverlayIDs.isEmpty, "Opening Menu must hoist an overlay")
      let menuNodes = menuOverlayIDs.flatMap { subtreeIDs(from: $0) }.compactMap { backend.inner.liveNodes[$0] }
      XCTAssertTrue(menuNodes.contains { $0.kind == .shape }, "Expected Divider .shape inside menu overlay")
      XCTAssertGreaterThanOrEqual(
        menuNodes.filter { $0.kind == .button }.count, 2,
        "Expected at least 2 menu row buttons"
      )
      _ = renderer.dispatchKeyPress(KeyPress(key: .escape, characters: "\u{1B}"))
      renderer.renderIfNeeded()

      // 5. `TextEditor.scrollContentBackground(.hidden)` sets `plainTextField = true`; default keeps `false`.
      let plainEditor = backend.inner.liveNodes.values.first {
        $0.kind == .textField && $0.props.text == "plain-notes"
      }
      let borderedEditor = backend.inner.liveNodes.values.first {
        $0.kind == .textField && $0.props.text == "bordered-notes"
      }
      XCTAssertNotNil(plainEditor, "Expected multiline TextField for plain TextEditor")
      XCTAssertEqual(plainEditor?.props.multiline, true)
      XCTAssertEqual(plainEditor?.props.plainTextField, true)
      XCTAssertNotNil(borderedEditor, "Expected multiline TextField for bordered TextEditor")
      XCTAssertEqual(borderedEditor?.props.multiline, true)
      XCTAssertEqual(borderedEditor?.props.plainTextField, false)
    }
  }

  @MainActor
  private final class CountingAsyncBackend: NativeNodeBackend {
    let inner = FakeNativeBackend()
    var requestRenderCalls = 0
    var pending: (() -> Void)?
    func flush() {
      let next = pending
      pending = nil
      next?()
    }
    var onTap: ((NativeNodeID) -> Void)? { get { inner.onTap } set { inner.onTap = newValue } }
    var onLinkTap: ((NativeNodeID, Int) -> Void)? { get { inner.onLinkTap } set { inner.onLinkTap = newValue } }
    var onHover: ((NativeNodeID, Bool) -> Void)? { get { inner.onHover } set { inner.onHover = newValue } }
    var onSecondaryTap: ((NativeNodeID, Point) -> Void)? { get { inner.onSecondaryTap } set { inner.onSecondaryTap = newValue } }
    var onDrag: ((NativeNodeID, Int, Point, Point) -> Void)? { get { inner.onDrag } set { inner.onDrag = newValue } }
    var onNodeSizeChanged: ((NativeNodeID, Size) -> Void)? { get { inner.onNodeSizeChanged } set { inner.onNodeSizeChanged = newValue } }
    var onTextChanged: ((NativeNodeID, String) -> Void)? { get { inner.onTextChanged } set { inner.onTextChanged = newValue } }
    var onBoolChanged: ((NativeNodeID, Bool) -> Void)? { get { inner.onBoolChanged } set { inner.onBoolChanged = newValue } }
    var onDoubleChanged: ((NativeNodeID, Double) -> Void)? { get { inner.onDoubleChanged } set { inner.onDoubleChanged = newValue } }
    var onIntChanged: ((NativeNodeID, Int) -> Void)? { get { inner.onIntChanged } set { inner.onIntChanged = newValue } }
    var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)? { get { inner.onScrollGeometryChanged } set { inner.onScrollGeometryChanged = newValue } }
    var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)? { get { inner.onBindVirtualRow } set { inner.onBindVirtualRow = newValue } }
    var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get { inner.onRecycleVirtualRow } set { inner.onRecycleVirtualRow = newValue } }
    var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get { inner.onTeardownVirtualRow } set { inner.onTeardownVirtualRow = newValue } }
    var environment: EnvironmentValues { inner.environment }
    func apply(_ mutations: [NativeMutation]) { inner.apply(mutations) }
    func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) { inner.batchSetFrames(updates) }
    func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) { inner.setScrollContentSize(scrollID, size: size) }
    func requestRender(_ render: @escaping () -> Void) -> Bool {
      requestRenderCalls += 1
      pending = render
      return true
    }
  }

  func testNativeRenderRequestsCoalesceUntilDelivery() {
    MainActor.assumeIsolated {
      let backend = CountingAsyncBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Text("Initial")))
      renderer.mount()
      defer { renderer.unmount() }
      for _ in 0..<10_000 { renderer.setNeedsRender() }
      renderer.setRoot(AnyView(Text("Latest")))
      XCTAssertEqual(backend.requestRenderCalls, 1)
      XCTAssertTrue(backend.inner.liveNodes.values.contains { $0.props.text == "Initial" })
      backend.flush()
      XCTAssertTrue(backend.inner.liveNodes.values.contains { $0.props.text == "Latest" })
      renderer.setNeedsRender()
      XCTAssertEqual(backend.requestRenderCalls, 2)
      renderer.unmount()
      backend.flush()
      XCTAssertTrue(backend.inner.liveNodes.isEmpty)
      renderer.mount()
      renderer.setNeedsRender()
      XCTAssertEqual(backend.requestRenderCalls, 3)
      backend.flush()
    }
  }

  func testSidebarSelectionActivatesOnPressFlushesSynchronouslyAndMountsBottomUp() {
    MainActor.assumeIsolated {
      struct EquatableSidebarRow: View, Equatable {
        let title: String
        var body: some View {
          HStack(spacing: 8) {
            Image(systemName: "gear")
              .foregroundStyle(Color.blue)
              .frame(width: 14, height: 14)
            Text(title)
          }
        }
      }

      struct SidebarApp: View {
        @State private var selection: Int? = 0
        var body: some View {
          NavigationSplitView {
            List(selection: $selection) {
              Section("Items") {
                EquatableSidebarRow(title: "Alpha").equatable().tag(0)
                EquatableSidebarRow(title: "Beta").equatable().tag(1)
              }
            }
            .listStyle(.sidebar)
          } detail: {
            if selection == 0 {
              VStack(spacing: 8) {
                Text("Detail Alpha")
                Text("Body Alpha")
              }
            } else {
              VStack(spacing: 8) {
                Text("Detail Beta")
                HStack(spacing: 4) {
                  Text("Nested Beta 1")
                  Text("Nested Beta 2")
                }
              }
            }
          }
        }
      }

      let backend = CountingAsyncBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(SidebarApp()))
      renderer.resize(to: Size(width: 900, height: 600))
      renderer.mount()

      // All sidebar selection buttons must set activatesOnPress = true.
      let sidebarButtons = backend.inner.liveNodes.filter { $0.value.kind == .button }
      XCTAssertEqual(sidebarButtons.count, 2)
      for (_, btn) in sidebarButtons {
        XCTAssertTrue(btn.props.activatesOnPress, "Sidebar rows must activate on pointer press")
      }

      // Find the unselected "Beta" button and tap it.
      guard let betaBtnID = sidebarButtons.first(where: { $0.value.props.background != Color.accentColor })?.key,
        let alphaBtnID = sidebarButtons.first(where: { $0.value.props.background == Color.accentColor })?.key
      else {
        return XCTFail("Expected one selected and one unselected sidebar row")
      }

      backend.inner.resetHistory()
      backend.requestRenderCalls = 0

      // Tap must flush synchronously without bouncing through backend.requestRender().
      backend.inner.simulateTap(betaBtnID)
      XCTAssertEqual(backend.requestRenderCalls, 0, "Discrete tap must flush synchronously without deferred timer")
      XCTAssertTrue(
        backend.inner.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Nested Beta 2" },
        "Detail pane must switch immediately inside tap"
      )

      // Verify deselected Equatable row cleared its white selection tint cleanly.
      @MainActor
      func subtreeIDs(from root: NativeNodeID) -> [NativeNodeID] {
        var out: [NativeNodeID] = []
        var stack = [root]
        while let cur = stack.popLast() {
          out.append(cur)
          if let kids = backend.inner.childrenByParent[cur] { stack.append(contentsOf: kids) }
        }
        return out
      }
      let alphaText = subtreeIDs(from: alphaBtnID)
        .compactMap { backend.inner.liveNodes[$0] }
        .first { $0.kind == .text && $0.props.text == "Alpha" }
      XCTAssertNotEqual(
        alphaText?.props.foreground,
        Color.white,
        "Deselected Equatable sidebar row must restore untinted foreground instead of reusing stale white cache"
      )

      // Verify bottom-up detached mounting: newly created descendants are inserted
      // into their new parent BEFORE the new subtree root is inserted into its live parent.
      var createdIDs = Set<NativeNodeID>()
      var insertsByChild: [NativeNodeID: (order: Int, parent: NativeNodeID?)] = [:]
      for (idx, m) in backend.inner.allMutations.enumerated() {
        switch m {
        case .create(let id, _, _): createdIDs.insert(id)
        case .insert(let id, let parent, _): insertsByChild[id] = (idx, parent)
        default: break
        }
      }
      for (_, info) in insertsByChild {
        if let parentID = info.parent, createdIDs.contains(parentID), let parentInsert = insertsByChild[parentID] {
          XCTAssertLessThan(
            info.order, parentInsert.order,
            "Child node must be inserted into detached parent before parent is attached to live tree"
          )
        }
      }
    }
  }

  func testEquatableTaggedSidebarRowsSkipUnselectedReevaluationWithCachedEnvironmentActions() {
    MainActor.assumeIsolated {
      final class CachedEnvBackend: NativeNodeBackend {
        let inner = FakeNativeBackend()
        let cachedEnv: EnvironmentValues
        init() {
          var env = EnvironmentValues()
          env.usesNativeVirtualization = true
          env.usesNativeScroll = true
          env.openURL = OpenURLAction { _ in .handled }
          env.openWindow = OpenWindowAction { _, _ in }
          env.dismissWindow = DismissWindowAction { _ in }
          env._fileDialogService = _FileDialogService()
          env.dismiss = DismissAction {}
          env.refresh = RefreshAction {}
          self.cachedEnv = env
        }
        var onTap: ((NativeNodeID) -> Void)? { get { inner.onTap } set { inner.onTap = newValue } }
        var onLinkTap: ((NativeNodeID, Int) -> Void)? { get { inner.onLinkTap } set { inner.onLinkTap = newValue } }
        var onHover: ((NativeNodeID, Bool) -> Void)? { get { inner.onHover } set { inner.onHover = newValue } }
        var onSecondaryTap: ((NativeNodeID, Point) -> Void)? { get { inner.onSecondaryTap } set { inner.onSecondaryTap = newValue } }
        var onDrag: ((NativeNodeID, Int, Point, Point) -> Void)? { get { inner.onDrag } set { inner.onDrag = newValue } }
        var onNodeSizeChanged: ((NativeNodeID, Size) -> Void)? { get { inner.onNodeSizeChanged } set { inner.onNodeSizeChanged = newValue } }
        var onTextChanged: ((NativeNodeID, String) -> Void)? { get { inner.onTextChanged } set { inner.onTextChanged = newValue } }
        var onBoolChanged: ((NativeNodeID, Bool) -> Void)? { get { inner.onBoolChanged } set { inner.onBoolChanged = newValue } }
        var onDoubleChanged: ((NativeNodeID, Double) -> Void)? { get { inner.onDoubleChanged } set { inner.onDoubleChanged = newValue } }
        var onIntChanged: ((NativeNodeID, Int) -> Void)? { get { inner.onIntChanged } set { inner.onIntChanged = newValue } }
        var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)? { get { inner.onScrollGeometryChanged } set { inner.onScrollGeometryChanged = newValue } }
        var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)? { get { inner.onBindVirtualRow } set { inner.onBindVirtualRow = newValue } }
        var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get { inner.onRecycleVirtualRow } set { inner.onRecycleVirtualRow = newValue } }
        var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get { inner.onTeardownVirtualRow } set { inner.onTeardownVirtualRow = newValue } }
        var environment: EnvironmentValues { cachedEnv }
        func apply(_ mutations: [NativeMutation]) { inner.apply(mutations) }
        func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) { inner.batchSetFrames(updates) }
        func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) { inner.setScrollContentSize(scrollID, size: size) }
      }

      let backend = CachedEnvBackend()
      var copyEnv = backend.cachedEnv
      XCTAssertTrue(
        backend.cachedEnv.isEquivalent(to: copyEnv),
        "Cached hosting action tokens must preserve EnvironmentValues.isEquivalent(to:)"
      )
      copyEnv.openURL = OpenURLAction { _ in .handled }
      XCTAssertFalse(
        backend.cachedEnv.isEquivalent(to: copyEnv),
        "A fresh OpenURLAction token must break EnvironmentValues.isEquivalent(to:)"
      )

      final class EvalCounter {
        var counts: [String: Int] = [:]
      }
      let counter = EvalCounter()

      struct TrackedSidebarRow: View, Equatable {
        let title: String
        let counter: EvalCounter
        static func == (lhs: Self, rhs: Self) -> Bool {
          lhs.title == rhs.title && lhs.counter === rhs.counter
        }
        var body: some View {
          let _ = { counter.counts[title, default: 0] += 1 }()
          HStack(spacing: 8) {
            Text(title)
          }
        }
      }

      struct SidebarApp: View {
        @State private var selection: Int? = 0
        let counter: EvalCounter
        var body: some View {
          NavigationSplitView {
            List(selection: $selection) {
              Section("Items") {
                TrackedSidebarRow(title: "Alpha", counter: counter).equatable().tag(0)
                TrackedSidebarRow(title: "Beta", counter: counter).equatable().tag(1)
                TrackedSidebarRow(title: "Gamma", counter: counter).equatable().tag(2)
              }
            }
            .listStyle(.sidebar)
          } detail: {
            Text("Detail \(selection ?? -1)")
          }
        }
      }

      let renderer = NativeRenderer(backend: backend, root: AnyView(SidebarApp(counter: counter)))
      renderer.resize(to: Size(width: 900, height: 600))
      renderer.mount()

      XCTAssertEqual(counter.counts["Alpha"], 1)
      XCTAssertEqual(counter.counts["Beta"], 1)
      XCTAssertEqual(counter.counts["Gamma"], 1)

      @MainActor
      func subtreeIDs(from root: NativeNodeID) -> [NativeNodeID] {
        var out: [NativeNodeID] = []
        var stack = [root]
        while let cur = stack.popLast() {
          out.append(cur)
          if let kids = backend.inner.childrenByParent[cur] { stack.append(contentsOf: kids) }
        }
        return out
      }

      @MainActor
      func buttonID(titled title: String) -> NativeNodeID? {
        backend.inner.liveNodes.first { id, entry in
          entry.kind == .button
            && subtreeIDs(from: id).contains { backend.inner.liveNodes[$0]?.props.text == title }
        }?.key
      }

      guard let alphaBtn = buttonID(titled: "Alpha"),
        let betaBtn = buttonID(titled: "Beta")
      else {
        return XCTFail("Expected sidebar buttons for Alpha and Beta")
      }

      // Switch Alpha -> Beta: all .equatable().tag(...) rows skip body re-evaluation while
      // resolveEnvironment still updates foreground colors on deselected Alpha and selected Beta,
      // and leaves untouched row Gamma with zero mutations.
      guard let gammaBtn = buttonID(titled: "Gamma") else {
        return XCTFail("Expected sidebar button for Gamma")
      }
      let gammaSubtree = Set(subtreeIDs(from: gammaBtn))
      backend.inner.resetHistory()
      backend.inner.simulateTap(betaBtn)
      XCTAssertEqual(counter.counts["Alpha"], 1, "Equatable row Alpha skips body re-eval on selection change")
      XCTAssertEqual(counter.counts["Beta"], 1, "Equatable row Beta skips body re-eval on selection change")
      XCTAssertEqual(counter.counts["Gamma"], 1, "Unselected .equatable().tag(...) row must skip re-evaluation")

      let alphaText = subtreeIDs(from: alphaBtn)
        .compactMap { backend.inner.liveNodes[$0] }
        .first { $0.kind == .text && $0.props.text == "Alpha" }
      let betaText = subtreeIDs(from: betaBtn)
        .compactMap { backend.inner.liveNodes[$0] }
        .first { $0.kind == .text && $0.props.text == "Beta" }
      XCTAssertNotEqual(alphaText?.props.foreground, Color.white, "Deselected row must clear white selection foreground")
      XCTAssertEqual(betaText?.props.foreground, Color.white, "Selected row must receive white selection foreground")
      let gammaMutated = backend.inner.allMutations.contains { mutation in
        switch mutation {
        case .updateProps(let id, _, _), .remove(let id):
          return gammaSubtree.contains(id)
        default:
          return false
        }
      }
      XCTAssertFalse(gammaMutated, "Untouched unselected sidebar row Gamma must emit zero native mutations")

      // Switch Beta -> Alpha: Gamma still must not re-evaluate.
      backend.inner.simulateTap(alphaBtn)
      XCTAssertEqual(counter.counts["Gamma"], 1, "Gamma must remain skipped across subsequent selection switches")

      // Dynamic ForEach inside List(selection:) must still update its row decoration on selection change.
      struct DynamicListApp: View {
        @State private var selection: Int? = 0
        var body: some View {
          VStack {
            List(selection: $selection) {
              ForEach([0, 1], id: \.self) { idx in
                Text("Row \(idx)").tag(idx)
              }
            }
            Button("Select 1") { selection = 1 }
          }
        }
      }
      let dynBackend = FakeNativeBackend()
      let dynRenderer = NativeRenderer(backend: dynBackend, root: AnyView(DynamicListApp()))
      dynRenderer.mount()
      guard let vlID = dynBackend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key,
        let selectBtnID = dynBackend.liveNodes.first(where: {
          $0.value.kind == .button && $0.value.props.text == "Select 1"
        })?.key
      else {
        return XCTFail("Expected virtual list and Select 1 button")
      }
      guard let row1Before = dynBackend.onBindVirtualRow?(vlID, 101, 1) else {
        return XCTFail("Expected bound virtual row 1")
      }
      XCTAssertNotEqual(dynBackend.liveNodes[row1Before]?.props.background, Color.accentColor)
      dynBackend.simulateTap(selectBtnID)
      guard let row1After = dynBackend.onBindVirtualRow?(vlID, 101, 1) else {
        return XCTFail("Expected rebound virtual row 1")
      }
      XCTAssertEqual(
        dynBackend.liveNodes[row1After]?.props.background,
        Color.accentColor,
        "ForEach virtual row must update selection decoration when List(selection:) changes"
      )
    }
  }

  func testOnDisappearMutatingUnmountedStateDoesNotTriggerRedundantRender() {
    MainActor.assumeIsolated {
      final class RenderCounter {
        var rootEvals = 0
      }

      struct DeadStateDetail: View {
        @State private var localActive = true
        var body: some View {
          Text("Dead Detail \(localActive)")
            .onDisappear { localActive = false }
        }
      }

      struct DeadStateRoot: View {
        @State private var showDetail = true
        let counter: RenderCounter
        var body: some View {
          let _ = { counter.rootEvals += 1 }()
          VStack {
            Button("Toggle") { showDetail.toggle() }
            if showDetail {
              DeadStateDetail()
            } else {
              Text("Replacement")
            }
          }
        }
      }

      let deadCounter = RenderCounter()
      let deadBackend = FakeNativeBackend()
      let deadRenderer = NativeRenderer(
        backend: deadBackend,
        root: AnyView(DeadStateRoot(counter: deadCounter))
      )
      deadRenderer.mount()
      XCTAssertEqual(deadCounter.rootEvals, 1)

      guard let toggleID = deadBackend.liveNodes.first(where: { $0.value.kind == .button })?.key else {
        return XCTFail("Expected Toggle button")
      }
      deadBackend.resetHistory()
      deadBackend.simulateTap(toggleID)
      XCTAssertEqual(
        deadCounter.rootEvals, 2,
        "Unmounted view's onDisappear writing its own dead @State must not schedule a redundant render pass"
      )
      XCTAssertEqual(deadBackend.batches.count, 1)

      // Conversely, onDisappear mutating a live ancestor's @State must invalidate and render.
      struct LiveStateDetail: View {
        @Binding var disappearCount: Int
        var body: some View {
          Text("Live Detail")
            .onDisappear { disappearCount += 1 }
        }
      }

      struct LiveStateRoot: View {
        @State private var showDetail = true
        @State private var disappearCount = 0
        var body: some View {
          VStack {
            Text("Disappeared: \(disappearCount)")
            Button("Hide") { showDetail = false }
            if showDetail {
              LiveStateDetail(disappearCount: $disappearCount)
            }
          }
        }
      }

      let liveBackend = FakeNativeBackend()
      let liveRenderer = NativeRenderer(backend: liveBackend, root: AnyView(LiveStateRoot()))
      liveRenderer.mount()
      guard let hideID = liveBackend.liveNodes.first(where: { $0.value.kind == .button })?.key else {
        return XCTFail("Expected Hide button")
      }
      liveBackend.simulateTap(hideID)
      liveRenderer.renderIfNeeded()
      XCTAssertTrue(
        liveBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Disappeared: 1" },
        "onDisappear mutating a live ancestor's @State must still update the rendered tree"
      )
    }
  }

  func testNativeProgressViewMountsDirectlyWithoutFallbackSpinnerOrTimers() {
    MainActor.assumeIsolated {
      final class TrackingBackend: NativeNodeBackend {
        let inner = FakeNativeBackend()
        var requestRenderCalls = 0
        var onTap: ((NativeNodeID) -> Void)? { get { inner.onTap } set { inner.onTap = newValue } }
        var onLinkTap: ((NativeNodeID, Int) -> Void)? { get { inner.onLinkTap } set { inner.onLinkTap = newValue } }
        var onHover: ((NativeNodeID, Bool) -> Void)? { get { inner.onHover } set { inner.onHover = newValue } }
        var onSecondaryTap: ((NativeNodeID, Point) -> Void)? { get { inner.onSecondaryTap } set { inner.onSecondaryTap = newValue } }
        var onDrag: ((NativeNodeID, Int, Point, Point) -> Void)? { get { inner.onDrag } set { inner.onDrag = newValue } }
        var onNodeSizeChanged: ((NativeNodeID, Size) -> Void)? { get { inner.onNodeSizeChanged } set { inner.onNodeSizeChanged = newValue } }
        var onTextChanged: ((NativeNodeID, String) -> Void)? { get { inner.onTextChanged } set { inner.onTextChanged = newValue } }
        var onBoolChanged: ((NativeNodeID, Bool) -> Void)? { get { inner.onBoolChanged } set { inner.onBoolChanged = newValue } }
        var onDoubleChanged: ((NativeNodeID, Double) -> Void)? { get { inner.onDoubleChanged } set { inner.onDoubleChanged = newValue } }
        var onIntChanged: ((NativeNodeID, Int) -> Void)? { get { inner.onIntChanged } set { inner.onIntChanged = newValue } }
        var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)? { get { inner.onScrollGeometryChanged } set { inner.onScrollGeometryChanged = newValue } }
        var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)? { get { inner.onBindVirtualRow } set { inner.onBindVirtualRow = newValue } }
        var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get { inner.onRecycleVirtualRow } set { inner.onRecycleVirtualRow = newValue } }
        var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)? { get { inner.onTeardownVirtualRow } set { inner.onTeardownVirtualRow = newValue } }
        var environment: EnvironmentValues { inner.environment }
        func apply(_ mutations: [NativeMutation]) { inner.apply(mutations) }
        func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) { inner.batchSetFrames(updates) }
        func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) { inner.setScrollContentSize(scrollID, size: size) }
        func requestRender(_ render: @escaping () -> Void) -> Bool {
          requestRenderCalls += 1
          return true
        }
      }

      struct ProgressDemo: View {
        var body: some View {
          VStack(spacing: 8) {
            ProgressView()
            ProgressView(value: 0.4)
          }
        }
      }

      let backend = TrackingBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(ProgressDemo()))
      renderer.mount()

      let progressNodes = backend.inner.liveNodes.values.filter { $0.kind == .progress }
      XCTAssertEqual(progressNodes.count, 2, "Both indeterminate and determinate ProgressViews must mount as .progress")
      XCTAssertTrue(progressNodes.contains { $0.props.isIndeterminate })
      XCTAssertTrue(progressNodes.contains { !$0.props.isIndeterminate && abs($0.props.doubleValue - 0.4) < 0.001 })
      XCTAssertFalse(
        backend.inner.liveNodes.values.contains { $0.kind == .shape },
        "Native ProgressView must not evaluate fallback spinner/GeometryReader shapes"
      )
      XCTAssertEqual(
        backend.inner.liveNodes.count, 3,
        "Expected only outer root container + 2 native .progress nodes (wrapper containers flattened)"
      )
      XCTAssertEqual(
        backend.requestRenderCalls, 0,
        "Native indeterminate ProgressView must not trigger fallback repeatForever animation renders on mount"
      )
    }
  }

  func testScrollViewAxisChangeReplacesNodeInsteadOfMutatingInPlace() {
    MainActor.assumeIsolated {
      struct AxisToggleView: View {
        @State private var horizontal = true
        var body: some View {
          VStack {
            Button("Flip") { horizontal.toggle() }
            ScrollView(horizontal ? .horizontal : .vertical) {
              Text(horizontal ? "Horizontal Content" : "Vertical Content")
            }
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(AxisToggleView()))
      renderer.mount()

      guard let firstScroll = backend.liveNodes.first(where: { $0.value.kind == .scrollView }),
        let flipButtonID = backend.liveNodes.first(where: { $0.value.kind == .button })?.key
      else {
        return XCTFail("Expected initial .scrollView and Flip button")
      }
      XCTAssertEqual(firstScroll.value.props.scrollAxes, .horizontal)

      backend.simulateTap(flipButtonID)

      guard let secondScroll = backend.liveNodes.first(where: { $0.value.kind == .scrollView }) else {
        return XCTFail("Expected .scrollView after axis flip")
      }
      XCTAssertEqual(secondScroll.value.props.scrollAxes, .vertical)
      XCTAssertNotEqual(
        secondScroll.key, firstScroll.key,
        "Changing scrollAxes must replace the mounted .scrollView node instead of mutating live axis orientation in place"
      )
      XCTAssertNil(backend.liveNodes[firstScroll.key], "Old .scrollView node must be removed")
    }
  }

  func testNestedOpacityDoesNotCompoundAcrossNativeDescendants() {
    MainActor.assumeIsolated {
      struct DisabledSectionFixture: View {
        @State var isEnabled = false
        var body: some View {
          VStack(spacing: 8) {
            Button("Toggle") { isEnabled.toggle() }
            VStack(spacing: 6) {
              VStack(spacing: 4) {
                HStack(spacing: 8) {
                  Text("Primary Label")
                  Text("Extra Dim").opacity(0.5)
                }
              }
            }
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1.0 : 0.45)
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(DisabledSectionFixture()))
      renderer.mount()

      // Collect all ancestors from a node up to root to compute effective native composited opacity.
      @MainActor
      func effectiveOpacity(of targetID: NativeNodeID) -> Double {
        var parentByChild: [NativeNodeID: NativeNodeID] = [:]
        for (parent, kids) in backend.childrenByParent {
          for k in kids { parentByChild[k] = parent }
        }
        var product = 1.0
        var cur: NativeNodeID? = targetID
        while let nid = cur {
          if let node = backend.liveNodes[nid] {
            product *= node.props.opacity
          }
          cur = parentByChild[nid]
        }
        return product
      }

      guard let primaryText = backend.liveNodes.first(where: { $0.value.props.text == "Primary Label" }),
        let extraDimText = backend.liveNodes.first(where: { $0.value.props.text == "Extra Dim" }),
        let toggleBtnID = backend.liveNodes.first(where: { $0.value.kind == .button })?.key
      else {
        return XCTFail("Expected Primary Label, Extra Dim, and Toggle button")
      }

      // Disabled section: opacity 0.45 is applied once on the outer section container,
      // NOT compounded across intermediate VStack / HStack / Text nodes.
      XCTAssertEqual(primaryText.value.props.opacity, 1.0, accuracy: 0.001)
      XCTAssertEqual(effectiveOpacity(of: primaryText.key), 0.45, accuracy: 0.001)
      XCTAssertEqual(extraDimText.value.props.opacity, 0.5, accuracy: 0.001)
      XCTAssertEqual(effectiveOpacity(of: extraDimText.key), 0.45 * 0.5, accuracy: 0.001)

      let dimmedContainers = backend.liveNodes.values.filter { abs($0.props.opacity - 0.45) < 0.001 }
      XCTAssertEqual(dimmedContainers.count, 1, "Only the single outermost disabled container should carry opacity 0.45")

      // Enabling restores effective opacity to 1.0 (and 0.5 for the explicitly dimmed child).
      backend.simulateTap(toggleBtnID)
      renderer.renderIfNeeded()
      guard let primaryEnabled = backend.liveNodes.first(where: { $0.value.props.text == "Primary Label" }),
        let extraDimEnabled = backend.liveNodes.first(where: { $0.value.props.text == "Extra Dim" })
      else {
        return XCTFail("Expected Primary Label and Extra Dim after enabling")
      }
      XCTAssertEqual(effectiveOpacity(of: primaryEnabled.key), 1.0, accuracy: 0.001)
      XCTAssertEqual(effectiveOpacity(of: extraDimEnabled.key), 0.5, accuracy: 0.001)

      // Disabling again re-applies 0.45 once without compounding.
      backend.simulateTap(toggleBtnID)
      renderer.renderIfNeeded()
      guard let primaryDisabled = backend.liveNodes.first(where: { $0.value.props.text == "Primary Label" }),
        let extraDimDisabled = backend.liveNodes.first(where: { $0.value.props.text == "Extra Dim" })
      else {
        return XCTFail("Expected Primary Label and Extra Dim after re-disabling")
      }
      XCTAssertEqual(effectiveOpacity(of: primaryDisabled.key), 0.45, accuracy: 0.001)
      XCTAssertEqual(effectiveOpacity(of: extraDimDisabled.key), 0.45 * 0.5, accuracy: 0.001)
    }
  }

  func testTintedGlassEffectPreservesBaseContrastForUpdatePill() {
    MainActor.assumeIsolated {
      struct UpdatePillFixture: View {
        let scheme: ColorScheme
        var body: some View {
          HStack(spacing: 8) {
            Text("v1.2.3")
            Button(action: {}) {
              Text("Update")
                .padding(.horizontal, 8)
                .frame(height: 24)
            }
            .buttonStyle(.plain)
            .background(Color.blue.opacity(0.22), in: Capsule())
          }
          .foregroundStyle(Color.blue)
          .padding(.leading, 12)
          .padding(.trailing, 4)
          .frame(height: 32)
          .glassEffect(.regular.tint(Color.blue.opacity(0.16)).interactive(), in: Capsule())
          .fixedSize()
          .preferredColorScheme(scheme)
        }
      }

      // Light mode: 16% blue tint blended over light glass produces soft pale ice-blue,
      // never saturated Color.blue that makes blue text invisible.
      let lightBackend = FakeNativeBackend()
      let lightRenderer = NativeRenderer(backend: lightBackend, root: AnyView(UpdatePillFixture(scheme: .light)))
      lightRenderer.mount()

      guard let lightGlass = lightBackend.liveNodes.values.first(where: { $0.props.isGlassSurface }),
        let lightBg = lightGlass.props.background
      else {
        return XCTFail("Expected light-mode tinted glass surface node")
      }
      XCTAssertGreaterThan(lightBg.red, 0.70, "Light tinted glass must retain pale glass base so blue text stays legible")
      XCTAssertGreaterThan(lightBg.green, 0.80)
      XCTAssertGreaterThan(lightBg.blue, 0.90)

      let lightTitle = lightBackend.liveNodes.values.first { $0.props.text == "v1.2.3" }
      let lightAction = lightBackend.liveNodes.values.first { $0.props.text == "Update" }
      XCTAssertNotNil(lightTitle?.props.foreground)
      XCTAssertNotNil(lightAction?.props.foreground)
      XCTAssertLessThan(lightTitle?.props.foreground?.red ?? 1.0, 0.15)
      XCTAssertLessThan(lightAction?.props.foreground?.red ?? 1.0, 0.15)

      // Dark mode: 16% blue tint blended over dark glass produces deep navy,
      // keeping bright Color.blue text clearly readable.
      let darkBackend = FakeNativeBackend()
      let darkRenderer = NativeRenderer(backend: darkBackend, root: AnyView(UpdatePillFixture(scheme: .dark)))
      darkRenderer.mount()

      guard let darkGlass = darkBackend.liveNodes.values.first(where: { $0.props.isGlassSurface }),
        let darkBg = darkGlass.props.background
      else {
        return XCTFail("Expected dark-mode tinted glass surface node")
      }
      XCTAssertLessThan(darkBg.red, 0.20, "Dark tinted glass must stay dark navy so bright blue text stays legible")
      XCTAssertLessThan(darkBg.green, 0.30)
      XCTAssertLessThan(darkBg.blue, 0.45)
    }
  }

  func testDefaultButtonUsesMacOSBorderedStyleWhenNativeDefaultButtonDisabled() {
    MainActor.assumeIsolated {
      struct ButtonsFixture: View {
        var body: some View {
          HStack(spacing: 8) {
            Button("Add App…") {}
            Button("Clear…", role: .destructive) {}
            Button("Compact") {}.controlSize(.small)
          }
          .environment(\.usesNativeDefaultButton, false)
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(ButtonsFixture()))
      renderer.mount()

      let buttons = backend.liveNodes.values.filter { $0.kind == .button }
      XCTAssertEqual(buttons.count, 3)
      for btn in buttons {
        XCTAssertTrue(
          btn.props.isStyledButton,
          "Plain Button must route through DefaultButtonStyle (flat host template) when usesNativeDefaultButton is false"
        )
      }

      let regularBg = backend.liveNodes.first { id, entry in
        guard entry.props.cornerRadius == 6 && entry.props.background != nil,
          let f = backend.nodeFrames[id]
        else { return false }
        return f.height >= 23.5
      }
      XCTAssertNotNil(regularBg, "Regular default button must emit macOS 24pt height and 6pt cornerRadius chrome")

      let smallBg = backend.liveNodes.first { id, entry in
        guard entry.props.cornerRadius == 5 && entry.props.background != nil,
          let f = backend.nodeFrames[id]
        else { return false }
        return f.height >= 19.5 && f.height <= 22.5
      }
      XCTAssertNotNil(smallBg, "Small controlSize default button must emit macOS 20pt height and 5pt cornerRadius")

      let destructiveLabel = backend.liveNodes.values.first { $0.props.text == "Clear…" }
      XCTAssertGreaterThan(destructiveLabel?.props.foreground?.red ?? 0, 0.7)
    }
  }

  func testAspectRatioFitResolvesSquareDimensionsForCustomShapePreviewCard() {
    MainActor.assumeIsolated {
      struct SquareDots: Shape {
        func path(in rect: CGRect) -> Path {
          var p = Path()
          p.addEllipse(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height))
          return p
        }
      }

      struct Fixture: View {
        var body: some View {
          VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
              ForEach(0..<5, id: \.self) { _ in
                VStack(spacing: 4) {
                  let card = RoundedRectangle(cornerRadius: 8, style: .continuous)
                  SquareDots()
                    .fill(Color.gray)
                    .background(card.fill(Color.white))
                    .overlay(card.strokeBorder(Color.black, lineWidth: 1))
                    .clipShape(card)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 72)
                  Text("8")
                }
                .frame(maxWidth: .infinity)
              }
            }
          }
          .frame(width: 600)
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 600, height: 300))
      renderer.mount()

      let squareCards = backend.liveNodes.filter { id, entry in
        guard entry.props.clipped && entry.props.cornerRadius == 8,
          let f = backend.nodeFrames[id]
        else { return false }
        return abs(f.width - 72) < 0.5 && abs(f.height - 72) < 0.5
      }
      XCTAssertEqual(squareCards.count, 5, "All 5 aspectRatio(1, .fit).frame(maxWidth: 72) cards must resolve to 72x72 squares")

      let dotPaths = backend.liveNodes.values.filter { $0.kind == .path }
      XCTAssertEqual(dotPaths.count, 5)
      for pathNode in dotPaths {
        let ys = stride(from: 2, to: pathNode.props.pathCommands.count, by: 3).map { pathNode.props.pathCommands[$0] }
        XCTAssertGreaterThan(ys.max() ?? 0, 60, "Custom Shape path(in:) must receive 72pt height, not fallback 24pt")
      }
    }
  }

  func testPopoverPresentedFromGroupedFormDoesNotInheritFormLabeledTextField() {
    MainActor.assumeIsolated {
      struct Fixture: View {
        @State var query = ""
        var body: some View {
          Form {
            Section("Apps") {
              Button("Add App…") {}
                .popover(isPresented: .constant(true), arrowEdge: .bottom) {
                  VStack(spacing: 0) {
                    TextField("Search apps…", text: $query)
                      .textFieldStyle(.roundedBorder)
                      .padding(8)
                  }
                  .frame(width: 220, height: 240)
                }
            }
          }
          .formStyle(.grouped)
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 600, height: 480))
      renderer.mount()

      let searchFieldEntries = backend.liveNodes.filter {
        $0.value.kind == .textField && $0.value.props.placeholder == "Search apps…"
      }
      XCTAssertEqual(searchFieldEntries.count, 1, "Popover should mount a single rounded-border search TextField")
      if let tfID = searchFieldEntries.first?.key,
        let tfFrame = absFrame(tfID, in: backend),
        let overlayID = backend.overlayRootIDs.first,
        let overlayFrame = absFrame(overlayID, in: backend)
      {
        XCTAssertEqual(tfFrame.minX - overlayFrame.minX, 8, accuracy: 0.5, "Outer .padding(8) must inset TextField by 8pt inside popover")
        XCTAssertEqual(tfFrame.width, 204, accuracy: 1.0, "TextField fills 220pt popover width minus 16pt horizontal padding")
      }

      let duplicatedLabels = backend.liveNodes.values.filter {
        $0.kind == .text && $0.props.text == "Search apps…"
      }
      XCTAssertTrue(
        duplicatedLabels.isEmpty,
        "TextField inside a Popover presented from a grouped Form must not render a duplicate leading Form label"
      )
    }
  }

  func testNavigationSplitViewEmbeddedNavigationStackBehavior() {
    MainActor.assumeIsolated {
      struct DismissableDetail: View {
        @Environment(\.dismiss) private var dismiss
        var body: some View {
          VStack(alignment: .leading, spacing: 10) {
            Text("Pushed Detail Destination")
            Button("Close via Dismiss") {
              dismiss()
            }
          }
          .padding(16)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .navigationTitle("Inspector Detail")
        }
      }

      struct Fixture: View {
        @State var sel: String? = "buttons"
        @State var tab = 0
        var body: some View {
          NavigationSplitView {
            List(selection: $sel) {
              Text("Buttons").tag("buttons")
              Text("NavTabs").tag("nav")
            }
          } detail: {
            VStack(alignment: .leading, spacing: 0) {
              Text("Detail Header")
              ScrollView(.vertical) {
                if sel == "nav" {
                  VStack(alignment: .leading, spacing: 20) {
                    TabView(selection: $tab) {
                      Text("Tab0").tabItem { Label("Overview", systemImage: "house") }.tag(0)
                      Text("Tab1").tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
                    }
                    .frame(height: 190)

                    VStack(alignment: .leading, spacing: 12) {
                      NavigationStack {
                        VStack(alignment: .leading, spacing: 12) {
                          Text("Root View inside NavigationStack")
                          NavigationLink("Open Inspector Detail →") {
                            DismissableDetail()
                          }
                          .buttonStyle(.borderedProminent)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .navigationTitle("Root")
                      }
                      .frame(height: 170)
                      .overlay {
                        RoundedRectangle(cornerRadius: 8)
                          .strokeBorder(Color.gray.opacity(0.25), lineWidth: 1)
                      }
                    }
                    .padding(16)
                    .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay {
                      RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.gray.opacity(0.22), lineWidth: 1)
                    }
                  }
                } else {
                  Text("Buttons Page")
                }
              }
            }
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 900, height: 600))
      renderer.mount()

      @MainActor func allTexts() -> [String] {
        backend.liveNodes.values.compactMap { $0.kind == .text ? $0.props.text : nil }
      }
      @MainActor func findButton(containing label: String) -> NativeNodeID? {
        let nodes = backend.liveNodes
        let children = backend.childrenByParent
        func has(_ n: NativeNodeID) -> Bool {
          if nodes[n]?.props.text == label { return true }
          return (children[n] ?? []).contains { has($0) }
        }
        return nodes.first { id, node in node.kind == .button && has(id) }?.key
      }

      // 1. Buttons page has no navigation title and no leftover header bar.
      XCTAssertTrue(allTexts().contains("Buttons Page"))
      XCTAssertFalse(allTexts().contains("Root"))

      // 2. Switch sidebar to NavTabs: "Root" appears once in NavigationSplitView header, not duplicated inside card.
      let navRow = findButton(containing: "NavTabs")
      XCTAssertNotNil(navRow)
      backend.simulateTap(navRow!)

      let rootTexts = allTexts()
      XCTAssertEqual(rootTexts.filter { $0 == "Root" }.count, 1)
      XCTAssertTrue(rootTexts.contains("Detail Header"))
      XCTAssertTrue(rootTexts.contains("Root View inside NavigationStack"))
      XCTAssertTrue(rootTexts.contains("Tab0"))

      // Desktop TabView renders macOS NSTabView enclosing box (cornerRadius 6, border 1) straddling top tab strip.
      let hasTabBox = backend.liveNodes.contains { id, entry in
        entry.props.cornerRadius == 6 && entry.props.borderWidth == 1
          && (backend.nodeFrames[id]?.minY ?? 0) >= 10
      }
      XCTAssertTrue(hasTabBox, "Desktop TabView should render a bordered macOS box offset by half the tab strip height")

      // NavigationLink honors .buttonStyle(.borderedProminent) (white label text, not overridden by .bordered).
      var linkForeground: Color? = nil
      for entry in backend.liveNodes.values where entry.kind == .text && entry.props.text == "Open Inspector Detail →" {
        linkForeground = entry.props.foreground
        break
      }
      XCTAssertEqual(linkForeground?.red ?? 0, 1.0, accuracy: 0.01)
      XCTAssertEqual(linkForeground?.green ?? 0, 1.0, accuracy: 0.01)
      XCTAssertEqual(linkForeground?.blue ?? 0, 1.0, accuracy: 0.01)

      // Outer .frame(height: 170) preserves inner .topLeading placement of "Root View inside NavigationStack".
      if let rootLabelID = backend.liveNodes.first(where: { $0.value.props.text == "Root View inside NavigationStack" })?.key,
        let detailHeaderID = backend.liveNodes.first(where: { $0.value.props.text == "Detail Header" })?.key,
        let rootF = absFrame(rootLabelID, in: backend),
        let headerF = absFrame(detailHeaderID, in: backend)
      {
        XCTAssertLessThan(rootF.minX - headerF.minX, 60, "Inner .topLeading content must stay aligned to leading edge")
      }

      // 3. Tap NavigationLink -> replaces NavigationSplitView detail column with pushed destination and header "< Inspector Detail".
      let linkBtn = findButton(containing: "Open Inspector Detail →")
      XCTAssertNotNil(linkBtn)
      backend.simulateTap(linkBtn!)

      let pushedTexts = allTexts()
      XCTAssertEqual(pushedTexts.filter { $0 == "Inspector Detail" }.count, 1)
      XCTAssertTrue(pushedTexts.contains("Pushed Detail Destination"))
      XCTAssertFalse(pushedTexts.contains("Detail Header"))
      XCTAssertFalse(pushedTexts.contains("Tab0"))
      XCTAssertTrue(pushedTexts.contains("Buttons"))

      // 4. Tap macOS Back button -> pops back to root detail pane.
      var backBtn: NativeNodeID? = nil
      for (id, entry) in backend.liveNodes
      where entry.kind == .button && entry.props.accessibilityLabel == "Back" {
        backBtn = id
        break
      }
      XCTAssertNotNil(backBtn)
      backend.simulateTap(backBtn!)

      XCTAssertTrue(allTexts().contains("Detail Header"))
      XCTAssertTrue(allTexts().contains("Root View inside NavigationStack"))
      XCTAssertEqual(allTexts().filter { $0 == "Root" }.count, 1)
      XCTAssertFalse(allTexts().contains("Pushed Detail Destination"))

      // 5. Push again and pop via @Environment(\.dismiss).
      backend.simulateTap(findButton(containing: "Open Inspector Detail →")!)
      XCTAssertTrue(allTexts().contains("Pushed Detail Destination"))
      let dismissBtn = findButton(containing: "Close via Dismiss")
      XCTAssertNotNil(dismissBtn)
      backend.simulateTap(dismissBtn!)
      XCTAssertTrue(allTexts().contains("Root View inside NavigationStack"))

      // 6. Push again, then click a different sidebar item -> resets detail stack and clears header title.
      backend.simulateTap(findButton(containing: "Open Inspector Detail →")!)
      XCTAssertTrue(allTexts().contains("Pushed Detail Destination"))
      backend.simulateTap(findButton(containing: "Buttons")!)

      let afterSidebarTexts = allTexts()
      XCTAssertTrue(afterSidebarTexts.contains("Buttons Page"))
      XCTAssertFalse(afterSidebarTexts.contains("Pushed Detail Destination"))
      XCTAssertFalse(afterSidebarTexts.contains("Inspector Detail"))
      XCTAssertFalse(afterSidebarTexts.contains("Root"))
    }
  }

  func testSettingsPageColumnLayoutAndVStackSidebarWidth() {
    MainActor.assumeIsolated {
      struct ColumnLayout: Layout {
        var spacing: CGFloat
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          let childProposal = ProposedViewSize(width: proposal.width, height: nil)
          var maxW: CGFloat = 0
          var totalH: CGFloat = 0
          for (i, sub) in subviews.enumerated() {
            let sz = sub.sizeThatFits(childProposal)
            if i > 0 { totalH += sz.height <= 2 ? spacing / 2 : spacing }
            maxW = max(maxW, sz.width)
            totalH += sz.height
          }
          return CGSize(width: maxW, height: totalH)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          let childProposal = ProposedViewSize(width: bounds.width, height: nil)
          var y = bounds.minY
          var prevWasRule = false
          for (i, sub) in subviews.enumerated() {
            let sz = sub.sizeThatFits(childProposal)
            let isRule = sz.height > 0 && sz.height <= 2
            if i > 0 { y += (prevWasRule || isRule) ? spacing / 2 : spacing }
            sub.place(
              at: CGPoint(x: bounds.minX, y: y),
              anchor: .topLeading,
              proposal: ProposedViewSize(width: bounds.width, height: sz.height)
            )
            y += sz.height
            prevWasRule = isRule
          }
        }
      }

      struct SwatchRowLayout: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          let limit = proposal.width ?? .infinity
          var x: CGFloat = 0
          var y: CGFloat = 0
          var rowH: CGFloat = 0
          var maxW: CGFloat = 0
          for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > 0 && x + 6 + sz.width > limit {
              y += rowH + 6
              x = 0
              rowH = 0
            }
            x = x > 0 ? x + 6 + sz.width : sz.width
            rowH = max(rowH, sz.height)
            maxW = max(maxW, x)
          }
          return CGSize(width: maxW, height: y + rowH)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          let limit = bounds.width
          var x: CGFloat = 0
          var y = bounds.minY
          var rowH: CGFloat = 0
          for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > limit {
              y += rowH + 6
              x = 0
              rowH = 0
            }
            sub.place(at: CGPoint(x: bounds.minX + x, y: y), anchor: .topLeading, proposal: ProposedViewSize(sz))
            x += sz.width + 6
            rowH = max(rowH, sz.height)
          }
        }
      }

      struct Fixture: View {
        var body: some View {
          HStack(spacing: 0) {
            // Portable NavSidebar pattern: VStack of fixed-width header + fixed-width sidebar body.
            VStack(spacing: 0) {
              Text("Brand").frame(width: 212, height: 38).clipped()
              Text("Nav").frame(width: 212).frame(maxHeight: .infinity).clipped()
                .overlay(alignment: .trailing) { Color.clear.frame(width: 6) }
            }
            .frame(maxHeight: .infinity)

            // WorkbenchSettingsView: NavRail (160) + SettingsPage (640 maxWidth, 28 horizontal padding).
            HStack(spacing: 0) {
              Text("Rail").frame(width: 160).frame(maxHeight: .infinity)
                .overlay(alignment: .trailing) { Color.clear.frame(width: 6) }
              ScrollView(.vertical) {
                ColumnLayout(spacing: 24) {
                  HStack {
                    Text("Theme")
                    Spacer(minLength: 0)
                    SwatchRowLayout {
                      ForEach(0..<6, id: \.self) { idx in
                        Text("S\(idx)").frame(width: 42, height: 28)
                      }
                    }
                  }
                  Rectangle().fill(Color.gray).frame(maxWidth: .infinity).frame(height: 1)
                  HStack {
                    Text("Mode")
                    Spacer(minLength: 0)
                    Text("System")
                  }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.vertical, 24)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, alignment: .top)
              }
              .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 1200, height: 700))
      renderer.mount()

      // 1. Divider sits inside the maxWidth=640 column, inset by horizontal padding and separated by 12pt spacing.
      guard let themeID = backend.liveNodes.first(where: { $0.value.props.text == "Theme" })?.key,
        let modeID = backend.liveNodes.first(where: { $0.value.props.text == "Mode" })?.key,
        let themeF = absFrame(themeID, in: backend),
        let modeF = absFrame(modeID, in: backend)
      else {
        return XCTFail("Expected Theme and Mode labels")
      }
      // Sidebar (212) + Rail (160) + horizontal padding (28) <= themeF.minX.
      XCTAssertGreaterThanOrEqual(themeF.minX, 212 + 160 + 28 - 1)
      XCTAssertGreaterThan(modeF.minY, themeF.maxY + 20)

      let dividerEntry = backend.liveNodes.first { id, entry in
        guard entry.kind == .shape, let f = backend.nodeFrames[id] else { return false }
        return abs(f.height - 1) < 0.5 && f.width > 400
      }
      XCTAssertNotNil(dividerEntry, "Expected 1pt horizontal divider spanning the settings column")
      if let divID = dividerEntry?.key, let divF = absFrame(divID, in: backend) {
        XCTAssertLessThanOrEqual(divF.width, 640.5, "Column width must respect maxWidth == 640")
      }

      // 2. All 6 theme swatches fit on a single row (same y coordinate) because VStack sidebar width (212)
      //    was subtracted instead of halving the 1200pt window width.
      let swatchFrames = (0..<6).compactMap { idx -> Rect? in
        guard let id = backend.liveNodes.first(where: { $0.value.props.text == "S\(idx)" })?.key else {
          return nil
        }
        return absFrame(id, in: backend)
      }
      XCTAssertEqual(swatchFrames.count, 6)
      let firstRowY = swatchFrames[0].minY
      XCTAssertTrue(
        swatchFrames.allSatisfy { abs($0.minY - firstRowY) < 0.5 },
        "All 6 swatches must stay on one row"
      )
    }
  }

  func testSingleChildFillHeightLayoutPropagatesFloorMinHeight() {
    MainActor.assumeIsolated {
      struct FillHeightLayout: Layout {
        let minHeight: CGFloat
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          guard let child = subviews.first else { return .zero }
          let natural = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
          return CGSize(width: proposal.width ?? natural.width, height: max(natural.height, minHeight))
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          subviews.first?.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
          )
        }
      }

      struct Fixture: View {
        var body: some View {
          VStack(spacing: 0) {
            Text("Toolbar").frame(height: 38)
            GeometryReader { proxy in
              ScrollView {
                FillHeightLayout(minHeight: proxy.size.height) {
                  VStack(spacing: 0) {
                    Text("Source").frame(height: 120)
                    Text("Result").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                  }
                  .frame(maxWidth: .infinity, alignment: .top)
                }
              }
            }
          }
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture()))
      renderer.resize(to: Size(width: 840, height: 560))
      renderer.mount()

      guard let scrollID = backend.liveNodes.first(where: { $0.value.kind == .scrollView })?.key else {
        return XCTFail("Expected ScrollView node")
      }
      XCTAssertEqual(backend.scrollContentSizes[scrollID]?.height ?? 0, 522, accuracy: 1.0)

      // Resize window taller -> scroll content height tracks new GeometryReader height dynamically.
      renderer.resize(to: Size(width: 840, height: 798))
      XCTAssertEqual(backend.scrollContentSizes[scrollID]?.height ?? 0, 760, accuracy: 1.0)
    }
  }

  func testTrailingAlignedCustomLayoutFitsWithinOwnBounds() {
    MainActor.assumeIsolated {
      // Mirrors a trailing-aligned swatch layout: rows align to `bounds.maxX - rowWidth`.
      struct TrailingSwatchLayout: Layout {
        var spacing: CGFloat = 6
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          let limit = proposal.width ?? .infinity
          var totalW: CGFloat = 0
          var totalH: CGFloat = 0
          var rowW: CGFloat = 0
          var rowH: CGFloat = 0
          for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if rowW > 0, rowW + spacing + sz.width > limit {
              totalW = max(totalW, rowW)
              totalH += rowH + spacing
              rowW = sz.width
              rowH = sz.height
            } else {
              rowW += (rowW > 0 ? spacing : 0) + sz.width
              rowH = max(rowH, sz.height)
            }
          }
          totalW = max(totalW, rowW)
          totalH += rowH
          return CGSize(width: totalW, height: totalH)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
          let limit = bounds.width
          var y = bounds.minY
          var start = 0
          while start < sizes.count {
            var end = start
            var rowW: CGFloat = 0
            var rowH: CGFloat = 0
            while end < sizes.count {
              let nextW = rowW > 0 ? rowW + spacing + sizes[end].width : sizes[end].width
              if rowW > 0, nextW > limit { break }
              rowW = nextW
              rowH = max(rowH, sizes[end].height)
              end += 1
            }
            var x = bounds.maxX - rowW
            for i in start..<end {
              subviews[i].place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(sizes[i])
              )
              x += sizes[i].width + spacing
            }
            y += rowH + spacing
            start = end
          }
        }
      }

      struct Fixture: View {
        let count: Int
        var body: some View {
          HStack(spacing: 10) {
            Text("Theme Style")
            Spacer(minLength: 0)
            TrailingSwatchLayout {
              ForEach(0..<count, id: \.self) { idx in
                Text("S\(idx)").frame(width: 42, height: 28)
              }
            }
          }
          .frame(maxWidth: 600, alignment: .leading)
        }
      }

      // Case 1: Single row of 6 swatches (fitted width = 6*42 + 5*6 = 282) trailing-aligned inside 600pt row.
      let singleBackend = FakeNativeBackend()
      let singleRenderer = NativeRenderer(backend: singleBackend, root: AnyView(Fixture(count: 6)))
      singleRenderer.resize(to: Size(width: 600, height: 80))
      singleRenderer.mount()

      let swatchFrames = (0..<6).compactMap { idx -> Rect? in
        guard let id = singleBackend.liveNodes.first(where: { $0.value.props.text == "S\(idx)" })?.key else {
          return nil
        }
        return absFrame(id, in: singleBackend)
      }
      XCTAssertEqual(swatchFrames.count, 6)
      let rowStartX = swatchFrames[0].minX
      let rowY = swatchFrames[0].minY
      for (idx, f) in swatchFrames.enumerated() {
        XCTAssertEqual(f.minX - rowStartX, Double(idx) * 48.0, accuracy: 0.5)
        XCTAssertEqual(f.minY, rowY, accuracy: 0.5)
        XCTAssertLessThanOrEqual(f.maxX, 600.5, "Swatch \(idx) must not overflow the 600pt row")
      }
      XCTAssertEqual(swatchFrames[5].minX - swatchFrames[0].minX, 5.0 * 48.0, accuracy: 0.5)

      // Case 2: Wrapping 6 swatches into 2 rows inside a narrow 300pt row (trailing-aligned).
      let wrapBackend = FakeNativeBackend()
      let wrapRenderer = NativeRenderer(backend: wrapBackend, root: AnyView(Fixture(count: 6)))
      wrapRenderer.resize(to: Size(width: 300, height: 120))
      wrapRenderer.mount()

      let wrapFrames = (0..<6).compactMap { idx -> Rect? in
        guard let id = wrapBackend.liveNodes.first(where: { $0.value.props.text == "S\(idx)" })?.key else {
          return nil
        }
        return absFrame(id, in: wrapBackend)
      }
      XCTAssertEqual(wrapFrames.count, 6)
      let row1Y = wrapFrames[0].minY
      let wrappedIndex = wrapFrames.firstIndex { $0.minY > row1Y + 20 }
      XCTAssertNotNil(wrappedIndex, "Swatches must wrap onto row 2 inside 300pt width")
      if let wrapIdx = wrappedIndex, wrapIdx > 0 {
        XCTAssertEqual(
          wrapFrames.last!.maxX,
          wrapFrames[wrapIdx - 1].maxX,
          accuracy: 0.5,
          "Row 2 must stay trailing-aligned with Row 1"
        )
      }
    }
  }

  func testFlowLayoutWithIntrinsicTextAndActionLinksLowersToNativeRows() {
    MainActor.assumeIsolated {
      // Mirrors TargetCorrectionFlowLayout: leading-aligned wrapping rows of intrinsic text & links.
      struct InlineFlowLayout: Layout {
        var hSpacing: CGFloat = 5
        var vSpacing: CGFloat = 5
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
          let maxW = proposal.width ?? .infinity
          var x: CGFloat = 0
          var y: CGFloat = 0
          var rowH: CGFloat = 0
          var maxRowW: CGFloat = 0
          for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > 0 && x + hSpacing + sz.width > maxW {
              maxRowW = max(maxRowW, x)
              y += rowH + vSpacing
              x = 0
              rowH = 0
            }
            x = x > 0 ? x + hSpacing + sz.width : sz.width
            rowH = max(rowH, sz.height)
          }
          maxRowW = max(maxRowW, x)
          return CGSize(width: proposal.width ?? maxRowW, height: y + rowH)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
          let maxW = max(1, bounds.width)
          var x = bounds.minX
          var y = bounds.minY
          var rowH: CGFloat = 0
          for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && (x - bounds.minX) + hSpacing + sz.width > maxW {
              y += rowH + vSpacing
              x = bounds.minX
              rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
            x += sz.width + hSpacing
            rowH = max(rowH, sz.height)
          }
        }
      }

      struct Fixture: View {
        let segments: [String]
        var body: some View {
          VStack(alignment: .leading, spacing: 0) {
            InlineFlowLayout {
              ForEach(Array(segments.enumerated()), id: \.offset) { _, word in
                Text(word)
                  .font(.system(size: 16))
                  .lineSpacing(8)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }

      let words = [
        "No", "translation", "targets", "are", "configured", "and", "enabled.",
        "Choose a target language", "or", "Configure translation targets"
      ]
      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(Fixture(segments: words)))
      renderer.resize(to: Size(width: 420, height: 200))
      renderer.mount()

      // Words wrap cleanly across >= 2 distinct vertical lines and stay within 420pt width.
      let wordFrames = words.compactMap { word -> Rect? in
        guard let id = backend.liveNodes.first(where: { $0.value.props.text == word })?.key else {
          return nil
        }
        return absFrame(id, in: backend)
      }
      XCTAssertEqual(wordFrames.count, words.count)
      let distinctRows = Set(wordFrames.map { Int($0.minY.rounded()) })
      XCTAssertGreaterThanOrEqual(distinctRows.count, 2, "Wrapping flow layout must place words onto >= 2 rows")
      XCTAssertTrue(wordFrames.allSatisfy { $0.maxX <= 421.0 }, "Wrapped words must stay within 420pt container width")
    }
  }

  func testLazyVStackAndLazyVGridSectionVirtualizesTenThousandRows() {
    MainActor.assumeIsolated {
      var evaluatedStackRows = 0
      struct DataGridLikeFixture: View {
        let onRow: () -> Void
        var body: some View {
          GeometryReader { bounds in
            ScrollView([.horizontal, .vertical]) {
              LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                  ForEach(0..<10_000, id: \.self) { idx in
                    let _ = onRow()
                    Text("Row \(idx)").frame(height: 32)
                  }
                } header: {
                  Text("Header").frame(height: 32)
                }
              }
              .frame(width: max(400, bounds.size.width))
            }
          }
          .frame(width: 454, height: 194)
        }
      }

      let stackBackend = FakeNativeBackend()
      let stackRenderer = NativeRenderer(
        backend: stackBackend,
        root: AnyView(DataGridLikeFixture(onRow: { evaluatedStackRows += 1 }))
      )
      stackRenderer.resize(to: Size(width: 454, height: 194))
      stackRenderer.mount()
      XCTAssertLessThan(evaluatedStackRows, 100, "LazyVStack Section must window 10,000 rows")
      XCTAssertGreaterThan(evaluatedStackRows, 0)

      var evaluatedGridRows = 0
      struct GridListLikeFixture: View {
        let onRow: () -> Void
        var body: some View {
          ScrollView {
            VStack(spacing: 0) {
              LazyVGrid(columns: [GridItem(.flexible(minimum: 0), spacing: 0)], spacing: 0) {
                ForEach([0..<10_000], id: \.self) { range in
                  Section {
                    ForEach(range, id: \.self) { idx in
                      let _ = onRow()
                      Text("Frame \(idx)").frame(height: 32)
                    }
                  } header: {
                    Text("Seq 1").frame(height: 28)
                  }
                }
              }
            }
          }
          .frame(width: 260, height: 162)
        }
      }

      let gridBackend = FakeNativeBackend()
      let gridRenderer = NativeRenderer(
        backend: gridBackend,
        root: AnyView(GridListLikeFixture(onRow: { evaluatedGridRows += 1 }))
      )
      gridRenderer.resize(to: Size(width: 260, height: 162))
      gridRenderer.mount()
      XCTAssertLessThan(evaluatedGridRows, 100, "LazyVGrid Section must window 10,000 rows")
      XCTAssertGreaterThan(evaluatedGridRows, 0)

      var evaluatedGroupedGridRows = 0
      struct GroupedThreeColGridFixture: View {
        let onRow: () -> Void
        var body: some View {
          ScrollView {
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 3),
              spacing: 0
            ) {
              ForEach(0..<100, id: \.self) { sec in
                Section {
                  ForEach(0..<100, id: \.self) { idx in
                    let _ = onRow()
                    Text("Frame \(sec * 100 + idx)")
                      .frame(maxWidth: .infinity, alignment: .leading)
                      .frame(height: 32)
                  }
                } header: {
                  Text("Sequence \(sec + 1)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 28)
                    .background(Color.gray)
                }
              }
            }
          }
          .frame(width: 380, height: 190)
        }
      }

      let groupedBackend = FakeNativeBackend()
      let groupedRenderer = NativeRenderer(
        backend: groupedBackend,
        root: AnyView(GroupedThreeColGridFixture(onRow: { evaluatedGroupedGridRows += 1 }))
      )
      groupedRenderer.resize(to: Size(width: 380, height: 190))
      groupedRenderer.mount()
      XCTAssertLessThan(evaluatedGroupedGridRows, 250, "100 grouped Sections in 3-col LazyVGrid must window sections and rows")
      XCTAssertGreaterThan(evaluatedGroupedGridRows, 0)
      let seq1ID = groupedBackend.liveNodes.first { $0.value.props.text == "Sequence 1" }?.key
      let f0ID = groupedBackend.liveNodes.first { $0.value.props.text == "Frame 0" }?.key
      let f1ID = groupedBackend.liveNodes.first { $0.value.props.text == "Frame 1" }?.key
      XCTAssertNotNil(seq1ID)
      XCTAssertNotNil(f0ID)
      XCTAssertNotNil(f1ID)
      if let seq1ID, let f0ID, let f1ID,
        let seq1Parent = groupedBackend.childrenByParent.first(where: { $0.value.contains(seq1ID) })?.key,
        let seq1Frame = absFrame(seq1Parent, in: groupedBackend),
        let f0Frame = absFrame(f0ID, in: groupedBackend),
        let f1Frame = absFrame(f1ID, in: groupedBackend)
      {
        XCTAssertGreaterThanOrEqual(seq1Frame.width, 350, "Section header bar must span full 3-column grid width")
        XCTAssertGreaterThanOrEqual(f0Frame.minY, seq1Frame.maxY - 1, "First grid cell must start below section header")
        XCTAssertLessThan(f0Frame.minX, 20, "First grid cell must start in column 0")
        XCTAssertGreaterThan(f1Frame.minX, f0Frame.maxX - 1, "Second grid cell must sit in column 1 next to Frame 0")
      }
    }
  }

  func testDisabledZStackBackdropFlattensLayoutWrappersAndPreservesDisabledSemantics() {
    MainActor.assumeIsolated {
      var buttonTaps = 0
      var cardTaps = 0

      struct BackdropButtonFixture: View {
        @State var isEnabled = false
        let onButtonTap: () -> Void
        let onCardTap: () -> Void

        var body: some View {
          VStack(spacing: 12) {
            Button("Toggle") {
              isEnabled.toggle()
            }
            ZStack {
              Rectangle()
                .fill(Color(red: 0.25, green: 0.5, blue: 0.75))
                .frame(width: 144, height: 76)
              Button("Sample") {
                onButtonTap()
              }
              .buttonStyle(.bordered)
            }
            .frame(width: 144, height: 76)
            .disabled(!isEnabled)

            VStack {
              Text("DisabledCard")
            }
            .frame(width: 120, height: 32)
            .onTapGesture {
              onCardTap()
            }
            .disabled(true)
          }
          .crossSwiftUIAppearance(.macOS27)
        }
      }

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(
        backend: backend,
        root: AnyView(
          BackdropButtonFixture(
            onButtonTap: { buttonTaps += 1 },
            onCardTap: { cardTaps += 1 }
          )
        )
      )
      renderer.resize(to: Size(width: 300, height: 260))
      renderer.mount()

      @MainActor
      func parentAndIndex(of target: NativeNodeID) -> (parent: NativeNodeID, index: Int)? {
        for (parent, kids) in backend.childrenByParent {
          if let idx = kids.firstIndex(of: target) {
            return (parent, idx)
          }
        }
        return nil
      }

      guard let toggleBtnID = backend.liveNodes.first(where: {
        $0.value.kind == .button && $0.value.props.text == "Toggle"
      })?.key,
        let sampleBtnID = backend.liveNodes.first(where: {
          $0.value.kind == .button && $0.value.props.text == "Sample"
        })?.key,
        let sampleTextID = backend.liveNodes.first(where: {
          $0.value.kind == .text && $0.value.props.text == "Sample"
        })?.key,
        let backdropID = backend.liveNodes.first(where: { id, entry in
          guard entry.kind == .shape, let f = backend.nodeFrames[id] else { return false }
          return abs(f.width - 144) < 0.5 && abs(f.height - 76) < 0.5
        })?.key
      else {
        return XCTFail("Expected Toggle button, Sample button, Sample label, and 144x76 backdrop shape")
      }

      // Disabled ZStack must NOT isolate the framed Rectangle backdrop inside an extra
      // single-child `.container`; Rectangle and Button stay direct siblings in paint order.
      guard let backdropSlot = parentAndIndex(of: backdropID),
        let buttonSlot = parentAndIndex(of: sampleBtnID)
      else {
        return XCTFail("Expected backdrop shape and Sample button to be mounted in a parent")
      }
      XCTAssertEqual(
        backdropSlot.parent, buttonSlot.parent,
        "Disabled framed backdrop shape and sibling button must share the same direct parent"
      )
      XCTAssertLessThan(
        backdropSlot.index, buttonSlot.index,
        "Backdrop shape must remain behind sibling button in parent child order"
      )

      // Inside the disabled styled button, layout wrappers flatten so the background shape
      // and label remain direct siblings under the button node.
      let buttonChildren = backend.childrenByParent[sampleBtnID] ?? []
      guard let btnBgIdx = buttonChildren.firstIndex(where: { backend.liveNodes[$0]?.kind == .shape }),
        let btnTextIdx = buttonChildren.firstIndex(of: sampleTextID)
      else {
        return XCTFail("Expected disabled button background shape and Sample text as direct children of button")
      }
      XCTAssertLessThan(btnBgIdx, btnTextIdx, "Button background shape must stay behind button label")

      // Disabled props and pointer/tap blocking remain intact on every descendant.
      XCTAssertEqual(backend.liveNodes[backdropID]?.props.enabled, false)
      XCTAssertEqual(backend.liveNodes[sampleBtnID]?.props.enabled, false)
      XCTAssertEqual(backend.liveNodes[sampleTextID]?.props.enabled, false)
      if let btnFrame = absFrame(sampleBtnID, in: backend) {
        let center = Point(x: btnFrame.minX + btnFrame.width * 0.5, y: btnFrame.minY + btnFrame.height * 0.5)
        renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 1.0))
        renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 1.05))
      }
      renderer.dispatchTap(sampleBtnID)
      XCTAssertEqual(buttonTaps, 0, "Disabled button must not activate on pointer or tap dispatch")

      // A disabled container carrying its own tap gesture still materializes as disabled and blocks taps.
      guard let disabledCardID = backend.liveNodes.first(where: {
        $0.value.kind == .container && $0.value.props.hasTapAction
      })?.key else {
        return XCTFail("Expected disabled container with tap gesture to remain materialized")
      }
      XCTAssertEqual(backend.liveNodes[disabledCardID]?.props.enabled, false)
      if let cardFrame = absFrame(disabledCardID, in: backend) {
        let center = Point(x: cardFrame.minX + cardFrame.width * 0.5, y: cardFrame.minY + cardFrame.height * 0.5)
        renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 1.1))
        renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 1.15))
      }
      XCTAssertEqual(cardTaps, 0, "Disabled container tap gesture must stay blocked")

      // Enabling keeps the exact same backdrop and button nodes as direct siblings and restores taps.
      backend.simulateTap(toggleBtnID)
      XCTAssertEqual(backend.liveNodes[backdropID]?.props.enabled, true)
      XCTAssertEqual(backend.liveNodes[sampleBtnID]?.props.enabled, true)
      XCTAssertEqual(backend.liveNodes[sampleTextID]?.props.enabled, true)
      XCTAssertEqual(parentAndIndex(of: backdropID)?.parent, parentAndIndex(of: sampleBtnID)?.parent)
      if let btnFrame = absFrame(sampleBtnID, in: backend) {
        let center = Point(x: btnFrame.minX + btnFrame.width * 0.5, y: btnFrame.minY + btnFrame.height * 0.5)
        renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 2.0))
        renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 2.05))
      }
      XCTAssertEqual(buttonTaps, 1, "Re-enabled button must activate normally")

      // Disabling again keeps direct sibling topology and blocks clicks again.
      backend.simulateTap(toggleBtnID)
      XCTAssertEqual(backend.liveNodes[sampleBtnID]?.props.enabled, false)
      if let afterBackdrop = parentAndIndex(of: backdropID),
        let afterButton = parentAndIndex(of: sampleBtnID)
      {
        XCTAssertEqual(afterBackdrop.parent, afterButton.parent)
        XCTAssertLessThan(afterBackdrop.index, afterButton.index)
      } else {
        XCTFail("Expected backdrop and button to stay mounted after disabling again")
      }
      if let btnFrame = absFrame(sampleBtnID, in: backend) {
        let center = Point(x: btnFrame.minX + btnFrame.width * 0.5, y: btnFrame.minY + btnFrame.height * 0.5)
        renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 3.0))
        renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 3.05))
      }
      XCTAssertEqual(buttonTaps, 1, "Re-disabled button must block taps again")
    }
  }
}
