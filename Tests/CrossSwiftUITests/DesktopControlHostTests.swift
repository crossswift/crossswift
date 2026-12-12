#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import NativeAPI
import XCTest
#if os(Windows)
import WinSDK
#else
import Glibc
#endif

/// Inspect the widgets attached to a real window. Renderer node kinds alone
/// cannot distinguish a styled button container from a system push button.
final class DesktopControlHostTests: XCTestCase {
  @MainActor
  func testComposedControlsKeepOnlyTheSystemEditor() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else { throw XCTSkip("Display unavailable") }
    defer { _ = window.close() }
    let root = try XCTUnwrap(window.contentView)
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    backend.environmentTransform = {
      $0.usesNativeDefaultButton = true
      $0.usesNativeMenuPicker = true
    }
    let controls = VStack {
      CrossSwiftUIRuntime.Button("Apply") {}
      CrossSwiftUIRuntime.Toggle("Switch", isOn: .constant(true)).toggleStyle(.switch)
      CrossSwiftUIRuntime.Toggle("Check", isOn: .constant(false)).toggleStyle(.checkbox)
      CrossSwiftUIRuntime.Slider(value: .constant(0.5))
      ProgressView(value: 0.5)
      CrossSwiftUIRuntime.Picker("Choice", selection: .constant(1)) {
        Text("First").tag(1)
        Text("Second").tag(2)
      }.pickerStyle(.menu)
      CrossSwiftUIRuntime.TextField("Name", text: .constant("Sample"))
    }
    let renderer = NativeRenderer(backend: backend, root: AnyView(controls))
    defer { renderer.unmount() }
    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 420, height: 480))
    renderer.mount()
    let nodes = renderer.encodeTreeDelta(forceFull: true).upserts
    XCTAssertTrue(nodes.contains { $0.kind == .text && $0.props.text == "Apply" })
    XCTAssertEqual(nodes.filter { $0.kind == .textField }.count, 1)
    for kind: NativeNodeKind in [.toggle, .checkbox, .slider, .picker, .progress] {
      XCTAssertNil(renderer.firstNodeID(of: kind))
    }

    #if os(Windows)
    try XCTSkipUnless(root.backend == .native, "HWND class checks need the Win32 backend")
    let excluded = ["button", "combobox", "msctls_trackbar32", "msctls_progress32"]
    let editor = "edit"
    let label = "static"
    func className(_ handle: UnsafeMutableRawPointer) throws -> String {
      var buffer = [WCHAR](repeating: 0, count: 256)
      let count = GetClassNameW(handle.assumingMemoryBound(to: HWND__.self), &buffer, 256)
      XCTAssertGreaterThan(count, 0)
      return String(decoding: buffer.prefix(Int(count)), as: UTF16.self).lowercased()
    }
    #else
    let lib = try XCTUnwrap(dlopen("libgobject-2.0.so.0", RTLD_LAZY | RTLD_NOLOAD))
    defer { dlclose(lib) }
    let typeName = unsafeBitCast(try XCTUnwrap(dlsym(lib, "g_type_name_from_instance")),
      to: (@convention(c) (UnsafeMutableRawPointer) -> UnsafePointer<CChar>?).self)
    let excluded = ["GtkButton", "GtkCheckButton", "GtkSwitch", "GtkScale", "GtkDropDown", "GtkProgressBar"]
    let editor = "GtkEntry"
    let label = "GtkLabel"
    func className(_ handle: UnsafeMutableRawPointer) throws -> String {
      String(cString: try XCTUnwrap(typeName(handle)))
    }
    #endif

    var counts: [String: Int] = [:]
    func inspect(_ parent: NativeAPI.View) throws {
      for child in parent.subviews {
        counts[try className(XCTUnwrap(child.nativeObject)), default: 0] += 1
        try inspect(child)
      }
    }
    try inspect(root)
    XCTAssertEqual(counts[editor], 1, "\(counts)")
    XCTAssertGreaterThan(counts[label, default: 0], 0, "\(counts)")
    for name in excluded { XCTAssertNil(counts[name], "\(counts)") }
  }
}
#endif
