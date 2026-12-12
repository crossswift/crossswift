import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class LayoutReuseRegressionTests: XCTestCase {
  func testSweepElisionRequiresStableRootAndNoHiddenReplacements() {
    let engine = LayoutEngine()
    let graph = EvaluationGraph()
    var label = Element(kind: .text)
    label.evaluationID = 3
    label.props.text = "First"
    var frame = Element(kind: .frame, children: [label])
    frame.evaluationID = 2
    frame.props.frameWidth = 90
    frame.props.frameHeight = 20
    var root = Element(kind: .container(.vertical), children: [frame])
    root.evaluationID = 1
    var prior: Element?
    func runEight() {
      for _ in 0..<8 {
        engine.layout(root: &root, in: Size(width: 400, height: 300), animator: nil,
          evaluations: graph, previous: prior, renderPass: 1, now: 0)
        prior = root
      }
    }
    runEight()
    let originalLabel = root.children[0].children[0].layoutID
    runEight()
    XCTAssertEqual(engine.cacheSweepCount, 1)
    root.children[0].children.removeAll()
    runEight()
    XCTAssertEqual(engine.cacheSweepCount, 2)
    root.children[0].children = [label]
    runEight()
    XCTAssertEqual(engine.cacheSweepCount, 3)
    XCTAssertNotEqual(root.children[0].children[0].layoutID, originalLabel)
    root.children[0].children[0].evaluationID = 4
    runEight()
    XCTAssertEqual(engine.cacheSweepCount, 4)
    root.children[0].children[0].geometryChangeHandlers = [{ _ in }]
    runEight()
    runEight()
    XCTAssertEqual(engine.cacheSweepCount, 6)
  }

  func testContinuousResizeBoundsProposalsAndRemeasuresEvictedWidths() {
    let engine = LayoutEngine()
    var label = Element(kind: .text)
    label.props.text = "ABCDEFGHIJK"
    label.evaluationID = 2
    var column = Element(kind: .container(.vertical), children: [label])
    column.evaluationID = 1

    for width in 16...144 {
      engine.layout(root: &column, in: Size(width: Double(width), height: 400))
      XCTAssertLessThanOrEqual(engine.proposalCount, 16)
    }
    // Fits on one line for the last eight proposals, but changes at 16 pt.
    column.children[0].props.text = "12345"
    engine.layout(root: &column, in: Size(width: 16, height: 400))
    XCTAssertEqual(column.children[0].frame.height, 60)
    XCTAssertEqual(column.children[0].props.renderedText, "12\n34\n5")
    engine.invalidateMeasurements()
    XCTAssertEqual(engine.proposalCount, 0)
  }

  func testReusedSubtreeKeepsItsIdentitiesAcrossSweepsAndMoves() {
    let engine = LayoutEngine()
    var counter = Element(kind: .text)
    counter.props.text = "Tick 0"
    counter.evaluationID = 2
    var label = Element(kind: .text)
    label.props.text = "Stable"
    label.evaluationID = 3
    var row = Element(kind: .container(.horizontal), children: [label])
    row.evaluationID = 4
    var root = Element(kind: .container(.vertical), children: [counter, row])
    root.evaluationID = 1
    let size = Size(width: 400, height: 160)
    engine.layout(root: &root, in: size)
    let labelID = root.children[1].children[0].layoutID
    let rowID = root.children[1].layoutID
    for step in 1...17 {
      let previous = root
      let text = "Tick \(step % 10)"
      root.children[0].props.text = text
      root.children[1].reusesLayout = true
      engine.layout(root: &root, in: size, animator: nil, previous: previous, renderPass: step, now: 0)
      XCTAssertEqual(root.children[0].props.renderedText, text)
      XCTAssertEqual(root.children[1].children[0].frame.minY, 20)
    }
    root.children.swapAt(0, 1)
    engine.layout(root: &root, in: size)
    XCTAssertEqual(root.children[0].children[0].frame.minY, 0)
    root.children[0].reusesLayout = false
    engine.layout(root: &root, in: size)
    XCTAssertEqual(root.children[0].layoutID, rowID)
    XCTAssertEqual(root.children[0].children[0].layoutID, labelID)
  }

  func testSweepRetainsDenseAndSparseIDsAndDropsRemovedChildren() {
    let engine = LayoutEngine()
    let size = Size(width: 400, height: 2400)
    let labels = (0..<128).map { index -> Element in
      var label = Element(kind: .text)
      label.props.text = "Item \(index)"
      label.evaluationID = (index.isMultiple(of: 7) ? 100_000 : 200_000) + index
      return label
    }
    var column = Element(kind: .container(.vertical), children: labels)
    column.evaluationID = 1
    engine.layout(root: &column, in: size)
    let ids = column.children.map(\.layoutID)
    column.children.removeLast(64)
    for _ in 0..<8 { engine.layout(root: &column, in: size) }
    column.children = labels
    engine.layout(root: &column, in: size)
    for (index, child) in column.children.enumerated() {
      XCTAssertEqual(child.layoutID == ids[index], index < 64)
    }
  }

  func testUniformWordWrappingMatchesMeasuredPrefixes() {
    let metrics = TextMetrics(characterWidth: 7.5)
    let uniform = DeterministicLeafMeasurer(metrics: metrics)
    let reference = DeterministicLeafMeasurer(metrics: metrics) { text, _ in
      Size(width: Double(text.count) * metrics.characterWidth, height: metrics.lineHeight)
    }
    let words = ["家人👨‍👩‍👧‍👦和朋友", "e\u{301}🇨🇦😀abcdef", "👋🏽👋🏽 abcd\nEFG", "A  BCDEFG H "]
    for text in words {
      for tracking in [0.0, 0.25, 2.5] {
        for width in [2.0, 7.5, 15.0, 23.0, 46.5] {
          for limit in [nil, 2] {
            let request = TextMeasureRequest(
              text: text, maxWidth: width, lineLimit: limit, lineSpacing: 1.5, tracking: tracking)
            let actual = uniform.layoutText(request)
            let expected = reference.layoutText(request)
            XCTAssertEqual(actual.text, expected.text)
            XCTAssertEqual(actual.size, expected.size)
          }
        }
      }
    }
  }

  func testCompressedPrioritiesRespectSmallIdealsAndSplitLeftoverSpace() {
    let inputs: [(width: Double, priority: Double)] = [
      (50, 0), (9, 1), (60, 1), (12, 2), (30, 1), (2, 1), (3, 0),
    ]
    var row = Element(kind: .container(.horizontal), children: inputs.map { input in
      var child = Element(kind: .shape)
      child.props.frameWidth = input.width
      child.props.frameHeight = 20
      child.props.layoutPriority = input.priority
      return child
    })
    let engine = LayoutEngine()
    engine.layout(root: &row, in: Size(width: 63, height: 20))
    XCTAssertEqual(row.children.map { $0.frame.width }, [0, 9, 20, 12, 20, 2, 0])
    engine.layout(root: &row, in: Size(width: 128, height: 20))
    XCTAssertEqual(row.children.map { $0.frame.width }, [12, 9, 60, 12, 30, 2, 3])
  }
}
