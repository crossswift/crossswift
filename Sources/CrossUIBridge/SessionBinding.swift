/// Common operations for sessions bound to a framework-specific root.
public protocol SessionBinding: AnyObject {
  var core: BridgeSession { get }
}

public extension SessionBinding {
  var schema: BridgeSchema { core.schema }
  var sessionEpoch: UInt64 { core.sessionEpoch }
  var terminated: Bool { core.terminated }
  var terminationError: BridgeError? { core.terminationError }
  var currentRoot: NativeNode? { core.currentRoot }
  var lastRenderDiagnostics: [BridgeDiagnostic] { core.lastRenderDiagnostics }
  var hasPendingRefresh: Bool { core.hasPendingRefresh }

  func validateHandshake(hostSchema: BridgeSchema) throws {
    try core.validateHandshake(hostSchema: hostSchema)
  }

  func onTerminate(_ hook: @escaping (BridgeError) -> Void) {
    core.onTerminate(hook)
  }

  func onDiagnostic(_ hook: @escaping @Sendable (BridgeDiagnostic) -> Void) {
    core.onDiagnostic(hook)
  }

  func setRefreshHandler(_ handler: (@Sendable () -> Void)?) {
    core.setRefreshHandler(handler)
  }

  func onRefreshRequested(_ handler: @escaping @Sendable () -> Void) {
    core.onRefreshRequested(handler)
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

  func renderIfNeeded(forceFull: Bool = false) -> NativeCommitBatch? {
    core.renderIfNeeded(forceFull: forceFull)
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

  func dispatchEventAndRender(_ event: NativeHostEvent) -> (handled: Bool, batch: NativeCommitBatch) {
    core.dispatchEventAndRender(event)
  }

  func dispatchEventJSONAndRender(_ json: String) throws -> (handled: Bool, batch: NativeCommitBatch) {
    try core.dispatchEventJSONAndRender(json)
  }
}
