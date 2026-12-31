/// An individual edge and the set accepted by padding.

/// One chainable modifier application.

/// The view returned by a modifier. It renders its content and then folds the
/// modifier into the resulting element.
///
/// Padding and frames create wrapper elements to preserve modifier order.
/// Scalar properties are attached to the current node.

public enum ScenePadding: Hashable, Sendable {
  case minimum
  case navigationBar
}

public enum Edge: Equatable, Hashable, Sendable {
  case top, leading, bottom, trailing

  public enum Corner {
    public struct Style: Equatable, Hashable, Sendable {
      enum Kind: Equatable, Hashable, Sendable {
        case fixed(CGFloat)
        case concentric(minimum: CGFloat?)
      }

      let kind: Kind

      nonisolated public static let concentric = Style(kind: .concentric(minimum: nil))

      nonisolated public static func fixed(_ radius: CGFloat) -> Style {
        Style(kind: .fixed(max(0, radius)))
      }

      nonisolated public static func fixed(_ size: CGSize) -> Style {
        Style(kind: .fixed(max(0, min(size.width, size.height))))
      }

      nonisolated public static func concentric(minimum: Style) -> Style {
        Style(kind: .concentric(minimum: minimum.resolvedRadius))
      }

      nonisolated var resolvedRadius: CGFloat {
        switch kind {
        case .fixed(let radius): return max(0, radius)
        case .concentric(let minimum): return max(0, minimum ?? 16)
        }
      }
    }
  }

  public struct Set: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let top = Set(rawValue: 1), leading = Set(rawValue: 2)
    public static let bottom = Set(rawValue: 4), trailing = Set(rawValue: 8)
    public static let horizontal: Set = [.leading, .trailing]
    public static let vertical: Set = [.top, .bottom]
    public static let all: Set = [.top, .leading, .bottom, .trailing]

    nonisolated func edgeInsets(length: Double) -> EdgeInsets {
      EdgeInsets(
        top: contains(.top) ? length : 0,
        leading: contains(.leading) ? length : 0,
        bottom: contains(.bottom) ? length : 0,
        trailing: contains(.trailing) ? length : 0
      )
    }
  }
}
enum ViewModifierValue {
  case padding(EdgeInsets)
  case frame(width: Double?, height: Double?, alignment: Alignment)
  case background(Color)
  case foregroundColor(Color)
  case hidden
  case disabled(Bool)
  case onTapGesture(() -> Void)
  case id(AnyHashable)
}
public struct ModifiedView<Content: View>: View {
  public typealias Body = Never

  nonisolated(unsafe) let content: Content
  nonisolated(unsafe) let modifier: ViewModifierValue

  nonisolated init(content: Content, modifier: ViewModifierValue) {
    self.content = content
    self.modifier = modifier
  }

  public var body: Never { fatalError("ModifiedView is a primitive view") }
}
extension ModifiedView: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    let saved = EnvironmentValues.current
    if case .disabled(let disabled) = modifier {
      EnvironmentValues.current.isEnabled = !disabled
    }
    let renderPath: ViewPath
    if case .id(let value) = modifier {
      renderPath = path.appending(id: value)
    } else {
      renderPath = path
    }
    var element: Element
    // A direct plain Text inside a layout wrapper has no state, callbacks
    // or descendants. Its enclosing evaluation still tracks all reads.
    if Content.self == Text.self, let text = content as? Text, text.runs.isEmpty {
      switch modifier {
      case .frame, .padding:
        element = text._makeElement(path: renderPath)
      default:
        element = _render(content, path: renderPath)
      }
    } else {
      element = _render(content, path: renderPath)
    }
    EnvironmentValues.current = saved

    switch modifier {
    case .padding(let insets):
      var props = NodeProps()
      props.padding = insets
      element = Element(kind: .padding, props: props, children: [element])
    case .frame(let width, let height, let alignment):
      var props = NodeProps()
      props.frameWidth = width
      props.frameHeight = height
      props.alignment = alignment
      element = Element(kind: .frame, props: props, children: [element])
    case .background(let color):
      if element.kind != .fragment,
        element.props.background != nil || element.props.borderWidth > 0
          || element.props.cornerRadius > 0 || element.props.clipped
          || element.props.isGlassSurface || element.props.alphaMaskGradient != nil
          || element.alphaMaskBuilder != nil || element.clipPathBuilder != nil
          || element.roundedClipRadius != nil
      {
        var props = NodeProps()
        props.background = color
        props.layoutPriority = element.props.layoutPriority
        props.zIndex = element.props.zIndex
        element = Element(kind: .frame, props: props, children: [element])
      } else {
        element.props.background = color
        element.markExternallyTransformedIfEvaluated()
      }
    case .foregroundColor(let color):
      element.props.foreground = color
      element.markExternallyTransformedIfEvaluated()
    case .hidden:
      element.props.visible = false
      element.markExternallyTransformedIfEvaluated()
    case .disabled(let disabled):
      element.props.disabledOverride = disabled
      element.markExternallyTransformedIfEvaluated()
    case .onTapGesture(let action):
      // Windows routes both native button and host hit-test activation here.
      element.action = action
      element.markExternallyTransformedIfEvaluated()
    case .id(let value):
      element.explicitID = value
      element.markExternallyTransformedIfEvaluated()
    }

    return element
  }
}
extension View {
  /// Pads every edge by `value`.
  nonisolated public func padding(_ value: Double) -> some View {
    padding(EdgeInsets.all(value))
  }

  /// Pads by explicit per-edge values.
  nonisolated public func padding(_ insets: EdgeInsets) -> some View {
    ModifiedView(content: self, modifier: .padding(insets))
  }

  /// Pads only the selected edges.
  nonisolated public func padding(_ edges: Edge.Set, _ value: CGFloat? = nil) -> some View {
    padding(edges.edgeInsets(length: Double(value ?? 8)))
  }

  nonisolated public func safeAreaPadding(_ edges: Edge.Set = .all, _ length: CGFloat? = nil) -> some View {
    padding(edges, length)
  }

  nonisolated public func safeAreaPadding(_ insets: EdgeInsets) -> some View {
    padding(insets)
  }

  nonisolated public func safeAreaPadding(_ length: CGFloat) -> some View {
    padding(Double(length))
  }

  nonisolated public func scenePadding(_ edges: Edge.Set = .all) -> some View {
    padding(edges, 16)
  }

  nonisolated public func scenePadding(_ padding: ScenePadding, edges: Edge.Set = .all) -> some View {
    self.padding(edges, 16)
  }

  /// Constrains the view's preferred size.
  ///
  /// Windows aligns the child inside an explicit frame wrapper. The Linux
  /// backend maps this to native preferred sizing. See docs/DIVERGENCES.md.
  nonisolated public func frame(
    width: CGFloat? = nil,
    height: CGFloat? = nil,
    alignment: Alignment = .center
  ) -> some View {
    ModifiedView(
      content: self,
      modifier: .frame(
        width: width.map { Double($0) }, height: height.map { Double($0) }, alignment: alignment))
  }

  /// Draws `color` behind the view, including its padding if applied earlier.
  public func background(_ color: Color) -> some View {
    ModifiedView(content: self, modifier: .background(color))
  }

  /// Sets the text color for this view and its descendants.
  public func foregroundColor(_ color: Color) -> some View {
    ModifiedView(content: self, modifier: .foregroundColor(color))
  }

  /// Hides the view.
  ///
  /// nativeapi removes invisible views from stack layout, so unlike SwiftUI a
  /// hidden view does not reserve its space. See docs/DIVERGENCES.md.
  public func hidden() -> some View {
    ModifiedView(content: self, modifier: .hidden)
  }

  /// Disables this view and its descendants.
  public func disabled(_ disabled: Bool = true) -> some View {
    ModifiedView(content: self, modifier: .disabled(disabled))
  }

  /// Runs `action` when the view is tapped.
  ///
  /// Only buttons carry a click event in nativeapi v0.1, so this is effective
  /// on a `Button` (replacing its action) and inert elsewhere.
  public func onTapGesture(perform action: @escaping () -> Void) -> some View {
    ModifiedView(content: self, modifier: .onTapGesture(action))
  }

  /// Gives the view an explicit diff identity.
  ///
  /// Elements with the same id keep their native view when they move among
  /// siblings. v0.1 does not move a view across different parents.
  public func id<ID: Hashable>(_ id: ID) -> some View {
    ModifiedView(content: self, modifier: .id(AnyHashable(id)))
  }
}
extension View {
  public func frame(
    minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil,
    minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil,
    alignment: Alignment = .center
  ) -> some View {
    TransformView(content: self) { element in
      var props = NodeProps()
      props.minWidth = minWidth.map { Double($0) }
      props.minHeight = minHeight.map { Double($0) }
      props.idealWidth = idealWidth.map { Double($0) }
      props.idealHeight = idealHeight.map { Double($0) }
      props.maxWidth = maxWidth.map { Double($0) }
      props.maxHeight = maxHeight.map { Double($0) }
      // A finite maximum accepts a definite proposal up to that cap.
      // An unspecified proposal (including fixedSize) keeps the ideal size.
      let desktop = EnvironmentValues.current.drawsDesktopControls
      props.fillWidth = maxWidth == .infinity || (desktop && maxWidth != nil)
      props.fillHeight = maxHeight == .infinity || (desktop && maxHeight != nil)
      props.alignment = alignment
      element = Element(kind: .frame, props: props, children: [element])
    }
  }
}
