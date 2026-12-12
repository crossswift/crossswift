import Foundation
import XCTest
@testable import CrossSwiftUIRuntime

final class EnvironmentReuseTests: XCTestCase {
  private func label(_ id: Int) -> Element {
    var label = Element(kind: .text, explicitID: id)
    label.props.text = "Test \(id)"
    label.evaluationID = id
    return label
  }

  func testCopiedElementRetainsPrivateMetadataAndHandlers() {
    var old = label(1)
    let path = ViewPath()
    var hover = 0
    old.tagValue = "original"
    old.hoverAction = { _ in hover = 1 }
    old.clipPathBuilder = { _ in Path() }
    old.roundedClipRadius = 8
    old.lazyCacheKey = path
    old.scrollStateKey = StateKey(path: path, owner: ObjectIdentifier(Self.self), property: 1)
    var copy = old
    copy.tagValue = "copy"
    XCTAssertTrue(copy.lazyCacheKey === path)
    XCTAssertEqual(copy.scrollStateKey, old.scrollStateKey)
    XCTAssertEqual(copy.roundedClipRadius, 8)
    copy.hoverAction = { _ in hover = 2 }
    copy.clipPathBuilder = nil
    copy.lazyCacheKey = nil
    copy.scrollStateKey = nil
    XCTAssertNil(copy.roundedClipRadius)
    XCTAssertEqual(old.roundedClipRadius, 8)
    XCTAssertNotNil(old.clipPathBuilder)
    XCTAssertTrue(old.lazyCacheKey === path)
    XCTAssertNotNil(old.scrollStateKey)
    XCTAssertEqual(old.tagValue, "original")
    old.hoverAction?(true)
    XCTAssertEqual(hover, 1)
    copy.hoverAction?(true)
    XCTAssertEqual(hover, 2)
  }

  func testFlatContainerThenNestedFragmentAndEmptyContent() {
    let a = label(1)
    let b = label(2)
    let frame = Element(kind: .frame, children: [b])
    let initial = Element(kind: .container(.vertical), children: [a, frame])
    let flat = normalize(initial)
    XCTAssertEqual(flat.children[1].children.first?.props.text, "Test 2")

    var next = initial
    var fragment = Element(kind: .fragment, children: [a, Element(kind: .empty), b])
    fragment.props.foreground = .green
    next.children[1].children = [Element(kind: .padding, children: [fragment])]
    let nested = normalize(next, previous: flat)
    let labels = nested.children[1].children[0].children
    XCTAssertEqual(labels.map { $0.props.text }, ["Test 1", "Test 2"])
    XCTAssertTrue(labels.allSatisfy { $0.props.foreground == .green })
    let restored = normalize(initial, previous: nested)
    XCTAssertEqual(restored.children[1].children.first?.kind, .text)

    let overlay = Element(kind: .layer, children: [a, fragment])
    XCTAssertEqual(normalize(overlay).children[1].kind, .zStack)
  }

  func testChangingExplicitKeyAfterRowReuseInvalidatesPathShortcut() {
    var row = label(1)
    row.setEvaluatedRowID(1)
    let old = Element(kind: .frame, children: [row])
    var mounted = old
    resolveEnvironment(&mounted)
    var next = old
    next.children[0].explicitID = 2
    resolveEnvironment(&next, previous: mounted, previousInput: old)
    XCTAssertEqual(next.children[0].explicitID, 2)
    XCTAssertFalse(next.children[0].reusesLayout)
  }

  func testInheritedChangesAndReorderedKeys() {
    let input = Element(kind: .frame, children: [label(1), label(2)])
    var old = input
    resolveEnvironment(&old)
    assignKeys(&old)
    old.children[0].props.renderedText = "Test…"
    var reused = input
    resolveEnvironment(&reused, previous: old, previousInput: input)
    XCTAssertTrue(reused.children[0].reusesLayout)
    XCTAssertEqual(reused.children[0].props.renderedText, "Test…")
    var changed = input
    changed.props.opacity = 0.75
    changed.props.disabledOverride = true
    changed.props.lineLimit = 2
    changed.props.foreground = .green
    resolveEnvironment(&changed, colorScheme: .dark, previous: reused, previousInput: input)
    for child in changed.children {
      XCTAssertEqual(child.props.opacity, 0.75)
      XCTAssertFalse(child.props.enabled)
      XCTAssertEqual(child.props.lineLimit, 2)
      XCTAssertEqual(child.props.foreground, .green)
      XCTAssertEqual(child.resolvedColorScheme, .dark)
    }
    var reversed = input
    reversed.children.reverse()
    resolveEnvironment(&reversed, previous: reused, previousInput: input)
    assignKeys(&reversed)
    XCTAssertEqual(reversed.children.map(\.key), [.explicit(2), .explicit(1)])
    reversed.children[0].explicitID = 3
    assignKeys(&reversed)
    XCTAssertEqual(reversed.children[0].key, .explicit(3))
  }

  func testSameInputDynamicProviderResolvesAgain() {
    final class Palette: @unchecked Sendable {
      private let lock = NSLock()
      private var value = 0.0
      var intensity: Double {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
      }
    }
    let palette = Palette()
    var text = label(1)
    text.props.foreground = Color { _ in (palette.intensity, 0, 0, 1) }
    let input = Element(kind: .frame, children: [text])
    var old = input
    resolveEnvironment(&old)
    XCTAssertEqual(old.children[0].props.foreground?.red, 0)
    palette.intensity = 1
    var new = input
    resolveEnvironment(&new, previous: old, previousInput: input)
    XCTAssertEqual(new.children[0].props.foreground?.red, 1)
  }
}
