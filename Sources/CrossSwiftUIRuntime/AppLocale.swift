/// Runtime language override and unified localization catalog lookup (`AppLocale`),
/// together with reusable app-level localization state (`AppLanguage`,
/// `LocalizationStore`, `AppLocalizationBridge`, and `L10n`).
///
/// Built on top of standard Foundation `Locale`, `Bundle`, `UserDefaults`,
/// `XCStringsCatalog`, and `BundleLocalizationResolver` so applications never
/// need to ship custom `.strings` or `.xcstrings` parsers.
public final class AppLocale: @unchecked Sendable {
  /// Default `UserDefaults` key for persisting the user's language override.
  public static let defaultLanguageDefaultsKey = "crossswift.appearance.language"

  /// Posted on `NotificationCenter.default` whenever an `AppLocale`'s language override changes.
  public static let didChangeNotification = Notification.Name("CrossSwift.AppLocaleDidChange")

  /// Process-wide shared `AppLocale` synchronized with `XCStringsCatalog.shared`
  /// and `BundleLocalizationResolver.shared`.
  public static let shared = AppLocale(syncGlobalCatalog: true)

  private let lock = NSLock()
  private let userDefaults: UserDefaults
  private let defaultsKey: String
  private let legacyDefaultsKeys: [String]
  private let catalog: XCStringsCatalog
  private let bundleResolver: BundleLocalizationResolver
  private let syncGlobalCatalog: Bool
  private var defaultBundleStorage: Bundle?
  private var defaultTableStorage: String?
  private var cachedOverrideLanguage: String?
  private var systemLanguagesHook: (@Sendable () -> [String])?
  private var changeObservers: [(id: UUID, observer: @Sendable (String?) -> Void)] = []
  private var isDispatchingOverrideChanges = false
  private var pendingOverrideWrites: [String?] = []

  public init(
    userDefaults: UserDefaults = .standard,
    defaultsKey: String = AppLocale.defaultLanguageDefaultsKey,
    legacyDefaultsKeys: [String] = [],
    catalog: XCStringsCatalog = .shared,
    bundleResolver: BundleLocalizationResolver = .shared,
    defaultBundle: Bundle? = nil,
    defaultTable: String? = nil,
    syncGlobalCatalog: Bool = false
  ) {
    self.userDefaults = userDefaults
    self.defaultsKey = defaultsKey
    self.legacyDefaultsKeys = legacyDefaultsKeys
    self.catalog = catalog
    self.bundleResolver = bundleResolver
    self.defaultBundleStorage = defaultBundle
    self.defaultTableStorage = defaultTable
    self.syncGlobalCatalog = syncGlobalCatalog

    let initial = Self.loadInitialOverride(
      from: userDefaults,
      defaultsKey: defaultsKey,
      legacyKeys: legacyDefaultsKeys
    )
    self.cachedOverrideLanguage = initial
    applyOverrideToCatalogs(initial)
  }

  /// Normalizes a raw language identifier into a canonical BCP-47 tag, or `nil`
  /// when the value represents "follow system language".
  public static func normalizeLanguageIdentifier(_ raw: String?) -> String? {
    guard let raw else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return nil }
    let lowered = trimmed.lowercased()
    if lowered == "system" || lowered == "auto" || lowered == "default" {
      return nil
    }
    let normalized = trimmed.replacingOccurrences(of: "_", with: "-")
    let lowerNorm = normalized.lowercased()
    if lowerNorm == "zh-cn" || lowerNorm == "zh-sg" || lowerNorm == "zh-hans"
      || lowerNorm.hasPrefix("zh-hans-")
    {
      return "zh-Hans"
    }
    if lowerNorm == "zh-tw" || lowerNorm == "zh-hk" || lowerNorm == "zh-mo"
      || lowerNorm == "zh-hant" || lowerNorm.hasPrefix("zh-hant-")
    {
      return "zh-Hant"
    }
    return normalized
  }

  private static func legacyMigrationMarkerKey(for defaultsKey: String) -> String {
    "\(defaultsKey).legacyMigrated"
  }

  private static func loadInitialOverride(
    from defaults: UserDefaults,
    defaultsKey: String,
    legacyKeys: [String]
  ) -> String? {
    if let primary = defaults.string(forKey: defaultsKey) {
      return normalizeLanguageIdentifier(primary)
    }
    guard !legacyKeys.isEmpty else { return nil }
    let migrationMarkerKey = legacyMigrationMarkerKey(for: defaultsKey)
    if defaults.bool(forKey: migrationMarkerKey) {
      return nil
    }
    for legacyKey in legacyKeys {
      if let legacyValue = defaults.string(forKey: legacyKey) {
        let normalized = normalizeLanguageIdentifier(legacyValue)
        defaults.set(true, forKey: migrationMarkerKey)
        if let normalized {
          defaults.set(normalized, forKey: defaultsKey)
        }
        return normalized
      }
    }
    return nil
  }

  private func applyOverrideToCatalogs(_ override: String?) {
    catalog.preferredLanguage = override
    bundleResolver.preferredLanguage = override
    if syncGlobalCatalog {
      if catalog !== XCStringsCatalog.shared {
        XCStringsCatalog.shared.preferredLanguage = override
      }
      if bundleResolver !== BundleLocalizationResolver.shared {
        BundleLocalizationResolver.shared.preferredLanguage = override
      }
    }
  }

  /// Optional test/host hook supplying system preferred languages when no override is active.
  public var systemLanguagesProvider: (@Sendable () -> [String])? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return systemLanguagesHook
    }
    set {
      lock.lock()
      systemLanguagesHook = newValue
      lock.unlock()
      catalog.systemLanguagesProvider = newValue
      bundleResolver.systemLanguagesProvider = newValue
    }
  }

  /// Default bundle consulted by `localizedString(...)` when no explicit `bundle` is passed.
  public var defaultBundle: Bundle? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return defaultBundleStorage
    }
    set {
      lock.lock()
      defaultBundleStorage = newValue
      lock.unlock()
    }
  }

  /// Default `.strings` / `.xcstrings` table name consulted when no explicit `table` is passed.
  public var defaultTable: String? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return defaultTableStorage
    }
    set {
      lock.lock()
      defaultTableStorage = newValue
      lock.unlock()
    }
  }

  /// The persisted runtime language override, or `nil` when following the system language.
  public var overrideLanguage: String? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return cachedOverrideLanguage
    }
    set {
      let normalized = Self.normalizeLanguageIdentifier(newValue)
      lock.lock()
      pendingOverrideWrites.append(normalized)
      if isDispatchingOverrideChanges {
        lock.unlock()
        return
      }
      isDispatchingOverrideChanges = true
      lock.unlock()

      drainPendingOverrideWrites()
    }
  }

  internal func withSerializedOverrideDispatch(_ body: () -> Void) {
    lock.lock()
    let acquired = !isDispatchingOverrideChanges
    if acquired {
      isDispatchingOverrideChanges = true
    }
    lock.unlock()

    body()

    guard acquired else { return }
    drainPendingOverrideWrites()
  }

  private func drainPendingOverrideWrites() {
    while true {
      lock.lock()
      guard !pendingOverrideWrites.isEmpty else {
        isDispatchingOverrideChanges = false
        lock.unlock()
        return
      }
      let nextValue = pendingOverrideWrites.removeFirst()
      let changed = cachedOverrideLanguage != nextValue
      cachedOverrideLanguage = nextValue
      let observers = changed ? changeObservers.map(\.observer) : []
      lock.unlock()

      if let nextValue {
        userDefaults.set(nextValue, forKey: defaultsKey)
      } else {
        userDefaults.removeObject(forKey: defaultsKey)
      }
      if !legacyDefaultsKeys.isEmpty {
        userDefaults.set(true, forKey: Self.legacyMigrationMarkerKey(for: defaultsKey))
      }
      applyOverrideToCatalogs(nextValue)

      if changed {
        for observer in observers {
          observer(nextValue)
        }
        #if CROSS_SWIFTUI_ESSENTIALS || !os(WASI)
          NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        #endif
      }
    }
  }

  internal func addChangeObserver(_ observer: @escaping @Sendable (String?) -> Void) -> UUID {
    let id = UUID()
    lock.lock()
    changeObservers.append((id: id, observer: observer))
    lock.unlock()
    return id
  }

  internal func removeChangeObserver(_ id: UUID) {
    lock.lock()
    changeObservers.removeAll { $0.id == id }
    lock.unlock()
  }

  /// Active language identifier: `overrideLanguage` when set, otherwise the
  /// highest-priority system preferred language (falling back to `"en"`).
  public var effectiveLanguageIdentifier: String {
    lock.lock()
    let override = cachedOverrideLanguage
    let hook = systemLanguagesHook
    lock.unlock()

    if let override, !override.isEmpty {
      return override
    }
    if let hook, let first = hook().first, !first.isEmpty {
      return Self.normalizeLanguageIdentifier(first) ?? first
    }
    if let first = Locale.preferredLanguages.first, !first.isEmpty {
      return Self.normalizeLanguageIdentifier(first) ?? first
    }
    return "en"
  }

  /// Foundation `Locale` corresponding to `effectiveLanguageIdentifier`.
  public var locale: Locale {
    Locale(identifier: effectiveLanguageIdentifier)
  }

  private var activePreferredLanguages: [String] {
    if let override = overrideLanguage {
      return [override]
    }
    if let hook = systemLanguagesProvider {
      let langs = hook()
      if !langs.isEmpty {
        return langs
      }
    }
    return Locale.preferredLanguages
  }

  /// Picks the best matching localization from `available` for the active language.
  public func preferredLocalization(from available: [String]) -> String {
    guard !available.isEmpty else { return effectiveLanguageIdentifier }
    return XCStringsCatalog.preferredLocalizations(
      from: available,
      forPreferences: activePreferredLanguages
    ).first ?? available[0]
  }

  /// Returns the `.lproj` sub-bundle of `bundle` matching `effectiveLanguageIdentifier`,
  /// or `bundle` itself if no matching `.lproj` directory exists.
  public func localizedBundle(for bundle: Bundle) -> Bundle {
    let available = bundle.localizations
    let candidates: [String]
    if !available.isEmpty {
      let matched = preferredLocalization(from: available)
      candidates = [matched, effectiveLanguageIdentifier]
    } else {
      candidates = [effectiveLanguageIdentifier]
    }

    for candidate in candidates {
      if let path = bundle.path(forResource: candidate, ofType: "lproj"),
         let subBundle = Bundle(path: path)
      {
        return subBundle
      }
      let base = candidate.split(separator: "-").first.map(String.init)
      if let base, base != candidate,
         let path = bundle.path(forResource: base, ofType: "lproj"),
         let subBundle = Bundle(path: path)
      {
        return subBundle
      }
    }
    return bundle
  }

  /// Returns the bundle's development region without invoking `Bundle.developmentLocalization`
  /// on non-Darwin platforms, where swift-corelibs-foundation can trap when the key is absent.
  internal static func developmentRegion(for bundle: Bundle) -> String? {
    if let region = bundle.infoDictionary?["CFBundleDevelopmentRegion"] as? String {
      let trimmed = region.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty {
        return trimmed
      }
    }
    #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
      if let region = bundle.developmentLocalization {
        let trimmed = region.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
          return trimmed
        }
      }
    #endif
    return nil
  }

  /// Resolves a localized string using the active language override across
  /// `XCStringsCatalog`, `BundleLocalizationResolver`, and Foundation `Bundle`.
  public func localizedString(
    forKey key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil
  ) -> String {
    let sentinel = "\u{0007}\u{001F}__crossswift_missing__"
    let resolvedTable = table ?? defaultTable
    let resolvedBundle = bundle ?? defaultBundle

    // 1. Check XCStringsCatalog (supports `.xcstrings` JSON and registered `.strings` tables).
    let catalogHit = catalog.resolve(
      key: key,
      tableName: resolvedTable,
      defaultValue: sentinel,
      locale: locale
    )
    if catalogHit != sentinel {
      return catalogHit
    }

    // 2. Check BundleLocalizationResolver / Foundation Bundle if a bundle is available.
    if let resolvedBundle {
      let resolverHit = bundleResolver.localizedString(
        forKey: key,
        value: sentinel,
        table: resolvedTable,
        bundleURL: resolvedBundle.bundleURL,
        resourceURL: resolvedBundle.resourceURL,
        developmentRegion: Self.developmentRegion(for: resolvedBundle),
        preferredLanguages: activePreferredLanguages
      )
      if resolverHit != sentinel {
        return resolverHit
      }

      let targetBundle = localizedBundle(for: resolvedBundle)
      let bundleHit = targetBundle.localizedString(
        forKey: key,
        value: sentinel,
        table: resolvedTable
      )
      if bundleHit != sentinel {
        return bundleHit
      }
    }

    return defaultValue ?? key
  }

  /// Resolves and formats a localized string using portable `LocalizationArg` values.
  public func localizedString(
    forKey key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil,
    arguments: [LocalizationArg]
  ) -> String {
    let template = localizedString(
      forKey: key,
      defaultValue: defaultValue,
      table: table,
      bundle: bundle
    )
    guard !arguments.isEmpty else { return template }
    return XCStringsCatalog.formatTemplate(template, arguments: arguments)
  }

  #if !CROSS_SWIFTUI_ZERO_FOUNDATION && !CROSS_SWIFTUI_ESSENTIALS
    /// Resolves and formats a localized string using Foundation `String(format:locale:arguments:)`.
    public func localizedString(
      forKey key: String,
      defaultValue: String? = nil,
      table: String? = nil,
      bundle: Bundle? = nil,
      arguments: [CVarArg]
    ) -> String {
      let template = localizedString(
        forKey: key,
        defaultValue: defaultValue,
        table: table,
        bundle: bundle
      )
      guard !arguments.isEmpty else { return template }
      return String(format: template, locale: locale, arguments: arguments)
    }
  #endif
}

// MARK: - AppLanguage (C14)

/// Canonical user-selectable application language options.
public enum AppLanguage: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
  case system = "system"
  case english = "en"
  case simplifiedChinese = "zh-Hans"
  case traditionalChinese = "zh-Hant"
  case japanese = "ja"
  case korean = "ko"
  case french = "fr"
  case german = "de"
  case spanish = "es"

  public var id: String { rawValue }

  /// BCP-47 locale identifier, or `nil` for `.system`.
  public var localeIdentifier: String? {
    self == .system ? nil : rawValue
  }

  /// Native display name suitable for language picker menus.
  public var nativeDisplayName: String {
    switch self {
    case .system: return "System"
    case .english: return "English"
    case .simplifiedChinese: return "简体中文"
    case .traditionalChinese: return "繁體中文"
    case .japanese: return "日本語"
    case .korean: return "한국어"
    case .french: return "Français"
    case .german: return "Deutsch"
    case .spanish: return "Español"
    }
  }

  /// Maps a raw language or locale identifier to the closest `AppLanguage`.
  public static func resolve(identifier: String?) -> AppLanguage {
    guard let normalized = AppLocale.normalizeLanguageIdentifier(identifier) else {
      return .system
    }
    if let exact = AppLanguage(rawValue: normalized) {
      return exact
    }
    let subtags = normalized.lowercased().split(separator: "-")
    guard let primary = subtags.first else {
      return .system
    }
    switch primary {
    case "zh":
      if subtags.dropFirst().first == "hant" {
        return .traditionalChinese
      }
      return .simplifiedChinese
    case "en":
      return .english
    case "ja":
      return .japanese
    case "ko":
      return .korean
    case "fr":
      return .french
    case "de":
      return .german
    case "es":
      return .spanish
    default:
      return .system
    }
  }
}

// MARK: - LocalizationStore (C14)

/// Observable store managing the active `AppLanguage` backed by an `AppLocale`.
public final class LocalizationStore: ObservableObject, @unchecked Sendable {
  public static let shared = LocalizationStore(appLocale: .shared)

  public let objectWillChange = ObservableObjectPublisher()
  public let appLocale: AppLocale

  private var localeObserverID: UUID?

  public init(appLocale: AppLocale = .shared) {
    self.appLocale = appLocale
    self.localeObserverID = appLocale.addChangeObserver { [weak self] _ in
      self?.objectWillChange.send()
    }
  }

  deinit {
    if let localeObserverID {
      appLocale.removeChangeObserver(localeObserverID)
    }
  }

  /// The selected application language. Assigning a new value persists it via
  /// `appLocale` and notifies observers via `objectWillChange`.
  public var language: AppLanguage {
    get {
      AppLanguage.resolve(identifier: appLocale.overrideLanguage)
    }
    set {
      setLanguage(newValue)
    }
  }

  /// Effective BCP-47 language identifier (resolves `.system` to the active system language).
  public var effectiveLanguageIdentifier: String {
    appLocale.effectiveLanguageIdentifier
  }

  /// Foundation `Locale` for the active language.
  public var locale: Locale {
    appLocale.locale
  }

  /// Updates the active language, persists it, and notifies SwiftUI/reactive observers.
  public func setLanguage(_ newLanguage: AppLanguage) {
    appLocale.overrideLanguage = newLanguage.localeIdentifier
  }

  /// Updates the active language from a raw identifier string (for example from settings or CLI).
  public func setLanguageIdentifier(_ identifier: String?) {
    setLanguage(AppLanguage.resolve(identifier: identifier))
  }

  /// Resolves a localized string using this store's `appLocale`.
  public func localizedString(
    forKey key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil
  ) -> String {
    appLocale.localizedString(
      forKey: key,
      defaultValue: defaultValue,
      table: table,
      bundle: bundle
    )
  }

  /// Resolves and formats a localized string using portable `LocalizationArg` values.
  public func localizedString(
    forKey key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil,
    arguments: [LocalizationArg]
  ) -> String {
    appLocale.localizedString(
      forKey: key,
      defaultValue: defaultValue,
      table: table,
      bundle: bundle,
      arguments: arguments
    )
  }

  #if !CROSS_SWIFTUI_ZERO_FOUNDATION && !CROSS_SWIFTUI_ESSENTIALS
    /// Resolves and formats a localized string using Foundation `CVarArg` formatting.
    public func localizedString(
      forKey key: String,
      defaultValue: String? = nil,
      table: String? = nil,
      bundle: Bundle? = nil,
      arguments: [CVarArg]
    ) -> String {
      appLocale.localizedString(
        forKey: key,
        defaultValue: defaultValue,
        table: table,
        bundle: bundle,
        arguments: arguments
      )
    }
  #endif
}

// MARK: - AppLocalizationBridge (C14)

/// Bridge connecting `LocalizationStore` to non-SwiftUI subsystems (menu bars,
/// controllers, background services, and FFI layers) with observer callbacks.
public final class AppLocalizationBridge: @unchecked Sendable {
  public static let shared = AppLocalizationBridge()

  private enum PendingEvent {
    case storeDidChange(LocalizationStore, AppLanguage)
    case configure(LocalizationStore)
    case setLanguage(AppLanguage)
  }

  private let lock = NSLock()
  private var storeStorage: LocalizationStore
  private var storeObserverID: UUID?
  private var observers: [(id: UUID, observer: @Sendable (AppLanguage) -> Void)] = []
  private var isDrainingEvents = false
  private var isNotifyingObservers = false
  private var pendingEvents: [PendingEvent] = []

  public init(store: LocalizationStore = .shared) {
    self.storeStorage = store
    self.storeObserverID = attachObserver(to: store)
  }

  deinit {
    lock.lock()
    let currentStore = storeStorage
    let observerID = storeObserverID
    storeObserverID = nil
    lock.unlock()
    if let observerID {
      currentStore.appLocale.removeChangeObserver(observerID)
    }
  }

  private func attachObserver(to targetStore: LocalizationStore) -> UUID {
    targetStore.appLocale.addChangeObserver { [weak self, weak targetStore] identifier in
      guard let self, let targetStore else { return }
      let language = AppLanguage.resolve(identifier: identifier)
      self.lock.lock()
      guard self.storeStorage === targetStore else {
        self.lock.unlock()
        return
      }
      if self.isNotifyingObservers {
        self.pendingEvents.append(.storeDidChange(targetStore, language))
        self.lock.unlock()
        return
      }
      self.isNotifyingObservers = true
      let acquiredDrain = !self.isDrainingEvents
      if acquiredDrain {
        self.isDrainingEvents = true
      }
      let callbacks = self.observers.map(\.observer)
      self.lock.unlock()

      for callback in callbacks {
        callback(language)
      }

      self.lock.lock()
      self.isNotifyingObservers = false
      self.lock.unlock()

      if acquiredDrain {
        self.drainPendingEvents()
      }
    }
  }

  private func drainPendingEvents() {
    while true {
      lock.lock()
      guard !pendingEvents.isEmpty else {
        isDrainingEvents = false
        lock.unlock()
        return
      }
      let event = pendingEvents.removeFirst()
      lock.unlock()

      switch event {
      case .storeDidChange(let sourceStore, let language):
        lock.lock()
        let isActiveStore = storeStorage === sourceStore
        if !isActiveStore {
          lock.unlock()
          continue
        }
        isNotifyingObservers = true
        let callbacks = observers.map(\.observer)
        lock.unlock()

        for callback in callbacks {
          callback(language)
        }

        lock.lock()
        isNotifyingObservers = false
        lock.unlock()

      case .configure(let newStore):
        let newObserverID = attachObserver(to: newStore)

        lock.lock()
        let previousStore = storeStorage
        let previousObserverID = storeObserverID
        storeStorage = newStore
        storeObserverID = newObserverID
        lock.unlock()

        if let previousObserverID {
          previousStore.appLocale.removeChangeObserver(previousObserverID)
        }

        newStore.appLocale.withSerializedOverrideDispatch {
          lock.lock()
          isNotifyingObservers = true
          let callbacks = observers.map(\.observer)
          lock.unlock()

          let current = newStore.language
          for callback in callbacks {
            callback(current)
          }

          lock.lock()
          isNotifyingObservers = false
          lock.unlock()
        }

      case .setLanguage(let language):
        let targetStore = store
        targetStore.setLanguage(language)
      }
    }
  }

  /// The active `LocalizationStore`.
  public var store: LocalizationStore {
    lock.lock()
    defer { lock.unlock() }
    return storeStorage
  }

  /// Replaces the backing `LocalizationStore` and notifies registered observers.
  public func configure(store: LocalizationStore) {
    lock.lock()
    pendingEvents.append(.configure(store))
    if isDrainingEvents {
      lock.unlock()
      return
    }
    isDrainingEvents = true
    lock.unlock()

    drainPendingEvents()
  }

  /// Current selected `AppLanguage`.
  public var currentLanguage: AppLanguage {
    store.language
  }

  /// Current effective BCP-47 language identifier.
  public var currentLanguageIdentifier: String {
    store.effectiveLanguageIdentifier
  }

  /// Current Foundation `Locale`.
  public var currentLocale: Locale {
    store.locale
  }

  /// Updates the active language on the backing store and notifies bridge observers.
  public func setLanguage(_ language: AppLanguage) {
    lock.lock()
    if isDrainingEvents {
      let hasPendingConfigure = pendingEvents.contains {
        if case .configure = $0 { return true }
        return false
      }
      if isNotifyingObservers && !hasPendingConfigure {
        let targetStore = storeStorage
        lock.unlock()
        targetStore.setLanguage(language)
        return
      }
      pendingEvents.append(.setLanguage(language))
      lock.unlock()
      return
    }
    let targetStore = storeStorage
    lock.unlock()

    targetStore.setLanguage(language)
  }

  /// Registers a callback invoked whenever the language changes via the bridge.
  @discardableResult
  public func addObserver(_ observer: @escaping @Sendable (AppLanguage) -> Void) -> UUID {
    let id = UUID()
    lock.lock()
    observers.append((id: id, observer: observer))
    lock.unlock()
    return id
  }

  /// Removes a previously registered observer.
  public func removeObserver(_ id: UUID) {
    lock.lock()
    observers.removeAll { $0.id == id }
    lock.unlock()
  }

  /// Resolves a localized string via the active store.
  public func localizedString(
    forKey key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil
  ) -> String {
    store.localizedString(
      forKey: key,
      defaultValue: defaultValue,
      table: table,
      bundle: bundle
    )
  }

  /// Resolves and formats a localized string using portable `LocalizationArg` values.
  public func localizedString(
    forKey key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil,
    arguments: [LocalizationArg]
  ) -> String {
    store.localizedString(
      forKey: key,
      defaultValue: defaultValue,
      table: table,
      bundle: bundle,
      arguments: arguments
    )
  }

  #if !CROSS_SWIFTUI_ZERO_FOUNDATION && !CROSS_SWIFTUI_ESSENTIALS
    /// Resolves and formats a localized string using Foundation `CVarArg` formatting.
    public func localizedString(
      forKey key: String,
      defaultValue: String? = nil,
      table: String? = nil,
      bundle: Bundle? = nil,
      arguments: [CVarArg]
    ) -> String {
      store.localizedString(
        forKey: key,
        defaultValue: defaultValue,
        table: table,
        bundle: bundle,
        arguments: arguments
      )
    }
  #endif
}

// MARK: - L10n (C14)

/// Concise static facade for application localization backed by `AppLocalizationBridge.shared`.
public enum L10n {
  /// The active `LocalizationStore`.
  public static var store: LocalizationStore {
    AppLocalizationBridge.shared.store
  }

  /// The active `AppLanguage`.
  public static var language: AppLanguage {
    get { AppLocalizationBridge.shared.currentLanguage }
    set { AppLocalizationBridge.shared.setLanguage(newValue) }
  }

  /// The active Foundation `Locale`.
  public static var locale: Locale {
    AppLocalizationBridge.shared.currentLocale
  }

  /// Resolves a localized string for `key`.
  public static func tr(
    _ key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil
  ) -> String {
    AppLocalizationBridge.shared.localizedString(
      forKey: key,
      defaultValue: defaultValue,
      table: table,
      bundle: bundle
    )
  }

  /// Resolves and formats a localized string using portable `LocalizationArg` values.
  public static func tr(
    _ key: String,
    defaultValue: String? = nil,
    table: String? = nil,
    bundle: Bundle? = nil,
    arguments: [LocalizationArg]
  ) -> String {
    AppLocalizationBridge.shared.localizedString(
      forKey: key,
      defaultValue: defaultValue,
      table: table,
      bundle: bundle,
      arguments: arguments
    )
  }

  #if !CROSS_SWIFTUI_ZERO_FOUNDATION && !CROSS_SWIFTUI_ESSENTIALS
    /// Resolves and formats a localized string using Foundation `CVarArg` formatting.
    public static func tr(
      _ key: String,
      defaultValue: String? = nil,
      table: String? = nil,
      bundle: Bundle? = nil,
      _ arguments: CVarArg...
    ) -> String {
      AppLocalizationBridge.shared.localizedString(
        forKey: key,
        defaultValue: defaultValue,
        table: table,
        bundle: bundle,
        arguments: arguments
      )
    }
  #endif
}
