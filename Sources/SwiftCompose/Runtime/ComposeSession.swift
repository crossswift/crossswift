import CrossUIBridge

/// Convenience session binding a `SwiftCompose` root closure to `ComposeSchema.schema`.
public final class ComposeSession: SessionBinding {
  public let core: BridgeSession

  public init(@ComposeBuilder root: @escaping () -> any ComposeElement) {
    self.core = BridgeSession(schema: ComposeSchema.schema, rootElementsBuilder: { builder in
      root().emit(into: builder)
    })
  }
}
