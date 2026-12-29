import XCTest
@testable import CrossSwiftUIRuntime

private struct ReleaseFormHost: View {
  @State private var version = "2.7.0"
  @State private var tag = "rc.1"
  @State private var notifyTeam = true
  let spacing: ListSectionSpacing
  let hideBackground: Bool
  let onPublish: () -> Void

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Version", text: $version)
          TextField("Tag", text: $tag)
        } header: {
          Text("Release Info")
        } footer: {
          Text("Tagged builds publish automatically.")
        }

        Section("Options") {
          Toggle("Notify Team", isOn: $notifyTeam)
        }

        Section {
          Button {
            onPublish()
          } label: {
            Text("Publish Release")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets())
        }
      }
      .listSectionSpacing(spacing)
      .scrollContentBackground(hideBackground ? .hidden : .visible)
      .navigationTitle("Release Form")
    }
    .tint(.blue)
  }
}

private struct InteractiveFocusFormHost: View {
  @State private var version = "1.0"
  @State private var autoDeploy = false
  @FocusState private var versionFocused: Bool
  let onVersionChange: (String) -> Void
  let onFocusChange: (Bool) -> Void
  let onDeployChange: (Bool) -> Void

  var body: some View {
    let versionBinding = Binding<String>(
      get: { version },
      set: {
        version = $0
        onVersionChange($0)
      }
    )
    let deployBinding = Binding<Bool>(
      get: { autoDeploy },
      set: {
        autoDeploy = $0
        onDeployChange($0)
      }
    )
    NavigationStack {
      Form {
        Section("Metadata") {
          TextField("Release Version", text: versionBinding)
            .focused($versionFocused)
          Toggle("Auto Deploy", isOn: deployBinding)
          NavigationLink("Release Checklist") {
            Text("Checklist Detail")
          }
        }
        Section {
          Button("Focus Version") {
            versionFocused = true
          }
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets())
        }
      }
      .onChange(of: versionFocused) { _, focused in
        onFocusChange(focused)
      }
    }
    .tint(.blue)
  }
}

private struct ValidationToggleFormHost: View {
  @State private var acceptedTerms = false
  let hasAttemptedSubmit: Bool
  let stackSpacing: Double
  let onToggleChange: (Bool) -> Void

  private var termsError: String? {
    acceptedTerms ? nil : "Confirm HIG & accessibility audit to submit."
  }

  var body: some View {
    let binding = Binding<Bool>(
      get: { acceptedTerms },
      set: {
        acceptedTerms = $0
        onToggleChange($0)
      }
    )
    Form {
      Section("Release Notes & Compliance") {
        VStack(alignment: .leading, spacing: stackSpacing) {
          Toggle("Confirm HIG & accessibility audit", isOn: binding)
            .tint(.blue)

          if hasAttemptedSubmit, let error = termsError {
            Label(error, systemImage: "exclamationmark.circle.fill")
              .font(.caption)
              .foregroundStyle(.red)
          }
        }

        VStack(alignment: .leading, spacing: stackSpacing) {
          Text("Confirm HIG & accessibility audit")
        }
      }
    }
  }
}

final class MobileFormAppearanceTests: XCTestCase {
  private let mobileViewport = Size(width: 402, height: 874)

  @MainActor
  private func mountNative(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size? = nil,
    leafMeasurer: (any LeafMeasurer)? = nil
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = leafMeasurer ?? DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size ?? mobileViewport)
    renderer.mount()
    return (renderer, backend)
  }

  private func makeAvailableWidthMeasurer() -> DeterministicLeafMeasurer {
    DeterministicLeafMeasurer(singleLineTextMeasurer: { text, font in
      let advancePerChar = Double(font.size) * (8.0 / 17.0)
      let lineHeight = Double(font.size) * (20.0 / 17.0)
      return Size(width: Double(text.count) * advancePerChar, height: lineHeight)
    })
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
  func testIOS27GroupedFormCardGeometryDividersHeaderAndColorsLightAndDark() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let view = ReleaseFormHost(spacing: .default, hideBackground: false, onPublish: {})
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

      // 1. Page backdrop below navigation bar uses systemGroupedBackground (#F2F2F7 light / #000000 dark).
      let versionField = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .textField && $0.value.props.accessibilityLabel == "Version"
      })
      let tagField = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .textField && $0.value.props.accessibilityLabel == "Tag"
      })
      XCTAssertEqual(versionField.value.props.placeholder, "")
      XCTAssertEqual(tagField.value.props.placeholder, "")
      XCTAssertNil(placeholderOverlay(for: versionField.key, in: backend))
      XCTAssertNil(placeholderOverlay(for: tagField.key, in: backend))
      let backdropNode = try XCTUnwrap(
        findAncestor(of: versionField.key, in: backend) { id, _, props in
          guard let bg = props.background, let rect = try? rootFrame(id, backend) else { return false }
          let resolved = bg.resolve(in: backend.environment)
          let expected = Color(hex: expectedBackdropHex).resolve(in: backend.environment)
          return abs(rect.width - mobileViewport.width) < 0.5
            && abs(Double(resolved.red) - Double(expected.red)) < 0.015
            && abs(Double(resolved.green) - Double(expected.green)) < 0.015
            && abs(Double(resolved.blue) - Double(expected.blue)) < 0.015
        },
        "Expected grouped form backdrop covering page width (\(scheme))"
      )
      let backdropFrame = try rootFrame(backdropNode.0, backend)
      XCTAssertEqual(backdropFrame.width, mobileViewport.width, accuracy: 0.5)
      XCTAssertEqual(backdropFrame.maxY, mobileViewport.height, accuracy: 0.5)

      // 2. First grouped card: x=16, width=370, height=104 (two 52pt rows), cornerRadius=26, no outer border.
      let firstCard = try XCTUnwrap(
        findAncestor(of: versionField.key, in: backend) { _, kind, props in
          kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
        },
        "Grouped form section must sit inside a clipped 26pt continuous-rounded card"
      )
      let tagCard = try XCTUnwrap(
        findAncestor(of: tagField.key, in: backend) { _, kind, props in
          kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
        }
      )
      XCTAssertEqual(firstCard.0, tagCard.0, "Rows in the same Section share one grouped card")

      let firstCardFrame = try rootFrame(firstCard.0, backend)
      XCTAssertEqual(firstCardFrame.minX, 16, accuracy: 0.5)
      XCTAssertEqual(mobileViewport.width - firstCardFrame.maxX, 16, accuracy: 0.5)
      XCTAssertEqual(firstCardFrame.width, 370, accuracy: 0.5)
      XCTAssertEqual(firstCardFrame.height, 104, accuracy: 0.5)

      let firstCardDescendants = descendants(of: firstCard.0, in: backend)
      let cardBgShape = try XCTUnwrap(firstCardDescendants.first { id, kind, props in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.width - firstCardFrame.width) < 0.5
          && abs(rect.height - firstCardFrame.height) < 0.5
          && abs(props.cornerRadius - 26) < 0.5
      })
      try assertColor(cardBgShape.2.background, matchesHex: expectedCardHex, in: backend.environment)
      XCTAssertEqual(cardBgShape.2.borderWidth, 0, accuracy: 0.01)

      let strokedCardBorders = firstCardDescendants.filter { id, kind, props in
        guard kind == .shape, props.borderWidth > 0, let rect = try? rootFrame(id, backend) else {
          return false
        }
        return abs(rect.width - firstCardFrame.width) < 1.0
          && abs(rect.height - firstCardFrame.height) < 1.0
      }
      XCTAssertTrue(strokedCardBorders.isEmpty, "iOS 27 grouped card must not draw an outer stroke border")

      // Row content is horizontally inset by 20pt (16 + 20 = 36pt).
      let versionFrame = try rootFrame(versionField.key, backend)
      XCTAssertGreaterThanOrEqual(versionFrame.minX, 36 - 0.5)
      XCTAssertGreaterThanOrEqual(firstCardFrame.maxX - versionFrame.maxX, 20 - 0.5)

      // 3. Exactly 1 inset hairline divider at y = card.minY + 52, x = 36, width = 330, height = 1.
      let firstCardDividers = firstCardDescendants.filter { id, kind, _ in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.height - 1) < 0.2 && rect.width > 200
      }
      XCTAssertEqual(firstCardDividers.count, 1, "2-row section should emit exactly 1 hairline divider")
      let dividerFrame = try rootFrame(firstCardDividers[0].0, backend)
      XCTAssertEqual(dividerFrame.minX, 36, accuracy: 0.5)
      XCTAssertEqual(dividerFrame.width, 330, accuracy: 0.5)
      XCTAssertEqual(dividerFrame.minY, firstCardFrame.minY + 52, accuracy: 0.5)
      XCTAssertFalse(firstCardDividers[0].2.hitTesting)

      // Single-row Options section has 0 dividers and 52pt height.
      let notifyText = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Notify Team"
      })
      let optionsCard = try XCTUnwrap(
        findAncestor(of: notifyText.key, in: backend) { _, kind, props in
          kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
        }
      )
      XCTAssertNotEqual(optionsCard.0, firstCard.0)
      let optionsCardFrame = try rootFrame(optionsCard.0, backend)
      XCTAssertEqual(optionsCardFrame.height, 52, accuracy: 0.5)
      let notifyFrame = try rootFrame(notifyText.key, backend)
      XCTAssertEqual(notifyFrame.minX, 36, accuracy: 0.5)
      let optionsDividers = descendants(of: optionsCard.0, in: backend).filter { id, kind, _ in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.height - 1) < 0.2 && rect.width > 200
      }
      XCTAssertTrue(optionsDividers.isEmpty, "Single-row section must not emit a divider")

      // 4. Section header is 17pt secondary at x=36, 8pt above its card.
      let releaseHeader = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Release Info"
      })
      let releaseHeaderFrame = try rootFrame(releaseHeader.key, backend)
      XCTAssertEqual(releaseHeaderFrame.minX, 36, accuracy: 0.5)
      XCTAssertEqual(firstCardFrame.minY - releaseHeaderFrame.maxY, 8, accuracy: 0.5)
      XCTAssertEqual(Double(releaseHeader.value.props.font?.size ?? 0), 17, accuracy: 0.1)
      try assertColor(
        releaseHeader.value.props.foreground,
        matchesHex: expectedHeaderHex,
        expectedOpacity: 0.60,
        in: backend.environment
      )

      // Section footer aligns to x=36 and separates from next section by 20pt.
      let footerText = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Tagged builds publish automatically."
      })
      let optionsHeader = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Options"
      })
      let footerFrame = try rootFrame(footerText.key, backend)
      let optionsHeaderFrame = try rootFrame(optionsHeader.key, backend)
      XCTAssertEqual(footerFrame.minX, 36, accuracy: 0.5)
      XCTAssertEqual(optionsHeaderFrame.minY - footerFrame.maxY, 20, accuracy: 0.5)

      // 5. Clearing an iOS 27 grouped Form field reveals the composed outer placeholder overlay
      // while keeping native placeholder empty (no duplicate native + composed hints).
      renderer.dispatchTextChanged(versionField.key, text: "")
      renderer.renderIfNeeded()
      XCTAssertEqual(backend.liveNodes[versionField.key]?.props.placeholder, "")
      let (_, versionPlaceholder) = try XCTUnwrap(placeholderOverlay(for: versionField.key, in: backend))
      XCTAssertEqual(versionPlaceholder.text, "Version")
      XCTAssertFalse(versionPlaceholder.hitTesting)
    }
  }

  @MainActor
  func testIOS27GroupedFormClearRowBackgroundStandaloneButtonCustomBackgroundAndSeparators() async throws {
    // 1. Standalone action button row with .listRowBackground(Color.clear) + .listRowInsets(EdgeInsets()).
    var published = false
    let (renderer, backend) = mountNative(
      ReleaseFormHost(spacing: .default, hideBackground: false, onPublish: { published = true }),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .dark
      }
    )
    defer { renderer.unmount() }

    let publishText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Publish Release"
    })
    let publishButton = try XCTUnwrap(
      findAncestor(of: publishText.key, in: backend) { _, kind, _ in kind == .button }
    )
    let publishCardAncestor = findAncestor(of: publishButton.0, in: backend) { _, kind, props in
      kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
    }
    XCTAssertNil(
      publishCardAncestor,
      "Action button row with .listRowBackground(Color.clear) must not sit inside a grouped card"
    )
    let borderedAncestor = findAncestor(of: publishButton.0, in: backend) { _, _, props in
      props.borderWidth > 0
    }
    XCTAssertNil(borderedAncestor, "Standalone action button row must not carry an extra card border")

    let publishButtonFrame = try rootFrame(publishButton.0, backend)
    XCTAssertEqual(publishButtonFrame.minX, 16, accuracy: 0.5)
    XCTAssertEqual(publishButtonFrame.width, 370, accuracy: 0.5)
    XCTAssertEqual(publishButtonFrame.height, 50, accuracy: 0.5)

    try clickCenter(of: publishButton.0, in: renderer, backend: backend, timestamp: 1)
    XCTAssertTrue(published, "Standalone prominent action button inside iOS 27 Form must stay interactive")

    // 2. Section-level .listRowBackground(Color.clear), custom row background, mixed section, and hidden separator.
    let customForm = Form {
      Section {
        Button("Section Clear Action") {}
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
      }
      .listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets())

      Section("Mixed & Custom") {
        Text("Tinted Row")
          .listRowBackground(Color(hex: 0x0088FF, opacity: 0.25))
          .listRowSeparator(.hidden, edges: .bottom)
        Text("Default Row")
        Text("Detached Row")
          .listRowBackground(Color.clear)
      }
    }
    let (customRenderer, customBackend) = mountNative(
      customForm,
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .light
      }
    )
    defer { customRenderer.unmount() }

    let sectionClearText = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Section Clear Action"
    })
    let sectionClearCard = findAncestor(of: sectionClearText.key, in: customBackend) { _, kind, props in
      kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
    }
    XCTAssertNil(sectionClearCard, "Section-level .listRowBackground(Color.clear) removes card container")

    let tintedText = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Tinted Row"
    })
    let defaultText = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Default Row"
    })
    let detachedText = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Detached Row"
    })

    let tintedCard = try XCTUnwrap(
      findAncestor(of: tintedText.key, in: customBackend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      }
    )
    let defaultCard = try XCTUnwrap(
      findAncestor(of: defaultText.key, in: customBackend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      }
    )
    XCTAssertEqual(tintedCard.0, defaultCard.0, "Adjacent non-clear rows share one 26pt grouped card")

    let detachedCard = findAncestor(of: detachedText.key, in: customBackend) { _, kind, props in
      kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
    }
    XCTAssertNil(detachedCard, "Cleared row in a mixed section renders independently outside the card")

    // Custom tint shape exists inside the card.
    let tintedCardDescendants = descendants(of: tintedCard.0, in: customBackend)
    let hasTintFill = tintedCardDescendants.contains { _, kind, props in
      guard kind == .shape, let bg = props.background else { return false }
      let resolved = bg.resolve(in: customBackend.environment)
      return abs(Double(resolved.blue) - 1.0) < 0.05 && abs(Double(resolved.opacity) - 0.25) < 0.03
    }
    XCTAssertTrue(hasTintFill, "Non-clear custom .listRowBackground renders inside the card")

    // .listRowSeparator(.hidden, edges: .bottom) suppresses divider between Tinted Row and Default Row.
    let hiddenDividers = tintedCardDescendants.filter { id, kind, _ in
      guard kind == .shape, let rect = try? rootFrame(id, customBackend) else { return false }
      return abs(rect.height - 1) < 0.2 && rect.width > 200
    }
    XCTAssertTrue(hiddenDividers.isEmpty, ".listRowSeparator(.hidden) must suppress the hairline divider")
  }

  @MainActor
  func testIOS27GroupedFormSectionSpacingAndScrollContentBackgroundHidden() async throws {
    func measureHeaderlessCardGap(spacing: ListSectionSpacing) throws -> Double {
      let view = Form {
        Section { Text("Group A") }
        Section { Text("Group B") }
      }
      .listSectionSpacing(spacing)

      let (renderer, backend) = mountNative(view, configure: { $0.configureAppearance(.iOS27) })
      defer { renderer.unmount() }

      let one = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Group A" })
      let two = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Group B" })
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
    let customGap = try measureHeaderlessCardGap(spacing: .custom(36))

    XCTAssertEqual(zeroGap, 0, accuracy: 0.5)
    XCTAssertEqual(compactGap, 8, accuracy: 0.5)
    XCTAssertEqual(defaultGap, 20, accuracy: 0.5)
    XCTAssertEqual(customGap, 36, accuracy: 0.5)

    // .scrollContentBackground(.hidden) clears both Form and NavigationStack grouped backdrop.
    let (hiddenRenderer, hiddenBackend) = mountNative(
      ReleaseFormHost(spacing: .default, hideBackground: true, onPublish: {}),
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
  func testIOS27GroupedFormFocusStateBindingsAndNavigationLinkInteraction() async throws {
    var latestVersion = "1.0"
    var focusHistory: [Bool] = []
    var latestDeploy = false

    let (renderer, backend) = mountNative(
      InteractiveFocusFormHost(
        onVersionChange: { latestVersion = $0 },
        onFocusChange: { focusHistory.append($0) },
        onDeployChange: { latestDeploy = $0 }
      ),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { renderer.unmount() }

    // 1. TextField text binding works inside iOS 27 grouped Form.
    let field = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .textField && $0.value.props.accessibilityLabel == "Release Version"
    })
    XCTAssertEqual(field.value.props.placeholder, "")
    XCTAssertNil(placeholderOverlay(for: field.key, in: backend))
    renderer.dispatchTextChanged(field.key, text: "")
    renderer.renderIfNeeded()
    XCTAssertEqual(backend.liveNodes[field.key]?.props.placeholder, "")
    let (_, emptyPlaceholder) = try XCTUnwrap(placeholderOverlay(for: field.key, in: backend))
    XCTAssertEqual(emptyPlaceholder.text, "Release Version")
    XCTAssertFalse(emptyPlaceholder.hitTesting)
    renderer.dispatchTextChanged(field.key, text: "2.7.1")
    renderer.renderIfNeeded()
    XCTAssertEqual(latestVersion, "2.7.1")
    XCTAssertNil(placeholderOverlay(for: field.key, in: backend))

    // 2. Inbound and programmatic @FocusState bindings remain intact.
    renderer.dispatchFocusChanged(field.key, focused: true)
    renderer.renderIfNeeded()
    XCTAssertEqual(focusHistory.last, true)

    renderer.dispatchFocusChanged(field.key, focused: false)
    renderer.renderIfNeeded()
    XCTAssertEqual(focusHistory.last, false)

    let focusBtnText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Focus Version"
    })
    let focusBtn = try XCTUnwrap(
      findAncestor(of: focusBtnText.key, in: backend) { _, kind, _ in kind == .button }
    )
    try clickCenter(of: focusBtn.0, in: renderer, backend: backend, timestamp: 1)
    let updatedField = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .textField && $0.value.props.accessibilityLabel == "Release Version"
    })
    XCTAssertEqual(updatedField.key, field.key)
    XCTAssertEqual(updatedField.value.props.placeholder, "")
    XCTAssertTrue(updatedField.value.props.focusRequested)

    // 3. Toggle binding works inside iOS 27 grouped Form.
    let toggleButton = try XCTUnwrap(backend.liveNodes.first { id, node in
      guard node.kind == .button else { return false }
      let frame = try? rootFrame(id, backend)
      return (frame?.width ?? 0) > 40 && (frame?.width ?? 0) < 80
        && (frame?.height ?? 0) >= 24 && (frame?.height ?? 0) <= 36
    })
    try clickCenter(of: toggleButton.key, in: renderer, backend: backend, timestamp: 2)
    XCTAssertTrue(latestDeploy)

    // 4. NavigationLink inside iOS 27 grouped Form pushes destination.
    let linkText = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Release Checklist"
    })
    let linkBtn = try XCTUnwrap(
      findAncestor(of: linkText.key, in: backend) { _, kind, _ in kind == .button }
    )
    try clickCenter(of: linkBtn.0, in: renderer, backend: backend, timestamp: 3)
    XCTAssertTrue(
      backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Checklist Detail" }
    )
  }

  @MainActor
  func testProtectsMacOS27UnconfiguredNativeHostColumnsFormStylesAndListNonRegression() async throws {
    let baseForm = Form {
      Section("General") {
        Text("Row One")
        Text("Row Two")
      }
    }

    // 1. macOS 27, unconfigured defaults, and native mobile host defaults must not activate iOS 27 grouped form cards.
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
      let (renderer, backend) = mountNative(baseForm, configure: configure)
      defer { renderer.unmount() }

      let hasIOS27Card = backend.liveNodes.values.contains { node in
        node.kind == .container && node.props.clipped && abs(node.props.cornerRadius - 26) < 0.5
      }
      XCTAssertFalse(hasIOS27Card)
    }

    // 2. .formStyle(.columns) stays ungrouped under explicit .iOS27; .automatic and .grouped activate iOS 27 chrome.
    let (columnsRenderer, columnsBackend) = mountNative(
      baseForm.formStyle(.columns),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { columnsRenderer.unmount() }

    XCTAssertFalse(columnsBackend.liveNodes.values.contains { node in
      node.kind == .container && node.props.clipped && abs(node.props.cornerRadius - 26) < 0.5
    })

    for style in [FormStyle.automatic, .grouped] {
      let (styledRenderer, styledBackend) = mountNative(
        baseForm.formStyle(style),
        configure: { $0.configureAppearance(.iOS27) }
      )
      defer { styledRenderer.unmount() }

      XCTAssertTrue(styledBackend.liveNodes.values.contains { node in
        node.kind == .container && node.props.clipped && abs(node.props.cornerRadius - 26) < 0.5
      })
    }

    // 3. Live appearance switch (.macOS27 -> .iOS27 -> .macOS27) toggles grouped Form chrome cleanly.
    let (switchRenderer, switchBackend) = mountNative(
      baseForm,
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

    // 4. Existing iOS 27 insetGrouped List behavior (32pt header inset, 24pt section spacing) stays intact.
    let listView = List {
      Section("List Section A") { Text("Item A") }
      Section { Text("Item B") }
    }
    .listStyle(.insetGrouped)

    let (listRenderer, listBackend) = mountNative(
      listView,
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { listRenderer.unmount() }

    let listHeader = try XCTUnwrap(listBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "List Section A"
    })
    let itemA = try XCTUnwrap(listBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Item A"
    })
    let itemB = try XCTUnwrap(listBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Item B"
    })
    let listCard1 = try XCTUnwrap(findAncestor(of: itemA.key, in: listBackend) { _, kind, props in
      kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
    })
    let listCard2 = try XCTUnwrap(findAncestor(of: itemB.key, in: listBackend) { _, kind, props in
      kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
    })
    XCTAssertEqual(try rootFrame(listHeader.key, listBackend).minX, 32, accuracy: 0.5)
    XCTAssertEqual(
      try rootFrame(listCard2.0, listBackend).minY - rootFrame(listCard1.0, listBackend).maxY,
      24,
      accuracy: 0.5
    )
  }

  @MainActor
  func testIOS27ValidationVStackToggleEntersAdaptiveLayoutAndLeavesPlainTextUnchanged() async throws {
    let labelTitle = "Confirm HIG & accessibility audit"
    let errorMessage = "Confirm HIG & accessibility audit to submit."

    for hasAttemptedSubmit in [false, true] {
      var latestAccepted = false
      let (renderer, backend) = mountNative(
        ValidationToggleFormHost(
          hasAttemptedSubmit: hasAttemptedSubmit,
          stackSpacing: 5,
          onToggleChange: { latestAccepted = $0 }
        ),
        configure: { env in
          env.configureHostAppearance(
            default: .macOS27,
            processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
          )
          env.colorScheme = .light
        },
        leafMeasurer: makeAvailableWidthMeasurer()
      )
      defer { renderer.unmount() }

      let switchButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == labelTitle
      })
      let switchFrame = try rootFrame(switchButton.key, backend)
      XCTAssertEqual(switchFrame.width, 63, accuracy: 0.5)
      XCTAssertEqual(switchFrame.maxX, 366, accuracy: 0.5)

      let matchingTexts = try backend.liveNodes
        .filter { $0.value.kind == .text && $0.value.props.text == labelTitle }
        .sorted { try rootFrame($0.key, backend).minY < rootFrame($1.key, backend).minY }
      XCTAssertEqual(matchingTexts.count, 2)

      let toggleLabel = matchingTexts[0]
      let plainText = matchingTexts[1]
      let toggleLabelFrame = try rootFrame(toggleLabel.key, backend)
      let plainTextFrame = try rootFrame(plainText.key, backend)

      // Toggle inside validation VStack enters adaptive layout & bounded negative tracking,
      // staying single-line at 402pt width without forcing lineLimit(1) or truncation.
      XCTAssertLessThan(toggleLabel.value.props.tracking, 0)
      XCTAssertGreaterThanOrEqual(toggleLabel.value.props.tracking, -0.68 - 0.001)
      XCTAssertNil(toggleLabel.value.props.lineLimit)
      XCTAssertEqual(toggleLabelFrame.minX, 36, accuracy: 0.5)
      XCTAssertEqual(toggleLabelFrame.height, 20, accuracy: 0.5)
      XCTAssertGreaterThanOrEqual(switchFrame.minX - toggleLabelFrame.maxX, 8 - 0.5)

      // Ordinary Text with identical copy inside a VStack row stays completely untouched.
      XCTAssertEqual(plainText.value.props.tracking, 0, accuracy: 0.0001)
      XCTAssertNil(plainText.value.props.lineLimit)
      XCTAssertEqual(plainTextFrame.minX, 36, accuracy: 0.5)
      XCTAssertEqual(plainTextFrame.height, 20, accuracy: 0.5)

      let card = try XCTUnwrap(
        findAncestor(of: toggleLabel.key, in: backend) { _, kind, props in
          kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
        }
      )
      let cardFrame = try rootFrame(card.0, backend)
      let divider = try XCTUnwrap(descendants(of: card.0, in: backend).first { id, kind, _ in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.height - 1) < 0.2 && rect.width > 200
      })
      let dividerFrame = try rootFrame(divider.0, backend)

      if hasAttemptedSubmit {
        let errorText = try XCTUnwrap(backend.liveNodes.first {
          $0.value.kind == .text && $0.value.props.text == errorMessage
        })
        XCTAssertEqual(errorText.value.props.tracking, 0, accuracy: 0.0001)
        let errorFrame = try rootFrame(errorText.key, backend)
        XCTAssertGreaterThan(errorFrame.minY, toggleLabelFrame.maxY)
        XCTAssertGreaterThan(dividerFrame.minY - cardFrame.minY, 52)
      } else {
        XCTAssertNil(backend.liveNodes.first {
          $0.value.kind == .text && $0.value.props.text == errorMessage
        })
        XCTAssertEqual(dividerFrame.minY - cardFrame.minY, 52, accuracy: 0.5)
      }

      // Clicking the Toggle inside the validation VStack remains interactive and clears error state.
      try clickCenter(of: switchButton.key, in: renderer, backend: backend, timestamp: 1)
      XCTAssertTrue(latestAccepted)
      XCTAssertNil(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == errorMessage
      })
    }

    // Explicit VStack spacing between Toggle and validation caption is preserved.
    let (compactRenderer, compactBackend) = mountNative(
      ValidationToggleFormHost(hasAttemptedSubmit: true, stackSpacing: 5, onToggleChange: { _ in }),
      configure: { $0.configureAppearance(.iOS27) },
      leafMeasurer: makeAvailableWidthMeasurer()
    )
    defer { compactRenderer.unmount() }

    let (wideSpacingRenderer, wideSpacingBackend) = mountNative(
      ValidationToggleFormHost(hasAttemptedSubmit: true, stackSpacing: 12, onToggleChange: { _ in }),
      configure: { $0.configureAppearance(.iOS27) },
      leafMeasurer: makeAvailableWidthMeasurer()
    )
    defer { wideSpacingRenderer.unmount() }

    let compactError = try XCTUnwrap(compactBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == errorMessage
    })
    let wideError = try XCTUnwrap(wideSpacingBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == errorMessage
    })
    XCTAssertEqual(
      try rootFrame(wideError.key, wideSpacingBackend).minY
        - rootFrame(compactError.key, compactBackend).minY,
      7,
      accuracy: 0.5
    )
  }

  @MainActor
  func testIOS27ValidationVStackToggleRespectsAvailableWidthCustomFontDynamicTypeHStackAndDesktop() async throws {
    let labelTitle = "Confirm HIG & accessibility audit"

    // 1. Narrower available viewport width wraps naturally and restores the full 14pt gap.
    let (narrowRenderer, narrowBackend) = mountNative(
      ValidationToggleFormHost(hasAttemptedSubmit: true, stackSpacing: 5, onToggleChange: { _ in }),
      configure: { $0.configureAppearance(.iOS27) },
      size: Size(width: 300, height: 874),
      leafMeasurer: makeAvailableWidthMeasurer()
    )
    defer { narrowRenderer.unmount() }

    let narrowSwitch = try XCTUnwrap(narrowBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == labelTitle
    })
    let narrowTexts = try narrowBackend.liveNodes
      .filter { $0.value.kind == .text && $0.value.props.text == labelTitle }
      .sorted { try rootFrame($0.key, narrowBackend).minY < rootFrame($1.key, narrowBackend).minY }
    XCTAssertEqual(narrowTexts.count, 2)

    let narrowToggleLabelFrame = try rootFrame(narrowTexts[0].key, narrowBackend)
    let narrowSwitchFrame = try rootFrame(narrowSwitch.key, narrowBackend)
    let narrowPlainTextFrame = try rootFrame(narrowTexts[1].key, narrowBackend)
    XCTAssertEqual(narrowToggleLabelFrame.height, 40, accuracy: 0.5)
    XCTAssertEqual(narrowSwitchFrame.minX - narrowToggleLabelFrame.maxX, 14, accuracy: 0.5)
    XCTAssertEqual(narrowTexts[1].value.props.tracking, 0, accuracy: 0.0001)
    XCTAssertEqual(narrowPlainTextFrame.height, 40, accuracy: 0.5)

    // 2. Horizontal padding inside a validation VStack reduces available width before tracking & wrapping.
    let paddedForm = Form {
      Section("Padded") {
        VStack(alignment: .leading, spacing: 5) {
          Toggle(labelTitle, isOn: .constant(false))
            .tint(.blue)
          Label("Required", systemImage: "exclamationmark.circle.fill")
            .font(.caption)
            .foregroundStyle(.red)
        }
        .padding(.horizontal, 24)
      }
    }
    let (paddedRenderer, paddedBackend) = mountNative(
      paddedForm,
      configure: { $0.configureAppearance(.iOS27) },
      leafMeasurer: makeAvailableWidthMeasurer()
    )
    defer { paddedRenderer.unmount() }

    let paddedLabel = try XCTUnwrap(paddedBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == labelTitle
    })
    let paddedSwitch = try XCTUnwrap(paddedBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == labelTitle
    })
    XCTAssertEqual(paddedLabel.value.props.tracking, 0, accuracy: 0.0001)
    let paddedLabelFrame = try rootFrame(paddedLabel.key, paddedBackend)
    let paddedSwitchFrame = try rootFrame(paddedSwitch.key, paddedBackend)
    XCTAssertEqual(paddedLabelFrame.height, 40, accuracy: 0.5)
    XCTAssertEqual(paddedSwitchFrame.minX - paddedLabelFrame.maxX, 14, accuracy: 0.5)

    // 3. Custom font (no tracking, adaptive gap relaxation in [8, 14]), genuinely long multi-line label,
    // and ordinary HStack inside VStack.
    let customFontTitle = "Enable custom font audit spacing"
    let longMultilineTitle = "Require full compliance review before publishing builds"
    let guardForm = Form {
      Section("Guards") {
        VStack(alignment: .leading, spacing: 5) {
          Toggle(customFontTitle, isOn: .constant(false))
            .font(.custom("Georgia", size: 17))
        }

        VStack(alignment: .leading, spacing: 5) {
          Toggle(longMultilineTitle, isOn: .constant(false))
        }

        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 10) {
            Text(labelTitle)
            Spacer()
            Text("OK")
          }
        }
      }
    }
    let (guardRenderer, guardBackend) = mountNative(
      guardForm,
      configure: { $0.configureAppearance(.iOS27) },
      leafMeasurer: makeAvailableWidthMeasurer()
    )
    defer { guardRenderer.unmount() }

    let customLabel = try XCTUnwrap(guardBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == customFontTitle
    })
    let customSwitch = try XCTUnwrap(guardBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == customFontTitle
    })
    XCTAssertEqual(customLabel.value.props.tracking, 0, accuracy: 0.0001)
    XCTAssertEqual(customLabel.value.props.font?.family, "Georgia")
    let customLabelFrame = try rootFrame(customLabel.key, guardBackend)
    let customSwitchFrame = try rootFrame(customSwitch.key, guardBackend)
    XCTAssertEqual(customLabelFrame.height, 20, accuracy: 0.5)
    XCTAssertEqual(customSwitchFrame.minX - customLabelFrame.maxX, 11, accuracy: 0.5)

    let longLabel = try XCTUnwrap(guardBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == longMultilineTitle
    })
    let longSwitch = try XCTUnwrap(guardBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == longMultilineTitle
    })
    XCTAssertEqual(longLabel.value.props.tracking, 0, accuracy: 0.0001)
    XCTAssertNil(longLabel.value.props.lineLimit)
    let longLabelFrame = try rootFrame(longLabel.key, guardBackend)
    let longSwitchFrame = try rootFrame(longSwitch.key, guardBackend)
    XCTAssertEqual(longLabelFrame.height, 40, accuracy: 0.5)
    XCTAssertEqual(longSwitchFrame.minX - longLabelFrame.maxX, 14, accuracy: 0.5)

    let hstackText = try XCTUnwrap(guardBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == labelTitle
    })
    let hstackTrailing = try XCTUnwrap(guardBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "OK"
    })
    XCTAssertEqual(hstackText.value.props.tracking, 0, accuracy: 0.0001)
    XCTAssertGreaterThanOrEqual(
      try rootFrame(hstackTrailing.key, guardBackend).minX
        - rootFrame(hstackText.key, guardBackend).maxX,
      10 - 0.5
    )

    // 4. Dynamic Type .xxxLarge disables compact tracking and wraps naturally.
    let (largeTypeRenderer, largeTypeBackend) = mountNative(
      ValidationToggleFormHost(hasAttemptedSubmit: true, stackSpacing: 5, onToggleChange: { _ in }),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.dynamicTypeSize = .xxxLarge
      },
      leafMeasurer: makeAvailableWidthMeasurer()
    )
    defer { largeTypeRenderer.unmount() }

    let largeTypeSwitch = try XCTUnwrap(largeTypeBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == labelTitle
    })
    let largeTypeTexts = try largeTypeBackend.liveNodes
      .filter { $0.value.kind == .text && $0.value.props.text == labelTitle }
      .sorted { try rootFrame($0.key, largeTypeBackend).minY < rootFrame($1.key, largeTypeBackend).minY }
    XCTAssertEqual(largeTypeTexts.count, 2)
    XCTAssertEqual(largeTypeTexts[0].value.props.tracking, 0, accuracy: 0.0001)
    XCTAssertEqual(Double(largeTypeTexts[0].value.props.font?.size ?? 0), 23, accuracy: 0.1)
    let largeTypeLabelFrame = try rootFrame(largeTypeTexts[0].key, largeTypeBackend)
    let largeTypeSwitchFrame = try rootFrame(largeTypeSwitch.key, largeTypeBackend)
    XCTAssertGreaterThan(largeTypeLabelFrame.height, 40)
    XCTAssertEqual(largeTypeSwitchFrame.minX - largeTypeLabelFrame.maxX, 14, accuracy: 0.5)

    // 5. Desktop .macOS27 style does not activate iOS 27 grouped cards or adaptive tracking.
    let (desktopRenderer, desktopBackend) = mountNative(
      ValidationToggleFormHost(hasAttemptedSubmit: true, stackSpacing: 5, onToggleChange: { _ in }),
      configure: { $0.configureAppearance(.macOS27) },
      leafMeasurer: makeAvailableWidthMeasurer()
    )
    defer { desktopRenderer.unmount() }

    let desktopTexts = desktopBackend.liveNodes.filter {
      $0.value.kind == .text && $0.value.props.text == labelTitle
    }
    XCTAssertEqual(desktopTexts.count, 2)
    for (_, node) in desktopTexts {
      XCTAssertEqual(node.props.tracking, 0, accuracy: 0.0001)
    }
    XCTAssertFalse(desktopBackend.liveNodes.values.contains {
      $0.kind == .container && $0.props.clipped && abs($0.props.cornerRadius - 26) < 0.5
    })
  }
}
