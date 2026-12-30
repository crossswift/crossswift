@testable import CrossSwiftUIRuntime
import XCTest

final class GridCellColumnsRegressionTests: XCTestCase {
  @MainActor @preconcurrency
  private func makeElement<V: View>(_ view: V) -> Element {
    var element = normalize(_render(view, path: ViewPath()))
    resolveEnvironment(&element)
    assignKeys(&element)
    return element
  }

  func testFlexibleHeaderSpansBothColumnsWithoutStretchingAlignedLabels() throws {
    let tree = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
          GridRow {
            Text("Span").frame(maxWidth: .infinity).gridCellColumns(2)
          }
          GridRow {
            Text("Left")
            Text("Right").gridColumnAlignment(.trailing)
          }
        }
      },
      size: Size(width: 180, height: 100)
    )
    let grid = try XCTUnwrap(findNode(in: tree, kind: .grid))
    let left = try XCTUnwrap(findNode(in: tree, text: "Left"))
    let right = try XCTUnwrap(findNode(in: tree, text: "Right"))
    XCTAssertEqual(grid.children[0].children[0].frame.width, 180, accuracy: 0.01)
    XCTAssertEqual(left.frame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(left.frame.width, 32, accuracy: 0.01)
    XCTAssertEqual(right.frame.maxX, 180, accuracy: 0.01)
    XCTAssertEqual(right.frame.width, 40, accuracy: 0.01)
  }

  func testGridCellColumnsTwoSpansColumnsAndAlignsSubsequentCell() {
    // TextMetrics.default: characterWidth = 8, lineHeight = 20.
    // Row 0 single-column ideals: [16, 24, 32].
    // Row 1 span-2 cell "1234567890" needs 80pt across cols 0..1 (current 16 + 10 + 24 = 50 -> +15 each -> [31, 39, 32]).
    let tree = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 10, verticalSpacing: 6) {
          GridRow {
            Text("AA")
            Text("BBB")
            Text("CCCC")
          }
          GridRow {
            Text("1234567890")
              .gridCellColumns(2)
            Text("DD")
          }
        }
      },
      size: Size(width: 400, height: 200)
    )

    guard let grid = findNode(in: tree, kind: .grid),
      let aa = findNode(in: tree, text: "AA"),
      let bbb = findNode(in: tree, text: "BBB"),
      let cccc = findNode(in: tree, text: "CCCC"),
      let span2 = findNode(in: tree, text: "1234567890"),
      let dd = findNode(in: tree, text: "DD")
    else {
      return XCTFail("Expected grid and all cell nodes")
    }

    XCTAssertEqual(grid.frame.width, 122, accuracy: 0.01)
    XCTAssertEqual(grid.frame.height, 46, accuracy: 0.01)

    XCTAssertEqual(aa.frame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(aa.frame.width, 31, accuracy: 0.01)
    XCTAssertEqual(bbb.frame.minX, 41, accuracy: 0.01)
    XCTAssertEqual(bbb.frame.width, 39, accuracy: 0.01)
    XCTAssertEqual(cccc.frame.minX, 90, accuracy: 0.01)
    XCTAssertEqual(cccc.frame.width, 32, accuracy: 0.01)

    XCTAssertEqual(span2.frame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(span2.frame.minY, 26, accuracy: 0.01)
    XCTAssertEqual(span2.frame.width, aa.frame.width + 10 + bbb.frame.width, accuracy: 0.01)
    XCTAssertEqual(span2.frame.width, 80, accuracy: 0.01)

    XCTAssertEqual(dd.frame.minX, cccc.frame.minX, accuracy: 0.01)
    XCTAssertEqual(dd.frame.minY, 26, accuracy: 0.01)
    XCTAssertEqual(dd.frame.width, cccc.frame.width, accuracy: 0.01)
    XCTAssertEqual(dd.frame.minX - span2.frame.maxX, 10, accuracy: 0.01)
  }

  func testGridCellColumnsArbitrarySpanThreeAndMiddleSpan() {
    let tree = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 4) {
          GridRow {
            Text("C0")
            Text("C1")
            Text("C2")
            Text("C3")
          }
          GridRow {
            Text("Lead")
            Text("MiddleSpan3Cell")
              .gridCellColumns(3)
          }
          GridRow {
            Text("Span3Lead")
              .gridCellColumns(3)
            Text("Tail")
          }
        }
      },
      size: Size(width: 400, height: 200)
    )

    guard let c0 = findNode(in: tree, text: "C0"),
      let c1 = findNode(in: tree, text: "C1"),
      let c2 = findNode(in: tree, text: "C2"),
      let c3 = findNode(in: tree, text: "C3"),
      let lead = findNode(in: tree, text: "Lead"),
      let middleSpan = findNode(in: tree, text: "MiddleSpan3Cell"),
      let spanLead = findNode(in: tree, text: "Span3Lead"),
      let tail = findNode(in: tree, text: "Tail")
    else {
      return XCTFail("Expected all 4-column grid nodes")
    }

    // MiddleSpan3Cell (15 * 8 = 120pt) spans cols 1..3 including two 8pt gaps.
    XCTAssertEqual(lead.frame.minX, c0.frame.minX, accuracy: 0.01)
    XCTAssertEqual(middleSpan.frame.minX, c1.frame.minX, accuracy: 0.01)
    XCTAssertEqual(
      middleSpan.frame.width,
      c1.frame.width + 8 + c2.frame.width + 8 + c3.frame.width,
      accuracy: 0.01)
    XCTAssertEqual(middleSpan.frame.width, 120, accuracy: 0.01)
    XCTAssertEqual(middleSpan.frame.maxX, c3.frame.maxX, accuracy: 0.01)
    XCTAssertEqual(middleSpan.frame.minX - lead.frame.maxX, 8, accuracy: 0.01)

    // Span3Lead spans cols 0..2 and pushes Tail to col 3 aligned under C3.
    XCTAssertEqual(spanLead.frame.minX, c0.frame.minX, accuracy: 0.01)
    XCTAssertEqual(
      spanLead.frame.width,
      c0.frame.width + 8 + c1.frame.width + 8 + c2.frame.width,
      accuracy: 0.01)
    XCTAssertEqual(tail.frame.minX, c3.frame.minX, accuracy: 0.01)
    XCTAssertEqual(tail.frame.width, c3.frame.width, accuracy: 0.01)
    XCTAssertEqual(tail.frame.minX - spanLead.frame.maxX, 8, accuracy: 0.01)
  }

  func testGridCellColumnsDoesNotOverflowFiniteParentWidth() {
    // Container width 120, hSpacing 8 -> budget 104 across 3 columns.
    // Col 2 ideal is 24 ("End"), cols 0..1 get 40 each -> span-2 gets 40 + 8 + 40 = 88pt.
    let tree = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 6) {
          GridRow {
            Text("A")
            Text("B")
            Text("End")
          }
          GridRow {
            Text("LongSpanningDescriptionText")
              .gridCellColumns(2)
            Text("X")
          }
        }
      },
      size: Size(width: 120, height: 300)
    )

    guard let grid = findNode(in: tree, kind: .grid),
      let end = findNode(in: tree, text: "End"),
      let span = findNode(in: tree, text: "LongSpanningDescriptionText"),
      let xCell = findNode(in: tree, text: "X")
    else {
      return XCTFail("Expected constrained grid nodes")
    }

    XCTAssertLessThanOrEqual(grid.frame.width, 120.01)
    XCTAssertLessThanOrEqual(span.frame.maxX, 120.01)
    XCTAssertLessThanOrEqual(xCell.frame.maxX, 120.01)
    XCTAssertFalse(grid.hasOverflow)

    XCTAssertEqual(span.frame.width, 88, accuracy: 0.01)
    XCTAssertEqual(xCell.frame.minX, end.frame.minX, accuracy: 0.01)
    XCTAssertEqual(xCell.frame.width, 24, accuracy: 0.01)
    XCTAssertEqual(xCell.frame.minX - span.frame.maxX, 8, accuracy: 0.01)
    XCTAssertGreaterThanOrEqual(span.frame.height, 60)
  }

  func testGridDividerSpansFullWidthAndCoexistsWithGridCellColumns() {
    let tree = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 10, verticalSpacing: 6) {
          GridRow {
            Text("A")
            Text("B")
            Text("C")
          }
          Divider()
          GridRow {
            Text("Span2")
              .gridCellColumns(2)
            Text("Tail")
          }
        }
      },
      size: Size(width: 260, height: 200)
    )

    guard let grid = findNode(in: tree, kind: .grid),
      let a = findNode(in: tree, text: "A"),
      let b = findNode(in: tree, text: "B"),
      let c = findNode(in: tree, text: "C"),
      let span2 = findNode(in: tree, text: "Span2"),
      let tail = findNode(in: tree, text: "Tail"),
      let divider = allNodes(grid).first(where: { $0.props.accessibilityIdentifier == "SwiftUI.Divider" })
    else {
      return XCTFail("Expected grid, divider, and cells")
    }

    XCTAssertEqual(grid.frame.width, 260, accuracy: 0.01)
    XCTAssertEqual(divider.frame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(divider.frame.minY, 26, accuracy: 0.01)
    XCTAssertEqual(divider.frame.width, 260, accuracy: 0.01)
    XCTAssertEqual(divider.frame.height, 1, accuracy: 0.01)

    XCTAssertEqual(span2.frame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(span2.frame.minY, 33, accuracy: 0.01)
    XCTAssertEqual(span2.frame.width, a.frame.width + 10 + b.frame.width, accuracy: 0.01)
    XCTAssertEqual(tail.frame.minX, c.frame.minX, accuracy: 0.01)
    XCTAssertEqual(tail.frame.maxX, 260, accuracy: 0.01)
    XCTAssertEqual(tail.frame.minX - span2.frame.maxX, 10, accuracy: 0.01)

    // Divider directly inside a Grid nested inside an HStack must remain horizontal.
    let nestedInHStack = makeTree(
      HStack(spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 4) {
          GridRow {
            Text("Left")
            Text("Right")
          }
          Divider()
        }
      },
      size: Size(width: 240, height: 120)
    )
    guard let horizontalDivider = allNodes(nestedInHStack).first(where: {
      $0.props.accessibilityIdentifier == "SwiftUI.Divider"
    }) else {
      return XCTFail("Expected divider inside Grid in HStack")
    }
    XCTAssertEqual(horizontalDivider.frame.height, 1, accuracy: 0.01)
    XCTAssertGreaterThan(horizontalDivider.frame.width, 20)
  }

  func testGridCellUnsizedAxesWithDividerAndSpanningCells() {
    // 1. Divider with .gridCellUnsizedAxes(.horizontal) must not expand Grid to viewport width.
    let unsizedDividerTree = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 6) {
          GridRow {
            Text("AA")
            Text("BB")
            Text("CC")
          }
          Divider()
            .gridCellUnsizedAxes(.horizontal)
          GridRow {
            Text("SpanText")
              .gridCellColumns(2)
            Text("DD")
          }
        }
      },
      size: Size(width: 300, height: 200)
    )

    guard let grid = findNode(in: unsizedDividerTree, kind: .grid),
      let cc = findNode(in: unsizedDividerTree, text: "CC"),
      let spanText = findNode(in: unsizedDividerTree, text: "SpanText"),
      let dd = findNode(in: unsizedDividerTree, text: "DD"),
      let divider = allNodes(grid).first(where: { $0.props.accessibilityIdentifier == "SwiftUI.Divider" })
    else {
      return XCTFail("Expected unsized-divider grid nodes")
    }

    // Col ideals: [16, 16, 16]; SpanText (64pt) adds +12 to cols 0 and 1 -> [28, 28, 16], total = 88.
    XCTAssertEqual(grid.frame.width, 88, accuracy: 0.01)
    XCTAssertEqual(divider.frame.width, 88, accuracy: 0.01)
    XCTAssertEqual(divider.frame.height, 1, accuracy: 0.01)
    XCTAssertEqual(spanText.frame.width, 64, accuracy: 0.01)
    XCTAssertEqual(dd.frame.minX, cc.frame.minX, accuracy: 0.01)

    // 2. Spanning cell with .gridCellUnsizedAxes(.horizontal) must not widen columns,
    //    yet still receives the spanned column width during placement.
    let unsizedSpanHorizontal = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 6) {
          GridRow {
            Text("AA")
            Text("BB")
            Text("CC")
          }
          GridRow {
            Text("VeryLongUnsizedSpan")
              .gridCellColumns(2)
              .gridCellUnsizedAxes(.horizontal)
            Text("DD")
          }
        }
      },
      size: Size(width: 300, height: 300)
    )

    guard let hGrid = findNode(in: unsizedSpanHorizontal, kind: .grid),
      let hCC = findNode(in: unsizedSpanHorizontal, text: "CC"),
      let hSpan = findNode(in: unsizedSpanHorizontal, text: "VeryLongUnsizedSpan"),
      let hDD = findNode(in: unsizedSpanHorizontal, text: "DD")
    else {
      return XCTFail("Expected horizontally unsized spanning grid nodes")
    }

    // Columns stay [16, 16, 16] -> total = 16 + 8 + 16 + 8 + 16 = 64.
    XCTAssertEqual(hGrid.frame.width, 64, accuracy: 0.01)
    XCTAssertEqual(hSpan.frame.width, 40, accuracy: 0.01)
    XCTAssertEqual(hDD.frame.minX, hCC.frame.minX, accuracy: 0.01)
    XCTAssertEqual(hDD.frame.minX - hSpan.frame.maxX, 8, accuracy: 0.01)

    // 3. Spanning cell with .gridCellUnsizedAxes(.vertical) must not increase row height.
    let unsizedSpanVertical = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 6) {
          GridRow {
            Text("A")
            Text("B")
            Text("C")
          }
          GridRow {
            Color.blue
              .frame(height: 120)
              .gridCellColumns(2)
              .gridCellUnsizedAxes(.vertical)
            Text("Short")
          }
        }
      },
      size: Size(width: 200, height: 300)
    )

    guard let vGrid = findNode(in: unsizedSpanVertical, kind: .grid),
      let shortCell = findNode(in: unsizedSpanVertical, text: "Short")
    else {
      return XCTFail("Expected vertically unsized spanning grid nodes")
    }

    XCTAssertEqual(vGrid.frame.height, 46, accuracy: 0.01)
    XCTAssertEqual(shortCell.frame.minY, 26, accuracy: 0.01)
    XCTAssertEqual(shortCell.frame.height, 20, accuracy: 0.01)
    XCTAssertEqual(vGrid.children[1].children[0].frame.height, 20, accuracy: 0.01)
  }

  func testGridCellColumnsBoundaryConditionsAndProposals() {
    // 1. span <= 1 behaves identically to span == 1.
    let nonPositiveSpan = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 4) {
          GridRow {
            Text("A").gridCellColumns(0)
            Text("B").gridCellColumns(-3)
            Text("C").gridCellColumns(1)
          }
        }
      },
      size: Size(width: 200, height: 100)
    )
    guard let a = findNode(in: nonPositiveSpan, text: "A"),
      let b = findNode(in: nonPositiveSpan, text: "B"),
      let c = findNode(in: nonPositiveSpan, text: "C")
    else {
      return XCTFail("Expected non-positive span cells")
    }
    XCTAssertEqual(a.frame.minX, 0, accuracy: 0.01)
    XCTAssertEqual(b.frame.minX, 16, accuracy: 0.01)
    XCTAssertEqual(c.frame.minX, 32, accuracy: 0.01)

    // 2. span exceeding total column count clamps cleanly without phantom columns/spacing.
    let overSpan = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 4) {
          GridRow {
            Text("AA")
            Text("BB")
          }
          GridRow {
            Text("Header").gridCellColumns(5)
          }
        }
      },
      size: Size(width: 200, height: 100)
    )
    guard let overGrid = findNode(in: overSpan, kind: .grid),
      let header = findNode(in: overSpan, text: "Header"),
      let bb = findNode(in: overSpan, text: "BB")
    else {
      return XCTFail("Expected over-span grid nodes")
    }
    // Header needs 48pt across 2 columns ([16, 16] + 8 = 40 -> +4 each -> [20, 20]), total = 48.
    XCTAssertEqual(overGrid.frame.width, 48, accuracy: 0.01)
    XCTAssertEqual(header.frame.width, 48, accuracy: 0.01)
    XCTAssertEqual(bb.frame.maxX, 48, accuracy: 0.01)

    // 3. Zero, unspecified, infinite, and tight finite proposals produce finite, non-overflowing sizes.
    let probeGrid = makeElement(
      Grid(horizontalSpacing: 8, verticalSpacing: 6) {
        GridRow {
          Text("AA")
          Text("BB")
          Text("CC")
        }
        GridRow {
          Text("SpanningCellContent")
            .gridCellColumns(2)
          Text("DD")
        }
      }
    )
    let engine = LayoutEngine()
    let zeroSize = engine.sizeThatFits(probeGrid, proposal: .zero)
    XCTAssertTrue(zeroSize.width.isFinite && zeroSize.width >= 0)
    XCTAssertTrue(zeroSize.height.isFinite && zeroSize.height >= 0)

    let idealSize = engine.sizeThatFits(probeGrid, proposal: .unspecified)
    let infiniteSize = engine.sizeThatFits(probeGrid, proposal: .infinity)
    XCTAssertTrue(infiniteSize.width.isFinite && infiniteSize.height.isFinite)
    XCTAssertEqual(infiniteSize.width, idealSize.width, accuracy: 0.01)
    XCTAssertEqual(infiniteSize.height, idealSize.height, accuracy: 0.01)

    let tightSize = engine.sizeThatFits(probeGrid, proposal: ProposedViewSize(width: 90, height: nil))
    XCTAssertLessThanOrEqual(tightSize.width, 90.01)
    XCTAssertGreaterThan(tightSize.height, idealSize.height)

    // 4. Empty Grid, empty GridRow, nested Grid, and modifier order (.gridCellColumns before .padding).
    let emptySize = engine.sizeThatFits(makeElement(Grid {}), proposal: .unspecified)
    XCTAssertEqual(emptySize, .zero)

    let nestedAndEmptyRow = makeTree(
      VStack(alignment: .leading, spacing: 0) {
        Grid(horizontalSpacing: 8, verticalSpacing: 4) {
          GridRow {
            Text("L0")
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
              GridRow {
                Text("I1")
                Text("I2")
              }
              GridRow {
                Text("InnerSpanTwo").gridCellColumns(2)
              }
            }
            .gridCellColumns(2)
          }
          GridRow {}
          GridRow {
            Text("PaddedSpan")
              .gridCellColumns(2)
              .padding(4)
            Text("R2C2")
          }
        }
      },
      size: Size(width: 300, height: 300)
    )
    guard let l0 = findNode(in: nestedAndEmptyRow, text: "L0"),
      let r2c2 = findNode(in: nestedAndEmptyRow, text: "R2C2"),
      let i1 = findNode(in: nestedAndEmptyRow, text: "I1"),
      let i2 = findNode(in: nestedAndEmptyRow, text: "I2"),
      let innerSpan = findNode(in: nestedAndEmptyRow, text: "InnerSpanTwo"),
      let outerGrid = findNode(in: nestedAndEmptyRow, kind: .grid)
    else {
      return XCTFail("Expected nested grid and empty-row nodes")
    }
    let innerGrid = outerGrid.children[0].children[1]
    XCTAssertEqual(innerGrid.kind, .grid)
    XCTAssertEqual(innerSpan.frame.width, i1.frame.width + 4 + i2.frame.width, accuracy: 0.01)
    XCTAssertEqual(innerSpan.frame.width, 96, accuracy: 0.01)
    XCTAssertEqual(innerGrid.frame.minX - l0.frame.maxX, 8, accuracy: 0.01)
    XCTAssertEqual(r2c2.frame.maxX, innerGrid.frame.maxX, accuracy: 0.01)
    // PaddedSpan wrapper at row 2 cell 0 spans cols 0..1 and leaves 8pt gap before R2C2 in col 2.
    let paddedCell = outerGrid.children[2].children[0]
    XCTAssertEqual(r2c2.frame.minX - paddedCell.frame.maxX, 8, accuracy: 0.01)
  }
}
