#if os(Windows)
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import XCTest

final class WinUICompactTextOffsetTests: XCTestCase {
  func testLabelOverflowDistinguishesPlain12ptFromNestedControlTitles() throws {
    let measurer = NativeAPILeafMeasurer()
    measurer.usesWinUILabels = true
    measurer.rasterScale = 1.5

    var props = NativeNodeProps()
    props.font = .system(size: 12)
    props.text = "Hgx"
    let line12 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight
    )

    // Standalone 12 pt regular single-line text uses -0.4.
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), -0.4, accuracy: 0.0001)
    XCTAssertEqual(
      measurer.labelOverflow(props, height: line12, isButtonTitle: false, isControlTitle: false),
      -0.4,
      accuracy: 0.0001
    )

    props.isMixedSizeBaselineText = true
    XCTAssertEqual(measurer.labelOverflow(props, height: line12), -0.8, accuracy: 0.0001)
    props.isMixedSizeBaselineText = false

    // Nested control title inside a button (e.g. Menu Picker trigger) keeps -0.8
    // and does not trigger direct button-title optical shifting.
    XCTAssertEqual(
      measurer.labelOverflow(props, height: line12, isButtonTitle: false, isControlTitle: true),
      -0.8,
      accuracy: 0.0001
    )
    props.text = "Default"
    XCTAssertEqual(
      measurer.labelOverflow(props, height: line12, isButtonTitle: false, isControlTitle: true),
      -0.8,
      accuracy: 0.0001
    )

    // Direct button title implies control title and preserves existing behavior.
    props.text = "Hgx"
    XCTAssertEqual(
      measurer.labelOverflow(props, height: line12, isButtonTitle: true),
      -0.8,
      accuracy: 0.0001
    )

    // Multiline 12 pt plain text keeps -0.8.
    XCTAssertEqual(measurer.labelOverflow(props, height: line12 * 2), -0.8, accuracy: 0.0001)

    // 11 pt and 13 pt body plain text remain unchanged.
    props.font = .system(size: 11)
    let line11 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight
    )
    XCTAssertEqual(measurer.labelOverflow(props, height: line11), -0.5, accuracy: 0.0001)

    props.font = .system(size: 13)
    let line13 = try XCTUnwrap(
      TextMeasureRequest(text: props.text, font: props.font).desktopLineHeight
    )
    XCTAssertEqual(measurer.labelOverflow(props, height: line13), -0.8, accuracy: 0.0001)
  }

  func testButtonAncestorDetectionForComposedControlTitles() {
    let root = NativeNodeID(rawValue: 1)
    let stack = NativeNodeID(rawValue: 2)
    let plainText = NativeNodeID(rawValue: 3)
    let button = NativeNodeID(rawValue: 4)
    let directButtonText = NativeNodeID(rawValue: 5)
    let hoverContainer = NativeNodeID(rawValue: 6)
    let nestedPickerText = NativeNodeID(rawValue: 7)
    let innerHStack = NativeNodeID(rawValue: 8)
    let deepControlText = NativeNodeID(rawValue: 9)

    let kinds: [NativeNodeID: NativeNodeKind] = [
      root: .container,
      stack: .vStack,
      plainText: .text,
      button: .button,
      directButtonText: .text,
      hoverContainer: .container,
      nestedPickerText: .text,
      innerHStack: .hStack,
      deepControlText: .text,
    ]
    let parentMap: [NativeNodeID: NativeNodeID] = [
      stack: root,
      plainText: stack,
      button: stack,
      directButtonText: button,
      hoverContainer: button,
      nestedPickerText: hoverContainer,
      innerHStack: hoverContainer,
      deepControlText: innerHStack,
    ]

    XCTAssertFalse(
      NativeAPIViewBackend.hasButtonAncestor(of: plainText, parentMap: parentMap, kinds: kinds)
    )
    XCTAssertTrue(
      NativeAPIViewBackend.hasButtonAncestor(
        of: directButtonText, parentMap: parentMap, kinds: kinds
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.hasButtonAncestor(
        of: nestedPickerText, parentMap: parentMap, kinds: kinds
      )
    )
    XCTAssertTrue(
      NativeAPIViewBackend.hasButtonAncestor(
        of: deepControlText, parentMap: parentMap, kinds: kinds
      )
    )

    // Defensive cycle check terminates cleanly.
    let cycleA = NativeNodeID(rawValue: 100)
    let cycleB = NativeNodeID(rawValue: 101)
    XCTAssertFalse(
      NativeAPIViewBackend.hasButtonAncestor(
        of: cycleA,
        parentMap: [cycleA: cycleB, cycleB: cycleA],
        kinds: [cycleA: .text, cycleB: .container]
      )
    )
  }
}
#endif
