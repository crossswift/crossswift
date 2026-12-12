/// A vertical stack: children top to bottom, separated by `spacing`.
public struct VStack<Content: View>: View {
  public typealias Body = Never

  public let alignment: HorizontalAlignment
  public let spacing: Double
  public let content: Content

  public init(
    alignment: HorizontalAlignment = .center,
    spacing: Double? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing ?? 8
    self.content = content()
  }

  public var body: Never { fatalError("VStack is a primitive view") }
}

private enum EnclosingStackAxisKey: EnvironmentKey {
  static let defaultValue: Axis = .vertical
}

extension EnvironmentValues {
  package var enclosingStackAxis: Axis {
    get { self[EnclosingStackAxisKey.self] }
    set { self[EnclosingStackAxisKey.self] = newValue }
  }
}

extension VStack: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    let saved = EnvironmentValues.current.enclosingStackAxis
    let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
    let savedLazyKey = EnvironmentValues.current.lazyStackKey
    EnvironmentValues.current.enclosingStackAxis = .vertical
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    defer {
      EnvironmentValues.current.enclosingStackAxis = saved
      EnvironmentValues.current.lazyContainerContext = savedLazyCtx
      EnvironmentValues.current.lazyStackKey = savedLazyKey
    }
    let contentElement = _render(content, path: path)
    var props = NodeProps()
    props.spacing = spacing
    props.horizontalAlignment = alignment
    return Element(
      kind: .container(.vertical),
      props: props,
      children: EvaluationGraph.active?.joinStackChildren(contentElement) ?? flattenChildren(contentElement)
    )
  }
}

/// A horizontal stack: children left to right, separated by `spacing`.
public struct HStack<Content: View>: View {
  public typealias Body = Never

  public let alignment: VerticalAlignment
  public let spacing: Double
  public let content: Content

  public init(
    alignment: VerticalAlignment = .center,
    spacing: Double? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.alignment = alignment
    self.spacing = spacing ?? 8
    self.content = content()
  }

  public var body: Never { fatalError("HStack is a primitive view") }
}

extension HStack: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    let saved = EnvironmentValues.current.enclosingStackAxis
    let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
    let savedLazyKey = EnvironmentValues.current.lazyStackKey
    EnvironmentValues.current.enclosingStackAxis = .horizontal
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    defer {
      EnvironmentValues.current.enclosingStackAxis = saved
      EnvironmentValues.current.lazyContainerContext = savedLazyCtx
      EnvironmentValues.current.lazyStackKey = savedLazyKey
    }
    let contentElement = _render(content, path: path)
    var props = NodeProps()
    props.spacing = spacing
    props.verticalAlignment = alignment
    return Element(
      kind: .container(.horizontal),
      props: props,
      children: EvaluationGraph.active?.joinStackChildren(contentElement) ?? flattenChildren(contentElement)
    )
  }
}
