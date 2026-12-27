// Zero-platform-dependency wire model shared by SwiftCompose,
// SwiftArkUI, Kotlin Compose hosts, and strict nominal ArkTS hosts.

public struct BridgeSchema: Equatable, Hashable, Sendable, Codable {
  public let toolkitId: String
  public let schemaVersion: Int
  public let schemaHash: String

  public init(toolkitId: String, schemaVersion: Int, schemaHash: String) {
    self.toolkitId = toolkitId
    self.schemaVersion = schemaVersion
    self.schemaHash = schemaHash
  }
}

public struct VectorLayerPayload: Equatable, Hashable, Sendable, Codable {
  public let svgPath: String
  /// Either `"nonzero"` or `"evenodd"`.
  public let fillRule: String
  public let fillColor: UInt32?
  public let fillCurrentContent: Bool
  public let strokeColor: UInt32?
  public let strokeCurrentContent: Bool
  public let strokeWidth: Double

  public init(
    svgPath: String,
    fillRule: String = "nonzero",
    fillColor: UInt32? = nil,
    fillCurrentContent: Bool = true,
    strokeColor: UInt32? = nil,
    strokeCurrentContent: Bool = false,
    strokeWidth: Double = 0
  ) {
    self.svgPath = svgPath
    self.fillRule = fillRule
    self.fillColor = fillColor
    self.fillCurrentContent = fillCurrentContent
    self.strokeColor = strokeColor
    self.strokeCurrentContent = strokeCurrentContent
    self.strokeWidth = strokeWidth
  }
}

public struct VectorLeafPayload: Equatable, Hashable, Sendable, Codable {
  public let viewBoxWidth: Double
  public let viewBoxHeight: Double
  public let autoMirrorInRTL: Bool
  public let layers: [VectorLayerPayload]

  public init(
    viewBoxWidth: Double,
    viewBoxHeight: Double,
    autoMirrorInRTL: Bool = false,
    layers: [VectorLayerPayload]
  ) {
    self.viewBoxWidth = viewBoxWidth
    self.viewBoxHeight = viewBoxHeight
    self.autoMirrorInRTL = autoMirrorInRTL
    self.layers = layers
  }
}

/// Flat-tagged polymorphic value encoding for strict nominal ArkTS and Kotlin decoders.
public enum NativeValue: Equatable, Hashable, Sendable {
  case bool(Bool)
  case int(Int)
  case double(Double)
  case string(String)
  case stringList([String])
  case color(UInt32)
  case enumCode(Int)
  case handler(UInt64)
  case vector(VectorLeafPayload)
}

extension NativeValue: Codable {
  private enum CodingKeys: String, CodingKey {
    case t
    case b
    case i
    case d
    case s
    case sl
    case c
    case e
    case h
    case v
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .bool(let value):
      try container.encode("bool", forKey: .t)
      try container.encode(value, forKey: .b)
    case .int(let value):
      try container.encode("int", forKey: .t)
      try container.encode(value, forKey: .i)
    case .double(let value):
      try container.encode("double", forKey: .t)
      try container.encode(value, forKey: .d)
    case .string(let value):
      try container.encode("string", forKey: .t)
      try container.encode(value, forKey: .s)
    case .stringList(let value):
      try container.encode("stringList", forKey: .t)
      try container.encode(value, forKey: .sl)
    case .color(let value):
      try container.encode("color", forKey: .t)
      try container.encode(value, forKey: .c)
    case .enumCode(let value):
      try container.encode("enum", forKey: .t)
      try container.encode(value, forKey: .e)
    case .handler(let value):
      try container.encode("handler", forKey: .t)
      try container.encode(value, forKey: .h)
    case .vector(let value):
      try container.encode("vector", forKey: .t)
      try container.encode(value, forKey: .v)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let tag = try container.decode(String.self, forKey: .t)
    switch tag {
    case "bool":
      self = .bool(try container.decode(Bool.self, forKey: .b))
    case "int":
      self = .int(try container.decode(Int.self, forKey: .i))
    case "double":
      self = .double(try container.decode(Double.self, forKey: .d))
    case "string":
      self = .string(try container.decode(String.self, forKey: .s))
    case "stringList":
      self = .stringList(try container.decode([String].self, forKey: .sl))
    case "color":
      self = .color(try container.decode(UInt32.self, forKey: .c))
    case "enum":
      self = .enumCode(try container.decode(Int.self, forKey: .e))
    case "handler":
      self = .handler(try container.decode(UInt64.self, forKey: .h))
    case "vector":
      self = .vector(try container.decode(VectorLeafPayload.self, forKey: .v))
    default:
      throw DecodingError.dataCorruptedError(
        forKey: .t,
        in: container,
        debugDescription: "Unknown NativeValue tag '\(tag)'"
      )
    }
  }
}

public struct NativeProp: Equatable, Hashable, Sendable, Codable {
  public let propId: UInt16
  public let value: NativeValue

  public init(propId: UInt16, value: NativeValue) {
    self.propId = propId
    self.value = value
  }
}

public struct NativeModifierOp: Equatable, Hashable, Sendable, Codable {
  public let modifierId: UInt16
  public let args: [NativeValue]

  public init(modifierId: UInt16, args: [NativeValue] = []) {
    self.modifierId = modifierId
    self.args = args
  }
}

public struct NativeSlot: Equatable, Hashable, Sendable, Codable {
  public let slotId: UInt16
  public let children: [NativeNode]

  public init(slotId: UInt16, children: [NativeNode]) {
    self.slotId = slotId
    self.children = children
  }
}

public struct NativeNode: Equatable, Hashable, Sendable, Codable {
  public let nodeId: UInt64
  public let kindId: UInt16
  public let props: [NativeProp]
  public let modifiers: [NativeModifierOp]
  public let slots: [NativeSlot]
  public let children: [NativeNode]

  public init(
    nodeId: UInt64,
    kindId: UInt16,
    props: [NativeProp] = [],
    modifiers: [NativeModifierOp] = [],
    slots: [NativeSlot] = [],
    children: [NativeNode] = []
  ) {
    self.nodeId = nodeId
    self.kindId = kindId
    self.props = props
    self.modifiers = modifiers
    self.slots = slots
    self.children = children
  }
}

public struct NativeNodePatch: Equatable, Hashable, Sendable, Codable {
  public let nodeId: UInt64
  public let kindId: UInt16
  public let props: [NativeProp]
  public let modifiers: [NativeModifierOp]
  public let slots: [NativeSlot]
  public let children: [NativeNode]

  public init(
    nodeId: UInt64,
    kindId: UInt16,
    props: [NativeProp],
    modifiers: [NativeModifierOp],
    slots: [NativeSlot],
    children: [NativeNode]
  ) {
    self.nodeId = nodeId
    self.kindId = kindId
    self.props = props
    self.modifiers = modifiers
    self.slots = slots
    self.children = children
  }

  public init(node: NativeNode) {
    self.nodeId = node.nodeId
    self.kindId = node.kindId
    self.props = node.props
    self.modifiers = node.modifiers
    self.slots = node.slots
    self.children = node.children
  }
}

public struct ControlledAck: Equatable, Hashable, Sendable, Codable {
  public let sessionEpoch: UInt64
  public let nodeId: UInt64
  public let propId: UInt16
  public let ackEditSeq: UInt64
  public let stateRev: UInt64
  public let forceOverride: Bool

  public init(
    sessionEpoch: UInt64,
    nodeId: UInt64,
    propId: UInt16,
    ackEditSeq: UInt64,
    stateRev: UInt64,
    forceOverride: Bool
  ) {
    self.sessionEpoch = sessionEpoch
    self.nodeId = nodeId
    self.propId = propId
    self.ackEditSeq = ackEditSeq
    self.stateRev = stateRev
    self.forceOverride = forceOverride
  }
}

public enum NativeCommitMode: String, Equatable, Hashable, Sendable {
  case noop
  case delta
  case full
}

public struct NativeCommitBatch: Equatable, Hashable, Sendable, Codable {
  public let schema: BridgeSchema
  public let sessionEpoch: UInt64
  /// `"noop"`, `"delta"`, or `"full"`.
  public let mode: String
  public let root: NativeNode?
  public let patches: [NativeNodePatch]
  public let ackEdits: [ControlledAck]

  public init(
    schema: BridgeSchema,
    sessionEpoch: UInt64,
    mode: String,
    root: NativeNode? = nil,
    patches: [NativeNodePatch] = [],
    ackEdits: [ControlledAck] = []
  ) {
    self.schema = schema
    self.sessionEpoch = sessionEpoch
    self.mode = mode
    self.root = root
    self.patches = patches
    self.ackEdits = ackEdits
  }
}

public struct NativeHostEvent: Equatable, Hashable, Sendable, Codable {
  public let sessionEpoch: UInt64
  public let nodeId: UInt64
  public let propId: UInt16
  public let handlerToken: UInt64
  public let localEditSeq: UInt64
  public let isComposing: Bool
  public let value: NativeValue?

  public init(
    sessionEpoch: UInt64,
    nodeId: UInt64,
    propId: UInt16,
    handlerToken: UInt64,
    localEditSeq: UInt64 = 0,
    isComposing: Bool = false,
    value: NativeValue? = nil
  ) {
    self.sessionEpoch = sessionEpoch
    self.nodeId = nodeId
    self.propId = propId
    self.handlerToken = handlerToken
    self.localEditSeq = localEditSeq
    self.isComposing = isComposing
    self.value = value
  }
}

public enum BridgeDiagnostic: Equatable, Hashable, Sendable {
  case multipleRootNodes(count: Int)
  case duplicateKey(key: String, occurrence: Int)
}

public enum BridgeError: Error, Equatable, Sendable {
  case schemaMismatch(expected: BridgeSchema, actual: BridgeSchema)
  case sessionTerminated
  case invalidWirePayload(String)
  case invalidSessionEpoch(expected: UInt64, actual: UInt64)
  case missingBaselineForDelta
  case multipleRootNodes(count: Int)
}
