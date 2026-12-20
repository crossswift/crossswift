#if os(Windows) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import NativeAPI
import WinSDK
import XCTest

final class WindowsInputRoutingTests: XCTestCase {
  @MainActor
  func testExitDestroysOnlyTheOwnedWindowWithoutPumpingMessages() async throws {
    NativeAPIViewBackend.prepareApplication()
    let window = try XCTUnwrap(NativeAPI.Window.create())
    let other = try XCTUnwrap(NativeAPI.Window.create())
    defer { NativeAPIViewBackend.destroyWindowOnExit(other) }
    let hwnd = try XCTUnwrap(window.nativeObject).assumingMemoryBound(to: HWND__.self)
    let otherHWND = try XCTUnwrap(other.nativeObject).assumingMemoryBound(to: HWND__.self)
    let listener = window.addListener { event in
      // Tray applications normally intercept a close request and hide the window.
      if case .closeRequested(_, let request) = event { _ = request?.cancel() }
    }
    defer { _ = window.removeListener(listener) }
    XCTAssertTrue(IsWindow(hwnd))
    NativeAPIViewBackend.destroyWindowOnExit(window)
    XCTAssertFalse(IsWindow(hwnd))
    NativeAPIViewBackend.destroyWindowOnExit(window)
    XCTAssertTrue(IsWindow(otherHWND))
  }

  @MainActor
  func testNativeLabelStillForwardsInputAfterTextAndFrameUpdates() async throws {
    NativeAPIViewBackend.prepareApplication()
    let previous = NativeAPI.View.getDefaultBackend()
    defer { _ = NativeAPI.View.setDefaultBackend(previous) }
    XCTAssertTrue(NativeAPI.View.setDefaultBackend(.native))
    let window = try XCTUnwrap(NativeAPI.Window.create())
    defer { _ = window.close() }
    let root = try XCTUnwrap(window.contentView)
    root.setLayout(.absolute)
    let label = try XCTUnwrap(NativeAPI.Label.create("First"))
    root.addSubview(label)
    var moves = 0
    var keys: [Bool] = []
    let listener = root.addListener { event in
      switch event {
      case .pointer(_, .move, _, _, _, clickCount: _): moves += 1
      case .key(_, let code, let down, _, _, request: _) where code == CInt(VK_F6): keys.append(down)
      default: break
      }
    }
    defer { _ = root.removeListener(listener) }
    let input = try XCTUnwrap(label.nativeObject).assumingMemoryBound(to: HWND__.self)
    let host = try XCTUnwrap(root.nativeObject).assumingMemoryBound(to: HWND__.self)
    NativeAPI.View.beginUpdates()
    label.setText("Second")
    label.setFrame(.init(x: 0, y: 0, width: 110, height: 28))
    NativeAPI.View.endUpdates(true)
    XCTAssertEqual(label.text, "Second")
    XCTAssertEqual(moves, 0)
    XCTAssertTrue(keys.isEmpty)

    // Deliver messages synchronously only to this test's hidden HWNDs.
    // This does not move the pointer, take capture or change keyboard focus.
    label.setHitTestVisible(true)
    _ = SendMessageW(input, UINT(WM_MOUSEMOVE), 0, 0)
    XCTAssertEqual(moves, 1)
    label.setHitTestVisible(false)
    XCTAssertEqual(SendMessageW(input, UINT(WM_NCHITTEST), 0, 0), LRESULT(HTTRANSPARENT))
    _ = SendMessageW(input, UINT(WM_MOUSEMOVE), 0, 0)
    XCTAssertEqual(moves, 1)
    _ = SendMessageW(host, UINT(WM_KEYDOWN), WPARAM(VK_F6), 0)
    _ = SendMessageW(host, UINT(WM_KEYUP), WPARAM(VK_F6), 0)
    XCTAssertEqual(keys, [true, false])
  }
}
#endif
