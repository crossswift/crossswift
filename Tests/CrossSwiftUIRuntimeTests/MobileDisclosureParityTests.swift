import XCTest
@testable import CrossSwiftUIRuntime

private struct InteractiveDisclosureHost: View {
  @State private var expanded: Bool
  let isDisabled: Bool
  let onExpandedChange: (Bool) -> Void
  let onInnerAction: () -> Void

  init(
    initialExpanded: Bool = false,
    isDisabled: Bool = false,
    onExpandedChange: @escaping (Bool) -> Void = { _ in },
    onInnerAction: @escaping () -> Void = {}
  ) {
    self._expanded = State(initialValue: initialExpanded)
    self.isDisabled = isDisabled
    self.onExpandedChange = onExpandedChange
    self.onInnerAction = onInnerAction
  }

  var body: some View {
    let binding = Binding<Bool>(
      get: { expanded },
      set: { next in
        expanded = next
        onExpandedChange(next)
      }
    )

    VStack(alignment: .leading, spacing: 4) {
      DisclosureGroup(isExpanded: binding) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Expanded Body")
            .font(.caption)
          Button("Inner Action") {
            onInnerAction()
          }
          .buttonStyle(.bordered)
          .controlSize(.mini)
        }
      } label: {
        Text("Release Summary")
      }
      .disabled(isDisabled)
    }
    .padding(12)
    .frame(width: 240)
    .frame(maxHeight: 160)
    .clipped()
    .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
  }
}

private struct InternalStateDisclosureHost: View {
  let isDisabled: Bool

  init(isDisabled: Bool = false) {
    self.isDisabled = isDisabled
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      DisclosureGroup("Internal Details") {
        Text("Internal Body")
      }
      .disabled(isDisabled)
    }
    .padding(10)
    .frame(width: 220)
    .frame(maxHeight: 120)
    .clipped()
    .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
  }
}

private struct DirectBoundedDisclosureCardHost: View {
  @State private var expanded: Bool
  let width: CGFloat
  let maxHeight: CGFloat

  init(
    initialExpanded: Bool,
    width: CGFloat,
    maxHeight: CGFloat
  ) {
    self._expanded = State(initialValue: initialExpanded)
    self.width = width
    self.maxHeight = maxHeight
  }

  var body: some View {
    ZStack {
      DisclosureGroup("Section Notes", isExpanded: $expanded) {
        Text("Card body content.")
          .font(.system(size: 9))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .font(.system(size: 11, weight: .semibold))
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(width: width)
      .frame(maxHeight: maxHeight)
      .clipped()
      .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
  }
}

private struct SiblingFooterDisclosureCardHost: View {
  @State private var expanded: Bool

  init(initialExpanded: Bool) {
    self._expanded = State(initialValue: initialExpanded)
  }

  var body: some View {
    ZStack {
      VStack(alignment: .leading, spacing: 2) {
        DisclosureGroup("Section Notes", isExpanded: $expanded) {
          Text("Card body content.")
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .font(.system(size: 11, weight: .semibold))

        Text(expanded ? "State: Expanded" : "State: Collapsed")
          .font(.system(size: 8.5))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(width: 138)
      .frame(maxHeight: 68)
      .clipped()
      .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
  }
}

private struct ScrollableMultiDisclosureHost: View {
  @State private var firstExpanded = true
  @State private var secondExpanded = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        DisclosureGroup("Expanded Group", isExpanded: $firstExpanded) {
          VStack(alignment: .leading, spacing: 8) {
            Text("Detail line 1").frame(height: 22, alignment: .leading)
            Text("Detail line 2").frame(height: 22, alignment: .leading)
            Text("Detail line 3").frame(height: 22, alignment: .leading)
            Text("Detail line 4").frame(height: 22, alignment: .leading)
            Text("Detail line 5").frame(height: 22, alignment: .leading)
            Text("Detail line 6").frame(height: 22, alignment: .leading)
            Text("Detail line 7").frame(height: 22, alignment: .leading)
          }
        }

        DisclosureGroup("Collapsed Group", isExpanded: $secondExpanded) {
          Text("Hidden secondary content")
        }
      }
      .padding(16)
    }
  }
}

private struct ListDisclosureHost: View {
  @State private var firstExpanded: Bool
  @State private var secondExpanded: Bool
  let isDisabled: Bool

  init(
    firstExpanded: Bool = true,
    secondExpanded: Bool = false,
    isDisabled: Bool = false
  ) {
    self._firstExpanded = State(initialValue: firstExpanded)
    self._secondExpanded = State(initialValue: secondExpanded)
    self.isDisabled = isDisabled
  }

  var body: some View {
    List {
      Section("Overview") {
        DisclosureGroup(isExpanded: $firstExpanded) {
          VStack(alignment: .leading, spacing: 8) {
            Text("First detail line")
            Text("Second detail line")
            Text("Third detail line")
          }
          .padding(.top, 8)
        } label: {
          Text("Primary Group")
            .font(.headline)
        }
        .disabled(isDisabled)

        DisclosureGroup("Secondary Group", isExpanded: $secondExpanded) {
          Text("Secondary detail line")
        }
      }
    }
    .listStyle(.insetGrouped)
  }
}

@MainActor
final class MobileDisclosureParityTests: XCTestCase {
  private let mobileViewport = Size(width: 402, height: 874)

  override func setUp() async throws {
    StateRegistry.shared.reset()
  }

  private func mountNative(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size? = nil
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size ?? mobileViewport)
    renderer.mount()
    return (renderer, backend)
  }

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

  private func click(
    at point: Point,
    in renderer: NativeRenderer,
    timestamp: Double
  ) {
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.1))
    renderer.renderIfNeeded()
  }

  private func clickCenter(
    of id: NativeNodeID,
    in renderer: NativeRenderer,
    backend: FakeNativeBackend,
    timestamp: Double
  ) throws {
    let rect = try rootFrame(id, backend)
    click(
      at: Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5),
      in: renderer,
      timestamp: timestamp
    )
  }

  private func descendants(
    of parentID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [(NativeNodeID, NativeNodeKind, NativeNodeProps)] {
    var result: [(NativeNodeID, NativeNodeKind, NativeNodeProps)] = []
    var stack = Array((backend.childrenByParent[parentID] ?? []).reversed())
    while let current = stack.popLast() {
      if let entry = backend.liveNodes[current] {
        result.append((current, entry.kind, entry.props))
        stack.append(contentsOf: (backend.childrenByParent[current] ?? []).reversed())
      }
    }
    return result
  }

  private func findAncestor(
    of id: NativeNodeID,
    in backend: FakeNativeBackend,
    matching: (NativeNodeID, NativeNodeKind, NativeNodeProps) -> Bool
  ) -> (NativeNodeID, NativeNodeKind, NativeNodeProps)? {
    var current = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key {
      if let entry = backend.liveNodes[parent], matching(parent, entry.kind, entry.props) {
        return (parent, entry.kind, entry.props)
      }
      current = parent
    }
    return nil
  }

  private func effectiveOpacity(
    of id: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> Double {
    var opacity = backend.liveNodes[id]?.props.opacity ?? 1.0
    var current = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key {
      if let entry = backend.liveNodes[parent] {
        opacity *= entry.props.opacity
      }
      current = parent
    }
    return opacity
  }

  private func disclosureHeaderButton(
    labeled title: String,
    in backend: FakeNativeBackend
  ) throws -> (
    buttonID: NativeNodeID,
    buttonProps: NativeNodeProps,
    labelID: NativeNodeID,
    labelProps: NativeNodeProps,
    chevronID: NativeNodeID,
    chevronProps: NativeNodeProps
  ) {
    let labelEntry = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == title
    })
    let buttonEntry = try XCTUnwrap(
      findAncestor(of: labelEntry.key, in: backend) { _, kind, _ in kind == .button }
    )
    let chevronEntry = try XCTUnwrap(
      descendants(of: buttonEntry.0, in: backend).first { _, kind, props in
        kind == .path
          && (props.imagePath == "sf://chevron.down" || props.imagePath == "sf://chevron.right")
          && !props.pathCommands.isEmpty
      }
    )
    return (
      buttonID: buttonEntry.0,
      buttonProps: buttonEntry.2,
      labelID: labelEntry.key,
      labelProps: labelEntry.value.props,
      chevronID: chevronEntry.0,
      chevronProps: chevronEntry.2
    )
  }

  private func assertColor(
    _ actual: Color?,
    matchesHex hex: UInt32,
    expectedOpacity: Double? = nil,
    in env: EnvironmentValues,
    accuracy: Double = 0.015,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let color = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    let expected = Color(hex: hex).resolve(in: env)
    XCTAssertEqual(Double(color.red), Double(expected.red), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.green), Double(expected.green), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.blue), Double(expected.blue), accuracy: accuracy, file: file, line: line)
    if let expectedOpacity {
      XCTAssertEqual(Double(color.opacity), expectedOpacity, accuracy: accuracy, file: file, line: line)
    }
  }

  func testIOS27StandaloneTrailingChevronGeometryBoundedAndSiblingLayout() async throws {
    // 1. Direct bounded standalone cards fill their finite height and place the chevron trailing.
    for initialExpanded in [false, true] {
      let (renderer, backend) = mountNative(
        DirectBoundedDisclosureCardHost(initialExpanded: initialExpanded, width: 136, maxHeight: 68),
        configure: { env in
          env.configureHostAppearance(
            default: .macOS27,
            processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
          )
        }
      )
      defer { renderer.unmount() }

      let header = try disclosureHeaderButton(labeled: "Section Notes", in: backend)
      let buttonFrame = try rootFrame(header.buttonID, backend)
      let labelFrame = try rootFrame(header.labelID, backend)
      let chevronFrame = try rootFrame(header.chevronID, backend)

      let card = try XCTUnwrap(
        findAncestor(of: header.buttonID, in: backend) { _, kind, props in
          kind == .container && props.clipped
        }
      )
      let cardFrame = try rootFrame(card.0, backend)
      XCTAssertEqual(cardFrame.width, 136, accuracy: 0.5)
      XCTAssertEqual(cardFrame.height, 68, accuracy: 0.5)
      XCTAssertEqual(buttonFrame.minY, cardFrame.minY + 5, accuracy: 0.5)

      // Trailing chevron geometry and alignment relative to label and header row.
      // NativeNodeCoalescer flattens the bare 16x16 frame wrapper, so the retained
      // vector .path leaf carries the 14x14 SF symbol glyph centered with 1pt inset.
      XCTAssertEqual(
        header.chevronProps.imagePath,
        initialExpanded ? "sf://chevron.down" : "sf://chevron.right"
      )
      XCTAssertEqual(Double(header.chevronProps.font?.size ?? 0), 14, accuracy: 0.1)
      XCTAssertEqual(chevronFrame.width, 14, accuracy: 0.5)
      XCTAssertEqual(chevronFrame.height, 14, accuracy: 0.5)
      XCTAssertGreaterThan(chevronFrame.minX, labelFrame.maxX + 7.5)
      XCTAssertEqual(buttonFrame.maxX - chevronFrame.maxX, 1, accuracy: 0.5)
      XCTAssertEqual(labelFrame.minX, buttonFrame.minX, accuracy: 0.5)
      XCTAssertEqual(
        chevronFrame.minY + chevronFrame.height * 0.5,
        labelFrame.minY + labelFrame.height * 0.5,
        accuracy: 1.0
      )

      let bodyNode = backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Card body content."
      }
      if initialExpanded {
        let body = try XCTUnwrap(bodyNode)
        let bodyFrame = try rootFrame(body.key, backend)
        // Expanded content aligns flush with leading label edge (no 18pt desktop indent).
        XCTAssertEqual(bodyFrame.minX, labelFrame.minX, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(bodyFrame.minY, buttonFrame.maxY + 3.5)
        XCTAssertLessThanOrEqual(bodyFrame.maxY, cardFrame.maxY)
      } else {
        XCTAssertNil(bodyNode)
      }
    }

    // 2. Inside a VStack with a sibling footer, collapsed DisclosureGroup keeps natural height
    //    and places the footer directly below it rather than pushing the footer to the bottom.
    let (siblingRenderer, siblingBackend) = mountNative(
      SiblingFooterDisclosureCardHost(initialExpanded: false),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { siblingRenderer.unmount() }

    let siblingHeader = try disclosureHeaderButton(labeled: "Section Notes", in: siblingBackend)
    let siblingButtonFrame = try rootFrame(siblingHeader.buttonID, siblingBackend)
    let siblingCard = try XCTUnwrap(
      findAncestor(of: siblingHeader.buttonID, in: siblingBackend) { _, kind, props in
        kind == .container && props.clipped
      }
    )
    let siblingCardFrame = try rootFrame(siblingCard.0, siblingBackend)
    XCTAssertEqual(siblingCardFrame.width, 138, accuracy: 0.5)
    XCTAssertLessThan(siblingCardFrame.height, 68)
    let footerNode = try XCTUnwrap(siblingBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "State: Collapsed"
    })
    let footerFrame = try rootFrame(footerNode.key, siblingBackend)
    XCTAssertEqual(footerFrame.minY - siblingButtonFrame.maxY, 2, accuracy: 1.0)
  }

  func testIOS27ScrollViewVStackMultipleDisclosureGroupsKeepNaturalHeightsWithoutOverlap() async throws {
    let (renderer, backend) = mountNative(
      ScrollableMultiDisclosureHost(),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { renderer.unmount() }

    let expandedHeader = try disclosureHeaderButton(labeled: "Expanded Group", in: backend)
    let collapsedHeader = try disclosureHeaderButton(labeled: "Collapsed Group", in: backend)

    let expandedButtonFrame = try rootFrame(expandedHeader.buttonID, backend)
    let expandedChevronFrame = try rootFrame(expandedHeader.chevronID, backend)
    let expandedLabelFrame = try rootFrame(expandedHeader.labelID, backend)
    let collapsedButtonFrame = try rootFrame(collapsedHeader.buttonID, backend)
    let collapsedChevronFrame = try rootFrame(collapsedHeader.chevronID, backend)
    let collapsedLabelFrame = try rootFrame(collapsedHeader.labelID, backend)

    XCTAssertEqual(expandedHeader.chevronProps.imagePath, "sf://chevron.down")
    XCTAssertEqual(collapsedHeader.chevronProps.imagePath, "sf://chevron.right")
    XCTAssertGreaterThan(expandedChevronFrame.minX, expandedLabelFrame.maxX + 7.5)
    XCTAssertGreaterThan(collapsedChevronFrame.minX, collapsedLabelFrame.maxX + 7.5)

    let lastDetail = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Detail line 7"
    })
    let lastDetailFrame = try rootFrame(lastDetail.key, backend)

    // Expanded group keeps its full natural height (~200pt+) without 50/50 vertical splitting,
    // and collapsed group starts cleanly below expanded group's bottom edge with no overlap.
    let expandedHeight = lastDetailFrame.maxY - expandedButtonFrame.minY
    XCTAssertGreaterThan(expandedHeight, 180)
    XCTAssertGreaterThanOrEqual(collapsedButtonFrame.minY, lastDetailFrame.maxY + 11.5)
    XCTAssertEqual(collapsedButtonFrame.height, expandedButtonFrame.height, accuracy: 1.0)
  }

  func testIOS27InsetGroupedListAndFormNaturalHeightAndTrailingChevron() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let (renderer, backend) = mountNative(
        ListDisclosureHost(firstExpanded: true, secondExpanded: false),
        configure: { env in
          env.configureAppearance(.iOS27)
          env.colorScheme = scheme
        }
      )
      defer { renderer.unmount() }

      let firstHeader = try disclosureHeaderButton(labeled: "Primary Group", in: backend)
      let secondHeader = try disclosureHeaderButton(labeled: "Secondary Group", in: backend)

      let firstButtonFrame = try rootFrame(firstHeader.buttonID, backend)
      let firstLabelFrame = try rootFrame(firstHeader.labelID, backend)
      let firstChevronFrame = try rootFrame(firstHeader.chevronID, backend)
      let secondButtonFrame = try rootFrame(secondHeader.buttonID, backend)
      let secondLabelFrame = try rootFrame(secondHeader.labelID, backend)
      let secondChevronFrame = try rootFrame(secondHeader.chevronID, backend)

      XCTAssertEqual(firstHeader.chevronProps.imagePath, "sf://chevron.down")
      XCTAssertEqual(secondHeader.chevronProps.imagePath, "sf://chevron.right")
      XCTAssertEqual(Double(firstHeader.chevronProps.font?.size ?? 0), 14, accuracy: 0.1)
      XCTAssertGreaterThan(firstChevronFrame.minX, firstLabelFrame.maxX + 7.5)
      XCTAssertGreaterThan(secondChevronFrame.minX, secondLabelFrame.maxX + 7.5)
      XCTAssertEqual(firstChevronFrame.maxX, secondChevronFrame.maxX, accuracy: 0.5)
      XCTAssertEqual(firstChevronFrame.width, 14, accuracy: 0.5)
      XCTAssertEqual(firstChevronFrame.height, 14, accuracy: 0.5)
      XCTAssertEqual(firstButtonFrame.maxX - firstChevronFrame.maxX, 1, accuracy: 0.5)
      XCTAssertEqual(secondChevronFrame.width, 14, accuracy: 0.5)
      XCTAssertEqual(secondChevronFrame.height, 14, accuracy: 0.5)
      XCTAssertEqual(secondButtonFrame.maxX - secondChevronFrame.maxX, 1, accuracy: 0.5)

      let expectedHex: UInt32 = scheme == .dark ? 0xFFFFFF : 0x000000
      try assertColor(
        firstHeader.chevronProps.borderColor ?? firstHeader.chevronProps.background,
        matchesHex: expectedHex,
        expectedOpacity: 1.0,
        in: backend.environment
      )

      let thirdDetail = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Third detail line"
      })
      let thirdDetailFrame = try rootFrame(thirdDetail.key, backend)
      XCTAssertEqual(thirdDetailFrame.minX, firstLabelFrame.minX, accuracy: 0.5)
      XCTAssertGreaterThan(thirdDetailFrame.minY, firstLabelFrame.maxY)
      XCTAssertGreaterThan(secondLabelFrame.minY, thirdDetailFrame.maxY)
    }

    let formView = Form {
      Section("Options") {
        DisclosureGroup("Advanced", isExpanded: .constant(true)) {
          Text("Form detail")
        }
        Text("Sibling row")
      }
    }
    let (formRenderer, formBackend) = mountNative(
      formView,
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { formRenderer.unmount() }

    let formHeader = try disclosureHeaderButton(labeled: "Advanced", in: formBackend)
    let formButtonFrame = try rootFrame(formHeader.buttonID, formBackend)
    let formLabelFrame = try rootFrame(formHeader.labelID, formBackend)
    let formChevronFrame = try rootFrame(formHeader.chevronID, formBackend)
    let formDetail = try XCTUnwrap(formBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Form detail"
    })
    let siblingRow = try XCTUnwrap(formBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Sibling row"
    })
    XCTAssertGreaterThan(formChevronFrame.minX, formLabelFrame.maxX + 7.5)
    XCTAssertEqual(formChevronFrame.width, 14, accuracy: 0.5)
    XCTAssertEqual(formChevronFrame.height, 14, accuracy: 0.5)
    XCTAssertEqual(formButtonFrame.maxX - formChevronFrame.maxX, 1, accuracy: 0.5)
    XCTAssertEqual(try rootFrame(formDetail.key, formBackend).minX, formLabelFrame.minX, accuracy: 0.5)
    XCTAssertGreaterThan(
      try rootFrame(siblingRow.key, formBackend).minY,
      try rootFrame(formDetail.key, formBackend).maxY
    )
  }

  func testIOS27InteractiveHeaderHitAreaExternalBindingAndInternalState() async throws {
    // 1. External Binding<Bool>: clicking leading label, middle gap, and trailing chevron all toggle.
    var transitions: [Bool] = []
    var innerTaps = 0
    let (renderer, backend) = mountNative(
      InteractiveDisclosureHost(
        initialExpanded: false,
        onExpandedChange: { transitions.append($0) },
        onInnerAction: { innerTaps += 1 }
      ),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { renderer.unmount() }

    XCTAssertNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })
    let initial = try disclosureHeaderButton(labeled: "Release Summary", in: backend)
    XCTAssertEqual(initial.chevronProps.imagePath, "sf://chevron.right")

    // Click leading label -> expands.
    try clickCenter(of: initial.labelID, in: renderer, backend: backend, timestamp: 1.0)
    XCTAssertEqual(transitions, [true])
    XCTAssertNotNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })
    let expandedHeader = try disclosureHeaderButton(labeled: "Release Summary", in: backend)
    XCTAssertEqual(expandedHeader.chevronProps.imagePath, "sf://chevron.down")

    // Click inner button inside expanded content -> fires inner action without collapsing disclosure.
    let innerButtonText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Inner Action"
    })
    let innerButton = try XCTUnwrap(
      findAncestor(of: innerButtonText.key, in: backend) { _, kind, _ in kind == .button }
    )
    try clickCenter(of: innerButton.0, in: renderer, backend: backend, timestamp: 2.0)
    XCTAssertEqual(innerTaps, 1)
    XCTAssertEqual(transitions, [true])
    XCTAssertNotNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })

    // Click middle gap between leading label and trailing chevron -> collapses.
    let expandedLabelFrame = try rootFrame(expandedHeader.labelID, backend)
    let expandedChevronFrame = try rootFrame(expandedHeader.chevronID, backend)
    let gapMidPoint = Point(
      x: (expandedLabelFrame.maxX + expandedChevronFrame.minX) * 0.5,
      y: expandedChevronFrame.minY + expandedChevronFrame.height * 0.5
    )
    click(at: gapMidPoint, in: renderer, timestamp: 3.0)
    XCTAssertEqual(transitions, [true, false])
    XCTAssertNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })

    // Click trailing chevron -> expands again.
    let collapsedAgain = try disclosureHeaderButton(labeled: "Release Summary", in: backend)
    XCTAssertEqual(collapsedAgain.chevronProps.imagePath, "sf://chevron.right")
    try clickCenter(of: collapsedAgain.chevronID, in: renderer, backend: backend, timestamp: 4.0)
    XCTAssertEqual(transitions, [true, false, true])
    XCTAssertNotNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })

    // 2. Internal @State initializer toggles cleanly via header clicks.
    let (internalRenderer, internalBackend) = mountNative(
      InternalStateDisclosureHost(),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { internalRenderer.unmount() }

    XCTAssertNil(internalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Internal Body" })
    let internalHeader = try disclosureHeaderButton(labeled: "Internal Details", in: internalBackend)
    try clickCenter(of: internalHeader.chevronID, in: internalRenderer, backend: internalBackend, timestamp: 5.0)
    XCTAssertNotNil(internalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Internal Body" })

    let internalExpanded = try disclosureHeaderButton(labeled: "Internal Details", in: internalBackend)
    XCTAssertEqual(internalExpanded.chevronProps.imagePath, "sf://chevron.down")
    try clickCenter(of: internalExpanded.labelID, in: internalRenderer, backend: internalBackend, timestamp: 6.0)
    XCTAssertNil(internalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Internal Body" })
  }

  func testIOS27DarkModeAndExplicitForegroundColors() async throws {
    // 1. Standalone DisclosureGroup chevron uses primary ink in light (#000000) and dark (#FFFFFF),
    //    even when an ambient .tint(.blue) is active (matching iOS standalone card appearance).
    for scheme in [ColorScheme.light, .dark] {
      let (renderer, backend) = mountNative(
        DirectBoundedDisclosureCardHost(initialExpanded: true, width: 146, maxHeight: 80)
          .tint(.blue),
        configure: { env in
          env.configureAppearance(.iOS27)
          env.colorScheme = scheme
        }
      )
      defer { renderer.unmount() }

      let header = try disclosureHeaderButton(labeled: "Section Notes", in: backend)
      let expectedHex: UInt32 = scheme == .dark ? 0xFFFFFF : 0x000000
      try assertColor(
        header.chevronProps.borderColor ?? header.chevronProps.background,
        matchesHex: expectedHex,
        expectedOpacity: 1.0,
        in: backend.environment
      )
      XCTAssertEqual(effectiveOpacity(of: header.chevronID, in: backend), 1.0, accuracy: 0.01)
      XCTAssertEqual(effectiveOpacity(of: header.labelID, in: backend), 1.0, accuracy: 0.01)
    }

    // 2. Explicit .foregroundStyle(...) injected into the environment is respected by the chevron.
    let customColor = Color(hex: 0xAF52DE)
    for scheme in [ColorScheme.light, .dark] {
      let (renderer, backend) = mountNative(
        DirectBoundedDisclosureCardHost(initialExpanded: true, width: 146, maxHeight: 80)
          .foregroundStyle(customColor),
        configure: { env in
          env.configureAppearance(.iOS27)
          env.colorScheme = scheme
        }
      )
      defer { renderer.unmount() }

      let header = try disclosureHeaderButton(labeled: "Section Notes", in: backend)
      try assertColor(
        header.chevronProps.borderColor ?? header.chevronProps.background,
        matchesHex: 0xAF52DE,
        expectedOpacity: 1.0,
        in: backend.environment
      )
    }
  }

  func testIOS27DisabledStateBlocksInteractionAndDimsInLightAndDarkModes() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var bindingToggled = false
      let (renderer, backend) = mountNative(
        InteractiveDisclosureHost(
          initialExpanded: false,
          isDisabled: true,
          onExpandedChange: { _ in bindingToggled = true }
        ),
        configure: { env in
          env.configureAppearance(.iOS27)
          env.colorScheme = scheme
        }
      )
      defer { renderer.unmount() }

      let header = try disclosureHeaderButton(labeled: "Release Summary", in: backend)
      XCTAssertFalse(header.buttonProps.enabled)
      XCTAssertEqual(header.chevronProps.imagePath, "sf://chevron.right")

      // Disabled chevron resolves to iOS 27 disabled ink without double-dimming.
      let expectedHex: UInt32 = scheme == .dark ? 0xEBEBF5 : 0x3C3C43
      try assertColor(
        header.chevronProps.borderColor ?? header.chevronProps.background,
        matchesHex: expectedHex,
        expectedOpacity: 0.30,
        in: backend.environment
      )
      XCTAssertEqual(effectiveOpacity(of: header.chevronID, in: backend), 1.0, accuracy: 0.01)
      XCTAssertEqual(effectiveOpacity(of: header.labelID, in: backend), 0.40, accuracy: 0.01)

      // Clicking label, middle gap, and trailing chevron must not toggle when disabled.
      let labelFrame = try rootFrame(header.labelID, backend)
      let chevronFrame = try rootFrame(header.chevronID, backend)
      try clickCenter(of: header.labelID, in: renderer, backend: backend, timestamp: 1.0)
      click(
        at: Point(
          x: (labelFrame.maxX + chevronFrame.minX) * 0.5,
          y: chevronFrame.minY + chevronFrame.height * 0.5
        ),
        in: renderer,
        timestamp: 2.0
      )
      try clickCenter(of: header.chevronID, in: renderer, backend: backend, timestamp: 3.0)

      XCTAssertFalse(bindingToggled)
      XCTAssertNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })
      let afterHeader = try disclosureHeaderButton(labeled: "Release Summary", in: backend)
      XCTAssertEqual(afterHeader.chevronProps.imagePath, "sf://chevron.right")
    }

    // Internal-state DisclosureGroup also refuses interaction when disabled.
    let (internalRenderer, internalBackend) = mountNative(
      InternalStateDisclosureHost(isDisabled: true),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { internalRenderer.unmount() }

    let internalHeader = try disclosureHeaderButton(labeled: "Internal Details", in: internalBackend)
    XCTAssertFalse(internalHeader.buttonProps.enabled)
    try clickCenter(of: internalHeader.chevronID, in: internalRenderer, backend: internalBackend, timestamp: 4.0)
    XCTAssertNil(internalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Internal Body" })
  }

  func testPreservesDesktopMacOS27UnconfiguredNativeHostedAndLiveAppearanceSwitch() async throws {
    // 1. Desktop (.macOS27) and unconfigured defaults retain leading 14x14 chevron and 18pt content indent.
    let desktopConfigurations: [(String, (inout EnvironmentValues) -> Void)] = [
      ("macOS27", { $0.configureAppearance(.macOS27) }),
      ("unconfigured", { _ in }),
    ]

    for (name, configure) in desktopConfigurations {
      var toggled: [Bool] = []
      let (renderer, backend) = mountNative(
        InteractiveDisclosureHost(
          initialExpanded: true,
          onExpandedChange: { toggled.append($0) }
        ),
        configure: configure
      )
      defer { renderer.unmount() }

      let header = try disclosureHeaderButton(labeled: "Release Summary", in: backend)
      let buttonFrame = try rootFrame(header.buttonID, backend)
      let labelFrame = try rootFrame(header.labelID, backend)
      let chevronFrame = try rootFrame(header.chevronID, backend)
      let bodyNode = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Expanded Body"
      })
      let bodyFrame = try rootFrame(bodyNode.key, backend)

      // Desktop leading chevron is an 11x11 SF symbol centered inside its flattened
      // 14x14 frame box (+1.5pt inset), followed by 6pt HStack spacing (label at +20pt)
      // and 18pt expanded content indent from the disclosure leading edge.
      XCTAssertLessThanOrEqual(chevronFrame.maxX, labelFrame.minX, "Expected leading chevron for \(name)")
      XCTAssertEqual(Double(header.chevronProps.font?.size ?? 0), 11, accuracy: 0.1)
      XCTAssertEqual(chevronFrame.width, 11, accuracy: 0.5)
      XCTAssertEqual(chevronFrame.height, 11, accuracy: 0.5)
      XCTAssertEqual(chevronFrame.minX - buttonFrame.minX, 1.5, accuracy: 0.5)
      XCTAssertEqual(labelFrame.minX - buttonFrame.minX, 20, accuracy: 0.5)
      XCTAssertEqual(bodyFrame.minX - buttonFrame.minX, 18, accuracy: 0.5)
      XCTAssertEqual(bodyFrame.minX - chevronFrame.minX, 16.5, accuracy: 0.5)

      try clickCenter(of: header.labelID, in: renderer, backend: backend, timestamp: 1.0)
      XCTAssertEqual(toggled, [false])
      XCTAssertNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })
    }

    // 2. Native-hosted mobile (e.g. HarmonyOS / Android phone with disablesNativeControlOverrides: false)
    //    preserves its trailing 14x14 glyph centered in a 16x16 box, no 18pt indent, and natural collapsed card height.
    var nativeToggled: [Bool] = []
    let (nativeRenderer, nativeBackend) = mountNative(
      InteractiveDisclosureHost(
        initialExpanded: true,
        onExpandedChange: { nativeToggled.append($0) }
      ),
      configure: { env in
        env.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      }
    )
    defer { nativeRenderer.unmount() }

    let nativeHeader = try disclosureHeaderButton(labeled: "Release Summary", in: nativeBackend)
    let nativeButtonFrame = try rootFrame(nativeHeader.buttonID, nativeBackend)
    let nativeLabelFrame = try rootFrame(nativeHeader.labelID, nativeBackend)
    let nativeChevronFrame = try rootFrame(nativeHeader.chevronID, nativeBackend)
    let nativeBody = try XCTUnwrap(nativeBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Expanded Body"
    })
    XCTAssertGreaterThan(nativeChevronFrame.minX, nativeLabelFrame.maxX)
    XCTAssertEqual(Double(nativeHeader.chevronProps.font?.size ?? 0), 14, accuracy: 0.1)
    XCTAssertEqual(nativeChevronFrame.width, 14, accuracy: 0.5)
    XCTAssertEqual(nativeChevronFrame.height, 14, accuracy: 0.5)
    XCTAssertEqual(nativeButtonFrame.maxX - nativeChevronFrame.maxX, 1, accuracy: 0.5)
    XCTAssertEqual(try rootFrame(nativeBody.key, nativeBackend).minX, nativeLabelFrame.minX, accuracy: 0.5)

    try clickCenter(of: nativeHeader.chevronID, in: nativeRenderer, backend: nativeBackend, timestamp: 1.0)
    XCTAssertEqual(nativeToggled, [false])
    XCTAssertNil(nativeBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Expanded Body" })

    let (nativeBoundedRenderer, nativeBoundedBackend) = mountNative(
      DirectBoundedDisclosureCardHost(initialExpanded: false, width: 136, maxHeight: 68),
      configure: { env in
        env.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      }
    )
    defer { nativeBoundedRenderer.unmount() }

    let nativeBoundedHeader = try disclosureHeaderButton(labeled: "Section Notes", in: nativeBoundedBackend)
    let nativeBoundedCard = try XCTUnwrap(
      findAncestor(of: nativeBoundedHeader.buttonID, in: nativeBoundedBackend) { _, kind, props in
        kind == .container && props.clipped
      }
    )
    let nativeBoundedCardFrame = try rootFrame(nativeBoundedCard.0, nativeBoundedBackend)
    XCTAssertEqual(nativeBoundedCardFrame.width, 136, accuracy: 0.5)
    XCTAssertLessThan(nativeBoundedCardFrame.height, 40)

    // 3. Live appearance switch (.macOS27 -> .iOS27 -> .macOS27) updates disclosure layout cleanly.
    let (switchRenderer, switchBackend) = mountNative(
      InteractiveDisclosureHost(initialExpanded: true),
      configure: { $0.configureAppearance(.macOS27) }
    )
    defer { switchRenderer.unmount() }

    let macBefore = try disclosureHeaderButton(labeled: "Release Summary", in: switchBackend)
    let macBeforeButtonFrame = try rootFrame(macBefore.buttonID, switchBackend)
    let macBeforeChevronFrame = try rootFrame(macBefore.chevronID, switchBackend)
    XCTAssertLessThanOrEqual(
      macBeforeChevronFrame.maxX,
      try rootFrame(macBefore.labelID, switchBackend).minX
    )
    XCTAssertEqual(macBeforeChevronFrame.width, 11, accuracy: 0.5)
    XCTAssertEqual(macBeforeChevronFrame.minX - macBeforeButtonFrame.minX, 1.5, accuracy: 0.5)

    switchBackend.environment.crossSwiftUIAppearance = .iOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    let iosHeader = try disclosureHeaderButton(labeled: "Release Summary", in: switchBackend)
    let iosButtonFrame = try rootFrame(iosHeader.buttonID, switchBackend)
    let iosLabelFrame = try rootFrame(iosHeader.labelID, switchBackend)
    let iosChevronFrame = try rootFrame(iosHeader.chevronID, switchBackend)
    let iosBody = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Expanded Body"
    })
    XCTAssertGreaterThan(iosChevronFrame.minX, iosLabelFrame.maxX + 7.5)
    XCTAssertEqual(iosChevronFrame.width, 14, accuracy: 0.5)
    XCTAssertEqual(iosChevronFrame.height, 14, accuracy: 0.5)
    XCTAssertEqual(iosButtonFrame.maxX - iosChevronFrame.maxX, 1, accuracy: 0.5)
    XCTAssertEqual(try rootFrame(iosBody.key, switchBackend).minX, iosLabelFrame.minX, accuracy: 0.5)

    switchBackend.environment.crossSwiftUIAppearance = .macOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    let macAfter = try disclosureHeaderButton(labeled: "Release Summary", in: switchBackend)
    let macAfterButtonFrame = try rootFrame(macAfter.buttonID, switchBackend)
    let macAfterChevronFrame = try rootFrame(macAfter.chevronID, switchBackend)
    let macAfterBody = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Expanded Body"
    })
    XCTAssertLessThanOrEqual(
      macAfterChevronFrame.maxX,
      try rootFrame(macAfter.labelID, switchBackend).minX
    )
    XCTAssertEqual(macAfterChevronFrame.width, 11, accuracy: 0.5)
    XCTAssertEqual(macAfterChevronFrame.height, 11, accuracy: 0.5)
    XCTAssertEqual(macAfterChevronFrame.minX - macAfterButtonFrame.minX, 1.5, accuracy: 0.5)
    XCTAssertEqual(try rootFrame(macAfterBody.key, switchBackend).minX - macAfterButtonFrame.minX, 18, accuracy: 0.5)
  }

  func testIOS27DirectBoundedCardFillsFiniteHeightWhileNativeHostedAndDesktopPreserveBaselines() async throws {
    // 1. Composed iOS 27 bounded card fills 136x68 when collapsed and keeps header top-aligned upon expansion.
    let (iosRenderer, iosBackend) = mountNative(
      DirectBoundedDisclosureCardHost(initialExpanded: false, width: 136, maxHeight: 68),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { iosRenderer.unmount() }

    let iosCollapsed = try disclosureHeaderButton(labeled: "Section Notes", in: iosBackend)
    let iosCard = try XCTUnwrap(
      findAncestor(of: iosCollapsed.buttonID, in: iosBackend) { _, kind, props in
        kind == .container && props.clipped
      }
    )
    let iosCollapsedCardFrame = try rootFrame(iosCard.0, iosBackend)
    let iosCollapsedButtonFrame = try rootFrame(iosCollapsed.buttonID, iosBackend)
    let iosCollapsedChevronFrame = try rootFrame(iosCollapsed.chevronID, iosBackend)
    XCTAssertEqual(iosCollapsedCardFrame.width, 136, accuracy: 0.5)
    XCTAssertEqual(iosCollapsedCardFrame.height, 68, accuracy: 0.5)
    XCTAssertEqual(iosCollapsedButtonFrame.minY, iosCollapsedCardFrame.minY + 5, accuracy: 0.5)
    XCTAssertEqual(iosCollapsedChevronFrame.width, 14, accuracy: 0.5)
    XCTAssertEqual(iosCollapsedChevronFrame.height, 14, accuracy: 0.5)
    XCTAssertEqual(iosCollapsedButtonFrame.maxX - iosCollapsedChevronFrame.maxX, 1, accuracy: 0.5)

    try clickCenter(of: iosCollapsed.buttonID, in: iosRenderer, backend: iosBackend, timestamp: 1.0)
    let iosExpanded = try disclosureHeaderButton(labeled: "Section Notes", in: iosBackend)
    let iosExpandedCard = try XCTUnwrap(
      findAncestor(of: iosExpanded.buttonID, in: iosBackend) { _, kind, props in
        kind == .container && props.clipped
      }
    )
    let iosExpandedCardFrame = try rootFrame(iosExpandedCard.0, iosBackend)
    let iosExpandedButtonFrame = try rootFrame(iosExpanded.buttonID, iosBackend)
    let iosExpandedLabelFrame = try rootFrame(iosExpanded.labelID, iosBackend)
    let iosExpandedBody = try XCTUnwrap(iosBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Card body content."
    })
    let iosExpandedBodyFrame = try rootFrame(iosExpandedBody.key, iosBackend)
    XCTAssertEqual(iosExpanded.chevronProps.imagePath, "sf://chevron.down")
    XCTAssertEqual(iosExpandedCardFrame.width, 136, accuracy: 0.5)
    XCTAssertEqual(iosExpandedCardFrame.height, 68, accuracy: 0.5)
    XCTAssertEqual(iosExpandedButtonFrame.minY, iosCollapsedButtonFrame.minY, accuracy: 0.5)
    XCTAssertEqual(iosExpandedBodyFrame.minX, iosExpandedLabelFrame.minX, accuracy: 0.5)
    XCTAssertLessThanOrEqual(iosExpandedBodyFrame.maxY, iosExpandedCardFrame.maxY)

    // 2. Native-hosted mobile stays at natural collapsed height (< 40) and grows naturally on expansion.
    let (nativeRenderer, nativeBackend) = mountNative(
      DirectBoundedDisclosureCardHost(initialExpanded: false, width: 136, maxHeight: 68),
      configure: { env in
        env.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      }
    )
    defer { nativeRenderer.unmount() }

    let nativeCollapsed = try disclosureHeaderButton(labeled: "Section Notes", in: nativeBackend)
    let nativeCollapsedCard = try XCTUnwrap(
      findAncestor(of: nativeCollapsed.buttonID, in: nativeBackend) { _, kind, props in
        kind == .container && props.clipped
      }
    )
    let nativeCollapsedCardFrame = try rootFrame(nativeCollapsedCard.0, nativeBackend)
    let nativeCollapsedButtonFrame = try rootFrame(nativeCollapsed.buttonID, nativeBackend)
    let nativeCollapsedChevronFrame = try rootFrame(nativeCollapsed.chevronID, nativeBackend)
    XCTAssertEqual(nativeCollapsedCardFrame.width, 136, accuracy: 0.5)
    XCTAssertLessThan(nativeCollapsedCardFrame.height, 40)
    XCTAssertEqual(nativeCollapsedChevronFrame.width, 14, accuracy: 0.5)
    XCTAssertEqual(nativeCollapsedChevronFrame.height, 14, accuracy: 0.5)
    XCTAssertEqual(nativeCollapsedButtonFrame.maxX - nativeCollapsedChevronFrame.maxX, 1, accuracy: 0.5)

    try clickCenter(of: nativeCollapsed.buttonID, in: nativeRenderer, backend: nativeBackend, timestamp: 2.0)
    let nativeExpanded = try disclosureHeaderButton(labeled: "Section Notes", in: nativeBackend)
    let nativeExpandedCard = try XCTUnwrap(
      findAncestor(of: nativeExpanded.buttonID, in: nativeBackend) { _, kind, props in
        kind == .container && props.clipped
      }
    )
    let nativeExpandedCardFrame = try rootFrame(nativeExpandedCard.0, nativeBackend)
    let nativeExpandedLabelFrame = try rootFrame(nativeExpanded.labelID, nativeBackend)
    let nativeExpandedBody = try XCTUnwrap(nativeBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Card body content."
    })
    XCTAssertEqual(nativeExpanded.chevronProps.imagePath, "sf://chevron.down")
    XCTAssertEqual(nativeExpandedCardFrame.width, 136, accuracy: 0.5)
    XCTAssertGreaterThan(nativeExpandedCardFrame.height, nativeCollapsedCardFrame.height)
    XCTAssertLessThanOrEqual(nativeExpandedCardFrame.height, 68)
    XCTAssertEqual(try rootFrame(nativeExpandedBody.key, nativeBackend).minX, nativeExpandedLabelFrame.minX, accuracy: 0.5)

    // 3. Desktop (.macOS27) retains leading 11x11 glyph in 14x14 box and 18pt expanded content indent.
    let (macRenderer, macBackend) = mountNative(
      DirectBoundedDisclosureCardHost(initialExpanded: false, width: 136, maxHeight: 68),
      configure: { $0.configureAppearance(.macOS27) }
    )
    defer { macRenderer.unmount() }

    let macCollapsed = try disclosureHeaderButton(labeled: "Section Notes", in: macBackend)
    let macCollapsedButtonFrame = try rootFrame(macCollapsed.buttonID, macBackend)
    let macCollapsedLabelFrame = try rootFrame(macCollapsed.labelID, macBackend)
    let macCollapsedChevronFrame = try rootFrame(macCollapsed.chevronID, macBackend)
    XCTAssertLessThanOrEqual(macCollapsedChevronFrame.maxX, macCollapsedLabelFrame.minX)
    XCTAssertEqual(macCollapsedChevronFrame.width, 11, accuracy: 0.5)
    XCTAssertEqual(macCollapsedChevronFrame.height, 11, accuracy: 0.5)
    XCTAssertEqual(macCollapsedChevronFrame.minX - macCollapsedButtonFrame.minX, 1.5, accuracy: 0.5)
    XCTAssertEqual(macCollapsedLabelFrame.minX - macCollapsedButtonFrame.minX, 20, accuracy: 0.5)

    try clickCenter(of: macCollapsed.buttonID, in: macRenderer, backend: macBackend, timestamp: 3.0)
    let macExpanded = try disclosureHeaderButton(labeled: "Section Notes", in: macBackend)
    let macExpandedButtonFrame = try rootFrame(macExpanded.buttonID, macBackend)
    let macExpandedBody = try XCTUnwrap(macBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Card body content."
    })
    XCTAssertEqual(macExpanded.chevronProps.imagePath, "sf://chevron.down")
    XCTAssertEqual(try rootFrame(macExpandedBody.key, macBackend).minX - macExpandedButtonFrame.minX, 18, accuracy: 0.5)
  }
}
