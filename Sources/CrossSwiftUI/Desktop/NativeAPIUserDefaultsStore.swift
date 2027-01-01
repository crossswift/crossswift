#if CROSS_SWIFTUI_ESSENTIALS && !CROSS_SWIFTUI_ZERO_FOUNDATION && !os(WASI) && !CROSS_SWIFTUI_HARMONY && (os(Windows) || os(Linux))
  import CrossSwiftUIRuntime
  import NativeAPI

  /// `UserDefaults` persistence backed by `NativeAPI.Preferences`.
  ///
  /// `Preferences` is a string key/value store whose scope maps to the platform's user domain
  /// (Windows: `HKCU\Software\NativeAPI\Preferences\<scope>`, Linux: XDG config). Each default is
  /// stored as one JSON value (`UserDefaultsValueCoding`) so `String`/`Bool`/`Int`/`Double`/array/
  /// dictionary keep their type. This replaces crossswift's own `%LOCALAPPDATA%\<domain>.plist` /
  /// `~/.config/<domain>.plist` store (`specs/architecture.md` §4.2: no second channel once
  /// Layer 1 provides the capability); `DesktopPreferences` remains only as the fallback for
  /// hosts that link neither `NativeAPI` nor a full Foundation.
  final class NativeAPIUserDefaultsStore: UserDefaultsStore, @unchecked Sendable {
    private let preferences: NativeAPI.Preferences

    /// Opens the store for `suiteName` (nil = the standard suite). Returns nil when the domain
    /// cannot be derived safely or when no `Preferences` instance can be created for the scope.
    static func open(suite suiteName: String?) -> NativeAPIUserDefaultsStore? {
      guard NativeAPI.Preferences.isSupported() else { return nil }
      let process = ProcessInfo.processInfo
      let app = process.processName.isEmpty ? "CrossSwiftApp" : process.processName
      let domain = suiteName?.isEmpty == false ? suiteName! : (Bundle.main.bundleIdentifier ?? app)
      guard !domain.isEmpty, !domain.contains("/"), !domain.contains("\\"), !domain.contains("\0"),
        !domain.contains(":")
      else { return nil }
      guard let preferences = NativeAPI.Preferences.createWithScope(scope(forDomain: domain)) else {
        return nil
      }
      return NativeAPIUserDefaultsStore(preferences: preferences)
    }

    /// `Preferences` builds registry keys and file names from the scope, so it is limited to
    /// characters every platform accepts.
    static func scope(forDomain domain: String) -> String {
      let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
      var scope = "crossswift."
      for scalar in domain.unicodeScalars {
        scope.append(allowed.contains(scalar) ? Character(scalar) : "_")
      }
      return String(scope.prefix(120))
    }

    private init(preferences: NativeAPI.Preferences) {
      self.preferences = preferences
    }

    /// Routes every `UserDefaults` suite through `NativeAPI.Preferences`. A provider that is
    /// already installed wins.
    static func install() {
      guard UserDefaults.storeProvider == nil else { return }
      UserDefaults.storeProvider = { suite in NativeAPIUserDefaultsStore.open(suite: suite) }
    }

    func load() -> [String: Any] {
      var result: [String: Any] = [:]
      for (key, raw) in preferences.all {
        if let value = UserDefaultsValueCoding.decode(raw) { result[key] = value }
      }
      return result
    }

    func persist(_ changes: [String: Any?]) -> Bool {
      var written = true
      for (key, value) in changes {
        guard let value else {
          written = preferences.remove(key) && written
          continue
        }
        guard let encoded = UserDefaultsValueCoding.encode(value) else {
          written = false
          continue
        }
        written = preferences.set(key, value: encoded) && written
      }
      return written
    }
  }
#endif
