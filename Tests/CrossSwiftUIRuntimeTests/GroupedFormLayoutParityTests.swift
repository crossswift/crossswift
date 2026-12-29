import Foundation
import XCTest
@testable import CrossSwiftUIRuntime

private struct ValidationRowToggleHost: View {
  @State private var email = "alex@invalid"
  @Binding var showError: Bool

  var body: some View {
    Form {
      Section("Account") {
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 8) {
            TextField("Owner Email", text: $email)
            if showError {
              Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
            }
          }
          if showError {
            Label("Enter a valid email address.", systemImage: "exclamationmark.circle.fill")
              .font(.caption)
              .foregroundStyle(.red)
          }
        }
        Text("Secondary Row")
      }
    }
  }
}

final class GroupedFormLayoutParityTests: XCTestCase {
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
  private func cardAncestor(
    of id: NativeNodeID,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeKind, NativeNodeProps) {
    try XCTUnwrap(
      findAncestor(of: id, in: backend) { _, kind, props in
        kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
      }
    )
  }

  @MainActor
  private func cardDividerFrames(
    of cardID: NativeNodeID,
    in backend: FakeNativeBackend
  ) throws -> [Rect] {
    try descendants(of: cardID, in: backend)
      .filter { id, kind, _ in
        guard kind == .shape, let rect = try? rootFrame(id, backend) else { return false }
        return abs(rect.height - 1) < 0.2 && rect.width > 200
      }
      .map { try rootFrame($0.0, backend) }
      .sorted { $0.minY < $1.minY }
  }

  @MainActor
  func testFirstTitledSectionOriginPreservedAndSubsequentTitledHeaderTopSpacingAdded() async throws {
    func makeForm(showBanner: Bool) -> some View {
      Form {
        if showBanner {
          Section {
            Text("Needs Attention")
          }
        }

        Section("Section One") {
          Text("Row A")
        }

        Section("Section Two") {
          Text("Row B")
        }

        Section("Section Three") {
          Text("Row C")
        }

        Section {
          Button("Submit Action") {}
            .buttonStyle(.borderedProminent)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        }
      }
      .listSectionSpacing(10)
    }

    // 1. Without a leading banner, the first titled section keeps its original top origin (no +12pt header top spacing).
    let (normalRenderer, normalBackend) = mountNative(makeForm(showBanner: false), configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .dark
    })
    defer { normalRenderer.unmount() }

    let h1 = try XCTUnwrap(normalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Section One" })
    let h2 = try XCTUnwrap(normalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Section Two" })
    let h3 = try XCTUnwrap(normalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Section Three" })
    let rowA = try XCTUnwrap(normalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Row A" })
    let rowB = try XCTUnwrap(normalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Row B" })
    let rowC = try XCTUnwrap(normalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Row C" })
    let submitText = try XCTUnwrap(normalBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Submit Action" })
    let submitButton = try XCTUnwrap(findAncestor(of: submitText.key, in: normalBackend) { _, kind, _ in kind == .button })

    let h1Frame = try rootFrame(h1.key, normalBackend)
    let h2Frame = try rootFrame(h2.key, normalBackend)
    let h3Frame = try rootFrame(h3.key, normalBackend)
    let card1Frame = try rootFrame(try cardAncestor(of: rowA.key, in: normalBackend).0, normalBackend)
    let card2Frame = try rootFrame(try cardAncestor(of: rowB.key, in: normalBackend).0, normalBackend)
    let card3Frame = try rootFrame(try cardAncestor(of: rowC.key, in: normalBackend).0, normalBackend)
    let submitFrame = try rootFrame(submitButton.0, normalBackend)

    // First section sits directly at formContentInsets.top (20pt), with 8pt from header to card.
    XCTAssertEqual(h1Frame.minY, MobileFormMetrics.formContentInsets.top, accuracy: 0.5)
    XCTAssertEqual(card1Frame.minY - h1Frame.maxY, MobileFormMetrics.sectionHeaderSpacing, accuracy: 0.5)

    // Subsequent titled sections after footerless cards add 12pt header top spacing on top of .listSectionSpacing(10).
    let expectedCardToHeader = 10.0 + MobileFormMetrics.sectionHeaderTopSpacing
    XCTAssertEqual(h2Frame.minY - card1Frame.maxY, expectedCardToHeader, accuracy: 0.5)
    XCTAssertEqual(card2Frame.minY - h2Frame.maxY, MobileFormMetrics.sectionHeaderSpacing, accuracy: 0.5)
    XCTAssertEqual(
      card2Frame.minY - card1Frame.maxY,
      expectedCardToHeader + h2Frame.height + MobileFormMetrics.sectionHeaderSpacing,
      accuracy: 0.5
    )

    XCTAssertEqual(h3Frame.minY - card2Frame.maxY, expectedCardToHeader, accuracy: 0.5)
    XCTAssertEqual(
      card3Frame.minY - card2Frame.maxY,
      expectedCardToHeader + h3Frame.height + MobileFormMetrics.sectionHeaderSpacing,
      accuracy: 0.5
    )

    // Trailing headerless submit section does NOT receive extra header top spacing (10pt section spacing + 4pt custom top row inset).
    XCTAssertEqual(submitFrame.minY - card3Frame.maxY, 14.0, accuracy: 0.5)

    // 2. When a leading headerless banner section is present, "Section One" becomes non-first and receives the 12pt header top spacing.
    let (bannerRenderer, bannerBackend) = mountNative(makeForm(showBanner: true), configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .dark
    })
    defer { bannerRenderer.unmount() }

    let bannerText = try XCTUnwrap(bannerBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Needs Attention" })
    let bannerH1 = try XCTUnwrap(bannerBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Section One" })
    let bannerCardFrame = try rootFrame(try cardAncestor(of: bannerText.key, in: bannerBackend).0, bannerBackend)
    let bannerH1Frame = try rootFrame(bannerH1.key, bannerBackend)

    XCTAssertEqual(bannerCardFrame.minY, MobileFormMetrics.formContentInsets.top, accuracy: 0.5)
    XCTAssertEqual(bannerH1Frame.minY - bannerCardFrame.maxY, expectedCardToHeader, accuracy: 0.5)
  }

  @MainActor
  func testCustomListSectionSpacingAndFooterToHeaderSpacingPreserved() async throws {
    let cases: [(ListSectionSpacing, Double)] = [
      (.custom(0), 0),
      (.compact, 8),
      (.custom(10), 10),
      (.default, MobileFormMetrics.defaultSectionSpacing),
      (.custom(28), 28),
    ]

    for (spacing, expectedBase) in cases {
      let view = Form {
        Section("First") {
          Text("Alpha")
        }
        Section {
          Text("Beta")
        } header: {
          Text("Second")
        } footer: {
          Text("Second footer")
        }
        Section("Third") {
          Text("Gamma")
        }
        Section {
          Text("Delta")
        }
      }
      .listSectionSpacing(spacing)

      let (renderer, backend) = mountNative(view, configure: { $0.configureAppearance(.iOS27) })
      defer { renderer.unmount() }

      let alpha = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Alpha" })
      let secondHeader = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Second" })
      let secondFooter = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Second footer" })
      let thirdHeader = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Third" })
      let gamma = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Gamma" })
      let delta = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Delta" })

      let card1 = try rootFrame(try cardAncestor(of: alpha.key, in: backend).0, backend)
      let secondHeaderFrame = try rootFrame(secondHeader.key, backend)
      let secondFooterFrame = try rootFrame(secondFooter.key, backend)
      let thirdHeaderFrame = try rootFrame(thirdHeader.key, backend)
      let card3 = try rootFrame(try cardAncestor(of: gamma.key, in: backend).0, backend)
      let card4 = try rootFrame(try cardAncestor(of: delta.key, in: backend).0, backend)

      // Footerless card -> titled section: base spacing + 12pt header top spacing.
      XCTAssertEqual(
        secondHeaderFrame.minY - card1.maxY,
        expectedBase + MobileFormMetrics.sectionHeaderTopSpacing,
        accuracy: 0.5
      )
      // Section with footer -> titled section: base spacing without double-stacking header top spacing.
      XCTAssertEqual(thirdHeaderFrame.minY - secondFooterFrame.maxY, expectedBase, accuracy: 0.5)
      // Footerless card -> headerless section: exact base spacing.
      XCTAssertEqual(card4.minY - card3.maxY, expectedBase, accuracy: 0.5)
    }
  }

  @MainActor
  func testAdaptiveRowHeightsForDatePickerPickerToggleTextFieldAndMultilineRows() async throws {
    let sampleDate = Date(timeIntervalSince1970: 1_775_000_000)
    let view = Form {
      Section("Identity") {
        TextField("Project Name", text: .constant(""))
        TextField("Owner Email", text: .constant(""))
      }

      Section("Schedule & Priority") {
        VStack(alignment: .leading, spacing: 4) {
          DatePicker("Target Date", selection: .constant(sampleDate), displayedComponents: [.date])
        }
        Picker("Priority", selection: .constant(1)) {
          Text("Low").tag(0)
          Text("Medium").tag(1)
          Text("High").tag(2)
        }
      }

      Section("Notes & Compliance") {
        VStack(alignment: .leading, spacing: 5) {
          TextField(
            "Summarize user-facing changes (min 12 chars)…",
            text: .constant(""),
            axis: .vertical
          )
          .lineLimit(2...4)
        }
        Toggle("Confirm audit", isOn: .constant(false))
        VStack(alignment: .leading, spacing: 5) {
          Toggle("Confirm with warning", isOn: .constant(false))
          Label("Required field.", systemImage: "exclamationmark.circle.fill")
            .font(.caption)
            .foregroundStyle(.red)
        }
        Text("Large Title")
          .font(.system(size: 32, weight: .bold))
      }
    }
    .listSectionSpacing(10)

    let (renderer, backend) = mountNative(view, configure: { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .dark
    })
    defer { renderer.unmount() }

    // 1. Two single-line TextField rows retain default 52pt row height (104pt card, divider at +52pt).
    let projectField = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .textField && $0.value.props.accessibilityLabel == "Project Name"
    })
    let identityCard = try cardAncestor(of: projectField.key, in: backend)
    let identityCardFrame = try rootFrame(identityCard.0, backend)
    let identityDividers = try cardDividerFrames(of: identityCard.0, in: backend)
    XCTAssertEqual(identityCardFrame.height, 104, accuracy: 0.5)
    XCTAssertEqual(identityDividers.count, 1)
    XCTAssertEqual(identityDividers[0].minY - identityCardFrame.minY, 52, accuracy: 0.5)

    // 2. DatePicker row naturally grows to 64pt (34pt pill + 15pt top + 15pt bottom); menu Picker stays 52pt.
    let targetDateLabel = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Target Date"
    })
    let scheduleCard = try cardAncestor(of: targetDateLabel.key, in: backend)
    let scheduleCardFrame = try rootFrame(scheduleCard.0, backend)
    let scheduleDividers = try cardDividerFrames(of: scheduleCard.0, in: backend)
    XCTAssertEqual(scheduleDividers.count, 1)

    let dateRowHeight = scheduleDividers[0].minY - scheduleCardFrame.minY
    let pickerRowHeight = scheduleCardFrame.maxY - scheduleDividers[0].minY
    XCTAssertEqual(dateRowHeight, 64, accuracy: 0.5)
    XCTAssertEqual(pickerRowHeight, 52, accuracy: 0.5)
    XCTAssertEqual(scheduleCardFrame.height, 116, accuracy: 0.5)

    // 3. Wrapped multiline TextField, Toggle, Toggle+error, and large-font rows adapt via content + 15pt vertical insets.
    let notesField = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .textField && $0.value.props.multiline
    })
    let notesCard = try cardAncestor(of: notesField.key, in: backend)
    let notesCardFrame = try rootFrame(notesCard.0, backend)
    let notesDividers = try cardDividerFrames(of: notesCard.0, in: backend)
    XCTAssertEqual(notesDividers.count, 3)

    let multilineRowHeight = notesDividers[0].minY - notesCardFrame.minY
    let toggleRowHeight = notesDividers[1].minY - notesDividers[0].minY
    let toggleErrorRowHeight = notesDividers[2].minY - notesDividers[1].minY
    let largeFontRowHeight = notesCardFrame.maxY - notesDividers[2].minY

    // Two wrapped 17pt lines (34pt in DeterministicLeafMeasurer) + 30pt vertical insets = 64pt (> 52pt).
    XCTAssertEqual(multilineRowHeight, 64, accuracy: 0.5)
    // Standard Toggle row keeps 52pt height with its 63x28 switch pill centered inside the row.
    XCTAssertEqual(toggleRowHeight, 52, accuracy: 0.5)
    let confirmToggleLabel = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Confirm audit"
    })
    let confirmToggleY = try rootFrame(confirmToggleLabel.key, backend).minY
    let confirmSwitch = try XCTUnwrap(descendants(of: notesCard.0, in: backend).first { id, kind, _ in
      guard kind == .button, let rect = try? rootFrame(id, backend) else { return false }
      return abs(rect.width - 63) < 0.5
        && abs(rect.height - 28) < 0.5
        && abs(rect.minY - confirmToggleY) < 12
    })
    let confirmSwitchFrame = try rootFrame(confirmSwitch.0, backend)
    XCTAssertEqual(confirmSwitchFrame.minY - notesDividers[0].minY, 12, accuracy: 0.5)
    XCTAssertEqual(notesDividers[1].minY - confirmSwitchFrame.maxY, 12, accuracy: 0.5)

    // Toggle + inline error label grows naturally beyond 52pt.
    XCTAssertGreaterThan(toggleErrorRowHeight, 52 + 8)
    // Large 32pt text row adapts to 32 + 30 = 62pt.
    XCTAssertEqual(largeFontRowHeight, 62, accuracy: 0.5)
  }

  @MainActor
  func testCustomRowInsetsNestedErrorStacksAndNonRegressionGuards() async throws {
    // 1. Custom .listRowInsets overrides default vertical insets and minHeight, keeping Toggle's full 28pt height.
    let customInsetsForm = Form {
      Section("Custom") {
        Toggle("Compact Toggle", isOn: .constant(true))
          .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
        Text("Default Row")
      }
    }
    let (customRenderer, customBackend) = mountNative(customInsetsForm, configure: { $0.configureAppearance(.iOS27) })
    defer { customRenderer.unmount() }

    let compactToggleText = try XCTUnwrap(customBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Compact Toggle"
    })
    let customCard = try cardAncestor(of: compactToggleText.key, in: customBackend)
    let customCardFrame = try rootFrame(customCard.0, customBackend)
    let customDividers = try cardDividerFrames(of: customCard.0, in: customBackend)
    XCTAssertEqual(customDividers.count, 1)
    let compactToggleRowHeight = customDividers[0].minY - customCardFrame.minY
    let defaultRowHeight = customCardFrame.maxY - customDividers[0].minY
    XCTAssertEqual(compactToggleRowHeight, 36, accuracy: 0.5)
    XCTAssertEqual(defaultRowHeight, 52, accuracy: 0.5)

    // 2. Dynamic inline error inside a nested VStack expands row height and restores 52pt when cleared.
    var showError = false
    let errorBinding = Binding(get: { showError }, set: { showError = $0 })
    let (errorRenderer, errorBackend) = mountNative(
      ValidationRowToggleHost(showError: errorBinding),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { errorRenderer.unmount() }

    func firstRowHeight() throws -> Double {
      let secondary = try XCTUnwrap(errorBackend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Secondary Row"
      })
      let card = try cardAncestor(of: secondary.key, in: errorBackend)
      let cardFrame = try rootFrame(card.0, errorBackend)
      let dividers = try cardDividerFrames(of: card.0, in: errorBackend)
      XCTAssertEqual(dividers.count, 1)
      return dividers[0].minY - cardFrame.minY
    }

    XCTAssertEqual(try firstRowHeight(), 52, accuracy: 0.5)

    showError = true
    errorRenderer.setNeedsRender()
    errorRenderer.renderIfNeeded()
    let expandedHeight = try firstRowHeight()
    XCTAssertGreaterThan(expandedHeight, 58)

    showError = false
    errorRenderer.setNeedsRender()
    errorRenderer.renderIfNeeded()
    XCTAssertEqual(try firstRowHeight(), 52, accuracy: 0.5)

    // 3. List(.insetGrouped) and non-iOS27 Form modes remain untouched.
    let listView = List {
      Section("First List") { Text("Item 1") }
      Section("Second List") { Text("Item 2") }
    }
    .listStyle(.insetGrouped)
    .listSectionSpacing(10)

    let (listRenderer, listBackend) = mountNative(listView, configure: { $0.configureAppearance(.iOS27) })
    defer { listRenderer.unmount() }

    let item1 = try XCTUnwrap(listBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Item 1" })
    let secondListHeader = try XCTUnwrap(listBackend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == "Second List" })
    let listCard1 = try rootFrame(try cardAncestor(of: item1.key, in: listBackend).0, listBackend)
    let secondListHeaderFrame = try rootFrame(secondListHeader.key, listBackend)
    // MobileListMetrics has its own 8pt sectionHeaderTopPadding (10 + 8 = 18pt), unaffected by Form's 12pt.
    XCTAssertEqual(
      secondListHeaderFrame.minY - listCard1.maxY,
      10 + Double(MobileListMetrics.sectionHeaderTopPadding),
      accuracy: 0.5
    )

    for configure in [
      { (env: inout EnvironmentValues) in env.configureAppearance(.macOS27) },
      { (_: inout EnvironmentValues) in },
    ] {
      let form = Form {
        Section("Desktop") {
          Toggle("Enabled", isOn: .constant(true))
          Picker("Mode", selection: .constant(0)) {
            Text("Auto").tag(0)
          }
        }
      }
      let (nonIOSRenderer, nonIOSBackend) = mountNative(form, configure: configure)
      defer { nonIOSRenderer.unmount() }
      XCTAssertFalse(nonIOSBackend.liveNodes.values.contains {
        $0.kind == .container && $0.props.clipped && abs($0.props.cornerRadius - 26) < 0.5
      })
    }
  }
}
