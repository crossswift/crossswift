// Appearance-driven iOS 27 insetGrouped List, Section, and NavigationLink chrome.

private enum ListStyleKindKey: EnvironmentKey {
  static let defaultValue: ListStyle.Kind = .automatic
}

private enum InIOS27InsetGroupedListKey: EnvironmentKey {
  static let defaultValue = false
}

final class _MobileListChromeCollector {
  var hasInsetGroupedBackdrop = false
}

private enum MobileListChromeCollectorKey: EnvironmentKey {
  static let defaultValue: _MobileListChromeCollector? = nil
}

extension EnvironmentValues {
  var listStyleKind: ListStyle.Kind {
    get { self[ListStyleKindKey.self] }
    set { self[ListStyleKindKey.self] = newValue }
  }

  var inIOS27InsetGroupedList: Bool {
    get { self[InIOS27InsetGroupedListKey.self] }
    set { self[InIOS27InsetGroupedListKey.self] = newValue }
  }

  /// True only when `.iOS27` composed appearance is explicitly configured and
  /// `.listStyle(.insetGrouped)` is active, keeping macOS 27, unconfigured
  /// defaults, Harmony/Android native takeover, and other list styles intact.
  var usesIOS27InsetGroupedList: Bool {
    usesConfiguredIOS27Appearance && !usesNativeDefaultButton && listStyleKind == .insetGrouped
  }

  var _mobileListChromeCollector: _MobileListChromeCollector? {
    get { self[MobileListChromeCollectorKey.self] }
    set { self[MobileListChromeCollectorKey.self] = newValue }
  }

  func resolveIOS27GroupedBackdrop() -> Color {
    if scrollContentBackgroundHidden {
      return .clear
    }
    _mobileListChromeCollector?.hasInsetGroupedBackdrop = true
    return MobileListPalette.groupedBackground
  }

  func resolveIOS27InsetGroupedBackdrop() -> Color {
    resolveIOS27GroupedBackdrop()
  }
}

enum MobileListMetrics {
  static let horizontalInset: CGFloat = 16
  static let listContentInsets = EdgeInsets(
    top: 12,
    leading: Double(horizontalInset),
    bottom: 20,
    trailing: Double(horizontalInset)
  )
  static let defaultSectionSpacing: Double = 24
  static let cardCornerRadius: CGFloat = 26
  static let sectionHeaderSpacing: Double = 8
  static let sectionHeaderTopPadding: CGFloat = 8
  static let sectionHeaderHorizontalInset: CGFloat = 16
  static let sectionFooterHorizontalInset: CGFloat = 16
  static let sectionHeaderFont: Font = .system(size: 13, weight: .semibold)
  static let sectionFooterFont: Font = .system(size: 12, weight: .regular)
  static let rowVerticalInset: Double = 16
  static let rowHorizontalInset: Double = 16
  static let rowInsets = EdgeInsets(
    top: rowVerticalInset,
    leading: rowHorizontalInset,
    bottom: rowVerticalInset,
    trailing: rowHorizontalInset
  )
  static let rowMinHeight: Double = 52
  static let separatorHeight: Double = 1
  static let separatorInsets = EdgeInsets(
    top: 0,
    leading: rowHorizontalInset,
    bottom: 0,
    trailing: rowHorizontalInset
  )
  static let disclosureSpacing: Double = 10
  static let chevronFontSize: CGFloat = 13
  static let chevronWidth: CGFloat = 10
  static let chevronHeight: CGFloat = 14
}

enum MobileListPalette {
  private static func dynamicHex(
    light: UInt32,
    dark: UInt32,
    lightOpacity: Double = 1.0,
    darkOpacity: Double = 1.0
  ) -> Color {
    Color { scheme in
      let isDark = scheme == .dark
      let hex: UInt32 = isDark ? dark : light
      let r = Double((hex >> 16) & 0xFF) / 255.0
      let g = Double((hex >> 8) & 0xFF) / 255.0
      let b = Double(hex & 0xFF) / 255.0
      let a = isDark ? darkOpacity : lightOpacity
      return (r: r, g: g, b: b, a: a)
    }
  }

  /// iOS systemGroupedBackground (`#F2F2F7` light, `#000000` dark).
  static let groupedBackground = dynamicHex(light: 0xF2F2F7, dark: 0x000000)

  /// iOS secondarySystemGroupedBackground (`#FFFFFF` light, `#1C1C1E` dark).
  static let cardBackground = dynamicHex(light: 0xFFFFFF, dark: 0x1C1C1E)

  /// Inset hairline divider between rows inside a grouped section card.
  static let separator = dynamicHex(
    light: 0x3C3C43,
    dark: 0x545458,
    lightOpacity: 0.18,
    darkOpacity: 0.52
  )

  /// iOS secondaryLabel for insetGrouped section headers and footers.
  static let sectionHeaderForeground = dynamicHex(
    light: 0x3C3C43,
    dark: 0xEBEBF5,
    lightOpacity: 0.60,
    darkOpacity: 0.60
  )

  static let sectionFooterForeground = sectionHeaderForeground

  /// iOS tertiaryLabel gray for trailing disclosure chevrons.
  static let chevronForeground = dynamicHex(
    light: 0x3C3C43,
    dark: 0xEBEBF5,
    lightOpacity: 0.34,
    darkOpacity: 0.36
  )
}

struct IOS27InsetGroupedSectionRows<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content

  var body: Never { fatalError("IOS27InsetGroupedSectionRows is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
    let savedLazyKey = EnvironmentValues.current.lazyStackKey
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    defer {
      EnvironmentValues.current.lazyContainerContext = savedLazyCtx
      EnvironmentValues.current.lazyStackKey = savedLazyKey
    }

    let raw = flattenChildren(_render(content, path: path))
    guard !raw.isEmpty else { return Element(kind: .empty) }

    var interspersed: [Element] = []
    interspersed.reserveCapacity(raw.count * 2 - 1)

    for (idx, item) in raw.enumerated() {
      if idx > 0 {
        interspersed.append(
          MobileListAppearance.makeHairlineDivider(
            insets: MobileListMetrics.separatorInsets,
            height: MobileListMetrics.separatorHeight
          )
        )
      }

      var padProps = NodeProps()
      padProps.padding = MobileListMetrics.rowInsets
      padProps.fillWidth = true
      let paddedRow = Element(kind: .padding, props: padProps, children: [item])

      var rowFrameProps = NodeProps()
      rowFrameProps.fillWidth = true
      rowFrameProps.minHeight = MobileListMetrics.rowMinHeight
      rowFrameProps.alignment = .leading
      var itemSemantic = SemanticControl(kind: "listItem")
      itemSemantic.usesComposedContent = true
      rowFrameProps.semanticControl = itemSemantic
      interspersed.append(Element(kind: .frame, props: rowFrameProps, children: [paddedRow]))
    }

    var vp = NodeProps()
    vp.spacing = 0
    vp.horizontalAlignment = .leading
    vp.fillWidth = true
    return Element(kind: .container(.vertical), props: vp, children: interspersed)
  }
}

struct IOS27InsetGroupedSectionView<Header: View, Content: View, Footer: View>: View {
  let header: Header
  let content: Content
  let footer: Footer

  var body: some View {
    let cardShape = RoundedRectangle(
      cornerRadius: MobileListMetrics.cardCornerRadius,
      style: .continuous
    )
    VStack(alignment: .leading, spacing: MobileListMetrics.sectionHeaderSpacing) {
      if Header.self != EmptyView.self {
        header
          .font(MobileListMetrics.sectionHeaderFont)
          .foregroundStyle(MobileListPalette.sectionHeaderForeground)
          .padding(.horizontal, MobileListMetrics.sectionHeaderHorizontalInset)
          .padding(.top, MobileListMetrics.sectionHeaderTopPadding)
          ._applyMinListHeaderHeight(EnvironmentValues.current.defaultMinListHeaderHeight)
      }
      IOS27InsetGroupedSectionRows(content: content)
        .background(MobileListPalette.cardBackground, in: cardShape)
        .clipShape(cardShape)
      if Footer.self != EmptyView.self {
        footer
          .font(MobileListMetrics.sectionFooterFont)
          .foregroundStyle(MobileListPalette.sectionFooterForeground)
          .padding(.horizontal, MobileListMetrics.sectionFooterHorizontalInset)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct IOS27InsetGroupedNavigationLinkRow<Label: View>: View {
  let label: Label

  var body: some View {
    HStack(spacing: MobileListMetrics.disclosureSpacing) {
      label
        .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right")
        .font(.system(size: MobileListMetrics.chevronFontSize, weight: .semibold))
        .foregroundStyle(MobileListPalette.chevronForeground)
        .frame(width: MobileListMetrics.chevronWidth, height: MobileListMetrics.chevronHeight)
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
  }
}

enum MobileListAppearance {
  static func makeHairlineDivider(insets: EdgeInsets, height: Double) -> Element {
    var sepProps = NodeProps()
    sepProps.background = MobileListPalette.separator
    sepProps.frameHeight = height
    sepProps.fillWidth = true
    sepProps.hitTesting = false
    var dividerSemantic = SemanticControl(kind: "divider")
    dividerSemantic.usesComposedContent = true
    sepProps.semanticControl = dividerSemantic
    let sepLine = Element(kind: .shape, props: sepProps)

    var sepWrap = NodeProps()
    sepWrap.padding = insets
    sepWrap.fillWidth = true
    sepWrap.hitTesting = false
    return Element(kind: .padding, props: sepWrap, children: [sepLine])
  }

  private static func isSearchControl(_ element: Element) -> Bool {
    if element.props.semanticControl?.kind == "searchField" {
      return true
    }
    return element.children.count == 1 && isSearchControl(element.children[0])
  }

  /// True when `element` represents a primary scrolling page (optionally topped
  /// by a `.searchable` drawer) whose root content is a vertical `List`.
  static func isPrimaryInsetGroupedPage(_ element: Element) -> Bool {
    switch element.kind {
    case .scroll:
      return element.props.scrollAxes.contains(.vertical)
    case .container(.vertical) where element.children.count == 2:
      return isSearchControl(element.children[0]) && isPrimaryInsetGroupedPage(element.children[1])
    case .frame, .padding, .fragment, .container(.vertical):
      return element.children.count == 1 && isPrimaryInsetGroupedPage(element.children[0])
    case .layer, .presentation:
      return !element.children.isEmpty && isPrimaryInsetGroupedPage(element.children[0])
    default:
      return false
    }
  }

  static func applyingPageBackdrop(to element: Element) -> Element {
    var backdropProps = NodeProps()
    backdropProps.fillWidth = true
    backdropProps.fillHeight = true
    backdropProps.alignment = .topLeading
    backdropProps.background = MobileListPalette.groupedBackground
    return Element(kind: .frame, props: backdropProps, children: [element])
  }
}
