import SwiftArkUI
import XCTest

final class SwiftArkUIDSLTests: XCTestCase {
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
      ArkNavigation(
        title: "SwiftArkUI MVP",
        titleMode: .mini,
        menus: {
          ArkButton("Reset", type: .capsule, buttonStyle: .textual) {
            counter = 0
            darkAccentEnabled = false
          }
        },
        content: {
          ArkTabs(
            index: selectedTab,
            barPosition: .end,
            onChange: { selectedTab = $0 }
          ) {
            ArkTabContent(
              tabLabel: "Controls",
              tabIcon: {
                ArkVectorIcon(
                  svgPath: self.slidersPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: false,
                  contentDescription: "Controls"
                )
              },
              content: {
                ArkColumn(space: 12, alignItems: .start) {
                  ArkText("Count: \(counter)", fontSize: 18, fontWeight: .bold)
                    .padding(16)
                    .backgroundColor(0xFFEAF2FF)
                    .borderRadius(12)
                    .padding(8)

                  ArkRow(space: 8, alignItems: .center) {
                    ArkButton("Emphasized", type: .capsule, buttonStyle: .emphasized) {
                      counter += 1
                    }
                    ArkButton("Normal", type: .normal, buttonStyle: .normal) {
                      counter += 2
                    }
                    ArkButton("Textual", type: .capsule, buttonStyle: .textual) {
                      counter += 3
                    }
                  }

                  ArkToggle(isOn: darkAccentEnabled, type: .switch) {
                    darkAccentEnabled = $0
                  }
                  ArkToggle(isOn: notificationsEnabled, type: .checkbox) {
                    notificationsEnabled = $0
                  }
                }
                .widthPercent(100)
                .padding(horizontal: 16, vertical: 12)
              }
            )

            ArkTabContent(
              tabLabel: "List",
              tabIcon: {
                ArkVectorIcon(
                  svgPath: self.listBulletsPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: true,
                  contentDescription: "List"
                )
              },
              content: {
                ArkList(space: 8) {
                  ArkListItemGroup(header: "Components", space: 4) {
                    for idx in 0..<3 {
                      ArkListItem(
                        title: "Row \(idx)",
                        subtitle: "Subtitle \(idx)",
                        leading: {
                          ArkVectorIcon(svgPath: self.listBulletsPath, viewBox: 256, size: 22)
                        },
                        trailing: {
                          ArkToggle(isOn: idx == 0 ? darkAccentEnabled : notificationsEnabled) { v in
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

    // Verify ArkVectorIcon payload inside List tabIcon slot.
    let listIcon = try XCTUnwrap(
      listTab.slots.first(where: { $0.slotId == ArkUISlotID.tabIcon })?.children.first
    )
    XCTAssertEqual(listIcon.kindId, ArkUIKindID.vectorIcon)
    guard
      case .vector(let vectorPayload)? = listIcon.props.first(where: {
        $0.propId == ArkUIPropID.vectorPayload
      })?.value
    else {
      return XCTFail("Expected vector payload on ArkVectorIcon")
    }
    XCTAssertTrue(vectorPayload.autoMirrorInRTL)
    XCTAssertEqual(vectorPayload.layers.first?.fillCurrentContent, true)

    // Verify ordered modifier chain on counter ArkText (padding -> backgroundColor -> borderRadius -> padding).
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
      return XCTFail("Expected onClick handler on ArkButton")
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

    // Toggle ArkToggle with controlled editSeq -> isOn updates + ackEdits emitted.
    let toggle1 = controlsColumn.children[2]
    guard
      case .handler(let toggleToken)? = toggle1.props.first(where: {
        $0.propId == ArkUIPropID.onChange
      })?.value
    else {
      return XCTFail("Expected onChange handler on ArkToggle")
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

    // Switch ArkTabs index via onChange event.
    guard
      case .handler(let tabsToken)? = tabs.props.first(where: {
        $0.propId == ArkUIPropID.onChange
      })?.value
    else {
      return XCTFail("Expected onChange handler on ArkTabs")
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

    // Verify ArkList -> ArkListItemGroup -> ArkListItem slots & nodeId isolation.
    let listNode = try XCTUnwrap(
      listTab.slots.first(where: { $0.slotId == ArkUISlotID.content })?.children.first
    )
    XCTAssertEqual(listNode.kindId, ArkUIKindID.list)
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
    let session = ArkUISession { ArkText("Hello") }
    let wrongSchema = ToolkitSchema(
      toolkitId: "compose",
      schemaVersion: 1,
      schemaHash: ArkUISchema.schemaHash
    )
    XCTAssertThrowsError(try session.validateHandshake(hostSchema: wrongSchema))
    XCTAssertTrue(session.terminated)
  }
}
