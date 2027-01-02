#if NATIVEAPI_WASI_WEB || NATIVEAPI_ANDROID || ((os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android))
  import CrossSwiftUIRuntime
  import NativeAPI

  @MainActor
  private final class _EditorCommandObserverHolder: CrossSwiftUIRuntime.ObservableObject {
    let observer = WindowEditorCommandObserver()
  }

  private struct _EditorCommandListener: CrossSwiftUIRuntime.View {
    let window: NativeAPI.Window?
    let composing: CrossSwiftUIRuntime.Binding<Bool>?
    let perform: (NativeEditorCommand) -> Bool
    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var environmentWindow
    @CrossSwiftUIRuntime.StateObject private var host = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var recorder = WindowShortcutRecorder()
    @CrossSwiftUIRuntime.StateObject private var holder = _EditorCommandObserverHolder()

    var body: some CrossSwiftUIRuntime.View {
      let target = host.window ?? window ?? environmentWindow
      let observer = holder.observer
      let _ = observer.onCommand = perform
      let _ = observer.onComposingChange = composing.map { binding in
        { value in
          if binding.wrappedValue != value {
            binding.wrappedValue = value
          }
        }
      }
      CrossSwiftUIRuntime.Color.clear
        .nativeWindowAnchor(host)
        .onAppear {
          listen(in: target ?? host.window ?? WindowEditorCommandObserver.focusedWindow)
        }
        .onChange(of: target?.id) { _ in listen(in: target) }
        .onDisappear {
          recorder.stop()
          observer.stop()
          observer.onCommand = nil
          observer.onComposingChange = nil
        }
    }

    private func listen(in target: NativeAPI.Window?) {
      let observer = holder.observer
      guard let target else {
        recorder.stop()
        observer.stop()
        return
      }
      let tracksComposing = composing != nil
      observer.start(in: target, tracksComposing: tracksComposing)
      recorder.start(in: target, stopOnBlur: false) { [weak observer] action in
        guard let observer else { return .passThrough }
        return observer.handleShortcutAction(action, in: target, tracksComposing: tracksComposing)
      }
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Intercepts high-level editor commands and IME composition state in the
    /// owning `NativeAPI.Window` while `active` is `true`.
    public func onEditorCommand(
      active: Bool = true,
      in window: NativeAPI.Window? = nil,
      composing: CrossSwiftUIRuntime.Binding<Bool>? = nil,
      perform action: @escaping (NativeEditorCommand) -> Bool
    ) -> some CrossSwiftUIRuntime.View {
      // A conditional background shifts the flattened child index of the
      // editor on focus changes. Keep the native text widget, selection and
      // any open edit menu alive by mounting the listener after the editor.
      overlay {
        if active {
          _EditorCommandListener(window: window, composing: composing, perform: action)
            .allowsHitTesting(false)
        }
      }
    }
  }
#endif
