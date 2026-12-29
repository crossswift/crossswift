import Foundation
import SwiftUI

/// Interactive Mobile Flows (`mobile/flows/*`) and Desktop List/Form (`desktop/list-form/*`)
/// specimens registered under `GalleryCompositionGroup` (macOS 13 / iOS 16 / Swift 6 / CrossSwiftUIRuntime).
extension GalleryCompositionGroup {
  static let flowInteractionTemplates: [GalleryPageTemplate] = [
    .init(slug: "mobile-composition-flow-interactions", title: "Mobile Flow Interactions", platform: .mobile, category: .composition, specimens: mobileFlowInteractionRows.map { $0.build(for: .mobile) }),
    .init(slug: "desktop-composition-list-form", title: "Desktop List & Form Events", platform: .desktop, category: .composition, specimens: desktopListFormRows.map { $0.build(for: .desktop) }),
  ]
  private static let mobileFlowInteractionRows: [FlowSpecRow] = [
    .init("flows.form.focusProgression", "focusProgression", "Form Focus", "Release Form 3-field @FocusState progression with Next/Done submitLabel, onSubmit, and inline chevron/Done controls", .formFocusProgression, status: "Focus: Idle", plans: ["mobile/flows/validated-form/form/focus-keyboard-progression"]),
    .init("flows.form.autofillSubmit", "autofillSubmit", "Autofill & Submit", "Release Form with built-in fake data Autofill Valid, inline validation, Validation Passed banner, and Release Scheduled alert", .formAutofillSubmit, status: "Form: Blank", plans: ["mobile/flows/validated-form/form/autofill-and-submit"]),
    .init("flows.hub.postSubmit", "postSubmitBanner", "Hub Post-Submit", "Flows Hub NavigationStack pushing Validated Form Flow, autofilling, submitting, dismissing alert, and showing green Scheduled banner", .hubPostSubmit, status: "Hub: Ready (0 scheduled)", plans: ["mobile/flows/tab/hub/post-submit-banner"]),
    .init("flows.subtask.editVerify", "editAndVerify", "Subtask Edit", "Level 3 Subtask Inspector with validated Subtask Title input, Status picker, Release Blocker toggle, and Mark Verified & Return CTA", .subtaskEditVerify, status: "Subtask: In Progress · Blocker", plans: ["mobile/flows/subtask/inspector/edit-and-verify"]),
    .init("flows.list.swipeActions", "swipeActions", "List Swipes", "Interactive List rows with native leading swipe (Complete/Pin) and trailing swipe (Archive/Delete) mutating Pinned/Done/Archived badges", .listSwipeActions, status: "Pinned: 1 · Done: 0 · Archived: 0", plans: ["mobile/flows/interactive-list/row/swipe-actions"]),
    .init("flows.list.pullToRefresh", "pullToRefresh", "Pull Refresh", "Interactive List wired with native .refreshable async sync updating refresh count and timestamp", .listPullToRefresh, status: "Sync: Idle (0)", plans: ["mobile/flows/interactive-list/list/pull-to-refresh"]),
  ]
  private static let desktopListFormRows: [FlowSpecRow] = [
    .init("listForm.selectRow", "selectRow", "Workspace Select", "Selectable desktop List with Workspace Files Section header/footer and live selection binding across 4 files", .desktopWorkspaceList, status: "Selected: README.md", plans: ["desktop/list-form/list/select-row"]),
    .init("listForm.editSettings", "editSettings", "Settings Edit", "Grouped desktop Form editing Application Name, toggling diagnostics, and selecting Stable/Beta/Nightly release channel", .desktopSettingsForm, status: "Form: DesktopUIGallery · Diag Off · Stable", plans: ["desktop/list-form/form/edit-settings"]),
  ]
}

// MARK: - Spec Row, Actor-Safe Host & Shared Helpers
private struct FlowSpecRow: Sendable {
  let suffix, state, title, summary: String; let kind: FlowInteractionKind; let status: String?; let plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: FlowInteractionKind, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary; self.kind = kind; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let custom = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) { AnyView(FlowInteractionHostView(kind: viewKind, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).composition.\(suffix)", platform: platform, category: .composition, variant: meta.variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(custom))
  }
}
private enum FlowInteractionKind: Sendable {
  case formFocusProgression, formAutofillSubmit, hubPostSubmit, subtaskEditVerify
  case listSwipeActions, listPullToRefresh, desktopWorkspaceList, desktopSettingsForm
  var meta: (kind: String, variant: String) {
    switch self {
    case .formFocusProgression: ("flowForm", "flows.validatedForm.focus"); case .formAutofillSubmit: ("flowForm", "flows.validatedForm.submit")
    case .hubPostSubmit: ("flowHub", "flows.hub.postSubmit"); case .subtaskEditVerify: ("flowInspector", "flows.subtask.edit")
    case .listSwipeActions: ("flowList", "flows.interactiveList.swipe"); case .listPullToRefresh: ("flowList", "flows.interactiveList.refresh")
    case .desktopWorkspaceList: ("composedList", "list.workspaceSelect"); case .desktopSettingsForm: ("composedForm", "form.settingsEdit")
    }
  }
}
private struct FlowInteractionHostView: View {
  let kind: FlowInteractionKind; let status: Binding<String>?
  nonisolated init(kind: FlowInteractionKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View {
    switch kind {
    case .formFocusProgression: FlowFocusProgressionView(status: status); case .formAutofillSubmit: FlowAutofillSubmitView(status: status)
    case .hubPostSubmit: FlowHubPostSubmitView(status: status); case .subtaskEditVerify: FlowSubtaskEditView(status: status)
    case .listSwipeActions: FlowSwipeListView(status: status); case .listPullToRefresh: FlowRefreshCardView(status: status)
    case .desktopWorkspaceList: DesktopWorkspaceListView(status: status); case .desktopSettingsForm: DesktopSettingsFormView(status: status)
    }
  }
}
private struct ReleaseDraft: Equatable, Sendable {
  var name = "", email = "", notes = "", priority = "Medium", acceptedAudit = false, attempted = false, succeeded = false
  static let validPreset = ReleaseDraft(name: "Mobile UI Gallery 2.4", email: "maya.lin@swift.dev", notes: "Verified Dark Mode sheets, adaptive grid reflow, and swipe states.", priority: "High", acceptedAudit: true, attempted: true, succeeded: false)
  var errorCount: Int {
    let parts = email.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "@")
    let badEmail = parts.count != 2 || parts[0].isEmpty || !parts[1].contains(".") || parts[1].hasPrefix(".") || parts[1].hasSuffix(".")
    return (name.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 ? 1 : 0) + (badEmail ? 1 : 0) + (notes.trimmingCharacters(in: .whitespacesAndNewlines).count < 12 ? 1 : 0) + (acceptedAudit ? 0 : 1)
  }
  var scheduledSummary: String { "\(name.trimmingCharacters(in: .whitespacesAndNewlines)) (\(priority))" }
}
@MainActor private enum FlowChrome {
  static func cardBg(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.14) : Color(red: 0.955, green: 0.958, blue: 0.975) }
  static func hairline(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10) }
  static func fieldBg(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.08) : Color.white }
  static func pill(_ title: String, _ tint: Color) -> some View { Text(verbatim: title).font(.system(size: 8, weight: .semibold)).foregroundStyle(tint).lineLimit(1).padding(.horizontal, 4).padding(.vertical, 1.5).background(tint.opacity(0.14), in: Capsule()) }
  static func chip(_ title: String, active: Bool, tint: Color, label: String? = nil, action: @escaping () -> Void) -> some View { Button(action: action) { Text(verbatim: title).font(.system(size: 8, weight: .semibold)).foregroundStyle(active ? Color.white : tint).lineLimit(1).padding(.horizontal, 4).padding(.vertical, 1.5).background(active ? tint : tint.opacity(0.14), in: Capsule()) }.buttonStyle(.plain).accessibilityLabel(label ?? title) }
  static func framedBox<V: View>(_ border: Color, @ViewBuilder _ content: () -> V) -> some View { content().frame(width: 146, height: 78).clipped().overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) } }
  static func card<V: View>(_ s: ColorScheme, hPad: CGFloat = 4, vPad: CGFloat = 2, align: Alignment = .leading, @ViewBuilder _ content: () -> V) -> some View { content().padding(.horizontal, hPad).padding(.vertical, vPad).frame(width: 146, alignment: align).background(cardBg(s), in: RoundedRectangle(cornerRadius: 8, style: .continuous)) }
}

// MARK: - 1. Release Form Focus Progression
private struct FlowFocusProgressionView: View {
  private enum Field: Hashable, CaseIterable, Sendable {
    case projectName, ownerEmail, releaseNotes
    var label: String { switch self { case .projectName: "Project Name"; case .ownerEmail: "Owner Email"; case .releaseNotes: "Release Notes" } }
    var short: String { switch self { case .projectName: "1 Name"; case .ownerEmail: "2 Email"; case .releaseNotes: "3 Notes" } }
    var stepTag: String { switch self { case .projectName: "1/3"; case .ownerEmail: "2/3"; case .releaseNotes: "3/3" } }
  }
  let status: Binding<String>?; @FocusState private var focused: Field?
  @State private var activeStep: Field = .projectName; @State private var name = ""; @State private var email = ""; @State private var notes = ""; @State private var advances = 0
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    FlowChrome.card(scheme) {
      VStack(spacing: 3) {
        HStack(spacing: 3) { ForEach(Field.allCases, id: \.self) { slot in FlowChrome.chip(slot.short, active: activeStep == slot, tint: focused == slot ? .blue : .indigo, label: slot.label) { select(slot) } }; Spacer(minLength: 0) }
        switch activeStep {
        case .projectName: fieldInput("Project Name", state: $name, slot: .projectName, isLast: false)
        case .ownerEmail: fieldInput("Owner Email", state: $email, slot: .ownerEmail, isLast: false)
        case .releaseNotes: fieldInput("Release Notes", state: $notes, slot: .releaseNotes, isLast: true)
        }
        HStack(spacing: 3) {
          iconBtn("chevron.up", disabled: activeStep == .projectName, label: "Previous Field") { moveFocus(backward: true) }
          iconBtn("chevron.down", disabled: activeStep == .releaseNotes, label: "Next Field") { moveFocus(backward: false) }
          Text(verbatim: focused.map(\.stepTag) ?? "Idle").font(.system(size: 8, weight: .medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1); Spacer(minLength: 1)
          FlowChrome.chip("Done", active: focused != nil, tint: .blue) { advances += 1; focused = nil; status?.wrappedValue = "Focus: Done (moves \(advances))" }
        }
      }
    }.onChange(of: focused) { next in if let next { activeStep = next }; status?.wrappedValue = next.map { "Focus: \($0.label) (moves \(advances))" } ?? (advances > 0 ? "Focus: Done (moves \(advances))" : "Focus: Idle") }
  }
  private func fieldInput(_ title: String, state: Binding<String>, slot: Field, isLast: Bool) -> some View {
    let active = focused == slot, out = status, label = slot.label
    let textBind = Binding<String>(get: { state.wrappedValue }, set: { state.wrappedValue = $0; out?.wrappedValue = "\(label): \($0.count)c" })
    return TextField(title, text: textBind, prompt: Text(verbatim: title)).textFieldStyle(.plain).font(.system(size: 9)).frame(minWidth: 0, maxWidth: .infinity).focused($focused, equals: slot).submitLabel(isLast ? .done : .next)
      .onSubmit { advances += 1; switch slot { case .projectName: activeStep = .ownerEmail; focused = .ownerEmail; case .ownerEmail: activeStep = .releaseNotes; focused = .releaseNotes; case .releaseNotes: focused = nil } }
      .padding(.horizontal, 5).padding(.vertical, 1).background(FlowChrome.fieldBg(scheme), in: RoundedRectangle(cornerRadius: 4))
      .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(active ? Color.blue : FlowChrome.hairline(scheme), lineWidth: active ? 1.2 : 0.7).allowsHitTesting(false) }
  }
  private func iconBtn(_ name: String, disabled: Bool, label: String, action: @escaping () -> Void) -> some View { Button(action: action) { Image(systemName: name).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(disabled ? Color.secondary : Color.blue).padding(.horizontal, 5).padding(.vertical, 2).background(Color.blue.opacity(disabled ? 0.06 : 0.14), in: Capsule()) }.buttonStyle(.plain).disabled(disabled).accessibilityLabel(label) }
  private func select(_ slot: Field) { if focused != slot { advances += 1 }; activeStep = slot; focused = slot; status?.wrappedValue = "Focus: \(slot.label) (moves \(advances))" }
  private func moveFocus(backward: Bool) {
    let order = Field.allCases; advances += 1
    guard let idx = order.firstIndex(of: focused ?? activeStep) else { activeStep = .projectName; focused = .projectName; return }
    let next = order[backward ? max(0, idx - 1) : min(order.count - 1, idx + 1)]; activeStep = next; focused = next; status?.wrappedValue = "Focus: \(next.label) (moves \(advances))"
  }
}

// MARK: - 2. Release Form Autofill & Submit
private struct FlowAutofillSubmitView: View {
  private static let steps = [("1/3", "Project Name"), ("2/3", "Owner Email"), ("3/3", "Release Notes")]
  let status: Binding<String>?; @State private var draft = ReleaseDraft(); @State private var step = 0; @State private var showAlert = false; @Environment(\.colorScheme) private var scheme
  var body: some View {
    let errors = draft.errorCount, st = $draft, al = $showAlert, out = status, idx = step % 3
    let fieldBind = Binding<String>(get: { idx == 0 ? st.wrappedValue.name : (idx == 1 ? st.wrappedValue.email : st.wrappedValue.notes) }, set: { v in
      if idx == 0 { st.wrappedValue.name = v; out?.wrappedValue = "Name: \(v.count)c" } else if idx == 1 { st.wrappedValue.email = v; out?.wrappedValue = "Email: \(v.count)c" } else { st.wrappedValue.notes = v; out?.wrappedValue = "Notes: \(v.count)c" }
    })
    let auditBind = Binding(get: { st.wrappedValue.acceptedAudit }, set: { st.wrappedValue.acceptedAudit = $0; out?.wrappedValue = "Audit: \($0 ? "On" : "Off")" })
    let alertBind = Binding(get: { al.wrappedValue }, set: { al.wrappedValue = $0; if !$0 && st.wrappedValue.succeeded { out?.wrappedValue = "Scheduled: \(st.wrappedValue.scheduledSummary)" } })
    FlowChrome.card(scheme) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 3) {
          if draft.succeeded && errors == 0 { Image(systemName: "checkmark.seal.fill").font(.system(size: 8.5)).foregroundStyle(Color.green); Text("Validation Passed").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Color.green).lineLimit(1) }
          else if draft.attempted && errors > 0 { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8.5)).foregroundStyle(Color.red); Text(verbatim: "\(errors) Need Attention").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Color.red).lineLimit(1) }
          else { Text("Release Form").font(.system(size: 9, weight: .semibold)).lineLimit(1) }
          Spacer(minLength: 2); FlowChrome.chip(Self.steps[idx].0, active: false, tint: errors == 0 ? .green : .blue, label: "Next Field") { step = (step + 1) % 3 }
        }
        HStack(spacing: 4) {
          TextField(Self.steps[idx].1, text: fieldBind, prompt: Text(verbatim: Self.steps[idx].1)).textFieldStyle(.plain).font(.system(size: 8.5)).frame(minWidth: 0, maxWidth: .infinity).padding(.horizontal, 4).padding(.vertical, 1).background(FlowChrome.fieldBg(scheme), in: RoundedRectangle(cornerRadius: 4))
          Toggle("Audit", isOn: auditBind).toggleStyle(.switch).labelsHidden().tint(.green).controlSize(.mini).fixedSize().accessibilityLabel("Confirm HIG & accessibility audit")
        }
        HStack(spacing: 4) {
          Button("Autofill") { draft = .validPreset; status?.wrappedValue = "Autofilled: Valid (0 errors)" }.buttonStyle(.bordered).accessibilityLabel("Autofill Valid"); Spacer(minLength: 2)
          Button("Schedule") { submit() }.buttonStyle(.borderedProminent).accessibilityLabel("Validate & Schedule Release")
        }.font(.system(size: 9, weight: .medium)).controlSize(.mini)
      }
    }.alert("Release Scheduled", isPresented: alertBind) { Button("OK", role: .cancel) { status?.wrappedValue = "Scheduled: \(draft.scheduledSummary)" } } message: { Text(verbatim: "\(draft.name) is scheduled with \(draft.priority) priority.") }
  }
  private func submit() { draft.attempted = true; let errs = draft.errorCount; guard errs == 0 else { draft.succeeded = false; status?.wrappedValue = "Validation Failed: \(errs) errors"; return }; draft.succeeded = true; showAlert = true; status?.wrappedValue = "Validation Passed · Alert Open" }
}

// MARK: - 3. Cross-Page Flows Hub Post-Submit Banner
private struct FlowHubPostSubmitView: View {
  let status: Binding<String>?; @State private var path: [String] = []; @State private var draft = ReleaseDraft()
  @State private var lastSubmitted: String? = nil; @State private var showAlert = false; @Environment(\.colorScheme) private var scheme
  var body: some View {
    let pathState = $path, out = status
    let pathBind = Binding<[String]>(get: { pathState.wrappedValue }, set: { pathState.wrappedValue = $0; if !$0.isEmpty { out?.wrappedValue = "Route: Validated Form Flow" } })
    FlowChrome.framedBox(FlowChrome.hairline(scheme)) {
      NavigationStack(path: pathBind) {
        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 5) {
            Image(systemName: "arrow.triangle.branch").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.white).frame(width: 18, height: 18).background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text("Flows Hub").font(.system(size: 9.5, weight: .semibold)).lineLimit(1); Spacer(minLength: 2); FlowChrome.pill("3 Flows", .blue)
          }
          if let scheduled = lastSubmitted { Label(scheduled, systemImage: "checkmark.circle.fill").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Color.green).lineLimit(1) }
          NavigationLink(value: "validatedForm") {
            HStack(spacing: 4) {
              Image(systemName: "checkmark.bubble.fill").font(.system(size: 9)).foregroundStyle(Color.green)
              Text("Validated Form Flow").font(.system(size: 9, weight: .medium)).lineLimit(1); Spacer(minLength: 2)
              Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.secondary)
            }.padding(.horizontal, 6).padding(.vertical, 4).background(FlowChrome.cardBg(scheme), in: RoundedRectangle(cornerRadius: 6))
          }.buttonStyle(.plain)
        }.padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).navigationDestination(for: String.self) { _ in pushedFormDestination }
      }
    }
  }
  private var pushedFormDestination: some View {
    let al = $showAlert, p = $path, sub = $lastSubmitted, d = $draft, out = status
    let alertBind = Binding(get: { al.wrappedValue }, set: { next in al.wrappedValue = next; if !next, let s = sub.wrappedValue { d.wrappedValue = ReleaseDraft(); p.wrappedValue.removeAll(); out?.wrappedValue = "Hub: Scheduled \(s)" } })
    return VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 4) {
        Button("Autofill") { draft = .validPreset; status?.wrappedValue = "Form: Autofilled (Valid)" }.buttonStyle(.bordered).accessibilityLabel("Autofill Valid")
        Button("Schedule") {
          draft.attempted = true; guard draft.errorCount == 0 else { status?.wrappedValue = "Form: \(draft.errorCount) errors"; return }
          draft.succeeded = true; lastSubmitted = draft.scheduledSummary; showAlert = true; status?.wrappedValue = "Alert: Release Scheduled"
        }.buttonStyle(.borderedProminent).accessibilityLabel("Validate & Schedule Release")
      }.controlSize(.mini)
      Text(verbatim: draft.errorCount == 0 ? "Validation Passed" : (draft.attempted ? "\(draft.errorCount) Errors" : "Tap Autofill then Schedule")).font(.system(size: 8, weight: .medium)).foregroundStyle(draft.errorCount == 0 ? Color.green : Color.secondary).lineLimit(1)
    }.padding(.horizontal, 6).padding(.vertical, 2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .alert("Release Scheduled", isPresented: alertBind) { Button("OK", role: .cancel) { draft = ReleaseDraft(); path.removeAll(); if let s = lastSubmitted { status?.wrappedValue = "Hub: Scheduled \(s)" } } } message: { Text(verbatim: "\(draft.name) is scheduled with \(draft.priority) priority.") }
  }
}

// MARK: - 4. Subtask Inspector Edit & Verify
private struct FlowSubtaskEditView: View {
  private static let statuses = ["Pending", "In Progress", "Verified"]
  let status: Binding<String>?; @State private var title = "Verify sheet detents"; @State private var subtaskStatus = "In Progress"; @State private var isBlocking = true; @Environment(\.colorScheme) private var scheme
  var body: some View {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines), valid = trimmed.count >= 3, verified = subtaskStatus == "Verified"
    let tState = $title, sState = $subtaskStatus, bState = $isBlocking, out = status
    let titleBind = Binding(get: { tState.wrappedValue }, set: { next in tState.wrappedValue = next; let t = next.trimmingCharacters(in: .whitespacesAndNewlines); out?.wrappedValue = t.count < 3 ? "Error: Title min 3 chars" : "Title: \(t)" })
    let statusBind = Binding(get: { sState.wrappedValue }, set: { sState.wrappedValue = $0; out?.wrappedValue = "Subtask: \($0) · \(bState.wrappedValue ? "Blocker" : "Normal")" })
    let blockerBind = Binding(get: { bState.wrappedValue }, set: { bState.wrappedValue = $0; out?.wrappedValue = "Subtask: \(sState.wrappedValue) · \($0 ? "Blocker" : "Normal")" })
    FlowChrome.card(scheme) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 3) {
          TextField("Subtask Title", text: titleBind, prompt: Text(verbatim: "Title")).textFieldStyle(.plain).font(.system(size: 9)).frame(minWidth: 0, maxWidth: .infinity).padding(.horizontal, 4).padding(.vertical, 1)
            .background(FlowChrome.fieldBg(scheme), in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(valid ? FlowChrome.hairline(scheme) : Color.red, lineWidth: valid ? 0.7 : 1.1).allowsHitTesting(false) }
          FlowChrome.pill(isBlocking ? "Blocker" : "Normal", isBlocking ? .red : .secondary)
        }
        HStack(spacing: 4) {
          Picker("Status", selection: statusBind) { ForEach(Self.statuses, id: \.self) { Text(verbatim: $0).tag($0) } }.pickerStyle(.menu).labelsHidden().font(.system(size: 9)).controlSize(.mini); Spacer(minLength: 2)
          Image(systemName: !valid ? "exclamationmark.circle.fill" : (verified ? "checkmark.seal.fill" : "clock.arrow.circlepath")).font(.system(size: 9.5)).foregroundStyle(!valid ? Color.red : (verified ? Color.green : Color.orange))
        }
        HStack(spacing: 4) {
          Toggle("Release Blocker", isOn: blockerBind).toggleStyle(.switch).labelsHidden().tint(.red).controlSize(.mini).fixedSize(); Spacer(minLength: 2)
          Button { guard valid else { status?.wrappedValue = "Error: Title min 3 chars"; return }; subtaskStatus = "Verified"; status?.wrappedValue = "Verified & Returned: \(trimmed) · \(isBlocking ? "Blocker" : "Cleared")" } label: {
            Text(verified ? "Verified" : "Verify").font(.system(size: 8.5, weight: .semibold)).lineLimit(1)
          }.buttonStyle(.borderedProminent).controlSize(.mini).disabled(verified || !valid).accessibilityLabel("Mark Verified & Return")
        }
      }
    }
  }
}

// MARK: - 5 & 6. Interactive List Swipe Actions & Pull-to-Refresh
private struct FlowSwipeTask: Identifiable, Equatable, Sendable { let id, title: String; var isPinned, isCompleted, isArchived: Bool }
private struct FlowSwipeListView: View {
  private static let seed: [FlowSwipeTask] = [.init(id: "task-0", title: "Sheet contrast", isPinned: true, isCompleted: false, isArchived: false), .init(id: "task-1", title: "Swipe labels", isPinned: false, isCompleted: false, isArchived: false)]
  let status: Binding<String>?; @State private var tasks = FlowSwipeListView.seed; @Environment(\.colorScheme) private var scheme
  private var active: [FlowSwipeTask] { let v = tasks.filter { !$0.isArchived }; return v.filter(\.isPinned) + v.filter { !$0.isPinned } }
  private var counts: (pinned: Int, done: Int, archived: Int) { (active.filter(\.isPinned).count, active.filter(\.isCompleted).count, tasks.filter(\.isArchived).count) }
  var body: some View {
    let c = counts
    FlowChrome.framedBox(FlowChrome.hairline(scheme)) {
      VStack(spacing: 1) {
        HStack(spacing: 3) { FlowChrome.pill("\(c.pinned) Pin", .orange); FlowChrome.pill("\(c.done) Done", .green); FlowChrome.pill("\(c.archived) Arch", .indigo); Spacer(minLength: 0) }.padding(.horizontal, 4).padding(.top, 3)
        List {
          if active.isEmpty {
            HStack { Text("Empty").font(.system(size: 9)).foregroundStyle(.secondary); Spacer(); Button("Restore") { tasks = Self.seed; report("Restored") }.buttonStyle(.borderedProminent).controlSize(.mini) }
          } else {
            ForEach(active) { task in
              HStack(spacing: 4) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle").font(.system(size: 9.5)).foregroundStyle(task.isCompleted ? Color.green : Color.secondary)
                Text(verbatim: task.title).font(.system(size: 9.5, weight: .medium)).strikethrough(task.isCompleted, color: .secondary).foregroundStyle(task.isCompleted ? Color.secondary : Color.primary).lineLimit(1)
                if task.isPinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(Color.orange) }
              }.accessibilityIdentifier("row:\(task.id)")
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                  Button { mutate(task.id, "Complete") { $0.isCompleted.toggle() } } label: { Label(task.isCompleted ? "Undo" : "Complete", systemImage: task.isCompleted ? "arrow.uturn.backward" : "checkmark.circle.fill") }.tint(.green)
                  Button { mutate(task.id, "Pin") { $0.isPinned.toggle() } } label: { Label(task.isPinned ? "Unpin" : "Pin", systemImage: task.isPinned ? "pin.slash.fill" : "pin.fill") }.tint(.orange)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                  Button(role: .destructive) { remove(task.id) } label: { Label("Delete", systemImage: "trash.fill") }
                  Button { mutate(task.id, "Archive") { $0.isArchived = true } } label: { Label("Archive", systemImage: "archivebox.fill") }.tint(.indigo)
                }
            }
          }
        }.listStyle(.plain)
      }
    }
  }
  private func mutate(_ id: String, _ verb: String, _ update: (inout FlowSwipeTask) -> Void) { guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }; update(&tasks[i]); report("\(verb) \(id)") }
  private func remove(_ id: String) { guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }; tasks.remove(at: i); report("Deleted \(id)") }
  private func report(_ prefix: String) { let c = counts; status?.wrappedValue = "\(prefix) · Pinned: \(c.pinned) · Done: \(c.done) · Archived: \(c.archived)" }
}

private struct FlowRefreshCardView: View {
  let status: Binding<String>?; @Environment(\.colorScheme) private var scheme
  var body: some View { FlowRefreshListView(border: FlowChrome.hairline(scheme), status: status) }
}
private struct FlowRefreshListView: View {
  let border: Color; let status: Binding<String>?
  @State private var refreshCount = 0; @State private var isRefreshing = false; @State private var lastSynced: String? = nil
  var body: some View {
    FlowChrome.framedBox(border) {
      List {
        HStack(spacing: 4) {
          Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 9)).foregroundStyle(Color.blue)
          Text(verbatim: isRefreshing ? "Syncing…" : (lastSynced.map { "Synced \($0)" } ?? "Pull to refresh")).font(.system(size: 9, weight: .semibold)).lineLimit(1)
          Spacer(minLength: 2); FlowChrome.pill("#\(refreshCount)", .blue)
        }
        Text("Sheet contrast").font(.system(size: 9.5)).lineLimit(1)
        Text("Swipe labels").font(.system(size: 9.5)).lineLimit(1)
      }.listStyle(.plain).accessibilityIdentifier("list:Interactive List").refreshable { await performRefresh() }
    }
  }
  @MainActor private func performRefresh() async {
    isRefreshing = true; status?.wrappedValue = "Syncing… (#\(refreshCount + 1))"
    try? await Task.sleep(nanoseconds: 500_000_000)
    guard !Task.isCancelled else { isRefreshing = false; return }
    refreshCount += 1; let stamp = Self.clockStamp(Date()); lastSynced = stamp; isRefreshing = false; status?.wrappedValue = "Synced #\(refreshCount) · \(stamp)"
  }
  nonisolated private static func clockStamp(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date); let p: (Int) -> String = { $0 < 10 ? "0\($0)" : "\($0)" }
    return "\(p(c.hour ?? 0)):\(p(c.minute ?? 0)):\(p(c.second ?? 0))"
  }
}

// MARK: - 7 & 8. Desktop List Selection & Grouped Form Edit
private struct DesktopWorkspaceListView: View {
  private static let files = ["Package.swift", "README.md", "GalleryRootView.swift", "ControlsGalleryViews.swift"]
  let status: Binding<String>?; @State private var selectedFile: String? = "README.md"; @Environment(\.colorScheme) private var scheme
  var body: some View {
    let selState = $selectedFile, out = status
    let selBind = Binding<String?>(get: { selState.wrappedValue }, set: { selState.wrappedValue = $0; out?.wrappedValue = "Selected: \($0 ?? "None")" })
    FlowChrome.framedBox(FlowChrome.hairline(scheme)) {
      List(selection: selBind) {
        Section {
          ForEach(Self.files, id: \.self) { file in HStack(spacing: 4) { Image(systemName: "doc.text").font(.system(size: 8.5)).foregroundStyle(Color.blue); Text(verbatim: file).font(.system(size: 9.5)).lineLimit(1) }.tag(file) }
        } header: { Text("Workspace Files").font(.system(size: 8.5, weight: .semibold)) } footer: { Text(verbatim: "Selected: \(selectedFile ?? "None")").font(.system(size: 8.5)) }
      }.listStyle(.plain).accessibilityIdentifier("list:Workspace Files")
    }
  }
}

private struct DesktopSettingsFormView: View {
  private static let channels = ["Stable", "Beta", "Nightly"]
  let status: Binding<String>?; @State private var appName = "DesktopUIGallery"; @State private var diagnostics = false; @State private var channel = "Stable"; @Environment(\.colorScheme) private var scheme
  var body: some View {
    let nState = $appName, dState = $diagnostics, cState = $channel, out = status
    let nameBind = Binding(get: { nState.wrappedValue }, set: { nState.wrappedValue = $0; out?.wrappedValue = Self.summary($0, dState.wrappedValue, cState.wrappedValue) })
    let diagBind = Binding(get: { dState.wrappedValue }, set: { dState.wrappedValue = $0; out?.wrappedValue = Self.summary(nState.wrappedValue, $0, cState.wrappedValue) })
    let chanBind = Binding(get: { cState.wrappedValue }, set: { cState.wrappedValue = $0; out?.wrappedValue = Self.summary(nState.wrappedValue, dState.wrappedValue, $0) })
    FlowChrome.framedBox(FlowChrome.hairline(scheme)) {
      Form {
        Section("General") {
          TextField("Application Name", text: nameBind, prompt: Text(verbatim: "Application Name")).font(.system(size: 9.5)).controlSize(.mini)
          Toggle("Send anonymous diagnostics", isOn: diagBind).font(.system(size: 9.5)).controlSize(.mini)
        }
        Section("Release Channel") {
          Picker("Channel", selection: chanBind) { ForEach(Self.channels, id: \.self) { Text(verbatim: $0).tag($0) } }.pickerStyle(.menu).font(.system(size: 9.5)).controlSize(.mini)
          LabeledContent("Active Channel", value: channel).font(.system(size: 9))
        }
      }.formStyle(.grouped)
    }
  }
  nonisolated private static func summary(_ name: String, _ diag: Bool, _ channel: String) -> String { "Form: \(name) · Diag \(diag ? "On" : "Off") · \(channel)" }
}
