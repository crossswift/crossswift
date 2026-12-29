import SwiftUI

/// Presentation & navigation interactive event specimens and shared overlay views
/// registered under `GalleryNavigationGroup` in `Navigation.swift`.
enum GalleryPresentationEvents {
  static let templates: [GalleryPageTemplate] = [
    .init(slug: "desktop-navigation-events", title: "Desktop Navigation & Overlay Events", platform: .desktop, category: .navigation, specimens: desktopEventRows.map { $0.build(for: .desktop) }),
    .init(slug: "mobile-navigation-events", title: "Mobile Navigation & Overlay Events", platform: .mobile, category: .navigation, specimens: mobileEventRows.map { $0.build(for: .mobile) }),
  ]

  private static let desktopEventRows: [NavEventRow] = [
    .init("navStackPush", "pushDetail", "Push Detail", "Desktop NavigationStack pushing Inspector Detail via closure NavigationLink and @Environment(\\.dismiss)", .desktopNavPush, status: "Route: Root", plans: ["desktop/navigation-tabs/nav-stack/push-detail"]),
    .init("navStackDepth", "multiLevel", "Stack Depth", "Desktop NavigationStack(path:) pushing Root -> Inspector -> Detail with Back and Pop to Root", .desktopNavDepth, status: "Depth: 0 (Root)"),
    .init("tabCards", "selectSettings", "Tab Cards", "Desktop 3-tab TabView switching colored Overview, Search, and Settings card subtrees", .desktopTabCards, status: "Tab: Overview (0)", plans: ["desktop/navigation-tabs/tab-view/select-settings"]),
    .init("listSelect", "selectRow", "Workspace List", "Desktop selectable List switching Workspace Files selection and reporting active file", .desktopListSelect, status: "Selected: README.md", plans: ["desktop/list-form/list/select-row"]),
    .init("popoverEdges", "edgeSwitch", "Popover Edges", "Desktop anchored popover switching live across .top, .bottom, .leading, and .trailing arrow edges", .desktopPopoverEdges, status: "Popover: Closed (.top)"),
  ]

  private static let mobileEventRows: [NavEventRow] = [
    .init("sheetsStage", "stage", "Sheets Stage", "Mobile stage with live Sheet, Alert, Dialog, and compact Popover triggers and event readout", .mobileSheetsStage, status: "Overlay: Idle"),
    .init("threeLevelFlow", "threeLevel", "3-Level Flow", "Mobile NavigationStack(path:) pushing Projects -> Release -> Subtask with Back and Pop to Root", .mobileThreeLevelFlow, status: "Depth: 0 (Projects)"),
  ]
}

// MARK: - Shared Overlay Models & View (Dispatched from Navigation.swift)

enum PresentationEdge: Int, CaseIterable, Sendable {
  case top, bottom, leading, trailing
  var swiftUI: Edge { switch self { case .top: .top; case .bottom: .bottom; case .leading: .leading; case .trailing: .trailing } }
  var label: String { switch self { case .top: "top"; case .bottom: "bottom"; case .leading: "leading"; case .trailing: "trailing" } }
  var shortTitle: String { switch self { case .top: "T"; case .bottom: "B"; case .leading: "L"; case .trailing: "R" } }
}

enum PresentationOverlayKind: Sendable {
  case desktopPopover(String, PresentationEdge), mobilePopover(String)
  case desktopAlert(String, String, prominent: Bool, destructive: Bool), mobileAlert(String)
  case desktopSheet(String), mobileSheet(String, prominent: Bool), mobileRootSheet
  case desktopDialog(String), mobileDialog(String), desktopContextMenu
  var meta: (kind: String, variant: String) {
    switch self {
    case .desktopPopover, .mobilePopover: ("popover", "popover.trigger")
    case .desktopAlert, .mobileAlert: ("alert", "alert.trigger")
    case .desktopSheet, .mobileSheet: ("sheet", "sheet.trigger")
    case .mobileRootSheet: ("sheet", "sheet.rootTrigger")
    case .desktopDialog, .mobileDialog: ("confirmationDialog", "dialog.trigger")
    case .desktopContextMenu: ("contextMenu", "contextMenu.target")
    }
  }
}

struct PresentationOverlayView: View {
  let kind: PresentationOverlayKind; let status: Binding<String>?
  nonisolated init(kind: PresentationOverlayKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View { PresentationOverlayBodyView(kind: kind, status: status) }
}

private struct PresentationOverlayBodyView: View {
  let kind: PresentationOverlayKind; let status: Binding<String>?
  @State private var presented = false; @State private var detent: PresentationDetent = .medium
  @State private var compactDensity = false; @State private var tapCount = 0
  private var detentName: String { detent == .large ? "Large" : "Medium" }

  var body: some View {
    switch kind {
    case .desktopPopover(let title, let edge):
      OverlayTriggerButton(title, prominent: false, destructive: false) {
        presented.toggle(); status?.wrappedValue = presented ? "Popover: Open (.\(edge.label))" : "Popover: Closed"
      }.popover(isPresented: dismissTracking($presented, status, "Popover"), arrowEdge: edge.swiftUI) {
        VStack(alignment: .leading, spacing: 8) {
          Text(verbatim: title).font(.headline)
          Text(verbatim: "Anchored popover (.\(edge.label)). Click outside or press Escape to dismiss.").font(.caption).foregroundStyle(.secondary)
          Button("Done") { presented = false; status?.wrappedValue = "Popover: Done" }.buttonStyle(.borderedProminent)
        }.padding(14).frame(width: 220)
      }
    case .mobilePopover(let title):
      OverlayTriggerButton(title, prominent: false, destructive: false) { presented = true; status?.wrappedValue = "Popover: Open" }
        .popover(isPresented: dismissTracking($presented, status, "Popover")) { CompactPopoverCard { presented = false; status?.wrappedValue = "Popover: Done" } }
    case .desktopAlert(let title, let alertTitle, let prominent, let destructive):
      OverlayTriggerButton(title, prominent: prominent, destructive: destructive) { presented = true; status?.wrappedValue = "Alert: Open" }
        .alert(alertTitle, isPresented: dismissTracking($presented, status, "Alert")) {
          if destructive {
            Button("Cancel", role: .cancel) { status?.wrappedValue = "Alert: Cancelled" }
            Button("Delete", role: .destructive) { status?.wrappedValue = "Alert: Deleted" }
          } else { Button("OK", role: .cancel) { status?.wrappedValue = "Alert: OK" } }
        } message: { Text(verbatim: destructive ? "Removes temporary build caches and cannot be undone." : "DesktopUIGallery compiled cleanly for the active platform.") }
    case .mobileAlert(let title):
      OverlayTriggerButton(title, prominent: false, destructive: false) { presented = true; status?.wrappedValue = "Alert: Open" }
        .alert("Publish Component Snapshot?", isPresented: dismissTracking($presented, status, "Alert")) {
          Button("Publish") { status?.wrappedValue = "Alert: Published" }
          Button("Cancel", role: .cancel) { status?.wrappedValue = "Alert: Cancelled" }
        } message: { Text("Native alerts adapt automatically to Light, Dark, and Dynamic Type.") }
    case .desktopSheet(let title):
      OverlayTriggerButton(title, prominent: false, destructive: false) { presented = true; status?.wrappedValue = "Sheet: Open" }
        .sheet(isPresented: dismissTracking($presented, status, "Sheet")) { DismissableModalSheetView(status: status) }
    case .mobileSheet(let title, let prominent):
      attachInspectorSheet(to: OverlayTriggerButton(title, prominent: prominent, destructive: false) { presented = true; status?.wrappedValue = "Sheet: Open (\(detentName))" })
    case .mobileRootSheet:
      attachInspectorSheet(to: HStack(spacing: 6) {
        Label("Catalog", systemImage: "square.grid.2x2").font(.system(size: 10.5, weight: .semibold)).lineLimit(1); Spacer(minLength: 2)
        Button { presented = true; status?.wrappedValue = "Sheet: Open (\(detentName))" } label: {
          Image(systemName: "slider.horizontal.below.square.and.square.filled")
        }.buttonStyle(.borderedProminent).controlSize(.mini).accessibilityLabel("Open Inspector Sheet")
      }.padding(.horizontal, 8).padding(.vertical, 6).frame(width: 140).background(Color.gray.opacity(0.10), in: RoundedRectangle(cornerRadius: 8)))
    case .desktopDialog(let title):
      OverlayTriggerButton(title, prominent: false, destructive: false) { presented = true; status?.wrappedValue = "Dialog: Open" }
        .confirmationDialog("Export Format", isPresented: dismissTracking($presented, status, "Dialog")) {
          Button("Portable Archive (.zip)") { status?.wrappedValue = "Dialog: .zip" }
          Button("Installer Package") { status?.wrappedValue = "Dialog: Installer" }
          Button("Cancel", role: .cancel) { status?.wrappedValue = "Dialog: Cancel" }
        } message: { Text("Choose a format for the exported bundle.") }
    case .mobileDialog(let title):
      OverlayTriggerButton(title, prominent: false, destructive: false) { presented = true; status?.wrappedValue = "Dialog: Open" }
        .confirmationDialog("Export Asset", isPresented: dismissTracking($presented, status, "Dialog"), titleVisibility: .visible) {
          Button("Save PNG Snapshot") { status?.wrappedValue = "Dialog: Save PNG" }
          Button("Share Swift Snippet") { status?.wrappedValue = "Dialog: Share Snippet" }
          Button("Clear State", role: .destructive) { status?.wrappedValue = "Dialog: Clear State" }
          Button("Cancel", role: .cancel) { status?.wrappedValue = "Dialog: Cancel" }
        }
    case .desktopContextMenu:
      Button { tapCount += 1; status?.wrappedValue = "Context: Taps \(tapCount)" } label: {
        HStack(spacing: 6) {
          Image(systemName: "macwindow.and.cursorarrow").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.indigo)
          VStack(alignment: .leading, spacing: 1) {
            Text("Context Card").font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Text("Right-click").font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
          }
        }.padding(.horizontal, 8).padding(.vertical, 6).frame(width: 136, alignment: .leading)
          .background(Color.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
          .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.indigo.opacity(0.35), lineWidth: 1) }
      }.buttonStyle(.plain).contextMenu {
        Button("Copy Path") { status?.wrappedValue = "Context: Copy Path" }
        Button("Duplicate") { status?.wrappedValue = "Context: Duplicate" }
        Divider(); Button("Remove", role: .destructive) { status?.wrappedValue = "Context: Remove" }
      }
    }
  }

  private func attachInspectorSheet<V: View>(to trigger: V) -> some View {
    let densityState = $compactDensity, out = status
    let densityBind = Binding(get: { densityState.wrappedValue }, set: { next in densityState.wrappedValue = next; out?.wrappedValue = "Sheet: Compact \(next ? "On" : "Off")" })
    return trigger
      .onChange(of: detent) { next in if presented { status?.wrappedValue = "Sheet: Detent \(next == .large ? "Large" : "Medium")" } }
      .sheet(isPresented: dismissTracking($presented, status, "Sheet")) {
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Text("Inspector Sheet").font(.headline); Spacer()
            Button(detent == .large ? "Medium" : "Large") { detent = detent == .large ? .medium : .large }.buttonStyle(.bordered).controlSize(.small)
          }
          Toggle("Compact Row Density", isOn: densityBind)
          HStack(spacing: 8) {
            Button("Apply Settings") { presented = false; status?.wrappedValue = "Sheet: Applied (\(detentName) · \(compactDensity ? "Compact" : "Regular"))" }.buttonStyle(.borderedProminent)
            Button("Close") { presented = false; status?.wrappedValue = "Sheet: Closed" }.buttonStyle(.bordered)
          }
        }.padding(18).presentationDetents([.medium, .large], selection: $detent).presentationDragIndicator(.visible).gallerySheetBackgroundDisabled()
      }
  }
}

// MARK: - Interactive Event Specimens

private enum NavEventKind: Sendable {
  case desktopNavPush, desktopNavDepth, desktopTabCards, desktopListSelect, desktopPopoverEdges, mobileSheetsStage, mobileThreeLevelFlow
  var meta: (kind: String, variant: String) {
    switch self {
    case .desktopNavPush: ("navigationStack", "navigationStack.pushDetail")
    case .desktopNavDepth, .mobileThreeLevelFlow: ("navigationStack", "navigationStack.multiLevel")
    case .desktopTabCards: ("tabView", "tabView.cards")
    case .desktopListSelect: ("list", "list.selectRow")
    case .desktopPopoverEdges: ("popover", "popover.edges")
    case .mobileSheetsStage: ("presentationStage", "sheets.stage")
    }
  }
}

private struct NavEventRow: Sendable {
  let suffix, state, title, summary: String; let kind: NavEventKind; let status: String?; let plans: [String]
  init(_ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: NavEventKind, status: String? = nil, plans: [String] = []) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary
    self.kind = kind; self.status = status; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let spec = GalleryCustomControlSpec(controlKind: meta.kind, styleName: state, initialValueDescription: status) { AnyView(NavEventSpecimenView(kind: viewKind, status: $0)) }
    return GallerySpecimen(id: "\(platform.rawValue).navigation.events.\(suffix)", platform: platform, category: .navigation, variant: meta.variant, state: state, title: title, summary: summary, planIDs: plans, control: .custom(spec))
  }
}

private struct NavEventSpecimenView: View {
  let kind: NavEventKind; let status: Binding<String>?
  nonisolated init(kind: NavEventKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View { NavEventBodyView(kind: kind, status: status) }
}

private struct NavEventBodyView: View {
  private static let files = ["README.md", "ControlsGalleryViews.swift", "NavigationGalleryViews.swift"]
  private static let tabNames = ["Overview", "Search", "Settings"]
  let kind: NavEventKind; let status: Binding<String>?
  @State private var path: [String] = []; @State private var tabIndex = 0; @State private var selectedFile: String? = "README.md"
  @State private var edgeIndex = 0; @State private var presented = false; @State private var showAlert = false
  @State private var showDialog = false; @State private var showPopover = false; @State private var opens = 0; @State private var stageNote = "Idle"
  @Environment(\.colorScheme) private var colorScheme
  private var border: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10) }

  var body: some View {
    switch kind {
    case .desktopNavPush:
      framed(146, 78) { NavigationStack { NavigationLink("Open Detail") { InspectorDetailDestinationView(status: status) }.buttonStyle(.borderedProminent).controlSize(.mini).navigationTitle("Root") } }
    case .desktopNavDepth: depthFlowStack(root: "Root", l1: "Inspector", l2: "Detail")
    case .desktopTabCards:
      let tState = $tabIndex, out = status
      let tabBind = Binding(get: { tState.wrappedValue }, set: { next in tState.wrappedValue = next; if Self.tabNames.indices.contains(next) { out?.wrappedValue = "Tab: \(Self.tabNames[next]) (\(next))" } })
      TabView(selection: tabBind) {
        tabCard("Overview", color: .blue).tabItem { Label("All", systemImage: "house") }.tag(0)
        tabCard("Search", color: .teal).tabItem { Label("Find", systemImage: "magnifyingglass") }.tag(1)
        tabCard("Settings", color: .indigo).tabItem { Label("Set", systemImage: "gearshape") }.tag(2)
      }.frame(width: 148, height: 80).clipped()
    case .desktopListSelect:
      let fState = $selectedFile, out = status
      let selBind = Binding(get: { fState.wrappedValue }, set: { next in fState.wrappedValue = next; out?.wrappedValue = "Selected: \(next ?? "None")" })
      framed(146, 78) { List(selection: selBind) { Section("Files") { ForEach(Self.files, id: \.self) { file in Text(verbatim: file).font(.system(size: 10)).lineLimit(1).tag(file) } } }.listStyle(.plain) }
    case .desktopPopoverEdges:
      let edge = PresentationEdge.allCases[edgeIndex % PresentationEdge.allCases.count]
      let eState = $edgeIndex, pState = $presented, out = status
      let edgeBind = Binding(get: { eState.wrappedValue }, set: { next in eState.wrappedValue = next; pState.wrappedValue = false; out?.wrappedValue = "Popover: Closed (.\(PresentationEdge.allCases[next % PresentationEdge.allCases.count].label))" })
      VStack(spacing: 5) {
        Picker("Edge", selection: edgeBind) { ForEach(PresentationEdge.allCases, id: \.rawValue) { e in Text(verbatim: e.shortTitle).tag(e.rawValue) } }.pickerStyle(.segmented).labelsHidden().controlSize(.mini)
        Button("Open Popover") {
          presented.toggle()
          if presented { opens += 1; status?.wrappedValue = "Popover: Open (.\(edge.label) #\(opens))" } else { status?.wrappedValue = "Popover: Closed (.\(edge.label))" }
        }.buttonStyle(.bordered).controlSize(.small)
      }.frame(width: 138).popover(isPresented: dismissTracking($presented, status, "Popover"), arrowEdge: edge.swiftUI) {
        VStack(alignment: .leading, spacing: 6) {
          Text(verbatim: "Arrow .\(edge.label)").font(.headline)
          Button("Done") { presented = false; status?.wrappedValue = "Popover: Done (.\(edge.label))" }.buttonStyle(.borderedProminent)
        }.padding(12)
      }
    case .mobileSheetsStage:
      VStack(spacing: 4) {
        HStack(spacing: 6) {
          StageChipButton("Sheet", prominent: true) { presented = true; reportStage("Sheet: Open") }
          StageChipButton("Alert", prominent: false) { showAlert = true; reportStage("Alert: Open") }
        }
        HStack(spacing: 6) {
          StageChipButton("Dialog", prominent: false) { showDialog = true; reportStage("Dialog: Open") }
          StageChipButton("Popover", prominent: false) { showPopover = true; reportStage("Popover: Open") }
            .popover(isPresented: dismissTracking($showPopover, status, "Popover", note: $stageNote)) { CompactPopoverCard { showPopover = false; reportStage("Popover: Done") } }
        }
        Text(verbatim: stageNote).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
      }.frame(width: 138)
        .sheet(isPresented: dismissTracking($presented, status, "Sheet", note: $stageNote)) {
          VStack(spacing: 10) { Text("Inspector Sheet").font(.headline); Button("Close") { presented = false; reportStage("Sheet: Closed") }.buttonStyle(.borderedProminent) }.padding(18).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .alert("Publish Component Snapshot?", isPresented: dismissTracking($showAlert, status, "Alert", note: $stageNote)) {
          Button("Publish") { reportStage("Alert: Published") }; Button("Cancel", role: .cancel) { reportStage("Alert: Cancelled") }
        } message: { Text("Native alerts adapt automatically to Light, Dark, and Dynamic Type.") }
        .confirmationDialog("Export Asset", isPresented: dismissTracking($showDialog, status, "Dialog", note: $stageNote), titleVisibility: .visible) {
          Button("Save PNG Snapshot") { reportStage("Dialog: Save PNG") }; Button("Clear State", role: .destructive) { reportStage("Dialog: Clear State") }; Button("Cancel", role: .cancel) { reportStage("Dialog: Cancel") }
        }
    case .mobileThreeLevelFlow: depthFlowStack(root: "Projects", l1: "Release", l2: "Subtask")
    }
  }

  private func depthFlowStack(root: String, l1: String, l2: String) -> some View {
    let pState = $path, out = status
    let pathBind = Binding(get: { pState.wrappedValue }, set: { next in pState.wrappedValue = next; out?.wrappedValue = "Depth: \(next.count) (\(next.last ?? root))" })
    return framed(146, 78) {
      NavigationStack(path: pathBind) {
        VStack(spacing: 4) {
          Text(verbatim: "Depth 0 · \(root)").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
          NavigationLink(l1, value: l1).buttonStyle(.borderedProminent).controlSize(.mini)
        }.navigationDestination(for: String.self) { dest in
          HStack(spacing: 4) {
            Text(verbatim: dest).font(.system(size: 9.5, weight: .semibold)).lineLimit(1); Spacer(minLength: 2)
            if dest == l1 { NavigationLink(l2, value: l2).buttonStyle(.borderedProminent) }
            else { Button("Root") { path.removeAll(); status?.wrappedValue = "Depth: 0 (\(root))" }.buttonStyle(.borderedProminent) }
            Button("Back") { if !path.isEmpty { path.removeLast(); status?.wrappedValue = "Depth: \(path.count) (\(path.last ?? root))" } }.buttonStyle(.bordered)
          }.controlSize(.mini).padding(.horizontal, 4)
        }
      }
    }
  }

  private func reportStage(_ msg: String) { stageNote = msg; status?.wrappedValue = msg }
  private func tabCard(_ title: String, color: Color) -> some View {
    HStack(spacing: 5) { Circle().fill(Color.white.opacity(0.9)).frame(width: 6, height: 6); Text(verbatim: title).font(.system(size: 10, weight: .bold)).foregroundStyle(Color.white).lineLimit(1) }
      .padding(.horizontal, 8).padding(.vertical, 4).background(color, in: RoundedRectangle(cornerRadius: 6))
  }
  private func framed<V: View>(_ w: CGFloat, _ h: CGFloat, @ViewBuilder _ content: () -> V) -> some View {
    content().frame(width: w, height: h).clipped().overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) }
  }
}

// MARK: - Helpers

private struct InspectorDetailDestinationView: View {
  let status: Binding<String>?; @Environment(\.dismiss) private var dismiss
  var body: some View {
    HStack(spacing: 4) { Text("Inspector").font(.system(size: 10, weight: .semibold)).lineLimit(1); Spacer(minLength: 2); Button("Back") { dismiss() }.buttonStyle(.bordered).controlSize(.mini) }
      .padding(.horizontal, 6).navigationTitle("Inspector Detail").onAppear { status?.wrappedValue = "Pushed: Inspector Detail" }.onDisappear { status?.wrappedValue = "Route: Root" }
  }
}

private struct DismissableModalSheetView: View {
  let status: Binding<String>?; @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Modal Sheet").font(.headline)
      Text("Sheets present focused secondary workflows over the active window.").font(.caption).foregroundStyle(.secondary)
      HStack { Spacer(); Button("Close Sheet") { status?.wrappedValue = "Sheet: Closed"; dismiss() }.buttonStyle(.borderedProminent) }
    }.padding(20).frame(width: 320)
  }
}

private func dismissTracking(_ state: Binding<Bool>, _ out: Binding<String>?, _ label: String, note: Binding<String>? = nil) -> Binding<Bool> {
  Binding(get: { state.wrappedValue }, set: { next in
    state.wrappedValue = next
    if !next, let cur = out?.wrappedValue, cur.hasPrefix("\(label): Open") { out?.wrappedValue = "\(label): Dismissed"; note?.wrappedValue = "\(label): Dismissed" }
    else if !next, out == nil, let cur = note?.wrappedValue, cur.hasPrefix("\(label): Open") { note?.wrappedValue = "\(label): Dismissed" }
  })
}

private struct CompactPopoverCard: View {
  let onDone: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Native Popover").font(.headline)
      Text("Adapts cleanly across compact and regular size classes.").font(.caption).foregroundStyle(.secondary)
      Button("Done", action: onDone).buttonStyle(.borderedProminent)
    }.padding(14).galleryCompactPopoverAdaptation()
  }
}

private struct OverlayTriggerButton: View {
  let title: String; let prominent: Bool; let destructive: Bool; let action: () -> Void
  init(_ title: String, prominent: Bool, destructive: Bool, action: @escaping () -> Void) {
    self.title = title; self.prominent = prominent; self.destructive = destructive; self.action = action
  }
  var body: some View {
    if destructive { Button(title, role: .destructive, action: action).buttonStyle(.bordered) }
    else if prominent { Button(title, action: action).buttonStyle(.borderedProminent) }
    else { Button(title, action: action).buttonStyle(.bordered) }
  }
}

private struct StageChipButton: View {
  let title: String; let prominent: Bool; let action: () -> Void
  init(_ title: String, prominent: Bool, action: @escaping () -> Void) { self.title = title; self.prominent = prominent; self.action = action }
  var body: some View {
    Button(action: action) {
      Text(verbatim: title).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(prominent ? Color.white : Color.blue).lineLimit(1).fixedSize()
        .padding(.horizontal, 6).padding(.vertical, 3).frame(maxWidth: .infinity).background(prominent ? Color.blue : Color.blue.opacity(0.16), in: Capsule())
    }.buttonStyle(.plain)
  }
}

private extension View {
  @ViewBuilder func galleryCompactPopoverAdaptation() -> some View { if #available(macOS 13.3, iOS 16.4, *) { self.presentationCompactAdaptation(.popover) } else { self } }
  @ViewBuilder func gallerySheetBackgroundDisabled() -> some View { if #available(macOS 13.3, iOS 16.4, *) { self.presentationBackgroundInteraction(.disabled) } else { self } }
}
