import CrossUICore

/// Builds a ``View`` from a closure with 0–10 child expressions, plus
/// conditionals and loops.
///
/// The implementation follows the result-builder shape SwiftUI uses, so the
/// same `if` / `switch` / `for` forms compile. A block with several children
/// becomes a ``TupleView`` fragment; containers flatten fragments when they
/// collect their children.

/// A fragment of zero or more elements, produced by a multi-expression builder
/// block. Containers flatten it before laying out their children.

/// The zero-or-one element fragment produced by an `if` without an `else`.

/// The selected branch of a `switch` or `if`/`else` in a builder block.

/// The fragment produced by a `for` loop in a builder block.

public enum SwiftUIFamily {}

public typealias ViewBuilder = CrossUICore.ViewBuilder<SwiftUIFamily>

extension CrossUICore.ViewBuilder where Family == SwiftUIFamily {
  public static func buildFinalResult<V: View>(_ value: V) -> V {
    value
  }

  public static func buildExpression<V: View>(_ expression: V) -> V {
    expression
  }

  public static func buildBlock() -> EmptyView {
    EmptyView()
  }

  public static func buildBlock<C: View>(_ content: C) -> C {
    content
  }

  public static func buildBlock<each C: View>(_ content: repeat each C) -> TupleView {
    var children: [any View] = []
    for child in repeat each content {
      children.append(child)
    }
    return TupleView(children)
  }

  public static func buildBlock<C0: View, C1: View>(_ c0: C0, _ c1: C1) -> TupleView {
    TupleView([c0, c1])
  }

  public static func buildBlock<C0: View, C1: View, C2: View>(
    _ c0: C0, _ c1: C1, _ c2: C2
  ) -> TupleView {
    TupleView([c0, c1, c2])
  }

  public static func buildBlock<C0: View, C1: View, C2: View, C3: View>(
    _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3
  ) -> TupleView {
    TupleView([c0, c1, c2, c3])
  }

  public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View>(
    _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4
  ) -> TupleView {
    TupleView([c0, c1, c2, c3, c4])
  }

  public static func buildBlock<C0: View, C1: View, C2: View, C3: View, C4: View, C5: View>(
    _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5
  ) -> TupleView {
    TupleView([c0, c1, c2, c3, c4, c5])
  }

  public static func buildBlock<
    C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View
  >(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6) -> TupleView {
    TupleView([c0, c1, c2, c3, c4, c5, c6])
  }

  public static func buildBlock<
    C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View, C7: View
  >(
    _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7
  ) -> TupleView {
    TupleView([c0, c1, c2, c3, c4, c5, c6, c7])
  }

  public static func buildBlock<
    C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View, C7: View, C8: View
  >(
    _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8
  ) -> TupleView {
    TupleView([c0, c1, c2, c3, c4, c5, c6, c7, c8])
  }

  public static func buildBlock<
    C0: View, C1: View, C2: View, C3: View, C4: View, C5: View, C6: View, C7: View, C8: View,
    C9: View
  >(
    _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8,
    _ c9: C9
  ) -> TupleView {
    TupleView([c0, c1, c2, c3, c4, c5, c6, c7, c8, c9])
  }

  public static func buildOptional<C: View>(_ component: C?) -> OptionalView<C> {
    OptionalView(component)
  }

  public static func buildEither<T: View, F: View>(first component: T) -> _ConditionalContent<T, F>
  {
    .first(component)
  }

  public static func buildEither<T: View, F: View>(second component: F) -> _ConditionalContent<T, F>
  {
    .second(component)
  }

  public static func buildArray<C: View>(_ components: [C]) -> ArrayView<C> {
    ArrayView(components)
  }

  public static func buildLimitedAvailability<C: View>(_ component: C) -> AnyView {
    AnyView(component)
  }
}
public struct TupleView: View {
  public typealias Body = Never

  nonisolated(unsafe) private let children: [any View]

  nonisolated init(_ children: [any View]) {
    self.children = children
  }

  public var body: Never { fatalError("TupleView is a fragment") }
}
extension TupleView: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    var elements: [Element] = []
    elements.reserveCapacity(children.count)
    for (index, child) in children.enumerated() {
      elements.append(_render(child, path: path.appending(index: index)))
    }
    return Element(kind: .fragment, children: elements)
  }
}
public struct OptionalView<Content: View>: View {
  public typealias Body = Never

  nonisolated(unsafe) private let content: Content?

  nonisolated init(_ content: Content?) {
    self.content = content
  }

  public var body: Never { fatalError("OptionalView is a fragment") }
}
extension OptionalView: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    guard let content else {
      return Element(kind: .fragment, children: [])
    }
    return Element(kind: .fragment, children: [_render(content, path: path)])
  }
}
public enum _ConditionalContent<TrueContent: View, FalseContent: View>: View {
  case first(TrueContent)
  case second(FalseContent)

  public typealias Body = Never

  public var body: Never { fatalError("_ConditionalContent is a fragment") }
}
extension _ConditionalContent: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    switch self {
    case .first(let content):
      return Element(kind: .fragment, children: [_render(content, path: path)])
    case .second(let content):
      return Element(kind: .fragment, children: [_render(content, path: path)])
    }
  }
}
public struct ArrayView<Content: View>: View {
  public typealias Body = Never

  nonisolated(unsafe) private let content: [Content]

  nonisolated init(_ content: [Content]) {
    self.content = content
  }

  public var body: Never { fatalError("ArrayView is a fragment") }
}
extension ArrayView: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    Element(
      kind: .fragment,
      children: content.enumerated().map { index, child in
        _render(child, path: path.appending(index: index))
      }
    )
  }
}
