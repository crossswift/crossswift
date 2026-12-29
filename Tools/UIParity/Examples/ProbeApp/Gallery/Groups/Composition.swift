import Foundation
import SwiftUI

/// Composition group: minimal interactive Desktop shell/section/form cards and Mobile Flows/Theme
/// snippets grounded in DesktopUIGallery and MobileUIGallery (excluding mobile liquid glass).
enum GalleryCompositionGroup: GalleryGroup {
  static let groupID = "composition"

  static let templates: [GalleryPageTemplate] = [
    page("desktop-composition", "Desktop Composition", .desktop, desktopRows),
    page("mobile-composition-flows", "Mobile Flows Composition", .mobile, mobileFlowRows),
    page("mobile-composition-theme", "Mobile Theme & Inspector", .mobile, mobileThemeRows),
    page("desktop-composition-shell", "Desktop Shell & Launch", .desktop, desktopShellRows),
    page("mobile-composition-inspector", "Mobile Inspector & Badge", .mobile, mobileInspectorRows),
  ] + flowInteractionTemplates + themeInteractionTemplates

  // MARK: - Page Data

  private static let desktopRows: [CompRow] = [
    .init("section.withSubtitle", "withSubtitle", "Section", "GallerySection card with title, subtitle, and 16pt contentPadding", .sectionCard("Buttons", "Styles & roles", true), status: "Section: Resting", plans: ["desktop/helper/section/card/with-subtitle"]),
    .init("section.zeroPadding", "zeroPadding", "Edge Card", "GallerySection card with nil subtitle and 0pt contentPadding", .sectionCard("Edge Card", nil, false), plans: ["desktop/helper/section/card/zero-padding-no-subtitle"]),
    .init("shell.header.light", "light", "Detail Header", "GalleryRootView detail header with Buttons badge and Dark switch off", .detailHeader("Buttons", "Styles & roles", "capsule", .blue, false), status: "Header: Light"),
    .init("shell.header.dark", "darkOn", "Detail Dark", "GalleryRootView detail header with Picker badge and Dark switch on", .detailHeader("Picker", "Live bindings", "rectangle.split.3x1", .indigo, true), status: "Header: Dark"),
    .init("shell.miniSplit", "buttons", "Mini Split", "Interactive 2-item sidebar switcher paired with detail header", .miniSplit, status: "Page: Button"),
    .init("listForm.files", "readmeSelected", "Workspace List", "Selectable workspace files list with README.md active", .selectableFiles, status: "Selected: README.md", plans: ["desktop/list-form/controls/default"]),
    .init("listForm.form", "default", "Settings Form", "Compact grouped form with TextField, Toggle, and LabeledContent", .groupedForm, status: "Form: DesktopUI · On", plans: ["desktop/list-form/controls/default"]),
    .init("state.counterBadge", "zero", "Counter Badge", "EnvironmentCounterBadge showing Workspace: 0 with -1 and +1 actions", .counterBadge, status: "Count: 0", plans: ["desktop/helper/environment-counter-badge/counter/default"]),
  ]

  private static let mobileFlowRows: [CompRow] = [
    .init("flows.hub.summary", "default", "Flows Hub", "FlowsTabView readiness summary card with 3 projects and 3 Flows pill", .flowsHub(nil), status: "Flows: 3 ready", plans: ["mobile/flows/tab/hub/default"]),
    .init("flows.hub.scheduled", "scheduled", "Scheduled Hub", "Flows readiness card displaying green Scheduled banner", .flowsHub("v2.4 (High)"), status: "Scheduled: v2.4 (High)"),
    .init("flows.project.row", "level1", "Project Row", "Level 1 project row with 1/3 completion pill and tinted progress bar", .projectRow, status: "Verified: 1/3", plans: ["mobile/flows/projects/list/level-1"]),
    .init("flows.release.detail", "level2", "Release Detail", "Level 2 release overview with progress bar and blocker subtask row", .releaseDetail, status: "Subtask: In Progress", plans: ["mobile/flows/release/detail/level-2"]),
    .init("flows.release.notFound", "notFound", "Release Missing", "ReleaseDetailFlowView fallback state for unknown projectID", .statusPlaceholder("shippingbox", "Release Not Found", "Could not be located."), plans: ["mobile/flows/release/detail/not-found"]),
    .init("flows.subtask.verified", "verifiedDisabled", "Subtask Verified", "Level 3 verified subtask with disabled Mark Verified button", .subtaskInspector(true), status: "Subtask: Verified", plans: ["mobile/flows/subtask/inspector/verified-disabled-cta"]),
    .init("flows.subtask.inProgress", "inProgress", "Subtask Edit", "Level 3 in-progress subtask with Blocker toggle and active Verify CTA", .subtaskInspector(false), status: "Subtask: In Progress · Blocker"),
    .init("flows.subtask.notFound", "notFound", "Subtask Missing", "SubtaskInspectorFlowView fallback state for unknown subtaskID", .statusPlaceholder("doc.questionmark", "Subtask Not Found", nil), plans: ["mobile/flows/subtask/inspector/not-found"]),
    .init("flows.form.blank", "blank", "Form Blank", "Clean Release Form snippet with empty field, unchecked audit, no errors", .validatedForm(false), status: "Form: Blank", plans: ["mobile/flows/validated-form/form/blank"]),
    .init("flows.form.errors", "prefilledErrors", "Form Errors", "Prefilled Release Form with red attention banner and invalid email error", .validatedForm(true), status: "Errors: 3", plans: ["mobile/flows/validated-form/form/prefilled-errors"]),
    .init("flows.list.loaded", "loaded", "List Loaded", "Interactive list Loaded state with Pinned header and checkable task row", .listLoaded, status: "Task: Active", plans: ["mobile/flows/interactive-list/state-machine/loaded"]),
    .init("flows.list.loading", "loading", "List Loading", "Static-safe loading state with determinate bar and 3 placeholder rows", .listLoading, plans: ["mobile/flows/interactive-list/state-machine/loading"]),
    .init("flows.list.empty", "empty", "List Empty", "Empty list placeholder with Restore Tasks prominent CTA", .listAction("tray", "No Active Tasks", "All items archived.", "Restore Tasks", "Restored: 5 tasks"), status: "State: Empty", plans: ["mobile/flows/interactive-list/state-machine/empty"]),
    .init("flows.list.error", "error", "List Error", "Network error placeholder with Retry Sync prominent CTA", .listAction("wifi.exclamationmark", "Sync Interrupted", "Ledger unreachable.", "Retry Sync", "Retry: Synced"), status: "State: Error", plans: ["mobile/flows/interactive-list/state-machine/error"]),
  ]

  private static let mobileThemeRows: [CompRow] = {
    let base = ["mobile/theme/sections/default"]
    return [
      .init("theme.appearance", "system", "Appearance", "ThemeTabView segmented Appearance picker with 4 adaptive surface swatches", .themeAppearance, status: "Appearance: Sys", plans: base),
      .init("theme.accent", "blue", "Accent Blue", "ThemeTabView 4 accent swatches with Blue selected and active hex token", .themeAccent(0), status: "Accent: Blue (#007AFF)", plans: base),
      .init("theme.accent.coral", "coralCompact", "Accent Coral", "Pre-selected Coral accent swatch and active hex token preview", .themeAccent(3), status: "Accent: Coral (#F26657)"),
      .init("theme.density", "regular", "Density", "ThemeTabView segmented Density picker paired with live typography hierarchy", .themeDensity, status: "Density: Regular", plans: base),
      .init("theme.semanticTokens", "default", "Semantic Tokens", "ThemeTabView semantic Accent and Success token preview rows", .themeTokens, plans: base),
      .init("theme.sheetTrigger", "default", "Inspector Row", "ThemeTabView Open Native Inspector Sheet trigger row", .themeSheetTrigger, status: "Inspector: Idle", plans: base),
      .init("theme.inspector.toggles", "default", "Inspector Toggles", "NativeInspectorSheet Compact Density and Translucent Backdrop switches", .inspectorToggles, status: "Compact: Off · Backdrop: On"),
      .init("theme.inspector.applyBar", "default", "Apply Bar", "NativeInspectorSheet bottom Apply Settings and destructive Reset actions", .inspectorApplyBar, status: "Inspector: Ready"),
    ]
  }()

  private static let desktopShellRows: [CompRow] = [
    .init("shell.default", "default", "Shell Default", "Minimal desktop sidebar/detail linked controller initialized with default nil override (Buttons)", .shellLinked(nil), status: "Page: buttons", plans: ["desktop/root/shell/default", "desktop/root/shell/sidebar-select"]),
    .init("shell.launchOverride", "launchOverride", "Launch Override", "Desktop sidebar/detail controller initialized with launch page override parameter (presentation)", .shellLinked("presentation"), status: "Page: presentation", plans: ["desktop/root/shell/launch-page-override"]),
    .init("shell.darkModeToggle", "darkToggle", "Shell Dark Switch", "Desktop shell detail header Dark switch toggling scoped light/dark appearance", .shellDarkSwitch, status: "Dark: Off", plans: ["desktop/root/shell/dark-mode-toggle"]),
  ]

  private static let mobileInspectorRows: [CompRow] = [
    .init("inspector.sheetDetents", "detentSheet", "Inspector Sheet", "Mobile Inspector preview card and live .sheet with medium/large detents, appearance, accent, density, and Apply/Reset readback", .inspectorSheet, status: "Sheet: Closed · Medium", plans: ["mobile/shared/inspector-sheet/sheet/medium-detent", "mobile/shared/inspector-sheet/sheet/large-detent", "mobile/shared/inspector-sheet/sheet/configure-and-apply", "mobile/theme/actions/open-inspector-and-reset"]),
    .init("iconBadge.templateIcon", "template38", "Template Badge", "38pt generic GalleryIconBadge hosting resizable .renderingMode(.template) icon", .templateBadge, status: "Badge: Blue · 38pt"),
  ]

  private static func page(_ slug: String, _ title: String, _ platform: GalleryPlatform, _ rows: [CompRow]) -> GalleryPageTemplate {
    .init(slug: slug, title: title, platform: platform, category: .composition, specimens: rows.map { $0.build(for: platform) })
  }
}

private struct CompRow: Sendable {
  let suffix, state, title, summary: String; let kind: CompKind; let status: String?; let plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: CompKind, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary; self.kind = kind; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let custom = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) { AnyView(CompositionSpecimenView(kind: viewKind, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).composition.\(suffix)", platform: platform, category: .composition, variant: meta.variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(custom))
  }
}

private enum CompTint: Sendable {
  case blue, indigo, mint, coral, pink
  var color: Color { switch self { case .blue: .blue; case .indigo: .indigo; case .mint: .mint; case .coral: Color(red: 0.95, green: 0.40, blue: 0.34); case .pink: .pink } }
}
private struct CompAccent: Sendable { let name, hex: String; let tint: CompTint }
private let compAccents: [CompAccent] = [.init(name: "Blue", hex: "#007AFF", tint: .blue), .init(name: "Indigo", hex: "#5856D6", tint: .indigo), .init(name: "Mint", hex: "#00C7BE", tint: .mint), .init(name: "Coral", hex: "#F26657", tint: .coral)]

private enum CompKind: Sendable {
  case sectionCard(String, String?, Bool), detailHeader(String, String, String, CompTint, Bool)
  case miniSplit, selectableFiles, groupedForm, counterBadge, shellLinked(String?), shellDarkSwitch
  case flowsHub(String?), projectRow, releaseDetail, statusPlaceholder(String, String, String?), subtaskInspector(Bool)
  case validatedForm(Bool), listLoaded, listLoading, listAction(String, String, String, String, String)
  case themeAppearance, themeAccent(Int), themeDensity, themeTokens, themeSheetTrigger, inspectorToggles, inspectorApplyBar, inspectorSheet, templateBadge
  var meta: (kind: String, variant: String) {
    switch self {
    case .sectionCard: ("sectionCard", "section.card"); case .detailHeader: ("shellHeader", "shell.detailHeader"); case .miniSplit: ("shellSplit", "shell.miniSplit"); case .shellLinked: ("shellSplit", "shell.linked")
    case .shellDarkSwitch: ("shellHeader", "shell.darkToggle"); case .selectableFiles: ("composedList", "list.selectable"); case .groupedForm: ("composedForm", "form.grouped"); case .counterBadge: ("composedCard", "state.counter")
    case .flowsHub: ("flowCard", "flows.hub"); case .projectRow: ("flowCard", "flows.projects"); case .releaseDetail: ("flowCard", "flows.release"); case .statusPlaceholder(_, let t, _): ("flowStatus", t.hasPrefix("Release") ? "flows.release" : "flows.subtask")
    case .subtaskInspector: ("flowInspector", "flows.subtask"); case .validatedForm: ("flowForm", "flows.validatedForm"); case .listLoaded, .listLoading, .listAction: ("flowList", "flows.interactiveList")
    case .themeAppearance: ("themePanel", "theme.appearance"); case .themeAccent: ("themePanel", "theme.accent"); case .themeDensity: ("themePanel", "theme.density"); case .themeTokens: ("themePanel", "theme.tokens")
    case .themeSheetTrigger: ("themePanel", "theme.sheetTrigger"); case .inspectorToggles: ("inspectorPanel", "inspector.controls"); case .inspectorApplyBar: ("inspectorPanel", "inspector.applyBar"); case .inspectorSheet: ("sheet", "inspector.detents"); case .templateBadge: ("iconBadge", "iconBadge.template")
    }
  }
  var seed: (Bool, Bool, Int, String) {
    switch self {
    case .detailHeader(_, _, _, _, let d): (d, false, 0, ""); case .selectableFiles, .projectRow: (false, false, 1, ""); case .groupedForm: (true, false, 0, "DesktopUI"); case .subtaskInspector(let v): (v, true, 0, "")
    case .validatedForm(let pre): (false, pre, 0, pre ? "alex.chen@invalid" : ""); case .themeAccent(let i): (false, false, i, ""); case .inspectorToggles: (false, true, 0, ""); default: (false, false, 0, "")
    }
  }
}

private struct CompositionSpecimenView: View {
  private static let files = ["Package.swift", "README.md", "RootView.swift"]
  let kind: CompKind, status: Binding<String>?
  @State private var flag: Bool; @State private var flag2: Bool; @State private var step: Int; @State private var text: String
  @Environment(\.colorScheme) private var colorScheme
  nonisolated init(kind: CompKind, status: Binding<String>?) {
    self.kind = kind; self.status = status; let s = kind.seed
    self._flag = State(initialValue: s.0); self._flag2 = State(initialValue: s.1); self._step = State(initialValue: s.2); self._text = State(initialValue: s.3)
  }
  private var cardBg: Color { colorScheme == .dark ? Color(white: 0.14) : Color(red: 0.955, green: 0.958, blue: 0.975) }
  private var hairline: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08) }
  var body: some View {
    switch kind {
    case .sectionCard(let title, let sub, let padded):
      VStack(alignment: .leading, spacing: padded ? 3 : 5) {
        VStack(alignment: .leading, spacing: 1) { Text(verbatim: title).font(.system(size: 11, weight: .semibold)).lineLimit(1); if let sub { Text(verbatim: sub).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1) } }
        VStack(alignment: .leading, spacing: 0) {
          if padded { Button { flag.toggle(); report(flag ? "Section: Highlighted" : "Section: Resting") } label: { Text(verbatim: flag ? "Active" : "Controls").font(.system(size: 10, weight: .medium)).foregroundStyle(flag ? Color.blue : Color.primary).lineLimit(1) }.buttonStyle(.plain) }
          else { HStack { Text("Row 1").font(.system(size: 9.5)); Spacer(); Text("0pt").font(.system(size: 9)).foregroundStyle(.secondary) }.padding(.horizontal, 8).padding(.vertical, 4).background(Color.blue.opacity(0.10)); Divider(); HStack { Text("Row 2").font(.system(size: 9.5)); Spacer(); Text("Edge").font(.system(size: 9)).foregroundStyle(.secondary) }.padding(.horizontal, 8).padding(.vertical, 4) }
        }.padding(padded ? 16 : 0).frame(maxWidth: .infinity, alignment: .leading).background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12)).clipShape(RoundedRectangle(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.gray.opacity(0.22), lineWidth: 1) }
      }.frame(width: 140)
    case .detailHeader(let title, let sub, let icon, let tint, _):
      VStack(spacing: 0) { HStack(spacing: 6) {
        ZStack { RoundedRectangle(cornerRadius: 6).fill(tint.color.opacity(0.16)).frame(width: 22, height: 22); Image(systemName: icon).resizable().aspectRatio(contentMode: .fit).foregroundStyle(tint.color).frame(width: 11, height: 11) }
        titlePair(title, sub, bold: true); Spacer(minLength: 2); Toggle("Dark", isOn: binding($flag) { $0 ? "Header: Dark" : "Header: Light" }).toggleStyle(.switch).labelsHidden().controlSize(.mini).fixedSize()
      }.padding(6); Divider() }.frame(width: 142).background(cardBg, in: RoundedRectangle(cornerRadius: 8))
    case .miniSplit:
      let items: [(String, String, Color)] = [("Button", "capsule", .blue), ("Picker", "rectangle.split.3x1", .indigo)], active = items[step % 2]
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 3) { ForEach(0..<2, id: \.self) { i in let sel = step % 2 == i; Button { step = i; report("Page: \(items[i].0)") } label: { HStack(spacing: 4) { Image(systemName: items[i].1).font(.system(size: 8.5)).foregroundStyle(items[i].2); Text(verbatim: items[i].0).font(.system(size: 9, weight: sel ? .semibold : .regular)).lineLimit(1) }.padding(.horizontal, 5).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading).background(sel ? Color.blue.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 5)) }.buttonStyle(.plain) } }.padding(4).frame(width: 62)
        Divider().frame(height: 46)
        VStack(alignment: .leading, spacing: 3) { HStack(spacing: 4) { Image(systemName: active.1).font(.system(size: 10, weight: .semibold)).foregroundStyle(active.2); Text(verbatim: active.0).font(.system(size: 10, weight: .bold)).lineLimit(1) }; Text("Detail view").font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1) }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
      }.frame(width: 140, height: 58).background(cardBg, in: RoundedRectangle(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(hairline, lineWidth: 1) }
    case .selectableFiles:
      VStack(alignment: .leading, spacing: 2) {
        ForEach(0..<Self.files.count, id: \.self) { i in let sel = i == step % Self.files.count; Button { step = i; report("Selected: \(Self.files[i])") } label: { HStack(spacing: 5) { Image(systemName: "doc.text").font(.system(size: 9)).foregroundStyle(sel ? Color.white : Color.blue); Text(verbatim: Self.files[i]).font(.system(size: 9.5, weight: sel ? .semibold : .regular)).foregroundStyle(sel ? Color.white : Color.primary).lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 6).padding(.vertical, 2.5).background(sel ? Color.blue : Color.clear, in: RoundedRectangle(cornerRadius: 5)) }.buttonStyle(.plain) }
        Text(verbatim: "Selected: \(Self.files[step % Self.files.count])").font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 4)
      }.padding(4).frame(width: 140).background(cardBg, in: RoundedRectangle(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(hairline, lineWidth: 1) }
    case .groupedForm:
      let curFlag = flag, curText = text
      card(pad: 6) { VStack(alignment: .leading, spacing: 3) {
        TextField("App", text: binding($text) { "Form: \($0) · \(curFlag ? "On" : "Off")" }, prompt: Text(verbatim: "App")).textFieldStyle(.roundedBorder).font(.system(size: 10)).controlSize(.mini)
        Toggle(isOn: binding($flag) { "Form: \(curText) · \($0 ? "On" : "Off")" }) { Text("Auto updates").font(.system(size: 9.5)).lineLimit(1) }.toggleStyle(.switch).controlSize(.mini)
        LabeledContent("Channel", value: "Stable").font(.system(size: 9))
      } }
    case .counterBadge:
      VStack(spacing: 5) { Text(verbatim: "Workspace: \(step)").font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1); HStack(spacing: 6) { Button("-1") { step -= 1; report("Count: \(step)") }.buttonStyle(.bordered); Button("+1") { step += 1; report("Count: \(step)") }.buttonStyle(.borderedProminent) }.controlSize(.mini) }.padding(8).frame(width: 138).background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    case .flowsHub(let scheduled):
      Button { step = (step + 1) % 3; report("Flows: \(step + 1)/3 selected") } label: { card { VStack(alignment: .leading, spacing: 5) { HStack(spacing: 6) { iconBadge("arrow.triangle.branch", .blue); titlePair("User Flows", "3 projects · 3/6"); Spacer(minLength: 2); pill("3 Flows", .blue) }; if let scheduled { Label(scheduled, systemImage: "checkmark.circle.fill").font(.system(size: 8.5, weight: .medium)).foregroundStyle(.green).lineLimit(1) } } } }.buttonStyle(.plain)
    case .projectRow:
      let count = max(1, min(3, step))
      Button { step = count >= 3 ? 1 : count + 1; report("Verified: \(step)/3") } label: { card { VStack(alignment: .leading, spacing: 5) { HStack(spacing: 6) { iconBadge("sparkles.rectangle.stack.fill", .blue); VStack(alignment: .leading, spacing: 1) { Text("SwiftUI Kit").font(.system(size: 10, weight: .semibold)).lineLimit(1); Text("v2.4 · release/2.4").font(.system(size: 8, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1) }; Spacer(minLength: 2); pill("\(count)/3", .blue) }; ProgressView(value: Double(count) / 3.0).tint(.blue) } } }.buttonStyle(.plain)
    case .releaseDetail:
      Button { flag.toggle(); report(flag ? "Subtask: Verified" : "Subtask: In Progress") } label: { card(pad: 6) { VStack(alignment: .leading, spacing: 4) { HStack { Text("v2.4.0-rc1").font(.system(size: 9.5, weight: .semibold)).lineLimit(1); Spacer(); Text(flag ? "67%" : "33%").font(.system(size: 9.5, weight: .bold)).monospacedDigit().foregroundStyle(.blue) }; ProgressView(value: flag ? 0.67 : 0.33).tint(.blue); Divider(); HStack(spacing: 4) { Image(systemName: flag ? "checkmark.seal.fill" : "clock.arrow.circlepath").font(.system(size: 10)).foregroundStyle(flag ? Color.green : Color.orange); Text("Sheet detents").font(.system(size: 9, weight: .medium)).lineLimit(1); Spacer(minLength: 2); pill("Blocker", .red) } } } }.buttonStyle(.plain)
    default: secondaryBody
    }
  }

  @ViewBuilder private var secondaryBody: some View {
    switch kind {
    case .statusPlaceholder(let icon, let title, let desc): statusCard(icon, title, desc, cta: nil, action: {})
    case .subtaskInspector:
      card { VStack(alignment: .leading, spacing: 5) {
        if flag { HStack(spacing: 4) { Text("Dynamic Type").font(.system(size: 9.5, weight: .semibold)).lineLimit(1); Spacer(minLength: 2); pill("Verified", .green) } }
        else { Toggle(isOn: binding($flag2) { "Subtask: In Progress · \($0 ? "Blocker" : "Normal")" }) { Text("Blocker").font(.system(size: 9.5, weight: .medium)) }.toggleStyle(.switch).tint(.red).controlSize(.mini) }
        Button { flag = true; report("Subtask: Verified") } label: { Text(flag ? "Mark Verified" : "Verify & Return").font(.system(size: 9.5, weight: .semibold)).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.mini).disabled(flag)
      } }
    case .validatedForm(let pre): validatedFormView(prefillErrors: pre)
    case .listLoaded:
      card(pad: 6) { VStack(alignment: .leading, spacing: 4) { HStack(spacing: 4) { pill("Loaded", .blue); pill("2 Pinned", .orange); Spacer(minLength: 0) }; Divider(); Button { flag.toggle(); report(flag ? "Task: Completed" : "Task: Active") } label: { HStack(spacing: 5) { Image(systemName: flag ? "checkmark.circle.fill" : "circle").font(.system(size: 11)).foregroundStyle(flag ? Color.green : Color.secondary); Text("Sheet contrast").font(.system(size: 9.5, weight: .medium)).strikethrough(flag, color: .secondary).foregroundStyle(flag ? Color.secondary : Color.primary).lineLimit(1); Spacer(minLength: 2); pill("High", .red) } }.buttonStyle(.plain) } }
    case .listLoading:
      card { VStack(alignment: .leading, spacing: 4) { HStack(spacing: 6) { Text("Refreshing…").font(.system(size: 9, weight: .semibold)).lineLimit(1); ProgressView(value: 0.45).tint(.blue) }; ForEach(0..<3, id: \.self) { i in HStack(spacing: 5) { Circle().fill(Color.gray.opacity(0.28)).frame(width: 9, height: 9); RoundedRectangle(cornerRadius: 3).fill(Color.gray.opacity(0.24)).frame(width: i == 1 ? 74 : 92, height: 7); Spacer(minLength: 0) } } } }
    case .listAction(let icon, let title, let desc, let cta, let res): statusCard(icon, title, desc, cta: cta) { flag.toggle(); report(res) }
    case .themeAppearance:
      let modes = ["Sys", "Light", "Dark"], swatches: [Color] = [colorScheme == .dark ? Color(white: 0.04) : Color(red: 0.949, green: 0.949, blue: 0.969), colorScheme == .dark ? Color(white: 0.11) : .white, colorScheme == .dark ? Color(white: 0.16) : Color(red: 0.965, green: 0.967, blue: 0.98), .blue]
      card(pad: 6, align: .center) { VStack(spacing: 5) { Picker(selection: binding($step) { "Appearance: \(modes[$0 % modes.count])" }) { ForEach(0..<modes.count, id: \.self) { i in Text(verbatim: modes[i]).tag(i) } } label: { Text("Appearance") }.pickerStyle(.segmented).labelsHidden().controlSize(.mini); HStack(spacing: 5) { ForEach(0..<swatches.count, id: \.self) { i in RoundedRectangle(cornerRadius: 5, style: .continuous).fill(swatches[i]).frame(height: 18).overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(hairline, lineWidth: 1) } } } } }
    case .themeAccent:
      let active = compAccents[step % compAccents.count]
      card(pad: 6, align: .center) { VStack(spacing: 5) {
        HStack(spacing: 8) { ForEach(0..<compAccents.count, id: \.self) { i in let item = compAccents[i], sel = i == step % compAccents.count; Button { step = i; report("Accent: \(item.name) (\(item.hex))") } label: { ZStack { Circle().fill(item.tint.color.gradient).frame(width: 22, height: 22); if sel { Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white) } }.padding(2).overlay { Circle().strokeBorder(sel ? item.tint.color : .clear, lineWidth: 1.5) } }.buttonStyle(.plain).accessibilityLabel(item.name) } }
        LabeledContent("Token", value: active.hex).font(.system(size: 9))
      } }
    case .themeDensity:
      let compact = step % 2 == 1
      card(pad: 6) { VStack(alignment: .leading, spacing: 4) { Picker(selection: binding($step) { $0 == 1 ? "Density: Compact" : "Density: Regular" }) { Text("Regular").tag(0); Text("Compact").tag(1) } label: { Text("Density") }.pickerStyle(.segmented).labelsHidden().controlSize(.mini); VStack(alignment: .leading, spacing: compact ? 1 : 3) { Text("Headline Hierarchy").font(.system(size: 10, weight: .semibold)).lineLimit(1); Text("Supporting metadata").font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1); Text("120.0 Hz · 99.4%").font(.system(size: 8)).monospacedDigit().foregroundStyle(.tertiary).lineLimit(1) } } }
    case .themeTokens:
      let rows: [(String, Color)] = [("Accent", .blue), ("Success", .green)]
      card { VStack(spacing: 4) { ForEach(0..<rows.count, id: \.self) { i in HStack(spacing: 6) { Circle().fill(rows[i].1.gradient).frame(width: 14, height: 14); Text(verbatim: rows[i].0).font(.system(size: 9.5, weight: .medium)).lineLimit(1); Spacer(minLength: 2); pill("Sample", rows[i].1) } } } }
    case .themeSheetTrigger:
      Button { step += 1; report("Inspector: Opened (\(step))") } label: { card { HStack(spacing: 6) { iconBadge("rectangle.bottomhalf.inset.filled", .blue); titlePair("Inspector Sheet", "Medium & large"); Spacer(minLength: 2); Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary) } } }.buttonStyle(.plain)
    case .inspectorToggles:
      let b1 = flag, b2 = flag2
      card { VStack(spacing: 4) { Toggle(isOn: binding($flag) { "Compact: \($0 ? "On" : "Off") · Backdrop: \(b2 ? "On" : "Off")" }) { Text("Compact").font(.system(size: 9.5)) }.toggleStyle(.switch).controlSize(.mini); Toggle(isOn: binding($flag2) { "Compact: \(b1 ? "On" : "Off") · Backdrop: \($0 ? "On" : "Off")" }) { Text("Backdrop").font(.system(size: 9.5)) }.toggleStyle(.switch).controlSize(.mini) } }
    case .inspectorApplyBar:
      card(pad: 6, align: .center) { VStack(spacing: 4) { Divider(); Button { step += 1; report("Applied (\(step))") } label: { Text("Apply Settings").font(.system(size: 9.5, weight: .semibold)).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.mini); Button("Reset", role: .destructive) { step = 0; report("Reset Defaults") }.buttonStyle(.bordered).controlSize(.mini) } }
    case .shellLinked(let override): DesktopShellLinkedView(launchOverride: override, status: status)
    case .shellDarkSwitch:
      let resolved: ColorScheme = flag ? .dark : colorScheme, bg = resolved == .dark ? Color(white: 0.14) : Color(red: 0.955, green: 0.958, blue: 0.975)
      VStack(spacing: 0) {
        HStack(spacing: 5) { ZStack { RoundedRectangle(cornerRadius: 5).fill(Color.blue.opacity(0.16)).frame(width: 20, height: 20); Image(systemName: "capsule").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.blue) }; Text("Buttons").font(.system(size: 10, weight: .bold)).lineLimit(1); Spacer(minLength: 2); Toggle("Dark", isOn: binding($flag) { $0 ? "Dark: On" : "Dark: Off" }).toggleStyle(.switch).labelsHidden().controlSize(.mini).fixedSize() }.padding(.horizontal, 6).padding(.vertical, 5)
        Divider(); Text(resolved == .dark ? "Dark appearance" : "Light appearance").font(.system(size: 8.5)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.vertical, 4)
      }.frame(width: 142).background(bg, in: RoundedRectangle(cornerRadius: 8)).environment(\.colorScheme, resolved)
    case .inspectorSheet: InspectorDetentSheetView(status: status)
    case .templateBadge:
      Button { step = (step + 1) % compAccents.count; report("Badge: \(compAccents[step].name) · 38pt") } label: { TemplateIconBadge(icon: Image(systemName: "sparkles").renderingMode(.template).resizable().aspectRatio(contentMode: .fit).frame(width: 22, height: 22).accessibilityLabel("Template Icon"), tint: compAccents[step % compAccents.count].tint.color, size: 38) }.buttonStyle(.plain)
    default: EmptyView()
    }
  }

  private func validatedFormView(prefillErrors: Bool) -> some View {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines), validEmail = trimmed.contains("@") && trimmed.contains(".") && !trimmed.hasSuffix(".")
    let hasError = prefillErrors ? (!validEmail || !flag) : (flag2 && (trimmed.count < 3 || !flag))
    return card(width: 142, pad: 6) { VStack(alignment: .leading, spacing: 3) {
      if prefillErrors && hasError { HStack(spacing: 4) { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(.red); Text("3 Need Attention").font(.system(size: 9, weight: .semibold)).foregroundStyle(.red).lineLimit(1) } }
      HStack(spacing: 4) {
        TextField(prefillErrors ? "Email" : "Project", text: binding($text) { $0.isEmpty ? "Form: Blank" : "Input: \($0)" }, prompt: Text(verbatim: prefillErrors ? "Email" : "Project Name")).textFieldStyle(.roundedBorder).font(.system(size: 9.5)).controlSize(.mini)
        if hasError { Image(systemName: "exclamationmark.circle.fill").font(.system(size: 10)).foregroundStyle(.red) } else if flag2 || (prefillErrors && !hasError) { Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(.green) }
      }
      if prefillErrors { HStack(spacing: 4) { Text(hasError ? "Valid email req." : "Validation Passed").font(.system(size: 8.5, weight: .medium)).foregroundStyle(hasError ? Color.red : Color.green).lineLimit(1); Spacer(minLength: 2); Button("Autofill") { text = "maya@swift.dev"; flag = true; flag2 = true; report("Validation Passed") }.buttonStyle(.borderedProminent).controlSize(.mini) } }
      else { HStack(spacing: 4) { Toggle(isOn: binding($flag) { "Audit: \($0 ? "Confirmed" : "Unchecked")" }) { Text("Audit").font(.system(size: 9)) }.toggleStyle(.switch).controlSize(.mini); Spacer(minLength: 2); Button("Schedule") { flag2 = true; report(trimmed.count >= 3 && flag ? "Scheduled" : "Errors: Fix fields") }.buttonStyle(.borderedProminent).controlSize(.mini) } }
    } }
  }
  private func statusCard(_ icon: String, _ title: String, _ desc: String?, cta: String?, action: @escaping () -> Void) -> some View {
    card(align: .center) { VStack(spacing: 3) { HStack(spacing: 4) { Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary); Text(verbatim: title).font(.system(size: 10, weight: .semibold)).lineLimit(1) }; if let desc { Text(verbatim: desc).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1) }; if let cta { Button(cta, action: action).buttonStyle(.borderedProminent).controlSize(.mini) } } }
  }
  private func report(_ message: String) { status?.wrappedValue = message }
  private func binding<T>(_ state: Binding<T>, _ format: @escaping @Sendable (T) -> String) -> Binding<T> { guard let status else { return state }; return Binding(get: { state.wrappedValue }, set: { state.wrappedValue = $0; status.wrappedValue = format($0) }) }
  private func card<V: View>(width: CGFloat = 140, pad: CGFloat = 7, align: Alignment = .leading, @ViewBuilder _ content: () -> V) -> some View { content().padding(pad).frame(width: width, alignment: align).background(cardBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }
  private func titlePair(_ title: String, _ sub: String, bold: Bool = false) -> some View { VStack(alignment: .leading, spacing: 1) { Text(verbatim: title).font(.system(size: bold ? 10.5 : 10, weight: bold ? .bold : .semibold)).lineLimit(1); Text(verbatim: sub).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1) } }
  private func iconBadge(_ name: String, _ tint: Color) -> some View { Image(systemName: name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white).frame(width: 22, height: 22).background(tint.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous)) }
  private func pill(_ title: String, _ tint: Color) -> some View { Text(verbatim: title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(tint).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 2).background(tint.opacity(0.14), in: Capsule()) }
}

private enum ShellPage: String, CaseIterable, Identifiable, Hashable, Sendable {
  case buttons, pickers, presentation
  var id: String { rawValue }
  var label: String { switch self { case .buttons: "Button"; case .pickers: "Picker"; case .presentation: "Overlays" } }
  var icon: String { switch self { case .buttons: "capsule"; case .pickers: "rectangle.split.3x1"; case .presentation: "macwindow" } }
  var tint: Color { switch self { case .buttons: .blue; case .pickers: .indigo; case .presentation: .pink } }
  static func resolve(launchOverride: String?) -> ShellPage { launchOverride.flatMap(ShellPage.init(rawValue:)) ?? .buttons }
}

private struct DesktopShellLinkedView: View {
  let status: Binding<String>?; @State private var selection: String?
  @State private var taps = 0; @State private var pickerChoice = 0; @State private var sheetOpen = false
  @Environment(\.colorScheme) private var colorScheme
  init(launchOverride: String?, status: Binding<String>?) { self.status = status; self._selection = State(initialValue: ShellPage.resolve(launchOverride: launchOverride).rawValue) }
  var body: some View {
    let page = ShellPage.resolve(launchOverride: selection), selState = $selection, out = status
    let selBind = Binding<String?>(get: { selState.wrappedValue }, set: { next in let resolved = ShellPage.resolve(launchOverride: next); selState.wrappedValue = resolved.rawValue; out?.wrappedValue = "Page: \(resolved.rawValue)" })
    let border = colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
    HStack(spacing: 0) {
      List(selection: selBind) { ForEach(ShellPage.allCases) { item in HStack(spacing: 3) { Image(systemName: item.icon).font(.system(size: 8.5)).foregroundStyle(item.tint); Text(verbatim: item.label).font(.system(size: 9.5)).lineLimit(1) }.tag(item.rawValue).accessibilityIdentifier("sidebar.\(item.rawValue)") } }.listStyle(.plain).frame(width: 72)
      Divider()
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 4) { ZStack { RoundedRectangle(cornerRadius: 4).fill(page.tint.opacity(0.16)).frame(width: 16, height: 16); Image(systemName: page.icon).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(page.tint) }; Text(verbatim: page.label).font(.system(size: 9.5, weight: .bold)).lineLimit(1) }
        Divider(); detailPage(for: page)
      }.padding(5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }.frame(width: 146, height: 78).clipped().overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) }
  }
  @ViewBuilder private func detailPage(for page: ShellPage) -> some View {
    switch page {
    case .buttons: Button("Tap \(taps)") { taps += 1; status?.wrappedValue = "Page: buttons · Taps \(taps)" }.buttonStyle(.borderedProminent).controlSize(.mini)
    case .pickers:
      let pState = $pickerChoice, out = status
      let pBind = Binding(get: { pState.wrappedValue }, set: { next in pState.wrappedValue = next; out?.wrappedValue = "Page: pickers · \(next == 0 ? "A" : "B")" })
      Picker("Mode", selection: pBind) { Text("A").tag(0); Text("B").tag(1) }.pickerStyle(.segmented).labelsHidden().controlSize(.mini)
    case .presentation:
      let sState = $sheetOpen, out = status
      let sBind = Binding(get: { sState.wrappedValue }, set: { next in sState.wrappedValue = next; if !next && out?.wrappedValue == "Page: presentation · Sheet Open" { out?.wrappedValue = "Page: presentation · Dismissed" } })
      Button("Sheet") { sheetOpen = true; status?.wrappedValue = "Page: presentation · Sheet Open" }.buttonStyle(.bordered).controlSize(.mini)
        .sheet(isPresented: sBind) { VStack(spacing: 8) { Text("Presentation").font(.headline); Button("Close") { sheetOpen = false; status?.wrappedValue = "Page: presentation · Closed" }.buttonStyle(.borderedProminent) }.padding(16) }
    }
  }
}

private struct TemplateIconBadge<Icon: View>: View {
  let icon: Icon; let tint: Color; let size: CGFloat
  var body: some View { icon.font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white).frame(width: size, height: size).background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)) }
}

private struct InspectorDetentSheetView: View {
  private static let schemes = ["Sys", "Light", "Dark"]
  let status: Binding<String>?; @State private var presented = false; @State private var detent: PresentationDetent = .medium
  @State private var schemeIdx = 0; @State private var accentIdx = 0; @State private var compact = false; @State private var backdrop = true; @Environment(\.colorScheme) private var colorScheme
  private var detentLabel: String { detent == .large ? "Large" : "Medium" }
  var body: some View {
    let bg = colorScheme == .dark ? Color(white: 0.14) : Color(red: 0.955, green: 0.958, blue: 0.975), pState = $presented, out = status
    let presentBind = Binding(get: { pState.wrappedValue }, set: { next in pState.wrappedValue = next; if !next, let cur = out?.wrappedValue, !cur.hasPrefix("Applied:"), !cur.hasPrefix("Sheet: Closed") { out?.wrappedValue = "Sheet: Dismissed" } })
    VStack(spacing: 4) {
      Capsule().fill(Color.gray.opacity(0.45)).frame(width: 28, height: 3.5)
      HStack(spacing: 4) { Text("Inspector").font(.system(size: 10, weight: .semibold)).lineLimit(1); Spacer(minLength: 2); Text(verbatim: detentLabel).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(compAccents[accentIdx].tint.color).padding(.horizontal, 5).padding(.vertical, 1.5).background(compAccents[accentIdx].tint.color.opacity(0.14), in: Capsule()) }
      HStack(spacing: 5) { Button("Open") { presented = true; status?.wrappedValue = "Sheet: Open (\(detentLabel))" }.buttonStyle(.borderedProminent); Button("Reset") { resetDefaults() }.buttonStyle(.bordered) }.controlSize(.mini)
    }.padding(6).frame(width: 140).background(bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      .onChange(of: detent) { next in if presented { status?.wrappedValue = next == .large ? "Detent: Large" : "Detent: Medium" } }
      .sheet(isPresented: presentBind) { sheetBody.presentationDetents([.medium, .large], selection: $detent).presentationDragIndicator(.visible) }
  }
  private var sheetBody: some View {
    let scState = $schemeIdx, cpState = $compact, bdState = $backdrop, out = status
    let scBind = Binding(get: { scState.wrappedValue }, set: { next in scState.wrappedValue = next; out?.wrappedValue = "Appearance: \(Self.schemes[next % Self.schemes.count])" })
    let cpBind = Binding(get: { cpState.wrappedValue }, set: { next in cpState.wrappedValue = next; out?.wrappedValue = "Compact: \(next ? "On" : "Off")" })
    let bdBind = Binding(get: { bdState.wrappedValue }, set: { next in bdState.wrappedValue = next; out?.wrappedValue = "Backdrop: \(next ? "On" : "Off")" })
    return VStack(alignment: .leading, spacing: 10) {
      HStack { Text("Inspector").font(.headline); Spacer(); Button("Done") { presented = false; status?.wrappedValue = "Sheet: Closed (\(compAccents[accentIdx].name))" }.buttonStyle(.bordered) }
      Picker("Appearance", selection: scBind) { ForEach(0..<Self.schemes.count, id: \.self) { i in Text(verbatim: Self.schemes[i]).tag(i) } }.pickerStyle(.segmented)
      HStack(spacing: 10) { ForEach(0..<compAccents.count, id: \.self) { i in let item = compAccents[i], sel = i == accentIdx; Button { accentIdx = i; status?.wrappedValue = "Accent: \(item.name)" } label: { Circle().fill(item.tint.color.gradient).frame(width: 26, height: 26).overlay { if sel { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.white) } } }.buttonStyle(.plain).accessibilityLabel(item.name) } }
      Toggle("Compact Row Density", isOn: cpBind); Toggle("Translucent Sheet Backdrop", isOn: bdBind)
      HStack(spacing: 8) { Button("Apply Settings") { presented = false; status?.wrappedValue = "Applied: \(Self.schemes[schemeIdx]) · \(compAccents[accentIdx].name) · \(compact ? "Compact" : "Regular") · \(backdrop ? "Translucent" : "Opaque")" }.buttonStyle(.borderedProminent); Button("Reset Theme Defaults", role: .destructive) { resetDefaults() }.buttonStyle(.bordered) }
    }.padding(18)
  }
  private func resetDefaults() { schemeIdx = 0; accentIdx = 0; compact = false; backdrop = true; detent = .medium; status?.wrappedValue = "Reset: Sys · Blue · Regular" }
}
