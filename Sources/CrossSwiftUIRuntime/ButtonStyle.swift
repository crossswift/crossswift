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
      // Built-in styles decorate a single label. Read its resolved title from
      // the mounted tree instead of evaluating the label at a second identity.
      let labelEl = EnvironmentValues.current.drawsDesktopControls
        ? rendered : _render(button.label, path: path.appending(index: 1))
      if plainTitle != nil || labelEl.hasOnlyTextContent {
        let titleText = plainTitle ?? (button.title.isEmpty ? labelEl.joinedText : button.title)
        if !titleText.isEmpty {
          let roleStr: String
          switch button.role {
          case .destructive: roleStr = "destructive"
          case .cancel: roleStr = "cancel"
          case nil: roleStr = ""
          }
          var descriptor = SemanticControl(
            kind: "button",
            title: titleText,
            subtitle: roleStr,
            styleName: styleName,
            tint: EnvironmentValues.current.tint
          )
          descriptor.usesComposedContent = EnvironmentValues.current.drawsDesktopControls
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
  static func background(enabled: Bool, pressed: Bool = false) -> Color {
    Color { scheme in
      if scheme == .dark {
        return (1, 1, 1, !enabled ? 0.045 : pressed ? 0.166 : 0.076)
      }
      return (0, 0, 0, !enabled ? 0.04 : pressed ? 0.167 : 0.078)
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

public struct PlainButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { configuration.label }
  public static let plain = Self()
}

public struct DefaultButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    BorderedButtonStyle().makeBody(configuration: configuration)
  }
}

/// Capsule sizes for mobile chrome. DesktopButtonMetrics owns macOS measurements.
struct MobileButtonMetrics {
  let horizontal: CGFloat
  let vertical: CGFloat
  let height: CGFloat
  let font: Font
  var radius: CGFloat { height / 2 }

  init(_ size: ControlSize) {
    switch size {
    case .mini: (horizontal, vertical, height, font) = (8, 2, 20, .caption2)
    case .small: (horizontal, vertical, height, font) = (10, 3, 24, .caption)
    case .regular: (horizontal, vertical, height, font) = (14, 6, 34, .body)
    case .large: (horizontal, vertical, height, font) = (18, 10, 44, .body)
    case .extraLarge: (horizontal, vertical, height, font) = (22, 12, 52, .title3)
    }
  }
}

public struct BorderedButtonStyle: ButtonStyle {
  public init() {}
  private struct BodyView: View {
    let configuration: Configuration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @State private var hovered = false

    var body: some View {
      let enabled = isEnabled
      let isPressed = enabled && configuration.isPressed
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      let mobile = MobileButtonMetrics(controlSize)
      let hPad = mobile.horizontal
      let vPad = mobile.vertical
      let minHeight = mobile.height
      let cornerRadius = mobile.radius
      let labelFont = mobile.font.weight(.medium)
      #else
      let hPad: CGFloat
      let vPad: CGFloat
      let minHeight: CGFloat
      let cornerRadius: CGFloat
      let labelFont: Font
      switch controlSize {
      case .mini:
        hPad = 6; vPad = 1; minHeight = 16; cornerRadius = 4; labelFont = .system(size: 10)
      case .small:
        hPad = 8; vPad = 2; minHeight = 20; cornerRadius = 5; labelFont = .system(size: 11)
      case .large, .extraLarge:
        hPad = 14; vPad = 4; minHeight = 28; cornerRadius = 14; labelFont = .body.weight(.medium)
      default:
        hPad = 11; vPad = 2; minHeight = 24; cornerRadius = 6; labelFont = .callout
      }
      #endif
      let destructiveInk = Color { scheme in
        scheme == .dark ? (0.98, 0.45, 0.45, 1.0) : (0.80, 0.14, 0.14, 1.0)
      }
      let desktop = EnvironmentValues.current.drawsDesktopControls
      let metrics = desktop ? DesktopButtonMetrics(controlSize) : nil
      let radius = metrics?.radius ?? cornerRadius
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      let ink = configuration.role == .destructive ? destructiveInk : EnvironmentValues.current.tint
      let fill = EnvironmentValues.current.buttonToggleSelection == false || !enabled
        ? Color.secondary.opacity(isPressed ? 0.24 : 0.14)
        : ink.opacity(isPressed ? 0.28 : 0.16)
      #else
      let isHovered = hovered
      let fill = desktop ? DesktopButtonMetrics.background(
          enabled: enabled, pressed: isPressed
        ) : Color { scheme in
          if !enabled {
            return scheme == .dark ? (1, 1, 1, 0.05) : (0, 0, 0, 0.04)
          }
          if isPressed {
            return scheme == .dark ? (1, 1, 1, 0.23) : (0, 0, 0, 0.16)
          }
          if isHovered {
            return scheme == .dark ? (1, 1, 1, 0.17) : (0, 0, 0, 0.11)
          }
          #if CROSS_SWIFTUI_HARMONY_DESKTOP
          return scheme == .dark ? (1, 1, 1, 0.11) : (1, 1, 1, 0.96)
          #else
          return scheme == .dark ? (1, 1, 1, 0.12) : (0, 0, 0, 0.075)
          #endif
        }
      #endif
      let styled = configuration.label
        .font(metrics?.font ?? labelFont)
        .opacity(enabled ? 1.0 : 0.42)
        .padding(.horizontal, metrics?.horizontal ?? hPad)
        .padding(.vertical, metrics?.vertical ?? vPad)
        .frame(minHeight: metrics?.height ?? minHeight)
        .controlSurface(
          fill,
          in: RoundedRectangle(cornerRadius: radius, style: .continuous),
          interactive: enabled
        )
        .overlay {
          RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(
              Color { scheme in
                let alpha = desktop ? 0 : !enabled ? 0.04 : (scheme == .dark ? 0.09 : 0.06)
                return scheme == .dark ? (1, 1, 1, alpha) : (0, 0, 0, alpha)
              },
              lineWidth: 1
            )
        }
        .onHover { hovered = $0 }
      #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
      return AnyView(styled.foregroundStyle(enabled ? ink : Color.secondary))
      #else
      if configuration.role == .destructive && !desktop {
        return AnyView(styled.foregroundStyle(destructiveInk))
      }
      return AnyView(styled)
      #endif
    }
  }
  public func makeBody(configuration: Configuration) -> some View {
    BodyView(configuration: configuration)
  }
}

public struct BorderedProminentButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    let isEnabled = EnvironmentValues.current.isEnabled
    let isPressed = isEnabled && configuration.isPressed
    let controlSize = EnvironmentValues.current.controlSize
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    let mobile = MobileButtonMetrics(controlSize)
    let hPad = mobile.horizontal
    let vPad = mobile.vertical
    let minHeight = mobile.height
    let cornerRadius = mobile.radius
    let labelFont = mobile.font.weight(.semibold)
    #else
    let hPad: CGFloat
    let vPad: CGFloat
    let minHeight: CGFloat
    let cornerRadius: CGFloat
    let labelFont: Font
    switch controlSize {
    case .mini:
      hPad = 6; vPad = 1; minHeight = 16; cornerRadius = 4; labelFont = .system(size: 10, weight: .medium)
    case .small:
      hPad = 8; vPad = 2; minHeight = 20; cornerRadius = 5; labelFont = .system(size: 11, weight: .medium)
    case .large, .extraLarge:
      hPad = 14; vPad = 4; minHeight = 28; cornerRadius = 14; labelFont = .body.weight(.semibold)
    default:
      hPad = 11; vPad = 2; minHeight = 24; cornerRadius = 6; labelFont = .callout.weight(.medium)
    }
    #endif
    let env = EnvironmentValues.current
    let metrics = env.drawsDesktopControls ? DesktopButtonMetrics(controlSize) : nil
    let tint: Color = env.drawsDesktopControls && env.tint == .blue
      ? Color(hex: 0x007AFF) : env.tint
    let activeBg: Color = configuration.role == .destructive
      ? Color(red: 0.86, green: 0.22, blue: 0.20)
      : tint
    let fillOpacity = env.buttonToggleSelection == false
      ? (isPressed ? 0.28 : 0.16)
      : (isPressed ? 0.80 : 1.0)
    return configuration.label
      .font(metrics?.font ?? labelFont)
      .foregroundStyle(
        isEnabled
          ? (env.inactiveDesktopControls ? Color.primary : (env.buttonToggleSelection == false ? tint : Color.white))
          : Color { scheme in scheme == .dark ? (1, 1, 1, 0.42) : (0, 0, 0, 0.38) }
      )
      .padding(.horizontal, metrics?.horizontal ?? hPad)
      .padding(.vertical, metrics?.vertical ?? vPad)
      .frame(minHeight: metrics?.height ?? minHeight)
      .controlSurface(
        env.inactiveDesktopControls || (metrics != nil && !isEnabled)
          ? DesktopButtonMetrics.background(enabled: isEnabled, pressed: isPressed)
          : isEnabled ? activeBg.opacity(fillOpacity)
          : Color { scheme in scheme == .dark ? (1, 1, 1, 0.14) : (0, 0, 0, 0.10) },
        in: RoundedRectangle(cornerRadius: metrics?.radius ?? cornerRadius, style: .continuous),
        tint: activeBg, prominent: isEnabled && env.buttonToggleSelection != false, interactive: isEnabled
      )
  }
}

public struct BorderlessButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    let isEnabled = EnvironmentValues.current.isEnabled
    let alpha = !isEnabled ? 0.40 : (configuration.isPressed ? 0.65 : 1.0)
    #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
    return configuration.label
      .foregroundStyle(!isEnabled ? Color.primary : (configuration.role == .destructive ? Color.red : EnvironmentValues.current.tint))
      .opacity(isEnabled ? alpha : 0.8)
    #else
    return configuration.label
      .opacity(alpha)
    #endif
  }
}

public struct LinkButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    let isEnabled = EnvironmentValues.current.isEnabled
    let alpha = !isEnabled ? 0.40 : (configuration.isPressed ? 0.70 : 1.0)
    return configuration.label
      .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
      .opacity(alpha)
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
