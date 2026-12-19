#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
/// Aggregated duration statistics (in milliseconds) over a bounded window of
/// render passes.
public struct PerfStat: Equatable, Sendable {
  public let mean: Double
  public let p50: Double
  public let p95: Double
  public let p99: Double
  public let max: Double
  public let count: Int

  public static let zero = PerfStat(mean: 0, p50: 0, p95: 0, p99: 0, max: 0, count: 0)

  public static func from(_ samples: [Double]) -> PerfStat {
    guard !samples.isEmpty else { return .zero }
    let sorted = samples.sorted()
    let sum = sorted.reduce(0, +)
    func percentile(_ q: Double) -> Double {
      let raw = Int((Double(sorted.count) * q).rounded(.up))
      let index = Swift.max(0, Swift.min(sorted.count - 1, raw - 1))
      return sorted[index]
    }
    return PerfStat(
      mean: sum / Double(sorted.count),
      p50: percentile(0.50),
      p95: percentile(0.95),
      p99: percentile(0.99),
      max: sorted[sorted.count - 1],
      count: sorted.count
    )
  }
}

/// Timings and counts captured from a single render pass.
public struct PerfSample: Equatable, Sendable {
  public var evaluateMs: Double
  public var normalizeMs: Double
  public var layoutMs: Double
  public var diffMs: Double
  public var backendMs: Double
  public var totalMs: Double
  public var commandCount: Int
  public var mutationCount: Int

  public init(
    evaluateMs: Double = 0,
    normalizeMs: Double = 0,
    layoutMs: Double = 0,
    diffMs: Double = 0,
    backendMs: Double = 0,
    totalMs: Double? = nil,
    commandCount: Int = 0,
    mutationCount: Int = 0
  ) {
    self.evaluateMs = evaluateMs
    self.normalizeMs = normalizeMs
    self.layoutMs = layoutMs
    self.diffMs = diffMs
    self.backendMs = backendMs
    self.totalMs = totalMs ?? (evaluateMs + normalizeMs + layoutMs + diffMs + backendMs)
    self.commandCount = commandCount
    self.mutationCount = mutationCount
  }
}

/// Snapshot of accumulated render performance metrics.
public struct PerfSnapshot: Equatable, Sendable {
  public let sampleCount: Int
  public let totalPasses: Int
  public let warmupSkipped: Int
  public let total: PerfStat
  public let evaluate: PerfStat
  public let normalize: PerfStat
  public let layout: PerfStat
  public let diff: PerfStat
  public let backend: PerfStat
  public let totalCommands: Int
  public let totalMutations: Int
}

/// Bounded ring-buffer performance collector for `Renderer` and `NativeRenderer`.
///
/// When not attached (`perfMonitor == nil`), renderers incur only a single
/// optional check per pass. Cold startup passes can be excluded via `warmup`.
public final class PerfMonitor: @unchecked Sendable {
  private let lock = NSLock()
  private let capacity: Int
  private let warmup: Int
  private var samples: [PerfSample] = []
  private var cursor = 0
  private var totalPasses = 0
  private var warmupSkipped = 0
  private var totalCommands = 0
  private var totalMutations = 0

  public init(capacity: Int = 120, warmup: Int = 4) {
    self.capacity = max(1, capacity)
    self.warmup = max(0, warmup)
    self.samples.reserveCapacity(self.capacity)
  }

  public func record(_ sample: PerfSample) {
    lock.lock()
    defer { lock.unlock() }
    totalPasses += 1
    if warmupSkipped < warmup {
      warmupSkipped += 1
      return
    }
    totalCommands += sample.commandCount
    totalMutations += sample.mutationCount
    if samples.count < capacity {
      samples.append(sample)
    } else {
      samples[cursor] = sample
      cursor = (cursor + 1) % capacity
    }
  }

  public func record(timings: [String: Double], commandCount: Int) {
    let evaluate = (timings["evaluate"] ?? 0) + (timings["animation.colors"] ?? 0)
    let normalize = (timings["normalize"] ?? 0) + (timings["environment"] ?? 0) + (timings["finalize"] ?? 0)
    let layout = (timings["layout"] ?? 0) + (timings["scroll.translate"] ?? 0)
    let diff = timings["diff"] ?? 0
    let backend = timings["backend"] ?? 0
    record(
      PerfSample(
        evaluateMs: evaluate,
        normalizeMs: normalize,
        layoutMs: layout,
        diffMs: diff,
        backendMs: backend,
        commandCount: commandCount
      )
    )
  }

  #if !os(WASI)
    public func record(nativeStats: NativeRenderStats) {
      record(
        PerfSample(
          evaluateMs: nativeStats.evaluateMs,
          normalizeMs: max(0, nativeStats.coalesceMs - nativeStats.layoutMs),
          layoutMs: nativeStats.layoutMs,
          diffMs: nativeStats.reconcileMs,
          backendMs: nativeStats.commitMs,
          mutationCount: nativeStats.mutationsCount
        )
      )
    }
  #endif

  public func reset() {
    lock.lock()
    defer { lock.unlock() }
    samples.removeAll(keepingCapacity: true)
    cursor = 0
    totalPasses = 0
    warmupSkipped = 0
    totalCommands = 0
    totalMutations = 0
  }

  public func snapshot() -> PerfSnapshot {
    lock.lock()
    let copy = samples
    let passes = totalPasses
    let skipped = warmupSkipped
    let commands = totalCommands
    let mutations = totalMutations
    lock.unlock()

    return PerfSnapshot(
      sampleCount: copy.count,
      totalPasses: passes,
      warmupSkipped: skipped,
      total: PerfStat.from(copy.map(\.totalMs)),
      evaluate: PerfStat.from(copy.map(\.evaluateMs)),
      normalize: PerfStat.from(copy.map(\.normalizeMs)),
      layout: PerfStat.from(copy.map(\.layoutMs)),
      diff: PerfStat.from(copy.map(\.diffMs)),
      backend: PerfStat.from(copy.map(\.backendMs)),
      totalCommands: commands,
      totalMutations: mutations
    )
  }
}
