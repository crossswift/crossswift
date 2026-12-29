import Foundation
import SwiftUI

/// Actions group: genuine SwiftUI Menu, locally intercepted Link & rich attributed links,
/// ControlGroup, custom ButtonStyle, toolbar actions, keyboard shortcuts, and focus controls
/// for Desktop and Mobile, grounded in DesktopUIGallery and MobileUIGallery.
enum GalleryActionsGroup: GalleryGroup {
  static let groupID = "actions"

  static let templates: [GalleryPageTemplate] = [
    .init(slug: "desktop-actions", title: "Desktop Actions",
          platform: .desktop, category: .actions, specimens: makeDesktop()),
    .init(slug: "mobile-actions", title: "Mobile Actions",
          platform: .mobile, category: .actions, specimens: makeMobile()),
  ] + keyboardInteractionTemplates

  // MARK: - Matrices

  private static func makeDesktop() -> [GallerySpecimen] {
    let ml = ["desktop/menus-links/controls/default"], btn = ["desktop/buttons/standard-styles/default"]
    let tb = ["desktop/toolbar-search/catalog/default"], kb = ["desktop/keyboard-focus/command-list/default"]
    let rich = ["desktop/rich-text-links/attributed-text/default", "desktop/rich-text-links/inline-link/intercept-open-url"]
    let rows: [ActionRow] = [
      .init("menu.actions.default", "default", "Actions", "Desktop Actions pull-down menu with divider and destructive Move to Trash item", .actionsMenu, status: "Menu: Actions", plans: ml + ["desktop/menus-links/actions-menu/open"]),
      .init("menu.export.icon", "default", "Export", "Desktop Export pull-down menu with symbol label and PDF/PNG/SVG actions", .exportMenu(bordered: false), status: "Menu: Export", plans: ml + ["desktop/menus-links/export-menu/select-svg"]),
      .init("menu.actions.disabled", "disabled", "Actions", "Disabled desktop Actions pull-down menu", .actionsMenu, enabled: false, status: "Menu: Actions"),
      .init("link.plain.disabled", "disabled", "CrossSwiftUI", "Disabled plain desktop Link", .plainLink("CrossSwiftUI"), enabled: false, status: "Link: disabled"),
    ] + sharedActionRows(.desktop, linkPlans: ml, richPlans: rich, buttonPlans: btn) + [
      .init("button.saveShortcut.default", "save", "Save (⌘S)", "Prominent Save button with Cmd+S keyboardShortcut and tooltip", .shortcutButton("Save (⌘S)", "s", "Save the current document", true), status: "Save: idle", plans: btn),
      .init("controlGroup.format.default", "default", "Format", "Desktop ControlGroup with Bold, Italic, and Underline actions", .iconControlGroup(mobile: false), status: "Format: none", plans: btn),
      .init("toolbar.sort.default", "ascending", "Sort A→Z", "Desktop toolbar sort toggle paired with refresh action button", .toolbarSort, status: "Sort: A→Z", plans: tb),
      .init("toolbar.search.default", "empty", "Filter", "Desktop inline toolbar search field with submit and clear actions", .toolbarSearch("Filter…"), status: "Query: empty", plans: tb),
      .init("keyboard.runShortcut.default", "run", "Run (⌘R)", "Bordered command action button with Cmd+R keyboardShortcut", .shortcutButton("Run (⌘R)", "r", "Run selected command", false), status: "Run: idle", plans: kb),
      .init("keyboard.focusField.unfocused", "unfocused", "Command", "Focusable desktop command field with @FocusState toggle and onSubmit", .focusField("Command…", useNext: false), status: "Focus: idle"),
      .init("keyboard.commandList.default", "default", "Commands", "Unfocused desktop command list with Build Project selected", .commandList(["Build Project", "Run Tests"]), status: "Selected: Build Project", plans: kb),
    ]
    return rows.map { $0.build(for: .desktop) }
  }

  private static func makeMobile() -> [GallerySpecimen] {
    let menus = ["mobile/catalog/menus/stage/default"]
    let rows: [ActionRow] = [
      .init("menu.role.default", "default", "Role", "Prominent mobile Role pull-down menu with destructive Revoke Access", .roleMenu("Editor"), status: "Role: Editor", plans: menus + ["mobile/catalog/menus/role-menu/open-and-select"]),
      .init("menu.export.default", "default", "Export", "Bordered mobile Export pull-down menu with symbol label", .exportMenu(bordered: true), status: "Menu: Export"),
      .init("menu.role.disabled", "disabled", "Role", "Disabled prominent mobile Role pull-down menu", .roleMenu("Editor"), enabled: false, status: "Role: Editor"),
      .init("controlGroup.actions.default", "default", "Actions", "Mobile 3-action ControlGroup with Duplicate, Pin, and destructive Remove", .iconControlGroup(mobile: true), status: "Action: none", plans: menus),
      .init("controlGroup.stepper.default", "default", "Counter", "Mobile 2-action ControlGroup with decrement and increment buttons", .counterControlGroup(initial: 4), status: "Count: 4"),
      .init("controlGroup.actions.disabled", "disabled", "Actions", "Disabled mobile 3-action ControlGroup", .iconControlGroup(mobile: true), enabled: false, status: "Action: none"),
    ] + sharedActionRows(.mobile) + [
      .init("toolbar.actions.default", "default", "Sheet Bar", "Mobile inspector toolbar action pair with Cancel and Done", .sheetToolbarPair, status: "Toolbar: idle"),
      .init("keyboard.focusField.unfocused", "unfocused", "Project", "Mobile @FocusState field with Next submit label and Focus/Done toggle", .focusField("Project…", useNext: true), status: "Focus: idle"),
    ]
    return rows.map { $0.build(for: .mobile) }
  }

  private static func sharedActionRows(
    _ platform: GalleryPlatform,
    linkPlans: [String] = [], richPlans: [String] = [], buttonPlans: [String] = []
  ) -> [ActionRow] {
    let name = platform.rawValue
    return [
      .init("link.plain.default", "default", "CrossSwiftUI", "Plain \(name) Link intercepted locally via OpenURLAction", .plainLink("CrossSwiftUI"), status: "Link: ready", plans: linkPlans),
      .init("link.label.default", "default", "Swift.org", "Label-backed \(name) Link intercepted locally via OpenURLAction", .labelLink("Swift.org", "globe"), status: "Link: ready", plans: linkPlans),
      .init("richText.links.default", "default", "Inline Links", "Text(AttributedString) with locally intercepted Swift.org and CrossSwiftUI links", .richLinks, status: "Links: ready", plans: richPlans),
      .init("button.customPill.default", "default", "Custom Style", "Custom PillAccentButtonStyle \(name) button with sparkles icon", .customPill, status: "Taps: 0", plans: buttonPlans),
      .init("button.cancel.default", "default", "Cancel", "Bordered \(name) button with cancel ButtonRole", .cancelButton, status: "Cancel: idle", plans: buttonPlans),
    ]
  }
}

// MARK: - Composable Models

private struct ActionRow: Sendable {
  let suffix: String, state: String, title: String, summary: String
  let kind: ActionKind, enabled: Bool, status: String?, plans: [String]

  init(
    _ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: ActionKind,
    enabled: Bool = true, status: String? = nil, plans: [String] = []
  ) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary
    self.kind = kind; self.enabled = enabled; self.status = status; self.plans = plans
  }

  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let spec = GalleryCustomControlSpec(
      controlKind: meta.kind, styleName: meta.style, roleName: meta.role,
      initialValueDescription: status
    ) { binding in AnyView(ActionsSpecimenView(kind: viewKind, status: binding)) }
    return GallerySpecimen(
      id: "\(platform.rawValue).actions.\(suffix)", platform: platform, category: .actions,
      variant: meta.variant, state: state, title: title, summary: summary,
      isEnabled: enabled, planIDs: plans, control: .custom(spec)
    )
  }
}

private enum ActionKind: Sendable {
  case actionsMenu, exportMenu(bordered: Bool), roleMenu(String)
  case plainLink(String), labelLink(String, String), richLinks
  case customPill, cancelButton, shortcutButton(String, Character, String, Bool)
  case iconControlGroup(mobile: Bool), counterControlGroup(initial: Int)
  case toolbarSort, toolbarSearch(String), sheetToolbarPair
  case focusField(String, useNext: Bool), commandList([String])

  var meta: (kind: String, style: String, variant: String, role: String?) {
    switch self {
    case .actionsMenu: ("menu", "automatic", "menu.title", nil)
    case .exportMenu(let bordered):
      ("menu", bordered ? "bordered" : "automatic", bordered ? "menu.bordered" : "menu.label", nil)
    case .roleMenu: ("menu", "borderedProminent", "menu.prominent", nil)
    case .plainLink: ("link", "title", "link.title", nil)
    case .labelLink: ("link", "label", "link.label", nil)
    case .richLinks: ("richText", "attributed", "richText.inlineLinks", nil)
    case .customPill: ("button", "customPill", "button.customPill", nil)
    case .cancelButton: ("button", "bordered", "button.cancel", "cancel")
    case .shortcutButton(_, _, _, let prominent):
      (prominent ? "button" : "keyboard", prominent ? "borderedProminent" : "bordered",
       prominent ? "button.shortcut" : "keyboard.shortcut", nil)
    case .iconControlGroup: ("controlGroup", "icons", "controlGroup.icons", nil)
    case .counterControlGroup: ("controlGroup", "counter", "controlGroup.counter", nil)
    case .toolbarSort: ("toolbar", "sort", "toolbar.sort", nil)
    case .toolbarSearch: ("toolbar", "search", "toolbar.search", nil)
    case .sheetToolbarPair: ("toolbar", "sheetPair", "toolbar.sheetPair", nil)
    case .focusField: ("keyboard", "focusField", "keyboard.focusField", nil)
    case .commandList: ("keyboard", "commandList", "keyboard.commandList", nil)
    }
  }
}

// MARK: - Stateful Views

private func actionsTextBinding(
  _ state: Binding<String>, status: Binding<String>?,
  format: @escaping @Sendable (String) -> String
) -> Binding<String> {
  guard let status else { return state }
  return Binding(get: { state.wrappedValue }, set: { state.wrappedValue = $0; status.wrappedValue = format($0) })
}

private struct ActionsPillButtonStyle: ButtonStyle {
  let color: Color
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white)
      .padding(.horizontal, 12).padding(.vertical, 6)
      .background(color.opacity(configuration.isPressed ? 0.72 : 1.0), in: Capsule())
      .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
  }
}

private struct ActionIconItem: Identifiable { let id, icon: String; let destructive: Bool; let message: String }

private struct ActionsSpecimenView: View {
  private static let swiftURL = URL(string: "https://www.swift.org")!
  private static let repoURL = URL(string: "https://github.com/crossswift/crossswift")!
  private static let desktopGroupItems = [
    ActionIconItem(id: "Bold", icon: "bold", destructive: false, message: "Format: Bold"),
    ActionIconItem(id: "Italic", icon: "italic", destructive: false, message: "Format: Italic"),
    ActionIconItem(id: "Underline", icon: "underline", destructive: false, message: "Format: Underline"),
  ]
  private static let mobileGroupItems = [
    ActionIconItem(id: "Duplicate", icon: "plus.square.on.square", destructive: false, message: "Action: Duplicate"),
    ActionIconItem(id: "Pin", icon: "pin.fill", destructive: false, message: "Action: Pin"),
    ActionIconItem(id: "Remove", icon: "trash", destructive: true, message: "Action: Remove"),
  ]
  let kind: ActionKind, status: Binding<String>?
  @Environment(\.isEnabled) private var isEnabled
  @State private var flag: Bool; @State private var count: Int; @State private var text: String

  nonisolated init(kind: ActionKind, status: Binding<String>?) {
    self.kind = kind; self.status = status; self._flag = State(initialValue: true)
    let initCount = { if case .counterControlGroup(let n) = kind { return n }; return 0 }()
    let initText = { if case .roleMenu(let r) = kind { return r }; return "" }()
    self._count = State(initialValue: initCount); self._text = State(initialValue: initText)
  }

  var body: some View {
    switch kind {
    case .actionsMenu:
      Menu("Actions") {
        Button("New File") { selectMenu("Selected: New File") }
        Button("Duplicate") { selectMenu("Selected: Duplicate") }
        Button("Rename…") { selectMenu("Selected: Rename…") }
        Divider()
        Button("Move to Trash", role: .destructive) { selectMenu("Selected: Move to Trash") }
      }.fixedSize()
    case .exportMenu(let bordered):
      let menu = Menu {
        Button("Export as PDF") { selectMenu("Exported as PDF") }
        Button("Export as PNG") { selectMenu("Exported as PNG") }
        Button("Export as SVG") { selectMenu("Exported as SVG") }
      } label: { Label("Export", systemImage: "square.and.arrow.up") }
      if bordered { menu.buttonStyle(.bordered).fixedSize() } else { menu.fixedSize() }
    case .roleMenu:
      Menu {
        Button { selectRole("Editor") } label: { Label("Editor", systemImage: "pencil") }
        Button { selectRole("Reviewer") } label: { Label("Reviewer", systemImage: "checkmark.seal") }
        Divider()
        Button(role: .destructive) { selectRole("Viewer") } label: { Label("Revoke Access", systemImage: "person.badge.minus") }
      } label: {
        HStack(spacing: 5) {
          Text(verbatim: "Role: \(text)").lineLimit(1)
          Image(systemName: "chevron.up.chevron.down").font(.caption2)
        }
      }.buttonStyle(.borderedProminent).menuIndicator(.hidden).fixedSize()
    case .plainLink(let title):
      Link(destination: Self.repoURL) { Text(verbatim: title).lineLimit(1) }
        .font(.system(size: 13)).environment(\.openURL, interceptOpenURL)
    case .labelLink(let title, let icon):
      Link(destination: Self.swiftURL) { Label(title, systemImage: icon) }
        .font(.system(size: 13)).lineLimit(1).environment(\.openURL, interceptOpenURL)
    case .richLinks:
      Text(Self.attributedLinks).font(.system(size: 12)).lineLimit(3)
        .multilineTextAlignment(.center).frame(maxWidth: 138).environment(\.openURL, interceptOpenURL)
    default: actionControlBody
    }
  }

  @ViewBuilder
  private var actionControlBody: some View {
    switch kind {
    case .customPill:
      Button { count += 1; report("Taps: \(count)") } label: {
        HStack(spacing: 5) { Image(systemName: "sparkles").font(.system(size: 12)); Text("Custom Style").lineLimit(1) }
      }.buttonStyle(ActionsPillButtonStyle(color: .indigo)).fixedSize()
    case .cancelButton:
      Button("Cancel", role: .cancel) { count += 1; report("Cancel tapped (\(count))") }.buttonStyle(.bordered).fixedSize()
    case .shortcutButton(let title, let key, let helpText, let prominent):
      if prominent {
        Button { count += 1; report("\(title) (\(count))") } label: { Text(verbatim: title).lineLimit(1) }
          .buttonStyle(.borderedProminent).keyboardShortcut(KeyEquivalent(key), modifiers: .command).help(helpText).fixedSize()
      } else {
        Button { count += 1; report("\(title) (\(count))") } label: { Text(verbatim: title).lineLimit(1) }
          .buttonStyle(.bordered).keyboardShortcut(KeyEquivalent(key), modifiers: .command).help(helpText).fixedSize()
      }
    case .iconControlGroup(let mobile):
      ControlGroup {
        ForEach(mobile ? Self.mobileGroupItems : Self.desktopGroupItems) { item in
          Button(role: item.destructive ? .destructive : nil) { report(item.message) } label: {
            Label(item.id, systemImage: item.icon).labelStyle(.iconOnly)
          }
        }
      }.padding(.horizontal, 12)
    case .counterControlGroup:
      ControlGroup {
        Button("−") { count -= 1; report("Count: \(count)") }
        Button("+") { count += 1; report("Count: \(count)") }
      }.frame(maxWidth: 96)
    case .toolbarSort:
      HStack(spacing: 6) {
        Button(flag ? "Sort A→Z" : "Sort Z→A") { flag.toggle(); report(flag ? "Sort: A→Z" : "Sort: Z→A") }.buttonStyle(.bordered)
        Button { count += 1; report("Refreshed (\(count))") } label: { Image(systemName: "arrow.clockwise") }
          .buttonStyle(.bordered).accessibilityLabel("Refresh")
      }.controlSize(.small).fixedSize()
    case .toolbarSearch(let placeholder): toolbarSearchBar(placeholder: placeholder)
    case .sheetToolbarPair:
      HStack(spacing: 8) {
        Button("Cancel", role: .cancel) { report("Toolbar: Cancel") }.buttonStyle(.bordered)
        Button("Done") { count += 1; report("Toolbar: Done (\(count))") }.buttonStyle(.borderedProminent)
      }.controlSize(.small).fixedSize()
    case .focusField(let placeholder, let useNext):
      ActionsFocusFieldView(placeholder: placeholder, useNext: useNext, status: status)
    case .commandList(let commands): commandListPanel(commands)
    default: EmptyView()
    }
  }

  private var interceptOpenURL: OpenURLAction {
    let out = status, cntB = $count, enabled = isEnabled
    return OpenURLAction { url in
      guard enabled else { return .handled }
      let next = cntB.wrappedValue + 1; cntB.wrappedValue = next
      out?.wrappedValue = "Intercepted: \(url.absoluteString) (#\(next))"; return .handled
    }
  }
  private func report(_ message: String) { guard isEnabled else { return }; status?.wrappedValue = message }
  private func selectMenu(_ message: String) { guard isEnabled else { return }; count += 1; report("\(message) (#\(count))") }
  private func selectRole(_ role: String) { guard isEnabled else { return }; text = role; count += 1; report("Role: \(role) (#\(count))") }

  private func toolbarSearchBar(placeholder: String) -> some View {
    let binding = actionsTextBinding($text, status: status) { next in
      let q = next.trimmingCharacters(in: .whitespacesAndNewlines)
      return q.isEmpty ? "Query: empty" : "Query: \(q)"
    }
    return HStack(spacing: 5) {
      Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
      TextField(placeholder, text: binding).textFieldStyle(.plain).font(.system(size: 12)).submitLabel(.done)
        .onSubmit { let q = text.trimmingCharacters(in: .whitespacesAndNewlines); report(q.isEmpty ? "Query: empty" : "Submit: \(q)") }
      if !text.isEmpty {
        Button { text = ""; report("Query: cleared") } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel("Clear")
      }
    }
    .padding(.horizontal, 8).padding(.vertical, 5)
    .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 10)
  }

  private func commandListPanel(_ commands: [String]) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      ForEach(Array(commands.enumerated()), id: \.offset) { idx, title in
        let selected = idx == count
        Button { count = idx; report("Selected: \(title)") } label: {
          HStack(spacing: 5) {
            Image(systemName: selected ? "chevron.right" : "circle").font(.system(size: 9, weight: .semibold))
              .foregroundStyle(selected ? Color.white : Color.secondary).frame(width: 10, height: 10)
            Text(verbatim: title).font(.system(size: 11, weight: selected ? .semibold : .regular))
              .foregroundStyle(selected ? Color.white : Color.primary).lineLimit(1)
            Spacer(minLength: 0)
          }
          .padding(.horizontal, 7).padding(.vertical, 4)
          .background(selected ? Color.blue : Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain)
      }
    }
    .padding(5).frame(width: 136)
    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.gray.opacity(0.28), lineWidth: 1).allowsHitTesting(false) }
  }

  private static var attributedLinks: AttributedString {
    var out = AttributedString("Explore ")
    var swift = AttributedString("Swift.org"); swift.link = swiftURL
    var repo = AttributedString("CrossSwiftUI"); repo.link = repoURL
    out.append(swift); out.append(AttributedString(" & ")); out.append(repo); out.append(AttributedString("."))
    return out
  }
}

private struct ActionsFocusFieldView: View {
  let placeholder: String, useNext: Bool, status: Binding<String>?
  @State private var text = ""; @FocusState private var isFocused: Bool

  var body: some View {
    let binding = actionsTextBinding($text, status: status) { $0.isEmpty ? "Text: empty" : "Text: \($0)" }
    VStack(spacing: 4) {
      TextField(placeholder, text: binding).textFieldStyle(.roundedBorder).font(.system(size: 12))
        .focused($isFocused).submitLabel(useNext ? .next : .done)
        .onSubmit { let q = text.trimmingCharacters(in: .whitespacesAndNewlines); status?.wrappedValue = q.isEmpty ? "Submitted: empty" : "Submitted: \(q)" }
      Button(isFocused ? "Done" : "Focus") { let next = !isFocused; isFocused = next; status?.wrappedValue = next ? "Focus: active" : "Focus: cleared" }
        .buttonStyle(.bordered).controlSize(.small)
    }.padding(.horizontal, 10)
  }
}
