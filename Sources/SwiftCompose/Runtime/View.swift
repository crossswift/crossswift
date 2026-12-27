import CrossUIBridge
import CrossUICore

public protocol View: CrossUICore.View, ComposeElement {
  @ViewBuilder nonisolated var body: Body { get }
}

public typealias ViewBuilder = CrossUICore.ViewBuilder<CompositeFamily>
public typealias State<T> = CrossUICore.State<T>
public typealias Binding<T> = CrossUICore.Binding<T>

public enum CompositeFamily: ElementFamily {
  public typealias Element = any ComposeElement

  public static func group(_ children: [Element]) -> Element {
    ComposeFamily.group(children)
  }

  public static func branch(_ index: Int, _ content: Element?) -> Element {
    ComposeFamily.branch(index, content)
  }

  public static func finish(_ element: any ComposeElement) -> BuiltContent {
    BuiltContent(element: element)
  }
}

public struct BuiltContent: View {
  let element: any ComposeElement

  public var body: Never { return fatalError("BuiltContent has no body") }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    element.emit(into: builder)
  }
}

extension View where Body: ComposeElement {
  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withComponent(self) {
      body.emit(into: builder)
    }
  }
}
