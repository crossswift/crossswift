import CrossUIBridge

/// Convenience session binding a `SwiftArkUI` root closure to `ArkUISchema.schema`.
public final class ArkUISession: SessionBinding {
  public let core: BridgeSession

  public init(@ArkUIBuilder root: @escaping () -> any ArkUIElement) {
    self.core = BridgeSession(schema: ArkUISchema.schema) { builder in
      let nodes = root().emit(into: builder)
      return nodes.first ?? builder.emitNode(kindId: 0)
    }
  }
}
