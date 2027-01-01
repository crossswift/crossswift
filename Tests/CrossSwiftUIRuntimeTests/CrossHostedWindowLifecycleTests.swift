import CrossSwiftUIRuntime
import XCTest

final class CrossHostedWindowLifecycleTests: XCTestCase {
  func testChromeStyleAndAcceptsFirstMouseDefaults() {
    let standard = CrossHostedWindowOptions()
    XCTAssertEqual(standard.chromeStyle, .standard)
    XCTAssertFalse(standard.nonActivating)
    XCTAssertFalse(standard.acceptsFirstMouse)

    let framelessLegacy = CrossHostedWindowOptions(frameless: true)
    XCTAssertEqual(framelessLegacy.chromeStyle, .frameless)
    XCTAssertTrue(framelessLegacy.acceptsFirstMouse)

    let framelessExplicit = CrossHostedWindowOptions(chromeStyle: .frameless)
    XCTAssertEqual(framelessExplicit.chromeStyle, .frameless)
    XCTAssertTrue(framelessExplicit.acceptsFirstMouse)

    let hiddenTitlebar = CrossHostedWindowOptions(chromeStyle: .hiddenTitlebar)
    XCTAssertEqual(hiddenTitlebar.chromeStyle, .hiddenTitlebar)
    XCTAssertFalse(hiddenTitlebar.acceptsFirstMouse)

    let compactTitlebar = CrossHostedWindowOptions(chromeStyle: .compactTitlebar)
    XCTAssertEqual(compactTitlebar.chromeStyle, .compactTitlebar)
    XCTAssertFalse(compactTitlebar.acceptsFirstMouse)

    let explicitStyleWinsOverFramelessFlag = CrossHostedWindowOptions(
      frameless: true,
      chromeStyle: .compactTitlebar
    )
    XCTAssertEqual(explicitStyleWinsOverFramelessFlag.chromeStyle, .compactTitlebar)
    XCTAssertFalse(explicitStyleWinsOverFramelessFlag.acceptsFirstMouse)

    let nonActivatingStandard = CrossHostedWindowOptions(nonActivating: true)
    XCTAssertEqual(nonActivatingStandard.chromeStyle, .standard)
    XCTAssertTrue(nonActivatingStandard.nonActivating)
    XCTAssertTrue(nonActivatingStandard.acceptsFirstMouse)

    let standardOverride = CrossHostedWindowOptions(acceptsFirstMouse: true, chromeStyle: .standard)
    XCTAssertTrue(standardOverride.acceptsFirstMouse)

    let framelessOverride = CrossHostedWindowOptions(
      nonActivating: true,
      acceptsFirstMouse: false,
      chromeStyle: .frameless
    )
    XCTAssertFalse(framelessOverride.acceptsFirstMouse)
  }

  @MainActor
  func testCloseRequestedHidesWindowAndPreservesSwiftUIStateAcrossReopen() async throws {
    struct CounterView: View {
      @State private var count = 0
      var body: some View {
        VStack {
          Text("Count: \(count)")
          Button("Increment") { count += 1 }
        }
      }
    }

    var hiddenCount = 0
    var onHideCount = 0
    let lifecycle = CrossHostedWindowLifecycle(
      options: CrossHostedWindowOptions(chromeStyle: .compactTitlebar),
      onHide: { onHideCount += 1 }
    )

    let renderer = Renderer(
      backend: FakeBackend(),
      root: AnyView(CounterView()),
      size: Size(width: 320, height: 240)
    )
    renderer.mount()
    defer { renderer.unmount() }

    func findButtonID(in element: Element?) -> NodeID? {
      guard let element else { return nil }
      if element.kind == .button { return element.id }
      for child in element.children {
        if let found = findButtonID(in: child) { return found }
      }
      return nil
    }

    func collectTexts(in element: Element?) -> [String] {
      guard let element else { return [] }
      var out: [String] = []
      if !element.props.text.isEmpty { out.append(element.props.text) }
      for child in element.children {
        out.append(contentsOf: collectTexts(in: child))
      }
      return out
    }

    let buttonID = try XCTUnwrap(findButtonID(in: renderer.tree))
    renderer.performTap(buttonID)
    renderer.performTap(buttonID)
    XCTAssertTrue(collectTexts(in: renderer.tree).contains("Count: 2"))

    // System close hides without tearing down the renderer or resetting @State.
    lifecycle.handleCloseRequested {
      hiddenCount += 1
    }
    XCTAssertFalse(lifecycle.isClosed)
    XCTAssertEqual(hiddenCount, 1)
    XCTAssertEqual(onHideCount, 1)
    XCTAssertTrue(collectTexts(in: renderer.tree).contains("Count: 2"))

    // Reopening continues with preserved state.
    let reopenedButtonID = try XCTUnwrap(findButtonID(in: renderer.tree))
    renderer.performTap(reopenedButtonID)
    XCTAssertTrue(collectTexts(in: renderer.tree).contains("Count: 3"))
  }

  @MainActor
  func testHidePreventsReentrantOnHideLoop() async {
    var hideNativeCalls = 0
    var onHideCalls = 0
    var lifecycle: CrossHostedWindowLifecycle!
    lifecycle = CrossHostedWindowLifecycle(
      options: CrossHostedWindowOptions(),
      onHide: {
        onHideCalls += 1
        if onHideCalls == 1 {
          lifecycle.handleHide { hideNativeCalls += 1 }
        }
      }
    )

    lifecycle.handleHide { hideNativeCalls += 1 }
    XCTAssertEqual(onHideCalls, 1)
    XCTAssertEqual(hideNativeCalls, 2)
  }

  @MainActor
  func testFullScreenAndBlurEventsDriveStateAndCallbacks() async {
    let lifecycle = CrossHostedWindowLifecycle(options: CrossHostedWindowOptions())
    var nativeFullScreen = false
    var fullScreenEvents: [Bool] = []
    var blurCount = 0

    lifecycle.onFullScreenChanged = { fullScreenEvents.append($0) }
    lifecycle.onBlur = { blurCount += 1 }

    XCTAssertFalse(lifecycle.isFullScreen(nativeFullScreen: nativeFullScreen))

    // Event arrives before native property catches up: isFullScreen still reflects transition.
    lifecycle.handleFullScreenChanged(true, nativeFullScreen: nativeFullScreen)
    XCTAssertTrue(lifecycle.isFullScreen(nativeFullScreen: nativeFullScreen))
    XCTAssertEqual(fullScreenEvents, [true])

    nativeFullScreen = true
    XCTAssertTrue(lifecycle.isFullScreen(nativeFullScreen: nativeFullScreen))

    lifecycle.handleFullScreenChanged(false, nativeFullScreen: nativeFullScreen)
    XCTAssertFalse(lifecycle.isFullScreen(nativeFullScreen: nativeFullScreen))
    XCTAssertEqual(fullScreenEvents, [true, false])

    // Direct native toggle without event still surfaces via live native query.
    nativeFullScreen = false
    XCTAssertFalse(lifecycle.isFullScreen(nativeFullScreen: nativeFullScreen))
    nativeFullScreen = true
    XCTAssertTrue(lifecycle.isFullScreen(nativeFullScreen: nativeFullScreen))

    lifecycle.handleBlur()
    XCTAssertEqual(blurCount, 1)
  }

  @MainActor
  func testTeardownIsIdempotentAndSuppressesSubsequentLifecycleEvents() async {
    var teardownCount = 0
    var hideNativeCount = 0
    var onHideCount = 0
    var blurCount = 0
    var fullScreenEvents: [Bool] = []

    let lifecycle = CrossHostedWindowLifecycle(
      options: CrossHostedWindowOptions(),
      initialFullScreen: true,
      onHide: { onHideCount += 1 }
    )
    lifecycle.onBlur = { blurCount += 1 }
    lifecycle.onFullScreenChanged = { fullScreenEvents.append($0) }

    XCTAssertTrue(lifecycle.isFullScreen(nativeFullScreen: true))

    XCTAssertTrue(lifecycle.handleTeardown { teardownCount += 1 })
    XCTAssertFalse(lifecycle.handleTeardown { teardownCount += 1 })
    XCTAssertEqual(teardownCount, 1)
    XCTAssertTrue(lifecycle.isClosed)
    XCTAssertFalse(lifecycle.isFullScreen(nativeFullScreen: true))

    lifecycle.handleHide { hideNativeCount += 1 }
    lifecycle.handleCloseRequested { hideNativeCount += 1 }
    lifecycle.handleBlur()
    lifecycle.handleFullScreenChanged(true, nativeFullScreen: true)
    lifecycle.handleFullScreenChanged(false, nativeFullScreen: false)

    XCTAssertEqual(hideNativeCount, 0)
    XCTAssertEqual(onHideCount, 0)
    XCTAssertEqual(blurCount, 0)
    XCTAssertEqual(fullScreenEvents, [])
  }
}
