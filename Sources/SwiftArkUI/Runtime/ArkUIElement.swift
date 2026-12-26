@_exported import CrossUIBridge

public protocol ArkUIElement: BridgeElement {}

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

public typealias ModifiedArkUIElement<Content: ArkUIElement> = ModifiedElement<Content, ArkUISchema>
public typealias KeyedArkUIElement<Content: ArkUIElement> = KeyedElement<Content>

extension ModifiedElement: ArkUIElement where Content: ArkUIElement, Domain == ArkUISchema {}
extension KeyedElement: ArkUIElement where Content: ArkUIElement {}
