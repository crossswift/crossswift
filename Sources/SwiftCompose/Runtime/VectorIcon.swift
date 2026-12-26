import CrossUIBridge

extension ComposeSchema: VectorIconSchema {
  public static let vectorKind = ComposeKindID.vectorIcon
  public static let vectorPayloadProperty = ComposePropID.vectorPayload
  public static let sizeProperty = ComposePropID.size
  public static let descriptionProperty = ComposePropID.contentDescription
}

public typealias VectorIcon = BridgeVectorIcon<ComposeSchema>
extension BridgeVectorIcon: ComposeElement where Schema == ComposeSchema {}
