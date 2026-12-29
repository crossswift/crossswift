// Appearance-driven TabView layout selection and iOS 27 composed bottom tab bar chrome.

extension EnvironmentValues {
  /// Selects mobile bottom tab layout for native mobile hosts (unless overridden
  /// to desktop) and for desktop hosts explicitly configured with `.iOS27`.
  var usesMobileTabLayout: Bool {
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      return !drawsDesktopControls
    #else
      return usesConfiguredIOS27Appearance
    #endif
  }

  /// Renders composed SwiftUI iOS 27 floating capsule tab bar chrome when `.iOS27`
  /// is explicitly configured on a composed host (leaving Harmony phone and
  /// Android native mobile takeover paths intact).
  var usesComposedIOS27TabBar: Bool {
    usesConfiguredIOS27Appearance && !usesNativeDefaultButton
  }
}

enum IOS27TabBarMetrics {
  static let barHeight: CGFloat = 62
  static let barCornerRadius: CGFloat = barHeight / 2
  static let horizontalMargin: CGFloat = 20
  static let bottomMargin: CGFloat = 18
  static let contentPadding: CGFloat = 4
  static let itemHeight: CGFloat = barHeight - contentPadding * 2
  static let itemCornerRadius: CGFloat = itemHeight / 2
  static let iconSize: CGFloat = 20
  static let iconFrameWidth: CGFloat = 24
  static let iconFrameHeight: CGFloat = 22
  static let iconLabelSpacing: CGFloat = 2
  static let labelFontSize: CGFloat = 10
  static let contentSpacing: CGFloat = 8

  static func bottomPadding(for safeAreaInsets: EdgeInsets) -> CGFloat {
    let inset = CGFloat(max(0.0, safeAreaInsets.bottom))
    return max(0, bottomMargin - inset)
  }

  static func totalSlotHeight(for safeAreaInsets: EdgeInsets) -> CGFloat {
    barHeight + bottomPadding(for: safeAreaInsets)
  }

  private static func dynamicRGBA(
    light: (r: Double, g: Double, b: Double, a: Double),
    dark: (r: Double, g: Double, b: Double, a: Double)
  ) -> Color {
    Color { scheme in
      if scheme == .dark {
        return dark
      }
      return light
    }
  }

  private static func dynamicHex(
    light: UInt32,
    dark: UInt32,
    lightOpacity: Double,
    darkOpacity: Double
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

  static let surfaceFill: Color = dynamicRGBA(
    light: (r: 0.975, g: 0.975, b: 0.985, a: 0.96),
    dark: (r: 0.145, g: 0.145, b: 0.155, a: 0.96)
  )

  static let surfaceBorder: Color = dynamicRGBA(
    light: (r: 0.0, g: 0.0, b: 0.0, a: 0.08),
    dark: (r: 1.0, g: 1.0, b: 1.0, a: 0.14)
  )

  static let surfaceShadow: Color = dynamicRGBA(
    light: (r: 0.0, g: 0.0, b: 0.0, a: 0.10),
    dark: (r: 0.0, g: 0.0, b: 0.0, a: 0.42)
  )

  static let selectedPillFill: Color = dynamicRGBA(
    light: (r: 0.0, g: 0.0, b: 0.0, a: 0.075),
    dark: (r: 1.0, g: 1.0, b: 1.0, a: 0.14)
  )

  static let pressedPillFill: Color = dynamicRGBA(
    light: (r: 0.0, g: 0.0, b: 0.0, a: 0.045),
    dark: (r: 1.0, g: 1.0, b: 1.0, a: 0.08)
  )

  static let unselectedForeground: Color = dynamicHex(
    light: 0x3C3C43,
    dark: 0xEBEBF5,
    lightOpacity: 0.78,
    darkOpacity: 0.75
  )
}

struct IOS27TabBarItem {
  let title: String
  let systemImage: String
  let iconVector: VectorImage?
}

private struct IOS27TabVectorIconShape: Shape {
  let bounds: CGRect
  let paths: [Path]

  nonisolated func path(in rect: CGRect) -> Path {
    let bw = max(1.0, Double(bounds.width))
    let bh = max(1.0, Double(bounds.height))
    let rw = Double(rect.width)
    let rh = Double(rect.height)
    let scale = min(rw / bw, rh / bh)
    let tx = Double(rect.minX) + (rw - bw * scale) * 0.5 - Double(bounds.minX) * scale
    let ty = Double(rect.minY) + (rh - bh * scale) * 0.5 - Double(bounds.minY) * scale
    var combined = Path()
    for p in paths {
      combined.addPath(p.transformed(a: scale, b: 0, c: 0, d: scale, tx: tx, ty: ty))
    }
    return combined
  }
}

private struct IOS27TabBarItemButtonStyle: ButtonStyle {
  let isSelected: Bool

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let pillShape = RoundedRectangle(
      cornerRadius: IOS27TabBarMetrics.itemCornerRadius,
      style: .continuous
    )
    let pillFill = pillBackgroundColor(
      isEnabled: env.isEnabled,
      isPressed: configuration.isPressed
    )
    return configuration.label
      .padding(.horizontal, 4)
      .frame(
        maxWidth: .infinity,
        minHeight: IOS27TabBarMetrics.itemHeight,
        maxHeight: IOS27TabBarMetrics.itemHeight
      )
      .background(pillFill, in: pillShape)
      .contentShape(pillShape)
  }

  private func pillBackgroundColor(isEnabled: Bool, isPressed: Bool) -> Color {
    if isSelected {
      return IOS27TabBarMetrics.selectedPillFill
    }
    if isEnabled && isPressed {
      return IOS27TabBarMetrics.pressedPillFill
    }
    return .clear
  }
}

private struct IOS27TabBarIconView: View {
  let item: IOS27TabBarItem
  let isSelected: Bool
  let foreground: Color

  @ViewBuilder
  var body: some View {
    if !item.systemImage.isEmpty {
      let iconWeight: Font.Weight = isSelected ? .semibold : .medium
      Image(systemName: item.systemImage)
        .font(.system(size: IOS27TabBarMetrics.iconSize, weight: iconWeight))
        .frame(
          width: IOS27TabBarMetrics.iconFrameWidth,
          height: IOS27TabBarMetrics.iconFrameHeight
        )
    } else if let vector = item.iconVector, !vector.layers.isEmpty {
      vectorIcon(vector)
    }
  }

  @ViewBuilder
  private func vectorIcon(_ vector: VectorImage) -> some View {
    let iconShape = IOS27TabVectorIconShape(
      bounds: vector.bounds,
      paths: vector.paths
    )
    let isStroked = vector.layers.allSatisfy { $0.fill == nil && $0.strokeWidth > 0 }
    if isStroked {
      let strokeWidth = CGFloat(max(1.0, vector.strokeWidth))
      iconShape
        .stroke(foreground, lineWidth: strokeWidth)
        .frame(
          width: IOS27TabBarMetrics.iconFrameWidth,
          height: IOS27TabBarMetrics.iconFrameHeight
        )
    } else {
      iconShape
        .fill(foreground)
        .frame(
          width: IOS27TabBarMetrics.iconFrameWidth,
          height: IOS27TabBarMetrics.iconFrameHeight
        )
    }
  }
}

private struct IOS27TabBarItemLabel: View {
  let item: IOS27TabBarItem
  let isSelected: Bool
  let foreground: Color

  var body: some View {
    let spacing = Double(IOS27TabBarMetrics.iconLabelSpacing)
    let labelWeight: Font.Weight = isSelected ? .semibold : .medium
    VStack(spacing: spacing) {
      IOS27TabBarIconView(item: item, isSelected: isSelected, foreground: foreground)
      if !item.title.isEmpty {
        Text(verbatim: item.title)
          .font(.system(size: IOS27TabBarMetrics.labelFontSize, weight: labelWeight))
          .lineLimit(1)
          .truncationMode(.tail)
      }
    }
    .foregroundStyle(foreground)
  }
}

private struct IOS27TabBarItemButton: View {
  let index: Int
  let item: IOS27TabBarItem
  let isSelected: Bool
  let enabled: Bool
  let foreground: Color
  let onSelect: (Int) -> Void
  let onFocusChange: (Bool) -> Void

  var body: some View {
    let accessibilityTitle = item.title.isEmpty ? item.systemImage : item.title
    let traits: AccessibilityTraits = isSelected ? [.isButton, .isSelected] : [.isButton]
    let button = Button {
      onSelect(index)
    } label: {
      IOS27TabBarItemLabel(item: item, isSelected: isSelected, foreground: foreground)
    }
    .buttonStyle(IOS27TabBarItemButtonStyle(isSelected: isSelected))
    .focusable(enabled)
    .accessibilityLabel(accessibilityTitle)
    .accessibilityIdentifier("SwiftUI.TabBar.Item.\(index)")
    .accessibilityAddTraits(traits)

    TransformView(content: button) { element in
      element.focusAction = onFocusChange
    }
  }
}

struct IOS27TabBarView: View {
  let items: [IOS27TabBarItem]
  let activeIndex: Int
  let onSelect: (Int) -> Void
  @State private var focusedIndex: Int? = nil

  var body: some View {
    let env = EnvironmentValues.current
    let enabled = env.isEnabled
    let selectedTint: Color = enabled
      ? MobileButtonPalette.tint(env.tint)
      : MobileButtonPalette.borderlessDisabledForeground
    let unselectedInk: Color = enabled
      ? IOS27TabBarMetrics.unselectedForeground
      : MobileButtonPalette.borderlessDisabledForeground
    let barShape = RoundedRectangle(
      cornerRadius: IOS27TabBarMetrics.barCornerRadius,
      style: .continuous
    )
    let layoutDirection = env.layoutDirection

    let row = HStack(spacing: 0) {
      ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
        let isSelected = idx == activeIndex
        let itemForeground = isSelected ? selectedTint : unselectedInk
        IOS27TabBarItemButton(
          index: idx,
          item: item,
          isSelected: isSelected,
          enabled: enabled,
          foreground: itemForeground,
          onSelect: onSelect,
          onFocusChange: { focused in
            updateFocus(index: idx, focused: focused)
          }
        )
      }
    }

    let styledBar = row
      .padding(Double(IOS27TabBarMetrics.contentPadding))
      .frame(
        maxWidth: .infinity,
        minHeight: IOS27TabBarMetrics.barHeight,
        maxHeight: IOS27TabBarMetrics.barHeight
      )
      .background(IOS27TabBarMetrics.surfaceFill, in: barShape)
      .overlay {
        barShape
          .strokeBorder(IOS27TabBarMetrics.surfaceBorder, lineWidth: 1)
          .allowsHitTesting(false)
      }
      .shadow(
        color: IOS27TabBarMetrics.surfaceShadow,
        radius: 12,
        x: 0,
        y: 4
      )

    styledBar
      .accessibilityIdentifier("SwiftUI.TabBar")
      .onKeyPress { press in
        handleKeyPress(press, enabled: enabled, layoutDirection: layoutDirection)
      }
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
      onSelect(target)
      return .handled
    default:
      return .ignored
    }
  }
}
