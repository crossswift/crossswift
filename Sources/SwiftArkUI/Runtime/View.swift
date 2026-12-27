import CrossUIBridge
import CrossUICore

public protocol View: CrossUICore.View, ArkUIElement {
  @ViewBuilder nonisolated var body: Body { get }
}

public typealias ViewBuilder = CrossUICore.ViewBuilder<CompositeFamily>
public typealias State<T> = CrossUICore.State<T>
public typealias Binding<T> = CrossUICore.Binding<T>

public enum CompositeFamily: ElementFamily {
  public typealias Element = any ArkUIElement

  public static func group(_ children: [Element]) -> Element {
    ArkUIFamily.group(children)
  }

  public static func branch(_ index: Int, _ content: Element?) -> Element {
    ArkUIFamily.branch(index, content)
  }

  public static func finish(_ element: any ArkUIElement) -> BuiltContent {
    BuiltContent(element: element)
  }
}

public struct BuiltContent: View {
  let element: any ArkUIElement

  public var body: Never { return fatalError("BuiltContent has no body") }

  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    element.emit(into: builder)
  }
}

extension View where Body: ArkUIElement {
  public func emit(into builder: NativeTreeBuilder) -> [NativeNode] {
    builder.withComponent(self) {
      body.emit(into: builder)
    }
  }
}
