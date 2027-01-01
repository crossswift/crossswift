#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
  @testable import CrossSwiftUI
  import CrossSwiftUIRuntime
  import Foundation
  import NativeAPI
  import XCTest

  /// Headless coverage for the generic runtime responsibilities sunk in from
  /// the design system: placement math, overlay geometry, editor commands,
  /// shortcut recording and menu sessions. Everything here runs without a
  /// live window; the window-bound paths are exercised by the desktop gallery.
  final class RuntimeHostingTests: XCTestCase {
    // MARK: AnchorPlacement

    func testAnchorPlacementMapsEverySideAndAlignment() {
      XCTAssertEqual(AnchorPlacement.placement(side: .top, align: .start), .topStart)
      XCTAssertEqual(AnchorPlacement.placement(side: .top, align: .center), .top)
      XCTAssertEqual(AnchorPlacement.placement(side: .top, align: .end), .topEnd)
      XCTAssertEqual(AnchorPlacement.placement(side: .bottom, align: .start), .bottomStart)
      XCTAssertEqual(AnchorPlacement.placement(side: .bottom, align: .center), .bottom)
      XCTAssertEqual(AnchorPlacement.placement(side: .bottom, align: .end), .bottomEnd)
      XCTAssertEqual(AnchorPlacement.placement(side: .leading, align: .start), .leftStart)
      XCTAssertEqual(AnchorPlacement.placement(side: .leading, align: .center), .left)
      XCTAssertEqual(AnchorPlacement.placement(side: .leading, align: .end), .leftEnd)
      XCTAssertEqual(AnchorPlacement.placement(side: .trailing, align: .start), .rightStart)
      XCTAssertEqual(AnchorPlacement.placement(side: .trailing, align: .center), .right)
      XCTAssertEqual(AnchorPlacement.placement(side: .trailing, align: .end), .rightEnd)
    }

    func testAnchorOffsetFollowsEdgeAlignmentAndGap() {
      let frame = CGRect(x: 10, y: 20, width: 100, height: 50)
      let bottom = AnchorPlacement.anchor(frame: frame, side: .bottom, align: .start, gap: 4)
      XCTAssertEqual(bottom.offset.x, 10)
      XCTAssertEqual(bottom.offset.y, 70)
      XCTAssertEqual(bottom.placement, .bottomStart)

      let top = AnchorPlacement.anchor(frame: frame, side: .top, align: .end, gap: 4)
      XCTAssertEqual(top.offset.x, 110)
      XCTAssertEqual(top.offset.y, 16)
      XCTAssertEqual(top.placement, .topEnd)

      let leading = AnchorPlacement.anchor(frame: frame, side: .leading, align: .center, gap: 6)
      XCTAssertEqual(leading.offset.x, 4)
      XCTAssertEqual(leading.offset.y, 45)
      XCTAssertEqual(leading.placement, .left)

      let trailing = AnchorPlacement.anchor(frame: frame, side: .trailing, align: .start, gap: 0)
      XCTAssertEqual(trailing.offset.x, 110)
      XCTAssertEqual(trailing.offset.y, 20)
      XCTAssertEqual(trailing.placement, .rightStart)
    }

    func testAnchorPointOpensContextMenuAtPointer() {
      let frame = CGRect(x: 10, y: 20, width: 100, height: 50)
      let result = AnchorPlacement.anchor(
        frame: frame, side: .bottom, align: .start, gap: 4, point: CGPoint(x: 30, y: 40))
      XCTAssertEqual(result.offset.x, 40)
      XCTAssertEqual(result.offset.y, 60)
      XCTAssertEqual(result.placement, .bottomStart)
    }

    func testPanelFrameGrowsByInsetAndHonoursWorkArea() {
      let anchor = NativeAPI.Rectangle(x: 100, y: 100, width: 200, height: 40)
      let workArea = NativeAPI.Rectangle(x: 0, y: 0, width: 1280, height: 800)
      let frame = AnchorPlacement.panelFrame(
        anchor: anchor, size: CGSize(width: 120, height: 60), placement: .bottomStart, gap: 4,
        inset: 12, workArea: workArea)
      XCTAssertEqual(frame.width, 144)
      XCTAssertEqual(frame.height, 84)
      XCTAssertEqual(frame.y, 144 - 12)
      XCTAssertEqual(frame.x, 100 - 12)

      // Flips above the anchor when there is no room below.
      let lowAnchor = NativeAPI.Rectangle(x: 100, y: 760, width: 200, height: 40)
      let flipped = AnchorPlacement.panelFrame(
        anchor: lowAnchor, size: CGSize(width: 120, height: 60), placement: .bottomStart, gap: 4,
        inset: 0, workArea: workArea)
      XCTAssertEqual(flipped.y + flipped.height, 760 - 4)
    }

    func testWorkAreaFallsBackWhenNoDisplayContainsRect() {
      let fallback = NativeAPI.Rectangle(x: 1, y: 2, width: 3, height: 4)
      let farAway = NativeAPI.Rectangle(x: -1_000_000, y: -1_000_000, width: 10, height: 10)
      XCTAssertEqual(AnchorPlacement.workArea(containing: farAway, fallback: fallback), fallback)
    }

    // MARK: WindowOverlayRegistry

    @MainActor
    func testOverlayFrameHangsFromWindowEdgesCentredWithInsets() {
      let parent = NativeAPI.Rectangle(x: 0, y: 0, width: 800, height: 600)
      let bottom = WindowOverlayRegistry.overlayFrame(
        parentBounds: parent, contentSize: CGSize(width: 300.2, height: 40), placement: .bottom,
        edgeInset: 16, shadowInset: 48)
      XCTAssertEqual(bottom.width, 301)
      XCTAssertEqual(bottom.height, 40)
      XCTAssertEqual(bottom.x, ((800 - 301) / 2).rounded())
      XCTAssertEqual(bottom.y, (600 - 16 + 48 - 40).rounded())

      let top = WindowOverlayRegistry.overlayFrame(
        parentBounds: parent, contentSize: CGSize(width: 300, height: 40), placement: .top,
        edgeInset: 16, shadowInset: 48)
      XCTAssertEqual(top.y, 16 - 48)

      let zero = WindowOverlayRegistry.overlayFrame(
        parentBounds: parent, contentSize: .zero, placement: .bottom, edgeInset: 0, shadowInset: 0)
      XCTAssertEqual(zero.width, 1)
      XCTAssertEqual(zero.height, 1)
    }

    func testAvailableContentWidthNarrowsToWindowAndKeepsMinimum() {
      XCTAssertEqual(WindowOverlayRegistry.availableContentWidth(parentWidth: 1000, edgeInset: 16, defaultMaxWidth: 420), 420)
      XCTAssertEqual(WindowOverlayRegistry.availableContentWidth(parentWidth: 400, edgeInset: 16, defaultMaxWidth: 420), 368)
      XCTAssertEqual(WindowOverlayRegistry.availableContentWidth(parentWidth: 100, edgeInset: 16, defaultMaxWidth: 420), 200)
      XCTAssertEqual(WindowOverlayRegistry.availableContentWidth(parentWidth: 0, edgeInset: 16, defaultMaxWidth: 420), 420)
      XCTAssertEqual(WindowOverlayRegistry.availableContentWidth(parentWidth: Double.nan, edgeInset: 16, defaultMaxWidth: 420), 420)
    }

    @MainActor
    func testOverlayRegistryStartsEmptyAndHideIsIdempotent() {
      let registry = WindowOverlayRegistry()
      XCTAssertTrue(registry.presentedWindowIDs.isEmpty)
      registry.hide(windowID: 42)
      registry.hideAll()
      XCTAssertTrue(registry.presentedWindowIDs.isEmpty)
    }

    // MARK: Modal presentation

    func testModalKeyRuleConsumesTypingAndPassesSystemChordsThrough() {
      XCTAssertEqual(ModalKeyRule.disposition(for: .recorded(.init(modifiers: [], key: "a")), menuTracking: false), .consume)
      XCTAssertEqual(ModalKeyRule.disposition(for: .recorded(.init(modifiers: .shift, key: "a")), menuTracking: false), .consume)
      XCTAssertEqual(ModalKeyRule.disposition(for: .cancel, menuTracking: false), .passThrough)
      XCTAssertEqual(ModalKeyRule.disposition(for: .other(keyCode: 65, keyDown: false, modifiers: [], characters: nil), menuTracking: false), .passThrough)
      XCTAssertEqual(ModalKeyRule.disposition(for: .recorded(.init(modifiers: .meta, key: "k")), menuTracking: false), .passThrough)
      XCTAssertEqual(ModalKeyRule.disposition(for: .recorded(.init(modifiers: [], key: "a")), menuTracking: true), .passThrough)
      XCTAssertEqual(ModalKeyRule.disposition(for: .clear, menuTracking: false), .consume)
    }

    @MainActor
    func testModalFocusRestorerToleratesMissingWindow() {
      let restorer = ModalFocusRestorer()
      restorer.captureAndClearFocus(in: nil)
      restorer.restoreFocus()
      restorer.discard()
      XCTAssertFalse(EscapeDismissRecorder().isRecording)
    }

    // MARK: Editor commands

    private func command(_ modifiers: NativeAPI.ModifierKey, _ key: String, composing: Bool = false) -> EditorCommand? {
      EditorCommand(.recorded(.init(modifiers: modifiers, key: key)), composing: composing)
    }

    func testEditorCommandMapsReturnTabAndPaste() {
      XCTAssertEqual(command([], "return"), .submit)
      XCTAssertEqual(command([], "enter"), .submit)
      XCTAssertEqual(command(.meta, "return"), .metaSubmit)
      XCTAssertEqual(command(.ctrl, "return"), .metaSubmit)
      XCTAssertNil(command(.shift, "return"))
      XCTAssertEqual(command([], "escape"), .cancel)
      XCTAssertEqual(command([], "up"), .up)
      XCTAssertEqual(command([], "down"), .down)
      XCTAssertEqual(command([], "tab"), .tab)
      XCTAssertEqual(command(.shift, "tab"), .backtab)
      XCTAssertEqual(command(.alt, "tab"), .insertTab)
      XCTAssertNil(command(.ctrl, "tab"))
      XCTAssertEqual(command(.ctrl, "v"), .paste)
      XCTAssertEqual(command(.meta, "v"), .paste)
      XCTAssertEqual(command([.meta, .alt, .shift], "v"), .paste)
      XCTAssertNil(command([], "v"))
      XCTAssertNil(command([], "x"))
    }

    func testEditorCommandMapsClearAndControlCharacters() {
      XCTAssertEqual(EditorCommand(.clear, composing: false), .erase)
      XCTAssertEqual(
        EditorCommand(.other(keyCode: 25, keyDown: true, modifiers: [], characters: "\u{19}"), composing: false), .backtab)
      XCTAssertEqual(
        EditorCommand(.other(keyCode: 22, keyDown: true, modifiers: .ctrl, characters: "\u{16}"), composing: false), .paste)
      XCTAssertNil(EditorCommand(.other(keyCode: 22, keyDown: false, modifiers: .ctrl, characters: "\u{16}"), composing: false))
      XCTAssertNil(EditorCommand(.other(keyCode: 65, keyDown: true, modifiers: [], characters: "a"), composing: false))
    }

    func testEditorCommandIgnoresEventsWhileComposing() {
      XCTAssertNil(command([], "return", composing: true))
      XCTAssertNil(command(.ctrl, "v", composing: true))
      XCTAssertNil(EditorCommand(.cancel, composing: true))
      XCTAssertNil(EditorCommand(.clear, composing: true))
    }

    func testEditorCommandDerivesFromRecordedKeyEvents() {
      let recorder = WindowShortcutRecorder.self
      let tab = recorder.interpretKeyEvent(keyCode: 9, keyDown: true, modifiers: [], characters: "\t")
      XCTAssertEqual(EditorCommand(tab, composing: false), .tab)
      let shiftTab = recorder.interpretKeyEvent(keyCode: 9, keyDown: true, modifiers: .shift, characters: "\t")
      XCTAssertEqual(EditorCommand(shiftTab, composing: false), .backtab)
      let escape = recorder.interpretKeyEvent(keyCode: 27, keyDown: true, modifiers: [], characters: "\u{1B}")
      XCTAssertEqual(EditorCommand(escape, composing: false), .cancel)
      let backspace = recorder.interpretKeyEvent(keyCode: 8, keyDown: true, modifiers: [], characters: "\u{08}")
      XCTAssertEqual(EditorCommand(backspace, composing: false), .erase)
    }

    // MARK: Secondary click

    func testSecondaryClickHitTestReturnsViewRelativePoint() {
      let bounds = CGRect(x: 100, y: 200, width: 50, height: 30)
      let inside = SecondaryClickHitTest.location(rootX: 110, rootY: 215, in: bounds)
      XCTAssertEqual(inside, CGPoint(x: 10, y: 15))
      XCTAssertNil(SecondaryClickHitTest.location(rootX: 150, rootY: 215, in: bounds))
      XCTAssertNil(SecondaryClickHitTest.location(rootX: 99, rootY: 215, in: bounds))
    }

    // MARK: Window drag

    func testTopInsetKeepsWindowTopEdgeInsideWorkArea() {
      let displays = [
        WindowDragDisplay(bounds: NativeAPI.Rectangle(x: 0, y: 0, width: 1000, height: 800), workAreaTop: 40),
        WindowDragDisplay(bounds: NativeAPI.Rectangle(x: 1000, y: 0, width: 1000, height: 800), workAreaTop: 0),
      ]
      // Under the primary display's work area.
      XCTAssertEqual(
        WindowDragDisplay.topInset(
          for: NativeAPI.Rectangle(x: 100, y: 0, width: 400, height: 300), on: displays), 40)
      // Already inside.
      XCTAssertEqual(
        WindowDragDisplay.topInset(
          for: NativeAPI.Rectangle(x: 100, y: 100, width: 400, height: 300), on: displays), 0)
      // On the secondary display, which has no top inset.
      XCTAssertEqual(
        WindowDragDisplay.topInset(
          for: NativeAPI.Rectangle(x: 1200, y: -20, width: 400, height: 300), on: displays), 0)
      // In a gap between displays: the display holding the largest part wins.
      XCTAssertEqual(
        WindowDragDisplay.topInset(
          for: NativeAPI.Rectangle(x: 950, y: -30, width: 400, height: 300), on: displays), 0)
    }

    // MARK: Shortcut recording

    func testShortcutRecordingPolicyClassifiesChords() {
      XCTAssertTrue(ShortcutRecordingPolicy.isComplete(.init(modifiers: .ctrl, key: "k")))
      XCTAssertTrue(ShortcutRecordingPolicy.isComplete(.init(modifiers: [.meta, .shift], key: "k")))
      XCTAssertFalse(ShortcutRecordingPolicy.isComplete(.init(modifiers: [], key: "k")))
      XCTAssertFalse(ShortcutRecordingPolicy.isComplete(.init(modifiers: .shift, key: "k")))
      XCTAssertFalse(ShortcutRecordingPolicy.isComplete(.init(modifiers: .ctrl, key: "escape")))
      XCTAssertFalse(ShortcutRecordingPolicy.isComplete(.init(modifiers: .ctrl, key: nil)))

      XCTAssertEqual(
        ShortcutRecordingPolicy.outcome(for: .recorded(.init(modifiers: .ctrl, key: "k"))),
        .recorded(.init(modifiers: .ctrl, key: "k")))
      XCTAssertEqual(ShortcutRecordingPolicy.outcome(for: .recorded(.init(modifiers: [], key: "k"))), .rejected)
      XCTAssertEqual(ShortcutRecordingPolicy.outcome(for: .recorded(.init(modifiers: [], key: "escape"))), .cancelled)
      XCTAssertEqual(ShortcutRecordingPolicy.outcome(for: .cancel), .cancelled)
      XCTAssertEqual(ShortcutRecordingPolicy.outcome(for: .clear), .cleared)
      XCTAssertNil(
        ShortcutRecordingPolicy.outcome(
          for: .other(keyCode: 17, keyDown: true, modifiers: [], characters: nil)))
      XCTAssertNil(
        ShortcutRecordingPolicy.outcome(
          for: .other(keyCode: 65, keyDown: false, modifiers: [], characters: "a")))
      XCTAssertEqual(
        ShortcutRecordingPolicy.outcome(
          for: .other(keyCode: 229, keyDown: true, modifiers: [], characters: "_PROCESSKEY_")),
        .rejected)
    }

    func testAcceleratorShortcutLabelFollowsPlatform() {
      let chord = NativeAPI.KeyboardAccelerator(modifiers: [.ctrl, .shift], key: "K")
      XCTAssertEqual(chord.shortcutLabel(for: .windows), "Ctrl+Shift+K")
      XCTAssertEqual(chord.shortcutLabel(for: .macOS), "\u{2303}\u{21E7}K")
      XCTAssertEqual(NativeAPI.KeyboardAccelerator(modifiers: .meta, key: "k").shortcutLabel(for: .macOS), "\u{2318}k")
    }

    // MARK: Native menu session

    func testMenuPlacementMatchesAnchorPlacement() {
      XCTAssertEqual(NativeMenuSession.placement(side: .leading, align: .end), .leftEnd)
      XCTAssertEqual(NativeMenuSession.placement(side: .bottom, align: .center), .bottom)
    }

    func testPlatformMenuEntryEqualityIgnoresActions() {
      let a: [PlatformMenuEntry] = [.item("Cut", action: {}), .separator, .submenu("Edit", [.item("Undo", action: {})])]
      let b: [PlatformMenuEntry] = [.item("Cut", action: {}), .separator, .submenu("Edit", [.item("Undo", action: {})])]
      let c: [PlatformMenuEntry] = [.item("Cut", checked: true, action: {}), .separator, .submenu("Edit", [.item("Undo", action: {})])]
      XCTAssertEqual(a, b)
      XCTAssertNotEqual(a, c)
    }

    @MainActor
    func testMenuSessionBuildsItemsAndCancelsWithoutOpening() throws {
      try XCTSkipUnless(NativeMenuSession.isSupported, "native menu backend unavailable")
      let session = NativeMenuSession(
        entries: [.item("One", action: {}), .separator, .submenu("More", [.item("Two", checked: true, action: {})])])
      let menu = try XCTUnwrap(session.menu)
      XCTAssertEqual(menu.itemCount, 3)
      XCTAssertEqual(menu.getItemAt(0)?.type, .normal)
      XCTAssertEqual(menu.getItemAt(1)?.type, .separator)
      XCTAssertEqual(menu.getItemAt(2)?.type, .submenu)
      XCTAssertEqual(menu.getItemAt(2)?.submenu?.itemCount, 1)
      XCTAssertFalse(session.opened)
      XCTAssertFalse(NativeMenuSession.isTracking)
      session.cancel()
      XCTAssertFalse(session.cancelled, "cancelling before presenting is a no-op")
    }

    @MainActor
    func testPanelPresenterAndOverlayRegistryCanBeConstructedHeadlessly() {
      let presenter = PanelPresenter()
      XCTAssertFalse(presenter.isPresented)
      presenter.measure(CGSize(width: 10, height: 10))
      presenter.close()
      XCTAssertFalse(presenter.isPresented)
    }
  }
#endif
