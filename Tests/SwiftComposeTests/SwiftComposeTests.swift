import SwiftCompose
import XCTest

final class SwiftComposeDSLTests: XCTestCase {
  func testTextInheritsTypographyUnlessARoleIsProvided() throws {
    let session = ComposeSession {
      Column {
        Text("Inherit")
        Text("Override", typography: .displayLarge, fontSize: 16, fontWeight: .medium)
      }
    }
    defer { session.close() }
    let root = try XCTUnwrap(session.render().root)
    let inherited = try XCTUnwrap(root.children.first)
    let styled = try XCTUnwrap(root.children.last)
    XCTAssertNil(inherited.props.first { $0.propId == ComposePropID.typography })
    XCTAssertEqual(
      styled.props.first { $0.propId == ComposePropID.typography }?.value,
      .enumCode(TypographyRole.displayLarge.rawValue))
    XCTAssertEqual(styled.props.first { $0.propId == ComposePropID.fontSize }?.value, .double(16))
    XCTAssertEqual(
      styled.props.first { $0.propId == ComposePropID.fontWeight }?.value,
      .enumCode(FontWeight.medium.rawValue))
  }

  func testSystemColorsAreScopedAndRefreshOnlyOnChange() throws {
    let roles = ComposeSystemTheme.Role.allCases
    let light = roles.map { "\($0.rawValue)=ff112233" }.joined(separator: ",")
    let dark = roles.reversed().map { "\($0.rawValue)=ffaabbcc" }.joined(separator: ",")
    let initial = ComposeSystemTheme(isDark: false, light: light, dark: dark)
    let updated = ComposeSystemTheme(isDark: true, light: light, dark: dark)
    func screen() -> Text {
      let theme = ComposeSystemTheme.current
      let colors = theme?.isDark == true ? theme?.dark : theme?.light
      return Text("Preview", color: colors?[.primary])
    }
    let session = ComposeSession { screen() }
    let other = ComposeSession { screen() }
    defer { session.close(); other.close() }
    session.updateSystemTheme(initial)
    let root = try XCTUnwrap(session.render().root)
    XCTAssertEqual(root.props.first { $0.propId == ComposePropID.color }?.value, .color(0xFF11_2233))
    XCTAssertNil(ComposeSystemTheme.current)
    XCTAssertNil(other.render().root?.props.first { $0.propId == ComposePropID.color })
    session.updateSystemTheme(initial)
    XCTAssertNil(session.renderIfNeeded())
    session.updateSystemTheme(updated)
    let changed = try XCTUnwrap(session.renderIfNeeded())
    XCTAssertNotEqual(changed.mode, NativeCommitMode.noop.rawValue)
    let color = session.currentRoot?.props.first { $0.propId == ComposePropID.color }
    XCTAssertEqual(color?.value, .color(0xFFAA_BBCC))
    for invalid in ["", "primary=ff112233", light + ",primary=ff112233"] {
      let fallback = ComposeSystemTheme(isDark: true, light: invalid, dark: dark)
      XCTAssertTrue(fallback.isDark)
      XCTAssertNil(fallback.light)
      XCTAssertNil(fallback.dark)
    }
  }

  func testNavigationBarOnlyEmitsAnExplicitContainerColor() throws {
    let session = ComposeSession {
      Column {
        NavigationBar { Text("Default") }
        NavigationBar(containerColor: 0xFFE8E8E6) { Text("Custom") }
      }
    }
    defer { session.close() }
    let root = try XCTUnwrap(session.render().root)
    let colors = root.children.map { bar in
      bar.props.first { $0.propId == ComposePropID.containerColor }?.value
    }
    XCTAssertEqual(colors, [nil, .color(0xFFE8E8E6)])
  }

  func testContextMenuDispatchAndSystemLinks() throws {
    var selections = [Int]()
    let session = ComposeSession {
      Column {
        ActionMenu(label: "Edit", items: ["Pin", "Archive"], contextual: true) { selections.append($0) }
        InfoPopover(label: "Help", message: "Choose an action")
        WebLink(label: "Share", url: "https://example.com", share: true)
      }
    }
    let root = try XCTUnwrap(session.render().root)
    XCTAssertEqual(root.children.map(\.kindId),
      [ComposeKindID.actionMenu, ComposeKindID.infoPopover, ComposeKindID.webLink])
    let menu = root.children[0]
    XCTAssertTrue(menu.props.contains { $0.propId == ComposePropID.contextual && $0.value == .bool(true) })
    XCTAssertTrue(root.children[1].props.contains { $0.propId == ComposePropID.message && $0.value == .string("Choose an action") })
    XCTAssertTrue(root.children[2].props.contains { $0.propId == ComposePropID.share && $0.value == .bool(true) })
    guard case .handler(let token) = menu.props.first(where: { $0.propId == ComposePropID.onSelect })?.value else {
      return XCTFail("Missing menu handler")
    }
    let event = NativeHostEvent(sessionEpoch: session.sessionEpoch, nodeId: menu.nodeId,
      propId: ComposePropID.onSelect, handlerToken: token, value: .int(1))
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(event)))
    XCTAssertEqual(selections, [1])
  }

  func testWrappingLayoutPreservesChildAndModifierOrder() throws {
    let session = ComposeSession {
      FlowRow(horizontalSpacing: 8, verticalSpacing: 6, maxItemsInEachRow: 2) {
        Text("First").width(96).aspectRatio(2).height(48)
        Text("Second")
      }
    }
    let root = try XCTUnwrap(session.render().root)
    XCTAssertEqual(root.kindId, ComposeKindID.flowRow)
    XCTAssertEqual(root.props.first { $0.propId == ComposePropID.maxItemsInEachRow }?.value, .int(2))
    XCTAssertEqual(root.children.count, 2)
    let first = try XCTUnwrap(root.children.first)
    XCTAssertEqual(first.modifiers.map(\.modifierId),
      [ComposeModifierID.width, ComposeModifierID.aspectRatio, ComposeModifierID.height])
    XCTAssertTrue(first.props.contains { $0.value == .string("First") })
  }

  private let slidersPath =
    "M40,88H73a32,32,0,0,0,62,0h81a8,8,0,0,0,0-16H135a32,32,0,0,0-62,0H40a8,8,0,0,0,0,16Z"
  private let listBulletsPath =
    "M88,64a8,8,0,0,1,8-8H216a8,8,0,0,1,0,16H96A8,8,0,0,1,88,64Z"

  func testComposeMVPTreeSnapshotAndInteractiveTransitions() throws {
    var selectedTab = 0
    var counter = 0
    var darkAccentEnabled = false
    var notificationsEnabled = true

    let session = ComposeSession {
      Scaffold(
        topBar: {
          TopAppBar(
            title: { Text("SwiftCompose MVP", fontSize: 20, fontWeight: .bold) },
            actions: {
              Button("Reset", variant: .text) {
                counter = 0
                darkAccentEnabled = false
              }
            }
          )
        },
        bottomBar: {
          NavigationBar {
            NavigationBarItem(
              selected: selectedTab == 0,
              onClick: { selectedTab = 0 },
              icon: {
                VectorIcon(
                  svgPath: self.slidersPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: false,
                  contentDescription: "Controls"
                )
              },
              label: { Text("Controls") }
            )
            NavigationBarItem(
              selected: selectedTab == 1,
              onClick: { selectedTab = 1 },
              icon: {
                VectorIcon(
                  svgPath: self.listBulletsPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: true,
                  contentDescription: "List"
                )
              },
              label: { Text("List") }
            )
          }
        },
        content: {
          if selectedTab == 0 {
            Column(verticalSpacing: 12, horizontalAlignment: .start) {
              Text("Count: \(counter)", fontSize: 18, fontWeight: .semiBold)
                .padding(16)
                .background(0xFFEADDFF)
                .clipRounded(12)
                .padding(8)

              Row(horizontalSpacing: 8, verticalAlignment: .centerVertically) {
                Button("Filled", variant: .filled) { counter += 1 }
                Button("Tonal", variant: .tonal) { counter += 2 }
                Button("Outlined", variant: .outlined) { counter += 3 }
                Button("Text", variant: .text) { counter += 4 }
              }

              Switch(checked: darkAccentEnabled) { darkAccentEnabled = $0 }
              Switch(checked: notificationsEnabled) { notificationsEnabled = $0 }
            }
            .fillMaxSize()
            .padding(horizontal: 16, vertical: 12)
          } else {
            LazyColumn(scrollKey: "inventory", verticalSpacing: 8) {
              for idx in 0..<3 {
                ListItem(
                  headlineContent: { Text("Row \(idx)") },
                  supportingContent: { Text("Supporting \(idx)") },
                  leadingContent: {
                    VectorIcon(svgPath: self.listBulletsPath, viewBox: 256, size: 24)
                  },
                  trailingContent: {
                    Switch(checked: idx == 0 ? darkAccentEnabled : notificationsEnabled) { val in
                      if idx == 0 { darkAccentEnabled = val } else { notificationsEnabled = val }
                    }
                  }
                )
                .key("list-row-\(idx)")
              }
            }
          }
        }
      )
    }

    // Handshake with matching schema succeeds.
    try session.validateHandshake(hostSchema: ComposeSchema.schema)
    let host = NativeHeadlessHost(hostSchema: ComposeSchema.schema)

    // Initial full render + JSON wire round-trip.
    let initialBatch = session.render()
    XCTAssertEqual(initialBatch.mode, "full")
    XCTAssertEqual(initialBatch.schema, ComposeSchema.schema)
    let initialJSON = session.encodeBatchJSON(initialBatch)
    try host.applyBatchJSON(initialJSON)
    XCTAssertEqual(host.root, session.currentRoot)

    let root = try XCTUnwrap(host.root)
    XCTAssertEqual(root.kindId, ComposeKindID.scaffold)
    XCTAssertEqual(
      root.slots.map(\.slotId),
      [ComposeSlotID.topBar, ComposeSlotID.bottomBar, ComposeSlotID.content]
    )

    // Verify ordered modifier chain on counter Text (padding -> background -> clipRounded -> padding).
    let contentColumn = try XCTUnwrap(
      root.slots.first(where: { $0.slotId == ComposeSlotID.content })?.children.first
    )
    XCTAssertEqual(contentColumn.kindId, ComposeKindID.column)
    XCTAssertEqual(
      contentColumn.modifiers.map(\.modifierId),
      [ComposeModifierID.fillMaxSize, ComposeModifierID.paddingSymmetric]
    )

    let counterText = contentColumn.children[0]
    XCTAssertEqual(counterText.kindId, ComposeKindID.text)
    XCTAssertEqual(
      counterText.modifiers.map(\.modifierId),
      [
        ComposeModifierID.paddingAll,
        ComposeModifierID.background,
        ComposeModifierID.clipRounded,
        ComposeModifierID.paddingAll,
      ]
    )
    XCTAssertEqual(counterText.modifiers[0].args, [.double(16)])
    XCTAssertEqual(counterText.modifiers[3].args, [.double(8)])

    // Verify vector icon payload carries currentContentColor and autoMirrorInRTL.
    let bottomBar = try XCTUnwrap(
      root.slots.first(where: { $0.slotId == ComposeSlotID.bottomBar })?.children.first
    )
    let listTabItem = bottomBar.children[1]
    let listIcon = try XCTUnwrap(
      listTabItem.slots.first(where: { $0.slotId == ComposeSlotID.icon })?.children.first
    )
    XCTAssertEqual(listIcon.kindId, ComposeKindID.vectorIcon)
    guard
      case .vector(let vectorPayload)? = listIcon.props.first(where: {
        $0.propId == ComposePropID.vectorPayload
      })?.value
    else {
      return XCTFail("Expected vector payload on VectorIcon")
    }
    XCTAssertTrue(vectorPayload.autoMirrorInRTL)
    XCTAssertEqual(vectorPayload.viewBoxWidth, 256)
    XCTAssertEqual(vectorPayload.layers.first?.fillCurrentContent, true)

    // Tap "Filled" button -> counter increments -> delta batch updates only counter Text.
    let buttonRow = contentColumn.children[1]
    let filledButton = buttonRow.children[0]
    guard
      case .handler(let filledToken)? = filledButton.props.first(where: {
        $0.propId == ComposePropID.onClick
      })?.value
    else {
      return XCTFail("Expected onClick handler on Button")
    }
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(
          sessionEpoch: 1,
          nodeId: filledButton.nodeId,
          propId: ComposePropID.onClick,
          handlerToken: filledToken
        )
      )
    )
    XCTAssertEqual(counter, 1)

    let afterClickBatch = session.render()
    XCTAssertEqual(afterClickBatch.mode, "delta")
    XCTAssertEqual(afterClickBatch.patches.count, 1)
    XCTAssertEqual(afterClickBatch.patches[0].nodeId, counterText.nodeId)
    try host.applyBatchJSON(session.encodeBatchJSON(afterClickBatch))
    XCTAssertEqual(host.root, session.currentRoot)

    // Toggle Switch via controlled write-back event -> checked becomes true with ackEdit.
    let switch1 = contentColumn.children[2]
    guard
      case .handler(let switchToken)? = switch1.props.first(where: {
        $0.propId == ComposePropID.onCheckedChange
      })?.value
    else {
      return XCTFail("Expected onCheckedChange handler on Switch")
    }
    let switchEvent = host.simulateUserEdit(
      nodeId: switch1.nodeId,
      propId: ComposePropID.checked,
      handlerToken: switchToken,
      newValue: .bool(true)
    )
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(switchEvent)))
    XCTAssertTrue(darkAccentEnabled)

    let afterSwitchBatch = session.render()
    XCTAssertEqual(afterSwitchBatch.mode, "delta")
    XCTAssertEqual(afterSwitchBatch.ackEdits.count, 1)
    XCTAssertEqual(afterSwitchBatch.ackEdits[0].propId, ComposePropID.checked)
    XCTAssertEqual(afterSwitchBatch.ackEdits[0].ackEditSeq, 1)
    XCTAssertFalse(afterSwitchBatch.ackEdits[0].forceOverride)
    try host.applyBatch(afterSwitchBatch)
    XCTAssertEqual(host.displayedValue(nodeId: switch1.nodeId, propId: ComposePropID.checked), .bool(true))

    // Switch tab to "List" -> LazyColumn + ListItem with isolated named slots renders.
    guard
      case .handler(let listTabToken)? = listTabItem.props.first(where: {
        $0.propId == ComposePropID.onClick
      })?.value
    else {
      return XCTFail("Expected onClick handler on NavigationBarItem")
    }
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(
          sessionEpoch: 1,
          nodeId: listTabItem.nodeId,
          propId: ComposePropID.onClick,
          handlerToken: listTabToken
        )
      )
    )
    XCTAssertEqual(selectedTab, 1)

    let tabSwitchBatch = session.render()
    try host.applyBatchJSON(session.encodeBatchJSON(tabSwitchBatch))
    let updatedRoot = try XCTUnwrap(host.root)
    let lazyCol = try XCTUnwrap(
      updatedRoot.slots.first(where: { $0.slotId == ComposeSlotID.content })?.children.first
    )
    XCTAssertEqual(lazyCol.kindId, ComposeKindID.lazyColumn)
    XCTAssertEqual(lazyCol.props.first(where: { $0.propId == ComposePropID.scrollKey })?.value, .string("inventory"))
    XCTAssertEqual(lazyCol.children.count, 3)

    let firstRow = lazyCol.children[0]
    XCTAssertEqual(firstRow.kindId, ComposeKindID.listItem)
    XCTAssertEqual(
      firstRow.slots.map(\.slotId),
      [
        ComposeSlotID.headlineContent,
        ComposeSlotID.supportingContent,
        ComposeSlotID.leadingContent,
        ComposeSlotID.trailingContent,
      ]
    )
    // Verify named slot children have completely distinct nodeIds.
    let slotChildIds = firstRow.slots.flatMap { $0.children.map(\.nodeId) }
    XCTAssertEqual(Set(slotChildIds).count, slotChildIds.count)
  }

  func testComposeSchemaMismatchAbortsSession() {
    let session = ComposeSession { Text("Hello") }
    let wrongSchema = BridgeSchema(
      toolkitId: "compose",
      schemaVersion: 99,
      schemaHash: ComposeSchema.schemaHash
    )
    XCTAssertThrowsError(try session.validateHandshake(hostSchema: wrongSchema))
    XCTAssertTrue(session.terminated)
  }

  func testComposeOptionalBranchPreservesFollowingSiblingNodeIdAndModifierClick() throws {
    var showBanner = false
    var tapped = 0
    let session = ComposeSession {
      Column {
        if showBanner {
          Text("Banner")
        }
        Text("Footer").clickable { tapped += 1 }
      }
    }

    let first = session.render()
    let footerBefore = first.root!.children[0]

    showBanner = true
    let second = session.render()
    let footerAfter = session.currentRoot!.children[1]
    XCTAssertEqual(second.mode, "delta")
    XCTAssertEqual(footerBefore.nodeId, footerAfter.nodeId)

    guard case .handler(let clickToken) = footerAfter.modifiers[0].args[0] else {
      return XCTFail("Expected clickable modifier handler token")
    }
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(
          sessionEpoch: 1,
          nodeId: footerAfter.nodeId,
          propId: 0,
          handlerToken: clickToken
        )
      )
    )
    XCTAssertEqual(tapped, 1)
  }

  func testComposeThemeAndCuratedMobileComponents() throws {
    var darkTheme = false
    var cardClicks = 0
    var chipSelected = false
    var iconClicks = 0
    var checkboxChecked = false
    var radioSelected = 0
    var sliderValue = 0.25
    var textValue = "Hello"
    var searchQuery = ""
    var submittedSearch = ""
    var segmentIndex = 0
    var menuExpanded = true
    var menuChoice = -1
    var menuDismissed = 0
    var selectedDate = 1_766_620_800.0
    var sheetPresented = true
    var sheetToken = 1
    var sheetDismissed = 0
    var dialogPresented = true
    var dialogConfirmed = 0
    var dialogDismissed = 0
    var actionSheetPresented = true
    var actionChoice = -1
    var actionDismissed = 0

    let session = ComposeSession {
      Theme(
        darkTheme: darkTheme,
        primary: 0xFF6750A4,
        onPrimary: 0xFFFFFFFF,
        primaryContainer: 0xFFEADDFF,
        onPrimaryContainer: 0xFF21005D,
        secondary: 0xFF625B71,
        onSecondary: 0xFFFFFFFF,
        secondaryContainer: 0xFFE8DEF8,
        onSecondaryContainer: 0xFF1D192B,
        tertiary: 0xFF7D5260,
        onTertiary: 0xFFFFFFFF,
        tertiaryContainer: 0xFFFFD8E4,
        onTertiaryContainer: 0xFF31111D,
        error: 0xFFB3261E,
        onError: 0xFFFFFFFF,
        errorContainer: 0xFFF9DEDC,
        onErrorContainer: 0xFF410E0B,
        background: darkTheme ? 0xFF141218 : 0xFFFEF7FF,
        onBackground: darkTheme ? 0xFFE6E0E9 : 0xFF1D1B20,
        surface: darkTheme ? 0xFF141218 : 0xFFFEF7FF,
        onSurface: darkTheme ? 0xFFE6E0E9 : 0xFF1D1B20,
        surfaceVariant: 0xFFE7E0EC,
        onSurfaceVariant: 0xFF49454F,
        surfaceContainerLowest: 0xFFFFFFFF,
        surfaceContainerLow: 0xFFF7F2FA,
        surfaceContainer: 0xFFF3EDF7,
        surfaceContainerHigh: 0xFFECE6F0,
        surfaceContainerHighest: 0xFFE6E0E9,
        outline: 0xFF79747E,
        outlineVariant: 0xFFCAC4D0
      ) {
        Column(verticalSpacing: 8) {
          Box(contentAlignment: .center) {
            Card(variant: .outlined, onClick: { cardClicks += 1 }) {
              Text("Card body")
            }
            .border(width: 1, color: 0xFF79747E, cornerRadius: 12)
            .opacity(0.95)
          }

          Row(horizontalSpacing: 8) {
            Spacer(width: 12, height: 8)
            Text("Weighted").weight(1.0)
            Badge(text: "5") {
              IconButton(variant: .tonal, onClick: { iconClicks += 1 }) {
                VectorIcon(svgPath: self.slidersPath, viewBox: 256, size: 20)
              }
            }
          }

          HorizontalDivider(thickness: 1, color: 0xFFCAC4D0)
          LinearProgressIndicator(progress: 0.6)
          CircularProgressIndicator(strokeWidth: 3)

          FilterChip(
            selected: chipSelected,
            label: "Active",
            onClick: { chipSelected.toggle() },
            leadingIcon: { VectorIcon(svgPath: self.slidersPath, viewBox: 256, size: 16) }
          )

          LazyVerticalGrid(columns: 2, horizontalSpacing: 8, verticalSpacing: 8) {
            Text("Cell A")
            Text("Cell B")
          }

          Checkbox(checked: checkboxChecked) { checkboxChecked = $0 }
          RadioButton(selected: radioSelected == 1) { radioSelected = 1 }
          Slider(value: sliderValue, min: 0.0, max: 1.0) { sliderValue = $0 }

          OutlinedTextField(
            value: textValue,
            label: "Email",
            placeholder: "you@example.com",
            supportingText: "Required",
            isError: false,
            isSecure: false,
            enabled: true
          ) { textValue = $0 }

          SearchBar(
            query: searchQuery,
            placeholder: "Search",
            onQueryChange: { searchQuery = $0 },
            onSearch: { submittedSearch = $0 }
          )

          SingleChoiceSegmentedButtonRow {
            SegmentedButton(selected: segmentIndex == 0, label: "Day") { segmentIndex = 0 }
            SegmentedButton(selected: segmentIndex == 1, label: "Week") { segmentIndex = 1 }
          }

          DropdownMenu(
            expanded: menuExpanded,
            items: ["Copy", "Share", "Delete"],
            onSelect: { menuChoice = $0 },
            onDismiss: {
              menuDismissed += 1
              menuExpanded = false
            }
          ) {
            Text("Menu Anchor")
          }

          DatePicker(dialogLabel: "Delivery", epochSeconds: selectedDate) { selectedDate = $0 }

          ModalBottomSheet(
            isPresented: sheetPresented,
            presentationToken: sheetToken,
            onDismiss: {
              sheetDismissed += 1
              sheetPresented = false
            }
          ) {
            Text("Sheet Content")
          }

          AlertDialog(
            isPresented: dialogPresented,
            presentationToken: 1,
            title: "Delete Item",
            message: "Are you sure?",
            confirmLabel: "Delete",
            dismissLabel: "Cancel",
            isDestructive: true,
            onConfirm: { dialogConfirmed += 1 },
            onDismiss: {
              dialogDismissed += 1
              dialogPresented = false
            }
          )

          ActionSheet(
            isPresented: actionSheetPresented,
            presentationToken: 1,
            title: "Actions",
            items: ["Archive", "Delete"],
            destructiveIndex: 1,
            cancelLabel: "Cancel",
            onSelect: { actionChoice = $0 },
            onDismiss: {
              actionDismissed += 1
              actionSheetPresented = false
            }
          )
        }
      }
    }

    try session.validateHandshake(hostSchema: ComposeSchema.schema)
    let host = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    let initialBatch = session.render()
    try host.applyBatchJSON(session.encodeBatchJSON(initialBatch))

    let themeRoot = try XCTUnwrap(host.root)
    XCTAssertEqual(themeRoot.kindId, ComposeKindID.theme)
    XCTAssertEqual(themeRoot.props.count, 31)
    XCTAssertEqual(themeRoot.props.first { $0.propId == ComposePropID.useSystemTypography }?.value, .bool(false))

    let col = themeRoot.children[0]
    XCTAssertEqual(col.kindId, ComposeKindID.column)
    XCTAssertEqual(col.children.count, 18)

    // Verify new modifiers on card & weighted text
    let cardNode = col.children[0].children[0]
    XCTAssertEqual(cardNode.kindId, ComposeKindID.card)
    XCTAssertEqual(cardNode.modifiers.map(\.modifierId), [ComposeModifierID.border, ComposeModifierID.opacity])

    let rowNode = col.children[1]
    XCTAssertEqual(rowNode.children[0].kindId, ComposeKindID.spacer)
    XCTAssertEqual(rowNode.children[1].modifiers.map(\.modifierId), [ComposeModifierID.weight])
    XCTAssertEqual(rowNode.children[2].kindId, ComposeKindID.badge)

    // Verify FilterChip slot + tap
    let chipNode = col.children[5]
    XCTAssertEqual(chipNode.kindId, ComposeKindID.filterChip)
    XCTAssertEqual(chipNode.slots.map(\.slotId), [ComposeSlotID.leadingIcon])
    guard case .handler(let chipTok)? = chipNode.props.first(where: { $0.propId == ComposePropID.onClick })?.value else {
      return XCTFail("Expected onClick handler on FilterChip")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: chipNode.nodeId, propId: ComposePropID.onClick, handlerToken: chipTok)))
    XCTAssertTrue(chipSelected)

    // Verify LazyVerticalGrid columns prop
    let gridNode = col.children[6]
    XCTAssertEqual(gridNode.kindId, ComposeKindID.lazyVerticalGrid)
    XCTAssertEqual(gridNode.props.first(where: { $0.propId == ComposePropID.columns })?.value, .int(2))

    // Verify controlled Slider double write-back + ackEdit
    let sliderNode = col.children[9]
    XCTAssertEqual(sliderNode.kindId, ComposeKindID.slider)
    guard case .handler(let sliderTok)? = sliderNode.props.first(where: { $0.propId == ComposePropID.onValueChange })?.value else {
      return XCTFail("Expected onValueChange handler on Slider")
    }
    let sliderEv = host.simulateUserEdit(nodeId: sliderNode.nodeId, propId: ComposePropID.value, handlerToken: sliderTok, newValue: .double(0.75))
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(sliderEv)))
    XCTAssertEqual(sliderValue, 0.75, accuracy: 1e-6)

    // Verify controlled OutlinedTextField with IME composing + ackEditSeq
    let textFieldNode = col.children[10]
    XCTAssertEqual(textFieldNode.kindId, ComposeKindID.outlinedTextField)
    guard case .handler(let tfTok)? = textFieldNode.props.first(where: { $0.propId == ComposePropID.onValueChange })?.value else {
      return XCTFail("Expected onValueChange handler on OutlinedTextField")
    }
    let tfEv = host.simulateUserEdit(nodeId: textFieldNode.nodeId, propId: ComposePropID.value, handlerToken: tfTok, newValue: .string("Hello!"), isComposing: true)
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(tfEv)))
    XCTAssertEqual(textValue, "Hello!")

    // Verify SearchBar query & submit
    let searchNode = col.children[11]
    XCTAssertEqual(searchNode.kindId, ComposeKindID.searchBar)
    guard case .handler(let searchSubmitTok)? = searchNode.props.first(where: { $0.propId == ComposePropID.onSearch })?.value else {
      return XCTFail("Expected onSearch handler on SearchBar")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: searchNode.nodeId, propId: ComposePropID.onSearch, handlerToken: searchSubmitTok, value: .string("swift"))))
    XCTAssertEqual(submittedSearch, "swift")

    // Verify SegmentedButtonRow + SegmentedButton
    let segRow = col.children[12]
    XCTAssertEqual(segRow.kindId, ComposeKindID.singleChoiceSegmentedButtonRow)
    XCTAssertEqual(segRow.children.count, 2)
    guard case .handler(let seg1Tok)? = segRow.children[1].props.first(where: { $0.propId == ComposePropID.onClick })?.value else {
      return XCTFail("Expected onClick handler on SegmentedButton")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: segRow.children[1].nodeId, propId: ComposePropID.onClick, handlerToken: seg1Tok)))
    XCTAssertEqual(segmentIndex, 1)

    // Verify DropdownMenu stringList items + onSelect
    let menuNode = col.children[13]
    XCTAssertEqual(menuNode.kindId, ComposeKindID.dropdownMenu)
    XCTAssertEqual(menuNode.props.first(where: { $0.propId == ComposePropID.items })?.value, .stringList(["Copy", "Share", "Delete"]))
    guard case .handler(let menuSelTok)? = menuNode.props.first(where: { $0.propId == ComposePropID.onSelect })?.value else {
      return XCTFail("Expected onSelect handler on DropdownMenu")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: menuNode.nodeId, propId: ComposePropID.onSelect, handlerToken: menuSelTok, value: .int(2))))
    XCTAssertEqual(menuChoice, 2)

    // Verify DatePicker double callback
    let pickerNode = col.children[14]
    XCTAssertEqual(pickerNode.props.first(where: { $0.propId == ComposePropID.dialogLabel })?.value, .string("Delivery"))
    guard case .handler(let pickerTok)? = pickerNode.props.first(where: { $0.propId == ComposePropID.onDateSelected })?.value else {
      return XCTFail("Expected onDateSelected handler on DatePicker")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: pickerNode.nodeId, propId: ComposePropID.onDateSelected, handlerToken: pickerTok, value: .double(1_766_707_200.0))))
    XCTAssertEqual(selectedDate, 1_766_707_200.0, accuracy: 1e-6)

    // Verify ModalBottomSheet, AlertDialog, ActionSheet callbacks
    let sheetNode = col.children[15]
    guard case .handler(let sheetDismissTok)? = sheetNode.props.first(where: { $0.propId == ComposePropID.onDismiss })?.value else {
      return XCTFail("Expected onDismiss handler on ModalBottomSheet")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: sheetNode.nodeId, propId: ComposePropID.onDismiss, handlerToken: sheetDismissTok)))
    XCTAssertEqual(sheetDismissed, 1)

    let dialogNode = col.children[16]
    guard case .handler(let dialogConfirmTok)? = dialogNode.props.first(where: { $0.propId == ComposePropID.onConfirm })?.value else {
      return XCTFail("Expected onConfirm handler on AlertDialog")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: dialogNode.nodeId, propId: ComposePropID.onConfirm, handlerToken: dialogConfirmTok)))
    XCTAssertEqual(dialogConfirmed, 1)

    let actionNode = col.children[17]
    guard case .handler(let actionSelTok)? = actionNode.props.first(where: { $0.propId == ComposePropID.onSelect })?.value else {
      return XCTFail("Expected onSelect handler on ActionSheet")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: actionNode.nodeId, propId: ComposePropID.onSelect, handlerToken: actionSelTok, value: .int(1))))
    XCTAssertEqual(actionChoice, 1)

    // Toggle darkTheme + bump sheetToken -> verify clean delta round-trip with ackEdits
    darkTheme = true
    sheetPresented = true
    sheetToken = 2
    let deltaBatch = session.render()
    XCTAssertEqual(deltaBatch.ackEdits.count, 2)
    try host.applyBatchJSON(session.encodeBatchJSON(deltaBatch))
    XCTAssertEqual(host.root, session.currentRoot)
    _ = (cardClicks, iconClicks, checkboxChecked, radioSelected, menuDismissed, dialogDismissed, actionDismissed)
  }

  func testComposeDeepMobileCapabilities() throws {
    var refreshing = false
    var refreshCount = 0
    var dismissStartCount = 0
    var dismissEndCount = 0
    var backClicks = 0
    var snackbarActionClicks = 0
    var snackbarDismissCount = 0
    var snackbarRevision = 1
    var emailValue = "bad"
    var submittedEmail = ""

    let session = ComposeSession {
      Scaffold(
        snackbarMessage: "Saved draft",
        snackbarActionLabel: "Undo",
        snackbarRevision: snackbarRevision,
        onSnackbarAction: { snackbarActionClicks += 1 },
        onSnackbarDismiss: { snackbarDismissCount += 1 },
        topBar: {
          TopAppBar(
            style: .large,
            showBack: true,
            onBack: { backClicks += 1 },
            title: { Text("Release Inspector") }
          )
        },
        content: {
          PullToRefreshBox(
            isRefreshing: refreshing,
            onRefresh: {
              refreshing = true
              refreshCount += 1
            }
          ) {
            Column(verticalSpacing: 12) {
              SwipeToDismissBox(
                enableStart: true,
                enableEnd: true,
                startLabel: "Complete",
                endLabel: "Archive",
                startColor: 0xFF2E7D32,
                endColor: 0xFFB3261E,
                onDismissStart: { dismissStartCount += 1 },
                onDismissEnd: { dismissEndCount += 1 }
              ) {
                Card(variant: .outlined) {
                  Text("Swipeable Item")
                }
              }

              OutlinedTextField(
                value: emailValue,
                label: "Owner Email",
                placeholder: "owner@example.com",
                supportingText: "Use team address",
                errorText: "Invalid email format",
                singleLine: true,
                imeAction: .next,
                onSubmit: { submittedEmail = $0 }
              ) { emailValue = $0 }

              LazyVerticalGrid(
                horizontalSpacing: 12,
                verticalSpacing: 12,
                minColumnWidth: 160
              ) {
                Text("Adaptive Cell 1")
                Text("Adaptive Cell 2")
              }
            }
          }
        }
      )
    }

    try session.validateHandshake(hostSchema: ComposeSchema.schema)
    let host = NativeHeadlessHost(hostSchema: ComposeSchema.schema)
    let batch = session.render()
    try host.applyBatchJSON(session.encodeBatchJSON(batch))

    let scaffold = try XCTUnwrap(host.root)
    XCTAssertEqual(scaffold.kindId, ComposeKindID.scaffold)
    XCTAssertEqual(
      scaffold.props.first(where: { $0.propId == ComposePropID.snackbarMessage })?.value,
      .string("Saved draft")
    )
    XCTAssertEqual(
      scaffold.props.first(where: { $0.propId == ComposePropID.snackbarActionLabel })?.value,
      .string("Undo")
    )
    XCTAssertEqual(
      scaffold.props.first(where: { $0.propId == ComposePropID.snackbarRevision })?.value,
      .int(1)
    )

    // Verify Snackbar action + dismiss callbacks
    guard case .handler(let snackActionTok)? = scaffold.props.first(where: { $0.propId == ComposePropID.onSnackbarAction })?.value else {
      return XCTFail("Expected onSnackbarAction handler on Scaffold")
    }
    guard case .handler(let snackDismissTok)? = scaffold.props.first(where: { $0.propId == ComposePropID.onSnackbarDismiss })?.value else {
      return XCTFail("Expected onSnackbarDismiss handler on Scaffold")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: scaffold.nodeId, propId: ComposePropID.onSnackbarAction, handlerToken: snackActionTok)))
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: scaffold.nodeId, propId: ComposePropID.onSnackbarDismiss, handlerToken: snackDismissTok)))
    XCTAssertEqual(snackbarActionClicks, 1)
    XCTAssertEqual(snackbarDismissCount, 1)

    // Verify TopAppBar style, showBack, and onBack
    let topBar = try XCTUnwrap(scaffold.slots.first(where: { $0.slotId == ComposeSlotID.topBar })?.children.first)
    XCTAssertEqual(topBar.kindId, ComposeKindID.topAppBar)
    XCTAssertEqual(topBar.props.first(where: { $0.propId == ComposePropID.style })?.value, .enumCode(TopAppBarStyle.large.rawValue))
    XCTAssertEqual(topBar.props.first(where: { $0.propId == ComposePropID.showBack })?.value, .bool(true))
    guard case .handler(let backTok)? = topBar.props.first(where: { $0.propId == ComposePropID.onBack })?.value else {
      return XCTFail("Expected onBack handler on TopAppBar")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: topBar.nodeId, propId: ComposePropID.onBack, handlerToken: backTok)))
    XCTAssertEqual(backClicks, 1)

    // Verify PullToRefreshBox props & onRefresh event
    let ptrBox = try XCTUnwrap(scaffold.slots.first(where: { $0.slotId == ComposeSlotID.content })?.children.first)
    XCTAssertEqual(ptrBox.kindId, ComposeKindID.pullToRefreshBox)
    XCTAssertEqual(ptrBox.props.first(where: { $0.propId == ComposePropID.isRefreshing })?.value, .bool(false))
    guard case .handler(let refreshTok)? = ptrBox.props.first(where: { $0.propId == ComposePropID.onRefresh })?.value else {
      return XCTFail("Expected onRefresh handler on PullToRefreshBox")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: ptrBox.nodeId, propId: ComposePropID.onRefresh, handlerToken: refreshTok)))
    XCTAssertEqual(refreshCount, 1)
    XCTAssertTrue(refreshing)

    let col = ptrBox.children[0]
    // Verify SwipeToDismissBox props & both start/end events
    let swipeBox = col.children[0]
    XCTAssertEqual(swipeBox.kindId, ComposeKindID.swipeToDismissBox)
    XCTAssertEqual(swipeBox.props.first(where: { $0.propId == ComposePropID.enableStart })?.value, .bool(true))
    XCTAssertEqual(swipeBox.props.first(where: { $0.propId == ComposePropID.enableEnd })?.value, .bool(true))
    XCTAssertEqual(swipeBox.props.first(where: { $0.propId == ComposePropID.startLabel })?.value, .string("Complete"))
    XCTAssertEqual(swipeBox.props.first(where: { $0.propId == ComposePropID.endLabel })?.value, .string("Archive"))
    XCTAssertEqual(swipeBox.props.first(where: { $0.propId == ComposePropID.startColor })?.value, .color(0xFF2E7D32))
    XCTAssertEqual(swipeBox.props.first(where: { $0.propId == ComposePropID.endColor })?.value, .color(0xFFB3261E))
    guard case .handler(let startTok)? = swipeBox.props.first(where: { $0.propId == ComposePropID.onDismissStart })?.value else {
      return XCTFail("Expected onDismissStart handler on SwipeToDismissBox")
    }
    guard case .handler(let endTok)? = swipeBox.props.first(where: { $0.propId == ComposePropID.onDismissEnd })?.value else {
      return XCTFail("Expected onDismissEnd handler on SwipeToDismissBox")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: swipeBox.nodeId, propId: ComposePropID.onDismissStart, handlerToken: startTok)))
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: swipeBox.nodeId, propId: ComposePropID.onDismissEnd, handlerToken: endTok)))
    XCTAssertEqual(dismissStartCount, 1)
    XCTAssertEqual(dismissEndCount, 1)

    // Verify OutlinedTextField errorText, imeAction, and onSubmit
    let tfNode = col.children[1]
    XCTAssertEqual(tfNode.kindId, ComposeKindID.outlinedTextField)
    XCTAssertEqual(tfNode.props.first(where: { $0.propId == ComposePropID.errorText })?.value, .string("Invalid email format"))
    XCTAssertEqual(tfNode.props.first(where: { $0.propId == ComposePropID.imeAction })?.value, .enumCode(ImeAction.next.rawValue))
    guard case .handler(let submitTok)? = tfNode.props.first(where: { $0.propId == ComposePropID.onSubmit })?.value else {
      return XCTFail("Expected onSubmit handler on OutlinedTextField")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: tfNode.nodeId, propId: ComposePropID.onSubmit, handlerToken: submitTok, value: .string("owner@team.dev"))))
    XCTAssertEqual(submittedEmail, "owner@team.dev")

    // Verify LazyVerticalGrid adaptive minColumnWidth
    let gridNode = col.children[2]
    XCTAssertEqual(gridNode.kindId, ComposeKindID.lazyVerticalGrid)
    XCTAssertEqual(gridNode.props.first(where: { $0.propId == ComposePropID.minColumnWidth })?.value, .double(160.0))

    // Verify delta update when snackbarRevision increments and refreshing changes
    snackbarRevision = 2
    let delta = session.render()
    XCTAssertEqual(delta.mode, "delta")
    try host.applyBatchJSON(session.encodeBatchJSON(delta))
    XCTAssertEqual(host.root, session.currentRoot)
  }

  func testComposeKeyboardControllerDismissAndHeightNotifications() {
    let controller = ComposeKeyboardController.shared
    controller.reset()
    defer { controller.reset() }

    final class Box: @unchecked Sendable {
      var dismissCalls = 0
      var events: [ComposeKeyboardEvent] = []
    }
    let box = Box()

    controller.setDismissHandler { box.dismissCalls += 1 }
    let token = controller.addObserver { box.events.append($0) }
    defer { controller.removeObserver(token) }

    XCTAssertTrue(controller.reportKeyboardHeight(304, viewportWidthDp: 412, viewportHeightDp: 915))
    XCTAssertTrue(controller.isVisible)
    XCTAssertEqual(controller.heightDp, 304)
    XCTAssertFalse(controller.reportKeyboardHeight(304, viewportWidthDp: 412, viewportHeightDp: 915))

    controller.dismissKeyboard()
    XCTAssertEqual(box.dismissCalls, 1)
    XCTAssertEqual(controller.dismissRequestCount, 1)

    XCTAssertTrue(controller.reportKeyboardHeight(0, viewportWidthDp: 412, viewportHeightDp: 915))
    XCTAssertFalse(controller.isVisible)
    XCTAssertEqual(controller.heightDp, 0)
    XCTAssertEqual(
      box.events,
      [
        ComposeKeyboardEvent(isVisible: true, heightDp: 304, viewportWidthDp: 412, viewportHeightDp: 915),
        ComposeKeyboardEvent(isVisible: false, heightDp: 0, viewportWidthDp: 412, viewportHeightDp: 915),
      ]
    )
  }
}
