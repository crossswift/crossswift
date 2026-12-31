public struct ButtonStyleConfiguration {
  public typealias Label = AnyView
  public let label: Label
  public let isPressed: Bool
  public let role: ButtonRole?

  public init(label: Label, isPressed: Bool, role: ButtonRole? = nil) {
    self.label = label
    self.isPressed = isPressed
    self.role = role
  }
}
@MainActor @preconcurrency public protocol ButtonStyle {
  associatedtype Body: View
  typealias Configuration = ButtonStyleConfiguration
  @ViewBuilder func makeBody(configuration: Configuration) -> Body
}
// Only the built-in text-only face is a value. The action belongs to
// StyledButton and must be replaced even when all visual inputs match.
private struct DesktopButtonFace: View, Equatable {
  let title: String
  let role: ButtonRole?
  let isPressed: Bool

  var body: some View {
    let metrics = DesktopButtonMetrics(EnvironmentValues.current.controlSize)
    return BorderedButtonStyle().makeBody(configuration: ButtonStyleConfiguration(
      label: metrics.title(Text(verbatim: title)), isPressed: isPressed, role: role))
  }
}

struct StyledButton<Label: View, Style: ButtonStyle>: View, _PrimitiveView {
  typealias Body = Never
  let button: Button<Label>
  let style: Style
  @State private var pressed = false
  init(button: Button<Label>, style: Style) {
    self.button = button
    self.style = style
  }
  var body: Never { fatalError("StyledButton is primitive") }
  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    let isPressed = env.isEnabled && pressed
    let facePath = path.appending(index: 0)
    let rendered: Element
    let plainTitle: String?
    if env.drawsDesktopControls, !button.title.isEmpty,
      Style.self == DefaultButtonStyle.self || Style.self == BorderedButtonStyle.self,
      let text = button.label as? Text
    {
      // Only the title initializers populate button.title. A custom label may
      // have its own style, state or side effects even if it renders as Text.
      let title = text.resolvedContent(in: env)
      plainTitle = title
      rendered = _render(DesktopButtonFace(title: title, role: button.role, isPressed: isPressed),
        path: facePath)
    } else {
      plainTitle = nil
      let label: AnyView
      if env.drawsDesktopControls, Style.self == BorderedProminentButtonStyle.self,
        !button.title.isEmpty, let text = button.label as? Text
      {
        label = DesktopButtonMetrics(env.controlSize).title(text)
      } else {
        label = AnyView(button.label)
      }
      let config = ButtonStyleConfiguration(
        label: label, isPressed: isPressed, role: button.role)
      let content: Style.Body
      if let graph = EvaluationGraph.active {
        content = graph.trackObservation { style.makeBody(configuration: config) }
      } else {
        content = style.makeBody(configuration: config)
      }
      rendered = _render(content, path: facePath)
    }
    var element = Element(
      kind: .styledButton, children: [rendered], action: button.action)
    element.pressedAction = { if pressed != $0 { pressed = $0 } }
    if env.usesConfiguredIOS27Appearance, Style.self == PlainButtonStyle.self, env.foregroundColor == nil {
      element.props.foreground = .primary
    }

    let styleName: String?
    if style is BorderedProminentButtonStyle {
      styleName = "borderedProminent"
    } else if style is BorderedButtonStyle {
      styleName = "bordered"
    } else if style is BorderlessButtonStyle {
      styleName = "borderless"
    } else if style is LinkButtonStyle {
      styleName = "link"
    } else if style is DefaultButtonStyle {
      styleName = "automatic"
    } else {
      styleName = nil
    }

    if let styleName, env.buttonToggleSelection == nil {
      let usesComposed = env.drawsDesktopControls || env.usesConfiguredIOS27Appearance
      // Built-in styles decorate a single label. Read its resolved title from
      // the mounted tree instead of evaluating the label at a second identity.
      let labelEl = usesComposed
        ? rendered : _render(button.label, path: path.appending(index: 1))
      if plainTitle != nil || labelEl.hasOnlyTextContent {
        let titleText = plainTitle ?? (button.title.isEmpty ? labelEl.joinedText : button.title)
        if !titleText.isEmpty {
          let roleStr: String
          switch button.role {
          case .destructive: roleStr = "destructive"
          case .cancel: roleStr = "cancel"
          case .close: roleStr = "close"
          case .confirm: roleStr = "confirm"
          case nil: roleStr = ""
          }
          let resolvedTint = env.usesConfiguredIOS27Appearance
            ? MobileButtonPalette.tint(env.tint).resolved(in: env.colorScheme)
            : env.tint
          var descriptor = SemanticControl(
            kind: "button",
            title: titleText,
            subtitle: roleStr,
            styleName: styleName,
            tint: resolvedTint
          )
          descriptor.usesComposedContent = usesComposed
          element.props.semanticControl = descriptor
        }
      }
    }
    return element
  }
}
extension Button {
  public func buttonStyle<S: ButtonStyle>(_ style: S) -> some View {
    StyledButton(button: self, style: style)
  }
}

public struct AccessoryBarButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { configuration.label }
}

public struct AccessoryBarActionButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { configuration.label }
}

extension ButtonStyle where Self == AccessoryBarButtonStyle {
  public static var accessoryBar: AccessoryBarButtonStyle { AccessoryBarButtonStyle() }
}

extension ButtonStyle where Self == AccessoryBarActionButtonStyle {
  public static var accessoryBarAction: AccessoryBarActionButtonStyle { AccessoryBarActionButtonStyle() }
}

// MARK: - ControlSize & Standard Button Styles

public enum ControlSize: CaseIterable, Hashable, Sendable {
  case mini, small, regular, large, extraLarge
}

// SwiftUI fitting sizes for plain, bordered and prominent labels of
// different lengths. Reproduce with scripts/gallery/buttonMetrics.swift.
struct DesktopButtonMetrics {
  let horizontal: CGFloat
  let vertical: CGFloat
  let height: CGFloat
  let radius: CGFloat
  let font: Font

  init(_ size: ControlSize) {
    switch size {
    case .mini:
      (horizontal, vertical, height, radius, font) = (8, 1, 13, 4, .system(size: 9))
    case .small:
      (horizontal, vertical, height, radius, font) = (10, 3, 20, 5, .system(size: 11))
    case .regular:
      (horizontal, vertical, height, radius, font) = (12, 4, 24, 6, .body)
    case .large:
      (horizontal, vertical, height, radius, font) = (14, 6, 28, 14, .body)
    case .extraLarge:
      (horizontal, vertical, height, radius, font) = (18, 10, 36, 18, .body)
    }
  }

  // The native title initializer reserves one line even when a fallback
  // font reports more leading. Custom labels retain their intrinsic height.
  @MainActor
  func title(_ text: Text) -> AnyView {
    AnyView(text.lineLimit(1).frame(height: height - 2 * vertical))
  }

  // Native bordered faces keep their resting fill while the pointer is over
  // them, including after mouse-up. Only the held state changes the fill.
  // Exact 8-bit mask steps avoid 1-LSB rounding drift (#ECECEC light, #0A0A0A dark).
  static func background(enabled: Bool, pressed: Bool = false) -> Color {
    Color { scheme in
      if scheme == .dark {
        return (1, 1, 1, !enabled ? 10.0 / 255 : pressed ? 0.166 : 0.076)
      }
      return (0, 0, 0, !enabled ? 0.04 : pressed ? 0.167 : 19.0 / 255)
    }
  }

  /// Semantic macOS 27 disabled ink encoded in foreground alpha rather than
  /// group opacity so all native desktop backends composite disabled text
  /// consistently in light and dark modes.
  static let disabledForeground = Color { scheme in
    scheme == .dark ? (1, 1, 1, 0.34) : (0, 0, 0, 0.36)
  }

  /// Alpha scale for explicit foreground colors inside disabled macOS 27
  /// button labels, preserving custom/secondary color semantics without
  /// relying on native container opacity.
  static let disabledExplicitColorScale: Double = 0.42

  static func disabledForeground(for inherited: Color?) -> Color {
    guard let inherited else { return disabledForeground }
    return dimmedDisabledColor(inherited, defaultForeground: disabledForeground)
  }

  static func dimmedDisabledColor(_ color: Color, defaultForeground: Color) -> Color {
    if color == .clear { return color }
    if color == .primary { return defaultForeground }
    return color.opacity(disabledExplicitColorScale)
  }

  static func applyDisabledInk(_ element: inout Element, defaultForeground: Color) {
    if let foreground = element.props.foreground {
      element.props.foreground = dimmedDisabledColor(foreground, defaultForeground: defaultForeground)
    } else {
      element.props.foreground = defaultForeground
    }
    _ = dimDescendantInk(&element, defaultForeground: defaultForeground)
  }

  private static func dimDescendantInk(_ element: inout Element, defaultForeground: Color) -> Bool {
    var mutated = false
    if !element.props.textRuns.isEmpty {
      for index in element.props.textRuns.indices {
        if let foreground = element.props.textRuns[index].foreground {
          element.props.textRuns[index].foreground = dimmedDisabledColor(
            foreground,
            defaultForeground: defaultForeground
          )
          mutated = true
        }
      }
    }
    for index in element.children.indices {
      var childMutated = false
      if let foreground = element.children[index].props.foreground {
        element.children[index].props.foreground = dimmedDisabledColor(
          foreground,
          defaultForeground: defaultForeground
        )
        childMutated = true
      } else if element.children[index].props.colorSchemeOverride != nil {
        element.children[index].props.foreground = defaultForeground
        childMutated = true
      }
      if dimDescendantInk(&element.children[index], defaultForeground: defaultForeground) {
        childMutated = true
      }
      if childMutated {
        element.children[index].markExternallyTransformedIfEvaluated()
        mutated = true
      }
    }
    if mutated {
      element.markExternallyTransformedIfEvaluated()
    }
    return mutated
  }
}

extension View {
  @ViewBuilder
  fileprivate func desktopDisabledInk(enabled: Bool, defaultForeground: Color) -> some View {
    if enabled {
      self
    } else {
      TransformView(content: self) { element in
        DesktopButtonMetrics.applyDisabledInk(&element, defaultForeground: defaultForeground)
      }
    }
  }
}

private enum ButtonToggleSelectionKey: EnvironmentKey {
  static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
  var buttonToggleSelection: Bool? {
    get { self[ButtonToggleSelectionKey.self] }
    set { self[ButtonToggleSelectionKey.self] = newValue }
  }
}

private enum ControlSizeKey: EnvironmentKey {
  static let defaultValue: ControlSize = .regular
}

private enum InheritedButtonStyleKey: EnvironmentKey {
  nonisolated(unsafe) static let defaultValue:
    (@MainActor (AnyView, ButtonRole?, ViewPath, @escaping () -> Void) -> Element)? = nil
}

extension EnvironmentValues {
  public var controlSize: ControlSize {
    get { self[ControlSizeKey.self] }
    set { self[ControlSizeKey.self] = newValue }
  }
  package var inheritedButtonStyle:
    (@MainActor (AnyView, ButtonRole?, ViewPath, @escaping () -> Void) -> Element)?
  {
    get { self[InheritedButtonStyleKey.self] }
    set { self[InheritedButtonStyleKey.self] = newValue }
  }
}

/// Legacy non-desktop button dimensions preserved when neither macOS 27 nor
/// iOS 27 appearance has been explicitly configured on the environment.
private struct LegacyButtonMetrics {
  let horizontal: CGFloat
  let vertical: CGFloat
  let height: CGFloat
  let radius: CGFloat
  let font: Font
  let prominentFont: Font

  init(_ size: ControlSize) {
    switch size {
    case .mini:
      (horizontal, vertical, height, radius, font, prominentFont) =
        (6, 1, 16, 4, .system(size: 10), .system(size: 10, weight: .medium))
    case .small:
      (horizontal, vertical, height, radius, font, prominentFont) =
        (8, 2, 20, 5, .system(size: 11), .system(size: 11, weight: .medium))
    case .large, .extraLarge:
      (horizontal, vertical, height, radius, font, prominentFont) =
        (14, 4, 28, 14, .body.weight(.medium), .body.weight(.semibold))
    case .regular:
      (horizontal, vertical, height, radius, font, prominentFont) =
        (11, 2, 24, 6, .callout, .callout.weight(.medium))
    }
  }
}

public struct PlainButtonStyle: ButtonStyle {
  public init() {}
  @ViewBuilder
  public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    if env.usesConfiguredIOS27Appearance {
      let mobile = IOS27ButtonMetrics(env.controlSize)
      let alpha = !env.isEnabled ? 0.40 : (configuration.isPressed ? 0.65 : 1.0)
      configuration.label
        .font(env.font ?? mobile.font)
        .opacity(alpha)
    } else if env.drawsDesktopControls {
      configuration.label
        .desktopDisabledInk(
          enabled: env.isEnabled,
          defaultForeground: DesktopButtonMetrics.disabledForeground(for: env.foregroundColor)
        )
    } else {
      configuration.label
    }
  }
  public static let plain = Self()
}

public struct DefaultButtonStyle: ButtonStyle {
  public init() {}
  @ViewBuilder
  public func makeBody(configuration: Configuration) -> some View {
    if EnvironmentValues.current.usesConfiguredIOS27Appearance {
      BorderlessButtonStyle().makeBody(configuration: configuration)
    } else {
      BorderedButtonStyle().makeBody(configuration: configuration)
    }
  }
}

public struct BorderedButtonStyle: ButtonStyle {
  public init() {}
  private struct LegacyBodyView: View {
    let configuration: Configuration
    let enabled: Bool
    let isPressed: Bool
    let controlSize: ControlSize
    @State private var hovered = false

    @ViewBuilder var body: some View {
      let metrics = LegacyButtonMetrics(controlSize)
      let isHovered = hovered
      let fill = Color { scheme in
        if !enabled {
          return scheme == .dark ? (1, 1, 1, 0.05) : (0, 0, 0, 0.04)
        }
        if isPressed {
          return scheme == .dark ? (1, 1, 1, 0.23) : (0, 0, 0, 0.16)
        }
        if isHovered {
          return scheme == .dark ? (1, 1, 1, 0.17) : (0, 0, 0, 0.11)
        }
        return scheme == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.075)
      }
      let destructiveInk = Color { scheme in
        scheme == .dark ? (0.98, 0.45, 0.45, 1.0) : (0.80, 0.14, 0.14, 1.0)
      }
      let styled = configuration.label
        .font(metrics.font)
        .opacity(enabled ? 1.0 : 0.42)
        .padding(.horizontal, metrics.horizontal)
        .padding(.vertical, metrics.vertical)
        .frame(minHeight: metrics.height)
        .controlSurface(
          fill,
          in: RoundedRectangle(cornerRadius: metrics.radius, style: .continuous),
          interactive: enabled
        )
        .overlay {
          RoundedRectangle(cornerRadius: metrics.radius, style: .continuous)
            .strokeBorder(
              Color { scheme in
                let alpha = !enabled ? 0.04 : (scheme == .dark ? 0.09 : 0.06)
                return scheme == .dark ? (1, 1, 1, alpha) : (0, 0, 0, alpha)
              },
              lineWidth: 1
            )
        }
        .onHover { hovered = $0 }
      if configuration.role == .destructive {
        styled.foregroundStyle(destructiveInk)
      } else {
        styled
      }
    }
  }

  private struct BodyView: View {
    let configuration: Configuration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    @ViewBuilder var body: some View {
      let env = EnvironmentValues.current
      let enabled = isEnabled
      let isPressed = enabled && configuration.isPressed
      if env.usesConfiguredIOS27Appearance {
        let mobile = IOS27ButtonMetrics(controlSize)
        let accent = MobileButtonPalette.accent(role: configuration.role, tint: env.tint)
        let fill = enabled && env.buttonToggleSelection == true
          ? accent.opacity(isPressed ? 0.28 : 0.16)
          : MobileButtonPalette.borderedFill(
            enabled: enabled,
            pressed: isPressed,
            role: configuration.role,
            explicitTint: env.buttonToggleSelection == nil ? env.explicitTint : nil
          )
        let foreground = enabled ? accent : MobileButtonPalette.filledDisabledForeground
        configuration.label
          .font(env.font ?? mobile.font)
          .foregroundStyle(foreground)
          .padding(.horizontal, mobile.horizontal)
          .padding(.vertical, mobile.vertical)
          .frame(minHeight: mobile.height)
          .controlSurface(
            fill,
            in: Capsule(style: .continuous),
            tint: enabled ? accent : nil,
            interactive: enabled
          )
      } else if env.drawsDesktopControls {
        let metrics = DesktopButtonMetrics(controlSize)
        let fill = DesktopButtonMetrics.background(enabled: enabled, pressed: isPressed)
        configuration.label
          .font(metrics.font)
          .desktopDisabledInk(
            enabled: enabled,
            defaultForeground: DesktopButtonMetrics.disabledForeground(for: env.foregroundColor)
          )
          .padding(.horizontal, metrics.horizontal)
          .padding(.vertical, metrics.vertical)
          .frame(minHeight: metrics.height)
          .controlSurface(
            fill,
            in: RoundedRectangle(cornerRadius: metrics.radius, style: .continuous),
            interactive: enabled
          )
      } else {
        LegacyBodyView(
          configuration: configuration,
          enabled: enabled,
          isPressed: isPressed,
          controlSize: controlSize
        )
      }
    }
  }
  public func makeBody(configuration: Configuration) -> some View {
    BodyView(configuration: configuration)
  }
}

public struct BorderedProminentButtonStyle: ButtonStyle {
  public init() {}

  private static func prominentMetrics(
    desktop: Bool,
    controlSize: ControlSize
  ) -> (horizontal: CGFloat, vertical: CGFloat, height: CGFloat, radius: CGFloat, font: Font) {
    if desktop {
      let metrics = DesktopButtonMetrics(controlSize)
      return (metrics.horizontal, metrics.vertical, metrics.height, metrics.radius, metrics.font)
    }
    let metrics = LegacyButtonMetrics(controlSize)
    return (metrics.horizontal, metrics.vertical, metrics.height, metrics.radius, metrics.prominentFont)
  }

  @ViewBuilder
  public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let isEnabled = env.isEnabled
    let isPressed = isEnabled && configuration.isPressed
    let controlSize = env.controlSize
    if env.usesConfiguredIOS27Appearance {
      let mobile = IOS27ButtonMetrics(controlSize)
      let activeBg = MobileButtonPalette.accent(role: configuration.role, tint: env.tint)
      let isUnselectedToggle = env.buttonToggleSelection == false
      let fill: Color = !isEnabled
        ? MobileButtonPalette.borderedFill(enabled: false, pressed: false)
        : isUnselectedToggle
          ? activeBg.opacity(isPressed ? 0.28 : 0.16)
          : activeBg.opacity(isPressed ? 0.80 : 1.0)
      let foreground: Color = !isEnabled
        ? MobileButtonPalette.filledDisabledForeground
        : (isUnselectedToggle ? activeBg : Color.white)
      configuration.label
        .font(env.font ?? mobile.font.weight(.medium))
        .foregroundStyle(foreground)
        .padding(.horizontal, mobile.horizontal)
        .padding(.vertical, mobile.vertical)
        .frame(minHeight: mobile.height)
        .controlSurface(
          fill,
          in: Capsule(style: .continuous),
          tint: isEnabled ? activeBg : nil,
          prominent: isEnabled && !isUnselectedToggle,
          interactive: isEnabled
        )
    } else {
      let desktop = env.drawsDesktopControls
      let metrics = Self.prominentMetrics(desktop: desktop, controlSize: controlSize)
      let tint: Color = desktop && env.tint == .blue ? Color(hex: 0x007AFF) : env.tint
      // macOS 27 keeps the accent on prominent destructive actions.
      let activeBg: Color = !desktop && configuration.role == .destructive
        ? Color(red: 0.86, green: 0.22, blue: 0.20)
        : tint
      let fillOpacity = env.buttonToggleSelection == false
        ? (isPressed ? 0.28 : 0.16)
        : (isPressed ? 0.80 : 1.0)
      // Disabled prominent actions keep their tint only in an active window.
      // Use separate ink and fill so custom label colors are dimmed just once.
      let showsDisabledTint = desktop && !env.inactiveDesktopControls && !isEnabled
        && env.buttonToggleSelection == nil
      let surface: Color = {
        if showsDisabledTint {
          if activeBg == Color(hex: 0x007AFF) {
            return Color(hex: env.colorScheme == .dark ? 0x0754B0 : 0x64A4FF)
          }
          return activeBg.opacity(env.colorScheme == .dark ? 0.69 : 0.61)
        }
        if env.inactiveDesktopControls || (desktop && !isEnabled) {
          return DesktopButtonMetrics.background(enabled: isEnabled, pressed: isPressed)
        }
        return isEnabled ? activeBg.opacity(fillOpacity)
          : Color { scheme in scheme == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.10) }
      }()
      let label = configuration.label
        .font(metrics.font)
      let styledLabel = Group {
        if desktop && !isEnabled {
          label.desktopDisabledInk(
            enabled: false,
            defaultForeground: showsDisabledTint ? Color.white.opacity(0.51) : DesktopButtonMetrics.disabledForeground
          )
        } else {
          label.foregroundStyle(
            isEnabled
              ? (env.inactiveDesktopControls ? Color.primary : (env.buttonToggleSelection == false ? tint : Color.white))
              : Color { scheme in scheme == .dark ? (1, 1, 1, 0.42) : (0, 0, 0, 0.38) }
          )
        }
      }
      styledLabel
        .padding(.horizontal, metrics.horizontal)
        .padding(.vertical, metrics.vertical)
        .frame(minHeight: metrics.height)
        .controlSurface(
          surface,
          in: RoundedRectangle(cornerRadius: metrics.radius, style: .continuous),
          tint: activeBg, prominent: isEnabled && env.buttonToggleSelection != false, interactive: isEnabled
        )
    }
  }
}

public struct BorderlessButtonStyle: ButtonStyle {
  public init() {}
  @ViewBuilder
  public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let isEnabled = env.isEnabled
    if env.usesConfiguredIOS27Appearance {
      let mobile = IOS27ButtonMetrics(env.controlSize)
      let foreground = isEnabled
        ? MobileButtonPalette.accent(role: configuration.role, tint: env.tint)
        : MobileButtonPalette.borderlessDisabledForeground
      configuration.label
        .font(env.font ?? mobile.font)
        .foregroundStyle(foreground)
        .opacity(isEnabled && configuration.isPressed ? 0.45 : 1.0)
    } else if env.drawsDesktopControls {
      if isEnabled {
        configuration.label
          .opacity(configuration.isPressed ? 0.65 : 1.0)
      } else {
        configuration.label
          .desktopDisabledInk(
            enabled: false,
            defaultForeground: DesktopButtonMetrics.disabledForeground(for: env.foregroundColor)
          )
      }
    } else {
      let alpha = !isEnabled ? 0.40 : (configuration.isPressed ? 0.65 : 1.0)
      configuration.label
        .opacity(alpha)
    }
  }
}

public struct LinkButtonStyle: ButtonStyle {
  public init() {}
  @ViewBuilder
  public func makeBody(configuration: Configuration) -> some View {
    let env = EnvironmentValues.current
    let isEnabled = env.isEnabled
    if env.usesConfiguredIOS27Appearance {
      let mobile = IOS27ButtonMetrics(env.controlSize)
      let foreground = isEnabled
        ? MobileButtonPalette.tint(.accentColor)
        : MobileButtonPalette.borderlessDisabledForeground
      configuration.label
        .font(env.font ?? mobile.font)
        .foregroundStyle(foreground)
        .opacity(isEnabled && configuration.isPressed ? 0.45 : 1.0)
    } else if env.drawsDesktopControls {
      if isEnabled {
        configuration.label
          .foregroundStyle(Color.accentColor)
          .opacity(configuration.isPressed ? 0.70 : 1.0)
      } else {
        configuration.label
          .desktopDisabledInk(
            enabled: false,
            defaultForeground: DesktopButtonMetrics.disabledForeground
          )
      }
    } else {
      let alpha = !isEnabled ? 0.40 : (configuration.isPressed ? 0.70 : 1.0)
      configuration.label
        .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
        .opacity(alpha)
    }
  }
}

extension ButtonStyle where Self == PlainButtonStyle {
  public static var plain: Self { Self() }
}
extension ButtonStyle where Self == DefaultButtonStyle {
  public static var automatic: DefaultButtonStyle { DefaultButtonStyle() }
}
extension ButtonStyle where Self == BorderedButtonStyle {
  public static var bordered: BorderedButtonStyle { BorderedButtonStyle() }
}
extension ButtonStyle where Self == BorderedProminentButtonStyle {
  public static var borderedProminent: BorderedProminentButtonStyle { BorderedProminentButtonStyle() }
}
extension ButtonStyle where Self == BorderlessButtonStyle {
  public static var borderless: BorderlessButtonStyle { BorderlessButtonStyle() }
}
extension ButtonStyle where Self == LinkButtonStyle {
  public static var link: LinkButtonStyle { LinkButtonStyle() }
}

extension View {
  @_disfavoredOverload
  public func buttonStyle<S: ButtonStyle>(_ style: S) -> some View {
    environment(\.inheritedButtonStyle) { label, role, path, action in
      let btn = Button(role: role, action: action) { label }
      return _render(StyledButton(button: btn, style: style), path: path)
    }
  }

  public func controlSize(_ controlSize: ControlSize) -> some View {
    environment(\.controlSize, controlSize)
  }
}
