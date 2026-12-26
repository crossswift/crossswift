@_exported import CrossUIBridge

public protocol ComposeElement: BridgeElement {}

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

public typealias ModifiedComposeElement<Content: ComposeElement> = ModifiedElement<Content, ComposeSchema>
public typealias KeyedComposeElement<Content: ComposeElement> = KeyedElement<Content>

extension ModifiedElement: ComposeElement where Content: ComposeElement, Domain == ComposeSchema {}
extension KeyedElement: ComposeElement where Content: ComposeElement {}
