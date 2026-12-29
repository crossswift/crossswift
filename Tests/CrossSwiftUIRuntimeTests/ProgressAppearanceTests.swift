import XCTest
@testable import CrossSwiftUIRuntime

/// Leaf measurer simulating GTK 4's native `GtkProgressBar` minimum width (150pt)
/// so tests catch any regression that falls back to native `.progressIndicator` sizing.
private final class WideNativeProgressLeafMeasurer: LeafMeasurer {
  private let base = DeterministicLeafMeasurer()
  private(set) var progressMeasureCount = 0

  func measureText(_ request: TextMeasureRequest) -> Size {
    base.measureText(request)
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    if request.kind == .progressIndicator {
      progressMeasureCount += 1
      let width = max(150.0, request.maxWidth ?? 150.0)
      return Size(width: width, height: 8.0)
    }
    return base.measureControl(request)
  }

  func invalidateCaches() {
    base.invalidateCaches()
  }
}

final class ProgressAppearanceTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View,
    measurer: (any LeafMeasurer)? = nil,
    size: Size = Size(width: 304, height: 240),
    configure: (inout EnvironmentValues) -> Void
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = measurer ?? DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func absoluteFrame(_ id: NativeNodeID, in backend: FakeNativeBackend) throws -> Rect {
    var result = try XCTUnwrap(backend.nodeFrames[id])
    var current = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key {
      if let parentFrame = backend.nodeFrames[parent] {
        result.origin.x += parentFrame.minX
        result.origin.y += parentFrame.minY
      }
      current = parent
    }
    return result
  }

  @MainActor
  private func shapeNodes(
    in backend: FakeNativeBackend
  ) -> [(id: NativeNodeID, props: NativeNodeProps, frame: Rect)] {
    backend.liveNodes.compactMap { id, entry in
      guard entry.kind == .shape, let frame = backend.nodeFrames[id] else { return nil }
      return (id, entry.props, frame)
    }
  }

  @MainActor
  func testExplicitIOS27LinearProgressUsesComposed4ptBarsWithSystemTintAndCompactCardWidth() async throws {
    let measurer = WideNativeProgressLeafMeasurer()
    let tile = VStack(alignment: .leading, spacing: 8) {
      ProgressView(value: 0.6)
    }
    .padding(14)
    .frame(minWidth: 152, minHeight: 84)

    var iosEnv = EnvironmentValues()
    iosEnv.usesNativeVirtualization = true
    iosEnv.usesNativeScroll = true
    iosEnv.configureHostAppearance(
      default: .macOS27,
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
    )
    let savedEnv = EnvironmentValues.current
    EnvironmentValues.current = iosEnv
    let cardElement = normalize(_render(tile, path: ViewPath()))
    let engine = LayoutEngine(leafMeasurer: measurer)
    let cardNatural = engine.sizeThatFits(cardElement, proposal: .unspecified)
    EnvironmentValues.current = savedEnv

    XCTAssertEqual(cardNatural.width, 152, accuracy: 0.01)
    XCTAssertEqual(cardNatural.height, 84, accuracy: 0.01)
    XCTAssertEqual(measurer.progressMeasureCount, 0)

    let (renderer, backend) = mount(
      tile,
      measurer: measurer,
      size: Size(width: 152, height: 84)
    ) { env in
      env.configureHostAppearance(
        default: .macOS27,
        processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
      )
    }
    defer { renderer.unmount() }

    XCTAssertNil(renderer.firstNodeID(of: .progress))
    XCTAssertEqual(measurer.progressMeasureCount, 0)

    let shapes = shapeNodes(in: backend)
    XCTAssertEqual(shapes.count, 2)
    let track = try XCTUnwrap(shapes.max(by: { $0.frame.width < $1.frame.width }))
    let fill = try XCTUnwrap(shapes.min(by: { $0.frame.width < $1.frame.width }))

    XCTAssertEqual(track.frame.height, 4, accuracy: 0.01)
    XCTAssertEqual(fill.frame.height, 4, accuracy: 0.01)
    XCTAssertEqual(track.frame.width, 124, accuracy: 0.5)
    XCTAssertEqual(fill.frame.width, 124 * 0.6, accuracy: 0.5)

    let expectedTint = Color.blue.resolve(in: iosEnv)
    let fillBg = try XCTUnwrap(fill.props.background)
    XCTAssertEqual(Double(expectedTint.red), fillBg.red, accuracy: 0.01)
    XCTAssertEqual(Double(expectedTint.green), fillBg.green, accuracy: 0.01)
    XCTAssertEqual(Double(expectedTint.blue), fillBg.blue, accuracy: 0.01)

    let semanticContainer = backend.liveNodes.values.first {
      $0.kind == .container && !$0.props.isIndeterminate && abs($0.props.doubleValue - 0.6) < 0.001
    }
    XCTAssertNotNil(semanticContainer)
  }

  @MainActor
  func testExplicitIOS27CustomTintDisabledAndDarkModePreserveSwiftUIBehavior() async throws {
    let measurer = WideNativeProgressLeafMeasurer()
    let (tintedRenderer, tintedBackend) = mount(
      VStack(spacing: 12) {
        ProgressView(value: 0.5)
          .tint(.orange)
          .frame(width: 120)
      },
      measurer: measurer,
      size: Size(width: 152, height: 84)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { tintedRenderer.unmount() }

    XCTAssertNil(tintedRenderer.firstNodeID(of: .progress))
    let tintedShapes = shapeNodes(in: tintedBackend)
    XCTAssertEqual(tintedShapes.count, 2)
    let tintedFill = try XCTUnwrap(tintedShapes.min(by: { $0.frame.width < $1.frame.width }))
    XCTAssertEqual(tintedFill.frame.width, 60, accuracy: 0.5)
    XCTAssertEqual(tintedFill.frame.height, 4, accuracy: 0.01)
    XCTAssertEqual(tintedFill.props.background?.red ?? 0, Color.orange.red, accuracy: 0.02)
    XCTAssertEqual(tintedFill.props.background?.green ?? 0, Color.orange.green, accuracy: 0.02)

    let (disabledRenderer, disabledBackend) = mount(
      VStack {
        ProgressView(value: 0.4)
          .disabled(true)
          .frame(width: 100)
      },
      measurer: measurer,
      size: Size(width: 152, height: 84)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { disabledRenderer.unmount() }

    XCTAssertNil(disabledRenderer.firstNodeID(of: .progress))
    let disabledShapes = shapeNodes(in: disabledBackend)
    XCTAssertEqual(disabledShapes.count, 2)
    let disabledFill = try XCTUnwrap(disabledShapes.min(by: { $0.frame.width < $1.frame.width }))
    XCTAssertEqual(disabledFill.props.enabled, false)
    XCTAssertEqual(disabledFill.props.opacity, 1.0, accuracy: 0.001)
    XCTAssertEqual(disabledFill.frame.height, 4, accuracy: 0.01)
    XCTAssertEqual(disabledFill.frame.width, 40, accuracy: 0.5)
    XCTAssertGreaterThan(disabledFill.props.background?.blue ?? 0, 0.9)

    let (darkRenderer, darkBackend) = mount(
      VStack {
        ProgressView(value: 0.5)
          .frame(width: 100)
          .environment(\.colorScheme, .dark)
      },
      measurer: measurer,
      size: Size(width: 152, height: 84)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { darkRenderer.unmount() }

    let darkShapes = shapeNodes(in: darkBackend)
    XCTAssertEqual(darkShapes.count, 2)
    let darkTrack = try XCTUnwrap(darkShapes.max(by: { $0.frame.width < $1.frame.width }))
    XCTAssertEqual(darkTrack.props.background?.opacity ?? 0, 0.36, accuracy: 0.02)
  }

  @MainActor
  func testExplicitIOS27TwoColumnGridStays304WideWhilePreservingVirtualListAndInputs() async throws {
    let measurer = WideNativeProgressLeafMeasurer()
    var evaluatedRows = 0
    var buttonTapped = false

    struct AppView: View {
      @State private var query = ""
      let onRowEval: () -> Void
      let onTap: () -> Void

      var body: some View {
        VStack(spacing: 8) {
          HStack(spacing: 0) {
            VStack { ProgressView(value: 0.25) }
              .padding(14)
              .frame(minWidth: 152, minHeight: 84)
            VStack { ProgressView(value: 0.75) }
              .padding(14)
              .frame(minWidth: 152, minHeight: 84)
          }
          TextField("Filter", text: $query)
          Button("Apply", action: onTap)
          List {
            ForEach(0..<1_000, id: \.self) { idx in
              Row(index: idx, onEval: onRowEval)
            }
          }
          .frame(height: 120)
        }
      }

      struct Row: View {
        let index: Int
        let onEval: () -> Void
        var body: some View {
          let _ = onEval()
          return Text(verbatim: "Row \(index)")
        }
      }
    }

    var iosEnv = EnvironmentValues()
    iosEnv.usesNativeVirtualization = true
    iosEnv.usesNativeScroll = true
    iosEnv.configureHostAppearance(
      default: .macOS27,
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
    )
    let rowGrid = HStack(spacing: 0) {
      VStack { ProgressView(value: 0.25) }.padding(14).frame(minWidth: 152, minHeight: 84)
      VStack { ProgressView(value: 0.75) }.padding(14).frame(minWidth: 152, minHeight: 84)
    }
    let savedEnv = EnvironmentValues.current
    EnvironmentValues.current = iosEnv
    let gridElement = normalize(_render(rowGrid, path: ViewPath()))
    let gridNatural = LayoutEngine(leafMeasurer: measurer).sizeThatFits(gridElement, proposal: .unspecified)
    EnvironmentValues.current = savedEnv
    XCTAssertEqual(gridNatural.width, 304, accuracy: 0.01)
    XCTAssertEqual(gridNatural.height, 84, accuracy: 0.01)

    let (renderer, backend) = mount(
      AppView(onRowEval: { evaluatedRows += 1 }, onTap: { buttonTapped = true }),
      measurer: measurer,
      size: Size(width: 304, height: 320)
    ) { env in
      env.configureHostAppearance(
        default: .macOS27,
        processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
      )
    }
    defer { renderer.unmount() }

    XCTAssertNil(renderer.firstNodeID(of: .progress))
    XCTAssertEqual(measurer.progressMeasureCount, 0)
    XCTAssertEqual(evaluatedRows, 0)

    let listID = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    XCTAssertEqual(backend.liveNodes[listID]?.props.virtualListCount, 1_000)
    let boundRow = backend.simulateBindRow(listID: listID, slotID: 1, rowIndex: 42)
    XCTAssertNotNil(boundRow)
    XCTAssertEqual(evaluatedRows, 1)

    let fieldID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
    backend.simulateText(fieldID, "abc")
    XCTAssertEqual(backend.liveNodes[fieldID]?.props.text, "abc")

    let buttonID = try XCTUnwrap(renderer.firstNodeID(of: .button))
    backend.simulateTap(buttonID)
    XCTAssertTrue(buttonTapped)
  }

  @MainActor
  func testExplicitIOS27CircularProgressAccessibilityAndNonFiniteValues() async throws {
    let measurer = WideNativeProgressLeafMeasurer()
    let (circularRenderer, circularBackend) = mount(
      VStack(spacing: 12) {
        ProgressView("Syncing")
          .accessibilityLabel("Sync status")
        ProgressView(value: 0.4)
          .progressViewStyle(.circular)
          .accessibilityLabel("Circular determinate")
      },
      measurer: measurer,
      size: Size(width: 152, height: 120)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { circularRenderer.unmount() }

    XCTAssertNil(circularRenderer.firstNodeID(of: .progress))
    XCTAssertEqual(measurer.progressMeasureCount, 0)
    XCTAssertTrue(circularBackend.liveNodes.values.contains {
      $0.kind == .container && $0.props.accessibilityLabel == "Sync status"
    })
    XCTAssertTrue(circularBackend.liveNodes.values.contains {
      $0.kind == .container && $0.props.accessibilityLabel == "Syncing" && $0.props.isIndeterminate
    })
    XCTAssertTrue(circularBackend.liveNodes.values.contains {
      $0.kind == .container && abs($0.props.doubleValue - 0.4) < 0.001 && !$0.props.isIndeterminate
    })
    let spinnerPaths = circularBackend.liveNodes.filter { $0.value.kind == .path }
    XCTAssertFalse(spinnerPaths.isEmpty)
    for (id, _) in spinnerPaths {
      let rect = try absoluteFrame(id, in: circularBackend)
      XCTAssertEqual(rect.width, 18, accuracy: 0.5)
      XCTAssertEqual(rect.height, 18, accuracy: 0.5)
    }

    // Non-finite values and degenerate totals must never crash or produce NaN frames.
    let nonFiniteView = VStack(spacing: 6) {
      ProgressView(value: Double.nan, total: 1.0)
      ProgressView(value: Double.infinity, total: 1.0)
      ProgressView(value: -Double.infinity, total: 1.0)
      ProgressView(value: 0.5, total: 0.0)
      ProgressView(value: 0.5, total: -2.0)
      ProgressView(value: 0.5, total: Double.nan)
      ProgressView(value: 0.5, total: Double.infinity)
      ProgressView(value: Double.infinity, total: Double.infinity)
      ProgressView(value: Double.greatestFiniteMagnitude, total: Double.leastNonzeroMagnitude)
    }
    .frame(width: 120)

    let (nfRenderer, nfBackend) = mount(
      nonFiniteView,
      measurer: measurer,
      size: Size(width: 152, height: 240)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { nfRenderer.unmount() }

    XCTAssertNil(nfRenderer.firstNodeID(of: .progress))
    for (_, frame) in nfBackend.nodeFrames {
      XCTAssertTrue(frame.minX.isFinite && frame.minY.isFinite)
      XCTAssertTrue(frame.width.isFinite && frame.width >= 0)
      XCTAssertTrue(frame.height.isFinite && frame.height >= 0)
    }
    for (_, entry) in nfBackend.liveNodes {
      XCTAssertTrue(entry.props.doubleValue.isFinite)
      XCTAssertGreaterThanOrEqual(entry.props.doubleValue, 0)
      XCTAssertLessThanOrEqual(entry.props.doubleValue, 1)
    }
  }

  @MainActor
  func testConfiguredIOS27FlagDistinguishesExplicitAppearanceFromDefaults() async throws {
    let unspecified = EnvironmentValues()
    XCTAssertFalse(unspecified.usesConfiguredIOS27Appearance)

    var macEnv = EnvironmentValues()
    macEnv.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    XCTAssertFalse(macEnv.usesConfiguredIOS27Appearance)

    var explicitIOSEnv = EnvironmentValues()
    explicitIOSEnv.configureHostAppearance(
      default: .macOS27,
      processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
    )
    XCTAssertTrue(explicitIOSEnv.usesConfiguredIOS27Appearance)

    // Explicit iOS27 remains detected even when native default button/menu overrides stay enabled.
    var preservedOverridesIOS = EnvironmentValues()
    preservedOverridesIOS.usesNativeVirtualization = true
    preservedOverridesIOS.configureHostAppearance(
      default: .iOS27,
      processEnvironment: [:],
      disablesNativeControlOverrides: false
    )
    XCTAssertTrue(preservedOverridesIOS.usesConfiguredIOS27Appearance)
    XCTAssertTrue(preservedOverridesIOS.usesNativeDefaultButton)
    XCTAssertTrue(preservedOverridesIOS.usesNativeMenuPicker)

    let measurer = WideNativeProgressLeafMeasurer()
    let (renderer, backend) = mount(
      ProgressView(value: 0.5).frame(width: 120),
      measurer: measurer,
      size: Size(width: 152, height: 84)
    ) { env in
      env.configureHostAppearance(
        default: .iOS27,
        processEnvironment: [:],
        disablesNativeControlOverrides: false
      )
    }
    defer { renderer.unmount() }

    XCTAssertNil(renderer.firstNodeID(of: .progress))
    XCTAssertEqual(measurer.progressMeasureCount, 0)
    let shapes = shapeNodes(in: backend)
    XCTAssertEqual(shapes.count, 2)
    let track = try XCTUnwrap(shapes.max(by: { $0.frame.width < $1.frame.width }))
    XCTAssertEqual(track.frame.height, 4, accuracy: 0.01)
  }

  @MainActor
  func testMacOS27AndDefaultUnspecifiedPlatformBehaviorsArePreserved() async throws {
    let measurer = WideNativeProgressLeafMeasurer()

    // 1. macOS27 keeps 6pt capsule inside 20pt linear frame and 32x32 circular radial spinner.
    let (macRenderer, macBackend) = mount(
      VStack(spacing: 8) {
        ProgressView(value: 0.5).frame(width: 120)
        ProgressView()
      },
      measurer: measurer,
      size: Size(width: 240, height: 140)
    ) { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    }
    defer { macRenderer.unmount() }

    XCTAssertNil(macRenderer.firstNodeID(of: .progress))
    let macShapes = shapeNodes(in: macBackend)
    XCTAssertEqual(macShapes.count, 2)
    let macTrack = try XCTUnwrap(macShapes.max(by: { $0.frame.width < $1.frame.width }))
    XCTAssertEqual(macTrack.frame.height, 6, accuracy: 0.01)
    let macProgressContainer = try XCTUnwrap(macBackend.liveNodes.first {
      $0.value.kind == .container && !$0.value.props.isIndeterminate
        && abs($0.value.props.doubleValue - 0.5) < 0.001
    })
    XCTAssertEqual(macBackend.nodeFrames[macProgressContainer.key]?.height ?? 0, 20, accuracy: 0.01)

    // 2. Default unspecified FakeNativeBackend preserves historical native `.progress` mapping.
    let defaultBackend = FakeNativeBackend()
    defaultBackend.leafMeasurer = DeterministicLeafMeasurer()
    let defaultRenderer = NativeRenderer(
      backend: defaultBackend,
      root: AnyView(
        VStack(spacing: 8) {
          ProgressView(value: 0.5)
          ProgressView()
        }
      )
    )
    defaultRenderer.resize(to: Size(width: 240, height: 120))
    defaultRenderer.mount()
    defer { defaultRenderer.unmount() }

    let progressNodes = defaultBackend.liveNodes.values.filter { $0.kind == .progress }
    XCTAssertEqual(progressNodes.count, 2)
    XCTAssertTrue(progressNodes.contains { !$0.props.isIndeterminate && abs($0.props.doubleValue - 0.5) < 0.001 })
    XCTAssertTrue(progressNodes.contains { $0.props.isIndeterminate })

    // 3. Live switching macOS27 -> iOS27 updates composed bar height from 6pt/20pt to 4pt/4pt.
    macBackend.environment.crossSwiftUIAppearance = .iOS27
    macRenderer.setNeedsRender()
    macRenderer.renderIfNeeded()
    XCTAssertNil(macRenderer.firstNodeID(of: .progress))
    let switchedProgressContainer = try XCTUnwrap(macBackend.liveNodes.first {
      $0.value.kind == .container && !$0.value.props.isIndeterminate
        && abs($0.value.props.doubleValue - 0.5) < 0.001
    })
    XCTAssertEqual(macBackend.nodeFrames[switchedProgressContainer.key]?.height ?? 0, 4, accuracy: 0.01)
    let switchedBarShapes = shapeNodes(in: macBackend).filter { abs($0.frame.height - 4) < 0.01 }
    XCTAssertEqual(switchedBarShapes.count, 2)
    let switchedTrack = try XCTUnwrap(switchedBarShapes.max(by: { $0.frame.width < $1.frame.width }))
    XCTAssertEqual(switchedTrack.frame.width, 120, accuracy: 0.5)
    XCTAssertEqual(switchedTrack.frame.height, 4, accuracy: 0.01)
  }
}
