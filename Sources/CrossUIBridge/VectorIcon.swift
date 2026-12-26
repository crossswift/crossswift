/// Wire identifiers are assigned independently by each framework's manifest.
public protocol VectorIconSchema {
  static var vectorKind: UInt16 { get }
  static var vectorPayloadProperty: UInt16 { get }
  static var sizeProperty: UInt16 { get }
  static var descriptionProperty: UInt16 { get }
}

/// A vector leaf is rendered by the platform with its inherited content color.
public struct BridgeVectorIcon<Schema: VectorIconSchema>: BridgeElement {
  public let payload: VectorLeafPayload
  public let size: Double
  public let contentDescription: String?
  public let modifier: BridgeModifier<Schema>

  public init(
    payload: VectorLeafPayload,
    size: Double = 24,
    contentDescription: String? = nil,
    modifier: BridgeModifier<Schema> = .empty
  ) {
    self.payload = payload
    self.size = size
    self.contentDescription = contentDescription
    self.modifier = modifier
  }

  /// Convenience initializer for a single-path vector glyph (e.g. Phosphor icon).
  public init(
    svgPath: String,
    viewBox: Double = 256,
    size: Double = 24,
    fillRule: String = "nonzero",
    fillColor: UInt32? = nil,
    fillCurrentContent: Bool = true,
    strokeColor: UInt32? = nil,
    strokeCurrentContent: Bool = false,
    strokeWidth: Double = 0,
    autoMirrorInRTL: Bool = false,
    contentDescription: String? = nil,
    modifier: BridgeModifier<Schema> = .empty
  ) {
    self.payload = VectorLeafPayload(
      viewBoxWidth: viewBox,
      viewBoxHeight: viewBox,
      autoMirrorInRTL: autoMirrorInRTL,
      layers: [
        VectorLayerPayload(
          svgPath: svgPath,
          fillRule: fillRule,
          fillColor: fillColor,
          fillCurrentContent: fillCurrentContent,
          strokeColor: strokeColor,
          strokeCurrentContent: strokeCurrentContent,
          strokeWidth: strokeWidth
        )
      ]
    )
    self.size = size
    self.contentDescription = contentDescription
    self.modifier = modifier
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    var props: [NativeProp] = [
      NativeProp(propId: Schema.vectorPayloadProperty, value: .vector(payload)),
      NativeProp(propId: Schema.sizeProperty, value: .double(size)),
    ]
    if let contentDescription {
      props.append(
        NativeProp(
          propId: Schema.descriptionProperty,
          value: .string(contentDescription)
        )
      )
    }
    let node = builder.emitNode(
      kindId: Schema.vectorKind,
      props: props,
      modifiers: modifier.chain
    )
    return [node]
  }
}
