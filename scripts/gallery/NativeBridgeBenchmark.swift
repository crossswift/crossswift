// swiftc -O -whole-module-optimization -parse-as-library -package-name CrossSwiftUI -module-name CrossUICore -emit-module -emit-object Sources/CrossUICore/*.swift -emit-module-path /tmp/CrossUICore.swiftmodule -o /tmp/CrossUICore.o
// swiftc -O -parse-as-library -package-name CrossSwiftUI -I /tmp /tmp/CrossUICore.o Sources/CrossUIBridge/*.swift scripts/gallery/NativeBridgeBenchmark.swift -o /tmp/native-bench
import Foundation

@main
struct NativeBridgeBenchmark {
  static func main() {
    let count = 2_000
    let repeats = 120
    var rows = (1...count).map { NativeNode(nodeId: UInt64($0), kindId: 2,
      props: [NativeProp(propId: 1, value: .int($0))]) }
    let schema = BridgeSchema(toolkitId: "benchmark", schemaVersion: 1, schemaHash: "local")
    let session = BridgeSession(schema: schema) { _ in
      NativeNode(nodeId: 0, kindId: 1, children: rows)
    }
    let fullBytes = session.encodeBatchJSON(session.render()).utf8.count
    var deltaBytes = 0
    let start = DispatchTime.now().uptimeNanoseconds
    for iteration in 0..<repeats {
      let index = iteration * 997 % count
      rows[index] = NativeNode(nodeId: UInt64(index + 1), kindId: 2,
        props: [NativeProp(propId: 1, value: .int(-iteration))])
      let delta = session.render()
      precondition(delta.mode == "delta" && delta.patches.count == 1)
      deltaBytes += session.encodeBatchJSON(delta).utf8.count
      precondition(session.render().mode == "noop")
    }
    let elapsed = DispatchTime.now().uptimeNanoseconds - start
    precondition(deltaBytes * 100 < fullBytes * repeats)
    print("rows=\(count) updates=\(repeats) fullBytes=\(fullBytes) meanDeltaBytes=\(deltaBytes / repeats) nsPerDeltaAndNoop=\(elapsed / UInt64(repeats))")
  }
}
