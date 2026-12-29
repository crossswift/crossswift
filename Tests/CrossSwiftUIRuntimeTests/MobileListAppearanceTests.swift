import XCTest
@testable import CrossSwiftUIRuntime

private enum SampleListRoute: String, Hashable {
  case buttons
  case menus
}

private struct ValueNavigationListHost: View {
  @State private var path: [SampleListRoute] = []
  @State private var searchText = ""
  let spacing: ListSectionSpacing
  let hideBackground: Bool

  var body: some View {
    NavigationStack(path: $path) {
      List {
        Section {
          VStack(alignment: .leading, spacing: 6) {
            Text("Overview Title")
              .font(.headline)
            Text("Overview subtitle")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          .padding(.vertical, 4)
        }

        Section {
          NavigationLink(value: SampleListRoute.buttons) {
            catalogRow(
              title: "Buttons & Styles",
              subtitle: "Prominent, bordered & sizes",
              count: 5,
              verticalPadding: 4
            )
          }
          NavigationLink(value: SampleListRoute.menus) {
            catalogRow(
              title: "Menus & ControlGroup",
              subtitle: "Pull-down menus & sections",
              count: 3,
              verticalPadding: 4
            )
          }
        } header: {
          Label("Actions", systemImage: "hand.tap.fill")
        }

        Section {
          NavigationLink(value: nil as SampleListRoute?) {
            Text("Disabled Route")
          }
        } header: {
          Text("Preview")
        } footer: {
          Text("Section footer note")
        }
      }
      .listStyle(.insetGrouped)
      .listSectionSpacing(spacing)
      .scrollContentBackground(hideBackground ? .hidden : .visible)
      .navigationTitle("Catalog")
      .searchable(
        text: $searchText,
        placement: .navigationBarDrawer(displayMode: .always),
        prompt: "Search components…"
      )
      .navigationDestination(for: SampleListRoute.self) { route in
        Text(verbatim: "Detail: \(route.rawValue)")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .tint(.blue)
  }

  private func catalogRow(
    title: String,
    subtitle: String,
    count: Int,
    verticalPadding: CGFloat
  ) -> some View {
    HStack(spacing: 12) {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(Color.orange)
        .frame(width: 30, height: 30)

      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title)
          .font(.body.weight(.medium))
          .foregroundStyle(.primary)
        Text(verbatim: subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }

      Spacer(minLength: 6)

      Text(verbatim: "\(count)")
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
    }
    .padding(.vertical, verticalPadding)
  }
}

private struct DestinationLinkListHost: View {
  var body: some View {
    NavigationStack {
      List {
        Section("Scenarios") {
          NavigationLink {
            Text("Pushed Destination")
          } label: {
            Label("Open Scenario", systemImage: "arrow.triangle.branch")
          }
        }
      }
      .listStyle(.insetGrouped)
      .listSectionSpacing(.compact)
      .navigationTitle("Flows")
    }
    .tint(.blue)
  }
}

private struct EmbeddedControlsListHost: View {
  @State private var selectedMode = 0
  let onChipTap: () -> Void
  let onModeChange: (Int) -> Void

  var body: some View {
    let binding = Binding<Int>(
      get: { selectedMode },
      set: { newValue in
        selectedMode = newValue
        onModeChange(newValue)
      }
    )
    List {
      Section("Controls") {
        Button("Quick Chip") {
          onChipTap()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)

        Picker("Mode", selection: binding) {
          Text("Light").tag(0)
          Text("Dark").tag(1)
        }
        .pickerStyle(.segmented)
      }
    }
    .listStyle(.insetGrouped)
  }
}

final class MobileListAppearanceTests: XCTestCase {
  private let mobileViewport = Size(width: 402, height: 874)

  @MainActor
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
  private func clickCenter(
    of id: NativeNodeID,
    in renderer: NativeRenderer,
    backend: FakeNativeBackend,
    timestamp: Double = 1
  ) throws {
    let rect = try rootFrame(id, backend)
    let point = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.1))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func descendants(
    of parentID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [(NativeNodeID, NativeNodeKind, NativeNodeProps)] {
    var result: [(NativeNodeID, NativeNodeKind, NativeNodeProps)] = []
    var stack = backend.childrenByParent[parentID] ?? []
    while let current = stack.popLast() {
      if let entry = backend.liveNodes[current] {
        result.append((current, entry.kind, entry.props))
        stack.append(contentsOf: backend.childrenByParent[current] ?? [])
      }
    }
    return result
  }

  @MainActor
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

  @MainActor
  private func placeholderOverlay(
    for textFieldID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> (NativeNodeID, NativeNodeProps)? {
    guard let parentID = backend.childrenByParent.first(where: { $0.value.contains(textFieldID) })?.key,
      let siblings = backend.childrenByParent[parentID],
      let tfIdx = siblings.firstIndex(of: textFieldID),
      tfIdx + 1 < siblings.count
    else {
      return nil
    }
    let candidateID = siblings[tfIdx + 1]
    guard let candidate = backend.liveNodes[candidateID],
      candidate.kind == .text,
      !candidate.props.hitTesting
    else {
      return nil
    }
    return (candidateID, candidate.props)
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

  @MainActor
  func testIOS27InsetGroupedListCardGeometryDividersHeaderAndColorsLightAndDark() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let view = ValueNavigationListHost(spacing: .compact, hideBackground: false)
      let (renderer, backend) = mountNative(view, configure: { env in
        env.configureHostAppearance(
          default: .macOS27,
          processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
        )
        env.colorScheme = scheme
      })
      defer { renderer.unmount() }

      let expectedBackdropHex: UInt32 = scheme == .dark ? 0x000000 : 0xF2F2F7
      let expectedCardHex: UInt32 = scheme == .dark ? 0x1C1C1E : 0xFFFFFF
      let expectedHeaderHex: UInt32 = scheme == .dark ? 0xEBEBF5 : 0x3C3C43
      let expectedPrimaryHex: UInt32 = scheme == .dark ? 0xFFFFFF : 0x000000

      // 1. Page backdrop below the navigation bar uses #F2F2F7 (light) / #000000 (dark)
      // and spans the full width starting right below the title bar (covering the search drawer too).
      let searchField = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .textField && $0.value.props.accessibilityLabel == "Search components…"
      })
      XCTAssertEqual(searchField.value.props.placeholder, "")
      let (_, searchPlaceholder) = try XCTUnwrap(placeholderOverlay(for: searchField.key, in: backend))
      XCTAssertEqual(searchPlaceholder.text, "Search components…")
      XCTAssertFalse(searchPlaceholder.hitTesting)
      let searchFrame = try rootFrame(searchField.key, backend)
      let backdropNode = try XCTUnwrap(
        findAncestor(of: searchField.key, in: backend) { id, _, props in
          guard let bg = props.background, let rect = try? rootFrame(id, backend) else { return false }
          let resolved = bg.resolve(in: backend.environment)
          let expected = Color(hex: expectedBackdropHex).resolve(in: backend.environment)
          return abs(rect.width - mobileViewport.width) < 0.5
            && abs(Double(resolved.red) - Double(expected.red)) < 0.015
            && abs(Double(resolved.green) - Double(expected.green)) < 0.015
            && abs(Double(resolved.blue) - Double(expected.blue)) < 0.015
        },
        "Expected grouped page backdrop covering area below navigation bar (\(scheme))"
      )
      let backdropFrame = try rootFrame(backdropNode.0, backend)
      XCTAssertLessThanOrEqual(backdropFrame.minY, searchFrame.minY + 0.5)
      XCTAssertEqual(backdropFrame.width, mobileViewport.width, accuracy: 0.5)
      XCTAssertEqual(backdropFrame.maxY, mobileViewport.height, accuracy: 0.5)

      // 2. Locate section cards: 3 clipped continuous-rounded cards with 16pt horizontal inset (370pt wide).
      let buttonsTitle = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Buttons & Styles"
      })
      let menusTitle = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Menus & ControlGroup"
      })
      let overviewTitle = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Overview Title"
      })

      let actionsCard = try XCTUnwrap(
        findAncestor(of: buttonsTitle.key, in: backend) { _, kind, props in
          kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
        },
        "Actions section must sit inside a clipped continuous-rounded card"
      )
      let menusCard = try XCTUnwrap(
        findAncestor(of: menusTitle.key, in: backend) { _, kind, props in
          kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
        }
      )
      XCTAssertEqual(actionsCard.0, menusCard.0, "Rows in the same Section share one continuous card")

      let overviewCard = try XCTUnwrap(
        findAncestor(of: overviewTitle.key, in: backend) { _, kind, props in
          kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
        }
      )
      XCTAssertNotEqual(overviewCard.0, actionsCard.0)

      let actionsCardFrame = try rootFrame(actionsCard.0, backend)
      XCTAssertEqual(actionsCardFrame.minX, 16, accuracy: 0.5)
      XCTAssertEqual(mobileViewport.width - actionsCardFrame.maxX, 16, accuracy: 0.5)
      XCTAssertEqual(actionsCardFrame.width, 370, accuracy: 0.5)

      let actionsCardDescendants = descendants(of: actionsCard.0, in: backend)
      let cardBgShape = try XCTUnwrap(actionsCardDescendants.first { id, kind, props in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.width - actionsCardFrame.width) < 0.5
          && abs(rect.height - actionsCardFrame.height) < 0.5
          && abs(props.cornerRadius - 26) < 0.5
      })
      try assertColor(cardBgShape.2.background, matchesHex: expectedCardHex, in: backend.environment)

      // 3. Multi-row section has exactly 1 inset hairline divider; single-row overview section has 0.
      let actionsDividers = actionsCardDescendants.filter { id, kind, _ in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.height - 1) < 0.2 && rect.width > 200
      }
      XCTAssertEqual(actionsDividers.count, 1, "2-row section should contain exactly 1 inset divider")
      let dividerFrame = try rootFrame(actionsDividers[0].0, backend)
      XCTAssertEqual(dividerFrame.minX, actionsCardFrame.minX + 16, accuracy: 0.5)
      XCTAssertEqual(actionsCardFrame.maxX - dividerFrame.maxX, 16, accuracy: 0.5)

      let overviewDividers = descendants(of: overviewCard.0, in: backend).filter { id, kind, _ in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.height - 1) < 0.2 && rect.width > 200
      }
      XCTAssertEqual(overviewDividers.count, 0, "Single-row section must not emit a divider")

      // 4. Section header text is gray and inset to match row content leading edge (16 + 16 = 32pt).
      let actionsHeader = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Actions"
      })
      let actionsHeaderFrame = try rootFrame(actionsHeader.key, backend)
      XCTAssertGreaterThanOrEqual(actionsHeaderFrame.minX, 32 - 0.5)
      XCTAssertLessThan(actionsHeaderFrame.maxY, actionsCardFrame.minY)
      try assertColor(
        actionsHeader.value.props.foreground,
        matchesHex: expectedHeaderHex,
        expectedOpacity: 0.60,
        in: backend.environment
      )

      // 5. NavigationLink keeps original content colors, has NO gray capsule fill, and shows a trailing gray chevron.
      let buttonsNavBtn = try XCTUnwrap(
        findAncestor(of: buttonsTitle.key, in: backend) { _, kind, _ in kind == .button }
      )
      XCTAssertNil(buttonsNavBtn.2.background, "InsetGrouped NavigationLink must not paint a capsule background")
      XCTAssertEqual(buttonsNavBtn.2.cornerRadius, 0, accuracy: 0.01)

      let navKids = descendants(of: buttonsNavBtn.0, in: backend)
      let capsuleBackgrounds = navKids.filter { id, kind, props in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return rect.width > 120 && props.cornerRadius > 8 && (props.background?.opacity ?? 0) > 0.01
      }
      XCTAssertTrue(capsuleBackgrounds.isEmpty, "NavigationLink must not render a bordered gray capsule")

      try assertColor(buttonsTitle.value.props.foreground, matchesHex: expectedPrimaryHex, in: backend.environment)

      let buttonsRowFrame = try rootFrame(buttonsNavBtn.0, backend)
      let chevron = try XCTUnwrap(navKids.first { id, kind, props in
        guard kind == .path, !props.pathCommands.isEmpty, let rect = try? rootFrame(id, backend) else {
          return false
        }
        return rect.minX > buttonsRowFrame.maxX - 24
      }, "Expected trailing chevron path inside NavigationLink row")
      let chevronColor = chevron.2.background ?? chevron.2.borderColor
      try assertColor(
        chevronColor,
        matchesHex: expectedHeaderHex,
        expectedOpacity: scheme == .dark ? 0.36 : 0.34,
        in: backend.environment
      )
      let chevronFrame = try rootFrame(chevron.0, backend)
      let titleFrame = try rootFrame(buttonsTitle.key, backend)
      XCTAssertGreaterThan(chevronFrame.minX, titleFrame.maxX)

      // Row slot height (between card top and divider) naturally reflects icon + body + caption + insets (~70pt).
      let firstRowSlotHeight = dividerFrame.minY - actionsCardFrame.minY
      XCTAssertGreaterThanOrEqual(firstRowSlotHeight, 64)
      XCTAssertLessThanOrEqual(firstRowSlotHeight, 84)
    }
  }

  @MainActor
  func testIOS27InsetGroupedNavigationLinkInteractionValueAndDestinationAndDisabled() async throws {
    // 1. Value-based NavigationLink pushes via navigationDestination(for:); disabled link stays inactive.
    let (renderer, backend) = mountNative(
      ValueNavigationListHost(spacing: .compact, hideBackground: false),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { renderer.unmount() }

    let disabledText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Disabled Route"
    })
    let disabledBtn = try XCTUnwrap(
      findAncestor(of: disabledText.key, in: backend) { _, kind, _ in kind == .button }
    )
    XCTAssertFalse(disabledBtn.2.enabled)
    try clickCenter(of: disabledBtn.0, in: renderer, backend: backend, timestamp: 1)
    XCTAssertNil(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text.hasPrefix("Detail:") })

    let menusText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Menus & ControlGroup"
    })
    let menusBtn = try XCTUnwrap(
      findAncestor(of: menusText.key, in: backend) { _, kind, _ in kind == .button }
    )
    try clickCenter(of: menusBtn.0, in: renderer, backend: backend, timestamp: 2)
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Detail: menus" },
      "Clicking iOS 27 insetGrouped NavigationLink(value:) must push its destination"
    )

    // 2. Destination-closure NavigationLink pushes its destination view.
    let (destRenderer, destBackend) = mountNative(
      DestinationLinkListHost(),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { destRenderer.unmount() }

    let scenarioText = try XCTUnwrap(destBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Open Scenario"
    })
    let scenarioBtn = try XCTUnwrap(
      findAncestor(of: scenarioText.key, in: destBackend) { _, kind, _ in kind == .button }
    )
    try clickCenter(of: scenarioBtn.0, in: destRenderer, backend: destBackend, timestamp: 1)
    XCTAssertTrue(
      destBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Pushed Destination" }
    )
  }

  @MainActor
  func testIOS27InsetGroupedRowHeightTracksFontAndVerticalPaddingNaturally() async throws {
    let view = List {
      Section {
        NavigationLink("Single Line") { Text("A") }

        NavigationLink { Text("B") } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text("Compact Two-Line").font(.body)
            Text("Subtitle").font(.caption)
          }
          .padding(.vertical, 1)
        }

        NavigationLink { Text("C") } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text("Comfortable Two-Line").font(.body)
            Text("Subtitle").font(.caption)
          }
          .padding(.vertical, 6)
        }

        NavigationLink { Text("D") } label: {
          Text("Large Headline")
            .font(.system(size: 34, weight: .bold))
        }
      }
    }
    .listStyle(.insetGrouped)

    let (renderer, backend) = mountNative(view, configure: { $0.configureAppearance(.iOS27) })
    defer { renderer.unmount() }

    let card = try XCTUnwrap(backend.liveNodes.first { _, node in
      node.kind == .container && node.props.clipped && abs(node.props.cornerRadius - 26) < 0.5
    })
    let cardFrame = try rootFrame(card.key, backend)
    let dividers = try descendants(of: card.key, in: backend)
      .filter { id, kind, _ in
        guard kind == .shape, let r = try? rootFrame(id, backend) else { return false }
        return abs(r.height - 1) < 0.2 && r.width > 200
      }
      .map { try rootFrame($0.0, backend) }
      .sorted { $0.minY < $1.minY }
    XCTAssertEqual(dividers.count, 3)

    let singleLineHeight = dividers[0].minY - cardFrame.minY
    let compactTwoLineHeight = dividers[1].minY - dividers[0].maxY
    let comfortableTwoLineHeight = dividers[2].minY - dividers[1].maxY
    let largeFontHeight = cardFrame.maxY - dividers[2].maxY

    XCTAssertEqual(singleLineHeight, 52, accuracy: 0.5)
    XCTAssertGreaterThan(compactTwoLineHeight, singleLineHeight)
    XCTAssertGreaterThan(comfortableTwoLineHeight, compactTwoLineHeight + 8)
    XCTAssertGreaterThan(largeFontHeight, singleLineHeight + 10)
  }

  @MainActor
  func testIOS27InsetGroupedListSectionSpacingAndScrollContentBackgroundHidden() async throws {
    func measureHeaderlessCardGap(spacing: ListSectionSpacing) throws -> Double {
      let view = List {
        Section { Text("Group One") }
        Section { Text("Group Two") }
      }
      .listStyle(.insetGrouped)
      .listSectionSpacing(spacing)

      let (renderer, backend) = mountNative(view, configure: { $0.configureAppearance(.iOS27) })
      defer { renderer.unmount() }

      let one = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Group One" })
      let two = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Group Two" })
      let card1 = try XCTUnwrap(findAncestor(of: one.key, in: backend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      })
      let card2 = try XCTUnwrap(findAncestor(of: two.key, in: backend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      })
      return try rootFrame(card2.0, backend).minY - rootFrame(card1.0, backend).maxY
    }

    let zeroGap = try measureHeaderlessCardGap(spacing: .custom(0))
    let compactGap = try measureHeaderlessCardGap(spacing: .compact)
    let defaultGap = try measureHeaderlessCardGap(spacing: .default)
    let customLargeGap = try measureHeaderlessCardGap(spacing: .custom(36))

    XCTAssertEqual(zeroGap, 0, accuracy: 0.5)
    XCTAssertEqual(compactGap, 8, accuracy: 0.5)
    XCTAssertEqual(defaultGap, 24, accuracy: 0.5)
    XCTAssertEqual(customLargeGap, 36, accuracy: 0.5)
    XCTAssertLessThan(zeroGap, compactGap)
    XCTAssertLessThan(compactGap, defaultGap)
    XCTAssertLessThan(defaultGap, customLargeGap)

    // .scrollContentBackground(.hidden) clears both the List and NavigationStack grouped backdrop.
    let (hiddenRenderer, hiddenBackend) = mountNative(
      ValueNavigationListHost(spacing: .compact, hideBackground: true),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .light
      }
    )
    defer { hiddenRenderer.unmount() }

    let hasGroupedBackdrop = hiddenBackend.liveNodes.values.contains { node in
      guard let bg = node.props.background, bg.opacity > 0.5 else { return false }
      let resolved = bg.resolve(in: hiddenBackend.environment)
      let expected = Color(hex: 0xF2F2F7).resolve(in: hiddenBackend.environment)
      return abs(Double(resolved.red) - Double(expected.red)) < 0.015
        && abs(Double(resolved.green) - Double(expected.green)) < 0.015
        && abs(Double(resolved.blue) - Double(expected.blue)) < 0.015
    }
    XCTAssertFalse(hasGroupedBackdrop, ".scrollContentBackground(.hidden) must suppress #F2F2F7 backdrop")
  }

  @MainActor
  func testProtectsMacOS27UnconfiguredOtherListStylesNonListNavigationLinkAndEmbeddedControls() async throws {
    // 1. macOS 27 and unconfigured environments must not activate iOS 27 insetGrouped chrome.
    for configure in [
      { (env: inout EnvironmentValues) in env.configureAppearance(.macOS27) },
      { (_: inout EnvironmentValues) in },
      { (env: inout EnvironmentValues) in
        env.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      },
    ] {
      let (renderer, backend) = mountNative(
        DestinationLinkListHost(),
        configure: configure
      )
      defer { renderer.unmount() }

      let hasIOS27Card = backend.liveNodes.values.contains { node in
        node.kind == .container && node.props.clipped && abs(node.props.cornerRadius - 26) < 0.5
      }
      XCTAssertFalse(hasIOS27Card)
    }

    // 2. Other list styles under configured iOS 27 (.plain, .grouped, .inset, .automatic) stay untouched.
    for style in [ListStyle.plain, .grouped, .inset, .automatic] {
      let view = NavigationStack {
        List {
          Section("Items") {
            NavigationLink("Row") { Text("Dest") }
          }
        }
        .listStyle(style)
      }
      let (renderer, backend) = mountNative(view, configure: { $0.configureAppearance(.iOS27) })
      defer { renderer.unmount() }

      let hasIOS27Card = backend.liveNodes.values.contains { node in
        node.kind == .container && node.props.clipped && abs(node.props.cornerRadius - 26) < 0.5
      }
      XCTAssertFalse(hasIOS27Card)
    }

    // 3. Non-list NavigationLink keeps standard button appearance without list chevron.
    let nonListView = NavigationStack {
      VStack {
        NavigationLink("Standalone Link") { Text("Dest") }
      }
      .listStyle(.insetGrouped)
    }
    let (nonListRenderer, nonListBackend) = mountNative(
      nonListView,
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { nonListRenderer.unmount() }

    let standaloneText = try XCTUnwrap(nonListBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Standalone Link"
    })
    let standaloneBtn = try XCTUnwrap(
      findAncestor(of: standaloneText.key, in: nonListBackend) { _, kind, _ in kind == .button }
    )
    let standalonePaths = descendants(of: standaloneBtn.0, in: nonListBackend).filter { $0.1 == .path }
    XCTAssertTrue(standalonePaths.isEmpty, "Non-list NavigationLink must not gain a list chevron")

    // 4. Embedded Button and Picker inside an iOS 27 insetGrouped List keep normal styling & interaction.
    var chipTapped = false
    var pickedMode = 0
    let (controlsRenderer, controlsBackend) = mountNative(
      EmbeddedControlsListHost(
        onChipTap: { chipTapped = true },
        onModeChange: { pickedMode = $0 }
      ),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { controlsRenderer.unmount() }

    let chipText = try XCTUnwrap(controlsBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Quick Chip"
    })
    let chipBtn = try XCTUnwrap(
      findAncestor(of: chipText.key, in: controlsBackend) { _, kind, _ in kind == .button }
    )
    let chipHasCapsule = descendants(of: chipBtn.0, in: controlsBackend).contains { _, kind, props in
      kind == .shape && props.cornerRadius >= 12 && (props.background?.opacity ?? 0) > 0.05
    }
    XCTAssertTrue(chipHasCapsule, "Bordered button inside insetGrouped List keeps its capsule fill")
    try clickCenter(of: chipBtn.0, in: controlsRenderer, backend: controlsBackend, timestamp: 1)
    XCTAssertTrue(chipTapped)

    let darkSegment = try XCTUnwrap(
      controlsBackend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Dark" && $0.value.props.opacity > 0.5
      } ?? controlsBackend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Dark"
      }
    )
    try clickCenter(of: darkSegment.key, in: controlsRenderer, backend: controlsBackend, timestamp: 2)
    XCTAssertEqual(pickedMode, 1)

    // 5. Live appearance switch (.macOS27 -> .iOS27 -> .macOS27) toggles insetGrouped styling cleanly.
    let (switchRenderer, switchBackend) = mountNative(
      DestinationLinkListHost(),
      configure: { $0.configureAppearance(.macOS27) }
    )
    defer { switchRenderer.unmount() }

    XCTAssertFalse(switchBackend.liveNodes.values.contains {
      $0.kind == .container && $0.props.clipped && abs($0.props.cornerRadius - 26) < 0.5
    })

    switchBackend.environment.crossSwiftUIAppearance = .iOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()
    XCTAssertTrue(switchBackend.liveNodes.values.contains {
      $0.kind == .container && $0.props.clipped && abs($0.props.cornerRadius - 26) < 0.5
    })

    switchBackend.environment.crossSwiftUIAppearance = .macOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()
    XCTAssertFalse(switchBackend.liveNodes.values.contains {
      $0.kind == .container && $0.props.clipped && abs($0.props.cornerRadius - 26) < 0.5
    })
  }
}
