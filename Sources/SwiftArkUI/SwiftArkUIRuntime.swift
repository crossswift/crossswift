@_exported import CrossNativeToolkitCore

/// Ordered, duplicate-preserving ArkUI chained attribute modifier chain.
public struct ArkUIModifier {
  public var chain: NativeModifierChain

  public init(chain: NativeModifierChain = .empty) {
    self.chain = chain
  }

  public static var empty: ArkUIModifier { ArkUIModifier() }

  public var isEmpty: Bool { chain.isEmpty }

  public func appending(modifierId: UInt16, args: [NativeValue] = []) -> ArkUIModifier {
    ArkUIModifier(chain: chain.appending(modifierId: modifierId, args: args))
  }

  public func appendingHandler(
    modifierId: UInt16,
    leadingArgs: [NativeValue] = [],
    handler: @escaping (NativeHostEvent) -> Void
  ) -> ArkUIModifier {
    ArkUIModifier(
      chain: chain.appendingHandler(
        modifierId: modifierId,
        leadingArgs: leadingArgs,
        handler: handler
      )
    )
  }

  public func merged(with other: ArkUIModifier) -> ArkUIModifier {
    ArkUIModifier(chain: chain.merged(with: other.chain))
  }
}

/// Core protocol conformed to by every generated and hand-written `SwiftArkUI` component.
public protocol ArkUIElement {
  func emit(into builder: NativeTreeBuilder) -> [NativeNode]
}

public extension ArkUIElement {
  /// Appends an ordered `ArkUIModifier` chain onto the emitted node(s) without
  /// altering their deterministic `nodeId`.
  func modifier(_ modifier: ArkUIModifier) -> ModifiedArkUIElement<Self> {
    ModifiedArkUIElement(content: self, modifier: modifier)
  }

  /// Assigns an explicit stable key independent of sibling index (for lists
  /// and reordered subtrees).
  func key(_ key: String) -> KeyedArkUIElement<Self> {
    KeyedArkUIElement(key: key, content: self)
  }
}

public struct EmptyArkUIElement: ArkUIElement {
  public init() {}

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    []
  }
}

public struct ArkUIGroup: ArkUIElement {
  public let elements: [any ArkUIElement]

  public init(_ elements: [any ArkUIElement]) {
    self.elements = elements
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    var result: [NativeNode] = []
    for element in elements {
      result.append(contentsOf: element.emit(into: builder))
    }
    return result
  }
}

public struct OptionalArkUIElement: ArkUIElement {
  public let content: (any ArkUIElement)?

  public init(_ content: (any ArkUIElement)?) {
    self.content = content
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    if let content {
      return builder.withBranch(0) { content.emit(into: builder) }
    } else {
      builder.consumeEmptySlot()
      return []
    }
  }
}

public struct ConditionalArkUIElement: ArkUIElement {
  public let branch: Int
  public let content: any ArkUIElement

  public init(branch: Int, content: any ArkUIElement) {
    self.branch = branch
    self.content = content
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withBranch(branch) {
      content.emit(into: builder)
    }
  }
}

public struct ModifiedArkUIElement<Content: ArkUIElement>: ArkUIElement {
  public let content: Content
  public let modifier: ArkUIModifier

  public init(content: Content, modifier: ArkUIModifier) {
    self.content = content
    self.modifier = modifier
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    let nodes = content.emit(into: builder)
    return builder.appendModifiers(modifier.chain, to: nodes)
  }
}

public struct KeyedArkUIElement<Content: ArkUIElement>: ArkUIElement {
  public let key: String
  public let content: Content

  public init(key: String, content: Content) {
    self.key = key
    self.content = content
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withKey(key) {
      content.emit(into: builder)
    }
  }
}

@resultBuilder
public enum ArkUIBuilder {
  public static func buildExpression<E: ArkUIElement>(_ expression: E) -> any ArkUIElement {
    expression
  }

  public static func buildExpression(_ expression: any ArkUIElement) -> any ArkUIElement {
    expression
  }

  public static func buildBlock(_ components: any ArkUIElement...) -> ArkUIGroup {
    ArkUIGroup(components)
  }

  public static func buildOptional(_ component: (any ArkUIElement)?) -> OptionalArkUIElement {
    OptionalArkUIElement(component)
  }

  public static func buildEither(first component: any ArkUIElement) -> ConditionalArkUIElement {
    ConditionalArkUIElement(branch: 0, content: component)
  }

  public static func buildEither(second component: any ArkUIElement) -> ConditionalArkUIElement {
    ConditionalArkUIElement(branch: 1, content: component)
  }

  public static func buildArray(_ components: [any ArkUIElement]) -> ArkUIGroup {
    ArkUIGroup(components)
  }

  public static func buildLimitedAvailability(
    _ component: any ArkUIElement
  ) -> any ArkUIElement {
    component
  }
}

/// Hand-written Channel-B vector escape hatch leaf for HarmonyOS ArkUI.
/// Renders via native ArkUI `Path` scaled by `vp2px(1)` with inherited
/// foreground color (`currentContentColor`) and optional `autoMirrorInRTL`;
/// strictly a leaf node with no children.
public struct ArkVectorIcon: ArkUIElement {
  public let payload: VectorLeafPayload
  public let size: Double
  public let contentDescription: String?
  public let modifier: ArkUIModifier

  public init(
    payload: VectorLeafPayload,
    size: Double = 24,
    contentDescription: String? = nil,
    modifier: ArkUIModifier = .empty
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
    modifier: ArkUIModifier = .empty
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
      NativeProp(propId: ArkUIPropID.vectorPayload, value: .vector(payload)),
      NativeProp(propId: ArkUIPropID.size, value: .double(size)),
    ]
    if let contentDescription {
      props.append(
        NativeProp(
          propId: ArkUIPropID.contentDescription,
          value: .string(contentDescription)
        )
      )
    }
    let node = builder.emitNode(
      kindId: ArkUIKindID.vectorIcon,
      props: props,
      modifiers: modifier.chain
    )
    return [node]
  }
}

/// Convenience session binding a `SwiftArkUI` root closure to `ArkUISchema.schema`.
public final class ArkUISession {
  public let core: NativeToolkitSession

  public init(@ArkUIBuilder root: @escaping () -> any ArkUIElement) {
    self.core = NativeToolkitSession(schema: ArkUISchema.schema) { builder in
      let nodes = root().emit(into: builder)
      return nodes.first ?? builder.emitNode(kindId: 0)
    }
  }

  public var schema: ToolkitSchema { core.schema }
  public var sessionEpoch: UInt64 { core.sessionEpoch }
  public var terminated: Bool { core.terminated }
  public var currentRoot: NativeNode? { core.currentRoot }

  public func validateHandshake(hostSchema: ToolkitSchema) throws {
    try core.validateHandshake(hostSchema: hostSchema)
  }

  public func markDirty() {
    core.markDirty()
  }

  public func requestForceOverride(nodeId: UInt64, propId: UInt16) {
    core.requestForceOverride(nodeId: nodeId, propId: propId)
  }

  public func beginNewSessionEpoch() {
    core.beginNewSessionEpoch()
  }

  public func render(forceFull: Bool = false) -> NativeCommitBatch {
    core.render(forceFull: forceFull)
  }

  public func encodeBatchJSON(_ batch: NativeCommitBatch) -> String {
    core.encodeBatchJSON(batch)
  }

  @discardableResult
  public func dispatchEvent(_ event: NativeHostEvent) -> Bool {
    core.dispatchEvent(event)
  }

  @discardableResult
  public func dispatchEventJSON(_ json: String) throws -> Bool {
    try core.dispatchEventJSON(json)
  }
}
