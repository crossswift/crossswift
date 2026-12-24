import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

// MARK: - Hoisted Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

private final class VirtualListRecorder {
  var tappedRows: [Int] = []
  var appearedRows: [Int] = []
  var disappearedRows: [Int] = []
  var deadWriteAttempts = 0
}

private struct VariableHeightRowProbe: View {
  let index: Int
  let height: Double
  let recorder: VirtualListRecorder

  var body: some View {
    Text("Row \(index)")
      .frame(width: 240, height: height)
      .onTapGesture {
        recorder.tappedRows.append(index)
      }
  }
}

private struct VariableHeightVirtualListProbe: View {
  let heights: [Double]
  let spacing: Double
  let recorder: VirtualListRecorder

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: spacing) {
        ForEach(Array(heights.indices), id: \.self) { index in
          VariableHeightRowProbe(index: index, height: heights[index], recorder: recorder)
        }
      }
    }
    .frame(width: 260, height: 300)
  }
}

private struct X12DisappearRowProbe: View {
  let index: Int
  let recorder: VirtualListRecorder
  @State private var localCounter = 0

  var body: some View {
    Text("Item \(index) (\(localCounter))")
      .frame(width: 220, height: 36)
      .onAppear {
        recorder.appearedRows.append(index)
      }
      .onDisappear {
        recorder.disappearedRows.append(index)
        recorder.deadWriteAttempts += 1
        localCounter += 1
      }
  }
}

private struct X12DisappearVirtualListProbe: View {
  let count: Int
  let recorder: VirtualListRecorder

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 4) {
        ForEach(0..<count, id: \.self) { index in
          X12DisappearRowProbe(index: index, recorder: recorder)
        }
      }
    }
    .frame(width: 240, height: 240)
  }
}

// MARK: - Test Suite

@MainActor
final class VirtualListHitTestPropertyTests: XCTestCase {
  func testVariableHeightScrolledHitTestingAndSlotRecycling() async {
    await runMainActorProperty(name: "virtual-list-hittest-recycle", iterations: 12) { rng, _, hint in
      StateRegistry.shared.reset()
      let rowCount = 40
      let spacing = Double(rng.nextInt(in: 0...10))
      let heights = (0..<rowCount).map { _ in Double(rng.nextInt(in: 24...76)) }
      let recorder = VirtualListRecorder()

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(
        backend: backend,
        root: AnyView(VariableHeightVirtualListProbe(heights: heights, spacing: spacing, recorder: recorder))
      )
      renderer.resize(to: Size(width: 260, height: 300))
      renderer.mount()
      defer { renderer.unmount() }
      let baselineNodeCount = renderer.liveNodeCount

      guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
        XCTFail("Expected VirtualList node \(hint)")
        return
      }

      // Precompute exact oracle prefix origins for every row.
      var rowOriginY: [Double] = []
      rowOriginY.reserveCapacity(rowCount)
      var cursorY = 0.0
      for h in heights {
        rowOriginY.append(cursorY)
        cursorY += h + spacing
      }
      let totalContentHeight = max(0.0, cursorY - spacing)

      // Bind every row once via a small pool of 6 slots so all row extents are measured.
      let poolSize = 6
      var slotToRow: [UInt64: Int] = [:]
      var slotRootByID: [UInt64: NativeNodeID] = [:]

      for row in 0..<rowCount {
        let slotID = UInt64((row % poolSize) + 1)
        if slotToRow[slotID] != nil {
          backend.simulateRecycleRow(listID: listID, slotID: slotID)
        }
        let rootID = backend.simulateBindRow(listID: listID, slotID: slotID, rowIndex: row)
        XCTAssertNotNil(rootID, "Bind failed for row \(row) \(hint)")
        if let prevRoot = slotRootByID[slotID] {
          XCTAssertEqual(rootID, prevRoot, "Recycled slot \(slotID) changed native root handle \(hint)")
        } else if let rootID {
          slotRootByID[slotID] = rootID
        }
        slotToRow[slotID] = row
      }

      // Now run random scroll jumps, bind the visible window into the 6 slots, and verify
      // pointer hit-testing without `virtualSlotFrames` (exercising Fenwick/MeasuredExtentIndex).
      var timestamp = 1.0
      for step in 0..<15 {
        let maxScroll = max(0.0, totalContentHeight - 300.0)
        let startRow = rng.nextInt(in: 0..<(rowCount - poolSize))
        let scrollY = min(maxScroll, rowOriginY[startRow])

        backend.onScrollGeometryChanged?(
          listID,
          Point(x: 0, y: scrollY),
          Size(width: 260, height: totalContentHeight),
          Size(width: 260, height: 300)
        )

        for k in 0..<poolSize {
          let slotID = UInt64(k + 1)
          let targetRow = startRow + k
          backend.simulateRecycleRow(listID: listID, slotID: slotID)
          let rootID = backend.simulateBindRow(listID: listID, slotID: slotID, rowIndex: targetRow)
          XCTAssertEqual(rootID, slotRootByID[slotID], "Slot root drifted at step \(step) \(hint)")
          slotToRow[slotID] = targetRow
        }

        // Pick a bound row whose center falls strictly inside the [0, 300) viewport.
        let listOriginY = backend.nodeFrames[listID]?.minY ?? 0.0
        var candidateRows: [(row: Int, viewportY: Double)] = []
        for k in 0..<poolSize {
          let r = startRow + k
          let centerY = listOriginY + rowOriginY[r] + heights[r] * 0.5 - scrollY
          if centerY > 2.0 && centerY < 298.0 {
            candidateRows.append((r, centerY))
          }
        }
        guard let picked = candidateRows.first else { continue }

        recorder.tappedRows.removeAll()
        let hitPt = Point(x: 60, y: picked.viewportY)
        backend.simulatePointer(PointerEvent(kind: .down, location: hitPt, timestamp: timestamp))
        timestamp += 0.02
        backend.simulatePointer(PointerEvent(kind: .up, location: hitPt, timestamp: timestamp))
        timestamp += 0.05

        XCTAssertEqual(
          recorder.tappedRows,
          [picked.row],
          "Scrolled hit-test missed row \(picked.row) at y=\(picked.viewportY) (scrollY=\(scrollY), step=\(step)) \(hint)"
        )
      }

      // Tear down all slots and confirm live node count returns to baseline.
      for k in 1...poolSize {
        backend.simulateRecycleRow(listID: listID, slotID: UInt64(k))
        backend.simulateTeardownRow(listID: listID, slotID: UInt64(k))
      }
      XCTAssertEqual(renderer.liveNodeCount, baselineNodeCount, "Leaked virtual list slot nodes after teardown \(hint)")
    }
  }

  func testX12RecycleFiresOnDisappearAndSuppressesDeadStateWrites() async {
    await runMainActorProperty(name: "x12-recycle-disappear-dead-state", iterations: 10) { rng, _, hint in
      StateRegistry.shared.reset()
      let recorder = VirtualListRecorder()
      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(
        backend: backend,
        root: AnyView(X12DisappearVirtualListProbe(count: 100, recorder: recorder))
      )
      renderer.resize(to: Size(width: 240, height: 240))
      renderer.mount()
      defer { renderer.unmount() }
      let baselineNodeCount = renderer.liveNodeCount

      guard let listID = backend.liveNodes.first(where: { $0.value.kind == .virtualList })?.key else {
        XCTFail("Expected VirtualList node \(hint)")
        return
      }

      var activeRowBySlot: [UInt64: Int] = [:]
      var expectedDisappeared: [Int] = []

      for _ in 0..<25 {
        let slotID = UInt64(rng.nextInt(in: 1...4))
        if let prevRow = activeRowBySlot.removeValue(forKey: slotID) {
          backend.simulateRecycleRow(listID: listID, slotID: slotID)
          expectedDisappeared.append(prevRow)
          XCTAssertEqual(
            recorder.disappearedRows,
            expectedDisappeared,
            "X12: recycleVirtualRow did not fire .onDisappear for row \(prevRow) \(hint)"
          )
        }
        // Pick a row not currently active on another slot.
        var nextRow = rng.nextInt(in: 0..<100)
        while activeRowBySlot.values.contains(nextRow) {
          nextRow = (nextRow + 1) % 100
        }
        let boundRoot = backend.simulateBindRow(listID: listID, slotID: slotID, rowIndex: nextRow)
        XCTAssertNotNil(boundRoot, "Failed to bind row \(nextRow) into slot \(slotID) \(hint)")
        activeRowBySlot[slotID] = nextRow
      }

      // Recycle then tear down remaining slots (matching native host pool lifecycle).
      for (slotID, prevRow) in activeRowBySlot.sorted(by: { $0.key < $1.key }) {
        backend.simulateRecycleRow(listID: listID, slotID: slotID)
        backend.simulateTeardownRow(listID: listID, slotID: slotID)
        expectedDisappeared.append(prevRow)
      }
      XCTAssertEqual(
        recorder.disappearedRows,
        expectedDisappeared,
        "X12: teardown/recycle disappear sequence mismatch \(hint)"
      )
      // Verify dead-state writes inside onDisappear did not corrupt live state or leave dirty rebinds.
      XCTAssertEqual(recorder.deadWriteAttempts, expectedDisappeared.count, "Expected dead-state write attempts in onDisappear \(hint)")
      XCTAssertEqual(renderer.liveNodeCount, baselineNodeCount, "Slot nodes leaked after teardown \(hint)")
    }
  }
}
