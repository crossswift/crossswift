#if CROSS_SWIFTUI_ZERO_FOUNDATION || (CROSS_SWIFTUI_ESSENTIALS && (os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)))
#if os(Windows)
  import WinSDK
#elseif os(Linux)
  import FoundationEssentials
#endif

/// FoundationEssentials alone replaces even explicit locale identifiers with en_001.
/// Keep the identifier intact from the SwiftUI environment through date rendering.
public struct Locale: Equatable, Hashable, Codable, Sendable {
  public struct Language: Equatable, Hashable, Sendable {
    public struct LanguageCode: Equatable, Hashable, Sendable {
      public let identifier: String
      public init(_ identifier: String) { self.identifier = identifier }
    }
    public let languageCode: LanguageCode?
    public init(identifier: String) {
      let base = identifier.split(whereSeparator: { $0 == "_" || $0 == "-" }).first.map(String.init)
      self.languageCode = base.map(LanguageCode.init)
    }
  }

  public let identifier: String
  public static var current: Locale {
    #if os(Windows)
      var name = [WCHAR](repeating: 0, count: 85)
      let count = GetUserDefaultLocaleName(&name, Int32(name.count))
      if count > 1 {
        return Locale(identifier: String(decoding: name.prefix(Int(count) - 1), as: UTF16.self))
      }
    #elseif os(Linux)
      let environment = ProcessInfo.processInfo.environment
      for key in ["LC_ALL", "LC_TIME", "LANG"] {
        guard let value = environment[key], !value.isEmpty else { continue }
        let id = String(value.prefix { $0 != "." && $0 != "@" })
        if id == "C" || id == "POSIX" { break }
        if !id.isEmpty { return Locale(identifier: id) }
      }
    #endif
    return Locale(identifier: "en_US")
  }
  public static var autoupdatingCurrent: Locale { .current }

  public static var preferredLanguages: [String] {
    if let saved = UserDefaults.standard.stringArray(forKey: "AppleLanguages"), !saved.isEmpty {
      return saved
    }
    #if os(Linux)
      let environment = ProcessInfo.processInfo.environment
      for key in ["LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"] {
        guard let value = environment[key], !value.isEmpty else { continue }
        let languages = value.split(separator: ":").compactMap { entry -> String? in
          let id = String(entry.prefix { $0 != "." && $0 != "@" })
          guard !id.isEmpty, id != "C", id != "POSIX" else { return nil }
          return id.replacingOccurrences(of: "_", with: "-")
        }
        if !languages.isEmpty { return languages }
      }
    #endif
    return [current.identifier]
  }

  public init(identifier: String) {
    self.identifier = identifier
  }

  public var language: Language { Language(identifier: identifier) }
  public var languageCode: String? { language.languageCode?.identifier }
  public var regionCode: String? {
    let parts = identifier.split(whereSeparator: { $0 == "_" || $0 == "-" })
    return parts.count >= 2 ? String(parts[1]) : nil
  }
}
#endif
