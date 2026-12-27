import CrossUICore
import Dispatch
import XCTest

private final class RecordingTracker: ReadTracker, @unchecked Sendable {
  private let lock = CoreLock()
  private var _count = 0

  var count: Int {
    lock.withLock { _count }
  }

  func trackBinding<T>(_ read: () -> T) -> T {
    lock.withLock { _count += 1 }
    return read()
  }
}

private enum TestNode: Equatable {
  case leaf(String)
  case group([TestNode])
  case branch(Int, [TestNode])
}

private enum TestFamily: ElementFamily {
  typealias Element = [TestNode]
  typealias Output = TestNode

  static func group(_ children: [[TestNode]]) -> [TestNode] {
    children.flatMap { $0 }
  }

  static func branch(_ index: Int, _ content: [TestNode]?) -> [TestNode] {
    [.branch(index, content ?? [])]
  }

  static func finish(_ element: [TestNode]) -> TestNode {
    .group(element)
  }
}

private typealias TestBuilder = ViewBuilder<TestFamily>

private struct SampleModel: Equatable {
  var title: String
  var items: [String]
}

final class CrossUICoreTests: XCTestCase {
  func testElementFamilyViewBuilderConstructsBranchesAndGroups() {
    @TestBuilder
    func build(flag: Bool, includeOptional: Bool) -> TestNode {
      [TestNode.leaf("header")]
      if flag {
        [TestNode.leaf("true")]
      } else {
        [TestNode.leaf("false")]
      }
      if includeOptional {
        [TestNode.leaf("opt")]
      }
      for idx in 0..<2 {
        [TestNode.leaf("item-\(idx)")]
      }
    }

    let first = build(flag: true, includeOptional: false)
    XCTAssertEqual(
      first,
      .group([
        .leaf("header"),
        .branch(0, [.leaf("true")]),
        .branch(0, []),
        .leaf("item-0"),
        .leaf("item-1"),
      ])
    )

    let second = build(flag: false, includeOptional: true)
    XCTAssertEqual(
      second,
      .group([
        .leaf("header"),
        .branch(1, [.leaf("false")]),
        .branch(0, [.leaf("opt")]),
        .leaf("item-0"),
        .leaf("item-1"),
      ])
    )
  }

  func testBindingDynamicMemberLookupCollectionAndConstant() {
    var model = SampleModel(title: "Initial", items: ["A", "B", "C"])
    let root = Binding(get: { model }, set: { model = $0 })

    let titleBinding = root.title
    XCTAssertEqual(titleBinding.wrappedValue, "Initial")
    titleBinding.wrappedValue = "Updated"
    XCTAssertEqual(model.title, "Updated")

    let itemsBinding = root.items
    XCTAssertEqual(itemsBinding.count, 3)
    XCTAssertEqual(itemsBinding[1].wrappedValue, "B")
    itemsBinding[1].wrappedValue = "B2"
    XCTAssertEqual(model.items, ["A", "B2", "C"])

    let constant = Binding.constant(42)
    constant.wrappedValue = 99
    XCTAssertEqual(constant.wrappedValue, 42)
  }

  func testStateLocalAndConnectedStorageSemantics() {
    let state = State(wrappedValue: 10)
    XCTAssertEqual(state.wrappedValue, 10)
    XCTAssertEqual(state.initialValue, 10)

    let projectedBeforeConnect = state.projectedValue
    projectedBeforeConnect.wrappedValue = 15
    XCTAssertEqual(state.wrappedValue, 15)

    var externalBacking = 100
    var writeCount = 0
    let connectedBinding = Binding(
      get: { externalBacking },
      set: {
        externalBacking = $0
        writeCount += 1
      }
    )
    state.connect("slot-1", connectedBinding)
    XCTAssertEqual(state.locationID as? String, "slot-1")
    XCTAssertEqual(state.wrappedValue, 100)
    XCTAssertEqual(projectedBeforeConnect.wrappedValue, 100)

    state.projectedValue.wrappedValue = 123
    XCTAssertEqual(externalBacking, 123)
    XCTAssertEqual(writeCount, 1)
    XCTAssertEqual(state.wrappedValue, 123)
  }

  func testReadTrackingIsThreadLocalNestedAndNotInheritedByOtherThreads() {
    let outer = RecordingTracker()
    let inner = RecordingTracker()
    var backing = 7
    let binding = Binding(get: { backing }, set: { backing = $0 })

    XCTAssertNil(ReadTracking.currentTracker)
    XCTAssertEqual(binding.wrappedValue, 7)
    XCTAssertEqual(outer.count, 0)

    ReadTracking.withTracker(outer) {
      XCTAssertEqual(binding.wrappedValue, 7)
      XCTAssertEqual(outer.count, 1)

      // Nested scope temporarily overrides tracker and restores outer on exit.
      ReadTracking.withTracker(inner) {
        XCTAssertEqual(binding.wrappedValue, 7)
        XCTAssertEqual(inner.count, 1)
        XCTAssertEqual(outer.count, 1)
      }

      // Nil scope suspends tracking and restores outer on exit.
      ReadTracking.withTracker(nil) {
        XCTAssertEqual(binding.wrappedValue, 7)
        XCTAssertEqual(outer.count, 1)
      }

      // Concurrent work on another thread must never see `outer`.
      let group = DispatchGroup()
      let otherTracker = RecordingTracker()
      group.enter()
      DispatchQueue.global().async {
        XCTAssertNil(ReadTracking.currentTracker)
        _ = binding.wrappedValue
        ReadTracking.withTracker(otherTracker) {
          _ = binding.wrappedValue
        }
        group.leave()
      }
      group.wait()

      XCTAssertEqual(otherTracker.count, 1)
      XCTAssertEqual(outer.count, 1)

      XCTAssertEqual(binding.wrappedValue, 7)
      XCTAssertEqual(outer.count, 2)
    }

    XCTAssertNil(ReadTracking.currentTracker)
    XCTAssertEqual(binding.wrappedValue, 7)
    XCTAssertEqual(outer.count, 2)
  }

  func testPrepareConnectedInstallReusesMatchingLocationAndIsolatesOtherLocationsOrMounts() {
    let state = State(wrappedValue: 5)
    let first = state.prepareConnectedInstall(for: "slot-A")
    XCTAssertFalse(first.alreadyConnected)
    XCTAssertEqual(first.initial, 5)

    var backingA: Int? = first.initial
    state.connect(
      "slot-A",
      read: { fallback in backingA ?? fallback },
      write: { backingA = $0 }
    )

    let sameBeforeWrite = state.prepareConnectedInstall(for: "slot-A")
    XCTAssertTrue(sameBeforeWrite.alreadyConnected)
    XCTAssertEqual(sameBeforeWrite.initial, 5)

    state.wrappedValue = 12
    XCTAssertEqual(backingA, 12)
    XCTAssertEqual(state.initialValue, 5)

    // Unmount (backing cleared) + same-location remount restores latest written value.
    backingA = nil
    XCTAssertEqual(state.wrappedValue, 12)
    let sameAfterWrite = state.prepareConnectedInstall(for: "slot-A")
    XCTAssertTrue(sameAfterWrite.alreadyConnected)
    XCTAssertEqual(sameAfterWrite.initial, 12)

    // Reusing the same State at a different location starts from localValue, not lastValue.
    let differentLocation = state.prepareConnectedInstall(for: "slot-B")
    XCTAssertFalse(differentLocation.alreadyConnected)
    XCTAssertEqual(differentLocation.initial, 5)

    // Different location type also does not match or leak lastValue.
    let differentType = state.prepareConnectedInstall(for: 42)
    XCTAssertFalse(differentType.alreadyConnected)
    XCTAssertEqual(differentType.initial, 5)

    // Attaching a native mount transitions away from connected without leaking state.
    var nativeBacking = 99
    state.attachMount(
      mountID: StateMountID(storeID: 1, generation: 1),
      locationID: "native-slot",
      binding: Binding(get: { nativeBacking }, set: { nativeBacking = $0 })
    )
    let afterMount = state.prepareConnectedInstall(for: "slot-A")
    XCTAssertFalse(afterMount.alreadyConnected)
    XCTAssertEqual(afterMount.initial, 5)
  }

  func testConnectedOptionalNilPreservesNilWithoutFallingBackToInitialValue() {
    let state = State<Int?>(wrappedValue: 42)
    var backing: (present: Bool, value: Int?) = (true, 42)
    state.connect(
      "opt-slot",
      read: { fallback in backing.present ? backing.value : fallback },
      write: { backing = (true, $0) }
    )

    state.wrappedValue = nil
    XCTAssertTrue(backing.present)
    XCTAssertNil(backing.value)
    XCTAssertEqual(state.initialValue, 42)
    XCTAssertNil(state.wrappedValue)

    // Unmounted fallback and same-location remount must keep written nil instead of initial 42.
    backing = (false, nil)
    XCTAssertNil(state.wrappedValue)
    let remount = state.prepareConnectedInstall(for: "opt-slot")
    XCTAssertTrue(remount.alreadyConnected)
    XCTAssertNil(remount.initial)

    // Different location must start from initialValue (42), not cached nil.
    let otherLocation = state.prepareConnectedInstall(for: "opt-slot-other")
    XCTAssertFalse(otherLocation.alreadyConnected)
    XCTAssertEqual(otherLocation.initial, 42)
  }

  func testConnectedLifecycleReleasesValuesAndRunsCustomEqualityOutsideLock() {
    final class LifecyclePayload: @unchecked Sendable {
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

    struct ReentrantLocation: Equatable {
      let id: String
      let onCompare: () -> Void

      static func == (lhs: ReentrantLocation, rhs: ReentrantLocation) -> Bool {
        lhs.onCompare()
        return lhs.id == rhs.id
      }
    }

    var observedDuringDeinit: [Int?] = []
    var deinitCount = 0
    var equalityReadID: Int?
    let state = State<LifecyclePayload?>(wrappedValue: LifecyclePayload(id: 1))
    var backing: (present: Bool, value: LifecyclePayload?) = (true, state.initialValue)

    let locationA = ReentrantLocation(id: "A") {
      equalityReadID = state.wrappedValue?.id
    }
    state.connect(
      locationA,
      read: { fallback in backing.present ? backing.value : fallback },
      write: { backing = (true, $0) }
    )

    // Custom Equatable.== during prepareConnectedInstall must run outside Storage.lock.
    let same = state.prepareConnectedInstall(for: ReentrantLocation(id: "A") {})
    XCTAssertTrue(same.alreadyConnected)
    XCTAssertEqual(same.initial?.id, 1)
    XCTAssertEqual(equalityReadID, 1)

    // Replacing a payload with nil releases old payload outside lock and after write completes.
    state.wrappedValue = LifecyclePayload(id: 2) {
      deinitCount += 1
      observedDuringDeinit.append(state.wrappedValue?.id)
    }
    XCTAssertEqual(deinitCount, 0)
    state.wrappedValue = nil
    XCTAssertEqual(deinitCount, 1)
    XCTAssertEqual(observedDuringDeinit, [nil])

    // Re-connecting to a new location releases the replaced Connected object and its lastValue outside lock.
    state.wrappedValue = LifecyclePayload(id: 3) {
      deinitCount += 1
      observedDuringDeinit.append(state.wrappedValue?.id)
    }
    backing = (false, nil)
    state.connect(
      "B",
      read: { fallback in backing.present ? backing.value : fallback },
      write: { backing = (true, $0) }
    )
    XCTAssertEqual(deinitCount, 2)
    XCTAssertEqual(observedDuringDeinit, [nil, 1])

    // Transitioning from connected to multipleMounts via attachMount also releases Connected outside lock.
    state.wrappedValue = LifecyclePayload(id: 4) {
      deinitCount += 1
      observedDuringDeinit.append(state.wrappedValue?.id)
    }
    backing = (false, nil)
    state.attachMount(
      mountID: StateMountID(storeID: 1, generation: 1),
      locationID: "native-slot",
      binding: Binding(get: { nil }, set: { _ in })
    )
    XCTAssertEqual(deinitCount, 3)
    XCTAssertEqual(observedDuringDeinit, [nil, 1, 1])
  }
}
