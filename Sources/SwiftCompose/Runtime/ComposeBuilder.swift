import CrossUIBridge

public typealias ComposeBuilder = ElementBuilder<ComposeFamily>

public enum ComposeFamily: ElementFamily {
  public typealias Element = any ComposeElement

  public static func group(_ children: [Element]) -> Element { ComposeGroup(children) }

  public static func branch(_ index: Int, _ content: Element?) -> Element {
    ComposeBranch(branch: Branch(index, content))
  }
}

private struct ComposeBranch: ComposeElement {
  let branch: Branch
  func emit(into builder: NativeTreeBuilder) -> [NativeNode] { branch.emit(into: builder) }
}
