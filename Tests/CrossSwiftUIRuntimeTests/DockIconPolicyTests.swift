import CrossSwiftUIRuntime
import XCTest

final class DockIconPolicyTests: XCTestCase {
  @MainActor
  func testShouldShowDockIconTruthTable() async {
    XCTAssertTrue(DockIconPolicy.shouldShowDockIcon(hasVisibleWindow: true, isTrayVisible: true))
    XCTAssertTrue(DockIconPolicy.shouldShowDockIcon(hasVisibleWindow: true, isTrayVisible: false))
    XCTAssertTrue(DockIconPolicy.shouldShowDockIcon(hasVisibleWindow: false, isTrayVisible: false))
    XCTAssertFalse(DockIconPolicy.shouldShowDockIcon(hasVisibleWindow: false, isTrayVisible: true))
  }

  @MainActor
  func testStateTransitionsDeduplicateBackendCalls() async {
    var applied: [Bool] = []
    let policy = DockIconPolicy(
      hasVisibleWindow: false,
      isTrayVisible: true,
      applyInitial: true
    ) { visible in
      applied.append(visible)
      return true
    }

    XCTAssertEqual(applied, [false])
    XCTAssertEqual(policy.lastAppliedVisibility, false)
    XCTAssertFalse(policy.shouldShowDockIcon)

    // Redundant update does not re-invoke backend.
    XCTAssertTrue(policy.setWindowVisible(false))
    XCTAssertEqual(applied, [false])

    // Showing a window shows the Dock icon even while tray is visible.
    XCTAssertTrue(policy.setWindowVisible(true))
    XCTAssertEqual(applied, [false, true])
    XCTAssertTrue(policy.shouldShowDockIcon)

    // Hiding tray while window is visible keeps Dock icon visible without extra call.
    XCTAssertTrue(policy.setTrayVisible(false))
    XCTAssertEqual(applied, [false, true])

    // Hiding window while tray is hidden keeps Dock icon visible.
    XCTAssertTrue(policy.setWindowVisible(false))
    XCTAssertEqual(applied, [false, true])
    XCTAssertTrue(policy.shouldShowDockIcon)

    // Showing tray while no window is visible hides the Dock icon.
    XCTAssertTrue(policy.setTrayVisible(true))
    XCTAssertEqual(applied, [false, true, false])
    XCTAssertFalse(policy.shouldShowDockIcon)

    // Force re-applies even when desired state has not changed.
    XCTAssertTrue(policy.apply(force: true))
    XCTAssertEqual(applied, [false, true, false, false])
  }

  @MainActor
  func testFailedApplyDoesNotCacheLastAppliedVisibility() async {
    var shouldSucceed = false
    var calls: [Bool] = []
    let policy = DockIconPolicy(
      hasVisibleWindow: false,
      isTrayVisible: true
    ) { visible in
      calls.append(visible)
      return shouldSucceed
    }

    XCTAssertFalse(policy.apply())
    XCTAssertEqual(calls, [false])
    XCTAssertNil(policy.lastAppliedVisibility)

    // Because previous apply failed, next apply retries.
    shouldSucceed = true
    XCTAssertTrue(policy.apply())
    XCTAssertEqual(calls, [false, false])
    XCTAssertEqual(policy.lastAppliedVisibility, false)
  }
}
