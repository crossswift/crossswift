import SwiftArkUI
import XCTest

final class SwiftArkUIDSLTests: XCTestCase {
  func testContextMenuDispatchAndSystemLinks() throws {
    var selections = [Int]()
    let session = ArkUISession {
      Column {
        ActionMenu(label: "Edit", items: ["Pin", "Archive"], contextual: true) { selections.append($0) }
        InfoPopover(label: "Help", message: "Choose an action")
        WebLink(label: "Share", url: "https://example.com", share: true)
      }
    }
    let root = try XCTUnwrap(session.render().root)
    XCTAssertEqual(root.children.map(\.kindId),
      [ArkUIKindID.actionMenu, ArkUIKindID.infoPopover, ArkUIKindID.webLink])
    let menu = root.children[0]
    XCTAssertTrue(menu.props.contains { $0.propId == ArkUIPropID.contextual && $0.value == .bool(true) })
    XCTAssertTrue(root.children[1].props.contains { $0.propId == ArkUIPropID.message && $0.value == .string("Choose an action") })
    XCTAssertTrue(root.children[2].props.contains { $0.propId == ArkUIPropID.share && $0.value == .bool(true) })
    guard case .handler(let token) = menu.props.first(where: { $0.propId == ArkUIPropID.onSelect })?.value else {
      return XCTFail("Missing menu handler")
    }
    let event = NativeHostEvent(sessionEpoch: session.sessionEpoch, nodeId: menu.nodeId,
      propId: ArkUIPropID.onSelect, handlerToken: token, value: .int(1))
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(event)))
    XCTAssertEqual(selections, [1])
  }

  func testWrappingLayoutPreservesChildAndModifierOrder() throws {
    let session = ArkUISession {
      Flex(wrap: true, mainSpace: 8, crossSpace: 6) {
        Text("First").width(96).aspectRatio(2).height(48)
        Text("Second")
      }
    }
    let root = try XCTUnwrap(session.render().root)
    XCTAssertEqual(root.kindId, ArkUIKindID.flex)
    XCTAssertEqual(root.props.first { $0.propId == ArkUIPropID.wrap }?.value, .bool(true))
    XCTAssertEqual(root.children.count, 2)
    let first = try XCTUnwrap(root.children.first)
    XCTAssertEqual(first.modifiers.map(\.modifierId),
      [ArkUIModifierID.width, ArkUIModifierID.aspectRatio, ArkUIModifierID.height])
    XCTAssertTrue(first.props.contains { $0.value == .string("First") })
  }

  private let slidersPath =
    "M40,88H73a32,32,0,0,0,62,0h81a8,8,0,0,0,0-16H135a32,32,0,0,0-62,0H40a8,8,0,0,0,0,16Z"
  private let listBulletsPath =
    "M88,64a8,8,0,0,1,8-8H216a8,8,0,0,1,0,16H96A8,8,0,0,1,88,64Z"

  func testArkUIMVPTreeSnapshotAndInteractiveTransitions() throws {
    var selectedTab = 0
    var counter = 0
    var darkAccentEnabled = false
    var notificationsEnabled = true

    let session = ArkUISession {
      Navigation(
        title: "SwiftArkUI MVP",
        titleMode: .mini,
        menus: {
          Button("Reset", type: .capsule, buttonStyle: .textual) {
            counter = 0
            darkAccentEnabled = false
          }
        },
        content: {
          Tabs(
            index: selectedTab,
            barPosition: .end,
            onChange: { selectedTab = $0 }
          ) {
            TabContent(
              tabLabel: "Controls",
              tabIcon: {
                VectorIcon(
                  svgPath: self.slidersPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: false,
                  contentDescription: "Controls"
                )
              },
              content: {
                Column(space: 12, alignItems: .start) {
                  Text("Count: \(counter)", fontSize: 18, fontWeight: .bold)
                    .padding(16)
                    .backgroundColor(0xFFEAF2FF)
                    .borderRadius(12)
                    .padding(8)

                  Row(space: 8, alignItems: .center) {
                    Button("Emphasized", type: .capsule, buttonStyle: .emphasized) {
                      counter += 1
                    }
                    Button("Normal", type: .normal, buttonStyle: .normal) {
                      counter += 2
                    }
                    Button("Textual", type: .capsule, buttonStyle: .textual) {
                      counter += 3
                    }
                  }

                  Toggle(isOn: darkAccentEnabled, type: .switch) {
                    darkAccentEnabled = $0
                  }
                  Toggle(isOn: notificationsEnabled, type: .checkbox) {
                    notificationsEnabled = $0
                  }
                }
                .widthPercent(100)
                .padding(horizontal: 16, vertical: 12)
              }
            )

            TabContent(
              tabLabel: "List",
              tabIcon: {
                VectorIcon(
                  svgPath: self.listBulletsPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: true,
                  contentDescription: "List"
                )
              },
              content: {
                List(scrollKey: "inventory", space: 8) {
                  ListItemGroup(header: "Components", space: 4) {
                    for idx in 0..<3 {
                      ListItem(
                        title: "Row \(idx)",
                        subtitle: "Subtitle \(idx)",
                        leading: {
                          VectorIcon(svgPath: self.listBulletsPath, viewBox: 256, size: 22)
                        },
                        trailing: {
                          Toggle(isOn: idx == 0 ? darkAccentEnabled : notificationsEnabled) { v in
                            if idx == 0 { darkAccentEnabled = v } else { notificationsEnabled = v }
                          }
                        }
                      )
                      .key("ark-row-\(idx)")
                    }
                  }
                }
              }
            )
          }
        }
      )
    }

    // Handshake with matching ArkUI schema succeeds.
    try session.validateHandshake(hostSchema: ArkUISchema.schema)
    let host = NativeHeadlessHost(hostSchema: ArkUISchema.schema)

    let initialBatch = session.render()
    XCTAssertEqual(initialBatch.mode, "full")
    XCTAssertEqual(initialBatch.schema, ArkUISchema.schema)
    let initialJSON = session.encodeBatchJSON(initialBatch)
    try host.applyBatchJSON(initialJSON)
    XCTAssertEqual(host.root, session.currentRoot)

    let root = try XCTUnwrap(host.root)
    XCTAssertEqual(root.kindId, ArkUIKindID.navigation)
    XCTAssertEqual(root.slots.map(\.slotId), [ArkUISlotID.menus, ArkUISlotID.content])

    let tabs = try XCTUnwrap(
      root.slots.first(where: { $0.slotId == ArkUISlotID.content })?.children.first
    )
    XCTAssertEqual(tabs.kindId, ArkUIKindID.tabs)
    XCTAssertEqual(tabs.children.count, 2)

    let controlsTab = tabs.children[0]
    let listTab = tabs.children[1]
    XCTAssertEqual(controlsTab.kindId, ArkUIKindID.tabContent)
    XCTAssertEqual(listTab.kindId, ArkUIKindID.tabContent)

    // Verify VectorIcon payload inside List tabIcon slot.
    let listIcon = try XCTUnwrap(
      listTab.slots.first(where: { $0.slotId == ArkUISlotID.tabIcon })?.children.first
    )
    XCTAssertEqual(listIcon.kindId, ArkUIKindID.vectorIcon)
    guard
      case .vector(let vectorPayload)? = listIcon.props.first(where: {
        $0.propId == ArkUIPropID.vectorPayload
      })?.value
    else {
      return XCTFail("Expected vector payload on VectorIcon")
    }
    XCTAssertTrue(vectorPayload.autoMirrorInRTL)
    XCTAssertEqual(vectorPayload.layers.first?.fillCurrentContent, true)

    // Verify ordered modifier chain on counter Text (padding -> backgroundColor -> borderRadius -> padding).
    let controlsColumn = try XCTUnwrap(
      controlsTab.slots.first(where: { $0.slotId == ArkUISlotID.content })?.children.first
    )
    XCTAssertEqual(
      controlsColumn.modifiers.map(\.modifierId),
      [ArkUIModifierID.widthPercent, ArkUIModifierID.paddingSymmetric]
    )
    let counterText = controlsColumn.children[0]
    XCTAssertEqual(
      counterText.modifiers.map(\.modifierId),
      [
        ArkUIModifierID.paddingAll,
        ArkUIModifierID.backgroundColor,
        ArkUIModifierID.borderRadius,
        ArkUIModifierID.paddingAll,
      ]
    )

    // Tap Emphasized button -> counter increments -> delta batch patches only counterText.
    let buttonRow = controlsColumn.children[1]
    let emphasizedButton = buttonRow.children[0]
    guard
      case .handler(let btnToken)? = emphasizedButton.props.first(where: {
        $0.propId == ArkUIPropID.onClick
      })?.value
    else {
      return XCTFail("Expected onClick handler on Button")
    }
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(
          sessionEpoch: 1,
          nodeId: emphasizedButton.nodeId,
          propId: ArkUIPropID.onClick,
          handlerToken: btnToken
        )
      )
    )
    XCTAssertEqual(counter, 1)

    let deltaBatch = session.render()
    XCTAssertEqual(deltaBatch.mode, "delta")
    XCTAssertEqual(deltaBatch.patches.count, 1)
    XCTAssertEqual(deltaBatch.patches[0].nodeId, counterText.nodeId)
    try host.applyBatchJSON(session.encodeBatchJSON(deltaBatch))
    XCTAssertEqual(host.root, session.currentRoot)

    // Toggle Toggle with controlled editSeq -> isOn updates + ackEdits emitted.
    let toggle1 = controlsColumn.children[2]
    guard
      case .handler(let toggleToken)? = toggle1.props.first(where: {
        $0.propId == ArkUIPropID.onChange
      })?.value
    else {
      return XCTFail("Expected onChange handler on Toggle")
    }
    let toggleEvent = host.simulateUserEdit(
      nodeId: toggle1.nodeId,
      propId: ArkUIPropID.isOn,
      handlerToken: toggleToken,
      newValue: .bool(true)
    )
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(toggleEvent)))
    XCTAssertTrue(darkAccentEnabled)

    let afterToggleBatch = session.render()
    XCTAssertEqual(afterToggleBatch.mode, "delta")
    XCTAssertEqual(afterToggleBatch.ackEdits.count, 1)
    XCTAssertEqual(afterToggleBatch.ackEdits[0].propId, ArkUIPropID.isOn)
    XCTAssertEqual(afterToggleBatch.ackEdits[0].ackEditSeq, 1)
    try host.applyBatch(afterToggleBatch)

    // Switch Tabs index via onChange event.
    guard
      case .handler(let tabsToken)? = tabs.props.first(where: {
        $0.propId == ArkUIPropID.onChange
      })?.value
    else {
      return XCTFail("Expected onChange handler on Tabs")
    }
    XCTAssertTrue(
      session.dispatchEvent(
        NativeHostEvent(
          sessionEpoch: 1,
          nodeId: tabs.nodeId,
          propId: ArkUIPropID.onChange,
          handlerToken: tabsToken,
          value: .int(1)
        )
      )
    )
    XCTAssertEqual(selectedTab, 1)
    let tabBatch = session.render()
    try host.applyBatch(tabBatch)

    // Verify List -> ListItemGroup -> ListItem slots & nodeId isolation.
    let listNode = try XCTUnwrap(
      listTab.slots.first(where: { $0.slotId == ArkUISlotID.content })?.children.first
    )
    XCTAssertEqual(listNode.kindId, ArkUIKindID.list)
    XCTAssertEqual(listNode.props.first(where: { $0.propId == ArkUIPropID.scrollKey })?.value, .string("inventory"))
    let groupNode = listNode.children[0]
    XCTAssertEqual(groupNode.kindId, ArkUIKindID.listItemGroup)
    XCTAssertEqual(groupNode.children.count, 3)

    let firstItem = groupNode.children[0]
    XCTAssertEqual(firstItem.kindId, ArkUIKindID.listItem)
    XCTAssertEqual(firstItem.slots.map(\.slotId), [ArkUISlotID.leading, ArkUISlotID.trailing])
    XCTAssertNotEqual(
      firstItem.slots[0].children[0].nodeId,
      firstItem.slots[1].children[0].nodeId
    )
  }

  func testArkUISchemaMismatchAbortsSession() {
    let session = ArkUISession { Text("Hello") }
    let wrongSchema = BridgeSchema(
      toolkitId: "compose",
      schemaVersion: 1,
      schemaHash: ArkUISchema.schemaHash
    )
    XCTAssertThrowsError(try session.validateHandshake(hostSchema: wrongSchema))
    XCTAssertTrue(session.terminated)
  }

  func testArkUIThemeAndCuratedMobileComponents() throws {
    var darkMode = false
    var cardClicks = 0
    var iconClicks = 0
    var chipActivated = false
    var checkboxSelected = false
    var radioChecked = false
    var sliderValue = 40.0
    var textValue = "Ark"
    var searchValue = ""
    var searchSubmitted = ""
    var segmentIndex = 0
    var selectIndex = 1
    var selectedDate = 1_766_620_800.0
    var sheetPresented = true
    var sheetToken = 1
    var sheetDismissed = 0
    var dialogPresented = true
    var dialogConfirmed = 0
    var dialogDismissed = 0
    var actionSheetPresented = true
    var actionSelected = -1
    var actionDismissed = 0

    let session = ArkUISession {
      Theme(
        darkMode: darkMode,
        brand: 0xFF0A59F7,
        warning: 0xFFED6F21,
        alert: 0xFFE84026,
        confirm: 0xFF64BB5C,
        fontPrimary: darkMode ? 0xE5FFFFFF : 0xFF182431,
        fontSecondary: darkMode ? 0x99FFFFFF : 0x99182431,
        fontTertiary: darkMode ? 0x66FFFFFF : 0x66182431,
        fontEmphasize: 0xFF0A59F7,
        fontOnPrimary: 0xFFFFFFFF,
        iconPrimary: darkMode ? 0xE5FFFFFF : 0xFF182431,
        iconSecondary: darkMode ? 0x99FFFFFF : 0x99182431,
        iconEmphasize: 0xFF0A59F7,
        iconOnPrimary: 0xFFFFFFFF,
        backgroundPrimary: darkMode ? 0xFF000000 : 0xFFFFFFFF,
        backgroundSecondary: darkMode ? 0xFF191A1C : 0xFFF1F3F5,
        backgroundTertiary: darkMode ? 0xFF262729 : 0xFFE5E5EA,
        compBackgroundPrimary: darkMode ? 0xFF191A1C : 0xFFFFFFFF,
        compBackgroundSecondary: 0x0D182431,
        compBackgroundTertiary: 0x19182431,
        compDivider: 0x1F182431
      ) {
        Column(space: 10) {
          Stack(alignContent: .center) {
            Card(variant: .outlined, cornerRadius: 16, onClick: { cardClicks += 1 }) {
              Text("Harmony Card")
            }
            .border(width: 1, color: 0x1F182431)
            .opacity(0.9)
          }

          Row(space: 8) {
            Blank(min: 16)
            Text("Flex").weight(1.0)
            Badge(count: 3, maxCount: 99, position: .rightTop) {
              IconButton(buttonStyle: .normal, onClick: { iconClicks += 1 }) {
                VectorIcon(svgPath: self.slidersPath, viewBox: 256, size: 20)
              }
            }
          }

          Divider(vertical: false, strokeWidth: 1, color: 0x1F182431)
          Progress(value: 65, total: 100, type: .linear)
          LoadingProgress(color: 0xFF0A59F7, enableLoading: true)

          Chip(
            label: "Filter",
            activated: chipActivated,
            enabled: true,
            allowClose: false,
            onClick: { chipActivated.toggle() }
          )

          Grid(columns: 2, columnsGap: 8, rowsGap: 8) {
            GridItem(columnStart: 0, columnEnd: 0) {
              Text("Tile 1")
            }
            GridItem(columnStart: 1, columnEnd: 1) {
              Text("Tile 2")
            }
          }

          Checkbox(selected: checkboxSelected, name: "terms", group: "form") {
            checkboxSelected = $0
          }
          Radio(checked: radioChecked, value: "opt1", group: "choice") {
            radioChecked = $0
          }
          Slider(value: sliderValue, min: 0, max: 100, step: 5) {
            sliderValue = $0
          }
          TextInput(
            text: textValue,
            placeholder: "Enter name",
            errorText: nil,
            isSecure: false,
            enabled: true,
            onChange: { textValue = $0 }
          )
          Search(
            value: searchValue,
            placeholder: "Search",
            onChange: { searchValue = $0 },
            onSubmit: { searchSubmitted = $0 }
          )
          SegmentButton(options: ["Day", "Week", "Month"], selectedIndex: segmentIndex) {
            segmentIndex = $0
          }
          Select(options: ["Small", "Medium", "Large"], selectedIndex: selectIndex, placeholder: "Size") {
            selectIndex = $0
          }
          DatePicker(dialogLabel: "Delivery", epochSeconds: selectedDate) {
            selectedDate = $0
          }

          Sheet(
            isPresented: sheetPresented,
            presentationToken: sheetToken,
            detent: .medium,
            title: "Inspector",
            onDismiss: {
              sheetDismissed += 1
              sheetPresented = false
            },
            sheetContent: {
              Text("Sheet Body")
            }
          )

          AlertDialog(
            isPresented: dialogPresented,
            presentationToken: 1,
            title: "Remove",
            message: "Delete this entry?",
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
            title: "Choose Action",
            message: "Pick one",
            items: ["Rename", "Archive", "Delete"],
            cancelLabel: "Cancel",
            onSelect: { actionSelected = $0 },
            onDismiss: {
              actionDismissed += 1
              actionSheetPresented = false
            }
          )
        }
      }
    }

    try session.validateHandshake(hostSchema: ArkUISchema.schema)
    let host = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    let initialBatch = session.render()
    try host.applyBatchJSON(session.encodeBatchJSON(initialBatch))

    let themeRoot = try XCTUnwrap(host.root)
    XCTAssertEqual(themeRoot.kindId, ArkUIKindID.theme)
    XCTAssertEqual(themeRoot.props.count, 21)

    let col = themeRoot.children[0]
    XCTAssertEqual(col.kindId, ArkUIKindID.column)
    XCTAssertEqual(col.children.count, 18)

    // Verify modifiers on Card & weighted Text
    let cardNode = col.children[0].children[0]
    XCTAssertEqual(cardNode.kindId, ArkUIKindID.card)
    XCTAssertEqual(cardNode.modifiers.map(\.modifierId), [ArkUIModifierID.border, ArkUIModifierID.opacity])

    let rowNode = col.children[1]
    XCTAssertEqual(rowNode.children[0].kindId, ArkUIKindID.blank)
    XCTAssertEqual(rowNode.children[1].modifiers.map(\.modifierId), [ArkUIModifierID.weight])
    XCTAssertEqual(rowNode.children[2].kindId, ArkUIKindID.badge)

    // Verify Grid & GridItem
    let gridNode = col.children[6]
    XCTAssertEqual(gridNode.kindId, ArkUIKindID.grid)
    XCTAssertEqual(gridNode.children.map(\.kindId), [ArkUIKindID.gridItem, ArkUIKindID.gridItem])

    // Verify controlled Slider double event
    let sliderNode = col.children[9]
    guard case .handler(let sliderTok)? = sliderNode.props.first(where: { $0.propId == ArkUIPropID.onChange })?.value else {
      return XCTFail("Expected onChange handler on Slider")
    }
    let sliderEv = host.simulateUserEdit(nodeId: sliderNode.nodeId, propId: ArkUIPropID.value, handlerToken: sliderTok, newValue: .double(75.0))
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(sliderEv)))
    XCTAssertEqual(sliderValue, 75.0, accuracy: 1e-6)

    // Verify controlled TextInput string event with IME composing
    let inputNode = col.children[10]
    guard case .handler(let inputTok)? = inputNode.props.first(where: { $0.propId == ArkUIPropID.onChange })?.value else {
      return XCTFail("Expected onChange handler on TextInput")
    }
    let inputEv = host.simulateUserEdit(nodeId: inputNode.nodeId, propId: ArkUIPropID.text, handlerToken: inputTok, newValue: .string("ArkUI"), isComposing: true)
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(inputEv)))
    XCTAssertEqual(textValue, "ArkUI")

    // Verify SegmentButton & Select stringList options + controlled int select
    let segNode = col.children[12]
    XCTAssertEqual(segNode.kindId, ArkUIKindID.segmentButton)
    XCTAssertEqual(segNode.props.first(where: { $0.propId == ArkUIPropID.options })?.value, .stringList(["Day", "Week", "Month"]))
    guard case .handler(let segTok)? = segNode.props.first(where: { $0.propId == ArkUIPropID.onSelect })?.value else {
      return XCTFail("Expected onSelect handler on SegmentButton")
    }
    let segEv = host.simulateUserEdit(nodeId: segNode.nodeId, propId: ArkUIPropID.selectedIndex, handlerToken: segTok, newValue: .int(2))
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(segEv)))
    XCTAssertEqual(segmentIndex, 2)

    let selectNode = col.children[13]
    XCTAssertEqual(selectNode.kindId, ArkUIKindID.select)
    guard case .handler(let selTok)? = selectNode.props.first(where: { $0.propId == ArkUIPropID.onSelect })?.value else {
      return XCTFail("Expected onSelect handler on Select")
    }
    let selEv = host.simulateUserEdit(nodeId: selectNode.nodeId, propId: ArkUIPropID.selectedIndex, handlerToken: selTok, newValue: .int(0))
    XCTAssertTrue(try session.dispatchEventJSON(NativeWireJSON.encodeEvent(selEv)))
    XCTAssertEqual(selectIndex, 0)

    let pickerNode = col.children[14]
    XCTAssertEqual(pickerNode.kindId, ArkUIKindID.datePicker)
    XCTAssertEqual(pickerNode.props.first(where: { $0.propId == ArkUIPropID.dialogLabel })?.value, .string("Delivery"))
    guard case .handler(let dateToken)? = pickerNode.props.first(where: { $0.propId == ArkUIPropID.onDateSelected })?.value else {
      return XCTFail("Expected onDateSelected handler on DatePicker")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(
      sessionEpoch: session.sessionEpoch, nodeId: pickerNode.nodeId, propId: ArkUIPropID.onDateSelected,
      handlerToken: dateToken, value: .double(1_766_707_200.0))))
    XCTAssertEqual(selectedDate, 1_766_707_200.0, accuracy: 1e-6)

    // Verify Sheet slot isolation + onDismiss
    let sheetNode = col.children[15]
    XCTAssertEqual(sheetNode.kindId, ArkUIKindID.sheet)
    XCTAssertEqual(sheetNode.slots.map(\.slotId), [ArkUISlotID.sheetContent])
    guard case .handler(let sheetDismissTok)? = sheetNode.props.first(where: { $0.propId == ArkUIPropID.onDismiss })?.value else {
      return XCTFail("Expected onDismiss handler on Sheet")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: sheetNode.nodeId, propId: ArkUIPropID.onDismiss, handlerToken: sheetDismissTok)))
    XCTAssertEqual(sheetDismissed, 1)

    // Verify AlertDialog onConfirm & ActionSheet onSelect
    let dialogNode = col.children[16]
    guard case .handler(let dialogConfirmTok)? = dialogNode.props.first(where: { $0.propId == ArkUIPropID.onConfirm })?.value else {
      return XCTFail("Expected onConfirm handler on AlertDialog")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: dialogNode.nodeId, propId: ArkUIPropID.onConfirm, handlerToken: dialogConfirmTok)))
    XCTAssertEqual(dialogConfirmed, 1)

    let actionNode = col.children[17]
    guard case .handler(let actionSelTok)? = actionNode.props.first(where: { $0.propId == ArkUIPropID.onSelect })?.value else {
      return XCTFail("Expected onSelect handler on ActionSheet")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: actionNode.nodeId, propId: ArkUIPropID.onSelect, handlerToken: actionSelTok, value: .int(2))))
    XCTAssertEqual(actionSelected, 2)

    // Toggle darkMode + re-render -> verify ackEdits and lossless JSON round-trip
    darkMode = true
    sheetPresented = true
    sheetToken = 2
    let nextBatch = session.render()
    XCTAssertEqual(nextBatch.ackEdits.count, 4)
    try host.applyBatchJSON(session.encodeBatchJSON(nextBatch))
    XCTAssertEqual(host.root, session.currentRoot)
    _ = (cardClicks, iconClicks, chipActivated, checkboxSelected, radioChecked, searchSubmitted, dialogDismissed, actionDismissed)
  }

  func testArkUIDeepMobileCapabilities() throws {
    var refreshing = false
    var refreshCount = 0
    var startSwipeCount = 0
    var endSwipeCount = 0
    var backClicks = 0
    var toastRevision = 1
    var emailText = "bad"
    var submittedText = ""

    let session = ArkUISession {
      Navigation(
        title: "Detail View",
        titleMode: .free,
        showBack: true,
        onBack: { backClicks += 1 },
        toastMessage: "Changes saved",
        toastRevision: toastRevision,
        content: {
          Refresh(
            isRefreshing: refreshing,
            onRefresh: {
              refreshing = true
              refreshCount += 1
            }
          ) {
            Column(space: 12) {
              List(space: 8) {
                SwipeRow(
                  startLabel: "Pin",
                  endLabel: "Archive",
                  startColor: 0xFF0A59F7,
                  endColor: 0xFFE84026,
                  onStartAction: { startSwipeCount += 1 },
                  onEndAction: { endSwipeCount += 1 }
                ) {
                  ListItem(title: "Release 1.2", subtitle: "Swipe for actions")
                }
              }

              TextInput(
                text: emailText,
                placeholder: "owner@example.com",
                errorText: "Valid email required",
                supportingText: "Used for alerts",
                enterKeyType: .send,
                onChange: { emailText = $0 },
                onSubmit: { submittedText = $0 }
              )

              Grid(
                columnsGap: 10,
                rowsGap: 10,
                minColumnWidth: 150
              ) {
                GridItem { Text("Tile A") }
                GridItem { Text("Tile B") }
              }
            }
          }
        }
      )
    }

    try session.validateHandshake(hostSchema: ArkUISchema.schema)
    let host = NativeHeadlessHost(hostSchema: ArkUISchema.schema)
    let batch = session.render()
    try host.applyBatchJSON(session.encodeBatchJSON(batch))

    let nav = try XCTUnwrap(host.root)
    XCTAssertEqual(nav.kindId, ArkUIKindID.navigation)
    XCTAssertEqual(nav.props.first(where: { $0.propId == ArkUIPropID.titleMode })?.value, .enumCode(NavigationTitleMode.free.rawValue))
    XCTAssertEqual(nav.props.first(where: { $0.propId == ArkUIPropID.showBack })?.value, .bool(true))
    XCTAssertEqual(nav.props.first(where: { $0.propId == ArkUIPropID.toastMessage })?.value, .string("Changes saved"))
    XCTAssertEqual(nav.props.first(where: { $0.propId == ArkUIPropID.toastRevision })?.value, .int(1))
    guard case .handler(let backTok)? = nav.props.first(where: { $0.propId == ArkUIPropID.onBack })?.value else {
      return XCTFail("Expected onBack handler on Navigation")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: nav.nodeId, propId: ArkUIPropID.onBack, handlerToken: backTok)))
    XCTAssertEqual(backClicks, 1)

    // Verify Refresh
    let refreshNode = try XCTUnwrap(nav.slots.first(where: { $0.slotId == ArkUISlotID.content })?.children.first)
    XCTAssertEqual(refreshNode.kindId, ArkUIKindID.refresh)
    XCTAssertEqual(refreshNode.props.first(where: { $0.propId == ArkUIPropID.isRefreshing })?.value, .bool(false))
    guard case .handler(let refreshTok)? = refreshNode.props.first(where: { $0.propId == ArkUIPropID.onRefresh })?.value else {
      return XCTFail("Expected onRefresh handler on Refresh")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: refreshNode.nodeId, propId: ArkUIPropID.onRefresh, handlerToken: refreshTok)))
    XCTAssertEqual(refreshCount, 1)
    XCTAssertTrue(refreshing)

    let col = refreshNode.children[0]
    let listNode = col.children[0]
    let swipeRow = listNode.children[0]
    XCTAssertEqual(swipeRow.kindId, ArkUIKindID.swipeRow)
    XCTAssertEqual(swipeRow.props.first(where: { $0.propId == ArkUIPropID.startLabel })?.value, .string("Pin"))
    XCTAssertEqual(swipeRow.props.first(where: { $0.propId == ArkUIPropID.endLabel })?.value, .string("Archive"))
    XCTAssertEqual(swipeRow.props.first(where: { $0.propId == ArkUIPropID.startColor })?.value, .color(0xFF0A59F7))
    XCTAssertEqual(swipeRow.props.first(where: { $0.propId == ArkUIPropID.endColor })?.value, .color(0xFFE84026))
    guard case .handler(let startTok)? = swipeRow.props.first(where: { $0.propId == ArkUIPropID.onStartAction })?.value else {
      return XCTFail("Expected onStartAction handler on SwipeRow")
    }
    guard case .handler(let endTok)? = swipeRow.props.first(where: { $0.propId == ArkUIPropID.onEndAction })?.value else {
      return XCTFail("Expected onEndAction handler on SwipeRow")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: swipeRow.nodeId, propId: ArkUIPropID.onStartAction, handlerToken: startTok)))
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: swipeRow.nodeId, propId: ArkUIPropID.onEndAction, handlerToken: endTok)))
    XCTAssertEqual(startSwipeCount, 1)
    XCTAssertEqual(endSwipeCount, 1)

    // Verify TextInput supportingText, errorText, enterKeyType, and onSubmit
    let inputNode = col.children[1]
    XCTAssertEqual(inputNode.kindId, ArkUIKindID.textInput)
    XCTAssertEqual(inputNode.props.first(where: { $0.propId == ArkUIPropID.errorText })?.value, .string("Valid email required"))
    XCTAssertEqual(inputNode.props.first(where: { $0.propId == ArkUIPropID.supportingText })?.value, .string("Used for alerts"))
    XCTAssertEqual(inputNode.props.first(where: { $0.propId == ArkUIPropID.enterKeyType })?.value, .enumCode(EnterKeyType.send.rawValue))
    guard case .handler(let submitTok)? = inputNode.props.first(where: { $0.propId == ArkUIPropID.onSubmit })?.value else {
      return XCTFail("Expected onSubmit handler on TextInput")
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: 1, nodeId: inputNode.nodeId, propId: ArkUIPropID.onSubmit, handlerToken: submitTok, value: .string("ok@team.dev"))))
    XCTAssertEqual(submittedText, "ok@team.dev")

    // Verify Grid adaptive minColumnWidth
    let gridNode = col.children[2]
    XCTAssertEqual(gridNode.kindId, ArkUIKindID.grid)
    XCTAssertEqual(gridNode.props.first(where: { $0.propId == ArkUIPropID.minColumnWidth })?.value, .double(150.0))

    // Verify delta update on toastRevision & refreshing
    toastRevision = 2
    let delta = session.render()
    XCTAssertEqual(delta.mode, "delta")
    try host.applyBatchJSON(session.encodeBatchJSON(delta))
    XCTAssertEqual(host.root, session.currentRoot)
  }

  func testArkUIKeyboardControllerDismissAndHeightNotifications() {
    let controller = ArkUIKeyboardController.shared
    controller.reset()
    defer { controller.reset() }

    final class Box: @unchecked Sendable {
      var dismissCalls = 0
      var events: [ArkUIKeyboardEvent] = []
    }
    let box = Box()

    controller.setDismissHandler { box.dismissCalls += 1 }
    let token = controller.addObserver { box.events.append($0) }
    defer { controller.removeObserver(token) }

    XCTAssertTrue(controller.reportKeyboardHeight(296, viewportWidthVp: 384, viewportHeightVp: 854))
    XCTAssertTrue(controller.isVisible)
    XCTAssertEqual(controller.heightVp, 296)
    XCTAssertFalse(controller.reportKeyboardHeight(296, viewportWidthVp: 384, viewportHeightVp: 854))

    controller.dismissKeyboard()
    XCTAssertEqual(box.dismissCalls, 1)
    XCTAssertEqual(controller.dismissRequestCount, 1)

    XCTAssertTrue(controller.reportKeyboardHeight(0, viewportWidthVp: 384, viewportHeightVp: 854))
    XCTAssertFalse(controller.isVisible)
    XCTAssertEqual(controller.heightVp, 0)
    XCTAssertEqual(
      box.events,
      [
        ArkUIKeyboardEvent(isVisible: true, heightVp: 296, viewportWidthVp: 384, viewportHeightVp: 854),
        ArkUIKeyboardEvent(isVisible: false, heightVp: 0, viewportWidthVp: 384, viewportHeightVp: 854),
      ]
    )
  }
}
