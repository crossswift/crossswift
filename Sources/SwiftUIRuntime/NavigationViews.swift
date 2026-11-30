import Foundation

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

// MARK: - NavigationPath & navigationDestination

/// Deferred JSON payload for custom `Codable & Hashable` `NavigationPath` elements
/// restored across hot-reload boundaries before `.navigationDestination(for:)` runs.
struct _DeferredCodableNavigationPayload: Hashable {
  let typeName: String
  let payload: String
  let label: String
}

/// Type-erased list of Hashable navigation values used with `NavigationStack(path:)`.
public struct NavigationPath: Equatable {
  struct Box: Equatable {
    let typeID: ObjectIdentifier
    let value: AnyHashable
    let raw: Any
    let label: String

    init<V: Hashable>(_ value: V) {
      self.typeID = ObjectIdentifier(V.self)
      self.value = AnyHashable(value)
      self.raw = value
      self.label = String(describing: value)
    }

    init(deferred: _DeferredCodableNavigationPayload) {
      self.typeID = ObjectIdentifier(_DeferredCodableNavigationPayload.self)
      self.value = AnyHashable(deferred)
      self.raw = deferred
      self.label = deferred.label
    }

    static func == (lhs: Box, rhs: Box) -> Bool {
      lhs.typeID == rhs.typeID && lhs.value == rhs.value
    }
  }

  var boxes: [Box] = []

  public init() {}

  public init<S: Sequence>(_ elements: S) where S.Element: Hashable {
    self.boxes = elements.map { Box($0) }
  }

  public var count: Int { boxes.count }
  public var isEmpty: Bool { boxes.isEmpty }

  public mutating func append<V: Hashable>(_ value: V) {
    boxes.append(Box(value))
  }

  public mutating func removeLast(_ k: Int = 1) {
    guard k > 0 else { return }
    let n = min(k, boxes.count)
    boxes.removeLast(n)
  }
}

final class _NavigationDestinationRegistry {
  var factories: [ObjectIdentifier: (Any) -> AnyView] = [:]
  var deferredFactories: [String: (String) -> AnyView?] = [:]
  var needsResolution = false

  func markNeedsResolution() {
    needsResolution = true
  }

  func register<D: Hashable>(_ type: D.Type, builder: @escaping (D) -> AnyView) {
    let typeID = ObjectIdentifier(type)
    let isNew = factories[typeID] == nil
    factories[typeID] = { raw in
      guard let value = raw as? D else { return AnyView(EmptyView()) }
      return builder(value)
    }
    if let decodableType = D.self as? any Decodable.Type {
      let typeName = HotReloadCodec.normalizeTypeName(String(reflecting: D.self))
      deferredFactories[typeName] = { payload in
        guard let decoded = HotReloadCodec.decodeCodable(decodableType, from: payload) as? D else {
          return nil
        }
        return builder(decoded)
      }
    }
    if isNew && needsResolution {
      needsResolution = false
      LifecycleRegistry.shared.enqueue {
        StateRegistry.shared.notifyChange()
      }
    }
  }

  func resolve(typeID: ObjectIdentifier, value: Any) -> AnyView? {
    factories[typeID]?(value)
  }

  func resolveDeferred(typeName: String, payload: String) -> AnyView? {
    deferredFactories[typeName]?(payload)
  }
}

private enum _NavigationDestinationRegistryKey: EnvironmentKey {
  static let defaultValue: _NavigationDestinationRegistry? = nil
}

extension EnvironmentValues {
  var _navigationDestinations: _NavigationDestinationRegistry? {
    get { self[_NavigationDestinationRegistryKey.self] }
    set { self[_NavigationDestinationRegistryKey.self] = newValue }
  }
}

private struct _NavigationDestinationModifier<Content: View, D: Hashable, Destination: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let dataType: D.Type
  let destination: (D) -> Destination
  var body: Never { fatalError("_NavigationDestinationModifier is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    EnvironmentValues.current._navigationDestinations?.register(dataType) { value in
      AnyView(destination(value))
    }
    return _render(content, path: path)
  }
}

private struct _NavigationPresentedDestinationModifier<Content: View, Destination: View>: View {
  let content: Content
  let isPresented: Binding<Bool>
  let destination: () -> Destination
  @Environment(\._navigationActions) private var navActions
  @State private var didPush = false

  var body: some View {
    content
      .onChange(of: isPresented.wrappedValue) { _, newValue in
        if newValue && !didPush {
          didPush = true
          navActions.push?("", AnyView(destination()))
        } else if !newValue && didPush {
          didPush = false
          navActions.pop?()
        }
      }
  }
}

extension View {
  public func navigationDestination<D: Hashable, C: View>(
    for data: D.Type,
    @ViewBuilder destination: @escaping (D) -> C
  ) -> some View {
    _NavigationDestinationModifier(content: self, dataType: data, destination: destination)
  }

  public func navigationDestination<V: View>(
    isPresented: Binding<Bool>,
    @ViewBuilder destination: @escaping () -> V
  ) -> some View {
    _NavigationPresentedDestinationModifier(
      content: self, isPresented: isPresented, destination: destination
    )
  }

  public func navigationDestination<D: Hashable, C: View>(
    item: Binding<D?>,
    @ViewBuilder destination: @escaping (D) -> C
  ) -> some View {
    let presented = Binding<Bool>(
      get: { item.wrappedValue != nil },
      set: { if !$0 { item.wrappedValue = nil } }
    )
    return _NavigationPresentedDestinationModifier(
      content: self,
      isPresented: presented,
      destination: {
        Group {
          if let val = item.wrappedValue {
            destination(val)
          }
        }
      }
    )
  }
}

// MARK: - NavigationSplitView, NavigationStack & NavigationLink

public struct NavigationSplitViewVisibility: Equatable, Sendable {
  public static let automatic = NavigationSplitViewVisibility()
  public static let all = NavigationSplitViewVisibility()
  public static let doubleColumn = NavigationSplitViewVisibility()
  public static let detailOnly = NavigationSplitViewVisibility()
}

public struct NavigationSplitViewStyle: Sendable {
  public static let automatic = NavigationSplitViewStyle()
  public static let balanced = NavigationSplitViewStyle()
  public static let prominentDetail = NavigationSplitViewStyle()
}

struct SidebarColumnWidthPreferenceKey: PreferenceKey {
  static var defaultValue: CGFloat? { nil }
  static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
    value = value ?? nextValue()
  }
}

struct _ToolbarContentBox {
  let view: AnyView
}

private enum _NavigationTitleOverrideKey: EnvironmentKey {
  static let defaultValue: String? = nil
}

private enum _NavigationToolbarContentKey: EnvironmentKey {
  static let defaultValue: _ToolbarContentBox? = nil
}

extension EnvironmentValues {
  var _navigationTitleOverride: String? {
    get { self[_NavigationTitleOverrideKey.self] }
    set { self[_NavigationTitleOverrideKey.self] = newValue }
  }

  var _navigationToolbarContent: _ToolbarContentBox? {
    get { self[_NavigationToolbarContentKey.self] }
    set { self[_NavigationToolbarContentKey.self] = newValue }
  }
}

public struct NavigationSplitView<Sidebar: View, Content: View, Detail: View>: View {
  let sidebar: Sidebar
  let content: Content
  let detail: Detail
  @State private var sidebarWidth: CGFloat = 232
  @State private var detailPrefTitle: String? = nil
  @Environment(\._navigationTitleOverride) private var envTitle
  @Environment(\._navigationToolbarContent) private var envToolbar

  public init(
    columnVisibility: Binding<NavigationSplitViewVisibility> = .constant(.all),
    @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder detail: () -> Detail
  ) where Content == EmptyView {
    self.sidebar = sidebar()
    self.content = EmptyView()
    self.detail = detail()
  }

  public init(
    columnVisibility: Binding<NavigationSplitViewVisibility> = .constant(.all),
    @ViewBuilder sidebar: () -> Sidebar,
    @ViewBuilder content: () -> Content,
    @ViewBuilder detail: () -> Detail
  ) {
    self.sidebar = sidebar()
    self.content = content()
    self.detail = detail()
  }

  public var body: some View {
    let activeTitle = (detailPrefTitle?.isEmpty == false ? detailPrefTitle : nil) ?? envTitle
    let hasHeaderBar = envToolbar != nil || (activeTitle != nil && !(activeTitle ?? "").isEmpty)
    return HStack(spacing: 0) {
      sidebar
        .environment(\._navigationToolbarContent, nil)
        .environment(\._navigationTitleOverride, nil)
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Color { s in s == .dark ? (0.13, 0.13, 0.145, 1.0) : (0.945, 0.945, 0.96, 1.0) })
        .onPreferenceChange(SidebarColumnWidthPreferenceKey.self) { w in
          if let w, w > 0 { sidebarWidth = w }
        }
      Divider()
      if Content.self != EmptyView.self {
        content
          .environment(\._navigationToolbarContent, nil)
          .environment(\._navigationTitleOverride, nil)
          .frame(maxHeight: .infinity)
          .background(Color { s in s == .dark ? (0.105, 0.105, 0.12, 1.0) : (0.965, 0.965, 0.973, 1.0) })
        Divider()
      }
      VStack(spacing: 0) {
        if hasHeaderBar {
          HStack(spacing: 10) {
            if let toolbar = envToolbar {
              toolbar.view
            }
            if let title = activeTitle, !title.isEmpty {
              Text(verbatim: title)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
            }
            Spacer()
          }
          .padding(.horizontal, 16)
          .frame(height: 44)
          .background(Color { s in s == .dark ? (0.12, 0.12, 0.135, 1.0) : (0.975, 0.975, 0.982, 1.0) })
          Divider()
        }
        detail
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
            if let title, !title.isEmpty { detailPrefTitle = title }
          }
      }
      .environment(\._navigationToolbarContent, nil)
      .environment(\._navigationTitleOverride, nil)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color { s in s == .dark ? (0.105, 0.105, 0.12, 1.0) : (0.965, 0.965, 0.973, 1.0) })
    }
  }
}

private struct _NavigationEntry: Identifiable {
  let id: Int
  let title: String
  let view: AnyView
}

struct _NavigationActions: Sendable {
  let push: (@MainActor @Sendable (String, AnyView) -> Void)?
  let pushValue: (@MainActor @Sendable (ObjectIdentifier, AnyHashable, Any, String) -> Void)?
  let pop: (@MainActor @Sendable () -> Void)?
  let popToRoot: (@MainActor @Sendable () -> Void)?
}

private enum _NavigationActionsKey: EnvironmentKey {
  static let defaultValue = _NavigationActions(push: nil, pushValue: nil, pop: nil, popToRoot: nil)
}

extension EnvironmentValues {
  var _navigationActions: _NavigationActions {
    get { self[_NavigationActionsKey.self] }
    set { self[_NavigationActionsKey.self] = newValue }
  }
}

struct _NavigationTitlePreferenceKey: PreferenceKey {
  static let defaultValue: String? = nil
  static func reduce(value: inout String?, nextValue: () -> String?) {
    if let next = nextValue() { value = next }
  }
}

public struct NavigationStack<Data, Root: View>: View {
  let root: Root
  private let pathBinding: Binding<NavigationPath>?
  private let arrayPathPush: ((Any) -> Void)?
  private let arrayPathPop: (() -> Void)?
  private let arrayPathCount: (() -> Int)?
  private let arrayPathLast: (() -> NavigationPath.Box?)?
  @State private var entries: [_NavigationEntry] = []
  @State private var nextID: Int = 1
  @State private var rootTitle: String = ""
  @State private var detailTitle: String = ""
  @State private var destinationRegistry = _NavigationDestinationRegistry()

  public init(@ViewBuilder root: () -> Root) where Data == Never {
    self.root = root()
    self.pathBinding = nil
    self.arrayPathPush = nil
    self.arrayPathPop = nil
    self.arrayPathCount = nil
    self.arrayPathLast = nil
  }

  public init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) where Data == NavigationPath {
    self.root = root()
    self.pathBinding = path
    self.arrayPathPush = nil
    self.arrayPathPop = nil
    self.arrayPathCount = nil
    self.arrayPathLast = nil
  }

  public init<Element: Hashable>(
    path: Binding<[Element]>,
    @ViewBuilder root: () -> Root
  ) where Data == [Element] {
    self.root = root()
    self.pathBinding = nil
    self.arrayPathPush = { raw in
      if let typed = raw as? Element {
        path.wrappedValue.append(typed)
      }
    }
    self.arrayPathPop = {
      if !path.wrappedValue.isEmpty {
        path.wrappedValue.removeLast()
      }
    }
    self.arrayPathCount = { path.wrappedValue.count }
    self.arrayPathLast = { path.wrappedValue.last.map { NavigationPath.Box($0) } }
  }

  @_disfavoredOverload
  public init(path: Binding<Data>, @ViewBuilder root: () -> Root) {
    self.root = root()
    self.pathBinding = nil
    self.arrayPathPush = nil
    self.arrayPathPop = nil
    self.arrayPathCount = nil
    self.arrayPathLast = nil
  }

  public var body: some View {
    let registry = destinationRegistry
    let actions = _NavigationActions(
      push: { title, dest in
        let id = nextID
        nextID += 1
        detailTitle = title
        entries.append(_NavigationEntry(id: id, title: title, view: dest))
      },
      pushValue: { typeID, hashable, raw, label in
        if let pathBinding {
          pathBinding.wrappedValue.boxes.append(NavigationPath.Box(hashable))
          // Preserve concrete payload for typed destination resolution.
          let idx = pathBinding.wrappedValue.boxes.count - 1
          pathBinding.wrappedValue.boxes[idx] = NavigationPath.Box(
            _RawBoxPayload(typeID: typeID, hashable: hashable, raw: raw, label: label)
          )
        } else if let arrayPathPush {
          arrayPathPush(raw)
        } else if let view = registry.resolve(typeID: typeID, value: raw) {
          let id = nextID
          nextID += 1
          detailTitle = label
          entries.append(_NavigationEntry(id: id, title: label, view: view))
        }
      },
      pop: {
        if let pathBinding, !pathBinding.wrappedValue.isEmpty {
          pathBinding.wrappedValue.removeLast()
          detailTitle = ""
        } else if let arrayPathPop, (arrayPathCount?() ?? 0) > 0 {
          arrayPathPop()
          detailTitle = ""
        } else if !entries.isEmpty {
          entries.removeLast()
          detailTitle = entries.last?.title ?? ""
        }
      },
      popToRoot: {
        if let pathBinding {
          pathBinding.wrappedValue.removeLast(pathBinding.wrappedValue.count)
        } else if let arrayPathPop, let count = arrayPathCount?(), count > 0 {
          for _ in 0..<count { arrayPathPop() }
        }
        entries.removeAll()
        detailTitle = ""
      }
    )

    let externalDepth: Int = {
      if let pathBinding { return pathBinding.wrappedValue.count }
      if let arrayPathCount { return arrayPathCount() }
      return 0
    }()
    let totalDepth = externalDepth > 0 ? externalDepth : entries.count
    let topExternalBox: NavigationPath.Box? = {
      if let pathBinding { return pathBinding.wrappedValue.boxes.last }
      if let arrayPathLast { return arrayPathLast() }
      return nil
    }()
    let topExternalView: AnyView? = topExternalBox.flatMap { box in
      let resolved: AnyView?
      if let deferred = box.raw as? _DeferredCodableNavigationPayload {
        resolved = registry.resolveDeferred(typeName: deferred.typeName, payload: deferred.payload)
      } else if let payload = box.raw as? _RawBoxPayload {
        resolved = registry.resolve(typeID: payload.typeID, value: payload.raw)
      } else {
        resolved = registry.resolve(typeID: box.typeID, value: box.raw)
      }
      if resolved == nil {
        registry.markNeedsResolution()
      }
      return resolved
    }

    let activeTitle = totalDepth == 0
      ? rootTitle
      : (detailTitle.isEmpty ? (entries.last?.title ?? topExternalBox?.label ?? "") : detailTitle)
    let backTitle = totalDepth <= 1
      ? (rootTitle.isEmpty ? "Back" : rootTitle)
      : (entries.count >= 2 ? entries[entries.count - 2].title : "Back")

    let pageKey: String = {
      if let box = topExternalBox {
        return "path-\(totalDepth)-\(box.label)"
      }
      return entries.last.map { String($0.id) } ?? "0"
    }()

    SemanticControlWrapper(
      semantic: SemanticControl(
        kind: "navStack",
        intValue: totalDepth,
        subtitle: pageKey,
        canGoBack: totalDepth > 0
      ),
      content: VStack(spacing: 0) {
        if !activeTitle.isEmpty || totalDepth > 0 {
          SemanticControlWrapper(
            semantic: SemanticControl(
              kind: "navBar",
              title: activeTitle,
              subtitle: backTitle,
              canGoBack: totalDepth > 0
            ),
            content: HStack(spacing: 8) {
              if totalDepth > 0 {
                Button {
                  actions.pop?()
                } label: {
                  HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text(verbatim: backTitle)
                  }
                  .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
              }
              Spacer()
              Text(verbatim: activeTitle)
                .font(.headline)
              Spacer()
              if totalDepth > 0 {
                Color.clear.frame(width: 44, height: 1)
              }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56)
            .background(Color { s in s == .dark ? (0.11, 0.11, 0.12, 1) : (0.97, 0.97, 0.98, 1) }),
            backAction: { actions.pop?() }
          )
          #if !(os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP))
          Divider()
          #endif
        }

        Group {
          if let topExternalView {
            topExternalView
              .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                if let title, !title.isEmpty { detailTitle = title }
              }
          } else if let top = entries.last {
            top.view
              .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                if let title, !title.isEmpty { detailTitle = title }
              }
          } else {
            root
              .onPreferenceChange(_NavigationTitlePreferenceKey.self) { title in
                if let title, !title.isEmpty { rootTitle = title }
              }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\._navigationActions, actions)
        .environment(\._navigationDestinations, registry)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity),
      backAction: { actions.pop?() }
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct _RawBoxPayload: Hashable {
  let typeID: ObjectIdentifier
  let hashable: AnyHashable
  let raw: Any
  let label: String

  static func == (lhs: _RawBoxPayload, rhs: _RawBoxPayload) -> Bool {
    lhs.typeID == rhs.typeID && lhs.hashable == rhs.hashable
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(typeID)
    hasher.combine(hashable)
  }
}

public struct NavigationLink<Label: View, Destination: View>: View {
  let label: Label
  private let destinationBuilder: (() -> AnyView)?
  let fallbackTitle: String
  private let valuePush: (@MainActor (_NavigationActions) -> Void)?
  @Environment(\._navigationActions) private var navActions

  public init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
    let dest = destination()
    self.destinationBuilder = { AnyView(dest) }
    self.label = label()
    self.fallbackTitle = ""
    self.valuePush = nil
  }
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder destination: () -> Destination)
  where Label == Text {
    let dest = destination()
    self.destinationBuilder = { AnyView(dest) }
    self.label = Text(titleKey)
    self.fallbackTitle = titleKey.resolved()
    self.valuePush = nil
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder destination: () -> Destination)
  where Label == Text {
    let str = String(title)
    let dest = destination()
    self.destinationBuilder = { AnyView(dest) }
    self.label = Text(verbatim: str)
    self.fallbackTitle = str
    self.valuePush = nil
  }

  public init<P: Hashable>(
    value: P?,
    @ViewBuilder label: () -> Label
  ) where Destination == Never {
    self.destinationBuilder = nil
    self.label = label()
    self.fallbackTitle = value.map { String(describing: $0) } ?? ""
    if let value {
      self.valuePush = { actions in
        actions.pushValue?(ObjectIdentifier(P.self), AnyHashable(value), value, String(describing: value))
      }
    } else {
      self.valuePush = nil
    }
  }

  public init<P: Hashable>(
    _ titleKey: LocalizedStringKey,
    value: P?
  ) where Label == Text, Destination == Never {
    self.destinationBuilder = nil
    self.label = Text(titleKey)
    self.fallbackTitle = titleKey.resolved()
    if let value {
      let title = titleKey.resolved()
      self.valuePush = { actions in
        actions.pushValue?(ObjectIdentifier(P.self), AnyHashable(value), value, title)
      }
    } else {
      self.valuePush = nil
    }
  }

  @_disfavoredOverload
  public init<S: StringProtocol, P: Hashable>(
    _ title: S,
    value: P?
  ) where Label == Text, Destination == Never {
    let str = String(title)
    self.destinationBuilder = nil
    self.label = Text(verbatim: str)
    self.fallbackTitle = str
    if let value {
      self.valuePush = { actions in
        actions.pushValue?(ObjectIdentifier(P.self), AnyHashable(value), value, str)
      }
    } else {
      self.valuePush = nil
    }
  }

  public var body: some View {
    if EnvironmentValues.current.inGroupedForm {
      Button {
        if let valuePush {
          valuePush(navActions)
        } else if let destinationBuilder {
          navActions.push?(fallbackTitle, destinationBuilder())
        }
      } label: {
        HStack(spacing: 8) {
          label
          Spacer(minLength: 8)
          Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    } else {
      Button {
        if let valuePush {
          valuePush(navActions)
        } else if let destinationBuilder {
          navActions.push?(fallbackTitle, destinationBuilder())
        }
      } label: {
        label
      }
      .buttonStyle(.bordered)
    }
  }
}

extension View {
  public func navigationSplitViewStyle(_ style: NavigationSplitViewStyle) -> some View { self }

  public func navigationSplitViewColumnWidth(_ width: CGFloat) -> some View {
    preference(key: SidebarColumnWidthPreferenceKey.self, value: width)
  }

  public func navigationSplitViewColumnWidth(
    min: CGFloat? = nil,
    ideal: CGFloat,
    max: CGFloat? = nil
  ) -> some View {
    preference(key: SidebarColumnWidthPreferenceKey.self, value: ideal)
  }

  public func navigationTitle(_ titleKey: LocalizedStringKey) -> some View {
    let resolved = titleKey.resolved()
    return preference(key: _NavigationTitlePreferenceKey.self, value: resolved)
      .environment(\._navigationTitleOverride, resolved)
  }

  @_disfavoredOverload
  public func navigationTitle<S: StringProtocol>(_ title: S) -> some View {
    let resolved = String(title)
    return preference(key: _NavigationTitlePreferenceKey.self, value: resolved)
      .environment(\._navigationTitleOverride, resolved)
  }

  public func navigationTitle(_ title: Text) -> some View {
    preference(key: _NavigationTitlePreferenceKey.self, value: title.content)
      .environment(\._navigationTitleOverride, title.content)
  }

  public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View { self }

  @_disfavoredOverload
  public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View { self }
}
