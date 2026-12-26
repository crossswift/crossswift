/// Each framework supplies its own existential, group and branch constructors.
/// This keeps SwiftCompose and SwiftArkUI trees statically disjoint.
public protocol ElementFamily {
  associatedtype Element
  static func group(_ children: [Element]) -> Element
  static func branch(_ index: Int, _ content: Element?) -> Element
}

@resultBuilder
public enum ElementBuilder<Family: ElementFamily> {
  public typealias Element = Family.Element

  public static func buildExpression(_ value: Element) -> Element { value }
  public static func buildBlock(_ children: Element...) -> Element { Family.group(children) }
  public static func buildOptional(_ child: Element?) -> Element { Family.branch(0, child) }
  public static func buildEither(first child: Element) -> Element { Family.branch(0, child) }
  public static func buildEither(second child: Element) -> Element { Family.branch(1, child) }
  public static func buildArray(_ children: [Element]) -> Element { Family.group(children) }
  public static func buildLimitedAvailability(_ child: Element) -> Element { child }
}
