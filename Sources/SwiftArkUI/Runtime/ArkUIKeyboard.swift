import CrossUICore

/// Snapshot of the HarmonyOS soft keyboard / IME geometry in virtual pixels (`vp`).
public struct ArkUIKeyboardEvent: Equatable, Hashable, Sendable {
  public let isVisible: Bool
  public let heightVp: Double
  public let viewportWidthVp: Double
  public let viewportHeightVp: Double

  public init(
    isVisible: Bool,
    heightVp: Double,
    viewportWidthVp: Double = 0,
    viewportHeightVp: Double = 0
  ) {
    self.isVisible = isVisible
    self.heightVp = heightVp
    self.viewportWidthVp = viewportWidthVp
    self.viewportHeightVp = viewportHeightVp
  }
}

/// Pure-Swift soft keyboard / IME controller for `SwiftArkUI` HarmonyOS sessions.
/// Bridges programmatic keyboard dismissal to ArkUI's focus controller / `inputMethod`
/// and fans out `window.on('keyboardHeightChange')` updates.
public final class ArkUIKeyboardController: @unchecked Sendable {
  public static let shared = ArkUIKeyboardController()

  private let lock = CoreLock()
  private var _isVisible: Bool = false
  private var _heightVp: Double = 0
  private var _viewportWidthVp: Double = 0
  private var _viewportHeightVp: Double = 0
  private var _dismissRequestCount: Int = 0
  private var dismissHandler: (@Sendable () -> Void)?
  private var nextObserverId: UInt64 = 1
  private var observers: [UInt64: @Sendable (ArkUIKeyboardEvent) -> Void] = [:]

  private init() {}

  public var isVisible: Bool { lock.withLock { _isVisible } }
  public var heightVp: Double { lock.withLock { _heightVp } }
  public var dismissRequestCount: Int { lock.withLock { _dismissRequestCount } }

  /// Registers the active HarmonyOS host callback that clears focus and hides the soft keyboard.
  public func setDismissHandler(_ handler: (@Sendable () -> Void)?) {
    lock.withLock {
      dismissHandler = handler
    }
  }

  /// Requests the HarmonyOS host to clear input focus and dismiss the soft keyboard.
  public func dismissKeyboard() {
    let handler: (@Sendable () -> Void)? = lock.withLock {
      _dismissRequestCount &+= 1
      return dismissHandler
    }
    handler?()
  }

  /// Subscribes to HarmonyOS `keyboardHeightChange` transitions. Returns a token for `removeObserver`.
  @discardableResult
  public func addObserver(
    _ observer: @escaping @Sendable (ArkUIKeyboardEvent) -> Void
  ) -> UInt64 {
    lock.withLock {
      let id = nextObserverId
      nextObserverId &+= 1
      observers[id] = observer
      return id
    }
  }

  public func removeObserver(_ token: UInt64) {
    _ = lock.withLock {
      observers.removeValue(forKey: token)
    }
  }

  /// Reports an updated IME height in `vp` from HarmonyOS `window.on('keyboardHeightChange')`.
  /// Returns `true` when visibility or height changed.
  @discardableResult
  public func reportKeyboardHeight(
    _ heightVp: Double,
    viewportWidthVp: Double = 0,
    viewportHeightVp: Double = 0
  ) -> Bool {
    let normalizedHeight = heightVp.isFinite ? max(0, heightVp) : 0
    let normalizedWidth = viewportWidthVp.isFinite ? max(0, viewportWidthVp) : 0
    let normalizedViewportHeight = viewportHeightVp.isFinite ? max(0, viewportHeightVp) : 0
    let visible = normalizedHeight > 0.5

    let payload: (ArkUIKeyboardEvent, [@Sendable (ArkUIKeyboardEvent) -> Void])? = lock.withLock {
      if _isVisible == visible
        && _heightVp == normalizedHeight
        && _viewportWidthVp == normalizedWidth
        && _viewportHeightVp == normalizedViewportHeight
      {
        return nil
      }
      _isVisible = visible
      _heightVp = normalizedHeight
      _viewportWidthVp = normalizedWidth
      _viewportHeightVp = normalizedViewportHeight
      let event = ArkUIKeyboardEvent(
        isVisible: visible,
        heightVp: normalizedHeight,
        viewportWidthVp: normalizedWidth,
        viewportHeightVp: normalizedViewportHeight
      )
      return (event, Array(observers.values))
    }

    guard let (event, callbacks) = payload else { return false }
    for callback in callbacks {
      callback(event)
    }
    return true
  }

  /// Resets state for deterministic unit tests.
  public func reset() {
    lock.withLock {
      _isVisible = false
      _heightVp = 0
      _viewportWidthVp = 0
      _viewportHeightVp = 0
      _dismissRequestCount = 0
      dismissHandler = nil
      observers.removeAll()
    }
  }
}
