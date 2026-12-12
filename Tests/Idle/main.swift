// Standalone macOS idle control. XCTest has its own wakeups.
// swiftc -O -I .build/release .build/release/CrossSwiftUIRuntime.o Tests/Idle/main.swift -o .build/idle
import CrossSwiftUIRuntime
import Darwin
import Foundation

struct Page: View {
  @State var number = 0
  var body: some View { Button("Count \(number)") { number += 1 } }
}

func usage() -> rusage_info_v2 {
  var info = rusage_info_v2()
  let status = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
      proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0)
    }
  }
  precondition(status == 0)
  return info
}

@MainActor
func observe(_ roots: Int) async throws {
  let monitor = PerfMonitor()
  let renderers = (0..<roots).map { _ in
    Renderer(backend: FakeBackend(), root: AnyView(Page()), size: Size(width: 320, height: 160))
  }
  defer { renderers.forEach { $0.unmount() } }
  for renderer in renderers {
    renderer.mount()
    renderer.perfMonitor = monitor
  }
  try await Task.sleep(nanoseconds: 500_000_000)
  let before = usage()
  let cpu = clock()
  let start = DispatchTime.now().uptimeNanoseconds
  try await Task.sleep(nanoseconds: 20_000_000_000)
  let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
  let cpuSeconds = Double(clock() - cpu) / Double(CLOCKS_PER_SEC)
  let after = usage()
  let result: [String: Any] = [
    "roots": roots, "seconds": elapsed, "cpuSeconds": cpuSeconds,
    "percentOfOneCore": 100 * cpuSeconds / elapsed,
    "interruptWakeups": after.ri_interrupt_wkups - before.ri_interrupt_wkups,
    "packageWakeups": after.ri_pkg_idle_wkups - before.ri_pkg_idle_wkups,
    "rssBytes": after.ri_resident_size, "passes": monitor.snapshot().totalPasses,
  ]
  print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self))
  precondition(monitor.snapshot().totalPasses == 0)
}

try await observe(0)
try await observe(4)
