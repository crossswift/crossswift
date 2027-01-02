
/// Read-only text, with wrapping and explicit newlines on the Windows backend.

/// A native button whose action invalidates mounted state synchronously.

/// Flexible space in the enclosing stack.

/// A view that renders nothing and occupies no space.

/// Flattens fragments and drops empty children.

public struct Text: View {
  public typealias Body = Never

  public enum TruncationMode: Hashable, Sendable { case head, middle, tail }
  public enum Scale: Hashable, Sendable { case `default`, secondary }
  public enum Case: Hashable, Sendable { case uppercase, lowercase }
  public struct DateStyle: Hashable, Sendable {
    let raw: Int
    public static let time = DateStyle(raw: 0)
    public static let date = DateStyle(raw: 1)
    public static let relative = DateStyle(raw: 2)
    public static let offset = DateStyle(raw: 3)
    public static let timer = DateStyle(raw: 4)
  }
  /// Optional platform hook (registered by `CrossSwiftUI`) to extract
  /// `InlinePresentationIntent` bitflags from an `AttributedString` run without
  /// adding a direct dependency on `CrossFoundation`.
  /// Bits: 0=emphasized(italic), 1=stronglyEmphasized(bold), 2=code(monospaced), 3=strikethrough.
  nonisolated(unsafe) public static var inlineIntentExtractor: ((AttributedString.Runs.Run) -> UInt)? = nil

  struct Run: Sendable {
    var text: String
    var font: Font?
    var color: Color?
    var backgroundColor: Color? = nil
    var tracking: Double = 0
    var isBold: Bool? = nil
    var isItalic: Bool? = nil
    var isUnderline: Bool = false
    var isStrikethrough: Bool = false
    var isCode: Bool = false
    var link: URL? = nil
  }
  var runs: [Run] = []
  var textTracking: Double = 0
  var textFont: Font?, textColor: Color?
  var textBold: Bool? = nil
  var textItalic: Bool? = nil
  private var missingTranslation = false
  private(set) var localizedKey: LocalizedStringKey?
  private(set) var localizedTableName: String?
  public let content: String

  nonisolated public init(verbatim content: String) {
    self.content = content
  }

  @_disfavoredOverload
  nonisolated public init<S: StringProtocol>(_ content: S) {
    self.content = String(content)
  }

  nonisolated public init(_ key: LocalizedStringKey) {
    self.localizedKey = key
    let resolved = XCStringsCatalog.shared.resolveText(key)
    self.content = resolved.content
    self.missingTranslation = resolved.missing
  }

  nonisolated public init(
    _ key: LocalizedStringKey,
    tableName: String?,
    bundle: Bundle? = nil,
    comment: StaticString? = nil
  ) {
    self.localizedKey = key
    self.localizedTableName = tableName
    let resolved = XCStringsCatalog.shared.resolveText(key, tableName: tableName)
    self.content = resolved.content
    self.missingTranslation = resolved.missing
  }

  @_disfavoredOverload
  @available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
  nonisolated public init(_ resource: LocalizedStringResource) {
    self.content = String(localized: resource)
  }

  nonisolated public init<F: FormatStyle>(_ input: F.FormatInput, format: F) where F.FormatOutput == String {
    self.content = format.format(input)
  }

  nonisolated public init(_ image: Image) {
    self.content = image.isSystemSymbol ? "" : image.name
  }

  nonisolated public init(_ date: Date, style: Text.DateStyle) {
    #if CROSS_SWIFTUI_ESSENTIALS
      let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
      let y = comps.year ?? 2026
      let mo = comps.month ?? 1
      let d = comps.day ?? 1
      let h = comps.hour ?? 0
      let mi = comps.minute ?? 0
      switch style {
      case .time:
        self.content = String(format: "%02d:%02d", h, mi)
      case .date:
        self.content = String(format: "%04d-%02d-%02d", y, mo, d)
      default:
        let delta = Int(Date().timeIntervalSince(date))
        let absDelta = abs(delta)
        if absDelta < 60 {
          self.content = "\(absDelta)s"
        } else if absDelta < 3600 {
          self.content = "\(absDelta / 60)m"
        } else {
          self.content = "\(absDelta / 3600)h"
        }
      }
    #else
      switch style {
      case .time:
        self.content = date.formatted(date: .omitted, time: .shortened)
      case .date:
        self.content = date.formatted(date: .abbreviated, time: .omitted)
      default:
        self.content = date.formatted(.relative(presentation: .numeric))
      }
    #endif
  }

  @_disfavoredOverload
  @available(macOS 12, iOS 15, tvOS 15, watchOS 8, *)
  public init(_ content: AttributedString) {
    self.content = String(content.characters)
    runs = content.runs.map { run in
      #if !os(macOS)
        let slice = content[run.range]
        let font = slice[AttributeScopes.SwiftUIAttributes.FontAttribute.self]
        let color = slice[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self]
        let bgColor = slice[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self]
        let strikeAttr = slice[AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute.self]
        let underlineAttr = slice[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self]
        let trackingAttr =
          slice[AttributeScopes.SwiftUIAttributes.TrackingAttribute.self]
          ?? slice[AttributeScopes.SwiftUIAttributes.KernAttribute.self]
        let intentBits = Self.inlineIntentExtractor?(run) ?? 0
        let isItalic: Bool? = (intentBits & (1 << 0)) != 0 ? true : nil
        let isBold: Bool? = (intentBits & (1 << 1)) != 0 ? true : nil
        let isCode = (intentBits & (1 << 2)) != 0
        let isStrikethrough = (intentBits & (1 << 3)) != 0 || strikeAttr != nil
        let isUnderline = underlineAttr != nil
        return Run(
          text: String(content.characters[run.range]),
          font: font,
          color: color,
          backgroundColor: bgColor,
          tracking: Double(trackingAttr ?? 0),
          isBold: isBold,
          isItalic: isItalic,
          isUnderline: isUnderline,
          isStrikethrough: isStrikethrough,
          isCode: isCode,
          link: run.link
        )
      #else
        return Run(text: String(content.characters[run.range]), font: nil, color: nil, link: run.link)
      #endif
    }
  }

  public var body: Never { fatalError("Text is a primitive view") }
}
extension Text: _PrimitiveView {
  private static func resolveRunFont(base: Font?, bold: Bool?, italic: Bool?) -> Font? {
    guard bold != nil || italic != nil else { return base }
    var f = base ?? .body
    if let bold { f = f.bold(bold) }
    if let italic { f = f.italic(italic) }
    return f
  }

  private static func preserveRunSpaces(_ text: String, isLastRun: Bool) -> (text: String, trailingSpaces: Int) {
    guard text.hasPrefix(" ") || text.hasSuffix(" ") else { return (text, 0) }
    var scalars = Array(text.unicodeScalars)
    var trailing = 0
    if !isLastRun {
      while let last = scalars.last, last == " " {
        scalars.removeLast()
        trailing += 1
      }
    }
    var i = 0
    while i < scalars.count && scalars[i] == " " {
      scalars[i] = "\u{00A0}"
      i += 1
    }
    return (String(String.UnicodeScalarView(scalars)), trailing)
  }

  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    var props = NodeProps()
    props.text = resolvedContent(in: env)
    let baseFont = (textFont ?? env.font)?.resolved(for: env)
    props.font = Self.resolveRunFont(base: baseFont, bold: textBold, italic: textItalic)
    props.foreground = textColor
    props.tracking = textTracking
    props.composedTextRole = EnvironmentValues.current.composedTextRole
    if !runs.isEmpty {
      if EnvironmentValues.current.usesNativeVirtualization {
        let openURL = EnvironmentValues.current.openURL
        let tint = EnvironmentValues.current.tint
        var nativeRuns: [NativeTextRun] = []
        nativeRuns.reserveCapacity(runs.count)
        var linkActions: [Int: () -> Void] = [:]
        var nextLinkIdx = 0
        for run in runs {
          guard !run.text.isEmpty else { continue }
          var rFont = Self.resolveRunFont(
            base: run.font?.resolved(for: env) ?? baseFont,
            bold: run.isBold ?? textBold,
            italic: run.isItalic ?? textItalic
          )
          if run.isCode || (run.backgroundColor != nil && run.link == nil && run.font == nil) {
            rFont = (rFont ?? baseFont ?? Font.body.resolved(for: env)).monospaced()
          }
          var rFg = run.color ?? props.foreground
          var rUnderline = run.isUnderline
          var linkIdx: Int? = nil
          if let url = run.link {
            let idx = nextLinkIdx
            nextLinkIdx += 1
            linkIdx = idx
            linkActions[idx] = { _ = openURL(url) }
            rFg = run.color ?? tint
            if !run.isUnderline && !EnvironmentValues.current.drawsDesktopControls {
              rUnderline = true
            }
          }
          nativeRuns.append(NativeTextRun(
            text: run.text,
            font: rFont,
            foreground: rFg,
            background: run.backgroundColor,
            underline: rUnderline,
            strikethrough: run.isStrikethrough,
            tracking: run.tracking != 0 ? run.tracking : props.tracking,
            linkIndex: linkIdx
          ))
        }
        props.textRuns = nativeRuns
        var el = Element(kind: .text, props: props)
        if !linkActions.isEmpty {
          el.linkActions = linkActions
        }
        return el
      }
      let lastIdx = runs.count - 1
      let children = runs.enumerated().map { (idx, run) -> Element in
        var child = props
        let (cleanText, trailingSpaces) = Self.preserveRunSpaces(run.text, isLastRun: idx == lastIdx)
        child.text = cleanText
        child.font = Self.resolveRunFont(
          base: run.font?.resolved(for: env) ?? baseFont,
          bold: run.isBold ?? textBold,
          italic: run.isItalic ?? textItalic
        )
        child.foreground = run.color ?? props.foreground
        child.tracking = run.tracking
        if trailingSpaces > 0 {
          let fontSize = Double(child.font?.size ?? 14)
          child.padding.trailing += Double(trailingSpaces) * fontSize * 0.28
        }
        guard let url = run.link else { return Element(kind: .text, props: child) }
        let openURL = EnvironmentValues.current.openURL
        if !EnvironmentValues.current.drawsDesktopControls {
          child.underline = true
        }
        child.foreground = run.color ?? EnvironmentValues.current.tint
        child.accessibilityTraits = AccessibilityTraits.isLink.rawValue
        return Element(kind: .text, props: child, action: { _ = openURL(url) })
      }
      var paragraph = Element(kind: .customLayout, children: children)
      paragraph.layout = InlineTextLayout()
      return paragraph
    }
    return Element(kind: .text, props: props)
  }
}
/// Hosts without native attributed text keep each link as its own hit target.
/// Wrap at run boundaries before allowing a long run to wrap within a line.
private struct InlineTextLayout: _LayoutBridge {
  func measure(_ proposal: ProposedViewSize, children: [Element], engine: LayoutEngine) -> CGSize {
    layout(width: proposal.width, children: children, engine: engine) { _ in }
  }

  func placements(_ bounds: CGRect, children: [Element], engine: LayoutEngine) -> [CGRect] {
    var frames: [CGRect] = []
    _ = layout(width: bounds.width, children: children, engine: engine) { frame in
      frames.append(frame.offsetBy(dx: bounds.minX, dy: bounds.minY))
    }
    return frames
  }

  private func layout(
    width: CGFloat?, children: [Element], engine: LayoutEngine, place: (CGRect) -> Void
  ) -> CGSize {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var height: CGFloat = 0
    var widest: CGFloat = 0
    for child in children {
      let size = engine.sizeThatFits(child, proposal: .init(width: width, height: nil))
      if let width, x > 0, x + size.width > width + 0.001 {
        y += height
        x = 0
        height = 0
      }
      place(CGRect(x: x, y: y, width: size.width, height: size.height))
      height = max(height, size.height)
      x += size.width
      widest = max(widest, x)
    }
    return CGSize(width: widest, height: y + height)
  }
}

public enum ButtonRole: Equatable, Hashable, Sendable {
  case cancel
  case destructive
  case close
  case confirm
}

public struct Button<Label: View>: View {
  public typealias Body = Never

  public let title: String
  public let action: () -> Void
  let label: Label
  let role: ButtonRole?

  public init(_ titleKey: LocalizedStringKey, action: @escaping () -> Void) where Label == Text {
    self.init(titleKey, role: nil, action: action)
  }

  public init(_ titleKey: LocalizedStringKey, role: ButtonRole?, action: @escaping () -> Void)
  where Label == Text {
    let label = Text(titleKey)
    self.title = label.content
    self.role = role
    self.action = action
    self.label = label
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, action: @escaping () -> Void) where Label == Text {
    self.init(title, role: nil, action: action)
  }

  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping () -> Void)
  where Label == Text {
    let str = String(title)
    self.title = str
    self.role = role
    self.action = action
    self.label = Text(verbatim: str)
  }

  public init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
    self.title = ""
    self.role = nil
    self.action = action
    self.label = label()
  }

  public init(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
    self.title = ""
    self.role = role
    self.action = action
    self.label = label()
  }

  public init(role: ButtonRole, action: @escaping () -> Void) where Label == AnyView {
    switch role {
    case .close:
      self.title = "Close"
      self.role = role
      self.action = action
      self.label = AnyView(Image(systemName: "xmark").accessibilityLabel("Close"))
    case .confirm:
      self.title = "Confirm"
      self.role = role
      self.action = action
      self.label = AnyView(Image(systemName: "checkmark").accessibilityLabel("Confirm"))
    case .cancel:
      self.title = "Cancel"
      self.role = role
      self.action = action
      self.label = AnyView(Text("Cancel"))
    case .destructive:
      self.title = "Delete"
      self.role = role
      self.action = action
      self.label = AnyView(Text("Delete"))
    }
  }

  public var body: Never { fatalError("Button is a primitive view") }
}
extension Button: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    if let inherited = env.inheritedButtonStyle {
      var el = inherited(AnyView(label), role, path.appending(index: 0), action)
      if (role == .cancel || role == .close) && el.props.keyboardShortcut == nil {
        el.props.keyboardShortcut = .cancelAction
      } else if role == .confirm && el.props.keyboardShortcut == nil {
        el.props.keyboardShortcut = .defaultAction
      }
      return el
    }
    if !env.drawsDesktopControls && !env.usesConfiguredIOS27Appearance && env.usesNativeDefaultButton {
      if let textLabel = label as? Text {
        let resolvedTitle = textLabel._resolveText(in: env)
        if !resolvedTitle.isEmpty { return nativeButton(resolvedTitle) }
      } else if Label.self == Text.self, !title.isEmpty {
        return nativeButton(title)
      }
      let renderedLabel = _render(label, path: path.appending(index: 0))
      let resolvedTitle = title.isEmpty ? renderedLabel.joinedText : title
      if renderedLabel.hasOnlyTextContentForNativeButton && !resolvedTitle.isEmpty {
        return nativeButton(resolvedTitle)
      }
    }
    var styled = _render(
      StyledButton(button: self, style: DefaultButtonStyle()),
      path: path.appending(index: 1)
    )
    if role == .cancel || role == .close {
      styled.props.keyboardShortcut = .cancelAction
    } else if role == .confirm && styled.props.keyboardShortcut == nil {
      styled.props.keyboardShortcut = .defaultAction
    }
    return styled
  }

  private func nativeButton(_ resolvedTitle: String) -> Element {
    let env = EnvironmentValues.current
    var props = NodeProps()
    if role == .cancel || role == .close {
      props.keyboardShortcut = .cancelAction
    } else if role == .confirm {
      props.keyboardShortcut = .defaultAction
    }
    if role == .destructive {
      props.foreground = Color.red._resolvePrimaryColor(in: env)
    } else {
      props.foreground = env.tint._resolvePrimaryColor(in: env)
    }
    props.text = resolvedTitle
    props.controlSize = env.controlSize
    return Element(kind: .button, props: props, action: action)
  }
}
public struct Spacer: View {
  public typealias Body = Never

  public let minLength: Double
  private let usesDefaultMinimum: Bool

  public init(minLength: Double? = nil) {
    self.usesDefaultMinimum = minLength == nil
    self.minLength = minLength ?? 0
  }

  public var body: Never { fatalError("Spacer is a primitive view") }
}
extension Spacer: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    var props = NodeProps()
    props.flex = 1
    // Resolve the platform default when rendering, preserving explicit zero.
    props.spacerMinLength = usesDefaultMinimum && EnvironmentValues.current.drawsDesktopControls
      ? 8 : max(0, minLength)
    return Element(kind: .spacer, props: props)
  }
}
public struct EmptyView: View {
  public typealias Body = Never

  nonisolated public init() {}

  public var body: Never { fatalError("EmptyView is a primitive view") }
}
extension EmptyView: _PrimitiveView {
  func _makeElement(path: ViewPath) -> Element {
    Element(kind: .empty)
  }
}
func flattenChildren(_ element: Element) -> [Element] {
  if element.kind == .fragment {
    var children: [Element] = []
    func canShareChildren(of fragment: Element) -> Bool {
      fragment.children.count > 1 && fragment.isPlainFragment
        && fragment.children.allSatisfy { $0.kind != .fragment && $0.kind != .empty }
    }
    if canShareChildren(of: element) { return element.children }
    func append(_ child: Element, inheritedFrom parent: Element, propagateID: Bool) {
      var resolved = child
      resolved.applyInheritedFragmentProperties(from: parent, inheritExplicitID: propagateID)
      switch resolved.kind {
      case .fragment:
        if canShareChildren(of: resolved) {
          children.append(contentsOf: resolved.children)
          return
        }
        let childPropagateID = resolved.children.count == 1
        for nested in resolved.children {
          append(nested, inheritedFrom: resolved, propagateID: childPropagateID)
        }
      case .empty:
        break
      default:
        children.append(resolved)
      }
    }
    children.reserveCapacity(element.children.count)
    let rootPropagateID = element.children.count == 1
    for child in element.children {
      append(child, inheritedFrom: element, propagateID: rootPropagateID)
    }
    return children
  }
  return element.kind == .empty ? [] : [element]
}
extension Text {
  nonisolated public func textScale(_ scale: Text.Scale, isEnabled: Bool = true) -> Text {
    self
  }

  nonisolated public func baselineOffset(_ baselineOffset: CGFloat) -> Text {
    self
  }

  nonisolated public func kerning(_ spacing: CGFloat) -> Text {
    var text = self
    text.textTracking = Double(spacing)
    for index in text.runs.indices { text.runs[index].tracking = Double(spacing) }
    return text
  }

  nonisolated public func font(_ font: Font?) -> Text {
    var text = self
    text.textFont = font
    return text
  }
  nonisolated public func fontWeight(_ weight: Font.Weight?) -> Text {
    font((textFont ?? .body).weight(weight ?? .regular))
  }
  nonisolated public func foregroundColor(_ color: Color) -> Text {
    var text = self
    text.textColor = color
    return text
  }
  nonisolated public func foregroundColor(_ color: Color?) -> Text {
    var text = self
    text.textColor = color
    return text
  }
  nonisolated public static func + (lhs: Text, rhs: Text) -> Text {
    var text = Text(lhs.content + rhs.content)
    text.runs =
      (lhs.runs.isEmpty
        ? [
          Run(
            text: lhs.content, font: lhs.textFont, color: lhs.textColor,
            tracking: lhs.textTracking, isBold: lhs.textBold, isItalic: lhs.textItalic)
        ] : lhs.runs)
      + (rhs.runs.isEmpty
        ? [
          Run(
            text: rhs.content, font: rhs.textFont, color: rhs.textColor,
            tracking: rhs.textTracking, isBold: rhs.textBold, isItalic: rhs.textItalic)
        ] : rhs.runs)
    return text
  }

  nonisolated public func _resolveText(in environment: EnvironmentValues) -> String {
    if !runs.isEmpty {
      return runs.map(\.text).joined()
    }
    return resolvedContent(in: environment)
  }

  nonisolated func resolvedContent(in environment: EnvironmentValues) -> String {
    guard let localizedKey else { return content }
    let explicit = environment.explicitLocale
    return XCStringsCatalog.shared.resolveText(
      localizedKey,
      tableName: localizedTableName,
      locale: explicit ?? environment.locale,
      forceLocale: explicit != nil,
      previousFallback: missingTranslation ? content : nil
    ).content
  }

  public struct Layout: RandomAccessCollection, Sendable {
    public struct RunSlice: Sendable {
      public let text: String
      public let characterIndices: Range<Int>
      public let typographicBounds: CGRect

      public init(text: String = "", characterIndices: Range<Int> = 0..<0, typographicBounds: CGRect = .zero) {
        self.text = text
        self.characterIndices = characterIndices
        self.typographicBounds = typographicBounds
      }
    }

    public struct Run: RandomAccessCollection, Sendable {
      public let slices: [RunSlice]
      public init(slices: [RunSlice] = []) { self.slices = slices }
      public var startIndex: Int { slices.startIndex }
      public var endIndex: Int { slices.endIndex }
      public subscript(index: Int) -> RunSlice { slices[index] }
    }

    public struct Line: RandomAccessCollection, Sendable {
      public let runs: [Run]
      public let typographicBounds: CGRect
      public init(runs: [Run] = [], typographicBounds: CGRect = .zero) {
        self.runs = runs
        self.typographicBounds = typographicBounds
      }
      public var startIndex: Int { runs.startIndex }
      public var endIndex: Int { runs.endIndex }
      public subscript(index: Int) -> Run { runs[index] }
    }

    public let lines: [Line]
    public init(lines: [Line] = []) { self.lines = lines }
    public var startIndex: Int { lines.startIndex }
    public var endIndex: Int { lines.endIndex }
    public subscript(index: Int) -> Line { lines[index] }
  }
}

public protocol TextRenderer: Animatable {
  func draw(layout: Text.Layout, in ctx: inout GraphicsContext)
  func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> CGSize
}

public struct TextProxy: Sendable {
  public init() {}
  public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
  }
}

extension TextRenderer {
  public func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> CGSize {
    text.sizeThatFits(proposal)
  }
}

extension View {
  public func textRenderer<T: TextRenderer>(_ renderer: T) -> some View {
    self
  }
}
