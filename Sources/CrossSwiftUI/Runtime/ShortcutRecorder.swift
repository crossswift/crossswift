// Shortcut recording: the input pipeline behind a "press a shortcut" control.
//
// The recorder intercepts key events in the owning window while recording,
// classifies each chord and reports the outcome; the glyph table that renders
// the chord belongs to the design system.

#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android)
  import CrossSwiftUIRuntime
  import NativeAPI

  /// What a key event means to a control that is recording a shortcut.
  public enum ShortcutRecordingOutcome: Equatable {
    /// A complete chord was recorded.
    case recorded(NativeAPI.KeyboardAccelerator)
    /// The chord is not a shortcut (a bare key or an unfinished combination).
    case rejected
    /// Recording ended without a chord (Escape).
    case cancelled
    /// The bound shortcut should be cleared (Backspace or Delete).
    case cleared
  }

  /// Rules that turn a recorded key event into a shortcut outcome.
  public enum ShortcutRecordingPolicy {
    /// Keys that only end or clear recording and never form a chord.
    public static let reservedKeys: Set<String> = ["escape", "backspace", "delete"]

    /// Whether `accelerator` is a complete shortcut: a non-reserved key with
    /// at least one of Control, Alternate or Command held.
    public static func isComplete(_ accelerator: NativeAPI.KeyboardAccelerator) -> Bool {
      guard let key = accelerator.key, !key.isEmpty, !reservedKeys.contains(key) else { return false }
      return !accelerator.modifiers.intersection([.ctrl, .alt, .meta]).isEmpty
    }

    /// Classifies a recorded key event, or `nil` for events that change
    /// nothing while recording (key-up events, bare modifier presses).
    public static func outcome(for action: RecordedShortcutAction) -> ShortcutRecordingOutcome? {
      switch action {
      case .cancel:
        return .cancelled
      case .clear:
        return .cleared
      case .recorded(let accelerator):
        if accelerator.key == "escape" { return .cancelled }
        return isComplete(accelerator) ? .recorded(accelerator) : .rejected
      case .other(_, let keyDown, let modifiers, let characters):
        // An unrecognised key-down (an input method or a dead key) is a rejection.
        guard keyDown, !(characters ?? "").isEmpty, !modifiers.isEmpty else { return nil }
        return .rejected
      }
    }
  }

  extension CrossSwiftUIRuntime.View {
    /// Records a keyboard shortcut typed while `isRecording` is true.
    ///
    /// Key events are intercepted in this view's window through
    /// `WindowShortcutRecorder`; every event is consumed while recording.
    /// `onOutcome` receives a complete chord, a rejection (a bare key), a
    /// cancellation (Escape) or a clear request (Backspace or Delete). The
    /// binding is cleared when the window loses focus (unless `stopOnBlur` is
    /// false) or when the recorder reports a cancellation.
    public func shortcutRecorder(
      isRecording: CrossSwiftUIRuntime.Binding<Bool>,
      stopOnBlur: Bool = true,
      onOutcome: @escaping (ShortcutRecordingOutcome) -> Void
    ) -> some CrossSwiftUIRuntime.View {
      nativeShortcutRecorder(
        isRecording: isRecording,
        stopOnBlur: stopOnBlur,
        handler: { action in
          guard let outcome = ShortcutRecordingPolicy.outcome(for: action) else { return .consume }
          if case .cancelled = outcome { isRecording.wrappedValue = false }
          onOutcome(outcome)
          return .consume
        })
    }
  }
#endif
