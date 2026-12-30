#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class DesktopTextFieldMultilineTests: XCTestCase {
  @MainActor
  func testInitialMultilineTextPreservesLineBreaks() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable")
    }
    defer { _ = window.close() }
    guard let backend = NativeAPIViewBackend(window: window) else {
      throw XCTSkip("NativeAPI.Window.contentView unavailable")
    }

    for initial in ["A\n\nB", "First line\nSecond line", "一\n二\n三", ""] {
      var props = NativeNodeProps()
      props.multiline = true
      props.text = initial
      let field = try XCTUnwrap(backend.makeTextField(props))
      // NativeAPI's C bridge returns nil for an empty string.
      let text = field.text ?? ""
      let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
      XCTAssertEqual(normalized, initial)
    }
  }
}
#endif
