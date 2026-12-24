import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

/// Differential oracle for `MeasuredExtentIndex` using an exact O(n) reference array.
private struct NaiveMeasuredExtentOracle {
  let count: Int
  let spacing: Double
  var measured: [Int: Double] = [:]
  var idByIndex: [Int: AnyHashable] = [:]
  var indexByID: [AnyHashable: Int] = [:]

  mutating func bind(itemID: AnyHashable, at index: Int, measuredHeight: Double?) -> Bool {
    guard index >= 0 && index < count else { return false }
    if let existing = idByIndex[index], existing != itemID { return false }
    if let existingIdx = indexByID[itemID], existingIdx != index { return false }
    idByIndex[index] = itemID
    indexByID[itemID] = index
    if let measuredHeight {
      recordMeasured(at: index, height: measuredHeight)
    }
    return true
  }

  mutating func recordMeasured(itemID: AnyHashable, height: Double) {
    guard let index = indexByID[itemID] else { return }
    recordMeasured(at: index, height: height)
  }

  mutating func recordMeasured(at index: Int, height: Double) {
    guard index >= 0 && index < count, height.isFinite, height > 0 else { return }
    if let old = measured[index], abs(old - height) <= 1e-9 { return }
    measured[index] = height
  }

  func rowHeight(at index: Int, average: Double) -> Double {
    measured[index] ?? average
  }

  func prefixAdvance(upTo end: Int, average: Double) -> Double {
    let clamped = max(0, min(end, count))
    guard clamped > 0 else { return 0 }
    var sum = 0.0
    for i in 0..<clamped {
      sum += rowHeight(at: i, average: average) + spacing
    }
    return sum
  }

  func rangeExtent(_ range: Range<Int>, average: Double) -> Double {
    let lower = max(0, min(range.lowerBound, count))
    let upper = max(lower, min(range.upperBound, count))
    guard upper > lower else { return 0 }
    var sum = 0.0
    for i in lower..<upper {
      sum += rowHeight(at: i, average: average)
      if i + 1 < upper {
        sum += spacing
      }
    }
    return sum
  }

  func firstIndex(endingAtOrAfter offset: Double, average: Double) -> Int {
    guard count > 0 else { return 0 }
    if offset <= 0 { return 0 }
    var cursor = 0.0
    for i in 0..<count {
      let end = cursor + rowHeight(at: i, average: average)
      if end >= offset - 1e-9 {
        return i
      }
      cursor = end + spacing
    }
    return count
  }

  func upperBoundIndex(startingAtOrBefore maxOffset: Double, average: Double) -> Int {
    guard count > 0 else { return 0 }
    if maxOffset < 0 { return 0 }
    var cursor = 0.0
    for i in 0..<count {
      if cursor > maxOffset + 1e-9 {
        return i
      }
      cursor += rowHeight(at: i, average: average) + spacing
    }
    return count
  }
}

final class FenwickPropertyTests: XCTestCase {
  func testFenwickTreeDifferentialOracle() {
    runProperty(name: "fenwick-tree-oracle", iterations: 60) { rng, _, hint in
      let n = rng.nextInt(in: 0...100)
      var oracle: [Double]
      var fenwick: FenwickTree
      if rng.nextBool() {
        let initial = rng.nextBool() ? 0.0 : Double(rng.nextInt(in: 1...50))
        oracle = Array(repeating: initial, count: n)
        fenwick = FenwickTree(count: n, initialValue: initial)
      } else {
        oracle = (0..<n).map { _ in Double(rng.nextInt(in: 1...80)) }
        fenwick = FenwickTree(values: oracle)
      }

      XCTAssertEqual(fenwick.count, n, "Count mismatch \(hint)")

      for step in 0..<200 {
        let op = rng.nextInt(in: 0...6)
        switch op {
        case 0: // add
          let idx = rng.nextInt(in: -2...(n + 1))
          let delta = Double(rng.nextInt(in: 1...25))
          fenwick.add(delta, at: idx)
          if idx >= 0 && idx < n {
            oracle[idx] += delta
          }
        case 1: // set
          let idx = rng.nextInt(in: -1...n)
          let val = Double(rng.nextInt(in: 1...90))
          fenwick.set(val, at: idx)
          if idx >= 0 && idx < n {
            oracle[idx] = val
          }
        case 2: // value(at:)
          let idx = rng.nextInt(in: -2...(n + 1))
          let expected = (idx >= 0 && idx < n) ? oracle[idx] : 0.0
          XCTAssertEqual(fenwick.value(at: idx), expected, accuracy: 1e-9, "value(at:\(idx)) step=\(step) \(hint)")
        case 3: // prefixSum
          let end = rng.nextInt(in: -2...(n + 2))
          let clamped = max(0, min(end, n))
          let expected = oracle.prefix(clamped).reduce(0.0, +)
          XCTAssertEqual(fenwick.prefixSum(upTo: end), expected, accuracy: 1e-7, "prefixSum(\(end)) step=\(step) \(hint)")
        case 4: // rangeSum
          let lo = rng.nextInt(in: 0...max(0, n))
          let hi = rng.nextInt(in: lo...max(lo, n))
          let expected = oracle[lo..<hi].reduce(0.0, +)
          XCTAssertEqual(fenwick.rangeSum(lo..<hi), expected, accuracy: 1e-7, "rangeSum(\(lo)..<\(hi)) step=\(step) \(hint)")
        case 5: // total
          let expected = oracle.reduce(0.0, +)
          XCTAssertEqual(fenwick.total(), expected, accuracy: 1e-7, "total() step=\(step) \(hint)")
        default: // index(atOffset:)
          let total = oracle.reduce(0.0, +)
          let offset: Double
          switch rng.nextInt(in: 0...3) {
          case 0: offset = -5.0
          case 1: offset = 0.0
          case 2: offset = total + 10.0
          default: offset = rng.nextDouble(in: 0...max(1.0, total))
          }
          let actualIdx = fenwick.index(atOffset: offset)
          if n == 0 {
            XCTAssertEqual(actualIdx, 0, "Empty index(atOffset:) step=\(step) \(hint)")
          } else {
            XCTAssertTrue((0..<n).contains(actualIdx), "Out-of-bounds index \(actualIdx) step=\(step) \(hint)")
            let prefixAtActual = oracle.prefix(actualIdx).reduce(0.0, +)
            if offset > 0 {
              XCTAssertLessThanOrEqual(prefixAtActual, offset + 1e-7, "Prefix exceeds offset at \(actualIdx) step=\(step) \(hint)")
              if actualIdx + 1 < n {
                let prefixNext = prefixAtActual + oracle[actualIdx]
                XCTAssertGreaterThanOrEqual(prefixNext + 1e-7, offset, "Index stopped too early at \(actualIdx) step=\(step) \(hint)")
              }
            } else {
              XCTAssertEqual(actualIdx, 0, "Non-positive offset should return 0 step=\(step) \(hint)")
            }
          }
        }
      }
    }
  }

  func testMeasuredExtentIndexDifferentialOracle() {
    runProperty(name: "measured-extent-index-oracle", iterations: 60) { rng, _, hint in
      let count = rng.nextInt(in: 0...120)
      let spacing = rng.nextBool(probability: 0.25) ? 0.0 : Double(rng.nextInt(in: 1...12))
      var sut = MeasuredExtentIndex(
        count: count,
        spacing: spacing,
        firstID: AnyHashable(0),
        midID: AnyHashable(count / 2),
        lastID: AnyHashable(max(0, count - 1))
      )
      var oracle = NaiveMeasuredExtentOracle(count: count, spacing: spacing)

      for step in 0..<200 {
        let average = Double(rng.nextInt(in: 10...50))
        let op = rng.nextInt(in: 0...7)
        switch op {
        case 0: // bind (valid, collision, or out-of-bounds)
          let idx = rng.nextInt(in: -2...(count + 1))
          let itemID = AnyHashable(rng.nextInt(in: 0...max(1, count + 5)))
          let height: Double? = rng.nextBool() ? Double(rng.nextInt(in: 12...90)) : nil
          let sutOK = sut.bind(itemID: itemID, at: idx, measuredHeight: height)
          let oracleOK = oracle.bind(itemID: itemID, at: idx, measuredHeight: height)
          XCTAssertEqual(sutOK, oracleOK, "bind(\(itemID), at:\(idx)) mismatch step=\(step) \(hint)")
          if idx >= 0 && idx < count {
            XCTAssertEqual(sut.itemID(at: idx), oracle.idByIndex[idx], "itemID mismatch step=\(step) \(hint)")
          }
          XCTAssertEqual(sut.index(for: itemID), oracle.indexByID[itemID], "index(for:) mismatch step=\(step) \(hint)")

        case 1: // recordMeasured(at:) with valid or adversarial heights (NaN, <=0, inf)
          let idx = rng.nextInt(in: -2...(count + 1))
          let h: Double
          switch rng.nextInt(in: 0...5) {
          case 0: h = .nan
          case 1: h = .infinity
          case 2: h = 0.0
          case 3: h = -12.5
          default: h = Double(rng.nextInt(in: 8...120))
          }
          sut.recordMeasured(at: idx, height: h)
          oracle.recordMeasured(at: idx, height: h)

        case 2: // recordMeasured(itemID:)
          let itemID = AnyHashable(rng.nextInt(in: 0...max(1, count + 5)))
          let h = rng.nextBool(probability: 0.8) ? Double(rng.nextInt(in: 10...100)) : .nan
          sut.recordMeasured(itemID: itemID, height: h)
          oracle.recordMeasured(itemID: itemID, height: h)

        case 3: // prefixAdvance
          let end = rng.nextInt(in: -2...(count + 2))
          XCTAssertEqual(
            sut.prefixAdvance(upTo: end, average: average),
            oracle.prefixAdvance(upTo: end, average: average),
            accuracy: 1e-6,
            "prefixAdvance(\(end)) step=\(step) \(hint)"
          )

        case 4: // rangeExtent
          let lo = rng.nextInt(in: 0...max(0, count))
          let hi = rng.nextInt(in: lo...max(lo, count))
          XCTAssertEqual(
            sut.rangeExtent(lo..<hi, average: average),
            oracle.rangeExtent(lo..<hi, average: average),
            accuracy: 1e-6,
            "rangeExtent(\(lo)..<\(hi)) step=\(step) \(hint)"
          )

        case 5: // firstIndex(endingAtOrAfter:)
          let total = oracle.prefixAdvance(upTo: count, average: average)
          let offset: Double
          switch rng.nextInt(in: 0...5) {
          case 0: offset = -10.0
          case 1: offset = 0.0
          case 2: offset = total + 50.0
          case 3 where count > 0:
            // Exact boundary: end of a random row or mid-gap after it
            let row = rng.nextInt(in: 0..<count)
            let rowStart = oracle.prefixAdvance(upTo: row, average: average)
            let rowEnd = rowStart + oracle.rowHeight(at: row, average: average)
            offset = rng.nextBool() ? rowEnd : (rowEnd + spacing * 0.5)
          default:
            offset = rng.nextDouble(in: 0...max(1.0, total))
          }
          // Avoid ultra-tight floating boundary ambiguity by testing exact integer sums or clear deltas.
          let sutRes = sut.firstIndex(endingAtOrAfter: offset, average: average)
          let oracleRes = oracle.firstIndex(endingAtOrAfter: offset, average: average)
          XCTAssertEqual(sutRes, oracleRes, "firstIndex(offset:\(offset), avg:\(average)) step=\(step) \(hint)")

        default: // upperBoundIndex(startingAtOrBefore:)
          let total = oracle.prefixAdvance(upTo: count, average: average)
          let maxOffset: Double
          switch rng.nextInt(in: 0...4) {
          case 0: maxOffset = -5.0
          case 1: maxOffset = 0.0
          case 2: maxOffset = total + 50.0
          case 3 where count > 0:
            let row = rng.nextInt(in: 0..<count)
            maxOffset = oracle.prefixAdvance(upTo: row, average: average)
          default:
            maxOffset = rng.nextDouble(in: 0...max(1.0, total))
          }
          let sutRes = sut.upperBoundIndex(startingAtOrBefore: maxOffset, average: average)
          let oracleRes = oracle.upperBoundIndex(startingAtOrBefore: maxOffset, average: average)
          XCTAssertEqual(sutRes, oracleRes, "upperBoundIndex(maxOffset:\(maxOffset), avg:\(average)) step=\(step) \(hint)")
        }
      }
    }
  }

  func testMeasuredExtentIndexRebindCollisionAndNaNIgnore() {
    var index = MeasuredExtentIndex(
      count: 10,
      spacing: 4,
      firstID: AnyHashable("r0"),
      midID: AnyHashable("r5"),
      lastID: AnyHashable("r9")
    )
    XCTAssertTrue(index.bind(itemID: AnyHashable("r2"), at: 2, measuredHeight: 40))
    // Re-binding same pair is idempotent.
    XCTAssertTrue(index.bind(itemID: AnyHashable("r2"), at: 2, measuredHeight: 44))
    // Different ID at same index fails.
    XCTAssertFalse(index.bind(itemID: AnyHashable("rX"), at: 2, measuredHeight: 99))
    // Same ID at different index fails.
    XCTAssertFalse(index.bind(itemID: AnyHashable("r2"), at: 3, measuredHeight: 99))
    XCTAssertEqual(index.itemID(at: 2), AnyHashable("r2"))
    XCTAssertEqual(index.index(for: AnyHashable("r2")), 2)

    // Invalid heights do not corrupt prefix sums.
    let before = index.prefixAdvance(upTo: 10, average: 30)
    index.recordMeasured(at: 2, height: .nan)
    index.recordMeasured(at: 2, height: .infinity)
    index.recordMeasured(at: 2, height: 0)
    index.recordMeasured(at: 2, height: -20)
    XCTAssertEqual(index.prefixAdvance(upTo: 10, average: 30), before, accuracy: 1e-9)
  }
}
