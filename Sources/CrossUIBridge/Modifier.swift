/// Ordered, duplicate-preserving framework-specific modifier chain.
public struct BridgeModifier<Domain> {
  public var chain: NativeModifierChain

  public init(chain: NativeModifierChain = .empty) {
    self.chain = chain
  }

  public static var empty: BridgeModifier { BridgeModifier() }

  public var isEmpty: Bool { chain.isEmpty }

  public func appending(modifierId: UInt16, args: [NativeValue] = []) -> BridgeModifier {
    BridgeModifier(chain: chain.appending(modifierId: modifierId, args: args))
  }

  public func appendingHandler(
    modifierId: UInt16,
    leadingArgs: [NativeValue] = [],
    handler: @escaping (NativeHostEvent) -> Void
  ) -> BridgeModifier {
    BridgeModifier(
      chain: chain.appendingHandler(
        modifierId: modifierId,
        leadingArgs: leadingArgs,
        handler: handler
      )
    )
  }

  public func merged(with other: BridgeModifier) -> BridgeModifier {
    BridgeModifier(chain: chain.merged(with: other.chain))
  }
}
