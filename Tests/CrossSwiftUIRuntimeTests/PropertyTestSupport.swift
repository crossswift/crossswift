import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

/// Deterministic 64-bit SplitMix64 generator for reproducible property and fuzz tests.
struct SplitMix64: RandomNumberGenerator, Sendable {
  private var state: UInt64

  init(seed: UInt64) {
    self.state = seed
  }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  mutating func nextBool(probability: Double = 0.5) -> Bool {
    nextUnitDouble() < probability
  }

  mutating func nextUnitDouble() -> Double {
    Double(next() >> 11) * (1.0 / Double(1 << 53))
  }

  mutating func nextInt(in range: ClosedRange<Int>) -> Int {
    precondition(range.lowerBound <= range.upperBound)
    let span = UInt64(bitPattern: Int64(range.upperBound) &- Int64(range.lowerBound))
    if span == UInt64.max {
      return Int(truncatingIfNeeded: next())
    }
    let offset = next() % (span &+ 1)
    return Int(Int64(range.lowerBound) &+ Int64(bitPattern: offset))
  }

  mutating func nextInt(in range: Range<Int>) -> Int {
    precondition(range.lowerBound < range.upperBound)
    return nextInt(in: range.lowerBound...(range.upperBound - 1))
  }

  mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
    range.lowerBound + nextUnitDouble() * (range.upperBound - range.lowerBound)
  }

  mutating func nextChoice<T>(_ items: [T]) -> T {
    precondition(!items.isEmpty)
    return items[nextInt(in: 0..<items.count)]
  }

  mutating func nextShuffled<T>(_ items: [T]) -> [T] {
    var copy = items
    guard copy.count > 1 else { return copy }
    for i in stride(from: copy.count - 1, through: 1, by: -1) {
      let j = nextInt(in: 0...i)
      if i != j {
        copy.swapAt(i, j)
      }
    }
    return copy
  }

  mutating func nextBytes(count: Int) -> [UInt8] {
    guard count > 0 else { return [] }
    var out = [UInt8](repeating: 0, count: count)
    var i = 0
    while i < count {
      var word = next()
      for _ in 0..<8 where i < count {
        out[i] = UInt8(truncatingIfNeeded: word)
        word >>= 8
        i += 1
      }
    }
    return out
  }

  mutating func flipRandomBits(in input: [UInt8], flips: Int) -> [UInt8] {
    guard !input.isEmpty, flips > 0 else { return input }
    var bytes = input
    for _ in 0..<flips {
      let idx = nextInt(in: 0..<bytes.count)
      let bit = UInt8(1 << nextInt(in: 0...7))
      bytes[idx] ^= bit
    }
    return bytes
  }

  mutating func nextRect(
    xRange: ClosedRange<Double> = -200...800,
    yRange: ClosedRange<Double> = -200...600,
    widthRange: ClosedRange<Double> = 1...300,
    heightRange: ClosedRange<Double> = 1...200
  ) -> Rect {
    Rect(
      x: nextDouble(in: xRange),
      y: nextDouble(in: yRange),
      width: nextDouble(in: widthRange),
      height: nextDouble(in: heightRange)
    )
  }

  mutating func nextSize(
    widthRange: ClosedRange<Double> = 0...600,
    heightRange: ClosedRange<Double> = 0...400
  ) -> Size {
    Size(width: nextDouble(in: widthRange), height: nextDouble(in: heightRange))
  }

  mutating func nextEdge() -> Edge {
    nextChoice([.top, .bottom, .leading, .trailing])
  }

  mutating func nextASCIIString(maxLength: Int) -> String {
    let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-/. :;\"'\\$()")
    let len = nextInt(in: 0...max(0, maxLength))
    guard len > 0 else { return "" }
    var chars: [Character] = []
    chars.reserveCapacity(len)
    for _ in 0..<len {
      chars.append(nextChoice(alphabet))
    }
    return String(chars)
  }

  mutating func nextUnicodeString(maxLength: Int) -> String {
    let pool: [String] = [
      "a", "Z", "0", " ", "\t", "\n", "\r\n", "\"", "'", "\\", "/", "//", "$", "%",
      "(", ")", "{", "}", "[", "]", ";", "=", ",", ".", ":",
      "中", "文", "日", "本", "한", "국", "é", "ñ", "ü", "🚀", "🧪", "👨‍👩‍👧‍👦",
    ]
    let len = nextInt(in: 0...max(0, maxLength))
    guard len > 0 else { return "" }
    var out = ""
    out.reserveCapacity(len * 2)
    for _ in 0..<len {
      out.append(nextChoice(pool))
    }
    return out
  }
}

/// Deterministic seed configuration with `CROSSSWIFT_PROP_SEED` environment replay.
enum PropertyTestConfig {
  static let defaultBaseSeed: UInt64 = 0xC557_900D_2026_0001

  static func seed(salt: UInt64 = 0) -> UInt64 {
    let env = ProcessInfo.processInfo.environment
    let raw = env["CROSSSWIFT_PROP_SEED"] ?? env["crossswift_prop_seed"]
    let base: UInt64
    if let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
      if raw.hasPrefix("0x") || raw.hasPrefix("0X"),
        let hex = UInt64(raw.dropFirst(2), radix: 16)
      {
        base = hex
      } else if let dec = UInt64(raw) {
        base = dec
      } else {
        base = fnv1a64(raw)
      }
    } else {
      base = defaultBaseSeed
    }
    return base ^ (salt &* 0x9E37_79B9_7F4A_7C15)
  }

  static func fnv1a64(_ string: String) -> UInt64 {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in string.utf8 {
      hash ^= UInt64(byte)
      hash &*= 0x0000_0100_0000_01B3
    }
    return hash
  }

  static func replayHint(seed: UInt64, iteration: Int) -> String {
    let hex = String(seed, radix: 16, uppercase: true)
    return "[CROSSSWIFT_PROP_SEED=0x\(hex) iter=\(iteration)]"
  }
}

/// Generic shrinking / counterexample minimizer for property test failures.
enum PropertyShrinker {
  /// Shrinks an integer towards 0.
  static func shrinkInt(_ value: Int) -> [Int] {
    guard value != 0 else { return [] }
    var candidates: [Int] = [0]
    var step = value / 2
    while step != 0 {
      candidates.append(value - step)
      step /= 2
    }
    if value < 0 {
      candidates.append(-value)
    }
    return candidates
  }

  /// Shrinks an array by removing chunks, removing single elements, or shrinking elements.
  static func shrinkArray<T>(
    _ array: [T],
    shrinkElement: ((T) -> [T])? = nil
  ) -> [[T]] {
    guard !array.isEmpty else { return [] }
    var out: [[T]] = [[]]
    if array.count > 1 {
      let mid = array.count / 2
      out.append(Array(array[..<mid]))
      out.append(Array(array[mid...]))
    }
    for i in array.indices {
      var reduced = array
      reduced.remove(at: i)
      out.append(reduced)
    }
    if let shrinkElement {
      for i in array.indices {
        for smaller in shrinkElement(array[i]) {
          var replaced = array
          replaced[i] = smaller
          out.append(replaced)
        }
      }
    }
    return out
  }

  /// Greedily minimizes a failing input `initial` while `stillFails` returns `true`.
  static func minimize<T>(
    initial: T,
    maxSteps: Int = 64,
    candidates: (T) -> [T],
    stillFails: (T) -> Bool
  ) -> T {
    var best = initial
    var steps = 0
    while steps < maxSteps {
      var improved = false
      for candidate in candidates(best) {
        steps += 1
        if stillFails(candidate) {
          best = candidate
          improved = true
          break
        }
        if steps >= maxSteps { break }
      }
      if !improved { break }
    }
    return best
  }
}

/// Runs `iterations` deterministic trials with a fresh per-trial SplitMix64 seed.
func runProperty(
  name: String,
  iterations: Int = 60,
  salt: UInt64 = 0,
  file: StaticString = #filePath,
  line: UInt = #line,
  _ body: (inout SplitMix64, Int, String) throws -> Void
) rethrows {
  let rootSeed = PropertyTestConfig.seed(salt: salt ^ PropertyTestConfig.fnv1a64(name))
  var master = SplitMix64(seed: rootSeed)
  for iter in 0..<iterations {
    let iterSeed = master.next()
    var rng = SplitMix64(seed: iterSeed)
    let hint = PropertyTestConfig.replayHint(seed: rootSeed, iteration: iter)
    try body(&rng, iter, hint)
  }
}

/// Async `@MainActor` property runner for SwiftUI runtime / renderer property tests.
@MainActor
func runMainActorProperty(
  name: String,
  iterations: Int = 40,
  salt: UInt64 = 0,
  file: StaticString = #filePath,
  line: UInt = #line,
  _ body: @MainActor (inout SplitMix64, Int, String) async throws -> Void
) async rethrows {
  let rootSeed = PropertyTestConfig.seed(salt: salt ^ PropertyTestConfig.fnv1a64(name))
  var master = SplitMix64(seed: rootSeed)
  for iter in 0..<iterations {
    let iterSeed = master.next()
    var rng = SplitMix64(seed: iterSeed)
    let hint = PropertyTestConfig.replayHint(seed: rootSeed, iteration: iter)
    try await body(&rng, iter, hint)
  }
}
