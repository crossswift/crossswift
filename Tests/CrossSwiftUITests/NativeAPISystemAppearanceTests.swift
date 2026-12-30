#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class NativeAPISystemAppearanceTests: XCTestCase {
  private final class KeyWindowSupportedFakeWindow: DesktopSystemAppearanceWindowTarget {
    static func isKeyWindowSupported() -> Bool { true }
    let id: NativeAPI.WindowId
    var isKeyWindow: Bool
    var isFocused: Bool
    var appearanceBackend: NativeAPI.SystemColorBackend

    init(
      id: NativeAPI.WindowId = 42,
      isKeyWindow: Bool = true,
      isFocused: Bool = false,
      appearanceBackend: NativeAPI.SystemColorBackend = .native
    ) {
      self.id = id
      self.isKeyWindow = isKeyWindow
      self.isFocused = isFocused
      self.appearanceBackend = appearanceBackend
    }
  }

  private final class FocusOnlyFakeWindow: DesktopSystemAppearanceWindowTarget {
    static func isKeyWindowSupported() -> Bool { false }
    let id: NativeAPI.WindowId
    var isKeyWindow: Bool
    var isFocused: Bool
    var appearanceBackend: NativeAPI.SystemColorBackend

    init(
      id: NativeAPI.WindowId = 77,
      isKeyWindow: Bool = true,
      isFocused: Bool = false,
      appearanceBackend: NativeAPI.SystemColorBackend = .winUi3
    ) {
      self.id = id
      self.isKeyWindow = isKeyWindow
      self.isFocused = isFocused
      self.appearanceBackend = appearanceBackend
    }
  }

  private final class FakeSystemColorsProvider: DesktopSystemColorsProviding {
    var supported = true
    var supportedBackends: Set<CInt> = [
      NativeAPI.SystemColorBackend.auto.rawValue,
      NativeAPI.SystemColorBackend.native.rawValue,
      NativeAPI.SystemColorBackend.winUi3.rawValue,
    ]
    var perWindowSupported = true
    var acceptObserve = true

    var systemSnapshotValue: NativeAPI.SystemColorsSnapshot
    var windowSnapshots: [NativeAPI.WindowId: NativeAPI.SystemColorsSnapshot] = [:]

    private(set) var observedWindows: [NativeAPI.WindowId: NativeAPI.SystemColorBackend] = [:]
    private(set) var observeCalls: [(NativeAPI.WindowId, NativeAPI.SystemColorBackend)] = []
    private(set) var unobserveCalls: [NativeAPI.WindowId] = []
    private(set) var refreshCalls = 0
    private(set) var refreshWindowCalls: [(NativeAPI.WindowId, NativeAPI.SystemColorBackend)] = []
    private(set) var removedListeners: [NativeAPI.ListenerId] = []

    private var nextListenerId: NativeAPI.ListenerId = 1
    private var listeners: [NativeAPI.ListenerId: (NativeAPI.SystemColorsEvent) -> Void] = [:]

    init(
      systemSnapshot: NativeAPI.SystemColorsSnapshot = NativeAPISystemAppearanceTests.makeRawSnapshot(
        valid: true,
        windowId: 0
      )
    ) {
      self.systemSnapshotValue = systemSnapshot
    }

    var activeListenerCount: Int { listeners.count }

    func isSupported() -> Bool { supported }

    func isBackendSupported(_ backend: NativeAPI.SystemColorBackend) -> Bool {
      supportedBackends.contains(backend.rawValue)
    }

    func isPerWindowAppearanceSupported(_ backend: NativeAPI.SystemColorBackend) -> Bool {
      perWindowSupported && isBackendSupported(backend)
    }

    func getSystemSnapshot(backend: NativeAPI.SystemColorBackend) -> NativeAPI.SystemColorsSnapshot {
      systemSnapshotValue
    }

    func getWindowSnapshot(
      window: (any DesktopSystemAppearanceWindowTarget)?,
      backend: NativeAPI.SystemColorBackend
    ) -> NativeAPI.SystemColorsSnapshot {
      guard let window, let snap = windowSnapshots[window.id] else {
        return NativeAPISystemAppearanceTests.makeRawSnapshot(
          valid: false,
          windowId: window?.id ?? 0,
          backend: backend
        )
      }
      return snap
    }

    func observeWindow(
      _ window: (any DesktopSystemAppearanceWindowTarget)?,
      backend: NativeAPI.SystemColorBackend
    ) -> Bool {
      guard let window, supported, isBackendSupported(backend), acceptObserve else {
        return false
      }
      observeCalls.append((window.id, backend))
      observedWindows[window.id] = backend
      return true
    }

    func unobserveWindow(_ windowId: NativeAPI.WindowId) -> Bool {
      unobserveCalls.append(windowId)
      return observedWindows.removeValue(forKey: windowId) != nil
    }

    func isObservingWindow(_ windowId: NativeAPI.WindowId) -> Bool {
      observedWindows[windowId] != nil
    }

    func refresh() -> Bool {
      refreshCalls += 1
      return supported
    }

    func refreshWindow(
      _ window: (any DesktopSystemAppearanceWindowTarget)?,
      backend: NativeAPI.SystemColorBackend
    ) -> Bool {
      guard let window, supported, isBackendSupported(backend) else { return false }
      refreshWindowCalls.append((window.id, backend))
      return true
    }

    func addListener(
      _ callback: @escaping (NativeAPI.SystemColorsEvent) -> Void
    ) -> NativeAPI.ListenerId {
      let id = nextListenerId
      nextListenerId += 1
      listeners[id] = callback
      return id
    }

    func removeListener(_ listenerId: NativeAPI.ListenerId) -> Bool {
      removedListeners.append(listenerId)
      return listeners.removeValue(forKey: listenerId) != nil
    }

    func emit(_ event: NativeAPI.SystemColorsEvent) {
      let snapshotListeners = Array(listeners.values)
      for callback in snapshotListeners {
        callback(event)
      }
    }
  }

  private static func makeEntry(
    _ r: UInt8,
    _ g: UInt8,
    _ b: UInt8,
    _ a: UInt8 = 255,
    source: NativeAPI.SystemColorSource = .native
  ) -> NativeAPI.SystemColorEntry {
    NativeAPI.SystemColorEntry(
      available: source != .missing,
      color: NativeAPI.Color(r: r, g: g, b: b, a: a),
      source: source
    )
  }

  private static func makeRawSnapshot(
    valid: Bool = true,
    windowId: NativeAPI.WindowId = 42,
    backend: NativeAPI.SystemColorBackend = .native,
    colorSpace: NativeAPI.SystemColorSpace = .srgb,
    effectiveBrightness: NativeAPI.Brightness = .light,
    highContrast: Bool = false,
    windowActive: Bool = true,
    perWindowAppearanceSupported: Bool = true,
    primaryText: NativeAPI.SystemColorEntry? = nil,
    secondaryText: NativeAPI.SystemColorEntry? = nil,
    disabledText: NativeAPI.SystemColorEntry? = nil,
    windowBackground: NativeAPI.SystemColorEntry? = nil,
    controlBackground: NativeAPI.SystemColorEntry? = nil,
    separator: NativeAPI.SystemColorEntry? = nil,
    accent: NativeAPI.SystemColorEntry? = nil,
    selectedBackground: NativeAPI.SystemColorEntry? = nil,
    selectedText: NativeAPI.SystemColorEntry? = nil,
    unfocusedSelectedBackground: NativeAPI.SystemColorEntry? = nil,
    unfocusedSelectedText: NativeAPI.SystemColorEntry? = nil,
    focusRing: NativeAPI.SystemColorEntry? = nil
  ) -> NativeAPI.SystemColorsSnapshot {
    let missing = NativeAPI.SystemColorEntry(
      available: false,
      color: NativeAPI.Color(r: 0, g: 0, b: 0, a: 0),
      source: .missing
    )
    return NativeAPI.SystemColorsSnapshot(
      valid: valid,
      windowId: windowId,
      backend: backend,
      colorSpace: valid ? colorSpace : .unknown,
      effectiveBrightness: effectiveBrightness,
      highContrast: highContrast,
      windowActive: windowActive,
      perWindowAppearanceSupported: perWindowAppearanceSupported,
      primaryText: primaryText ?? (valid ? makeEntry(16, 17, 18) : missing),
      secondaryText: secondaryText ?? (valid ? makeEntry(90, 91, 92, 200, source: .derived) : missing),
      disabledText: disabledText ?? (valid ? makeEntry(120, 121, 122, 160) : missing),
      windowBackground: windowBackground ?? (valid ? makeEntry(240, 241, 242) : missing),
      controlBackground: controlBackground ?? (valid ? makeEntry(230, 231, 232) : missing),
      separator: separator ?? (valid ? makeEntry(200, 201, 202, 128) : missing),
      accent: accent ?? (valid ? makeEntry(12, 134, 210) : missing),
      selectedBackground: selectedBackground ?? (valid ? makeEntry(10, 100, 200) : missing),
      selectedText: selectedText ?? (valid ? makeEntry(255, 255, 255) : missing),
      unfocusedSelectedBackground: unfocusedSelectedBackground
        ?? (valid ? makeEntry(180, 181, 182, 255, source: .systemFallback) : missing),
      unfocusedSelectedText: unfocusedSelectedText ?? (valid ? makeEntry(20, 21, 22) : missing),
      focusRing: focusRing ?? (valid ? makeEntry(50, 150, 250, 220) : missing)
    )
  }

  func testSnapshotConversionMapsAllRolesAndMetadata() {
    let raw = Self.makeRawSnapshot(
      valid: true,
      windowId: 101,
      backend: .winUi3,
      colorSpace: .srgb,
      effectiveBrightness: .dark,
      highContrast: true,
      windowActive: false,
      perWindowAppearanceSupported: true,
      primaryText: Self.makeEntry(250, 251, 252, 255, source: .highContrast),
      focusRing: Self.makeEntry(255, 200, 0, 240, source: .highContrast)
    )
    let converted = DesktopSystemAppearanceSnapshot(raw)

    XCTAssertTrue(converted.valid)
    XCTAssertEqual(converted.windowId, 101)
    XCTAssertEqual(converted.backend, .winUi3)
    XCTAssertTrue(converted.isSRGB)
    XCTAssertEqual(converted.effectiveColorScheme, .dark)
    XCTAssertTrue(converted.highContrast)
    XCTAssertEqual(converted.colorSchemeContrast, .increased)
    XCTAssertFalse(converted.windowActive)
    XCTAssertTrue(converted.perWindowAppearanceSupported)

    XCTAssertEqual(
      converted.entry(for: .primaryText),
      DesktopSystemColorEntry(
        available: true, red: 250, green: 251, blue: 252, alpha: 255, source: .highContrast
      )
    )
    XCTAssertEqual(converted.entry(for: .secondaryText).source, .derived)
    XCTAssertEqual(converted.entry(for: .unfocusedSelectedBackground).source, .systemFallback)
    XCTAssertEqual(converted.entry(for: .focusRing).alpha, 240)
    XCTAssertEqual(converted.entry(for: .accent).nativeColor.r, 12)
    XCTAssertEqual(converted.entry(for: .accent).nativeColor.g, 134)
    XCTAssertEqual(converted.entry(for: .accent).nativeColor.b, 210)
  }

  func testSnapshotFallbackWhenUnsupportedOrInvalid() {
    let provider = FakeSystemColorsProvider()
    provider.supported = false
    let keyWin = KeyWindowSupportedFakeWindow(id: 5, isKeyWindow: false, isFocused: true)
    let focusWin = FocusOnlyFakeWindow(id: 6, isKeyWindow: false, isFocused: true)

    XCTAssertNil(NativeAPISystemAppearance.snapshot(for: keyWin, provider: provider))
    XCTAssertNil(NativeAPISystemAppearance.systemSnapshot(provider: provider))
    XCTAssertFalse(
      NativeAPISystemAppearance.resolvedWindowActive(snapshot: nil, fallbackWindow: keyWin)
    )
    XCTAssertTrue(
      NativeAPISystemAppearance.resolvedWindowActive(snapshot: nil, fallbackWindow: focusWin)
    )

    // Invalid snapshot also falls back to window queries.
    provider.supported = true
    provider.windowSnapshots[keyWin.id] = Self.makeRawSnapshot(valid: false, windowId: keyWin.id)
    XCTAssertNil(NativeAPISystemAppearance.snapshot(for: keyWin, provider: provider))
  }

  @MainActor
  func testObserverLifecycleActiveUpdatesDeduplicationAndCleanTeardown() async {
    let window = KeyWindowSupportedFakeWindow(id: 88, isKeyWindow: false, isFocused: false)
    let provider = FakeSystemColorsProvider()
    let initialRaw = Self.makeRawSnapshot(
      valid: true,
      windowId: 88,
      backend: .native,
      effectiveBrightness: .light,
      highContrast: false,
      windowActive: false
    )
    provider.windowSnapshots[88] = initialRaw

    var received: [(DesktopSystemAppearanceSnapshot, DesktopSystemColorChangeReason)] = []
    var observer: NativeAPISystemAppearanceObserver? = NativeAPISystemAppearanceObserver(
      window: window,
      provider: provider
    ) { snapshot, reason in
      received.append((snapshot, reason))
    }

    XCTAssertTrue(observer?.isObserving == true)
    XCTAssertEqual(provider.observeCalls.count, 1)
    XCTAssertEqual(provider.observeCalls.first?.0, 88)
    XCTAssertEqual(provider.activeListenerCount, 1)
    XCTAssertEqual(observer?.snapshot?.windowActive, false)

    // Events for another window or system-level id=0 are ignored.
    let otherWinRaw = Self.makeRawSnapshot(valid: true, windowId: 999, windowActive: true)
    provider.emit(.changed(windowId: 999, changeReason: .windowActivation, snapshot: otherWinRaw))
    provider.emit(.changed(windowId: 0, changeReason: .theme, snapshot: otherWinRaw))
    XCTAssertTrue(received.isEmpty)

    // Duplicate snapshot does not fire a redundant callback.
    provider.emit(.changed(windowId: 88, changeReason: .unknown, snapshot: initialRaw))
    XCTAssertTrue(received.isEmpty)

    // Activation change delivers an update and updates cached snapshot.
    let activeRaw = Self.makeRawSnapshot(
      valid: true,
      windowId: 88,
      backend: .native,
      effectiveBrightness: .light,
      highContrast: false,
      windowActive: true
    )
    provider.emit(.changed(windowId: 88, changeReason: .windowActivation, snapshot: activeRaw))
    XCTAssertEqual(received.count, 1)
    XCTAssertEqual(received[0].0.windowActive, true)
    XCTAssertEqual(received[0].1, .windowActivation)
    XCTAssertEqual(observer?.snapshot?.windowActive, true)

    // High-contrast change delivers an update.
    let hcRaw = Self.makeRawSnapshot(
      valid: true,
      windowId: 88,
      backend: .native,
      effectiveBrightness: .light,
      highContrast: true,
      windowActive: true
    )
    provider.emit(.changed(windowId: 88, changeReason: .highContrast, snapshot: hcRaw))
    XCTAssertEqual(received.count, 2)
    XCTAssertEqual(received[1].0.colorSchemeContrast, .increased)
    XCTAssertEqual(received[1].1, .highContrast)

    // External window event reconciliation keeps cached snapshot active state synced.
    XCTAssertTrue(observer?.reconcileWindowActive(false) == true)
    XCTAssertFalse(observer?.reconcileWindowActive(false) == true)
    XCTAssertEqual(observer?.snapshot?.windowActive, false)

    // Explicit refresh queries refreshWindow + getWindowSnapshot.
    let refreshedRaw = Self.makeRawSnapshot(
      valid: true,
      windowId: 88,
      effectiveBrightness: .dark,
      windowActive: true
    )
    provider.windowSnapshots[88] = refreshedRaw
    let refreshed = observer?.refresh()
    XCTAssertEqual(provider.refreshWindowCalls.count, 1)
    XCTAssertEqual(refreshed?.effectiveColorScheme, .dark)
    XCTAssertEqual(observer?.snapshot?.effectiveColorScheme, .dark)

    // Explicit stop is idempotent and suppresses further callbacks.
    observer?.stop()
    observer?.stop()
    XCTAssertEqual(observer?.isObserving, false)
    XCTAssertEqual(provider.activeListenerCount, 0)
    XCTAssertEqual(provider.removedListeners.count, 1)
    XCTAssertEqual(provider.unobserveCalls, [88])
    XCTAssertFalse(provider.isObservingWindow(88))

    let postStopRaw = Self.makeRawSnapshot(valid: true, windowId: 88, windowActive: false)
    provider.emit(.changed(windowId: 88, changeReason: .windowActivation, snapshot: postStopRaw))
    XCTAssertEqual(received.count, 2)

    // Verify no retain cycle keeps the observer alive.
    weak var weakObserver = observer
    observer = nil
    XCTAssertNil(weakObserver)
  }

  @MainActor
  func testObserverDeinitTearsDownWithoutExplicitStop() async {
    let window = KeyWindowSupportedFakeWindow(id: 55)
    let provider = FakeSystemColorsProvider()
    provider.windowSnapshots[55] = Self.makeRawSnapshot(valid: true, windowId: 55)

    weak var weakObserver: NativeAPISystemAppearanceObserver?
    do {
      let observer = NativeAPISystemAppearanceObserver(window: window, provider: provider)
      weakObserver = observer
      XCTAssertTrue(observer.isObserving)
      XCTAssertEqual(provider.activeListenerCount, 1)
      XCTAssertTrue(provider.isObservingWindow(55))
    }

    XCTAssertNil(weakObserver)
    XCTAssertEqual(provider.activeListenerCount, 0)
    XCTAssertEqual(provider.unobserveCalls, [55])
    XCTAssertFalse(provider.isObservingWindow(55))
  }

  @MainActor
  func testObserverDoesNotLeakListenerWhenObserveWindowDeclines() async {
    let window = KeyWindowSupportedFakeWindow(id: 66)
    let provider = FakeSystemColorsProvider()
    provider.acceptObserve = false
    provider.windowSnapshots[66] = Self.makeRawSnapshot(valid: true, windowId: 66)

    let observer = NativeAPISystemAppearanceObserver(window: window, provider: provider)
    XCTAssertFalse(observer.isObserving)
    XCTAssertEqual(provider.activeListenerCount, 0)
    XCTAssertTrue(provider.unobserveCalls.isEmpty)
  }

  func testMacOS27EmulationPaletteOverridesAreStrictlyPreserved() {
    let osColors = DesktopSystemAppearanceSnapshot(
      Self.makeRawSnapshot(
        valid: true,
        windowId: 12,
        backend: .native,
        effectiveBrightness: .dark,
        highContrast: true,
        windowActive: false,
        primaryText: Self.makeEntry(10, 220, 30, 255),
        secondaryText: Self.makeEntry(40, 200, 60, 255),
        disabledText: Self.makeEntry(70, 180, 90, 255),
        windowBackground: Self.makeEntry(80, 20, 110, 255),
        controlBackground: Self.makeEntry(55, 66, 77, 255),
        separator: Self.makeEntry(99, 88, 77, 200),
        accent: Self.makeEntry(220, 20, 160, 255),
        unfocusedSelectedBackground: Self.makeEntry(111, 22, 33, 255),
        focusRing: Self.makeEntry(250, 180, 10, 255)
      )
    )

    // Environment configured for macOS27 emulation keeps its explicit appearance
    // and colorScheme (.light) while still reflecting live windowActive,
    // highContrast, and snapshot metadata.
    var env = EnvironmentValues()
    env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    XCTAssertEqual(env.crossSwiftUIAppearance, .macOS27)
    XCTAssertTrue(env.drawsDesktopControls)
    XCTAssertEqual(env.colorScheme, .light)

    let changed = env.applySystemAppearanceSnapshot(
      osColors,
      preservesColorSchemeOverride: false
    )
    XCTAssertTrue(changed)
    XCTAssertEqual(env.crossSwiftUIAppearance, .macOS27)
    XCTAssertTrue(env.drawsDesktopControls)
    XCTAssertEqual(env.colorScheme, .light)
    XCTAssertFalse(env.desktopWindowActive)
    XCTAssertEqual(env.colorSchemeContrast, .increased)
    XCTAssertEqual(env.nativeSystemAppearance, osColors)

    // Re-applying identical snapshot reports no environment change.
    XCTAssertFalse(
      env.applySystemAppearanceSnapshot(osColors, preservesColorSchemeOverride: false)
    )

    // Explicit macOS27 emulation palette colors must NEVER be clobbered by OS colors.
    let lightPrimary = NativeAPISystemAppearance.defaultPrimaryTextColor(
      appearance: .macOS27,
      scheme: nil,
      snapshot: osColors
    )
    XCTAssertEqual(lightPrimary.r, 29)
    XCTAssertEqual(lightPrimary.g, 29)
    XCTAssertEqual(lightPrimary.b, 31)
    XCTAssertEqual(lightPrimary.a, 255)

    let darkPrimary = NativeAPISystemAppearance.defaultPrimaryTextColor(
      appearance: .macOS27,
      scheme: .dark,
      snapshot: osColors
    )
    XCTAssertEqual(darkPrimary.r, 245)
    XCTAssertEqual(darkPrimary.g, 245)
    XCTAssertEqual(darkPrimary.b, 247)
    XCTAssertEqual(darkPrimary.a, 255)

    let disabledLight = NativeAPISystemAppearance.defaultTextFieldTextColor(
      appearance: .macOS27,
      scheme: .light,
      enabled: false,
      snapshot: osColors
    )
    XCTAssertEqual(disabledLight.r, 29)
    XCTAssertEqual(disabledLight.g, 29)
    XCTAssertEqual(disabledLight.b, 31)
    XCTAssertEqual(disabledLight.a, 92)

    let darkBg = NativeAPISystemAppearance.defaultWindowBackgroundColor(
      appearance: .macOS27,
      scheme: .dark,
      snapshot: osColors
    )
    XCTAssertEqual(darkBg.r, 30)
    XCTAssertEqual(darkBg.g, 30)
    XCTAssertEqual(darkBg.b, 30)

    let darkTitleBar = NativeAPISystemAppearance.defaultTitleBarColors(
      appearance: .macOS27,
      scheme: .dark,
      snapshot: osColors
    )
    XCTAssertEqual(darkTitleBar.background.r, 42)
    XCTAssertEqual(darkTitleBar.background.g, 41)
    XCTAssertEqual(darkTitleBar.background.b, 43)
    XCTAssertEqual(darkTitleBar.foreground.r, 245)

    let macAccent = NativeAPISystemAppearance.resolveColor(
      role: .accent,
      appearance: .macOS27,
      scheme: .light,
      snapshot: osColors
    )
    XCTAssertEqual(macAccent?.r, 0x00)
    XCTAssertEqual(macAccent?.g, 0x88)
    XCTAssertEqual(macAccent?.b, 0xFF)

    let macInactiveSelection = NativeAPISystemAppearance.resolveColor(
      role: .unfocusedSelectedBackground,
      appearance: .macOS27,
      scheme: .dark,
      snapshot: osColors
    )
    XCTAssertEqual(macInactiveSelection?.r, 0x4A)
    XCTAssertEqual(macInactiveSelection?.g, 0x49)
    XCTAssertEqual(macInactiveSelection?.b, 0x4B)

    // Roles without an explicit macOS27 override still resolve from SystemColors.
    let focusRing = NativeAPISystemAppearance.resolveColor(
      role: .focusRing,
      appearance: .macOS27,
      scheme: .light,
      snapshot: osColors
    )
    XCTAssertEqual(focusRing?.r, 250)
    XCTAssertEqual(focusRing?.g, 180)
    XCTAssertEqual(focusRing?.b, 10)

    let separator = NativeAPISystemAppearance.resolveColor(
      role: .separator,
      appearance: .macOS27,
      scheme: .light,
      snapshot: osColors
    )
    XCTAssertEqual(separator?.r, 99)
    XCTAssertEqual(separator?.a, 200)
  }

  func testNonMacOS27AppearanceConsumesSystemColorsSnapshot() {
    let osColors = DesktopSystemAppearanceSnapshot(
      Self.makeRawSnapshot(
        valid: true,
        windowId: 13,
        backend: .winUi3,
        effectiveBrightness: .dark,
        highContrast: false,
        windowActive: true,
        primaryText: Self.makeEntry(210, 211, 212, 255),
        disabledText: Self.makeEntry(100, 101, 102, 180),
        windowBackground: Self.makeEntry(24, 25, 26, 255),
        accent: Self.makeEntry(18, 140, 230, 255)
      )
    )

    // Non-macOS27 appearance follows OS colorScheme when no explicit override is set,
    // and preserves colorScheme when preservesColorSchemeOverride is true.
    var overriddenEnv = EnvironmentValues()
    overriddenEnv.configureHostAppearance(default: .iOS27, processEnvironment: [:])
    overriddenEnv.colorScheme = .light
    _ = overriddenEnv.applySystemAppearanceSnapshot(osColors, preservesColorSchemeOverride: true)
    XCTAssertEqual(overriddenEnv.colorScheme, .light)

    var dynamicEnv = EnvironmentValues()
    dynamicEnv.configureHostAppearance(default: .iOS27, processEnvironment: [:])
    _ = dynamicEnv.applySystemAppearanceSnapshot(osColors, preservesColorSchemeOverride: false)
    XCTAssertEqual(dynamicEnv.colorScheme, .dark)

    // Non-macOS27 palette resolves directly from SystemColors snapshot entries.
    let primary = NativeAPISystemAppearance.defaultPrimaryTextColor(
      appearance: .iOS27,
      scheme: nil,
      snapshot: osColors
    )
    XCTAssertEqual(primary.r, 210)
    XCTAssertEqual(primary.g, 211)
    XCTAssertEqual(primary.b, 212)

    let disabled = NativeAPISystemAppearance.defaultTextFieldTextColor(
      appearance: .iOS27,
      scheme: nil,
      enabled: false,
      snapshot: osColors
    )
    XCTAssertEqual(disabled.r, 100)
    XCTAssertEqual(disabled.a, 180)

    let background = NativeAPISystemAppearance.defaultWindowBackgroundColor(
      appearance: .iOS27,
      scheme: nil,
      snapshot: osColors
    )
    XCTAssertEqual(background.r, 24)
    XCTAssertEqual(background.g, 25)
    XCTAssertEqual(background.b, 26)

    let accent = NativeAPISystemAppearance.resolveColor(
      role: .accent,
      appearance: .iOS27,
      scheme: .dark,
      snapshot: osColors
    )
    XCTAssertEqual(accent?.r, 18)
    XCTAssertEqual(accent?.g, 140)
    XCTAssertEqual(accent?.b, 230)
  }

  @MainActor
  func testLiveNativeAPISystemColorsIntegrationAndTeardown() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable for NativeAPI.Window.create()")
    }
    defer { _ = window.close() }

    let env = EnvironmentValues.hosting(window)
    XCTAssertTrue(env.nativeWindow === window)

    let observer = NativeAPISystemAppearanceObserver(window: window)
    if NativeAPI.SystemColors.shared.isSupported() {
      XCTAssertEqual(
        observer.isObserving,
        NativeAPI.SystemColors.shared.isObservingWindow(window.id)
      )
      if let snap = observer.snapshot {
        XCTAssertTrue(snap.valid)
        XCTAssertEqual(env.nativeSystemAppearance?.windowId, snap.windowId)
        XCTAssertEqual(env.colorSchemeContrast, snap.colorSchemeContrast)
      }
    }

    observer.stop()
    XCTAssertFalse(observer.isObserving)
    XCTAssertFalse(NativeAPI.SystemColors.shared.isObservingWindow(window.id))
  }
}
#endif
