import CrossUIBridge

/// Convenience session binding a `SwiftCompose` root closure to `ComposeSchema.schema`.
public final class ComposeSession: SessionBinding {
  public let core: BridgeSession

  public init(@ComposeBuilder root: @escaping () -> any ComposeElement) {
    self.core = BridgeSession(schema: ComposeSchema.schema) { builder in
      let nodes = root().emit(into: builder)
      return nodes.first ?? builder.emitNode(kindId: 0)
    }
  }
}
