import SwiftCompose
import XCTest

final class SwiftComposeDSLTests: XCTestCase {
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
      M3Scaffold(
        topBar: {
          M3TopAppBar(
            title: { M3Text("SwiftCompose MVP", fontSize: 20, fontWeight: .bold) },
            actions: {
              M3Button("Reset", variant: .text) {
                counter = 0
                darkAccentEnabled = false
              }
            }
          )
        },
        bottomBar: {
          M3NavigationBar {
            M3NavigationBarItem(
              selected: selectedTab == 0,
              onClick: { selectedTab = 0 },
              icon: {
                M3VectorIcon(
                  svgPath: self.slidersPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: false,
                  contentDescription: "Controls"
                )
              },
              label: { M3Text("Controls") }
            )
            M3NavigationBarItem(
              selected: selectedTab == 1,
              onClick: { selectedTab = 1 },
              icon: {
                M3VectorIcon(
                  svgPath: self.listBulletsPath,
                  viewBox: 256,
                  size: 24,
                  fillCurrentContent: true,
                  autoMirrorInRTL: true,
                  contentDescription: "List"
                )
              },
              label: { M3Text("List") }
            )
          }
        },
        content: {
          if selectedTab == 0 {
            M3Column(verticalSpacing: 12, horizontalAlignment: .start) {
              M3Text("Count: \(counter)", fontSize: 18, fontWeight: .semiBold)
                .padding(16)
                .background(0xFFEADDFF)
                .clipRounded(12)
                .padding(8)

              M3Row(horizontalSpacing: 8, verticalAlignment: .centerVertically) {
                M3Button("Filled", variant: .filled) { counter += 1 }
                M3Button("Tonal", variant: .tonal) { counter += 2 }
                M3Button("Outlined", variant: .outlined) { counter += 3 }
                M3Button("Text", variant: .text) { counter += 4 }
              }

              M3Switch(checked: darkAccentEnabled) { darkAccentEnabled = $0 }
              M3Switch(checked: notificationsEnabled) { notificationsEnabled = $0 }
            }
            .fillMaxSize()
            .padding(horizontal: 16, vertical: 12)
          } else {
            M3LazyColumn(verticalSpacing: 8) {
              for idx in 0..<3 {
                M3ListItem(
                  headlineContent: { M3Text("Row \(idx)") },
                  supportingContent: { M3Text("Supporting \(idx)") },
                  leadingContent: {
                    M3VectorIcon(svgPath: self.listBulletsPath, viewBox: 256, size: 24)
                  },
                  trailingContent: {
                    M3Switch(checked: idx == 0 ? darkAccentEnabled : notificationsEnabled) { val in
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
      return XCTFail("Expected vector payload on M3VectorIcon")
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
      return XCTFail("Expected onClick handler on M3Button")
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

    // Toggle M3Switch via controlled write-back event -> checked becomes true with ackEdit.
    let switch1 = contentColumn.children[2]
    guard
      case .handler(let switchToken)? = switch1.props.first(where: {
        $0.propId == ComposePropID.onCheckedChange
      })?.value
    else {
      return XCTFail("Expected onCheckedChange handler on M3Switch")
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

    // Switch tab to "List" -> M3LazyColumn + M3ListItem with isolated named slots renders.
    guard
      case .handler(let listTabToken)? = listTabItem.props.first(where: {
        $0.propId == ComposePropID.onClick
      })?.value
    else {
      return XCTFail("Expected onClick handler on M3NavigationBarItem")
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
    let session = ComposeSession { M3Text("Hello") }
    let wrongSchema = ToolkitSchema(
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
      M3Column {
        if showBanner {
          M3Text("Banner")
        }
        M3Text("Footer").clickable { tapped += 1 }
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
}
