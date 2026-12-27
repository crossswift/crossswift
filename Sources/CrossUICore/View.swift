/// Shared recursive declarative view contract refined by `CrossSwiftUIRuntime`,
/// `SwiftCompose`, and `SwiftArkUI`.
public protocol View {
  associatedtype Body: View
  @MainActor var body: Body { get }
}

extension Never: View {
  public typealias Body = Never
  public var body: Never { switch self {} }
}
