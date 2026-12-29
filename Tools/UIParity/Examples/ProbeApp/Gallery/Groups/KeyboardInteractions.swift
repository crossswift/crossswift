import Foundation
import SwiftUI

/// Interactive Desktop toolbar search and keyboard-focus command-list specimens
/// registered under `GalleryActionsGroup`, grounded in `DesktopUIGallery`
/// (`ToolbarAndSearchGalleryView` and `KeyboardAndFocusGalleryView`).
extension GalleryActionsGroup {
  static let keyboardInteractionTemplates: [GalleryPageTemplate] = [
    .init(slug: "desktop-actions-keyboard", title: "Desktop Search & Keyboard",
          platform: .desktop, category: .actions, specimens: keyboardInteractionRows.map { $0.build() }),
  ]

  private static let keyboardInteractionRows: [KeyboardInteractionRow] = [
    .init("toolbarSearch.filteredDescending", "toolbarSearch.filteredDescending", "interactive", "Filter & Sort", "Desktop ToolbarAndSearch 9-item catalog with live search input and A→Z / Z→A sort toggle", .toolbarSearch(showSort: true, initialQuery: ""), plans: ["desktop/toolbar-search/search/filtered-descending"]),
    .init("toolbarSearch.emptyResults", "toolbarSearch.emptyResults", "interactive", "Empty Search", "Desktop ToolbarAndSearch live search transitioning to empty state with Reset Search button on unmatched query", .toolbarSearch(showSort: false, initialQuery: ""), plans: ["desktop/toolbar-search/search/empty-results"]),
    .init("toolbarSearch.emptyPreview", "toolbarSearch.emptyResults", "emptyPreview", "No Matches", "Desktop ToolbarAndSearch initialized on unmatched query zzzz displaying empty state and Reset Search button", .toolbarSearch(showSort: false, initialQuery: "zzzz")),
    .init("keyboard.arrowNav", "commandList.arrowNav", "interactive", "Arrow Nav", "Focusable 5-command list with Focus Command List button, focus ring, and Up/Down arrow navigation", .commandList(.arrowNav), plans: ["desktop/keyboard-focus/command-list/focused-arrow-nav"]),
    .init("keyboard.returnEscape", "commandList.returnEscape", "interactive", "Return & Esc", "Focusable 5-command list executing active command on Return and clearing @FocusState on Escape", .commandList(.returnEscape), plans: ["desktop/keyboard-focus/command-list/return-and-escape"]),
    .init("keyboard.shortcutCmdR", "commandList.shortcutCmdR", "interactive", "Run (⌘R)", "Command list with Run Selected button wired to Cmd+R keyboardShortcut in standalone interactive view", .commandList(.shortcutCmdR), plans: ["desktop/keyboard-focus/command-list/shortcut-cmd-r"]),
    .init("keyboard.commandList.disabled", "commandList.arrowNav", "disabled", "Commands Off", "Disabled 5-command list verifying Focus button, row selection, and key handlers stay inactive", .commandList(.arrowNav), enabled: false),
  ]
}

// MARK: - Composable Models & Data

private struct KeyboardInteractionRow: Sendable {
  let suffix, variant, state, title, summary: String
  let kind: KeyboardInteractionKind; let enabled: Bool; let plans: [String]

  init(_ suffix: String, _ variant: String, _ state: String, _ title: String, _ summary: String,
       _ kind: KeyboardInteractionKind, enabled: Bool = true, plans: [String] = []) {
    self.suffix = suffix; self.variant = variant; self.state = state; self.title = title
    self.summary = summary; self.kind = kind; self.enabled = enabled; self.plans = plans
  }

  func build() -> GallerySpecimen {
    let viewKind = kind
    let spec = GalleryCustomControlSpec(
      controlKind: kind.controlKind, styleName: state, initialValueDescription: kind.initialStatus
    ) { AnyView(KeyboardInteractionHostView(kind: viewKind, status: $0)) }
    return GallerySpecimen(
      id: "desktop.actions.\(suffix)", platform: .desktop, category: .actions,
      variant: variant, state: state, title: title, summary: summary,
      isEnabled: enabled, planIDs: plans, control: .custom(spec)
    )
  }
}

private enum CommandListMode: Sendable { case arrowNav, returnEscape, shortcutCmdR }

private enum KeyboardInteractionKind: Sendable {
  case toolbarSearch(showSort: Bool, initialQuery: String), commandList(CommandListMode)
  var controlKind: String { switch self { case .toolbarSearch: "toolbarSearch"; case .commandList: "commandList" } }
  var initialStatus: String {
    switch self {
    case .toolbarSearch(let showSort, let query): ToolbarSearchData.formatStatus(query: query, ascending: true, includeSort: showSort)
    case .commandList(.arrowNav): "Focus: off · Selected: Build Project (1/5)"
    case .commandList(.returnEscape): "Focus: off · Selected: Build Project · Idle"
    case .commandList(.shortcutCmdR): "Selected: Build Project · Run: idle"
    }
  }
}

private struct ToolbarCatalogItem: Identifiable, Sendable { let id, name, category, icon: String }

private enum ToolbarSearchData {
  static let catalog: [ToolbarCatalogItem] = [
    .init(id: "btn", name: "Button", category: "Controls", icon: "capsule"),
    .init(id: "tgl", name: "Toggle", category: "Controls", icon: "switch.2"),
    .init(id: "pkr", name: "Picker", category: "Controls", icon: "rectangle.split.3x1"),
    .init(id: "sld", name: "Slider", category: "Controls", icon: "slider.horizontal.3"),
    .init(id: "txt", name: "TextField", category: "Input", icon: "text.cursor"),
    .init(id: "grd", name: "Grid", category: "Layout", icon: "square.grid.2x2"),
    .init(id: "scr", name: "ScrollView", category: "Layout", icon: "list.bullet.below.rectangle"),
    .init(id: "pop", name: "Popover", category: "Overlay", icon: "macwindow"),
    .init(id: "cnv", name: "Canvas", category: "Graphics", icon: "paintbrush.fill"),
  ]
  static let commands = ["Build Project", "Run Tests", "Open Inspector", "Toggle Sidebar", "Export Bundle"]

  nonisolated static func filter(_ rawQuery: String, ascending: Bool) -> (trimmed: String, items: [ToolbarCatalogItem]) {
    let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    let base = trimmed.isEmpty ? catalog : catalog.filter {
      $0.name.localizedCaseInsensitiveContains(trimmed) || $0.category.localizedCaseInsensitiveContains(trimmed)
    }
    return (trimmed, base.sorted { ascending ? $0.name < $1.name : $0.name > $1.name })
  }

  nonisolated static func formatStatus(query: String, ascending: Bool, includeSort: Bool) -> String {
    let result = filter(query, ascending: ascending), order = ascending ? "A→Z" : "Z→A"
    if result.items.isEmpty {
      return includeSort ? "Empty: \"\(result.trimmed)\" · Sort: \(order) · 0 items" : "Empty: \"\(result.trimmed)\" · 0 items"
    }
    let preview = result.items.prefix(2).map(\.name).joined(separator: ", ")
    let suffix = result.items.count > 2 ? "\(preview)…" : preview
    let qPart = result.trimmed.isEmpty ? "all" : result.trimmed
    return includeSort ? "Query: \(qPart) · Sort: \(order) · \(result.items.count) items (\(suffix))" : "Query: \(qPart) · \(result.items.count) items (\(suffix))"
  }
}

// MARK: - Actor-Safe Host View

private struct KeyboardInteractionHostView: View {
  let kind: KeyboardInteractionKind; let status: Binding<String>?
  nonisolated init(kind: KeyboardInteractionKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View {
    switch kind {
    case .toolbarSearch(let showSort, let initialQuery):
      ToolbarSearchInteractionView(showSort: showSort, initialQuery: initialQuery, status: status)
    case .commandList(let mode):
      CommandListInteractionView(mode: mode, status: status)
    }
  }
}

// MARK: - Toolbar Search & Sort View

private struct ToolbarSearchInteractionView: View {
  let showSort: Bool; let status: Binding<String>?
  @State private var query: String; @State private var sortAscending = true
  @FocusState private var searchFocused: Bool
  @Environment(\.isEnabled) private var isEnabled; @Environment(\.colorScheme) private var colorScheme

  init(showSort: Bool, initialQuery: String, status: Binding<String>?) {
    self.showSort = showSort; self.status = status; self._query = State(initialValue: initialQuery)
  }

  private var surface: Color { colorScheme == .dark ? Color(white: 0.15) : Color(red: 0.955, green: 0.96, blue: 0.98) }
  private var border: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10) }

  var body: some View {
    let queryState = $query, sortState = $sortAscending, enabled = isEnabled, includeSort = showSort, out = status
    let queryBinding = Binding<String>(get: { queryState.wrappedValue }, set: { next in
      guard enabled, next != queryState.wrappedValue else { return }
      queryState.wrappedValue = next
      out?.wrappedValue = ToolbarSearchData.formatStatus(query: next, ascending: sortState.wrappedValue, includeSort: includeSort)
    })
    let result = ToolbarSearchData.filter(query, ascending: sortAscending)

    VStack(spacing: 3) {
      HStack(spacing: 4) {
        HStack(spacing: 3) {
          Image(systemName: "magnifyingglass").font(.system(size: 9)).foregroundStyle(.secondary)
          TextField("Search", text: queryBinding, prompt: Text(verbatim: "Filter…"))
            .textFieldStyle(.plain).font(.system(size: 10)).focused($searchFocused).submitLabel(.done)
            .onSubmit { guard isEnabled else { return }; reportCurrent() }
            .accessibilityIdentifier("textfield:Search")
          if !query.isEmpty {
            Button { resetSearch() } label: {
              Image(systemName: "xmark.circle.fill").font(.system(size: 9.5)).foregroundStyle(.secondary)
            }.buttonStyle(.plain).accessibilityLabel("Clear Search")
          }
        }
        .padding(.horizontal, 5).padding(.vertical, 2.5)
        .background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))

        if showSort {
          Button(sortAscending ? "A→Z" : "Z→A") { guard isEnabled else { return }; sortAscending.toggle(); reportCurrent() }
            .buttonStyle(.bordered).controlSize(.mini).fixedSize()
            .accessibilityLabel(sortAscending ? "Sort A→Z" : "Sort Z→A")
        }
      }

      VStack(alignment: result.items.isEmpty ? .center : .leading, spacing: 2) {
        if result.items.isEmpty {
          HStack(spacing: 3) {
            Image(systemName: "magnifyingglass").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            Text("No Matches").font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
          }
          Text(verbatim: "\"\(result.trimmed)\"").font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
          Button("Reset Search") { resetSearch() }.buttonStyle(.borderedProminent).controlSize(.mini)
        } else {
          HStack(spacing: 4) {
            Text(verbatim: "\(result.items.count) items · \(sortAscending ? "A→Z" : "Z→A")")
              .font(.system(size: 7.5, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
          }
          ForEach(Array(result.items.prefix(2))) { item in
            HStack(spacing: 4) {
              Image(systemName: item.icon).resizable().aspectRatio(contentMode: .fit).foregroundStyle(Color.blue).frame(width: 9, height: 9)
              Text(verbatim: item.name).font(.system(size: 9.5, weight: .semibold)).lineLimit(1).truncationMode(.tail)
              Spacer(minLength: 2)
              Text(verbatim: item.category).font(.system(size: 7.5)).foregroundStyle(.secondary).lineLimit(1)
            }
          }
        }
      }
      .padding(.horizontal, 5).padding(.vertical, 3.5)
      .frame(width: 144, alignment: result.items.isEmpty ? .center : .leading)
      .background(surface, in: RoundedRectangle(cornerRadius: 7))
      .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) }
    }.frame(width: 144)
  }

  private func resetSearch() { guard isEnabled else { return }; query = ""; reportCurrent() }
  private func reportCurrent() { status?.wrappedValue = ToolbarSearchData.formatStatus(query: query, ascending: sortAscending, includeSort: showSort) }
}

// MARK: - Keyboard Focus Command List View

private struct CommandListInteractionView: View {
  let mode: CommandListMode; let status: Binding<String>?
  @State private var selectedIndex = 0; @State private var runCount = 0
  @State private var lastExecuted: String?; @State private var didClearByEscape = false
  @FocusState private var panelFocused: Bool
  @Environment(\.isEnabled) private var isEnabled; @Environment(\.colorScheme) private var colorScheme

  private var commands: [String] { ToolbarSearchData.commands }
  private var activeCommand: String { commands[selectedIndex] }
  private var border: Color { colorScheme == .dark ? Color.white.opacity(0.18) : Color.gray.opacity(0.28) }
  private var visibleIndices: [Int] { let s = min(max(0, selectedIndex - 1), commands.count - 3); return Array(s..<(s + 3)) }

  var body: some View {
    VStack(spacing: 3) {
      HStack(spacing: 4) {
        if mode == .shortcutCmdR { scopedShortcutButton } else { focusButton }
        Spacer(minLength: 2); statusPill
      }.controlSize(.mini)
      attachKeyboardHandlers(to: commandListPanel)
    }
    .frame(width: 144)
    .onChange(of: panelFocused) { focused in
      guard isEnabled else { return }
      if focused { didClearByEscape = false; reportFocusChange(true); return }
      if didClearByEscape { didClearByEscape = false; return }
      reportFocusChange(false)
    }
  }

  @ViewBuilder private var focusButton: some View {
    if panelFocused { Button("Focused") { focusCommandList() }.buttonStyle(.bordered).fixedSize().accessibilityLabel("Focus Command List") }
    else { Button("Focus") { focusCommandList() }.buttonStyle(.borderedProminent).fixedSize().accessibilityLabel("Focus Command List") }
  }

  @ViewBuilder private var scopedShortcutButton: some View {
    let button = Button("Run (⌘R)") { executeActive(via: "Executed") }.buttonStyle(.bordered).fixedSize().accessibilityLabel("Run Selected")
    // Attach Cmd+R only in standalone interactive demos (`status != nil`) so GalleryChart never registers a chart-wide shortcut.
    if status != nil { button.keyboardShortcut(KeyEquivalent("r"), modifiers: .command) } else { button }
  }

  private var statusPill: some View {
    let label: String; let tint: Color
    switch mode {
    case .arrowNav: label = "\(selectedIndex + 1)/\(commands.count)"; tint = panelFocused ? .blue : .secondary
    case .returnEscape:
      label = runCount > 0 ? "Ran #\(runCount)" : (panelFocused ? "Ready" : "Idle")
      tint = runCount > 0 ? .green : (panelFocused ? .blue : .secondary)
    case .shortcutCmdR: label = runCount > 0 ? "Ran #\(runCount)" : "Idle"; tint = runCount > 0 ? .green : .secondary
    }
    return Text(verbatim: label).font(.system(size: 8.5, weight: .semibold)).monospacedDigit()
      .foregroundStyle(tint).lineLimit(1).padding(.horizontal, 5).padding(.vertical, 1.5).background(tint.opacity(0.14), in: Capsule())
  }

  private var commandListPanel: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(visibleIndices, id: \.self) { idx in
        let title = commands[idx], selected = idx == selectedIndex
        HStack(spacing: 4) {
          Image(systemName: selected ? "chevron.right" : "circle").font(.system(size: 7.5, weight: .semibold))
            .foregroundStyle(selected ? Color.white : Color.secondary).frame(width: 9, height: 9)
          Text(verbatim: title).font(.system(size: 9, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.white : Color.primary).lineLimit(1).truncationMode(.tail)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 5).padding(.vertical, 1.5)
        .background(selected ? Color.blue : Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle()).onTapGesture { selectByTap(idx) }
      }
    }
    .padding(3.5).frame(width: 144, alignment: .leading)
    .background(panelFocused ? Color.blue.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(panelFocused ? Color.blue : border, lineWidth: panelFocused ? 1.5 : 1).allowsHitTesting(false) }
    .accessibilityIdentifier("list:commands")
  }

  @ViewBuilder private func attachKeyboardHandlers<V: View>(to panel: V) -> some View {
    if #available(macOS 14.0, iOS 17.0, *) {
      panel.focusable().focused($panelFocused)
        .onKeyPress(.upArrow) { moveSelection(-1) }
        .onKeyPress(.downArrow) { moveSelection(1) }
        .onKeyPress(.return) { handleReturnKey() }
        .onKeyPress(.escape) { handleEscapeKey() }
    } else { panel.focused($panelFocused) }
  }

  private func focusCommandList() { guard isEnabled else { return }; didClearByEscape = false; panelFocused = true; reportFocusChange(true) }
  private func selectByTap(_ idx: Int) {
    guard isEnabled else { return }; didClearByEscape = false; selectedIndex = idx; panelFocused = true
    status?.wrappedValue = "Selected: \(commands[idx]) (\(idx + 1)/\(commands.count)) · Focus: on"
  }

  @available(macOS 14.0, iOS 17.0, *)
  private func moveSelection(_ delta: Int) -> KeyPress.Result {
    guard isEnabled else { return .ignored }
    selectedIndex = min(commands.count - 1, max(0, selectedIndex + delta))
    status?.wrappedValue = "KeyPress \(delta < 0 ? "↑" : "↓") → \(activeCommand) (\(selectedIndex + 1)/\(commands.count))"
    return .handled
  }

  @available(macOS 14.0, iOS 17.0, *)
  private func handleReturnKey() -> KeyPress.Result { guard isEnabled else { return .ignored }; executeActive(via: "KeyPress Return → Executed"); return .handled }

  @available(macOS 14.0, iOS 17.0, *)
  private func handleEscapeKey() -> KeyPress.Result {
    guard isEnabled else { return .ignored }
    didClearByEscape = panelFocused; panelFocused = false
    let tail = lastExecuted.map { " · Last: \($0) (#\(runCount))" } ?? ""
    status?.wrappedValue = "KeyPress Escape → Cleared focus\(tail)"; return .handled
  }

  private func executeActive(via prefix: String) {
    guard isEnabled else { return }; runCount += 1; lastExecuted = activeCommand
    status?.wrappedValue = mode == .returnEscape
      ? "\(prefix) \(activeCommand) (#\(runCount)) · Focus: \(panelFocused ? "on" : "off")"
      : "\(prefix): \(activeCommand) (#\(runCount))"
  }

  private func reportFocusChange(_ focused: Bool) {
    switch mode {
    case .arrowNav: status?.wrappedValue = "Focus: \(focused ? "on" : "off") · Selected: \(activeCommand) (\(selectedIndex + 1)/\(commands.count))"
    case .returnEscape:
      let tail = lastExecuted.map { "Last: \($0) (#\(runCount))" } ?? "Idle"
      status?.wrappedValue = "Focus: \(focused ? "on" : "off") · Selected: \(activeCommand) · \(tail)"
    case .shortcutCmdR:
      let tail = lastExecuted.map { "Ran: \($0) (#\(runCount))" } ?? "Run: idle"
      status?.wrappedValue = "Selected: \(activeCommand) · \(tail) · Focus: \(focused ? "on" : "off")"
    }
  }
}
