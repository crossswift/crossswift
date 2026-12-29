// Appearance-driven inline wheel picker chrome and shared wheel interaction
// engine for iOS 27 standalone `.pickerStyle(.inline)` and `.pickerStyle(.wheel)`.

extension EnvironmentValues {
  /// Returns `true` when `.pickerStyle(.inline)` should render as the composed
  /// iOS 27 wheel picker rather than a radio list: `.iOS27` appearance is
  /// explicitly configured and the picker sits in a normal container outside
  /// `Form` and `List`.
  func usesIOS27InlineWheelPicker(inFormStyle: Bool) -> Bool {
    usesConfiguredIOS27Appearance
      && !inGroupedForm
      && !inFormStyle
      && lazyContainerContext == nil
  }
}

struct WheelPickerMetrics {
  let rowHeight: CGFloat
  let selectionHeight: CGFloat
  let selectionCornerRadius: CGFloat
  let selectionHorizontalInset: CGFloat
  let labelHorizontalInset: CGFloat
  let minimumIdealWidth: CGFloat
  let selectedFontSize: CGFloat
  let selectedWeight: Font.Weight
  let adjacentFontSize: CGFloat
  let farFontSize: CGFloat
  let neighborWeight: Font.Weight
  let adjacentOpacity: Double
  let farOpacity: Double
  let disabledTextOpacityScale: Double
  let disabledSelectionOpacity: Double
  let selectionFill: Color
  let semanticKind: String
  let styleName: String
  let usesComposedContentOverride: Bool?
  let adaptsToProposedHeight: Bool

  var wheelHeight: CGFloat { rowHeight * 5 }

  func fontSize(forDistance distance: Int) -> CGFloat {
    switch distance {
    case 0: return selectedFontSize
    case 1: return adjacentFontSize
    default: return farFontSize
    }
  }

  func fontWeight(forDistance distance: Int) -> Font.Weight {
    distance == 0 ? selectedWeight : neighborWeight
  }

  func opacity(forDistance distance: Int, enabled: Bool) -> Double {
    let base: Double
    switch distance {
    case 0: base = 1.0
    case 1: base = adjacentOpacity
    default: base = farOpacity
    }
    return enabled ? base : base * disabledTextOpacityScale
  }

  /// Legacy `.pickerStyle(.wheel)` metrics and semantic identity.
  static let standard = WheelPickerMetrics(
    rowHeight: 36,
    selectionHeight: 36,
    selectionCornerRadius: 8,
    selectionHorizontalInset: 8,
    labelHorizontalInset: 10,
    minimumIdealWidth: 120,
    selectedFontSize: 18,
    selectedWeight: .semibold,
    adjacentFontSize: 16,
    farFontSize: 14,
    neighborWeight: .regular,
    adjacentOpacity: 0.58,
    farOpacity: 0.30,
    disabledTextOpacityScale: 0.45,
    disabledSelectionOpacity: 0.70,
    selectionFill: Color { scheme in
      scheme == .dark ? (1, 1, 1, 0.10) : (0, 0, 0, 0.06)
    },
    semanticKind: "wheelPicker",
    styleName: "wheel",
    usesComposedContentOverride: nil,
    adaptsToProposedHeight: false
  )

  /// Composed iOS 27 standalone `.pickerStyle(.inline)` wheel metrics matching
  /// UIPickerView's centered 22pt regular selected label, 33pt continuous
  /// translucent selection bar (`#F4F4F5` over light canvas), compact 26pt
  /// perspective row pitch, and attenuated neighbors.
  ///
  /// Uses a dedicated semantic kind (`"inlineWheelPicker"`) with forced composed
  /// content so hosts that natively intercept `"wheelPicker"` (such as Harmony
  /// phone) render the SwiftUI wheel appearance while preserving semantic
  /// selection state and actions.
  static let ios27Inline = WheelPickerMetrics(
    rowHeight: 26,
    selectionHeight: 33,
    selectionCornerRadius: 8,
    selectionHorizontalInset: 9,
    labelHorizontalInset: 12,
    minimumIdealWidth: 120,
    selectedFontSize: 22,
    selectedWeight: .regular,
    adjacentFontSize: 20,
    farFontSize: 17,
    neighborWeight: .regular,
    adjacentOpacity: 0.42,
    farOpacity: 0.22,
    disabledTextOpacityScale: 0.42,
    disabledSelectionOpacity: 0.70,
    selectionFill: Color { scheme in
      if scheme == .dark {
        let gray = 118.0 / 255.0
        let blue = 128.0 / 255.0
        return (gray, gray, blue, 0.24)
      }
      // Composites over white (#FFFFFF) to #F4F4F5 at 0.12 opacity.
      let gray = 163.0 / 255.0
      let blue = 172.0 / 255.0
      return (gray, gray, blue, 0.12)
    },
    semanticKind: "inlineWheelPicker",
    styleName: "inline",
    usesComposedContentOverride: true,
    adaptsToProposedHeight: true
  )
}

private struct WheelPickerRowButtonStyle: ButtonStyle {
  let isSelected: Bool

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let pressOpacity: Double =
      (env.isEnabled && configuration.isPressed && !isSelected) ? 0.65 : 1.0
    configuration.label
      .opacity(pressOpacity)
  }
}

struct WheelPickerView: View {
  private static let visibleSlots = [-2, -1, 0, 1, 2]
  private static let dragMinimumDistance: CGFloat = 12

  let items: [String]
  let selectedIndex: Int
  let pickerTitle: String
  let selectedTitle: String
  let metrics: WheelPickerMetrics
  let onSelect: (Int) -> Void

  private var idealWidth: CGFloat {
    let maxChars = items.map(\.count).max() ?? 0
    let estimatedTextWidth = CGFloat(maxChars) * metrics.selectedFontSize * 0.58
    let padded = estimatedTextWidth + metrics.labelHorizontalInset * 2 + 12
    return max(metrics.minimumIdealWidth, min(320, padded))
  }

  private var clampedSelectedIndex: Int {
    guard !items.isEmpty else { return 0 }
    return max(0, min(items.count - 1, selectedIndex))
  }

  private func wheelStack(enabled: Bool) -> some View {
    let activeIndex = clampedSelectedIndex
    return ZStack(alignment: .center) {
      RoundedRectangle(cornerRadius: metrics.selectionCornerRadius, style: .continuous)
        .fill(metrics.selectionFill)
        .opacity(enabled ? 1.0 : metrics.disabledSelectionOpacity)
        .allowsHitTesting(false)
        .frame(
          maxWidth: .infinity,
          minHeight: metrics.selectionHeight,
          maxHeight: metrics.selectionHeight
        )
        .padding(.horizontal, metrics.selectionHorizontalInset)

      VStack(spacing: 0) {
        ForEach(Self.visibleSlots, id: \.self) { delta in
          let idx = activeIndex + delta
          if idx >= 0 && idx < items.count {
            let title = items[idx]
            let absDelta = abs(delta)
            let isSelected = delta == 0
            let fontSize = metrics.fontSize(forDistance: absDelta)
            let fontWeight = metrics.fontWeight(forDistance: absDelta)
            let rowOpacity = metrics.opacity(forDistance: absDelta, enabled: enabled)
            let traits: AccessibilityTraits = isSelected ? [.isButton, .isSelected] : [.isButton]
            Button {
              guard enabled else { return }
              onSelect(idx)
            } label: {
              Text(verbatim: title)
                .font(.system(size: fontSize, weight: fontWeight))
                .foregroundStyle(Color.primary)
                .opacity(rowOpacity)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .padding(.horizontal, metrics.labelHorizontalInset)
                .frame(
                  maxWidth: .infinity,
                  minHeight: metrics.rowHeight,
                  maxHeight: metrics.rowHeight,
                  alignment: .center
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(WheelPickerRowButtonStyle(isSelected: isSelected))
            .accessibilityLabel(title)
            .accessibilityAddTraits(traits)
          } else {
            Color.clear
              .frame(
                maxWidth: .infinity,
                minHeight: metrics.rowHeight,
                maxHeight: metrics.rowHeight
              )
          }
        }
      }
    }
  }

  private func handleDragEnd(_ value: DragGesture.Value, enabled: Bool) {
    guard enabled, !items.isEmpty else { return }
    let activeIndex = clampedSelectedIndex
    let dy = value.translation.height
    let dx = value.translation.width
    guard dy.isFinite, dx.isFinite else { return }
    guard abs(dy) >= Self.dragMinimumDistance, abs(dy) >= abs(dx) else { return }
    let steps = Int((-dy / metrics.rowHeight).rounded())
    let stepDelta = steps == 0 ? (dy < 0 ? 1 : -1) : steps
    let nextIdx = max(0, min(items.count - 1, activeIndex + stepDelta))
    if nextIdx != activeIndex {
      onSelect(nextIdx)
    }
  }

  private func sizedWheel(enabled: Bool) -> some View {
    let stack = wheelStack(enabled: enabled)
    let sized: AnyView
    if metrics.adaptsToProposedHeight {
      sized = AnyView(
        Color.clear
          .frame(
            minWidth: 0,
            idealWidth: idealWidth,
            maxWidth: .infinity,
            minHeight: metrics.selectionHeight,
            idealHeight: metrics.wheelHeight,
            maxHeight: metrics.wheelHeight
          )
          .overlay(alignment: .center) {
            stack
          }
      )
    } else {
      sized = AnyView(
        stack
          .frame(
            maxWidth: .infinity,
            minHeight: metrics.wheelHeight,
            maxHeight: metrics.wheelHeight
          )
      )
    }

    let interactive = sized
      .clipped()
      .gesture(
        DragGesture(minimumDistance: Self.dragMinimumDistance)
          .onEnded { value in
            handleDragEnd(value, enabled: enabled)
          }
      )

    let resolvedLabel = pickerTitle.isEmpty ? selectedTitle : pickerTitle
    return TransformView(content: interactive) { element in
      if element.props.accessibilityLabel.isEmpty && !resolvedLabel.isEmpty {
        element.props.accessibilityLabel = resolvedLabel
      }
      if element.props.accessibilityValue.isEmpty && !selectedTitle.isEmpty {
        element.props.accessibilityValue = selectedTitle
      }
    }
  }

  var body: some View {
    let env = EnvironmentValues.current
    let enabled = env.isEnabled
    SemanticControlWrapper(
      semantic: SemanticControl(
        kind: metrics.semanticKind,
        intValue: selectedIndex,
        items: items,
        title: selectedTitle,
        styleName: metrics.styleName,
        tint: env.tint
      ),
      content: sizedWheel(enabled: enabled),
      usesComposedContentOverride: metrics.usesComposedContentOverride,
      dimsWhenDisabled: false,
      intAction: { idx in
        guard enabled, idx >= 0, idx < items.count else { return }
        onSelect(idx)
      }
    )
  }
}
