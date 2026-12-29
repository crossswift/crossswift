// Appearance-driven iOS 27 capsule segmented picker metrics, palette, layout,
// and interactive segmented control view.

extension EnvironmentValues {
  /// Returns `true` when `.pickerStyle(.segmented)` should render the composed
  /// iOS 27 capsule segmented control rather than macOS 27 desktop segments or
  /// the legacy unconfigured segmented fallback.
  var usesIOS27SegmentedPicker: Bool {
    usesConfiguredIOS27Appearance
  }
}

struct IOS27SegmentedPickerMetrics {
  let trackHeight: CGFloat
  let trackPadding: CGFloat
  let fontSize: CGFloat
  let selectedFontWeight: Font.Weight
  let unselectedFontWeight: Font.Weight
  let segmentHorizontalPadding: CGFloat
  let minimumSegmentWidth: CGFloat
  let dividerWidth: CGFloat
  let dividerHeight: CGFloat

  var trackCornerRadius: CGFloat { trackHeight / 2 }
  var thumbHeight: CGFloat { max(0, trackHeight - trackPadding * 2) }
  var thumbCornerRadius: CGFloat { thumbHeight / 2 }

  init(_ controlSize: ControlSize) {
    switch controlSize {
    case .mini:
      trackHeight = 22
      trackPadding = 2
      fontSize = 11
      selectedFontWeight = .semibold
      unselectedFontWeight = .medium
      segmentHorizontalPadding = 6
      minimumSegmentWidth = 30
      dividerWidth = 1
      dividerHeight = 10
    case .small:
      trackHeight = 28
      trackPadding = 2
      fontSize = 12
      selectedFontWeight = .semibold
      unselectedFontWeight = .medium
      segmentHorizontalPadding = 8
      minimumSegmentWidth = 36
      dividerWidth = 1
      dividerHeight = 12
    case .regular:
      trackHeight = 32
      trackPadding = 2
      fontSize = 13
      selectedFontWeight = .semibold
      unselectedFontWeight = .medium
      segmentHorizontalPadding = 9
      minimumSegmentWidth = 42.5
      dividerWidth = 1
      dividerHeight = 14
    case .large:
      trackHeight = 38
      trackPadding = 3
      fontSize = 15
      selectedFontWeight = .semibold
      unselectedFontWeight = .medium
      segmentHorizontalPadding = 12
      minimumSegmentWidth = 48
      dividerWidth = 1
      dividerHeight = 16
    case .extraLarge:
      trackHeight = 44
      trackPadding = 3
      fontSize = 17
      selectedFontWeight = .semibold
      unselectedFontWeight = .medium
      segmentHorizontalPadding = 14
      minimumSegmentWidth = 54
      dividerWidth = 1
      dividerHeight = 18
    }
  }
}

enum IOS27SegmentedPickerPalette {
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

  /// Capsule track surface (`#EFEFF0` light, `#252528` dark), gently attenuated when disabled.
  static func trackFill(enabled: Bool) -> Color {
    dynamicHex(
      light: 0xEFEFF0,
      dark: 0x252528,
      lightOpacity: enabled ? 1.0 : 0.65,
      darkOpacity: enabled ? 1.0 : 0.65
    )
  }

  /// Selected capsule thumb (`#FFFFFF` light, elevated `#636366` dark), attenuated when disabled.
  static func selectedThumbFill(enabled: Bool) -> Color {
    dynamicHex(
      light: 0xFFFFFF,
      dark: 0x636366,
      lightOpacity: enabled ? 1.0 : 0.78,
      darkOpacity: enabled ? 1.0 : 0.55
    )
  }

  /// Subtle elevation shadow under the selected capsule thumb.
  static func selectedThumbShadow(enabled: Bool) -> Color {
    Color { scheme in
      let alpha: Double
      if scheme == .dark {
        alpha = enabled ? 0.24 : 0.10
      } else {
        alpha = enabled ? 0.10 : 0.04
      }
      return (r: 0.0, g: 0.0, b: 0.0, a: alpha)
    }
  }

  /// Segment label foreground, attenuating only text ink when disabled.
  static func labelForeground(enabled: Bool) -> Color {
    if enabled {
      return dynamicHex(light: 0x000000, dark: 0xFFFFFF)
    }
    return dynamicHex(
      light: 0x3C3C43,
      dark: 0xEBEBF5,
      lightOpacity: 0.36,
      darkOpacity: 0.36
    )
  }

  /// Hairline divider rendered between adjacent unselected segments.
  static func divider(enabled: Bool) -> Color {
    dynamicHex(
      light: 0x3C3C43,
      dark: 0xEBEBF5,
      lightOpacity: enabled ? 0.22 : 0.12,
      darkOpacity: enabled ? 0.22 : 0.12
    )
  }
}

/// Distributes all segments equally across any finite proposed width (honoring
/// explicit `.frame(width:)` and container width) while measuring to an
/// equal-segment natural width under `.unspecified` / `.fixedSize()`.
private struct IOS27SegmentLayout: Layout {
  let height: CGFloat
  let minimumSegmentWidth: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard !subviews.isEmpty else { return CGSize(width: 0, height: height) }
    let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
    let natural = max(minimumSegmentWidth, widest) * CGFloat(subviews.count)
    let width: CGFloat
    if let proposed = proposal.width, proposed.isFinite {
      width = max(0, proposed)
    } else {
      width = natural
    }
    return CGSize(width: width, height: height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard !subviews.isEmpty else { return }
    let width = max(0, bounds.width) / CGFloat(subviews.count)
    for (index, item) in subviews.enumerated() {
      item.place(
        at: CGPoint(x: bounds.minX + CGFloat(index) * width, y: bounds.minY),
        proposal: ProposedViewSize(width: width, height: height)
      )
    }
  }
}

private struct IOS27SegmentedItemButtonStyle: ButtonStyle {
  let isSelected: Bool
  let showTrailingDivider: Bool
  let metrics: IOS27SegmentedPickerMetrics

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let enabled = env.isEnabled
    let thumbShape = RoundedRectangle(
      cornerRadius: metrics.thumbCornerRadius,
      style: .continuous
    )
    let pressOpacity: Double = (enabled && configuration.isPressed && !isSelected) ? 0.55 : 1.0

    ZStack(alignment: .center) {
      if isSelected {
        thumbShape
          .fill(IOS27SegmentedPickerPalette.selectedThumbFill(enabled: enabled))
          .shadow(
            color: IOS27SegmentedPickerPalette.selectedThumbShadow(enabled: enabled),
            radius: enabled ? 2.5 : 1.5,
            x: 0,
            y: enabled ? 1.0 : 0.5
          )
          .allowsHitTesting(false)
          .frame(
            maxWidth: .infinity,
            minHeight: metrics.thumbHeight,
            maxHeight: metrics.thumbHeight
          )
      }
      configuration.label
        .opacity(pressOpacity)
    }
    .frame(
      maxWidth: .infinity,
      minHeight: metrics.thumbHeight,
      maxHeight: metrics.thumbHeight,
      alignment: .center
    )
    .overlay(alignment: .trailing) {
      if showTrailingDivider {
        RoundedRectangle(cornerRadius: metrics.dividerWidth * 0.5, style: .continuous)
          .fill(IOS27SegmentedPickerPalette.divider(enabled: enabled))
          .allowsHitTesting(false)
          .frame(width: metrics.dividerWidth, height: metrics.dividerHeight)
      }
    }
    .contentShape(thumbShape)
  }
}

private struct IOS27SegmentedItemButton: View {
  let index: Int
  let title: String
  let isSelected: Bool
  let showTrailingDivider: Bool
  let enabled: Bool
  let metrics: IOS27SegmentedPickerMetrics
  let fontOverride: Font?
  let onSelect: (Int) -> Void
  let onFocusChange: (Bool) -> Void

  var body: some View {
    let resolvedFont = fontOverride ?? .system(
      size: metrics.fontSize,
      weight: isSelected ? metrics.selectedFontWeight : metrics.unselectedFontWeight
    )
    let foreground = IOS27SegmentedPickerPalette.labelForeground(enabled: enabled)
    let traits: AccessibilityTraits = isSelected ? [.isButton, .isSelected] : [.isButton]

    let button = Button {
      guard enabled else { return }
      onSelect(index)
    } label: {
      Text(verbatim: title)
        .font(resolvedFont)
        .foregroundStyle(foreground)
        .lineLimit(1)
        .multilineTextAlignment(.center)
        .padding(.horizontal, metrics.segmentHorizontalPadding)
    }
    .buttonStyle(
      IOS27SegmentedItemButtonStyle(
        isSelected: isSelected,
        showTrailingDivider: showTrailingDivider,
        metrics: metrics
      )
    )
    .focusable(enabled)
    .accessibilityLabel(title)
    .accessibilityAddTraits(traits)

    TransformView(content: button) { element in
      element.focusAction = onFocusChange
    }
  }
}

struct IOS27SegmentedPickerView: View {
  let items: [String]
  let selectedIndex: Int
  let pickerTitle: String
  let selectedTitle: String
  let onSelect: (Int) -> Void
  @State private var focusedIndex: Int? = nil

  private var clampedSelectedIndex: Int {
    guard !items.isEmpty else { return 0 }
    return max(0, min(items.count - 1, selectedIndex))
  }

  private func trackContent(
    enabled: Bool,
    activeIndex: Int,
    metrics: IOS27SegmentedPickerMetrics,
    fontOverride: Font?,
    layoutDirection: LayoutDirection
  ) -> AnyView {
    let trackShape = RoundedRectangle(
      cornerRadius: metrics.trackCornerRadius,
      style: .continuous
    )
    if items.isEmpty {
      return AnyView(
        Color.clear
          .frame(height: metrics.trackHeight)
          .background(IOS27SegmentedPickerPalette.trackFill(enabled: enabled), in: trackShape)
          .frame(height: metrics.trackHeight)
      )
    }
    let row = IOS27SegmentLayout(
      height: metrics.thumbHeight,
      minimumSegmentWidth: metrics.minimumSegmentWidth
    ) {
      ForEach(Array(items.enumerated()), id: \.offset) { idx, title in
        let isSelected = idx == activeIndex
        let showDivider = idx + 1 < items.count && !isSelected && idx + 1 != activeIndex
        IOS27SegmentedItemButton(
          index: idx,
          title: title,
          isSelected: isSelected,
          showTrailingDivider: showDivider,
          enabled: enabled,
          metrics: metrics,
          fontOverride: fontOverride,
          onSelect: onSelect,
          onFocusChange: { focused in
            updateFocus(index: idx, focused: focused)
          }
        )
      }
    }
    .padding(Double(metrics.trackPadding))
    .background(IOS27SegmentedPickerPalette.trackFill(enabled: enabled), in: trackShape)
    .frame(height: metrics.trackHeight)
    .onKeyPress { press in
      handleKeyPress(
        press,
        enabled: enabled,
        activeIndex: activeIndex,
        layoutDirection: layoutDirection
      )
    }
    return AnyView(row)
  }

  var body: some View {
    let env = EnvironmentValues.current
    let enabled = env.isEnabled
    let metrics = IOS27SegmentedPickerMetrics(env.controlSize)
    let activeIndex = clampedSelectedIndex
    let content = trackContent(
      enabled: enabled,
      activeIndex: activeIndex,
      metrics: metrics,
      fontOverride: env.font,
      layoutDirection: env.layoutDirection
    )
    let resolvedLabel = pickerTitle.isEmpty ? selectedTitle : pickerTitle
    let accessibleTrack = TransformView(content: content) { element in
      if element.props.accessibilityLabel.isEmpty && !resolvedLabel.isEmpty {
        element.props.accessibilityLabel = resolvedLabel
      }
      if element.props.accessibilityValue.isEmpty && !selectedTitle.isEmpty {
        element.props.accessibilityValue = selectedTitle
      }
    }

    SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "segmented",
        intValue: activeIndex,
        items: items,
        title: selectedTitle,
        styleName: "segmented",
        tint: env.tint
      ),
      content: accessibleTrack,
      usesComposedContentOverride: true,
      dimsWhenDisabled: false,
      intAction: { idx in
        guard enabled, idx >= 0, idx < items.count else { return }
        onSelect(idx)
      }
    )
  }

  private func updateFocus(index: Int, focused: Bool) {
    if focused {
      focusedIndex = index
    } else if focusedIndex == index {
      focusedIndex = nil
    }
  }

  private func handleKeyPress(
    _ press: KeyPress,
    enabled: Bool,
    activeIndex: Int,
    layoutDirection: LayoutDirection
  ) -> KeyPress.Result {
    guard enabled, !items.isEmpty, let focused = focusedIndex else {
      return .ignored
    }
    let isRTL = layoutDirection == .rightToLeft
    switch press.key {
    case .leftArrow:
      let delta = isRTL ? 1 : -1
      let next = max(0, min(items.count - 1, activeIndex + delta))
      focusedIndex = next
      if next != activeIndex { onSelect(next) }
      return .handled
    case .rightArrow:
      let delta = isRTL ? -1 : 1
      let next = max(0, min(items.count - 1, activeIndex + delta))
      focusedIndex = next
      if next != activeIndex { onSelect(next) }
      return .handled
    case .home:
      focusedIndex = 0
      if activeIndex != 0 { onSelect(0) }
      return .handled
    case .end:
      let last = items.count - 1
      focusedIndex = last
      if activeIndex != last { onSelect(last) }
      return .handled
    case .return, .space:
      let target = max(0, min(items.count - 1, focused))
      if target != activeIndex { onSelect(target) }
      return .handled
    default:
      return .ignored
    }
  }
}
