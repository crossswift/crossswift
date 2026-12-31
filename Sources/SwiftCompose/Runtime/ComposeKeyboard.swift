import CrossUICore

/// Snapshot of the Android soft keyboard / IME geometry in density-independent pixels (`dp`).
public struct ComposeKeyboardEvent: Equatable, Hashable, Sendable {
  public let isVisible: Bool
  public let heightDp: Double
  public let viewportWidthDp: Double
  public let viewportHeightDp: Double

  public init(
    isVisible: Bool,
    heightDp: Double,
    viewportWidthDp: Double = 0,
    viewportHeightDp: Double = 0
  ) {
    self.isVisible = isVisible
    self.heightDp = heightDp
    self.viewportWidthDp = viewportWidthDp
    self.viewportHeightDp = viewportHeightDp
  }
}

/// Pure-Swift soft keyboard / IME controller for `SwiftCompose` Android sessions.
/// Bridges programmatic keyboard dismissal to Android's `WindowInsetsControllerCompat`
/// and fans out IME height changes reported from `WindowInsetsCompat.Type.ime()`.
public final class ComposeKeyboardController: @unchecked Sendable {
  public static let shared = ComposeKeyboardController()

  private let lock = CoreLock()
  private var _isVisible: Bool = false
  private var _heightDp: Double = 0
  private var _viewportWidthDp: Double = 0
  private var _viewportHeightDp: Double = 0
  private var _dismissRequestCount: Int = 0
  private var dismissHandler: (@Sendable () -> Void)?
  private var nextObserverId: UInt64 = 1
  private var observers: [UInt64: @Sendable (ComposeKeyboardEvent) -> Void] = [:]

  private init() {}

  public var isVisible: Bool { lock.withLock { _isVisible } }
  public var heightDp: Double { lock.withLock { _heightDp } }
  public var dismissRequestCount: Int { lock.withLock { _dismissRequestCount } }

  /// Registers the active host callback that hides the Android IME via `WindowInsetsControllerCompat`.
  public func setDismissHandler(_ handler: (@Sendable () -> Void)?) {
    lock.withLock {
      dismissHandler = handler
    }
  }

  /// Requests the Android host to clear input focus and hide the soft keyboard.
  public func dismissKeyboard() {
    let handler: (@Sendable () -> Void)? = lock.withLock {
      _dismissRequestCount &+= 1
      return dismissHandler
    }
    handler?()
  }

  /// Subscribes to soft keyboard visibility / height transitions. Returns a token for `removeObserver`.
  @discardableResult
  public func addObserver(
    _ observer: @escaping @Sendable (ComposeKeyboardEvent) -> Void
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

  /// Reports an updated IME height from Android's `WindowInsetsCompat.Type.ime()`.
  /// Returns `true` when visibility or height changed.
  @discardableResult
  public func reportKeyboardHeight(
    _ heightDp: Double,
    viewportWidthDp: Double = 0,
    viewportHeightDp: Double = 0
  ) -> Bool {
    let normalizedHeight = heightDp.isFinite ? max(0, heightDp) : 0
    let normalizedWidth = viewportWidthDp.isFinite ? max(0, viewportWidthDp) : 0
    let normalizedViewportHeight = viewportHeightDp.isFinite ? max(0, viewportHeightDp) : 0
    let visible = normalizedHeight > 0.5

    let payload: (ComposeKeyboardEvent, [@Sendable (ComposeKeyboardEvent) -> Void])? = lock.withLock {
      if _isVisible == visible
        && _heightDp == normalizedHeight
        && _viewportWidthDp == normalizedWidth
        && _viewportHeightDp == normalizedViewportHeight
      {
        return nil
      }
      _isVisible = visible
      _heightDp = normalizedHeight
      _viewportWidthDp = normalizedWidth
      _viewportHeightDp = normalizedViewportHeight
      let event = ComposeKeyboardEvent(
        isVisible: visible,
        heightDp: normalizedHeight,
        viewportWidthDp: normalizedWidth,
        viewportHeightDp: normalizedViewportHeight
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
      _heightDp = 0
      _viewportWidthDp = 0
      _viewportHeightDp = 0
      _dismissRequestCount = 0
      dismissHandler = nil
      observers.removeAll()
    }
  }
}
