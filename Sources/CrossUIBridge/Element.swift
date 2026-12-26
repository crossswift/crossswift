/// Shared emission contract. Frameworks refine this with their own element protocols.
public protocol BridgeElement {
  func emit(into builder: NativeTreeBuilder) -> [NativeNode]
}

/// A branch that preserves the structural slot even when no child is present.
public struct Branch {
  private let index: Int
  private let content: (any BridgeElement)?

  public init(_ index: Int, _ content: (any BridgeElement)?) {
    self.index = index
    self.content = content
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    guard let content else {
      builder.consumeEmptySlot()
      return []
    }
    return builder.withBranch(index) { content.emit(into: builder) }
  }
}

public struct ModifiedElement<Content: BridgeElement, Domain>: BridgeElement {
  public let content: Content
  public let modifier: BridgeModifier<Domain>

  public init(content: Content, modifier: BridgeModifier<Domain>) {
    self.content = content
    self.modifier = modifier
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.appendModifiers(modifier.chain, to: content.emit(into: builder))
  }
}

public struct KeyedElement<Content: BridgeElement>: BridgeElement {
  public let key: String
  public let content: Content

  public init(key: String, content: Content) {
    self.key = key
    self.content = content
  }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withKey(key) { content.emit(into: builder) }
  }
}
