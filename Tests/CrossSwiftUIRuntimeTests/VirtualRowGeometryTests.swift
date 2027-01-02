import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

private final class RowAnchorEvents {
  var appeared: [Int] = []
  var disappeared: [Int] = []
  var opened: [Int] = []
  var frames: [CGRect] = []
}

private struct RowMenuTrigger: View {
  let row: Int
  let events: RowAnchorEvents
  @State private var open = false

  var body: some View {
    // A popup reads its presentation state in body, then observes it inside
    // the geometry reader that provides the trigger's window coordinates.
    let presented = open
    return Button("More") { open.toggle() }
      .frame(width: 24, height: 24)
      .background {
        GeometryReader { proxy in
          let frame = proxy.frame(in: .global)
          Color.clear
            .onAppear { events.appeared.append(row) }
            .onChange(of: presented) { shown in
              if shown {
                events.opened.append(row)
                events.frames.append(frame)
              }
            }
            .onDisappear { events.disappeared.append(row) }
        }
      }
  }
}

private struct RowMenuList: View {
  let events: RowAnchorEvents

  var body: some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(0..<40, id: \.self) { row in
          RowMenuTrigger(row: row, events: events)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
      }
    }
    .frame(width: 240, height: 300)
  }
}

@MainActor
final class VirtualRowGeometryTests: XCTestCase {
  func testLayoutCallbacksFollowTheBoundItemThroughRecycling() async throws {
    StateRegistry.shared.reset()
    let events = RowAnchorEvents()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(RowMenuList(events: events)))
    renderer.resize(to: Size(width: 240, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let list = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    let slot: UInt64 = 1
    let root = try XCTUnwrap(backend.simulateBindRow(listID: list, slotID: slot, rowIndex: 0))
    XCTAssertEqual(events.appeared, [0])
    backend.simulateTap(try XCTUnwrap(renderer.firstNodeID(of: .button)))
    XCTAssertEqual(events.opened, [0])
    XCTAssertEqual(events.appeared, [0])
    XCTAssertTrue(events.disappeared.isEmpty)

    backend.simulateRecycleRow(listID: list, slotID: slot)
    XCTAssertEqual(events.disappeared, [0])
    XCTAssertEqual(backend.simulateBindRow(listID: list, slotID: slot, rowIndex: 15), root)
    XCTAssertEqual(events.appeared, [0, 15])
    XCTAssertEqual(events.opened, [0])
    backend.simulateTap(try XCTUnwrap(renderer.firstNodeID(of: .button)))
    XCTAssertEqual(events.opened, [0, 15])
    backend.simulateTeardownRow(listID: list, slotID: slot)
    XCTAssertEqual(events.disappeared, [0, 15])
  }

  func testGlobalAnchorTracksTheLiveSlotAfterScrolling() async throws {
    StateRegistry.shared.reset()
    let events = RowAnchorEvents()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(RowMenuList(events: events)))
    renderer.resize(to: Size(width: 240, height: 300))
    renderer.mount()
    defer { renderer.unmount() }

    let list = try XCTUnwrap(renderer.firstNodeID(of: .virtualList))
    let slot: UInt64 = 1
    backend.virtualSlotFrames[list] = [slot: Rect(x: 0, y: 120, width: 240, height: 24)]
    _ = try XCTUnwrap(backend.simulateBindRow(listID: list, slotID: slot, rowIndex: 10))
    let trigger = try XCTUnwrap(renderer.firstNodeID(of: .button))
    backend.simulateTap(trigger)
    backend.simulateTap(trigger)
    backend.virtualSlotFrames[list]?[slot] = Rect(x: 0, y: 48, width: 240, height: 24)
    backend.simulateTap(trigger)

    XCTAssertEqual(events.opened, [10, 10])
    XCTAssertEqual(events.frames.map(\.minY), [120, 48])
    XCTAssertEqual(events.frames.map(\.height), [24, 24])
  }
}
