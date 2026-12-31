// MARK: - ScrollDismissesKeyboardMode

/// The ways that scrollable content can interact with the software keyboard.
public struct ScrollDismissesKeyboardMode: Equatable, Hashable, Sendable {
  enum Kind: String, Equatable, Hashable, Sendable {
    case automatic
    case immediately
    case interactively
    case never
  }

  let kind: Kind

  public static let automatic = ScrollDismissesKeyboardMode(kind: .automatic)
  public static let immediately = ScrollDismissesKeyboardMode(kind: .immediately)
  public static let interactively = ScrollDismissesKeyboardMode(kind: .interactively)
  public static let never = ScrollDismissesKeyboardMode(kind: .never)

  package var wireName: String { kind.rawValue }
}

private enum _ScrollDismissesKeyboardModeKey: EnvironmentKey {
  static let defaultValue: ScrollDismissesKeyboardMode = .automatic
}

extension EnvironmentValues {
  public var scrollDismissesKeyboardMode: ScrollDismissesKeyboardMode {
    get { self[_ScrollDismissesKeyboardModeKey.self] }
    set { self[_ScrollDismissesKeyboardModeKey.self] = newValue }
  }
}

extension View {
  /// Configures the behavior in which scrollable content interacts with the software keyboard.
  public func scrollDismissesKeyboard(_ mode: ScrollDismissesKeyboardMode) -> some View {
    environment(\.scrollDismissesKeyboardMode, mode)
  }
}

// MARK: - ScrollEdgeEffectStyle

/// The edge effect style applied to the edges of a scrollable view.
public struct ScrollEdgeEffectStyle: Equatable, Hashable, Sendable {
  enum Kind: String, Equatable, Hashable, Sendable {
    case automatic
    case soft
    case hard
  }

  let kind: Kind

  public static let automatic = ScrollEdgeEffectStyle(kind: .automatic)
  public static let soft = ScrollEdgeEffectStyle(kind: .soft)
  public static let hard = ScrollEdgeEffectStyle(kind: .hard)
}

package struct ScrollEdgeEffectConfiguration: Equatable, Hashable, Sendable {
  package var styles: [Edge: ScrollEdgeEffectStyle] = [:]
  package var hiddenEdges: Edge.Set = []

  package mutating func setStyle(_ style: ScrollEdgeEffectStyle?, for edges: Edge.Set) {
    let targets: [(Edge.Set, Edge)] = [
      (.top, .top), (.leading, .leading), (.bottom, .bottom), (.trailing, .trailing),
    ]
    for (flag, edge) in targets where edges.contains(flag) {
      if let style {
        styles[edge] = style
      } else {
        styles.removeValue(forKey: edge)
      }
    }
  }
}

private enum _ScrollEdgeEffectConfigurationKey: EnvironmentKey {
  static let defaultValue = ScrollEdgeEffectConfiguration()
}

extension EnvironmentValues {
  package var scrollEdgeEffectConfiguration: ScrollEdgeEffectConfiguration {
    get { self[_ScrollEdgeEffectConfigurationKey.self] }
    set { self[_ScrollEdgeEffectConfigurationKey.self] = newValue }
  }
}

extension View {
  /// Configures the edge effect style for scroll views along the specified edges.
  public func scrollEdgeEffectStyle(
    _ style: ScrollEdgeEffectStyle?,
    for edges: Edge.Set
  ) -> some View {
    transformEnvironment(\.scrollEdgeEffectConfiguration) { config in
      config.setStyle(style, for: edges)
    }
  }

  /// Hides or shows the scroll edge effect along the specified edges.
  public func scrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
    transformEnvironment(\.scrollEdgeEffectConfiguration) { config in
      if hidden {
        config.hiddenEdges.formUnion(edges)
      } else {
        config.hiddenEdges.subtract(edges)
      }
    }
  }
}

// MARK: - TabBarMinimizeBehavior

/// Controls how a tab bar minimizes in response to scrolling.
public struct TabBarMinimizeBehavior: Equatable, Hashable, Sendable {
  enum Kind: String, Equatable, Hashable, Sendable {
    case automatic
    case never
    case onScrollDown
    case onScrollUp
  }

  let kind: Kind

  public static let automatic = TabBarMinimizeBehavior(kind: .automatic)
  public static let never = TabBarMinimizeBehavior(kind: .never)
  public static let onScrollDown = TabBarMinimizeBehavior(kind: .onScrollDown)
  public static let onScrollUp = TabBarMinimizeBehavior(kind: .onScrollUp)
}

private enum _TabBarMinimizeBehaviorKey: EnvironmentKey {
  static let defaultValue: TabBarMinimizeBehavior = .automatic
}

extension EnvironmentValues {
  public var tabBarMinimizeBehavior: TabBarMinimizeBehavior {
    get { self[_TabBarMinimizeBehaviorKey.self] }
    set { self[_TabBarMinimizeBehaviorKey.self] = newValue }
  }
}

extension View {
  /// Configures the minimization behavior for tab bars inside this view hierarchy.
  public func tabBarMinimizeBehavior(_ behavior: TabBarMinimizeBehavior) -> some View {
    environment(\.tabBarMinimizeBehavior, behavior)
  }
}

// MARK: - List Header Height Environment

private enum _DefaultMinListHeaderHeightKey: EnvironmentKey {
  static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
  /// The default minimum height of a header in a list.
  public var defaultMinListHeaderHeight: CGFloat? {
    get { self[_DefaultMinListHeaderHeightKey.self] }
    set { self[_DefaultMinListHeaderHeightKey.self] = newValue }
  }
}

extension View {
  @ViewBuilder
  func _applyMinListHeaderHeight(_ height: CGFloat?) -> some View {
    if let height {
      self.frame(minHeight: height, alignment: .leading)
    } else {
      self
    }
  }
}

// MARK: - Soft Keyboard / IME Coordination

/// Shared soft-keyboard / IME bridge connecting `@FocusState = false`,
/// `UIResponder.resignFirstResponder`, Android `WindowInsetsControllerCompat`,
/// and HarmonyOS `keyboardHeightChange` with standard `UIKeyboard*` notifications.
@MainActor
public final class CrossSoftKeyboard {
  public static let shared = CrossSoftKeyboard()

  nonisolated public static let willShowNotification = Notification.Name("UIKeyboardWillShowNotification")
  nonisolated public static let didShowNotification = Notification.Name("UIKeyboardDidShowNotification")
  nonisolated public static let willHideNotification = Notification.Name("UIKeyboardWillHideNotification")
  nonisolated public static let didHideNotification = Notification.Name("UIKeyboardDidHideNotification")
  nonisolated public static let willChangeFrameNotification = Notification.Name("UIKeyboardWillChangeFrameNotification")
  nonisolated public static let didChangeFrameNotification = Notification.Name("UIKeyboardDidChangeFrameNotification")

  nonisolated public static let frameBeginUserInfoKey = "UIKeyboardFrameBeginUserInfoKey"
  nonisolated public static let frameEndUserInfoKey = "UIKeyboardFrameEndUserInfoKey"
  nonisolated public static let animationDurationUserInfoKey = "UIKeyboardAnimationDurationUserInfoKey"
  nonisolated public static let animationCurveUserInfoKey = "UIKeyboardAnimationCurveUserInfoKey"

  public private(set) var isVisible: Bool = false
  public private(set) var currentFrame: CGRect = .zero
  public private(set) var resignRequestCount: Int = 0

  private var dismissHandler: (@MainActor () -> Void)?
  private weak var activeRenderer: Renderer?

  private init() {}

  /// Registers the active platform host callback that hides the OS soft keyboard / IME.
  public func registerDismissHandler(_ handler: (@MainActor () -> Void)?) {
    dismissHandler = handler
  }

  /// Associates the active SwiftUI renderer so programmatic keyboard dismissal
  /// also clears focused editor state and `@FocusState` bindings.
  package func registerRenderer(_ renderer: Renderer) {
    activeRenderer = renderer
  }

  package func unregisterRenderer(_ renderer: Renderer) {
    if activeRenderer === renderer {
      activeRenderer = nil
    }
  }

  /// Requests soft-keyboard dismissal and clears any active SwiftUI editor focus.
  public func dismiss() {
    resignRequestCount &+= 1
    activeRenderer?.clearFocus(notifyKeyboardHost: false)
    dismissHandler?()
  }

  /// Requests the platform host to hide the soft keyboard without re-entering renderer focus clearing.
  package func requestHostDismiss() {
    resignRequestCount &+= 1
    dismissHandler?()
  }

  /// Reports an updated IME height in logical points (dp on Android, vp on HarmonyOS)
  /// and dispatches `UIKeyboardWillShowNotification` / `UIKeyboardWillHideNotification`
  /// and frame-change notifications with `CGRect` begin/end frames.
  public func updateKeyboardHeight(
    _ height: Double,
    viewportWidth: Double = 0,
    viewportHeight: Double = 0,
    animationDuration: Double = 0.25
  ) {
    let clampedHeight = height.isFinite ? max(0, height) : 0
    let clampedWidth = viewportWidth.isFinite ? max(0, viewportWidth) : 0
    let clampedViewportHeight = viewportHeight.isFinite ? max(0, viewportHeight) : 0
    let visible = clampedHeight > 0.5
    let endFrame: CGRect
    if visible {
      endFrame = CGRect(
        x: 0,
        y: max(0, clampedViewportHeight - clampedHeight),
        width: clampedWidth,
        height: clampedHeight
      )
    } else {
      endFrame = CGRect(
        x: 0,
        y: clampedViewportHeight,
        width: clampedWidth,
        height: 0
      )
    }
    updateKeyboardFrame(endFrame, isVisible: visible, animationDuration: animationDuration)
  }

  /// Reports an explicit keyboard frame transition and posts UIKit-compatible notifications.
  public func updateKeyboardFrame(
    _ endFrame: CGRect,
    isVisible nextVisible: Bool,
    animationDuration: Double = 0.25
  ) {
    let beginFrame = currentFrame
    let wasVisible = isVisible
    if wasVisible == nextVisible && beginFrame == endFrame {
      return
    }
    currentFrame = endFrame
    isVisible = nextVisible

    let duration = animationDuration.isFinite ? max(0, animationDuration) : 0.25
    #if CROSS_SWIFTUI_ZERO_FOUNDATION || (!os(WASI) && !CROSS_SWIFTUI_ESSENTIALS)
      let userInfo: [AnyHashable: Any] = [
        Self.frameBeginUserInfoKey: beginFrame,
        Self.frameEndUserInfoKey: endFrame,
        Self.animationDurationUserInfoKey: duration,
        Self.animationCurveUserInfoKey: 7,
      ]

      let center = NotificationCenter.default
      if !wasVisible && nextVisible {
        center.post(name: Self.willShowNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.willChangeFrameNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.didShowNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.didChangeFrameNotification, object: nil, userInfo: userInfo)
      } else if wasVisible && !nextVisible {
        center.post(name: Self.willHideNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.willChangeFrameNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.didHideNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.didChangeFrameNotification, object: nil, userInfo: userInfo)
      } else if wasVisible && nextVisible {
        center.post(name: Self.willShowNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.willChangeFrameNotification, object: nil, userInfo: userInfo)
        center.post(name: Self.didChangeFrameNotification, object: nil, userInfo: userInfo)
      }
    #else
      _ = duration
    #endif
  }

  /// Resets state for deterministic unit tests.
  public func reset() {
    isVisible = false
    currentFrame = .zero
    resignRequestCount = 0
    dismissHandler = nil
    activeRenderer = nil
  }
}
