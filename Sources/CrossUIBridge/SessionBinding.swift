/// Common operations for sessions bound to a framework-specific root.
public protocol SessionBinding: AnyObject {
  var core: BridgeSession { get }
}

public extension SessionBinding {
  var schema: BridgeSchema { core.schema }
  var sessionEpoch: UInt64 { core.sessionEpoch }
  var terminated: Bool { core.terminated }
  var currentRoot: NativeNode? { core.currentRoot }

  func validateHandshake(hostSchema: BridgeSchema) throws {
    try core.validateHandshake(hostSchema: hostSchema)
  }

  func close() { core.close() }

  func markDirty() {
    core.markDirty()
  }

  func requestForceOverride(nodeId: UInt64, propId: UInt16) {
    core.requestForceOverride(nodeId: nodeId, propId: propId)
  }

  func beginNewSessionEpoch() {
    core.beginNewSessionEpoch()
  }

  func render(forceFull: Bool = false) -> NativeCommitBatch {
    core.render(forceFull: forceFull)
  }

  func encodeBatchJSON(_ batch: NativeCommitBatch) -> String {
    core.encodeBatchJSON(batch)
  }

  @discardableResult
  func dispatchEvent(_ event: NativeHostEvent) -> Bool {
    core.dispatchEvent(event)
  }

  @discardableResult
  func dispatchEventJSON(_ json: String) throws -> Bool {
    try core.dispatchEventJSON(json)
  }
}
