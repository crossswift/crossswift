import Dispatch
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
    XCTAssertEqual(snap.evaluate.p99, 8.0)
    XCTAssertEqual(PerfStat.from((1...100).map(Double.init)).p99, 99.0)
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
    var durations = [Double]()
    for tick in 0..<80 {
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.performTap(tickButton.id)
      if tick >= 4 { durations.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6) }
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
    if ProcessInfo.processInfo.environment["CROSSSWIFT_PERF"] == "1" {
      reportPerformance("text.local.150", samples: durations, counters: [
        "textMeasures": updateMeasures, "mountMeasures": afterMountMeasures, "commands": snap.totalCommands])
    }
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
    var durations = [Double]()
    for tick in 0..<40 {
      let start = DispatchTime.now().uptimeNanoseconds
      renderer.performTap(flashButton.id)
      if tick >= 2 { durations.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6) }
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
    XCTAssertEqual(updateMeasures, 0, "Paint-only updates must reuse text metrics")
    XCTAssertEqual(snap.sampleCount, 38)
    if ProcessInfo.processInfo.environment["CROSSSWIFT_PERF"] == "1" {
      reportPerformance("text.paint.100", samples: durations, counters: [
        "textMeasures": updateMeasures, "mountMeasures": afterMountMeasures, "commands": snap.totalCommands])
    }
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

    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "W=300" })

    renderer.resize(to: Size(width: 480, height: 180))
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "W=480" },
      "GeometryReader must re-layout when viewport size updates"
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

  @MainActor
  func testNativePerfCSVTracerWritesHeaderAndPhaseRows() async throws {
    StateRegistry.shared.reset()
    let tmpURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswiftui_perf_trace_\(UUID().uuidString).csv")
    defer { try? FileManager.default.removeItem(at: tmpURL) }

    struct TracerSampleView: View {
      @State var hovered = false
      var body: some View {
        VStack {
          Text(hovered ? "Hot" : "Cold")
            .frame(width: 100, height: 30)
            .background(hovered ? Color.blue : Color.gray)
            .onHover { hovered = $0 }
        }
        .padding(20)
      }
    }

    let backend = FakeNativeBackend()
    let tracer = NativePerfCSVTracer(path: tmpURL.path)
    let renderer = NativeRenderer(backend: backend, root: AnyView(TracerSampleView()))
    renderer.perfTracer = tracer
    renderer.resize(to: Size(width: 300, height: 200))
    renderer.mount()

    // Non-rendering move far outside the box -> pointer_move_noop row
    renderer.dispatchPointer(PointerEvent(kind: .move, location: Point(x: 295, y: 195), timestamp: 1.0))
    // Hover enter inside the "Cold" text box -> pointer_move render row
    let textID = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Cold" }?.key)
    var absX = backend.nodeFrames[textID]?.minX ?? 0
    var absY = backend.nodeFrames[textID]?.minY ?? 0
    var cur = textID
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(cur) })?.key {
      absX += backend.nodeFrames[parent]?.minX ?? 0
      absY += backend.nodeFrames[parent]?.minY ?? 0
      cur = parent
    }
    let sz = backend.nodeFrames[textID]?.size ?? Size(width: 100, height: 30)
    renderer.dispatchPointer(
      PointerEvent(kind: .move, location: Point(x: absX + sz.width * 0.5, y: absY + sz.height * 0.5), timestamp: 1.02)
    )
    // Resize -> resize render row
    renderer.resize(to: Size(width: 400, height: 250))
    renderer.unmount()

    let csv = try String(contentsOf: tmpURL, encoding: .utf8)
    let lines = csv.split(separator: "\n").map(String.init)
    XCTAssertEqual(
      lines.first,
      "timestamp_ms,trigger,eval_us,layout_us,coalesce_us,diff_us,apply_us,total_us,muts,frames,nodes,active_anim"
    )
    XCTAssertGreaterThanOrEqual(lines.count, 5, "Expected header + mount + noop + hover + resize; got:\n\(csv)")
    for row in lines.dropFirst() {
      let cols = row.split(separator: ",")
      XCTAssertEqual(cols.count, 12, "Malformed CSV row: \(row)")
    }
    let triggers = lines.dropFirst().compactMap { $0.split(separator: ",").dropFirst().first.map(String.init) }
    XCTAssertTrue(triggers.contains("mount"), "triggers=\(triggers)")
    XCTAssertTrue(triggers.contains("pointer_move_noop"), "triggers=\(triggers)")
    XCTAssertTrue(triggers.contains("pointer_move"), "triggers=\(triggers)")
    XCTAssertTrue(triggers.contains("resize"), "triggers=\(triggers)")
  }

  private final class CounterBox {
    var count = 0
  }

  private struct UnrelatedBumpButton: View {
    @State private var ticks = 0
    var body: some View {
      HStack(spacing: 4) {
        Button("BumpUnrelated") { ticks += 1 }
        Text("Ticks=\(ticks)")
      }
    }
  }

  private struct VirtualListPerfHost: View {
    @State private var version = 0
    @State private var rows = ["Alpha", "Beta", "Gamma", "Delta", "Epsilon"]
    let rowBuildCounter: CounterBox

    var body: some View {
      VStack(spacing: 8) {
        HStack(spacing: 8) {
          UnrelatedBumpButton()
          Button("UpdateData") {
            version += 1
            rows[0] = "Alpha-\(version)"
          }
          Button("AppendRow") { rows.append("Row-\(rows.count)") }
        }
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(rows, id: \.self) { label in
              VirtualRowProbe(label: label, counter: rowBuildCounter)
            }
          }
        }
        .frame(width: 280, height: 180)
      }
      .frame(width: 320, height: 260)
    }
  }

  private struct VirtualRowProbe: View {
    let label: String
    let counter: CounterBox
    var body: some View {
      counter.count += 1
      return HStack {
        Text(label)
      }
      .frame(height: 28)
    }
  }

  @MainActor
  func testVirtualListSkipsUnchangedSlotRebindAndRevisionReload() async throws {
    StateRegistry.shared.reset()
    let counter = CounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(VirtualListPerfHost(rowBuildCounter: counter))
    )
    renderer.resize(to: Size(width: 320, height: 260))
    renderer.mount()

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    let buildsAfterMount = counter.count
    let slot0 = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))
    _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 2, rowIndex: 1))
    _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 3, rowIndex: 2))
    let buildsAfterBind = counter.count
    XCTAssertEqual(buildsAfterBind - buildsAfterMount, 3)

    let bumpBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "BumpUnrelated" }?.key
    )
    let updateBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "UpdateData" }?.key
    )
    let appendBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "AppendRow" }?.key
    )

    // 1. Unrelated sibling state/hover renders must NOT rebind active virtual slots or reload the list.
    backend.resetHistory()
    for _ in 0..<5 {
      renderer.dispatchTap(bumpBtn)
    }
    XCTAssertEqual(
      counter.count,
      buildsAfterBind,
      "Unrelated renders must skip rebinding virtual slots whose source revision and list size did not change"
    )
    let virtualListUpdatesOnUnrelated = backend.allMutations.filter { m in
      if case .updateProps(let id, let changed, _) = m {
        return id == listID && changed.contains(.virtualList)
      }
      return false
    }
    XCTAssertTrue(virtualListUpdatesOnUnrelated.isEmpty, "Unrelated renders must not trigger virtualList reloadData")

    // 2. Same-count data change updates bound slots in-place WITHOUT emitting `.virtualList` reloadData.
    backend.resetHistory()
    renderer.dispatchTap(updateBtn)
    XCTAssertGreaterThanOrEqual(
      counter.count - buildsAfterBind,
      3,
      "Same-count source revision change must rebind active slots"
    )
    let updatedSlotHasNewText = backend.liveNodes.values.contains {
      $0.kind == .text && $0.props.text == "Alpha-1"
    }
    XCTAssertTrue(updatedSlotHasNewText, "Slot 0 must reflect updated row label in-place (slotRoot=\(slot0))")
    let virtualListUpdatesOnDataChange = backend.allMutations.filter { m in
      if case .updateProps(let id, let changed, _) = m {
        return id == listID && changed.contains(.virtualList)
      }
      return false
    }
    XCTAssertTrue(
      virtualListUpdatesOnDataChange.isEmpty,
      "Revision-only change with identical count/axis/spacing/grid must NOT emit .virtualList reloadData"
    )

    // 3. Structural count change MUST emit `.virtualList` so native repeater updates item count.
    backend.resetHistory()
    renderer.dispatchTap(appendBtn)
    let virtualListUpdatesOnCountChange = backend.allMutations.filter { m in
      if case .updateProps(let id, let changed, _) = m {
        return id == listID && changed.contains(.virtualList)
      }
      return false
    }
    XCTAssertFalse(
      virtualListUpdatesOnCountChange.isEmpty,
      "Count change must emit .virtualList updateProps"
    )
  }

  private struct ColorFastPathHost: View {
    @State private var highlighted = false
    @State private var otherTick = 0
    let evalCounter: CounterBox

    var body: some View {
      evalCounter.count += 1
      let fg = highlighted ? Color(red: 1.0, green: 0.2, blue: 0.2, opacity: 1.0) : Color(red: 0.0, green: 0.2, blue: 1.0, opacity: 1.0)
      let bg = highlighted ? Color(red: 0.2, green: 0.8, blue: 0.4, opacity: 1.0) : Color(red: 0.9, green: 0.9, blue: 0.9, opacity: 1.0)
      let stroke = highlighted ? Color(red: 0.8, green: 0.4, blue: 0.0, opacity: 1.0) : Color(red: 0.2, green: 0.2, blue: 0.2, opacity: 1.0)
      return VStack(spacing: 8) {
        HStack(spacing: 8) {
          Button("Highlight") { highlighted.toggle() }
          Button("Other") { otherTick += 1 }
          Text("Other=\(otherTick)")
        }
        Text("Badge")
          .foregroundStyle(fg)
          .frame(width: 120, height: 32)
          .background(bg)
          .overlay(RoundedRectangle(cornerRadius: 6).stroke(stroke, lineWidth: 2))
          .animation(.linear(duration: 0.2), value: highlighted)
        Image(systemName: "star")
          .foregroundStyle(fg)
          .frame(width: 16, height: 16)
          .animation(.linear(duration: 0.2), value: highlighted)
      }
      .frame(width: 300, height: 160)
    }
  }

  @MainActor
  func testColorOnlyAnimationFastPathSkipsEvalLayoutAndMatchesTargetColors() async throws {
    StateRegistry.shared.reset()
    let tmpURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswiftui_anim_color_\(UUID().uuidString).csv")
    defer { try? FileManager.default.removeItem(at: tmpURL) }

    var now: TimeInterval = 10.0
    let evalCounter = CounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ColorFastPathHost(evalCounter: evalCounter))
    )
    renderer.clock = { now }
    renderer.perfTracer = NativePerfCSVTracer(path: tmpURL.path)
    renderer.resize(to: Size(width: 300, height: 160))
    renderer.mount()

    let highlightBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "Highlight" }?.key
    )
    let otherBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "Other" }?.key
    )
    let badgeID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Badge" }?.key
    )
    let bgNodeID = try XCTUnwrap(
      backend.liveNodes.first {
        $0.value.kind != .path
          && ($0.value.props.background?.red ?? 0) > 0.85
          && ($0.value.props.background?.opacity ?? 0) > 0.9
      }?.key
    )
    let borderNodeID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.props.borderWidth > 1.5 && $0.value.props.borderColor != nil }?.key
    )
    let vectorPathID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .path }?.key
    )

    let evalsAfterMount = evalCounter.count
    renderer.dispatchTap(highlightBtn)
    let evalsAfterTrigger = evalCounter.count
    XCTAssertEqual(evalsAfterTrigger, evalsAfterMount + 1)

    // Midpoint at t = 10.10 (50% of 0.2s linear animation): must use anim_color fast path with 0 body evals.
    now = 10.10
    XCTAssertTrue(renderer.stepAnimations())
    XCTAssertEqual(evalCounter.count, evalsAfterTrigger, "Color-only stepAnimations must NOT re-evaluate views")
    let midBg = try XCTUnwrap(backend.liveNodes[bgNodeID]?.props.background)
    XCTAssertEqual(midBg.red, 0.55, accuracy: 0.05)
    XCTAssertEqual(midBg.green, 0.85, accuracy: 0.05)
    let midFg = try XCTUnwrap(backend.liveNodes[badgeID]?.props.foreground)
    XCTAssertEqual(midFg.red, 0.50, accuracy: 0.05)
    XCTAssertEqual(midFg.blue, 0.60, accuracy: 0.05)
    let midBorder = try XCTUnwrap(backend.liveNodes[borderNodeID]?.props.borderColor)
    XCTAssertEqual(midBorder.red, 0.50, accuracy: 0.05)

    // Settle at t = 10.25: must match exact target colors and stop animation loop.
    now = 10.25
    XCTAssertFalse(renderer.stepAnimations())
    XCTAssertEqual(evalCounter.count, evalsAfterTrigger, "Settling color-only animation must NOT re-evaluate views")
    let finalBg = try XCTUnwrap(backend.liveNodes[bgNodeID]?.props.background)
    XCTAssertEqual(finalBg.red, 0.2, accuracy: 1e-3)
    XCTAssertEqual(finalBg.green, 0.8, accuracy: 1e-3)
    XCTAssertEqual(finalBg.blue, 0.4, accuracy: 1e-3)
    let finalFg = try XCTUnwrap(backend.liveNodes[badgeID]?.props.foreground)
    XCTAssertEqual(finalFg.red, 1.0, accuracy: 1e-3)
    XCTAssertEqual(finalFg.blue, 0.2, accuracy: 1e-3)
    let finalBorder = try XCTUnwrap(backend.liveNodes[borderNodeID]?.props.borderColor)
    XCTAssertEqual(finalBorder.red, 0.8, accuracy: 1e-3)
    XCTAssertEqual(finalBorder.green, 0.4, accuracy: 1e-3)
    let pathProps = try XCTUnwrap(backend.liveNodes[vectorPathID]?.props)
    let pathTint = pathProps.borderWidth > 0 ? pathProps.borderColor : pathProps.background
    XCTAssertEqual(pathTint?.red ?? -1, 1.0, accuracy: 1e-3)
    XCTAssertEqual(pathTint?.blue ?? -1, 0.2, accuracy: 1e-3)

    // Subsequent unrelated full render must keep settled colors (no stale coalesce cache revert).
    renderer.dispatchTap(otherBtn)
    let postFullBg = try XCTUnwrap(backend.liveNodes[bgNodeID]?.props.background)
    XCTAssertEqual(postFullBg.red, 0.2, accuracy: 1e-3)
    XCTAssertEqual(postFullBg.green, 0.8, accuracy: 1e-3)

    renderer.unmount()
    let csv = try String(contentsOf: tmpURL, encoding: .utf8)
    let animColorRows = csv.split(separator: "\n").dropFirst().filter { row in
      row.split(separator: ",").dropFirst().first == "anim_color"
    }
    XCTAssertGreaterThanOrEqual(animColorRows.count, 2, "Expected anim_color CSV rows; got:\n\(csv)")
    for row in animColorRows {
      let cols = row.split(separator: ",")
      XCTAssertEqual(cols[2], "0", "anim_color eval_us must be 0")
      XCTAssertEqual(cols[4], "0", "anim_color coalesce_us must be 0")
      XCTAssertEqual(cols[5], "0", "anim_color diff_us must be 0")
    }
  }

  private struct StaticResizeSibling: View, Equatable {
    let counter: CounterBox
    static func == (lhs: Self, rhs: Self) -> Bool { true }
    var body: some View {
      counter.count += 1
      return Text("Static Sibling").frame(width: 140, height: 24)
    }
  }

  private struct ResizeCacheHost: View {
    let counter: CounterBox
    var body: some View {
      VStack(spacing: 6) {
        StaticResizeSibling(counter: counter).equatable()
        GeometryReader { proxy in
          Text("W=\(Int(proxy.size.width))")
        }
      }
    }
  }

  @MainActor
  func testResizePreservesEvaluationCacheAndReevaluatesGeometryReader() async throws {
    StateRegistry.shared.reset()
    let counter = CounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ResizeCacheHost(counter: counter))
    )
    renderer.resize(to: Size(width: 300, height: 200))
    renderer.mount()

    XCTAssertEqual(counter.count, 1)
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "W=300" })

    for width in [340.0, 420.0, 510.0, 380.0, 600.0] {
      renderer.resize(to: Size(width: width, height: 240))
      XCTAssertTrue(
        backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "W=\(Int(width))" },
        "GeometryReader must reflect resized width \(Int(width))"
      )
    }
    XCTAssertEqual(
      counter.count,
      1,
      "resize(to:) must NOT invalidate unrelated view evaluations"
    )
  }

  private struct PageSwitchCard: View {
    @State private var active = false
    let title: String
    var body: some View {
      HStack(spacing: 6) {
        Text(title)
        Button(active ? "On" : "Off") { active.toggle() }
      }
      .frame(width: 240, height: 26)
    }
  }

  private struct TwentyPageSwitchHost: View {
    @State private var page = 0
    var body: some View {
      VStack(spacing: 8) {
        Button("Switch") { page = (page + 1) % 2 }
        if page == 0 {
          ScrollView {
            LazyVStack(spacing: 4) {
              ForEach(0..<20, id: \.self) { i in
                HStack {
                  Text("VirtualRow \(i)")
                  Text("Detail \(i)")
                }
                .frame(height: 28)
              }
            }
          }
          .frame(width: 300, height: 180)
        } else {
          VStack(spacing: 4) {
            ForEach(0..<15, id: \.self) { i in
              PageSwitchCard(title: "Card \(i)")
            }
          }
        }
      }
      .frame(width: 340, height: 500)
    }
  }

  @MainActor
  func testTwentyPageSwitchesKeepLiveNodesBounded() async throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(TwentyPageSwitchHost())
    )
    renderer.resize(to: Size(width: 340, height: 500))
    renderer.mount()

    let bindPage0Slots: () throws -> Void = {
      let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
      for i in 0..<4 {
        _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: UInt64(i + 1), rowIndex: i))
      }
    }
    try bindPage0Slots()
    let page0BaselineNodes = renderer.liveNodeCount
    let page0BaselineBackend = backend.liveNodes.count

    var page1BaselineNodes: Int? = nil
    var page1BaselineBackend: Int? = nil

    for step in 1...20 {
      let switchBtn = try XCTUnwrap(
        backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "Switch" }?.key
      )
      renderer.dispatchTap(switchBtn)
      if step % 2 == 1 {
        if let expected = page1BaselineNodes {
          XCTAssertEqual(renderer.liveNodeCount, expected, "Page 1 liveNodeCount leaked at step \(step)")
          XCTAssertEqual(backend.liveNodes.count, page1BaselineBackend, "Page 1 backend liveNodes leaked at step \(step)")
        } else {
          page1BaselineNodes = renderer.liveNodeCount
          page1BaselineBackend = backend.liveNodes.count
        }
      } else {
        try bindPage0Slots()
        XCTAssertEqual(renderer.liveNodeCount, page0BaselineNodes, "Page 0 liveNodeCount leaked at step \(step)")
        XCTAssertEqual(backend.liveNodes.count, page0BaselineBackend, "Page 0 backend liveNodes leaked at step \(step)")
      }
    }
  }

  private final class CountingLeafMeasurer: LeafMeasurer {
    private let inner = DeterministicLeafMeasurer()
    var textCalls = 0
    var controlCalls = 0
    var textCallsByText: [String: Int] = [:]

    func measureText(_ request: TextMeasureRequest) -> Size {
      textCalls += 1
      textCallsByText[request.text, default: 0] += 1
      return inner.measureText(request)
    }

    func measureControl(_ request: ControlMeasureRequest) -> Size {
      controlCalls += 1
      return inner.measureControl(request)
    }

    func invalidateCaches() {
      inner.invalidateCaches()
    }
  }

  private struct ThreeColumnResizeShell: View {
    var body: some View {
      HStack(spacing: 0) {
        ScrollView {
          VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<20, id: \.self) { i in
              Text("Sidebar Item \(i)")
            }
          }
          .padding(8)
        }
        .frame(width: 200)
        .frame(maxHeight: .infinity)

        ScrollView {
          VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<20, id: \.self) { i in
              HStack(spacing: 8) {
                Text("Short Label \(i)")
                Button("Action \(i)") {}
              }
            }
            Text(
              "A deliberately long wrapping paragraph that exceeds typical viewport widths and must wrap cleanly as the center column resizes across narrow and wide widths."
            )
          }
          .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        ScrollView {
          VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<15, id: \.self) { i in
              Text("Right Tile \(i)")
            }
          }
          .padding(8)
        }
        .frame(width: 220)
        .frame(maxHeight: .infinity)
      }
    }
  }

  @MainActor
  func testResizeSkipsTextAndControlLeafMeasureFFIForNonWrappingLabels() async throws {
    StateRegistry.shared.reset()
    let measurer = CountingLeafMeasurer()
    let backend = FakeNativeBackend()
    backend.leafMeasurer = measurer
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ThreeColumnResizeShell())
    )
    renderer.resize(to: Size(width: 900, height: 600))
    renderer.mount()

    let textCallsAfterMount = measurer.textCalls
    let controlCallsAfterMount = measurer.controlCalls
    let shortCallsAfterMount = measurer.textCallsByText["Short Label 0"] ?? 0
    let sidebarCallsAfterMount = measurer.textCallsByText["Sidebar Item 0"] ?? 0
    let rightCallsAfterMount = measurer.textCallsByText["Right Tile 0"] ?? 0

    backend.resetHistory()
    for step in 1...20 {
      let w = 900.0 + Double(step) * 16.0
      let h = 600.0 + Double(step) * 8.0
      renderer.resize(to: Size(width: w, height: h))
    }

    XCTAssertEqual(
      measurer.textCallsByText["Short Label 0"] ?? 0,
      shortCallsAfterMount,
      "Non-wrapping center labels must hit unconstrained text measure cache across all resizes"
    )
    XCTAssertEqual(
      measurer.textCallsByText["Sidebar Item 0"] ?? 0,
      sidebarCallsAfterMount,
      "Fixed-width sidebar labels must not re-measure on resize"
    )
    XCTAssertEqual(
      measurer.textCallsByText["Right Tile 0"] ?? 0,
      rightCallsAfterMount,
      "Translated right-panel labels must not re-measure on resize"
    )
    XCTAssertEqual(
      measurer.controlCalls,
      controlCallsAfterMount,
      "Intrinsic buttons must hit unconstrained control measure cache across all resizes"
    )
    // Only the single long wrapping paragraph should trigger new text measurements (<= 20 calls across 20 widths).
    XCTAssertLessThanOrEqual(
      measurer.textCalls - textCallsAfterMount,
      20,
      "Only the wrapping paragraph may call measureText during 20 resizes (got \(measurer.textCalls - textCallsAfterMount))"
    )
    // Right panel's translated geometry must match final width (1220 - 220 = 1000).
    let rightScrollID = try XCTUnwrap(
      backend.liveNodes.first { id, entry in
        entry.kind == .scrollView && abs((backend.nodeFrames[id]?.width ?? 0) - 220.0) < 1.0
      }?.key
    )
    let finalRightFrame = try XCTUnwrap(backend.nodeFrames[rightScrollID])
    XCTAssertEqual(finalRightFrame.minX, 1000.0, accuracy: 1.0)
    XCTAssertEqual(finalRightFrame.height, 760.0, accuracy: 1.0)
  }

  private struct IncrementalSlotTile: View {
    let index: Int
    let counter: CounterBox
    @State private var active = false

    var body: some View {
      counter.count += 1
      return Button("Tile-\(index)-\(active ? "On" : "Off")") {
        active.toggle()
      }
      .frame(width: 100, height: 26)
    }
  }

  private struct IncrementalSlotHost: View {
    let targetCounter: CounterBox
    let siblingCounter: CounterBox

    var body: some View {
      ScrollView {
        LazyVStack(spacing: 4) {
          ForEach(0..<3, id: \.self) { group in
            VStack(spacing: 4) {
              ForEach(0..<8, id: \.self) { idx in
                IncrementalSlotTile(
                  index: group * 10 + idx,
                  counter: (group == 0 && idx == 0) ? targetCounter : siblingCounter
                )
              }
            }
          }
        }
      }
      .frame(width: 240, height: 300)
    }
  }

  @MainActor
  func testVirtualSlotInternalStateRebindIsIncrementalAndTracesVirtualSlot() async throws {
    StateRegistry.shared.reset()
    let tmpURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswiftui_vslot_\(UUID().uuidString).csv")
    defer { try? FileManager.default.removeItem(at: tmpURL) }

    let targetCounter = CounterBox()
    let siblingCounter = CounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(IncrementalSlotHost(targetCounter: targetCounter, siblingCounter: siblingCounter))
    )
    renderer.perfTracer = NativePerfCSVTracer(path: tmpURL.path)
    renderer.resize(to: Size(width: 240, height: 300))
    renderer.mount()

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))

    let targetBefore = targetCounter.count
    let siblingBefore = siblingCounter.count
    let tile0Btn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "Tile-0-Off" }?.key
    )
    renderer.dispatchTap(tile0Btn)

    XCTAssertEqual(targetCounter.count, targetBefore + 1, "Dirty tile inside virtual slot must re-evaluate once")
    XCTAssertEqual(
      siblingCounter.count,
      siblingBefore,
      "Unchanged sibling tiles inside the same virtual slot must NOT re-evaluate on internal slot state write"
    )
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .button && $0.props.text == "Tile-0-On" }
    )
    renderer.unmount()
    let csv = try String(contentsOf: tmpURL, encoding: .utf8)
    let triggers = csv.split(separator: "\n").dropFirst().compactMap {
      $0.split(separator: ",").dropFirst().first.map(String.init)
    }
    XCTAssertTrue(triggers.contains("virtual_slot"), "Expected virtual_slot trace row; triggers=\(triggers)")
  }

  private struct ReproTreeRow: View {
    let label: String
    let onTap: () -> Void
    @State private var hovered = false
    var body: some View {
      Button(label) { onTap() }
        .frame(height: 28)
        .onHover { hovered = $0 }
    }
  }

  private struct ReproTreeView: View {
    @State private var expanded = false
    var body: some View {
      let rows = expanded
        ? ["src", "components", "tree.tsx", "styles", "base.css", "index.ts", "package.json", "README.md", "extra.md"]
        : ["src", "components", "tree.tsx", "styles", "index.ts", "package.json", "README.md", "extra.md"]
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(rows, id: \.self) { row in
          ReproTreeRow(label: row) {
            if row == "styles" { expanded.toggle() }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private struct ReproTreeDocument: View {
    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          VStack(alignment: .leading, spacing: 8) {
            Text("Files")
            VStack(alignment: .leading, spacing: 0) {
              ReproTreeView()
            }
            .padding(12)
            .background(Color.gray)
            Text("The arrow keys walk it")
          }
          Text("Second card below")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
      }
      .frame(width: 500, height: 600)
    }
  }

  @MainActor
  func testTreeVirtualListExpansionGrowsEnclosingCardAndShiftsContentBelow() async throws {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ReproTreeDocument())
    )
    renderer.resize(to: Size(width: 500, height: 600))
    renderer.mount()

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    for i in 0..<8 {
      _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: UInt64(i + 1), rowIndex: i))
    }
    let listFrameBefore = try XCTUnwrap(backend.nodeFrames[listID])
    let belowID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "The arrow keys walk it" }?.key
    )
    let belowYBefore = try XCTUnwrap(backend.nodeFrames[belowID]).minY

    let stylesBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "styles" }?.key
    )
    renderer.dispatchTap(stylesBtn)

    XCTAssertEqual(
      backend.liveNodes[listID]?.props.virtualListCount,
      9,
      "virtualListCount must update 8->9 after clicking styles"
    )
    let listFrameAfter = try XCTUnwrap(backend.nodeFrames[listID])
    let belowYAfter = try XCTUnwrap(backend.nodeFrames[belowID]).minY
    XCTAssertGreaterThan(
      listFrameAfter.height,
      listFrameBefore.height + 20.0,
      "Expanding Tree virtualList from 8->9 rows must grow virtualList height (before=\(listFrameBefore.height), after=\(listFrameAfter.height))"
    )
    XCTAssertGreaterThan(
      belowYAfter,
      belowYBefore + 20.0,
      "Note text below Files card must shift down when Tree expands (before=\(belowYBefore), after=\(belowYAfter))"
    )
  }

  // MARK: - Regression tests (specs/performance.md §5.3 & §8.2(3))

  private struct GeoStatefulLeaf: View {
    let tag: String
    let appear: CounterBox
    let disappear: CounterBox
    @State private var count = 0

    var body: some View {
      Button("GeoInc-\(tag)-\(count)") { count += 1 }
        .frame(height: 28)
        .onAppear { appear.count += 1 }
        .onDisappear { disappear.count += 1 }
    }
  }

  private struct GeometryRetentionHost: View {
    @State private var siblingTick = 0
    let outerAppear: CounterBox
    let outerDisappear: CounterBox
    let innerAppear: CounterBox
    let innerDisappear: CounterBox

    var body: some View {
      VStack(spacing: 8) {
        Button("GeoSibling-\(siblingTick)") { siblingTick += 1 }
          .frame(height: 28)
        GeometryReader { _ in
          VStack(spacing: 4) {
            GeoStatefulLeaf(tag: "Outer", appear: outerAppear, disappear: outerDisappear)
            GeometryReader { innerProxy in
              GeoStatefulLeaf(tag: "Inner", appear: innerAppear, disappear: innerDisappear)
                .frame(width: max(40, innerProxy.size.width), height: 28)
            }
            .frame(height: 32)
          }
        }
        .frame(width: 240, height: 120)
      }
      .frame(width: 300, height: 220)
    }
  }

  @MainActor
  func testGeometryReaderCleanFrameRetainsStateLifecycleAndNestedScopes() async throws {
    StateRegistry.shared.reset()
    let outerAppear = CounterBox()
    let outerDisappear = CounterBox()
    let innerAppear = CounterBox()
    let innerDisappear = CounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        GeometryRetentionHost(
          outerAppear: outerAppear,
          outerDisappear: outerDisappear,
          innerAppear: innerAppear,
          innerDisappear: innerDisappear
        )
      )
    )
    renderer.resize(to: Size(width: 300, height: 220))
    renderer.mount()

    XCTAssertEqual(outerAppear.count, 1)
    XCTAssertEqual(outerDisappear.count, 0)
    XCTAssertEqual(innerAppear.count, 1)
    XCTAssertEqual(innerDisappear.count, 0)

    for expected in 1...2 {
      let outerBtn = try XCTUnwrap(
        backend.liveNodes.first {
          $0.value.kind == .button && $0.value.props.text == "GeoInc-Outer-\(expected - 1)"
        }?.key
      )
      renderer.dispatchTap(outerBtn)
      XCTAssertTrue(
        backend.liveNodes.values.contains { $0.kind == .button && $0.props.text == "GeoInc-Outer-\(expected)" }
      )
    }

    let innerBtn0 = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "GeoInc-Inner-0" }?.key
    )
    renderer.dispatchTap(innerBtn0)
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .button && $0.props.text == "GeoInc-Inner-1" }
    )

    // Mutate an unrelated sibling repeatedly while outer & nested GeometryReader frames stay clean.
    for step in 0..<5 {
      let siblingBtn = try XCTUnwrap(
        backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "GeoSibling-\(step)" }?.key
      )
      renderer.dispatchTap(siblingBtn)
    }

    XCTAssertEqual(outerDisappear.count, 0, "Clean-frame GeometryReader must not trigger onDisappear")
    XCTAssertEqual(innerDisappear.count, 0, "Clean-frame nested GeometryReader must not trigger onDisappear")
    XCTAssertEqual(outerAppear.count, 1, "Clean-frame GeometryReader must not re-fire onAppear")
    XCTAssertEqual(innerAppear.count, 1, "Clean-frame nested GeometryReader must not re-fire onAppear")
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .button && $0.props.text == "GeoInc-Outer-2" },
      "Outer GeometryReader @State must survive unrelated sibling renders"
    )
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .button && $0.props.text == "GeoInc-Inner-1" },
      "Nested GeometryReader @State must survive unrelated sibling renders"
    )

    // Nested GeometryReader state remains interactive after clean-frame retention.
    let innerBtn1 = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "GeoInc-Inner-1" }?.key
    )
    renderer.dispatchTap(innerBtn1)
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .button && $0.props.text == "GeoInc-Inner-2" }
    )
    XCTAssertEqual(outerDisappear.count, 0)
    XCTAssertEqual(innerDisappear.count, 0)
  }

  private struct DirectScrollSmallVirtualListHost: View {
    let counter: CounterBox
    var body: some View {
      ScrollView {
        LazyVStack(spacing: 4) {
          ForEach(0..<10, id: \.self) { i in
            VirtualRowProbe(label: "Direct \(i)", counter: counter)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private struct NestedVStackSmallVirtualListHost: View {
    let counter: CounterBox
    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          LazyVStack(spacing: 4) {
            ForEach(0..<10, id: \.self) { i in
              VirtualRowProbe(label: "Nested \(i)", counter: counter)
            }
          }
          Text("AfterNestedList")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(width: 280, height: 500)
    }
  }

  @MainActor
  func testDirectScrollVirtualListSkipsEagerLayoutEvalWhileNestedStackMeasuresAndExpands() async throws {
    // 1. Direct ScrollView { LazyVStack { ForEach(0..<10) } } (below virtualizationThreshold=24):
    //    layout and viewport resize must NOT eagerly evaluate any row bodies.
    StateRegistry.shared.reset()
    let directCounter = CounterBox()
    let directBackend = FakeNativeBackend()
    let directRenderer = NativeRenderer(
      backend: directBackend,
      root: AnyView(DirectScrollSmallVirtualListHost(counter: directCounter))
    )
    directRenderer.resize(to: Size(width: 320, height: 240))
    directRenderer.mount()

    XCTAssertEqual(
      directCounter.count,
      0,
      "Direct ScrollView { LazyVStack } must perform 0 eager row body evaluations during mount layout"
    )
    for size in [Size(width: 420, height: 300), Size(width: 500, height: 360)] {
      directRenderer.resize(to: size)
    }
    XCTAssertEqual(
      directCounter.count,
      0,
      "Direct ScrollView { LazyVStack } must perform 0 eager row body evaluations during resize"
    )
    let directListID = try XCTUnwrap(directRenderer.firstNodeID(of: .virtualList))
    let directFrame = try XCTUnwrap(directBackend.nodeFrames[directListID])
    XCTAssertEqual(directFrame.width, 500, accuracy: 1.0)
    XCTAssertEqual(directFrame.height, 360, accuracy: 1.0)
    // Pull-based bind still evaluates on demand.
    _ = try XCTUnwrap(directRenderer.bindVirtualRow(listID: directListID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(directCounter.count, 1)

    // 2. Non-direct-scroll VStack { LazyVStack { ForEach(0..<10) }; Text("AfterNestedList") }:
    //    must still measure rows so the list expands to full intrinsic height and pushes siblings below.
    StateRegistry.shared.reset()
    let nestedCounter = CounterBox()
    let nestedBackend = FakeNativeBackend()
    let nestedRenderer = NativeRenderer(
      backend: nestedBackend,
      root: AnyView(NestedVStackSmallVirtualListHost(counter: nestedCounter))
    )
    nestedRenderer.resize(to: Size(width: 280, height: 500))
    nestedRenderer.mount()

    XCTAssertGreaterThan(
      nestedCounter.count,
      0,
      "Non-direct-scroll VStack { LazyVStack } must still measure rows for intrinsic height"
    )
    let nestedListID = try XCTUnwrap(nestedRenderer.firstNodeID(of: .virtualList))
    let nestedListFrame = try XCTUnwrap(nestedBackend.nodeFrames[nestedListID])
    // 10 rows * 28pt + 9 * 4pt spacing = 316pt
    XCTAssertEqual(nestedListFrame.height, 316, accuracy: 2.0)
    let afterID = try XCTUnwrap(
      nestedBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "AfterNestedList" }?.key
    )
    let afterFrame = try XCTUnwrap(nestedBackend.nodeFrames[afterID])
    XCTAssertGreaterThanOrEqual(afterFrame.minY, nestedListFrame.maxY - 0.5)
  }

  private struct EquatableVirtualSlotRow: View, Equatable {
    let id: Int
    let selected: Bool
    let counter: CounterBox

    static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.id == rhs.id && lhs.selected == rhs.selected
    }

    var body: some View {
      counter.count += 1
      return HStack {
        Text("EqRow \(id)\(selected ? " *" : "")")
      }
      .frame(height: 28)
    }
  }

  private struct EquatableVirtualSelectionHost: View {
    @State private var selectedIndex = 0
    let rowCounters: [CounterBox]

    var body: some View {
      VStack(spacing: 6) {
        Button("NextEqSelection") { selectedIndex = (selectedIndex + 1) % rowCounters.count }
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(0..<rowCounters.count, id: \.self) { i in
              EquatableVirtualSlotRow(
                id: i,
                selected: i == selectedIndex,
                counter: rowCounters[i]
              )
              .padding(.horizontal, 4)
            }
          }
        }
        .frame(width: 280, height: 180)
      }
      .frame(width: 300, height: 240)
    }
  }

  @MainActor
  func testVirtualListRebindPreservesEquatableSkippingOnUnchangedRows() async throws {
    StateRegistry.shared.reset()
    let counters = (0..<5).map { _ in CounterBox() }
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(EquatableVirtualSelectionHost(rowCounters: counters))
    )
    renderer.resize(to: Size(width: 300, height: 240))
    renderer.mount()

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    for i in 0..<5 {
      _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: UInt64(i + 1), rowIndex: i))
    }
    let afterBind = counters.map(\.count)
    for i in 0..<5 {
      XCTAssertGreaterThanOrEqual(afterBind[i], 1)
    }

    let nextBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "NextEqSelection" }?.key
    )
    renderer.dispatchTap(nextBtn)

    // Only deselected row 0 and newly selected row 1 may re-evaluate; rows 2..4 must hit Equatable cache.
    XCTAssertEqual(counters[0].count, afterBind[0] + 1, "Deselected row 0 must re-evaluate")
    XCTAssertEqual(counters[1].count, afterBind[1] + 1, "Newly selected row 1 must re-evaluate")
    for i in 2..<5 {
      XCTAssertEqual(
        counters[i].count,
        afterBind[i],
        "Unchanged Equatable virtual row \(i) must be skipped on rebindActiveSlotsIfNeeded"
      )
    }
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "EqRow 0" })
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "EqRow 1 *" })
  }

  private struct ScrollTargetBoxPerfHost: View {
    @State private var selection = 0
    @State private var scrollNonce = 0
    let hostEvalCounter: CounterBox
    let rowEvalCounter: CounterBox

    var body: some View {
      hostEvalCounter.count += 1
      return VStack(spacing: 4) {
        Button("StepScrollSelection") {
          selection = (selection + 1) % 30
          scrollNonce += 1
        }
        ScrollViewReader { proxy in
          VStack(spacing: 4) {
            Button("JumpScrollTo12") {
              proxy.scrollTo(12, anchor: nil)
            }
            ScrollView {
              LazyVStack(spacing: 0) {
                ForEach(0..<30, id: \.self) { i in
                  VirtualRowProbe(
                    label: "ScrollItem \(i)\(i == selection ? " *" : "")",
                    counter: rowEvalCounter
                  )
                }
              }
            }
            .frame(width: 280, height: 180)
            .onChange(of: scrollNonce) { _, _ in
              proxy.scrollTo(selection, anchor: nil)
            }
          }
        }
      }
      .frame(width: 300, height: 260)
    }
  }

  @MainActor
  func testScrollViewReaderScrollTargetBoxEmitsScrollToItemInPass0WithoutExtraPassesOrRebinds() async throws {
    StateRegistry.shared.reset()
    let tmpURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswiftui_scroll_box_\(UUID().uuidString).csv")
    defer { try? FileManager.default.removeItem(at: tmpURL) }

    let hostCounter = CounterBox()
    let rowCounter = CounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ScrollTargetBoxPerfHost(hostEvalCounter: hostCounter, rowEvalCounter: rowCounter))
    )
    renderer.perfTracer = NativePerfCSVTracer(path: tmpURL.path)
    renderer.resize(to: Size(width: 300, height: 260))
    renderer.mount()

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    for i in 0..<5 {
      _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: UInt64(i + 1), rowIndex: i))
    }

    let monitor = PerfMonitor(capacity: 32, warmup: 0)
    renderer.perfMonitor = monitor
    backend.resetHistory()
    let hostBefore = hostCounter.count
    let rowsBefore = rowCounter.count

    let stepBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "StepScrollSelection" }?.key
    )
    renderer.dispatchTap(stepBtn)

    // Pass 0 alone must evaluate host once, rebind the 5 active slots once, and emit .scrollToItem(1).
    XCTAssertEqual(
      monitor.snapshot().totalPasses,
      1,
      "onChange -> proxy.scrollTo must complete in Pass 0 without state_p1 / state_p2 follow-up passes"
    )
    XCTAssertEqual(hostCounter.count, hostBefore + 1, "Host body must evaluate once per selection step")
    XCTAssertEqual(
      rowCounter.count,
      rowsBefore + 5,
      "Active slots must rebind once for Pass 0 selection update, with zero second rebind pass"
    )
    XCTAssertTrue(
      backend.allMutations.contains(.scrollToItem(listID: listID, index: 1)),
      "Pass 0 must emit .scrollToItem for target index 1"
    )

    // Direct proxy.scrollTo outside onChange must scroll without rebinding any ForEach slots.
    backend.resetHistory()
    let rowsBeforeJump = rowCounter.count
    let jumpBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "JumpScrollTo12" }?.key
    )
    renderer.dispatchTap(jumpBtn)
    XCTAssertTrue(
      backend.allMutations.contains(.scrollToItem(listID: listID, index: 12)),
      "Direct proxy.scrollTo must emit .scrollToItem for target index 12"
    )
    XCTAssertEqual(
      rowCounter.count,
      rowsBeforeJump,
      "Standalone proxy.scrollTo must NOT re-evaluate or rebind virtual list rows"
    )

    renderer.unmount()
    let csv = try String(contentsOf: tmpURL, encoding: .utf8)
    let triggers = csv.split(separator: "\n").dropFirst().compactMap {
      $0.split(separator: ",").dropFirst().first.map(String.init)
    }
    XCTAssertFalse(
      triggers.contains(where: { $0.hasSuffix("_p1") || $0.hasSuffix("_p2") }),
      "Expected zero _p1/_p2 follow-up passes; triggers=\(triggers)"
    )
  }

  @MainActor
  func testImageFromMemoryPopulatesNativeNodePropsWithoutDiskWrites() async throws {
    StateRegistry.shared.reset()
    let pngBytes = Data([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ])
    let tempDirs = [
      FileManager.default.temporaryDirectory.appendingPathComponent("CrossAppKitImages", isDirectory: true),
      FileManager.default.temporaryDirectory.appendingPathComponent("CrossUIKitImages", isDirectory: true),
    ]
    let filesBefore = tempDirs.map { Set((try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? []) }

    let memKey = "mem://perf_test_icon_\(UUID().uuidString)"
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        Image._fromMemory(
          key: memKey,
          data: pngBytes,
          size: CGSize(width: 24, height: 24),
          isTemplate: false
        )
        .resizable()
        .frame(width: 24, height: 24)
      )
    )
    renderer.resize(to: Size(width: 100, height: 100))
    renderer.mount()

    let imageNode = try XCTUnwrap(backend.liveNodes.values.first { $0.kind == .image })
    XCTAssertEqual(imageNode.props.imagePath, memKey)
    XCTAssertTrue(imageNode.props.imagePath.hasPrefix("mem://"))
    XCTAssertEqual(imageNode.props.imageData, pngBytes)

    let filesAfter = tempDirs.map { Set((try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? []) }
    XCTAssertEqual(filesAfter[0], filesBefore[0], "Image._fromMemory must not write temp files to CrossAppKitImages")
    XCTAssertEqual(filesAfter[1], filesBefore[1], "Image._fromMemory must not write temp files to CrossUIKitImages")
  }

  private enum CommitSpyOp: Equatable {
    case beginCommit
    case apply
    case batchSetFrames
    case setScrollContentSize
    case setVirtualSlotExtent
    case endCommit
  }

  @MainActor
  private final class CommitSpyNativeBackend: NativeNodeBackend {
    let inner = FakeNativeBackend()
    private(set) var ops: [CommitSpyOp] = []

    var leafMeasurer: (any LeafMeasurer)? {
      get { inner.leafMeasurer }
      set { inner.leafMeasurer = newValue }
    }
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

    func resetOps() {
      ops.removeAll()
    }

    func beginCommit() {
      ops.append(.beginCommit)
      inner.beginCommit()
    }

    func endCommit() {
      ops.append(.endCommit)
      inner.endCommit()
    }

    func apply(_ mutations: [NativeMutation]) {
      ops.append(.apply)
      inner.apply(mutations)
    }

    func batchSetFrames(_ updates: [(NativeNodeID, Rect)]) {
      ops.append(.batchSetFrames)
      inner.batchSetFrames(updates)
    }

    func setScrollContentSize(_ scrollID: NativeNodeID, size: Size) {
      ops.append(.setScrollContentSize)
      inner.setScrollContentSize(scrollID, size: size)
    }

    func setVirtualSlotExtent(_ listID: NativeNodeID, slotID: UInt64, extent: Double) {
      ops.append(.setVirtualSlotExtent)
      inner.setVirtualSlotExtent(listID, slotID: slotID, extent: extent)
    }

    func setColorScheme(_ scheme: ColorScheme?) {
      inner.setColorScheme(scheme)
    }

    func syncHostedView(id: NativeNodeID, adapter: AnyObject?) {
      inner.syncHostedView(id: id, adapter: adapter)
    }
  }

  private struct ExpandableCommitSlotRow: View {
    let index: Int
    @State private var tall = false

    var body: some View {
      Button("CommitSlot-\(index)-\(tall ? "Tall" : "Short")") {
        tall.toggle()
      }
      .frame(height: tall ? 56 : 28)
    }
  }

  private struct CommitBatchHost: View {
    var body: some View {
      VStack(spacing: 8) {
        ScrollView {
          VStack(spacing: 4) {
            ForEach(0..<10, id: \.self) { i in
              Text("ScrollLine \(i)").frame(height: 24)
            }
          }
        }
        .frame(width: 200, height: 100)

        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { i in
              ExpandableCommitSlotRow(index: i)
            }
          }
        }
        .frame(width: 200, height: 120)
      }
      .frame(width: 240, height: 280)
    }
  }

  @MainActor
  func testNativeRendererWrapsFullCommitInSingleBeginEndCommitPair() async throws {
    StateRegistry.shared.reset()
    let spy = CommitSpyNativeBackend()
    let renderer = NativeRenderer(
      backend: spy,
      root: AnyView(CommitBatchHost())
    )
    spy.resetOps()
    renderer.resize(to: Size(width: 240, height: 280))
    renderer.mount()

    // 1. Mount commit must wrap apply + batchSetFrames + setScrollContentSize in exactly one begin/end pair.
    XCTAssertEqual(spy.ops.first, .beginCommit, "Commit must start with beginCommit(); ops=\(spy.ops)")
    XCTAssertEqual(spy.ops.last, .endCommit, "Commit must end with endCommit(); ops=\(spy.ops)")
    XCTAssertEqual(spy.ops.filter { $0 == .beginCommit }.count, 1)
    XCTAssertEqual(spy.ops.filter { $0 == .endCommit }.count, 1)
    XCTAssertTrue(spy.ops.contains(.apply))
    XCTAssertTrue(spy.ops.contains(.batchSetFrames))
    XCTAssertTrue(spy.ops.contains(.setScrollContentSize))

    // 2. Virtual row bind commit must also be wrapped in one begin/end pair.
    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    spy.resetOps()
    _ = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(spy.ops.first, .beginCommit)
    XCTAssertEqual(spy.ops.last, .endCommit)
    XCTAssertEqual(spy.ops.filter { $0 == .beginCommit }.count, 1)
    XCTAssertEqual(spy.ops.filter { $0 == .endCommit }.count, 1)
    XCTAssertTrue(spy.ops.contains(.apply))
    XCTAssertTrue(spy.ops.contains(.batchSetFrames))

    // 3. Slot height change (28 -> 56) must wrap apply + batchSetFrames + setVirtualSlotExtent in one begin/end pair.
    let growBtn = try XCTUnwrap(
      spy.inner.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "CommitSlot-0-Short" }?.key
    )
    spy.resetOps()
    renderer.dispatchTap(growBtn)
    XCTAssertEqual(spy.ops.first, .beginCommit, "Slot rebind commit must start with beginCommit(); ops=\(spy.ops)")
    XCTAssertEqual(spy.ops.last, .endCommit, "Slot rebind commit must end with endCommit(); ops=\(spy.ops)")
    XCTAssertEqual(spy.ops.filter { $0 == .beginCommit }.count, 1)
    XCTAssertEqual(spy.ops.filter { $0 == .endCommit }.count, 1)
    XCTAssertTrue(spy.ops.contains(.apply))
    XCTAssertTrue(spy.ops.contains(.batchSetFrames))
    XCTAssertTrue(
      spy.ops.contains(.setVirtualSlotExtent),
      "Slot height change must emit setVirtualSlotExtent inside beginCommit/endCommit; ops=\(spy.ops)"
    )
  }

  // MARK: - Round 2 regression tests (mountedGeometryChildren, closed presentations, translucent CoalesceCache, duplicate bindVirtualRow)

  private final class SendableCounterBox: @unchecked Sendable {
    var count = 0
  }

  private struct CountingProbeShape: Shape {
    let counter: SendableCounterBox
    nonisolated func path(in rect: CGRect) -> Path {
      counter.count += 1
      var p = Path()
      p.addRect(rect)
      return p
    }
  }

  private struct StaticEquatableGeoBlock: View, Equatable {
    let evalCounter: CounterBox
    let pathCounter: SendableCounterBox
    static func == (lhs: Self, rhs: Self) -> Bool { true }

    var body: some View {
      evalCounter.count += 1
      return VStack(alignment: .leading, spacing: 4) {
        CountingProbeShape(counter: pathCounter)
          .fill(Color.blue)
          .frame(width: 40, height: 16)
        ForEach(0..<6, id: \.self) { i in
          Text("CachedInGeo \(i)")
        }
      }
      .frame(width: 200, alignment: .leading)
    }
  }

  private struct MountedGeometryPane: View {
    let blockCounter: CounterBox
    let pathCounter: SendableCounterBox
    var body: some View {
      GeometryReader { proxy in
        VStack(alignment: .leading, spacing: 4) {
          StaticEquatableGeoBlock(evalCounter: blockCounter, pathCounter: pathCounter).equatable()
          Text("GeoH=\(Int(proxy.size.height))")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
    }
  }

  private struct MountedGeometryReuseHost: View {
    let blockCounter: CounterBox
    let pathCounter: SendableCounterBox
    @State private var tick = 0
    var body: some View {
      VStack(alignment: .leading, spacing: 4) {
        Button("TickGeoParent-\(tick)") { tick += 1 }
          .frame(width: 180, height: 28)
        MountedGeometryPane(blockCounter: blockCounter, pathCounter: pathCounter)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  @MainActor
  func testMountedGeometryChildrenPreservesReusesLayoutForGeometryReaderDescendants() async throws {
    StateRegistry.shared.reset()
    let blockCounter = CounterBox()
    let pathCounter = SendableCounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(MountedGeometryReuseHost(blockCounter: blockCounter, pathCounter: pathCounter))
    )
    renderer.resize(to: Size(width: 260, height: 240))
    renderer.mount()

    XCTAssertEqual(blockCounter.count, 1)
    let mountedPaths = pathCounter.count
    XCTAssertGreaterThan(mountedPaths, 0, "CountingProbeShape.path(in:) must run on initial render+coalesce")
    let initialGeoText = try XCTUnwrap(
      backend.liveNodes.values.first { $0.kind == .text && $0.props.text.hasPrefix("GeoH=") }?.props.text
    )

    // 1. Re-evaluating MountedGeometryReuseHost rebuilds MountedGeometryPane with a fresh
    //    empty `.geometry` element (`children = []`). Only `NativeRenderer.mountedGeometryChildren`
    //    supplies `priorMountedChild` so `StaticEquatableGeoBlock` keeps `reusesLayout = true`
    //    and hits `CoalesceCache` without re-invoking `CountingProbeShape.path(in:)`.
    for step in 0..<3 {
      let tickBtn = try XCTUnwrap(
        backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "TickGeoParent-\(step)" }?.key
      )
      renderer.dispatchTap(tickBtn)
    }
    XCTAssertEqual(blockCounter.count, 1, "Equatable child inside GeometryReader must not re-evaluate on parent ticks")
    XCTAssertEqual(
      pathCounter.count,
      mountedPaths,
      "mountedGeometryChildren must preserve reusesLayout so GeometryReader descendants hit CoalesceCache"
    )

    // 2. Resizing height updates `GeoH` while keeping the pinned Equatable subtree cached.
    var previousGeoText = initialGeoText
    for h in [280.0, 320.0, 360.0] {
      renderer.resize(to: Size(width: 260, height: h))
      let updatedGeoText = try XCTUnwrap(
        backend.liveNodes.values.first { $0.kind == .text && $0.props.text.hasPrefix("GeoH=") }?.props.text
      )
      XCTAssertNotEqual(updatedGeoText, previousGeoText, "GeometryReader must reflect updated height \(Int(h))")
      previousGeoText = updatedGeoText
    }
    XCTAssertEqual(blockCounter.count, 1, "Equatable child inside GeometryReader must stay cached across height resizes")
    XCTAssertEqual(
      pathCounter.count,
      mountedPaths,
      "Height resizes must preserve reusesLayout and CoalesceCache hits for stationary GeometryReader descendants"
    )
  }

  private struct ClosedPresentationCard: View, Equatable {
    let pathCounter: SendableCounterBox
    static func == (lhs: Self, rhs: Self) -> Bool { true }
    var body: some View {
      VStack(spacing: 4) {
        CountingProbeShape(counter: pathCounter)
          .fill(Color.blue)
          .frame(width: 32, height: 16)
        Text("ClosedPopoverAnchor")
          .popover(isPresented: .constant(false)) {
            Text("Hidden Popover Body")
          }
        Text("ClosedSheetAnchor")
          .sheet(isPresented: .constant(false)) {
            Text("Hidden Sheet Body")
          }
      }
      .frame(width: 220, alignment: .leading)
    }
  }

  private struct ClosedPresentationHost: View {
    let pathCounter: SendableCounterBox
    @State private var siblingFlag = false
    var body: some View {
      VStack(spacing: 6) {
        Button("ToggleClosedPresSibling") { siblingFlag.toggle() }
          .frame(width: 180, height: 28)
        Rectangle()
          .fill(siblingFlag ? Color.blue : Color.gray)
          .frame(width: 40, height: 20)
        ClosedPresentationCard(pathCounter: pathCounter).equatable()
      }
      .frame(width: 280, height: 220)
    }
  }

  @MainActor
  func testClosedPresentationDoesNotSetHasPresentationOrHasDynamicLayout() async throws {
    StateRegistry.shared.reset()
    let saved = EnvironmentValues.current
    var env = EnvironmentValues()
    env.usesNativeVirtualization = true
    env.usesNativeScroll = true
    EnvironmentValues.current = env
    defer { EnvironmentValues.current = saved }

    // 1. Closed popover + closed sheet must NOT set hasPresentation or hasDynamicLayout.
    let closedView = VStack(spacing: 4) {
      Text("Trigger")
        .popover(isPresented: .constant(false)) {
          Text("Closed Popover Content")
        }
      Text("SheetTrigger")
        .sheet(isPresented: .constant(false)) {
          Text("Closed Sheet Content")
        }
    }
    var closedEl = normalize(_render(closedView, path: ViewPath()))
    resolveEnvironment(&closedEl, colorScheme: .light)
    LayoutEngine().layout(root: &closedEl, in: Size(width: 300, height: 200))
    XCTAssertFalse(closedEl.hasPresentation, "Closed .popover/.sheet must NOT set hasPresentation")
    XCTAssertFalse(closedEl.hasDynamicLayout, "Closed .popover/.sheet must NOT set hasDynamicLayout")

    // 2. Open popover MUST still set hasPresentation and hasDynamicLayout.
    let openView = VStack(spacing: 4) {
      Text("Trigger")
        .popover(isPresented: .constant(true)) {
          Text("Open Popover Content")
        }
    }
    var openEl = normalize(_render(openView, path: ViewPath()))
    resolveEnvironment(&openEl, colorScheme: .light)
    LayoutEngine().layout(root: &openEl, in: Size(width: 300, height: 200))
    XCTAssertTrue(openEl.hasPresentation, "Open .popover must set hasPresentation")
    XCTAssertTrue(openEl.hasDynamicLayout, "Open .popover must set hasDynamicLayout")

    // 3. Closed presentations inside NativeRenderer must preserve reusesLayout + CoalesceCache
    //    across unrelated sibling toggles (CountingProbeShape.path(in:) stays at 1).
    StateRegistry.shared.reset()
    let pathCounter = SendableCounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(ClosedPresentationHost(pathCounter: pathCounter)))
    renderer.resize(to: Size(width: 280, height: 220))
    renderer.mount()

    let mountedPaths = pathCounter.count
    XCTAssertGreaterThan(mountedPaths, 0)
    let btn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "ToggleClosedPresSibling" }?.key
    )
    for _ in 0..<4 {
      renderer.dispatchTap(btn)
    }
    XCTAssertEqual(
      pathCounter.count,
      mountedPaths,
      "Closed .popover/.sheet subtree must preserve reusesLayout and CoalesceCache hits across sibling updates"
    )
  }

  private struct TranslucentSubtreeCard: View, Equatable {
    let pathCounter: SendableCounterBox
    static func == (lhs: Self, rhs: Self) -> Bool { true }
    var body: some View {
      VStack(spacing: 4) {
        CountingProbeShape(counter: pathCounter)
          .fill(Color.blue)
          .frame(width: 24, height: 12)
        Text("HalfAlpha")
          .opacity(0.45)
        VStack(spacing: 2) {
          Text("NestedAlpha")
            .opacity(0.5)
        }
        .opacity(0.5)
      }
      .frame(width: 180, height: 84)
    }
  }

  private struct TranslucentCoalesceHost: View {
    let pathCounter: SendableCounterBox
    @State private var tick = 0
    @State private var dimOuter = false
    var body: some View {
      VStack(spacing: 6) {
        HStack(spacing: 6) {
          Button("TickOpaque-\(tick)") { tick += 1 }
          Button("DimOuter") { dimOuter.toggle() }
        }
        TranslucentSubtreeCard(pathCounter: pathCounter)
          .equatable()
          .opacity(dimOuter ? 0.5 : 1.0)
      }
      .frame(width: 240, height: 160)
    }
  }

  @MainActor
  func testCoalesceCacheCachesSubtreesWithTranslucentChildrenAndPreservesOpacity() async throws {
    // 1. Direct CoalesceCache check: pass 2 with `reusesLayout = true` hits `CoalesceCache`
    //    for a subtree containing `.opacity(< 1)` children, reusing the non-zero `coalescedToken`
    //    and preserving exact effective opacities without double-multiplying.
    StateRegistry.shared.reset()
    let saved = EnvironmentValues.current
    var env = EnvironmentValues()
    env.usesNativeVirtualization = true
    env.usesNativeScroll = true
    EnvironmentValues.current = env
    defer { EnvironmentValues.current = saved }

    let directPathCounter = SendableCounterBox()
    let graph = EvaluationGraph()
    let path = ViewPath()
    let layoutEngine = LayoutEngine()
    let viewport = Size(width: 220, height: 140)
    var noCommands: [RenderCommand]? = nil
    var allocator = NodeIDAllocator()

    func renderCardRoot() -> Element {
      graph.evaluateRoot {
        _render(
          VStack(spacing: 4) {
            Text("Sibling")
            TranslucentSubtreeCard(pathCounter: directPathCounter).equatable()
          }
          .frame(width: 220, height: 140),
          path: path
        )
      }
    }

    var el1 = normalize(renderCardRoot())
    let norm1 = el1
    resolveEnvironment(&el1, colorScheme: .light)
    layoutEngine.layout(root: &el1, in: viewport, animator: nil, evaluations: graph, renderPass: 1, now: 0)
    assignKeys(&el1)
    mountSubtree(&el1, parent: nil, index: 0, commands: &noCommands, allocator: &allocator)

    let cache = NativeNodeCoalescer.CoalesceCache()
    let pass1 = NativeNodeCoalescer.coalesceEngineLayoutRoot(el1, viewportSize: viewport, cache: cache)
    let pass1Paths = directPathCounter.count
    XCTAssertGreaterThan(pass1Paths, 0)

    var el2 = normalize(renderCardRoot(), previous: norm1)
    resolveEnvironment(&el2, colorScheme: .light, previous: el1)
    layoutEngine.layout(root: &el2, in: viewport, animator: nil, evaluations: graph, previous: el1, renderPass: 2, now: 0)
    assignKeys(&el2)
    reconcile(old: el1, new: &el2, parent: nil, index: 0, commands: &noCommands, allocator: &allocator)

    let pass2 = NativeNodeCoalescer.coalesceEngineLayoutRoot(el2, viewportSize: viewport, cache: cache)
    XCTAssertEqual(directPathCounter.count, pass1Paths, "Pass 2 must hit CoalesceCache without re-evaluating pathBuilder")

    func findCoalescedOpacity(
      in node: CoalescedNativeNode,
      text: String,
      ancestorOpacity: Double = 1.0
    ) -> (node: CoalescedNativeNode, effectiveOpacity: Double)? {
      let effective = ancestorOpacity * node.props.opacity
      if node.kind == .text && node.props.text == text {
        return (node, effective)
      }
      for child in node.children {
        if let found = findCoalescedOpacity(in: child, text: text, ancestorOpacity: effective) {
          return found
        }
      }
      return nil
    }

    let half1 = try XCTUnwrap(findCoalescedOpacity(in: pass1.root, text: "HalfAlpha"))
    let half2 = try XCTUnwrap(findCoalescedOpacity(in: pass2.root, text: "HalfAlpha"))
    let nested1 = try XCTUnwrap(findCoalescedOpacity(in: pass1.root, text: "NestedAlpha"))
    let nested2 = try XCTUnwrap(findCoalescedOpacity(in: pass2.root, text: "NestedAlpha"))

    XCTAssertNotEqual(half1.node.coalescedToken, 0, "Translucent child subtree must be admitted into CoalesceCache")
    XCTAssertEqual(half1.node.coalescedToken, half2.node.coalescedToken, "Pass 2 must reuse cached coalescedToken")
    XCTAssertEqual(half1.effectiveOpacity, 0.45, accuracy: 1e-4)
    XCTAssertEqual(half2.effectiveOpacity, 0.45, accuracy: 1e-4)
    XCTAssertEqual(nested1.effectiveOpacity, 0.25, accuracy: 1e-4)
    XCTAssertEqual(nested2.effectiveOpacity, 0.25, accuracy: 1e-4)

    // 2. End-to-end NativeRenderer check: unrelated sibling renders hit CoalesceCache with 0 card
    //    mutations and exact effective opacity; toggling outer `.opacity(0.5)` composes multiplicatively.
    func effectiveOpacity(of id: NativeNodeID, in backend: FakeNativeBackend) -> Double {
      var product = backend.liveNodes[id]?.props.opacity ?? 0
      var current = id
      var guardDepth = 0
      while guardDepth < 256,
        let parentID = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key,
        let parentNode = backend.liveNodes[parentID]
      {
        product *= parentNode.props.opacity
        current = parentID
        guardDepth += 1
      }
      return product
    }

    StateRegistry.shared.reset()
    let hostPathCounter = SendableCounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(TranslucentCoalesceHost(pathCounter: hostPathCounter))
    )
    renderer.resize(to: Size(width: 240, height: 160))
    renderer.mount()

    let mountedPaths = hostPathCounter.count
    XCTAssertGreaterThan(mountedPaths, 0)
    let halfID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "HalfAlpha" }?.key
    )
    let nestedID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "NestedAlpha" }?.key
    )
    XCTAssertEqual(effectiveOpacity(of: halfID, in: backend), 0.45, accuracy: 1e-3)
    XCTAssertEqual(effectiveOpacity(of: nestedID, in: backend), 0.25, accuracy: 1e-3)

    backend.resetHistory()
    for step in 0..<3 {
      let tickBtn = try XCTUnwrap(
        backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "TickOpaque-\(step)" }?.key
      )
      renderer.dispatchTap(tickBtn)
    }
    XCTAssertEqual(hostPathCounter.count, mountedPaths, "Unrelated renders must hit CoalesceCache for translucent card")
    XCTAssertEqual(effectiveOpacity(of: halfID, in: backend), 0.45, accuracy: 1e-3)
    XCTAssertEqual(effectiveOpacity(of: nestedID, in: backend), 0.25, accuracy: 1e-3)
    let cardMutations = backend.allMutations.filter { m in
      switch m {
      case .updateProps(let id, _, _): return id == halfID || id == nestedID
      default: return false
      }
    }
    XCTAssertTrue(cardMutations.isEmpty, "Unrelated renders must not re-mutate cached translucent children")

    let dimBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "DimOuter" }?.key
    )
    renderer.dispatchTap(dimBtn)
    let halfDimmedID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "HalfAlpha" }?.key
    )
    let nestedDimmedID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "NestedAlpha" }?.key
    )
    XCTAssertEqual(effectiveOpacity(of: halfDimmedID, in: backend), 0.225, accuracy: 1e-3)
    XCTAssertEqual(effectiveOpacity(of: nestedDimmedID, in: backend), 0.125, accuracy: 1e-3)

    // Restoring outer opacity to 1.0 must restore exact child effective opacities.
    let undimBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "DimOuter" }?.key
    )
    renderer.dispatchTap(undimBtn)
    let halfRestoredID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "HalfAlpha" }?.key
    )
    let nestedRestoredID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "NestedAlpha" }?.key
    )
    XCTAssertEqual(effectiveOpacity(of: halfRestoredID, in: backend), 0.45, accuracy: 1e-3)
    XCTAssertEqual(effectiveOpacity(of: nestedRestoredID, in: backend), 0.25, accuracy: 1e-3)
  }

  private struct DuplicateBindVirtualListHost: View {
    let counter: CounterBox
    @State private var revision = 0
    var body: some View {
      VStack(spacing: 4) {
        Button("BumpListRevision") { revision += 1 }
          .frame(width: 180, height: 24)
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(0..<10, id: \.self) { i in
              VirtualRowProbe(label: "DupBind \(i) r\(revision)", counter: counter)
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @MainActor
  func testDuplicateBindVirtualRowEarlyOutsWithoutReevaluatingRow() async throws {
    StateRegistry.shared.reset()
    let counter = CounterBox()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(DuplicateBindVirtualListHost(counter: counter))
    )
    renderer.resize(to: Size(width: 280, height: 220))
    renderer.mount()

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    let id1 = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(counter.count, 1)

    // 1. Duplicate bind with identical (sameItem, revision, crossAxisConstraint) must early-out cleanly.
    backend.resetHistory()
    let id2 = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(id2, id1)
    XCTAssertEqual(counter.count, 1, "Duplicate bindVirtualRow must NOT re-evaluate the row body")
    XCTAssertEqual(renderer.lastStats.reusedSlotBinds, 1)
    XCTAssertTrue(backend.allMutations.isEmpty, "Duplicate bindVirtualRow must emit 0 mutations")
    XCTAssertTrue(backend.frameBatches.isEmpty, "Duplicate bindVirtualRow must emit 0 frame updates")

    // 2. Main-axis height resize (same cross-axis width 280) + duplicate bind must still early-out.
    renderer.resize(to: Size(width: 280, height: 260))
    backend.resetHistory()
    let id3 = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(id3, id1)
    XCTAssertEqual(counter.count, 1, "Main-axis-only resize must preserve duplicate bindVirtualRow early-out")
    XCTAssertEqual(renderer.lastStats.reusedSlotBinds, 1)

    // 3. Revision change MUST re-evaluate the bound slot, and a subsequent duplicate bind early-outs again.
    let bumpBtn = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .button && $0.value.props.text == "BumpListRevision" }?.key
    )
    renderer.dispatchTap(bumpBtn)
    XCTAssertEqual(counter.count, 2, "Source revision change must re-evaluate the active virtual row")
    backend.resetHistory()
    let id4 = try XCTUnwrap(renderer.bindVirtualRow(listID: listID, slotID: 1, rowIndex: 0))
    XCTAssertEqual(id4, id1)
    XCTAssertEqual(counter.count, 2, "Duplicate bindVirtualRow after revision sync must early-out again")
    XCTAssertEqual(renderer.lastStats.reusedSlotBinds, 1)

    // 4. Cross-axis width change MUST re-layout the bound slot to the new width.
    renderer.resize(to: Size(width: 340, height: 260))
    let updatedSlotFrame = try XCTUnwrap(backend.nodeFrames[id1])
    XCTAssertEqual(updatedSlotFrame.width, 340, accuracy: 1.0)
  }
}
