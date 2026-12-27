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
}
