/// Reusable Dock icon visibility policy for desktop applications.
///
/// The Dock icon is shown whenever at least one managed window is visible
/// **or** the system tray icon is hidden (`hasVisibleWindow || !isTrayVisible`).
/// When all windows are hidden and the tray icon is visible, the Dock icon can
/// be hidden so the app runs purely as a menu-bar / tray utility.
///
/// On NativeAPI-backed targets (`CrossSwiftUI`), use the convenience
/// initializer backed by `NativeAPI.Application.shared.setDockIconVisible(_:)`.
@MainActor
public final class DockIconPolicy {
  /// Whether at least one managed application window is currently visible.
  public private(set) var hasVisibleWindow: Bool

  /// Whether the application's system tray / menu-bar icon is currently visible.
  public private(set) var isTrayVisible: Bool

  /// The last visibility value successfully applied to the platform backend,
  /// or `nil` if no visibility update has been applied yet.
  public private(set) var lastAppliedVisibility: Bool?

  private let applyVisibility: @MainActor (Bool) -> Bool

  /// Computes whether the Dock icon should be visible for the given state.
  ///
  /// Returns `true` when `hasVisibleWindow` is `true` or `isTrayVisible` is `false`.
  public static func shouldShowDockIcon(
    hasVisibleWindow: Bool,
    isTrayVisible: Bool
  ) -> Bool {
    hasVisibleWindow || !isTrayVisible
  }

  /// Whether the Dock icon should currently be visible according to the policy.
  public var shouldShowDockIcon: Bool {
    Self.shouldShowDockIcon(
      hasVisibleWindow: hasVisibleWindow,
      isTrayVisible: isTrayVisible
    )
  }

  /// Creates a Dock icon visibility policy with a custom platform applier.
  ///
  /// - Parameters:
  ///   - hasVisibleWindow: Initial window visibility state.
  ///   - isTrayVisible: Initial tray icon visibility state.
  ///   - applyInitial: When `true`, immediately applies the computed visibility.
  ///   - applyVisibility: Closure that applies the desired visibility to the
  ///     platform and returns `true` on success.
  public init(
    hasVisibleWindow: Bool = false,
    isTrayVisible: Bool = false,
    applyInitial: Bool = false,
    applyVisibility: @escaping @MainActor (Bool) -> Bool
  ) {
    self.hasVisibleWindow = hasVisibleWindow
    self.isTrayVisible = isTrayVisible
    self.applyVisibility = applyVisibility
    if applyInitial {
      _ = apply(force: true)
    }
  }

  /// Updates tracked window/tray visibility and applies the resulting Dock icon
  /// policy if the desired visibility changed (or when `force` is `true`).
  @discardableResult
  public func update(
    hasVisibleWindow: Bool? = nil,
    isTrayVisible: Bool? = nil,
    force: Bool = false
  ) -> Bool {
    if let hasVisibleWindow {
      self.hasVisibleWindow = hasVisibleWindow
    }
    if let isTrayVisible {
      self.isTrayVisible = isTrayVisible
    }
    return apply(force: force)
  }

  /// Updates whether at least one managed window is visible and reconciles Dock visibility.
  @discardableResult
  public func setWindowVisible(_ visible: Bool, force: Bool = false) -> Bool {
    update(hasVisibleWindow: visible, force: force)
  }

  /// Updates whether the tray icon is visible and reconciles Dock visibility.
  @discardableResult
  public func setTrayVisible(_ visible: Bool, force: Bool = false) -> Bool {
    update(isTrayVisible: visible, force: force)
  }

  /// Applies the currently computed `shouldShowDockIcon` value to the backend.
  ///
  /// Skips redundant backend calls when `lastAppliedVisibility` already matches
  /// `shouldShowDockIcon` unless `force` is `true`.
  @discardableResult
  public func apply(force: Bool = false) -> Bool {
    let desired = shouldShowDockIcon
    if !force, lastAppliedVisibility == desired {
      return true
    }
    let applied = applyVisibility(desired)
    if applied {
      lastAppliedVisibility = desired
    }
    return applied
  }
}
