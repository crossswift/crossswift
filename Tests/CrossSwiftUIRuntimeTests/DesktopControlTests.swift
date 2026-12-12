import XCTest
@testable import CrossSwiftUIRuntime

final class DesktopControlTests: XCTestCase {
  @MainActor
  private func mount(_ view: some View) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: Size(width: 360, height: 320))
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
      var body: some View {
        let captured = version
        VStack {
          Button("Refresh") { version += 1 }
          Button("Save", role: version >= 2 ? .destructive : nil) { record(captured) }
            .controlSize(version >= 3 ? .mini : .regular)
            .disabled(version >= 4)
        }
      }
    }
    var values: [Int] = []
    let (renderer, backend) = mount(Actions { values.append($0) })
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
    XCTAssertNotEqual(hovered, resting)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: center, timestamp: 1.1))
    renderer.renderIfNeeded()
    XCTAssertNotEqual(backend.liveNodes.mapValues { $0.props.background }, hovered)
    renderer.dispatchPointer(PointerEvent(kind: .up, location: center, timestamp: 1.2))
    renderer.dispatchPointer(PointerEvent(kind: .hoverExit, location: center, timestamp: 1.3))
    renderer.renderIfNeeded()
    XCTAssertEqual(backend.liveNodes.mapValues { $0.props.background }, resting)
    XCTAssertEqual(values, [0, 1, 1])

    renderer.dispatchTap(refresh)
    XCTAssertGreaterThan(backend.liveNodes[label]?.props.foreground?.red ?? 0, 0.7)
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
