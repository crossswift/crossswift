/// Parses Xcode `.xcstrings` JSON catalogs at runtime so `String(localized:)`,
/// `LocalizedStringResource`, and `Text("literal")` resolve translations and
/// plural variations on Windows and Linux with zero build-time asset compilation.
public final class XCStringsCatalog: @unchecked Sendable {
  public static let shared = XCStringsCatalog()

  private let lock = NSLock()
  private var sourceLanguage: String = "en"
  private var entries: [String: Entry] = [:]
  private var tables: [String: [String: Entry]] = [:]
  private var availableLanguages: [String] = []
  private var languageOverride: String?
  private var latchedLaunchLanguage: String?
  private var systemLanguagesHook: (@Sendable () -> [String])?
  private var didAttemptAutoBootstrap = false

  struct PluralSet {
    var zero: String?
    var one: String?
    var two: String?
    var few: String?
    var many: String?
    var other: String?
  }

  struct LocalizationUnit {
    var value: String?
    var plural: PluralSet?
  }

  struct Entry {
    var localizations: [String: LocalizationUnit] = [:]
  }

  public init() {}

  deinit {
    Self.cacheLock.lock()
    Self.cachedDefaultPrefs.removeValue(forKey: ObjectIdentifier(self))
    Self.cacheLock.unlock()
  }

  private static let cacheLock = NSLock()
  nonisolated(unsafe) private static var cachedDefaultPrefs: [ObjectIdentifier: [String]] = [:]
  nonisolated(unsafe) private static var cachedCandidates: [String: [String]] = [:]

  private func invalidateLookupCaches() {
    Self.cacheLock.lock()
    Self.cachedDefaultPrefs.removeValue(forKey: ObjectIdentifier(self))
    Self.cachedCandidates.removeAll()
    Self.cacheLock.unlock()
  }

  public var preferredLanguage: String? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return languageOverride
    }
    set {
      lock.lock()
      languageOverride = newValue
      lock.unlock()
      if self === XCStringsCatalog.shared {
        BundleLocalizationResolver.shared.preferredLanguage = newValue
      }
      invalidateLookupCaches()
    }
  }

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
      if self === XCStringsCatalog.shared {
        BundleLocalizationResolver.shared.systemLanguagesProvider = newValue
      }
      invalidateLookupCaches()
    }
  }

  public var localizations: [String] {
    ensureBootstrappedIfNeeded()
    lock.lock()
    defer { lock.unlock() }
    return availableLanguages.isEmpty ? [sourceLanguage] : availableLanguages
  }

  public var activeLaunchLanguage: String {
    ensureBootstrappedIfNeeded()
    lock.lock()
    let override = languageOverride
    let latched = latchedLaunchLanguage
    let src = sourceLanguage
    let locs = availableLanguages.isEmpty ? [sourceLanguage] : availableLanguages
    let hook = systemLanguagesHook
    lock.unlock()

    if let override, !override.isEmpty {
      return Self.preferredLocalizations(from: locs, forPreferences: [override]).first ?? override
    }
    if let latched, !latched.isEmpty {
      return latched
    }
    let prefs = Self.effectiveUserPreferences(systemHook: hook)
    return Self.preferredLocalizations(from: locs, forPreferences: prefs).first ?? src
  }

  public func latchLaunchLanguageIfNeeded() {
    ensureBootstrappedIfNeeded()
    lock.lock()
    if latchedLaunchLanguage != nil {
      lock.unlock()
      return
    }
    let locs = availableLanguages.isEmpty ? [sourceLanguage] : availableLanguages
    let src = sourceLanguage
    let hook = systemLanguagesHook
    lock.unlock()

    let prefs = Self.effectiveUserPreferences(systemHook: hook)
    let matched = Self.preferredLocalizations(from: locs, forPreferences: prefs).first ?? src
    lock.lock()
    if latchedLaunchLanguage == nil {
      latchedLaunchLanguage = matched
    }
    lock.unlock()
  }

  private func ensureBootstrappedIfNeeded() {
    guard self === XCStringsCatalog.shared else { return }
    lock.lock()
    let shouldTry = !didAttemptAutoBootstrap && entries.isEmpty
    if shouldTry {
      didAttemptAutoBootstrap = true
    }
    lock.unlock()
    guard shouldTry else { return }

    let fm = FileManager.default
    let exeDir = URL(fileURLWithPath: CommandLine.arguments.first ?? ".").deletingLastPathComponent()
    let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
    var roots: [URL] = []
    if let configured = BundleLocalizationResolver.shared.configuredMainBundleURL {
      roots.append(configured)
    }
    if let mainRes = Bundle.main.resourceURL {
      roots.append(mainRes)
    }
    roots.append(Bundle.main.bundleURL)
    roots.append(exeDir)
    roots.append(cwd)
    var cursor = exeDir
    for _ in 0..<4 {
      cursor = cursor.deletingLastPathComponent()
      roots.append(cursor)
    }
    var seenPaths: Set<String> = []
    for root in roots {
      let candidateDirs = [
        root.appendingPathComponent("Contents/Resources"),
        root.appendingPathComponent("Resources"),
        root,
      ]
      var loadedAny = false
      for resDir in candidateDirs {
        let key = BundleLocalizationResolver.normalizePath(resDir.path)
        guard seenPaths.insert(key).inserted else { continue }
        let infoCat = resDir.appendingPathComponent("InfoPlist.xcstrings")
        let mainCat = resDir.appendingPathComponent("Localizable.xcstrings")
        if fm.fileExists(atPath: infoCat.path), let data = try? Data(contentsOf: infoCat) {
          loadedAny = load(data: data, merge: true) || loadedAny
        }
        if fm.fileExists(atPath: mainCat.path), let data = try? Data(contentsOf: mainCat) {
          loadedAny = load(data: data, merge: true) || loadedAny
        }
        if loadLprojStrings(in: resDir) {
          loadedAny = true
        }
      }
      if loadedAny {
        break
      }
    }
  }

  /// Registers pre-parsed `.strings` entries for a given table and language.
  public func loadStringsTable(
    _ pairs: [String: String],
    tableName: String = "Localizable",
    language: String
  ) {
    guard !pairs.isEmpty, !language.isEmpty else { return }
    let resolvedTable = tableName.isEmpty ? "Localizable" : tableName
    let isDefaultTable = (resolvedTable == "Localizable" || resolvedTable == "InfoPlist")
    lock.lock()
    for (k, v) in pairs {
      var tableEntry = self.tables[resolvedTable]?[k] ?? Entry()
      tableEntry.localizations[language] = LocalizationUnit(value: v)
      self.tables[resolvedTable, default: [:]][k] = tableEntry
      if isDefaultTable {
        var mainEntry = self.entries[k] ?? Entry()
        mainEntry.localizations[language] = LocalizationUnit(value: v)
        self.entries[k] = mainEntry
      }
    }
    let src = self.sourceLanguage
    let combined = Set(self.availableLanguages).union([language])
    self.availableLanguages = [src] + combined.filter { $0 != src }.sorted()
    lock.unlock()
    invalidateLookupCaches()
  }

  @discardableResult
  private func loadLprojStrings(in resourcesDir: URL) -> Bool {
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(atPath: resourcesDir.path) else {
      return false
    }
    var loadedAny = false
    var mergedEntries: [String: Entry] = [:]
    var mergedTables: [String: [String: Entry]] = [:]
    var langSet = Set<String>()

    for item in items where item.lowercased().hasSuffix(".lproj") {
      let lang = String(item.dropLast(".lproj".count))
      guard !lang.isEmpty else { continue }
      let lprojDir = resourcesDir.appendingPathComponent(item)
      guard let files = try? fm.contentsOfDirectory(atPath: lprojDir.path) else { continue }
      for file in files where file.lowercased().hasSuffix(".strings") {
        let tableName = String(file.dropLast(".strings".count))
        let fileURL = lprojDir.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: fileURL),
              let pairs = StringsFileParser.parse(data: data),
              !pairs.isEmpty
        else { continue }
        loadedAny = true
        langSet.insert(lang)
        let isDefaultTable = (tableName == "Localizable" || tableName == "InfoPlist")
        for (k, v) in pairs {
          var tableEntry = mergedTables[tableName]?[k] ?? Entry()
          tableEntry.localizations[lang] = LocalizationUnit(value: v)
          mergedTables[tableName, default: [:]][k] = tableEntry
          if isDefaultTable {
            var mainEntry = mergedEntries[k] ?? Entry()
            mainEntry.localizations[lang] = LocalizationUnit(value: v)
            mergedEntries[k] = mainEntry
          }
        }
      }
    }

    guard loadedAny else { return false }
    lock.lock()
    for (k, entry) in mergedEntries {
      var existing = self.entries[k] ?? Entry()
      for (lang, unit) in entry.localizations {
        existing.localizations[lang] = unit
      }
      self.entries[k] = existing
    }
    for (tableName, tbl) in mergedTables {
      for (k, entry) in tbl {
        var existing = self.tables[tableName]?[k] ?? Entry()
        for (lang, unit) in entry.localizations {
          existing.localizations[lang] = unit
        }
        self.tables[tableName, default: [:]][k] = existing
      }
    }
    let src = self.sourceLanguage
    let combined = Set(self.availableLanguages).union(langSet)
    self.availableLanguages = [src] + combined.filter { $0 != src }.sorted()
    lock.unlock()
    invalidateLookupCaches()
    return true
  }

  public func reset() {
    lock.lock()
    sourceLanguage = "en"
    entries.removeAll()
    tables.removeAll()
    availableLanguages.removeAll()
    didAttemptAutoBootstrap = true
    lock.unlock()
    invalidateLookupCaches()
  }

  @discardableResult
  public func load(from url: URL) -> Bool {
    guard let data = try? Data(contentsOf: url) else {
      return false
    }
    return load(data: data, merge: false)
  }

  @discardableResult
  public func load(data: Data, merge: Bool = false) -> Bool {
    guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let stringsDict = root["strings"] as? [String: Any]
    else {
      return false
    }
    let srcLang = (root["sourceLanguage"] as? String) ?? "en"
    var parsed: [String: Entry] = [:]
    parsed.reserveCapacity(stringsDict.count)
    var langSet: Set<String> = [srcLang]

    for (key, rawEntry) in stringsDict {
      guard let entryDict = rawEntry as? [String: Any],
            let locsDict = entryDict["localizations"] as? [String: Any]
      else {
        continue
      }
      var entry = Entry()
      for (lang, rawLoc) in locsDict {
        guard let locDict = rawLoc as? [String: Any] else { continue }
        langSet.insert(lang)
        var unit = LocalizationUnit()
        if let su = locDict["stringUnit"] as? [String: Any],
           let val = su["value"] as? String
        {
          unit.value = val
        }
        if let vars = locDict["variations"] as? [String: Any],
           let pluralDict = vars["plural"] as? [String: Any]
        {
          var ps = PluralSet()
          func extract(_ form: String) -> String? {
            guard let f = pluralDict[form] as? [String: Any],
                  let su = f["stringUnit"] as? [String: Any]
            else { return nil }
            return su["value"] as? String
          }
          ps.zero = extract("zero")
          ps.one = extract("one")
          ps.two = extract("two")
          ps.few = extract("few")
          ps.many = extract("many")
          ps.other = extract("other")
          unit.plural = ps
        }
        entry.localizations[lang] = unit
      }
      parsed[key] = entry
    }

    lock.lock()
    self.sourceLanguage = srcLang
    if merge {
      for (key, entry) in parsed {
        self.entries[key] = entry
      }
      let combined = Set(self.availableLanguages).union(langSet)
      self.availableLanguages = [srcLang] + combined.filter { $0 != srcLang }.sorted()
    } else {
      self.entries = parsed
      self.availableLanguages = [srcLang] + langSet.filter { $0 != srcLang }.sorted()
    }
    lock.unlock()
    return true
  }

  public func resolve(
    key: String,
    tableName: String? = nil,
    defaultValue: String? = nil,
    arguments: [LocalizationArg] = [],
    locale: Locale? = nil,
    forceLocale: Bool = false
  ) -> String {
    let template = lookupTemplate(
      key: key,
      tableName: tableName,
      defaultValue: defaultValue,
      arguments: arguments,
      locale: locale,
      forceLocale: forceLocale
    ) ?? defaultValue ?? key
    guard !arguments.isEmpty else { return template }
    return Self.formatTemplate(template, arguments: arguments)
  }

  private static func readAppleLanguages() -> [String]? {
    if let arr = UserDefaults.standard.stringArray(forKey: "AppleLanguages"), !arr.isEmpty {
      return arr
    }
    if let raw = UserDefaults.standard.object(forKey: "AppleLanguages") as? [Any] {
      let strs = raw.compactMap { $0 as? String }
      if !strs.isEmpty { return strs }
    }
    return nil
  }

  private static func effectiveUserPreferences(systemHook: (@Sendable () -> [String])?) -> [String] {
    if let apple = readAppleLanguages(), !apple.isEmpty {
      return apple
    }
    if let sys = systemHook?(), !sys.isEmpty {
      return sys
    }
    return [Locale.current.identifier]
  }

  public static func preferredLocalizations(
    from possibleLocalizations: [String],
    forPreferences preferencesArray: [String]?
  ) -> [String] {
    guard !possibleLocalizations.isEmpty else { return [] }
    let prefs: [String]
    if let preferencesArray {
      prefs = preferencesArray
    } else {
      XCStringsCatalog.shared.lock.lock()
      let hook = XCStringsCatalog.shared.systemLanguagesHook
      XCStringsCatalog.shared.lock.unlock()
      prefs = effectiveUserPreferences(systemHook: hook)
    }

    var matches: [String] = []
    for pref in prefs {
      let forms = expandedLanguageForms(for: pref)
      for form in forms {
        for loc in possibleLocalizations {
          let locNorm = loc.replacingOccurrences(of: "_", with: "-").lowercased()
          let locPrimary = expandedLanguageForms(for: loc).first ?? locNorm
          if locNorm == form || locPrimary == form {
            if !matches.contains(loc) {
              matches.append(loc)
            }
          }
        }
        if !matches.isEmpty {
          break
        }
      }
    }

    if !matches.isEmpty {
      return matches
    }
    if let en = possibleLocalizations.first(where: { $0.lowercased() == "en" }) {
      return [en]
    }
    if let base = possibleLocalizations.first(where: { $0.lowercased() == "base" }) {
      return [base]
    }
    return [possibleLocalizations[0]]
  }

  private static func expandedLanguageForms(for identifier: String) -> [String] {
    let clean = identifier
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "_", with: "-")
    guard !clean.isEmpty else { return [] }
    let lower = clean.lowercased()
    var forms: [String] = []
    func add(_ s: String) {
      if !s.isEmpty && !forms.contains(s) { forms.append(s) }
    }
    add(lower)
    if lower.hasPrefix("zh-hans") || lower == "zh-cn" || lower == "zh-sg" || lower == "zh" {
      add("zh-hans")
      add("zh-cn")
      add("zh")
    } else if lower.hasPrefix("zh-hant") || lower == "zh-tw" || lower == "zh-hk" || lower == "zh-mo" {
      add("zh-hant")
      add("zh-tw")
      add("zh-hk")
      add("zh")
    }
    let parts = lower.split(separator: "-").map(String.init)
    if parts.count >= 2 {
      add("\(parts[0])-\(parts[1])")
    }
    if let base = parts.first {
      add(base)
      if base == "nb" { add("no") }
      if base == "no" { add("nb") }
    }
    return forms
  }

  // Text exposes its default-language content immediately, then renders it
  // again in the current environment. Reuse that interpolation only on two
  // catalog misses. Always check the catalog so later loads and resets work.
  func resolveText(
    _ key: LocalizedStringKey, tableName: String? = nil,
    locale: @autoclosure () -> Locale? = nil, forceLocale: Bool = false, previousFallback: String? = nil
  ) -> (content: String, missing: Bool) {
    let translation = lookupTemplate(key: key.key, tableName: tableName, defaultValue: nil,
      arguments: key.arguments, locale: locale(), forceLocale: forceLocale)
    if translation == nil, let previousFallback { return (previousFallback, true) }
    let template = translation ?? key.key
    let content = key.arguments.isEmpty ? template : Self.formatTemplate(template, arguments: key.arguments)
    return (content, translation == nil)
  }

  private func lookupTemplate(
    key: String,
    tableName: String? = nil,
    defaultValue: String?,
    arguments: [LocalizationArg],
    locale: @autoclosure () -> Locale?,
    forceLocale: Bool = false
  ) -> String? {
    ensureBootstrappedIfNeeded()
    lock.lock()
    let override = languageOverride
    let latched = latchedLaunchLanguage
    let entry: Entry?
    if let tableName, !tableName.isEmpty {
      entry = tables[tableName]?[key] ?? entries[key]
    } else {
      entry = entries[key]
    }
    let src = sourceLanguage
    let hook = systemLanguagesHook
    lock.unlock()

    let fallback = defaultValue ?? key
    guard let entry else { return nil }

    let preferences: [String]
    if let locale = locale(), forceLocale || locale.identifier != Locale.current.identifier {
      preferences = [locale.identifier]
    } else if let override, !override.isEmpty {
      preferences = [override]
    } else if let latched, !latched.isEmpty {
      preferences = [latched]
    } else {
      let selfID = ObjectIdentifier(self)
      Self.cacheLock.lock()
      let cached = Self.cachedDefaultPrefs[selfID]
      Self.cacheLock.unlock()
      if let cached {
        preferences = cached
      } else {
        let resolved = Self.effectiveUserPreferences(systemHook: hook)
        Self.cacheLock.lock()
        Self.cachedDefaultPrefs[selfID] = resolved
        Self.cacheLock.unlock()
        preferences = resolved
      }
    }

    let candKey = preferences.joined(separator: ",") + "|" + src
    Self.cacheLock.lock()
    let cachedCand = Self.cachedCandidates[candKey]
    Self.cacheLock.unlock()
    let candidates: [String]
    if let cachedCand {
      candidates = cachedCand
    } else {
      var built: [String] = []
      for pref in preferences {
        for c in Self.languageCandidates(for: pref, sourceLanguage: src) where !built.contains(c) {
          built.append(c)
        }
      }
      if !built.contains(src) {
        built.append(src)
      }
      Self.cacheLock.lock()
      Self.cachedCandidates[candKey] = built
      Self.cacheLock.unlock()
      candidates = built
    }

    var loweredLocalizations: [String: LocalizationUnit]?
    for candidate in candidates {
      let unit: LocalizationUnit?
      if let direct = entry.localizations[candidate] {
        unit = direct
      } else {
        if loweredLocalizations == nil {
          var map: [String: LocalizationUnit] = [:]
          for (locKey, locVal) in entry.localizations {
            map[BundleLocalizationResolver.normalizeLanguageTag(locKey)] = locVal
          }
          loweredLocalizations = map
        }
        unit = loweredLocalizations?[BundleLocalizationResolver.normalizeLanguageTag(candidate)]
      }
      if let unit {
        if let plural = unit.plural {
          let n = arguments.compactMap(\.numericValue).first ?? 0
          return Self.selectPlural(plural, number: n, language: candidate) ?? unit.value ?? fallback
        }
        if let val = unit.value {
          return val
        }
      }
    }
    return fallback
  }

  private static func languageCandidates(for identifier: String, sourceLanguage: String) -> [String] {
    let normalized = identifier.replacingOccurrences(of: "_", with: "-")
    var list: [String] = [normalized]
    let lower = normalized.lowercased()
    if lower.hasPrefix("zh-hans") || lower == "zh-cn" || lower == "zh-sg" || lower == "zh" {
      if !list.contains("zh-Hans") { list.append("zh-Hans") }
    } else if lower.hasPrefix("zh-hant") || lower == "zh-tw" || lower == "zh-hk" || lower == "zh-mo" {
      if !list.contains("zh-Hant") { list.append("zh-Hant") }
    }
    if let dash = normalized.firstIndex(of: "-") {
      let base = String(normalized[..<dash])
      if !list.contains(base) { list.append(base) }
      if base.lowercased() == "nb" && !list.contains("no") { list.append("no") }
      if base.lowercased() == "no" && !list.contains("nb") { list.append("nb") }
    }
    if !list.contains(sourceLanguage) {
      list.append(sourceLanguage)
    }
    return list
  }

  private static func selectPlural(_ ps: PluralSet, number: Double, language: String) -> String? {
    let absN = abs(number)
    let intN = Int(absN)
    let isInt = abs(absN - Double(intN)) < 1e-9
    if isInt && intN == 0, let z = ps.zero { return z }
    if isInt && intN == 1, let o = ps.one { return o }
    if isInt && intN == 2, let t = ps.two { return t }
    return ps.other ?? ps.many ?? ps.few ?? ps.one
  }

  // The interpolation builders emit sequential %@, %lld and %lf.
  // Leave all translated formats with other directives or non-ASCII
  // grapheme boundaries to the Character parser below.
  private static func simpleFormat(
    _ bytes: UnsafeBufferPointer<UInt8>, arguments: [LocalizationArg]
  ) -> String? {
    guard bytes.allSatisfy({ $0 < 128 }) else { return nil }
    var out = ""
    // Reserving extra space forces even a short caption out of inline storage.
    out.reserveCapacity(bytes.count)
    var start = 0
    var next = 0
    while let marker = bytes[start...].firstIndex(of: UInt8(ascii: "%")) {
      if start < marker { out.append(String(decoding: bytes[start..<marker], as: UTF8.self)) }
      let spec = bytes[(marker + 1)...]
      if spec.first == UInt8(ascii: "%") {
        out.append("%")
        start = marker + 2
        continue
      }
      if spec.first == UInt8(ascii: "@") {
        start = marker + 2
      } else if spec.starts(with: "lld".utf8) {
        start = marker + 4
      } else if spec.starts(with: "lf".utf8) {
        start = marker + 3
      } else {
        return nil
      }
      guard next < arguments.count else { return nil }
      out.append(arguments[next].formattedString)
      next += 1
    }
    if start < bytes.count { out.append(String(decoding: bytes[start...], as: UTF8.self)) }
    return out
  }

  package static func formatTemplate(_ template: String, arguments: [LocalizationArg]) -> String {
    if let result = template.utf8.withContiguousStorageIfAvailable({
      simpleFormat($0, arguments: arguments)
    }), let result { return result }
    var out = ""
    out.reserveCapacity(template.utf8.count + 16)
    var idx = template.startIndex
    var nextSequential = 0

    while idx < template.endIndex {
      // Append a literal run at once. Find a Character boundary, so a
      // percent sign with a combining suffix stays literal.
      let marker = template[idx...].firstIndex(of: "%") ?? template.endIndex
      if marker > idx {
        out.append(contentsOf: template[idx..<marker])
        idx = marker
      }
      if idx == template.endIndex { break }
      let afterPercent = template.index(after: idx)
      guard afterPercent < template.endIndex else {
        out.append("%")
        break
      }
      if template[afterPercent] == "%" {
        out.append("%")
        idx = template.index(after: afterPercent)
        continue
      }

      var scan = afterPercent
      // Optional positional index e.g. %1$@, %2$lld
      var explicitPos: Int?
      var digits = ""
      while scan < template.endIndex, template[scan].isWholeNumber {
        digits.append(template[scan])
        scan = template.index(after: scan)
      }
      if !digits.isEmpty, scan < template.endIndex, template[scan] == "$" {
        explicitPos = (Int(digits) ?? 1) - 1
        scan = template.index(after: scan)
      } else {
        scan = afterPercent
      }

      // Precision / length modifiers (., numbers, l, ll, z, h)
      var precisionDigits = ""
      if scan < template.endIndex, template[scan] == "." {
        scan = template.index(after: scan)
        while scan < template.endIndex, template[scan].isWholeNumber {
          precisionDigits.append(template[scan])
          scan = template.index(after: scan)
        }
      }
      while scan < template.endIndex, "lhztqL".contains(template[scan]) {
        scan = template.index(after: scan)
      }
      guard scan < template.endIndex else {
        out.append(contentsOf: template[idx...])
        break
      }

      let spec = template[scan]
      let argIndex = explicitPos ?? nextSequential
      if explicitPos == nil { nextSequential += 1 }

      if arguments.indices.contains(argIndex) {
        let arg = arguments[argIndex]
        if (spec == "f" || spec == "F"), let prec = Int(precisionDigits), let num = arg.numericValue {
          out.append(Self.formatFixedPrecision(num, precision: max(0, min(prec, 12))))
        } else {
          out.append(arg.formattedString)
        }
      }
      idx = template.index(after: scan)
    }
    return out
  }

  private static func formatFixedPrecision(_ value: Double, precision: Int) -> String {
    guard value.isFinite else { return String(value) }
    if precision == 0 {
      return String(Int(value.rounded()))
    }
    var factor = 1.0
    for _ in 0..<precision { factor *= 10.0 }
    let rounded = (value * factor).rounded() / factor
    let negative = rounded < 0 || (rounded == 0 && value.sign == .minus)
    let absVal = abs(rounded)
    let whole = Int64(absVal)
    let frac = Int64(((absVal - Double(whole)) * factor).rounded())
    var fracStr = String(frac)
    while fracStr.count < precision { fracStr = "0" + fracStr }
    if fracStr.count > precision { fracStr = String(fracStr.prefix(precision)) }
    return "\(negative ? "-" : "")\(whole).\(fracStr)"
  }
}

public enum LocalizationArg: Hashable, Sendable {
  case string(String)
  case int(Int64)
  case uint(UInt64)
  case double(Double)

  public var formattedString: String {
    switch self {
    case .string(let s): return s
    case .int(let v): return String(v)
    case .uint(let v): return String(v)
    case .double(let d):
      if abs(d.rounded() - d) < 1e-9 { return String(Int64(d)) }
      return String(d)
    }
  }

  public var numericValue: Double? {
    switch self {
    case .string: return nil
    case .int(let v): return Double(v)
    case .uint(let v): return Double(v)
    case .double(let d): return d
    }
  }
}

// Avoid a Foundation replacement for literal fragments that need no escaping.
private func escapedLocalizationLiteral(_ literal: String) -> String {
  guard literal.utf8.contains(UInt8(ascii: "%")) else { return literal }
  return literal.replacingOccurrences(of: "%", with: "%%")
}

// MARK: - Foundation String(localized:) & LocalizedStringResource Shims on Non-Darwin

#if !(os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS))
  extension String {
    public struct LocalizationValue: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Hashable, Sendable {
      public struct StringInterpolation: StringInterpolationProtocol, Sendable {
        package var key: String = ""
        package var arguments: [LocalizationArg] = []

        public init(literalCapacity: Int, interpolationCount: Int) {
          key.reserveCapacity(literalCapacity + interpolationCount * 4)
          arguments.reserveCapacity(interpolationCount)
        }

        public mutating func appendLiteral(_ literal: String) {
          key.append(escapedLocalizationLiteral(literal))
        }

        public mutating func appendInterpolation(_ value: String) {
          key.append("%@")
          arguments.append(.string(value))
        }

        public mutating func appendInterpolation<S: StringProtocol>(_ value: S) {
          key.append("%@")
          arguments.append(.string(String(value)))
        }

        public mutating func appendInterpolation(_ value: Int) {
          key.append("%lld")
          arguments.append(.int(Int64(value)))
        }

        public mutating func appendInterpolation(_ value: Int64) {
          key.append("%lld")
          arguments.append(.int(value))
        }

        public mutating func appendInterpolation(_ value: Int32) {
          key.append("%d")
          arguments.append(.int(Int64(value)))
        }

        public mutating func appendInterpolation(_ value: UInt) {
          key.append("%llu")
          arguments.append(.uint(UInt64(value)))
        }

        public mutating func appendInterpolation(_ value: Double) {
          key.append("%lf")
          arguments.append(.double(value))
        }

        public mutating func appendInterpolation(_ value: Float) {
          key.append("%f")
          arguments.append(.double(Double(value)))
        }

        #if !CROSS_SWIFTUI_ESSENTIALS
        public mutating func appendInterpolation(_ value: CGFloat) {
          key.append("%lf")
          arguments.append(.double(Double(value)))
        }
        #endif

        public mutating func appendInterpolation<T: CustomStringConvertible>(_ value: T) {
          key.append("%@")
          arguments.append(.string(value.description))
        }

        public mutating func appendInterpolation<F: FormatStyle>(
          _ input: F.FormatInput, format: F
        ) where F.FormatOutput == String {
          key.append("%@")
          arguments.append(.string(format.format(input)))
        }

        public mutating func appendInterpolation(_ subject: Any, formatter: Formatter) {
          key.append("%@")
          arguments.append(.string(formatter.string(for: subject) ?? ""))
        }
      }

      package let key: String
      package let arguments: [LocalizationArg]

      public init(_ value: String) {
        self.key = value
        self.arguments = []
      }

      public init(stringLiteral value: String) {
        self.key = value
        self.arguments = []
      }

      public init(stringInterpolation: StringInterpolation) {
        self.key = stringInterpolation.key
        self.arguments = stringInterpolation.arguments
      }
    }

    public init(
      localized keyAndValue: LocalizationValue,
      table: String? = nil,
      bundle: Bundle? = nil,
      locale: Locale = .current,
      comment: StaticString? = nil
    ) {
      self = XCStringsCatalog.shared.resolve(
        key: keyAndValue.key,
        arguments: keyAndValue.arguments,
        locale: locale
      )
    }

    public init(
      localized key: StaticString,
      defaultValue: LocalizationValue,
      table: String? = nil,
      bundle: Bundle? = nil,
      locale: Locale = .current,
      comment: StaticString? = nil
    ) {
      let keyStr = key.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }
      let defStr = XCStringsCatalog.formatTemplate(defaultValue.key, arguments: defaultValue.arguments)
      self = XCStringsCatalog.shared.resolve(
        key: keyStr,
        defaultValue: defStr,
        arguments: defaultValue.arguments,
        locale: locale
      )
    }

    public init(localized resource: LocalizedStringResource) {
      let defStr = resource.defaultValue.map {
        XCStringsCatalog.formatTemplate($0.key, arguments: $0.arguments)
      }
      self = XCStringsCatalog.shared.resolve(
        key: resource.key,
        defaultValue: defStr,
        arguments: resource.defaultValue?.arguments ?? [],
        locale: resource.locale
      )
    }
  }

  public struct LocalizedStringResource: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Hashable, Sendable {
    public typealias StringInterpolation = String.LocalizationValue.StringInterpolation

    public enum BundleDescription: Hashable, Sendable {
      case main
      case forClass(AnyClass)
      case atURL(URL)

      public static func == (lhs: BundleDescription, rhs: BundleDescription) -> Bool {
        switch (lhs, rhs) {
        case (.main, .main): return true
        case (.atURL(let a), .atURL(let b)): return a == b
        case (.forClass(let a), .forClass(let b)): return ObjectIdentifier(a) == ObjectIdentifier(b)
        default: return false
        }
      }

      public func hash(into hasher: inout Hasher) {
        switch self {
        case .main: hasher.combine(0)
        case .atURL(let u): hasher.combine(u)
        case .forClass(let c): hasher.combine(ObjectIdentifier(c))
        }
      }
    }

    public let key: String
    public let defaultValue: String.LocalizationValue?
    public let table: String?
    public var locale: Locale
    public let bundle: BundleDescription

    public init(
      _ keyAndValue: String.LocalizationValue,
      table: String? = nil,
      locale: Locale = .current,
      bundle: BundleDescription = .main,
      comment: StaticString? = nil
    ) {
      self.key = keyAndValue.key
      self.defaultValue = keyAndValue
      self.table = table
      self.locale = locale
      self.bundle = bundle
    }

    public init(
      _ key: StaticString,
      defaultValue: String.LocalizationValue,
      table: String? = nil,
      locale: Locale = .current,
      bundle: BundleDescription = .main,
      comment: StaticString? = nil
    ) {
      self.key = key.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }
      self.defaultValue = defaultValue
      self.table = table
      self.locale = locale
      self.bundle = bundle
    }

    public init(stringLiteral value: String) {
      self.init(String.LocalizationValue(stringLiteral: value))
    }

    public init(stringInterpolation: StringInterpolation) {
      self.init(String.LocalizationValue(stringInterpolation: stringInterpolation))
    }
  }
#endif

// MARK: - SwiftUI LocalizedStringKey

public struct LocalizedStringKey: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Equatable, Sendable {
  public struct StringInterpolation: StringInterpolationProtocol, Sendable {
    var key: String = ""
    var arguments: [LocalizationArg] = []

    public init(literalCapacity: Int, interpolationCount: Int) {
      key.reserveCapacity(literalCapacity + interpolationCount * 4)
      arguments.reserveCapacity(interpolationCount)
    }

    public mutating func appendLiteral(_ literal: String) {
      key.append(escapedLocalizationLiteral(literal))
    }

    public mutating func appendInterpolation(_ value: String) {
      key.append("%@")
      arguments.append(.string(value))
    }

    public mutating func appendInterpolation<S: StringProtocol>(_ value: S) {
      key.append("%@")
      arguments.append(.string(String(value)))
    }

    public mutating func appendInterpolation(_ value: Int) {
      key.append("%lld")
      arguments.append(.int(Int64(value)))
    }

    public mutating func appendInterpolation(_ value: Int64) {
      key.append("%lld")
      arguments.append(.int(value))
    }

    public mutating func appendInterpolation(_ value: Double) {
      key.append("%lf")
      arguments.append(.double(value))
    }

    #if !CROSS_SWIFTUI_ESSENTIALS
    public mutating func appendInterpolation(_ value: CGFloat) {
      key.append("%lf")
      arguments.append(.double(Double(value)))
    }
    #endif

    public mutating func appendInterpolation<T: CustomStringConvertible>(_ value: T) {
      key.append("%@")
      arguments.append(.string(value.description))
    }

    public mutating func appendInterpolation<F: FormatStyle>(
      _ input: F.FormatInput, format: F
    ) where F.FormatOutput == String {
      key.append("%@")
      arguments.append(.string(format.format(input)))
    }

    public mutating func appendInterpolation(_ subject: Any, formatter: Formatter) {
      key.append("%@")
      arguments.append(.string(formatter.string(for: subject) ?? ""))
    }

    public mutating func appendInterpolation(_ text: Text) {
      key.append("%@")
      arguments.append(.string(text.content))
    }

    public mutating func appendInterpolation(_ date: Date, style: Text.DateStyle) {
      key.append("%@")
      arguments.append(.string(Text(date, style: style).content))
    }
  }

  let key: String
  let arguments: [LocalizationArg]

  public init(_ value: String) {
    self.key = value
    self.arguments = []
  }

  public init(stringLiteral value: String) {
    self.key = value
    self.arguments = []
  }

  public init(stringInterpolation: StringInterpolation) {
    self.key = stringInterpolation.key
    self.arguments = stringInterpolation.arguments
  }

  package func resolved(
    tableName: String? = nil,
    locale: Locale? = nil,
    forceLocale: Bool = false
  ) -> String {
    XCStringsCatalog.shared.resolve(
      key: key,
      tableName: tableName,
      arguments: arguments,
      locale: locale,
      forceLocale: forceLocale
    )
  }
}

#if !(os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS))
  extension Date {
    public static var currentDate: Date { Date() }
  }

  public enum SystemFormatStyle {
    public struct DateReference: FormatStyle, Codable, Equatable, Hashable, Sendable {
      public enum Field: String, Codable, Hashable, Sendable {
        case year, month, week, day, hour, minute, second
      }

      public let referenceDate: Date
      public let allowedFields: Set<Field>
      public let maxFieldCount: Int

      public init(
        to referenceDate: Date,
        allowedFields: Set<Field> = [.year, .month, .week, .day, .hour, .minute, .second],
        maxFieldCount: Int = 1
      ) {
        self.referenceDate = referenceDate
        self.allowedFields = allowedFields
        self.maxFieldCount = maxFieldCount
      }

      public static func reference(
        to date: Date,
        allowedFields: Set<Field> = [.year, .month, .week, .day, .hour, .minute, .second],
        maxFieldCount: Int = 1
      ) -> DateReference {
        DateReference(to: date, allowedFields: allowedFields, maxFieldCount: maxFieldCount)
      }

      public func format(_ value: Date) -> String {
        let elapsed = max(0, value.timeIntervalSince(referenceDate))
        if elapsed < 60 { return "just now" }
        let minutes = Int(elapsed / 60)
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        return "\(days)d ago"
      }
    }
  }
#endif
