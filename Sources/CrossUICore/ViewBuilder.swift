/// Each framework supplies its own existential, group, branch, and output constructors.
/// This keeps SwiftCompose, SwiftArkUI, and SwiftUI trees statically disjoint at compile time.
public protocol ElementFamily {
  associatedtype Element
  associatedtype Output = Element
  static func finish(_ element: Element) -> Output
  static func group(_ children: [Element]) -> Element
  static func branch(_ index: Int, _ content: Element?) -> Element
}

extension ElementFamily where Element == Output {
  public static func finish(_ element: Element) -> Output { element }
}

/// Generic declarative result builder parameterized by a framework's element family.
@resultBuilder
public enum ViewBuilder<Family> {}

extension ViewBuilder where Family: ElementFamily {
  public typealias Element = Family.Element

  public static func buildFinalResult(_ value: Element) -> Family.Output { Family.finish(value) }

  public static func buildExpression(_ value: Element) -> Element { value }
  public static func buildBlock(_ children: Element...) -> Element { Family.group(children) }
  public static func buildOptional(_ child: Element?) -> Element { Family.branch(0, child) }
  public static func buildEither(first child: Element) -> Element { Family.branch(0, child) }
  public static func buildEither(second child: Element) -> Element { Family.branch(1, child) }
  public static func buildArray(_ children: [Element]) -> Element { Family.group(children) }
  public static func buildLimitedAvailability(_ child: Element) -> Element { child }
}
