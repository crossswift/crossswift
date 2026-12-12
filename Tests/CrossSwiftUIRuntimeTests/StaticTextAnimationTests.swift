import XCTest
@testable import CrossSwiftUIRuntime

final class StaticTextAnimationTests: XCTestCase {
  func testDisabledTransactionExpiresBeforeNextIdlePass() {
    let animator = LayoutAnimator()
    var label = Element(id: NodeID(rawValue: 2), kind: .text)
    label.evaluationID = 2
    label.evaluationRevision = 1
    label.key = .structural(.text, 0)
    let input = Element(id: NodeID(rawValue: 1), kind: .container(.vertical), children: [label])
    var initial = input
    resolveEnvironment(&initial)
    animator.seed(initial)
    var disabled = input
    resolveEnvironment(&disabled, previous: initial, previousInput: input)
    animator.apply(to: &disabled, previous: initial, inheritedAnimation: nil,
      renderPass: 2, now: 1, transactionDisabled: true)
    XCTAssertTrue(disabled.children[0].props.animationDisabled)
    XCTAssertEqual(disabled.children[0].props.animationPass, 2)

    var restored = input
    resolveEnvironment(&restored, previous: disabled, previousInput: input)
    animator.apply(to: &restored, previous: disabled, inheritedAnimation: nil, renderPass: 3, now: 2)
    XCTAssertFalse(restored.children[0].props.animationDisabled)
    XCTAssertEqual(restored.children[0].props.animationPass, 0)
    XCTAssertTrue(restored.children[0].reusesLayout)
    XCTAssertTrue(disabled.children[0].props.animationDisabled)
  }

  func testScopedAnimationBetweenCleanSiblingsStillRuns() {
    let animator = LayoutAnimator()
    let labels = (0..<5).map { index -> Element in
      var child = Element(id: NodeID(rawValue: index + 2), kind: .text)
      child.evaluationID = index + 2
      child.evaluationRevision = 1
      child.key = .structural(.text, index)
      child.props.frameWidth = 20
      return child
    }
    let input = Element(id: NodeID(rawValue: 1), kind: .container(.vertical), children: labels)
    var initial = input
    resolveEnvironment(&initial)
    animator.seed(initial)
    var changed = input
    changed.children[2].props.animation = .linear(duration: 1)
    changed.children[2].props.animationPass = 2
    changed.children[2].props.frameWidth = 80
    changed.children[2].evaluationRevision += 1
    resolveEnvironment(&changed, previous: initial, previousInput: input)
    animator.apply(to: &changed, previous: initial, inheritedAnimation: nil, renderPass: 2, now: 2)
    XCTAssertTrue(animator.hasActiveMotions)
    XCTAssertEqual(changed.children[2].props.frameWidth, 20)
    XCTAssertTrue(changed.hasLayoutAnimation)
    XCTAssertTrue(changed.hasScopedAnimation)
    XCTAssertTrue(changed.children[0].reusesLayout)
    XCTAssertTrue(changed.children[4].reusesLayout)
  }
}
