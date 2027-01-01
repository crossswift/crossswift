#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import NativeAPI
import XCTest

final class CrossHostedWindowTests: XCTestCase {
  @MainActor
  func testChromeStylesAcceptsFirstMouseAndWindowConfiguration() async throws {
    let styles: [(CrossHostedWindow.ChromeStyle, Bool?, Bool)] = [
      (.standard, nil, false),
      (.frameless, nil, true),
      (.hiddenTitlebar, nil, false),
      (.compactTitlebar, nil, false),
      (.standard, true, true),
      (.frameless, false, false),
    ]

    for (style, firstMouseOverride, expectedFirstMouse) in styles {
      guard let hosted: HostedWindow = CrossHostedWindow(
        title: "Style Probe",
        width: 360,
        height: 240,
        minimumWidth: 200,
        minimumHeight: 160,
        centered: false,
        acceptsFirstMouse: firstMouseOverride,
        chromeStyle: style,
        root: Text("Hosted Content")
      ) else {
        throw XCTSkip("Native desktop display unavailable for CrossHostedWindow")
      }
      defer { hosted.close() }

      XCTAssertEqual(hosted.chromeStyle, style)
      XCTAssertEqual(hosted.acceptsFirstMouse, expectedFirstMouse)
      XCTAssertFalse(hosted.isFullScreen)
      XCTAssertFalse(hosted.hasAttachedSheet)
      XCTAssertTrue(hosted.hasMountedRenderer)
      XCTAssertTrue(hosted.containsText("Hosted Content"))

      switch style {
      case .standard:
        XCTAssertFalse(hosted.nativeWindow.isFrameless)
      case .frameless:
        XCTAssertTrue(hosted.nativeWindow.isFrameless)
      case .hiddenTitlebar:
        XCTAssertEqual(hosted.nativeWindow.titleBarStyle, .hidden)
      case .compactTitlebar:
        XCTAssertEqual(hosted.nativeWindow.titleBarStyle, .compact)
      }

      hosted.resize(width: 420, height: 300)
      hosted.setPosition(x: 40, y: 50)
      hosted.setAlwaysOnTop(true)
      hosted.setAlwaysOnTop(false)
      hosted.setAccessibilityTitle("Accessible Window Title")
      hosted.setCloseButtonAccessibilityIdentifier("close-probe-button")
    }
  }

  @MainActor
  func testFullScreenBlurCloseHidesReplaceContentAndExitCleanup() async throws {
    var onHideCount = 0
    var blurCount = 0
    var fullScreenTransitions: [Bool] = []

    guard let hosted = CrossHostedWindow(
      title: "Lifecycle Window",
      width: 380,
      height: 260,
      centered: false,
      nonActivating: true,
      chromeStyle: .compactTitlebar,
      root: Text("Initial State"),
      onHide: { onHideCount += 1 }
    ) else {
      throw XCTSkip("Native desktop display unavailable for CrossHostedWindow")
    }
    defer { hosted.close() }

    XCTAssertTrue(hosted.acceptsFirstMouse)
    hosted.onBlur = { blurCount += 1 }
    hosted.onFullScreenChanged = { fullScreenTransitions.append($0) }

    // Full-screen events drive isFullScreen and onFullScreenChanged.
    let windowId = hosted.nativeWindow.id
    hosted.handleWindowEvent(.enteredFullScreen(windowId: windowId))
    XCTAssertTrue(hosted.isFullScreen)
    XCTAssertEqual(fullScreenTransitions, [true])

    hosted.handleWindowEvent(.exitedFullScreen(windowId: windowId))
    XCTAssertFalse(hosted.isFullScreen)
    XCTAssertEqual(fullScreenTransitions, [true, false])

    // Blur callback fires while open.
    hosted.handleWindowEvent(.blurred(windowId: windowId))
    XCTAssertEqual(blurCount, 1)

    // System close request hides the window without tearing down renderer or content.
    hosted.show()
    hosted.handleWindowEvent(.closeRequested(windowId: windowId, request: nil))
    XCTAssertFalse(hosted.isClosed)
    XCTAssertTrue(hosted.hasMountedRenderer)
    XCTAssertEqual(onHideCount, 1)
    XCTAssertTrue(hosted.containsText("Initial State"))

    // Reopen and replace content in place.
    hosted.show()
    hosted.replaceContent(title: "Updated Window", root: Text("Replaced State"))
    XCTAssertEqual(hosted.nativeWindow.title, "Updated Window")
    XCTAssertTrue(hosted.containsText("Replaced State"))

    // Application exit cleanup tears down renderer and ignores subsequent events.
    hosted.shutdown()
    XCTAssertTrue(hosted.isClosed)
    XCTAssertFalse(hosted.hasMountedRenderer)
    XCTAssertFalse(hosted.isVisible)
    XCTAssertFalse(hosted.isFullScreen)
    XCTAssertFalse(hosted.hasAttachedSheet)
    XCTAssertFalse(hosted.containsText("Replaced State"))

    hosted.shutdown()
    hosted.close()
    hosted.show()
    hosted.hide()
    hosted.handleWindowEvent(.blurred(windowId: windowId))
    hosted.handleWindowEvent(.enteredFullScreen(windowId: windowId))
    XCTAssertEqual(onHideCount, 1)
    XCTAssertEqual(blurCount, 1)
    XCTAssertEqual(fullScreenTransitions, [true, false])
  }
}
#endif
