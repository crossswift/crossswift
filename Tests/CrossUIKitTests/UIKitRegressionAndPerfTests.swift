@testable import CrossAppKit
@testable import CrossUIKit
import Foundation
import XCTest

private final class ReusableTrackingCell: UITableViewCell {
  var prepareForReuseCount = 0
  let token = UUID()

  override func prepareForReuse() {
    super.prepareForReuse()
    prepareForReuseCount += 1
  }
}

@MainActor
private final class RecyclingTableDataSource: NSObject, UITableViewDataSource {
  var rowCount: Int
  var createdTokens: Set<UUID> = []
  var reusedTokens: Set<UUID> = []

  init(rowCount: Int) {
    self.rowCount = rowCount
  }

  func numberOfSections(in tableView: UITableView) -> Int { 1 }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    rowCount
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! ReusableTrackingCell
    if createdTokens.contains(cell.token) {
      reusedTokens.insert(cell.token)
    } else {
      createdTokens.insert(cell.token)
    }
    return cell
  }
}

final class UIKitRegressionAndPerfTests: XCTestCase {
  @MainActor
  func testUITableViewCellRecyclingPoolAndPrepareForReuse() async {
    let table = UITableView(frame: CGRect(x: 0, y: 0, width: 320, height: 480), style: .plain)
    table.register(ReusableTrackingCell.self, forCellReuseIdentifier: "row")
    let ds = RecyclingTableDataSource(rowCount: 20)
    table.dataSource = ds

    // First reload allocates 20 fresh cells.
    table.reloadData()
    XCTAssertEqual(ds.createdTokens.count, 20)
    XCTAssertTrue(ds.reusedTokens.isEmpty)

    // Second reload must recycle the 20 previously mounted cells without allocating new ones!
    table.reloadData()
    XCTAssertEqual(ds.createdTokens.count, 20, "UITableView failed to recycle cells on reloadData()")
    XCTAssertEqual(ds.reusedTokens.count, 20, "Expected all 20 cells to come from the reuse pool")

    for row in 0..<20 {
      let cell = table.cellForRow(at: IndexPath(row: row, section: 0)) as? ReusableTrackingCell
      XCTAssertNotNil(cell)
      XCTAssertGreaterThanOrEqual(cell?.prepareForReuseCount ?? 0, 1, "Recycled cell must receive prepareForReuse()")
    }

    // Shrink and re-grow: pool cap and reuse stay healthy.
    ds.rowCount = 5
    table.reloadData()
    XCTAssertEqual(table.subviews.count, 5)
    ds.rowCount = 15
    table.reloadData()
    XCTAssertEqual(ds.createdTokens.count, 20, "Cells should still be recycled from pool after shrinking")
  }

  func testNSDiffableDataSourceSnapshotDeduplicationAndScale() {
    var snapshot = CrossUIKit.NSDiffableDataSourceSnapshot<String, Int>()
    snapshot.appendSections(["main", "secondary", "main"])
    XCTAssertEqual(snapshot.sectionIdentifiers, ["main", "secondary"])

    // Append 5,000 items with overlapping duplicates — O(N) Set dedup must stay fast and exact.
    let firstBatch = Array(0..<5_000)
    let dupBatch = Array(2_500..<7_500)
    let start = Date()
    snapshot.appendItems(firstBatch, toSection: "main")
    snapshot.appendItems(dupBatch, toSection: "main")
    let elapsed = Date().timeIntervalSince(start)

    XCTAssertEqual(snapshot.numberOfItems(inSection: "main"), 7_500)
    XCTAssertEqual(snapshot.itemIdentifiers(inSection: "main"), Array(0..<7_500))
    XCTAssertLessThan(elapsed, 2.0, "NSDiffableDataSourceSnapshot.appendItems regressed to quadratic time (\(elapsed)s)")
  }

  @MainActor
  func testUIViewLayoutIfNeededGatingAndHitTestAccuracy() async {
    let root = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
    let childA = UIView(frame: CGRect(x: 10, y: 20, width: 80, height: 40))
    let childB = UIView(frame: CGRect(x: 120, y: 80, width: 100, height: 60))
    let nested = UIView(frame: CGRect(x: 15, y: 10, width: 30, height: 20))
    childB.addSubview(nested)
    root.addSubview(childA)
    root.addSubview(childB)

    // Activate constraints and verify layout runs cleanly.
    childA.translatesAutoresizingMaskIntoConstraints = false
    let cWidth = childA.widthAnchor.constraint(equalToConstant: 90)
    let cHeight = childA.heightAnchor.constraint(equalToConstant: 44)
    NSLayoutConstraint.activate([cWidth, cHeight])
    root.setNeedsLayout()
    root.layoutIfNeeded()
    XCTAssertEqual(childA.frame.width, 90, accuracy: 0.5)
    XCTAssertEqual(childA.frame.height, 44, accuracy: 0.5)

    // Verify local-coordinate hitTest hits nested view, childA, and root accurately.
    let hitNested = root.hitTest(CGPoint(x: 120 + 15 + 10, y: 80 + 10 + 10), with: nil)
    XCTAssertTrue(hitNested === nested, "hitTest failed to reach nested subview")

    let hitChildB = root.hitTest(CGPoint(x: 120 + 80, y: 80 + 50), with: nil)
    XCTAssertTrue(hitChildB === childB, "hitTest failed on sibling container")

    let hitOutside = root.hitTest(CGPoint(x: 350, y: 250), with: nil)
    XCTAssertNil(hitOutside, "hitTest should return nil outside root bounds")

    NSLayoutConstraint.deactivate([cWidth, cHeight])
  }
}
