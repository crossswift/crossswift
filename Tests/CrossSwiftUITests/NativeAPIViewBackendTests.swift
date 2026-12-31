#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
import CrossAppKit
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import CrossUIKit
import Foundation
import NativeAPI
import XCTest

final class NativeAPIViewBackendTests: XCTestCase {
  #if os(Linux)
  @MainActor
  func testButtonMeasurementsMatchFreshControlsAcrossLabelAndFontChanges() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else { throw XCTSkip("Display unavailable") }
    defer { _ = window.close() }
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let measurer = try XCTUnwrap(backend.leafMeasurer)
    for font: CrossSwiftUIRuntime.Font? in [nil, .body, .title, nil] {
      for title in ["A", "longer label", "更长的标题", "B"] {
        let button = try XCTUnwrap(NativeAPI.Button.create(title))
        defer { button.dispose() }
        if let font {
          button.setFontFamily(font.family.isEmpty ? nil : font.family)
          button.setFontSize(Double(font.size))
          button.setFontWeight(CInt(font.weight.value.rounded()))
        }
        let expected = button.intrinsicSize
        let actual = measurer.measureControl(.init(kind: .button, label: title, font: font))
        XCTAssertEqual(actual.width, expected.width)
        XCTAssertEqual(actual.height, expected.height)
      }
      if font == .title { backend.invalidateMeasurementCaches() }
    }
  }
  #endif

  @MainActor
  func testNativeAPIViewBackendMountsControlsAndVirtualList() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable for NativeAPI.Window.create()")
    }
    window.setContentSize(NativeAPI.Size(width: 640, height: 480))
    guard let backend = NativeAPIViewBackend(window: window) else {
      _ = window.close()
      throw XCTSkip("NativeAPI.Window.contentView unavailable on this host")
    }

    var evaluatedRows = 0

    struct RowItem: CrossSwiftUIRuntime.View {
      let index: Int
      let onEval: () -> Void
      var body: some CrossSwiftUIRuntime.View {
        let _ = onEval()
        return HStack(spacing: 8) {
          Text("Item #\(index)")
          Spacer()
          Text("Value \(index)")
        }
        .padding(6)
      }
    }

    struct ProbeView: CrossSwiftUIRuntime.View {
      let onRowEval: () -> Void
      @State private var count = 0
      @State private var enabled = true

      var body: some CrossSwiftUIRuntime.View {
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

    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ProbeView { evaluatedRows += 1 })
    )
    defer {
      renderer.unmount()
      _ = window.close()
    }

    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 640, height: 480))
    renderer.mount()
    window.show()
    backend.syncSize()

    XCTAssertTrue(backend.environment.drawsDesktopControls)
    XCTAssertNil(renderer.firstNodeID(of: .toggle))
    let nodes = renderer.encodeTreeDelta(forceFull: true).upserts
    XCTAssertTrue(nodes.contains { $0.kind == .text && $0.props.text == "Increment" })
    XCTAssertTrue(nodes.contains { $0.kind == .button && $0.props.accessibilityLabel == "Increment" })
    XCTAssertNotNil(backend.leafMeasurer, "NativeAPIViewBackend must supply NativeAPILeafMeasurer")
    let rootID = try XCTUnwrap(renderer.rootNodeID)
    XCTAssertNotNil(backend.queryNodeBounds(rootID))
    XCTAssertLessThan(evaluatedRows, 250, "VirtualList must not materialize all 10,000 rows eagerly")
    XCTAssertLessThan(renderer.liveNodeCount, 400, "Recycled virtual row pool must keep live nodes bounded")

    if let scrollID = renderer.firstNodeID(of: .scrollView) {
      backend.scrollToOffset(scrollNodeID: scrollID, x: 0, y: 240, animated: false)
    }
    backend.setBackgroundColor(CrossSwiftUIRuntime.Color(red: 0.1, green: 0.1, blue: 0.12, opacity: 1.0))
    backend.setBackgroundColor(nil)
    backend.setContentLayout(offsetX: 0, offsetY: 0, width: 640, height: 480)
    backend.resize(width: 640, height: 480)
    backend.focusPrimaryInput()
    backend.invalidateMeasurementCaches()
  }

  @MainActor
  func testNSHostingViewAndUIHostingControllerUseNativeAPIViewBackend() async throws {
    NativeAPIViewBackend.prepareApplication()

    let panel = CrossAppKit.NSPanel(
      contentRect: NSRect(x: 100, y: 100, width: 380, height: 180),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    guard panel.nativeWindow != nil else {
      throw XCTSkip("Native desktop display unavailable for NSPanel")
    }
    let nsHosting = NSHostingView(
      rootView: VStack(spacing: 8) {
        Text("NativeAPI AppKit Host")
        Button("OK") {}
      }.padding(12)
    )
    panel.contentView = nsHosting
    XCTAssertNotNil(nsHosting.nativeAPIBackend, "NSHostingView must attach NativeAPIViewBackend")
    XCTAssertNotNil(nsHosting.nativeRenderer, "NSHostingView must attach NativeRenderer")
    panel.close()

    let session = UISceneSession(role: .windowApplication)
    let scene = UIWindowScene(session: session, connectionOptions: .init())
    let uiWindow = UIWindow(windowScene: scene)
    uiWindow.frame = CGRect(x: 140, y: 140, width: 420, height: 240)
    let uiHosting = UIHostingController(
      rootView: VStack(spacing: 8) {
        Text("NativeAPI UIKit Host")
        Button("Done") {}
      }.padding(12)
    )
    uiWindow.rootViewController = uiHosting
    uiWindow.makeKeyAndVisible()
    XCTAssertNotNil(uiHosting.hostingView.nativeAPIBackend, "_UIHostingView must attach NativeAPIViewBackend")
    XCTAssertNotNil(uiHosting.hostingView.nativeRenderer, "_UIHostingView must attach NativeRenderer")
    uiWindow.isHidden = true
  }

  @MainActor
  func testSFSymbolCatalogAndStringLocalizedOnDesktop() async {
    _ = NSHostingView(rootView: CrossSwiftUIRuntime.EmptyView())
    let sampleSymbols = [
      "magnifyingglass", "gearshape", "sparkles", "apple.intelligence",
      "doc.on.clipboard", "macwindow", "puzzlepiece.extension", "stop.fill",
    ]
    for sym in sampleSymbols {
      XCTAssertNotNil(
        CrossAppKit.NSImage(systemSymbolName: sym, accessibilityDescription: nil),
        "Missing symbol \(sym)"
      )
    }
    XCTAssertNil(CrossAppKit.NSImage(systemSymbolName: "CustomBrandAssetName", accessibilityDescription: nil))
    XCTAssertEqual(String(localized: "Found \(5) apps"), "Found 5 apps")
  }

  // MARK: - Interaction state adoption, dedup & reuse hygiene

  func testInteractionStateMapsFourValuedNativeStatesWithoutFabricatingUnsupported() {
    var state = DesktopInteractionState(
      hovered: true,
      pressed: false,
      focused: true,
      windowFocused: true,
      disabled: false,
      checked: true,
      selected: false
    )

    let native = NativeAPI.ViewInteractionState(
      hovered: .unsupported,
      pressed: .active,
      disabled: .inactive,
      focused: .notApplicable,
      windowFocused: .inactive,
      checked: .unsupported,
      selected: .notApplicable
    )
    state.applyNative(native)

    XCTAssertTrue(state.hovered, ".unsupported must preserve existing fallback state")
    XCTAssertTrue(state.pressed, ".active must set true")
    XCTAssertFalse(state.disabled, ".inactive must set false")
    XCTAssertFalse(state.focused, ".notApplicable must clear boolean state")
    XCTAssertFalse(state.windowFocused, ".inactive must set false")
    XCTAssertEqual(state.checked, true, ".unsupported must preserve existing optional state")
    XCTAssertNil(state.selected, ".notApplicable must clear optional checked/selected state")
  }

  func testInteractionStateDeduplicatesFocusAndNativeButtonClicks() {
    var tracker = DesktopInteractionStateTracker()
    let id = NativeNodeID(rawValue: 42)
    var props = NativeNodeProps()
    props.enabled = true
    props.visible = true
    props.hitTesting = true
    props.isStyledButton = false

    tracker.registerNode(id: id, kind: .button, props: props, windowActive: true)

    // Explicit .focused event triggers focus transition once.
    XCTAssertEqual(tracker.applyFocusEvent(id: id, focused: true, props: props), true)
    // Subsequent .interactionStateChanged with focused == .active must NOT double-fire.
    let dupFocus = tracker.applyNativeInteractionState(
      id: id,
      nativeState: NativeAPI.ViewInteractionState(
        hovered: .inactive,
        pressed: .active,
        disabled: .inactive,
        focused: .active,
        windowFocused: .active,
        checked: .notApplicable,
        selected: .notApplicable
      ),
      props: props,
      isNativeControl: true,
      rawPointerCoversNode: false
    )
    XCTAssertNil(dupFocus.focusChanged, "Duplicate focused notification must be suppressed")
    XCTAssertEqual(dupFocus.pressedChanged, true)

    // Raw pointer .down -> .buttonClicked -> trailing .up ordering must keep .up suppressed
    // so PointerGestureArbiter never fires a duplicate tap after .buttonClicked.
    XCTAssertTrue(tracker.shouldSuppressRawPointerForNativeButton(kind: .down, hitNativeButtonID: id))
    XCTAssertTrue(tracker.acceptNativeButtonClick(id: id, props: props, timestamp: 10.0))
    XCTAssertTrue(
      tracker.shouldSuppressRawPointerForNativeButton(kind: .up, hitNativeButtonID: id),
      "Trailing .up after .buttonClicked must remain suppressed"
    )
    // Subsequent click outside native button passes through normally.
    XCTAssertFalse(tracker.shouldSuppressRawPointerForNativeButton(kind: .down, hitNativeButtonID: nil))
    XCTAssertFalse(tracker.shouldSuppressRawPointerForNativeButton(kind: .up, hitNativeButtonID: nil))

    // Native button click deduplicates rapid burst and rejects disabled/hidden buttons.
    XCTAssertFalse(tracker.acceptNativeButtonClick(id: id, props: props, timestamp: 10.002))
    XCTAssertTrue(tracker.acceptNativeButtonClick(id: id, props: props, timestamp: 10.05))

    var disabledProps = props
    disabledProps.enabled = false
    XCTAssertFalse(tracker.acceptNativeButtonClick(id: id, props: disabledProps, timestamp: 11.0))
  }

  func testInteractionStateAvoidsDuplicateHoverAndClearsStaleStateOnDisableDeactivateAndReuse() {
    var tracker = DesktopInteractionStateTracker()
    let id = NativeNodeID(rawValue: 7)
    var props = NativeNodeProps()
    props.enabled = true
    props.visible = true
    props.hitTesting = true
    props.hasHoverAction = true

    tracker.registerNode(id: id, kind: .checkbox, props: props, windowActive: true)

    // When hostView raw pointer already covers the node, PointerGestureArbiter owns hover.
    let coveredHover = tracker.applyNativeInteractionState(
      id: id,
      nativeState: NativeAPI.ViewInteractionState(
        hovered: .active,
        pressed: .inactive,
        disabled: .inactive,
        focused: .inactive,
        windowFocused: .active,
        checked: .active,
        selected: .notApplicable
      ),
      props: props,
      isNativeControl: true,
      rawPointerCoversNode: true
    )
    XCTAssertNil(coveredHover.hoverChanged)
    XCTAssertTrue(coveredHover.state.hovered)
    XCTAssertEqual(coveredHover.state.checked, true)

    // When native control swallows pointer events (rawPointerCoversNode == false), emit hover once.
    let nativeHover = tracker.applyNativeInteractionState(
      id: id,
      nativeState: NativeAPI.ViewInteractionState(
        hovered: .active,
        pressed: .active,
        disabled: .inactive,
        focused: .active,
        windowFocused: .active,
        checked: .active,
        selected: .notApplicable
      ),
      props: props,
      isNativeControl: true,
      rawPointerCoversNode: false
    )
    XCTAssertEqual(nativeHover.hoverChanged, true)
    XCTAssertEqual(nativeHover.focusChanged, true)

    // Disabling clears hovered, pressed, and focused cleanly with exit notifications.
    var disabledProps = props
    disabledProps.enabled = false
    let disabledTransition = tracker.syncProps(id: id, kind: .checkbox, props: disabledProps)
    XCTAssertEqual(disabledTransition.hoverChanged, false)
    XCTAssertEqual(disabledTransition.pressedChanged, false)
    XCTAssertEqual(disabledTransition.focusChanged, false)
    XCTAssertFalse(disabledTransition.state.hovered)
    XCTAssertFalse(disabledTransition.state.pressed)
    XCTAssertFalse(disabledTransition.state.focused)
    XCTAssertTrue(disabledTransition.state.disabled)

    // Re-enable, hover natively, then deactivate window -> clears transient hover & press.
    _ = tracker.syncProps(id: id, kind: .checkbox, props: props)
    _ = tracker.applyNativeInteractionState(
      id: id,
      nativeState: NativeAPI.ViewInteractionState(
        hovered: .active,
        pressed: .active,
        disabled: .inactive,
        focused: .inactive,
        windowFocused: .active,
        checked: .inactive,
        selected: .notApplicable
      ),
      props: props,
      isNativeControl: true,
      rawPointerCoversNode: false
    )
    let clearedOnDeactivate = tracker.updateWindowActivation(false)
    XCTAssertEqual(clearedOnDeactivate, [id])
    XCTAssertFalse(tracker.state(for: id).hovered)
    XCTAssertFalse(tracker.state(for: id).pressed)
    XCTAssertFalse(tracker.state(for: id).windowFocused)

    // Remove and reuse node ID -> must start clean with zero stale state.
    tracker.removeNode(id: id)
    tracker.registerNode(id: id, kind: .button, props: props, windowActive: true)
    let reused = tracker.state(for: id)
    XCTAssertFalse(reused.hovered)
    XCTAssertFalse(reused.pressed)
    XCTAssertFalse(reused.focused)
    XCTAssertNil(reused.checked)
  }

  // MARK: - Label textVerticalAlignment & measured baselines (zero double-adjustment)

  private func makeTextLayoutMetrics(
    valid: Bool = true,
    backend: NativeAPI.ViewBackend = .native,
    width: Double = 80,
    height: Double = 16,
    firstBaseline: Double = 12.5,
    insetTop: Double = 0,
    insetBottom: Double = 0,
    lineCount: CInt = 1
  ) -> NativeAPI.TextLayoutMetrics {
    NativeAPI.TextLayoutMetrics(
      valid: valid,
      backend: backend,
      scaleFactor: 1.5,
      size: NativeAPI.Size(width: width, height: height),
      lineCount: lineCount,
      firstBaseline: firstBaseline,
      lastBaseline: firstBaseline,
      logicalBounds: NativeAPI.Rectangle(x: 0, y: 0, width: width, height: height),
      inkBounds: NativeAPI.Rectangle(x: 0, y: 2, width: max(0, width - 2), height: height - 2),
      contentInsets: NativeAPI.EdgeInsets(top: insetTop, right: 0, bottom: insetBottom, left: 0),
      clipMargins: NativeAPI.EdgeInsets(top: 0, right: 0, bottom: 0, left: 0)
    )
  }

  func testLabelVerticalPlacementNeverDoubleAdjustsAcrossWinUIWin32AndGTK() {
    let tallMetrics = makeTextLayoutMetrics(backend: .winUi3, height: 16, firstBaseline: 12.5)

    // WinUI optical overflow active: MUST enforce native .top and keep exact manual yOffset.
    let winUIManual = DesktopLabelAlignmentPolicy.resolve(
      logicalHeight: 32,
      manualYOffset: 0.8,
      measuredLayout: tallMetrics,
      expectedBackend: .winUi3
    )
    XCTAssertEqual(winUIManual, .manualOffset(yOffset: 0.8, heightExpansion: 0))
    XCTAssertEqual(winUIManual.nativeAlignment, .top)
    XCTAssertEqual(winUIManual.frameYOffset, 0.8, accuracy: 1e-9)

    // Win32 GDI baseline + descender expansion active: MUST enforce native .top (no double shift).
    let gdiManual = DesktopLabelAlignmentPolicy.resolve(
      logicalHeight: 16,
      manualYOffset: -2.33,
      manualHeightExpansion: 3.33,
      measuredLayout: makeTextLayoutMetrics(backend: .native, height: 14),
      expectedBackend: .native
    )
    XCTAssertEqual(gdiManual.nativeAlignment, .top)
    XCTAssertEqual(gdiManual.frameYOffset, -2.33, accuracy: 1e-9)
    XCTAssertEqual(gdiManual.frameHeightExpansion, 3.33, accuracy: 1e-9)

    // No manual offset + explicit vertical box slack + valid metrics -> native .center with ZERO frame offset.
    let nativeCentered = DesktopLabelAlignmentPolicy.resolve(
      logicalHeight: 32,
      manualYOffset: 0,
      measuredLayout: tallMetrics,
      expectedBackend: .winUi3
    )
    XCTAssertEqual(nativeCentered, .native(.center))
    XCTAssertEqual(nativeCentered.nativeAlignment, .center)
    XCTAssertEqual(nativeCentered.frameYOffset, 0)
    XCTAssertEqual(nativeCentered.frameHeightExpansion, 0)

    // Tight box without vertical slack -> stays native .top.
    let tightBox = DesktopLabelAlignmentPolicy.resolve(
      logicalHeight: 16.2,
      manualYOffset: 0,
      measuredLayout: tallMetrics,
      expectedBackend: .winUi3
    )
    XCTAssertEqual(tightBox, .native(.top))

    // Invalid metrics or mismatched backend -> safe fallback to .top.
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.resolve(
        logicalHeight: 32,
        manualYOffset: 0,
        measuredLayout: makeTextLayoutMetrics(valid: false, backend: .native),
        expectedBackend: .native
      ),
      .native(.top)
    )
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.resolve(
        logicalHeight: 32,
        manualYOffset: 0,
        measuredLayout: makeTextLayoutMetrics(valid: true, backend: .native),
        expectedBackend: .winUi3
      ),
      .native(.top)
    )

    // Unconstrained initial-mount measurement (nativeFrameWidth == 0) of a multi-line wrapped
    // label whose unconstrained width exceeds logicalWidth must stay .native(.top) rather than
    // mistaking its 2-line logicalHeight for vertical slack over a 1-line unconstrained measure.
    let unconstrainedWrapped = makeTextLayoutMetrics(backend: .native, width: 180, height: 16)
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.resolve(
        logicalHeight: 32,
        manualYOffset: 0,
        measuredLayout: unconstrainedWrapped,
        expectedBackend: .native,
        logicalWidth: 90,
        nativeFrameWidth: 0,
        isSingleLine: false
      ),
      .native(.top)
    )
    // Width shrink where committed nativeFrameWidth is stale (still 200) -> also stays .top.
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.resolve(
        logicalHeight: 32,
        manualYOffset: 0,
        measuredLayout: unconstrainedWrapped,
        expectedBackend: .native,
        logicalWidth: 90,
        nativeFrameWidth: 200,
        isSingleLine: false
      ),
      .native(.top)
    )
    // Single-line (lineLimit == 1) or short text that fits within logicalWidth can still center.
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.resolve(
        logicalHeight: 32,
        manualYOffset: 0,
        measuredLayout: unconstrainedWrapped,
        expectedBackend: .native,
        logicalWidth: 90,
        nativeFrameWidth: 0,
        isSingleLine: true
      ),
      .native(.center)
    )
    let shortUnconstrained = makeTextLayoutMetrics(backend: .native, width: 60, height: 16)
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.resolve(
        logicalHeight: 32,
        manualYOffset: 0,
        measuredLayout: shortUnconstrained,
        expectedBackend: .native,
        logicalWidth: 90,
        nativeFrameWidth: 0,
        isSingleLine: false
      ),
      .native(.center)
    )
  }

  func testMeasuredBaselineOffsetAppliesOnlyWithoutManualOffset() {
    let metrics = makeTextLayoutMetrics(valid: true, backend: .native, height: 16, firstBaseline: 12.25)
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.measuredBaselineOffset(
        targetFirstBaseline: 13.0,
        metrics: metrics,
        expectedBackend: .native,
        hasManualOffset: false
      ),
      0.75,
      accuracy: 1e-9
    )
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.measuredBaselineOffset(
        targetFirstBaseline: 13.0,
        metrics: metrics,
        expectedBackend: .native,
        hasManualOffset: true
      ),
      0
    )
    XCTAssertEqual(
      DesktopLabelAlignmentPolicy.measuredBaselineOffset(
        targetFirstBaseline: 13.0,
        metrics: metrics,
        expectedBackend: .winUi3,
        hasManualOffset: false
      ),
      0
    )
  }

  // MARK: - Scale-aware pixel rounding & clip/transform/opacity capability fallbacks

  func testDesktopPixelRoundingEliminatesAdjacentGapsAndOverlapsAcrossScales() {
    for scale in [1.0, 1.25, 1.5, 1.75, 2.0] {
      for step in -20...20 {
        let split = Double(step) * 0.33 + 0.5
        let left = CrossSwiftUIRuntime.Rect(x: split - 10.33, y: -3.5, width: 10.33, height: 7.25)
        let right = CrossSwiftUIRuntime.Rect(x: split, y: -3.5, width: 12.67, height: 7.25)
        let snappedLeft = DesktopPixelRounding.snapLogicalRect(left, scale: scale)
        let snappedRight = DesktopPixelRounding.snapLogicalRect(right, scale: scale)
        XCTAssertEqual(
          snappedLeft.maxX,
          snappedRight.minX,
          accuracy: 1e-9,
          "Adjacent rects must meet at identical physical boundary at scale \(scale)"
        )
      }
      let padded = DesktopPixelRounding.ceilToPixel(20.1, scale: scale)
      XCTAssertGreaterThanOrEqual(padded, 20.1 - 1e-9)
      XCTAssertEqual((padded * scale).rounded(), padded * scale, accuracy: 1e-9)
    }
    XCTAssertEqual(DesktopPixelRounding.safeScale(0), 1.0)
    XCTAssertEqual(DesktopPixelRounding.safeScale(.nan), 1.0)
  }

  func testVisualCapabilityFallbacksHandleWinUIWin32GTK4AndGTK3() {
    var props = NativeNodeProps()
    props.cornerRadius = 12
    props.clipped = true
    props.opacity = 1.4
    props.scaleX = 1.5
    props.scaleY = 0.75
    props.rotationDegrees = 90

    // WinUI 3 preserves native transforms and keeps the radius-0 bounds-clip guard
    // whenever RoundedCornerClipping is non-`.native` (older upstream builds or
    // WinUI 3 views without XAML Border.CornerRadius child clipping).
    let winUICanvasApproxCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .winUi3,
      roundedCornerClipping: .approximate,
      antialiasing: .native,
      isCanvas: true,
      isWindows: true,
      isLinux: false
    )
    let winUICanvasApproxPlan = DesktopVisualCapabilityResolver.plan(
      props: props, isCanvas: true, capabilities: winUICanvasApproxCaps)
    XCTAssertEqual(winUICanvasApproxPlan.opacity, 1.0)
    XCTAssertEqual(winUICanvasApproxPlan.cornerRadius, 0)
    XCTAssertTrue(winUICanvasApproxPlan.clipToBounds)
    XCTAssertFalse(winUICanvasApproxPlan.applyCornerRadiusNatively)
    XCTAssertTrue(winUICanvasApproxPlan.applyTransformNatively)
    XCTAssertFalse(winUICanvasApproxPlan.applyCanvasPathTransformFallback)
    XCTAssertTrue(winUICanvasApproxPlan.roundedClipFallbackUsed)

    // Fixed WinUI 3 Border-clipped views report `.native`, lifting the radius-0 guard
    // cleanly for both containers and clipped CanvasViews.
    let winUINativeContainerCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .winUi3, roundedCornerClipping: .native, antialiasing: .native,
      isCanvas: false, isWindows: true, isLinux: false)
    let winUINativeContainerPlan = DesktopVisualCapabilityResolver.plan(
      props: props, isCanvas: false, capabilities: winUINativeContainerCaps)
    XCTAssertEqual(winUINativeContainerPlan.cornerRadius, 12)
    XCTAssertTrue(winUINativeContainerPlan.applyCornerRadiusNatively)
    XCTAssertTrue(winUINativeContainerPlan.clipToBounds)
    XCTAssertFalse(winUINativeContainerPlan.roundedClipFallbackUsed)

    let winUINativeCanvasCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .winUi3, roundedCornerClipping: .native, antialiasing: .native,
      isCanvas: true, isWindows: true, isLinux: false)
    let winUINativeCanvasPlan = DesktopVisualCapabilityResolver.plan(
      props: props, isCanvas: true, capabilities: winUINativeCanvasCaps)
    XCTAssertEqual(winUINativeCanvasPlan.cornerRadius, 12)
    XCTAssertTrue(winUINativeCanvasPlan.applyCornerRadiusNatively)
    XCTAssertTrue(winUINativeCanvasPlan.clipToBounds)
    XCTAssertFalse(winUINativeCanvasPlan.roundedClipFallbackUsed)

    // Non-`.native` WinUI 3 views (`.approximate`, `.unknown`, `.storedOnly`) remain
    // guarded to radius 0 when clipped, while preserving cornerRadius when unclipped.
    for guardedSupport: NativeAPI.ViewFeatureSupport in [.approximate, .unknown, .storedOnly] {
      let guardedCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
        backend: .winUi3, roundedCornerClipping: guardedSupport, antialiasing: .native,
        isCanvas: false, isWindows: true, isLinux: false)
      let clippedPlan = DesktopVisualCapabilityResolver.plan(
        props: props, isCanvas: false, capabilities: guardedCaps)
      XCTAssertEqual(clippedPlan.cornerRadius, 0)
      XCTAssertFalse(clippedPlan.applyCornerRadiusNatively)
      XCTAssertTrue(clippedPlan.clipToBounds)
      XCTAssertTrue(clippedPlan.roundedClipFallbackUsed)

      var unclippedProps = props
      unclippedProps.clipped = false
      let unclippedPlan = DesktopVisualCapabilityResolver.plan(
        props: unclippedProps, isCanvas: false, capabilities: guardedCaps)
      XCTAssertEqual(unclippedPlan.cornerRadius, 12)
      XCTAssertTrue(unclippedPlan.applyCornerRadiusNatively)
      XCTAssertFalse(unclippedPlan.clipToBounds)
      XCTAssertFalse(unclippedPlan.roundedClipFallbackUsed)
    }

    // Unclipped CanvasView must NOT apply cornerRadius natively (vector paths paint corners),
    // even when `.native` rounded clipping is available.
    var unclippedCanvasProps = props
    unclippedCanvasProps.clipped = false
    for canvasCaps in [winUICanvasApproxCaps, winUINativeCanvasCaps] {
      let unclippedCanvasPlan = DesktopVisualCapabilityResolver.plan(
        props: unclippedCanvasProps, isCanvas: true, capabilities: canvasCaps)
      XCTAssertEqual(unclippedCanvasPlan.cornerRadius, 0)
      XCTAssertFalse(unclippedCanvasPlan.applyCornerRadiusNatively)
      XCTAssertFalse(unclippedCanvasPlan.roundedClipFallbackUsed)
    }

    // Classic Win32 GDI: View.setTransform is StoredOnly -> canvas uses path transform fallback.
    let win32CanvasCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .native,
      roundedCornerClipping: .approximate,
      antialiasing: .native,
      isCanvas: true,
      isWindows: true,
      isLinux: false
    )
    let win32CanvasPlan = DesktopVisualCapabilityResolver.plan(
      props: props, isCanvas: true, capabilities: win32CanvasCaps)
    XCTAssertFalse(win32CanvasPlan.applyTransformNatively)
    XCTAssertTrue(win32CanvasPlan.applyCanvasPathTransformFallback)

    // Classic Win32 container: transparent, borderless, unclipped container skips SetWindowRgn cornerRadius.
    let win32ContainerCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .native,
      roundedCornerClipping: .approximate,
      antialiasing: .approximate,
      isCanvas: false,
      isWindows: true,
      isLinux: false
    )
    var transparentContainer = NativeNodeProps()
    transparentContainer.cornerRadius = 10
    transparentContainer.clipped = false
    transparentContainer.opacity = .nan
    let win32TransparentPlan = DesktopVisualCapabilityResolver.plan(
      props: transparentContainer, isCanvas: false, capabilities: win32ContainerCaps)
    XCTAssertEqual(win32TransparentPlan.opacity, 1.0)
    XCTAssertEqual(win32TransparentPlan.cornerRadius, 0)
    XCTAssertFalse(win32TransparentPlan.applyCornerRadiusNatively)

    transparentContainer.clipped = true
    let win32ClippedPlan = DesktopVisualCapabilityResolver.plan(
      props: transparentContainer, isCanvas: false, capabilities: win32ContainerCaps)
    XCTAssertEqual(win32ClippedPlan.cornerRadius, 10)
    XCTAssertTrue(win32ClippedPlan.applyCornerRadiusNatively)

    // Linux GTK 4 vs GTK 3 container & canvas transform/clip capability separation.
    let gtk4Caps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .native,
      roundedCornerClipping: .native,
      antialiasing: .native,
      isCanvas: false,
      isWindows: false,
      isLinux: true,
      hostRoundedCornerClipping: .native
    )
    let gtk4Plan = DesktopVisualCapabilityResolver.plan(
      props: props, isCanvas: false, capabilities: gtk4Caps)
    XCTAssertTrue(gtk4Plan.applyTransformNatively)
    XCTAssertFalse(gtk4Plan.roundedClipFallbackUsed)

    let gtk3ContainerCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .native,
      roundedCornerClipping: .storedOnly,
      antialiasing: .native,
      isCanvas: false,
      isWindows: false,
      isLinux: true,
      hostRoundedCornerClipping: .storedOnly
    )
    let gtk3ContainerPlan = DesktopVisualCapabilityResolver.plan(
      props: props, isCanvas: false, capabilities: gtk3ContainerCaps)
    XCTAssertFalse(gtk3ContainerPlan.applyTransformNatively)
    XCTAssertTrue(gtk3ContainerPlan.roundedClipFallbackUsed)

    let gtk3CanvasCaps = DesktopVisualCapabilityResolver.resolveCapabilities(
      backend: .native,
      roundedCornerClipping: .native,
      antialiasing: .native,
      isCanvas: true,
      isWindows: false,
      isLinux: true,
      hostRoundedCornerClipping: .storedOnly
    )
    let gtk3CanvasPlan = DesktopVisualCapabilityResolver.plan(
      props: props, isCanvas: true, capabilities: gtk3CanvasCaps)
    XCTAssertFalse(gtk3CanvasPlan.applyTransformNatively)
    XCTAssertTrue(gtk3CanvasPlan.applyCanvasPathTransformFallback)
  }

  func testCanvasPathTransformFallbackRotatesAndScalesAroundCenter() {
    // Line from (15, 10) to (20, 10) inside a 20x20 box (center 10, 10).
    // Scaling by (2, 1) -> (20, 10) to (30, 10), then +90 deg clockwise -> (10, 20) to (10, 30).
    let raw: [Double] = [0, 15, 10, 1, 20, 10, 3]
    let transformed = DesktopVisualCapabilityResolver.transformPathCommands(
      raw,
      width: 20,
      height: 20,
      scaleX: 2.0,
      scaleY: 1.0,
      rotationDegrees: 90.0
    )
    XCTAssertEqual(transformed.count, raw.count)
    XCTAssertEqual(transformed[0], 0)
    XCTAssertEqual(transformed[1], 10, accuracy: 1e-6)
    XCTAssertEqual(transformed[2], 20, accuracy: 1e-6)
    XCTAssertEqual(transformed[3], 1)
    XCTAssertEqual(transformed[4], 10, accuracy: 1e-6)
    XCTAssertEqual(transformed[5], 30, accuracy: 1e-6)
    XCTAssertEqual(transformed[6], 3)
  }

  @MainActor
  func testNativeRendererSubscribesToNativeAPIViewBackendEnvironmentChanges() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable for NativeAPI.Window.create()")
    }
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 320, height: 180))
    guard let backend = NativeAPIViewBackend(window: window) else {
      throw XCTSkip("NativeAPI.Window.contentView unavailable on this host")
    }
    XCTAssertNil(backend.onEnvironmentChanged)

    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        Button("Primary") {}
          .buttonStyle(.borderedProminent)
      )
    )
    XCTAssertNotNil(
      backend.onEnvironmentChanged,
      "NativeRenderer must bind NativeAPIViewBackend.onEnvironmentChanged automatically"
    )
    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 320, height: 180))
    renderer.mount()
    window.showInactive()
    backend.syncSize()
    renderer.renderIfNeeded()

    let expectedActive = NativeAPISystemAppearance.fallbackWindowActive(for: window)
    XCTAssertEqual(backend.environment.desktopWindowActive, expectedActive)

    renderer.unmount()
    XCTAssertNil(backend.onEnvironmentChanged)
  }
}
#endif
