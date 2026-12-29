import Foundation
import SwiftUI

/// Interactive content specimens registered under `GalleryContentGroup`, grounded in
/// DesktopUIGallery (`ContentGalleryViews.swift`) and MobileUIGallery (`CatalogTabView.swift`,
/// `CatalogModels.swift`, `ComponentDetailView.swift`).
extension GalleryContentGroup {
  static let interactionTemplates: [GalleryPageTemplate] = [
    .init(slug: "desktop-content-interactions", title: "Desktop Content Interactions",
          platform: .desktop, category: .content, specimens: desktopInteractionRows.map { $0.build(for: .desktop) }),
    .init(slug: "mobile-content-interactions", title: "Mobile Content Interactions",
          platform: .mobile, category: .content, specimens: mobileInteractionRows.map { $0.build(for: .mobile) }),
  ]

  private static let desktopInteractionRows: [ContentInteractionRow] = [
    .init("truncation.narrowWidth", "text.truncation.narrow", "interactive", "Narrow Width", "Desktop multiline lineSpacing wrap and 1-line tail truncation responding live to container width narrowing", .narrowTruncation(initialNarrow: false), plans: ["desktop/text-labels/truncation/narrow-width"]),
    .init("truncation.narrowWidth.applied", "text.truncation.narrow", "narrow", "Narrow Applied", "Pre-narrowed desktop text container showing wrapped multiline copy and tail truncation (toggleable to Wide)", .narrowTruncation(initialNarrow: true)),
    .init("symbolsGrid.narrowReflow", "symbolsGrid.reflow", "interactive", "Symbols Reflow", "Desktop adaptive LazyVGrid of tinted SF Symbols reflowing from 4 columns to 2 columns when narrowed", .symbolsGridReflow(initialNarrow: false), plans: ["desktop/images-symbols/symbols-grid/narrow-reflow"]),
    .init("symbolsGrid.narrowReflow.applied", "symbolsGrid.reflow", "narrow", "Symbols 2-Col", "Pre-narrowed desktop adaptive SF Symbol LazyVGrid showing 2-column reflow (toggleable to Wide)", .symbolsGridReflow(initialNarrow: true)),
    .init("unavailable.clearFilter", "contentUnavailable.clearFilter", "interactive", "Clear Filter", "Desktop empty-state filter starting on nonexistent-item with Clear Filter button restoring all-views results", .clearFilterEmpty(initialQuery: "nonexistent-item"), plans: ["desktop/progress-status/content-unavailable/clear-filter"]),
    .init("unavailable.clearFilter.disabled", "contentUnavailable.clearFilter", "disabled", "Clear Disabled", "Disabled desktop empty-state filter verifying Clear Filter remains inactive", .clearFilterEmpty(initialQuery: "nonexistent-item"), enabled: false),
  ]

  private static let mobileInteractionRows: [ContentInteractionRow] = [
    .init("catalogSearch.filtered", "catalogSearch.filtered", "interactive", "Catalog Filter", "Mobile Catalog search field filtering 13 CatalogTabView items live by title, category, and keywords", .catalogSearch(initialQuery: ""), plans: ["mobile/catalog/tab/search/filtered"]),
    .init("catalogSearch.empty", "catalogSearch.empty", "interactive", "Search Empty", "Mobile Catalog search starting filtered on picker and transitioning to No Results placeholder on unmatched input", .catalogSearch(initialQuery: "picker"), plans: ["mobile/catalog/tab/search/empty"]),
    .init("catalogSearch.emptyPreview", "catalogSearch.empty", "emptyPreview", "No Results", "Mobile Catalog search initialized on unmatched query zzzz displaying No Results state with Clear action", .catalogSearch(initialQuery: "zzzz")),
    .init("formControls.iconsOff", "inspector.formControls", "interactive", "Form Icons", "Mobile LabeledContent stage with live Icons switch toggling Concurrency between Label and plain Text", .formControlsIcons(initialIcons: true), plans: ["mobile/catalog/form-controls/inspector/icons-off"]),
    .init("badges.iconsOff", "inspector.badges", "interactive", "Badge Icons", "Mobile pill badges stage with live Icons switch toggling leading SF Symbols on Verified, Beta, and 3 Warnings", .badgesIcons(initialIcons: true), plans: ["mobile/catalog/badges/inspector/icons-off"]),
    .init("catalogSearch.disabled", "catalogSearch.filtered", "disabled", "Search Off", "Disabled mobile Catalog search field verifying edits and clear actions remain inactive", .catalogSearch(initialQuery: "picker"), enabled: false),
  ]
}

// MARK: - Composable Models & Data

private struct ContentInteractionRow: Sendable {
  let suffix, variant, state, title, summary: String
  let kind: ContentInteractionKind; let enabled: Bool; let plans: [String]
  init(_ suffix: String, _ variant: String, _ state: String, _ title: String, _ summary: String,
       _ kind: ContentInteractionKind, enabled: Bool = true, plans: [String] = []) {
    self.suffix = suffix; self.variant = variant; self.state = state; self.title = title
    self.summary = summary; self.kind = kind; self.enabled = enabled; self.plans = plans
  }
  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind
    let spec = GalleryCustomControlSpec(controlKind: kind.controlKind, styleName: kind.styleName, initialValueDescription: kind.initialStatus) {
      AnyView(ContentInteractionHostView(kind: viewKind, status: $0))
    }
    return GallerySpecimen(id: "\(platform.rawValue).content.\(suffix)", platform: platform, category: .content,
                           variant: variant, state: state, title: title, summary: summary,
                           isEnabled: enabled, planIDs: plans, control: .custom(spec))
  }
}

private enum ContentInteractionTint: Sendable {
  case blue, indigo, green, teal, purple, red, cyan, mint, orange, pink, coral
  var color: Color {
    switch self {
    case .blue: .blue; case .indigo: .indigo; case .green: .green; case .teal: .teal
    case .purple: .purple; case .red: .red; case .cyan: .cyan; case .mint: .mint
    case .orange: .orange; case .pink: .pink; case .coral: Color(red: 0.95, green: 0.40, blue: 0.34)
    }
  }
}

private struct SymbolGridItem: Identifiable, Sendable { let id, label: String; let tint: ContentInteractionTint }

private struct MobileCatalogEntry: Identifiable, Sendable {
  let id, title, category, icon: String; let tint: ContentInteractionTint; let keywords: [String]
  func matches(_ query: String) -> Bool {
    guard !query.isEmpty else { return true }
    return title.localizedCaseInsensitiveContains(query) || category.localizedCaseInsensitiveContains(query)
      || keywords.contains { $0.localizedCaseInsensitiveContains(query) }
  }
}

private enum ContentInteractionData {
  static let desktopViews = ["Buttons", "Text", "Symbols", "Status"]
  static let desktopSymbols: [SymbolGridItem] = [
    .init(id: "house.fill", label: "House", tint: .blue), .init(id: "folder", label: "Folder", tint: .orange),
    .init(id: "doc.text", label: "Doc", tint: .indigo), .init(id: "sparkles", label: "FX", tint: .purple),
  ]
  static let mobileCatalog: [MobileCatalogEntry] = [
    .init(id: "buttons", title: "Buttons & Styles", category: "Actions", icon: "capsule.inset.filled", tint: .blue, keywords: ["button", "cta", "prominent", "bordered", "destructive", "tap"]),
    .init(id: "menus", title: "Menus & ControlGroup", category: "Actions", icon: "ellipsis.circle.fill", tint: .indigo, keywords: ["menu", "dropdown", "controlgroup", "action"]),
    .init(id: "toggles", title: "Toggles & Switches", category: "Selection & Pickers", icon: "switch.2", tint: .green, keywords: ["toggle", "switch", "checkbox", "boolean"]),
    .init(id: "sliders", title: "Sliders & Steppers", category: "Selection & Pickers", icon: "slider.horizontal.below.rectangle", tint: .teal, keywords: ["slider", "stepper", "range", "numeric"]),
    .init(id: "pickers", title: "Segmented, Menu & Wheel", category: "Selection & Pickers", icon: "list.bullet.rectangle.portrait.fill", tint: .purple, keywords: ["picker", "segmented", "wheel", "menu", "selection"]),
    .init(id: "datePicker", title: "Date & Time Pickers", category: "Selection & Pickers", icon: "calendar.badge.clock", tint: .red, keywords: ["date", "time", "calendar", "schedule"]),
    .init(id: "textFields", title: "TextField & SecureField", category: "Inputs & Forms", icon: "textformat.abc", tint: .cyan, keywords: ["textfield", "securefield", "password", "input", "keyboard"]),
    .init(id: "formControls", title: "LabeledContent & Forms", category: "Inputs & Forms", icon: "list.bullet.indent", tint: .mint, keywords: ["form", "labeledcontent", "metadata", "rows"]),
    .init(id: "progress", title: "Progress & Gauges", category: "Progress & Feedback", icon: "gauge.with.dots.needle.67percent", tint: .orange, keywords: ["progress", "loading", "spinner", "gauge", "linear"]),
    .init(id: "badges", title: "Badges & Status Views", category: "Progress & Feedback", icon: "checkmark.seal.fill", tint: .pink, keywords: ["badge", "pill", "tag", "status", "contentunavailable"]),
    .init(id: "cards", title: "Cards & Disclosure", category: "Layout & Grids", icon: "rectangle.portrait.and.arrow.right.fill", tint: .blue, keywords: ["card", "surface", "disclosure", "metrics"]),
    .init(id: "grids", title: "Adaptive Grids", category: "Layout & Grids", icon: "square.grid.3x2.fill", tint: .indigo, keywords: ["grid", "lazyvgrid", "adaptive", "viewthatfits", "responsive"]),
    .init(id: "sheets", title: "Sheets, Alerts & Dialogs", category: "Overlays & Sheets", icon: "rectangle.bottomhalf.inset.filled", tint: .coral, keywords: ["sheet", "detent", "alert", "dialog", "popover", "modal"]),
  ]
  nonisolated static func filterCatalog(_ rawQuery: String) -> (trimmed: String, items: [MobileCatalogEntry], categories: [String]) {
    let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines), matched = mobileCatalog.filter { $0.matches(q) }
    var cats: [String] = []; for item in matched where !cats.contains(item.category) { cats.append(item.category) }
    return (q, matched, cats)
  }
  nonisolated static func filterDesktopViews(_ rawQuery: String) -> [String] {
    let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    return (q.isEmpty || q == "all-views") ? desktopViews : desktopViews.filter { $0.localizedCaseInsensitiveContains(q) }
  }
  nonisolated static func searchStatus(for rawQuery: String) -> String {
    let res = filterCatalog(rawQuery)
    if res.trimmed.isEmpty { return "Query: empty · \(res.items.count) items (\(res.categories.count) cats)" }
    if res.items.isEmpty { return "Empty: \"\(res.trimmed)\" (0 matches)" }
    return "Query: \"\(res.trimmed)\" · \(res.items.count) items (\(res.categories.count) cat\(res.categories.count == 1 ? "" : "s"))"
  }
}

private enum ContentInteractionKind: Sendable {
  case narrowTruncation(initialNarrow: Bool), symbolsGridReflow(initialNarrow: Bool)
  case clearFilterEmpty(initialQuery: String), catalogSearch(initialQuery: String)
  case formControlsIcons(initialIcons: Bool), badgesIcons(initialIcons: Bool)

  var controlKind: String {
    switch self {
    case .narrowTruncation: "text"; case .symbolsGridReflow: "symbolsGrid"; case .clearFilterEmpty: "contentUnavailable"
    case .catalogSearch: "catalogSearch"; case .formControlsIcons: "labeledContent"; case .badgesIcons: "badge"
    }
  }
  var styleName: String {
    switch self {
    case .narrowTruncation(let n): n ? "narrowWidth.applied" : "narrowWidth"
    case .symbolsGridReflow(let n): n ? "narrowReflow.applied" : "narrowReflow"
    case .clearFilterEmpty: "clearFilter"; case .formControlsIcons, .badgesIcons: "inspector.icons"
    case .catalogSearch(let q): q.isEmpty ? "search.filtered" : (q == "picker" ? "search.empty" : "search.emptyPreview")
    }
  }
  var initialFlag: Bool {
    switch self { case .narrowTruncation(let n), .symbolsGridReflow(let n): n; case .formControlsIcons(let on), .badgesIcons(let on): on; default: false }
  }
  var initialText: String { switch self { case .clearFilterEmpty(let q), .catalogSearch(let q): q; default: "" } }
  var initialStatus: String {
    switch self {
    case .narrowTruncation(let n): return n ? "Width: 82pt (Narrow)" : "Width: 138pt (Wide)"
    case .symbolsGridReflow(let n): return n ? "Width: 72pt · 2 cols (2 rows)" : "Width: 136pt · 4 cols (1 row)"
    case .clearFilterEmpty(let q):
      let hits = ContentInteractionData.filterDesktopViews(q)
      return hits.isEmpty ? "Filter: \(q) (0 results)" : "Filter: \(q) (\(hits.count) views)"
    case .catalogSearch(let q): return ContentInteractionData.searchStatus(for: q)
    case .formControlsIcons(let on): return on ? "Icons: On · Label" : "Icons: Off · Plain Text"
    case .badgesIcons(let on): return on ? "Icons: On (3 pills)" : "Icons: Off (text only)"
    }
  }
}

// MARK: - Actor-Safe Host & Stateful Views

private struct ContentInteractionHostView: View {
  let kind: ContentInteractionKind; let status: Binding<String>?
  nonisolated init(kind: ContentInteractionKind, status: Binding<String>?) { self.kind = kind; self.status = status }
  var body: some View { ContentInteractionBodyView(kind: kind, status: status) }
}

private struct ContentInteractionBodyView: View {
  let kind: ContentInteractionKind; let status: Binding<String>?
  @State private var flag: Bool; @State private var text: String
  @FocusState private var searchFocused: Bool
  @Environment(\.isEnabled) private var isEnabled; @Environment(\.colorScheme) private var colorScheme

  init(kind: ContentInteractionKind, status: Binding<String>?) {
    self.kind = kind; self.status = status
    self._flag = State(initialValue: kind.initialFlag); self._text = State(initialValue: kind.initialText)
  }

  private var surface: Color { colorScheme == .dark ? Color(white: 0.15) : Color(red: 0.955, green: 0.96, blue: 0.98) }
  private var border: Color { colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10) }

  var body: some View {
    switch kind {
    case .narrowTruncation: narrowTruncationBody
    case .symbolsGridReflow: symbolsGridBody
    case .clearFilterEmpty: clearFilterBody
    case .catalogSearch: catalogSearchBody
    case .formControlsIcons: formControlsIconsBody
    case .badgesIcons: badgesIconsBody
    }
  }

  private var narrowTruncationBody: some View {
    let containerWidth: CGFloat = flag ? 82 : 138
    return VStack(spacing: 3) {
      widthToggleHeader(readout: "\(Int(containerWidth))pt") { narrow in
        flag = narrow; status?.wrappedValue = narrow ? "Width: 82pt (Narrow)" : "Width: 138pt (Wide)"
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: "Multiline wraps cleanly.").font(.system(size: 9.5)).lineSpacing(3).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        Text(verbatim: "Long single-line label demonstrates tail truncation.").font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 5).padding(.vertical, 3).frame(width: containerWidth, alignment: .leading)
      .background(surface, in: RoundedRectangle(cornerRadius: 6))
      .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) }
    }.frame(width: 140)
  }

  private var symbolsGridBody: some View {
    let gridWidth: CGFloat = flag ? 72 : 136
    return VStack(spacing: 3) {
      widthToggleHeader(readout: flag ? "2c" : "4c") { narrow in
        flag = narrow; status?.wrappedValue = narrow ? "Width: 72pt · 2 cols (2 rows)" : "Width: 136pt · 4 cols (1 row)"
      }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 30), spacing: 4)], spacing: 3) {
        ForEach(ContentInteractionData.desktopSymbols) { item in
          VStack(spacing: 1) {
            Image(systemName: item.id).resizable().aspectRatio(contentMode: .fit).foregroundStyle(item.tint.color).frame(width: 11, height: 11)
            Text(verbatim: item.label).font(.system(size: 7.5, weight: .medium)).lineLimit(1)
          }.frame(maxWidth: .infinity).frame(height: 23).background(item.tint.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
        }
      }.frame(width: gridWidth).padding(3).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) }
    }.frame(width: 142)
  }

  private var clearFilterBody: some View {
    let hits = ContentInteractionData.filterDesktopViews(text)
    return VStack(spacing: 4) {
      if hits.isEmpty {
        HStack(spacing: 4) {
          Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
          Text("No Results").font(.system(size: 10, weight: .semibold)).lineLimit(1)
        }
        Text(verbatim: "Filter: \"\(text)\"").font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        Button("Clear Filter") { guard isEnabled else { return }; text = "all-views"; status?.wrappedValue = "Filter: all-views (\(ContentInteractionData.desktopViews.count) views)" }
          .buttonStyle(.borderedProminent).controlSize(.mini)
      } else {
        HStack(spacing: 4) {
          Image(systemName: "checkmark.circle.fill").font(.system(size: 9.5)).foregroundStyle(Color.green)
          Text(verbatim: "all-views (\(hits.count))").font(.system(size: 9.5, weight: .semibold)).lineLimit(1); Spacer(minLength: 2)
          Button("↺") { guard isEnabled else { return }; text = "nonexistent-item"; status?.wrappedValue = "Filter: nonexistent-item (0 results)" }
            .buttonStyle(.bordered).controlSize(.mini).accessibilityLabel("Restore Empty Filter")
        }
        HStack(spacing: 3) {
          ForEach(hits.prefix(3), id: \.self) { name in
            Text(verbatim: name).font(.system(size: 8, weight: .semibold)).foregroundStyle(Color.blue).lineLimit(1)
              .padding(.horizontal, 5).padding(.vertical, 2).background(Color.blue.opacity(0.14), in: Capsule())
          }
        }
      }
    }.padding(6).frame(width: 140).background(surface, in: RoundedRectangle(cornerRadius: 8))
      .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(border, lineWidth: 1).allowsHitTesting(false) }
  }

  private var catalogSearchBody: some View {
    let textState = $text, enabled = isEnabled, out = status
    let queryBinding = Binding<String>(get: { textState.wrappedValue }, set: { next in
      guard enabled, next != textState.wrappedValue else { return }
      textState.wrappedValue = next; out?.wrappedValue = ContentInteractionData.searchStatus(for: next)
    })
    let res = ContentInteractionData.filterCatalog(text)
    let header: String = res.trimmed.isEmpty ? "Catalog · \(res.items.count)"
      : (res.categories.count == 1 ? "\(res.categories[0]) · \(res.items.count)" : "\(res.categories.count) cats · \(res.items.count)")
    return VStack(spacing: 3) {
      HStack(spacing: 4) {
        Image(systemName: "magnifyingglass").font(.system(size: 9.5)).foregroundStyle(.secondary)
        TextField("Search…", text: queryBinding, prompt: Text(verbatim: "Search…"))
          .textFieldStyle(.plain).font(.system(size: 10)).focused($searchFocused).submitLabel(.done)
          .onSubmit { guard isEnabled else { return }; status?.wrappedValue = ContentInteractionData.searchStatus(for: text) }
        if !text.isEmpty {
          Button { clearCatalogSearch() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 10)).foregroundStyle(.secondary) }
            .buttonStyle(.plain).accessibilityLabel("Clear Search")
        }
      }.padding(.horizontal, 6).padding(.vertical, 3).background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
      VStack(alignment: res.items.isEmpty ? .center : .leading, spacing: 2) {
        if res.items.isEmpty {
          HStack(spacing: 4) { Image(systemName: "magnifyingglass").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary); Text("No Results").font(.system(size: 9.5, weight: .semibold)).lineLimit(1) }
          Text(verbatim: "No results for \"\(res.trimmed)\"").font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
          Button("Clear") { clearCatalogSearch() }.buttonStyle(.bordered).controlSize(.mini)
        } else {
          Text(verbatim: header).font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
          ForEach(res.items.prefix(2)) { item in
            HStack(spacing: 4) {
              Image(systemName: item.icon).resizable().aspectRatio(contentMode: .fit).foregroundStyle(item.tint.color).frame(width: 10, height: 10)
              Text(verbatim: item.title).font(.system(size: 9, weight: .medium)).lineLimit(1).truncationMode(.tail); Spacer(minLength: 0)
            }
          }
        }
      }.padding(.horizontal, 6).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: res.items.isEmpty ? .center : .leading)
        .background(surface, in: RoundedRectangle(cornerRadius: 7))
    }.frame(width: 140)
  }

  private var formControlsIconsBody: some View {
    VStack(spacing: 5) {
      inspectorIconsRow(onText: "Icons: On · Label", offText: "Icons: Off · Plain Text"); Divider()
      LabeledContent { pillView("Swift 6", nil, .blue, compact: true).layoutPriority(1) } label: {
        if flag { Label("Concurrency", systemImage: "checkmark.shield.fill").labelStyle(.titleAndIcon).font(.system(size: 8.5, weight: .medium)).lineLimit(1) }
        else { Text("Concurrency").font(.system(size: 8.5, weight: .medium)).lineLimit(1) }
      }
    }.padding(.horizontal, 4).padding(.vertical, 5).frame(width: 148).background(surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
  }

  private var badgesIconsBody: some View {
    VStack(spacing: 4) {
      inspectorIconsRow(onText: "Icons: On (3 pills)", offText: "Icons: Off (text only)")
      HStack(spacing: 5) { pillView("Verified", flag ? "checkmark.seal.fill" : nil, .green); pillView("Beta", flag ? "sparkles" : nil, .blue) }
      pillView("3 Warnings", flag ? "exclamationmark.triangle.fill" : nil, .orange)
    }.padding(.horizontal, 6).padding(.vertical, 5).frame(width: 142).background(surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
  }

  private func clearCatalogSearch() { guard isEnabled else { return }; text = ""; status?.wrappedValue = ContentInteractionData.searchStatus(for: "") }

  private func widthToggleHeader(readout: String, onSelect: @escaping (Bool) -> Void) -> some View {
    HStack(spacing: 4) {
      activeButton("Wide", selected: !flag) { guard isEnabled else { return }; onSelect(false) }
      activeButton("Narrow", selected: flag) { guard isEnabled else { return }; onSelect(true) }
      Spacer(minLength: 2)
      Text(verbatim: readout).font(.system(size: 9, weight: .medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
    }.controlSize(.mini)
  }

  private func inspectorIconsRow(onText: String, offText: String) -> some View {
    let flagState = $flag, enabled = isEnabled, out = status
    let binding = Binding<Bool>(get: { flagState.wrappedValue }, set: { next in
      guard enabled, next != flagState.wrappedValue else { return }
      flagState.wrappedValue = next; out?.wrappedValue = next ? onText : offText
    })
    return HStack(spacing: 6) {
      Text("Icons").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).lineLimit(1); Spacer(minLength: 2)
      Toggle("Icons", isOn: binding).toggleStyle(.switch).labelsHidden().controlSize(.mini).fixedSize()
    }
  }

  private func pillView(_ title: String, _ icon: String?, _ tint: Color, compact: Bool = false) -> some View {
    HStack(spacing: 3) {
      if let icon { Image(systemName: icon).font(.system(size: 8.5, weight: .semibold)) }
      Text(verbatim: title).font(.system(size: compact ? 8 : 8.5, weight: .semibold)).lineLimit(1)
    }.foregroundStyle(tint).padding(.horizontal, compact ? 5 : 6).padding(.vertical, 2.5).background(tint.opacity(0.14), in: Capsule())
  }

  @ViewBuilder private func activeButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    if selected { Button(title, action: action).buttonStyle(.borderedProminent) } else { Button(title, action: action).buttonStyle(.bordered) }
  }
}
