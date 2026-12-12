import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

func requirePerformanceRun() throws {
  try XCTSkipUnless(ProcessInfo.processInfo.environment["CROSSSWIFT_PERF"] == "1",
    "Run scripts/performance.py for the extended Release suite")
}

func reportPerformance(_ name: String, samples: [Double], counters: [String: Int] = [:]) {
  XCTAssertFalse(samples.isEmpty)
  let stat = PerfStat.from(samples)
  let result: [String: Any] = [
    "scenario": name, "samples": stat.count, "mean": stat.mean, "p50": stat.p50,
    "p95": stat.p95, "p99": stat.p99,
    "max": stat.max, "counters": counters,
    "over8ms33": samples.filter { $0 > 8.33 }.count,
    "over16ms67": samples.filter { $0 > 16.67 }.count,
  ]
  do {
    let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
    if let directory = ProcessInfo.processInfo.environment["CROSSSWIFT_RESULT_DIR"] {
      let file = URL(fileURLWithPath: directory).appendingPathComponent(UUID().uuidString + ".json")
      try data.write(to: file, options: .atomic)
    } else {
      print("[BENCH] " + String(decoding: data, as: UTF8.self))
    }
  } catch {
    XCTFail("Cannot encode \(name): \(error)")
  }
}

#if os(macOS)
import Darwin

/// Whole XCTest process snapshots. Collect outside the timed region. Live
/// malloc blocks are net occupancy, not the number of malloc calls.
struct BenchmarkResources {
  private var usage = rusage_info_v2()
  private var heap = malloc_statistics_t()
  private var peak = rusage()
  private var cpu = clock_t()

  init() {
    var info = rusage_info_v2()
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0)
      }
    }
    XCTAssertEqual(result, 0)
    usage = info
    malloc_zone_statistics(nil, &heap)
    let status = getrusage(RUSAGE_SELF, &peak)
    XCTAssertEqual(status, 0)
    cpu = clock()
  }

  func changes() -> [String: Int] {
    let end = BenchmarkResources()
    return [
      "cpuUs": Int(Double(end.cpu - cpu) * 1e6 / Double(CLOCKS_PER_SEC)),
      "rssBytes": Int(end.usage.ri_resident_size),
      "rssDelta": Int(end.usage.ri_resident_size) - Int(usage.ri_resident_size),
      "peakRssBytes": end.peak.ru_maxrss,
      "heapBlocksDelta": Int(end.heap.blocks_in_use) - Int(heap.blocks_in_use),
      "heapBytesDelta": Int(end.heap.size_in_use) - Int(heap.size_in_use),
      "interruptWakeups": Int(end.usage.ri_interrupt_wkups - usage.ri_interrupt_wkups),
      "packageWakeups": Int(end.usage.ri_pkg_idle_wkups - usage.ri_pkg_idle_wkups),
    ]
  }
}
#else
struct BenchmarkResources {
  func changes() -> [String: Int] { [:] }
}
#endif
