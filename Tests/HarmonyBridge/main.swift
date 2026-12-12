// Runs the actual Swift snapshot builder, JSON encoder and C-string callback.
// Does not invoke ArkUI. Build with scripts/profile-harmony.sh on macOS.
import CrossSwiftUIRuntime
import Foundation

@_cdecl("harmony_measure_text")
func unusedTextMeasure(_ a: UnsafePointer<CChar>, _ b: UnsafePointer<CChar>,
  _ c: Double, _ d: Int32, _ e: UnsafeMutablePointer<Double>, _ f: UnsafeMutablePointer<Double>) -> Bool {
  fatalError("This benchmark supplies pre-laid-out trees")
}

final class Sink {
  var calls = 0
  var bytes = 0
  var check = true
}

struct Page: View {
  @State var active = false
  var body: some View {
    VStack {
      Button("Change") { active.toggle() }
      Text(active ? "Value A" : "Value B").frame(width: 120, height: 24)
      ForEach(0..<1000, id: \.self) { i in Text("Item \(i)") }
    }
  }
}

func button(in element: Element) -> NodeID? {
  if element.kind == .button { return element.id }
  for child in element.children {
    if let result = button(in: child) { return result }
  }
  return nil
}

let renderer = Renderer(backend: FakeBackend(), root: AnyView(Page()), size: Size(width: 400, height: 700))
renderer.mount()
let first = renderer.tree!
renderer.performTap(button(in: first)!)
let second = renderer.tree!
let sink = Sink()
let host = HarmonyBackend(context: Unmanaged.passUnretained(sink).toOpaque(), update: { opaque, data in
  let sink = Unmanaged<Sink>.fromOpaque(opaque).takeUnretainedValue()
  let bytes = strlen(data)
  if sink.check {
    let json = try! JSONSerialization.jsonObject(with: Data(bytes: data, count: bytes)) as! [String: Any]
    let changes = json["upserts"] as! [[String: Any]]
    if sink.calls == 0 {
      precondition(json["mode"] as? String == "full" && changes.count >= 1000)
    } else {
      precondition(json["mode"] as? String == "delta" && changes.count == 1)
      precondition(changes[0]["text"] as? String == (sink.calls % 2 == 1 ? "Value A" : "Value B"))
    }
  }
  sink.calls += 1
  sink.bytes += bytes
}, pixelsPerPoint: 1)
host.didRender(first)
let fullBytes = sink.bytes
host.didRender(first)
precondition(sink.calls == 1)
for _ in 0..<10 { host.didRender(second); host.didRender(first) }
precondition(sink.calls == 21)
sink.check = false
let startBytes = sink.bytes
var samples = [Double]()
for i in 0..<200 {
  let begin = DispatchTime.now().uptimeNanoseconds
  host.didRender(i.isMultiple(of: 2) ? second : first)
  samples.append(Double(DispatchTime.now().uptimeNanoseconds - begin) / 1e6)
}
precondition(sink.calls == 221)
let s = PerfStat.from(samples)
let report: [String: Any] = [
  "scenario": "harmony.swiftCallback", "samples": s.count, "mean": s.mean, "p50": s.p50,
  "p95": s.p95, "p99": samples.sorted()[197], "max": s.max, "fullBytes": fullBytes,
  "deltaBytes": sink.bytes - startBytes, "calls": sink.calls - 21, "noopCalls": 0,
]
print(String(decoding: try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]), as: UTF8.self))
renderer.unmount()
