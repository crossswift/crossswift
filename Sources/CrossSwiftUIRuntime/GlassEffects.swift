/// Description of a surface, independent of the platform that draws it.
/// Identity and union keys are scoped to both a namespace and the nearest container.
package struct GlassSurfaceInfo: Equatable {
  package var effect: Glass
  package var container: String?
  package var spacing: Double = 0
  package var identity: String?
  package var union: String?
  package var transition: GlassEffectTransition = .matchedGeometry
  package var prominent = false
  package var pressed = false
}

public struct GlassEffectTransition: Sendable, Equatable {
  public let name: String
  public static let matchedGeometry = Self(name: "matchedGeometry")
  public static let materialize = Self(name: "materialize")
  public static let identity = Self(name: "identity")
}

extension Element {
  /// Effects live on the background shape, below the label and hit area.
  /// A nested container owns its own descendants.
  mutating func updateGlassSurfaces(_ update: (inout GlassSurfaceInfo) -> Void) {
    if var info = props.glassInfo, info.container == nil {
      update(&info)
      props.glassInfo = info
    }
    for index in children.indices {
      children[index].updateGlassSurfaces(update)
    }
  }
}

extension View {
  func modifyingGlass(_ update: @escaping (inout GlassSurfaceInfo) -> Void) -> some View {
    TransformView(content: self) { $0.updateGlassSurfaces(update) }
  }

  public func glassEffectUnion(id: (some Hashable)?, namespace: Namespace.ID) -> some View {
    let key = id.map { "\(namespace.raw):\(String(reflecting: $0))" }
    return modifyingGlass { $0.union = key }
  }

  public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View {
    modifyingGlass { $0.transition = transition }
  }
}

public struct GlassButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    GlassButtonFace(configuration: configuration, prominent: false)
  }
}

public struct GlassProminentButtonStyle: ButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    GlassButtonFace(configuration: configuration, prominent: true)
  }
}

extension ButtonStyle where Self == GlassButtonStyle {
  public static var glass: Self { Self() }
}
extension ButtonStyle where Self == GlassProminentButtonStyle {
  public static var glassProminent: Self { Self() }
}

private struct GlassButtonFace: View {
  let configuration: ButtonStyleConfiguration
  let prominent: Bool
  @Environment(\.controlSize) private var controlSize
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    let metrics = MobileButtonMetrics(controlSize)
    let accent = configuration.role == .destructive ? Color.red : EnvironmentValues.current.tint
    return configuration.label
      .font(metrics.font.weight(.medium))
      .foregroundStyle(prominent ? Color.white : accent)
      .padding(.horizontal, metrics.horizontal)
      .padding(.vertical, metrics.vertical)
      .frame(minHeight: metrics.height)
      .glassEffect(.regular.tint(prominent ? accent : nil).interactive())
      .modifyingGlass {
        $0.prominent = prominent
        $0.pressed = configuration.isPressed
      }
      .opacity(enabled ? (configuration.isPressed ? 0.84 : 1) : 0.42)
  }
}

extension View {
  /// Annotate the existing face so a host without the optional module retains its fill.
  func controlSurface<S: Shape>(
    _ fallback: Color, in shape: S, tint: Color? = nil,
    prominent: Bool = false, interactive: Bool = false
  ) -> some View {
    #if os(Android)
      return background {
        shape.fill(fallback)
          ._glassSurface(.regular.tint(tint).interactive(interactive))
          .modifyingGlass { $0.prominent = prominent }
      }
    #else
      return background(fallback, in: shape)
    #endif
  }
}
