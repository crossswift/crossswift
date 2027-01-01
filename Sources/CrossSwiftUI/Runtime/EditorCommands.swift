// Editor commands for text inputs: a platform-neutral mapping from recorded
// key events to editing intents, an `isComposing` flag driven by NativeAPI's
// view and window events, and paste requests routed through the handler.
//
// The host's TextField consumes these commands through `.onEditorCommand`;
// Apple platforms keep the system text field, which handles them itself.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// An editing intent recognised from a key event while a text input has
  /// focus. Events produced while an input method composes text never map to
  /// a command.
  public enum EditorCommand: Equatable, Sendable {
    /// Return without modifiers.
    case submit
    /// Return with the primary modifier (Command or Control).
    case metaSubmit
    /// Escape.
    case cancel
    /// Backspace or Delete without modifiers.
    case erase
    /// Up or Down without modifiers.
    case up, down
    /// Tab, Shift-Tab and Option/Alt-Tab.
    case tab, backtab, insertTab
    /// The platform paste shortcut.
    case paste

    /// The command for a recorded key event, or `nil` when the event is not
    /// an editing command or `composing` is true.
    public init?(_ action: RecordedShortcutAction, composing: Bool) {
      guard !composing else { return nil }
      switch action {
      case .cancel:
        self = .cancel
      case .clear:
        self = .erase
      case .recorded(let key):
        let mods = key.modifiers.intersection([.meta, .alt, .shift, .ctrl])
        switch key.key {
        case "return", "enter":
          if mods.isEmpty {
            self = .submit
          } else if mods == .meta || mods == .ctrl {
            self = .metaSubmit
          } else {
            return nil
          }
        case "up" where mods.isEmpty:
          self = .up
        case "down" where mods.isEmpty:
          self = .down
        case "tab":
          if mods.isEmpty {
            self = .tab
          } else if mods == .shift {
            self = .backtab
          } else if mods == .alt {
            self = .insertTab
          } else {
            return nil
          }
        case "backtab" where mods.isEmpty || mods == .shift:
          self = .backtab
        case "v" where Self.pasteModifiers.contains(mods):
          self = .paste
        default:
          return nil
        }
      case .other(_, let keyDown, let modifiers, let characters):
        guard keyDown else { return nil }
        let mods = modifiers.intersection([.meta, .alt, .shift, .ctrl])
        if characters == "\u{19}", mods.isEmpty || mods == .shift {
          self = .backtab
        } else if characters == "\u{16}", mods == .ctrl || mods == [.ctrl, .shift] {
          self = .paste
        } else {
          return nil
        }
      }
    }

    /// Modifier sets that mean "paste" with a letter key.
    static let pasteModifiers: Set<ModifierKey> = [
      [.meta], [.ctrl], [.meta, .shift], [.ctrl, .shift], [.meta, .alt, .shift],
    ]

    /// Whether `window` currently composes text through an input method, so
    /// key events belong to the composition rather than to an editor command.
    public static func isComposing(in window: NativeAPI.Window) -> Bool {
      window.isTextComposing || (window.contentView?.isComposing ?? false)
    }
  }

  /// Observes a window's content view for editor commands while a text input
  /// has focus: routes paste requests through `action`, reports the window's
  /// composing state through `onComposingChange` and records key events
  /// through `WindowShortcutRecorder`.
  @MainActor
  public final class EditorCommandObserver: CrossSwiftUIRuntime.ObservableObject {
    /// Handles a command; returns `true` when the event was consumed.
    public var action: ((EditorCommand) -> Bool)?
    public var onComposingChange: ((Bool) -> Void)?

    private var observedWindow: NativeAPI.Window?
    private var observedView: NativeAPI.View?
    private var viewListenerId: ListenerId?
    private var windowListenerId: ListenerId?
    private var compositionTimer: RunLoopTimer?
    private var syncPending = false
    private var lastComposing = false

    public init() {}

    /// Starts observing `target`, or stops when `target` is `nil`.
    public func start(in target: NativeAPI.Window?, tracksComposing: Bool) {
      stop(resetComposing: false)
      guard let target else {
        publishComposing(false)
        return
      }
      observedWindow = target
      if let contentView = target.contentView {
        observedView = contentView
        viewListenerId = contentView.addListener { [weak self] event in
          guard let self else { return }
          switch event {
          case .textViewPasteRequested(_, let request):
            guard !EditorCommand.isComposing(in: target), self.action?(.paste) == true else { return }
            _ = request?.cancel()
          case .key, .textFieldChanged, .textViewChanged, .focused, .blurred:
            if tracksComposing {
              self.scheduleComposingSync()
            }
          default:
            break
          }
        }
      }
      windowListenerId = target.addListener { [weak self] event in
        guard let self else { return }
        switch event {
        case .blurred, .resignedKey, .closed:
          self.publishComposing(false)
        default:
          break
        }
      }
      if tracksComposing {
        publishComposing(EditorCommand.isComposing(in: target))
      }
    }

    /// Stops observing. Pass `resetComposing: false` to keep the last
    /// reported composing state while switching windows.
    public func stop(resetComposing: Bool = true) {
      compositionTimer?.invalidate()
      compositionTimer = nil
      syncPending = false
      if let id = viewListenerId {
        _ = observedView?.removeListener(id)
        viewListenerId = nil
      }
      if let view = observedView {
        observedView = nil
        view.dispose()
      }
      if let id = windowListenerId {
        _ = observedWindow?.removeListener(id)
        windowListenerId = nil
      }
      observedWindow = nil
      if resetComposing {
        publishComposing(false)
      }
    }

    /// Re-reads the composing state now and once more after the current
    /// event has settled, because the input method updates it after the
    /// key event is delivered.
    public func scheduleComposingSync() {
      guard onComposingChange != nil, let target = observedWindow else { return }
      publishComposing(EditorCommand.isComposing(in: target))
      guard !syncPending else { return }
      syncPending = true
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.syncPending = false
        guard let window = self.observedWindow else { return }
        self.publishComposing(EditorCommand.isComposing(in: window))
      }
    }

    private func publishComposing(_ composing: Bool) {
      if composing != lastComposing {
        lastComposing = composing
        onComposingChange?(composing)
      }
      if composing {
        if compositionTimer == nil, onComposingChange != nil {
          compositionTimer = RunLoopTimer(milliseconds: 100) { [weak self] in
            guard let self, let window = self.observedWindow else { return }
            self.publishComposing(EditorCommand.isComposing(in: window))
          }
        }
      } else if let timer = compositionTimer {
        timer.invalidate()
        compositionTimer = nil
      }
    }

    deinit {
      let view = observedView
      let viewID = viewListenerId
      let window = observedWindow
      let windowID = windowListenerId
      Task { @MainActor in
        if let viewID { _ = view?.removeListener(viewID) }
        if let windowID { _ = window?.removeListener(windowID) }
        view?.dispose()
      }
    }
  }

  /// One place that ties `WindowShortcutRecorder`, `EditorCommandObserver`
  /// and a handler together, shared by both hosts' `.onEditorCommand`.
  @MainActor
  final class EditorCommandSession: CrossSwiftUIRuntime.ObservableObject {
    let recorder = WindowShortcutRecorder()
    let observer = EditorCommandObserver()

    /// Starts observing `target`. `composing` receives the window's
    /// composing state when non-`nil`; `handle` returns `true` to consume.
    func start(
      in target: NativeAPI.Window?,
      composing: CrossSwiftUIRuntime.Binding<Bool>?,
      handle: @escaping (EditorCommand) -> Bool
    ) {
      guard let target else {
        stop()
        return
      }
      let tracksComposing = composing != nil
      observer.action = handle
      observer.onComposingChange = composing.map { binding in
        { value in
          if binding.wrappedValue != value {
            binding.wrappedValue = value
          }
        }
      }
      observer.start(in: target, tracksComposing: tracksComposing)
      recorder.start(in: target, stopOnBlur: false) { [weak observer] action in
        let isComposing = EditorCommand.isComposing(in: target)
        if tracksComposing {
          observer?.scheduleComposingSync()
        }
        guard let command = EditorCommand(action, composing: isComposing),
          observer?.action?(command) == true
        else { return .passThrough }
        return .consume
      }
    }

    func stop() {
      recorder.stop()
      observer.stop()
      observer.action = nil
      observer.onComposingChange = nil
    }
  }
#endif

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  private struct EditorCommandListener: CrossSwiftUIRuntime.View {
    let composing: CrossSwiftUIRuntime.Binding<Bool>?
    let handle: (EditorCommand) -> Bool

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var host = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var session = EditorCommandSession()

    var body: some CrossSwiftUIRuntime.View {
      let target = host.window ?? window
      CrossSwiftUIRuntime.Color.clear
        .nativeWindowAnchor(host)
        .onAppear { listen(in: target ?? host.window ?? HostWindowInput.focusedWindow) }
        .onChange(of: target?.id) { _ in listen(in: target) }
        .onDisappear { session.stop() }
    }

    private func listen(in target: NativeAPI.Window?) {
      session.start(in: target, composing: composing, handle: handle)
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Runs `handler` for editor commands typed while this view's window has
    /// a focused text input and `active` is true.
    ///
    /// Commands are recognised from NativeAPI key and paste events; events
    /// produced while an input method composes text are ignored, and
    /// `isComposing` tracks that state so placeholders and suggestions can
    /// react to it. `handler` returns `true` to consume the event.
    public func onEditorCommand(
      active: Bool,
      isComposing: CrossSwiftUIRuntime.Binding<Bool>? = nil,
      _ handler: @escaping (EditorCommand) -> Bool
    ) -> some CrossSwiftUIRuntime.View {
      background {
        if active {
          EditorCommandListener(composing: isComposing, handle: handler)
        }
      }
    }
  }
#endif
