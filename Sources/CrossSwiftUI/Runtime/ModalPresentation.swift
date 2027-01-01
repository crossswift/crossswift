// Modal presentation: keep the presenting content disabled and inert, save
// and restore the window's focus around the presentation, and dismiss on
// Escape unless an input method is composing text.
//
// The primitive hosts arbitrary overlay content; a design system supplies the
// scrim, dialog chrome and focus ring.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Saves a window's focus across a modal presentation.
  ///
  /// The focus token stays paired with the window it came from, so the
  /// restored view is the one that had focus even if the active window
  /// changed while the presentation was up.
  @MainActor
  public final class ModalFocusRestorer {
    private var saved: (window: NativeAPI.Window, id: WindowFocusId)?

    public init() {}

    /// Saves the focused view of the focused window, if any, then clears focus.
    public func captureAndClearFocus() {
      captureAndClearFocus(in: HostWindowInput.focusedWindow)
    }

    /// Saves the focused view of `window`, then clears its focus.
    public func captureAndClearFocus(in window: NativeAPI.Window?) {
      if let saved { _ = saved.window.discardSavedFocus(saved.id) }
      saved = nil
      guard let window else { return }
      let id = window.saveFocus()
      if id != 0 { saved = (window, id) }
      window.clearFocus()
    }

    /// Restores the saved focus, if any.
    public func restoreFocus() {
      guard let saved else { return }
      self.saved = nil
      _ = saved.window.restoreFocus(saved.id)
    }

    /// Drops the saved focus without restoring it.
    public func discard() {
      guard let saved else { return }
      self.saved = nil
      _ = saved.window.discardSavedFocus(saved.id)
    }

    deinit {
      if let saved { _ = saved.window.discardSavedFocus(saved.id) }
    }
  }

  /// Which key events reach a window's content while a modal presentation
  /// is up over it.
  public enum ModalKeyRule {
    /// Whether a key recorded in a window with a modal presentation should
    /// reach the window. Typing is consumed; Escape, key-up events and
    /// meta-modified shortcuts pass through so the system and NativeAPI's
    /// own handlers still work. Nothing is consumed while a native menu is
    /// tracking.
    public static func disposition(
      for action: RecordedShortcutAction,
      menuTracking: Bool = NativeMenuSession.isTracking
    ) -> ShortcutKeyDisposition {
      if menuTracking { return .passThrough }
      switch action {
      case .cancel, .other(_, false, _, _):
        return .passThrough
      case .recorded(let key) where key.modifiers.contains(.meta):
        return .passThrough
      default:
        return .consume
      }
    }
  }

  /// Records Escape for a presentation and applies the shared rule: dismiss
  /// unless an input method is composing text in the window or a native menu
  /// is tracking.
  @MainActor
  public final class EscapeDismissRecorder {
    private let recorder = WindowShortcutRecorder()

    public init() {}

    public var isRecording: Bool { recorder.isRecording }

    /// Starts recording in `window`. Returns `false` when `window` has no
    /// content view to observe.
    @discardableResult
    public func start(in window: NativeAPI.Window?, perform: @escaping () -> Void) -> Bool {
      guard let window else {
        stop()
        return false
      }
      return recorder.start(in: window, stopOnBlur: false) { action in
        guard case .cancel = action, ModalEscapeRule.shouldDismiss(window: window),
          !NativeMenuSession.isTracking
        else { return .passThrough }
        perform()
        return .consume
      }
    }

    public func stop() { recorder.stop() }
  }
#endif

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  private struct ModalPresentationModifier<Overlay: CrossSwiftUIRuntime.View>:
    CrossSwiftUIRuntime.ViewModifier
  {
    @CrossSwiftUIRuntime.Binding var isPresented: Bool
    let dismissible: Bool
    let onDismiss: () -> Void
    let overlay: () -> Overlay

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var escape = EscapeDismissRecorder()
    @CrossSwiftUIRuntime.State private var focus = ModalFocusRestorer()

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content
        .nativeWindowAnchor(anchor)
        .disabled(isPresented)
        .allowsHitTesting(!isPresented)
        .accessibilityHidden(isPresented)
        .overlay {
          if isPresented {
            CrossSwiftUIRuntime.ZStack {
              CrossSwiftUIRuntime.Color.clear
                .contentShape(CrossSwiftUIRuntime.Rectangle())
                .onTapGesture { if dismissible { onDismiss() } }
              overlay()
            }
            .background {
              if dismissible {
                CrossSwiftUIRuntime.Button("") { onDismiss() }
                  .keyboardShortcut(.cancelAction)
                  .opacity(0)
                  .frame(width: 0, height: 0)
                  .accessibilityHidden(true)
              }
            }
            .ignoresSafeArea()
            .transition(.opacity)
          }
        }
        .onChange(of: isPresented) { presented in sync(presented) }
        .onDisappear {
          escape.stop()
          if isPresented { focus.restoreFocus() }
        }
    }

    private func sync(_ presented: Bool) {
      if presented {
        focus.captureAndClearFocus(in: anchor.window ?? window)
        if dismissible { escape.start(in: anchor.window ?? window, perform: onDismiss) }
      } else {
        escape.stop()
        focus.restoreFocus()
      }
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Presents `overlay` above this content while `isPresented`.
    ///
    /// While presented, this content is disabled, ignores hits and is hidden
    /// from accessibility; the window's focused view is saved and cleared,
    /// then restored when the presentation ends. When `dismissible` is true,
    /// a tap outside `overlay` and Escape dismiss through `onDismiss`, unless
    /// an input method is composing text in the window.
    public func modalPresentation<Overlay: CrossSwiftUIRuntime.View>(
      isPresented: CrossSwiftUIRuntime.Binding<Bool>,
      dismissible: Bool = true,
      onDismiss: @escaping () -> Void = {},
      @CrossSwiftUIRuntime.ViewBuilder overlay: @escaping () -> Overlay
    ) -> some CrossSwiftUIRuntime.View {
      modifier(
        ModalPresentationModifier(
          isPresented: isPresented, dismissible: dismissible, onDismiss: onDismiss, overlay: overlay))
    }

    /// Runs `perform` when Escape is pressed in this view's window while
    /// `isPresented`, unless an input method is composing text.
    public func dismissOnEscape(
      isPresented: Bool,
      perform: @escaping () -> Void
    ) -> some CrossSwiftUIRuntime.View {
      modifier(DismissOnEscapeModifier(isPresented: isPresented, perform: perform))
    }
  }

  private struct DismissOnEscapeModifier: CrossSwiftUIRuntime.ViewModifier {
    let isPresented: Bool
    let perform: () -> Void

    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var window
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var escape = EscapeDismissRecorder()

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content
        .nativeWindowAnchor(anchor)
        .onAppear { sync() }
        .onChange(of: isPresented) { _ in sync() }
        .onChange(of: (anchor.window ?? window)?.id) { _ in sync() }
        .onDisappear { escape.stop() }
    }

    private func sync() {
      if isPresented {
        escape.start(in: anchor.window ?? window, perform: perform)
      } else {
        escape.stop()
      }
    }
  }
#endif
