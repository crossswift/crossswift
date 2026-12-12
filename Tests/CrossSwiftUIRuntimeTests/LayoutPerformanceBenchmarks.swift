import Dispatch
import Foundation
import XCTest
#if os(macOS)
  import Darwin
#endif

@testable import CrossSwiftUIRuntime

/// Layout-only workloads. Views, host submission and display presentation are excluded.
final class LayoutPerformanceBenchmarks: XCTestCase {
  func testIdleLayoutEngineFootprint() throws {
    try requirePerformanceRun()
    let count = 32
    var samples: [Double] = []
    var counters: [String: Int] = [:]
    for round in 0..<5 {
      var engines: [LayoutEngine] = []
      engines.reserveCapacity(count)
      var batch: [Double] = []
      batch.reserveCapacity(count)
      #if os(macOS)
        // Allocator's live bytes across the process, not physical residency.
        var before = malloc_statistics_t()
        malloc_zone_statistics(nil, &before)
      #endif
      for _ in 0..<count {
        let start = DispatchTime.now().uptimeNanoseconds
        engines.append(LayoutEngine())
        batch.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
      }
      withExtendedLifetime(engines) {
        #if os(macOS)
          var after = malloc_statistics_t()
          malloc_zone_statistics(nil, &after)
          counters["heapBytesPerEngine"] = (Int(after.size_in_use) - Int(before.size_in_use)) / count
          counters["heapBlocksPerEngine"] = (Int(after.blocks_in_use) - Int(before.blocks_in_use)) / count
        #endif
        if round > 0 { samples += batch }
      }
    }
    reportPerformance("layout.init", samples: samples, counters: counters)
  }

  func testContinuousResize() throws {
    try requirePerformanceRun()
    let engine = LayoutEngine()
    var root = Element(kind: .container(.vertical), children: (0..<256).map { i in
      var label = Element(kind: .text)
      label.props.text = "Label \(i)"
      label.evaluationID = i + 2
      return label
    })
    root.evaluationID = 1
    var frames: [Double] = []
    var prune: [Double] = []
    for step in 0..<392 {
      let size = Size(width: Double(400 + step), height: 5120)
      let start = DispatchTime.now().uptimeNanoseconds
      engine.layout(root: &root, in: size)
      let elapsed = DispatchTime.now().uptimeNanoseconds - start
      XCTAssertEqual(root.children.last?.frame.maxY, size.height)
      if step >= 8 {
        frames.append(Double(elapsed) / 1e6)
        if (step + 1).isMultiple(of: 8) { prune.append(try XCTUnwrap(engine.lastTimings["prune"])) }
      }
    }
    reportPerformance("layout.resize.256", samples: frames)
    reportPerformance("layout.resize.prune", samples: prune)
  }

  func testLongUnspacedText() throws {
    try requirePerformanceRun()
    let engine = LayoutEngine()
    var label = Element(kind: .text)
    label.props.text = String(repeating: "跨平台声明式界面", count: 256)
    var samples: [Double] = []
    for length in 12..<56 {
      let proposal = ProposedViewSize(width: CGFloat(length * 8), height: nil)
      let start = DispatchTime.now().uptimeNanoseconds
      let result = engine.sizeThatFits(label, proposal: proposal)
      let elapsed = DispatchTime.now().uptimeNanoseconds - start
      XCTAssertEqual(result.height, CGFloat((2048 + length - 1) / length * 20))
      if length >= 16 { samples.append(Double(elapsed) / 1e6) }
    }
    reportPerformance("layout.wrap.cjk.2048", samples: samples)
  }

  func testPriorityCompression() throws {
    try requirePerformanceRun()
    let engine = LayoutEngine()
    var row = Element(kind: .container(.horizontal), children: (0..<1024).map { i in
      var child = Element(kind: .shape)
      child.props.frameWidth = 10
      child.props.frameHeight = 20
      child.props.layoutPriority = Double(i)
      child.evaluationID = i + 2
      return child
    })
    row.evaluationID = 1
    var samples: [Double] = []
    for step in 0..<44 {
      let size = Size(width: Double(5000 + step), height: 20)
      let start = DispatchTime.now().uptimeNanoseconds
      engine.layout(root: &row, in: size)
      let elapsed = DispatchTime.now().uptimeNanoseconds - start
      XCTAssertEqual(row.children.first?.frame.width, 0)
      XCTAssertEqual(row.children.last?.frame.maxX, size.width)
      if step >= 4 { samples.append(Double(elapsed) / 1e6) }
    }
    reportPerformance("layout.compress.1024", samples: samples)
  }
}
