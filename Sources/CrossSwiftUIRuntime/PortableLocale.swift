#if CROSS_SWIFTUI_ZERO_FOUNDATION || (CROSS_SWIFTUI_ESSENTIALS && (os(Windows) || os(WASI) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)))
#if os(Windows)
  import WinSDK
#elseif os(Linux) && !CROSS_SWIFTUI_ZERO_FOUNDATION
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

  private static let hostLanguagesLock = NSLock()
  nonisolated(unsafe) private static var _hostPreferredLanguagesProvider: (@Sendable () -> [String])?

  /// Platform host hook (e.g. WASI `navigator.languages`) supplying OS preferred languages.
  public static var hostPreferredLanguagesProvider: (@Sendable () -> [String])? {
    get {
      hostLanguagesLock.lock()
      defer { hostLanguagesLock.unlock() }
      return _hostPreferredLanguagesProvider
    }
    set {
      hostLanguagesLock.lock()
      _hostPreferredLanguagesProvider = newValue
      hostLanguagesLock.unlock()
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
    #elseif os(WASI)
      if let hostFirst = hostPreferredLanguagesProvider?().first, !hostFirst.isEmpty {
        return Locale(identifier: hostFirst)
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
    #if os(WASI)
      if let hostLangs = hostPreferredLanguagesProvider?(), !hostLangs.isEmpty {
        return hostLangs
      }
    #elseif os(Linux)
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

  public struct Currency: Equatable, Hashable, Codable, Sendable {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public static var isoCurrencies: [Currency] {
      Locale.commonISOCurrencyCodes.map(Currency.init)
    }
  }

  public static let commonISOCurrencyCodes: [String] = [
    "AED", "AFN", "ALL", "AMD", "ANG", "AOA", "ARS", "AUD", "AWG", "AZN", "BAM", "BBD",
    "BDT", "BGN", "BHD", "BIF", "BMD", "BND", "BOB", "BRL", "BSD", "BTN", "BWP", "BYN",
    "BZD", "CAD", "CDF", "CHF", "CLP", "CNY", "COP", "CRC", "CUP", "CVE", "CZK", "DJF",
    "DKK", "DOP", "DZD", "EGP", "ERN", "ETB", "EUR", "FJD", "FKP", "GBP", "GEL", "GHS",
    "GIP", "GMD", "GNF", "GTQ", "GYD", "HKD", "HNL", "HRK", "HTG", "HUF", "IDR", "ILS",
    "INR", "IQD", "IRR", "ISK", "JMD", "JOD", "JPY", "KES", "KGS", "KHR", "KMF", "KPW",
    "KRW", "KWD", "KYD", "KZT", "LAK", "LBP", "LKR", "LRD", "LSL", "LYD", "MAD", "MDL",
    "MGA", "MKD", "MMK", "MNT", "MOP", "MRU", "MUR", "MVR", "MWK", "MXN", "MYR", "MZN",
    "NAD", "NGN", "NIO", "NOK", "NPR", "NZD", "OMR", "PAB", "PEN", "PGK", "PHP", "PKR",
    "PLN", "PYG", "QAR", "RON", "RSD", "RUB", "RWF", "SAR", "SBD", "SCR", "SDG", "SEK",
    "SGD", "SHP", "SLE", "SOS", "SRD", "SSP", "STN", "SYP", "SZL", "THB", "TJS", "TMT",
    "TND", "TOP", "TRY", "TTD", "TWD", "TZS", "UAH", "UGX", "USD", "UYU", "UZS", "VES",
    "VND", "VUV", "WST", "XAF", "XCD", "XOF", "XPF", "YER", "ZAR", "ZMW", "ZWL",
  ]

  private static let regionCurrencies: [String: String] = [
    "AE": "AED", "AR": "ARS", "AT": "EUR", "AU": "AUD", "BE": "EUR", "BG": "BGN",
    "BR": "BRL", "CA": "CAD", "CH": "CHF", "CL": "CLP", "CN": "CNY", "CO": "COP",
    "CY": "EUR", "CZ": "CZK", "DE": "EUR", "DK": "DKK", "EE": "EUR", "EG": "EGP",
    "ES": "EUR", "FI": "EUR", "FR": "EUR", "GB": "GBP", "GR": "EUR", "HK": "HKD",
    "HR": "EUR", "HU": "HUF", "ID": "IDR", "IE": "EUR", "IL": "ILS", "IN": "INR",
    "IS": "ISK", "IT": "EUR", "JP": "JPY", "KR": "KRW", "LT": "EUR", "LU": "EUR",
    "LV": "EUR", "MO": "MOP", "MT": "EUR", "MX": "MXN", "MY": "MYR", "NL": "EUR",
    "NO": "NOK", "NZ": "NZD", "PE": "PEN", "PH": "PHP", "PK": "PKR", "PL": "PLN",
    "PT": "EUR", "RO": "RON", "RU": "RUB", "SA": "SAR", "SE": "SEK", "SG": "SGD",
    "SI": "EUR", "SK": "EUR", "TH": "THB", "TR": "TRY", "TW": "TWD", "UA": "UAH",
    "UK": "GBP", "US": "USD", "VN": "VND", "ZA": "ZAR",
  ]

  public var language: Language { Language(identifier: identifier) }
  public var languageCode: String? { language.languageCode?.identifier }
  public var regionCode: String? {
    let base = identifier.split(separator: "@", maxSplits: 1).first.map(String.init) ?? identifier
    let parts = base.split(whereSeparator: { $0 == "_" || $0 == "-" })
    guard parts.count >= 2 else { return nil }
    // Skip ISO 15924 script subtags (4 letters, e.g. zh-Hans-CN -> CN).
    for part in parts.dropFirst() {
      if part.count == 2 || (part.count == 3 && part.allSatisfy(\.isNumber)) {
        return String(part).uppercased()
      }
    }
    return String(parts[1]).uppercased()
  }

  public var currency: Currency? {
    if let at = identifier.firstIndex(of: "@") {
      let tail = identifier[identifier.index(after: at)...]
      for pair in tail.split(separator: ";") {
        let kv = pair.split(separator: "=", maxSplits: 1)
        if kv.count == 2, kv[0].lowercased() == "currency", !kv[1].isEmpty {
          return Currency(String(kv[1]).uppercased())
        }
      }
    }
    guard let region = regionCode, let code = Self.regionCurrencies[region] else { return nil }
    return Currency(code)
  }

  public var currencyCode: String? { currency?.identifier }
}
#endif
