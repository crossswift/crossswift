import CrossUIBridge

public typealias ArkUIBuilder = ElementBuilder<ArkUIFamily>

public enum ArkUIFamily: ElementFamily {
  public typealias Element = any ArkUIElement

  public static func group(_ children: [Element]) -> Element { ArkUIGroup(children) }

  public static func branch(_ index: Int, _ content: Element?) -> Element {
    ArkUIBranch(branch: Branch(index, content))
  }
}

private struct ArkUIBranch: ArkUIElement {
  let branch: Branch
  func emit(into builder: NativeTreeBuilder) -> [NativeNode] { branch.emit(into: builder) }
}
