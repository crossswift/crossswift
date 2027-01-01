#if os(macOS) && canImport(AppKit) && canImport(SwiftUI) && canImport(NativeAPI)
  import AppKit
  @testable import CrossSwiftUI
  import CrossSwiftUIRuntime
  import NativeAPI
  import SwiftUI
  import XCTest

  final class AppleCrossHostedWindowTests: XCTestCase {
    @MainActor
    func testChromeStylesAcceptsFirstMouseAndNonActivatingPanel() async throws {
      let styles: [(CrossHostedWindow.ChromeStyle, Bool?, Bool)] = [
        (.standard, nil, false),
        (.frameless, nil, true),
        (.hiddenTitlebar, nil, false),
        (.compactTitlebar, nil, false),
        (.standard, true, true),
        (.frameless, false, false),
      ]

      for (style, firstMouseOverride, expectedFirstMouse) in styles {
        guard let hosted: CrossSwiftUI.HostedWindow = CrossHostedWindow(
          title: "Apple Style Probe",
          width: 360,
          height: 240,
          minimumWidth: 200,
          minimumHeight: 160,
          centered: false,
          acceptsFirstMouse: firstMouseOverride,
          chromeStyle: style,
          root: SwiftUI.Text("Hosted Content")
        ) else {
          throw XCTSkip("Native macOS window hosting unavailable in this environment")
        }
        defer { hosted.close() }

        XCTAssertEqual(hosted.chromeStyle, style)
        XCTAssertEqual(hosted.acceptsFirstMouse, expectedFirstMouse)
        XCTAssertFalse(hosted.isFullScreen)
        XCTAssertFalse(hosted.hasAttachedSheet)

        switch style {
        case .standard:
          XCTAssertTrue(hosted.platformWindow.styleMask.contains(.titled))
        case .frameless:
          XCTAssertTrue(hosted.platformWindow.styleMask.contains(.borderless))
        case .hiddenTitlebar:
          XCTAssertTrue(hosted.platformWindow.styleMask.contains(.fullSizeContentView))
          XCTAssertEqual(hosted.platformWindow.titleVisibility, .hidden)
          XCTAssertTrue(hosted.platformWindow.titlebarAppearsTransparent)
        case .compactTitlebar:
          XCTAssertTrue(hosted.platformWindow.styleMask.contains(.fullSizeContentView))
        }

        hosted.resize(width: 420, height: 300)
        hosted.setPosition(x: 40, y: 50)
        hosted.setAlwaysOnTop(true)
        hosted.setAlwaysOnTop(false)
        hosted.setAccessibilityTitle("Accessible macOS Window")
        hosted.setCloseButtonAccessibilityIdentifier("close-probe-button")
      }

      guard let panel = CrossHostedWindow(
        title: "Floating Panel",
        width: 300,
        height: 180,
        centered: false,
        nonActivating: true,
        chromeStyle: .compactTitlebar,
        root: SwiftUI.Text("Panel Content")
      ) else {
        throw XCTSkip("Native macOS panel hosting unavailable in this environment")
      }
      defer { panel.close() }

      XCTAssertTrue(panel.acceptsFirstMouse)
      XCTAssertTrue(panel.platformWindow is NSPanel)
      XCTAssertTrue(panel.platformWindow.styleMask.contains(.nonactivatingPanel))
    }

    @MainActor
    func testHideCloseHidesReplaceContentAndIdempotentClose() async throws {
      var onHideCount = 0
      var hosted: CrossHostedWindow?
      hosted = CrossHostedWindow(
        title: "Lifecycle macOS Window",
        width: 360,
        height: 240,
        centered: false,
        chromeStyle: .hiddenTitlebar,
        root: SwiftUI.Text("Initial"),
        onHide: {
          onHideCount += 1
          if onHideCount == 1 {
            hosted?.hide()
          }
        }
      )
      guard let window = hosted else {
        throw XCTSkip("Native macOS window hosting unavailable in this environment")
      }
      defer { window.close() }

      // Re-entrant hide inside onHide only delivers onHide once.
      window.hide()
      XCTAssertEqual(onHideCount, 1)
      XCTAssertFalse(window.isClosed)

      // System close button hides instead of closing.
      let shouldClose = window.platformWindow.delegate?.windowShouldClose?(window.platformWindow)
      XCTAssertEqual(shouldClose, false)
      XCTAssertEqual(onHideCount, 2)
      XCTAssertFalse(window.isClosed)

      // Replacing content updates title without closing.
      window.replaceContent(title: "Updated macOS Window", root: SwiftUI.Text("Replaced"))
      XCTAssertEqual(window.nativeWindow.title, "Updated macOS Window")

      // Explicit close is idempotent and suppresses further hide callbacks.
      window.close()
      XCTAssertTrue(window.isClosed)
      XCTAssertFalse(window.isVisible)
      XCTAssertFalse(window.isFullScreen)
      XCTAssertFalse(window.hasAttachedSheet)

      window.close()
      window.hide()
      XCTAssertEqual(onHideCount, 2)
    }

    @MainActor
    func testDockIconPolicyNativeAPIConvenienceInit() async {
      let policy = DockIconPolicy(
        application: .shared,
        hasVisibleWindow: false,
        isTrayVisible: true,
        applyInitial: false
      )
      XCTAssertFalse(policy.shouldShowDockIcon)
      XCTAssertNil(policy.lastAppliedVisibility)
    }
  }
#endif
