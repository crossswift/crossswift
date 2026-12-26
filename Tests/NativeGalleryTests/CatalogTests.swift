import XCTest
import SwiftCompose
import SwiftArkUI
@testable import SwiftComposeGallery
@testable import SwiftArkUIGallery

private extension NativeNode {
  var descendants: [NativeNode] {
    [self] + (slots.flatMap(\.children) + children).flatMap(\.descendants)
  }

  func token(_ id: UInt16) throws -> UInt64 {
    guard case .handler(let token) = props.first(where: { $0.propId == id })?.value else {
      throw BridgeError.invalidWirePayload("Missing handler \(id) for kind \(kindId)")
    }
    return token
  }

  func contains(_ text: String) -> Bool {
    descendants.contains { node in node.props.contains { $0.value == .string(text) } }
  }
}

final class CatalogTests: XCTestCase {
  func testComposeCatalog() throws {
    try exerciseSearch(makeComposeSession(), search: ComposeKindID.searchBar,
      value: ComposePropID.query, change: ComposePropID.onQueryChange,
      button: ComposeKindID.button, click: ComposePropID.onClick,
      empty: "No matching components", reset: "Show All Components")
  }

  func testArkUICatalog() throws {
    try exerciseSearch(makeArkUISession(), search: ArkUIKindID.search,
      value: ArkUIPropID.value, change: ArkUIPropID.onChange,
      button: ArkUIKindID.button, click: ArkUIPropID.onClick,
      empty: "No Matching Components", reset: "Reset Filters")
  }

  func testComposeDetailActionAndBack() throws {
    try exerciseDetail(makeComposeSession(), row: ComposeKindID.card, title: "Buttons & Icon Buttons",
      rowClick: ComposePropID.onClick, button: ComposeKindID.button, click: ComposePropID.onClick,
      before: "Filled Action · 4", after: "Filled Action · 5",
      navigation: ComposeKindID.topAppBar, back: ComposePropID.onBack)
  }

  func testArkUIDetailActionAndBack() throws {
    try exerciseDetail(makeArkUISession(), row: ArkUIKindID.listItem, title: "Buttons & IconButton",
      rowClick: ArkUIModifierID.onClick, button: ArkUIKindID.button, click: ArkUIPropID.onClick,
      before: "Primary (3)", after: "Primary (4)",
      navigation: ArkUIKindID.navigation, back: ArkUIPropID.onBack)
  }

  func testComposeNotesAndFocus() throws {
    try exerciseNotes(makeComposeSession(), row: ComposeKindID.card, title: "Text Fields & Search Bar",
      click: ComposePropID.onClick, editor: ComposeKindID.textField, focus: ComposePropID.onFocusChange,
      value: ComposePropID.value, change: ComposePropID.onValueChange)
  }

  func testArkUINotesAndFocus() throws {
    try exerciseNotes(makeArkUISession(), row: ArkUIKindID.listItem, title: "TextInput & TextArea",
      click: ArkUIModifierID.onClick, editor: ArkUIKindID.textArea, focus: ArkUIPropID.onFocusChange,
      value: ArkUIPropID.text, change: ArkUIPropID.onChange)
  }

  private func exerciseNotes(
    _ session: any SessionBinding, row: UInt16, title: String, click: UInt16,
    editor: UInt16, focus: UInt16, value: UInt16, change: UInt16
  ) throws {
    let host = NativeHeadlessHost(hostSchema: session.schema)
    try session.validateHandshake(hostSchema: session.schema)
    func sync() throws {
      try host.applyBatchJSON(session.encodeBatchJSON(session.render()))
      XCTAssertTrue(host.root == session.currentRoot)
    }
    try sync()
    let item = try XCTUnwrap(host.root?.descendants.first { $0.kindId == row && $0.contains(title) })
    let token: UInt64
    if case .handler(let modifier) = item.modifiers.first(where: { $0.modifierId == click })?.args.first {
      token = modifier
    } else {
      token = try item.token(click)
    }
    XCTAssertTrue(session.dispatchEvent(NativeHostEvent(sessionEpoch: host.sessionEpoch,
      nodeId: item.nodeId, propId: click, handlerToken: token)))
    try sync()
    func field() throws -> NativeNode {
      try XCTUnwrap(host.root?.descendants.first { $0.kindId == editor })
    }
    let id = try field().nodeId
    func setFocus(_ focused: Bool) throws {
      let event = NativeHostEvent(sessionEpoch: host.sessionEpoch, nodeId: id,
        propId: focus, handlerToken: try field().token(focus), value: .bool(focused))
      XCTAssertTrue(session.dispatchEvent(event))
      try sync()
    }
    try setFocus(true)
    XCTAssertTrue(host.root?.contains("Editing · 0 characters") == true)
    let notes = NativeValue.string("一\n📝")
    for composing in [true, false] {
      let edit = host.simulateUserEdit(nodeId: id, propId: value,
        handlerToken: try field().token(change), newValue: notes, isComposing: composing)
      XCTAssertTrue(session.dispatchEvent(edit))
      try sync()
      XCTAssertEqual(try field().nodeId, id)
      XCTAssertEqual(try field().props.first(where: { $0.propId == value })?.value, notes)
    }
    try setFocus(false)
    XCTAssertTrue(host.root?.contains("Notes · 3 characters") == true)
  }

  private func exerciseDetail(
    _ session: any SessionBinding, row: UInt16, title: String, rowClick: UInt16, button: UInt16,
    click: UInt16, before: String, after: String, navigation: UInt16, back: UInt16
  ) throws {
    let host = NativeHeadlessHost(hostSchema: session.schema)
    try session.validateHandshake(hostSchema: session.schema)
    try host.applyBatch(session.render())
    func tap(_ item: NativeNode, _ property: UInt16) throws -> NativeCommitBatch {
      let token: UInt64
      if case .handler(let modifier) = item.modifiers.first(where: { $0.modifierId == property })?.args.first {
        token = modifier
      } else {
        token = try item.token(property)
      }
      let event = NativeHostEvent(sessionEpoch: host.sessionEpoch, nodeId: item.nodeId,
        propId: property, handlerToken: token)
      XCTAssertTrue(session.dispatchEvent(event))
      let batch = session.render()
      try host.applyBatchJSON(session.encodeBatchJSON(batch))
      XCTAssertTrue(host.root == session.currentRoot)
      return batch
    }
    let item = try XCTUnwrap(host.root?.descendants.first { $0.kindId == row && $0.contains(title) })
    _ = try tap(item, rowClick)
    let control = try XCTUnwrap(host.root?.descendants.first { $0.kindId == button && $0.contains(before) })
    let delta = try tap(control, click)
    XCTAssertEqual(delta.mode, "delta")
    XCTAssertFalse(delta.patches.isEmpty)
    XCTAssertTrue(host.root?.contains(after) == true)
    let bar = try XCTUnwrap(host.root?.descendants.first { $0.kindId == navigation })
    _ = try tap(bar, back)
    XCTAssertFalse(try XCTUnwrap(host.root).contains(after))
    XCTAssertNotNil(host.root?.descendants.first { $0.nodeId == item.nodeId })
  }

  private func exerciseSearch(
    _ session: any SessionBinding, search: UInt16, value: UInt16, change: UInt16,
    button: UInt16, click: UInt16, empty: String, reset: String
  ) throws {
    let host = NativeHeadlessHost(hostSchema: session.schema)
    try session.validateHandshake(hostSchema: session.schema)
    @discardableResult
    func sync() throws -> NativeCommitBatch {
      let batch = session.render()
      try host.applyBatchJSON(session.encodeBatchJSON(batch))
      XCTAssertTrue(host.root == session.currentRoot)
      return batch
    }
    XCTAssertEqual(try sync().mode, "full")
    let field = try XCTUnwrap(host.root?.descendants.first { $0.kindId == search })
    let token = try field.token(change)
    let query = NativeValue.string("无匹配🪐")
    let edit = host.simulateUserEdit(nodeId: field.nodeId, propId: value,
      handlerToken: token, newValue: query, isComposing: true)
    XCTAssertTrue(session.dispatchEvent(edit))
    XCTAssertEqual(try sync().ackEdits.first?.forceOverride, false)
    XCTAssertTrue(host.root?.contains(empty) == true)
    let end = host.simulateUserEdit(nodeId: field.nodeId, propId: value,
      handlerToken: token, newValue: query)
    XCTAssertTrue(session.dispatchEvent(end))
    let ack = try sync()
    XCTAssertEqual(ack.mode, "delta")
    XCTAssertTrue(ack.patches.isEmpty)
    XCTAssertEqual(ack.ackEdits.first?.ackEditSeq, 2)
    XCTAssertFalse(session.dispatchEvent(end))
    XCTAssertEqual(try sync().mode, "noop")

    let action = try XCTUnwrap(host.root?.descendants.first { $0.kindId == button && $0.contains(reset) })
    let tap = NativeHostEvent(sessionEpoch: host.sessionEpoch, nodeId: action.nodeId,
      propId: click, handlerToken: try action.token(click))
    XCTAssertTrue(session.dispatchEvent(tap))
    XCTAssertEqual(try sync().ackEdits.first?.forceOverride, true)
    XCTAssertEqual(host.displayedValue(nodeId: field.nodeId, propId: value), .string(""))
    XCTAssertFalse(try XCTUnwrap(host.root).contains(empty))
    XCTAssertFalse(session.dispatchEvent(tap))
    session.beginNewSessionEpoch()
    XCTAssertEqual(try sync().mode, "full")
    XCTAssertFalse(session.dispatchEvent(edit))
    session.close()
    XCTAssertNil(session.currentRoot)
  }
}
