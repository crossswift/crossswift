/// Binary Indexed Tree (Fenwick tree) storing `Double` prefix sums for
/// `O(log n)` point updates, prefix queries, and offset-to-index searches.
public struct FenwickTree: Sendable {
  private var tree: [Double]
  private var values: [Double]

  public init(count: Int, initialValue: Double = 0) {
    let n = max(0, count)
    self.values = Array(repeating: initialValue, count: n)
    self.tree = Array(repeating: 0, count: n + 1)
    if initialValue != 0 && n > 0 {
      for i in 1...n {
        tree[i] += initialValue
        let parent = i + (i & -i)
        if parent <= n {
          tree[parent] += tree[i]
        }
      }
    }
  }

  public init(values: [Double]) {
    let n = values.count
    self.values = values
    self.tree = Array(repeating: 0, count: n + 1)
    if n > 0 {
      for i in 1...n {
        tree[i] += values[i - 1]
        let parent = i + (i & -i)
        if parent <= n {
          tree[parent] += tree[i]
        }
      }
    }
  }

  public var count: Int { values.count }

  public func value(at index: Int) -> Double {
    guard index >= 0 && index < values.count else { return 0 }
    return values[index]
  }

  public mutating func add(_ delta: Double, at index: Int) {
    guard index >= 0 && index < values.count, delta != 0 else { return }
    values[index] += delta
    var i = index + 1
    let n = values.count
    while i <= n {
      tree[i] += delta
      i += i & -i
    }
  }

  public mutating func set(_ value: Double, at index: Int) {
    guard index >= 0 && index < values.count else { return }
    let delta = value - values[index]
    if delta != 0 {
      add(delta, at: index)
    }
  }

  /// Sum of elements in `0..<end`.
  public func prefixSum(upTo end: Int) -> Double {
    var i = max(0, min(end, values.count))
    var sum = 0.0
    while i > 0 {
      sum += tree[i]
      i &= i - 1
    }
    return sum
  }

  /// Sum of elements in `range`.
  public func rangeSum(_ range: Range<Int>) -> Double {
    guard range.lowerBound < range.upperBound else { return 0 }
    return prefixSum(upTo: range.upperBound) - prefixSum(upTo: range.lowerBound)
  }

  /// Sum of all elements.
  public func total() -> Double {
    prefixSum(upTo: values.count)
  }

  /// Largest index `i` whose `prefixSum(upTo: i) <= offset`, clamped to
  /// `0..<count` (or `0` when empty).
  public func index(atOffset offset: Double) -> Int {
    let n = values.count
    guard n > 0 else { return 0 }
    if offset <= 0 { return 0 }
    var pos = 0
    var rest = offset
    var step = 1
    while (step << 1) <= n { step <<= 1 }
    while step > 0 {
      let next = pos + step
      if next <= n && tree[next] <= rest {
        pos = next
        rest -= tree[next]
      }
      step >>= 1
    }
    return min(pos, n - 1)
  }
}

/// Prefix-sum index for lazily measured variable-height lists where unmeasured
/// rows use a dynamic `average` extent.
///
/// Storing `(measuredSum, measuredCount)` in parallel Fenwick trees lets
/// `average` change in `O(1)` without rebuilding the tree while preserving
/// `O(log n)` prefix queries and binary-lifting viewport lookups.
struct MeasuredExtentIndex {
  private(set) var count: Int
  private(set) var spacing: Double
  private(set) var firstID: AnyHashable
  private(set) var midID: AnyHashable
  private(set) var lastID: AnyHashable
  /// Untouched Fenwick blocks are all zero. Materialize only paths that
  /// contain measurements, with both aggregates under a single lookup.
  private struct Block {
    var sum = 0.0
    var measured = 0

    mutating func add(sum: Double, count: Int) {
      self.sum += sum
      measured += count
    }
  }
  private var blocks: [Int: Block] = [:]
  private var measuredValues: [Int: Double] = [:]
  private var indexByID: [AnyHashable: Int] = [:]
  private var idByIndex: [Int: AnyHashable] = [:]

  init(
    count: Int,
    spacing: Double,
    firstID: AnyHashable,
    midID: AnyHashable,
    lastID: AnyHashable
  ) {
    let n = max(0, count)
    self.count = n
    self.spacing = spacing
    self.firstID = firstID
    self.midID = midID
    self.lastID = lastID
  }

  func matchesSignature(
    count: Int,
    spacing: Double,
    firstID: AnyHashable,
    midID: AnyHashable,
    lastID: AnyHashable
  ) -> Bool {
    self.count == count
      && self.spacing == spacing
      && self.firstID == firstID
      && self.midID == midID
      && self.lastID == lastID
  }

  func itemID(at index: Int) -> AnyHashable? { idByIndex[index] }

  func index(for itemID: AnyHashable) -> Int? {
    indexByID[itemID]
  }

  func measuredValue(at index: Int) -> Double? {
    measuredValues[index]
  }

  /// Rebuilds the index for a resized list while preserving previously measured
  /// extents whose indices remain `< newCount`.
  mutating func resize(
    count newCount: Int,
    spacing newSpacing: Double,
    firstID: AnyHashable,
    midID: AnyHashable,
    lastID: AnyHashable
  ) {
    let oldMeasured = measuredValues
    let n = max(0, newCount)
    self.count = n
    self.spacing = newSpacing
    self.firstID = firstID
    self.midID = midID
    self.lastID = lastID
    blocks.removeAll(keepingCapacity: true)
    measuredValues.removeAll(keepingCapacity: true)
    indexByID.removeAll(keepingCapacity: true)
    idByIndex.removeAll(keepingCapacity: true)
    for (idx, value) in oldMeasured where idx < n {
      recordMeasured(at: idx, height: value)
    }
  }

  /// Associates `itemID` with `index`. Returns `false` if a different item was
  /// previously recorded at `index`, signalling a structural change in the list.
  @discardableResult
  mutating func bind(itemID: AnyHashable, at index: Int, measuredHeight: Double?) -> Bool {
    guard index >= 0 && index < count else { return false }
    if let existing = idByIndex[index], existing != itemID {
      return false
    }
    if let existingIndex = indexByID[itemID], existingIndex != index {
      return false
    }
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
    let oldValue = measuredValues[index]
    let deltaSum: Double
    let deltaCount: Int
    if let oldValue {
      if abs(oldValue - height) <= 1e-9 { return }
      deltaSum = height - oldValue
      deltaCount = 0
    } else {
      deltaSum = height
      deltaCount = 1
    }
    measuredValues[index] = height
    var i = index + 1
    while i <= count {
      blocks[i, default: Block()].add(sum: deltaSum, count: deltaCount)
      let step = i & -i
      if step > count - i { break }
      i += step
    }
  }

  /// Sum of row advances (`height + spacing`) for rows `0..<end`.
  func prefixAdvance(upTo end: Int, average: Double) -> Double {
    let clamped = max(0, min(end, count))
    guard clamped > 0 else { return 0 }
    var i = clamped
    var sum = 0.0
    var measured = 0
    while i > 0 {
      if let block = blocks[i] {
        sum += block.sum
        measured += block.measured
      }
      i &= i - 1
    }
    let unmeasured = clamped - measured
    return sum + Double(unmeasured) * average + Double(clamped) * spacing
  }

  /// Sum of row heights plus internal gaps for `range` (`count - 1` spacings).
  func rangeExtent(_ range: Range<Int>, average: Double) -> Double {
    let lower = max(0, min(range.lowerBound, count))
    let upper = max(lower, min(range.upperBound, count))
    let n = upper - lower
    guard n > 0 else { return 0 }
    let advances = prefixAdvance(upTo: upper, average: average) - prefixAdvance(upTo: lower, average: average)
    return max(0, advances - spacing)
  }

  /// Smallest index `i` whose row's end (`prefixAdvance(i + 1) - spacing`) is
  /// `>= offset`, or `count` if all rows end before `offset`.
  func firstIndex(endingAtOrAfter offset: Double, average: Double) -> Int {
    guard count > 0 else { return 0 }
    if offset <= 0 { return 0 }
    // An exact boundary belongs to the previous row when spacing is zero.
    var pos = 0
    var rest = offset
    var step = 1 << (Int.bitWidth - 1 - count.leadingZeroBitCount)
    while step > 0 {
      let next = pos + step
      if next <= count {
        let block = blocks[next] ?? Block()
        let blockAdvance =
          block.sum
          + Double(step - block.measured) * average
          + Double(step) * spacing
        if blockAdvance < rest {
          pos = next
          rest -= blockAdvance
        }
      }
      step >>= 1
    }
    if pos >= count { return count }
    // Check whether row `pos` itself ends before `offset` (only in the trailing spacing gap).
    let rowHeight = measuredValues[pos] ?? average
    if rowHeight < rest {
      return min(count, pos + 1)
    }
    return pos
  }

  /// First index `i` whose row start (`prefixAdvance(i)`) is strictly greater
  /// than `maxOffset`, i.e., exclusive upper bound of rows with `start <= maxOffset`.
  func upperBoundIndex(startingAtOrBefore maxOffset: Double, average: Double) -> Int {
    guard count > 0 else { return 0 }
    if maxOffset < 0 { return 0 }
    var pos = 0
    var rest = maxOffset
    var step = 1 << (Int.bitWidth - 1 - count.leadingZeroBitCount)
    while step > 0 {
      let next = pos + step
      if next <= count {
        let block = blocks[next] ?? Block()
        let blockAdvance =
          block.sum
          + Double(step - block.measured) * average
          + Double(step) * spacing
        if blockAdvance <= rest {
          pos = next
          rest -= blockAdvance
        }
      }
      step >>= 1
    }
    return min(count, pos + 1)
  }
}
