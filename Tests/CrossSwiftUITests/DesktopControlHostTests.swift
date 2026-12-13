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
  func testSystemFallbackTextUsesSingleLineHeightOnlyWhenItFits() async {
    NativeAPIViewBackend.prepareApplication()
    let measurer = NativeAPILeafMeasurer()
    for sample in ["山川", "Hgj かきくけこ", "Hgj 안녕하세요", "Hgj 🚀", "Hgj مرحبا", "Hgj नमस्ते"] {
      var request = TextMeasureRequest(text: sample, font: .system(size: 14))
      let size = measurer.measureText(request)
      XCTAssertGreaterThan(size.width, 0)
      XCTAssertEqual(size.height, 17, sample)
      request.maxWidth = size.width + 20
      XCTAssertEqual(measurer.measureText(request).height, 17, sample)
    }
    let wrapped = TextMeasureRequest(
      text: "Hgj 山川 Hgj 山川 Hgj 山川", font: .system(size: 14), maxWidth: 70)
    XCTAssertGreaterThan(measurer.measureText(wrapped).height, 17)
    measurer.invalidateCaches()
    XCTAssertGreaterThan(measurer.measureText(wrapped).height, 17)
  }

  #if os(Windows)
  @MainActor
  func testExplicitLineHeightSurvivesZeroNominalDifference() async {
    let measurer = NativeAPILeafMeasurer()
    for size in [11, 12, 13, 14, 15, 16, 20] {
      let face = CrossSwiftUIRuntime.Font.system(size: CGFloat(size))
      var props = NativeNodeProps()
      props.text = "Summer evening"
      props.font = face
      for extra in [0.0, 2.0, 5.0] {
        props.lineSpacing = extra
        let expected = TextMeasureRequest(text: props.text, font: face).desktopLineHeight!
        let spacing = measurer.labelLineSpacing(props, face: face)
        XCTAssertEqual(spacing, extra)
        XCTAssertEqual(measurer.labelLineHeight(props), expected)
        props.lineLimit = 1
        XCTAssertEqual(measurer.labelLineHeight(props), 0)
        props.lineLimit = nil
      }
    }
  }

  func testWinUITrackingIsNonnegativeAndBounded() {
    let fit = NativeAPILeafMeasurer.winUITracking
    XCTAssertEqual(fit(42, 43, 6, 13), 0)
    XCTAssertEqual(fit(45, 42, 6, 13), 2.75 / 6, accuracy: 0.001)
    XCTAssertEqual(fit(80, 42, 6, 13), 0.78, accuracy: 0.001)
    XCTAssertEqual(fit(45, 42, 0, 13), 0)
  }

  @MainActor
  func testScrollPixelResidual() async {
    for scale in [1.0, 1.25, 1.5, 1.75, 2.0] {
      for quarter in -80...80 {
        let origin = Double(quarter) / 4
        let residual = NativeAPIViewBackend.scrollResidual(origin, scale: scale)
        XCTAssertLessThanOrEqual(abs(residual * scale), 0.5)
        XCTAssertEqual((origin * scale).rounded() / scale + residual, origin, accuracy: 1e-10)
        if quarter.isMultiple(of: 4) && (scale == 1 || scale == 2) { XCTAssertEqual(residual, 0) }
      }
    }
  }
  #endif

  @MainActor
  func testFiniteWidthMatchesUnconstrainedLineHeight() async {
    NativeAPIViewBackend.prepareApplication()
    let measurer = NativeAPILeafMeasurer()
    for weight in [CrossSwiftUIRuntime.Font.Weight.regular, .semibold, .bold] {
      for point in [11, 12, 13, 14, 15, 16, 20] {
        let font = CrossSwiftUIRuntime.Font.system(size: CGFloat(point), weight: weight)
        var line = TextMeasureRequest(text: "Morning rain in spring", font: font)
        let ideal = measurer.measureText(line)
        XCTAssertGreaterThan(ideal.width, 0)
        for extra in [0.0, 1, 2] {
          line.maxWidth = ideal.width + extra
          let actual = measurer.measureText(line)
          XCTAssertEqual(actual.height, ideal.height, "size \(point) weight \(weight) extra \(extra)")
        }
      }
    }
  }

  @MainActor
  func testInteriorSpacesSurviveRichTextMeasurement() async throws {
    NativeAPIViewBackend.prepareApplication()
    let measurer = NativeAPILeafMeasurer()
    for size in [11, 12, 13, 14, 15, 16, 20] {
      func measure(_ space: String) -> CrossSwiftUIRuntime.Size {
        let runs = [
          TextMeasureRun(text: "Morning" + space),
          TextMeasureRun(text: "Bold", font: .system(size: CGFloat(size), weight: .bold)),
          TextMeasureRun(text: " +" + space),
          TextMeasureRun(text: "Italic", font: .system(size: CGFloat(size)).italic()),
          TextMeasureRun(text: " +" + space),
          TextMeasureRun(text: "Sunlight"),
        ]
        return measurer.measureText(TextMeasureRequest(
          text: runs.map(\.text).joined(), runs: runs, font: .system(size: CGFloat(size))))
      }
      let joined = measure("")
      let separated = measure(" ")
      let double = measure("  ")
      XCTAssertGreaterThan(separated.width, joined.width, "size \(size)")
      XCTAssertGreaterThan(double.width, separated.width, "size \(size)")
      XCTAssertEqual(separated.height, joined.height)
      XCTAssertEqual(double.height, joined.height)
      XCTAssertEqual(joined.height, try XCTUnwrap(TextMeasureRequest(
        text: "Morning", font: .system(size: CGFloat(size))).desktopLineHeight))
    }
  }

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
      CrossSwiftUIRuntime.Button("Unavailable") {}.buttonStyle(.bordered).disabled(true)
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
    let disabled = try XCTUnwrap(nodes.first { $0.kind == .button && $0.props.text == "Unavailable" })
    XCTAssertFalse(disabled.props.enabled)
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
    var namedButtonStates: [String: Bool] = [:]
    func inspect(_ parent: NativeAPI.View) throws {
      for child in parent.subviews {
        if let name = child.accessibilityLabel, name == "Apply" || name == "Unavailable" {
          namedButtonStates[name] = child.isEnabled
        }
        counts[try className(XCTUnwrap(child.nativeObject)), default: 0] += 1
        try inspect(child)
      }
    }
    try inspect(root)
    XCTAssertEqual(namedButtonStates, ["Apply": true, "Unavailable": false])
    XCTAssertEqual(counts[editor], 1, "\(counts)")
    XCTAssertGreaterThan(counts[label, default: 0], 0, "\(counts)")
    for name in excluded { XCTAssertNil(counts[name], "\(counts)") }
  }
}
#endif

#if os(Linux) && !CROSS_SWIFTUI_HARMONY
extension DesktopControlHostTests {
  // Pump GTK while XCTest owns the main thread. The compositor commits
  // allocations on a frame tick after the synchronous Swift layout pass.
  @MainActor
  private func settleGTK(forMilliseconds milliseconds: Int) throws {
    let lib = try XCTUnwrap(dlopen("libgtk-4.so.1", RTLD_LAZY | RTLD_NOLOAD))
    defer { dlclose(lib) }
    let pump = unsafeBitCast(try XCTUnwrap(dlsym(lib, "g_main_context_iteration")),
      to: (@convention(c) (UnsafeMutableRawPointer?, CInt) -> CInt).self)
    let deadline = ContinuousClock.now + .milliseconds(milliseconds)
    repeat {
      for _ in 0..<64 { if pump(nil, 0) == 0 { break } }
      usleep(5000)
    } while ContinuousClock.now < deadline
  }

  @MainActor
  func testGtkTextRunsShareOneClippingAllowance() async {
    NativeAPIViewBackend.prepareApplication()
    let parts = ["May ", "June ", "July ", "August"]
    let face = CrossSwiftUIRuntime.Font.body
    let rich = TextMeasureRequest(
      text: parts.joined(), runs: parts.map { TextMeasureRun(text: $0) }, font: face)
    let expected = NativeAPI.View.measureText(rich.text, options: .init(
      fontFamily: face.family, fontSize: Double(face.size), fontWeight: 400, italic: false,
      maxWidth: 0, lineLimit: 1, lineSpacing: 0, tracking: 0))
    XCTAssertEqual(NativeAPILeafMeasurer().measureText(rich).width, expected.width, accuracy: 1)
  }

  @MainActor
  func testGtkShortLabelsUseTheSameTrackingForMeasurementAndDrawing() async {
    NativeAPIViewBackend.prepareApplication()
    let measurer = NativeAPILeafMeasurer()
    let face = CrossSwiftUIRuntime.Font.system(size: 12, weight: .semibold)
    for sample in ["Summer", "Archive 2024", "The quick brown fox", "OK"] {
      let request = TextMeasureRequest(text: sample, font: face)
      let first = measurer.measureText(request)
      let font = measurer.displayFont(text: sample, font: face, tracking: 0, hasRuns: false)
      let tracking = measurer.desktopTracking(text: sample, font: face, tracking: 0, hasRuns: false)
      XCTAssertLessThanOrEqual(abs(tracking), 0.04 * Double(face.size))
      let raw = NativeAPI.View.measureText(sample, options: .init(
        fontFamily: font.family, fontSize: Double(font.size), fontWeight: 600, italic: false,
        maxWidth: 0, lineLimit: 1, lineSpacing: 0, tracking: tracking))
      XCTAssertGreaterThanOrEqual(first.width, raw.width - 2)
      XCTAssertLessThanOrEqual(first.width, raw.width)
      var repeated = request
      repeated.maxWidth = first.width
      XCTAssertEqual(measurer.measureText(repeated), first)
      measurer.invalidateCaches()
      XCTAssertEqual(measurer.measureText(request), first)
      XCTAssertEqual(measurer.desktopTracking(text: sample, font: face, tracking: 0.7, hasRuns: false), 0.7)
      XCTAssertEqual(measurer.desktopTracking(text: sample, font: face, tracking: 0, hasRuns: true), 0)
    }
  }

  @MainActor
  func testMappedWindowSuppliesFrameInsetsToSplitView() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else { throw XCTSkip("Display unavailable") }
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 800, height: 600))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let renderer = NativeRenderer(backend: backend, root: AnyView(NavigationSplitView {
      Text("Sidebar")
    } detail: {
      VStack(alignment: .leading) {
        Text("Content").accessibilityLabel("detail-fixture")
        HStack {
          Spacer()
          Text("Edge").accessibilityLabel("edge-fixture")
        }.padding(.horizontal, 19)
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }))
    defer { renderer.unmount() }
    backend.onResize = { [weak renderer] in renderer?.resize(to: $0) }
    backend.onWindowEnvironmentChanged = { [weak renderer] in renderer?.setNeedsRender() }
    renderer.resize(to: .init(width: 800, height: 600))
    renderer.mount()
    window.show()
    backend.syncSize()
    try settleGTK(forMilliseconds: 400)
    let insets = window.frameInsets
    let outer = window.size
    let client = window.contentSize
    let actual = backend.environment.desktopFrameInsets
    renderer.renderIfNeeded()
    try settleGTK(forMilliseconds: 75)
    func detailBounds(_ parent: NativeAPI.View, _ label: String) -> NativeAPI.Rectangle? {
      for child in parent.subviews {
        if child.accessibilityLabel == label { return child.boundsInRoot }
        if let bounds = detailBounds(child, label) { return bounds }
      }
      return nil
    }
    let root = try XCTUnwrap(window.contentView)
    let bounds = try XCTUnwrap(detailBounds(root, "detail-fixture"))
    let edge = try XCTUnwrap(detailBounds(root, "edge-fixture"))
    try XCTSkipUnless(insets.top > 0 && abs(outer.height - client.height - insets.top - insets.bottom) < 1)
    XCTAssertEqual(actual.leading, insets.left, accuracy: 0.01)
    XCTAssertEqual(actual.top, insets.top, accuracy: 0.01)
    XCTAssertEqual(bounds.x + insets.left, 290, accuracy: 1)
    XCTAssertEqual(edge.x + edge.width + insets.left, outer.width - max(19, insets.right), accuracy: 1)
    XCTAssertEqual(bounds.y + insets.top, max(52, insets.top), accuracy: 1)
  }

  @MainActor
  func testGtkFractionalOriginsRoundOnceAcrossRetainedAncestors() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else { throw XCTSkip("Display unavailable") }
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 400, height: 300))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let ids = (1...4).map { NativeNodeID(rawValue: UInt32($0)) }
    var frames: [(NativeNodeID, CrossSwiftUIRuntime.Rect)] = []
    for (i, id) in ids.enumerated() {
      var props = NativeNodeProps()
      props.accessibilityLabel = "level-\(i)"
      backend.apply([.create(id: id, kind: .container, props: props)])
      if i == 0 {
        backend.apply([.setRoot(id: id)])
      } else {
        backend.apply([.insert(id: id, parent: ids[i - 1], index: 0)])
      }
      let size = Double(240 - i * 65)
      frames.append((id, .init(x: i == 0 ? 0 : 12.4, y: i == 0 ? 0 : 10.6, width: size, height: size)))
    }
    defer { backend.apply([.remove(id: ids[0])]) }
    backend.batchSetFrames(Array(frames.reversed()))
    window.show()
    try settleGTK(forMilliseconds: 180)
    func find(_ view: NativeAPI.View, _ name: String) -> NativeAPI.View? {
      if view.accessibilityLabel == name { return view }
      for child in view.subviews {
        if let found = find(child, name) { return found }
      }
      return nil
    }
    let content = try XCTUnwrap(window.contentView)
    let root = try XCTUnwrap(find(content, "level-0"))
    let leaf = try XCTUnwrap(find(content, "level-3"))
    func check(_ x: Double, _ y: Double) {
      XCTAssertEqual(leaf.boundsInRoot.x - root.boundsInRoot.x, x, accuracy: 0.01)
      XCTAssertEqual(leaf.boundsInRoot.y - root.boundsInRoot.y, y, accuracy: 0.01)
    }
    check(37, 32)
    // Only the first origin changes. Its children retain their logical frames.
    backend.batchSetFrames([(ids[1], .init(x: 12.8, y: 10.2, width: 175, height: 175))])
    try settleGTK(forMilliseconds: 120)
    check(38, 31)
    backend.apply([.move(id: ids[3], parent: ids[1], index: 1)])
    try settleGTK(forMilliseconds: 120)
    check(25, 21)
  }

  @MainActor
  func testMappedLabelBaselinesAndScriptChange() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else { throw XCTSkip("Display unavailable") }
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 830, height: 870))
    let backend = try XCTUnwrap(NativeAPIViewBackend(window: window))
    let lib = try XCTUnwrap(dlopen("libgtk-4.so.1", RTLD_LAZY | RTLD_NOLOAD))
    defer { dlclose(lib) }
    typealias Pointer = UnsafeMutableRawPointer
    let layout = unsafeBitCast(try XCTUnwrap(dlsym(lib, "gtk_label_get_layout")),
      to: (@convention(c) (Pointer) -> Pointer?).self)
    let offsets = unsafeBitCast(try XCTUnwrap(dlsym(lib, "gtk_label_get_layout_offsets")),
      to: (@convention(c) (Pointer, UnsafeMutablePointer<CInt>?, UnsafeMutablePointer<CInt>?) -> Void).self)
    let baseline = unsafeBitCast(try XCTUnwrap(dlsym(lib, "pango_layout_get_baseline")),
      to: (@convention(c) (Pointer) -> CInt).self)
    let parent = NativeNodeID(rawValue: 1)
    backend.apply([.create(id: parent, kind: .container, props: .init()), .setRoot(id: parent)])
    defer { backend.apply([.remove(id: parent)]) }
    var frames: [(NativeNodeID, CrossSwiftUIRuntime.Rect)] = [(parent, .init(x: 0, y: 0, width: 800, height: 850))]
    var expected: [String: (Double, Double)] = [:]
    // (point size, line height, baseline) from scripts/gallery/baselines.swift.
    let samples = [(11, 14, 11), (12, 15, 12), (13, 16, 13), (14, 17, 14), (15, 19, 15), (16, 19, 15), (20, 24, 19)]
    for weight in [Font.Weight.regular, .medium, .semibold, .bold] {
      for (point, height, first) in samples {
        for limit in [0, 1] {
          let i = expected.count
          let id = NativeNodeID(rawValue: UInt32(i + 2))
          var props = NativeNodeProps()
          props.text = "Hgj Winter rain"
          props.accessibilityLabel = "sample-\(i)"
          props.lineLimit = limit == 0 ? nil : limit
          props.font = .system(size: CGFloat(point), weight: weight)
          backend.apply([.create(id: id, kind: .text, props: props), .insert(id: id, parent: parent, index: i)])
          let y = Double(10 + (i / 4) * 30)
          frames.append((id, .init(x: Double((i % 4) * 195), y: y, width: 190, height: Double(height))))
          expected[props.accessibilityLabel] = (y, Double(first))
        }
      }
    }
    for (point, height, first) in samples {
      let i = expected.count
      let id = NativeNodeID(rawValue: UInt32(i + 2))
      var props = NativeNodeProps()
      props.text = "Morning rain"
      props.font = .system(size: CGFloat(point))
      props.accessibilityLabel = "styled-\(point)"
      props.textRuns = [
        NativeTextRun(text: "Morning ", font: .system(size: CGFloat(point), weight: .bold)),
        NativeTextRun(text: "rain", font: .system(size: CGFloat(point)).italic()),
      ]
      backend.apply([.create(id: id, kind: .text, props: props), .insert(id: id, parent: parent, index: i)])
      let y = Double(10 + (i / 4) * 30)
      frames.append((id, .init(x: Double((i % 4) * 195), y: y, width: 190, height: Double(height))))
      expected[props.accessibilityLabel] = (y, Double(first))
    }
    for (column, sample) in samples.enumerated() {
      let (point, line, first) = sample
      let i = expected.count
      let id = NativeNodeID(rawValue: UInt32(i + 2))
      var props = NativeNodeProps()
      props.text = "Hgj 山川 한 🚀"
      props.font = .system(size: CGFloat(point))
      props.accessibilityLabel = "mixed-\(point)"
      let y = Double(490 + (column / 4) * 34)
      let size = backend.leafMeasurer?.measureText(TextMeasureRequest(
        text: props.text, font: props.font, maxWidth: 190))
      XCTAssertEqual(size?.height, Double(line), props.accessibilityLabel)
      backend.apply([.create(id: id, kind: .text, props: props), .insert(id: id, parent: parent, index: i)])
      frames.append((id, .init(x: Double((column % 4) * 195), y: y, width: 190, height: Double(line))))
      expected[props.accessibilityLabel] = (y, Double(first))
    }
    var wrapped: [String: Double] = [:]
    for (column, sample) in samples.enumerated() {
      let (point, line, first) = sample
      for (row, extra) in [0, 2, 5].enumerated() {
        let i = expected.count
        let id = NativeNodeID(rawValue: UInt32(i + 2))
        var props = NativeNodeProps()
        props.text = "Morning Morning Morning"
        props.font = .system(size: CGFloat(point))
        props.lineSpacing = Double(extra)
        props.accessibilityLabel = "wrapped-\(point)-\(extra)"
        let w = Double(point * 5)
        let h = Double(3 * line + 2 * extra)
        let y = Double(560 + row * 96)
        let size = backend.leafMeasurer?.measureText(TextMeasureRequest(
          text: props.text, font: props.font, maxWidth: w, lineSpacing: props.lineSpacing))
        XCTAssertEqual(size?.height, h, props.accessibilityLabel)
        backend.apply([.create(id: id, kind: .text, props: props), .insert(id: id, parent: parent, index: i)])
        frames.append((id, .init(x: Double(10 + column * 114), y: y, width: w, height: h)))
        expected[props.accessibilityLabel] = (y, Double(first))
        wrapped[props.accessibilityLabel] = Double(line + extra)
      }
    }
    backend.batchSetFrames(frames)
    window.show()
    try settleGTK(forMilliseconds: 250)
    var labels: [String: NativeAPI.View] = [:]
    func collect(_ view: NativeAPI.View) {
      for child in view.subviews {
        if let name = child.accessibilityLabel, expected[name] != nil { labels[name] = child }
        collect(child)
      }
    }
    collect(try XCTUnwrap(window.contentView))
    XCTAssertEqual(labels.count, 91)
    let getIter = unsafeBitCast(try XCTUnwrap(dlsym(lib, "pango_layout_get_iter")),
      to: (@convention(c) (Pointer) -> Pointer?).self)
    let getBaseline = unsafeBitCast(try XCTUnwrap(dlsym(lib, "pango_layout_iter_get_baseline")),
      to: (@convention(c) (Pointer) -> CInt).self)
    let nextLine = unsafeBitCast(try XCTUnwrap(dlsym(lib, "pango_layout_iter_next_line")),
      to: (@convention(c) (Pointer) -> CInt).self)
    let free = unsafeBitCast(try XCTUnwrap(dlsym(lib, "pango_layout_iter_free")),
      to: (@convention(c) (Pointer) -> Void).self)
    for (name, view) in labels {
      let handle = try XCTUnwrap(view.nativeObject)
      var top: CInt = 0
      offsets(handle, nil, &top)
      let (origin, target) = try XCTUnwrap(expected[name])
      let value = view.boundsInRoot.y - origin + Double(top) + Double(baseline(try XCTUnwrap(layout(handle)))) / 1024
      XCTAssertEqual(value, target, accuracy: 1, name)
      if name.hasPrefix("sample-"), let index = Int(name.dropFirst(7)), index.isMultiple(of: 2) {
        let entry = frames[index + 1]
        XCTAssertEqual(view.boundsInRoot.y, origin, accuracy: 1, name)
        XCTAssertEqual(view.boundsInRoot.height, entry.1.height, accuracy: 1, name)
      }
      if let step = wrapped[name] {
        let iter = try XCTUnwrap(getIter(try XCTUnwrap(layout(handle))))
        defer { free(iter) }
        for index in 1...2 {
          XCTAssertNotEqual(nextLine(iter), 0, name)
          let current = view.boundsInRoot.y - origin + Double(top) + Double(getBaseline(iter)) / 1024
          XCTAssertEqual(current, target + step * Double(index), accuracy: 1, name)
        }
        XCTAssertEqual(nextLine(iter), 0, name)
      }
    }

    // Replacing a Latin string can change calibrated tracking even
    // with no change in nominal font, line limit or frame.
    let lineSize = unsafeBitCast(try XCTUnwrap(dlsym(lib, "pango_layout_get_size")),
      to: (@convention(c) (Pointer, UnsafeMutablePointer<CInt>?, UnsafeMutablePointer<CInt>?) -> Void).self)
    let measurer = try XCTUnwrap(backend.leafMeasurer as? NativeAPILeafMeasurer)
    let face = CrossSwiftUIRuntime.Font.system(size: 11)
    let retained = try XCTUnwrap(labels["sample-0"]?.nativeObject)
    var replacement = NativeNodeProps()
    replacement.font = face
    replacement.accessibilityLabel = "sample-0"
    for text in ["View results", "Confidential", "Keyboard", "Hgj Winter rain"] {
      replacement.text = text
      backend.apply([.updateProps(id: NativeNodeID(rawValue: 2), changed: .text, props: replacement)])
      try settleGTK(forMilliseconds: 50)
      let fitted = measurer.displayFont(text: text, font: face, tracking: 0, hasRuns: false)
      let spacing = measurer.desktopTracking(text: text, font: face, tracking: 0, hasRuns: false)
      let raw = NativeAPI.View.measureText(text, options: .init(
        fontFamily: fitted.family, fontSize: Double(fitted.size), fontWeight: 400, italic: false,
        maxWidth: 0, lineLimit: 1, lineSpacing: 0, tracking: spacing))
      var width: CInt = 0
      lineSize(try XCTUnwrap(layout(retained)), &width, nil)
      XCTAssertEqual(ceil(Double(width) / 1024), raw.width - 3, accuracy: 1, text)
    }

    // The retained frame is unchanged when a fallback script replaces ASCII.
    let label = try XCTUnwrap(labels["sample-0"])
    var props = NativeNodeProps()
    props.font = .system(size: 11)
    props.text = "文字"
    props.accessibilityLabel = "sample-0"
    backend.apply([.updateProps(id: NativeNodeID(rawValue: 2), changed: .text, props: props)])
    try settleGTK(forMilliseconds: 250)
    let handle = try XCTUnwrap(label.nativeObject)
    var top: CInt = 0
    offsets(handle, nil, &top)
    let value = label.boundsInRoot.y - 10 + Double(top) + Double(baseline(try XCTUnwrap(layout(handle)))) / 1024
    XCTAssertEqual(value, 11, accuracy: 1)
    // A hard line break invalidates any retained single-line compensation.
    props.text = "文字\n文字"
    backend.apply([.updateProps(id: NativeNodeID(rawValue: 2), changed: .text, props: props)])
    try settleGTK(forMilliseconds: 250)
    XCTAssertEqual(label.boundsInRoot.y, 10, accuracy: 0.01)
  }
}
#endif
