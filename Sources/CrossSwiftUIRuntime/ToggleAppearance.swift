// Appearance-driven Toggle metrics, colors, and composed control chrome for
// macOS 27 desktop and iOS 27 mobile appearances.

extension EnvironmentValues {
  var usesComposedToggle: Bool {
    drawsDesktopControls || !usesNativeDefaultButton
  }

  func iOS27SwitchTrackTint(explicit: Color?) -> Color {
    guard let chosen = explicit ?? explicitTint else {
      return IOS27SwitchMetrics.defaultOnTrackColor
    }
    return MobileButtonPalette.tint(chosen)
  }

  var iOS27ResolvedTint: Color {
    MobileButtonPalette.tint(tint)
  }
}

struct DesktopSwitchMetrics {
  let trackWidth: CGFloat
  let trackHeight: CGFloat
  let thumbWidth: CGFloat
  let thumbHeight: CGFloat
  let thumbOffsetX: CGFloat
  let pressedThumbWidth: CGFloat
  let pressedThumbHeight: CGFloat
  let labelFont: Font

  init(controlSize: ControlSize, inGroupedForm: Bool) {
    let effectiveSize: ControlSize =
      (inGroupedForm && controlSize == .regular) ? .mini : controlSize
    switch effectiveSize {
    case .mini:
      trackWidth = 36
      trackHeight = 16
      thumbWidth = 22
      thumbHeight = 12
      thumbOffsetX = 5
      pressedThumbWidth = 34
      pressedThumbHeight = 22
    case .small:
      trackWidth = 44
      trackHeight = 20
      thumbWidth = 26
      thumbHeight = 16
      thumbOffsetX = 7
      pressedThumbWidth = 42
      pressedThumbHeight = 28
    case .regular, .large, .extraLarge:
      trackWidth = 54
      trackHeight = 24
      thumbWidth = 32
      thumbHeight = 20
      thumbOffsetX = 9
      pressedThumbWidth = 52
      pressedThumbHeight = 34
    }
    labelFont = (inGroupedForm && controlSize == .regular)
      ? DesktopButtonMetrics(.regular).font
      : DesktopButtonMetrics(controlSize).font
  }
}

enum IOS27SwitchMetrics {
  static let trackWidth: CGFloat = 63
  static let trackHeight: CGFloat = 28
  static let thumbWidth: CGFloat = 37
  static let thumbHeight: CGFloat = 24
  static let thumbOffsetX: CGFloat = 11
  static let standaloneLabelSpacing: CGFloat = 8
  static let groupedFormLabelMinSpacing: CGFloat = 14
  static let defaultLabelFont: Font = .system(size: 17)
  static let disabledTrackOpacity: Double = 0.5

  static var labelSpacing: CGFloat {
    let env = EnvironmentValues.current
    if env.inIOS27GroupedForm
      && (env.mobileFormRowInsets == nil || env.mobileFormRowInsets == .automatic)
    {
      return groupedFormLabelMinSpacing
    }
    return standaloneLabelSpacing
  }

  static var labelFont: Font {
    IOS27TextFieldMetrics.scaledFont(
      defaultLabelFont,
      dynamicTypeSize: EnvironmentValues.current.dynamicTypeSize
    )
  }

  private static func dynamicHex(light: UInt32, dark: UInt32, opacity: Double = 1.0) -> Color {
    Color { scheme in
      let hex: UInt32 = scheme == .dark ? dark : light
      let r = Double((hex >> 16) & 0xFF) / 255.0
      let g = Double((hex >> 8) & 0xFF) / 255.0
      let b = Double(hex & 0xFF) / 255.0
      return (r: r, g: g, b: b, a: opacity)
    }
  }

  static let defaultOnTrackColor = MobileButtonPalette.green
  static let offTrackColor = dynamicHex(light: 0xC5C5C7, dark: 0x464649)
}

struct IOS27SwitchButtonStyle: ButtonStyle {
  let isOn: Bool
  let tint: Color?

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let trackColor = isOn
      ? env.iOS27SwitchTrackTint(explicit: tint)
      : IOS27SwitchMetrics.offTrackColor
    let offsetX: CGFloat = isOn ? IOS27SwitchMetrics.thumbOffsetX : -IOS27SwitchMetrics.thumbOffsetX
    ZStack {
      Capsule()
        .fill(trackColor)
        .opacity(env.isEnabled ? 1.0 : IOS27SwitchMetrics.disabledTrackOpacity)
        .frame(width: IOS27SwitchMetrics.trackWidth, height: IOS27SwitchMetrics.trackHeight)
      configuration.label
        .offset(x: offsetX)
    }
    .frame(width: IOS27SwitchMetrics.trackWidth, height: IOS27SwitchMetrics.trackHeight)
  }
}

struct DesktopToggleButtonStyle: ButtonStyle {
  let isOn: Bool

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let metrics = DesktopButtonMetrics(env.controlSize)
    let held = configuration.isPressed && env.isEnabled
    let fill: Color
    if isOn {
      if env.inactiveDesktopControls {
        fill = env.inactiveSelection
      } else if !env.isEnabled {
        fill = DesktopButtonMetrics.background(enabled: false)
      } else {
        fill = env.checkboxTint(pressed: held)
      }
    } else {
      fill = DesktopButtonMetrics.background(enabled: env.isEnabled, pressed: held)
    }
    let foreground: Color = (isOn && env.isEnabled && !env.inactiveDesktopControls)
      ? Color.white
      : Color.primary
    return configuration.label
      .font(env.font ?? metrics.font)
      .foregroundStyle(foreground)
      .opacity(env.isEnabled ? 1.0 : 0.42)
      .padding(.horizontal, metrics.horizontal)
      .padding(.vertical, metrics.vertical)
      .frame(minHeight: metrics.height)
      .background(
        fill,
        in: RoundedRectangle(cornerRadius: metrics.radius, style: .continuous)
      )
  }
}

enum IOS27ToggleButtonKind {
  case automatic
  case bordered
  case borderedProminent
  case borderless
  case custom
}

@MainActor
func resolvedIOS27ToggleButtonKind(in env: EnvironmentValues) -> IOS27ToggleButtonKind {
  guard let inherited = env.inheritedButtonStyle else { return .automatic }
  let savedGraph = EvaluationGraph.active
  let savedGeo = GeometrySnapshot.active
  let savedActiveRoot = LifecycleRegistry.shared.activeRoot
  let savedEnv = EnvironmentValues.current
  EvaluationGraph.active = nil
  GeometrySnapshot.active = nil
  LifecycleRegistry.shared.activeRoot = nil
  var probeEnv = env
  probeEnv.buttonToggleSelection = nil
  EnvironmentValues.current = probeEnv
  defer {
    EnvironmentValues.current = savedEnv
    LifecycleRegistry.shared.activeRoot = savedActiveRoot
    GeometrySnapshot.active = savedGeo
    EvaluationGraph.active = savedGraph
  }
  let probed = withDetachedViewPath { path in
    inherited(AnyView(Text(" ")), nil, path, {})
  }
  switch probed.props.semanticControl?.styleName {
  case "bordered": return .bordered
  case "borderedProminent": return .borderedProminent
  case "borderless", "automatic": return .borderless
  default: return .custom
  }
}

struct IOS27ToggleButtonMetrics {
  let horizontal: CGFloat
  let vertical: CGFloat
  let height: CGFloat
  let font: Font

  init(_ size: ControlSize) {
    switch size {
    case .mini: (horizontal, vertical, height, font) = (8, 2, 22, .system(size: 12))
    case .small: (horizontal, vertical, height, font) = (10, 3, 28, .system(size: 15))
    case .regular: (horizontal, vertical, height, font) = (12, 6, 34, .system(size: 17))
    case .large: (horizontal, vertical, height, font) = (16, 10, 44, .system(size: 17))
    case .extraLarge: (horizontal, vertical, height, font) = (20, 12, 52, .system(size: 20))
    }
  }
}

struct IOS27ToggleButtonStyle: ButtonStyle {
  let isOn: Bool
  let kind: IOS27ToggleButtonKind

  func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let metrics = IOS27ToggleButtonMetrics(env.controlSize)
    let held = configuration.isPressed && env.isEnabled
    let dark = env.colorScheme == .dark
    let tint = env.iOS27ResolvedTint
    let fill: Color
    let foreground: Color
    switch kind {
    case .bordered:
      if isOn {
        fill = tint.opacity(held ? 0.28 : 0.18)
      } else {
        fill = dark
          ? Color(hex: held ? 0x333337 : 0x262629)
          : Color(hex: held ? 0xDCDCE0 : 0xE9E9EB)
      }
      foreground = tint
    case .borderedProminent:
      if isOn {
        fill = tint.opacity(held ? 0.80 : 1.0)
        foreground = Color.white
      } else {
        fill = held ? tint.opacity(0.12) : Color.clear
        foreground = tint
      }
    case .automatic, .borderless, .custom:
      fill = isOn ? tint.opacity(held ? 0.28 : 0.18) : (held ? tint.opacity(0.12) : Color.clear)
      foreground = tint
    }
    return configuration.label
      .font(env.font ?? metrics.font)
      .foregroundStyle(env.isEnabled ? foreground : Color.secondary)
      .opacity(env.isEnabled ? 1.0 : 0.42)
      .padding(.horizontal, metrics.horizontal)
      .padding(.vertical, metrics.vertical)
      .frame(minHeight: metrics.height)
      .background(fill, in: Capsule(style: .continuous))
  }
}
