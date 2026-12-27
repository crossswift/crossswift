import CrossUIBridge

/// Convenience session binding a `SwiftArkUI` root closure to `ArkUISchema.schema`.
public final class ArkUISession: SessionBinding {
  public let core: BridgeSession

  public init(@ArkUIBuilder root: @escaping () -> any ArkUIElement) {
    self.core = BridgeSession(schema: ArkUISchema.schema, rootElementsBuilder: { builder in
      root().emit(into: builder)
    })
  }
}
