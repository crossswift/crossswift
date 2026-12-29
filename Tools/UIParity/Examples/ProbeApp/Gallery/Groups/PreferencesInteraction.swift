import SwiftUI

/// Dedicated interactive UserDefaults persistence specimens appended to `GalleryStateAndMotionGroup`,
/// grounded in DesktopUIGallery (`StateAndStorageGalleryView`). Uses an exclusive named suite and
/// unique keys without reading or writing `UserDefaults.standard` or mutating storage on init/render.
extension GalleryStateAndMotionGroup {
  static let desktopPreferencesInteractionTemplate = GalleryPageTemplate(
    slug: "desktop-preferences-interaction",
    title: "Desktop Preferences Interactive",
    platform: .desktop,
    category: .stateAndMotion,
    specimens: preferencesRows.map { $0.build() }
  )

  private static let preferencesRows: [PreferencesRow] = [
    .init(
      "userDefaults.saveReload",
      state: "saveReload",
      summary: "Desktop UserDefaults named-suite note with manual Save, Reload, and Clear round-trip",
      storageKey: "desktop.stateAndMotion.userDefaults.saveReload.note.v1",
      defaultDraft: "Note v1",
      plans: ["desktop/state-storage/user-defaults/save-and-reload"]
    ),
    .init(
      "userDefaults.disabled",
      state: "disabled",
      summary: "Disabled desktop UserDefaults named-suite note verifying Save, Reload, and Clear stay inactive",
      storageKey: "desktop.stateAndMotion.userDefaults.disabled.note.v1",
      defaultDraft: "Note v1",
      enabled: false
    ),
  ]
}

// MARK: - Composable Row & Store

private struct PreferencesRow: Sendable {
  let suffix, state, summary: String
  let kind: PreferencesSpecimenKind
  let enabled: Bool
  let plans: [String]

  init(
    _ suffix: String,
    state: String,
    summary: String,
    storageKey: String,
    defaultDraft: String,
    enabled: Bool = true,
    plans: [String] = []
  ) {
    self.suffix = suffix
    self.state = state
    self.summary = summary
    self.kind = .savedNote(storageKey: storageKey, defaultDraft: defaultDraft)
    self.enabled = enabled
    self.plans = plans
  }

  func build() -> GallerySpecimen {
    let viewKind = kind
    let spec = GalleryCustomControlSpec(
      controlKind: "userDefaults",
      styleName: enabled ? "namedSuite.saveReload" : "namedSuite.disabled",
      initialValueDescription: viewKind.initialStatus
    ) { status in
      AnyView(PreferencesInteractionHostView(kind: viewKind, status: status))
    }
    return GallerySpecimen(
      id: "desktop.stateAndMotion.\(suffix)",
      platform: .desktop,
      category: .stateAndMotion,
      variant: "state.userDefaults",
      state: state,
      title: "Saved Note",
      summary: summary,
      isEnabled: enabled,
      planIDs: plans,
      control: .custom(spec)
    )
  }
}

private enum PreferencesSpecimenKind: Sendable {
  case savedNote(storageKey: String, defaultDraft: String)

  var storageKey: String {
    switch self { case .savedNote(let key, _): key }
  }

  var defaultDraft: String {
    switch self { case .savedNote(_, let draft): draft }
  }

  var initialStatus: String {
    "Stored: unloaded · Draft: \"\(defaultDraft)\""
  }
}

/// Exclusive named-suite `UserDefaults` accessor compatible with both Foundation's failable
/// `init?(suiteName:)` and CrossSwiftUIRuntime's non-optional `init(suiteName:)` without
/// conditional compilation.
private enum ProbePreferencesStore {
  enum WriteResult: Equatable, Sendable {
    case ok, unavailable, failed
  }

  static let suiteName = "ai.crossswift.uiparity.probe.preferences"

  private static func openSuite() -> UserDefaults? {
    let defaults: UserDefaults? = UserDefaults(suiteName: suiteName)
    return defaults
  }

  static func save(_ value: String, forKey key: String) -> WriteResult {
    guard let defaults = openSuite() else { return .unavailable }
    defaults.set(value, forKey: key)
    guard defaults.synchronize(), defaults.string(forKey: key) == value else {
      return .failed
    }
    return .ok
  }

  static func reload(forKey key: String) -> (available: Bool, value: String?) {
    guard let defaults = openSuite() else { return (false, nil) }
    return (true, defaults.string(forKey: key))
  }

  static func clear(forKey key: String) -> WriteResult {
    guard let defaults = openSuite() else { return .unavailable }
    defaults.removeObject(forKey: key)
    guard defaults.synchronize(), defaults.object(forKey: key) == nil else {
      return .failed
    }
    return .ok
  }
}

// MARK: - Actor-Safe Host & Stateful View

private struct PreferencesInteractionHostView: View {
  let kind: PreferencesSpecimenKind
  let status: Binding<String>?

  nonisolated init(kind: PreferencesSpecimenKind, status: Binding<String>?) {
    self.kind = kind
    self.status = status
  }

  var body: some View {
    PreferencesInteractionBodyView(kind: kind, status: status)
  }
}

private struct PreferencesInteractionBodyView: View {
  private enum SyncPhase: Equatable {
    case idle, saved(String), reloaded(String?), cleared, saveFailed, clearFailed, unavailable
  }

  let kind: PreferencesSpecimenKind
  let status: Binding<String>?

  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.colorScheme) private var colorScheme
  @FocusState private var fieldFocused: Bool
  @State private var draft: String
  @State private var phase: SyncPhase = .idle
  @State private var opCount = 0

  init(kind: PreferencesSpecimenKind, status: Binding<String>?) {
    self.kind = kind
    self.status = status
    // Pure in-memory default state: never read or write UserDefaults during init or render.
    self._draft = State(initialValue: kind.defaultDraft)
  }

  private var surface: Color {
    colorScheme == .dark ? Color(white: 0.15) : Color(red: 0.955, green: 0.96, blue: 0.98)
  }

  private var border: Color {
    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
  }

  var body: some View {
    let draftState = $draft
    let enabled = isEnabled
    let out = status
    let draftBinding = Binding<String>(
      get: { draftState.wrappedValue },
      set: { next in
        guard enabled, next != draftState.wrappedValue else { return }
        draftState.wrappedValue = next
        out?.wrappedValue = Self.draftStatus(next)
      }
    )

    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 4) {
        TextField("Saved Note", text: draftBinding, prompt: Text(verbatim: "Saved Note"))
          .textFieldStyle(.roundedBorder)
          .font(.system(size: 10))
          .controlSize(.mini)
          .focused($fieldFocused)
          .submitLabel(.done)

        Button("Clear") { clearStoredNote() }
          .buttonStyle(.bordered)
          .controlSize(.mini)
          .accessibilityLabel("Clear")
      }

      HStack(spacing: 5) {
        Button("Save") { saveDraftNote() }.buttonStyle(.borderedProminent)
        Button("Reload") { reloadStoredNote() }.buttonStyle(.bordered)
        Spacer(minLength: 0)
      }
      .controlSize(.mini)

      HStack(spacing: 4) {
        Image(systemName: readoutIcon)
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(readoutTint)
        Text(verbatim: readoutText)
          .font(.system(size: 9, weight: .medium))
          .foregroundStyle(readoutTextColor)
          .lineLimit(1)
          .truncationMode(.tail)
      }
    }
    .padding(.horizontal, 5)
    .padding(.vertical, 4)
    .frame(width: 142, alignment: .leading)
    .background(surface, in: RoundedRectangle(cornerRadius: 8))
    .overlay {
      RoundedRectangle(cornerRadius: 8)
        .strokeBorder(border, lineWidth: 1)
        .allowsHitTesting(false)
    }
  }

  private var readoutIcon: String {
    switch phase {
    case .idle: "internaldrive"
    case .saved: "checkmark.circle.fill"
    case .reloaded(let value): value == nil ? "tray" : "arrow.clockwise.circle.fill"
    case .cleared: "trash"
    case .saveFailed, .clearFailed, .unavailable: "exclamationmark.triangle.fill"
    }
  }

  private var readoutTint: Color {
    switch phase {
    case .idle: Color.secondary
    case .saved: Color.green
    case .reloaded(let value): value == nil ? Color.secondary : Color.blue
    case .cleared: Color.orange
    case .saveFailed, .clearFailed, .unavailable: Color.red
    }
  }

  private var readoutTextColor: Color {
    switch phase {
    case .idle, .cleared: Color.secondary
    case .saved, .reloaded: Color.primary
    case .saveFailed, .clearFailed, .unavailable: Color.red
    }
  }

  private var readoutText: String {
    switch phase {
    case .idle: "Read: —"
    case .saved(let value): "Saved: \(Self.displayValue(value))"
    case .reloaded(let value): value.map { "Read: \(Self.displayValue($0))" } ?? "Read: <empty>"
    case .cleared: "Cleared (<empty>)"
    case .saveFailed: "Save failed"
    case .clearFailed: "Clear failed"
    case .unavailable: "Store unavailable"
    }
  }

  private func saveDraftNote() {
    guard isEnabled else { return }
    opCount += 1
    switch ProbePreferencesStore.save(draft, forKey: kind.storageKey) {
    case .ok:
      phase = .saved(draft)
      status?.wrappedValue = "Saved: \"\(draft)\" (#\(opCount))"
    case .failed:
      phase = .saveFailed
      status?.wrappedValue = "Save failed: \"\(draft)\" (#\(opCount))"
    case .unavailable:
      phase = .unavailable
      status?.wrappedValue = "Store: unavailable (#\(opCount))"
    }
  }

  private func reloadStoredNote() {
    guard isEnabled else { return }
    opCount += 1
    let result = ProbePreferencesStore.reload(forKey: kind.storageKey)
    guard result.available else {
      phase = .unavailable
      status?.wrappedValue = "Store: unavailable (#\(opCount))"
      return
    }
    draft = result.value ?? ""
    phase = .reloaded(result.value)
    if let value = result.value {
      status?.wrappedValue = "Reloaded: \"\(value)\" (#\(opCount))"
    } else {
      status?.wrappedValue = "Reloaded: <empty> (#\(opCount))"
    }
  }

  private func clearStoredNote() {
    guard isEnabled else { return }
    opCount += 1
    switch ProbePreferencesStore.clear(forKey: kind.storageKey) {
    case .ok:
      draft = ""
      phase = .cleared
      status?.wrappedValue = "Cleared: <empty> (#\(opCount))"
    case .failed:
      phase = .clearFailed
      status?.wrappedValue = "Clear failed (#\(opCount))"
    case .unavailable:
      phase = .unavailable
      status?.wrappedValue = "Store: unavailable (#\(opCount))"
    }
  }

  nonisolated private static func displayValue(_ value: String) -> String {
    value.isEmpty ? "\"\"" : value
  }

  nonisolated private static func draftStatus(_ value: String) -> String {
    "Draft: \"\(value)\" (unsaved)"
  }
}
