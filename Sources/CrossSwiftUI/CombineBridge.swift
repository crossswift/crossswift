#if !os(macOS)
  import Combine
  import SwiftUIRuntime

  private final class _CombineCancellableBox {
    var cancellable: AnyCancellable?
  }

  private struct _OnReceiveView<Content: SwiftUIRuntime.View, P: Combine.Publisher>: SwiftUIRuntime.View
  where P.Failure == Never {
    let content: Content
    let publisher: P
    let action: (P.Output) -> Void
    @State private var box = _CombineCancellableBox()

    var body: some SwiftUIRuntime.View {
      content
        .onAppear {
          box.cancellable = publisher.sink(receiveValue: action)
        }
        .onDisappear {
          box.cancellable?.cancel()
          box.cancellable = nil
        }
    }
  }

  extension SwiftUIRuntime.View {
    public func onReceive<P: Combine.Publisher>(
      _ publisher: P,
      perform action: @escaping (P.Output) -> Void
    ) -> some SwiftUIRuntime.View where P.Failure == Never {
      _OnReceiveView(content: self, publisher: publisher, action: action)
    }
  }

  extension SwiftUIRuntime.Published.Publisher: Combine.Publisher {
    public typealias Output = Value
    public typealias Failure = Never

    public func sink(
      receiveCompletion: @escaping (Subscribers.Completion<Never>) -> Void,
      receiveValue: @escaping (Value) -> Void
    ) -> AnyCancellable {
      AnyCancellable(_subscribe(receiveValue))
    }
  }

  extension SwiftUIRuntime.ObservableObjectPublisher: Combine.Publisher {
    public typealias Output = Void
    public typealias Failure = Never

    public func sink(
      receiveCompletion: @escaping (Subscribers.Completion<Never>) -> Void,
      receiveValue: @escaping (()) -> Void
    ) -> AnyCancellable {
      AnyCancellable(_subscribe { receiveValue(()) })
    }
  }
#endif
