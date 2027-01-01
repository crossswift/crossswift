
// MARK: - Divider

public struct Divider: View, _PrimitiveView {
  public typealias Body = Never
  public init() {}
  public var body: Never { fatalError("Divider is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let axis = EnvironmentValues.current.enclosingStackAxis
    let color = SeparatorShapeStyle()._resolvePrimaryColor(in: EnvironmentValues.current)
    var p = NodeProps()
    p.background = color
    p.accessibilityIdentifier = "SwiftUI.Divider"
    if axis == .horizontal {
      p.frameWidth = 1
      p.fillHeight = true
    } else {
      p.frameHeight = 1
      p.fillWidth = true
    }
    return Element(kind: .shape, props: p)
  }
}

// MARK: - Label & LabelStyle

public struct LabelStyleConfiguration {
  public typealias Title = AnyView
  public typealias Icon = AnyView
  public let title: Title
  public let icon: Icon
}

@MainActor @preconcurrency
public protocol LabelStyle {
  associatedtype Body: View
  typealias Configuration = LabelStyleConfiguration
  @ViewBuilder func makeBody(configuration: Configuration) -> Body
}

public struct DefaultLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.icon
      configuration.title
    }
  }
}

public struct TitleAndIconLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.icon
      configuration.title
    }
  }
}

public struct IconOnlyLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    configuration.icon
  }
}

public struct TitleOnlyLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    configuration.title
  }
}

extension LabelStyle where Self == DefaultLabelStyle {
  public static var automatic: DefaultLabelStyle { DefaultLabelStyle() }
}
extension LabelStyle where Self == TitleAndIconLabelStyle {
  public static var titleAndIcon: TitleAndIconLabelStyle { TitleAndIconLabelStyle() }
}
extension LabelStyle where Self == IconOnlyLabelStyle {
  public static var iconOnly: IconOnlyLabelStyle { IconOnlyLabelStyle() }
}
extension LabelStyle where Self == TitleOnlyLabelStyle {
  public static var titleOnly: TitleOnlyLabelStyle { TitleOnlyLabelStyle() }
}

private enum LabelStyleKey: EnvironmentKey {
  nonisolated(unsafe) static let defaultValue: (@MainActor (LabelStyleConfiguration) -> AnyView)? = nil
}

extension EnvironmentValues {
  fileprivate var customLabelStyle: (@MainActor (LabelStyleConfiguration) -> AnyView)? {
    get { self[LabelStyleKey.self] }
    set { self[LabelStyleKey.self] = newValue }
  }
}

extension View {
  public func labelStyle<S: LabelStyle>(_ style: S) -> some View {
    environment(\.customLabelStyle) { config in
      AnyView(style.makeBody(configuration: config))
    }
  }
}

public struct Label<Title: View, Icon: View>: View {
  let title: Title
  let icon: Icon
  @Environment(\.customLabelStyle) private var customStyle

  public init(@ViewBuilder title: () -> Title, @ViewBuilder icon: () -> Icon) {
    self.title = title()
    self.icon = icon()
  }

  public init(_ titleKey: LocalizedStringKey, systemImage name: String)
  where Title == Text, Icon == Image {
    self.title = Text(titleKey)
    self.icon = Image(systemName: name)
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, systemImage name: String)
  where Title == Text, Icon == Image {
    self.title = Text(verbatim: String(title))
    self.icon = Image(systemName: name)
  }

  public init(_ titleKey: LocalizedStringKey, image name: String)
  where Title == Text, Icon == Image {
    self.title = Text(titleKey)
    self.icon = Image(name)
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, image name: String)
  where Title == Text, Icon == Image {
    self.title = Text(verbatim: String(title))
    self.icon = Image(name)
  }

  public var body: some View {
    let config = LabelStyleConfiguration(title: AnyView(title), icon: AnyView(icon))
    if let customStyle {
      customStyle(config)
    } else {
      DefaultLabelStyle().makeBody(configuration: config)
    }
  }
}

extension Button where Label == CrossSwiftUIRuntime.Label<Text, Image> {
  public init(
    _ titleKey: LocalizedStringKey,
    systemImage: String,
    role: ButtonRole? = nil,
    action: @escaping () -> Void
  ) {
    self.init(role: role, action: action) {
      CrossSwiftUIRuntime.Label(titleKey, systemImage: systemImage)
    }
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(
    _ title: S,
    systemImage: String,
    role: ButtonRole? = nil,
    action: @escaping () -> Void
  ) {
    self.init(role: role, action: action) {
      CrossSwiftUIRuntime.Label(title, systemImage: systemImage)
    }
  }
}

// MARK: - LabeledContent

private struct _LabeledContentIconStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 10) {
      configuration.icon
        .font(.headline)
        .foregroundStyle(.tint)
        .frame(width: 26, height: 22)
      configuration.title
    }
  }
}

public struct LabeledContent<Label: View, Content: View>: View {
  let label: Label
  let content: Content
  @Environment(\.labelsHidden) private var labelsHidden

  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.content = content()
    self.label = label()
  }

  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content)
  where Label == Text {
    self.label = Text(titleKey)
    self.content = content()
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content)
  where Label == Text {
    self.label = Text(verbatim: String(title))
    self.content = content()
  }

  public init<S: StringProtocol>(_ titleKey: LocalizedStringKey, value: S)
  where Label == Text, Content == Text {
    self.label = Text(titleKey)
    self.content = Text(verbatim: String(value))
  }

  @_disfavoredOverload
  public init<S1: StringProtocol, S2: StringProtocol>(_ title: S1, value: S2)
  where Label == Text, Content == Text {
    self.label = Text(verbatim: String(title))
    self.content = Text(verbatim: String(value))
  }

  public var body: some View {
    let env = EnvironmentValues.current
    if labelsHidden {
      content
    } else if env.drawsDesktopControls, !env.inGroupedForm, env.formStyleKind == nil
    {
      // Outside a form the label and value are one intrinsic, baseline-aligned pair.
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        label.environment(\.composedTextRole, .labeledContentLabel)
        content.environment(\.composedTextRole, .labeledContentValue)
      }
    } else {
      HStack(alignment: .center, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
          if env.customLabelStyle == nil {
            label.labelStyle(_LabeledContentIconStyle())
          } else {
            label
          }
          #else
          label
          #endif
        }
        Spacer(minLength: 12)
        #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
        content.foregroundStyle(.secondary)
        #else
        content
        #endif
      }
      .frame(maxWidth: .infinity)
    }
  }
}

// MARK: - Semantic Control Wrapper

struct SemanticControlWrapper<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let semantic: SemanticControl
  let content: Content
  var usesComposedContentOverride: Bool? = nil
  var dimsWhenDisabled: Bool = true
  var boolAction: ((Bool) -> Void)? = nil
  var doubleAction: ((Double, Bool) -> Void)? = nil
  var intAction: ((Int) -> Void)? = nil
  var incrementAction: (() -> Void)? = nil
  var decrementAction: (() -> Void)? = nil
  var backAction: (() -> Void)? = nil
  var tapAction: (() -> Void)? = nil
  var textAction: ((String) -> Void)? = nil
  var submitAction: (() -> Void)? = nil
  var textValue: String? = nil
  var placeholderValue: String? = nil

  var body: Never { fatalError("SemanticControlWrapper is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    var element = _render(content, path: path)
    var descriptor = semantic
    descriptor.usesComposedContent =
      usesComposedContentOverride ?? EnvironmentValues.current.drawsDesktopControls
    element.props.semanticControl = descriptor
    if element.props.colorSchemeOverride == nil {
      element.props.colorSchemeOverride = EnvironmentValues.current.colorScheme
    }
    if let textValue { element.props.text = textValue }
    if let placeholderValue { element.props.placeholder = placeholderValue }
    if descriptor.usesComposedContent {
      if element.props.accessibilityLabel.isEmpty {
        element.props.accessibilityLabel = descriptor.title
      }
      if dimsWhenDisabled && !EnvironmentValues.current.isEnabled {
        switch descriptor.kind {
        case "switch", "checkbox", "slider": element.props.opacity *= 0.45
        default: break
        }
      }
    }
    if let boolAction { element.semanticBoolAction = boolAction }
    if let doubleAction { element.semanticDoubleAction = doubleAction }
    if let intAction { element.semanticIntAction = intAction }
    if let incrementAction { element.semanticIncrementAction = incrementAction }
    if let decrementAction { element.semanticDecrementAction = decrementAction }
    if let backAction { element.semanticBackAction = backAction }
    if let tapAction { element.action = tapAction }
    if let textAction { element.textAction = textAction }
    if let submitAction { element.submitAction = submitAction }
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}

// MARK: - Toggle & ToggleStyle

extension EnvironmentValues {
  var controlTint: Color { drawsDesktopControls ? tint : .accentColor }

  func checkboxTint(pressed: Bool) -> Color {
    if !isEnabled || inactiveDesktopControls { return inactiveSelection }
    guard pressed else { return desktopSelectionTint }
    // Native fill samples converted from the reference profile to sRGB.
    // Keep the glyph independently opaque throughout the press.
    if tint == .blue || tint == .accentColor {
      return colorScheme == .dark ? Color(hex: 0x338AFF) : Color(hex: 0x036CE1)
    }
    let ink = tint.resolve(in: self)
    let lift = colorScheme == .dark ? 0.095 : 0
    return Color(
      red: Double(ink.red) * 0.905 + lift, green: Double(ink.green) * 0.905 + lift,
      blue: Double(ink.blue) * 0.905 + lift, opacity: Double(ink.opacity))
  }

  var desktopSelectionTint: Color {
    if tint != .blue && tint != .accentColor { return tint }
    return Color { scheme in
      scheme == .dark ? (0.067, 0.49, 1, 1) : (0.008, 0.467, 0.973, 1)
    }
  }
}

public struct ToggleStyleConfiguration {
  public typealias Label = AnyView
  public let label: Label
  @Binding public var isOn: Bool
  var desktopTitle = ""

  public init(label: Label, isOn: Binding<Bool>) {
    self.label = label
    self._isOn = isOn
  }
}

@MainActor @preconcurrency
public protocol ToggleStyle {
  associatedtype Body: View
  typealias Configuration = ToggleStyleConfiguration
  @ViewBuilder func makeBody(configuration: Configuration) -> Body
}

public struct DefaultToggleStyle: ToggleStyle {
  public init() {}

  @ViewBuilder public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    if env.drawsDesktopControls && !env.inGroupedForm {
      CheckboxToggleStyle().makeBody(configuration: configuration)
    } else {
      SwitchToggleStyle().makeBody(configuration: configuration)
    }
  }
}

private struct DesktopSwitchButtonStyle: ButtonStyle {
  let isOn: Bool
  let tint: Color?
  let metrics: DesktopSwitchMetrics

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let held = configuration.isPressed && env.isEnabled
    let dark = env.colorScheme == .dark
    // In a key window a disabled switch still has a tinted track and
    // an opaque white thumb. Do not dim the entire composed control.
    let selected: Color = {
      if env.inactiveDesktopControls {
        return env.isEnabled ? env.inactiveSelection : Color(hex: dark ? 0x131313 : 0xEAEAEA)
      }
      let accent = tint ?? env.desktopSelectionTint
      if env.isEnabled { return accent }
      if tint == nil && (env.tint == .blue || env.tint == .accentColor) {
        return Color(hex: dark ? 0x145AB3 : 0x5F9DF7)
      }
      return accent.opacity(dark ? 0.70 : 0.63)
    }()
    let unselected = dark
      ? Color.white.opacity(held ? 0.20 : 0.098)
      : Color.black.opacity(held ? 0.18 : 0.105)
    let offsetX: CGFloat = isOn ? metrics.thumbOffsetX : -metrics.thumbOffsetX

    // The pressed thumb expands past the track. Keep the normal hit area
    // and the label position fixed while swapping the overlay.
    Capsule()
      .fill(isOn ? selected : unselected)
      .frame(width: metrics.trackWidth, height: metrics.trackHeight)
      .overlay {
        if held {
          Capsule()
            // The expanded thumb darkens the unselected track in both
            // appearances. Keep a flat fill and the original tint underneath.
            .fill(dark ? Color.black.opacity(0.46) : Color.white.opacity(0.31))
            .frame(width: metrics.pressedThumbWidth, height: metrics.pressedThumbHeight)
            .offset(x: offsetX)
        } else {
          configuration.label.offset(x: offsetX)
        }
      }
  }
}

public struct SwitchToggleStyle: ToggleStyle {
  public var tint: Color?
  public init(tint: Color? = nil) { self.tint = tint }

  @ViewBuilder public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    if env.drawsDesktopControls {
      let metrics = DesktopSwitchMetrics(
        controlSize: env.controlSize,
        inGroupedForm: env.inGroupedForm
      )
      let pill = SemanticControlWrapper(
        semantic: SemanticControl(
          kind: "switch", boolValue: configuration.isOn,
          title: configuration.desktopTitle, tint: tint),
        content: Button {
          withAnimation(.easeOut(duration: 0.14)) { configuration.isOn.toggle() }
        } label: {
          Capsule()
            .fill(Color.white)
            .frame(width: metrics.thumbWidth, height: metrics.thumbHeight)
        }
        .buttonStyle(DesktopSwitchButtonStyle(isOn: configuration.isOn, tint: tint, metrics: metrics)),
        usesComposedContentOverride: true,
        dimsWhenDisabled: !configuration.isOn,
        boolAction: { newValue in
          withAnimation(.easeOut(duration: 0.14)) { configuration.isOn = newValue }
        }
      )
      if env.labelsHidden {
        pill.frame(width: metrics.trackWidth, height: metrics.trackHeight)
      } else if env.inGroupedForm {
        HStack(spacing: 8) {
          configuration.label.font(env.font ?? metrics.labelFont)
          Spacer(minLength: 8)
          pill
        }
        .frame(maxWidth: .infinity)
      } else {
        HStack(spacing: 8) {
          configuration.label.font(env.font ?? metrics.labelFont)
          pill
        }
      }
    } else if env.usesComposedToggle {
      iOS27Switch(configuration, env: env)
    } else {
      standardSwitch(configuration, env: env)
    }
  }

  @ViewBuilder
  private func iOS27Switch(_ configuration: Configuration, env: EnvironmentValues) -> some View {
    let pill = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "switch",
        boolValue: configuration.isOn,
        title: configuration.desktopTitle,
        tint: tint ?? env.explicitTint
      ),
      content: Button {
        withAnimation(.easeOut(duration: 0.14)) { configuration.isOn.toggle() }
      } label: {
        Capsule()
          .fill(Color.white)
          .frame(width: IOS27SwitchMetrics.thumbWidth, height: IOS27SwitchMetrics.thumbHeight)
      }
      .buttonStyle(IOS27SwitchButtonStyle(isOn: configuration.isOn, tint: tint)),
      usesComposedContentOverride: true,
      dimsWhenDisabled: false,
      boolAction: { newValue in
        withAnimation(.easeOut(duration: 0.14)) { configuration.isOn = newValue }
      }
    )

    if env.labelsHidden {
      pill.frame(width: IOS27SwitchMetrics.trackWidth, height: IOS27SwitchMetrics.trackHeight)
    } else {
      let usesCompactFormBaseline =
        env.inIOS27GroupedForm
        && (env.mobileFormRowInsets == nil || env.mobileFormRowInsets == .automatic)
      HStack(alignment: .center, spacing: 0) {
        configuration.label
          .font(env.font ?? IOS27SwitchMetrics.labelFont)
        Spacer(minLength: IOS27SwitchMetrics.labelSpacing)
        if usesCompactFormBaseline {
          pill.frame(height: MobileFormMetrics.switchInlineLayoutHeight)
        } else {
          pill
        }
      }
      .frame(maxWidth: .infinity)
    }
  }

  private func standardSwitch(_ configuration: Configuration, env: EnvironmentValues) -> some View {
    let isCompactMobile = env.horizontalSizeClass == .compact
    let trackWidth: CGFloat = isCompactMobile ? 62 : 34
    let trackHeight: CGFloat = isCompactMobile ? 28 : 20
    let thumbSize: CGFloat = isCompactMobile ? 24 : 16
    let controlTint = tint ?? env.controlTint
    let pill = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "switch",
        boolValue: configuration.isOn,
        title: configuration.desktopTitle,
        tint: tint ?? env.explicitTint
      ),
      content: Button {
        withAnimation(.easeOut(duration: 0.14)) {
          configuration.isOn.toggle()
        }
      } label: {
        ZStack(alignment: configuration.isOn ? .trailing : .leading) {
          Capsule()
            .fill(
              configuration.isOn
                ? controlTint
                : Color { scheme in scheme == .dark ? (1, 1, 1, 0.18) : (0, 0, 0, 0.16) }
            )
            .frame(width: trackWidth, height: trackHeight)
          Circle()
            .fill(Color.white)
            .frame(width: thumbSize, height: thumbSize)
            .padding(.horizontal, 2)
        }
      }
      .buttonStyle(.plain),
      usesComposedContentOverride: false,
      boolAction: { newValue in
        withAnimation(.easeOut(duration: 0.14)) {
          configuration.isOn = newValue
        }
      }
    )

    return Group {
      if env.labelsHidden {
        pill
      } else {
        HStack(alignment: .center, spacing: 0) {
          VStack(alignment: .leading, spacing: 2) {
            configuration.label
          }
          Spacer(minLength: 8)
          pill
        }
        .frame(maxWidth: .infinity)
      }
    }
  }
}

// Intrinsic control and labeled-row measurements at 2×, captured by
// scripts/gallery/toggleMetrics.swift. Keep fractional heights until placement.
private struct DesktopCheckboxMetrics {
  let side: CGFloat
  let gap: CGFloat
  let rowHeight: CGFloat
  let cornerRadius: CGFloat

  init(_ size: ControlSize) {
    switch size {
    case .mini: (side, gap, rowHeight, cornerRadius) = (12, 1, 12, 3.5)
    case .small: (side, gap, rowHeight, cornerRadius) = (14, 4, 14.124755859375, 4.0)
    case .regular: (side, gap, rowHeight, cornerRadius) = (16, 5, 16.420166015625, 4.5)
    case .large, .extraLarge: (side, gap, rowHeight, cornerRadius) = (18, 5, 18, 5.0)
    }
  }
}

private struct DesktopCheckmark: Shape {
  func path(in rect: CGRect) -> Path {
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
    }
    var path = Path()
    path.move(to: point(0.20, 0.56))
    path.addCurve(to: point(0.30, 0.47), control1: point(0.14, 0.49), control2: point(0.24, 0.39))
    path.addLine(to: point(0.42, 0.60))
    path.addLine(to: point(0.69, 0.21))
    path.addCurve(to: point(0.80, 0.29), control1: point(0.75, 0.13), control2: point(0.86, 0.21))
    path.addLine(to: point(0.49, 0.76))
    path.addCurve(to: point(0.37, 0.76), control1: point(0.46, 0.81), control2: point(0.41, 0.81))
    path.closeSubpath()
    return path
  }
}

private struct DesktopCheckboxButtonStyle: ButtonStyle {
  let isOn: Bool
  let labelsHidden: Bool

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let metrics = DesktopCheckboxMetrics(env.controlSize)
    let side = metrics.side
    let muted = !env.isEnabled || env.inactiveDesktopControls
    let pressed = configuration.isPressed && env.isEnabled
    // On the window background the unselected face moves from 222 to
    // 200 in light appearance, and from 65 to 84 in dark appearance.
    let emptyFill = Color { scheme in
      scheme == .dark ? (1, 1, 1, pressed ? 0.19 : 0.10) : (0, 0, 0, pressed ? 0.187 : 0.098)
    }
    let indicator = ZStack {
      RoundedRectangle(cornerRadius: metrics.cornerRadius)
        .fill(isOn ? env.checkboxTint(pressed: pressed) : emptyFill)
        .frame(width: side, height: side)
      if isOn {
        DesktopCheckmark()
          .fill(muted ? Color.primary : Color.white)
          .frame(width: side, height: side)
      }
    }
    if labelsHidden {
      indicator
    } else {
      HStack(spacing: metrics.gap) {
        indicator
        configuration.label.font(env.font ?? DesktopButtonMetrics(env.controlSize).font)
      }
      .frame(minHeight: metrics.rowHeight)
    }
  }
}

public struct CheckboxToggleStyle: ToggleStyle {
  public init() {}

  @ViewBuilder public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    if env.drawsDesktopControls {
      // The indicator, gap and title share the same press tracking and action.
      let box = SemanticControlWrapper(
        semantic: SemanticControl(
          kind: "checkbox", boolValue: configuration.isOn,
          title: configuration.desktopTitle, tint: env.tint
        ),
        content: Button {
          configuration.isOn.toggle()
        } label: {
          configuration.label
        }
        .buttonStyle(DesktopCheckboxButtonStyle(
          isOn: configuration.isOn, labelsHidden: env.labelsHidden)),
        usesComposedContentOverride: true,
        boolAction: { configuration.isOn = $0 }
      )
      if env.labelsHidden {
        let side = DesktopCheckboxMetrics(env.controlSize).side
        box.frame(width: side, height: side)
      } else {
        box
      }
    } else if env.usesComposedToggle {
      composedCheckbox(configuration, env: env)
    } else {
      standardCheckbox(configuration, env: env)
    }
  }

  @ViewBuilder
  private func composedCheckbox(_ configuration: Configuration, env: EnvironmentValues) -> some View {
    let side: CGFloat = 16
    let cornerRadius: CGFloat = 4.5
    let controlTint = env.isEnabled ? env.iOS27ResolvedTint : env.inactiveSelection
    let indicator = ZStack {
      RoundedRectangle(cornerRadius: cornerRadius)
        .fill(
          configuration.isOn
            ? controlTint
            : Color { scheme in scheme == .dark ? (1, 1, 1, 0.10) : (0, 0, 0, 0.098) }
        )
        .frame(width: side, height: side)
      if configuration.isOn {
        DesktopCheckmark()
          .fill(env.isEnabled ? Color.white : Color.primary)
          .frame(width: side, height: side)
      }
    }
    let box = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "checkbox",
        boolValue: configuration.isOn,
        title: configuration.desktopTitle,
        tint: env.tint
      ),
      content: Button {
        configuration.isOn.toggle()
      } label: {
        if env.labelsHidden {
          indicator
        } else {
          HStack(alignment: .center, spacing: 8) {
            indicator
            configuration.label
          }
        }
      }
      .buttonStyle(.plain),
      usesComposedContentOverride: true,
      boolAction: { configuration.isOn = $0 }
    )
    if env.labelsHidden {
      box.frame(width: side, height: side)
    } else {
      box
    }
  }

  private func standardCheckbox(_ configuration: Configuration, env: EnvironmentValues) -> some View {
    let boxSize: CGFloat = env.horizontalSizeClass == .compact ? 28 : 16
    let controlTint = env.controlTint
    let box = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "checkbox",
        boolValue: configuration.isOn,
        title: configuration.desktopTitle,
        tint: env.tint
      ),
      content: Button {
        configuration.isOn.toggle()
      } label: {
        ZStack {
          RoundedRectangle(cornerRadius: 4)
            .fill(
              configuration.isOn
                ? controlTint
                : Color { scheme in scheme == .dark ? (1, 1, 1, 0.08) : (0, 0, 0, 0.06) }
            )
            .frame(width: boxSize, height: boxSize)
            .overlay {
              RoundedRectangle(cornerRadius: 4)
                .strokeBorder(
                  configuration.isOn
                    ? Color.clear
                    : Color { scheme in scheme == .dark ? (1, 1, 1, 0.24) : (0, 0, 0, 0.24) },
                  lineWidth: 1
                )
            }
          if configuration.isOn {
            Image(systemName: "checkmark")
              .font(.system(size: 10, weight: .bold))
              .foregroundStyle(.white)
          }
        }
      }
      .buttonStyle(.plain),
      usesComposedContentOverride: false,
      boolAction: { newValue in
        configuration.isOn = newValue
      }
    )

    return Group {
      if env.labelsHidden {
        box
      } else {
        HStack(alignment: .center, spacing: 8) {
          box
          VStack(alignment: .leading, spacing: 2) {
            configuration.label
          }
          .onTapGesture {
            configuration.isOn.toggle()
          }
        }
      }
    }
  }
}

public struct ButtonToggleStyle: ToggleStyle {
  public init() {}

  @ViewBuilder public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    if env.drawsDesktopControls {
      let button = Button {
        configuration.isOn.toggle()
      } label: {
        configuration.label
      }
      .buttonStyle(DesktopToggleButtonStyle(isOn: configuration.isOn))
      if configuration.desktopTitle.isEmpty {
        button
      } else {
        button.accessibilityLabel(configuration.desktopTitle)
      }
    } else if env.usesComposedToggle {
      let kind = resolvedIOS27ToggleButtonKind(in: env)
      if kind == .custom {
        Button {
          configuration.isOn.toggle()
        } label: {
          configuration.label
        }
        .environment(\.buttonToggleSelection, configuration.isOn)
      } else {
        let button = Button {
          configuration.isOn.toggle()
        } label: {
          configuration.label
        }
        .buttonStyle(IOS27ToggleButtonStyle(isOn: configuration.isOn, kind: kind))
        if configuration.desktopTitle.isEmpty {
          button
        } else {
          button.accessibilityLabel(configuration.desktopTitle)
        }
      }
    } else if env.horizontalSizeClass == .compact {
      if env.inheritedButtonStyle != nil {
        Button {
          configuration.isOn.toggle()
        } label: {
          configuration.label
        }
        .environment(\.buttonToggleSelection, configuration.isOn)
      } else if configuration.isOn {
        Button {
          configuration.isOn.toggle()
        } label: {
          configuration.label
        }
        .buttonStyle(.borderedProminent)
      } else {
        Button {
          configuration.isOn.toggle()
        } label: {
          configuration.label
        }
        .buttonStyle(.bordered)
      }
    } else {
      Button {
        configuration.isOn.toggle()
      } label: {
        configuration.label
          .font(.callout.weight(configuration.isOn ? .medium : .regular))
          .foregroundStyle(configuration.isOn && !env.inactiveDesktopControls ? Color.white : Color.primary)
          .padding(.horizontal, 10)
          .padding(.vertical, 2)
          .frame(minHeight: 24)
          .background(
            configuration.isOn
              ? (env.inactiveDesktopControls ? env.inactiveSelection : Color.accentColor)
              : Color { s in s == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.075) },
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(
                configuration.isOn
                  ? Color.clear
                  : Color { s in s == .dark ? (1, 1, 1, 0.09) : (0, 0, 0, 0.06) },
                lineWidth: 1
              )
          }
      }
      .buttonStyle(.plain)
    }
  }
}

extension ToggleStyle where Self == DefaultToggleStyle {
  public static var automatic: DefaultToggleStyle { DefaultToggleStyle() }
}
extension ToggleStyle where Self == SwitchToggleStyle {
  public static var `switch`: SwitchToggleStyle { SwitchToggleStyle() }
}
extension ToggleStyle where Self == CheckboxToggleStyle {
  public static var checkbox: CheckboxToggleStyle { CheckboxToggleStyle() }
}
extension ToggleStyle where Self == ButtonToggleStyle {
  public static var button: ButtonToggleStyle { ButtonToggleStyle() }
}

private enum ToggleStyleKey: EnvironmentKey {
  nonisolated(unsafe) static let defaultValue: (@MainActor (ToggleStyleConfiguration) -> AnyView)? = nil
}

extension EnvironmentValues {
  fileprivate var customToggleStyle: (@MainActor (ToggleStyleConfiguration) -> AnyView)? {
    get { self[ToggleStyleKey.self] }
    set { self[ToggleStyleKey.self] = newValue }
  }
}

extension View {
  public func toggleStyle<S: ToggleStyle>(_ style: S) -> some View {
    environment(\.customToggleStyle) { config in
      AnyView(style.makeBody(configuration: config))
    }
  }
}

public struct Toggle<Label: View>: View {
  let isOn: Binding<Bool>
  let label: Label
  @Environment(\.customToggleStyle) private var customStyle

  public init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
    self.isOn = isOn
    self.label = label()
  }

  public init(_ titleKey: LocalizedStringKey, isOn: Binding<Bool>) where Label == Text {
    self.isOn = isOn
    self.label = Text(titleKey)
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, isOn: Binding<Bool>) where Label == Text {
    self.isOn = isOn
    self.label = Text(verbatim: String(title))
  }

  public init(_ titleKey: LocalizedStringKey, systemImage: String, isOn: Binding<Bool>)
  where Label == CrossSwiftUIRuntime.Label<Text, Image> {
    self.isOn = isOn
    self.label = CrossSwiftUIRuntime.Label(titleKey, systemImage: systemImage)
  }

  private func makeConfiguration() -> ToggleStyleConfiguration {
    var config = ToggleStyleConfiguration(label: AnyView(label), isOn: isOn)
    if EnvironmentValues.current.usesComposedToggle, let text = label as? Text {
      config.desktopTitle = text.localizedKey?.resolved(tableName: text.localizedTableName) ?? text.content
    }
    return config
  }

  public var body: some View {
    let config = makeConfiguration()
    if let customStyle {
      customStyle(config)
    } else {
      DefaultToggleStyle().makeBody(configuration: config)
    }
  }
}

// MARK: - Picker & PickerStyle

public enum PickerStyleKind: Sendable {
  case menu, segmented, inline, radioGroup, wheel
}

public struct PickerStyle: Sendable {
  let kind: PickerStyleKind
  public static let automatic = PickerStyle(kind: .menu)
  public static let menu = PickerStyle(kind: .menu)
  public static let segmented = PickerStyle(kind: .segmented)
  public static let inline = PickerStyle(kind: .inline)
  public static let radioGroup = PickerStyle(kind: .radioGroup)
  public static let wheel = PickerStyle(kind: .wheel)
}

private enum PickerStyleKey: EnvironmentKey {
  static let defaultValue: PickerStyle = .automatic
}

extension EnvironmentValues {
  fileprivate var pickerStyle: PickerStyle {
    get { self[PickerStyleKey.self] }
    set { self[PickerStyleKey.self] = newValue }
  }
}

extension View {
  public func pickerStyle(_ style: PickerStyle) -> some View {
    environment(\.pickerStyle, style)
  }
}

private struct ExtractedOption {
  let tag: AnyHashable
  let title: String
}

@MainActor
private func extractTaggedOptions<C: View>(from content: C) -> [ExtractedOption] {
  // Picker options are always extracted eagerly even when the Picker itself is
  // hosted inside a virtualized List or LazyVStack; otherwise ForEach inside
  // the Picker content would emit an empty .virtualList placeholder node.
  let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
  let savedLazyKey = EnvironmentValues.current.lazyStackKey
  let savedDecorator = EnvironmentValues.current.nativeVirtualRowDecorator
  EnvironmentValues.current.lazyContainerContext = nil
  EnvironmentValues.current.lazyStackKey = nil
  EnvironmentValues.current.nativeVirtualRowDecorator = nil
  defer {
    EnvironmentValues.current.lazyContainerContext = savedLazyCtx
    EnvironmentValues.current.lazyStackKey = savedLazyKey
    EnvironmentValues.current.nativeVirtualRowDecorator = savedDecorator
  }
  let tree = withDetachedViewPath { _render(content, path: $0) }
  var results: [ExtractedOption] = []
  func walk(_ el: Element) {
    if let tag = el.tagValue ?? el.explicitID {
      let t = el.firstNonEmptyText
      if !t.isEmpty || el.tagValue != nil {
        results.append(ExtractedOption(tag: tag, title: t))
        return
      }
    }
    for c in el.children { walk(c) }
  }
  walk(tree)
  return results
}

// The native desktop segmented picker gives every item the ideal width
// of the longest label, then contracts uniformly under a smaller proposal.
private struct DesktopSegmentLayout: Layout {
  let height: CGFloat
  let inset: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard !subviews.isEmpty else { return .zero }
    let labelWidth = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
    let natural = (labelWidth + 2 * inset) * CGFloat(subviews.count)
    return CGSize(width: min(natural, max(0, proposal.width ?? natural)), height: height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard !subviews.isEmpty else { return }
    let width = bounds.width / CGFloat(subviews.count)
    for (index, item) in subviews.enumerated() {
      item.place(
        at: CGPoint(x: bounds.minX + CGFloat(index) * width, y: bounds.minY),
        proposal: ProposedViewSize(width: width, height: height))
    }
  }
}

private struct DesktopPickerMetrics {
  let font: Font
  let segmentHeight: CGFloat
  let inset: CGFloat
  let diameter: CGFloat
  let radioSpacing: CGFloat

  // NSHostingView intrinsic sizes, see scripts/gallery/pickerMetrics.swift.
  init(_ size: ControlSize) {
    let button = DesktopButtonMetrics(size)
    font = button.font
    segmentHeight = size == .mini ? 16 : button.height
    inset = button.horizontal
    switch size {
    case .mini: (diameter, radioSpacing) = (11, 6)
    case .small: (diameter, radioSpacing) = (14, 7)
    case .regular: (diameter, radioSpacing) = (16, 6.4)
    case .large, .extraLarge: (diameter, radioSpacing) = (18, 6)
    }
  }

  static func selection(_ environment: EnvironmentValues) -> Color {
    if !environment.isEnabled || environment.inactiveDesktopControls {
      return Color.primary.opacity(0.22)
    }
    return environment.desktopSelectionTint
  }
}

private struct _DesktopMenuPickerLabelLayout: _FillsHintingLayoutBridge {
  let optionTitles: [String]
  let spacing: Double

  var translatesWithBounds: Bool { true }

  func fills(horizontal: Bool) -> Bool? { false }

  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    guard children.count == 2 else { return .zero }
    let title = engine.measure(children[0], .unspecified)
    let indicator = engine.measure(children[1], .unspecified)
    // Size to the widest option using the same font and measurer as the
    // selected text. A shorter selection should never move the indicator.
    var widest = title.width
    var props = children[0].props
    let selected = props.text
    for option in optionTitles where option != selected {
      props.text = option
      let probe = Element(kind: .text, props: props)
      widest = max(widest, engine.measure(probe, .unspecified).width)
    }
    let ideal = widest + spacing + indicator.width
    return CGSize(
      width: min(ideal, max(0, proposal.width ?? .infinity)),
      height: max(title.height, indicator.height))
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    guard children.count == 2 else { return children.map { _ in bounds } }
    let title = engine.measure(children[0], .unspecified)
    let indicator = engine.measure(children[1], .unspecified)
    let arrowWidth = min(bounds.width, indicator.width)
    let textWidth = min(title.width, max(0, bounds.width - arrowWidth - spacing))
    func centered(x: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
      let h = min(bounds.height, height)
      return CGRect(x: x, y: bounds.midY - h / 2, width: width, height: h)
    }
    return [
      centered(x: bounds.minX, width: textWidth, height: title.height),
      centered(x: bounds.maxX - arrowWidth, width: arrowWidth, height: indicator.height),
    ]
  }
}

private struct _DesktopMenuPickerLabel: View, _PrimitiveView {
  typealias Body = Never
  let selectedTitle: String
  let optionTitles: [String]
  let font: Font
  let spacing: Double

  var body: Never { fatalError("_DesktopMenuPickerLabel is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let titleElement = _render(
      Text(verbatim: selectedTitle)
        .font(font)
        .lineLimit(1),
      path: path.appending(index: 0)
    )
    let indicatorElement = _render(
      Image(systemName: "chevron.up.chevron.down")
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(Color.primary.opacity(0.75))
        .frame(width: 12, height: 14),
      path: path.appending(index: 1)
    )
    var el = Element(kind: .customLayout, children: [titleElement, indicatorElement])
    el.layout = _DesktopMenuPickerLabelLayout(
      optionTitles: optionTitles,
      spacing: spacing
    )
    return el
  }
}

private enum IOS27FormMenuPickerMetrics {
  static let labelFont: Font = .system(size: 17)
  static let valueFont: Font = .system(size: 17)
  static let labelSpacing: Double = 8
  static let valueChevronSpacing: Double = 2
  static let minimumChevronSize: CGFloat = 12
}

private struct IOS27FormMenuPickerButtonStyle: ButtonStyle {
  let isExpanded: Bool

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let isEnabled = env.isEnabled
    let isActive = isEnabled && (configuration.isPressed || isExpanded)
    let foreground = isEnabled
      ? MobileButtonPalette.tint(env.tint)
      : MobileButtonPalette.borderlessDisabledForeground
    configuration.label
      .foregroundStyle(foreground)
      .opacity(isActive ? 0.45 : 1.0)
      .contentShape(Rectangle())
  }
}

public struct Picker<Label: View, SelectionValue: Hashable, Content: View>: View {
  let selection: Binding<SelectionValue>
  let label: Label
  let content: Content
  @State private var menuExpanded = false
  @Environment(\.pickerStyle) private var style
  @Environment(\.labelsHidden) private var labelsHidden

  public init(
    selection: Binding<SelectionValue>,
    @ViewBuilder content: () -> Content,
    @ViewBuilder label: () -> Label
  ) {
    self.selection = selection
    self.content = content()
    self.label = label()
  }

  public init(
    _ titleKey: LocalizedStringKey,
    selection: Binding<SelectionValue>,
    @ViewBuilder content: () -> Content
  ) where Label == Text {
    self.selection = selection
    self.content = content()
    self.label = Text(titleKey)
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(
    _ title: S,
    selection: Binding<SelectionValue>,
    @ViewBuilder content: () -> Content
  ) where Label == Text {
    self.selection = selection
    self.content = content()
    self.label = Text(verbatim: String(title))
  }

  private func desktopSegments(_ options: [ExtractedOption], selected: Int) -> some View {
    let env = EnvironmentValues.current
    let metrics = DesktopPickerMetrics(env.controlSize)
    // A deactivated segment keeps the standard label foreground. The
    // track changes from 227 to 199 in light mode and from 60 to 84 in dark.
    let inactive = env.inactiveDesktopControls && env.isEnabled
    let fill = inactive
      ? (env.colorScheme == .dark ? Color.white : Color.black).opacity(0.123)
      : DesktopPickerMetrics.selection(env)
    let shape = RoundedRectangle(cornerRadius: min(6, metrics.segmentHeight / 3), style: .continuous)
    return DesktopSegmentLayout(height: metrics.segmentHeight, inset: metrics.inset) {
      ForEach(Array(options.enumerated()), id: \.offset) { index, option in
        let chosen = index == selected
        Button {
          if let value = option.tag.base as? SelectionValue { selection.wrappedValue = value }
        } label: {
          Text(verbatim: option.title)
            .font(metrics.font)
            .foregroundStyle(chosen && !inactive ? Color.white : Color.primary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: metrics.segmentHeight)
            .background(chosen ? fill : Color.clear, in: shape)
            .overlay(alignment: .trailing) {
              if index + 1 < options.count && !chosen && index + 1 != selected {
                Color.primary.opacity(0.25).frame(width: 1, height: metrics.segmentHeight - 10)
              }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
      }
    }
    .background(DesktopButtonMetrics.background(enabled: env.isEnabled), in: shape)
  }

  private func desktopRadios(_ options: [ExtractedOption], current: AnyHashable) -> some View {
    let env = EnvironmentValues.current
    let metrics = DesktopPickerMetrics(env.controlSize)
    let diameter = metrics.diameter
    let tint = DesktopPickerMetrics.selection(env)
    let neutral = Color { scheme in
      scheme == .dark ? (1, 1, 1, 0.10) : (0, 0, 0, 0.10)
    }
    return VStack(alignment: .leading, spacing: metrics.radioSpacing) {
      ForEach(Array(options.enumerated()), id: \.offset) { _, option in
        let selected = option.tag == current
        Button {
          if let value = option.tag.base as? SelectionValue { selection.wrappedValue = value }
        } label: {
          HStack(spacing: 5) {
            Circle().fill(selected ? tint : neutral)
              .frame(width: diameter, height: diameter)
              .overlay {
                if selected {
                  Circle().fill(Color.white).frame(width: diameter / 3, height: diameter / 3)
                }
              }
            Text(verbatim: option.title).font(metrics.font).foregroundStyle(Color.primary)
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
      }
    }
  }

  private func iOS27FormMenuControl(
    options: [ExtractedOption],
    currentKey: AnyHashable,
    selectedIdx: Int,
    selectedTitle: String,
    pickerTitle: String,
    env: EnvironmentValues,
    onSelect: @escaping (Int) -> Void
  ) -> some View {
    let valueFont = env.font ?? IOS27FormMenuPickerMetrics.valueFont
    let chevronSize = max(IOS27FormMenuPickerMetrics.minimumChevronSize, valueFont.size)
    let resolvedAccessibilityLabel = pickerTitle.isEmpty ? selectedTitle : pickerTitle
    let resolvedTint = MobileButtonPalette.tint(env.tint).resolved(in: env.colorScheme)
    let expandedBinding = Binding<Bool>(
      get: { env.isEnabled && menuExpanded },
      set: { menuExpanded = env.isEnabled ? $0 : false }
    )

    let trigger = TransformView(
      content: Button {
        guard env.isEnabled, !options.isEmpty else { return }
        menuExpanded.toggle()
      } label: {
        HStack(alignment: .center, spacing: IOS27FormMenuPickerMetrics.valueChevronSpacing) {
          Text(verbatim: selectedTitle)
            .font(valueFont)
            .lineLimit(1)
          Image(systemName: "chevron.up.chevron.down")
            .font(.system(size: chevronSize, weight: .semibold))
            .accessibilityHidden(true)
        }
      }
      .buttonStyle(IOS27FormMenuPickerButtonStyle(isExpanded: env.isEnabled && menuExpanded))
      .focusable(env.isEnabled)
      .accessibilityLabel(resolvedAccessibilityLabel)
      .accessibilityAddTraits(.isButton)
    ) { element in
      if element.props.accessibilityValue.isEmpty && !selectedTitle.isEmpty {
        element.props.accessibilityValue = selectedTitle
      }
    }

    let menuContent = TransformView(
      content: trigger._menuPopover(isPresented: expandedBinding, arrowEdge: .top) {
        VStack(alignment: .leading, spacing: 2) {
          ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
            let isSelected = opt.tag == currentKey
            Button {
              guard env.isEnabled else { return }
              if let typed = opt.tag.base as? SelectionValue {
                selection.wrappedValue = typed
              }
              menuExpanded = false
            } label: {
              HStack(spacing: 8) {
                Image(systemName: "checkmark")
                  .font(.system(size: 11, weight: .semibold))
                  .frame(width: 12, height: 12)
                  .opacity(isSelected ? 1 : 0)
                  .accessibilityHidden(true)
                Text(verbatim: opt.title)
                  .font(.callout)
                  .lineLimit(1)
              }
            }
            .buttonStyle(_MenuRowButtonStyle(isSelected: isSelected, role: nil))
            .accessibilityLabel(opt.title)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
          }
        }
        ._menuPopupChrome()
      }
    ) { element in
      if element.props.accessibilityLabel.isEmpty && !resolvedAccessibilityLabel.isEmpty {
        element.props.accessibilityLabel = resolvedAccessibilityLabel
      }
      if element.props.accessibilityValue.isEmpty && !selectedTitle.isEmpty {
        element.props.accessibilityValue = selectedTitle
      }
    }

    return SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "menu",
        intValue: selectedIdx,
        items: options.map(\.title),
        title: selectedTitle,
        styleName: "menu",
        tint: resolvedTint
      ),
      content: menuContent,
      usesComposedContentOverride: true,
      dimsWhenDisabled: false,
      intAction: onSelect
    )
  }

  public var body: some View {
    let env = EnvironmentValues.current
    let options = extractTaggedOptions(from: content)
    let currentKey = AnyHashable(selection.wrappedValue)
    let selectedIdx = options.firstIndex(where: { $0.tag == currentKey }) ?? 0
    let selectedTitle = options.first(where: { $0.tag == currentKey })?.title
      ?? String(describing: selection.wrappedValue)
    let pickerTitle = (label as? Text)?.resolvedContent(in: env) ?? ""
    let usesIOS27InlineWheel =
      style.kind == .inline && env.usesIOS27InlineWheelPicker(inFormStyle: env.formStyleKind != nil)
    let isIOS27FormMenuPicker =
      style.kind == .menu
      && env.inIOS27GroupedForm
      && env.inGroupedForm
      && env.usesConfiguredIOS27Appearance
      && !env.usesNativeDefaultButton
    let selectOptionAt: (Int) -> Void = { idx in
      guard env.isEnabled, idx >= 0, idx < options.count else { return }
      if let typed = options[idx].tag.base as? SelectionValue {
        selection.wrappedValue = typed
      }
    }

    let control = Group {
      switch style.kind {
      case .segmented:
        if env.usesIOS27SegmentedPicker {
          IOS27SegmentedPickerView(
            items: options.map(\.title),
            selectedIndex: selectedIdx,
            pickerTitle: pickerTitle,
            selectedTitle: selectedTitle,
            onSelect: selectOptionAt
          )
        } else {
          let ctrlSize = env.controlSize
          #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
          let segMinHeight: CGFloat = 40
          let segHPad: CGFloat = 10
          let segVPad: CGFloat = 4
          #else
          let segMinHeight: CGFloat =
            switch ctrlSize {
            case .large, .extraLarge: 28
            case .small: 20
            case .mini: 18
            case .regular: 24
            }
          let segHPad: CGFloat =
            switch ctrlSize {
            case .large, .extraLarge: 12
            case .small, .mini: 8
            case .regular: 10
            }
          let segVPad: CGFloat =
            switch ctrlSize {
            case .large, .extraLarge: 3
            case .small, .mini, .regular: 1
            }
          #endif
          SemanticControlWrapper(
            semantic: SemanticControl(
              kind: "segmented",
              intValue: selectedIdx,
              items: options.map(\.title),
              tint: env.tint
            ),
            content: env.drawsDesktopControls
              ? AnyView(desktopSegments(options, selected: selectedIdx))
              : AnyView(
                HStack(spacing: 2) {
                  ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                    let isSelected = opt.tag == currentKey
                    Button {
                      if let typed = opt.tag.base as? SelectionValue {
                        selection.wrappedValue = typed
                      }
                    } label: {
                      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
                      Text(verbatim: opt.title)
                        .font(.callout.weight(isSelected ? .medium : .regular))
                        .lineLimit(1)
                        .padding(.horizontal, segHPad)
                        .padding(.vertical, segVPad)
                        .frame(maxWidth: .infinity, minHeight: segMinHeight - 4)
                        .background(
                          isSelected
                            ? Color { s in s == .dark ? (1, 1, 1, 0.16) : (1, 1, 1, 0.92) }
                            : Color.clear,
                          in: RoundedRectangle(cornerRadius: 5)
                        )
                      #else
                      ZStack {
                        // Reserve medium-weight width so switching segments never shifts outer bounds.
                        Text(verbatim: opt.title)
                          .font(.callout.weight(.medium))
                          .lineLimit(1)
                          .opacity(0)
                          .accessibilityHidden(true)
                        Text(verbatim: opt.title)
                          .font(.callout.weight(isSelected ? .medium : .regular))
                          .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                          .lineLimit(1)
                      }
                      .padding(.horizontal, segHPad)
                      .padding(.vertical, segVPad)
                      .frame(minHeight: segMinHeight - 4)
                      .background(
                        isSelected
                          ? Color { s in s == .dark ? (1, 1, 1, 0.18) : (1, 1, 1, 0.98) }
                          : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                      )
                      .shadow(
                        color: isSelected ? Color.black.opacity(0.09) : Color.clear,
                        radius: isSelected ? 1.5 : 0,
                        x: 0,
                        y: isSelected ? 0.5 : 0
                      )
                      #endif
                    }
                    .buttonStyle(.plain)
                  }
                }
                .padding(2)
                .frame(minHeight: segMinHeight)
                .background(
                  Color { s in s == .dark ? (1, 1, 1, 0.08) : (0, 0, 0, 0.065) },
                  in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                )
                .overlay {
                  RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(
                      Color { s in s == .dark ? (1, 1, 1, 0.07) : (0, 0, 0, 0.05) },
                      lineWidth: 1
                    )
                }
              ),
            intAction: { idx in
              guard idx >= 0, idx < options.count else { return }
              if let typed = options[idx].tag.base as? SelectionValue {
                selection.wrappedValue = typed
              }
            }
          )
        }

      case .wheel:
        WheelPickerView(
          items: options.map(\.title),
          selectedIndex: selectedIdx,
          pickerTitle: pickerTitle,
          selectedTitle: selectedTitle,
          metrics: .standard,
          onSelect: selectOptionAt
        )

      case .inline, .radioGroup:
        if usesIOS27InlineWheel {
          WheelPickerView(
            items: options.map(\.title),
            selectedIndex: selectedIdx,
            pickerTitle: pickerTitle,
            selectedTitle: selectedTitle,
            metrics: .ios27Inline,
            onSelect: selectOptionAt
          )
        } else if env.drawsDesktopControls {
          desktopRadios(options, current: currentKey)
        } else {
          VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
              let isSelected = opt.tag == currentKey
              Button {
                if let typed = opt.tag.base as? SelectionValue {
                  selection.wrappedValue = typed
                }
              } label: {
                HStack(spacing: 8) {
                  ZStack {
                    Circle()
                      .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.3), lineWidth: 1.5)
                      .frame(width: 14, height: 14)
                    if isSelected {
                      Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                    }
                  }
                  Text(verbatim: opt.title).font(.body)
                }
              }
              .buttonStyle(.plain)
            }
          }
        }

      case .menu:
        if isIOS27FormMenuPicker {
          iOS27FormMenuControl(
            options: options,
            currentKey: currentKey,
            selectedIdx: selectedIdx,
            selectedTitle: selectedTitle,
            pickerTitle: pickerTitle,
            env: env,
            onSelect: selectOptionAt
          )
        } else {
          let isDesktopMenu = env.drawsDesktopControls
          let optionTitles = options.map(\.title)
          let titleFont = env.font ?? .callout
          let menuSpacing: Double =
            switch env.controlSize {
            case .mini: 8
            case .small: 12
            case .regular, .large, .extraLarge: 16
            }
          SemanticControlWrapper(
            semantic: SemanticControl(
              kind: "menu",
              intValue: selectedIdx,
              items: optionTitles,
              title: selectedTitle,
              tint: env.tint
            ),
            content: Button {
              menuExpanded.toggle()
            } label: {
              if isDesktopMenu {
                _DesktopMenuPickerLabel(
                  selectedTitle: selectedTitle,
                  optionTitles: optionTitles,
                  font: titleFont,
                  spacing: menuSpacing
                )
              } else {
                HStack(spacing: 6) {
                  Text(verbatim: selectedTitle)
                    .font(titleFont)
                    .lineLimit(1)
                  Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                }
              }
            }
            .buttonStyle(_MenuPickerButtonStyle(isExpanded: menuExpanded, hasIndicator: false))
            ._menuPopover(isPresented: $menuExpanded, arrowEdge: .top) {
              VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                  let isSelected = opt.tag == currentKey
                  Button {
                    if let typed = opt.tag.base as? SelectionValue {
                      selection.wrappedValue = typed
                    }
                    menuExpanded = false
                  } label: {
                    HStack(spacing: 8) {
                      Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 12, height: 12)
                        .opacity(isSelected ? 1 : 0)
                      Text(verbatim: opt.title)
                        .font(.callout)
                        .lineLimit(1)
                    }
                  }
                  .buttonStyle(_MenuRowButtonStyle(isSelected: isSelected, role: nil))
                }
              }
              ._menuPopupChrome()
            },
            intAction: { idx in
              guard idx >= 0, idx < options.count else { return }
              if let typed = options[idx].tag.base as? SelectionValue {
                selection.wrappedValue = typed
              }
            }
          )
        }
      }
    }

    let mobileSegmented = style.kind == .segmented && !env.drawsDesktopControls
    if labelsHidden || style.kind == .wheel || usesIOS27InlineWheel || mobileSegmented {
      control
    } else if isIOS27FormMenuPicker {
      HStack(alignment: .center, spacing: 0) {
        VStack(alignment: .leading, spacing: 2) {
          label
        }
        .font(env.font ?? IOS27FormMenuPickerMetrics.labelFont)
        Spacer(minLength: IOS27FormMenuPickerMetrics.labelSpacing)
        control
      }
      .frame(maxWidth: .infinity)
    } else if env.drawsDesktopControls && (style.kind != .menu || !env.inGroupedForm) {
      let radio = style.kind == .inline || style.kind == .radioGroup
      let metrics = DesktopPickerMetrics(env.controlSize)
      HStack(alignment: radio ? .top : .center, spacing: 8) {
        label.font(metrics.font).frame(height: radio ? metrics.diameter : nil)
        control
      }
    } else {
      HStack(alignment: .center, spacing: 0) {
        VStack(alignment: .leading, spacing: 2) {
          label
        }
        Spacer(minLength: 8)
        control
      }
      .frame(maxWidth: .infinity)
    }
  }
}

// MARK: - Slider & Stepper

private struct DesktopSliderStyle {
  static let height: CGFloat = 16
  static let thumbWidth: CGFloat = 20
  static let thumbHeight: CGFloat = 16
  static let trackHeight: CGFloat = 6

  let track: Color
  let fill: Color
  let tick: Color
  let thumb: Color
  let thumbBorder: Color
  let thumbShadow: Color

  init(_ env: EnvironmentValues) {
    let dark = env.colorScheme == .dark
    let neutral: Double = dark ? 1 : 0
    let enabled = env.isEnabled
    let inactive = env.inactiveDesktopControls
    // Translucent macOS 27 track/fill alphas calibrated over black (#000000) and white (#FFFFFF).
    track = Color(white: neutral, opacity: 25.0 / 255.0)
    if !enabled {
      fill = Color(white: neutral, opacity: (inactive ? 16.0 : 11.5) / 230.0)
    } else if inactive {
      fill = Color(white: neutral, opacity: 33.0 / 230.0)
    } else {
      fill = env.desktopSelectionTint.resolved(in: env.colorScheme)
    }
    tick = Color(white: neutral, opacity: enabled ? 0.25 : 0.14)
    thumb = Color.white.opacity(enabled ? 1 : 0.45)
    thumbBorder = Color.black.opacity(enabled ? 0.14 : 0.08)
    thumbShadow = Color.black.opacity(enabled ? 0.18 : 0.08)
  }
}

extension EnvironmentValues {
  var usesComposedIOS27Slider: Bool {
    usesConfiguredIOS27Appearance && !usesNativeDefaultButton
  }
}

struct IOS27SliderStyle {
  static let height: CGFloat = 24
  static let thumbWidth: CGFloat = 38
  static let thumbHeight: CGFloat = 24
  static let trackHeight: CGFloat = 6
  static let thumbCornerRadius: CGFloat = 12

  let track: Color
  let fill: Color
  let thumb: Color
  let thumbShadow: Color
  let thumbShadowRadius: CGFloat
  let thumbShadowY: CGFloat

  init(_ env: EnvironmentValues) {
    let dark = env.colorScheme == .dark
    let enabled = env.isEnabled
    track = Color(
      red: 0.471,
      green: 0.471,
      blue: 0.502,
      opacity: enabled ? (dark ? 0.36 : 0.20) : (dark ? 0.20 : 0.12)
    )
    let resolvedTint = MobileButtonPalette.tint(env.tint).resolved(in: env.colorScheme)
    fill = enabled ? resolvedTint : resolvedTint.opacity(dark ? 0.45 : 0.42)
    thumb = enabled ? Color.white : (dark ? Color(white: 0.5) : Color.white)
    thumbShadow = Color.black.opacity(
      enabled ? (dark ? 0.32 : 0.16) : (dark ? 0.20 : 0.10)
    )
    thumbShadowRadius = enabled ? 7 : 5.5
    thumbShadowY = enabled ? 1.5 : 1.0
  }
}

public struct Slider<Label: View, ValueLabel: View>: View {
  let value: Binding<Double>
  let bounds: ClosedRange<Double>
  let step: Double?
  let onEditingChanged: (Bool) -> Void
  let label: Label
  let minLabel: ValueLabel
  let maxLabel: ValueLabel
  @Environment(\.labelsHidden) private var labelsHidden

  public init<V: BinaryFloatingPoint>(
    value: Binding<V>,
    in bounds: ClosedRange<V> = 0...1,
    step: V.Stride? = nil,
    @ViewBuilder label: () -> Label,
    @ViewBuilder minimumValueLabel: () -> ValueLabel,
    @ViewBuilder maximumValueLabel: () -> ValueLabel,
    onEditingChanged: @escaping (Bool) -> Void = { _ in }
  ) where V.Stride: BinaryFloatingPoint {
    self.value = Binding(
      get: { Double(value.wrappedValue) },
      set: { value.wrappedValue = V($0) }
    )
    self.bounds = Double(bounds.lowerBound)...Double(bounds.upperBound)
    self.step = step.map { Double($0) }
    self.onEditingChanged = onEditingChanged
    self.label = label()
    self.minLabel = minimumValueLabel()
    self.maxLabel = maximumValueLabel()
  }

  public init<V: BinaryFloatingPoint>(
    value: Binding<V>,
    in bounds: ClosedRange<V> = 0...1,
    step: V.Stride? = nil,
    @ViewBuilder label: () -> Label,
    onEditingChanged: @escaping (Bool) -> Void = { _ in }
  ) where ValueLabel == EmptyView, V.Stride: BinaryFloatingPoint {
    self.init(
      value: value, in: bounds, step: step, label: label,
      minimumValueLabel: { EmptyView() }, maximumValueLabel: { EmptyView() },
      onEditingChanged: onEditingChanged
    )
  }

  public init<V: BinaryFloatingPoint>(
    value: Binding<V>,
    in bounds: ClosedRange<V> = 0...1,
    step: V.Stride? = nil,
    onEditingChanged: @escaping (Bool) -> Void = { _ in }
  ) where Label == EmptyView, ValueLabel == EmptyView, V.Stride: BinaryFloatingPoint {
    self.init(
      value: value, in: bounds, step: step, label: { EmptyView() },
      minimumValueLabel: { EmptyView() }, maximumValueLabel: { EmptyView() },
      onEditingChanged: onEditingChanged
    )
  }

  public var body: some View {
    let span = max(1e-9, bounds.upperBound - bounds.lowerBound)
    let fraction = min(1, max(0, (value.wrappedValue - bounds.lowerBound) / span))
    let env = EnvironmentValues.current
    let desktop = env.drawsDesktopControls
    let ios27 = env.usesComposedIOS27Slider
    let usesComposed = desktop || ios27
    let enabled = env.isEnabled
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    let platformSliderHeight: CGFloat = 40
    #else
    let platformSliderHeight: CGFloat = desktop ? DesktopSliderStyle.height : 20
    #endif
    let sliderHeight: CGFloat = ios27 ? IOS27SliderStyle.height : platformSliderHeight
    let desktopStyle = desktop ? DesktopSliderStyle(env) : nil
    let ios27Style = ios27 ? IOS27SliderStyle(env) : nil
    let controlTint = env.controlTint
    let thumbW: CGFloat = desktop
      ? DesktopSliderStyle.thumbWidth
      : (ios27 ? IOS27SliderStyle.thumbWidth : 14)
    let thumbH: CGFloat = desktop
      ? DesktopSliderStyle.thumbHeight
      : (ios27 ? IOS27SliderStyle.thumbHeight : 14)
    let trackH: CGFloat = desktop
      ? DesktopSliderStyle.trackHeight
      : (ios27 ? IOS27SliderStyle.trackHeight : 4)
    let minSliderWidth: CGFloat = ios27 ? IOS27SliderStyle.thumbWidth : 120
    let semanticTitle: String = {
      guard usesComposed, let text = label as? Text else { return "" }
      return text.resolvedContent(in: env)
    }()
    let tickCount: Int = {
      guard desktop, let step, step > 0 else { return 0 }
      let count = Int((span / step).rounded())
      return (count >= 2 && count <= 40) ? count : 0
    }()
    let snappedValue: (Double) -> Double = { rawValue in
      var raw = rawValue
      if let step, step > 0 {
        raw = bounds.lowerBound + ((raw - bounds.lowerBound) / step).rounded() * step
      }
      return min(bounds.upperBound, max(bounds.lowerBound, raw))
    }
    let sliderBar = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "slider",
        doubleValue: value.wrappedValue,
        minValue: bounds.lowerBound,
        maxValue: bounds.upperBound,
        stepValue: step ?? 0,
        title: semanticTitle,
        tint: env.tint
      ),
      content: GeometryReader { geo in
        let w = max(1, geo.size.width)
        let travel = max(0, w - thumbW)
        let thumbX = max(0, min(travel, travel * CGFloat(fraction)))
        let activeFillW = fraction > 0 ? min(w, max(trackH, thumbX + thumbW * 0.5)) : 0
        ZStack(alignment: .leading) {
          Capsule()
            .fill(desktopStyle?.track ?? ios27Style?.track ?? Color.primary.opacity(0.15))
            .frame(height: trackH)
          if tickCount > 0, let desktopStyle {
            HStack(spacing: 0) {
              ForEach(0...tickCount, id: \.self) { idx in
                if idx > 0 { Spacer(minLength: 0) }
                Circle()
                  .fill(desktopStyle.tick)
                  .frame(width: 2, height: 2)
              }
            }
            .padding(.horizontal, thumbW * 0.5 - 1)
            .offset(y: 6.5)
            .allowsHitTesting(false)
          }
          if !usesComposed || fraction > 0 {
            Capsule()
              .fill(desktopStyle?.fill ?? ios27Style?.fill ?? controlTint)
              .frame(width: usesComposed ? activeFillW : w * CGFloat(fraction), height: trackH)
          }
          if let ios27Style {
            RoundedRectangle(cornerRadius: IOS27SliderStyle.thumbCornerRadius, style: .continuous)
              .fill(ios27Style.thumb)
              .frame(width: thumbW, height: thumbH)
              .shadow(
                color: ios27Style.thumbShadow,
                radius: ios27Style.thumbShadowRadius,
                x: 0,
                y: ios27Style.thumbShadowY
              )
              .offset(x: thumbX)
          } else {
            Capsule()
              .fill(desktopStyle?.thumb ?? Color.white)
              .frame(width: thumbW, height: thumbH)
              .overlay {
                Capsule().strokeBorder(
                  desktopStyle?.thumbBorder ?? Color.black.opacity(0.20),
                  lineWidth: desktop ? 0.5 : 1
                )
              }
              .shadow(
                color: desktopStyle?.thumbShadow ?? Color.black.opacity(0),
                radius: desktop ? 2 : 0,
                x: 0,
                y: desktop ? 0.5 : 0
              )
              .offset(x: thumbX)
          }
        }
        .frame(height: sliderHeight)
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { drag in
              guard enabled else { return }
              onEditingChanged(true)
              let f = travel > 0
                ? min(1, max(0, Double((drag.location.x - thumbW * 0.5) / travel)))
                : 0
              value.wrappedValue = snappedValue(bounds.lowerBound + f * span)
            }
            .onEnded { _ in
              guard enabled else { return }
              onEditingChanged(false)
            }
        )
      }
      .frame(
        minWidth: minSliderWidth,
        idealWidth: 160,
        maxWidth: .infinity,
        minHeight: sliderHeight,
        maxHeight: sliderHeight
      ),
      usesComposedContentOverride: usesComposed,
      dimsWhenDisabled: !usesComposed,
      doubleAction: { newValue, ended in
        guard enabled else { return }
        if !ended { onEditingChanged(true) }
        value.wrappedValue = snappedValue(newValue)
        if ended { onEditingChanged(false) }
      }
    )
    let trackControl = HStack(spacing: 8) {
      minLabel
      sliderBar
      maxLabel
    }

    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    // A mobile slider displays the endpoint labels, never an extra title column.
    trackControl
    #else
    if ios27 || labelsHidden || Label.self == EmptyView.self {
      trackControl
    } else {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) { label }
        Spacer(minLength: 12)
        trackControl
      }
    }
    #endif
  }
}

private enum IOS27StepperMetrics {
  static let pillWidth: CGFloat = 93
  static let height: CGFloat = 32
  static let dividerWidth: CGFloat = 1
  static let dividerHeight: CGFloat = 18
  static let segmentWidth: CGFloat = (pillWidth - dividerWidth) * 0.5
  static let cornerRadius: CGFloat = height * 0.5
  static let glyphSize: CGFloat = 14
  static let glyphStrokeWidth: CGFloat = 1.8
  static let labelSpacing: Double = 8
  static let defaultLabelFont: Font = .system(size: 17)

  static func labelFont(in env: EnvironmentValues) -> Font {
    IOS27TextFieldMetrics.scaledFont(defaultLabelFont, dynamicTypeSize: env.dynamicTypeSize)
  }
}

private enum IOS27StepperPalette {
  /// Neutral tertiary system fill (`#EEEEEF` over white, `#121213` over black).
  static let pillBackground = Color { scheme in
    if scheme == .dark {
      return (r: 118.0 / 255.0, g: 118.0 / 255.0, b: 128.0 / 255.0, a: 0.15)
    }
    return (r: 118.0 / 255.0, g: 118.0 / 255.0, b: 128.0 / 255.0, a: 0.125)
  }

  static let pressedSegmentFill = Color { scheme in
    if scheme == .dark {
      return (r: 118.0 / 255.0, g: 118.0 / 255.0, b: 128.0 / 255.0, a: 0.24)
    }
    return (r: 118.0 / 255.0, g: 118.0 / 255.0, b: 128.0 / 255.0, a: 0.14)
  }

  static let divider = Color { scheme in
    if scheme == .dark {
      return (r: 235.0 / 255.0, g: 235.0 / 255.0, b: 245.0 / 255.0, a: 0.22)
    }
    return (r: 60.0 / 255.0, g: 60.0 / 255.0, b: 67.0 / 255.0, a: 0.22)
  }

  static let glyph = Color { scheme in
    if scheme == .dark {
      return (r: 1.0, g: 1.0, b: 1.0, a: 1.0)
    }
    return (r: 0.0, g: 0.0, b: 0.0, a: 1.0)
  }

  static let disabledGlyph = MobileButtonPalette.borderlessDisabledForeground
}

private struct IOS27StepperSymbolShape: Shape {
  let isIncrement: Bool

  nonisolated func path(in rect: CGRect) -> Path {
    let cx = rect.midX
    let cy = rect.midY
    let span = min(rect.width, rect.height)
    let r = min(IOS27StepperMetrics.glyphStrokeWidth * 0.5, span * 0.25)
    let arm = max(r, span * 0.5 - r)
    if !isIncrement {
      let barRect = CGRect(
        x: cx - (arm + r),
        y: cy - r,
        width: (arm + r) * 2,
        height: r * 2
      )
      return Path(roundedRect: barRect, cornerRadius: r, style: .circular)
    }
    var p = Path()
    p.addArc(
      center: CGPoint(x: cx, y: cy - arm),
      radius: r,
      startAngle: .degrees(180),
      endAngle: .degrees(360),
      clockwise: false
    )
    p.addLine(to: CGPoint(x: cx + r, y: cy - r))
    p.addArc(
      center: CGPoint(x: cx + arm, y: cy),
      radius: r,
      startAngle: .degrees(-90),
      endAngle: .degrees(90),
      clockwise: false
    )
    p.addLine(to: CGPoint(x: cx + r, y: cy + r))
    p.addArc(
      center: CGPoint(x: cx, y: cy + arm),
      radius: r,
      startAngle: .degrees(0),
      endAngle: .degrees(180),
      clockwise: false
    )
    p.addLine(to: CGPoint(x: cx - r, y: cy + r))
    p.addArc(
      center: CGPoint(x: cx - arm, y: cy),
      radius: r,
      startAngle: .degrees(90),
      endAngle: .degrees(270),
      clockwise: false
    )
    p.addLine(to: CGPoint(x: cx - r, y: cy - r))
    p.closeSubpath()
    return p
  }
}

private struct IOS27StepperSegmentButtonStyle: ButtonStyle {
  let isIncrement: Bool
  let isInteractive: Bool

  func makeBody(configuration: Configuration) -> some View {
    let showPressHighlight = isInteractive && configuration.isPressed
    let segmentShape = UnevenRoundedRectangle(
      topLeadingRadius: isIncrement ? 0 : IOS27StepperMetrics.cornerRadius,
      bottomLeadingRadius: isIncrement ? 0 : IOS27StepperMetrics.cornerRadius,
      bottomTrailingRadius: isIncrement ? IOS27StepperMetrics.cornerRadius : 0,
      topTrailingRadius: isIncrement ? IOS27StepperMetrics.cornerRadius : 0,
      style: .continuous
    )
    ZStack(alignment: .center) {
      if showPressHighlight {
        segmentShape
          .fill(IOS27StepperPalette.pressedSegmentFill)
          .allowsHitTesting(false)
      }
      configuration.label
    }
    .frame(
      width: IOS27StepperMetrics.segmentWidth,
      height: IOS27StepperMetrics.height,
      alignment: .center
    )
    .contentShape(Rectangle())
  }
}

private enum _StepperArithmetic {
  static func nextValue<V: Strideable>(
    from current: V,
    in bounds: ClosedRange<V>,
    step: V.Stride,
    isIncrement: Bool
  ) -> V? {
    if let fixedCurrent = current as? any FixedWidthInteger {
      return fixedWidthNextValue(
        from: fixedCurrent,
        original: current,
        bounds: bounds,
        step: step,
        isIncrement: isIncrement
      )
    }
    return strideableNextValue(
      from: current,
      in: bounds,
      step: step,
      isIncrement: isIncrement
    )
  }

  private static func fixedWidthNextValue<T: FixedWidthInteger, V: Strideable>(
    from current: T,
    original: V,
    bounds: ClosedRange<V>,
    step: V.Stride,
    isIncrement: Bool
  ) -> V? {
    guard let lower = bounds.lowerBound as? T,
      let upper = bounds.upperBound as? T,
      let fixedStep = step as? any FixedWidthInteger
    else {
      return strideableNextValue(
        from: original,
        in: bounds,
        step: step,
        isIncrement: isIncrement
      )
    }
    return fixedWidthStep(
      from: current,
      lower: lower,
      upper: upper,
      step: fixedStep,
      isIncrement: isIncrement
    ).flatMap { $0 as? V }
  }

  private static func fixedWidthStep<T: FixedWidthInteger, S: FixedWidthInteger>(
    from current: T,
    lower: T,
    upper: T,
    step: S,
    isIncrement: Bool
  ) -> T? {
    if step == 0 {
      return (current >= lower && current <= upper) ? current : nil
    }
    let movesUp = isIncrement ? (step > 0) : (step < 0)
    guard let delta = T.Magnitude(exactly: step.magnitude) else {
      return nil
    }
    let bias = T.min.magnitude
    let offset: T.Magnitude = current < 0
      ? bias - current.magnitude
      : bias + current.magnitude
    let (nextOffset, overflow) = movesUp
      ? offset.addingReportingOverflow(delta)
      : offset.subtractingReportingOverflow(delta)
    guard !overflow else { return nil }

    let candidate: T
    if T.isSigned {
      if nextOffset >= bias {
        candidate = T(nextOffset - bias)
      } else if nextOffset == 0 {
        candidate = T.min
      } else {
        candidate = T.zero - T(bias - nextOffset)
      }
    } else {
      candidate = T(nextOffset)
    }

    return movesUp
      ? (candidate <= upper ? candidate : nil)
      : (candidate >= lower ? candidate : nil)
  }

  private static func strideableNextValue<V: Strideable>(
    from current: V,
    in bounds: ClosedRange<V>,
    step: V.Stride,
    isIncrement: Bool
  ) -> V? {
    if step == 0 {
      return bounds.contains(current) ? current : nil
    }
    let movesUp = isIncrement ? (step > 0) : (step < 0)
    if movesUp {
      if current >= bounds.upperBound { return nil }
    } else {
      if current <= bounds.lowerBound { return nil }
    }
    let appliedStep: V.Stride
    if isIncrement {
      appliedStep = step
    } else {
      guard let negated = negatedStride(step) else { return nil }
      appliedStep = negated
    }
    let candidate = current.advanced(by: appliedStep)
    return movesUp
      ? (candidate <= bounds.upperBound ? candidate : nil)
      : (candidate >= bounds.lowerBound ? candidate : nil)
  }

  private static func negatedStride<S: SignedNumeric & Comparable>(_ step: S) -> S? {
    if let fixed = step as? any FixedWidthInteger {
      return negatedFixedWidth(fixed).flatMap { $0 as? S }
    }
    return -step
  }

  private static func negatedFixedWidth<S: FixedWidthInteger>(_ step: S) -> S? {
    let (negated, overflow) = S.zero.subtractingReportingOverflow(step)
    return overflow ? nil : negated
  }
}

public struct Stepper<Label: View>: View {
  let label: Label
  let onIncrement: (() -> Void)?
  let onDecrement: (() -> Void)?
  private let ios27StepState: (() -> (canDecrement: Bool, canIncrement: Bool))?
  private let ios27Increment: (() -> Void)?
  private let ios27Decrement: (() -> Void)?
  @Environment(\.labelsHidden) private var labelsHidden

  public init(
    @ViewBuilder label: () -> Label,
    onIncrement: (() -> Void)?,
    onDecrement: (() -> Void)?,
    onEditingChanged: @escaping (Bool) -> Void = { _ in }
  ) {
    self.label = label()
    self.onIncrement = onIncrement
    self.onDecrement = onDecrement
    self.ios27StepState = nil
    self.ios27Increment = onIncrement
    self.ios27Decrement = onDecrement
  }

  public init<V: Strideable>(
    value: Binding<V>,
    in bounds: ClosedRange<V>,
    step: V.Stride = 1,
    @ViewBuilder label: () -> Label,
    onEditingChanged: @escaping (Bool) -> Void = { _ in }
  ) {
    self.label = label()
    self.onIncrement = {
      let next = value.wrappedValue.advanced(by: step)
      if next <= bounds.upperBound { value.wrappedValue = next }
    }
    self.onDecrement = {
      let prev = value.wrappedValue.advanced(by: -step)
      if prev >= bounds.lowerBound { value.wrappedValue = prev }
    }
    self.ios27StepState = {
      let current = value.wrappedValue
      return (
        canDecrement: _StepperArithmetic.nextValue(
          from: current, in: bounds, step: step, isIncrement: false
        ) != nil,
        canIncrement: _StepperArithmetic.nextValue(
          from: current, in: bounds, step: step, isIncrement: true
        ) != nil
      )
    }
    self.ios27Increment = {
      if let next = _StepperArithmetic.nextValue(
        from: value.wrappedValue, in: bounds, step: step, isIncrement: true
      ) {
        value.wrappedValue = next
      }
    }
    self.ios27Decrement = {
      if let prev = _StepperArithmetic.nextValue(
        from: value.wrappedValue, in: bounds, step: step, isIncrement: false
      ) {
        value.wrappedValue = prev
      }
    }
  }

  public init<V: Strideable>(
    _ titleKey: LocalizedStringKey,
    value: Binding<V>,
    in bounds: ClosedRange<V>,
    step: V.Stride = 1,
    onEditingChanged: @escaping (Bool) -> Void = { _ in }
  ) where Label == Text {
    self.init(value: value, in: bounds, step: step, label: { Text(titleKey) }, onEditingChanged: onEditingChanged)
  }

  @ViewBuilder
  private func iOS27StepperBody(env: EnvironmentValues) -> some View {
    let stepState = ios27StepState?()
    let canDec = stepState?.canDecrement ?? (ios27Decrement != nil)
    let canInc = stepState?.canIncrement ?? (ios27Increment != nil)
    let decrementEnabled = env.isEnabled && canDec
    let incrementEnabled = env.isEnabled && canInc
    let stepperTitle = (label as? Text)?.resolvedContent(in: env) ?? ""
    let pillShape = RoundedRectangle(
      cornerRadius: IOS27StepperMetrics.cornerRadius,
      style: .continuous
    )
    let performDecrement: (() -> Void)? = ios27Decrement.map { action in
      {
        guard env.isEnabled else { return }
        action()
      }
    }
    let performIncrement: (() -> Void)? = ios27Increment.map { action in
      {
        guard env.isEnabled else { return }
        action()
      }
    }

    let pill = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "stepper",
        title: stepperTitle,
        tint: env.tint
      ),
      content: HStack(spacing: 0) {
        Button {
          performDecrement?()
        } label: {
          IOS27StepperSymbolShape(isIncrement: false)
            .fill(canDec ? IOS27StepperPalette.glyph : IOS27StepperPalette.disabledGlyph)
            .frame(width: IOS27StepperMetrics.glyphSize, height: IOS27StepperMetrics.glyphSize)
            .accessibilityHidden(true)
        }
        .buttonStyle(
          IOS27StepperSegmentButtonStyle(isIncrement: false, isInteractive: decrementEnabled)
        )
        .focusable(decrementEnabled)
        .accessibilityLabel("Decrement")
        .accessibilityAddTraits(.isButton)
        .disabled(!decrementEnabled)

        Rectangle()
          .fill(IOS27StepperPalette.divider)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .frame(
            width: IOS27StepperMetrics.dividerWidth,
            height: IOS27StepperMetrics.dividerHeight
          )

        Button {
          performIncrement?()
        } label: {
          IOS27StepperSymbolShape(isIncrement: true)
            .fill(canInc ? IOS27StepperPalette.glyph : IOS27StepperPalette.disabledGlyph)
            .frame(width: IOS27StepperMetrics.glyphSize, height: IOS27StepperMetrics.glyphSize)
            .accessibilityHidden(true)
        }
        .buttonStyle(
          IOS27StepperSegmentButtonStyle(isIncrement: true, isInteractive: incrementEnabled)
        )
        .focusable(incrementEnabled)
        .accessibilityLabel("Increment")
        .accessibilityAddTraits(.isButton)
        .disabled(!incrementEnabled)
      }
      .background(IOS27StepperPalette.pillBackground, in: pillShape)
      .frame(width: IOS27StepperMetrics.pillWidth, height: IOS27StepperMetrics.height),
      usesComposedContentOverride: true,
      dimsWhenDisabled: false,
      incrementAction: performIncrement,
      decrementAction: performDecrement
    )

    if labelsHidden || Label.self == EmptyView.self {
      pill
    } else {
      HStack(alignment: .center, spacing: 0) {
        label
          .font(env.font ?? IOS27StepperMetrics.labelFont(in: env))
        Spacer(minLength: IOS27StepperMetrics.labelSpacing)
        pill
      }
      .frame(maxWidth: .infinity)
    }
  }

  @ViewBuilder
  private func legacyStepperBody() -> some View {
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    let stepW: CGFloat = 100
    let stepH: CGFloat = 36
    let buttons = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "stepper",
        tint: EnvironmentValues.current.tint
      ),
      content: HStack(spacing: 3) {
        Button { onDecrement?() } label: {
          Image(systemName: "minus").font(.system(size: 11, weight: .semibold)).frame(width: 14, height: 14)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityLabel("Decrement")
        Button { onIncrement?() } label: {
          Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).frame(width: 14, height: 14)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityLabel("Increment")
      }
      .frame(minWidth: stepW, minHeight: stepH),
      incrementAction: onIncrement,
      decrementAction: onDecrement
    )
    #else
    let env = EnvironmentValues.current
    let desktop = env.drawsDesktopControls
    let buttons = SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "stepper",
        tint: env.tint
      ),
      content: Group {
        if desktop {
          let dark = env.colorScheme == .dark
          let chevronInk = dark
            ? Color(red: 1, green: 1, blue: 1, opacity: env.isEnabled ? 0.85 : 0.35)
            : Color(red: 0, green: 0, blue: 0, opacity: env.isEnabled ? 0.78 : 0.32)
          VStack(spacing: 0) {
            Button { onIncrement?() } label: {
              Canvas { ctx, sz in
                var p = Path()
                p.move(to: CGPoint(x: sz.width * 0.5 - 3.6, y: sz.height * 0.5 + 2.4))
                p.addLine(to: CGPoint(x: sz.width * 0.5, y: sz.height * 0.5 - 1.6))
                p.addLine(to: CGPoint(x: sz.width * 0.5 + 3.6, y: sz.height * 0.5 + 2.4))
                ctx.stroke(p, with: .color(chevronInk), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
              }
              .frame(width: 20, height: 12)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Increment")
            Button { onDecrement?() } label: {
              Canvas { ctx, sz in
                var p = Path()
                p.move(to: CGPoint(x: sz.width * 0.5 - 3.6, y: sz.height * 0.5 - 2.4))
                p.addLine(to: CGPoint(x: sz.width * 0.5, y: sz.height * 0.5 + 1.6))
                p.addLine(to: CGPoint(x: sz.width * 0.5 + 3.6, y: sz.height * 0.5 - 2.4))
                ctx.stroke(p, with: .color(chevronInk), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
              }
              .frame(width: 20, height: 12)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Decrement")
          }
          .frame(width: 20, height: 24)
          .background(
            DesktopButtonMetrics.background(enabled: env.isEnabled),
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
          )
        } else {
          HStack(spacing: 0) {
            Button { onDecrement?() } label: {
              ZStack {
                Image(systemName: "minus")
                  .font(.system(size: 10, weight: .medium))
                  .frame(width: 11, height: 11)
              }
              .frame(width: 24, height: 24)
            }
            .buttonStyle(_ControlGroupSegmentButtonStyle(horizontalPadding: 0))
            .accessibilityLabel("Decrement")
            Rectangle()
              .fill(Color { s in s == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.10) })
              .frame(width: 1, height: 12)
              .allowsHitTesting(false)
            Button { onIncrement?() } label: {
              ZStack {
                Image(systemName: "plus")
                  .font(.system(size: 10, weight: .medium))
                  .frame(width: 11, height: 11)
              }
              .frame(width: 24, height: 24)
            }
            .buttonStyle(_ControlGroupSegmentButtonStyle(horizontalPadding: 0))
            .accessibilityLabel("Increment")
          }
          .frame(minWidth: 49, minHeight: 24)
          .background(
            Color { s in s == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.075) },
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(
                Color { s in s == .dark ? (1, 1, 1, 0.09) : (0, 0, 0, 0.06) },
                lineWidth: 1
              )
              .allowsHitTesting(false)
          }
        }
      },
      incrementAction: onIncrement,
      decrementAction: onDecrement
    )
    #endif

    if labelsHidden {
      buttons
    } else if EnvironmentValues.current.drawsDesktopControls && !EnvironmentValues.current.inGroupedForm {
      HStack(spacing: 8) {
        label
        buttons
      }
    } else {
      HStack(spacing: 12) {
        label
        Spacer(minLength: 12)
        buttons
      }
    }
  }

  @ViewBuilder
  public var body: some View {
    let env = EnvironmentValues.current
    if env.usesConfiguredIOS27Appearance {
      iOS27StepperBody(env: env)
    } else {
      legacyStepperBody()
    }
  }
}

// MARK: - Menu & ControlGroup

public struct MenuStyle: Sendable, Equatable {
  enum Kind: Sendable, Equatable { case automatic, button, borderlessButton }
  let kind: Kind
  public static let automatic = MenuStyle(kind: .automatic)
  public static let button = MenuStyle(kind: .button)
  public static let borderlessButton = MenuStyle(kind: .borderlessButton)
}

private enum MenuStyleKey: EnvironmentKey {
  static let defaultValue: MenuStyle = .automatic
}

extension EnvironmentValues {
  fileprivate var menuStyle: MenuStyle {
    get { self[MenuStyleKey.self] }
    set { self[MenuStyleKey.self] = newValue }
  }
}

struct _MenuPickerButtonStyle: ButtonStyle {
  let isExpanded: Bool
  var borderless: Bool = false
  var hasIndicator = false

  func makeBody(configuration: Configuration) -> some View {
    TriggerBody(configuration: configuration, isExpanded: isExpanded, borderless: borderless,
      compactTrailing: hasIndicator && EnvironmentValues.current.drawsDesktopControls)
  }

  private struct TriggerBody: View {
    let configuration: ButtonStyleConfiguration
    let isExpanded: Bool
    let borderless: Bool
    let compactTrailing: Bool
    @State private var hovered = false

    var body: some View {
      let env = EnvironmentValues.current
      let isEnabled = env.isEnabled
      let isPressed = isEnabled && configuration.isPressed
      let isHovered = isEnabled && hovered
      let isActive = isEnabled && (isPressed || isExpanded)
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      let minHeight: CGFloat = 38
      let hPad: CGFloat = 12
      let vPad: CGFloat = 6
      let radius: CGFloat = 6
      #else
      let (minHeight, hPad, vPad, radius): (CGFloat, CGFloat, CGFloat, CGFloat) =
        switch env.controlSize {
        case .mini: (16, 6, 1, 4)
        case .small: (20, 8, 1, 5)
        case .large, .extraLarge: (28, 12, 4, 14)
        case .regular: env.inIOS27GroupedForm ? (22, 10, 1, 6) : (24, 10, 2, 6)
        }
      #endif
      let fill = Color { s in
        if borderless {
          if isActive { return s == .dark ? (1, 1, 1, 0.15) : (0, 0, 0, 0.10) }
          if isHovered { return s == .dark ? (1, 1, 1, 0.09) : (0, 0, 0, 0.06) }
          return (0, 0, 0, 0)
        }
        if env.drawsDesktopControls {
          if !isEnabled { return s == .dark ? (1, 1, 1, 0.045) : (0, 0, 0, 0.04) }
          if isActive { return s == .dark ? (1, 1, 1, 0.166) : (0, 0, 0, 0.167) }
          return s == .dark ? (1, 1, 1, 0.076) : (0, 0, 0, 0.078)
        }
        if isActive {
          return s == .dark ? (1, 1, 1, 0.20) : (0, 0, 0, 0.13)
        }
        if isHovered {
          return s == .dark ? (1, 1, 1, 0.16) : (0, 0, 0, 0.10)
        }
        return s == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.07)
      }
      let stroke = Color { s in
        if borderless { return (0, 0, 0, 0) }
        if isExpanded && isEnabled {
          return s == .dark ? (0.04, 0.52, 1.0, 0.85) : (0.0, 0.48, 1.0, 0.85)
        }
        if env.drawsDesktopControls { return (0, 0, 0, 0) }
        if isHovered {
          return s == .dark ? (1, 1, 1, 0.18) : (0, 0, 0, 0.14)
        }
        return s == .dark ? (1, 1, 1, 0.10) : (0, 0, 0, 0.075)
      }
      configuration.label
        .foregroundStyle(Color.primary)
        .padding(EdgeInsets(top: vPad, leading: hPad, bottom: vPad,
          trailing: compactTrailing ? 3 : hPad))
        .frame(minHeight: minHeight)
        .controlSurface(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous), interactive: isEnabled)
        .overlay {
          if !borderless {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
              .strokeBorder(stroke, lineWidth: 1)
          }
        }
        .opacity(isEnabled ? 1.0 : 0.45)
        .onHover { hovered = $0 }
    }
  }
}

public struct MenuOrder: Equatable, Sendable {
  public static let automatic = MenuOrder()
  public static let priority = MenuOrder()
  public static let fixed = MenuOrder()
}

public struct MenuActionDismissBehavior: Equatable, Sendable {
  public static let automatic = MenuActionDismissBehavior()
  public static let enabled = MenuActionDismissBehavior()
  public static let disabled = MenuActionDismissBehavior()
}

public struct Menu<Label: View, Content: View>: View {
  let label: Label
  let content: Content
  let primaryAction: (() -> Void)?
  @State private var isExpanded = false
  @Environment(\.menuIndicatorVisibility) private var indicatorVisibility

  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.content = content()
    self.label = label()
    self.primaryAction = nil
  }

  public init(
    @ViewBuilder content: () -> Content,
    @ViewBuilder label: () -> Label,
    primaryAction: @escaping () -> Void
  ) {
    self.content = content()
    self.label = label()
    self.primaryAction = primaryAction
  }

  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content)
  where Label == Text {
    self.content = content()
    self.label = Text(titleKey)
    self.primaryAction = nil
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content)
  where Label == Text {
    self.content = content()
    self.label = Text(verbatim: String(title))
    self.primaryAction = nil
  }

  public init(_ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> Content)
  where Label == CrossSwiftUIRuntime.Label<Text, Image> {
    self.content = content()
    self.label = CrossSwiftUIRuntime.Label(titleKey, systemImage: systemImage)
    self.primaryAction = nil
  }

  public var body: some View {
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    let styled = EnvironmentValues.current.inheritedButtonStyle != nil
    #else
    let styled = false
    #endif
    let trigger = Button {
      if let primaryAction {
        primaryAction()
      } else {
        isExpanded.toggle()
      }
    } label: {
      HStack(spacing: 4) {
        label
        if !styled && indicatorVisibility != .hidden {
          Image(systemName: "chevron.down")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
        }
      }
    }
    Group {
      if styled {
        trigger
      } else {
        trigger.buttonStyle(_MenuPickerButtonStyle(
          isExpanded: isExpanded, borderless: EnvironmentValues.current.menuStyle.kind == .borderlessButton))
      }
    }
    ._menuPopover(isPresented: $isExpanded, arrowEdge: .top) {
      VStack(alignment: .leading, spacing: 2) {
        content
          ._menuItemButtonStyle()
      }
      ._menuPopupChrome()
    }
  }
}

struct _MenuRowButtonStyle: ButtonStyle {
  let isSelected: Bool
  let role: ButtonRole?

  func makeBody(configuration: Configuration) -> some View {
    RowBody(configuration: configuration, isSelected: isSelected, role: role)
  }

  private struct RowBody: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    let role: ButtonRole?
    @State private var hovered = false

    var body: some View {
      let isEnabled = EnvironmentValues.current.isEnabled
      let isPressed = isEnabled && configuration.isPressed
      let isHovered = isEnabled && hovered
      let isDestructive = role == .destructive
      let isSelectedRow = isSelected
      let fill: Color = {
        if isPressed {
          return isDestructive ? Color.red.opacity(0.24) : Color.accentColor.opacity(0.32)
        }
        if isHovered {
          if isSelectedRow {
            return Color.accentColor.opacity(0.28)
          }
          if isDestructive {
            return Color.red.opacity(0.18)
          }
          return Color { s in s == .dark ? (1, 1, 1, 0.11) : (0, 0, 0, 0.08) }
        }
        if isSelectedRow {
          return Color.accentColor.opacity(0.20)
        }
        return .clear
      }()
      configuration.label
        .font(.callout)
        .lineLimit(1)
        .foregroundStyle(isDestructive ? Color.red : Color.primary)
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .opacity(isEnabled ? 1.0 : 0.45)
        .onHover { hovered = $0 }
    }
  }
}

extension View {
  func _menuItemButtonStyle() -> some View {
    environment(\.inheritedButtonStyle) { label, role, path, action in
      let btn = Button(role: role, action: action) { label }
      return _render(StyledButton(button: btn, style: _MenuRowButtonStyle(isSelected: false, role: role)), path: path)
    }
  }
}

private enum MenuIndicatorKey: EnvironmentKey {
  static let defaultValue: Visibility = .automatic
}

extension EnvironmentValues {
  fileprivate var menuIndicatorVisibility: Visibility {
    get { self[MenuIndicatorKey.self] }
    set { self[MenuIndicatorKey.self] = newValue }
  }
}

extension View {
  public func menuStyle(_ style: MenuStyle) -> some View {
    environment(\.menuStyle, style)
  }
  public func menuIndicator(_ visibility: Visibility) -> some View {
    environment(\.menuIndicatorVisibility, visibility)
  }
  public func menuOrder(_ order: MenuOrder) -> some View { self }
  public func menuActionDismissBehavior(_ behavior: MenuActionDismissBehavior) -> some View { self }
}

public struct ControlGroupStyle: Sendable {
  enum Kind: Sendable { case automatic, navigation }
  let kind: Kind
  public static let automatic = ControlGroupStyle(kind: .automatic)
  public static let navigation = ControlGroupStyle(kind: .navigation)
}

private enum ControlGroupStyleKey: EnvironmentKey {
  static let defaultValue: ControlGroupStyle = .automatic
}

extension EnvironmentValues {
  fileprivate var controlGroupStyle: ControlGroupStyle {
    get { self[ControlGroupStyleKey.self] }
    set { self[ControlGroupStyleKey.self] = newValue }
  }
}

private struct _NavigationToolbarButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    BodyView(configuration: configuration)
  }

  private struct BodyView: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyleConfiguration
    @State private var hovered = false

    var body: some View {
      let enabled = isEnabled
      let pressed = configuration.isPressed
      let isHovered = hovered
      return configuration.label
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(enabled ? Color.primary : Color.secondary)
        .frame(width: 28, height: 26)
        .background(
          Color { scheme in
            if !enabled { return (0, 0, 0, 0) }
            if pressed {
              return scheme == .dark ? (1, 1, 1, 0.16) : (0, 0, 0, 0.11)
            }
            if isHovered {
              return scheme == .dark ? (1, 1, 1, 0.09) : (0, 0, 0, 0.06)
            }
            return (0, 0, 0, 0)
          },
          in: Capsule(style: .continuous)
        )
        .opacity(enabled ? 1.0 : 0.45)
        .onHover { hovered = $0 }
    }
  }
}

private struct _ControlGroupSegmentButtonStyle: ButtonStyle {
  var horizontalPadding: CGFloat = 10

  func makeBody(configuration: Configuration) -> some View {
    BodyView(configuration: configuration, horizontalPadding: horizontalPadding)
  }

  private struct BodyView: View {
    let configuration: ButtonStyleConfiguration
    let horizontalPadding: CGFloat
    @State private var hovered = false

    var body: some View {
      let env = EnvironmentValues.current
      let metrics = env.drawsDesktopControls ? DesktopButtonMetrics(env.controlSize) : nil
      let enabled = env.isEnabled
      let isPressed = enabled && configuration.isPressed
      let isHovered = enabled && hovered
      let minHeight: CGFloat =
        switch env.controlSize {
        case .mini: 16
        case .small: 20
        case .large, .extraLarge: 28
        case .regular: 24
        }
      let fill = Color { s in
        if !enabled { return (0, 0, 0, 0) }
        if isPressed { return s == .dark ? (1, 1, 1, 0.16) : (0, 0, 0, 0.11) }
        if isHovered { return s == .dark ? (1, 1, 1, 0.08) : (0, 0, 0, 0.055) }
        return (0, 0, 0, 0)
      }
      configuration.label
        .font(metrics?.font ?? .callout)
        .foregroundStyle(Color.primary)
        .padding(.horizontal, horizontalPadding == 0 ? 0 : (metrics?.horizontal ?? horizontalPadding))
        .frame(minHeight: metrics?.height ?? minHeight)
        .background(fill, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .opacity(enabled ? 1.0 : 0.45)
        .onHover { hovered = $0 }
    }
  }
}

private struct _ControlGroupRow<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  var body: Never { fatalError() }

  func _makeElement(path: ViewPath) -> Element {
    let prev = EnvironmentValues.current.inheritedButtonStyle
    EnvironmentValues.current.inheritedButtonStyle = { label, role, childPath, action in
      let btn = Button(role: role, action: action) { label }
      return _render(StyledButton(button: btn, style: _ControlGroupSegmentButtonStyle()), path: childPath)
    }
    let raw = flattenChildren(_render(content, path: path))
    EnvironmentValues.current.inheritedButtonStyle = prev
    guard !raw.isEmpty else { return Element(kind: .empty) }
    let sepColor = Color { s in
      s == .dark ? (1, 1, 1, 0.22) : (0, 0, 0, 0.18)
    }._resolvePrimaryColor(in: EnvironmentValues.current)
    var children: [Element] = []
    for (idx, item) in raw.enumerated() {
      if idx > 0 {
        var sp = NodeProps()
        sp.background = sepColor
        sp.frameWidth = 1
        sp.frameHeight = 14
        sp.hitTesting = false
        children.append(Element(kind: .shape, props: sp))
      }
      children.append(item)
    }
    var hp = NodeProps()
    hp.spacing = 0
    hp.verticalAlignment = .center
    return Element(kind: .container(.horizontal), props: hp, children: children)
  }
}

public struct ControlGroup<Content: View>: View {
  let content: Content
  @Environment(\.controlGroupStyle) private var style

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  public var body: some View {
    if style.kind == .navigation {
      HStack(spacing: 1) {
        content
      }
      .labelStyle(.iconOnly)
      .buttonStyle(_NavigationToolbarButtonStyle())
      .padding(.horizontal, 2)
      .frame(height: 28)
      .controlSurface(
        Color { s in s == .dark ? (1, 1, 1, 0.08) : (0, 0, 0, 0.05) },
        in: Capsule(style: .continuous)
      )
      .overlay {
        Capsule(style: .continuous)
          .strokeBorder(
            Color { s in s == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.10) },
            lineWidth: 1
          )
          .allowsHitTesting(false)
      }
      .overlay {
        Rectangle()
          .fill(Color { s in s == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.11) })
          .frame(width: 1, height: 14)
          .allowsHitTesting(false)
      }
    } else {
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      VStack(spacing: 8) { content }
        .buttonStyle(.borderless)
        #if os(Android)
        .controlSurface(.clear, in: RoundedRectangle(cornerRadius: 16))
        #endif
      #else
      let desktop = EnvironmentValues.current.drawsDesktopControls
      _ControlGroupRow(content: content)
        .background(
          desktop ? DesktopButtonMetrics.background(enabled: EnvironmentValues.current.isEnabled)
            : Color { s in s == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.075) },
          in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .overlay {
          if !desktop {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(
                Color { s in s == .dark ? (1, 1, 1, 0.09) : (0, 0, 0, 0.06) },
                lineWidth: 1
              )
              .allowsHitTesting(false)
          }
        }
      #endif
    }
  }
}

extension View {
  public func controlGroupStyle(_ style: ControlGroupStyle) -> some View {
    environment(\.controlGroupStyle, style)
  }
}

// MARK: - Form & Section

public struct FormStyle: Sendable {
  public enum Kind: Sendable { case automatic, grouped, columns }
  let kind: Kind
  public static let automatic = FormStyle(kind: .grouped)
  public static let grouped = FormStyle(kind: .grouped)
  public static let columns = FormStyle(kind: .columns)
}

private enum InGroupedFormKey: EnvironmentKey {
  static let defaultValue = false
}

private enum FormStyleKindKey: EnvironmentKey {
  static let defaultValue: FormStyle.Kind? = nil
}

private enum ComposedTextRoleKey: EnvironmentKey {
  static let defaultValue: ComposedTextRole = .none
}

extension EnvironmentValues {
  var inGroupedForm: Bool {
    get { self[InGroupedFormKey.self] }
    set { self[InGroupedFormKey.self] = newValue }
  }

  var formStyleKind: FormStyle.Kind? {
    get { self[FormStyleKindKey.self] }
    set { self[FormStyleKindKey.self] = newValue }
  }

  package var composedTextRole: ComposedTextRole {
    get { self[ComposedTextRoleKey.self] }
    set { self[ComposedTextRoleKey.self] = newValue }
  }
}

extension View {
  public func formStyle(_ style: FormStyle) -> some View {
    environment(\.formStyleKind, style.kind)
      .environment(\.inGroupedForm, style.kind != .columns)
  }
}

enum DesktopGroupedFormPalette {
  /// Reuses the macOS 27 desktop detail surface (`#FFFFFF` light, `#242123` dark).
  static let formBackground = DesktopSplitViewPalette.detailBackground

  /// macOS 27 desktop grouped section card surface (`#F7F7F7` light, `#2B282A` dark).
  static let sectionCardBackground: Color = Color {
    (scheme: ColorScheme) -> (r: Double, g: Double, b: Double, a: Double) in
    if scheme == .dark {
      let r: Double = 43.0 / 255.0
      let g: Double = 40.0 / 255.0
      let b: Double = 42.0 / 255.0
      return (r: r, g: g, b: b, a: 1.0)
    }
    let light: Double = 247.0 / 255.0
    return (r: light, g: light, b: light, a: 1.0)
  }

  /// Subtle hairline border for macOS 27 desktop grouped section cards.
  static let sectionCardBorder = Color { scheme in
    scheme == .dark ? (r: 1, g: 1, b: 1, a: 0.05) : (r: 0, g: 0, b: 0, a: 0.045)
  }
}

public struct Form<Content: View>: View {
  let content: Content
  @Environment(\.formStyleKind) private var formStyleKind

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  @ViewBuilder
  public var body: some View {
    let env = EnvironmentValues.current
    if env.usesIOS27GroupedForm {
      let backdropColor = env.resolveIOS27GroupedBackdrop()
      let sectionSpacing =
        env.listSectionSpacing.value.map { max(0, Double($0)) }
        ?? MobileFormMetrics.defaultSectionSpacing
      ScrollView(.vertical) {
        IOS27GroupedFormSections(spacing: sectionSpacing, content: content)
          .padding(MobileFormMetrics.formContentInsets)
          .frame(maxWidth: .infinity, alignment: .leading)
          .environment(\.inGroupedForm, true)
          .environment(\.inIOS27GroupedForm, true)
          .environment(\.inIOS27InsetGroupedList, false)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .background(backdropColor)
    } else {
      let desktop = env.drawsDesktopControls
      let isGrouped = formStyleKind != .columns
      let sectionSpacing =
        env.listSectionSpacing.value.map { max(0, Double($0)) } ?? (desktop ? 18 : 14)
      let scroll = ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: sectionSpacing) {
          content
        }
        .padding(.horizontal, 20)
        .padding(.vertical, desktop ? 18 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.inGroupedForm, isGrouped)
        .environment(\.inIOS27GroupedForm, false)
        .environment(\.inIOS27InsetGroupedList, false)
      }
      if desktop && isGrouped {
        scroll.background(
          env.scrollContentBackgroundHidden
            ? Color.clear
            : DesktopGroupedFormPalette.formBackground
        )
      } else {
        scroll
      }
    }
  }
}

private struct GroupedSectionRows<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  var body: Never { fatalError() }

  func _makeElement(path: ViewPath) -> Element {
    let raw = flattenChildren(_render(content, path: path))
    guard !raw.isEmpty else { return Element(kind: .empty) }
    let sepColor = Color { scheme in
      scheme == .dark ? (1, 1, 1, 0.08) : (0, 0, 0, 0.07)
    }._resolvePrimaryColor(in: EnvironmentValues.current)
    var interspersed: [Element] = []
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    let rowInsets = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
    #else
    let rowInsets = EnvironmentValues.current.drawsDesktopControls
      ? EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
      : EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
    #endif
    for (idx, item) in raw.enumerated() {
      if idx > 0 {
        var sp = NodeProps()
        sp.background = sepColor
        sp.frameHeight = 1
        sp.fillWidth = true
        sp.semanticControl = SemanticControl(kind: "divider")
        let sepLine = Element(kind: .shape, props: sp)
        #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
        var sepWrap = NodeProps()
        sepWrap.padding = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        sepWrap.fillWidth = true
        interspersed.append(Element(kind: .padding, props: sepWrap, children: [sepLine]))
        #else
        var sepWrap = NodeProps()
        sepWrap.padding = EdgeInsets(
          top: 0,
          leading: rowInsets.leading,
          bottom: 0,
          trailing: rowInsets.trailing
        )
        sepWrap.fillWidth = true
        interspersed.append(Element(kind: .padding, props: sepWrap, children: [sepLine]))
        #endif
      }
      var rowWrap = NodeProps()
      rowWrap.padding = rowInsets
      rowWrap.fillWidth = true
      rowWrap.alignment = .leading
      rowWrap.semanticControl = SemanticControl(kind: "listItem")
      interspersed.append(Element(kind: .padding, props: rowWrap, children: [item]))
    }
    var vp = NodeProps()
    vp.spacing = 0
    vp.horizontalAlignment = .leading
    vp.fillWidth = true
    return Element(kind: .container(.vertical), props: vp, children: interspersed)
  }
}

public struct Section<Parent: View, Content: View, Footer: View>: View, _LazySectionView {
  let header: Parent
  let content: Content
  let footer: Footer
  @Environment(\.inGroupedForm) private var inGroupedForm

  public init(
    @ViewBuilder content: () -> Content,
    @ViewBuilder header: () -> Parent,
    @ViewBuilder footer: () -> Footer
  ) {
    self.content = content()
    self.header = header()
    self.footer = footer()
  }

  public var body: some View {
    let hasCustomSectionSpacing = EnvironmentValues.current.listSectionSpacing.value != nil
    let sectionBody = Group {
      if inGroupedForm {
        if EnvironmentValues.current.inIOS27GroupedForm {
          IOS27GroupedFormSectionView(header: header, content: content, footer: footer)
        } else {
          #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
          let inSheet = EnvironmentValues.current.isSheetContent
          VStack(alignment: .leading, spacing: 8) {
            if Parent.self != EmptyView.self {
              header
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                ._applyMinListHeaderHeight(EnvironmentValues.current.defaultMinListHeaderHeight)
            }
            GroupedSectionRows(content: content)
              .background(
                Color { scheme in
                  if inSheet {
                    return scheme == .dark ? (1, 1, 1, 0.09) : (0.20, 0.20, 0.23, 0.10)
                  }
                  return scheme == .dark ? (0.11, 0.11, 0.12, 1) : (1, 1, 1, 1)
                },
                in: RoundedRectangle(cornerRadius: 26)
              )
            if Footer.self != EmptyView.self {
              footer
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          #else
          let desktop = EnvironmentValues.current.drawsDesktopControls
          VStack(alignment: .leading, spacing: desktop ? 8 : 6) {
            if Parent.self != EmptyView.self {
              header
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, desktop ? 10 : 4)
                ._applyMinListHeaderHeight(EnvironmentValues.current.defaultMinListHeaderHeight)
            }
            GroupedSectionRows(content: content)
              .background(
                desktop
                  ? DesktopGroupedFormPalette.sectionCardBackground
                  : Color { s in s == .dark ? (1, 1, 1, 0.055) : (1, 1, 1, 1.0) },
                in: RoundedRectangle(cornerRadius: 10)
              )
              .overlay {
                RoundedRectangle(cornerRadius: 10)
                  .strokeBorder(
                    desktop
                      ? DesktopGroupedFormPalette.sectionCardBorder
                      : Color { s in s == .dark ? (1, 1, 1, 0.08) : (0, 0, 0, 0.055) },
                    lineWidth: 1
                  )
                  .allowsHitTesting(false)
              }
            if Footer.self != EmptyView.self {
              footer
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, desktop ? 10 : 4)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          #endif
        }
      } else if EnvironmentValues.current.inIOS27InsetGroupedList {
        IOS27InsetGroupedSectionView(header: header, content: content, footer: footer)
      } else if EnvironmentValues.current.isSidebarList {
        let active = EnvironmentValues.current.desktopWindowActive
        let heading = Color { scheme in
          scheme == .dark ? (1, 1, 1, 0.24) : (0, 0, 0, active ? 0.325 : 0.315)
        }
        VStack(alignment: .leading, spacing: 0) {
          if Parent.self != EmptyView.self {
            header
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(heading)
              .padding(.horizontal, 4)
              .frame(height: 19)
          }
          content
          if Footer.self != EmptyView.self {
            footer.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, hasCustomSectionSpacing ? 0 : 13)
      } else if EnvironmentValues.current.isBorderedList {
        _DesktopBorderedListSectionView(
          header: header,
          content: content,
          footer: footer,
          hasCustomSectionSpacing: hasCustomSectionSpacing
        )
      } else if EnvironmentValues.current.lazyContainerContext != nil,
        EnvironmentValues.current.nativeVirtualRowDecorator == nil
      {
        _LazySectionElement(header: header, content: content, footer: footer)
      } else {
        VStack(alignment: .leading, spacing: 2) {
          if Parent.self != EmptyView.self {
            header
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(.secondary)
              .padding(.horizontal, 8)
              .padding(.top, hasCustomSectionSpacing ? 0 : 10)
              .padding(.bottom, 2)
              ._applyMinListHeaderHeight(EnvironmentValues.current.defaultMinListHeaderHeight)
          }
          content
          if Footer.self != EmptyView.self {
            footer
              .font(.caption)
              .foregroundStyle(.secondary)
              .padding(.horizontal, 8)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    return TransformView(content: sectionBody) { element in
      element.props.isListSection = true
    }
  }
}

private struct _LazySectionElement<Parent: View, Content: View, Footer: View>: View, _PrimitiveView {
  typealias Body = Never
  let header: Parent
  let content: Content
  let footer: Footer
  var body: Never { fatalError("_LazySectionElement is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let savedCtx = EnvironmentValues.current.lazyContainerContext
    let savedKey = EnvironmentValues.current.lazyStackKey
    var children: [Element] = []

    if Parent.self != EmptyView.self {
      EnvironmentValues.current.lazyContainerContext = nil
      EnvironmentValues.current.lazyStackKey = nil
      let h = _render(header, path: path.appending(index: 0))
      for var child in flattenChildren(h) {
        child.props.isGridSectionSpan = true
        children.append(child)
      }
    }

    if var ctx = savedCtx {
      ctx.preferSoftwareWindowing = true
      ctx.key = path.appending(index: 1)
      EnvironmentValues.current.lazyContainerContext = ctx
      EnvironmentValues.current.lazyStackKey = ctx.key
    } else {
      EnvironmentValues.current.lazyContainerContext = nil
      EnvironmentValues.current.lazyStackKey = savedKey
    }
    let bodyEl = _render(content, path: path.appending(index: 1))
    children.append(contentsOf: flattenChildren(bodyEl))

    if Footer.self != EmptyView.self {
      EnvironmentValues.current.lazyContainerContext = nil
      EnvironmentValues.current.lazyStackKey = nil
      let f = _render(footer, path: path.appending(index: 2))
      for var child in flattenChildren(f) {
        child.props.isGridSectionSpan = true
        children.append(child)
      }
    }

    EnvironmentValues.current.lazyContainerContext = savedCtx
    EnvironmentValues.current.lazyStackKey = savedKey

    var props = NodeProps()
    props.isLazyContainer = bodyEl.props.isLazyContainer
    return Element(kind: .fragment, props: props, children: children)
  }
}

extension Section where Parent == EmptyView, Footer == EmptyView {
  public init(@ViewBuilder content: () -> Content) {
    self.init(content: content, header: { EmptyView() }, footer: { EmptyView() })
  }
}

extension Section where Footer == EmptyView {
  public init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
    self.init(content: content, header: header, footer: { EmptyView() })
  }

  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content)
  where Parent == Text {
    self.init(content: content, header: { Text(titleKey) }, footer: { EmptyView() })
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content)
  where Parent == Text {
    self.init(content: content, header: { Text(verbatim: String(title)) }, footer: { EmptyView() })
  }

  public init(
    isExpanded: Binding<Bool>,
    @ViewBuilder content: () -> Content,
    @ViewBuilder header: () -> Parent
  ) {
    self.init(
      content: content,
      header: header,
      footer: { EmptyView() }
    )
  }
}

extension Section where Parent == EmptyView {
  public init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
    self.init(content: content, header: { EmptyView() }, footer: footer)
  }
}

// MARK: - List & ListStyle

private enum SidebarListKey: EnvironmentKey {
  static let defaultValue = false
}

private enum BorderedListKey: EnvironmentKey {
  static let defaultValue = false
}

private enum DesktopBorderedListMetrics {
  static let horizontalInset: Double = 10
  static let headerFooterFont: Font = .system(size: 11, weight: .semibold)
  static let headerTopPadding: Double = 8
  static let headerBottomPadding: Double = 6
  static let footerTopPadding: Double = 6
  static let footerBottomPadding: Double = 6
  static let rowVerticalInset: Double = 4
  static let rowInsets = EdgeInsets(
    top: rowVerticalInset,
    leading: horizontalInset,
    bottom: rowVerticalInset,
    trailing: horizontalInset
  )
  static let rowMinHeight: Double = 24
  static let dividerHeight: Double = 1
  static let dividerInsets = EdgeInsets(
    top: 0,
    leading: horizontalInset,
    bottom: 0,
    trailing: horizontalInset
  )
  static let selectionCornerRadius: Double = 0

  static func makeDivider(color: Color, visible: Bool) -> Element {
    var sepProps = NodeProps()
    sepProps.background = visible ? color : .clear
    sepProps.frameHeight = dividerHeight
    sepProps.fillWidth = true
    sepProps.hitTesting = false
    var dividerSemantic = SemanticControl(kind: "divider")
    dividerSemantic.usesComposedContent = true
    sepProps.semanticControl = dividerSemantic
    let sepLine = Element(kind: .shape, props: sepProps)

    var sepWrap = NodeProps()
    sepWrap.padding = dividerInsets
    sepWrap.fillWidth = true
    sepWrap.hitTesting = false
    return Element(kind: .padding, props: sepWrap, children: [sepLine])
  }

  static func extractLayoutValue<T>(_ type: T.Type, from element: Element) -> T? {
    for value in element.layoutValues.values {
      if let typed = value as? T { return typed }
    }
    switch element.kind {
    case .frame, .padding, .fragment:
      if element.children.count == 1 {
        return extractLayoutValue(type, from: element.children[0])
      }
    case .layer:
      if !element.children.isEmpty {
        return extractLayoutValue(type, from: element.children[0])
      }
    default:
      break
    }
    return nil
  }

  static func resolvedRowInsets(
    for element: Element,
    fallback: MobileFormRowInsets?
  ) -> EdgeInsets {
    let resolved = extractLayoutValue(MobileFormRowInsets.self, from: element) ?? fallback
    if case .custom(let custom) = resolved {
      return custom
    }
    return rowInsets
  }

  static func resolvedRowSeparator(
    for element: Element,
    fallback: MobileFormRowSeparator?
  ) -> MobileFormRowSeparator {
    let rowSeparator = extractLayoutValue(MobileFormRowSeparator.self, from: element)
    return rowSeparator?.merged(over: fallback) ?? (fallback ?? MobileFormRowSeparator())
  }

  private static func makeRowFrame(
    _ row: Element,
    insets: EdgeInsets,
    semantic: SemanticControl? = nil
  ) -> Element {
    var innerProps = NodeProps()
    innerProps.fillWidth = true
    innerProps.alignment = .leading
    let aligned = Element(kind: .frame, props: innerProps, children: [row])

    var padProps = NodeProps()
    padProps.padding = insets
    padProps.fillWidth = true
    let padded = Element(kind: .padding, props: padProps, children: [aligned])

    var frameProps = NodeProps()
    frameProps.fillWidth = true
    frameProps.minHeight = rowMinHeight
    frameProps.alignment = .leading
    frameProps.semanticControl = semantic
    return Element(kind: .frame, props: frameProps, children: [padded])
  }

  static func wrapUnselectableRow(_ row: Element, insets: EdgeInsets = rowInsets) -> Element {
    var itemSemantic = SemanticControl(kind: "listItem")
    itemSemantic.usesComposedContent = true
    return makeRowFrame(row, insets: insets, semantic: itemSemantic)
  }

  static func extractRowTag<SelectionValue: Hashable>(
    _ element: Element,
    selectionType: SelectionValue.Type
  ) -> AnyHashable? {
    if let tag = element.tagValue { return tag }
    if let id = element.explicitID, id.base is SelectionValue { return id }
    switch element.kind {
    case .frame, .padding, .fragment:
      if element.children.count == 1 {
        return extractRowTag(element.children[0], selectionType: selectionType)
      }
    case .layer:
      if !element.children.isEmpty {
        return extractRowTag(element.children[0], selectionType: selectionType)
      }
    default:
      break
    }
    return nil
  }

  static func makeSelectableRow<SelectionValue: Hashable>(
    _ node: Element,
    tag: AnyHashable,
    isSelected: Bool,
    selectionFill: Color,
    insets: EdgeInsets = rowInsets,
    activatesOnPress: Bool,
    selectionBinding: Binding<SelectionValue?>,
    sidebarDidSelect: _SplitSidebarSelectionHandler?
  ) -> Element {
    var btnProps = NodeProps()
    btnProps.cornerRadius = selectionCornerRadius
    btnProps.fillWidth = true
    btnProps.alignment = .leading
    btnProps.activatesOnPress = activatesOnPress
    btnProps.background = isSelected ? selectionFill : .clear

    return Element(
      kind: .styledButton,
      props: btnProps,
      children: [makeRowFrame(node, insets: insets)],
      explicitID: node.explicitID ?? tag,
      action: {
        if let typed = tag.base as? SelectionValue {
          selectionBinding.wrappedValue = typed
        }
        if let sidebarDidSelect {
          MainActor.assumeIsolated { sidebarDidSelect.invoke() }
        }
      }
    )
  }
}

private enum _BorderedListSectionRole: Equatable {
  case header
  case rows
  case footer
}

private enum _BorderedListSectionRoleKey: EnvironmentKey {
  static let defaultValue: _BorderedListSectionRole? = nil
}

private struct _DesktopBorderedListSectionRows<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content

  var body: Never { fatalError("_DesktopBorderedListSectionRows is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let savedLazyCtx = EnvironmentValues.current.lazyContainerContext
    let savedLazyKey = EnvironmentValues.current.lazyStackKey
    let savedDecorator = EnvironmentValues.current.nativeVirtualRowDecorator
    EnvironmentValues.current.lazyContainerContext = nil
    EnvironmentValues.current.lazyStackKey = nil
    EnvironmentValues.current.nativeVirtualRowDecorator = nil
    defer {
      EnvironmentValues.current.lazyContainerContext = savedLazyCtx
      EnvironmentValues.current.lazyStackKey = savedLazyKey
      EnvironmentValues.current.nativeVirtualRowDecorator = savedDecorator
    }

    let raw = flattenChildren(_render(content, path: path))
    var vp = NodeProps()
    vp.spacing = 0
    vp.horizontalAlignment = .leading
    vp.fillWidth = true
    var el = Element(kind: .container(.vertical), props: vp, children: raw)
    el.layoutValues[ObjectIdentifier(_BorderedListSectionRoleKey.self)] =
      _BorderedListSectionRole.rows
    if let sectionInsets = EnvironmentValues.current.mobileFormRowInsets {
      el.layoutValues[ObjectIdentifier(MobileFormRowInsets.self)] = sectionInsets
    }
    if let sectionSeparator = EnvironmentValues.current.mobileFormRowSeparator {
      el.layoutValues[ObjectIdentifier(MobileFormRowSeparator.self)] = sectionSeparator
    }
    return el
  }
}

private struct _DesktopBorderedListSectionView<Header: View, Content: View, Footer: View>: View {
  let header: Header
  let content: Content
  let footer: Footer
  let hasCustomSectionSpacing: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if Header.self != EmptyView.self {
        TransformView(
          content: header
            .font(DesktopBorderedListMetrics.headerFooterFont)
            .foregroundStyle(.secondary)
            .padding(
              EdgeInsets(
                top: hasCustomSectionSpacing ? 0 : DesktopBorderedListMetrics.headerTopPadding,
                leading: DesktopBorderedListMetrics.horizontalInset,
                bottom: DesktopBorderedListMetrics.headerBottomPadding,
                trailing: DesktopBorderedListMetrics.horizontalInset
              )
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        ) { element in
          element.layoutValues[ObjectIdentifier(_BorderedListSectionRoleKey.self)] =
            _BorderedListSectionRole.header
        }
      }
      _DesktopBorderedListSectionRows(content: content)
      if Footer.self != EmptyView.self {
        TransformView(
          content: footer
            .font(DesktopBorderedListMetrics.headerFooterFont)
            .foregroundStyle(.secondary)
            .padding(
              EdgeInsets(
                top: DesktopBorderedListMetrics.footerTopPadding,
                leading: DesktopBorderedListMetrics.horizontalInset,
                bottom: DesktopBorderedListMetrics.footerBottomPadding,
                trailing: DesktopBorderedListMetrics.horizontalInset
              )
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        ) { element in
          element.layoutValues[ObjectIdentifier(_BorderedListSectionRoleKey.self)] =
            _BorderedListSectionRole.footer
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

extension EnvironmentValues {
  var isSidebarList: Bool {
    get { drawsDesktopControls && self[SidebarListKey.self] }
    set { self[SidebarListKey.self] = newValue }
  }
  fileprivate var isBorderedList: Bool {
    get { drawsDesktopControls && self[BorderedListKey.self] }
    set { self[BorderedListKey.self] = newValue }
  }
}

public struct ListStyle: Sendable {
  enum Kind: UInt8, Equatable, Hashable, Sendable {
    case automatic, plain, inset, insetGrouped, grouped, sidebar, bordered
  }
  let kind: Kind
  private init(kind: Kind) { self.kind = kind }
  public static let automatic = ListStyle(kind: .automatic)
  public static let plain = ListStyle(kind: .plain)
  public static let inset = ListStyle(kind: .inset)
  public static let insetGrouped = ListStyle(kind: .insetGrouped)
  public static let grouped = ListStyle(kind: .grouped)
  public static let sidebar = ListStyle(kind: .sidebar)
  public static let bordered = ListStyle(kind: .bordered)
  fileprivate var isSidebar: Bool { kind == .sidebar }
  fileprivate var isBordered: Bool { kind == .bordered }
}

extension View {
  public func listStyle(_ style: ListStyle) -> some View {
    environment(\.listStyleKind, style.kind)
      .environment(\.isSidebarList, style.isSidebar)
      .environment(\.isBorderedList, style.isBordered)
  }
  public func listRowInsets(_ insets: EdgeInsets?) -> some View {
    _ListRowInsetsModifier(content: self, insets: insets)
  }
  public func listRowSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View {
    _ListRowSeparatorModifier(content: self, visibility: visibility, edges: edges)
  }
  public func listSectionSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View { self }
  public func listRowBackground<V: View>(_ view: V?) -> some View {
    _ListRowBackgroundModifier(content: self, background: view)
  }
}

// Only a single, direct collection has an unambiguous row index space.
// Static siblings and sections retain their normal builder semantics.
private protocol ListRowCollection {}
extension ForEach: ListRowCollection where Content: SingleCollectionElement {}

private struct SelectableListBody<SelectionValue: Hashable, Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let selection: Binding<SelectionValue?>?
  let content: Content

  var body: Never { fatalError() }

  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    let sidebar = env.isSidebarList
    let bordered = env.isBorderedList
    let active = env.desktopWindowActive
    // Inherit the sidebar's contrast on the stack. A row's own tint,
    // symbol style or nested foreground takes precedence.
    let sidebarInk: Color? = sidebar ? Color { scheme in
      scheme == .dark ? (1, 1, 1, active ? 1 : 0.36) : (0, 0, 0, active ? 1 : 0.42)
    } : nil
    // A selected sidebar row or unfocused desktop bordered list row retains
    // its colored symbol and primary label over a neutral highlight.
    let selectionFill: Color
    let invertSelectedText: Bool
    if sidebar {
      if env.colorScheme == .dark {
        selectionFill = Color(hex: env.desktopWindowActive ? 0x484347 : 0x383438)
      } else {
        selectionFill = Color(hex: env.desktopWindowActive ? 0xD8D6D8 : 0xE8E7E8)
      }
      invertSelectedText = false
    } else if bordered {
      selectionFill = env.inactiveSelection
      invertSelectedText = false
    } else {
      selectionFill = .accentColor
      invertSelectedText = true
    }
    let rowInsets = sidebar
      ? EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)
      : (bordered ? DesktopBorderedListMetrics.rowInsets
        : EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8))
    let borderedSeparatorColor = bordered
      ? SeparatorShapeStyle()._resolvePrimaryColor(in: env)
      : Color.clear
    let spacing: Double
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    spacing = 20
    #else
    spacing = env.inIOS27InsetGroupedList
      ? MobileListMetrics.defaultSectionSpacing
      : ((sidebar || bordered) ? 0 : 2)
    #endif
    if EnvironmentValues.current.usesNativeVirtualization {
      let stackKey = path
      let savedKey = EnvironmentValues.current.lazyStackKey
      let savedCtx = EnvironmentValues.current.lazyContainerContext
      let savedDecorator = EnvironmentValues.current.nativeVirtualRowDecorator
      EnvironmentValues.current.lazyStackKey = stackKey
      EnvironmentValues.current.lazyContainerContext = LazyContainerContext(
        key: stackKey, axis: .verticalStack, spacing: spacing)
      if bordered {
        let selectedTag = selection?.wrappedValue.map { AnyHashable($0) }
        let selBind = selection
        let sidebarDidSelect = EnvironmentValues.current._splitSidebarDidSelect
        let defaultRowInsets = env.mobileFormRowInsets
        let defaultRowSeparator = env.mobileFormRowSeparator
        // Virtualized direct-ForEach rows are decorated one row at a time via
        // NativeVirtualRowDecoratorBox, so each row carries a bottom divider
        // suppressed when selected or hidden by .listRowSeparator(.hidden).
        EnvironmentValues.current.nativeVirtualRowDecorator = NativeVirtualRowDecoratorBox { el in
          let effectiveInsets = DesktopBorderedListMetrics.resolvedRowInsets(
            for: el,
            fallback: defaultRowInsets
          )
          let effectiveSeparator = DesktopBorderedListMetrics.resolvedRowSeparator(
            for: el,
            fallback: defaultRowSeparator
          )
          let isSel: Bool
          let rowElement: Element
          if let selBind,
            let tag = DesktopBorderedListMetrics.extractRowTag(el, selectionType: SelectionValue.self)
          {
            isSel = (tag == selectedTag)
            rowElement = DesktopBorderedListMetrics.makeSelectableRow(
              el,
              tag: tag,
              isSelected: isSel,
              selectionFill: selectionFill,
              insets: effectiveInsets,
              activatesOnPress: true,
              selectionBinding: selBind,
              sidebarDidSelect: sidebarDidSelect
            )
          } else {
            isSel = false
            rowElement = DesktopBorderedListMetrics.wrapUnselectableRow(el, insets: effectiveInsets)
          }
          var rowStackProps = NodeProps()
          rowStackProps.spacing = 0
          rowStackProps.horizontalAlignment = .leading
          rowStackProps.fillWidth = true
          el = Element(
            kind: .container(.vertical),
            props: rowStackProps,
            children: [
              rowElement,
              DesktopBorderedListMetrics.makeDivider(
                color: borderedSeparatorColor,
                visible: !isSel && effectiveSeparator.bottom != .hidden
              ),
            ],
            explicitID: rowElement.explicitID
          )
        }
      } else if let selBind = selection {
        let selectedTag = selBind.wrappedValue.map { AnyHashable($0) }
        let sidebarDidSelect = EnvironmentValues.current._splitSidebarDidSelect
        func tintSelectedTexts(_ el: inout Element) {
          el.evaluationTransformed = true
          if el.kind == .text, el.props.foreground == nil || el.props.foreground == .primary {
            el.props.foreground = .white
          } else if el.kind == .image {
            el.props.foreground = .white
          }
          for i in el.children.indices {
            tintSelectedTexts(&el.children[i])
          }
        }
        EnvironmentValues.current.nativeVirtualRowDecorator = NativeVirtualRowDecoratorBox { el in
          func applySelection(_ node: inout Element) {
            let matchedTag: AnyHashable? =
              node.tagValue
              ?? (node.explicitID.flatMap { $0.base is SelectionValue ? $0 : nil })
            if let tag = matchedTag {
              let isSel = (tag == selectedTag)
              var btnProps = NodeProps()
              btnProps.cornerRadius = 7
              btnProps.fillWidth = true
              btnProps.alignment = .leading
              btnProps.activatesOnPress = true
              btnProps.background = isSel ? selectionFill : .clear
              if isSel && invertSelectedText {
                btnProps.foreground = .white
                tintSelectedTexts(&node)
              }
              var padProps = NodeProps()
              padProps.padding = rowInsets
              padProps.fillWidth = true
              var innerProps = NodeProps()
              innerProps.fillWidth = true
              innerProps.alignment = .leading
              node = Element(
                kind: .styledButton,
                props: btnProps,
                children: [
                  Element(
                    kind: .padding,
                    props: padProps,
                    children: [Element(kind: .frame, props: innerProps, children: [node])]
                  )
                ],
                explicitID: node.explicitID ?? tag,
                action: {
                  if let typed = tag.base as? SelectionValue {
                    selBind.wrappedValue = typed
                  }
                  if let sidebarDidSelect {
                    MainActor.assumeIsolated { sidebarDidSelect.invoke() }
                  }
                }
              )
              return
            }
            for i in node.children.indices {
              applySelection(&node.children[i])
            }
          }
          applySelection(&el)
        }
      }
      defer {
        EnvironmentValues.current.lazyStackKey = savedKey
        EnvironmentValues.current.lazyContainerContext = savedCtx
        EnvironmentValues.current.nativeVirtualRowDecorator = savedDecorator
      }
      var root = _render(content, path: path)
      if bordered {
        let selectedTag = selection?.wrappedValue.map { AnyHashable($0) }
        let sidebarDidSelect = EnvironmentValues.current._splitSidebarDidSelect
        root = applyBorderedChrome(
          to: root,
          selectedTag: selectedTag,
          selectionFill: selectionFill,
          separatorColor: borderedSeparatorColor,
          defaultRowInsets: env.mobileFormRowInsets,
          defaultRowSeparator: env.mobileFormRowSeparator,
          activatesOnPress: true,
          sidebarDidSelect: sidebarDidSelect
        )
      } else if let selBind = selection {
        let selectedTag = selBind.wrappedValue.map { AnyHashable($0) }
        let sidebarDidSelect = EnvironmentValues.current._splitSidebarDidSelect
        func tintSelectedStaticTexts(_ el: inout Element) {
          el.evaluationTransformed = true
          if el.kind == .text, el.props.foreground == nil || el.props.foreground == .primary {
            el.props.foreground = .white
          } else if el.kind == .image {
            el.props.foreground = .white
          }
          for i in el.children.indices {
            tintSelectedStaticTexts(&el.children[i])
          }
        }
        func decorateStatic(_ el: inout Element) {
          if el.kind == .virtualList { return }
          if let tag = el.tagValue {
            let isSel = (tag == selectedTag)
            var btnProps = NodeProps()
            btnProps.cornerRadius = 7
            btnProps.fillWidth = true
            btnProps.alignment = .leading
            btnProps.activatesOnPress = true
            btnProps.background = isSel ? selectionFill : .clear
            if isSel && invertSelectedText {
              btnProps.foreground = .white
              tintSelectedStaticTexts(&el)
            }
            var padProps = NodeProps()
            padProps.padding = rowInsets
            padProps.fillWidth = true
            var innerProps = NodeProps()
            innerProps.fillWidth = true
            innerProps.alignment = .leading
            el = Element(
              kind: .styledButton,
              props: btnProps,
              children: [
                Element(
                  kind: .padding,
                  props: padProps,
                  children: [Element(kind: .frame, props: innerProps, children: [el])]
                )
              ],
              explicitID: el.explicitID ?? tag,
              action: {
                if let typed = tag.base as? SelectionValue {
                  selBind.wrappedValue = typed
                }
                if let sidebarDidSelect {
                  MainActor.assumeIsolated { sidebarDidSelect.invoke() }
                }
              }
            )
            return
          }
          for i in el.children.indices {
            decorateStatic(&el.children[i])
          }
        }
        decorateStatic(&root)
      }
      let (finalChildren, resolvedSpacing) = rowsWithSectionSpacing(root, spacing: spacing, env: env)
      var vp = NodeProps()
      vp.foreground = sidebarInk
      vp.spacing = resolvedSpacing
      vp.horizontalAlignment = .leading
      vp.fillWidth = true
      return Element(kind: .container(.vertical), props: vp, children: finalChildren)
    }
    var root: Element
    if Content.self is ListRowCollection.Type {
      let saved = EnvironmentValues.current.lazyContainerContext
      EnvironmentValues.current.lazyContainerContext = LazyContainerContext(
        key: path, axis: .verticalStack, spacing: spacing)
      defer { EnvironmentValues.current.lazyContainerContext = saved }
      root = _render(content, path: path)
    } else {
      root = _render(content, path: path)
    }
    let selectedTag = selection?.wrappedValue.map { AnyHashable($0) }
    let sidebarDidSelect = EnvironmentValues.current._splitSidebarDidSelect
    if bordered {
      root = applyBorderedChrome(
        to: root,
        selectedTag: selectedTag,
        selectionFill: selectionFill,
        separatorColor: borderedSeparatorColor,
        defaultRowInsets: env.mobileFormRowInsets,
        defaultRowSeparator: env.mobileFormRowSeparator,
        activatesOnPress: false,
        sidebarDidSelect: sidebarDidSelect
      )
    } else {
      func decorate(_ el: inout Element) {
        if let tag = el.tagValue {
          let isSel = (tag == selectedTag)
          let selBind = selection
          var buttonProps = NodeProps()
          buttonProps.cornerRadius = 7
          buttonProps.fillWidth = true
          buttonProps.alignment = .leading
          if isSel {
            buttonProps.background = sidebar
              ? selectionFill
              : Color { s in s == .dark ? (1, 1, 1, 0.13) : (0, 0, 0, 0.085) }
          } else {
            buttonProps.background = .clear
          }
          var padProps = NodeProps()
          padProps.padding = rowInsets
          padProps.fillWidth = true
          padProps.alignment = .leading
          el = Element(
            kind: .styledButton,
            props: buttonProps,
            children: [Element(kind: .padding, props: padProps, children: [el])],
            explicitID: el.explicitID ?? tag,
            action: {
              if let typed = tag.base as? SelectionValue {
                selBind?.wrappedValue = typed
              }
              if let sidebarDidSelect {
                MainActor.assumeIsolated { sidebarDidSelect.invoke() }
              }
            }
          )
          return
        }
        for i in el.children.indices {
          decorate(&el.children[i])
        }
      }
      decorate(&root)
    }
    let (finalChildren, resolvedSpacing) = rowsWithSectionSpacing(root, spacing: spacing, env: env)
    var vp = NodeProps()
    vp.foreground = sidebarInk
    vp.spacing = resolvedSpacing
    vp.horizontalAlignment = .leading
    vp.fillWidth = true
    vp.isLazyContainer = Content.self is ListRowCollection.Type && root.props.isLazyContainer
    var stack = Element(kind: .container(.vertical), props: vp, children: finalChildren)
    if vp.isLazyContainer { stack.lazyCacheKey = path }
    return stack
  }
  private func rowsWithSectionSpacing(
    _ root: Element, spacing: Double, env: EnvironmentValues
  ) -> ([Element], Double) {
    let rows = flattenChildren(root)
    guard let requested = env.listSectionSpacing.value, rows.contains(where: { $0.props.isListSection })
    else { return (rows, spacing) }
    let gap = max(0, Double(requested))
    if rows.allSatisfy({ $0.props.isListSection }) { return (rows, gap) }

    // Mixed lists keep their ordinary row spacing even for a zero section gap.
    var result: [Element] = []
    for (index, row) in rows.enumerated() {
      if index > 0 {
        let height = row.props.isListSection || rows[index - 1].props.isListSection ? gap : spacing
        if height > 0 {
          var props = NodeProps()
          props.frameHeight = height
          result.append(Element(kind: .frame, props: props))
        }
      }
      result.append(row)
    }
    return (result, 0)
  }

  private func decorateBorderedRows(
    _ rows: [Element],
    hasLeadingDivider: Bool,
    hasTrailingDivider: Bool,
    selectedTag: AnyHashable?,
    selectionFill: Color,
    separatorColor: Color,
    defaultRowInsets: MobileFormRowInsets?,
    defaultRowSeparator: MobileFormRowSeparator?,
    activatesOnPress: Bool,
    sidebarDidSelect: _SplitSidebarSelectionHandler?
  ) -> [Element] {
    guard !rows.isEmpty else { return [] }
    var decorated: [Element] = []
    var selectedFlags: [Bool] = []
    var separators: [MobileFormRowSeparator] = []
    decorated.reserveCapacity(rows.count)
    selectedFlags.reserveCapacity(rows.count)
    separators.reserveCapacity(rows.count)

    for row in rows {
      let effectiveInsets = DesktopBorderedListMetrics.resolvedRowInsets(
        for: row,
        fallback: defaultRowInsets
      )
      let effectiveSeparator = DesktopBorderedListMetrics.resolvedRowSeparator(
        for: row,
        fallback: defaultRowSeparator
      )
      separators.append(effectiveSeparator)
      if let selBind = selection,
        let tag = DesktopBorderedListMetrics.extractRowTag(row, selectionType: SelectionValue.self)
      {
        let isSel = (tag == selectedTag)
        decorated.append(
          DesktopBorderedListMetrics.makeSelectableRow(
            row,
            tag: tag,
            isSelected: isSel,
            selectionFill: selectionFill,
            insets: effectiveInsets,
            activatesOnPress: activatesOnPress,
            selectionBinding: selBind,
            sidebarDidSelect: sidebarDidSelect
          )
        )
        selectedFlags.append(isSel)
      } else {
        decorated.append(DesktopBorderedListMetrics.wrapUnselectableRow(row, insets: effectiveInsets))
        selectedFlags.append(false)
      }
    }

    var result: [Element] = []
    result.reserveCapacity(decorated.count * 2 + 2)
    if hasLeadingDivider {
      result.append(
        DesktopBorderedListMetrics.makeDivider(
          color: separatorColor,
          visible: !selectedFlags[0] && separators[0].top != .hidden
        )
      )
    }
    for idx in decorated.indices {
      if idx > 0 {
        result.append(
          DesktopBorderedListMetrics.makeDivider(
            color: separatorColor,
            visible: !selectedFlags[idx - 1]
              && !selectedFlags[idx]
              && separators[idx - 1].bottom != .hidden
              && separators[idx].top != .hidden
          )
        )
      }
      result.append(decorated[idx])
    }
    if hasTrailingDivider {
      let last = decorated.count - 1
      result.append(
        DesktopBorderedListMetrics.makeDivider(
          color: separatorColor,
          visible: !selectedFlags[last] && separators[last].bottom != .hidden
        )
      )
    }
    return result
  }

  private func applyBorderedChrome(
    to root: Element,
    selectedTag: AnyHashable?,
    selectionFill: Color,
    separatorColor: Color,
    defaultRowInsets: MobileFormRowInsets?,
    defaultRowSeparator: MobileFormRowSeparator?,
    activatesOnPress: Bool,
    sidebarDidSelect: _SplitSidebarSelectionHandler?
  ) -> Element {
    let roleKey = ObjectIdentifier(_BorderedListSectionRoleKey.self)
    var updatedRoot = root

    func decorateSections(_ el: inout Element) -> Bool {
      if el.kind == .virtualList { return false }
      if el.kind == .container(.vertical),
        let rowsIndex = el.children.firstIndex(where: {
          ($0.layoutValues[roleKey] as? _BorderedListSectionRole) == .rows
        })
      {
        let hasHeader = el.children.contains {
          ($0.layoutValues[roleKey] as? _BorderedListSectionRole) == .header
        }
        let hasFooter = el.children.contains {
          ($0.layoutValues[roleKey] as? _BorderedListSectionRole) == .footer
        }
        let sectionInsets =
          (el.children[rowsIndex].layoutValues[ObjectIdentifier(MobileFormRowInsets.self)]
            as? MobileFormRowInsets)
          ?? defaultRowInsets
        let sectionSeparator =
          (el.children[rowsIndex].layoutValues[ObjectIdentifier(MobileFormRowSeparator.self)]
            as? MobileFormRowSeparator)
          ?? defaultRowSeparator
        let updatedRows = decorateBorderedRows(
          el.children[rowsIndex].children,
          hasLeadingDivider: hasHeader,
          hasTrailingDivider: hasFooter,
          selectedTag: selectedTag,
          selectionFill: selectionFill,
          separatorColor: separatorColor,
          defaultRowInsets: sectionInsets,
          defaultRowSeparator: sectionSeparator,
          activatesOnPress: activatesOnPress,
          sidebarDidSelect: sidebarDidSelect
        )
        el.children[rowsIndex].children = updatedRows
        el.children[rowsIndex].markExternallyTransformedIfEvaluated()
        el.markExternallyTransformedIfEvaluated()
        return true
      }
      var mutated = false
      for i in el.children.indices {
        if decorateSections(&el.children[i]) {
          mutated = true
        }
      }
      if mutated {
        el.markExternallyTransformedIfEvaluated()
      }
      return mutated
    }

    _ = decorateSections(&updatedRoot)

    let topItems = flattenChildren(updatedRoot)
    let hasDirectRows = topItems.contains { !$0.props.isListSection && $0.kind != .virtualList }
    guard hasDirectRows else { return updatedRoot }

    var processed: [Element] = []
    var pendingRun: [Element] = []

    func flushPendingRun() {
      guard !pendingRun.isEmpty else { return }
      processed.append(
        contentsOf: decorateBorderedRows(
          pendingRun,
          hasLeadingDivider: false,
          hasTrailingDivider: false,
          selectedTag: selectedTag,
          selectionFill: selectionFill,
          separatorColor: separatorColor,
          defaultRowInsets: defaultRowInsets,
          defaultRowSeparator: defaultRowSeparator,
          activatesOnPress: activatesOnPress,
          sidebarDidSelect: sidebarDidSelect
        )
      )
      pendingRun.removeAll(keepingCapacity: true)
    }

    for item in topItems {
      if item.props.isListSection || item.kind == .virtualList {
        flushPendingRun()
        processed.append(item)
      } else {
        pendingRun.append(item)
      }
    }
    flushPendingRun()

    var fragmentProps = NodeProps()
    fragmentProps.isLazyContainer = updatedRoot.props.isLazyContainer
    var fragment = Element(kind: .fragment, props: fragmentProps, children: processed)
    fragment.markExternallyTransformedIfEvaluated()
    return fragment
  }

}

public protocol DynamicViewContent: View {
  associatedtype Data: Collection
  var data: Data { get }
}

public struct List<SelectionValue: Hashable, Content: View>: View {
  let selection: Binding<SelectionValue?>?
  let content: Content

  public init(selection: Binding<SelectionValue?>, @ViewBuilder content: () -> Content) {
    self.selection = selection
    self.content = content()
  }

  public init(selection: Binding<SelectionValue?>?, @ViewBuilder content: () -> Content) {
    self.selection = selection
    self.content = content()
  }

  @_disfavoredOverload
  public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
    self.selection = Binding<SelectionValue?>(
      get: { selection.wrappedValue },
      set: { if let v = $0 { selection.wrappedValue = v } }
    )
    self.content = content()
  }

  public init(@ViewBuilder content: () -> Content) where SelectionValue == Never {
    self.selection = nil
    self.content = content()
  }

  public init<Data: RandomAccessCollection, RowContent: View>(
    _ data: Data,
    selection: Binding<SelectionValue?>? = nil,
    @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent
  ) where Data.Element: Identifiable, Content == ForEach<Data, Data.Element.ID, RowContent> {
    self.selection = selection
    self.content = ForEach(data, content: rowContent)
  }

  public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(
    _ data: Data,
    id: KeyPath<Data.Element, ID>,
    selection: Binding<SelectionValue?>? = nil,
    @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent
  ) where Content == ForEach<Data, ID, RowContent> {
    self.selection = selection
    self.content = ForEach(data, id: id, content: rowContent)
  }

  public var body: some View {
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    ScrollView(.vertical) {
      SelectableListBody(selection: selection, content: content)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.inGroupedForm, true)
    }
    .background(
      EnvironmentValues.current.scrollContentBackgroundHidden ? Color.clear :
        Color { s in s == .dark ? (0, 0, 0, 1) : (0.949, 0.949, 0.969, 1) }
    )
    #else
    let env = EnvironmentValues.current
    let isBordered = env.isBorderedList
    let isIOS27InsetGrouped = env.usesIOS27InsetGroupedList
    if isIOS27InsetGrouped {
      let backdropColor = env.resolveIOS27InsetGroupedBackdrop()
      ScrollView(.vertical) {
        SelectableListBody(selection: selection, content: content)
          .padding(MobileListMetrics.listContentInsets)
          .frame(maxWidth: .infinity, alignment: .leading)
          .environment(\.inGroupedForm, false)
          .environment(\.inIOS27InsetGroupedList, true)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .background(backdropColor)
    } else {
      let scroll = ScrollView(.vertical) {
        SelectableListBody(selection: selection, content: content)
          .padding(env.isSidebarList
            ? EdgeInsets(top: 0, leading: max(0, 10 - env.desktopSidebarInset),
              bottom: 10, trailing: 10)
            : (isBordered ? EdgeInsets.zero
              : EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)))
          .frame(maxWidth: .infinity, alignment: .leading)
          .environment(\.inGroupedForm, false)
          .environment(\.inIOS27InsetGroupedList, false)
      }
      if isBordered {
        let borderedBackground: Color = env.scrollContentBackgroundHidden
          ? .clear
          : DesktopSplitViewPalette.detailBackground
        let borderedStroke = SeparatorShapeStyle()._resolvePrimaryColor(in: env)
        scroll
          .background(borderedBackground, in: Rectangle())
          .overlay {
            Rectangle()
              .strokeBorder(borderedStroke, lineWidth: 1)
              .allowsHitTesting(false)
          }
      } else {
        scroll
      }
    }
    #endif
  }
}

// MARK: - Toolbar & Searchable

enum _ToolbarRegion: Equatable, Hashable, Sendable {
  case leading
  case principal
  case trailing
  case secondary
  case bottom
  case status
  case keyboard
}

public struct ToolbarItemPlacement: Equatable, Hashable, Sendable {
  enum Kind: String, Equatable, Hashable, Sendable {
    case automatic
    case principal
    case navigation
    case primaryAction
    case secondaryAction
    case status
    case confirmationAction
    case cancellationAction
    case destructiveAction
    case keyboard
    case topBarLeading
    case topBarTrailing
    case bottomBar
    case navigationBarLeading
    case navigationBarTrailing
  }

  let kind: Kind

  var region: _ToolbarRegion {
    switch kind {
    case .navigation, .topBarLeading, .navigationBarLeading, .cancellationAction:
      return .leading
    case .principal:
      return .principal
    case .automatic, .primaryAction, .confirmationAction, .topBarTrailing, .navigationBarTrailing,
      .destructiveAction:
      return .trailing
    case .secondaryAction:
      return .secondary
    case .bottomBar:
      return .bottom
    case .status:
      return .status
    case .keyboard:
      return .keyboard
    }
  }

  public static let automatic = ToolbarItemPlacement(kind: .automatic)
  public static let principal = ToolbarItemPlacement(kind: .principal)
  public static let navigation = ToolbarItemPlacement(kind: .navigation)
  public static let primaryAction = ToolbarItemPlacement(kind: .primaryAction)
  public static let secondaryAction = ToolbarItemPlacement(kind: .secondaryAction)
  public static let status = ToolbarItemPlacement(kind: .status)
  public static let confirmationAction = ToolbarItemPlacement(kind: .confirmationAction)
  public static let cancellationAction = ToolbarItemPlacement(kind: .cancellationAction)
  public static let destructiveAction = ToolbarItemPlacement(kind: .destructiveAction)
  public static let keyboard = ToolbarItemPlacement(kind: .keyboard)
  public static let topBarLeading = ToolbarItemPlacement(kind: .topBarLeading)
  public static let topBarTrailing = ToolbarItemPlacement(kind: .topBarTrailing)
  public static let bottomBar = ToolbarItemPlacement(kind: .bottomBar)
  public static let navigationBarLeading = ToolbarItemPlacement(kind: .navigationBarLeading)
  public static let navigationBarTrailing = ToolbarItemPlacement(kind: .navigationBarTrailing)
}

public struct ToolbarPlacement: Equatable, Hashable, Sendable {
  enum Kind: Int, Equatable, Hashable, Sendable {
    case automatic = 0
    case bottomBar = 1
    case navigationBar = 2
    case tabBar = 3
    case windowToolbar = 4
  }

  let kind: Kind

  public static let automatic = ToolbarPlacement(kind: .automatic)
  public static let bottomBar = ToolbarPlacement(kind: .bottomBar)
  public static let navigationBar = ToolbarPlacement(kind: .navigationBar)
  public static let tabBar = ToolbarPlacement(kind: .tabBar)
  public static let windowToolbar = ToolbarPlacement(kind: .windowToolbar)
}

public enum SpacerSizing: Equatable, Hashable, Sendable {
  case flexible
  case fixed
}

public struct ToolbarRemoving: Equatable, Hashable, Sendable {
  private let rawValue: Int
  private init(rawValue: Int) { self.rawValue = rawValue }
  public static let sidebarToggle = ToolbarRemoving(rawValue: 0)
}

public struct ToolbarTitleDisplayMode: Equatable, Hashable, Sendable {
  enum Kind: Int, Equatable, Hashable, Sendable {
    case automatic = 0
    case inline = 1
    case large = 2
    case inlineLarge = 3
  }
  let kind: Kind
  public static let automatic = ToolbarTitleDisplayMode(kind: .automatic)
  public static let inline = ToolbarTitleDisplayMode(kind: .inline)
  public static let large = ToolbarTitleDisplayMode(kind: .large)
  public static let inlineLarge = ToolbarTitleDisplayMode(kind: .inlineLarge)

  var navDisplayMode: NavigationBarItem.TitleDisplayMode {
    switch kind {
    case .automatic: return .automatic
    case .inline: return .inline
    case .large, .inlineLarge: return .large
    }
  }
}

public enum NavigationBarItem {
  public enum TitleDisplayMode: Equatable, Hashable, Sendable {
    case automatic
    case inline
    case large
  }
}

struct _CollectedToolbarSlots {
  var leading: [AnyView] = []
  var principal: [AnyView] = []
  var trailing: [AnyView] = []
  var secondary: [AnyView] = []
  var bottom: [AnyView] = []
  var status: [AnyView] = []
  var keyboard: [AnyView] = []

  var hasTopBarItems: Bool {
    !leading.isEmpty || !principal.isEmpty || !trailing.isEmpty || !secondary.isEmpty
  }

  var hasBottomBarItems: Bool {
    !bottom.isEmpty || !status.isEmpty
  }

  var hasKeyboardItems: Bool {
    !keyboard.isEmpty
  }

  var isEmpty: Bool {
    !hasTopBarItems && !hasBottomBarItems && !hasKeyboardItems
  }

  mutating func append(_ view: AnyView, placement: ToolbarItemPlacement) {
    switch placement.region {
    case .leading: leading.append(view)
    case .principal: principal.append(view)
    case .trailing: trailing.append(view)
    case .secondary: secondary.append(view)
    case .bottom: bottom.append(view)
    case .status: status.append(view)
    case .keyboard: keyboard.append(view)
    }
  }

  mutating func merge(_ other: _CollectedToolbarSlots) {
    leading.append(contentsOf: other.leading)
    principal.append(contentsOf: other.principal)
    trailing.append(contentsOf: other.trailing)
    secondary.append(contentsOf: other.secondary)
    bottom.append(contentsOf: other.bottom)
    status.append(contentsOf: other.status)
    keyboard.append(contentsOf: other.keyboard)
  }
}

final class _ToolbarSlotExtractor {
  var slots = _CollectedToolbarSlots()
  var capturedAny = false
}

final class _NavigationChromeCollector {
  var title: String? = nil
  var titleDisplayMode: NavigationBarItem.TitleDisplayMode? = nil
  var toolbarTitleDisplayMode: ToolbarTitleDisplayMode? = nil
  var toolbarSlots = _CollectedToolbarSlots()
  var toolbarSearchView: AnyView? = nil
  var keepsSearchDrawerVisible = false
  var barVisibilities: [ToolbarPlacement: Visibility] = [:]

  func resolvedVisibility(for bar: ToolbarPlacement) -> Visibility {
    barVisibilities[bar] ?? barVisibilities[.automatic] ?? .automatic
  }
}

final class _TabBarVisibilityCollector {
  var explicitTabBarVisibility: Visibility? = nil
  var automaticBarVisibility: Visibility? = nil

  var resolvedVisibility: Visibility {
    explicitTabBarVisibility ?? automaticBarVisibility ?? .automatic
  }

  func record(_ visibility: Visibility, for bar: ToolbarPlacement) {
    switch bar.kind {
    case .tabBar:
      explicitTabBarVisibility = visibility
    case .automatic:
      automaticBarVisibility = visibility
    default:
      break
    }
  }
}

private enum _ActiveToolbarSlotExtractorKey: EnvironmentKey {
  static let defaultValue: _ToolbarSlotExtractor? = nil
}

private enum _NavigationChromeCollectorKey: EnvironmentKey {
  static let defaultValue: _NavigationChromeCollector? = nil
}

private enum _TabBarVisibilityCollectorKey: EnvironmentKey {
  static let defaultValue: _TabBarVisibilityCollector? = nil
}

private enum _ToolbarBarVisibilitiesKey: EnvironmentKey {
  static let defaultValue: [ToolbarPlacement: Visibility] = [:]
}

private enum _ToolbarSharedBackgroundVisibilityKey: EnvironmentKey {
  static let defaultValue: Visibility = .automatic
}

private enum _NavigationTitleDisplayModeOverrideKey: EnvironmentKey {
  static let defaultValue: NavigationBarItem.TitleDisplayMode? = nil
}

private enum _ToolbarTitleDisplayModeOverrideKey: EnvironmentKey {
  static let defaultValue: ToolbarTitleDisplayMode? = nil
}

private enum _InSplitSidebarKey: EnvironmentKey {
  static let defaultValue: Bool = false
}

struct _SidebarSearchBox {
  let view: AnyView
}

private enum _SidebarSearchBoxKey: EnvironmentKey {
  static let defaultValue: _SidebarSearchBox? = nil
}

extension EnvironmentValues {
  var _activeToolbarSlotExtractor: _ToolbarSlotExtractor? {
    get { self[_ActiveToolbarSlotExtractorKey.self] }
    set { self[_ActiveToolbarSlotExtractorKey.self] = newValue }
  }

  var _navigationChromeCollector: _NavigationChromeCollector? {
    get { self[_NavigationChromeCollectorKey.self] }
    set { self[_NavigationChromeCollectorKey.self] = newValue }
  }

  var _tabBarVisibilityCollector: _TabBarVisibilityCollector? {
    get { self[_TabBarVisibilityCollectorKey.self] }
    set { self[_TabBarVisibilityCollectorKey.self] = newValue }
  }

  package var toolbarBarVisibilities: [ToolbarPlacement: Visibility] {
    get { self[_ToolbarBarVisibilitiesKey.self] }
    set { self[_ToolbarBarVisibilitiesKey.self] = newValue }
  }

  package var toolbarSharedBackgroundVisibility: Visibility {
    get { self[_ToolbarSharedBackgroundVisibilityKey.self] }
    set { self[_ToolbarSharedBackgroundVisibilityKey.self] = newValue }
  }

  var _navigationTitleDisplayModeOverride: NavigationBarItem.TitleDisplayMode? {
    get { self[_NavigationTitleDisplayModeOverrideKey.self] }
    set { self[_NavigationTitleDisplayModeOverrideKey.self] = newValue }
  }

  package var _toolbarTitleDisplayModeOverride: ToolbarTitleDisplayMode? {
    get { self[_ToolbarTitleDisplayModeOverrideKey.self] }
    set { self[_ToolbarTitleDisplayModeOverrideKey.self] = newValue }
  }

  var _inSplitSidebar: Bool {
    get { self[_InSplitSidebarKey.self] }
    set { self[_InSplitSidebarKey.self] = newValue }
  }

  var _sidebarSearchBox: _SidebarSearchBox? {
    get { self[_SidebarSearchBoxKey.self] }
    set { self[_SidebarSearchBoxKey.self] = newValue }
  }
}

struct _NavigationTitleDisplayModePreferenceKey: PreferenceKey {
  static let defaultValue: NavigationBarItem.TitleDisplayMode? = nil
  static func reduce(
    value: inout NavigationBarItem.TitleDisplayMode?,
    nextValue: () -> NavigationBarItem.TitleDisplayMode?
  ) {
    if let next = nextValue() { value = next }
  }
}

@MainActor
func _extractToolbarSlots<V: View>(from toolbar: V) -> _CollectedToolbarSlots {
  let extractor = _ToolbarSlotExtractor()
  let saved = EnvironmentValues.current._activeToolbarSlotExtractor
  EnvironmentValues.current._activeToolbarSlotExtractor = extractor
  let probe = withDetachedViewPath { _render(toolbar, path: $0) }
  EnvironmentValues.current._activeToolbarSlotExtractor = saved
  if extractor.capturedAny {
    return extractor.slots
  }
  let flattened = flattenChildren(probe)
  if !flattened.isEmpty {
    extractor.slots.append(AnyView(toolbar), placement: .automatic)
  }
  return extractor.slots
}

private struct _ToolbarItemPrimitiveView<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let placement: ToolbarItemPlacement
  let content: Content

  var body: Never { fatalError("_ToolbarItemPrimitiveView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    if let extractor = EnvironmentValues.current._activeToolbarSlotExtractor {
      extractor.capturedAny = true
      extractor.slots.append(AnyView(content), placement: placement)
      return Element(kind: .empty)
    }
    return _render(content, path: path)
  }
}

@MainActor @preconcurrency
public protocol ToolbarContent: View {}

extension EmptyView: ToolbarContent {}
extension TupleView: ToolbarContent {}
extension OptionalView: ToolbarContent {}
extension _ConditionalContent: ToolbarContent {}
extension ArrayView: ToolbarContent {}
extension AnyView: ToolbarContent {}

@resultBuilder
public enum ToolbarContentBuilder {
  public static func buildExpression<C: ToolbarContent>(_ content: C) -> C { content }
  public static func buildBlock() -> EmptyView { EmptyView() }
  public static func buildBlock<C: ToolbarContent>(_ content: C) -> C { content }
  public static func buildBlock<each C: ToolbarContent>(_ content: repeat each C) -> TupleView {
    var children: [any View] = []
    for child in repeat each content {
      children.append(child)
    }
    return TupleView(children)
  }
  public static func buildOptional<C: ToolbarContent>(_ content: C?) -> OptionalView<C> {
    OptionalView(content)
  }
  public static func buildEither<T: ToolbarContent, F: ToolbarContent>(
    first content: T
  ) -> _ConditionalContent<T, F> { .first(content) }
  public static func buildEither<T: ToolbarContent, F: ToolbarContent>(
    second content: F
  ) -> _ConditionalContent<T, F> { .second(content) }
  public static func buildArray<C: ToolbarContent>(_ components: [C]) -> ArrayView<C> {
    ArrayView(components)
  }
  public static func buildLimitedAvailability<C: ToolbarContent>(_ component: C) -> AnyView {
    AnyView(component)
  }
}

public struct ToolbarItem<ID, Content: View>: ToolbarContent {
  let placement: ToolbarItemPlacement
  let content: Content
  package var sharedBackgroundVisibilityValue: Visibility = .automatic

  public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content)
  where ID == Void {
    self.placement = placement
    self.content = content()
  }
  public init(id: ID, placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
    self.placement = placement
    self.content = content()
  }

  /// Controls whether this toolbar item shares a grouped background capsule with adjacent items.
  public func sharedBackgroundVisibility(_ visibility: Visibility) -> ToolbarItem<ID, Content> {
    var copy = self
    copy.sharedBackgroundVisibilityValue = visibility
    return copy
  }

  public var body: some View {
    _ToolbarItemPrimitiveView(
      placement: placement,
      content: content.environment(\.toolbarSharedBackgroundVisibility, sharedBackgroundVisibilityValue)
    )
  }
}

public struct ToolbarSpacer: ToolbarContent {
  public let sizing: SpacerSizing
  public let placement: ToolbarItemPlacement

  public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {
    self.sizing = sizing
    self.placement = placement
  }

  public var body: some View {
    _ToolbarItemPrimitiveView(
      placement: placement,
      content: Group {
        switch sizing {
        case .fixed:
          Color.clear.frame(width: 8, height: 1).accessibilityHidden(true)
        case .flexible:
          Spacer(minLength: 0)
        }
      }
    )
  }
}

public struct _ToolbarSharedBackgroundVisibilityContent<Content: ToolbarContent>: ToolbarContent {
  let content: Content
  let visibility: Visibility

  public var body: some View {
    content.environment(\.toolbarSharedBackgroundVisibility, visibility)
  }
}

extension ToolbarContent {
  /// Controls whether items inside this toolbar content share a grouped background capsule.
  public func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent {
    _ToolbarSharedBackgroundVisibilityContent(content: self, visibility: visibility)
  }
}

public struct ToolbarItemGroup<Content: View>: ToolbarContent {
  let placement: ToolbarItemPlacement
  let content: Content
  public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
    self.placement = placement
    self.content = content()
  }
  public var body: some View {
    _ToolbarItemPrimitiveView(placement: placement, content: HStack(spacing: 8) { content })
  }
}

struct _SecondaryOverflowMenuButton: View {
  let items: [AnyView]
  @State private var expanded = false

  var body: some View {
    Button {
      expanded.toggle()
    } label: {
      Image(systemName: "ellipsis.circle")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(Color.accentColor)
        .frame(width: 28, height: 28)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("More")
    ._menuPopover(isPresented: $expanded, arrowEdge: .top) {
      VStack(alignment: .leading, spacing: 4) {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
          item
        }
      }
      ._menuPopupChrome()
    }
  }
}

struct NavigationBarButtonStyle: ButtonStyle {
  var horizontalPadding: CGFloat = 14

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let tint = configuration.role == .destructive ? Color.red : env.tint
    configuration.label
      .font(.system(size: 15))
      .lineLimit(1)
      .foregroundStyle(tint)
      .padding(.horizontal, horizontalPadding)
      .frame(minWidth: 44, minHeight: 44)
      .glassEffect(.regular, in: Capsule())
      .opacity(!env.isEnabled ? 0.42 : configuration.isPressed ? 0.65 : 1)
  }
}

struct _ToolbarSlotsRowView: View {
  let items: [AnyView]
  let slotKind: String
  var backAction: (() -> Void)? = nil

  var body: some View {
    SemanticControlWrapper(
      semantic: SemanticControl(kind: slotKind),
      content: HStack(spacing: 8) {
        if let backAction {
          Button(action: backAction) {
            Image(systemName: "chevron.backward")
              .font(.system(size: 30, weight: .semibold))
          }
          .buttonStyle(NavigationBarButtonStyle(horizontalPadding: 0))
          .accessibilityLabel("Back")
        }
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
          #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
          item.buttonStyle(NavigationBarButtonStyle())
          #else
          item
          #endif
        }
      }
    )
  }
}

struct _ToolbarBottomBarView: View {
  let bottomItems: [AnyView]
  let statusItems: [AnyView]

  var body: some View {
    SemanticControlWrapper(
      semantic: SemanticControl(kind: "bottomBar"),
      content: VStack(spacing: 0) {
        Divider()
        ZStack {
          HStack(spacing: 12) {
            ForEach(Array(bottomItems.enumerated()), id: \.offset) { idx, item in
              if idx > 0 {
                Spacer(minLength: 8)
              }
              item
            }
          }
          if !statusItems.isEmpty {
            HStack(spacing: 6) {
              ForEach(Array(statusItems.enumerated()), id: \.offset) { _, item in
                item
              }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
          }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .controlSurface(Color { s in s == .dark ? (0.11, 0.11, 0.12, 1) : (0.97, 0.97, 0.98, 1) }, in: Rectangle())
      }
    )
  }
}

struct _ToolbarKeyboardAccessoryView: View {
  let items: [AnyView]

  var body: some View {
    SemanticControlWrapper(
      semantic: SemanticControl(kind: "keyboardToolbar"),
      content: VStack(spacing: 0) {
        Divider()
        HStack(spacing: 10) {
          Spacer(minLength: 4)
          ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            item
          }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
        .controlSurface(Color { s in s == .dark ? (0.14, 0.14, 0.16, 1) : (0.95, 0.95, 0.97, 1) }, in: Rectangle())
      }
    )
  }
}

private struct _ToolbarHostView<Content: View, Toolbar: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let toolbar: Toolbar

  var body: Never { fatalError("_ToolbarHostView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let slots = _extractToolbarSlots(from: toolbar)
    if let collector = EnvironmentValues.current._navigationChromeCollector {
      collector.toolbarSlots.merge(slots)
      return _render(content, path: path)
    }
    if slots.isEmpty {
      return _render(content, path: path)
    }
    let desktop = EnvironmentValues.current.drawsDesktopControls
    let hasTop = slots.hasTopBarItems
    let hasBottom = slots.hasBottomBarItems
    let hasKeyboard = slots.hasKeyboardItems && (desktop || EnvironmentValues.current.hasFocusedEditor)
    let wrapped = VStack(spacing: 0) {
      if hasTop {
        ZStack {
          HStack(spacing: 8) {
            if !slots.leading.isEmpty {
              _ToolbarSlotsRowView(items: slots.leading, slotKind: "navBarLeading")
            }
            Spacer(minLength: 8)
            if !slots.secondary.isEmpty {
              if desktop {
                _ToolbarSlotsRowView(items: slots.secondary, slotKind: "navBarSecondary")
              } else {
                _SecondaryOverflowMenuButton(items: slots.secondary)
              }
            }
            if !slots.trailing.isEmpty {
              _ToolbarSlotsRowView(items: slots.trailing, slotKind: "navBarTrailing")
            }
          }
          if !slots.principal.isEmpty {
            _ToolbarSlotsRowView(items: slots.principal, slotKind: "navBarPrincipal")
          }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .background(Color { s in s == .dark ? (0.13, 0.13, 0.145, 1) : (0.96, 0.96, 0.97, 1) })
        Divider()
      }
      content
        .environment(\._navigationToolbarContent, _ToolbarContentBox(view: AnyView(toolbar)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      if hasBottom {
        _ToolbarBottomBarView(bottomItems: slots.bottom, statusItems: slots.status)
      }
      if hasKeyboard {
        _ToolbarKeyboardAccessoryView(items: slots.keyboard)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    return _render(wrapped, path: path)
  }
}

public struct SearchFieldPlacement: Equatable, Hashable, Sendable {
  public struct NavigationBarDrawerDisplayMode: Equatable, Hashable, Sendable {
    enum Kind: Int, Equatable, Hashable, Sendable {
      case automatic = 0
      case always = 1
    }
    let kind: Kind
    public static let automatic = NavigationBarDrawerDisplayMode(kind: .automatic)
    public static let always = NavigationBarDrawerDisplayMode(kind: .always)
  }

  enum Kind: Equatable, Hashable, Sendable {
    case automatic
    case sidebar
    case toolbar
    case navigationBarDrawer(NavigationBarDrawerDisplayMode)
  }

  let kind: Kind

  public static let automatic = SearchFieldPlacement(kind: .automatic)
  public static let sidebar = SearchFieldPlacement(kind: .sidebar)
  public static let toolbar = SearchFieldPlacement(kind: .toolbar)
  public static let navigationBarDrawer = SearchFieldPlacement(kind: .navigationBarDrawer(.automatic))
  public static func navigationBarDrawer(
    displayMode: NavigationBarDrawerDisplayMode
  ) -> SearchFieldPlacement {
    SearchFieldPlacement(kind: .navigationBarDrawer(displayMode))
  }

  package var wireStyleName: String {
    switch kind {
    case .automatic: return "automatic"
    case .sidebar: return "sidebar"
    case .toolbar: return "toolbar"
    case .navigationBarDrawer(let mode):
      return mode == .always ? "navigationBarDrawer.always" : "navigationBarDrawer.automatic"
    }
  }
}

private struct _NavigationTitleDisplayModeModifier<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let displayMode: NavigationBarItem.TitleDisplayMode
  let toolbarDisplayMode: ToolbarTitleDisplayMode?

  init(
    content: Content,
    displayMode: NavigationBarItem.TitleDisplayMode,
    toolbarDisplayMode: ToolbarTitleDisplayMode? = nil
  ) {
    self.content = content
    self.displayMode = displayMode
    self.toolbarDisplayMode = toolbarDisplayMode
  }

  var body: Never { fatalError("_NavigationTitleDisplayModeModifier is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    if let collector = EnvironmentValues.current._navigationChromeCollector {
      collector.titleDisplayMode = displayMode
      if let toolbarDisplayMode {
        collector.toolbarTitleDisplayMode = toolbarDisplayMode
      }
    }
    return _render(
      content
        .preference(key: _NavigationTitleDisplayModePreferenceKey.self, value: displayMode)
        .environment(\._navigationTitleDisplayModeOverride, displayMode)
        .environment(\._toolbarTitleDisplayModeOverride, toolbarDisplayMode),
      path: path
    )
  }
}

private struct _ToolbarVisibilityModifier<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let visibility: Visibility
  let bars: [ToolbarPlacement]

  var body: Never { fatalError("_ToolbarVisibilityModifier is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let resolvedBars = bars.isEmpty ? [.automatic] : bars
    if let collector = EnvironmentValues.current._navigationChromeCollector {
      for bar in resolvedBars {
        collector.barVisibilities[bar] = visibility
      }
    }
    if let tabCollector = EnvironmentValues.current._tabBarVisibilityCollector {
      for bar in resolvedBars {
        tabCollector.record(visibility, for: bar)
      }
    }
    return _render(
      content.transformEnvironment(\.toolbarBarVisibilities) { map in
        for bar in resolvedBars {
          map[bar] = visibility
        }
      },
      path: path
    )
  }
}

private struct _SearchableControlView: View {
  let text: Binding<String>
  let isPresented: Binding<Bool>?
  let placement: SearchFieldPlacement
  let promptText: String

  var body: some View {
    let env = EnvironmentValues.current
    let effectivePlacement: SearchFieldPlacement = {
      if placement == .automatic {
        if env._inSplitSidebar { return .sidebar }
        if env.drawsDesktopControls { return .toolbar }
        return .navigationBarDrawer(displayMode: .automatic)
      }
      return placement
    }()
    let isCompactToolbar = effectivePlacement == .toolbar
    let isSidebar = effectivePlacement == .sidebar
    let isMobileDrawer = !env.drawsDesktopControls && !isCompactToolbar && !isSidebar
    let isActive = isPresented?.wrappedValue ?? !text.wrappedValue.isEmpty
    let isCollapsedToolbarButton =
      isCompactToolbar && isPresented != nil && !isActive && text.wrappedValue.isEmpty
    let isCollapsedDrawer: Bool = {
      if case .navigationBarDrawer(let mode) = effectivePlacement.kind,
        mode == .automatic,
        let isPresented,
        !isPresented.wrappedValue,
        text.wrappedValue.isEmpty
      {
        return true
      }
      return false
    }()

    if isCollapsedDrawer {
      EmptyView()
    } else if isCollapsedToolbarButton {
      Button {
        isPresented?.wrappedValue = true
      } label: {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 15, weight: .medium))
          .foregroundStyle(Color.accentColor)
          .frame(width: 30, height: 30)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(promptText)
    } else {
      let field = SemanticControlWrapper(
        semantic: SemanticControl(
          kind: "searchField",
          boolValue: isActive,
          title: promptText,
          subtitle: text.wrappedValue,
          styleName: effectivePlacement.wireStyleName,
          tint: env.tint
        ),
        content: HStack(spacing: 6) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: isCompactToolbar ? 12 : 13, weight: .medium))
            .foregroundStyle(.secondary)
          TextField(promptText, text: text)
            .textFieldStyle(.plain)
            .font(.callout)
            .onSubmit {
              isPresented?.wrappedValue = true
            }
          if !text.wrappedValue.isEmpty {
            Button {
              text.wrappedValue = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear")
          }
          if isPresented != nil && isActive {
            Button("Cancel") {
              text.wrappedValue = ""
              isPresented?.wrappedValue = false
            }
            .buttonStyle(.plain)
            .font(.callout)
            .foregroundStyle(Color.accentColor)
          }
        }
        .padding(.horizontal, isMobileDrawer ? 14 : 10)
        .padding(.vertical, isCompactToolbar ? 4 : 6)
        .frame(minHeight: isCompactToolbar ? 30 : (isMobileDrawer ? 44 : 34))
        .background(
          Color { s in s == .dark ? (1, 1, 1, 0.09) : (0, 0, 0, 0.06) },
          in: RoundedRectangle(cornerRadius: isCompactToolbar ? 15 : (isMobileDrawer ? 22 : 10))
        )
        .overlay {
          RoundedRectangle(cornerRadius: isCompactToolbar ? 15 : (isMobileDrawer ? 22 : 10))
            .strokeBorder(
              Color { s in s == .dark ? (1, 1, 1, 0.10) : (0, 0, 0, 0.08) },
              lineWidth: 1
            )
            .allowsHitTesting(false)
        },
        boolAction: { active in
          isPresented?.wrappedValue = active
          if !active {
            text.wrappedValue = ""
          }
        },
        textAction: { newValue in
          if text.wrappedValue != newValue {
            text.wrappedValue = newValue
          }
          if !newValue.isEmpty && isPresented?.wrappedValue == false {
            isPresented?.wrappedValue = true
          }
        },
        textValue: text.wrappedValue,
        placeholderValue: promptText
      )
      TransformView(content: field) { el in
        el.props.keyboardType = env.keyboardTypeName
        el.props.autocapitalization = env.textInputAutocapitalization?.wireName
      }
      .padding(
        isCompactToolbar
          ? EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
          : (isSidebar
            ? EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
            : (isMobileDrawer ? EdgeInsets(top: 4, leading: 16, bottom: 2, trailing: 16)
              : EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)))
      )
    }
  }
}

private struct _SearchableModifierView<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let text: Binding<String>
  let isPresented: Binding<Bool>?
  let placement: SearchFieldPlacement
  let promptText: String

  var body: Never { fatalError("_SearchableModifierView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    let resolvedPlacement: SearchFieldPlacement = {
      if placement == .automatic {
        if env._inSplitSidebar { return .sidebar }
        if env.drawsDesktopControls { return .toolbar }
        return .navigationBarDrawer(displayMode: .automatic)
      }
      return placement
    }()
    if case .navigationBarDrawer(let mode) = resolvedPlacement.kind, mode == .always {
      env._navigationChromeCollector?.keepsSearchDrawerVisible = true
    }
    let searchControl = _SearchableControlView(
      text: text,
      isPresented: isPresented,
      placement: resolvedPlacement,
      promptText: promptText
    )
    if resolvedPlacement == .toolbar, let collector = env._navigationChromeCollector {
      collector.toolbarSearchView = AnyView(
        searchControl.frame(minWidth: 120, maxWidth: 220)
      )
      return _render(content, path: path)
    }
    if resolvedPlacement == .sidebar && !env._inSplitSidebar {
      // If wrapping a NavigationSplitView, forward into its sidebar; otherwise render inline at top.
      var wrapped = _render(
        content.environment(\._sidebarSearchBox, _SidebarSearchBox(view: AnyView(searchControl))),
        path: path.appending(index: 1)
      )
      func containsSplitSearch(_ el: Element) -> Bool {
        if el.props.semanticControl?.kind == "searchField" { return true }
        return el.children.contains(where: containsSplitSearch)
      }
      if containsSplitSearch(wrapped) {
        return wrapped
      }
      wrapped = _render(
        VStack(spacing: 0) {
          searchControl
          content
        },
        path: path
      )
      return wrapped
    }
    return _render(
      VStack(spacing: 0) {
        searchControl
        content
      },
      path: path
    )
  }
}

extension View {
  public func toolbar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    _ToolbarHostView(content: self, toolbar: content())
  }

  public func toolbar(removing: ToolbarRemoving?) -> some View { self }

  public func toolbar(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
    _ToolbarVisibilityModifier(content: self, visibility: visibility, bars: bars)
  }

  public func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
    _ToolbarVisibilityModifier(content: self, visibility: visibility, bars: bars)
  }

  public func toolbarTitleDisplayMode(_ mode: ToolbarTitleDisplayMode) -> some View {
    _NavigationTitleDisplayModeModifier(
      content: self, displayMode: mode.navDisplayMode, toolbarDisplayMode: mode)
  }

  public func navigationBarTitleDisplayMode(
    _ displayMode: NavigationBarItem.TitleDisplayMode
  ) -> some View {
    _NavigationTitleDisplayModeModifier(content: self, displayMode: displayMode)
  }

  public func toolbarBackground(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
    self
  }

  @_disfavoredOverload
  public func toolbarBackground(_ visibility: Visibility, for bars: Any...) -> some View { self }

  public func searchable(
    text: Binding<String>,
    placement: SearchFieldPlacement = .automatic,
    prompt: LocalizedStringKey
  ) -> some View {
    searchableImpl(text: text, isPresented: nil, placement: placement, promptText: prompt.resolved())
  }

  @_disfavoredOverload
  public func searchable<S: StringProtocol>(
    text: Binding<String>,
    placement: SearchFieldPlacement = .automatic,
    prompt: S
  ) -> some View {
    searchableImpl(text: text, isPresented: nil, placement: placement, promptText: String(prompt))
  }

  public func searchable(
    text: Binding<String>,
    isPresented: Binding<Bool>,
    placement: SearchFieldPlacement = .automatic,
    prompt: LocalizedStringKey
  ) -> some View {
    searchableImpl(
      text: text, isPresented: isPresented, placement: placement, promptText: prompt.resolved())
  }

  @_disfavoredOverload
  public func searchable<S: StringProtocol>(
    text: Binding<String>,
    isPresented: Binding<Bool>,
    placement: SearchFieldPlacement = .automatic,
    prompt: S
  ) -> some View {
    searchableImpl(
      text: text, isPresented: isPresented, placement: placement, promptText: String(prompt))
  }

  public func searchable(
    text: Binding<String>,
    placement: SearchFieldPlacement = .automatic
  ) -> some View {
    searchableImpl(text: text, isPresented: nil, placement: placement, promptText: "Search")
  }

  private func searchableImpl(
    text: Binding<String>,
    isPresented: Binding<Bool>?,
    placement: SearchFieldPlacement,
    promptText: String
  ) -> some View {
    _SearchableModifierView(
      content: self,
      text: text,
      isPresented: isPresented,
      placement: placement,
      promptText: promptText
    )
  }
}

// MARK: - ProgressView, ContentUnavailableView, TextEditor & Link

public struct ProgressViewStyle: Sendable {
  public enum Kind: Sendable { case automatic, linear, circular }
  let kind: Kind
  public static let automatic = ProgressViewStyle(kind: .automatic)
  public static let linear = ProgressViewStyle(kind: .linear)
  public static let circular = ProgressViewStyle(kind: .circular)
}

private enum ProgressViewStyleKey: EnvironmentKey {
  static let defaultValue: ProgressViewStyle = .automatic
}

extension EnvironmentValues {
  fileprivate var progressViewStyle: ProgressViewStyle {
    get { self[ProgressViewStyleKey.self] }
    set { self[ProgressViewStyleKey.self] = newValue }
  }
}

extension View {
  public func progressViewStyle(_ style: ProgressViewStyle) -> some View {
    environment(\.progressViewStyle, style)
  }
}

private struct DesktopRadialSpinner: View {
  @State private var spinning = false
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let dark = colorScheme == .dark
    Canvas { context, size in
      let cx = size.width * 0.5
      let cy = size.height * 0.5
      let innerR: CGFloat = 4.2
      let outerR: CGFloat = 10.8
      let spokeCount = 8
      for idx in 0..<spokeCount {
        let angle = Double(idx) * (2.0 * .pi / Double(spokeCount)) - .pi * 0.5
        let dx = cos(angle)
        let dy = sin(angle)
        var path = Path()
        path.move(to: CGPoint(x: cx + innerR * dx, y: cy + innerR * dy))
        path.addLine(to: CGPoint(x: cx + outerR * dx, y: cy + outerR * dy))
        let alpha = 0.14 + 0.08 * Double(idx)
        let color = dark
          ? Color(red: 1, green: 1, blue: 1, opacity: alpha)
          : Color(red: 0, green: 0, blue: 0, opacity: alpha)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
      }
    }
    .frame(width: 32, height: 32)
    .rotationEffect(.degrees(spinning ? 360 : 0))
    .animation(.linear(duration: 1.0).repeatForever(autoreverses: false), value: spinning)
    .onAppear { spinning = true }
  }
}

private struct _ContentUnavailableLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(spacing: 10) {
      configuration.icon
        .font(.system(size: 42, weight: .regular))
        .foregroundStyle(Color { s in s == .dark ? (1, 1, 1, 0.45) : (0, 0, 0, 0.42) })
      configuration.title
        .font(.system(size: 18, weight: .bold))
        .foregroundStyle(.primary)
        .multilineTextAlignment(.center)
    }
  }
}

private struct SpinningProgressIndicator: View {
  let tint: Color
  @State private var spinning = false

  var body: some View {
    ZStack {
      Circle()
        .stroke(Color.primary.opacity(0.14), lineWidth: 2.2)
      Circle()
        .trim(from: 0.0, to: 0.72)
        .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        .rotationEffect(.degrees(spinning ? 360 : 0))
        .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spinning)
    }
    .frame(width: 18, height: 18)
    .onAppear {
      spinning = true
    }
  }
}

public struct ProgressView<Label: View, CurrentValueLabel: View>: View {
  let fraction: Double?
  let label: Label
  let currentValueLabel: CurrentValueLabel
  @Environment(\.progressViewStyle) private var style

  public init() where Label == EmptyView, CurrentValueLabel == EmptyView {
    self.fraction = nil
    self.label = EmptyView()
    self.currentValueLabel = EmptyView()
  }

  public init(@ViewBuilder label: () -> Label) where CurrentValueLabel == EmptyView {
    self.fraction = nil
    self.label = label()
    self.currentValueLabel = EmptyView()
  }

  public init(_ titleKey: LocalizedStringKey) where Label == Text, CurrentValueLabel == EmptyView {
    self.fraction = nil
    self.label = Text(titleKey)
    self.currentValueLabel = EmptyView()
  }

  private static func normalizedFraction<V: BinaryFloatingPoint>(value: V?, total: V) -> Double? {
    guard let value else { return nil }
    let rawTotal = Double(total)
    guard rawTotal > 0 else { return nil }
    let rawValue = Double(value)
    guard rawTotal.isFinite else {
      if rawValue.isNaN { return 0 }
      return rawValue == .infinity ? 1 : 0
    }
    guard rawValue.isFinite else {
      if rawValue.isNaN { return 0 }
      return rawValue > 0 ? 1 : 0
    }
    let ratio = rawValue / rawTotal
    guard ratio.isFinite else {
      if ratio.isNaN { return 0 }
      return ratio > 0 ? 1 : 0
    }
    return min(1, max(0, ratio))
  }

  private static func trackColor(desktop: Bool, ios27: Bool, scheme: ColorScheme) -> Color {
    if ios27 {
      let alpha: Double = scheme == .dark ? 0.36 : 0.20
      return Color(red: 0.471, green: 0.471, blue: 0.502, opacity: alpha)
    }
    let opacity: Double = desktop ? 0.11 : 0.14
    return Color.primary.opacity(opacity).resolved(in: scheme)
  }

  public init<V: BinaryFloatingPoint>(
    value: V?,
    total: V = 1.0
  ) where Label == EmptyView, CurrentValueLabel == EmptyView {
    self.fraction = Self.normalizedFraction(value: value, total: total)
    self.label = EmptyView()
    self.currentValueLabel = EmptyView()
  }

  public init<V: BinaryFloatingPoint>(
    value: V?,
    total: V = 1.0,
    @ViewBuilder label: () -> Label
  ) where CurrentValueLabel == EmptyView {
    self.fraction = Self.normalizedFraction(value: value, total: total)
    self.label = label()
    self.currentValueLabel = EmptyView()
  }

  public init<V: BinaryFloatingPoint>(
    value: V?,
    total: V = 1.0,
    @ViewBuilder label: () -> Label,
    @ViewBuilder currentValueLabel: () -> CurrentValueLabel
  ) {
    self.fraction = Self.normalizedFraction(value: value, total: total)
    self.label = label()
    self.currentValueLabel = currentValueLabel()
  }

  public var body: some View {
    let env = EnvironmentValues.current
    let desktop = env.drawsDesktopControls
    let ios27 = env.usesConfiguredIOS27Appearance
    let usesComposed = desktop || ios27
    let resolvedTint = env.tint.resolved(in: env.colorScheme)
    let nativeVirtual = env.usesNativeVirtualization && !usesComposed
    let semanticTitle: String = {
      guard usesComposed, let text = label as? Text else { return "" }
      return text.resolvedContent(in: env)
    }()
    if let fraction, style.kind != .circular {
      let clampedFraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
      let semantic = SemanticControl(
        kind: "progressLinear",
        doubleValue: clampedFraction,
        title: semanticTitle,
        tint: resolvedTint,
        isIndeterminate: false
      )
      VStack(alignment: .leading, spacing: 4) {
        if Label.self != EmptyView.self { label }
        if nativeVirtual {
          SemanticControlWrapper(
            semantic: semantic,
            content: Color.clear.frame(height: 6),
            usesComposedContentOverride: false
          )
        } else if ios27 {
          let barHeight: CGFloat = 4
          let trackColor = Self.trackColor(desktop: false, ios27: true, scheme: env.colorScheme)
          SemanticControlWrapper(
            semantic: semantic,
            content: GeometryReader { geo in
              let trackWidth: CGFloat = geo.size.width.isFinite ? max(0, geo.size.width) : 0
              let fillWidth: CGFloat = trackWidth * CGFloat(clampedFraction)
              ZStack(alignment: .leading) {
                Capsule().fill(trackColor).frame(height: barHeight)
                Capsule().fill(resolvedTint).frame(width: fillWidth, height: barHeight)
              }
              .frame(height: barHeight)
            }
            .frame(maxWidth: .infinity, minHeight: barHeight, maxHeight: barHeight),
            usesComposedContentOverride: true,
            dimsWhenDisabled: false
          )
        } else {
          let barHeight: CGFloat = 6
          let outerHeight: CGFloat = desktop ? 20 : 6
          let trackColor = Self.trackColor(desktop: desktop, ios27: false, scheme: env.colorScheme)
          SemanticControlWrapper(
            semantic: semantic,
            content: GeometryReader { geo in
              let trackWidth: CGFloat = geo.size.width.isFinite ? max(0, geo.size.width) : 0
              let fillWidth: CGFloat = trackWidth * CGFloat(clampedFraction)
              ZStack(alignment: .leading) {
                Capsule().fill(trackColor).frame(height: barHeight)
                Capsule().fill(resolvedTint).frame(width: fillWidth, height: barHeight)
              }
              .frame(height: outerHeight)
            }
            .frame(height: outerHeight),
            usesComposedContentOverride: usesComposed
          )
        }
        if CurrentValueLabel.self != EmptyView.self { currentValueLabel }
      }
    } else if desktop {
      let clampedFraction = fraction.flatMap { $0.isFinite ? min(1, max(0, $0)) : 0 }
      let indicator = SemanticControlWrapper(
        semantic: SemanticControl(
          kind: "progressCircular",
          doubleValue: clampedFraction ?? 0,
          title: semanticTitle,
          tint: resolvedTint,
          isIndeterminate: clampedFraction == nil
        ),
        content: DesktopRadialSpinner(),
        usesComposedContentOverride: true
      )
      if Label.self != EmptyView.self {
        VStack(alignment: .center, spacing: 4) {
          indicator
          label
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
      } else {
        indicator
      }
    } else {
      let clampedFraction = fraction.flatMap { $0.isFinite ? min(1, max(0, $0)) : 0 }
      let semantic = SemanticControl(
        kind: "progressCircular",
        doubleValue: clampedFraction ?? 0,
        title: semanticTitle,
        tint: resolvedTint,
        isIndeterminate: clampedFraction == nil
      )
      HStack(spacing: 8) {
        if nativeVirtual {
          SemanticControlWrapper(
            semantic: semantic,
            content: Color.clear.frame(width: 18, height: 18),
            usesComposedContentOverride: false
          )
        } else {
          SemanticControlWrapper(
            semantic: semantic,
            content: SpinningProgressIndicator(tint: resolvedTint),
            usesComposedContentOverride: usesComposed,
            dimsWhenDisabled: false
          )
        }
        if Label.self != EmptyView.self { label }
      }
    }
  }
}

public struct ContentUnavailableView<Label: View, Description: View, Actions: View>: View {
  let label: Label
  let description: Description
  let actions: Actions

  public init(
    @ViewBuilder label: () -> Label,
    @ViewBuilder description: () -> Description = { EmptyView() },
    @ViewBuilder actions: () -> Actions = { EmptyView() }
  ) {
    self.label = label()
    self.description = description()
    self.actions = actions()
  }

  public init(
    _ titleKey: LocalizedStringKey,
    systemImage: String,
    description: Text? = nil
  ) where Label == CrossSwiftUIRuntime.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    self.label = CrossSwiftUIRuntime.Label(titleKey, systemImage: systemImage)
    self.description = description
    self.actions = EmptyView()
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(
    _ title: S,
    systemImage: String,
    description: Text? = nil
  ) where Label == CrossSwiftUIRuntime.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    self.label = CrossSwiftUIRuntime.Label(title, systemImage: systemImage)
    self.description = description
    self.actions = EmptyView()
  }

  public var body: some View {
    let desktop = EnvironmentValues.current.drawsDesktopControls
    VStack(spacing: desktop ? 10 : 8) {
      if desktop {
        label
          .labelStyle(_ContentUnavailableLabelStyle())
      } else {
        label
          .font(.headline)
          .foregroundStyle(.secondary)
      }
      description
        .font(desktop ? .system(size: 13) : .subheadline)
        .foregroundStyle(desktop ? .secondary : .tertiary)
        .multilineTextAlignment(.center)
      if Actions.self != EmptyView.self {
        actions
          .padding(.top, desktop ? 6 : 0)
      }
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

extension ContentUnavailableView
where Label == VStack<TupleView>, Description == Text?, Actions == EmptyView {
  public static var search: ContentUnavailableView {
    search(text: "")
  }

  public static func search(text: String) -> ContentUnavailableView {
    let desc: Text? = text.isEmpty ? nil : Text(verbatim: "No results for \"\(text)\"")
    return ContentUnavailableView(
      label: {
        VStack(spacing: 8) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 28, weight: .regular))
          Text("No Results")
        }
      },
      description: { desc },
      actions: { EmptyView() }
    )
  }
}

public struct TextEditor: View {
  let text: Binding<String>

  public init(text: Binding<String>) {
    self.text = text
  }

  private func editorField() -> TextField {
    var field = TextField("", text: text, axis: .vertical)
    field.isTextEditor = true
    return field
  }

  public var body: some View {
    let env = EnvironmentValues.current
    let hideBackground = env.scrollContentBackgroundHidden
    return Group {
      if hideBackground {
        editorField()
          .textFieldStyle(.plain)
      } else if env.drawsDesktopControls {
        editorField()
          .textFieldStyle(.plain)
          .padding(1)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .background(
            Color { s in s == .dark ? (0.12, 0.118, 0.125, 1) : (1, 1, 1, 1) },
            in: RoundedRectangle(cornerRadius: 6)
          )
      } else if env.usesComposedIOS27TextField {
        editorField()
          .textFieldStyle(.plain)
          .padding(IOS27TextFieldMetrics.editorContentInsets)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .background(IOS27TextFieldPalette.editorBackground)
      } else {
        editorField()
      }
    }
    .frame(minWidth: 0, maxWidth: .infinity, idealHeight: 180, maxHeight: .infinity)
  }
}

public struct Link<Label: View>: View {
  let destination: URL
  let label: Label
  @Environment(\.openURL) private var openURL

  public init(destination: URL, @ViewBuilder label: () -> Label) {
    self.destination = destination
    self.label = label()
  }

  public init(_ titleKey: LocalizedStringKey, destination: URL) where Label == Text {
    self.destination = destination
    self.label = Text(titleKey)
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, destination: URL) where Label == Text {
    self.destination = destination
    self.label = Text(verbatim: String(title))
  }

  public var body: some View {
    Button {
      _ = openURL(destination)
    } label: {
      label.foregroundStyle(.tint)
    }
    .buttonStyle(.plain)
  }
}

// MARK: - TabView & tabItem

private struct _TabItemDescriptor {
  let title: String
  let systemImage: String
  let iconVector: VectorImage?
  let tag: AnyHashable?
  let content: AnyView
}

private struct _TabItemModifierView<Content: View, Label: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let label: Label

  var body: Never { fatalError("_TabItemModifierView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let labelEl = _render(label, path: path.appending(index: 1))
    func findSymbol(_ el: Element) -> String {
      if el.kind == .image, el.props.imagePath.hasPrefix("sf://") {
        return String(el.props.imagePath.dropFirst(5))
      }
      for c in el.children {
        let s = findSymbol(c)
        if !s.isEmpty { return s }
      }
      return ""
    }
    func extractVectorIcon(from root: Element, scheme: ColorScheme) -> VectorImage? {
      var layers: [VectorLayer] = []
      var resolvedWidth: Double? = nil
      var resolvedHeight: Double? = nil
      var fallbackImage: VectorImage? = nil

      func walk(_ el: Element, curW: Double?, curH: Double?) {
        let w = el.props.frameWidth ?? curW
        let h = el.props.frameHeight ?? curH
        if el.kind == .image {
          let p = el.props.imagePath
          if !p.isEmpty, !p.hasPrefix("sf://"), fallbackImage == nil,
            let vec = VectorImage.load(p), !vec.layers.isEmpty
          {
            fallbackImage = vec
          }
        } else if el.kind == .shape, let builder = el.pathBuilder {
          let hasStroke = el.props.borderWidth > 0 && el.props.borderColor.opacity > 0
          let hasFill = (el.props.background?.opacity ?? 0) > 0
          if hasFill || hasStroke {
            let bw = w ?? h ?? 24
            let bh = h ?? w ?? 24
            if bw > 0, bh > 0 {
              let path = builder(CGRect(x: 0, y: 0, width: bw, height: bh))
              if !path.commands.isEmpty {
                if resolvedWidth == nil {
                  resolvedWidth = bw
                  resolvedHeight = bh
                }
                layers.append(
                  VectorLayer(
                    path: path,
                    fill: hasFill ? el.props.background?.resolved(in: scheme) : nil,
                    stroke: hasStroke ? el.props.borderColor.resolved(in: scheme) : nil,
                    strokeWidth: hasStroke ? el.props.borderWidth : 0
                  )
                )
              }
            }
          }
        } else if el.kind == .path, !el.props.path.commands.isEmpty {
          let hasStroke = el.props.borderWidth > 0 && el.props.borderColor.opacity > 0
          let hasFill = (el.props.background?.opacity ?? 0) > 0 || !hasStroke
          let bw = w ?? h ?? 24
          let bh = h ?? w ?? 24
          if resolvedWidth == nil {
            resolvedWidth = bw
            resolvedHeight = bh
          }
          layers.append(
            VectorLayer(
              path: el.props.path,
              fill: hasFill ? (el.props.background ?? el.props.foreground ?? .black).resolved(in: scheme) : nil,
              stroke: hasStroke ? el.props.borderColor.resolved(in: scheme) : nil,
              strokeWidth: hasStroke ? el.props.borderWidth : 0
            )
          )
        }
        for c in el.children {
          walk(c, curW: w, curH: h)
        }
      }

      walk(root, curW: nil, curH: nil)
      if !layers.isEmpty {
        let bw = max(1, resolvedWidth ?? 24)
        let bh = max(1, resolvedHeight ?? 24)
        let maxStroke = layers.map(\.strokeWidth).max() ?? 0
        return VectorImage(
          bounds: CGRect(x: 0, y: 0, width: bw, height: bh),
          layers: layers,
          strokeWidth: maxStroke
        )
      }
      return fallbackImage
    }
    let symbol = findSymbol(labelEl)
    let scheme = EnvironmentValues.current.colorScheme
    var el = _render(content, path: path.appending(index: 0))
    el.tabItemTitle = labelEl.firstNonEmptyText
    el.tabItemIcon = symbol
    el.tabItemIconVector = symbol.isEmpty ? extractVectorIcon(from: labelEl, scheme: scheme) : nil
    el.tabItemContent = AnyView(content)
    return el
  }
}

extension View {
  public func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> some View {
    _TabItemModifierView(content: self, label: label())
  }
}

@MainActor
private func _extractTabItems<C: View>(from content: C) -> [_TabItemDescriptor] {
  let tree = withDetachedViewPath { _render(content, path: $0) }
  var results: [_TabItemDescriptor] = []
  func walk(_ el: Element) {
    if let tabContent = el.tabItemContent {
      results.append(
        _TabItemDescriptor(
          title: el.tabItemTitle ?? "",
          systemImage: el.tabItemIcon ?? "",
          iconVector: el.tabItemIconVector,
          tag: el.tagValue ?? el.explicitID,
          content: tabContent
        )
      )
      return
    }
    for c in el.children { walk(c) }
  }
  walk(tree)
  return results
}

public struct Tab<Value: Hashable, Content: View, TabLabel: View>: View {
  let value: Value?
  let content: Content
  let label: TabLabel

  public init(
    value: Value,
    @ViewBuilder content: () -> Content,
    @ViewBuilder label: () -> TabLabel
  ) {
    self.value = value
    self.content = content()
    self.label = label()
  }

  public init(
    _ title: String,
    systemImage: String,
    value: Value,
    @ViewBuilder content: () -> Content
  ) where TabLabel == Label<Text, Image> {
    self.value = value
    self.content = content()
    self.label = Label(title, systemImage: systemImage)
  }

  public init(
    _ title: String,
    systemImage: String,
    @ViewBuilder content: () -> Content
  ) where Value == Never, TabLabel == Label<Text, Image> {
    self.value = nil
    self.content = content()
    self.label = Label(title, systemImage: systemImage)
  }

  public init(
    @ViewBuilder content: () -> Content,
    @ViewBuilder label: () -> TabLabel
  ) where Value == Never {
    self.value = nil
    self.content = content()
    self.label = label()
  }

  @ViewBuilder
  public var body: some View {
    if let value {
      content.tabItem { label }.tag(value)
    } else {
      content.tabItem { label }
    }
  }
}

// Mount only the selected page, but keep the other tabs' Swift state alive.
// Removing a tab drops its state, and inactive pages still get onDisappear.
struct MobileTabPage<Page: View>: View, _PrimitiveView {
  typealias Body = Never
  let activeIndex: Int
  let tags: [AnyHashable?]
  let page: Page

  var body: Never { fatalError("MobileTabPage is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    func pagePath(_ index: Int) -> ViewPath {
      if let tag = tags[index] { return path.appending(id: tag) }
      return path.appending(index: index)
    }
    for index in tags.indices where index != activeIndex {
      StateRegistry.shared.retainSubtree(under: pagePath(index))
    }
    return _render(page, path: pagePath(activeIndex))
  }
}

// Reserve space for the bar. The host extends the scroll surface under it.
// Keep the same page identity when the keyboard or `.toolbar(.hidden, for: .tabBar)` hides the bar.
struct MobileTabLayout<Page: View, Bar: View>: View, _PrimitiveView {
  typealias Body = Never
  let activeIndex: Int
  let showsBar: Bool
  var barHeight: CGFloat = 72
  var barSpacing: CGFloat = 8
  var usesComposedContentOverride: Bool? = nil
  let page: Page
  @ViewBuilder let bar: () -> Bar

  var body: Never { fatalError("MobileTabLayout is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let tabCollector = _TabBarVisibilityCollector()
    let savedCollector = EnvironmentValues.current._tabBarVisibilityCollector
    EnvironmentValues.current._tabBarVisibilityCollector = tabCollector
    let renderedPage = _render(
      page.frame(maxWidth: .infinity, maxHeight: .infinity),
      path: path.appending(index: 0)
    )
    EnvironmentValues.current._tabBarVisibilityCollector = savedCollector

    let effectiveShowsBar = showsBar && tabCollector.resolvedVisibility != .hidden
    let spacing: CGFloat = effectiveShowsBar ? barSpacing : 0
    var tabContentSemantic = SemanticControl(
      kind: "tabContent",
      doubleValue: effectiveShowsBar ? Double(barHeight + spacing) : 0,
      intValue: activeIndex
    )
    if let override = usesComposedContentOverride {
      tabContentSemantic.usesComposedContent = override
    }
    var pageWrapperProps = NodeProps()
    pageWrapperProps.semanticControl = tabContentSemantic
    pageWrapperProps.fillWidth = true
    pageWrapperProps.fillHeight = true
    let pageContainer = Element(kind: .frame, props: pageWrapperProps, children: [renderedPage])

    var children: [Element] = [pageContainer]
    if effectiveShowsBar {
      let renderedBar = _render(
        bar().frame(maxWidth: .infinity, minHeight: barHeight, maxHeight: barHeight),
        path: path.appending(index: 1)
      )
      children.append(renderedBar)
    }

    var vp = NodeProps()
    vp.spacing = Double(spacing)
    vp.fillWidth = true
    vp.fillHeight = true
    return Element(kind: .container(.vertical), props: vp, children: children)
  }
}

public struct TabView<SelectionValue: Hashable, Content: View>: View {
  let selection: Binding<SelectionValue>?
  let content: Content
  @State private var fallbackIndex: Int = 0

  public init(selection: Binding<SelectionValue>?, @ViewBuilder content: () -> Content) {
    self.selection = selection
    self.content = content()
  }

  public init(@ViewBuilder content: () -> Content) where SelectionValue == Int {
    self.selection = nil
    self.content = content()
  }

  public var body: some View {
    let env = EnvironmentValues.current
    let tabs = _extractTabItems(from: content)
    let activeIndex: Int = {
      if let selection {
        let key = AnyHashable(selection.wrappedValue)
        if let idx = tabs.firstIndex(where: { $0.tag == key }) { return idx }
        if let intVal = selection.wrappedValue as? Int, intVal >= 0, intVal < tabs.count {
          return intVal
        }
      }
      return min(max(0, fallbackIndex), max(0, tabs.count - 1))
    }()
    let selectTab: (Int) -> Void = { idx in
      guard env.isEnabled, idx >= 0, idx < tabs.count else { return }
      if let selection, let tag = tabs[idx].tag?.base as? SelectionValue {
        selection.wrappedValue = tag
      } else if let selection, let intTag = idx as? SelectionValue {
        selection.wrappedValue = intTag
      } else {
        fallbackIndex = idx
      }
    }

    if env.usesMobileTabLayout {
      mobileBody(tabs: tabs, activeIndex: activeIndex, env: env, selectTab: selectTab)
    } else {
      desktopBody(tabs: tabs, activeIndex: activeIndex, env: env, selectTab: selectTab)
    }
  }

  @ViewBuilder
  private func mobileBody(
    tabs: [_TabItemDescriptor],
    activeIndex: Int,
    env: EnvironmentValues,
    selectTab: @escaping (Int) -> Void
  ) -> some View {
    if tabs.isEmpty {
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      let iconVectors: [VectorImage?] =
        tabs.contains(where: { $0.iconVector != nil }) ? tabs.map(\.iconVector) : []
      let usesComposed = env.usesComposedIOS27TabBar
      let bottomInset: CGFloat = usesComposed
        ? IOS27TabBarMetrics.bottomPadding(for: env.safeAreaInsets)
        : 0
      let barHeight: CGFloat = usesComposed
        ? IOS27TabBarMetrics.totalSlotHeight(for: env.safeAreaInsets)
        : 72
      let barSpacing: CGFloat = usesComposed ? IOS27TabBarMetrics.contentSpacing : 8
      MobileTabLayout(
        activeIndex: activeIndex,
        showsBar: !env.hasFocusedEditor,
        barHeight: barHeight,
        barSpacing: barSpacing,
        usesComposedContentOverride: usesComposed,
        page: MobileTabPage(
          activeIndex: activeIndex,
          tags: tabs.map(\.tag),
          page: tabs[activeIndex].content
        )
      ) {
        if usesComposed {
          composedMobileTabBar(
            tabs: tabs,
            iconVectors: iconVectors,
            activeIndex: activeIndex,
            bottomInset: bottomInset,
            env: env,
            selectTab: selectTab
          )
        } else {
          nativeMobileTabBar(
            tabs: tabs,
            iconVectors: iconVectors,
            activeIndex: activeIndex,
            env: env,
            selectTab: selectTab
          )
        }
      }
    }
  }

  private func composedMobileTabBar(
    tabs: [_TabItemDescriptor],
    iconVectors: [VectorImage?],
    activeIndex: Int,
    bottomInset: CGFloat,
    env: EnvironmentValues,
    selectTab: @escaping (Int) -> Void
  ) -> some View {
    let barItems: [IOS27TabBarItem] = tabs.map { tab in
      IOS27TabBarItem(
        title: tab.title,
        systemImage: tab.systemImage,
        iconVector: tab.iconVector
      )
    }
    let semantic = SemanticControl(
      kind: "tabBar",
      intValue: activeIndex,
      items: tabs.map(\.title),
      itemIcons: tabs.map(\.systemImage),
      itemIconVectors: iconVectors,
      tint: MobileButtonPalette.tint(env.tint)
    )
    let insets = EdgeInsets(
      top: 0,
      leading: Double(IOS27TabBarMetrics.horizontalMargin),
      bottom: Double(bottomInset),
      trailing: Double(IOS27TabBarMetrics.horizontalMargin)
    )
    return SemanticControlWrapper(
      semantic: semantic,
      content: IOS27TabBarView(
        items: barItems,
        activeIndex: activeIndex,
        onSelect: selectTab
      ),
      usesComposedContentOverride: true,
      dimsWhenDisabled: false,
      intAction: selectTab
    )
    .padding(insets)
  }

  private func nativeMobileTabBar(
    tabs: [_TabItemDescriptor],
    iconVectors: [VectorImage?],
    activeIndex: Int,
    env: EnvironmentValues,
    selectTab: @escaping (Int) -> Void
  ) -> some View {
    let semantic = SemanticControl(
      kind: "tabBar",
      intValue: activeIndex,
      items: tabs.map(\.title),
      itemIcons: tabs.map(\.systemImage),
      itemIconVectors: iconVectors,
      tint: env.tint
    )
    let background = Color { scheme in
      if scheme == .dark {
        return (r: 0.11, g: 0.11, b: 0.12, a: 1.0)
      }
      return (r: 0.97, g: 0.97, b: 0.98, a: 1.0)
    }
    let row = HStack(spacing: 0) {
      ForEach(Array(tabs.enumerated()), id: \.offset) { idx, tab in
        let isSelected = idx == activeIndex
        Button {
          selectTab(idx)
        } label: {
          VStack(spacing: 3) {
            if !tab.systemImage.isEmpty {
              Image(systemName: tab.systemImage)
                .font(.system(size: 18))
            }
            Text(verbatim: tab.title)
              .font(.caption)
          }
          .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
          .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.plain)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(background)

    return SemanticControlWrapper(
      semantic: semantic,
      content: row,
      usesComposedContentOverride: false,
      intAction: selectTab
    )
  }

  private func desktopBody(
    tabs: [_TabItemDescriptor],
    activeIndex: Int,
    env: EnvironmentValues,
    selectTab: @escaping (Int) -> Void
  ) -> some View {
    _DesktopTabLayout(
      hasTabs: !tabs.isEmpty,
      page: {
        Group {
          if !tabs.isEmpty {
            tabs[activeIndex].content
          } else {
            content
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(
          tabs.isEmpty
            ? EdgeInsets.zero
            : EdgeInsets(top: 16, leading: 4, bottom: 4, trailing: 4)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          tabs.isEmpty
            ? Color.clear
            : Color { s in s == .dark ? (1, 1, 1, 0.04) : (0, 0, 0, 0.03) },
          in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .overlay {
          if !tabs.isEmpty {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(
                Color { s in s == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.09) },
                lineWidth: 1
              )
              .allowsHitTesting(false)
          }
        }
        .padding(.top, tabs.isEmpty ? 0 : 12)
      },
      bar: {
        let iconVectors: [VectorImage?] =
          tabs.contains(where: { $0.iconVector != nil }) ? tabs.map(\.iconVector) : []
        SemanticControlWrapper(
          semantic: SemanticControl(
            kind: "tabBar",
            intValue: activeIndex,
            items: tabs.map(\.title),
            itemIcons: tabs.map(\.systemImage),
            itemIconVectors: iconVectors,
            tint: env.tint
          ),
          content: HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { idx, tab in
              let isSelected = idx == activeIndex
              if idx > 0 {
                let showDivider = !isSelected && (idx - 1) != activeIndex
                Color { s in s == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.10) }
                  .opacity(showDivider ? 1 : 0)
                  .frame(width: 1, height: 12)
              }
              Button {
                selectTab(idx)
              } label: {
                ZStack {
                  Text(verbatim: tab.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .opacity(0)
                    .accessibilityHidden(true)
                  Text(verbatim: tab.title)
                    .font(.callout.weight(isSelected ? .medium : .regular))
                    .foregroundStyle(
                      isSelected
                        ? Color.primary
                        : Color { s in s == .dark ? (1, 1, 1, 0.88) : (0, 0, 0, 0.86) }
                    )
                    .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 22)
                .background(
                  isSelected
                    ? Color { s in s == .dark ? (0.36, 0.36, 0.385, 1.0) : (1.0, 1.0, 1.0, 1.0) }
                    : Color.clear,
                  in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .overlay {
                  if isSelected {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                      .strokeBorder(
                        Color { s in s == .dark ? (1, 1, 1, 0.16) : (0, 0, 0, 0.10) },
                        lineWidth: 1
                      )
                      .allowsHitTesting(false)
                  }
                }
                .shadow(
                  color: isSelected
                    ? Color { s in s == .dark ? (0, 0, 0, 0.28) : (0, 0, 0, 0.08) }
                    : Color.clear,
                  radius: isSelected ? 1.5 : 0,
                  x: 0,
                  y: isSelected ? 0.5 : 0
                )
              }
              .buttonStyle(.plain)
            }
          }
          .padding(1)
          .frame(minHeight: 24)
          .background(
            Color { s in s == .dark ? (0.215, 0.215, 0.230, 1.0) : (0.905, 0.905, 0.912, 1.0) },
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(
                Color { s in s == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.10) },
                lineWidth: 1
              )
              .allowsHitTesting(false)
          },
          intAction: selectTab
        )
      }
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct _DesktopTabLayout<Page: View, Bar: View>: View, _PrimitiveView {
  typealias Body = Never
  let hasTabs: Bool
  @ViewBuilder let page: () -> Page
  @ViewBuilder let bar: () -> Bar

  var body: Never { fatalError("_DesktopTabLayout is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let tabCollector = _TabBarVisibilityCollector()
    let savedCollector = EnvironmentValues.current._tabBarVisibilityCollector
    EnvironmentValues.current._tabBarVisibilityCollector = tabCollector
    let renderedPage = _render(page(), path: path.appending(index: 0))
    EnvironmentValues.current._tabBarVisibilityCollector = savedCollector

    var children = [renderedPage]
    if hasTabs && tabCollector.resolvedVisibility != .hidden {
      children.append(_render(bar(), path: path.appending(index: 1)))
    }
    var zp = NodeProps()
    zp.alignment = .top
    zp.fillWidth = true
    zp.fillHeight = true
    return Element(kind: .zStack, props: zp, children: children)
  }
}
