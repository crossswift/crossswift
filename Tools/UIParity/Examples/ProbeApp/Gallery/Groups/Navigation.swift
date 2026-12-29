import SwiftUI

/// Navigation group: genuine SwiftUI NavigationStack, NavigationLink, TabView, Toolbar,
/// List/Form Section, and pre-trigger presentation controls for Desktop and Mobile.
enum GalleryNavigationGroup: GalleryGroup {
  static let groupID = "navigation"

  static let templates: [GalleryPageTemplate] = [
    .init(slug: "desktop-navigation", title: "Desktop Navigation & Sections", platform: .desktop, category: .navigation, specimens: makeDesktopNavigation()),
    .init(slug: "desktop-navigation-overlays", title: "Desktop Overlay Triggers", platform: .desktop, category: .navigation, specimens: makeDesktopOverlays()),
    .init(slug: "mobile-navigation", title: "Mobile Navigation & Sections", platform: .mobile, category: .navigation, specimens: makeMobileNavigation()),
    .init(slug: "mobile-navigation-overlays", title: "Mobile Overlay Triggers", platform: .mobile, category: .navigation, specimens: makeMobileOverlays()),
    .init(slug: "mobile-navigation-launch", title: "Mobile Launch & Deep Link", platform: .mobile, category: .navigation, specimens: makeMobileLaunch()),
  ] + GalleryPresentationEvents.templates

  // MARK: - Presets

  private static let desktopTabs: [NavTab] = [.init("All", "house", "Overview"), .init("Find", "magnifyingglass", "Search"), .init("Set", "gearshape", "Settings")]
  private static let desktopTwoTabs: [NavTab] = [.init("Home", "house", "Overview"), .init("Info", "info.circle", "Details")]
  private static let mobileTabs: [NavTab] = [.init("Apps", "square.grid.2x2", "Catalog"), .init("Flow", "arrow.triangle.branch", "Flows"), .init("Tone", "paintpalette", "Theme")]
  private static let mobileFourTabs: [NavTab] = [.init("Cat", "square.grid.2x2", "Catalog"), .init("Flow", "arrow.triangle.branch", "Flows"), .init("Mot", "sparkles", "Motion"), .init("Thm", "paintpalette", "Theme")]

  // MARK: - Desktop Pages

  private static func makeDesktopNavigation() -> [GallerySpecimen] {
    let navTabs = ["desktop/navigation-tabs/containers/default"], listForm = ["desktop/list-form/controls/default"], toolbar = ["desktop/toolbar-search/catalog/default"]
    return [
      NavRow("navStack.root", "root", "Stack Root", "Embedded desktop NavigationStack at Root with prominent NavigationLink", .navStack(title: nil, subtitle: "Root Stack", linkTitle: "Open Detail", dest: "Detail", prominent: true), status: "Route: Root", plans: navTabs),
      NavRow("navStack.titled", "titled", "Titled Stack", "Desktop NavigationStack with navigationTitle and bordered NavigationLink", .navStack(title: "Root", subtitle: nil, linkTitle: "Inspect", dest: "Inspector", prominent: false), status: "Route: Root", plans: navTabs),
      NavRow("navLink.label", "label", "Icon Link", "Desktop NavigationLink with SF Symbol Label inside NavigationStack", .navLink(title: "Inspector", icon: "sidebar.right", dest: "Inspector"), status: "Route: Root"),
      NavRow("navLink.disabled", "disabled", "Locked Link", "Disabled desktop NavigationLink inside NavigationStack", .navLink(title: "Locked", icon: "lock.fill", dest: "Locked"), enabled: false, status: "Route: Root"),
      NavRow("tabView.overview", "tab0", "Tab Overview", "Desktop TabView with first tab (All / Overview) selected", .tabView(tabs: desktopTabs, initial: 0), status: "Tab: All", plans: navTabs),
      NavRow("tabView.settings", "tab2", "Tab Settings", "Desktop TabView with third tab (Set / Settings) selected", .tabView(tabs: desktopTabs, initial: 2), status: "Tab: Set"),
      NavRow("tabView.disabled", "disabled", "Tab Disabled", "Disabled desktop two-tab TabView on Info tab", .tabView(tabs: desktopTwoTabs, initial: 1), enabled: false, status: "Tab: Info"),
      NavRow("toolbar.sort", "sort", "Sort Toolbar", "Desktop NavigationStack with ToolbarItemGroup sort toggle (A→Z)", .toolbar(.sort), status: "Order: A→Z", plans: toolbar),
      NavRow("toolbar.actions", "actions", "Action Bar", "Desktop NavigationStack with Cancel and Done ToolbarItems", .toolbar(.cancelDone), status: "Toolbar: Ready"),
      NavRow("toolbar.disabled", "disabled", "Toolbar Off", "Disabled desktop toolbar action inside NavigationStack", .toolbar(.sort), enabled: false, status: "Order: A→Z"),
      NavRow("list.selectable", "selected", "File List", "Selectable desktop List with Files Section and README.md selected", .selectableList(header: "Files", items: ["README.md", "Package.swift"], initial: "README.md"), status: "Selected: README.md", plans: listForm),
      NavRow("list.disabled", "disabled", "List Off", "Disabled desktop selectable List with Section", .selectableList(header: "Files", items: ["README.md", "Package.swift"], initial: "README.md"), enabled: false, status: "Selected: README.md"),
      NavRow("form.grouped", "grouped", "Grouped Form", "Grouped desktop Form with General Section toggle control", .form(.desktopToggle("General", "Updates", true)), status: "Updates: On", plans: listForm),
      NavRow("form.disabled", "disabled", "Form Off", "Disabled grouped desktop Form Section", .form(.desktopToggle("General", "Updates", false)), enabled: false, status: "Updates: Off"),
    ].map { $0.build(for: .desktop) }
  }

  private static func makeDesktopOverlays() -> [GallerySpecimen] {
    let trig = ["desktop/presentation/triggers/default"]
    let popovers: [(String, String, String, PresentationEdge, String)] = [
      ("top", "arrowTop", "Arrow Top", .top, "desktop/presentation/popover/arrow-top"),
      ("bottom", "arrowBottom", "Arrow Bottom", .bottom, "desktop/presentation/popover/arrow-bottom"),
      ("leading", "arrowLeading", "Arrow Lead", .leading, "desktop/presentation/popover/arrow-leading"),
      ("trailing", "arrowTrailing", "Arrow Trail", .trailing, "desktop/presentation/popover/arrow-trailing"),
    ]
    return (popovers.map { id, st, label, edge, plan in
      NavRow("popover.\(id)", st, label, "Desktop popover trigger configured with .\(id) arrowEdge", .overlay(.desktopPopover(label, edge)), status: "Popover: Closed", plans: trig + [plan])
    } + [
      NavRow("alert.info", "info", "Info Alert", "Desktop borderedProminent trigger for informational alert", .overlay(.desktopAlert("Info Alert", "Build Succeeded", prominent: true, destructive: false)), status: "Alert: Closed", plans: trig + ["desktop/presentation/alert/info"]),
      NavRow("alert.destructive", "destructive", "Delete Alert", "Desktop destructive bordered trigger for delete confirmation alert", .overlay(.desktopAlert("Delete Alert", "Delete Cached Artifacts?", prominent: false, destructive: true)), status: "Alert: Closed", plans: trig + ["desktop/presentation/alert/destructive"]),
      NavRow("sheet.trigger", "sheet", "Present Sheet", "Desktop bordered trigger for modal sheet presentation", .overlay(.desktopSheet("Present Sheet")), status: "Sheet: Closed", plans: trig + ["desktop/presentation/sheet/presented"]),
      NavRow("dialog.trigger", "dialog", "Export Dialog", "Desktop trigger for Export Format confirmationDialog", .overlay(.desktopDialog("Export Dialog")), status: "Dialog: Closed", plans: trig + ["desktop/presentation/confirmation-dialog/presented"]),
      NavRow("contextMenu.target", "contextMenu", "Context Card", "Desktop right-click target surface with contextMenu items", .overlay(.desktopContextMenu), status: "Context: Ready", plans: trig + ["desktop/presentation/context-menu/open"]),
      NavRow("overlay.disabled", "disabled", "Sheet Off", "Disabled desktop modal sheet trigger", .overlay(.desktopSheet("Present Sheet")), enabled: false, status: "Sheet: Closed"),
    ]).map { $0.build(for: .desktop) }
  }

  // MARK: - Mobile Pages

  private static func makeMobileNavigation() -> [GallerySpecimen] {
    [
      NavRow("tabView.catalog", "tab0", "Tab Catalog", "Mobile TabView with first tab (Apps / Catalog) selected", .tabView(tabs: mobileTabs, initial: 0), status: "Tab: Apps", plans: ["mobile/root/tabs/catalog-default"]),
      NavRow("tabView.flows", "tab1", "Tab Flows", "Mobile TabView with second tab (Flow / Flows) selected", .tabView(tabs: mobileTabs, initial: 1), status: "Tab: Flow"),
      NavRow("tabView.disabled", "disabled", "Tab Disabled", "Disabled mobile TabView on Apps tab", .tabView(tabs: mobileTabs, initial: 0), enabled: false, status: "Tab: Apps"),
      NavRow("navStack.catalog", "catalog", "Catalog Link", "Mobile NavigationStack with Catalog List Section NavigationLink", .navList("Controls", "Buttons", "16", .blue, "Buttons"), status: "Route: Root", plans: ["mobile/catalog/tab/list/default"]),
      NavRow("navStack.flows", "flows", "Flows Hub", "Mobile Flows NavigationStack with scenario NavigationLink", .navList("Scenarios", "Projects", "3L", .indigo, "Projects"), status: "Route: Root", plans: ["mobile/flows/tab/hub/default"]),
      NavRow("navLink.disabled", "disabled", "Locked Link", "Disabled mobile NavigationLink inside NavigationStack", .navLink(title: "Locked", icon: "lock.fill", dest: "Locked"), enabled: false, status: "Route: Root"),
      NavRow("toolbar.reset", "reset", "Reset Bar", "Mobile NavigationStack with primaryAction Reset ToolbarItem", .toolbar(.reset), status: "Count: 4"),
      NavRow("toolbar.actions", "actions", "Action Bar", "Mobile NavigationStack with Cancel and Done ToolbarItems", .toolbar(.cancelDone), status: "Toolbar: Ready"),
      NavRow("toolbar.disabled", "disabled", "Toolbar Off", "Disabled mobile toolbar action inside NavigationStack", .toolbar(.reset), enabled: false, status: "Count: 4"),
      NavRow("list.projects", "level1", "Projects List", "Mobile Level 1 Projects List Section with completion badge", .navList("Projects", "UIKit", "2/3", .teal, "UIKit"), status: "Route: Root", plans: ["mobile/flows/projects/list/level-1"]),
      NavRow("list.release", "level2", "Release List", "Mobile Level 2 Subtasks List Section with Blocker badge", .navList("Subtasks", "Sheets", "Block", .red, "Sheets"), status: "Route: Root", plans: ["mobile/flows/release/detail/level-2"]),
      NavRow("list.queue", "loaded", "Pinned Queue", "Mobile loaded List Section with interactive completion row", .queueList("Pinned", "Audit UI", false), status: "Task: Open", plans: ["mobile/flows/interactive-list/state-machine/loaded"]),
      NavRow("form.blank", "blank", "Release Form", "Mobile clean Form Section with empty Project text input", .form(.mobileBlank("Identity", "Project Name")), status: "Text: empty", plans: ["mobile/flows/validated-form/form/blank"]),
      NavRow("form.verified", "disabledCTA", "Verified CTA", "Mobile Subtask Form Section with disabled Mark Verified button", .form(.mobileVerifiedCTA("Subtask", "Mark Verified")), status: "Status: Verified", plans: ["mobile/flows/subtask/inspector/verified-disabled-cta"]),
    ].map { $0.build(for: .mobile) }
  }

  private static func makeMobileOverlays() -> [GallerySpecimen] {
    let stage = ["mobile/catalog/sheets/stage/default"]
    return [
      NavRow("sheet.trigger", "sheet", "Sheet", "Mobile prominent trigger for native inspector sheet", .overlay(.mobileSheet("Sheet", prominent: true)), status: "Sheet: Closed", plans: stage),
      NavRow("alert.trigger", "alert", "Alert", "Mobile bordered trigger for publish snapshot alert", .overlay(.mobileAlert("Alert")), status: "Alert: Closed", plans: stage + ["mobile/catalog/sheets/alert/presented"]),
      NavRow("dialog.trigger", "dialog", "Dialog", "Mobile bordered trigger for Export Asset confirmationDialog", .overlay(.mobileDialog("Dialog")), status: "Dialog: Closed", plans: stage + ["mobile/catalog/sheets/dialog/presented"]),
      NavRow("popover.trigger", "popover", "Popover", "Mobile trigger for compact-adapted popover presentation", .overlay(.mobilePopover("Popover")), status: "Popover: Closed", plans: stage + ["mobile/catalog/sheets/popover/presented"]),
      NavRow("list.disabled", "disabled", "List Off", "Disabled mobile List Section with row", .queueList("Pinned", "Audit UI", true), enabled: false, status: "Task: Done"),
      NavRow("overlay.disabled", "disabled", "Sheet Off", "Disabled mobile prominent sheet trigger", .overlay(.mobileSheet("Sheet", prominent: true)), enabled: false, status: "Sheet: Closed"),
    ].map { $0.build(for: .mobile) }
  }

  private static func makeMobileLaunch() -> [GallerySpecimen] {
    [
      NavRow("catalog.deepLink", "deepLink", "Sheets Link", "Mobile Catalog NavigationStack initialized on pushed Sheets deep link", .deepLink("Sheets"), status: "Deep Link: Sheets", plans: ["mobile/catalog/tab/launch/detail-deep-link"]),
      NavRow("catalog.quickJump", "quickJump", "Quick Jump", "Mobile Catalog NavigationStack with Buttons, Pickers, and Sheets quick-jump chips", .quickJump, status: "Route: Catalog", plans: ["mobile/catalog/tab/quick-jump/push-detail"]),
      NavRow("root.tabsSwitch", "fourTabs", "Root Tabs", "Mobile 4-tab root TabView switching between Catalog, Flows, Motion, and Theme", .tabView(tabs: mobileFourTabs, initial: 0), status: "Tab: Cat", plans: ["mobile/root/tabs/switch-tab"]),
      NavRow("root.launchSheet", "sheetTrigger", "Root Sheet", "Mobile root header with Inspector sheet trigger (medium/large detents in single demo)", .overlay(.mobileRootSheet), status: "Sheet: Closed", plans: ["mobile/root/sheet/launch-presented"]),
    ].map { $0.build(for: .mobile) }
  }
}

// MARK: - Composable Models

private struct NavTab: Sendable { let title, icon, detail: String; init(_ t: String, _ i: String, _ d: String) { title = t; icon = i; detail = d } }
private enum NavTone: Sendable { case blue, teal, indigo, red; var color: Color { switch self { case .blue: .blue; case .teal: .teal; case .indigo: .indigo; case .red: .red } } }
private enum NavToolbarMode: Sendable { case sort, reset, cancelDone }
private enum NavFormMode: Sendable { case desktopToggle(String, String, Bool), mobileBlank(String, String), mobileVerifiedCTA(String, String) }
private enum NavKind: Sendable {
  case navStack(title: String?, subtitle: String?, linkTitle: String, dest: String, prominent: Bool), navLink(title: String, icon: String, dest: String)
  case deepLink(String), quickJump
  case tabView(tabs: [NavTab], initial: Int), toolbar(NavToolbarMode)
  case selectableList(header: String, items: [String], initial: String), navList(String, String, String, NavTone, String), queueList(String, String, Bool)
  case form(NavFormMode), overlay(PresentationOverlayKind)
  var meta: (kind: String, variant: String) {
    switch self {
    case .navStack: ("navigationStack", "navigationStack.root"); case .navLink: ("navigationLink", "navigationLink.label")
    case .deepLink: ("navigationStack", "navigationStack.deepLink"); case .quickJump: ("navigationStack", "navigationStack.quickJump")
    case .tabView: ("tabView", "tabView.selection"); case .toolbar: ("toolbar", "toolbar.items")
    case .selectableList: ("list", "list.selection"); case .navList: ("list", "list.navigation"); case .queueList: ("list", "list.section")
    case .form: ("form", "form.section"); case .overlay(let kind): kind.meta
    }
  }
  var initialState: (path: [String], tab: Int, flag: Bool, count: Int, row: String?) {
    switch self {
    case .deepLink(let d): ([d], 0, true, 0, nil)
    case .tabView(_, let i): ([], i, true, 0, nil); case .selectableList(_, _, let r): ([], 0, true, 0, r)
    case .queueList(_, _, let d): ([], 0, d, 0, nil); case .form(.desktopToggle(_, _, let v)): ([], 0, v, 0, nil)
    case .toolbar(.reset): ([], 0, true, 4, nil); default: ([], 0, true, 0, nil)
    }
  }
}

private struct NavRow: Sendable {
  let suffix, state, title, summary: String; let kind: NavKind; let enabled: Bool; let status: String?; let plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: NavKind, enabled: Bool = true, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary
    self.kind = kind; self.enabled = enabled; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let spec = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) {
      if case .overlay(let overlayKind) = viewKind { return AnyView(PresentationOverlayView(kind: overlayKind, status: $0)) }
      return AnyView(NavigationSpecimenView(kind: viewKind, status: $0))
    }
    return GallerySpecimen(id: "\(platform.rawValue).navigation.\(suffix)", platform: platform, category: .navigation, variant: meta.variant, state: state, title: title, summary: summary, isEnabled: enabled, planIDs: plans, control: .custom(spec))
  }
}

// MARK: - Stateful Specimen View

private struct NavigationSpecimenView: View {
  let kind: NavKind; let status: Binding<String>?
  @State private var path: [String]; @State private var tabIndex: Int; @State private var flag: Bool; @State private var count: Int
  @State private var selectedRow: String?; @State private var inputText = ""; @State private var toolbarNote = "Ready"
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.galleryInteractiveStageSize) private var interactiveStageSize

  nonisolated init(kind: NavKind, status: Binding<String>?) {
    self.kind = kind; self.status = status; let s = kind.initialState
    self._path = State(initialValue: s.path); self._tabIndex = State(initialValue: s.tab)
    self._flag = State(initialValue: s.flag); self._count = State(initialValue: s.count); self._selectedRow = State(initialValue: s.row)
  }

  private var border: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10) }

  var body: some View {
    switch kind {
    case .navStack(let title, let subtitle, let linkTitle, let dest, let prominent):
      let root = VStack(spacing: 4) {
        if let subtitle { Text(verbatim: subtitle).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1) }
        navButtonLink(linkTitle, dest: dest, prominent: prominent)
      }.navigationDestination(for: String.self) { destinationView($0) }
      framedBox(146, 78) { NavigationStack(path: pathBinding()) { if let title { root.navigationTitle(title) } else { root } } }
    case .navLink(let title, let icon, let dest):
      framedBox(146, 78) { NavigationStack(path: pathBinding()) {
        NavigationLink(value: dest) { Label(title, systemImage: icon).font(.system(size: 11, weight: .medium)).lineLimit(1) }.buttonStyle(.bordered).controlSize(.small).navigationDestination(for: String.self) { destinationView($0) }
      } }
    case .tabView(let tabs, _):
      let names = tabs.map(\.title)
      let tabSize = interactiveStageSize.map {
        CGSize(width: max(148, $0.width - 4), height: max(80, $0.height - 4))
      } ?? CGSize(width: 148, height: 80)
      TabView(
        selection: reporting($tabIndex) {
          names.indices.contains($0) ? "Tab: \(names[$0])" : "Tab: \($0)"
        }
      ) {
        tabPage(tabs[0], tag: 0)
        tabPage(tabs[1], tag: 1)
        if tabs.count > 2 {
          tabPage(tabs[2], tag: 2)
        }
        if tabs.count > 3 {
          tabPage(tabs[3], tag: 3)
        }
      }
      .frame(width: tabSize.width, height: tabSize.height)
      .clipped()
    case .deepLink(let target):
      framedBox(146, 78) { NavigationStack(path: pathBinding("Deep Link", root: "Catalog")) {
        VStack(spacing: 4) { Text("Catalog").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1); NavigationLink(target, value: target).buttonStyle(.borderedProminent).controlSize(.mini) }
          .navigationDestination(for: String.self) { compactDestView($0) }
      } }
    case .quickJump:
      framedBox(146, 78) { NavigationStack(path: pathBinding("Pushed", root: "Catalog")) {
        VStack(spacing: 4) { HStack(spacing: 4) { quickChip("Buttons"); quickChip("Pickers") }; quickChip("Sheets") }.controlSize(.mini).navigationDestination(for: String.self) { compactDestView($0) }
      } }
    case .toolbar(let mode): toolbarBody(mode)
    case .selectableList(let header, let items, _):
      framedBox(146, 78) { List(selection: reporting($selectedRow) { "Selected: \($0 ?? "None")" }) { Section(header) { ForEach(items, id: \.self) { Text(verbatim: $0).font(.system(size: 11)).lineLimit(1).tag($0) } } }.listStyle(.plain) }
    case .navList(let header, let rowTitle, let badge, let badgeTone, let dest):
      framedBox(146, 78) { NavigationStack(path: pathBinding()) { List { Section(header) { NavigationLink(value: dest) {
        HStack(spacing: 4) { Text(verbatim: rowTitle).font(.system(size: 11, weight: .medium)).lineLimit(1); Spacer(minLength: 4); Text(verbatim: badge).font(.system(size: 9, weight: .semibold)).foregroundStyle(badgeTone.color).lineLimit(1) }
      } } }.listStyle(.plain).navigationDestination(for: String.self) { destinationView($0) } } }
    case .queueList(let header, let title, _):
      framedBox(146, 78) { List { Section(header) { Button { flag.toggle(); status?.wrappedValue = flag ? "Task: Done" : "Task: Open" } label: {
        HStack(spacing: 5) { Image(systemName: flag ? "checkmark.circle.fill" : "circle").font(.system(size: 11)).foregroundStyle(flag ? Color.green : Color.secondary); Text(verbatim: title).font(.system(size: 11, weight: .medium)).lineLimit(1) }
      }.buttonStyle(.plain) } }.listStyle(.plain) }
    case .form(let mode): formBody(mode)
    case .overlay(let overlayKind): PresentationOverlayView(kind: overlayKind, status: status)
    }
  }

  // MARK: - Subviews & Bindings

  @ViewBuilder private func toolbarBody(_ mode: NavToolbarMode) -> some View {
    framedBox(146, 80) {
      NavigationStack {
        switch mode {
        case .sort:
          HStack(spacing: 6) {
            Text(flag ? "A→Z" : "Z→A").font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Button(flag ? "Flip" : "Asc") { flag.toggle(); status?.wrappedValue = flag ? "Order: A→Z" : "Order: Z→A" }.buttonStyle(.bordered).controlSize(.mini)
          }.toolbar { ToolbarItemGroup(placement: .automatic) { Button(flag ? "A→Z" : "Z→A") { flag.toggle(); status?.wrappedValue = flag ? "Order: A→Z" : "Order: Z→A" } } }
        case .reset:
          HStack(spacing: 6) {
            Text("Count: \(count)").font(.system(size: 11, weight: .medium)).monospacedDigit().lineLimit(1)
            Button("+1") { count += 1; status?.wrappedValue = "Count: \(count)" }.buttonStyle(.bordered).controlSize(.mini)
          }.toolbar { ToolbarItem(placement: .primaryAction) { Button("Reset") { count = 0; status?.wrappedValue = "Count: 0" } } }
        case .cancelDone:
          Text(verbatim: toolbarNote).font(.system(size: 11, weight: .medium)).lineLimit(1).toolbar {
            ToolbarItem(placement: .cancellationAction) { Button { toolbarNote = "Cancelled"; status?.wrappedValue = "Toolbar: Cancelled" } label: { Image(systemName: "xmark") }.accessibilityLabel("Cancel") }
            ToolbarItem(placement: .confirmationAction) { Button { toolbarNote = "Saved"; status?.wrappedValue = "Toolbar: Saved" } label: { Image(systemName: "checkmark") }.accessibilityLabel("Done") }
          }
        }
      }
    }
  }

  @ViewBuilder private func formBody(_ mode: NavFormMode) -> some View {
    framedBox(146, 78) { Form { switch mode {
      case .desktopToggle(let header, let label, _): Section(header) { Toggle(label, isOn: reporting($flag) { "\(label): \($0 ? "On" : "Off")" }).font(.system(size: 11)) }
      case .mobileBlank(let header, let prompt): Section(header) { TextField(prompt, text: reporting($inputText) { $0.isEmpty ? "Text: empty" : "Text: \($0.count) chars" }).font(.system(size: 11)) }
      case .mobileVerifiedCTA(let header, let buttonTitle): Section(header) { Button(buttonTitle) { status?.wrappedValue = "Status: Verified" }.buttonStyle(.borderedProminent).controlSize(.mini).disabled(true) }
    } }.formStyle(.grouped) }
  }
  @ViewBuilder private func navButtonLink(_ title: String, dest: String, prominent: Bool) -> some View {
    if prominent { NavigationLink(title, value: dest).buttonStyle(.borderedProminent).controlSize(.small) } else { NavigationLink(title, value: dest).buttonStyle(.bordered).controlSize(.small) }
  }
  private func tabPage(_ tab: NavTab, tag: Int) -> some View {
    Text(verbatim: tab.detail)
      .font(.system(size: interactiveStageSize == nil ? 10 : 14, weight: .semibold))
      .lineLimit(1)
      .tabItem { Label(tab.title, systemImage: tab.icon) }
      .tag(tag)
  }
  private func destinationView(_ title: String) -> some View { HStack(spacing: 4) { Text(verbatim: title).font(.system(size: 11, weight: .semibold)).lineLimit(1); Spacer(minLength: 2); Button("Back") { if !path.isEmpty { path.removeLast(); status?.wrappedValue = "Route: Root" } }.buttonStyle(.bordered).controlSize(.mini) }.padding(.horizontal, 6).navigationTitle(title) }
  private func compactDestView(_ title: String) -> some View { HStack(spacing: 4) { Image(systemName: "rectangle.bottomhalf.inset.filled").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.blue); Text(verbatim: title).font(.system(size: 10, weight: .semibold)).lineLimit(1); Spacer(minLength: 2); Button("Back") { if !path.isEmpty { path.removeLast(); status?.wrappedValue = "Route: Catalog" } }.buttonStyle(.bordered).controlSize(.mini) }.padding(.horizontal, 6) }
  private func quickChip(_ name: String) -> some View { Button(name) { path = [name]; status?.wrappedValue = "Pushed: \(name)" }.buttonStyle(.bordered) }
  private func framedBox<V: View>(_ w: CGFloat, _ h: CGFloat, @ViewBuilder _ content: () -> V) -> some View { content().frame(width: w, height: h).clipped().overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) } }
  private func pathBinding(_ pushLabel: String = "Pushed", root: String = "Root") -> Binding<[String]> { reporting($path) { $0.last.map { "\(pushLabel): \($0)" } ?? "Route: \(root)" } }
  private func reporting<T>(_ state: Binding<T>, format: @escaping @Sendable (T) -> String) -> Binding<T> { let out = status; return Binding(get: { state.wrappedValue }, set: { next in state.wrappedValue = next; out?.wrappedValue = format(next) }) }
}
