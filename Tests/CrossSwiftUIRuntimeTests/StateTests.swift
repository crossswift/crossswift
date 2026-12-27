@testable import CrossSwiftUIRuntime
import XCTest

private struct CounterView: View {
  @State var count = 0

  var body: some View {
    VStack(spacing: 8) {
      Text("Count: \(count)")
      Button("Increment") { count += 1 }
    }
  }
}

private struct BindingChild: View {
  @Binding var value: Int

  var body: some View {
    Button("Add") { value += 1 }
  }
}

private struct BindingParent: View {
  @State var value = 0

  var body: some View {
    VStack(spacing: 0) {
      Text("Value: \(value)")
      BindingChild(value: $value)
    }
  }
}

private struct ToggleView: View {
  @State var showExtra = false

  var body: some View {
    VStack(spacing: 0) {
      Button("Toggle") { showExtra.toggle() }
      if showExtra {
        Text("Extra")
      }
    }
  }
}

final class StateTests: XCTestCase {
  override func setUp() {
    super.setUp()
    StateRegistry.shared.reset()
  }

  func testStateWriteRerendersAndUpdatesPropsOnly() {
    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(CounterView()),
      size: Size(width: 320, height: 200)
    )
    renderer.mount()
    backend.reset()

    guard let tree = renderer.tree,
          let button = findNode(in: tree, kind: .button)
    else {
      return XCTFail("expected a button")
    }

    backend.tap(button.id)

    XCTAssertEqual(count(renderer.lastCommands, where: \.isCreate), 0)
    XCTAssertEqual(count(renderer.lastCommands, where: \.isRemove), 0)
    XCTAssertEqual(count(renderer.lastCommands, where: \.isSetProps), 1)

    guard let updated = renderer.tree,
          let text = findNode(in: updated, kind: .text)
    else {
      return XCTFail("expected a text node")
    }
    XCTAssertEqual(text.props.text, "Count: 1")
  }

  func testBindingWriteFlowsBackToParentState() {
    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(BindingParent()),
      size: Size(width: 320, height: 200)
    )
    renderer.mount()
    backend.reset()

    guard let tree = renderer.tree,
          let button = findNode(in: tree, kind: .button)
    else {
      return XCTFail("expected a button")
    }

    backend.tap(button.id)

    guard let updated = renderer.tree,
          let text = findNode(in: updated, kind: .text)
    else {
      return XCTFail("expected a text node")
    }
    XCTAssertEqual(text.props.text, "Value: 1")
    XCTAssertEqual(count(renderer.lastCommands, where: \.isCreate), 0)
    XCTAssertEqual(count(renderer.lastCommands, where: \.isRemove), 0)
  }

  func testResizeEmitsRootFrameChange() {
    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(VStack { Text("A") }),
      size: Size(width: 200, height: 100)
    )
    renderer.mount()
    backend.reset()

    renderer.resize(to: Size(width: 400, height: 300))

    XCTAssertEqual(renderer.tree?.frame, Rect(x: 0, y: 0, width: 400, height: 300))
    XCTAssertTrue(
      renderer.lastCommands.contains {
        if case .setFrame(_, let frame) = $0 {
          return frame == Rect(x: 0, y: 0, width: 400, height: 300)
        }
        return false
      }
    )
  }

  func testConditionalContentInsertsAndRemoves() {
    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(ToggleView()),
      size: Size(width: 100, height: 100)
    )
    renderer.mount()
    XCTAssertNil(findNode(in: renderer.tree!, text: "Extra"))

    guard let button = findNode(in: renderer.tree!, kind: .button) else {
      return XCTFail("expected a toggle button")
    }

    backend.tap(button.id)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "Extra"))
    XCTAssertEqual(count(renderer.lastCommands, where: \.isCreate), 1)
    XCTAssertEqual(count(renderer.lastCommands, where: \.isRemove), 0)

    backend.tap(button.id)
    XCTAssertNil(findNode(in: renderer.tree!, text: "Extra"))
    XCTAssertEqual(count(renderer.lastCommands, where: \.isRemove), 1)
    XCTAssertEqual(count(renderer.lastCommands, where: \.isCreate), 0)
  }

  func testBindingConformsToSendable() {
    func requireSendable<T: Sendable>(_ value: T) -> T { value }
    var storage = 0
    let binding = requireSendable(Binding(get: { storage }, set: { storage = $0 }))
    let sendableClosure: @Sendable (Int) -> Void = { binding.wrappedValue = $0 }
    sendableClosure(42)
    XCTAssertEqual(storage, 42)
  }

  func testSharedCrossUICoreStateBindingAndAnimationBridge() {
    let backend = FakeBackend()
    var capturedBinding: Binding<Int>?
    struct AnimatedBindingView: View {
      @State var count = 0
      let capture: (Binding<Int>) -> Void
      var body: some View {
        let _ = capture($count.animation(.linear(duration: 0.1)))
        Text("Shared: \(count)")
      }
    }

    let renderer = Renderer(
      backend: backend,
      root: AnyView(AnimatedBindingView { capturedBinding = $0 }),
      size: Size(width: 240, height: 100)
    )
    renderer.mount()
    XCTAssertEqual(findNode(in: renderer.tree!, kind: .text)?.props.text, "Shared: 0")

    capturedBinding?.wrappedValue = 7
    renderer.renderIfNeeded()
    XCTAssertEqual(findNode(in: renderer.tree!, kind: .text)?.props.text, "Shared: 7")
    renderer.unmount()
  }

  func testSameRendererRemountPreservesWrappedAndProjectedWritesWhileFreshRendererStartsFresh() {
    var capturedProjected: Binding<Int>?

    struct DualWriteView: View {
      @State var directCount = 0
      @State var bindingCount = 0
      let onCapture: (Binding<Int>) -> Void

      var body: some View {
        let _ = onCapture($bindingCount)
        VStack(spacing: 4) {
          Text("direct=\(directCount),binding=\(bindingCount)")
          Button("Direct") { directCount += 1 }
          BindingChild(value: $bindingCount)
        }
      }
    }

    let sharedView = DualWriteView { capturedProjected = $0 }
    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(sharedView),
      size: Size(width: 320, height: 200)
    )
    renderer.mount()
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "direct=0,binding=0"))

    guard let directButton = findNode(in: renderer.tree!, text: "Direct"),
          let bindingButton = findNode(in: renderer.tree!, text: "Add")
    else {
      return XCTFail("expected Direct and Add buttons")
    }

    // Mutate via wrappedValue and via $state (child @Binding and captured Binding).
    backend.tap(directButton.id)
    backend.tap(bindingButton.id)
    capturedProjected?.wrappedValue += 2
    renderer.renderIfNeeded()
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "direct=1,binding=3"))

    // Unmount clears StateRegistry; captured $state still falls back to latest value while unmounted.
    renderer.unmount()
    XCTAssertEqual(capturedProjected?.wrappedValue, 3)

    // Remounting the SAME renderer preserves values from both wrappedValue and $state writes.
    renderer.mount()
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "direct=1,binding=3"))

    // A second unmount/remount with no intervening writes still preserves both values.
    renderer.unmount()
    renderer.mount()
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "direct=1,binding=3"))

    // Subsequent writes through both paths continue from preserved values.
    guard let remountedDirect = findNode(in: renderer.tree!, text: "Direct"),
          let remountedBinding = findNode(in: renderer.tree!, text: "Add")
    else {
      return XCTFail("expected buttons after remount")
    }
    backend.tap(remountedDirect.id)
    backend.tap(remountedBinding.id)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "direct=2,binding=4"))
    renderer.unmount()

    // A fresh renderer with a fresh view starts from initial values.
    let freshBackend = FakeBackend()
    let freshRenderer = Renderer(
      backend: freshBackend,
      root: AnyView(DualWriteView { _ in }),
      size: Size(width: 320, height: 200)
    )
    freshRenderer.mount()
    XCTAssertNotNil(findNode(in: freshRenderer.tree!, text: "direct=0,binding=0"))
    freshRenderer.unmount()

    // Even a fresh renderer reusing the same view value starts from initial values.
    let reusedViewBackend = FakeBackend()
    let reusedViewRenderer = Renderer(
      backend: reusedViewBackend,
      root: AnyView(sharedView),
      size: Size(width: 320, height: 200)
    )
    reusedViewRenderer.mount()
    XCTAssertNotNil(findNode(in: reusedViewRenderer.tree!, text: "direct=0,binding=0"))
    reusedViewRenderer.unmount()
  }

  func testConnectedStateWriteDoesNotDeadlockOnReentrantDeinitOrSetter() {
    final class ReentrantPayload: @unchecked Sendable {
      let id: Int
      let onDeinit: (() -> Void)?

      init(id: Int, onDeinit: (() -> Void)? = nil) {
        self.id = id
        self.onDeinit = onDeinit
      }

      deinit {
        onDeinit?()
      }
    }

    var observedDuringDeinit: [Int] = []
    var capturedBinding: Binding<ReentrantPayload>?
    var deinitCount = 0
    var reentrantSetterDidRun = false
    var nextStep = 2

    struct PayloadView: View {
      @State var payload: ReentrantPayload
      let onCapture: (Binding<ReentrantPayload>) -> Void
      let makeNext: () -> ReentrantPayload

      var body: some View {
        let _ = onCapture($payload)
        VStack(spacing: 4) {
          Text("payload=\(payload.id)")
          Button("Replace") {
            payload = makeNext()
          }
        }
      }
    }

    let backend = FakeBackend()
    let renderer = Renderer(
      backend: backend,
      root: AnyView(
        PayloadView(
          payload: ReentrantPayload(id: 1),
          onCapture: { capturedBinding = $0 },
          makeNext: {
            let current = nextStep
            nextStep += 1
            if current == 2 {
              return ReentrantPayload(id: 2) {
                deinitCount += 1
                if let binding = capturedBinding {
                  observedDuringDeinit.append(binding.wrappedValue.id)
                  if binding.wrappedValue.id == 3 {
                    binding.wrappedValue = ReentrantPayload(id: 4)
                  }
                }
              }
            }
            return ReentrantPayload(id: current)
          }
        )
      ),
      size: Size(width: 240, height: 100)
    )

    renderer.mount()
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "payload=1"))

    guard let replaceButton = findNode(in: renderer.tree!, text: "Replace") else {
      return XCTFail("expected Replace button")
    }

    // Write #1 stores payload(2) in both StateRegistry and connected lastValue (not in localValue).
    backend.tap(replaceButton.id)
    renderer.renderIfNeeded()
    XCTAssertEqual(deinitCount, 0)
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "payload=2"))

    // Write #2 replaces payload(2) with payload(3); payload(2).deinit synchronously reads and
    // writes via $state (setting payload(4)) without deadlocking on Storage.lock.
    backend.tap(replaceButton.id)
    renderer.renderIfNeeded()
    XCTAssertEqual(deinitCount, 1)
    XCTAssertEqual(observedDuringDeinit, [3])
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "payload=4"))

    // Write #3 via $state replaces a deinit-triggering payload(5) with payload(6), confirming
    // the projected Binding path also drops old values outside Storage.lock.
    capturedBinding?.wrappedValue = ReentrantPayload(id: 5) {
      deinitCount += 1
      if let binding = capturedBinding {
        observedDuringDeinit.append(binding.wrappedValue.id)
        if binding.wrappedValue.id == 6 {
          binding.wrappedValue = ReentrantPayload(id: 7)
        }
      }
    }
    capturedBinding?.wrappedValue = ReentrantPayload(id: 6)
    renderer.renderIfNeeded()
    XCTAssertEqual(deinitCount, 2)
    XCTAssertEqual(observedDuringDeinit, [3, 6])
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "payload=7"))

    // Re-entrant write from StateRegistry.onChange inside connected setter must not deadlock.
    // Unmounting detaches renderer's per-root observer so StateRegistry.onChange fires synchronously.
    renderer.unmount()
    StateRegistry.shared.onChange = {
      guard !reentrantSetterDidRun, let binding = capturedBinding, binding.wrappedValue.id == 8 else {
        return
      }
      reentrantSetterDidRun = true
      binding.wrappedValue = ReentrantPayload(id: 9)
    }
    capturedBinding?.wrappedValue = ReentrantPayload(id: 8)
    StateRegistry.shared.onChange = nil
    XCTAssertTrue(reentrantSetterDidRun)
    XCTAssertEqual(capturedBinding?.wrappedValue.id, 9)

    // Remount on same renderer preserves payload(9).
    renderer.mount()
    XCTAssertNotNil(findNode(in: renderer.tree!, text: "payload=9"))
    renderer.unmount()
  }
}
