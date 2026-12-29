import Foundation
import SwiftUI

/// Content group: genuine SwiftUI Text, Label, LabeledContent, SF Symbols, badges, and status
/// specimens for Desktop and Mobile, grounded in DesktopUIGallery and MobileUIGallery.
enum GalleryContentGroup: GalleryGroup {
  static let groupID = "content"

  static let templates: [GalleryPageTemplate] = [
    .init(slug: "desktop-content-text", title: "Desktop Text & Labels",
          platform: .desktop, category: .content, specimens: makeDesktopText()),
    .init(slug: "desktop-content-symbols", title: "Desktop Symbols & States",
          platform: .desktop, category: .content, specimens: makeDesktopSymbols()),
    .init(slug: "mobile-content", title: "Mobile Content & Badges",
          platform: .mobile, category: .content, specimens: makeMobile()),
  ] + interactionTemplates

  // MARK: - Page Data

  private static func makeDesktopText() -> [GallerySpecimen] {
    let typo = ["desktop/text-labels/typography/default"]
    let head: [SpecRow] = [
      .init("text.largeTitle", "largeTitle", "Title 28", "Desktop 28pt bold large title", .scale("Title 28", 28, true), plans: typo),
      .init("text.title2", "title2", "Title 20", "Desktop 20pt semibold title2", .scale("Title 20", 20, false), plans: typo),
      .init("text.hierarchy", "primarySecondary", "Hierarchy", "Desktop headline over secondary caption", .hierarchy("Headline · 15pt", "Caption · Secondary", nil), plans: typo),
      .init("text.multilingual", "multilingual", "Unicode", "Desktop 14pt CJK and emoji body", .multilingual("Hello 世界 · 日本語 🌍"), plans: typo),
      .init("text.richRuns", "concatenated", "Rich Runs", "Concatenated bold, italic, and blue Text runs", .richRuns, plans: typo),
      .init("text.underline", "underline", "Underline", "Desktop 14pt underlined text", .underline("Underlined Text"), plans: typo),
      .init("text.kerning", "kerning", "Kerning", "Tracked uppercase heading with 2pt kerning", .kerning("TRACKED", 2.0), plans: typo),
      .init("text.multiline", "lineSpacing", "Multiline", "Wrapped 13pt multiline body with 5pt lineSpacing", .multiline("Multiline text wraps cleanly with spacing.", 5), plans: typo),
      .init("text.truncation", "tail", "Truncation", "Single-line 13pt label with tail truncation", .truncation("Long single-line label demonstrates tail truncation."), plans: typo),
      .init("text.layoutPriority", "highPriority", "Priority", "HStack where layoutPriority(1) keeps Ready intact", .layoutPriority("Workspace/Components/Detail", "Ready", .green)),
      .init("text.attributedLink", "inlineLink", "Inline Link", "Text(AttributedString) link with OpenURLAction", .attributedLink("Visit ", "Swift.org", "https://www.swift.org", " docs"), status: "Link: https://www.swift.org", plans: ["desktop/rich-text-links/attributed-text/default", "desktop/rich-text-links/inline-link/intercept-open-url"]),
    ]
    let labels = labelRows(.desktop, [
      (.titleAndIcon, "Title & Icon", "star.fill", .primary, typo),
      (.iconOnly, "Icon Only", "bell.fill", .primary, typo),
      (.titleOnly, "Title Only", "gearshape", .primary, typo),
    ])
    let tail: [SpecRow] = [
      .init("labeledContent.pair", "pair", "Target", "Desktop LabeledContent key-value pair", .labeledPair("Target", "macOS", false), plans: typo),
      .init("labeledContent.custom", "status", "Status", "Desktop LabeledContent with green status value", .labeledStyled("Status", "Ready", .green), plans: typo),
    ]
    return (head + labels + tail).map { $0.build(for: .desktop) }
  }

  private static func makeDesktopSymbols() -> [GallerySpecimen] {
    let sym = ["desktop/images-symbols/symbols-and-sizes/default"]
    let sizes = [16, 24, 36, 48].map { pt in
      SpecRow("symbol.size\(pt)", "\(pt)pt", "\(pt)pt", "Aspect-fit macwindow SF Symbol at \(pt)pt", .sizeBadge("macwindow", CGFloat(pt)), plans: sym)
    }
    let rows: [SpecRow] = [
      .init("symbol.tile", "blueTile", "House", "Tinted blue SF Symbol tile with medium label", .symbolTile("house.fill", "House", .blue, false), plans: sym),
    ] + sizes + [
      .init("symbol.hierarchical", "hierarchical", "Effects", "Purple SF Symbol with hierarchical rendering", .symbolTile("sparkles", "Effects", .purple, true)),
      .init("symbol.disabled", "disabled", "Alerts", "Disabled desktop SF Symbol and label", .label("Alerts", "bell.fill", .titleAndIcon, .orange, false), enabled: false),
      .init("row.resting", "resting", "Button", "Resting sidebar icon badge row (tap toggles)", .sidebarRow("capsule", "Button", .blue, false), status: "State: Resting", plans: ["desktop/helper/sidebar-row/row/resting"]),
      .init("row.selected", "selected", "Button", "Selected sidebar icon badge row (tap toggles)", .sidebarRow("capsule", "Button", .blue, true), status: "State: Selected", plans: ["desktop/helper/sidebar-row/row/selected"]),
      .init("row.disabled", "disabled", "Button", "Disabled sidebar icon badge row", .sidebarRow("capsule", "Button", .blue, false), enabled: false),
    ]
    return rows.map { $0.build(for: .desktop) }
  }

  private static func makeMobile() -> [GallerySpecimen] {
    let badges = ["mobile/catalog/badges/stage/default"], forms = ["mobile/catalog/form-controls/stage/default"]
    let top: [SpecRow] = [
      .init("badge.textOnly", "textOnly", "Blue", "Mobile text-only capsule pill badge", .pill("Blue", nil, .blue, false, false), plans: ["mobile/shared/pill-badge/pill/text-only"]),
      .init("badge.verified", "verified", "Verified", "Mobile green verified pill badge with SF Symbol", .pill("Verified", "checkmark.seal.fill", .green, false, false), plans: ["mobile/shared/pill-badge/pill/with-icon", "mobile/catalog/badges/stage/default"]),
      .init("badge.warning", "warning", "3 Warnings", "Mobile orange warning pill badge with count", .pill("3 Warnings", "exclamationmark.triangle.fill", .orange, false, false), plans: badges),
      .init("badge.disabled", "disabled", "Disabled", "Disabled mobile capsule pill badge", .pill("Disabled", "checkmark.seal.fill", .secondary, false, false), enabled: false),
      .init("badge.selected", "selected", "Beta", "Selected interactive mobile pill badge (tap toggles)", .pill("Beta", "sparkles", .blue, true, true), status: "State: Selected"),
      .init("iconBadge.symbol", "sfSymbol", "Icon Badge", "Mobile gradient rounded SF Symbol icon badge", .iconBadge("capsule.inset.filled", .blue, 30), plans: ["mobile/shared/icon-badge/icon/sf-symbol"]),
      .init("iconBadge.disabled", "disabled", "Icon Badge", "Disabled mobile rounded icon badge", .iconBadge("slider.horizontal.3", .blue, 30), enabled: false),
    ]
    let labels = labelRows(.mobile, [
      (.titleAndIcon, "Concurrency", "checkmark.shield.fill", .blue, forms),
      (.iconOnly, "Alerts", "bell.badge.fill", .orange, []),
      (.titleOnly, "Concurrency", "checkmark.shield.fill", .primary, []),
    ])
    let bottom: [SpecRow] = [
      .init("labeledContent.value", "pair", "Min OS", "Mobile LabeledContent text row", .labeledPair("Min OS", "iOS 18", true), plans: forms),
      .init("labeledContent.badge", "pillValue", "Mode", "Mobile LabeledContent with capsule badge value", .labeledBadge("Mode", "Swift 6", .blue), plans: forms),
      .init("status.hierarchy", "hierarchy", "Hierarchy", "Mobile headline, secondary, and tertiary status", .hierarchy("Headline", "Supporting status", "120.0 Hz · 99.4%"), plans: ["mobile/theme/sections/default"]),
      .init("status.emptyCard", "card", "Empty State", "Mobile elevated empty-state description card", .emptyCard("tray", "Empty State", "Zero results."), plans: badges),
      .init("status.completed", "strikethrough", "Completed", "Interactive completed row with strikethrough", .completedStatus("Release checklist verified", "Done", true), status: "Status: Done"),
    ]
    return (top + labels + bottom).map { $0.build(for: .mobile) }
  }

  private static func labelRows(
    _ platform: GalleryPlatform,
    _ items: [(ContentLabelMode, String, String, ContentColor, [String])]
  ) -> [SpecRow] {
    items.map { mode, title, icon, color, plans in
      SpecRow("label.\(mode.rawValue)", mode.rawValue, title,
              "\(platform.title) Label with \(mode.rawValue) style",
              .label(title, icon, mode, color, platform == .mobile), plans: plans)
    }
  }
}

// MARK: - Composable Models

private struct SpecRow: Sendable {
  let suffix: String, state: String, title: String, summary: String
  let kind: ContentKind, enabled: Bool, status: String?, plans: [String]

  init(
    _ suffix: String, _ state: String, _ title: String, _ summary: String, _ kind: ContentKind,
    enabled: Bool = true, status: String? = nil, plans: [String] = []
  ) {
    self.suffix = suffix; self.state = state; self.title = title; self.summary = summary
    self.kind = kind; self.enabled = enabled; self.status = status; self.plans = plans
  }

  func build(for platform: GalleryPlatform) -> GallerySpecimen {
    let viewKind = kind, meta = kind.meta
    let custom = GalleryCustomControlSpec(
      controlKind: meta.kind, styleName: state, initialValueDescription: status
    ) { binding in AnyView(ContentSpecimenView(kind: viewKind, status: binding)) }
    return GallerySpecimen(
      id: "\(platform.rawValue).content.\(suffix)", platform: platform, category: .content,
      variant: meta.variant, state: state, title: title, summary: summary,
      isEnabled: enabled, planIDs: plans, control: .custom(custom)
    )
  }
}

private enum ContentColor: Sendable {
  case primary, secondary, blue, green, orange, purple
  var color: Color {
    switch self {
    case .primary: .primary
    case .secondary: .secondary
    case .blue: .blue
    case .green: .green
    case .orange: .orange
    case .purple: .purple
    }
  }
}

private enum ContentLabelMode: String, Sendable { case titleAndIcon, iconOnly, titleOnly }

private enum ContentKind: Sendable {
  case scale(String, CGFloat, Bool), hierarchy(String, String, String?), multilingual(String), richRuns
  case underline(String), kerning(String, CGFloat), multiline(String, CGFloat), truncation(String)
  case layoutPriority(String, String, ContentColor), attributedLink(String, String, String, String)
  case completedStatus(String, String, Bool)
  case label(String, String, ContentLabelMode, ContentColor, Bool)
  case labeledPair(String, String, Bool), labeledStyled(String, String, ContentColor)
  case labeledBadge(String, String, ContentColor), symbolTile(String, String, ContentColor, Bool)
  case sizeBadge(String, CGFloat), sidebarRow(String, String, ContentColor, Bool)
  case iconBadge(String, ContentColor, CGFloat)
  case pill(String, String?, ContentColor, Bool, Bool), emptyCard(String, String, String)

  var meta: (kind: String, variant: String) {
    switch self {
    case .scale: ("text", "text.scale")
    case .hierarchy(_, _, let t): ("text", t == nil ? "text.hierarchy" : "status.typography")
    case .multilingual: ("text", "text.body")
    case .richRuns: ("text", "text.rich")
    case .underline, .kerning: ("text", "text.modifier")
    case .multiline: ("text", "text.wrap")
    case .truncation: ("text", "text.truncation")
    case .layoutPriority: ("text", "text.priority")
    case .attributedLink: ("text", "text.attributed")
    case .completedStatus: ("text", "status.row")
    case .label(_, _, let m, _, _): ("label", "label.\(m.rawValue)")
    case .labeledPair: ("labeledContent", "labeledContent.value")
    case .labeledStyled: ("labeledContent", "labeledContent.custom")
    case .labeledBadge: ("labeledContent", "labeledContent.badge")
    case .symbolTile(_, _, _, let h): ("symbol", h ? "symbol.rendering" : "symbol.tinted")
    case .sizeBadge: ("symbol", "symbol.size")
    case .sidebarRow: ("symbol", "sidebarRow")
    case .iconBadge: ("symbol", "iconBadge")
    case .pill: ("badge", "badge.pill")
    case .emptyCard: ("badge", "status.empty")
    }
  }

  var initialFlag: Bool {
    switch self {
    case .completedStatus(_, _, let v), .sidebarRow(_, _, _, let v), .pill(_, _, _, _, let v): v
    default: false
    }
  }
}

// MARK: - Specimen View

private struct ContentSpecimenView: View {
  let kind: ContentKind
  let status: Binding<String>?
  @State private var flag: Bool
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.colorScheme) private var colorScheme

  nonisolated init(kind: ContentKind, status: Binding<String>?) {
    self.kind = kind; self.status = status
    self._flag = State(initialValue: kind.initialFlag)
  }

  var body: some View {
    switch kind {
    case .scale(let text, let size, let bold):
      Text(verbatim: text).font(.system(size: size, weight: bold ? .bold : .semibold)).lineLimit(1)
    case .hierarchy(let primary, let secondary, let tertiary):
      VStack(alignment: .leading, spacing: tertiary == nil ? 4 : 2) {
        Text(verbatim: primary).font(tertiary == nil ? .system(size: 15, weight: .semibold) : .headline)
        Text(verbatim: secondary).font(tertiary == nil ? .system(size: 12) : .caption).foregroundStyle(.secondary)
        if let tertiary { Text(verbatim: tertiary).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary) }
      }.frame(maxWidth: 136, alignment: .leading)
    case .multilingual(let text):
      Text(verbatim: text).font(.system(size: 14)).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: 136)
    case .richRuns:
      ((Text("Bold").bold() + Text(" ")) + (Text("Italic").italic() + Text(" "))
        + Text("Blue").foregroundColor(.blue)).font(.system(size: 14))
    case .underline(let text):
      Text(verbatim: text).font(.system(size: 14)).underline()
    case .kerning(let text, let amount):
      Text(verbatim: text).font(.system(size: 12, weight: .semibold)).kerning(amount).foregroundStyle(.secondary)
    case .multiline(let text, let spacing):
      Text(verbatim: text).font(.system(size: 13)).lineSpacing(spacing).lineLimit(3).frame(maxWidth: 132, alignment: .leading)
    case .truncation(let text):
      Text(verbatim: text).font(.system(size: 13)).lineLimit(1).truncationMode(.tail).frame(maxWidth: 132, alignment: .leading)
    case .layoutPriority(let leading, let trailing, let color):
      HStack(spacing: 6) {
        Text(verbatim: leading).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        Text(verbatim: trailing).font(.system(size: 12, weight: .bold)).foregroundStyle(color.color).layoutPriority(1)
      }.frame(maxWidth: 136)
    case .attributedLink(let pre, let link, let urlStr, let suf):
      Text(Self.attributed(pre, link, urlStr, suf)).font(.system(size: 13)).lineLimit(2)
        .multilineTextAlignment(.center).frame(maxWidth: 136)
        .environment(\.openURL, OpenURLAction { url in
          status?.wrappedValue = "Opened: \(url.absoluteString)"; return .handled
        })
    case .completedStatus(let title, let tag, _):
      completedRow(title: title, tag: tag)
    default: componentBody
    }
  }

  @ViewBuilder private var componentBody: some View {
    switch kind {
    case .label(let title, let icon, let mode, let color, let mobile):
      styledLabel(Label(title, systemImage: icon), mode: mode)
        .font(mobile ? (mode == .iconOnly ? .title3 : .subheadline) : .system(size: 13, weight: .medium))
        .foregroundStyle(isEnabled ? color.color : Color.secondary).opacity(isEnabled ? 1 : 0.48)
    case .labeledPair(let key, let value, let mobile):
      LabeledContent(key, value: value).font(mobile ? .subheadline : .system(size: 12)).frame(maxWidth: 132)
    case .labeledStyled(let key, let value, let color):
      LabeledContent(key) { Text(verbatim: value).font(.system(size: 12, weight: .semibold)).foregroundStyle(color.color) }
        .font(.system(size: 12)).frame(maxWidth: 132)
    case .labeledBadge(let key, let badge, let color):
      LabeledContent { pillView(badge, nil, color.color, false, true) } label: { Text(verbatim: key).font(.subheadline) }
        .frame(maxWidth: 132)
    case .symbolTile(let name, let label, let color, let hierarchical):
      let icon = Image(systemName: name).resizable().aspectRatio(contentMode: .fit)
      VStack(spacing: 6) {
        Group { if hierarchical { icon.symbolRenderingMode(.hierarchical) } else { icon } }
          .foregroundStyle(color.color).frame(width: hierarchical ? 28 : 24, height: hierarchical ? 28 : 24)
        Text(verbatim: label).font(.system(size: 12, weight: .medium))
      }
      .padding(.horizontal, hierarchical ? 0 : 16).padding(.vertical, hierarchical ? 0 : 10)
      .background(hierarchical ? Color.clear : color.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    case .sizeBadge(let name, let size):
      VStack(spacing: 4) {
        ZStack {
          RoundedRectangle(cornerRadius: 10).fill(Color.blue.opacity(0.10)).frame(width: 56, height: 56)
          Image(systemName: name).resizable().aspectRatio(contentMode: .fit).foregroundStyle(Color.blue).frame(width: size, height: size)
        }
        Text(verbatim: "\(Int(size))pt").font(.system(size: 11)).foregroundStyle(.secondary)
      }
    case .sidebarRow(let name, let title, let color, _):
      sidebarRow(name: name, title: title, color: color.color)
    case .iconBadge(let name, let color, let size):
      Image(systemName: name).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
        .frame(width: size, height: size)
        .background((isEnabled ? color.color : Color.gray).gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
        .opacity(isEnabled ? 1 : 0.55)
    case .pill(let title, let icon, let color, let selectable, _):
      let pill = pillView(title, icon, color.color, selectable && flag, isEnabled)
      if selectable {
        Button { flag.toggle(); status?.wrappedValue = flag ? "State: Selected" : "State: Resting" } label: { pill }.buttonStyle(.plain)
      } else { pill }
    case .emptyCard(let icon, let title, let subtitle):
      let bg = colorScheme == .dark ? Color(white: 0.16) : Color(red: 0.965, green: 0.967, blue: 0.98)
      HStack(spacing: 8) {
        Image(systemName: icon).font(.body).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: title).font(.caption.weight(.semibold)).lineLimit(1)
          Text(verbatim: subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
      }.padding(8).frame(maxWidth: 136, alignment: .leading).background(bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    default: EmptyView()
    }
  }

  @ViewBuilder private func styledLabel<V: View>(_ label: V, mode: ContentLabelMode) -> some View {
    switch mode {
    case .titleAndIcon: label.labelStyle(.titleAndIcon)
    case .iconOnly: label.labelStyle(.iconOnly)
    case .titleOnly: label.labelStyle(.titleOnly)
    }
  }

  private func completedRow(title: String, tag: String) -> some View {
    Button { flag.toggle(); status?.wrappedValue = flag ? "Status: \(tag)" : "Status: Active" } label: {
      HStack(spacing: 5) {
        Image(systemName: flag ? "checkmark.circle.fill" : "circle").font(.subheadline).foregroundStyle(flag ? Color.green : Color.secondary)
        Text(verbatim: title).font(.caption.weight(.medium)).strikethrough(flag, color: .secondary)
          .foregroundStyle(flag ? Color.secondary : Color.primary).lineLimit(1).truncationMode(.tail)
        Text(verbatim: flag ? tag : "Open").font(.caption2.weight(.semibold)).foregroundStyle(flag ? Color.green : Color.blue).layoutPriority(1)
      }.frame(maxWidth: 136)
    }.buttonStyle(.plain)
  }

  private func sidebarRow(name: String, title: String, color: Color) -> some View {
    let active = flag && isEnabled
    return Button { guard isEnabled else { return }; let next = !flag; flag = next; status?.wrappedValue = next ? "State: Selected" : "State: Resting" } label: {
      HStack(spacing: 8) {
        ZStack {
          RoundedRectangle(cornerRadius: 6).fill((isEnabled ? color : Color.gray).opacity(active ? 0.24 : 0.16)).frame(width: 24, height: 24)
          Image(systemName: name).resizable().aspectRatio(contentMode: .fit).foregroundStyle(isEnabled ? color : Color.secondary).frame(width: 14, height: 14)
        }
        Text(verbatim: title).font(.system(size: 13, weight: active ? .semibold : .medium))
          .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
      }.padding(.horizontal, 10).padding(.vertical, 6)
        .background(active ? Color.accentColor.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1) }
    }.buttonStyle(.plain).opacity(isEnabled ? 1 : 0.48)
  }

  private func pillView(_ title: String, _ icon: String?, _ tint: Color, _ selected: Bool, _ enabled: Bool) -> some View {
    let fg: Color = !enabled ? .secondary : (selected ? .white : tint)
    let bg: Color = !enabled ? Color.gray.opacity(0.14) : (selected ? tint : tint.opacity(0.14))
    return HStack(spacing: 4) {
      if let icon { Image(systemName: icon).font(.caption2.weight(.semibold)) }
      Text(verbatim: title).font(.caption.weight(.semibold)).lineLimit(1)
    }.foregroundStyle(fg).padding(.horizontal, 9).padding(.vertical, 4).background(bg, in: Capsule()).opacity(enabled ? 1 : 0.55)
  }

  private static func attributed(_ pre: String, _ link: String, _ urlStr: String, _ suf: String) -> AttributedString {
    var out = AttributedString(pre); var l = AttributedString(link); l.link = URL(string: urlStr)
    out.append(l); out.append(AttributedString(suf)); return out
  }
}
