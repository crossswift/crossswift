#if os(Linux)
import CrossAppKit
@testable import CrossSwiftUI
import CrossUIKit
import Foundation
import NativeAPI
import SwiftUIRuntime
import XCTest

final class GTK4BackendTests: XCTestCase {
  func testGTK4BackendMountsCounterAndUpdatesStateDelta() throws {
    try MainActor.assumeIsolated {
      guard GTK4Backend.isAvailable else {
        throw XCTSkip("GTK 4 host not built; run scripts/build-gtk4.sh to enable GTK 4 tests")
      }
      guard let backend = GTK4Backend(
        window: nil,
        title: "GTK4 Counter Probe",
        size: SwiftUIRuntime.Size(width: 480, height: 320)
      ) else {
        throw XCTSkip("GTK 4 display unavailable: \(GTK4Backend.lastError)")
      }

      struct CounterProbeView: SwiftUIRuntime.View {
        @State private var count = 0
        var body: some SwiftUIRuntime.View {
          VStack(spacing: 12) {
            Text("Count: \(count)")
              .font(.system(size: 18, weight: .semibold))
            Button("Increment") {
              count += 1
            }
          }
          .padding(16)
        }
      }

      let renderer = NativeRenderer(backend: backend, root: AnyView(CounterProbeView()))
      renderer.mount()
      backend.show()
      XCTAssertTrue(backend.sync(settleFrames: 1, timeoutMs: 2000))
      defer { renderer.unmount() }

      XCTAssertNotNil(renderer.rootNodeID)
      XCTAssertEqual(renderer.liveNodeCount, 3, "VStack + Text + Button should coalesce to 3 native GTK 4 nodes")

      let buttonID = try XCTUnwrap(renderer.firstNodeID(of: .button))
      renderer.dispatchTap(buttonID)
      renderer.renderIfNeeded()
      XCTAssertTrue(backend.sync(settleFrames: 1, timeoutMs: 2000))

      XCTAssertEqual(renderer.lastStats.createdCount, 0, "Counter increment must not recreate GTK 4 widgets")
      XCTAssertEqual(renderer.lastStats.removedCount, 0, "Counter increment must not destroy GTK 4 widgets")
      XCTAssertEqual(renderer.lastStats.updatedCount, 1, "Only the Text label should receive a delta update")
    }
  }

  func testGTK4BackendMountsControlsGradientsAndSFSymbolPaths() throws {
    try MainActor.assumeIsolated {
      guard GTK4Backend.isAvailable else {
        throw XCTSkip("GTK 4 host not built; run scripts/build-gtk4.sh to enable GTK 4 tests")
      }
      guard let backend = GTK4Backend(
        window: nil,
        title: "GTK4 Controls Probe",
        size: SwiftUIRuntime.Size(width: 640, height: 480)
      ) else {
        throw XCTSkip("GTK 4 display unavailable: \(GTK4Backend.lastError)")
      }

      struct ControlsProbeView: SwiftUIRuntime.View {
        @State private var toggleOn = true
        @State private var sliderVal = 0.4
        @State private var text = "Hello GTK 4"
        @State private var secret = ""
        @State private var choice = 1

        var body: some SwiftUIRuntime.View {
          VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
              Image(systemName: "sparkles")
                .foregroundStyle(Color.blue)
                .frame(width: 20, height: 20)
              Text("Pure Native GTK 4")
                .font(.system(size: 16, weight: .bold))
            }
            TextField("Type here", text: $text)
            SecureField("Password", text: $secret)
            Toggle("Dark Mode", isOn: $toggleOn)
            Slider(value: $sliderVal, in: 0...1)
            ProgressView(value: 0.65)
            ProgressView()
            Picker("Theme", selection: $choice) {
              Text("Light").tag(0)
              Text("Dark").tag(1)
            }
            LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing)
              .frame(width: 200, height: 24)
              .cornerRadius(8)
          }
          .padding(16)
        }
      }

      let renderer = NativeRenderer(backend: backend, root: AnyView(ControlsProbeView()))
      renderer.mount()
      backend.setColorScheme(.dark)
      backend.show()
      XCTAssertTrue(backend.sync(settleFrames: 2, timeoutMs: 2000))
      defer { renderer.unmount() }

      XCTAssertNotNil(renderer.firstNodeID(of: .path))
      XCTAssertNotNil(renderer.firstNodeID(of: .textField))
      XCTAssertNotNil(renderer.firstNodeID(of: .toggle))
      XCTAssertNotNil(renderer.firstNodeID(of: .slider))
      XCTAssertNotNil(renderer.firstNodeID(of: .progress))
      XCTAssertNotNil(renderer.firstNodeID(of: .picker))
      XCTAssertNotNil(renderer.firstNodeID(of: .gradient))
    }
  }

  func testGTK4BackendTenThousandRowVirtualListAndScrollBenchmark() throws {
    try MainActor.assumeIsolated {
      guard GTK4Backend.isAvailable else {
        throw XCTSkip("GTK 4 host not built; run scripts/build-gtk4.sh to enable GTK 4 tests")
      }
      guard let backend = GTK4Backend(
        window: nil,
        title: "GTK4 10k VirtualList Benchmark",
        size: SwiftUIRuntime.Size(width: 640, height: 480)
      ) else {
        throw XCTSkip("GTK 4 display unavailable: \(GTK4Backend.lastError)")
      }

      var evaluatedRows = 0

      struct ProbeView: SwiftUIRuntime.View {
        let onRowEval: () -> Void
        @State private var count = 0
        @State private var enabled = true

        var body: some SwiftUIRuntime.View {
          VStack(spacing: 8) {
            HStack(spacing: 8) {
              Text("Count: \(count)")
              Button("Increment") { count += 1 }
              Toggle("Active", isOn: $enabled)
            }
            ScrollView {
              LazyVStack(spacing: 4) {
                ForEach(0..<10_000, id: \.self) { index in
                  RowItem(index: index, onEval: onRowEval)
                }
              }
            }
          }
          .padding(12)
        }
      }

      struct RowItem: SwiftUIRuntime.View {
        let index: Int
        let onEval: () -> Void
        var body: some SwiftUIRuntime.View {
          let _ = onEval()
          return HStack(spacing: 8) {
            Text("Item #\(index)")
            Spacer()
            Text("Value \(index)")
          }
          .padding(6)
        }
      }

      let renderer = NativeRenderer(
        backend: backend,
        root: AnyView(ProbeView { evaluatedRows += 1 })
      )
      renderer.mount()
      backend.show()

      // Wait for GTK 4's real GtkListView + GtkSignalListItemFactory full viewport realization pass.
      for _ in 0..<5 {
        _ = backend.sync(settleFrames: 2, timeoutMs: 2000)
        if evaluatedRows >= 5 { break }
      }

      defer {
        renderer.unmount()
      }

      print("[GTK4BackendTests] 10,000-row virtual list initial evaluatedRows=\(evaluatedRows) liveNodes=\(renderer.liveNodeCount)")
      XCTAssertGreaterThan(evaluatedRows, 0, "GTK 4 GtkListView must bind visible viewport rows")
      XCTAssertLessThan(evaluatedRows, 250, "GTK 4 GtkListView must virtualize 10,000 rows in O(viewport)")
      XCTAssertNotNil(renderer.rootNodeID)

      // Scroll 100 steps across 18,000px (~500+ rows) of the 10,000-row list on real GTK 4
      // GtkScrolledWindow + GtkListView and measure per-step processing latency plus slot recycling.
      let scrollID = try XCTUnwrap(renderer.firstNodeID(of: .scrollView))
      var stepTimesMs: [Double] = []
      let beforeScrollEvals = evaluatedRows
      for step in 1...100 {
        let t0 = Date.timeIntervalSinceReferenceDate
        backend.scrollToOffset(scrollNodeID: scrollID, x: 0, y: Double(step * 180), animated: false)
        _ = backend.sync(settleFrames: 0, timeoutMs: 1000)
        let dt = (Date.timeIntervalSinceReferenceDate - t0) * 1000.0
        stepTimesMs.append(dt)
      }
      _ = backend.sync(settleFrames: 1, timeoutMs: 2000)
      stepTimesMs.sort()
      let p50 = stepTimesMs[stepTimesMs.count / 2]
      let p95 = stepTimesMs[Int(Double(stepTimesMs.count) * 0.95)]
      let maxMs = stepTimesMs.last ?? 0
      print(String(
        format: "[GTK4BackendTests] 100-step 10k-row scroll: p50=%.2fms p95=%.2fms max=%.2fms evalDelta=%d liveNodes=%d activeSlots=%d",
        p50, p95, maxMs, evaluatedRows - beforeScrollEvals, renderer.liveNodeCount,
        renderer.firstNodeID(of: .virtualList).map { renderer.activeSlotCount(for: $0) } ?? 0
      ))
      XCTAssertLessThan(renderer.liveNodeCount, 900, "Recycled GTK 4 GtkListView row pool must keep live node count O(viewport) vs 10,000 rows")
    }
  }

  func testGTK4NSHostingViewOrderFrontAndOrderOutLifecycle() throws {
    try MainActor.assumeIsolated {
      guard GTK4Backend.isAvailable else {
        throw XCTSkip("GTK 4 host not built: \(GTK4Backend.lastError)")
      }
      // Verify standard AppKit order: attach NSHostingView BEFORE makeKeyAndOrderFront,
      // then toggle orderOut / close cleanly without leaking a visible GTK 3 window.
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
      )
      window.title = "Deferred OrderFront GTK4"
      let hosting = NSHostingView(
        rootView: VStack(spacing: 8) {
          Text("Deferred AppKit Window")
          Button("OK") {}
        }.padding(12)
      )
      window.contentView = hosting
      XCTAssertFalse(window.isVisible)
      XCTAssertNotNil(window.onDidOrderFront, "GTK 4 NSHostingView must hook NSWindow.onDidOrderFront")
      XCTAssertNotNil(window.onDidOrderOut, "GTK 4 NSHostingView must hook NSWindow.onDidOrderOut")

      window.makeKeyAndOrderFront(nil)
      XCTAssertTrue(window.isVisible)

      window.orderOut(nil)
      XCTAssertFalse(window.isVisible)

      window.close()
    }
  }

  func testGTK4BackendTouchGesturesDragDoubleTapSecondaryAndGeometryReader() throws {
    try MainActor.assumeIsolated {
      guard GTK4Backend.isAvailable else {
        throw XCTSkip("GTK 4 host not built: \(GTK4Backend.lastError)")
      }
      guard let backend = GTK4Backend(
        window: nil,
        title: "GTK4 Touch Gestures Probe",
        size: SwiftUIRuntime.Size(width: 520, height: 360)
      ) else {
        throw XCTSkip("GTK 4 display unavailable: \(GTK4Backend.lastError)")
      }

      final class ProbeState {
        var doubleTapCount = 0
        var secondaryPoints: [CGPoint] = []
        var dragUpdates: [CGSize] = []
        var dragEnded = false
        var measuredSizes: [CGSize] = []
      }
      let state = ProbeState()

      struct TouchGesturesProbeView: SwiftUIRuntime.View {
        let state: ProbeState
        @State private var showPopover = true

        var body: some SwiftUIRuntime.View {
          VStack(spacing: 12) {
            GeometryReader { proxy in
              Color.blue
                .onAppear { state.measuredSizes.append(proxy.size) }
                .onChange(of: proxy.size) { state.measuredSizes.append($0) }
            }
            .frame(width: 240, height: 48)

            Text("Interactive Touch Target")
              .frame(width: 200, height: 44)
              .onTapGesture(count: 2) {
                state.doubleTapCount += 1
              }
              .onSecondaryClick { pt in
                state.secondaryPoints.append(pt)
              }
              .gesture(
                DragGesture(minimumDistance: 0)
                  .onChanged { val in state.dragUpdates.append(val.translation) }
                  .onEnded { _ in state.dragEnded = true }
              )

            Button("Open") {}
              .popover(isPresented: $showPopover) {
                Color.green.frame(width: 120, height: 60)
              }
          }
          .padding(16)
        }
      }

      let renderer = NativeRenderer(backend: backend, root: AnyView(TouchGesturesProbeView(state: state)))
      renderer.mount()
      backend.show()
      for _ in 0..<3 {
        _ = backend.sync(settleFrames: 2, timeoutMs: 2000)
      }
      defer { renderer.unmount() }

      XCTAssertNotNil(backend.onDoubleTap, "GTK4Backend must wire onDoubleTap")
      XCTAssertNotNil(backend.onSecondaryTap, "GTK4Backend must wire onSecondaryTap")
      XCTAssertNotNil(backend.onDrag, "GTK4Backend must wire onDrag")
      XCTAssertNotNil(backend.onNodeSizeChanged, "GTK4Backend must wire onNodeSizeChanged")

      // Find the interactive text node and verify double-tap, secondary-tap (touch long-press / right-click),
      // and drag dispatch through NativeRenderer.
      let textID = try XCTUnwrap(renderer.firstNodeID(of: .text))
      renderer.dispatchDoubleTap(textID)
      XCTAssertEqual(state.doubleTapCount, 1)

      renderer.dispatchSecondaryTap(textID, at: SwiftUIRuntime.Point(x: 42, y: 18))
      XCTAssertEqual(state.secondaryPoints.count, 1)
      XCTAssertEqual(state.secondaryPoints.first?.x ?? 0, 42, accuracy: 0.5)
      XCTAssertEqual(state.secondaryPoints.first?.y ?? 0, 18, accuracy: 0.5)

      renderer.dispatchDrag(
        textID,
        phase: 0,
        start: SwiftUIRuntime.Point(x: 10, y: 10),
        current: SwiftUIRuntime.Point(x: 10, y: 10)
      )
      renderer.dispatchDrag(
        textID,
        phase: 1,
        start: SwiftUIRuntime.Point(x: 10, y: 10),
        current: SwiftUIRuntime.Point(x: 55, y: 12)
      )
      renderer.dispatchDrag(
        textID,
        phase: 2,
        start: SwiftUIRuntime.Point(x: 10, y: 10),
        current: SwiftUIRuntime.Point(x: 80, y: 14)
      )
      XCTAssertGreaterThanOrEqual(state.dragUpdates.count, 2)
      XCTAssertEqual(state.dragUpdates.last?.width ?? 0, 45, accuracy: 0.5)
      XCTAssertTrue(state.dragEnded)

      // Verify GeometryReader received real non-zero size feedback from GTK 4 layout.
      XCTAssertTrue(
        state.measuredSizes.contains { $0.width > 10 && $0.height > 10 },
        "GeometryReader should receive allocated widget size from GTK4Host; got \(state.measuredSizes)"
      )
    }
  }

  func testGTK4IsDefaultBackendForNSHostingViewAndUIHostingController() throws {
    try MainActor.assumeIsolated {
      guard GTK4Backend.isAvailable else {
        throw XCTSkip("GTK 4 host not built: \(GTK4Backend.lastError)")
      }
      // Verify default selection (without CROSS_SWIFTUI_BACKEND override) chooses GTK 4.
      try DesktopBackendSelection.withBackendMode(.defaultNative) {
        XCTAssertTrue(DesktopBackendSelection.prefersGTK4)

        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 360, height: 240),
          styleMask: [.titled, .closable],
          backing: .buffered,
          defer: false
        )
        let nsHosting = NSHostingView(
          rootView: VStack(spacing: 8) {
            Text("Default GTK4 AppKit")
            Button("OK") {}
          }.padding(12)
        )
        window.contentView = nsHosting
        XCTAssertNotNil(nsHosting.gtk4Backend, "NSHostingView must attach GTK4Backend by default")
        XCTAssertNotNil(nsHosting.nativeRenderer, "NSHostingView must attach NativeRenderer by default")
        XCTAssertNil(nsHosting.renderer, "Legacy GTK 3 Renderer must not be instantiated when GTK 4 is available")
        window.close()

        let session = UISceneSession(role: .windowApplication)
        let scene = UIWindowScene(session: session, connectionOptions: .init())
        let uiWindow = UIWindow(windowScene: scene)
        uiWindow.frame = CGRect(x: 0, y: 0, width: 360, height: 240)
        let uiHosting = UIHostingController(
          rootView: VStack(spacing: 8) {
            Text("Default GTK4 UIKit")
            Button("Done") {}
          }.padding(12)
        )
        uiWindow.rootViewController = uiHosting
        uiWindow.makeKeyAndVisible()
        XCTAssertNotNil(uiHosting.hostingView.gtk4Backend, "_UIHostingView must attach GTK4Backend by default")
        XCTAssertNotNil(uiHosting.hostingView.nativeRenderer, "_UIHostingView must attach NativeRenderer by default")
        XCTAssertNil(uiHosting.hostingView.renderer, "Legacy GTK 3 Renderer must not be instantiated when GTK 4 is available")
        uiWindow.isHidden = true
      }
    }
  }
}
#endif
