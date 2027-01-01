import XCTest
@testable import CrossSwiftUIRuntime

final class PlatformCapabilitiesTests: XCTestCase {
  func testCurrentPlatformIsOneOfTheKnownCases() {
    XCTAssertTrue(Platform.allCases.contains(.current))
  }

  func testDesktopClassification() {
    XCTAssertTrue(Platform.macOS.isDesktop)
    XCTAssertTrue(Platform.windows.isDesktop)
    XCTAssertTrue(Platform.linux.isDesktop)
    XCTAssertFalse(Platform.iOS.isDesktop)
    XCTAssertFalse(Platform.web.isDesktop)
    XCTAssertFalse(Platform.android.isDesktop)
    XCTAssertFalse(Platform.harmonyOS.isDesktop)
  }

  func testOnlyApplePlatformsUseAppleSwiftUI() {
    XCTAssertTrue(Platform.macOS.usesAppleSwiftUI)
    XCTAssertTrue(Platform.iOS.usesAppleSwiftUI)
    for platform in Platform.allCases where platform != .macOS && platform != .iOS {
      XCTAssertFalse(platform.usesAppleSwiftUI, "\(platform) should not report Apple SwiftUI")
    }
  }

  func testModifierSymbolsFollowAppleConvention() {
    XCTAssertEqual(Platform.macOS.primaryModifierSymbol, "\u{2318}")
    XCTAssertEqual(Platform.macOS.controlModifierSymbol, "\u{2303}")
    XCTAssertEqual(Platform.macOS.shiftModifierSymbol, "\u{21E7}")
    XCTAssertEqual(Platform.macOS.secondaryModifierSymbol, "\u{2305}")
    XCTAssertEqual(Platform.windows.primaryModifierSymbol, "Ctrl")
    XCTAssertEqual(Platform.windows.primaryModifierLabel, "Control")
    XCTAssertEqual(Platform.windows.shiftModifierSymbol, "Shift")
    XCTAssertEqual(Platform.windows.secondaryModifierSymbol, "Alt")
  }

  func testShortcutLabelJoinsGlyphsPerPlatform() {
    XCTAssertEqual(
      Platform.macOS.shortcutLabel(modifiers: ["\u{2318}", "\u{21E7}"], key: "K"), "\u{2318}\u{21E7}K")
    XCTAssertEqual(
      Platform.windows.shortcutLabel(modifiers: ["Ctrl", "Shift"], key: "K"), "Ctrl+Shift+K")
    XCTAssertEqual(Platform.linux.shortcutLabel(modifiers: [""], key: "P"), "P")
  }

  func testFeatureSupportFlagsMatchPlatform() {
    let windows = FeatureSupport(platform: .windows)
    XCTAssertTrue(windows.supportsNativeOverlays)
    XCTAssertTrue(windows.supportsWindowShortcutRecording)
    XCTAssertTrue(windows.supportsNativeMenus)
    XCTAssertTrue(windows.supportsWindowDragRegions)
    XCTAssertTrue(windows.supportsModalFocusRestore)
    XCTAssertTrue(windows.supportsEditorCommands)
    XCTAssertTrue(windows.supportsSecondaryClickCapture)
    XCTAssertTrue(windows.supportsWindowOverlays)
    XCTAssertFalse(windows.handlesEscapeThroughExitCommand)
    XCTAssertFalse(windows.needsFullBleedHosting)
    XCTAssertFalse(windows.usesAppleSwiftUI)

    let macOS = FeatureSupport(platform: .macOS)
    XCTAssertTrue(macOS.handlesEscapeThroughExitCommand)
    XCTAssertTrue(macOS.needsFullBleedHosting)
    XCTAssertTrue(macOS.supportsEditorCommands)
    XCTAssertFalse(macOS.supportsWindowOverlays)

    let web = FeatureSupport(platform: .web)
    XCTAssertFalse(web.supportsNativeOverlays)
    XCTAssertFalse(web.supportsNativeMenus)
    XCTAssertFalse(web.supportsEditorCommands)
    XCTAssertFalse(web.supportsSecondaryClickCapture)

    XCTAssertEqual(FeatureSupport.current, FeatureSupport(platform: .current))
  }

  func testDesktopHostIsFullBleedByConstruction() {
    // Windows and Linux hosts mount into a NativeAPI window without an AppKit
    // hosting view, so no safe-area workaround is needed there.
    #if os(Windows) || os(Linux)
      XCTAssertFalse(FeatureSupport.current.needsFullBleedHosting)
      XCTAssertTrue(Platform.current.usesCrossSwiftUIDesktopHost)
    #endif
  }
}
