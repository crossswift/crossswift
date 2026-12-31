import XCTest
@testable import CrossSwiftUIRuntime

final class DesktopControlTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View, size: Size = Size(width: 360, height: 320)
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func frame(_ id: NativeNodeID, _ backend: FakeNativeBackend) throws -> Rect {
    var result = try XCTUnwrap(backend.nodeFrames[id])
    var node = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(node) })?.key {
      if let bounds = backend.nodeFrames[parent] {
        result.origin.x += bounds.minX
        result.origin.y += bounds.minY
      }
      node = parent
    }
    return result
  }

  @MainActor
  func testDesktopAppearanceCannotBeReplacedByNativeControlOverrides() async throws {
    var other = EnvironmentValues()
    other.usesNativeDefaultButton = true
    other.usesNativeMenuPicker = true
    var desktop = other
    desktop.configureDesktopControls()
    desktop.usesNativeDefaultButton = true
    desktop.usesNativeMenuPicker = true
    XCTAssertFalse(desktop.usesNativeDefaultButton)
    XCTAssertFalse(desktop.usesNativeMenuPicker)
    XCTAssertTrue(other.usesNativeDefaultButton)
    XCTAssertTrue(other.usesNativeMenuPicker)

    let (renderer, backend) = mount(VStack {
      Button("Keep style") {}.environment(\.usesNativeDefaultButton, true)
      Picker("Choice", selection: Binding.constant(1)) {
        Text("One").tag(1)
        Text("Two").tag(2)
      }.pickerStyle(.menu).environment(\.usesNativeMenuPicker, true)
    })
    defer { renderer.unmount() }
    XCTAssertNil(renderer.firstNodeID(of: .picker))
    let button = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.text == "Keep style"
    })
    XCTAssertTrue(button.value.props.isStyledButton)
    XCTAssertFalse((backend.childrenByParent[button.key] ?? []).isEmpty)
  }

  @MainActor
  func testComposedControlsReceivePointerInput() async throws {
    var taps = 0
    var power = false
    var checked = false
    let (renderer, backend) = mount(VStack(spacing: 12) {
      Button("Save") { taps += 1 }
      Button("Disabled") { taps += 10 }.disabled(true)
      Toggle("Power", isOn: Binding(get: { power }, set: { power = $0 })).toggleStyle(.switch)
      Toggle("Select", isOn: Binding(get: { checked }, set: { checked = $0 })).toggleStyle(.checkbox)
      ProgressView(value: 0.5).frame(width: 180)
    })
    defer { renderer.unmount() }
    let forbidden: Set<NativeNodeKind> = [.progress, .toggle, .checkbox, .picker, .slider]
    XCTAssertFalse(backend.liveNodes.values.contains { forbidden.contains($0.kind) })
    let buttons = backend.liveNodes.filter { $0.value.kind == .button }
    XCTAssertEqual(buttons.count, 4)
    let disabled = try XCTUnwrap(buttons.values.first { $0.props.accessibilityLabel == "Disabled" })
    XCTAssertFalse(disabled.props.enabled)
    XCTAssertEqual(buttons.values.filter { $0.props.enabled }.count, 3)
    for (i, item) in buttons.enumerated() {
      XCTAssertTrue(item.value.props.isStyledButton)
      XCTAssertFalse((backend.childrenByParent[item.key] ?? []).isEmpty)
      let rect = try frame(item.key, backend)
      let point = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
      let time = Double(i + 1)
      renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: time))
      renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: time + 0.1))
    }
    XCTAssertEqual(taps, 1)
    XCTAssertTrue(power)
    XCTAssertTrue(checked)
    for title in ["Save", "Power", "Select"] {
      XCTAssertTrue(buttons.values.contains { $0.props.accessibilityLabel == title }, title)
    }
    XCTAssertTrue(backend.nodeFrames.values.contains { $0.width == 90 && $0.height == 6 })
  }

  @MainActor
  func testSliderTracksDragAndRoundsToStep() async throws {
    var value = 0.0
    var editing: [Bool] = []
    let (renderer, backend) = mount(Slider(
      value: Binding(get: { value }, set: { value = $0 }), in: 0...10, step: 2,
      onEditingChanged: { editing.append($0) }).frame(width: 200))
    defer { renderer.unmount() }
    XCTAssertNil(renderer.firstNodeID(of: .slider))
    let id = try XCTUnwrap(backend.liveNodes.first { $0.value.props.hasDragAction }?.key)
    let rect = try frame(id, backend)
    let a = Point(x: rect.minX + rect.width * 0.1, y: rect.minY + rect.height * 0.5)
    let b = Point(x: rect.minX + rect.width * 0.81, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: a, timestamp: 1))
    renderer.dispatchPointer(PointerEvent(kind: .move, location: b, timestamp: 1.1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: b, timestamp: 1.2))
    XCTAssertEqual(value, 8)
    XCTAssertEqual(editing.first, true)
    XCTAssertEqual(editing.last, false)
  }

  @MainActor
  func testPickerOpensAndCommitsSelection() async throws {
    var choice = 1
    let (renderer, backend) = mount(Picker("Choose", selection:
      Binding(get: { choice }, set: { choice = $0 })) {
        Text("First").tag(1)
        Text("Second").tag(2)
      }.pickerStyle(.menu))
    defer { renderer.unmount() }
    XCTAssertNil(renderer.firstNodeID(of: .picker))
    renderer.dispatchTap(try XCTUnwrap(renderer.firstNodeID(of: .button)))
    var id = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Second" }?.key)
    while backend.liveNodes[id]?.kind != .button {
      id = try XCTUnwrap(backend.childrenByParent.first { $0.value.contains(id) }?.key)
    }
    renderer.dispatchTap(id)
    XCTAssertEqual(choice, 2)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
  }

  @MainActor
  func testTitleButtonReusesOnlyAppearanceAndRespondsToHoverAndPress() async throws {
    struct Actions: View {
      @State private var version = 0
      let record: (Int) -> Void
      let hover: (Bool) -> Void
      var body: some View {
        let captured = version
        VStack {
          Button("Refresh") { version += 1 }
          Button("Save", role: version >= 2 ? .destructive : nil) { record(captured) }
            .onHover(perform: hover)
            .controlSize(version >= 3 ? .mini : .regular)
            .disabled(version >= 4)
        }
      }
    }
    var values: [Int] = []
    var hoverEvents: [Bool] = []
    let (renderer, backend) = mount(
      Actions(record: { values.append($0) }, hover: { hoverEvents.append($0) }))
    defer { renderer.unmount() }
    let refresh = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.text == "Refresh"
    }?.key)
    let save = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.text == "Save"
    }?.key)
    let label = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Save"
    }?.key)
    let rect = try frame(save, backend)
    let center = Point(x: rect.minX + rect.width / 2, y: rect.minY + rect.height / 2)
    renderer.dispatchTap(save)
    renderer.dispatchTap(refresh)
    XCTAssertEqual(renderer.lastStats.createdCount, 0)
    XCTAssertEqual(renderer.lastStats.removedCount, 0)
    XCTAssertEqual(renderer.lastStats.updatedCount, 0)
    renderer.dispatchTap(save)
    XCTAssertEqual(values, [0, 1])

    let resting = backend.liveNodes.mapValues { $0.props.background }
    renderer.dispatchPointer(PointerEvent(kind: .move, location: center, timestamp: 1))
    renderer.renderIfNeeded()
    let hovered = backend.liveNodes.mapValues { $0.props.background }
    // The real control delivers hover events without changing its fill.
    XCTAssertEqual(hoverEvents, [true])
    XCTAssertEqual(hovered, resting)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 1.1))
    renderer.renderIfNeeded()
    XCTAssertNotEqual(backend.liveNodes.mapValues { $0.props.background }, hovered)
    XCTAssertEqual(values, [0, 1])
    renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 1.2))
    renderer.renderIfNeeded()
    XCTAssertEqual(backend.liveNodes.mapValues { $0.props.background }, resting)
    renderer.dispatchPointer(PointerEvent(kind: .hoverExit, location: center, timestamp: 1.3))
    renderer.renderIfNeeded()
    XCTAssertEqual(backend.liveNodes.mapValues { $0.props.background }, resting)
    XCTAssertEqual(values, [0, 1, 1])
    XCTAssertEqual(hoverEvents, [true, false])

    renderer.dispatchTap(refresh)
    // macOS 27 desktop .bordered destructive buttons retain primary ink (not red).
    XCTAssertLessThan(backend.liveNodes[label]?.props.foreground?.red ?? 0, 0.2)
    renderer.dispatchTap(refresh)
    XCTAssertLessThan(try frame(save, backend).height, rect.height)
    renderer.dispatchTap(refresh)
    renderer.dispatchTap(save)
    XCTAssertEqual(values, [0, 1, 1])
  }

  @MainActor
  func testLocalizedTitleMatchesDisplayedTextAndAccessibleName() async throws {
    let catalog = XCStringsCatalog.shared
    catalog.reset()
    defer { catalog.reset() }
    let strings = """
      {"sourceLanguage":"en","strings":{"Save":{"localizations":{
        "fr":{"stringUnit":{"state":"translated","value":"Enregistrer"}},
        "de":{"stringUnit":{"state":"translated","value":"Speichern"}}
      }}}}
      """
    XCTAssertTrue(catalog.load(data: Data(strings.utf8), merge: false))
    catalog.preferredLanguage = "en"
    struct Localized: View {
      @State private var french = true
      var body: some View {
        Button("Save") { french.toggle() }
          .buttonStyle(.bordered)
          .environment(\.locale, Locale(identifier: french ? "fr" : "de"))
      }
    }
    let (renderer, backend) = mount(Localized())
    defer { renderer.unmount() }
    let id = try XCTUnwrap(renderer.firstNodeID(of: .button))
    for name in ["Enregistrer", "Speichern", "Enregistrer"] {
      XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == name })
      XCTAssertEqual(backend.liveNodes[id]?.props.accessibilityLabel, name)
      renderer.dispatchTap(id)
    }
  }
}

extension DesktopControlTests {
  func testStyledRunsUseOneLineBoxOnlyWhenMetricsAgree() {
    var req = TextMeasureRequest(text: "June rain", runs: [
      .init(text: "June ", font: .system(size: 14, weight: .bold)),
      .init(text: "rain", font: .system(size: 14).italic()),
    ], font: .system(size: 14))
    XCTAssertEqual(req.desktopLineHeight, 17)
    req.runs[1].tracking = 1
    XCTAssertNil(req.desktopLineHeight)
    req.runs[1] = .init(text: "rain", font: .system(size: 16))
    XCTAssertNil(req.desktopLineHeight)
    req.runs[1] = .init(text: "rain", font: .custom("Other", size: 14))
    XCTAssertNil(req.desktopLineHeight)
    req.runs[1] = .init(text: "雨")
    XCTAssertNil(req.desktopLineHeight)
  }

  func testExactWidthRetainsTheIdealLineHeight() {
    let widths = [115.0, 124, 132, 141, 149, 158, 190]
    for (point, ideal) in zip([11, 12, 13, 14, 15, 16, 20], widths) {
      let font = Font.system(size: CGFloat(point))
      let request = TextMeasureRequest(text: "Morning rain in spring", font: font)
      let native = Size(width: ideal, height: Double(point) * 1.35)
      let expected = request.desktopLineBox(for: native)
      for extra in [0.0, 1, 2] {
        var constrained = request
        constrained.maxWidth = ideal + extra
        XCTAssertEqual(constrained.desktopLineBox(for: native, nativeLineHeight: native.height), expected)
      }
    }
  }

  func testDesktopWrappedLineBoxesKeepHostBreaksAndUnknownMetrics() {
    var request = TextMeasureRequest(text: "One two three", font: .system(size: 13), maxWidth: 50)
    let raw = Size(width: 48, height: 35.333)
    let two = Size(width: 48, height: 32)
    XCTAssertEqual(request.desktopLineBox(for: raw, nativeLineHeight: 18), two)
    XCTAssertEqual(request.desktopLineBox(for: raw, nativeLineHeight: 17.5), two)
    for invalid in [0, Double.nan, Double.infinity, 15] {
      XCTAssertEqual(request.desktopLineBox(for: raw, nativeLineHeight: invalid), raw)
    }
    request.lineSpacing = 3
    XCTAssertEqual(request.desktopLineBox(for: raw, nativeLineHeight: 18), raw)
    request.lineSpacing = 0
    request.text = "文字"
    XCTAssertEqual(request.desktopLineBox(for: raw, nativeLineHeight: 18), raw)
  }

  func testDesktopLineBoxesPreserveNativeWidthAndFallbackMetrics() {
    let native = Size(width: 91.25, height: 21)
    for (points, height) in [(12, 15), (13, 16), (15, 19), (20, 24)] {
      let request = TextMeasureRequest(text: "Type", font: .system(size: CGFloat(points)))
      XCTAssertEqual(request.desktopLineBox(for: native), Size(width: 91.25, height: Double(height)))
    }
    for request in [
      TextMeasureRequest(text: "A\nB"),
      TextMeasureRequest(text: "日本語"),
      TextMeasureRequest(text: "Wrap", maxWidth: 12),
      TextMeasureRequest(text: "Custom", font: .custom("Example", size: 12)),
      TextMeasureRequest(text: "Large", font: .system(size: 48)),
    ] {
      XCTAssertEqual(request.desktopLineBox(for: native), native)
    }
  }

  func testDesktopToolbarSurfaceFollowsAppearance() {
    XCTAssertEqual(Color.desktopToolbarBackground.resolved(in: .light), .white)
    XCTAssertEqual(Color.desktopToolbarBackground.resolved(in: .dark), Color(hex: 0x2A292B))

    var env = EnvironmentValues()
    env.configureDesktopControls()
    for (scheme, expected) in [
      (ColorScheme.light, Color.white),
      (.dark, Color(hex: 0x2A292B)),
    ] {
      env.colorScheme = scheme
      XCTAssertEqual(
        Color.desktopToolbarBackground.resolve(in: env),
        expected.resolve(in: env)
      )
    }
  }

  func testDesktopPaletteFollowsLocalAppearanceAndPreservesExplicitRGB() {
    var env = EnvironmentValues()
    let literal = Color(red: 0.039, green: 0.518, blue: 1)
    XCTAssertEqual(Color.blue.resolve(in: env), literal.resolve(in: env))
    env.configureDesktopControls()
    for (scheme, blue, teal, separator) in [
      (ColorScheme.light, UInt32(0x0088ff), UInt32(0x00c3d0), 26),
      (.dark, 0x0091ff, 0x00d2e0, 31),
    ] {
      env.colorScheme = scheme
      XCTAssertEqual(Color.blue.resolve(in: env), Color(hex: blue).resolve(in: env))
      XCTAssertEqual(Color.accentColor.resolve(in: env), Color.blue.resolve(in: env))
      XCTAssertEqual(Color.teal.opacity(0.5).opacity(0.5).resolve(in: env),
                     Color(hex: teal, opacity: 0.25).resolve(in: env))
      XCTAssertEqual(literal.resolve(in: env).red, 0.039, accuracy: 0.0001)
      let divider = SeparatorShapeStyle()._resolvePrimaryColor(in: env)
      XCTAssertEqual(divider.resolve(in: env).opacity, Float(separator) / 255, accuracy: 0.0001)
    }
  }

  @MainActor
  func testDesktopSwitchUsesIntrinsicTrackAndLabelSpacing() async throws {
    var on = false
    let (renderer, backend) = mount(
      Toggle("Option", isOn: Binding(get: { on }, set: { on = $0 })).toggleStyle(.switch)
    )
    defer { renderer.unmount() }
    let button = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .button })
    let label = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Option"
    })
    let track = try frame(button.key, backend)
    let text = try frame(label.key, backend)
    XCTAssertEqual(track.width, 54, accuracy: 0.01)
    XCTAssertEqual(track.height, 24, accuracy: 0.01)
    XCTAssertEqual(track.minX - text.maxX, 8, accuracy: 0.01)
    XCTAssertTrue(backend.nodeFrames.values.contains { $0.width == 32 && $0.height == 20 })
    let point = Point(x: track.maxX - 3, y: track.minY + track.height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: 1))
    XCTAssertFalse(on)
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: 1.1))
    XCTAssertTrue(on)
  }

  @MainActor
  func testDesktopSplitViewReservesOnlyMissingChromeAndHonorsColumnWidth() async throws {
    for (title, width) in [(nil as String?, nil as CGFloat?), ("Document", nil), ("Document", 212)] {
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.environment.desktopWindowTitle = title
      backend.leafMeasurer = DeterministicLeafMeasurer()
      let root = NavigationSplitView {
        if let width {
          Text("Side").navigationSplitViewColumnWidth(width)
        } else {
          Text("Side")
        }
      } detail: {
        Text("Detail").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      let renderer = NativeRenderer(backend: backend, root: AnyView(root))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 1080, height: 740))
      renderer.mount()
      for viewport in [1080.0, 900.0] {
        renderer.resize(to: Size(width: viewport, height: 740))
        let text = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Detail" })
        let detail = try frame(text.key, backend)
        XCTAssertEqual(detail.minX, Double(width ?? 289) + 1, accuracy: 0.01)
        XCTAssertEqual(detail.minY, title == nil ? 0 : 52, accuracy: 0.01)
      }
    }
  }
}

extension DesktopControlTests {
  func testDesktopAdvanceCalibrationSkipsUnsupportedFacesAndScripts() {
    XCTAssertEqual(TextMeasureRequest.desktopReferenceWidth(.body), 288)
    XCTAssertEqual(TextMeasureRequest.desktopReferenceWidth(.body, paragraph: true), 2303)
    XCTAssertFalse(TextMeasureRequest.isDesktopParagraph(TextMeasureRequest.desktopSample, font: .body))
    XCTAssertTrue(TextMeasureRequest.isDesktopParagraph(TextMeasureRequest.extendedSample, font: .body))
    XCTAssertFalse(TextMeasureRequest.isDesktopParagraph(String(repeating: "a", count: 90), font: .body))
    XCTAssertEqual(TextMeasureRequest.desktopReferenceWidth(.system(size: 12, weight: .semibold)), 278)
    XCTAssertNil(TextMeasureRequest.desktopReferenceWidth(.system(size: 12, design: .monospaced)))
    XCTAssertNil(TextMeasureRequest.desktopReferenceWidth(.custom("Example", size: 12)))
    XCTAssertNil(TextMeasureRequest.desktopReferenceWidth(.system(size: 12.5)))
    XCTAssertTrue(TextMeasureRequest.usesDesktopMetrics("Example 123"))
    XCTAssertFalse(TextMeasureRequest.usesDesktopMetrics("Пример"))
    XCTAssertFalse(TextMeasureRequest.usesDesktopMetrics("中文"))
    XCTAssertFalse(TextMeasureRequest.usesDesktopMetrics("Line\nbreak"))
  }

  @MainActor
  func testDesktopSidebarDoesNotInsertSectionSpacingBetweenRows() async throws {
    let (renderer, backend) = mount(
      List(selection: Binding<Int?>.constant(1)) {
        Text("First").frame(height: 24).tag(1)
        Text("Second").frame(height: 24).tag(2)
      }
      .listStyle(.sidebar)
    )
    defer { renderer.unmount() }
    let first = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "First" })
    let second = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Second" })
    let a = try frame(first.key, backend)
    let b = try frame(second.key, backend)
    XCTAssertEqual(b.minY - a.minY, 32, accuracy: 0.01)
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopHStackAlignsTextWithDifferentPointSizesAndPadding() async throws {
    let (renderer, backend) = mount(
      HStack(alignment: .firstTextBaseline) {
        Text("Small").font(.system(size: 12)).padding(.top, 3)
        Text("Big").font(.system(size: 20))
        Text("Shifted").font(.system(size: 12))
          .alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + 2 }
      }
    )
    defer { renderer.unmount() }
    let small = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Small" })
    let big = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Big" })
    let shifted = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Shifted" })
    let smallRect = try frame(small.key, backend)
    let bigRect = try frame(big.key, backend)
    let shiftedRect = try frame(shifted.key, backend)
    XCTAssertEqual(smallRect.minY + 12, bigRect.minY + 19, accuracy: 0.01)
    XCTAssertEqual(shiftedRect.minY + 14, bigRect.minY + 19, accuracy: 0.01)
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopActivationChangesSelectionWithoutChangingControlBounds() async throws {
    let (renderer, backend) = mount(VStack {
      Toggle("Option", isOn: .constant(true)).toggleStyle(.switch)
      Button("Run") {}.buttonStyle(.borderedProminent)
    })
    defer { renderer.unmount() }
    let active = backend.environment
    let bounds = backend.nodeFrames
    let paint = backend.liveNodes.mapValues { $0.props.background }
    backend.environment.desktopWindowActive = false
    XCTAssertFalse(active.isEquivalent(to: backend.environment))
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    XCTAssertEqual(bounds, backend.nodeFrames)
    XCTAssertNotEqual(paint, backend.liveNodes.mapValues { $0.props.background })
    backend.environment.desktopWindowActive = true
    renderer.setNeedsRender()
    renderer.renderIfNeeded()
    XCTAssertEqual(bounds, backend.nodeFrames)
    XCTAssertEqual(paint, backend.liveNodes.mapValues { $0.props.background })
  }

  @MainActor
  func testDesktopLastBaselineIncludesDescentAndNonTextBottom() async throws {
    let (renderer, backend) = mount(
      HStack(alignment: .lastTextBaseline) {
        Text("Type").font(.system(size: 12))
        Text("Title").font(.system(size: 20))
        Rectangle().frame(width: 8, height: 18)
      }
    )
    defer { renderer.unmount() }
    let small = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Type" })
    let big = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == "Title" })
    let rect = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .shape })
    let a = try frame(small.key, backend)
    let b = try frame(big.key, backend)
    let c = try frame(rect.key, backend)
    XCTAssertEqual(a.maxY - 3, b.maxY - 5, accuracy: 0.01)
    XCTAssertEqual(c.maxY, b.maxY - 5, accuracy: 0.01)
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopButtonSizesShareInsetsAcrossBuiltInStyles() async throws {
    final class SampleMeasurer: LeafMeasurer {
      func measureText(_ request: TextMeasureRequest) -> Size {
        let pointSize = (request.font ?? .body).size
        // SwiftUI "Search" label metrics from scripts/gallery/buttonMetrics.swift.
        switch pointSize {
        case 9: return Size(width: 31, height: 11)
        case 11: return Size(width: 37, height: 14)
        default: return Size(width: 43, height: 16)
        }
      }
      func measureControl(_ request: ControlMeasureRequest) -> Size { .zero }
      func invalidateCaches() {}
    }

    let examples: [(ControlSize, Double, Double)] = [
      (.mini, 47, 13), (.small, 57, 20), (.regular, 67, 24), (.large, 71, 28), (.extraLarge, 79, 36),
    ]
    for (size, width, height) in examples {
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.leafMeasurer = SampleMeasurer()
      let root = VStack {
        Button("Search") {}.buttonStyle(.automatic)
        Button("Search") {}.buttonStyle(.bordered)
        Button("Search") {}.buttonStyle(.borderedProminent)
      }
      .controlSize(size)
      let renderer = NativeRenderer(backend: backend, root: AnyView(root))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 360, height: 240))
      renderer.mount()
      let buttons = backend.liveNodes.filter { $0.value.kind == .button }
      XCTAssertEqual(buttons.count, 3)
      for id in buttons.keys {
        let rect = try frame(id, backend)
        XCTAssertEqual(rect.width, width, accuracy: 0.01, "\(size)")
        XCTAssertEqual(rect.height, height, accuracy: 0.01, "\(size)")
      }
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopButtonKeepsFallbackTitleHeightWithoutConstrainingCustomContent() async throws {
    let (renderer, backend) = mount(VStack {
      Button("日本語") {}.buttonStyle(.bordered)
      Button("⌘ shortcut") {}.buttonStyle(.borderedProminent)
      Button {} label: { Rectangle().frame(width: 32, height: 32) }.buttonStyle(.bordered)
    })
    defer { renderer.unmount() }
    let buttons = backend.liveNodes.filter { $0.value.kind == .button }
    let heights = try buttons.keys.map { try frame($0, backend).height }.sorted()
    XCTAssertEqual(heights, [24, 24, 40])
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopSegmentWidthsStayEqualAcrossSelection() async throws {
    struct Sample: View {
      @State var choice = 0
      var body: some View {
        VStack {
          Picker("Choices", selection: $choice) {
            Text("A").tag(0)
            Text("September").tag(1)
            Text("XX").tag(2)
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          Text("Selected \(choice)")
        }
      }
    }
    let (renderer, backend) = mount(Sample())
    defer { renderer.unmount() }
    func labels() throws -> [Rect] {
      try ["A", "September", "XX"].map { name in
        let matching = backend.liveNodes.filter { $0.value.kind == .text && $0.value.props.text == name }
        XCTAssertEqual(matching.count, 1)
        return try frame(XCTUnwrap(matching.first?.key), backend)
      }
    }
    let before = try labels()
    let midpoints = before.map { $0.minX + $0.width / 2 }
    XCTAssertEqual(midpoints[1] - midpoints[0], midpoints[2] - midpoints[1], accuracy: 1)
    XCTAssertGreaterThan(midpoints[1] - midpoints[0], 40)
    let point = Point(x: midpoints[1], y: before[1].minY + before[1].height / 2)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: 1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: 1.1))
    renderer.renderIfNeeded()
    XCTAssertTrue(backend.liveNodes.values.contains { $0.props.text == "Selected 1" })
    XCTAssertEqual(try labels(), before)
  }

  @MainActor
  func testDesktopRadioLabelAlignsToFirstChoiceAndHugsContent() async throws {
    let (renderer, backend) = mount(
      Picker("Size", selection: .constant(1)) {
        Text("Small").tag(0)
        Text("Medium").tag(1)
        Text("Large").tag(2)
      }
      .pickerStyle(.radioGroup))
    defer { renderer.unmount() }
    func text(_ name: String) throws -> Rect {
      let id = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == name
      }?.key)
      return try frame(id, backend)
    }
    let label = try text("Size")
    let first = try text("Small")
    XCTAssertEqual(label.minY, first.minY, accuracy: 1)
    XCTAssertEqual(first.minX - label.maxX, 29, accuracy: 1)
    XCTAssertEqual(try text("Medium").minY - first.minY, 22.4, accuracy: 1)
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopTextUsesSemanticPrimaryUnlessStyled() async throws {
    let (renderer, backend) = mount(VStack {
      Text("Unstyled")
      Text("Explicit").foregroundStyle(Color(hex: 0x123456))
      VStack { Text("Inherited") }.foregroundStyle(Color(hex: 0xABCDEF))
      Text("Dark").environment(\.colorScheme, .dark)
    })
    defer { renderer.unmount() }
    func ink(_ title: String) throws -> Color {
      let node = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == title
      })
      return try XCTUnwrap(node.value.props.foreground, title)
    }
    let alpha = 216.0 / 255.0
    XCTAssertEqual(try ink("Unstyled"), Color(white: 0, opacity: alpha))
    XCTAssertEqual(try ink("Explicit"), Color(hex: 0x123456))
    XCTAssertEqual(try ink("Inherited"), Color(hex: 0xABCDEF))
    XCTAssertEqual(try ink("Dark"), Color(white: 1, opacity: alpha))
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopFiniteFrameAcceptsProposalAndCentersIntrinsicContent() async throws {
    let (renderer, backend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        Text("Hi").frame(maxWidth: 140)
        Text("Fixed").frame(maxWidth: 140).fixedSize()
        Text("Height").frame(maxHeight: 100)
        Text("End")
      }.frame(width: 200, height: 200, alignment: .topLeading))
    defer { renderer.unmount() }
    func text(_ title: String) throws -> Rect {
      try frame(XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == title
      }?.key), backend)
    }
    let hi = try text("Hi")
    let fixed = try text("Fixed")
    let height = try text("Height")
    let end = try text("End")
    XCTAssertEqual(hi.minX + hi.width / 2 - fixed.minX, 70, accuracy: 1)
    XCTAssertEqual(height.minY + height.height / 2 - fixed.maxY, 50, accuracy: 1)
    XCTAssertEqual(end.minY - fixed.maxY, 100, accuracy: 1)
  }

  @MainActor
  func testDesktopBoundedAndFixedRangeFramesRedistributeSurplusToFillingSiblings() async throws {
    // Fixed-range subheader (minHeight == maxHeight) above a filling ScrollView + LazyVStack.
    let (vRenderer, vBackend) = mount(
      VStack(spacing: 0) {
        HStack {
          Text("Header")
          Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .center)
        .overlay(alignment: .bottom) {
          Rectangle().frame(height: 1)
        }

        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(0..<10, id: \.self) { index in
              Text("Row \(index)")
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      },
      size: Size(width: 600, height: 500)
    )
    defer { vRenderer.unmount() }

    let scrollID = try XCTUnwrap(vBackend.liveNodes.first { $0.value.kind == .scrollView }?.key)
    let listID = try XCTUnwrap(vBackend.liveNodes.first { $0.value.kind == .virtualList }?.key)
    XCTAssertEqual(try frame(scrollID, vBackend).minY, 44, accuracy: 0.5)
    XCTAssertEqual(try frame(scrollID, vBackend).height, 456, accuracy: 0.5)
    XCTAssertEqual(try frame(listID, vBackend).height, 456, accuracy: 0.5)

    // Genuine bounded flex (maxHeight: 100) next to an unbounded filling sibling must
    // redistribute the unused half of the stack back to the filling sibling.
    let (boundedVRenderer, boundedVBackend) = mount(
      VStack(spacing: 0) {
        Text("Banner")
          .frame(maxWidth: .infinity, maxHeight: 100)
        Text("Body")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityLabel("bounded-v-body")
      },
      size: Size(width: 400, height: 600)
    )
    defer { boundedVRenderer.unmount() }

    let bodyID = try XCTUnwrap(
      boundedVBackend.liveNodes.first { $0.value.props.accessibilityLabel == "bounded-v-body" }?.key
    )
    let bodyFrame = try frame(bodyID, boundedVBackend)
    XCTAssertEqual(bodyFrame.minY, 100, accuracy: 0.5)
    XCTAssertEqual(bodyFrame.height, 500, accuracy: 0.5)

    // Same water-filling redistribution in HStack (both measurement and placement).
    let (boundedHRenderer, boundedHBackend) = mount(
      HStack(spacing: 0) {
        Text("Rail")
          .frame(minWidth: 80, maxWidth: 120, maxHeight: .infinity)
        Text("Main")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityLabel("bounded-h-main")
      },
      size: Size(width: 600, height: 200)
    )
    defer { boundedHRenderer.unmount() }

    let mainID = try XCTUnwrap(
      boundedHBackend.liveNodes.first { $0.value.props.accessibilityLabel == "bounded-h-main" }?.key
    )
    let mainFrame = try frame(mainID, boundedHBackend)
    XCTAssertEqual(mainFrame.minX, 120, accuracy: 0.5)
    XCTAssertEqual(mainFrame.width, 480, accuracy: 0.5)
  }
}

extension DesktopControlTests {
  @MainActor
  func testSplitViewCountsHostDecorationsOnce() async throws {
    for (border, header) in [(5.0, 46.0), (2.0, 44.0), (0.0, 56.0)] {
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.environment.desktopFrameInsets = EdgeInsets(
        top: header + border, leading: border, bottom: border, trailing: border)
      backend.leafMeasurer = DeterministicLeafMeasurer()
      let split = NavigationSplitView {
        List(selection: Binding<Int?>.constant(1)) {
          Text("Row").frame(height: 24).tag(1)
        }.listStyle(.sidebar)
      } detail: {
        Text("Detail").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      let renderer = NativeRenderer(backend: backend, root: AnyView(split))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 960 - 2 * border, height: 720 - header - 2 * border))
      renderer.mount()
      func text(_ name: String) throws -> Rect {
        try frame(XCTUnwrap(backend.liveNodes.first { $0.value.props.text == name }?.key), backend)
      }
      let detail = try text("Detail")
      XCTAssertEqual(detail.minX + border, 290, accuracy: 0.01)
      XCTAssertEqual(detail.minY + header + border, max(52, header + border), accuracy: 0.01)
      XCTAssertEqual(try text("Row").minX + border, 16, accuracy: 0.01)
    }
  }
}

extension DesktopControlTests {
  func testParagraphFittingUsesOwnSamplesAndKeepsOriginalOnTies() {
    let face = Font.body
    XCTAssertEqual(TextMeasureRequest.fittedParagraphFont(face) { font in
      [13.0: 924.0, 13.125: 935, 13.25: 935][Double(font.size)]
    }.size, 13.125)
    XCTAssertEqual(TextMeasureRequest.fittedParagraphFont(face) { _ in 948 }, face)
    XCTAssertEqual(TextMeasureRequest.fittedParagraphFont(face) { _ in .nan }, face)
    for other in [Font.custom("Custom", size: 13), .system(size: 13.5), .system(size: 13, weight: .bold)] {
      XCTAssertEqual(TextMeasureRequest.fittedParagraphFont(other) { _ in XCTFail(); return nil }, other)
    }
  }

  func testSystemFaceFittingUsesMeasuredAdvancesAndPreservesLineBox() {
    let face = Font.body
    let fitted = TextMeasureRequest.fittedSystemFont(face) { font in
      [13.0: 500.0, 12.75: 492, 12.5: 485, 12.25: 483, 12: 480][Double(font.size)]
    }
    XCTAssertEqual(fitted.font.size, 12.5)
    XCTAssertEqual(TextMeasureRequest.fittedSystemFont(face) { _ in 475 }.font, face)
    XCTAssertEqual(TextMeasureRequest.fittedSystemFont(face) { font in
      font == face ? 487 : 484
    }.font, face)
    XCTAssertEqual(TextMeasureRequest.fittedSystemFont(face) { _ in nil }.font, face)
    XCTAssertEqual(TextMeasureRequest.fittedSystemFont(face) { 600 * Double($0.size) / 13 }.font.size, 12)
    for other in [Font.custom("Custom", size: 13), .system(size: 13.5), .system(size: 13, weight: .thin)] {
      XCTAssertEqual(TextMeasureRequest.fittedSystemFont(other) { _ in XCTFail(); return nil }.font, other)
    }
    let request = TextMeasureRequest(text: "Example", font: face)
    XCTAssertEqual(request.desktopLineBox(for: Size(width: 50, height: 18)).height, 16)
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopSpacerMinimumInBothStackAxes() async {
    let original = EnvironmentValues.current
    defer { EnvironmentValues.current = original }
    EnvironmentValues.current.configureDesktopControls()
    let engine = LayoutEngine()
    let block = Color.blue.frame(width: 20, height: 20)
    // Compare scripts/gallery/spacerMetrics.swift, including an explicit zero.
    for gap in [0.0, 5, 14] {
      for length in [nil, Double(0), 3, 16] {
        let horizontal = normalize(_render(HStack(spacing: gap) {
          block
          Spacer(minLength: length)
          block
        }, path: ViewPath()))
        let vertical = normalize(_render(VStack(spacing: gap) {
          block
          Spacer(minLength: length)
          block
        }, path: ViewPath()))
        for proposed in [0.0, 40, 45, 50, 60, 80, 120] {
          let proposal = ProposedViewSize(width: proposed, height: proposed)
          let expected = max(proposed, 40 + gap * 2 + (length ?? 8))
          XCTAssertEqual(engine.measure(horizontal, proposal).width, expected)
          XCTAssertEqual(engine.measure(vertical, proposal).height, expected)
        }
      }
    }
    EnvironmentValues.current = EnvironmentValues()
    XCTAssertEqual(Spacer()._makeElement(path: ViewPath()).props.spacerMinLength, 0)
  }
}

extension DesktopControlTests {
  func testLatinPunctuationPreservesLineBoxAndFallbackScriptsUseHostMetrics() {
    let raw = Size(width: 150, height: 28)
    for text in ["Hgj · Café — ‘Tea’ … 20–25°", "Zoë • René", "Résumé"] {
      let request = TextMeasureRequest(text: text, font: .system(size: 20, weight: .semibold))
      XCTAssertEqual(request.desktopLineBox(for: raw), Size(width: raw.width, height: 24))
    }
    for text in ["日本語 · English", "مرحبا", "한글", "🌐", "A\u{0301}", "one\ntwo", "a\tb"] {
      XCTAssertFalse(TextMeasureRequest.usesDesktopMetrics(text))
      XCTAssertEqual(TextMeasureRequest(text: text).desktopLineBox(for: raw), raw)
    }
  }
}

extension DesktopControlTests {
  func testTranslucentDesktopFillKeepsAlphaAndMatchesNativeBlending() {
    // The native display profile measurements are in scripts/gallery/blends.swift.
    for (rgb, opacity, shade, expected) in [
      (0x0088FF as UInt32, 0.85, 0.965, [62, 153, 254]),
      (0xFF8D28, 0.90, 0.965, [255, 152, 67]),
      (0x0091FF, 0.85, 0.17, [21, 130, 223]),
      (0xFF9230, 0.90, 0.17, [234, 136, 49]),
    ] {
      let paint = Color(hex: rgb, opacity: opacity)
      let source = paint.desktopFill(over: Color(white: shade))
      XCTAssertEqual(source.opacity, opacity)
      for (component, value) in zip([source.red, source.green, source.blue], expected) {
        let blended = component * opacity + shade * (1 - opacity)
        XCTAssertEqual(blended * 255, Double(value), accuracy: 1)
      }
      XCTAssertEqual(paint.desktopFill(over: .clear), paint)
    }
    for color in [Color.white.opacity(0.3), Color.black.opacity(0.8), .clear, Color(hex: 0x123456)] {
      XCTAssertEqual(color.desktopFill(over: .white), color)
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopSpacerReservesWidthBeforeWrappingSibling() async throws {
    final class WrappingMeasurer: LeafMeasurer {
      func measureText(_ request: TextMeasureRequest) -> Size {
        if request.text == "Mode" { return Size(width: 30, height: 16) }
        let wraps = (request.maxWidth ?? .infinity) < 200
        return Size(width: wraps ? 148 : 200, height: wraps ? 32 : 16)
      }
      func measureControl(_ request: ControlMeasureRequest) -> Size { .zero }
      func invalidateCaches() {}
    }
    for width in [360.0, 361, 362, 363, 364, 365, 366] {
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.leafMeasurer = WrappingMeasurer()
      let root = HStack(spacing: 10) {
        Color.blue.frame(width: 34, height: 34)
        VStack(alignment: .leading, spacing: 2) {
          Text("Mode")
          Text("Two lines at narrow widths")
        }
        Spacer()
        Toggle("Mode", isOn: .constant(true)).toggleStyle(.switch).fixedSize()
      }
      let renderer = NativeRenderer(backend: backend, root: AnyView(root))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: width, height: 160))
      renderer.mount()
      let text = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text.hasPrefix("Two lines") })
      let rect = try frame(text.key, backend)
      // 34 + 3 × 10 + 8 + (30 + 8 + 54) leaves 200 points at 364.
      XCTAssertEqual(rect.height, width < 364 ? 32 : 16, "proposal \(width) rect \(rect)")
    }
  }
}

extension DesktopControlTests {
  func testExtraSpacingOnlyBetweenLines() {
    // scripts/gallery/lineSpacing.swift, including a single line.
    for (point, line) in [(11, 14), (12, 15), (13, 16), (14, 17), (15, 19), (16, 19), (20, 24)] {
      for words in 1...3 {
        for extra in [0, 2, 5] {
          let sample = Array(repeating: "Morning", count: words).joined(separator: " ")
          let request = TextMeasureRequest(
            text: sample, font: .system(size: CGFloat(point)), maxWidth: Double(point * 5),
            lineSpacing: Double(extra))
          let ideal = Size(width: 50, height: Double(words * line))
          let expected = Size(width: 50, height: Double(words * line + (words - 1) * extra))
          XCTAssertEqual(request.spacedDesktopLineBox(for: ideal), expected)
          XCTAssertNil(request.spacedDesktopLineBox(for: Size(width: 50, height: ideal.height + 2)))
        }
      }
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testDesktopCheckboxRowMetricsAndSingleActivation() async throws {
    let sizes: [(ControlSize, Double, Double, Double)] = [
      (.mini, 12, 1, 12), (.small, 14, 4, 14.12476), (.regular, 16, 5, 16.42017),
      (.large, 18, 5, 18), (.extraLarge, 18, 5, 18),
    ]
    for (size, side, gap, rowHeight) in sizes {
      for initiallyOn in [false, true] {
        var writes: [Bool] = []
        let binding = Binding(get: { writes.last ?? initiallyOn }, set: { writes.append($0) })
        let (renderer, backend) = mount(VStack(spacing: 20) {
          Toggle("Search", isOn: binding).toggleStyle(.checkbox)
          Toggle("Hidden", isOn: binding).toggleStyle(.checkbox).labelsHidden()
          Toggle("Disabled", isOn: binding).toggleStyle(.checkbox).disabled(true)
        }.controlSize(size))
        defer { renderer.unmount() }
        let buttons = backend.liveNodes.filter { $0.value.kind == .button }
        XCTAssertEqual(buttons.count, 3)
        func button(_ name: String) throws -> Rect {
          try frame(XCTUnwrap(buttons.first { $0.value.props.accessibilityLabel == name }).key, backend)
        }
        let row = try button("Search")
        let hidden = try button("Hidden")
        let disabled = try button("Disabled")
        XCTAssertEqual(hidden.width, side, accuracy: 0.01)
        XCTAssertEqual(hidden.height, side, accuracy: 0.01)
        let text = try frame(XCTUnwrap(backend.liveNodes.first {
          $0.value.kind == .text && $0.value.props.text == "Search"
        }).key, backend)
        XCTAssertEqual(row.height, rowHeight, accuracy: 0.01, "\(size)")
        XCTAssertEqual(text.minX - row.minX, side + gap, accuracy: 0.01)
        XCTAssertEqual(row.maxX, text.maxX, accuracy: 0.01)
        let xPositions = [row.minX + side / 2, row.minX + side + gap / 2, text.minX + text.width / 2]
        for (index, x) in xPositions.enumerated() {
          let t = Double(index + 1)
          let point = Point(x: x, y: row.minY + row.height / 2)
          renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: t))
          XCTAssertEqual(writes.count, index)
          renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: t + 0.1))
          XCTAssertEqual(writes.count, index + 1)
        }
        let point = Point(x: disabled.maxX - 2, y: disabled.minY + disabled.height / 2)
        renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: 5))
        renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: 5.1))
        XCTAssertEqual(writes, [!initiallyOn, initiallyOn, !initiallyOn])
      }
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testDisabledCheckboxNeverUsesSelectionTint() async throws {
    for scheme in [ColorScheme.light, .dark] {
      for disabled in [false, true] {
        let backend = FakeNativeBackend()
        backend.environment.configureDesktopControls()
        backend.environment.colorScheme = scheme
        backend.leafMeasurer = DeterministicLeafMeasurer()
        let view = Toggle("Search", isOn: .constant(true))
          .toggleStyle(.checkbox).tint(.orange).disabled(disabled)
        let renderer = NativeRenderer(backend: backend, root: AnyView(view))
        defer { renderer.unmount() }
        renderer.resize(to: Size(width: 220, height: 100))
        renderer.mount()
        let env = backend.environment
        let fills = backend.liveNodes.values.compactMap { $0.props.background?.resolve(in: env) }
        XCTAssertEqual(fills.contains(Color.orange.resolve(in: env)), !disabled, "\(fills)")
        XCTAssertEqual(fills.contains(env.inactiveSelection.resolve(in: env)), disabled)
      }
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testCheckboxPressFeedbackPrecedesSingleWriteOnRelease() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.environment.colorScheme = scheme
      backend.leafMeasurer = DeterministicLeafMeasurer()
      var writes: [Bool] = []
      let binding = Binding(get: { false }, set: { writes.append($0) })
      let view = Toggle("Search", isOn: binding).toggleStyle(.checkbox)
      let renderer = NativeRenderer(backend: backend, root: AnyView(view))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 220, height: 100))
      renderer.mount()
      let row = try frame(XCTUnwrap(backend.liveNodes.first { $0.value.kind == .button }).key, backend)
      let point = Point(x: row.maxX - 2, y: row.minY + row.height / 2)
      func checkFill(_ pressed: Bool) {
        let expected = Color { appearance in
          appearance == .dark ? (1, 1, 1, pressed ? 0.19 : 0.10) : (0, 0, 0, pressed ? 0.187 : 0.098)
        }
        let env = backend.environment
        let fills = backend.liveNodes.values.compactMap { $0.props.background?.resolve(in: env) }
        XCTAssertTrue(fills.contains(expected.resolve(in: env)), "\(fills)")
      }
      checkFill(false)
      renderer.dispatchPointer(PointerEvent(kind: .move, location: point, timestamp: 1))
      renderer.renderIfNeeded()
      checkFill(false)
      renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: 2))
      renderer.renderIfNeeded()
      checkFill(true)
      XCTAssertTrue(writes.isEmpty)
      renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: 3))
      renderer.renderIfNeeded()
      checkFill(false)
      XCTAssertEqual(writes, [true])
    }
  }
}

extension DesktopControlTests {
  func testFallbackLineNeedsMatchingHostMeasurement() {
    let raw = Size(width: 157, height: 22)
    for sample in ["山川", "Hgj かきくけこ", "Hgj 안녕하세요", "Hgj 🚀", "Hgj مرحبا", "Hgj नमस्ते"] {
      var request = TextMeasureRequest(text: sample, font: .system(size: 14))
      let ideal = Size(width: raw.width, height: 17)
      XCTAssertEqual(request.fallbackLineBox(for: raw, single: raw), ideal)
      request.maxWidth = raw.width
      XCTAssertEqual(request.fallbackLineBox(for: raw, single: raw), ideal)
      request.maxWidth = 90
      XCTAssertNil(request.fallbackLineBox(for: raw, single: raw))
      request.lineLimit = 1
      let clipped = Size(width: 90, height: 22)
      XCTAssertEqual(request.fallbackLineBox(for: clipped, single: raw), Size(width: 90, height: 17))
      XCTAssertNil(request.fallbackLineBox(for: Size(width: 90, height: 44), single: raw))
    }
    for text in ["", "Winter rain", "山\n川", "山\t川", "山\u{2028}川"] {
      XCTAssertNil(TextMeasureRequest(text: text).fallbackLineHeight)
    }
    XCTAssertNil(TextMeasureRequest(text: "春", font: .custom("Example", size: 14)).fallbackLineHeight)
  }
}

extension DesktopControlTests {
  func testSystemFontFittingReservesInkAndRespectsRepeatedProposals() {
    let face = Font.body
    let adjusted = TextMeasureRequest.fittedSystemFont(face, removablePadding: 2) { font in
      font == face ? 487 : 484
    }
    XCTAssertEqual(adjusted.font, face)
    XCTAssertEqual(adjusted.trim, 1)
    XCTAssertEqual(adjusted.width(53, limit: nil), 52)
    XCTAssertEqual(adjusted.width(52, limit: 52), 52)
    XCTAssertEqual(adjusted.width(42, limit: 42), 42)
    XCTAssertEqual(adjusted.width(0, limit: 36), 0)
    let limit = TextMeasureRequest.fittedSystemFont(face, removablePadding: 2) { _ in 508 }
    XCTAssertEqual(limit.trim, 2)
    XCTAssertEqual(limit.font, face)
    XCTAssertEqual(TextMeasureRequest.fittedSystemFont(face, removablePadding: 2) { _ in 470 }.trim, 0)
  }
}

extension DesktopControlTests {
  @MainActor
  func testSegmentActivationKeepsSelectionAndRestoresTint() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var writes = 0
      let selected = Binding(get: { 1 }, set: { _ in writes += 1 })
      let view = Picker("Sort", selection: selected) {
        Text("Name").tag(0)
        Text("Date").tag(1)
      }.labelsHidden().pickerStyle(.segmented).tint(.orange)
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.environment.colorScheme = scheme
      backend.leafMeasurer = DeterministicLeafMeasurer()
      let renderer = NativeRenderer(backend: backend, root: AnyView(view))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 240, height: 100))
      renderer.mount()
      let bounds = backend.nodeFrames
      for active in [true, false, true] {
        backend.environment.desktopWindowActive = active
        renderer.setNeedsRender()
        renderer.renderIfNeeded()
        let env = backend.environment
        let expected: Color = active ? .orange : (scheme == .dark ? Color.white : .black).opacity(0.123)
        let fills = backend.liveNodes.values.compactMap { $0.props.background?.resolve(in: env) }
        XCTAssertTrue(fills.contains(expected.resolve(in: env)), "\(fills)")
        let title = try XCTUnwrap(backend.liveNodes.values.first {
          $0.kind == .text && $0.props.text == "Date"
        })
        let ink: Color = active ? .white : .primary
        XCTAssertEqual(title.props.foreground?.resolve(in: env), ink.resolve(in: env))
        XCTAssertEqual(bounds, backend.nodeFrames)
        XCTAssertEqual(writes, 0)
      }
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testCheckedPressRetainsTheMarkUntilMouseUp() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.environment.colorScheme = scheme
      backend.leafMeasurer = DeterministicLeafMeasurer()
      var writes: [Bool] = []
      let binding = Binding(get: { true }, set: { writes.append($0) })
      let view = Toggle("Highlights", isOn: binding).toggleStyle(.checkbox)
      let renderer = NativeRenderer(backend: backend, root: AnyView(view))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 220, height: 100))
      renderer.mount()
      let row = try frame(XCTUnwrap(backend.liveNodes.first { $0.value.kind == .button }).key, backend)
      let point = Point(x: row.minX + row.height / 2, y: row.minY + row.height / 2)
      let env = backend.environment
      let before = backend.liveNodes.values.compactMap { $0.props.background?.resolve(in: env) }
      let marks = backend.liveNodes.filter { $0.value.kind == .path }
      XCTAssertEqual(marks.count, 1)
      renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: 1))
      renderer.renderIfNeeded()
      let pressed = backend.liveNodes.values.compactMap { $0.props.background?.resolve(in: env) }
      XCTAssertTrue(pressed.contains(Color(hex: scheme == .dark ? 0x338AFF : 0x036CE1).resolve(in: env)))
      XCTAssertEqual(backend.liveNodes.filter { $0.value.kind == .path }.keys, marks.keys)
      XCTAssertTrue(writes.isEmpty)
      renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: 2))
      renderer.renderIfNeeded()
      XCTAssertEqual(writes, [false])
      XCTAssertEqual(Set(backend.liveNodes.values.compactMap { $0.props.background?.resolve(in: env) }), Set(before))
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testSwitchPressExpandsThumbWithoutChangingTrackOrBinding() async throws {
    let cases: [(ControlSize, Double, Double, Double, Double, Double, Double, Double, Double, Double, Double)] = [
      (.mini, 36, 16, 22, 12, 12, 34, 22, 6, -4, -3),
      (.small, 44, 20, 26, 16, 16, 42, 28, 8, -6, -4),
      (.regular, 54, 24, 32, 20, 20, 52, 34, 10, -8, -5),
      (.large, 54, 24, 32, 20, 20, 52, 34, 10, -8, -5),
      (.extraLarge, 54, 24, 32, 20, 20, 52, 34, 10, -8, -5),
    ]
    for (size, trackW, trackH, thumbW, thumbH, onX, heldW, heldH, heldOnX, heldOffX, heldY) in cases {
      for initial in [false, true] {
        var writes: [Bool] = []
        let value = Binding(get: { initial }, set: { writes.append($0) })
        let (renderer, backend) = mount(Toggle("Option", isOn: value)
          .toggleStyle(.switch).labelsHidden().controlSize(size))
        defer { renderer.unmount() }
        let id = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .button }?.key)
        let track = try frame(id, backend)
        XCTAssertEqual(track.width, trackW)
        XCTAssertEqual(track.height, trackH)
        let center = Point(x: track.minX + trackW / 2, y: track.minY + trackH / 2)
        let thumb = try XCTUnwrap(backend.nodeFrames.first {
          $0.value.width == thumbW && $0.value.height == thumbH
        })
        let origin = try frame(thumb.key, backend)
        XCTAssertEqual(origin.minX - track.minX, initial ? onX : 2, accuracy: 0.01)
        renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 1))
        renderer.renderIfNeeded()
        XCTAssertTrue(writes.isEmpty)
        XCTAssertEqual(try frame(id, backend), track)
        let held = try XCTUnwrap(backend.nodeFrames.first {
          $0.value.width == heldW && $0.value.height == heldH
        })
        let expanded = try frame(held.key, backend)
        XCTAssertEqual(expanded.minX - track.minX, initial ? heldOnX : heldOffX, accuracy: 0.01)
        XCTAssertEqual(expanded.minY - track.minY, heldY, accuracy: 0.01)
        renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 2))
        renderer.renderIfNeeded()
        XCTAssertEqual(writes, [!initial])
        XCTAssertFalse(backend.nodeFrames.values.contains { $0.width == heldW && $0.height == heldH })
      }
    }
  }
}

extension DesktopControlTests {
  @MainActor
  func testHiddenLabelCheckboxAtRootHasNoWindowSizedHitArea() async throws {
    var writes: [Bool] = []
    let binding = Binding(get: { false }, set: { writes.append($0) })
    let (renderer, backend) = mount(Toggle("Automatic", isOn: binding)
      .toggleStyle(.checkbox).labelsHidden())
    defer { renderer.unmount() }
    let id = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .button }?.key)
    let bounds = try frame(id, backend)
    XCTAssertEqual(bounds.width, 16)
    XCTAssertEqual(bounds.height, 16)
    let outside = Point(x: bounds.maxX + 5, y: bounds.minY + 8)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: outside, timestamp: 1))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: outside, timestamp: 1.1))
    XCTAssertTrue(writes.isEmpty)
    let inside = Point(x: bounds.maxX - 5, y: bounds.minY + 8)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: inside, timestamp: 2))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: inside, timestamp: 2.1))
    XCTAssertEqual(writes, [true])
  }
}

extension DesktopControlTests {
  @MainActor
  func testSplitTrailingBorderSharesOnlyFullWidthMargins() async throws {
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let split = NavigationSplitView {
      Text("Side")
    } detail: {
      VStack(alignment: .leading) {
        HStack { Spacer(); Text("Header") }.padding(.horizontal, 21).padding(.vertical, 4)
        HStack { Spacer(); Text("Flush") }
        HStack { Spacer(); Text("Narrow") }.padding(.trailing, 17).frame(width: 160)
        HStack { Spacer(); Text("Nested") }.padding(.horizontal, 9).padding(.trailing, 15)
        HStack { Spacer(); Text("Small") }.padding(.trailing, 2)
        ScrollView(.vertical) {
          HStack { Spacer(); Text("Scrolled") }.padding(18).frame(maxWidth: .infinity)
        }
      }
    }
    let renderer = NativeRenderer(backend: backend, root: AnyView(split))
    defer { renderer.unmount() }
    renderer.mount()
    for (width, border) in [(950.0, 5.0), (810.0, 0.0), (850.0, 3.0)] {
      backend.environment.desktopFrameInsets = EdgeInsets(top: 48, leading: 0, bottom: 0, trailing: border)
      renderer.resize(to: Size(width: width - border, height: 620))
      renderer.setNeedsRender()
      renderer.renderIfNeeded()
      func right(_ name: String) throws -> Double {
        let node = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == name }?.key)
        return try frame(node, backend).maxX
      }
      XCTAssertEqual(try right("Header"), width - 21, accuracy: 0.01)
      XCTAssertEqual(try right("Flush"), width - border, accuracy: 0.01)
      XCTAssertEqual(try right("Narrow"), 290 + 160 - 17, accuracy: 0.01)
      XCTAssertEqual(try right("Nested"), width - 24, accuracy: 0.01)
      XCTAssertEqual(try right("Small"), width - max(border, 2), accuracy: 0.01)
      XCTAssertEqual(try right("Scrolled"), width - 18, accuracy: 0.01)
    }
  }
}

extension DesktopControlTests {
  func testMixedParagraphUsesOnlySimpleHanAndLatinOnTheWidestLine() throws {
    typealias Fit = TextMeasureRequest.DesktopTextAdvances
    let face = Font.system(size: 13)
    let text = "Hello 世界\r\n字体 ABC 中文\r\nTail"
    let line = try XCTUnwrap(Fit.mixedParagraphAdvance(text, face: face))
    XCTAssertEqual(line.count, 9)
    XCTAssertEqual(line.width, 85.25, accuracy: 0.1)
    for other in ["中文\nAB", "字 A", "字A\nWWWWWW", "字A\ne\u{301}", "字A\n👩‍💻", "字A\tB\nC"] {
      XCTAssertNil(Fit.mixedParagraphAdvance(other, face: face))
    }
    XCTAssertNil(Fit.mixedParagraphAdvance(text, face: .custom("Other", size: 13)))
    XCTAssertNil(Fit.mixedParagraphAdvance(text, face: .system(size: 13, weight: .bold)))
  }

  func testHardBreakAdvancesUseTheWidestLineAndRespectFontDesign() throws {
    typealias Fit = TextMeasureRequest.DesktopTextAdvances
    let mono = Font.system(size: 13, design: .monospaced)
    let sample = "iiiiiiiiii\r\nWWWWW"
    let fixed = try XCTUnwrap(Fit.widestLine(sample, face: mono))
    XCTAssertEqual(fixed.count, 10)
    XCTAssertEqual(fixed.width, 80.36, accuracy: 0.02)
    let body = Font.system(size: 13)
    XCTAssertEqual(Fit.widestLine(sample, face: body)?.count, 5)
    for text in ["", "word", "中文\nAB", "e\u{301}\nAB", "\n", String(repeating: "a\n", count: 130)] {
      XCTAssertNil(Fit.widestLine(text, face: body))
    }
    XCTAssertNil(Fit.widestLine(sample, face: .custom("Other", size: 13)))
    XCTAssertNil(Fit.widestLine(sample, face: .system(size: 13, weight: .bold)))
  }

  func testAdvanceCalibrationSkipsFallbackAndNonStandardLabels() throws {
    typealias Fit = TextMeasureRequest.DesktopTextAdvances
    let body = Font.body
    for sample in ["", "A", "明朝", "Hi\nAgain", "e\u{301}", String(repeating: "x", count: 50)] {
      XCTAssertFalse(Fit.supports(sample, face: body))
    }
    for face in [Font.custom("Other", size: 12), .system(size: 12.5), .system(size: 17)] {
      XCTAssertNil(Fit(face: face) { _ in XCTFail(); return nil })
    }
    XCTAssertNil(Fit(face: body) { _ in .nan })
    let fit = try XCTUnwrap(Fit(face: body) { Double($0.count) * 6 })
    XCTAssertNil(fit.spacing("😀", face: body, advance: 5, measured: 10))
    XCTAssertNil(fit.spacing("Sample", face: body, advance: .infinity, measured: 10))
    let tight = try XCTUnwrap(fit.spacing("Sample", face: body, advance: 25, measured: 70))
    XCTAssertEqual(tight.tracking, -0.52, accuracy: 0.001)
    XCTAssertEqual(tight.trim, 2)
    let loose = try XCTUnwrap(fit.spacing("Sample", face: body, advance: 55, measured: 20))
    XCTAssertEqual(loose.tracking, 0.52, accuracy: 0.001)
    XCTAssertEqual(loose.trim, 0)
  }
}

extension DesktopControlTests {
  @MainActor
  func testPressedSwitchTracksAppearanceDuringHold() async throws {
    let (renderer, backend) = mount(Toggle("Setting", isOn: .constant(false)).toggleStyle(.switch))
    defer { renderer.unmount() }
    let id = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .button }?.key)
    let track = try frame(id, backend)
    let point = Point(x: track.minX + 18, y: track.minY + 12)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: 1))
    for scheme in [ColorScheme.light, .dark, .light] {
      backend.environment.colorScheme = scheme
      renderer.setNeedsRender()
      renderer.renderIfNeeded()
      let ink = scheme == .dark ? Color.black.opacity(0.46) : Color.white.opacity(0.31)
      let colors = backend.liveNodes.values.compactMap { $0.props.background?.resolve(in: backend.environment) }
      XCTAssertTrue(colors.contains(ink.resolve(in: backend.environment)))
      XCTAssertEqual(try frame(id, backend), track)
    }
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: 2))
  }
}

extension DesktopControlTests {
  @MainActor
  func testSplitScrollMarginAcrossConditionalContent() async throws {
    @ViewBuilder func rows(_ index: Int) -> some View {
      switch index {
      case 0: Text("Standalone")
      case 1: HStack { Spacer(); Text("One") }
      default:
        VStack {
          HStack { Spacer(); Text("Two") }.padding(9)
            .frame(maxWidth: .infinity)
            .background(Color.blue)
        }
      }
    }
    for index in [1, 2] {
      let backend = FakeNativeBackend()
      backend.environment.configureDesktopControls()
      backend.environment.usesNativeScroll = true
      backend.environment.desktopFrameInsets = EdgeInsets(top: 51, leading: 5, bottom: 5, trailing: 5)
      backend.leafMeasurer = DeterministicLeafMeasurer()
      let split = NavigationSplitView {
        Text("Side")
      } detail: {
        ScrollView(.vertical) {
          rows(index).padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      let renderer = NativeRenderer(backend: backend, root: AnyView(split))
      defer { renderer.unmount() }
      renderer.resize(to: Size(width: 850, height: 620))
      renderer.mount()
      let text = index == 1 ? "One" : "Two"
      let node = try XCTUnwrap(backend.liveNodes.first { $0.value.props.text == text }?.key)
      let margin = index == 1 ? 20.0 : 29.0
      XCTAssertEqual(try frame(node, backend).maxX + 5, 860 - margin, accuracy: 0.01)
    }
  }
}

extension DesktopControlTests {
  func testParagraphAdvancesUseIndependentSamplesAndPreserveClippingSpace() throws {
    typealias Fit = TextMeasureRequest.DesktopTextAdvances
    let text = "A broad avenue led to the river and the market beyond."
    XCTAssertFalse(Fit.supports(text, face: .body))
    XCTAssertTrue(Fit.supports(text, face: .body, paragraph: true))
    XCTAssertFalse(Fit.supports(text, face: .system(size: 13, weight: .bold), paragraph: true))
    XCTAssertFalse(Fit.supports(String(repeating: text, count: 8), face: .body, paragraph: true))
    var samples: [String] = []
    let fit = try XCTUnwrap(Fit(face: .body, paragraph: true) { sample in
      samples.append(sample)
      return Double(sample.count) * 6
    })
    XCTAssertTrue(samples.suffix(2).elementsEqual(TextMeasureRequest.paragraphSamples))
    let natural = try XCTUnwrap(fit.idealWidth(text, face: .body, advance: 320))
    let spacing = try XCTUnwrap(fit.spacing(text, face: .body, advance: 320, measured: natural + 2))
    XCTAssertEqual(spacing.trim, 0)
    XCTAssertLessThan(spacing.tracking, 0)
  }
}

extension DesktopControlTests {
  func testMediumWeightUsesDistinctFaceAndPreservesNominalWidthTarget() {
    let medium = Font.system(size: 13, weight: .medium)
    func fit(_ regular: Double, _ large: Double, _ heavier: Double) -> Font {
      TextMeasureRequest.fittedSystemFont(medium, removablePadding: 2) { font in
        switch font.weight {
        case .medium: return font.size == 13 ? 480 : 3840
        case .regular: return font.size == 13 ? regular : large
        case .semibold: return heavier - 40 * (13 - Double(font.size))
        default: XCTFail(); return nil
        }
      }.font
    }
    XCTAssertEqual(fit(480, 3840, 516), .system(size: 12.5, weight: .semibold))
    XCTAssertEqual(fit(479, 3840, 516), medium)
    XCTAssertEqual(fit(480, 3839, 516), medium)
    XCTAssertEqual(fit(480, 3840, .nan), medium)
    XCTAssertEqual(fit(480, 3840, 480), medium)
    XCTAssertTrue(TextMeasureRequest.DesktopTextAdvances.supports("Winter", face: medium))
    XCTAssertFalse(TextMeasureRequest.DesktopTextAdvances.supports(
      "Winter", face: .custom("Elsewhere", size: 13).weight(.medium)))
  }
}

extension DesktopControlTests {
  @MainActor
  func testSidebarInkFollowsWindowWithoutOverridingRowStyles() async throws {
    let (renderer, backend) = mount(
      List(selection: Binding<Int?>.constant(1)) {
        Section("Places") {
          Text("Home").tag(1)
          Text("Recent").tag(2)
          Text("Tinted").foregroundStyle(Color(hex: 0xA55A24)).tag(3)
          VStack { Text("Nested") }.foregroundStyle(Color(hex: 0x345678)).tag(4)
        }
      }
      .listStyle(.sidebar)
    )
    defer { renderer.unmount() }
    func color(_ text: String) throws -> Color {
      let node = try XCTUnwrap(backend.liveNodes.values.first { $0.kind == .text && $0.props.text == text })
      return try XCTUnwrap(node.props.foreground)
    }
    let bounds = backend.nodeFrames
    for scheme in [ColorScheme.light, .dark] {
      for active in [true, false, true] {
        backend.environment.colorScheme = scheme
        backend.environment.desktopWindowActive = active
        renderer.setNeedsRender()
        renderer.renderIfNeeded()
        let white = scheme == .dark ? 1.0 : 0.0
        let opacity = active ? 1 : (scheme == .dark ? 0.36 : 0.42)
        XCTAssertEqual(try color("Home"), Color(white: white, opacity: opacity))
        XCTAssertEqual(try color("Recent"), Color(white: white, opacity: opacity))
        XCTAssertEqual(try color("Tinted"), Color(hex: 0xA55A24))
        XCTAssertEqual(try color("Nested"), Color(hex: 0x345678))
        let header = scheme == .dark ? 0.24 : (active ? 0.325 : 0.315)
        XCTAssertEqual(try color("Places"), Color(white: white, opacity: header))
        XCTAssertEqual(bounds, backend.nodeFrames)
      }
    }
  }

  @MainActor
  func testHStackMeasuresFlexibleWrappingChildAtAllocatedWidth() async throws {
    let source =
      "Every colour, length and face is a token. A component reads the variable; it never invents a value."
    let translation =
      "Every token is shared across desktop and mobile platforms, so layout and typography stay aligned across screens."
    let row = HStack(alignment: .top, spacing: 0) {
      Button(action: {}) {
        VStack(alignment: .leading, spacing: 0) {
          Text("Gemma 3")
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
          Spacer().frame(height: 7)
          Text(source)
            .font(.system(size: 13))
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
          Spacer().frame(height: 7)
          Text(translation)
            .font(.system(size: 16))
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
      }
      .buttonStyle(.plain)
    }
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .topLeading)

    let (renderer, backend) = mount(row, size: Size(width: 420, height: 400))
    defer { renderer.unmount() }

    let headerID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Gemma 3" }?.key)
    let sourceID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == source }?.key)
    let translationID = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == translation }?.key)

    let headerFrame = try frame(headerID, backend)
    let sourceFrame = try frame(sourceID, backend)
    let translationFrame = try frame(translationID, backend)

    XCTAssertEqual(headerFrame.minY, 15, accuracy: 0.5)
    XCTAssertEqual(sourceFrame.minY, headerFrame.maxY + 7, accuracy: 0.5)
    XCTAssertEqual(translationFrame.minY, sourceFrame.maxY + 7, accuracy: 0.5)
    XCTAssertGreaterThan(sourceFrame.height, 20)
    XCTAssertGreaterThan(translationFrame.height, 30)
  }
}

extension DesktopControlTests {
  @MainActor
  func testStandaloneLabeledContentKeepsItsIntrinsicGapOutsideForms() async throws {
    for width in [150.0, 300.0] {
      let (renderer, backend) = mount(
        VStack {
          LabeledContent("Format", value: "PNG").frame(maxWidth: .infinity)
          LabeledContent("Quality", value: "High").environment(\.inGroupedForm, true)
          LabeledContent("Hidden", value: "Visible").labelsHidden()
        },
        size: Size(width: width, height: 160)
      )
      defer { renderer.unmount() }
      func textFrame(_ name: String) throws -> Rect {
        try frame(XCTUnwrap(backend.liveNodes.first { $0.value.props.text == name }?.key), backend)
      }
      let label = try textFrame("Format")
      let value = try textFrame("PNG")
      XCTAssertEqual(value.minX - label.maxX, 8, accuracy: 0.01)
      XCTAssertEqual(label.minX + value.maxX, width, accuracy: 0.01)
      XCTAssertGreaterThan(try textFrame("High").minX - textFrame("Quality").maxX, 8)
      XCTAssertFalse(backend.liveNodes.values.contains { $0.props.text == "Hidden" })
      XCTAssertNotNil(try textFrame("Visible"))
    }
  }
}

extension DesktopControlTests {
  func testDesktopSeparatorsUseScalarAdvancesAndPreserveFallback() throws {
    typealias Fit = TextMeasureRequest.DesktopTextAdvances
    let face = Font.system(size: 12)
    let fit = try XCTUnwrap(Fit(face: face) { Double($0.count) * 6 })
    func width(_ text: String, hostDot: Double?) -> Double? {
      fit.separatedLabelWidth(text, face: face, advance: 80) { _ in hostDot }
    }
    // Increasing each native separator advance by 1 pt must subtract 2 pt,
    // independent of how many UTF-8 bytes each separator occupies.
    let line = "Red · Blue • Gold"
    XCTAssertEqual(try XCTUnwrap(width(line, hostDot: 3)) - XCTUnwrap(width(line, hostDot: 4)), 2,
      accuracy: 0.001)
    XCTAssertNil(width(line, hostDot: nil))
    XCTAssertNil(width(line, hostDot: .nan))
    for unsupported in ["Plain", "A · 世界", "A • 🌍", "A · e\u{301}", "A · B\nC", "··"] {
      XCTAssertNil(width(unsupported, hostDot: 3))
    }
    XCTAssertFalse(Fit.supportsSeparatedLabel(line, face: .custom("Example", size: 12)))
  }
}
