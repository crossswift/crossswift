import XCTest
@testable import CrossSwiftUIRuntime

final class MobileSliderParityTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size = Size(width: 360, height: 360)
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func rootFrame(_ id: NativeNodeID, _ backend: FakeNativeBackend) throws -> Rect {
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
  private func descendants(
    of parentID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [(NativeNodeID, (kind: NativeNodeKind, props: NativeNodeProps))] {
    var result: [(NativeNodeID, (kind: NativeNodeKind, props: NativeNodeProps))] = []
    var stack = backend.childrenByParent[parentID] ?? []
    while let current = stack.popLast() {
      if let entry = backend.liveNodes[current] {
        result.append((current, entry))
        stack.append(contentsOf: backend.childrenByParent[current] ?? [])
      }
    }
    return result
  }

  private func assertColor(
    _ actual: Color?,
    matchesHex hex: UInt32,
    opacity expectedOpacity: Double = 1.0,
    in env: EnvironmentValues,
    accuracy: Double = 0.01,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let resolved = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    let expected = Color(hex: hex, opacity: expectedOpacity).resolve(in: env)
    XCTAssertEqual(Double(resolved.red), Double(expected.red), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(resolved.green), Double(expected.green), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(resolved.blue), Double(expected.blue), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(resolved.opacity), Double(expected.opacity), accuracy: accuracy, file: file, line: line)
  }

  @MainActor
  func testIOS27SliderWidthEndpointThumbAndActiveFillParity() async throws {
    let view = VStack(alignment: .leading, spacing: 12) {
      Slider(value: .constant(0.0), in: 0...1)
        .frame(width: 124)
      Slider(value: .constant(0.5), in: 0...1)
        .frame(width: 124)
      Slider(value: .constant(1.0), in: 0...1)
        .frame(width: 124)
      Slider(value: .constant(0.72), in: 0...1)
        .tint(.orange)
        .frame(width: 124)
      Slider(value: .constant(0.5), in: 0...1)
        .frame(width: 132)
    }

    let (renderer, backend) = mount(view, configure: { env in
      env.configureHostAppearance(
        default: .macOS27,
        processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
      )
      env.colorScheme = .light
    })
    defer { renderer.unmount() }

    XCTAssertNil(renderer.firstNodeID(of: .slider))

    // Never simulate Liquid Glass on any slider node.
    for node in backend.liveNodes.values {
      XCTAssertFalse(node.props.isGlassSurface)
    }

    let dragContainers = try backend.liveNodes
      .filter { $0.value.props.hasDragAction }
      .sorted { try rootFrame($0.key, backend).minY < rootFrame($1.key, backend).minY }
    XCTAssertEqual(dragContainers.count, 5)

    let expectedWidths: [Double] = [124, 124, 124, 124, 132]
    let expectedThumbX: [Double] = [
      0,
      (124 - 38) * 0.5,
      124 - 38,
      (124 - 38) * 0.72,
      (132 - 38) * 0.5
    ]
    let expectedFillWidths: [Double?] = [
      nil,
      (124 - 38) * 0.5 + 19,
      (124 - 38) + 19,
      (124 - 38) * 0.72 + 19,
      (132 - 38) * 0.5 + 19
    ]

    for index in 0..<5 {
      let sliderID = dragContainers[index].key
      let sliderRect = try rootFrame(sliderID, backend)
      let width = expectedWidths[index]
      XCTAssertEqual(sliderRect.width, width, accuracy: 0.01)
      XCTAssertEqual(sliderRect.height, 24, accuracy: 0.01)

      let subnodes = descendants(of: sliderID, in: backend)
      let shapes = subnodes.filter { $0.1.kind == .shape }

      // Track capsule fills the full allocated width (124pt / 132pt, never shrunk to 100pt).
      let trackShapes = try shapes.filter {
        let r = try rootFrame($0.0, backend)
        return abs(r.height - 6) < 0.01 && abs(r.width - width) < 0.01
      }
      XCTAssertEqual(trackShapes.count, 1)
      let trackRect = try rootFrame(trackShapes[0].0, backend)
      XCTAssertEqual(trackRect.minX, sliderRect.minX, accuracy: 0.01)
      XCTAssertEqual(trackRect.maxX, sliderRect.maxX, accuracy: 0.01)
      XCTAssertEqual(trackRect.minY, sliderRect.minY + 9, accuracy: 0.01)

      // Active fill capsule is omitted at 0% and stops cleanly at thumb center for > 0%.
      let fillShapes = try shapes.filter {
        let r = try rootFrame($0.0, backend)
        return abs(r.height - 6) < 0.01 && abs(r.width - width) > 0.5
      }
      if let expectedFill = expectedFillWidths[index] {
        XCTAssertEqual(fillShapes.count, 1)
        let fillRect = try rootFrame(fillShapes[0].0, backend)
        XCTAssertEqual(fillRect.minX, sliderRect.minX, accuracy: 0.01)
        XCTAssertEqual(fillRect.width, expectedFill, accuracy: 0.05)
        XCTAssertLessThanOrEqual(fillRect.maxX, sliderRect.maxX + 0.01)
      } else {
        XCTAssertTrue(fillShapes.isEmpty)
      }

      // Thumb pill stays strictly inside [sliderRect.minX, sliderRect.maxX] at zero, mid, and full.
      let thumbShape = try XCTUnwrap(shapes.first { id, _ in
        let r = try rootFrame(id, backend)
        return abs(r.width - 38) < 0.01 && abs(r.height - 24) < 0.01
      })
      let thumbRect = try rootFrame(thumbShape.0, backend)
      XCTAssertEqual(thumbRect.minX - sliderRect.minX, expectedThumbX[index], accuracy: 0.05)
      XCTAssertGreaterThanOrEqual(thumbRect.minX, sliderRect.minX - 0.01)
      XCTAssertLessThanOrEqual(thumbRect.maxX, sliderRect.maxX + 0.01)
      XCTAssertEqual(thumbShape.1.props.cornerRadius, 12, accuracy: 0.01)
      XCTAssertEqual(thumbShape.1.props.borderWidth, 0, accuracy: 0.01)
    }
  }

  @MainActor
  func testIOS27SliderShadowVisualExtentWithoutInflatingLayoutHeight() async throws {
    let view = VStack(alignment: .leading, spacing: 6) {
      Color.gray
        .frame(width: 124, height: 12)
      Slider(value: .constant(0.5), in: 0...1)
        .frame(width: 124)
      Slider(value: .constant(0.35), in: 0...1)
        .disabled(true)
        .frame(width: 124)
    }

    let (renderer, backend) = mount(view, configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .light
    })
    defer { renderer.unmount() }

    let headerShape = try XCTUnwrap(backend.liveNodes.first { id, node in
      guard node.kind == .shape, let r = backend.nodeFrames[id] else { return false }
      return abs(r.width - 124) < 0.01 && abs(r.height - 12) < 0.01
    })
    let headerRect = try rootFrame(headerShape.key, backend)

    let dragContainers = try backend.liveNodes
      .filter { $0.value.props.hasDragAction }
      .sorted { try rootFrame($0.key, backend).minY < rootFrame($1.key, backend).minY }
    XCTAssertEqual(dragContainers.count, 2)

    let enabledID = dragContainers[0].key
    let disabledID = dragContainers[1].key
    let enabledRect = try rootFrame(enabledID, backend)
    let disabledRect = try rootFrame(disabledID, backend)

    // Layout height stays 24pt (never inflated to ~54.67pt visual shadow height).
    XCTAssertEqual(enabledRect.height, 24, accuracy: 0.01)
    XCTAssertEqual(disabledRect.height, 24, accuracy: 0.01)
    XCTAssertEqual(enabledRect.minY - headerRect.minY, 18, accuracy: 0.01)
    XCTAssertEqual(disabledRect.minY - enabledRect.minY, 30, accuracy: 0.01)

    let enabledShadowNode = try XCTUnwrap(
      descendants(of: enabledID, in: backend).first { $0.1.props.shadowRadius > 0 }
    )
    let disabledShadowNode = try XCTUnwrap(
      descendants(of: disabledID, in: backend).first { $0.1.props.shadowRadius > 0 }
    )

    // Capsule shadow container stays unclipped so shadows can paint visually outside 24pt bounds
    // and past the 0%/100% edges without changing layout geometry.
    let enabledShadowRect = try rootFrame(enabledShadowNode.0, backend)
    XCTAssertEqual(enabledShadowRect.width, 38, accuracy: 0.01)
    XCTAssertEqual(enabledShadowRect.height, 24, accuracy: 0.01)
    XCTAssertEqual(enabledShadowNode.1.props.cornerRadius, 12, accuracy: 0.01)
    XCTAssertFalse(enabledShadowNode.1.props.clipped)
    XCTAssertFalse(enabledShadowNode.1.props.isGlassSurface)
    XCTAssertEqual(enabledShadowNode.1.props.shadowRadius, 7, accuracy: 0.01)
    XCTAssertEqual(enabledShadowNode.1.props.shadowOffsetY, 1.5, accuracy: 0.01)
    try assertColor(
      enabledShadowNode.1.props.shadowColor,
      matchesHex: 0x000000,
      opacity: 0.16,
      in: backend.environment
    )

    // Disabled thumb keeps a softer, slightly tighter shadow.
    XCTAssertEqual(disabledShadowNode.1.props.cornerRadius, 12, accuracy: 0.01)
    XCTAssertFalse(disabledShadowNode.1.props.clipped)
    XCTAssertLessThan(disabledShadowNode.1.props.shadowRadius, enabledShadowNode.1.props.shadowRadius)
    try assertColor(
      disabledShadowNode.1.props.shadowColor,
      matchesHex: 0x000000,
      opacity: 0.10,
      in: backend.environment
    )
  }

  @MainActor
  func testIOS27SliderLightAndDarkModeAndDisabledPalette() async throws {
    let customTint = Color(hex: 0x22AA88)
    let view = VStack(alignment: .leading, spacing: 10) {
      Slider(value: .constant(0.5), in: 0...1)
        .frame(width: 124)
      Slider(value: .constant(0.72), in: 0...1)
        .tint(.orange)
        .frame(width: 124)
      Slider(value: .constant(0.5), in: 0...1)
        .tint(customTint)
        .frame(width: 124)
      Slider(value: .constant(0.35), in: 0...1)
        .disabled(true)
        .frame(width: 124)
    }

    // Light mode palette
    let (lightRenderer, lightBackend) = mount(view, configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .light
    })
    defer { lightRenderer.unmount() }

    let lightSliders = try lightBackend.liveNodes
      .filter { $0.value.props.hasDragAction }
      .sorted { try rootFrame($0.key, lightBackend).minY < rootFrame($1.key, lightBackend).minY }
    XCTAssertEqual(lightSliders.count, 4)

    // Default blue enabled fill + track + opaque white thumb
    let lightDefaultShapes = descendants(of: lightSliders[0].key, in: lightBackend)
      .filter { $0.1.kind == .shape }
    let lightTrack = try XCTUnwrap(lightDefaultShapes.first {
      let r = try rootFrame($0.0, lightBackend)
      return abs(r.height - 6) < 0.01 && abs(r.width - 124) < 0.01
    })
    let lightFill = try XCTUnwrap(lightDefaultShapes.first {
      let r = try rootFrame($0.0, lightBackend)
      return abs(r.height - 6) < 0.01 && abs(r.width - 62) < 0.5
    })
    let lightThumb = try XCTUnwrap(lightDefaultShapes.first {
      let r = try rootFrame($0.0, lightBackend)
      return abs(r.width - 38) < 0.01 && abs(r.height - 24) < 0.01
    })
    try assertColor(lightTrack.1.props.background, matchesHex: 0x787880, opacity: 0.20, in: lightBackend.environment)
    try assertColor(lightFill.1.props.background, matchesHex: 0x0088FF, opacity: 1.0, in: lightBackend.environment)
    try assertColor(lightThumb.1.props.background, matchesHex: 0xFFFFFF, opacity: 1.0, in: lightBackend.environment)

    // Semantic orange tint and explicit custom RGB tint
    let lightOrangeFill = try XCTUnwrap(
      descendants(of: lightSliders[1].key, in: lightBackend).first {
        guard $0.1.kind == .shape else { return false }
        let r = try rootFrame($0.0, lightBackend)
        return abs(r.height - 6) < 0.01 && r.width < 120
      }
    )
    try assertColor(lightOrangeFill.1.props.background, matchesHex: 0xFF8D28, opacity: 1.0, in: lightBackend.environment)

    let lightCustomFill = try XCTUnwrap(
      descendants(of: lightSliders[2].key, in: lightBackend).first {
        guard $0.1.kind == .shape else { return false }
        let r = try rootFrame($0.0, lightBackend)
        return abs(r.height - 6) < 0.01 && r.width < 120
      }
    )
    try assertColor(lightCustomFill.1.props.background, matchesHex: 0x22AA88, opacity: 1.0, in: lightBackend.environment)

    // Disabled light slider does not dim whole subtree opacity; thumb stays opaque white while track/fill soften.
    XCTAssertEqual(lightSliders[3].value.props.opacity, 1.0, accuracy: 0.01)
    let lightDisabledShapes = descendants(of: lightSliders[3].key, in: lightBackend)
      .filter { $0.1.kind == .shape }
    let lightDisabledTrack = try XCTUnwrap(lightDisabledShapes.first {
      let r = try rootFrame($0.0, lightBackend)
      return abs(r.height - 6) < 0.01 && abs(r.width - 124) < 0.01
    })
    let lightDisabledFill = try XCTUnwrap(lightDisabledShapes.first {
      let r = try rootFrame($0.0, lightBackend)
      return abs(r.height - 6) < 0.01 && r.width < 120
    })
    let lightDisabledThumb = try XCTUnwrap(lightDisabledShapes.first {
      let r = try rootFrame($0.0, lightBackend)
      return abs(r.width - 38) < 0.01 && abs(r.height - 24) < 0.01
    })
    try assertColor(lightDisabledTrack.1.props.background, matchesHex: 0x787880, opacity: 0.12, in: lightBackend.environment)
    try assertColor(lightDisabledFill.1.props.background, matchesHex: 0x0088FF, opacity: 0.42, in: lightBackend.environment)
    try assertColor(lightDisabledThumb.1.props.background, matchesHex: 0xFFFFFF, opacity: 1.0, in: lightBackend.environment)

    // Dark mode palette
    let (darkRenderer, darkBackend) = mount(view, configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .dark
    })
    defer { darkRenderer.unmount() }

    let darkSliders = try darkBackend.liveNodes
      .filter { $0.value.props.hasDragAction }
      .sorted { try rootFrame($0.key, darkBackend).minY < rootFrame($1.key, darkBackend).minY }
    XCTAssertEqual(darkSliders.count, 4)

    let darkDefaultShapes = descendants(of: darkSliders[0].key, in: darkBackend)
      .filter { $0.1.kind == .shape }
    let darkTrack = try XCTUnwrap(darkDefaultShapes.first {
      let r = try rootFrame($0.0, darkBackend)
      return abs(r.height - 6) < 0.01 && abs(r.width - 124) < 0.01
    })
    let darkFill = try XCTUnwrap(darkDefaultShapes.first {
      let r = try rootFrame($0.0, darkBackend)
      return abs(r.height - 6) < 0.01 && abs(r.width - 62) < 0.5
    })
    let darkThumb = try XCTUnwrap(darkDefaultShapes.first {
      let r = try rootFrame($0.0, darkBackend)
      return abs(r.width - 38) < 0.01 && abs(r.height - 24) < 0.01
    })
    try assertColor(darkTrack.1.props.background, matchesHex: 0x787880, opacity: 0.36, in: darkBackend.environment)
    try assertColor(darkFill.1.props.background, matchesHex: 0x0091FF, opacity: 1.0, in: darkBackend.environment)
    try assertColor(darkThumb.1.props.background, matchesHex: 0xFFFFFF, opacity: 1.0, in: darkBackend.environment)

    let darkOrangeFill = try XCTUnwrap(
      descendants(of: darkSliders[1].key, in: darkBackend).first {
        guard $0.1.kind == .shape else { return false }
        let r = try rootFrame($0.0, darkBackend)
        return abs(r.height - 6) < 0.01 && r.width < 120
      }
    )
    try assertColor(darkOrangeFill.1.props.background, matchesHex: 0xFF9230, opacity: 1.0, in: darkBackend.environment)

    // Dark disabled thumb resolves to opaque #808080 without leaking track color through the pill.
    XCTAssertEqual(darkSliders[3].value.props.opacity, 1.0, accuracy: 0.01)
    let darkDisabledShapes = descendants(of: darkSliders[3].key, in: darkBackend)
      .filter { $0.1.kind == .shape }
    let darkDisabledTrack = try XCTUnwrap(darkDisabledShapes.first {
      let r = try rootFrame($0.0, darkBackend)
      return abs(r.height - 6) < 0.01 && abs(r.width - 124) < 0.01
    })
    let darkDisabledFill = try XCTUnwrap(darkDisabledShapes.first {
      let r = try rootFrame($0.0, darkBackend)
      return abs(r.height - 6) < 0.01 && r.width < 120
    })
    let darkDisabledThumb = try XCTUnwrap(darkDisabledShapes.first {
      let r = try rootFrame($0.0, darkBackend)
      return abs(r.width - 38) < 0.01 && abs(r.height - 24) < 0.01
    })
    try assertColor(darkDisabledTrack.1.props.background, matchesHex: 0x787880, opacity: 0.20, in: darkBackend.environment)
    try assertColor(darkDisabledFill.1.props.background, matchesHex: 0x0091FF, opacity: 0.45, in: darkBackend.environment)
    try assertColor(darkDisabledThumb.1.props.background, matchesHex: 0x808080, opacity: 1.0, in: darkBackend.environment)
  }

  @MainActor
  func testIOS27SliderSteppedSnappingHitTestLabelsAndDisabledGuards() async throws {
    var steppedValue = 60.0
    var editingEvents: [Bool] = []
    var disabledValue = 35.0
    var disabledEvents: [Bool] = []

    let view = VStack(alignment: .leading, spacing: 24) {
      Slider(
        value: Binding(get: { steppedValue }, set: { steppedValue = $0 }),
        in: 0...100,
        step: 20,
        label: { Text("Step Volume") },
        onEditingChanged: { editingEvents.append($0) }
      )
      .frame(width: 124)

      Slider(
        value: Binding(get: { disabledValue }, set: { disabledValue = $0 }),
        in: 0...100,
        step: 5,
        onEditingChanged: { disabledEvents.append($0) }
      )
      .disabled(true)
      .frame(width: 124)

      Slider(
        value: .constant(0.5),
        in: 0...1,
        label: { Text("Hidden Title") },
        minimumValueLabel: { Text("0") },
        maximumValueLabel: { Text("1") }
      )
      .frame(width: 124)
    }
    .padding(.top, 24)

    let (renderer, backend) = mount(view, configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .light
    })
    defer { renderer.unmount() }

    // iOS 27 hides the macOS title label column while preserving accessibility labels and endpoint labels.
    XCTAssertFalse(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Step Volume" })
    XCTAssertFalse(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Hidden Title" })
    XCTAssertTrue(backend.liveNodes.values.contains { $0.props.accessibilityLabel == "Step Volume" })
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "0" })
    XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "1" })

    let dragContainers = try backend.liveNodes
      .filter { $0.value.props.hasDragAction }
      .sorted { try rootFrame($0.key, backend).minY < rootFrame($1.key, backend).minY }
    XCTAssertEqual(dragContainers.count, 3)

    let steppedID = dragContainers[0].key
    let disabledID = dragContainers[1].key
    let endpointID = dragContainers[2].key

    // Endpoint-labeled slider fits cleanly inside 124pt without overflowing past minWidth.
    let minLabelNode = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "0" })
    let maxLabelNode = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "1" })
    let minLabelRect = try rootFrame(minLabelNode.key, backend)
    let maxLabelRect = try rootFrame(maxLabelNode.key, backend)
    let endpointRect = try rootFrame(endpointID, backend)
    XCTAssertLessThanOrEqual(maxLabelRect.maxX - minLabelRect.minX, 124.01)
    XCTAssertGreaterThanOrEqual(endpointRect.width, 38)

    // Stepped iOS 27 slider does not emit macOS 2pt tick circles.
    let tickDots = try descendants(of: steppedID, in: backend).filter { id, node in
      guard node.kind == .shape else { return false }
      let r = try rootFrame(id, backend)
      return abs(r.width - 2) < 0.01 && abs(r.height - 2) < 0.01
    }
    XCTAssertTrue(tickDots.isEmpty)

    let steppedRect = try rootFrame(steppedID, backend)
    XCTAssertEqual(steppedRect.width, 124, accuracy: 0.01)
    XCTAssertEqual(steppedRect.height, 24, accuracy: 0.01)

    // Visual shadow area outside the 24pt layout bounds does not steal hit tests.
    let hitAboveShadow = renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: steppedRect.minX + 62, y: steppedRect.minY - 6), timestamp: 0.1)
    )
    let hitBelowShadow = renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: steppedRect.minX + 62, y: steppedRect.maxY + 6), timestamp: 0.2)
    )
    XCTAssertFalse(hitAboveShadow)
    XCTAssertFalse(hitBelowShadow)
    XCTAssertEqual(steppedValue, 60, accuracy: 0.001)

    // Hit testing covers the full 24pt height (including above the 6pt track) and snaps to step = 20.
    // Travel = 124 - 38 = 86; thumb half-width = 19.
    // At x = 19 + 86 * 0.22 = 37.92 -> raw 22 -> snaps to 20.
    let downPt = Point(x: steppedRect.minX + 37.92, y: steppedRect.minY + 2)
    let moveHighPt = Point(x: steppedRect.minX + 19 + 86 * 0.88, y: steppedRect.maxY - 2)
    let moveMaxPt = Point(x: steppedRect.maxX - 2, y: steppedRect.minY + 12)
    XCTAssertTrue(renderer.dispatchPointer(PointerEvent(kind: .down, location: downPt, timestamp: 1.0)))
    XCTAssertEqual(steppedValue, 20, accuracy: 0.001)
    XCTAssertEqual(editingEvents.last, true)

    XCTAssertTrue(renderer.dispatchPointer(PointerEvent(kind: .move, location: moveHighPt, timestamp: 1.1)))
    XCTAssertEqual(steppedValue, 80, accuracy: 0.001)

    XCTAssertTrue(renderer.dispatchPointer(PointerEvent(kind: .move, location: moveMaxPt, timestamp: 1.2)))
    XCTAssertEqual(steppedValue, 100, accuracy: 0.001)

    XCTAssertTrue(renderer.dispatchPointer(PointerEvent(kind: .up, location: moveMaxPt, timestamp: 1.3)))
    XCTAssertEqual(editingEvents.last, false)

    // Semantic doubleAction also snaps, clamps, and fires onEditingChanged(false) exactly once when ended.
    editingEvents.removeAll()
    let doubleNodeID = try XCTUnwrap(backend.liveNodes.first { _, node in
      node.props.hasDoubleAction && node.props.accessibilityLabel == "Step Volume"
    }?.key)
    renderer.dispatchDoubleChanged(doubleNodeID, value: 33, ended: false)
    XCTAssertEqual(steppedValue, 40, accuracy: 0.001)
    XCTAssertEqual(editingEvents, [true])

    renderer.dispatchDoubleChanged(doubleNodeID, value: 140, ended: true)
    XCTAssertEqual(steppedValue, 100, accuracy: 0.001)
    XCTAssertEqual(editingEvents, [true, false])

    // Disabled slider ignores pointer drag and semantic doubleAction.
    let disabledRect = try rootFrame(disabledID, backend)
    let hitDisabled = renderer.dispatchPointer(
      PointerEvent(kind: .down, location: Point(x: disabledRect.minX + 100, y: disabledRect.minY + 12), timestamp: 2.0)
    )
    XCTAssertFalse(hitDisabled)
    if let disabledDoubleID = backend.liveNodes.first(where: { _, node in
      node.props.hasDoubleAction && !node.props.enabled
    })?.key {
      renderer.dispatchDoubleChanged(disabledDoubleID, value: 80, ended: true)
    }
    XCTAssertEqual(disabledValue, 35, accuracy: 0.001)
    XCTAssertTrue(disabledEvents.isEmpty)
  }

  @MainActor
  func testMacOS27BehaviorUnchangedNativeFallbackAndLiveAppearanceSwitch() async throws {
    var macValue = 40.0
    let macView = Slider(
      value: Binding(get: { macValue }, set: { macValue = $0 }),
      in: 0...100,
      step: 20
    ) {
      Text("Volume")
    }
    .frame(width: 240)

    let (macRenderer, macBackend) = mount(macView, configure: { env in
      env.configureAppearance(.macOS27)
      env.colorScheme = .light
      env.desktopWindowActive = true
    })
    defer { macRenderer.unmount() }

    XCTAssertNil(macRenderer.firstNodeID(of: .slider))

    // macOS 27 keeps the leading label column, 16pt height, 20x16 bordered thumb, and 2pt tick dots.
    XCTAssertTrue(macBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Volume" })
    let macDrag = try XCTUnwrap(macBackend.liveNodes.first { $0.value.props.hasDragAction })
    let macSliderRect = try rootFrame(macDrag.key, macBackend)
    XCTAssertEqual(macSliderRect.height, 16, accuracy: 0.01)

    let macSubnodes = descendants(of: macDrag.key, in: macBackend)
    let macThumb = try XCTUnwrap(macSubnodes.first { id, node in
      guard node.kind == .shape else { return false }
      let r = try rootFrame(id, macBackend)
      return abs(r.width - 20) < 0.01 && abs(r.height - 16) < 0.01
    })
    XCTAssertEqual(try rootFrame(macThumb.0, macBackend).width, 20, accuracy: 0.01)
    XCTAssertEqual(try rootFrame(macThumb.0, macBackend).height, 16, accuracy: 0.01)

    let macTicks = try macSubnodes.filter { id, node in
      guard node.kind == .shape else { return false }
      let r = try rootFrame(id, macBackend)
      return abs(r.width - 2) < 0.01 && abs(r.height - 2) < 0.01
    }
    XCTAssertEqual(macTicks.count, 6)

    // Dragging on macOS still snaps and updates binding.
    let macDragPt = Point(x: macSliderRect.maxX - 4, y: macSliderRect.minY + 8)
    XCTAssertTrue(macRenderer.dispatchPointer(PointerEvent(kind: .down, location: macDragPt, timestamp: 1.0)))
    XCTAssertTrue(macRenderer.dispatchPointer(PointerEvent(kind: .up, location: macDragPt, timestamp: 1.1)))
    XCTAssertEqual(macValue, 100, accuracy: 0.001)

    // Live appearance switch flips macOS 27 -> iOS 27 -> macOS 27 cleanly.
    macBackend.environment.crossSwiftUIAppearance = .iOS27
    macRenderer.setNeedsRender()
    macRenderer.renderIfNeeded()

    XCTAssertFalse(macBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Volume" })
    let iosDrag = try XCTUnwrap(macBackend.liveNodes.first { $0.value.props.hasDragAction })
    XCTAssertEqual(try rootFrame(iosDrag.key, macBackend).height, 24, accuracy: 0.01)
    XCTAssertTrue(try descendants(of: iosDrag.key, in: macBackend).contains { id, node in
      guard node.kind == .shape else { return false }
      let r = try rootFrame(id, macBackend)
      return abs(r.width - 38) < 0.01 && abs(r.height - 24) < 0.01
    })

    macBackend.environment.crossSwiftUIAppearance = .macOS27
    macRenderer.setNeedsRender()
    macRenderer.renderIfNeeded()

    XCTAssertTrue(macBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Volume" })
    let restoredMacDrag = try XCTUnwrap(macBackend.liveNodes.first { $0.value.props.hasDragAction })
    XCTAssertEqual(try rootFrame(restoredMacDrag.key, macBackend).height, 16, accuracy: 0.01)

    // Unconfigured and native-takeover hosts continue emitting native .slider semantic leaves.
    let (nativeRenderer, _) = mount(
      Slider(value: .constant(0.5), in: 0...1),
      configure: { env in
        env.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      }
    )
    defer { nativeRenderer.unmount() }
    XCTAssertNotNil(nativeRenderer.firstNodeID(of: .slider))

    let unconfiguredBackend = FakeNativeBackend()
    let unconfiguredRenderer = NativeRenderer(
      backend: unconfiguredBackend,
      root: AnyView(Slider(value: .constant(0.5), in: 0...1))
    )
    defer { unconfiguredRenderer.unmount() }
    unconfiguredRenderer.mount()
    XCTAssertNotNil(unconfiguredRenderer.firstNodeID(of: .slider))
  }
}
