#if !os(macOS)
  import Combine
  import CrossSwiftUIRuntime

  private final class _CombineCancellableBox {
    var cancellable: AnyCancellable?
  }

  private struct _OnReceiveView<Content: CrossSwiftUIRuntime.View, P: Combine.Publisher>: CrossSwiftUIRuntime.View
  where P.Failure == Never {
    let content: Content
    let publisher: P
    let action: (P.Output) -> Void
    @State private var box = _CombineCancellableBox()

    var body: some CrossSwiftUIRuntime.View {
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

  extension CrossSwiftUIRuntime.View {
    public func onReceive<P: Combine.Publisher>(
      _ publisher: P,
      perform action: @escaping (P.Output) -> Void
    ) -> some CrossSwiftUIRuntime.View where P.Failure == Never {
      _OnReceiveView(content: self, publisher: publisher, action: action)
    }
  }

  extension CrossSwiftUIRuntime.Published.Publisher: Combine.Publisher {
    public typealias Output = Value
    public typealias Failure = Never

    public func sink(
      receiveCompletion: @escaping (Subscribers.Completion<Never>) -> Void,
      receiveValue: @escaping (Value) -> Void
    ) -> AnyCancellable {
      AnyCancellable(_subscribe(receiveValue))
    }
  }

  extension CrossSwiftUIRuntime.ObservableObjectPublisher: Combine.Publisher {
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
