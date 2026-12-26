import CrossUIBridge

extension ArkUISchema: VectorIconSchema {
  public static let vectorKind = ArkUIKindID.vectorIcon
  public static let vectorPayloadProperty = ArkUIPropID.vectorPayload
  public static let sizeProperty = ArkUIPropID.size
  public static let descriptionProperty = ArkUIPropID.contentDescription
}

public typealias VectorIcon = BridgeVectorIcon<ArkUISchema>
extension BridgeVectorIcon: ArkUIElement where Schema == ArkUISchema {}
