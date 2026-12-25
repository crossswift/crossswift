@_exported import CrossNativeToolkitCore

/// Ordered, duplicate-preserving Jetpack Compose modifier chain.
public struct ComposeModifier {
  public var chain: NativeModifierChain

  public init(chain: NativeModifierChain = .empty) {
    self.chain = chain
  }

  public static var empty: ComposeModifier { ComposeModifier() }

  public var isEmpty: Bool { chain.isEmpty }

  public func appending(modifierId: UInt16, args: [NativeValue] = []) -> ComposeModifier {
    ComposeModifier(chain: chain.appending(modifierId: modifierId, args: args))
  }

  public func appendingHandler(
    modifierId: UInt16,
    leadingArgs: [NativeValue] = [],
    handler: @escaping (NativeHostEvent) -> Void
  ) -> ComposeModifier {
    ComposeModifier(
      chain: chain.appendingHandler(
        modifierId: modifierId,
        leadingArgs: leadingArgs,
        handler: handler
      )
    )
  }

  public func merged(with other: ComposeModifier) -> ComposeModifier {
    ComposeModifier(chain: chain.merged(with: other.chain))
  }
}

/// Core protocol conformed to by every generated and hand-written `SwiftCompose` component.
public protocol ComposeElement {
  func emit(into builder: NativeTreeBuilder) -> [NativeNode]
}

public extension ComposeElement {
  /// Appends an ordered `ComposeModifier` chain onto the emitted node(s) without
  /// altering their deterministic `nodeId`.
  func modifier(_ modifier: ComposeModifier) -> ModifiedComposeElement<Self> {
    ModifiedComposeElement(content: self, modifier: modifier)
  }

  /// Assigns an explicit stable key independent of sibling index (for lazy lists
  /// and reordered subtrees).
  func key(_ key: String) -> KeyedComposeElement<Self> {
    KeyedComposeElement(key: key, content: self)
  }
}

public struct EmptyComposeElement: ComposeElement {
  public init() {}

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    []
  }
}

public struct ComposeGroup: ComposeElement {
  public let elements: [any ComposeElement]

  public init(_ elements: [any ComposeElement]) {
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

public struct OptionalComposeElement: ComposeElement {
  public let content: (any ComposeElement)?

  public init(_ content: (any ComposeElement)?) {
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

public struct ConditionalComposeElement: ComposeElement {
  public let branch: Int
  public let content: any ComposeElement

  public init(branch: Int, content: any ComposeElement) {
    self.branch = branch
    self.content = content
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withBranch(branch) {
      content.emit(into: builder)
    }
  }
}

public struct ModifiedComposeElement<Content: ComposeElement>: ComposeElement {
  public let content: Content
  public let modifier: ComposeModifier

  public init(content: Content, modifier: ComposeModifier) {
    self.content = content
    self.modifier = modifier
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    let nodes = content.emit(into: builder)
    return builder.appendModifiers(modifier.chain, to: nodes)
  }
}

public struct KeyedComposeElement<Content: ComposeElement>: ComposeElement {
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
public enum ComposeBuilder {
  public static func buildExpression<E: ComposeElement>(_ expression: E) -> any ComposeElement {
    expression
  }

  public static func buildExpression(_ expression: any ComposeElement) -> any ComposeElement {
    expression
  }

  public static func buildBlock(_ components: any ComposeElement...) -> ComposeGroup {
    ComposeGroup(components)
  }

  public static func buildOptional(_ component: (any ComposeElement)?) -> OptionalComposeElement {
    OptionalComposeElement(component)
  }

  public static func buildEither(first component: any ComposeElement) -> ConditionalComposeElement {
    ConditionalComposeElement(branch: 0, content: component)
  }

  public static func buildEither(second component: any ComposeElement) -> ConditionalComposeElement {
    ConditionalComposeElement(branch: 1, content: component)
  }

  public static func buildArray(_ components: [any ComposeElement]) -> ComposeGroup {
    ComposeGroup(components)
  }

  public static func buildLimitedAvailability(
    _ component: any ComposeElement
  ) -> any ComposeElement {
    component
  }
}

/// Hand-written Channel-B vector escape hatch leaf for Jetpack Compose.
/// Renders via native Compose `Canvas` with `LocalContentColor.current` and
/// optional `autoMirrorInRTL`; strictly a leaf node with no children.
public struct M3VectorIcon: ComposeElement {
  public let payload: VectorLeafPayload
  public let size: Double
  public let contentDescription: String?
  public let modifier: ComposeModifier

  public init(
    payload: VectorLeafPayload,
    size: Double = 24,
    contentDescription: String? = nil,
    modifier: ComposeModifier = .empty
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
    modifier: ComposeModifier = .empty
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
      NativeProp(propId: ComposePropID.vectorPayload, value: .vector(payload)),
      NativeProp(propId: ComposePropID.size, value: .double(size)),
    ]
    if let contentDescription {
      props.append(
        NativeProp(
          propId: ComposePropID.contentDescription,
          value: .string(contentDescription)
        )
      )
    }
    let node = builder.emitNode(
      kindId: ComposeKindID.vectorIcon,
      props: props,
      modifiers: modifier.chain
    )
    return [node]
  }
}

/// Convenience session binding a `SwiftCompose` root closure to `ComposeSchema.schema`.
public final class ComposeSession {
  public let core: NativeToolkitSession

  public init(@ComposeBuilder root: @escaping () -> any ComposeElement) {
    self.core = NativeToolkitSession(schema: ComposeSchema.schema) { builder in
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
