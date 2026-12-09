import Foundation
import XCTest
#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

final class PerformanceBenchmarks: XCTestCase {
  func testPerfMonitorWarmupRingBufferAndPercentiles() {
    let monitor = PerfMonitor(capacity: 5, warmup: 2)
    for i in 1...8 {
      monitor.record(
        PerfSample(
          evaluateMs: Double(i),
          normalizeMs: 0.5,
          layoutMs: Double(i) * 2.0,
          diffMs: 0.2,
          backendMs: 0.3,
          commandCount: i,
          mutationCount: i * 2
        )
      )
    }
    let snap = monitor.snapshot()
    XCTAssertEqual(snap.totalPasses, 8)
    XCTAssertEqual(snap.warmupSkipped, 2)
    XCTAssertEqual(snap.sampleCount, 5)
    // Last 5 samples after 2 warmups are i = 4, 5, 6, 7, 8
    XCTAssertEqual(snap.evaluate.mean, 6.0, accuracy: 1e-6)
    XCTAssertEqual(snap.evaluate.p50, 6.0, accuracy: 1e-6)
    XCTAssertEqual(snap.evaluate.p95, 8.0, accuracy: 1e-6)
    XCTAssertEqual(snap.evaluate.max, 8.0, accuracy: 1e-6)
    XCTAssertEqual(snap.layout.max, 16.0, accuracy: 1e-6)
    XCTAssertEqual(snap.totalCommands, 3 + 4 + 5 + 6 + 7 + 8)
    XCTAssertEqual(snap.totalMutations, (3 + 4 + 5 + 6 + 7 + 8) * 2)

    monitor.reset()
    XCTAssertEqual(monitor.snapshot().sampleCount, 0)
    XCTAssertEqual(monitor.snapshot().totalPasses, 0)
  }

  private struct StaticRow: View, Equatable {
    let index: Int
    var body: some View {
      HStack(spacing: 8) {
        Text("Symbol \(index)")
        Spacer()
        Text("100.00")
      }
      .frame(width: 260, height: 22)
    }
  }

  private struct TickerCell: View {
    @State private var tick = 0
    var body: some View {
      HStack(spacing: 6) {
        Button("Tick") { tick += 1 }
        Text(String(format: "%.2f", 100.0 + Double(tick % 90) * 0.01))
          .foregroundStyle(tick % 2 == 0 ? Color.green : Color.red)
      }
      .frame(width: 260, height: 28)
    }
  }

  private struct DashboardView: View {
    let rowCount: Int
    var body: some View {
      VStack(spacing: 4) {
        TickerCell()
        ForEach(0..<rowCount, id: \.self) { i in
          StaticRow(index: i).equatable()
        }
      }
      .frame(width: 320, height: 800)
    }
  }

  func testHighFrequencyLocalTextUpdateBenchmark() throws {
    StateRegistry.shared.reset()
    var measureCalls = 0
    let layoutEngine = LayoutEngine(
      textMeasurer: { text, font in
        measureCalls += 1
        return Size(width: Double(text.count) * Double(font.size) * 0.6, height: Double(font.size) * 1.2)
      }
    )
    let monitor = PerfMonitor(capacity: 120, warmup: 4)
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(DashboardView(rowCount: 150)),
      size: Size(width: 320, height: 800),
      layoutEngine: layoutEngine
    )
    renderer.perfMonitor = monitor
    renderer.mount()

    let afterMountMeasures = measureCalls
    let tickButton = try XCTUnwrap(findNode(in: renderer.tree!, text: "Tick"))
    for _ in 0..<80 {
      renderer.performTap(tickButton.id)
    }
    let updateMeasures = measureCalls - afterMountMeasures
    let snap = monitor.snapshot()
    print(
      String(
        format:
          "[PERF] LocalTicker(150 rows x 80 ticks): total.p50=%.3fms total.p95=%.3fms layout.p50=%.3fms layout.p95=%.3fms measures=%d (mount=%d)",
        snap.total.p50, snap.total.p95, snap.layout.p50, snap.layout.p95,
        updateMeasures, afterMountMeasures
      )
    )
    XCTAssertEqual(snap.sampleCount, 76)
  }

  private struct ColorFlashView: View {
    @State private var active = false
    let count: Int
    var body: some View {
      VStack(spacing: 4) {
        Button("Flash") { active.toggle() }
        ForEach(0..<count, id: \.self) { i in
          Text("Stable Label \(i)")
            .foregroundStyle(active ? Color.blue : Color.primary)
        }
      }
      .frame(width: 320, height: 800)
    }
  }

  func testColorOnlyTextUpdateBenchmark() throws {
    StateRegistry.shared.reset()
    var measureCalls = 0
    let layoutEngine = LayoutEngine(
      textMeasurer: { text, font in
        measureCalls += 1
        return Size(width: Double(text.count) * Double(font.size) * 0.6, height: Double(font.size) * 1.2)
      }
    )
    let monitor = PerfMonitor(capacity: 120, warmup: 2)
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(ColorFlashView(count: 100)),
      size: Size(width: 320, height: 800),
      layoutEngine: layoutEngine
    )
    renderer.perfMonitor = monitor
    renderer.mount()

    let afterMountMeasures = measureCalls
    let flashButton = try XCTUnwrap(findNode(in: renderer.tree!, text: "Flash"))
    for _ in 0..<40 {
      renderer.performTap(flashButton.id)
    }
    let updateMeasures = measureCalls - afterMountMeasures
    let snap = monitor.snapshot()
    print(
      String(
        format:
          "[PERF] ColorOnly(100 texts x 40 flashes): total.p50=%.3fms layout.p50=%.3fms measures=%d (mount=%d)",
        snap.total.p50, snap.layout.p50, updateMeasures, afterMountMeasures
      )
    )
    XCTAssertEqual(snap.sampleCount, 38)
  }

  private struct HeterogeneousLazyList: View {
    let count: Int
    var body: some View {
      ScrollView {
        LazyVStack(spacing: 4) {
          ForEach(0..<count, id: \.self) { i in
            Text("Row \(i)")
              .frame(height: i % 3 == 0 ? 60 : (i % 3 == 1 ? 40 : 28))
          }
        }
      }
      .frame(width: 320, height: 480)
    }
  }

  func testHeterogeneousLazyVStackScrollBenchmark() throws {
    StateRegistry.shared.reset()
    LazyHeightCache.shared.reset()
    let monitor = PerfMonitor(capacity: 120, warmup: 2)
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(HeterogeneousLazyList(count: 4000)),
      size: Size(width: 320, height: 480)
    )
    renderer.perfMonitor = monitor
    renderer.mount()

    let scroll = try XCTUnwrap(findNode(in: renderer.tree!, kind: .scroll))
    let start = Date.timeIntervalSinceReferenceDate
    for step in 1...30 {
      renderer.scroll(id: scroll.id, to: Point(x: 0, y: Double(step) * 320.0))
    }
    let elapsedMs = (Date.timeIntervalSinceReferenceDate - start) * 1000
    let snap = monitor.snapshot()
    print(
      String(
        format:
          "[PERF] LazyVStack(4000 variable rows x 30 scroll buckets): wall=%.2fms eval.p50=%.3fms layout.p50=%.3fms",
        elapsedMs, snap.evaluate.p50, snap.layout.p50
      )
    )
    XCTAssertGreaterThan(snap.totalPasses, 0)
  }

  @MainActor
  func testNativeRendererDeltaBenchmark() async throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let monitor = PerfMonitor(capacity: 120, warmup: 4)
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(DashboardView(rowCount: 150))
    )
    renderer.perfMonitor = monitor
    renderer.mount()

    let tickID = try XCTUnwrap(renderer.firstNodeID(of: .button))
    for _ in 0..<80 {
      renderer.dispatchTap(tickID)
    }
    let snap = monitor.snapshot()
    print(
      String(
        format:
          "[PERF] NativeRenderer(150 rows x 80 ticks): total.p50=%.3fms eval.p50=%.3fms coalesce.p50=%.3fms diff.p50=%.3fms mutations=%d",
        snap.total.p50, snap.evaluate.p50, snap.normalize.p50, snap.diff.p50, snap.totalMutations
      )
    )
    XCTAssertEqual(snap.sampleCount, 77)
  }

  func testTwoGenerationCachePromotesHotEntriesAndStaysBounded() {
    let cache = TwoGenerationCache<Int, Int>(generationLimit: 32)
    cache.setValue(999, forKey: 1)
    for i in 100..<1000 {
      cache.setValue(i, forKey: i)
      XCTAssertEqual(cache.value(forKey: 1), 999, "Hot key must survive generation rotations")
      XCTAssertLessThanOrEqual(cache.count, 64)
    }
    XCTAssertNil(cache.value(forKey: 100), "Cold entries must be evicted")
  }

  func testFenwickTreeMatchesNaivePrefixAndBinaryLifting() {
    let sizes = (0..<500).map { Double(($0 % 7) + 1) * 4.5 }
    var tree = FenwickTree(values: sizes)
    var running = 0.0
    for (i, s) in sizes.enumerated() {
      XCTAssertEqual(tree.prefixSum(upTo: i), running, accuracy: 1e-9)
      XCTAssertEqual(tree.index(atOffset: running + s * 0.5), i)
      running += s
    }
    XCTAssertEqual(tree.total(), running, accuracy: 1e-9)

    tree.set(100.0, at: 10)
    XCTAssertEqual(tree.value(at: 10), 100.0, accuracy: 1e-9)
    XCTAssertEqual(tree.prefixSum(upTo: 11), sizes[..<10].reduce(0, +) + 100.0, accuracy: 1e-9)
    XCTAssertEqual(tree.index(atOffset: 1e9), sizes.count - 1)
  }

  func testMeasuredExtentIndexAdaptsToAverageChangesAndDetectsStructuralMismatch() {
    var index = MeasuredExtentIndex(
      count: 200,
      spacing: 4,
      firstID: AnyHashable(0),
      midID: AnyHashable(100),
      lastID: AnyHashable(199)
    )
    XCTAssertTrue(index.bind(itemID: AnyHashable(5), at: 5, measuredHeight: 80))
    XCTAssertTrue(index.bind(itemID: AnyHashable(10), at: 10, measuredHeight: 20))
    // Structural mismatch at index 5 must be detected.
    XCTAssertFalse(index.bind(itemID: AnyHashable(999), at: 5, measuredHeight: 40))

    for avg in [30.0, 44.0, 55.5] {
      var expected = 0.0
      for i in 0..<20 {
        let h = i == 5 ? 80.0 : (i == 10 ? 20.0 : avg)
        expected += h + 4.0
      }
      XCTAssertEqual(index.prefixAdvance(upTo: 20, average: avg), expected, accuracy: 1e-9)
      let first = index.firstIndex(endingAtOrAfter: expected - 10, average: avg)
      let upper = index.upperBoundIndex(startingAtOrBefore: expected + 10, average: avg)
      XCTAssertLessThanOrEqual(first, 20)
      XCTAssertGreaterThanOrEqual(upper, 20)
    }
  }

  private struct AdaptiveWidthTickerView: View {
    @State private var wide = false
    var body: some View {
      VStack(spacing: 8) {
        Button("Toggle") { wide.toggle() }
        HStack {
          Text(wide ? "1234567890" : "12")
        }
        .frame(width: 200, height: 28)
        Text(wide ? "1234567890" : "12")
      }
      .frame(width: 320, height: 200)
    }
  }

  func testLeafShortCircuitAndFixedBoundaryPreserveCorrectRenderedTextAndReflow() throws {
    StateRegistry.shared.reset()
    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(AdaptiveWidthTickerView()),
      size: Size(width: 320, height: 200)
    )
    renderer.mount()

    let toggle = try XCTUnwrap(findNode(in: renderer.tree!, text: "Toggle"))
    let initialTexts = allNodes(renderer.tree!).filter { $0.kind == .text && $0.props.text == "12" }
    XCTAssertEqual(initialTexts.count, 2)
    let narrowWidth = initialTexts[1].frame.width

    renderer.performTap(toggle.id)
    let wideTexts = allNodes(renderer.tree!).filter { $0.kind == .text && $0.props.text == "1234567890" }
    XCTAssertEqual(wideTexts.count, 2)
    for node in wideTexts {
      XCTAssertEqual(node.props.renderedText, "1234567890")
      XCTAssertGreaterThan(node.frame.width, narrowWidth)
    }
  }

  private final class TapCounterBox {
    var values: [Int] = []
  }

  private struct OuterModifiedRowHost: View {
    @State private var version = 1
    let log: TapCounterBox
    var body: some View {
      VStack(spacing: 4) {
        Button("Bump") { version += 1 }
        StaticRow(index: 1)
          .equatable()
          .opacity(version % 2 == 0 ? 0.5 : 1.0)
          .onTapGesture { [v = version, log] in
            log.values.append(v)
          }
        StaticRow(index: 2).equatable()
      }
    }
  }

  @MainActor
  func testNativeRendererIncrementalCacheInvalidatesOuterModifiersAndClosures() async throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let log = TapCounterBox()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(OuterModifiedRowHost(log: log))
    )
    renderer.mount()

    let bumpID = try XCTUnwrap(renderer.firstNodeID(of: .button))
    let initialTapNodes = backend.liveNodes.filter { $0.value.kind != .button && $0.value.props.hasTapAction }
    XCTAssertEqual(initialTapNodes.count, 1)
    let rowID = try XCTUnwrap(initialTapNodes.first?.key)
    XCTAssertEqual(backend.liveNodes[rowID]?.props.opacity ?? 0, 1.0, accuracy: 1e-6)

    renderer.dispatchTap(rowID)
    XCTAssertEqual(log.values, [1])

    renderer.dispatchTap(bumpID)
    XCTAssertEqual(backend.liveNodes[rowID]?.props.opacity ?? 0, 0.5, accuracy: 1e-6)

    renderer.dispatchTap(rowID)
    XCTAssertEqual(log.values, [1, 2], "Outer onTapGesture closure must refresh even when inner Equatable row stays clean")
  }

  private struct SchemeAndPopoverHost: View {
    @State private var dark = false
    @State private var showPopover = false
    var body: some View {
      VStack(spacing: 6) {
        Button("Scheme") { dark.toggle() }
        Button("Popover") { showPopover.toggle() }
          .popover(isPresented: $showPopover) {
            Text("Popup Body")
          }
        StaticRow(index: 10).equatable()
      }
      .preferredColorScheme(dark ? .dark : .light)
    }
  }

  @MainActor
  func testNativeRendererIncrementalCacheHandlesColorSchemeAndHoistedOverlays() async throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(SchemeAndPopoverHost())
    )
    renderer.mount()

    XCTAssertEqual(backend.colorScheme, .light)
    let buttons = backend.liveNodes.filter { $0.value.kind == .button }
    let schemeBtnID = try XCTUnwrap(buttons.first { $0.value.props.text == "Scheme" }?.key)
    let popBtnID = try XCTUnwrap(buttons.first { $0.value.props.text == "Popover" }?.key)

    renderer.dispatchTap(schemeBtnID)
    XCTAssertEqual(backend.colorScheme, .dark)

    renderer.dispatchTap(popBtnID)
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Popup Body" },
      "Popover overlay must hoist when toggled"
    )

    renderer.dispatchTap(popBtnID)
    XCTAssertFalse(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Popup Body" },
      "Popover overlay must tear down when dismissed"
    )
  }

  private struct GeometryAndStaticHost: View {
    var body: some View {
      VStack(spacing: 6) {
        GeometryReader { proxy in
          Text("W=\(Int(proxy.size.width))")
        }
        StaticRow(index: 20).equatable()
      }
    }
  }

  @MainActor
  func testNativeRendererIncrementalCacheHandlesGeometryReaderResize() async throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(GeometryAndStaticHost())
    )
    renderer.resize(to: Size(width: 300, height: 200))
    renderer.mount()

    let geoNodeID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.reportsSize }?.key)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "W=300" })

    renderer.dispatchNodeSizeChanged(geoNodeID, size: Size(width: 480, height: 180))
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "W=480" },
      "GeometryReader must re-coalesce when measured geometry size updates"
    )
  }

  private struct MockWireNode: Equatable, Encodable {
    let id: Int
    let kind: String
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let text: String
    let color: UInt32
  }

  private struct MockDeltaEnvelope: Encodable {
    let mode: SnapshotDeltaMode
    let upserts: [MockWireNode]
    let childOrders: [Int: [Int]]
    let removes: [Int]
  }

  func testSnapshotDeltaTrackerEmitsFullDeltaNoopAndFallbackOnHighChurn() throws {
    let tracker = SnapshotDeltaTracker<Int, MockWireNode>(fullRebuildRatio: 0.7)
    let encoder = JSONEncoder()

    func buildItems(nodeCount: Int, mutatedIndex: Int?, textSuffix: String, dropLast: Bool = false) -> [SnapshotTreeItem<Int, MockWireNode>] {
      let actualCount = dropLast ? max(0, nodeCount - 1) : nodeCount
      let childIDs = Array(1...actualCount)
      var items: [SnapshotTreeItem<Int, MockWireNode>] = []
      items.reserveCapacity(actualCount + 1)
      items.append(
        SnapshotTreeItem(
          key: 0,
          payload: MockWireNode(id: 0, kind: "container", x: 0, y: 0, width: 400, height: 800, text: "", color: 0),
          childKeys: childIDs
        )
      )
      for i in 1...actualCount {
        let label = i == mutatedIndex ? "Row \(i) \(textSuffix)" : "Row \(i)"
        items.append(
          SnapshotTreeItem(
            key: i,
            payload: MockWireNode(
              id: i, kind: "text", x: 12, y: Double(i * 28), width: 320, height: 24,
              text: label, color: 0xFF112233
            ),
            childKeys: []
          )
        )
      }
      return items
    }

    // 1. Initial frame -> full
    let baseItems = buildItems(nodeCount: 150, mutatedIndex: nil, textSuffix: "")
    let first = tracker.diff(rootOrder: [0], items: baseItems)
    XCTAssertEqual(first.mode, .full)
    XCTAssertEqual(first.upserts.count, 151)
    XCTAssertEqual(first.childOrders.count, 1)
    XCTAssertTrue(first.removes.isEmpty)

    // 2. Identical frame -> noop
    let second = tracker.diff(rootOrder: [0], items: baseItems)
    XCTAssertEqual(second.mode, .noop)
    XCTAssertTrue(second.upserts.isEmpty)
    XCTAssertTrue(second.childOrders.isEmpty)
    XCTAssertTrue(second.removes.isEmpty)

    // 3. Single mutated row -> delta with 1 upsert
    let mutatedItems = buildItems(nodeCount: 150, mutatedIndex: 42, textSuffix: "updated")
    let third = tracker.diff(rootOrder: [0], items: mutatedItems)
    XCTAssertEqual(third.mode, .delta)
    XCTAssertEqual(third.upserts.map(\.key), [42])
    XCTAssertTrue(third.childOrders.isEmpty)
    XCTAssertTrue(third.removes.isEmpty)

    // Measure JSON payload size & encode cost: full vs single-row delta
    let fullStart = Date.timeIntervalSinceReferenceDate
    let fullData = try encoder.encode(
      MockDeltaEnvelope(
        mode: first.mode,
        upserts: first.upserts.map(\.payload),
        childOrders: Dictionary(uniqueKeysWithValues: first.childOrders.map { ($0.key, $0.children) }),
        removes: first.removes
      )
    )
    let fullMs = (Date.timeIntervalSinceReferenceDate - fullStart) * 1000

    let deltaStart = Date.timeIntervalSinceReferenceDate
    let deltaData = try encoder.encode(
      MockDeltaEnvelope(
        mode: third.mode,
        upserts: third.upserts.map(\.payload),
        childOrders: Dictionary(uniqueKeysWithValues: third.childOrders.map { ($0.key, $0.children) }),
        removes: third.removes
      )
    )
    let deltaMs = (Date.timeIntervalSinceReferenceDate - deltaStart) * 1000
    print(
      String(
        format:
          "[PERF] BridgeDelta(150 nodes): full=%dB (%.3fms) vs 1-node delta=%dB (%.3fms) -> %.1fx smaller",
        fullData.count, fullMs, deltaData.count, deltaMs,
        Double(fullData.count) / Double(max(1, deltaData.count))
      )
    )
    XCTAssertLessThan(deltaData.count * 20, fullData.count, "Single-node delta must be >20x smaller than full snapshot")

    // 4. Child removal -> delta with childOrders patch + removes
    let prunedItems = buildItems(nodeCount: 150, mutatedIndex: 42, textSuffix: "updated", dropLast: true)
    let fourth = tracker.diff(rootOrder: [0], items: prunedItems)
    XCTAssertEqual(fourth.mode, .delta)
    XCTAssertTrue(fourth.upserts.isEmpty)
    XCTAssertEqual(fourth.childOrders.count, 1)
    XCTAssertEqual(fourth.childOrders[0].key, 0)
    XCTAssertEqual(fourth.childOrders[0].children.count, 149)
    XCTAssertEqual(fourth.removes, [150])

    // 5. High churn (>70% nodes changed) -> falls back to .full
    var churnItems: [SnapshotTreeItem<Int, MockWireNode>] = [
      SnapshotTreeItem(
        key: 0,
        payload: MockWireNode(id: 0, kind: "container", x: 0, y: 0, width: 400, height: 800, text: "", color: 1),
        childKeys: Array(1...149)
      )
    ]
    for i in 1...149 {
      churnItems.append(
        SnapshotTreeItem(
          key: i,
          payload: MockWireNode(
            id: i, kind: "text", x: 12, y: Double(i * 28), width: 320, height: 24,
            text: "ThemeSwitched \(i)", color: 0xFFFFFFFF
          ),
          childKeys: []
        )
      )
    }
    let fifth = tracker.diff(rootOrder: [0], items: churnItems)
    XCTAssertEqual(fifth.mode, .full)
    XCTAssertEqual(fifth.upserts.count, 150)

    // 6. Emptying a container emits explicit empty child order
    let emptyContainer = [
      SnapshotTreeItem(
        key: 0,
        payload: MockWireNode(id: 0, kind: "container", x: 0, y: 0, width: 400, height: 800, text: "", color: 1),
        childKeys: []
      )
    ]
    let sixth = tracker.diff(rootOrder: [0], items: emptyContainer)
    XCTAssertEqual(sixth.mode, .delta)
    XCTAssertEqual(sixth.childOrders.count, 1)
    XCTAssertEqual(sixth.childOrders[0].key, 0)
    XCTAssertTrue(sixth.childOrders[0].children.isEmpty)
    XCTAssertEqual(sixth.removes.count, 149)
  }

  func testCSSStyleDeduplicatorReusesClassesAndDrainsBatches() {
    let dedup = CSSStyleDeduplicator()
    XCTAssertEqual(dedup.className(for: ""), "")
    XCTAssertTrue(dedup.drainPendingRules().isEmpty)

    let styles = [
      "color:rgba(0,0,0,1);font:400 14px system-ui;",
      "color:rgba(255,255,255,1);background-color:rgba(0,122,255,1);border-radius:8px;",
      "pointer-events:none;overflow:clip;",
      "pointer-events:auto;padding:0;border:0;",
      "color:rgba(128,128,128,1);font:600 12px system-ui;",
    ]
    var assigned: [String] = []
    for i in 0..<200 {
      assigned.append(dedup.className(for: styles[i % styles.count]))
    }

    XCTAssertEqual(dedup.ruleCount, 5)
    XCTAssertEqual(assigned[0], "cs-0")
    XCTAssertEqual(assigned[5], "cs-0")
    XCTAssertEqual(assigned[1], "cs-1")

    let firstBatch = dedup.drainPendingRules()
    XCTAssertEqual(firstBatch.count, 5)
    XCTAssertTrue(firstBatch[0].hasPrefix(".cs-0{"))
    XCTAssertTrue(dedup.drainPendingRules().isEmpty)

    let extra = dedup.className(for: "visibility:hidden;")
    XCTAssertEqual(extra, "cs-5")
    XCTAssertEqual(dedup.drainPendingRules(), [".cs-5{visibility:hidden;}"])

    dedup.reset()
    XCTAssertEqual(dedup.ruleCount, 0)
    XCTAssertEqual(dedup.className(for: styles[0]), "cs-0")
  }
}
