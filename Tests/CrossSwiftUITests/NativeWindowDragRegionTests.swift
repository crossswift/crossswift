#if (os(macOS) && canImport(SwiftUI) && canImport(NativeAPI)) || ((os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android))
  @testable import CrossSwiftUI
  import NativeAPI
  import XCTest

  final class NativeWindowDragRegionTests: XCTestCase {
    // MARK: - Anchor Math

    func testDragAnchorNormalWindowComputesCursorOffset() {
      let bounds = NativeAPI.Rectangle(x: 100, y: 50, width: 800, height: 600)
      let cursor = NativeAPI.Point(x: 340, y: 72)

      let anchor = NativeWindowDragRegion.dragAnchor(cursor: cursor, bounds: bounds)

      XCTAssertEqual(anchor.x, 240, accuracy: 0.001)
      XCTAssertEqual(anchor.y, 22, accuracy: 0.001)
    }

    func testDragAnchorMaximizedRestoreScalesHorizontallyAndClampsY() {
      let bounds = NativeAPI.Rectangle(x: 0, y: 25, width: 1600, height: 900)
      let cursor = NativeAPI.Point(x: 800, y: 65)

      let anchor = NativeWindowDragRegion.dragAnchor(
        cursor: cursor,
        bounds: bounds,
        restoredWidth: 600
      )

      XCTAssertEqual(anchor.x, 300, accuracy: 0.001)
      XCTAssertEqual(anchor.y, 24, accuracy: 0.001)
    }

    func testDragAnchorMaximizedRestoreClampsOutOfBoundsCursorAndZeroWidth() {
      let zeroWidth = NativeAPI.Rectangle(x: 100, y: 40, width: 0, height: 400)
      let leftOfWindow = NativeAPI.Point(x: 50, y: 20)
      let anchorLeft = NativeWindowDragRegion.dragAnchor(
        cursor: leftOfWindow,
        bounds: zeroWidth,
        restoredWidth: 500
      )
      XCTAssertEqual(anchorLeft.x, 0, accuracy: 0.001)
      XCTAssertEqual(anchorLeft.y, 0, accuracy: 0.001)

      let normalBounds = NativeAPI.Rectangle(x: 0, y: 0, width: 1000, height: 600)
      let rightOfWindow = NativeAPI.Point(x: 1500, y: 12)
      let anchorRight = NativeWindowDragRegion.dragAnchor(
        cursor: rightOfWindow,
        bounds: normalBounds,
        restoredWidth: 400
      )
      XCTAssertEqual(anchorRight.x, 400, accuracy: 0.001)
      XCTAssertEqual(anchorRight.y, 12, accuracy: 0.001)
    }

    // MARK: - Window Selection

    func testWindowSelectionPrefersExplicitThenEnvironmentThenAnchor() {
      XCTAssertEqual(
        NativeWindowDragRegion.selectWindow(explicit: "explicit", environment: "env", anchor: "anchor"),
        "explicit"
      )
      XCTAssertEqual(
        NativeWindowDragRegion.selectWindow(explicit: nil, environment: "env", anchor: "anchor"),
        "env"
      )
      XCTAssertEqual(
        NativeWindowDragRegion.selectWindow(explicit: nil, environment: nil, anchor: "anchor"),
        "anchor"
      )
    }

    func testWindowSelectionReturnsNilWhenNoOwningWindowExists() {
      let selected: String? = NativeWindowDragRegion.selectWindow(
        explicit: nil,
        environment: nil,
        anchor: nil
      )
      XCTAssertNil(selected)
    }

    func testShouldStartDragBlocksFullScreenWindow() {
      XCTAssertTrue(NativeWindowDragRegion.shouldStartDrag(isFullScreen: false))
      XCTAssertFalse(NativeWindowDragRegion.shouldStartDrag(isFullScreen: true))
    }

    // MARK: - Work-Area Top-Edge Clamping

    func testTopInsetClampsWindowAboveMenuBarOrWorkArea() {
      let primary = NativeWindowDragDisplay(
        bounds: NativeAPI.Rectangle(x: 0, y: 0, width: 1920, height: 1080),
        workAreaTop: 28
      )
      let aboveTop = NativeAPI.Rectangle(x: 200, y: 10, width: 600, height: 400)
      XCTAssertEqual(
        NativeWindowDragDisplay.topInset(for: aboveTop, on: [primary]),
        18,
        accuracy: 0.001
      )

      let insideWorkArea = NativeAPI.Rectangle(x: 200, y: 40, width: 600, height: 400)
      XCTAssertEqual(
        NativeWindowDragDisplay.topInset(for: insideWorkArea, on: [primary]),
        0,
        accuracy: 0.001
      )
    }

    func testTopInsetPrefersDisplayContainingTopEdgeAndFallsBackToLargestOverlap() {
      let leftDisplay = NativeWindowDragDisplay(
        bounds: NativeAPI.Rectangle(x: 0, y: 0, width: 1440, height: 900),
        workAreaTop: 25
      )
      let rightDisplay = NativeWindowDragDisplay(
        bounds: NativeAPI.Rectangle(x: 1440, y: 0, width: 1920, height: 1080),
        workAreaTop: 40
      )

      // Center of top edge is on rightDisplay (x = 1500), even if part overlaps leftDisplay.
      let spanning = NativeAPI.Rectangle(x: 1200, y: 15, width: 600, height: 400)
      XCTAssertEqual(
        NativeWindowDragDisplay.topInset(for: spanning, on: [leftDisplay, rightDisplay]),
        25,
        accuracy: 0.001
      )

      // Top edge is above both displays (y = -20 -> y+1 = -19), so largest overlap wins.
      let aboveBoth = NativeAPI.Rectangle(x: 1300, y: -20, width: 600, height: 400)
      XCTAssertEqual(
        NativeWindowDragDisplay.topInset(for: aboveBoth, on: [leftDisplay, rightDisplay]),
        60,
        accuracy: 0.001
      )

      // Empty display list returns 0.
      XCTAssertEqual(
        NativeWindowDragDisplay.topInset(for: aboveBoth, on: []),
        0,
        accuracy: 0.001
      )
    }
  }
#endif
