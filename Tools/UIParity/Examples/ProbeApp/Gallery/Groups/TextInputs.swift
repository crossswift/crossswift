import SwiftUI

/// Text Inputs group: real SwiftUI TextField, SecureField, TextEditor, read-only display,
/// and interactive event specimens for Desktop and Mobile, grounded in DesktopUIGallery
/// (`TextInputGalleryView`) and MobileUIGallery (`ComponentDetailView`, `ValidatedFormFlowView`).
enum GalleryTextInputsGroup: GalleryGroup {
  static let groupID = "textInputs"
  static let templates: [GalleryPageTemplate] = [
    page("desktop-text-inputs", "Desktop Text Inputs", .desktop, makeDesktopSpecimens()),
    page("mobile-text-inputs", "Mobile Text Inputs", .mobile, makeMobileSpecimens()),
    page("desktop-text-inputs-events", "Desktop Text Input Events", .desktop, desktopEventRows.map { $0.build(.desktop) }),
    page("mobile-text-inputs-events", "Mobile Text Input Events", .mobile, mobileEventRows.map { $0.build(.mobile) }),
  ]

  // MARK: - Preserved Matrices (16 specimens each)
  private static func makeDesktopSpecimens() -> [GallerySpecimen] {
    let copy = PlatformInputCopy(emptyTitle: "Title", emptyPrompt: "Enter title", filledTitle: "Workspace", filledValue: "Studio Alpha", labeledTitle: "Project", labeledPrompt: "Name", labeledValue: "Core Kit", disabledValue: "Archived", plainTitle: "Filter", plainPrompt: "Filter…", plainValue: "layout", surfaceTitle: "Search", surfacePrompt: "Search…", surfaceValue: "tokens", secureTitle: "Passcode", secureFilled: "demo-pin01", secureDisabled: "demo-pin02", editorFilled: "Line one\nLine two", defaultPlan: ["desktop/text-input/fields/default"], planCoversDesktopCore: true)
    return coreSuite(.desktop, copy: copy) + [
      inputField(.desktop, "textField.rounded.small", .singleLine, .roundedBorder, "small", title: "Tag", prompt: "Tag", initial: "v2.4", summary: "Small rounded desktop TextField", controlSize: .small),
      textEditor(.desktop, "textEditor.disabled", "disabled", "Notes", "Locked note\nRead only", "Disabled multiline desktop TextEditor", isEnabled: false),
      inputField(.desktop, "textField.vertical.filled", .vertical, .roundedBorder, "filled", variant: "textField.vertical", title: "Summary", prompt: "Summary…", initial: "Short note\nLine two", summary: "Filled vertical multiline desktop TextField"),
      readOnlyText(.desktop, "readOnly.labeled", "Code", "CS-204", "Read-only selectable labeled desktop value"),
    ]
  }
  private static func makeMobileSpecimens() -> [GallerySpecimen] {
    let plan = ["mobile/catalog/text-fields/stage/default"]
    let copy = PlatformInputCopy(emptyTitle: "Release title", emptyPrompt: "Release title", filledTitle: "Release title", filledValue: "Release 2.4", labeledTitle: "Channel", labeledPrompt: "Channel", labeledValue: "Beta", disabledValue: "Locked", plainTitle: "Search", plainPrompt: "Search…", plainValue: "filters", surfaceTitle: "Query", surfacePrompt: "Query…", surfaceValue: "v2.4", secureTitle: "Signing key", secureFilled: "demo-key01", secureDisabled: "demo-key02", editorFilled: "Note line 1\nNote line 2", defaultPlan: plan, planCoversDesktopCore: false)
    return coreSuite(.mobile, copy: copy) + [
      inputField(.mobile, "textField.automatic.filled", .singleLine, .automatic, "filled", variant: "textField.automatic", title: "Tag", prompt: "Tag", initial: "stable", summary: "Filled automatic-style mobile TextField"),
      inputField(.mobile, "textField.vertical.empty", .vertical, .roundedBorder, "empty", variant: "textField.vertical", title: "Summary", prompt: "Summary…", initial: "", summary: "Empty vertical multiline mobile TextField"),
      inputField(.mobile, "textField.vertical.filled", .vertical, .roundedBorder, "filled", variant: "textField.vertical", title: "Summary", prompt: "Summary…", initial: "Draft notes\nLine two", summary: "Filled vertical multiline mobile TextField", planIDs: plan),
      readOnlyText(.mobile, "readOnly.labeled", "Build", "2026.4", "Read-only selectable labeled mobile value"),
    ]
  }

  // MARK: - Interactive Event Pages
  private static let desktopEventRows: [EventRow] = [
    .init("events.username.focusSubmit", "textField.focusSubmit", "interactive", "Username", "DesktopUIGallery TextInputGalleryView Username field with @FocusState focus/blur, Return onSubmit, clear, and reset", .singleField("Username", "Enter username", "Ada Lovelace", nil, .roundedBorder, "Focus Username", false), plans: ["desktop/text-input/username/focus-and-submit"]),
    .init("events.focusSwitch", "textField.focusPair", "interactive", "Focus Switch", "DesktopUIGallery TextInputGalleryView Username and Email @FocusState switching with Return advance and Clear Focus", .focusPair("Username", "Email", false)),
    .init("events.secureReveal", "secureField.reveal", "masked", "Passcode", "DesktopUIGallery TextInputGalleryView SecureField with Reveal checkbox swapping to read-only demo TextField", .secureReveal("Passcode", "demo-pass01", true), plans: ["desktop/text-input/secure-field/reveal-password"]),
    .init("events.textEditor", "textEditor.focusEdit", "interactive", "Notes", "DesktopUIGallery TextInputGalleryView multiline TextEditor with focus toggle, live char count, and reset", .multiline("Notes", "Notes", "Line one\nLine two", true, "Focus Notes"), plans: ["desktop/text-input/text-editor/focus-and-edit"]),
    .init("events.searchClearSubmit", "textField.searchEvents", "interactive", "Search", "DesktopUIGallery TextInputGalleryView plain search field with tap-to-clear icon, onSubmit callback, and reset", .singleField("Search", "Search…", "tokens", "magnifyingglass", .plainSurface, "Focus Search", true)),
    .init("events.disabled", "textField.focusSubmit", "disabled", "Username", "Disabled DesktopUIGallery TextField verifying edits, focus controls, and callbacks remain inactive", .singleField("Username", "Enter username", "Archived", nil, .roundedBorder, "Focus Username", false), enabled: false),
  ]
  private static let mobileEventRows: [EventRow] = [
    .init("events.releaseTitle.focusEdit", "textField.focusEdit", "interactive", "Release title", "MobileUIGallery ComponentDetailView Release title TextField with focus toggle, Clear, onSubmit, and reset", .singleField("Release title", "Release title", "Release 2.4", "tag.fill", .roundedBorder, "Focus Release title", false), plans: ["mobile/catalog/text-fields/release-title/focus-and-edit"]),
    .init("events.secureReveal", "secureField.reveal", "masked", "Signing secret", "MobileUIGallery ComponentDetailView SecureField with eye button swapping to read-only demo TextField", .secureReveal("Signing secret", "demo-key01", false), plans: ["mobile/catalog/text-fields/secure-field/reveal-password"]),
    .init("events.verticalSummary", "textField.verticalEdit", "interactive", "Summary", "MobileUIGallery ComponentDetailView vertical multiline Release summary TextField with focus, counter, and reset", .multiline("Summary", "Summary…", "Draft notes\nLine two", false, "Focus Summary")),
    .init("events.searchClearSubmit", "textField.searchEvents", "interactive", "Query", "MobileUIGallery CatalogTabView search input with tap-to-clear icon, onSubmit callback, and reset", .singleField("Query", "Search…", "v2.4", "magnifyingglass", .plainSurface, "Focus Query", true)),
    .init("events.focusProgression", "textField.focusPair", "interactive", "Form Focus", "MobileUIGallery ValidatedFormFlowView two-field Next/Done @FocusState progression with reset", .focusPair("Project", "Email", true)),
    .init("events.disabled", "textField.focusEdit", "disabled", "Release title", "MobileUIGallery ComponentDetailView disabled Release title TextField verifying edits and callbacks stay inactive", .singleField("Release title", "Release title", "Locked", "tag.fill", .roundedBorder, "Focus Release title", false), enabled: false),
  ]

  // MARK: - Composable Suite & Factories
  private struct PlatformInputCopy {
    let emptyTitle, emptyPrompt, filledTitle, filledValue, labeledTitle, labeledPrompt, labeledValue, disabledValue: String
    let plainTitle, plainPrompt, plainValue, surfaceTitle, surfacePrompt, surfaceValue, secureTitle, secureFilled, secureDisabled, editorFilled: String
    let defaultPlan: [String]; let planCoversDesktopCore: Bool
  }
  private struct EventRow: Sendable {
    let suffix, variant, state, title, summary: String; let kind: TextInputEventKind; let enabled: Bool; let plans: [String]
    init(_ suffix: String, _ variant: String, _ state: String, _ title: String, _ summary: String, _ kind: TextInputEventKind, enabled: Bool = true, plans: [String] = []) {
      self.suffix = suffix; self.variant = variant; self.state = state; self.title = title; self.summary = summary; self.kind = kind; self.enabled = enabled; self.plans = plans
    }
    func build(_ platform: GalleryPlatform) -> GallerySpecimen {
      let eventKind = kind
      let spec = GalleryCustomControlSpec(controlKind: kind.controlKind, styleName: kind.styleName, initialValueDescription: kind.initialStatus) { AnyView(TextInputEventHostView(kind: eventKind, status: $0)) }
      return GallerySpecimen(id: "\(platform.rawValue).textInputs.\(suffix)", platform: platform, category: .textInputs, variant: variant, state: state, title: title, summary: summary, isEnabled: enabled, planIDs: plans, control: .custom(spec))
    }
  }
  private static func page(_ slug: String, _ title: String, _ platform: GalleryPlatform, _ specimens: [GallerySpecimen]) -> GalleryPageTemplate {
    GalleryPageTemplate(slug: slug, title: title, platform: platform, category: .textInputs, specimens: specimens)
  }
  private static func coreSuite(_ platform: GalleryPlatform, copy: PlatformInputCopy) -> [GallerySpecimen] {
    let name = platform.rawValue, deskOnly = copy.planCoversDesktopCore ? copy.defaultPlan : []
    return [
      inputField(platform, "textField.rounded.empty", .singleLine, .roundedBorder, "empty", title: copy.emptyTitle, prompt: copy.emptyPrompt, initial: "", summary: "Empty rounded \(name) TextField with prompt", planIDs: deskOnly),
      inputField(platform, "textField.rounded.filled", .singleLine, .roundedBorder, "filled", title: copy.filledTitle, prompt: copy.filledTitle, initial: copy.filledValue, summary: "Filled rounded \(name) TextField", planIDs: copy.defaultPlan),
      inputField(platform, "textField.labeled.filled", .singleLine, .roundedBorder, "filled", variant: "textField.labeled", title: copy.labeledTitle, label: copy.labeledTitle, prompt: copy.labeledPrompt, initial: copy.labeledValue, summary: "Labeled rounded \(name) TextField with value", planIDs: deskOnly),
      inputField(platform, "textField.rounded.disabled", .singleLine, .roundedBorder, "disabled", title: copy.filledTitle, prompt: copy.filledTitle, initial: copy.disabledValue, summary: "Disabled rounded \(name) TextField", isEnabled: false),
      inputField(platform, "textField.plain.empty", .singleLine, .plain, "empty", title: copy.plainTitle, prompt: copy.plainPrompt, initial: "", summary: "Empty plain \(name) TextField with prompt", planIDs: deskOnly),
      inputField(platform, "textField.plain.filled", .singleLine, .plain, "filled", title: copy.plainTitle, prompt: copy.plainPrompt, initial: copy.plainValue, summary: "Filled plain \(name) TextField", planIDs: deskOnly),
      inputField(platform, "textField.plainSurface.filled", .singleLine, .plainSurface, "filled", variant: "textField.plainSurface", title: copy.surfaceTitle, prompt: copy.surfacePrompt, initial: copy.surfaceValue, summary: "Plain \(name) TextField in subtle rounded surface", planIDs: deskOnly),
      inputField(platform, "secureField.rounded.empty", .secure, .roundedBorder, "empty", title: copy.secureTitle, prompt: copy.secureTitle, initial: "", summary: "Empty rounded \(name) SecureField with prompt"),
      inputField(platform, "secureField.rounded.filled", .secure, .roundedBorder, "filled", title: copy.secureTitle, prompt: copy.secureTitle, initial: copy.secureFilled, summary: "Filled masked rounded \(name) SecureField", planIDs: copy.defaultPlan),
      inputField(platform, "secureField.rounded.disabled", .secure, .roundedBorder, "disabled", title: copy.secureTitle, prompt: copy.secureTitle, initial: copy.secureDisabled, summary: "Disabled masked rounded \(name) SecureField", isEnabled: false),
      textEditor(platform, "textEditor.empty", "empty", "Notes", "", "Empty multiline \(name) TextEditor"),
      textEditor(platform, "textEditor.filled", "filled", "Notes", copy.editorFilled, "Filled multiline \(name) TextEditor", planIDs: deskOnly),
    ]
  }
  private static func inputField(_ platform: GalleryPlatform, _ suffix: String, _ kind: TextInputKind, _ style: TextInputFieldStyle, _ state: String, variant: String? = nil, title: String, label: String? = nil, prompt: String, initial: String, summary: String, controlSize: GalleryControlSize = .regular, isEnabled: Bool = true, planIDs: [String] = []) -> GallerySpecimen {
    let ck = kind == .secure ? "secureField" : "textField", sn = kind == .vertical ? "\(style.rawValue).vertical" : (label == nil ? style.rawValue : "\(style.rawValue).labeled")
    let spec = GalleryCustomControlSpec(controlKind: ck, styleName: sn, initialValueDescription: TextInputFieldView.formatStatus(initial, kind: kind)) { AnyView(TextInputFieldView(kind: kind, title: title, label: label, prompt: prompt, initial: initial, style: style, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).textInputs.\(suffix)", platform: platform, category: .textInputs, variant: variant ?? "\(ck).\(style.variantToken)", state: state, title: title, summary: summary, controlSize: controlSize, isEnabled: isEnabled, planIDs: planIDs, control: .custom(spec))
  }
  private static func textEditor(_ platform: GalleryPlatform, _ suffix: String, _ state: String, _ title: String, _ initial: String, _ summary: String, isEnabled: Bool = true, planIDs: [String] = []) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(controlKind: "textEditor", styleName: "bordered", initialValueDescription: TextInputEditorView.formatStatus(initial)) { AnyView(TextInputEditorView(initial: initial, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).textInputs.\(suffix)", platform: platform, category: .textInputs, variant: "textEditor.multiline", state: state, title: title, summary: summary, isEnabled: isEnabled, planIDs: planIDs, control: .custom(spec))
  }
  private static func readOnlyText(_ platform: GalleryPlatform, _ suffix: String, _ title: String, _ value: String, _ summary: String) -> GallerySpecimen {
    let spec = GalleryCustomControlSpec(controlKind: "readOnlyText", styleName: "labeled", initialValueDescription: "Read-only: \(value)") { _ in AnyView(TextInputReadOnlyView(label: title, value: value)) }
    return GallerySpecimen(id: "\(platform.rawValue).textInputs.\(suffix)", platform: platform, category: .textInputs, variant: "readOnly.labeled", state: "default", title: title, summary: summary, control: .custom(spec))
  }
}

// MARK: - Preserved Stateful Text Input Views
private enum TextInputKind: Sendable { case singleLine, vertical, secure }
private enum TextInputFieldStyle: String, Sendable {
  case automatic, roundedBorder, plain; case plainSurface = "plain.surface"
  var variantToken: String { switch self { case .automatic: "automatic"; case .roundedBorder: "rounded"; case .plain: "plain"; case .plainSurface: "plainSurface" } }
}
private func statusReportingBinding(_ state: Binding<String>, status: Binding<String>?, format: @escaping @Sendable (String) -> String) -> Binding<String> {
  guard let status else { return state }
  return Binding(get: { state.wrappedValue }, set: { state.wrappedValue = $0; status.wrappedValue = format($0) })
}
private extension View {
  @ViewBuilder func galleryTextInputStyle(_ style: TextInputFieldStyle) -> some View {
    switch style {
    case .automatic: self.textFieldStyle(.automatic)
    case .roundedBorder: self.textFieldStyle(.roundedBorder)
    case .plain: self.textFieldStyle(.plain)
    case .plainSurface: self.textFieldStyle(.plain).padding(.horizontal, 8).padding(.vertical, 5).background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }
  }
}
private struct TextInputFieldView: View {
  let kind: TextInputKind, title: String, prompt: String, label: String?, style: TextInputFieldStyle, status: Binding<String>?; @State private var text: String
  nonisolated init(kind: TextInputKind, title: String, label: String?, prompt: String, initial: String, style: TextInputFieldStyle, status: Binding<String>?) {
    self.kind = kind; self.title = title; self.label = label; self.prompt = prompt; self.style = style; self.status = status; self._text = State(initialValue: initial)
  }
  var body: some View {
    let inputKind = kind, binding = statusReportingBinding($text, status: status) { Self.formatStatus($0, kind: inputKind) }
    Group {
      if let label { VStack(alignment: .leading, spacing: 3) { Text(verbatim: label).font(.caption).foregroundStyle(.secondary).lineLimit(1); fieldControl(binding) } }
      else { fieldControl(binding) }
    }.padding(.horizontal, 10)
  }
  @ViewBuilder private func fieldControl(_ binding: Binding<String>) -> some View {
    switch kind {
    case .singleLine: TextField(title, text: binding, prompt: Text(verbatim: prompt)).galleryTextInputStyle(style)
    case .vertical: TextField(title, text: binding, prompt: Text(verbatim: prompt), axis: .vertical).font(.system(size: 12)).lineLimit(2...3).galleryTextInputStyle(style).frame(maxHeight: 58)
    case .secure: SecureField(title, text: binding, prompt: Text(verbatim: prompt)).galleryTextInputStyle(style)
    }
  }
  nonisolated static func formatStatus(_ value: String, kind: TextInputKind) -> String {
    switch kind {
    case .secure: return value.isEmpty ? "Masked: empty" : "Masked: \(value.count) chars"
    case .singleLine, .vertical: return value.isEmpty ? "Empty" : "Text: \"\(value.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: " / "))\" (\(value.count))"
    }
  }
}
private struct TextInputEditorView: View {
  let status: Binding<String>?; @State private var text: String
  nonisolated init(initial: String, status: Binding<String>?) { self.status = status; self._text = State(initialValue: initial) }
  var body: some View {
    TextEditor(text: statusReportingBinding($text, status: status, format: Self.formatStatus)).font(.system(size: 12)).frame(height: 56).clipShape(RoundedRectangle(cornerRadius: 6))
      .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.gray.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }.padding(.horizontal, 10)
  }
  nonisolated static func formatStatus(_ value: String) -> String { value.isEmpty ? "Empty" : "\(value.split(separator: "\n", omittingEmptySubsequences: false).count)L · \(value.count) chars" }
}
private struct TextInputReadOnlyView: View {
  let label, value: String
  nonisolated init(label: String, value: String) { self.label = label; self.value = value }
  var body: some View { LabeledContent(label) { Text(verbatim: value).textSelection(.enabled).lineLimit(1) }.font(.system(size: 12)).padding(.horizontal, 12) }
}

// MARK: - Interactive Event Views (Actor-Safe Host + Stateful Body)
private enum TextInputEventKind: Sendable {
  case singleField(String, String, String, String?, TextInputFieldStyle, String, Bool)
  case focusPair(String, String, Bool), secureReveal(String, String, Bool), multiline(String, String, String, Bool, String)
  var controlKind: String { switch self { case .singleField, .focusPair: "textField"; case .secureReveal: "secureField"; case .multiline(_, _, _, let ed, _): ed ? "textEditor" : "textField" } }
  var styleName: String {
    switch self {
    case .singleField(_, _, _, _, let s, _, let sub): sub ? "\(s.rawValue).searchEvents" : "\(s.rawValue).focusSubmit"
    case .focusPair: "roundedBorder.focusPair"; case .secureReveal(_, _, let cb): cb ? "roundedBorder.revealCheckbox" : "roundedBorder.revealEye"
    case .multiline(_, _, _, let ed, _): ed ? "bordered.focusEdit" : "roundedBorder.verticalEdit"
    }
  }
  var initialText: String { switch self { case .singleField(_, _, let t, _, _, _, _), .multiline(_, _, let t, _, _): t; case .focusPair: ""; case .secureReveal(_, let d, _): d } }
  var initialStatus: String {
    switch self {
    case .singleField(_, _, let t, _, _, _, _): TextInputEventBodyView.fieldStatus(count: t.count, focused: false, edits: 0, submits: 0)
    case .focusPair: TextInputEventBodyView.pairStatus(focus: "none", chars: 0, moves: 0, submits: 0)
    case .secureReveal(_, let d, _): TextInputEventBodyView.secureStatus(count: d.count, revealed: false)
    case .multiline(_, _, let t, let ed, _): ed ? TextInputEditorView.formatStatus(t) : TextInputEventBodyView.multilineStatus(text: t, focused: false, edits: 0, useEditor: false)
    }
  }
}
private struct TextInputEventHostView: View {
  let kind: TextInputEventKind, status: Binding<String>?
  nonisolated init(kind: TextInputEventKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View { TextInputEventBodyView(kind: kind, status: status) }
}
private struct TextInputEventState: Sendable {
  var text: String, secondary = "", revealed = false, userEdited = false, edits = 0, submits = 0, moves = 0, resets = 0, suppressFocus = false
}
private struct TextInputEventBodyView: View {
  private enum FocusSlot: Hashable, Sendable { case primary, secondary }
  let kind: TextInputEventKind, status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled; @FocusState private var focusedSlot: FocusSlot?; @State private var s: TextInputEventState
  init(kind: TextInputEventKind, status: Binding<String>?) { self.kind = kind; self.status = status; self._s = State(initialValue: TextInputEventState(text: kind.initialText)) }
  var body: some View { content.padding(.horizontal, 6).padding(.vertical, 4).onChange(of: focusedSlot) { handleFocusChange($0) } }
  @ViewBuilder private var content: some View {
    switch kind {
    case .singleField(let t, let p, let initText, let icon, let style, let fl, let sub): singleFieldBody(t, p, initText, icon, style, fl, sub)
    case .focusPair(let a, let b, let mob): focusPairBody(a, b, mob)
    case .secureReveal(let t, let demo, let cb): secureRevealBody(t, demo, cb)
    case .multiline(let t, let p, let initText, let ed, let fl): multilineBody(t, p, initText, ed, fl)
    }
  }
  private func primaryEditBinding(_ format: @escaping @Sendable (String, Bool, TextInputEventState) -> String) -> Binding<String> {
    let st = $s, enabled = isEnabled, isFocused = focusedSlot == .primary, out = status
    return Binding<String>(get: { st.wrappedValue.text }, set: { next in
      var state = st.wrappedValue; guard enabled, next != state.text else { return }
      state.text = next; state.edits += 1; st.wrappedValue = state; out?.wrappedValue = format(next, isFocused, state)
    })
  }
  private func singleFieldBody(_ title: String, _ prompt: String, _ initial: String, _ icon: String?, _ style: TextInputFieldStyle, _ focusLabel: String, _ showSubmit: Bool) -> some View {
    let binding = primaryEditBinding { Self.fieldStatus(count: $0.count, focused: $1, edits: $2.edits, submits: $2.submits) }
    return VStack(spacing: 5) {
      if style == .plainSurface {
        HStack(spacing: 4) {
          if let icon { Image(systemName: icon).font(.system(size: 10)).foregroundStyle(.secondary) }
          TextField(title, text: binding, prompt: Text(verbatim: prompt)).textFieldStyle(.plain).font(.system(size: 11)).focused($focusedSlot, equals: .primary).submitLabel(.done).onSubmit { triggerSubmit() }
          Button { clearPrimary() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(s.text.isEmpty ? Color.secondary.opacity(0.35) : Color.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear")
        }.padding(.horizontal, 6).padding(.vertical, 3).background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
      } else {
        HStack(spacing: 4) {
          if let icon { Image(systemName: icon).font(.system(size: 10)).foregroundStyle(Color.blue) }
          TextField(title, text: binding, prompt: Text(verbatim: prompt)).textFieldStyle(.roundedBorder).font(.system(size: 11)).controlSize(.small).focused($focusedSlot, equals: .primary).submitLabel(.done).onSubmit { triggerSubmit() }
        }
      }
      HStack(spacing: 4) {
        Button(focusedSlot == .primary ? "Blur" : "Focus") { togglePrimaryFocus() }.buttonStyle(.bordered).accessibilityLabel(focusLabel)
        if showSubmit { Button("Submit") { triggerSubmit() }.buttonStyle(.borderedProminent) } else { Button("Clear") { clearPrimary() }.buttonStyle(.bordered) }
        Spacer(minLength: 2); Button("↺") { resetState(to: initial) }.buttonStyle(.bordered).accessibilityLabel("Reset")
      }.controlSize(.mini)
    }
  }
  private func pairBinding(isFirst: Bool) -> Binding<String> {
    let st = $s, enabled = isEnabled, slot = focusedSlot, out = status
    return Binding<String>(get: { isFirst ? st.wrappedValue.text : st.wrappedValue.secondary }, set: { next in
      var state = st.wrappedValue; guard enabled else { return }
      if isFirst { guard next != state.text else { return }; state.text = next } else { guard next != state.secondary else { return }; state.secondary = next }
      st.wrappedValue = state; out?.wrappedValue = Self.pairStatus(focus: Self.slotName(slot, fallback: isFirst ? "first" : "second"), chars: state.text.count + state.secondary.count, moves: state.moves, submits: state.submits)
    })
  }
  private func focusPairBody(_ first: String, _ second: String, _ mobile: Bool) -> some View {
    let tag = focusedSlot == .primary ? "1/2" : (focusedSlot == .secondary ? "2/2" : "Idle")
    return VStack(spacing: 3) {
      TextField(first, text: pairBinding(isFirst: true), prompt: Text(verbatim: first)).textFieldStyle(.roundedBorder).font(.system(size: 10)).controlSize(.mini).focused($focusedSlot, equals: .primary).submitLabel(.next).onSubmit { guard isEnabled else { return }; s.submits += 1; setPairFocus(focusedSlot == .primary ? .secondary : .primary) }
      TextField(second, text: pairBinding(isFirst: false), prompt: Text(verbatim: second)).textFieldStyle(.roundedBorder).font(.system(size: 10)).controlSize(.mini).focused($focusedSlot, equals: .secondary).submitLabel(.done).onSubmit { guard isEnabled else { return }; s.submits += 1; setPairFocus(nil) }
      HStack(spacing: 4) {
        Text(verbatim: tag).font(.system(size: 8.5, weight: .medium)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1); Spacer(minLength: 2)
        miniChip("Next", tint: .blue) { setPairFocus(focusedSlot == .primary ? .secondary : .primary) }; miniChip(mobile ? "Done" : "Blur", tint: .gray) { setPairFocus(nil) }; miniChip("↺", tint: .gray, label: "Reset") { resetState(to: "") }
      }
    }
  }
  private func secureRevealBody(_ title: String, _ demo: String, _ useCheckbox: Bool) -> some View {
    let st = $s, enabled = isEnabled, out = status
    let secureBinding = Binding<String>(get: { st.wrappedValue.text }, set: { next in
      var state = st.wrappedValue; guard enabled, next != state.text else { return }
      state.text = next; state.userEdited = (next != demo); st.wrappedValue = state; out?.wrappedValue = Self.secureStatus(count: next.count, revealed: state.revealed)
    })
    let shown = s.userEdited ? (s.text.isEmpty ? "" : "\(String(repeating: "•", count: min(s.text.count, 8))) (\(s.text.count)c)") : demo
    let readOnlyBinding = Binding<String>(get: { shown }, set: { _ in })
    let revealBinding = Binding<Bool>(get: { st.wrappedValue.revealed }, set: { next in
      var state = st.wrappedValue; guard enabled, next != state.revealed else { return }
      state.revealed = next; st.wrappedValue = state; out?.wrappedValue = Self.secureStatus(count: state.text.count, revealed: next)
    })
    return VStack(spacing: 5) {
      HStack(spacing: 4) {
        if !useCheckbox { Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(Color.blue) }
        if s.revealed { TextField(title, text: readOnlyBinding, prompt: Text(verbatim: title)).textFieldStyle(.roundedBorder).font(.system(size: 11)).controlSize(useCheckbox ? .small : .mini).focused($focusedSlot, equals: .primary) }
        else { SecureField(title, text: secureBinding, prompt: Text(verbatim: title)).textFieldStyle(.roundedBorder).font(.system(size: 11)).controlSize(useCheckbox ? .small : .mini).focused($focusedSlot, equals: .primary) }
        if !useCheckbox { Button { guard isEnabled else { return }; s.revealed.toggle(); status?.wrappedValue = Self.secureStatus(count: s.text.count, revealed: s.revealed) } label: { Image(systemName: s.revealed ? "eye.slash" : "eye").font(.system(size: 10)) }.buttonStyle(.bordered).controlSize(.mini).accessibilityLabel("Toggle password visibility") }
      }
      HStack(spacing: 4) {
        if useCheckbox { Toggle("Reveal", isOn: revealBinding).galleryCheckboxToggleStyle().controlSize(.mini); Spacer(minLength: 2); Text(verbatim: "\(s.text.count)c").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1) }
        else { Text(verbatim: s.revealed ? "Shown · \(s.text.count)c" : "Masked · \(s.text.count)c").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1); Spacer(minLength: 2) }
        Button("↺") { resetState(to: demo) }.buttonStyle(.bordered).controlSize(.mini).accessibilityLabel("Reset")
      }
    }
  }
  private func multilineBody(_ title: String, _ prompt: String, _ initial: String, _ useEditor: Bool, _ focusLabel: String) -> some View {
    let binding = primaryEditBinding { Self.multilineStatus(text: $0, focused: $1, edits: $2.edits, useEditor: useEditor) }
    return VStack(spacing: 4) {
      if useEditor {
        TextEditor(text: binding).focused($focusedSlot, equals: .primary).font(.system(size: 11)).frame(height: 42).clipShape(RoundedRectangle(cornerRadius: 6))
          .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(focusedSlot == .primary ? Color.blue : Color.gray.opacity(0.35), lineWidth: focusedSlot == .primary ? 1.5 : 1).allowsHitTesting(false) }
      } else {
        TextField(title, text: binding, prompt: Text(verbatim: prompt), axis: .vertical).textFieldStyle(.roundedBorder).focused($focusedSlot, equals: .primary).font(.system(size: 10.5)).lineLimit(2...3).controlSize(.mini).frame(maxHeight: 42)
      }
      HStack(spacing: 4) {
        Text(verbatim: "\(Self.lineCount(s.text))L · \(s.text.count)c").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        Spacer(minLength: 2); Button(focusedSlot == .primary ? "Blur" : "Focus") { togglePrimaryFocus() }.buttonStyle(.bordered).accessibilityLabel(focusLabel)
        Button("↺") { resetState(to: initial) }.buttonStyle(.bordered).accessibilityLabel("Reset")
      }.controlSize(.mini)
    }
  }

  private func miniChip(_ title: String, tint: Color, label: String? = nil, action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(verbatim: title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(tint).lineLimit(1).padding(.horizontal, 5).padding(.vertical, 2).background(tint.opacity(0.14), in: Capsule()) }.buttonStyle(.plain).accessibilityLabel(label ?? title)
  }
  private func togglePrimaryFocus() { guard isEnabled else { return }; focusedSlot = focusedSlot == .primary ? nil : .primary }
  private func clearPrimary() { guard isEnabled else { return }; s.text = ""; s.edits += 1; status?.wrappedValue = Self.fieldStatus(count: 0, focused: focusedSlot == .primary, edits: s.edits, submits: s.submits, note: "Cleared") }
  private func triggerSubmit() { guard isEnabled else { return }; s.submits += 1; status?.wrappedValue = Self.fieldStatus(count: s.text.count, focused: focusedSlot == .primary, edits: s.edits, submits: s.submits) }
  private func setPairFocus(_ next: FocusSlot?) {
    guard isEnabled else { return }; s.suppressFocus = (focusedSlot != next); s.moves += 1; focusedSlot = next
    status?.wrappedValue = Self.pairStatus(focus: Self.slotName(next), chars: s.text.count + s.secondary.count, moves: s.moves, submits: s.submits)
  }
  private func resetState(to initial: String) {
    guard isEnabled else { return }; let prevFocused = focusedSlot != nil; focusedSlot = nil
    let r = s.resets + 1; s = TextInputEventState(text: initial, resets: r, suppressFocus: prevFocused)
    switch kind {
    case .singleField: status?.wrappedValue = "Focus: off · Reset #\(r) (\(initial.count))"
    case .focusPair: status?.wrappedValue = "Focus: none · Reset #\(r) (0)"
    case .secureReveal: status?.wrappedValue = "\(Self.secureStatus(count: initial.count, revealed: false)) (reset #\(r))"
    case .multiline(_, _, _, let ed, _): status?.wrappedValue = ed ? "Focus: off · \(Self.lineCount(initial))L · \(initial.count) chars · Reset #\(r)" : "Focus: off · Reset #\(r) (\(initial.count))"
    }
  }
  private func handleFocusChange(_ next: FocusSlot?) {
    guard isEnabled else { return }; if s.suppressFocus { s.suppressFocus = false; return }
    switch kind {
    case .singleField: status?.wrappedValue = Self.fieldStatus(count: s.text.count, focused: next == .primary, edits: s.edits, submits: s.submits)
    case .focusPair: status?.wrappedValue = Self.pairStatus(focus: Self.slotName(next), chars: s.text.count + s.secondary.count, moves: s.moves, submits: s.submits)
    case .secureReveal: status?.wrappedValue = Self.secureStatus(count: s.text.count, revealed: s.revealed, focused: next == .primary)
    case .multiline(_, _, _, let ed, _): status?.wrappedValue = Self.multilineStatus(text: s.text, focused: next == .primary, edits: s.edits, useEditor: ed)
    }
  }
  nonisolated static func fieldStatus(count: Int, focused: Bool, edits: Int, submits: Int, note: String? = nil) -> String {
    let f = focused ? "on" : "off"
    return note.map { "Focus: \(f) · \($0) · Submits: \(submits) (\(count))" } ?? (edits > 0 ? "Focus: \(f) · Edits: \(edits) · Submits: \(submits) (\(count))" : "Focus: \(f) · Submits: \(submits) (\(count))")
  }
  nonisolated static func pairStatus(focus: String, chars: Int, moves: Int, submits: Int) -> String { submits > 0 ? "Focus: \(focus) · Moves: \(moves) · Submits: \(submits) (\(chars))" : "Focus: \(focus) · Moves: \(moves) (\(chars))" }
  nonisolated static func secureStatus(count: Int, revealed: Bool, focused: Bool = false) -> String { let t = "\(revealed ? "Revealed" : "Masked"): \(count == 0 ? "empty" : "\(count) chars")"; return focused ? "\(t) · Focus" : t }
  nonisolated static func multilineStatus(text: String, focused: Bool, edits: Int, useEditor: Bool) -> String {
    if useEditor && !focused && edits == 0 { return TextInputEditorView.formatStatus(text) }
    let l = lineCount(text), f = focused ? "on" : "off"
    if useEditor { return edits > 0 ? "Focus: \(f) · \(l)L · \(text.count) chars · #\(edits)" : "Focus: \(f) · \(l)L · \(text.count) chars" }
    return edits > 0 ? "Focus: \(f) · \(l)L · Edits: \(edits) (\(text.count))" : "Focus: \(f) · \(l)L (\(text.count))"
  }
  nonisolated private static func lineCount(_ value: String) -> Int { value.isEmpty ? 0 : value.split(separator: "\n", omittingEmptySubsequences: false).count }
  nonisolated private static func slotName(_ slot: FocusSlot?, fallback: String = "none") -> String { switch slot { case .primary: "first"; case .secondary: "second"; case nil: fallback } }
}
