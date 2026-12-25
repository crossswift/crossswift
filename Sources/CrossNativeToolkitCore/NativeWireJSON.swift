// Pure-Swift, zero-Foundation deterministic JSON encoder and decoder for the
// Channel-B wire protocol. Safe on macOS, Linux, Android, and Static Linux musl.

public enum NativeWireJSON {
  public static func encodeBatch(_ batch: NativeCommitBatch) -> String {
    var out = ""
    out.reserveCapacity(512)
    appendBatch(batch, to: &out)
    return out
  }

  public static func decodeBatch(_ json: String) throws -> NativeCommitBatch {
    var parser = JSONParser(json)
    let value = try parser.parseValue()
    try parser.expectEnd()
    return try decodeBatchValue(value)
  }

  public static func encodeEvent(_ event: NativeHostEvent) -> String {
    var out = ""
    appendEvent(event, to: &out)
    return out
  }

  public static func decodeEvent(_ json: String) throws -> NativeHostEvent {
    var parser = JSONParser(json)
    let value = try parser.parseValue()
    try parser.expectEnd()
    return try decodeEventValue(value)
  }

  public static func encodeSchema(_ schema: ToolkitSchema) -> String {
    var out = ""
    appendSchema(schema, to: &out)
    return out
  }

  public static func decodeSchema(_ json: String) throws -> ToolkitSchema {
    var parser = JSONParser(json)
    let value = try parser.parseValue()
    try parser.expectEnd()
    return try decodeSchemaValue(value)
  }

  public static func encodeValue(_ value: NativeValue) -> String {
    var out = ""
    appendNativeValue(value, to: &out)
    return out
  }

  public static func decodeValue(_ json: String) throws -> NativeValue {
    var parser = JSONParser(json)
    let value = try parser.parseValue()
    try parser.expectEnd()
    return try decodeNativeValue(value)
  }

  public static func encodeSchemaMismatch(
    expected: ToolkitSchema,
    actual: ToolkitSchema
  ) -> String {
    var out = "{\"error\":\"schemaMismatch\",\"expected\":"
    appendSchema(expected, to: &out)
    out.append(",\"actual\":")
    appendSchema(actual, to: &out)
    out.append("}")
    return out
  }

  // MARK: - Deterministic JSON Writer

  private static func appendSchema(_ s: ToolkitSchema, to out: inout String) {
    out.append("{\"toolkitId\":")
    appendString(s.toolkitId, to: &out)
    out.append(",\"schemaVersion\":")
    out.append(String(s.schemaVersion))
    out.append(",\"schemaHash\":")
    appendString(s.schemaHash, to: &out)
    out.append("}")
  }

  private static func appendVectorLayer(_ layer: VectorLayerPayload, to out: inout String) {
    out.append("{\"svgPath\":")
    appendString(layer.svgPath, to: &out)
    out.append(",\"fillRule\":")
    appendString(layer.fillRule, to: &out)
    out.append(",\"fillColor\":")
    if let fillColor = layer.fillColor {
      out.append(String(fillColor))
    } else {
      out.append("null")
    }
    out.append(",\"fillCurrentContent\":")
    out.append(layer.fillCurrentContent ? "true" : "false")
    out.append(",\"strokeColor\":")
    if let strokeColor = layer.strokeColor {
      out.append(String(strokeColor))
    } else {
      out.append("null")
    }
    out.append(",\"strokeCurrentContent\":")
    out.append(layer.strokeCurrentContent ? "true" : "false")
    out.append(",\"strokeWidth\":")
    appendDouble(layer.strokeWidth, to: &out)
    out.append("}")
  }

  private static func appendVectorLeaf(_ leaf: VectorLeafPayload, to out: inout String) {
    out.append("{\"viewBoxWidth\":")
    appendDouble(leaf.viewBoxWidth, to: &out)
    out.append(",\"viewBoxHeight\":")
    appendDouble(leaf.viewBoxHeight, to: &out)
    out.append(",\"autoMirrorInRTL\":")
    out.append(leaf.autoMirrorInRTL ? "true" : "false")
    out.append(",\"layers\":[")
    for idx in leaf.layers.indices {
      if idx > 0 { out.append(",") }
      appendVectorLayer(leaf.layers[idx], to: &out)
    }
    out.append("]}")
  }

  private static func appendNativeValue(_ value: NativeValue, to out: inout String) {
    switch value {
    case .bool(let b):
      out.append("{\"t\":\"bool\",\"b\":")
      out.append(b ? "true" : "false")
      out.append("}")
    case .int(let i):
      out.append("{\"t\":\"int\",\"i\":")
      out.append(String(i))
      out.append("}")
    case .double(let d):
      out.append("{\"t\":\"double\",\"d\":")
      appendDouble(d, to: &out)
      out.append("}")
    case .string(let s):
      out.append("{\"t\":\"string\",\"s\":")
      appendString(s, to: &out)
      out.append("}")
    case .stringList(let list):
      out.append("{\"t\":\"stringList\",\"sl\":[")
      for idx in list.indices {
        if idx > 0 { out.append(",") }
        appendString(list[idx], to: &out)
      }
      out.append("]}")
    case .color(let c):
      out.append("{\"t\":\"color\",\"c\":")
      out.append(String(c))
      out.append("}")
    case .enumCode(let e):
      out.append("{\"t\":\"enum\",\"e\":")
      out.append(String(e))
      out.append("}")
    case .handler(let h):
      out.append("{\"t\":\"handler\",\"h\":")
      out.append(String(h))
      out.append("}")
    case .vector(let v):
      out.append("{\"t\":\"vector\",\"v\":")
      appendVectorLeaf(v, to: &out)
      out.append("}")
    }
  }

  private static func appendProp(_ prop: NativeProp, to out: inout String) {
    out.append("{\"propId\":")
    out.append(String(prop.propId))
    out.append(",\"value\":")
    appendNativeValue(prop.value, to: &out)
    out.append("}")
  }

  private static func appendModifier(_ mod: NativeModifierOp, to out: inout String) {
    out.append("{\"modifierId\":")
    out.append(String(mod.modifierId))
    out.append(",\"args\":[")
    for idx in mod.args.indices {
      if idx > 0 { out.append(",") }
      appendNativeValue(mod.args[idx], to: &out)
    }
    out.append("]}")
  }

  private static func appendSlot(_ slot: NativeSlot, to out: inout String) {
    out.append("{\"slotId\":")
    out.append(String(slot.slotId))
    out.append(",\"children\":[")
    for idx in slot.children.indices {
      if idx > 0 { out.append(",") }
      appendNode(slot.children[idx], to: &out)
    }
    out.append("]}")
  }

  private static func appendNode(_ node: NativeNode, to out: inout String) {
    out.append("{\"nodeId\":")
    out.append(String(node.nodeId))
    out.append(",\"kindId\":")
    out.append(String(node.kindId))
    out.append(",\"props\":[")
    for idx in node.props.indices {
      if idx > 0 { out.append(",") }
      appendProp(node.props[idx], to: &out)
    }
    out.append("],\"modifiers\":[")
    for idx in node.modifiers.indices {
      if idx > 0 { out.append(",") }
      appendModifier(node.modifiers[idx], to: &out)
    }
    out.append("],\"slots\":[")
    for idx in node.slots.indices {
      if idx > 0 { out.append(",") }
      appendSlot(node.slots[idx], to: &out)
    }
    out.append("],\"children\":[")
    for idx in node.children.indices {
      if idx > 0 { out.append(",") }
      appendNode(node.children[idx], to: &out)
    }
    out.append("]}")
  }

  private static func appendPatch(_ patch: NativeNodePatch, to out: inout String) {
    out.append("{\"nodeId\":")
    out.append(String(patch.nodeId))
    out.append(",\"kindId\":")
    out.append(String(patch.kindId))
    out.append(",\"props\":[")
    for idx in patch.props.indices {
      if idx > 0 { out.append(",") }
      appendProp(patch.props[idx], to: &out)
    }
    out.append("],\"modifiers\":[")
    for idx in patch.modifiers.indices {
      if idx > 0 { out.append(",") }
      appendModifier(patch.modifiers[idx], to: &out)
    }
    out.append("],\"slots\":[")
    for idx in patch.slots.indices {
      if idx > 0 { out.append(",") }
      appendSlot(patch.slots[idx], to: &out)
    }
    out.append("],\"children\":[")
    for idx in patch.children.indices {
      if idx > 0 { out.append(",") }
      appendNode(patch.children[idx], to: &out)
    }
    out.append("]}")
  }

  private static func appendControlledAck(_ ack: ControlledAck, to out: inout String) {
    out.append("{\"sessionEpoch\":")
    out.append(String(ack.sessionEpoch))
    out.append(",\"nodeId\":")
    out.append(String(ack.nodeId))
    out.append(",\"propId\":")
    out.append(String(ack.propId))
    out.append(",\"ackEditSeq\":")
    out.append(String(ack.ackEditSeq))
    out.append(",\"stateRev\":")
    out.append(String(ack.stateRev))
    out.append(",\"forceOverride\":")
    out.append(ack.forceOverride ? "true" : "false")
    out.append("}")
  }

  private static func appendBatch(_ batch: NativeCommitBatch, to out: inout String) {
    out.append("{\"schema\":")
    appendSchema(batch.schema, to: &out)
    out.append(",\"sessionEpoch\":")
    out.append(String(batch.sessionEpoch))
    out.append(",\"mode\":")
    appendString(batch.mode, to: &out)
    out.append(",\"root\":")
    if let root = batch.root {
      appendNode(root, to: &out)
    } else {
      out.append("null")
    }
    out.append(",\"patches\":[")
    for idx in batch.patches.indices {
      if idx > 0 { out.append(",") }
      appendPatch(batch.patches[idx], to: &out)
    }
    out.append("],\"ackEdits\":[")
    for idx in batch.ackEdits.indices {
      if idx > 0 { out.append(",") }
      appendControlledAck(batch.ackEdits[idx], to: &out)
    }
    out.append("]}")
  }

  private static func appendEvent(_ event: NativeHostEvent, to out: inout String) {
    out.append("{\"sessionEpoch\":")
    out.append(String(event.sessionEpoch))
    out.append(",\"nodeId\":")
    out.append(String(event.nodeId))
    out.append(",\"propId\":")
    out.append(String(event.propId))
    out.append(",\"handlerToken\":")
    out.append(String(event.handlerToken))
    out.append(",\"localEditSeq\":")
    out.append(String(event.localEditSeq))
    out.append(",\"isComposing\":")
    out.append(event.isComposing ? "true" : "false")
    out.append(",\"value\":")
    if let value = event.value {
      appendNativeValue(value, to: &out)
    } else {
      out.append("null")
    }
    out.append("}")
  }

  private static func appendDouble(_ value: Double, to out: inout String) {
    if !value.isFinite {
      out.append("0")
      return
    }
    let normalized = value == 0 ? 0.0 : value
    out.append(String(normalized))
  }

  private static func appendString(_ string: String, to out: inout String) {
    out.append("\"")
    for scalar in string.unicodeScalars {
      switch scalar.value {
      case 0x22: out.append("\\\"")
      case 0x5C: out.append("\\\\")
      case 0x08: out.append("\\b")
      case 0x0C: out.append("\\f")
      case 0x0A: out.append("\\n")
      case 0x0D: out.append("\\r")
      case 0x09: out.append("\\t")
      case 0x00...0x1F:
        out.append("\\u")
        let hex = String(scalar.value, radix: 16, uppercase: false)
        if hex.count < 4 {
          out.append(String(repeating: "0", count: 4 - hex.count))
        }
        out.append(hex)
      default:
        out.unicodeScalars.append(scalar)
      }
    }
    out.append("\"")
  }

  // MARK: - Minimal Zero-Foundation JSON Parser

  private enum JSONValue {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
  }

  private struct JSONParser {
    let bytes: [UInt8]
    var index: Int = 0

    init(_ string: String) {
      self.bytes = Array(string.utf8)
    }

    mutating func skipWhitespace() {
      while index < bytes.count {
        switch bytes[index] {
        case 0x20, 0x09, 0x0A, 0x0D:
          index += 1
        default:
          return
        }
      }
    }

    mutating func expectEnd() throws {
      skipWhitespace()
      if index != bytes.count {
        throw NativeToolkitError.invalidWirePayload("Unexpected trailing characters at byte \(index)")
      }
    }

    mutating func parseValue() throws -> JSONValue {
      skipWhitespace()
      guard index < bytes.count else {
        throw NativeToolkitError.invalidWirePayload("Unexpected end of JSON")
      }
      switch bytes[index] {
      case 0x7B: // {
        return try parseObject()
      case 0x5B: // [
        return try parseArray()
      case 0x22: // "
        return .string(try parseString())
      case 0x74: // t
        try expectLiteral("true")
        return .bool(true)
      case 0x66: // f
        try expectLiteral("false")
        return .bool(false)
      case 0x6E: // n
        try expectLiteral("null")
        return .null
      case 0x2D, 0x30...0x39:
        return .number(try parseNumber())
      default:
        throw NativeToolkitError.invalidWirePayload("Unexpected byte \(bytes[index]) at \(index)")
      }
    }

    mutating func expectLiteral(_ literal: String) throws {
      let expected = Array(literal.utf8)
      guard index + expected.count <= bytes.count else {
        throw NativeToolkitError.invalidWirePayload("Truncated literal '\(literal)'")
      }
      for offset in 0..<expected.count {
        if bytes[index + offset] != expected[offset] {
          throw NativeToolkitError.invalidWirePayload("Invalid literal at \(index)")
        }
      }
      index += expected.count
    }

    mutating func parseObject() throws -> JSONValue {
      index += 1 // {
      skipWhitespace()
      var dict: [String: JSONValue] = [:]
      if index < bytes.count && bytes[index] == 0x7D { // }
        index += 1
        return .object(dict)
      }
      while true {
        skipWhitespace()
        guard index < bytes.count && bytes[index] == 0x22 else {
          throw NativeToolkitError.invalidWirePayload("Expected object key at \(index)")
        }
        let key = try parseString()
        skipWhitespace()
        guard index < bytes.count && bytes[index] == 0x3A else { // :
          throw NativeToolkitError.invalidWirePayload("Expected ':' at \(index)")
        }
        index += 1
        let value = try parseValue()
        dict[key] = value
        skipWhitespace()
        guard index < bytes.count else {
          throw NativeToolkitError.invalidWirePayload("Unterminated object")
        }
        if bytes[index] == 0x7D { // }
          index += 1
          return .object(dict)
        }
        guard bytes[index] == 0x2C else { // ,
          throw NativeToolkitError.invalidWirePayload("Expected ',' or '}' at \(index)")
        }
        index += 1
      }
    }

    mutating func parseArray() throws -> JSONValue {
      index += 1 // [
      skipWhitespace()
      var items: [JSONValue] = []
      if index < bytes.count && bytes[index] == 0x5D { // ]
        index += 1
        return .array(items)
      }
      while true {
        items.append(try parseValue())
        skipWhitespace()
        guard index < bytes.count else {
          throw NativeToolkitError.invalidWirePayload("Unterminated array")
        }
        if bytes[index] == 0x5D { // ]
          index += 1
          return .array(items)
        }
        guard bytes[index] == 0x2C else { // ,
          throw NativeToolkitError.invalidWirePayload("Expected ',' or ']' at \(index)")
        }
        index += 1
      }
    }

    mutating func parseString() throws -> String {
      index += 1 // opening "
      var utf8Buffer: [UInt8] = []
      while index < bytes.count {
        let byte = bytes[index]
        index += 1
        if byte == 0x22 { // closing "
          return String(decoding: utf8Buffer, as: UTF8.self)
        }
        if byte == 0x5C { // \
          guard index < bytes.count else {
            throw NativeToolkitError.invalidWirePayload("Truncated string escape")
          }
          let esc = bytes[index]
          index += 1
          switch esc {
          case 0x22: utf8Buffer.append(0x22)
          case 0x5C: utf8Buffer.append(0x5C)
          case 0x2F: utf8Buffer.append(0x2F)
          case 0x62: utf8Buffer.append(0x08)
          case 0x66: utf8Buffer.append(0x0C)
          case 0x6E: utf8Buffer.append(0x0A)
          case 0x72: utf8Buffer.append(0x0D)
          case 0x74: utf8Buffer.append(0x09)
          case 0x75:
            let codeUnit = try parseHex4()
            if (0xD800...0xDBFF).contains(codeUnit) {
              guard index + 1 < bytes.count && bytes[index] == 0x5C && bytes[index + 1] == 0x75 else {
                throw NativeToolkitError.invalidWirePayload("Missing low surrogate")
              }
              index += 2
              let low = try parseHex4()
              guard (0xDC00...0xDFFF).contains(low) else {
                throw NativeToolkitError.invalidWirePayload("Invalid low surrogate")
              }
              let scalarVal = 0x10000 + ((UInt32(codeUnit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
              guard let scalar = UnicodeScalar(scalarVal) else {
                throw NativeToolkitError.invalidWirePayload("Invalid unicode scalar")
              }
              utf8Buffer.append(contentsOf: String(scalar).utf8)
            } else {
              guard let scalar = UnicodeScalar(UInt32(codeUnit)) else {
                throw NativeToolkitError.invalidWirePayload("Invalid unicode escape")
              }
              utf8Buffer.append(contentsOf: String(scalar).utf8)
            }
          default:
            throw NativeToolkitError.invalidWirePayload("Unknown escape '\\\(Character(UnicodeScalar(esc)))'")
          }
        } else {
          utf8Buffer.append(byte)
        }
      }
      throw NativeToolkitError.invalidWirePayload("Unterminated string")
    }

    mutating func parseHex4() throws -> UInt16 {
      guard index + 4 <= bytes.count else {
        throw NativeToolkitError.invalidWirePayload("Truncated \\u escape")
      }
      var value: UInt16 = 0
      for _ in 0..<4 {
        let b = bytes[index]
        index += 1
        let digit: UInt16
        switch b {
        case 0x30...0x39: digit = UInt16(b - 0x30)
        case 0x41...0x46: digit = UInt16(b - 0x41 + 10)
        case 0x61...0x66: digit = UInt16(b - 0x61 + 10)
        default:
          throw NativeToolkitError.invalidWirePayload("Invalid hex digit in \\u escape")
        }
        value = (value << 4) | digit
      }
      return value
    }

    mutating func parseNumber() throws -> String {
      let start = index
      if bytes[index] == 0x2D { index += 1 }
      guard index < bytes.count else {
        throw NativeToolkitError.invalidWirePayload("Invalid number")
      }
      while index < bytes.count {
        let b = bytes[index]
        if (0x30...0x39).contains(b) || b == 0x2E || b == 0x65 || b == 0x45 || b == 0x2B || b == 0x2D {
          index += 1
        } else {
          break
        }
      }
      return String(decoding: bytes[start..<index], as: UTF8.self)
    }
  }

  // MARK: - Typed Decoders

  private static func requireObject(_ value: JSONValue, _ context: String) throws -> [String: JSONValue] {
    guard case .object(let dict) = value else {
      throw NativeToolkitError.invalidWirePayload("Expected object for \(context)")
    }
    return dict
  }

  private static func requireArray(_ value: JSONValue?, _ context: String) throws -> [JSONValue] {
    guard case .array(let arr)? = value else {
      throw NativeToolkitError.invalidWirePayload("Expected array for \(context)")
    }
    return arr
  }

  private static func requireString(_ value: JSONValue?, _ context: String) throws -> String {
    guard case .string(let s)? = value else {
      throw NativeToolkitError.invalidWirePayload("Expected string for \(context)")
    }
    return s
  }

  private static func requireBool(_ value: JSONValue?, _ context: String) throws -> Bool {
    guard case .bool(let b)? = value else {
      throw NativeToolkitError.invalidWirePayload("Expected bool for \(context)")
    }
    return b
  }

  private static func requireInt(_ value: JSONValue?, _ context: String) throws -> Int {
    guard case .number(let n)? = value else {
      throw NativeToolkitError.invalidWirePayload("Expected int for \(context)")
    }
    if let i = Int(n) { return i }
    if let d = Double(n), d.isFinite { return Int(d) }
    throw NativeToolkitError.invalidWirePayload("Invalid int '\(n)' for \(context)")
  }

  private static func requireUInt16(_ value: JSONValue?, _ context: String) throws -> UInt16 {
    guard case .number(let n)? = value else {
      throw NativeToolkitError.invalidWirePayload("Expected UInt16 for \(context)")
    }
    if let u = UInt16(n) { return u }
    if let d = Double(n), d.isFinite, d >= 0, d <= Double(UInt16.max) { return UInt16(d) }
    throw NativeToolkitError.invalidWirePayload("Invalid UInt16 '\(n)' for \(context)")
  }

  private static func requireUInt32(_ value: JSONValue?, _ context: String) throws -> UInt32 {
    guard case .number(let n)? = value else {
      throw NativeToolkitError.invalidWirePayload("Expected UInt32 for \(context)")
    }
    if let u = UInt32(n) { return u }
    if let d = Double(n), d.isFinite, d >= 0, d <= Double(UInt32.max) { return UInt32(d) }
    throw NativeToolkitError.invalidWirePayload("Invalid UInt32 '\(n)' for \(context)")
  }

  private static func optionalUInt32(_ value: JSONValue?, _ context: String) throws -> UInt32? {
    guard let value else { return nil }
    if case .null = value { return nil }
    return try requireUInt32(value, context)
  }

  private static func requireUInt64(_ value: JSONValue?, _ context: String) throws -> UInt64 {
    guard case .number(let n)? = value else {
      throw NativeToolkitError.invalidWirePayload("Expected UInt64 for \(context)")
    }
    if let u = UInt64(n) { return u }
    if let d = Double(n), d.isFinite, d >= 0 { return UInt64(d) }
    throw NativeToolkitError.invalidWirePayload("Invalid UInt64 '\(n)' for \(context)")
  }

  private static func requireDouble(_ value: JSONValue?, _ context: String) throws -> Double {
    guard case .number(let n)? = value, let d = Double(n) else {
      throw NativeToolkitError.invalidWirePayload("Expected double for \(context)")
    }
    return d
  }

  private static func decodeSchemaValue(_ value: JSONValue) throws -> ToolkitSchema {
    let obj = try requireObject(value, "ToolkitSchema")
    return ToolkitSchema(
      toolkitId: try requireString(obj["toolkitId"], "schema.toolkitId"),
      schemaVersion: try requireInt(obj["schemaVersion"], "schema.schemaVersion"),
      schemaHash: try requireString(obj["schemaHash"], "schema.schemaHash")
    )
  }

  private static func decodeVectorLayerValue(_ value: JSONValue) throws -> VectorLayerPayload {
    let obj = try requireObject(value, "VectorLayerPayload")
    return VectorLayerPayload(
      svgPath: try requireString(obj["svgPath"], "layer.svgPath"),
      fillRule: try requireString(obj["fillRule"], "layer.fillRule"),
      fillColor: try optionalUInt32(obj["fillColor"], "layer.fillColor"),
      fillCurrentContent: try requireBool(obj["fillCurrentContent"], "layer.fillCurrentContent"),
      strokeColor: try optionalUInt32(obj["strokeColor"], "layer.strokeColor"),
      strokeCurrentContent: try requireBool(obj["strokeCurrentContent"], "layer.strokeCurrentContent"),
      strokeWidth: try requireDouble(obj["strokeWidth"], "layer.strokeWidth")
    )
  }

  private static func decodeVectorLeafValue(_ value: JSONValue) throws -> VectorLeafPayload {
    let obj = try requireObject(value, "VectorLeafPayload")
    let rawLayers = try requireArray(obj["layers"], "vector.layers")
    return VectorLeafPayload(
      viewBoxWidth: try requireDouble(obj["viewBoxWidth"], "vector.viewBoxWidth"),
      viewBoxHeight: try requireDouble(obj["viewBoxHeight"], "vector.viewBoxHeight"),
      autoMirrorInRTL: try requireBool(obj["autoMirrorInRTL"], "vector.autoMirrorInRTL"),
      layers: try rawLayers.map(decodeVectorLayerValue)
    )
  }

  private static func decodeNativeValue(_ value: JSONValue) throws -> NativeValue {
    let obj = try requireObject(value, "NativeValue")
    let tag = try requireString(obj["t"], "NativeValue.t")
    switch tag {
    case "bool":
      return .bool(try requireBool(obj["b"], "NativeValue.b"))
    case "int":
      return .int(try requireInt(obj["i"], "NativeValue.i"))
    case "double":
      return .double(try requireDouble(obj["d"], "NativeValue.d"))
    case "string":
      return .string(try requireString(obj["s"], "NativeValue.s"))
    case "stringList":
      let rawList = try requireArray(obj["sl"], "NativeValue.sl")
      return .stringList(try rawList.map { try requireString($0, "NativeValue.sl[]") })
    case "color":
      return .color(try requireUInt32(obj["c"], "NativeValue.c"))
    case "enum":
      return .enumCode(try requireInt(obj["e"], "NativeValue.e"))
    case "handler":
      return .handler(try requireUInt64(obj["h"], "NativeValue.h"))
    case "vector":
      guard let v = obj["v"] else {
        throw NativeToolkitError.invalidWirePayload("Missing NativeValue.v")
      }
      return .vector(try decodeVectorLeafValue(v))
    default:
      throw NativeToolkitError.invalidWirePayload("Unknown NativeValue tag '\(tag)'")
    }
  }

  private static func decodePropValue(_ value: JSONValue) throws -> NativeProp {
    let obj = try requireObject(value, "NativeProp")
    guard let rawValue = obj["value"] else {
      throw NativeToolkitError.invalidWirePayload("Missing prop.value")
    }
    return NativeProp(
      propId: try requireUInt16(obj["propId"], "prop.propId"),
      value: try decodeNativeValue(rawValue)
    )
  }

  private static func decodeModifierValue(_ value: JSONValue) throws -> NativeModifierOp {
    let obj = try requireObject(value, "NativeModifierOp")
    let rawArgs = try requireArray(obj["args"], "modifier.args")
    return NativeModifierOp(
      modifierId: try requireUInt16(obj["modifierId"], "modifier.modifierId"),
      args: try rawArgs.map(decodeNativeValue)
    )
  }

  private static func decodeSlotValue(_ value: JSONValue) throws -> NativeSlot {
    let obj = try requireObject(value, "NativeSlot")
    let rawChildren = try requireArray(obj["children"], "slot.children")
    return NativeSlot(
      slotId: try requireUInt16(obj["slotId"], "slot.slotId"),
      children: try rawChildren.map(decodeNodeValue)
    )
  }

  private static func decodeNodeValue(_ value: JSONValue) throws -> NativeNode {
    let obj = try requireObject(value, "NativeNode")
    return NativeNode(
      nodeId: try requireUInt64(obj["nodeId"], "node.nodeId"),
      kindId: try requireUInt16(obj["kindId"], "node.kindId"),
      props: try requireArray(obj["props"], "node.props").map(decodePropValue),
      modifiers: try requireArray(obj["modifiers"], "node.modifiers").map(decodeModifierValue),
      slots: try requireArray(obj["slots"], "node.slots").map(decodeSlotValue),
      children: try requireArray(obj["children"], "node.children").map(decodeNodeValue)
    )
  }

  private static func decodePatchValue(_ value: JSONValue) throws -> NativeNodePatch {
    let obj = try requireObject(value, "NativeNodePatch")
    return NativeNodePatch(
      nodeId: try requireUInt64(obj["nodeId"], "patch.nodeId"),
      kindId: try requireUInt16(obj["kindId"], "patch.kindId"),
      props: try requireArray(obj["props"], "patch.props").map(decodePropValue),
      modifiers: try requireArray(obj["modifiers"], "patch.modifiers").map(decodeModifierValue),
      slots: try requireArray(obj["slots"], "patch.slots").map(decodeSlotValue),
      children: try requireArray(obj["children"], "patch.children").map(decodeNodeValue)
    )
  }

  private static func decodeControlledAckValue(_ value: JSONValue) throws -> ControlledAck {
    let obj = try requireObject(value, "ControlledAck")
    return ControlledAck(
      sessionEpoch: try requireUInt64(obj["sessionEpoch"], "ack.sessionEpoch"),
      nodeId: try requireUInt64(obj["nodeId"], "ack.nodeId"),
      propId: try requireUInt16(obj["propId"], "ack.propId"),
      ackEditSeq: try requireUInt64(obj["ackEditSeq"], "ack.ackEditSeq"),
      stateRev: try requireUInt64(obj["stateRev"], "ack.stateRev"),
      forceOverride: try requireBool(obj["forceOverride"], "ack.forceOverride")
    )
  }

  private static func decodeBatchValue(_ value: JSONValue) throws -> NativeCommitBatch {
    let obj = try requireObject(value, "NativeCommitBatch")
    guard let schemaVal = obj["schema"] else {
      throw NativeToolkitError.invalidWirePayload("Missing batch.schema")
    }
    let root: NativeNode?
    if let rawRoot = obj["root"], case .null = rawRoot {
      root = nil
    } else if let rawRoot = obj["root"] {
      root = try decodeNodeValue(rawRoot)
    } else {
      root = nil
    }
    return NativeCommitBatch(
      schema: try decodeSchemaValue(schemaVal),
      sessionEpoch: try requireUInt64(obj["sessionEpoch"], "batch.sessionEpoch"),
      mode: try requireString(obj["mode"], "batch.mode"),
      root: root,
      patches: try requireArray(obj["patches"], "batch.patches").map(decodePatchValue),
      ackEdits: try requireArray(obj["ackEdits"], "batch.ackEdits").map(decodeControlledAckValue)
    )
  }

  private static func decodeEventValue(_ value: JSONValue) throws -> NativeHostEvent {
    let obj = try requireObject(value, "NativeHostEvent")
    let payload: NativeValue?
    if let rawVal = obj["value"], case .null = rawVal {
      payload = nil
    } else if let rawVal = obj["value"] {
      payload = try decodeNativeValue(rawVal)
    } else {
      payload = nil
    }
    let localEditSeq: UInt64
    if let rawSeq = obj["localEditSeq"], case .null = rawSeq {
      localEditSeq = 0
    } else if let rawSeq = obj["localEditSeq"] {
      localEditSeq = try requireUInt64(rawSeq, "event.localEditSeq")
    } else {
      localEditSeq = 0
    }
    let isComposing: Bool
    if let rawComposing = obj["isComposing"], case .null = rawComposing {
      isComposing = false
    } else if let rawComposing = obj["isComposing"] {
      isComposing = try requireBool(rawComposing, "event.isComposing")
    } else {
      isComposing = false
    }
    return NativeHostEvent(
      sessionEpoch: try requireUInt64(obj["sessionEpoch"], "event.sessionEpoch"),
      nodeId: try requireUInt64(obj["nodeId"], "event.nodeId"),
      propId: try requireUInt16(obj["propId"], "event.propId"),
      handlerToken: try requireUInt64(obj["handlerToken"], "event.handlerToken"),
      localEditSeq: localEditSeq,
      isComposing: isComposing,
      value: payload
    )
  }
}
