import XCTest

@testable import CrossSwiftUIRuntime

final class EvaluationIdentityTests: XCTestCase {
  func testExplicitKeyMovesAndCanReturnToPositionalIdentity() {
    var node = Element(id: NodeID(rawValue: 13), kind: .frame,
      children: [Element(kind: .text)], explicitID: "first")
    assignKeys(&node, index: 2)
    XCTAssertEqual(node.key, .explicit("first"))
    XCTAssertEqual(node.children[0].key, .structural(.text, 0))
    node.reusesLayout = true
    assignKeys(&node, index: 7)
    XCTAssertEqual(node.key, .explicit("first"))
    let previous = node

    node.explicitID = "replacement"
    XCTAssertFalse(node.reusesLayout)
    assignKeys(&node, index: 7)
    XCTAssertEqual(node.key, .explicit("replacement"))
    XCTAssertEqual(previous.explicitID, "first")

    node.explicitID = nil
    assignKeys(&node, index: 7)
    XCTAssertNil(node.explicitID)
    XCTAssertEqual(node.key, .structural(.frame, 7))
    node.reusesLayout = true
    assignKeys(&node, index: 3)
    XCTAssertEqual(node.key, .structural(.frame, 3))
  }

  func testReorderConsumesEachOldEvaluationAtMostOnce() {
    let graph = EvaluationGraph()
    let root = ViewPath()
    let type = ObjectIdentifier(Self.self)
    let paths = (0..<6).map { root.appending(id: $0) }
    var evaluated = [Int]()
    func render(_ order: [Int]) -> [Int] {
      evaluated.removeAll()
      graph.markRootDirty()
      let element = graph.evaluateRoot {
        graph.evaluate(type: type, path: root) {
          let children = order.map { index in
            graph.evaluate(type: type, path: paths[index], equatableView: index) {
              evaluated.append(index)
              return Element(kind: .text)
            }
          }
          return Element(kind: .frame, children: children)
        }
      }
      return element.children.map(\.evaluationID)
    }

    let original = render([0, 1, 2, 3, 4])
    let reordered = render([0, 4, 5, 2, 1])
    XCTAssertEqual(evaluated, [5])
    XCTAssertEqual(reordered, [original[0], original[4], reordered[2], original[2], original[1]])
    let restored = render([0, 1, 2, 3, 4, 5])
    XCTAssertEqual(evaluated, [3])
    XCTAssertNotEqual(restored[3], original[3])
    XCTAssertEqual(restored[5], reordered[2])

    // The moved node still occupies its old position in the backing array
    // until that position is visited. It must not be returned twice.
    let repeated = render([0, 4, 2, 3, 4, 5])
    XCTAssertEqual(repeated[1], original[4])
    XCTAssertEqual(Set(repeated).count, repeated.count)
    XCTAssertEqual(evaluated, [4])
  }

  func testRootLocalSweepRetainsOnlyTheSelectedSubtree() {
    let state = StateRegistry.shared
    let lifecycle = LifecycleRegistry.shared
    state.reset()
    defer { state.reset() }
    let active = ViewPath()
    let inactive = ViewPath()
    let subtree = active.appending(index: 1)
    let owner = ObjectIdentifier(Self.self)
    let kept = StateKey(path: subtree.appending(index: 0), owner: owner, property: 0)
    let dropped = StateKey(path: active.appending(index: 0), owner: owner, property: 0)
    let other = StateKey(path: inactive.appending(index: 0), owner: owner, property: 0)
    var disappeared = [StateKey]()
    for key in [kept, dropped, other] {
      _ = state.installLazy(key, initial: { 3 })
      lifecycle.register(key, value: 3, appear: nil, change: nil,
        disappear: { disappeared.append(key) }, task: nil)
    }
    state.begin(root: active)
    lifecycle.begin(root: active)
    state.retainSubtree(under: subtree)
    lifecycle.retainSubtree(under: subtree)
    lifecycle.commit(root: active)
    state.end(root: active)
    XCTAssertEqual(disappeared, [dropped])
    XCTAssertEqual(Set(state.values.keys), [kept, other])
    XCTAssertEqual(Set(lifecycle.entries.keys), [kept, other])

    // A detached write after the sweep must also be reclaimed on teardown.
    state.set(dropped, value: 9)
    state.removeObserver(active)
    XCTAssertEqual(Set(state.values.keys), [other])
    XCTAssertEqual(Set(lifecycle.entries.keys), [other])
    state.removeObserver(inactive)
    XCTAssertTrue(state.values.isEmpty)
    XCTAssertTrue(lifecycle.entries.isEmpty)
  }

  func testFlattenedFragmentsKeepInheritedActionsAndStyles() {
    let children = [Element(kind: .text), Element(kind: .button)]
    var fragment = Element(kind: .fragment, children: children)
    XCTAssertEqual(flattenChildren(fragment).map(\.kind), [.text, .button])
    fragment.props.opacity = 0.5
    var taps = 0
    fragment.highPriorityAction = { taps += 1 }
    let nested = Element(kind: .fragment, children: [Element(kind: .empty), fragment])
    let flat = flattenChildren(nested)
    XCTAssertEqual(flat.map(\.props.opacity), [0.5, 0.5])
    for item in flat { item.highPriorityAction?() }
    XCTAssertEqual(taps, 2)
  }

  func testAlignedNormalizationRespectsTransformedAndReorderedChildren() {
    func label(_ id: Int) -> Element {
      var child = Element(kind: .text, explicitID: id)
      child.evaluationID = id
      child.props.text = "Item \(id)"
      return child
    }
    let old = Element(kind: .container(.vertical), children: [label(1), label(2), label(3)])
    var changed = label(2)
    changed.markExternallyTransformedIfEvaluated()
    changed.props.text = "Updated"
    var current = Element(kind: old.kind, children: [label(3), changed, label(1)])
    XCTAssertEqual(normalize(current, previous: old).children.map(\.props.text),
      ["Item 3", "Updated", "Item 1"])
    current.children[1] = Element(kind: .empty)
    XCTAssertEqual(normalize(current, previous: old).children.map(\.props.text),
      ["Item 3", "Item 1"])
  }

  func testInheritedPropertiesCanBeAppliedAndRemovedOnAnUnchangedLeaf() {
    var raw = Element(kind: .text)
    raw.evaluationID = 1
    var decorated = raw
    resolveEnvironment(&decorated, inheritedForeground: .red, inheritedDisabled: true,
      inheritedOpacity: 0.5, inheritedBlurRadius: 3, inheritedVisible: false,
      inheritedLineLimit: 2, inheritedLineSpacing: 5)
    XCTAssertEqual(decorated.props.foreground, .red)
    XCTAssertFalse(decorated.props.enabled)
    XCTAssertEqual(decorated.props.opacity, 0.5)
    XCTAssertEqual(decorated.props.blurRadius, 3)
    XCTAssertFalse(decorated.props.visible)
    XCTAssertEqual(decorated.props.lineLimit, 2)
    XCTAssertEqual(decorated.props.lineSpacing, 5)
    var plain = raw
    resolveEnvironment(&plain, previous: decorated)
    XCTAssertEqual(plain.props, raw.props)
    XCTAssertFalse(plain.reusesLayout)
  }

  func testAnimationStartsAtLastUnanimatedTargetAndCanBeCancelled() {
    func tree(_ width: Double) -> Element {
      var child = Element(id: NodeID(rawValue: 2), kind: .frame)
      child.key = .structural(.frame, 0)
      child.props.frameWidth = width
      return Element(id: NodeID(rawValue: 1), kind: .container(.vertical), children: [child])
    }
    let animator = LayoutAnimator()
    let initial = tree(10)
    animator.seed(initial)
    var immediate = tree(20)
    animator.apply(to: &immediate, previous: initial, inheritedAnimation: nil, renderPass: 1, now: 0)
    XCTAssertFalse(animator.hasActiveMotions)
    var animated = tree(40)
    animator.apply(to: &animated, previous: immediate, inheritedAnimation: .linear(duration: 1),
      renderPass: 2, now: 1)
    XCTAssertEqual(animated.children[0].props.frameWidth, 20)
    XCTAssertTrue(animator.hasActiveMotions)
    var current = tree(40)
    animator.apply(to: &current, previous: animated, inheritedAnimation: nil, renderPass: 3, now: 1.5)
    XCTAssertEqual(current.children[0].props.frameWidth ?? 0, 30, accuracy: 0.01)
    var cancelled = tree(50)
    animator.apply(to: &cancelled, previous: current, inheritedAnimation: nil, renderPass: 4,
      now: 1.6, transactionDisabled: true)
    XCTAssertEqual(cancelled.children[0].props.frameWidth, 50)
    XCTAssertFalse(animator.hasActiveMotions)
  }

  func testDeepPathRootLifetime() {
    weak var weakRoot: ViewPath?
    do {
      let root = ViewPath()
      weakRoot = root
      let leaf = (0..<256).reduce(root) { $0.appending(index: $1) }
      XCTAssertTrue(leaf.root === root)
      XCTAssertTrue(root.root === root)
    }
    XCTAssertNil(weakRoot)
  }

  private final class BuilderProbe { var builds = [Int]() }

  private struct Cell: View {
    let index: Int
    let suffix: String
    @State private var count = 0

    var body: some View {
      Button("\(index)-\(count)-\(suffix)") { count += 1 }
    }
  }

  private struct Rows: View {
    let probe: BuilderProbe
    let readInBuilder: Bool
    @State private var on = false

    var body: some View {
      VStack {
        Button("Switch") { on.toggle() }
        ForEach(0..<6, id: \.self) { i in
          let _ = probe.builds.append(i)
          Cell(index: i, suffix: readInBuilder && on ? "yes" : "no")
        }
      }
    }
  }

  @MainActor
  func testRowBuilderReuseRetainsStateAndRenewsParentReads() async throws {
    for readInBuilder in [false, true] {
      let probe = BuilderProbe()
      let renderer = Renderer(
        backend: FakeBackend(), root: AnyView(Rows(probe: probe, readInBuilder: readInBuilder)),
        size: Size(width: 320, height: 480))
      defer { renderer.unmount() }
      renderer.mount()
      func tap(_ title: String) throws {
        let node = try XCTUnwrap(findNode(in: XCTUnwrap(renderer.tree), text: title))
        renderer.performTap(node.id)
      }
      probe.builds.removeAll()
      try tap("3-0-no")
      if !readInBuilder { XCTAssertEqual(probe.builds, [3]) }
      try tap("1-0-no")
      try tap("Switch")
      try tap(readInBuilder ? "3-1-yes" : "3-1-no")
      XCTAssertNotNil(findNode(in: try XCTUnwrap(renderer.tree), text: readInBuilder ? "1-1-yes" : "1-1-no"))
    }
  }
}
