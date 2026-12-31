/// Pure-Swift parser for Apple `.strings` files (OpenStep text, XML property list,
/// and `bplist00` binary property list) plus `.lproj` localization discovery and
/// fallback lookup used across Windows, Linux, WASI, and HarmonyOS.
public enum StringsFileParser {
  /// Parses an Apple `.strings` file payload into a key-value dictionary.
  /// Supports `bplist00` binary plists, XML plists, and OpenStep `.strings` text
  /// in UTF-8, UTF-16LE, or UTF-16BE (with or without BOM).
  public static func parse(data: Data) -> [String: String]? {
    let bytes = Array(data)
    if bytes.isEmpty { return [:] }
    if bytes.count >= 8,
       bytes[0] == 0x62, bytes[1] == 0x70, bytes[2] == 0x6C, bytes[3] == 0x69,
       bytes[4] == 0x73, bytes[5] == 0x74, bytes[6] == 0x30, bytes[7] == 0x30
    {
      return parseBinaryPlist(bytes)
    }
    guard let text = decodeText(bytes: bytes) else { return nil }
    let trimmed = text.drop(while: {
      $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" || $0 == "\u{FEFF}"
    })
    if trimmed.hasPrefix("<?xml") || trimmed.hasPrefix("<!DOCTYPE plist") || trimmed.hasPrefix("<plist") {
      if let xml = parseXMLPlist(String(trimmed)) {
        return xml
      }
    }
    return parse(text: text)
  }

  /// Decodes UTF-16 (LE/BE, BOM or heuristic) or UTF-8 bytes into a `String`.
  public static func decodeText(data: Data) -> String? {
    decodeText(bytes: Array(data))
  }

  private static func decodeText(bytes: [UInt8]) -> String? {
    if bytes.isEmpty { return "" }
    // UTF-16LE BOM
    if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0xFE {
      return decodeUTF16(bytes: bytes, start: 2, bigEndian: false)
    }
    // UTF-16BE BOM
    if bytes.count >= 2, bytes[0] == 0xFE, bytes[1] == 0xFF {
      return decodeUTF16(bytes: bytes, start: 2, bigEndian: true)
    }
    // UTF-8 BOM
    if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
      return String(decoding: bytes[3...], as: UTF8.self)
    }
    // Heuristic for BOM-less UTF-16 (even byte count with NULs in alternating lanes)
    if bytes.count >= 4, bytes.count % 2 == 0 {
      let samplePairs = min(bytes.count / 2, 64)
      var evenZeros = 0
      var oddZeros = 0
      for p in 0..<samplePairs {
        if bytes[p * 2] == 0 { evenZeros += 1 }
        if bytes[p * 2 + 1] == 0 { oddZeros += 1 }
      }
      if oddZeros > 0 && evenZeros == 0 && oddZeros * 2 >= samplePairs {
        return decodeUTF16(bytes: bytes, start: 0, bigEndian: false)
      }
      if evenZeros > 0 && oddZeros == 0 && evenZeros * 2 >= samplePairs {
        return decodeUTF16(bytes: bytes, start: 0, bigEndian: true)
      }
    }
    return String(decoding: bytes, as: UTF8.self)
  }

  private static func decodeUTF16(bytes: [UInt8], start: Int, bigEndian: Bool) -> String {
    let count = (bytes.count - start) / 2
    guard count > 0 else { return "" }
    var units: [UInt16] = []
    units.reserveCapacity(count)
    var idx = start
    for _ in 0..<count {
      let b0 = UInt16(bytes[idx])
      let b1 = UInt16(bytes[idx + 1])
      units.append(bigEndian ? ((b0 << 8) | b1) : ((b1 << 8) | b0))
      idx += 2
    }
    return String(decoding: units, as: UTF16.self)
  }

  /// Parses an OpenStep / Apple text `.strings` file into a dictionary.
  public static func parse(text: String) -> [String: String] {
    var result: [String: String] = [:]
    let pairs = parsePairs(text: text)
    result.reserveCapacity(pairs.count)
    for (k, v) in pairs {
      result[k] = v
    }
    return result
  }

  /// Parses an OpenStep / Apple text `.strings` file preserving entry order.
  public static func parsePairs(text: String) -> [(String, String)] {
    var result: [(String, String)] = []
    let chars = Array(text.unicodeScalars)
    let n = chars.count
    var i = 0

    func skipWhitespaceAndComments() {
      while i < n {
        let c = chars[i]
        if c == " " || c == "\t" || c == "\r" || c == "\n" || c == "\u{FEFF}" {
          i += 1
        } else if c == "/" && i + 1 < n && chars[i + 1] == "/" {
          i += 2
          while i < n && chars[i] != "\n" && chars[i] != "\r" { i += 1 }
        } else if c == "/" && i + 1 < n && chars[i + 1] == "*" {
          i += 2
          while i + 1 < n && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
          i = (i + 1 < n) ? (i + 2) : n
        } else {
          break
        }
      }
    }

    func hexDigitValue(_ scalar: UnicodeScalar) -> UInt32? {
      switch scalar.value {
      case 0x30...0x39: return scalar.value - 0x30
      case 0x41...0x46: return scalar.value - 0x41 + 10
      case 0x61...0x66: return scalar.value - 0x61 + 10
      default: return nil
      }
    }

    func octalDigitValue(_ scalar: UnicodeScalar) -> UInt32? {
      guard scalar.value >= 0x30 && scalar.value <= 0x37 else { return nil }
      return scalar.value - 0x30
    }

    func readHex4() -> UInt16? {
      guard i + 4 <= n else { return nil }
      var val: UInt32 = 0
      for offset in 0..<4 {
        guard let d = hexDigitValue(chars[i + offset]) else { return nil }
        val = (val << 4) | d
      }
      i += 4
      return UInt16(val)
    }

    func parseQuotedString() -> String? {
      guard i < n && chars[i] == "\"" else { return nil }
      i += 1
      var out = ""
      while i < n {
        let c = chars[i]
        if c == "\\" {
          i += 1
          guard i < n else { break }
          let esc = chars[i]
          if esc == "\n" {
            i += 1
            continue
          }
          if esc == "\r" {
            i += 1
            if i < n && chars[i] == "\n" { i += 1 }
            continue
          }
          if esc == "U" || esc == "u" {
            i += 1
            if let firstUnit = readHex4() {
              if (0xD800...0xDBFF).contains(firstUnit),
                 i + 6 <= n,
                 chars[i] == "\\",
                 (chars[i + 1] == "U" || chars[i + 1] == "u")
              {
                let saved = i
                i += 2
                if let secondUnit = readHex4(), (0xDC00...0xDFFF).contains(secondUnit) {
                  let high = UInt32(firstUnit - 0xD800)
                  let low = UInt32(secondUnit - 0xDC00)
                  if let scalar = UnicodeScalar(0x10000 + ((high << 10) | low)) {
                    out.unicodeScalars.append(scalar)
                    continue
                  }
                }
                i = saved
              }
              if let scalar = UnicodeScalar(UInt32(firstUnit)) {
                out.unicodeScalars.append(scalar)
              }
            } else {
              out.unicodeScalars.append(esc)
            }
            continue
          }
          if let firstOctal = octalDigitValue(esc) {
            var val = firstOctal
            i += 1
            for _ in 0..<2 {
              if i < n, let nextOctal = octalDigitValue(chars[i]) {
                val = (val << 3) | nextOctal
                i += 1
              } else {
                break
              }
            }
            if let scalar = UnicodeScalar(val & 0xFF) {
              out.unicodeScalars.append(scalar)
            }
            continue
          }
          switch esc {
          case "n": out.append("\n")
          case "r": out.append("\r")
          case "t": out.append("\t")
          case "\"": out.append("\"")
          case "'": out.append("'")
          case "\\": out.append("\\")
          case "a": out.unicodeScalars.append("\u{0007}")
          case "b": out.unicodeScalars.append("\u{0008}")
          case "f": out.unicodeScalars.append("\u{000C}")
          case "v": out.unicodeScalars.append("\u{000B}")
          default: out.unicodeScalars.append(esc)
          }
          i += 1
        } else if c == "\"" {
          i += 1
          return out
        } else {
          out.unicodeScalars.append(c)
          i += 1
        }
      }
      return nil
    }

    func isUnquotedTokenChar(_ c: UnicodeScalar) -> Bool {
      let v = c.value
      return (v >= 0x30 && v <= 0x39)
        || (v >= 0x41 && v <= 0x5A)
        || (v >= 0x61 && v <= 0x7A)
        || c == "_" || c == "." || c == "$" || c == "/" || c == ":" || c == "-"
    }

    func parseStringToken() -> String? {
      guard i < n else { return nil }
      if chars[i] == "\"" {
        return parseQuotedString()
      }
      if isUnquotedTokenChar(chars[i]) {
        let start = i
        while i < n && isUnquotedTokenChar(chars[i]) { i += 1 }
        return String(String.UnicodeScalarView(chars[start..<i]))
      }
      return nil
    }

    while i < n {
      skipWhitespaceAndComments()
      guard i < n else { break }
      guard let key = parseStringToken() else {
        i += 1
        continue
      }
      skipWhitespaceAndComments()
      if i < n && chars[i] == ";" {
        i += 1
        result.append((key, key))
        continue
      }
      guard i < n && chars[i] == "=" else {
        continue
      }
      i += 1
      skipWhitespaceAndComments()
      guard let val = parseStringToken() else {
        continue
      }
      skipWhitespaceAndComments()
      if i < n && chars[i] == ";" { i += 1 }
      result.append((key, val))
    }
    return result
  }

  // MARK: - Binary Plist (bplist00) Dictionary Parser

  private static func parseBinaryPlist(_ bytes: [UInt8]) -> [String: String]? {
    // 8-byte header + 32-byte trailer minimum
    guard bytes.count >= 40 else { return nil }
    let trailerStart = bytes.count - 32
    let offsetIntSize = Int(bytes[trailerStart + 6])
    let objectRefSize = Int(bytes[trailerStart + 7])
    guard (1...8).contains(offsetIntSize), (1...8).contains(objectRefSize) else { return nil }

    func readBEInt(at offset: Int, size: Int) -> Int? {
      guard offset >= 0, size > 0, size <= 8, offset + size <= bytes.count else { return nil }
      var val: UInt64 = 0
      for k in 0..<size {
        val = (val << 8) | UInt64(bytes[offset + k])
      }
      guard val <= UInt64(Int.max) else { return nil }
      return Int(val)
    }

    guard let numObjects = readBEInt(at: trailerStart + 8, size: 8),
          let topObject = readBEInt(at: trailerStart + 16, size: 8),
          let offsetTableOffset = readBEInt(at: trailerStart + 24, size: 8),
          numObjects > 0,
          topObject < numObjects,
          offsetTableOffset >= 8,
          offsetTableOffset <= trailerStart
    else { return nil }

    let (tableBytes, overflow) = numObjects.multipliedReportingOverflow(by: offsetIntSize)
    guard !overflow, offsetTableOffset + tableBytes <= trailerStart else { return nil }

    func objectOffset(at index: Int) -> Int? {
      guard index >= 0 && index < numObjects else { return nil }
      let entryPos = offsetTableOffset + index * offsetIntSize
      guard let off = readBEInt(at: entryPos, size: offsetIntSize),
            off >= 8 && off < offsetTableOffset
      else { return nil }
      return off
    }

    func readLength(nibble: UInt8, cursor: inout Int) -> Int? {
      if nibble < 0x0F { return Int(nibble) }
      guard cursor < offsetTableOffset else { return nil }
      let marker = bytes[cursor]
      cursor += 1
      guard (marker & 0xF0) == 0x10 else { return nil }
      let power = Int(marker & 0x0F)
      guard power <= 3 else { return nil }
      let intSize = 1 << power
      guard let len = readBEInt(at: cursor, size: intSize) else { return nil }
      cursor += intSize
      return len
    }

    func readStringObject(at index: Int) -> String? {
      guard var cursor = objectOffset(at: index), cursor < offsetTableOffset else { return nil }
      let marker = bytes[cursor]
      cursor += 1
      let kind = marker & 0xF0
      let nibble = marker & 0x0F
      guard let count = readLength(nibble: nibble, cursor: &cursor) else { return nil }
      switch kind {
      case 0x50, 0x70:
        // ASCII (0x5_) or UTF-8 (0x7_)
        guard count <= offsetTableOffset - cursor else { return nil }
        return String(decoding: bytes[cursor..<(cursor + count)], as: UTF8.self)
      case 0x60:
        // UTF-16BE (count is number of 16-bit code units)
        let (byteCount, ov) = count.multipliedReportingOverflow(by: 2)
        guard !ov, byteCount <= offsetTableOffset - cursor else { return nil }
        var units: [UInt16] = []
        units.reserveCapacity(count)
        for k in 0..<count {
          let p = cursor + k * 2
          units.append((UInt16(bytes[p]) << 8) | UInt16(bytes[p + 1]))
        }
        return String(decoding: units, as: UTF16.self)
      default:
        return nil
      }
    }

    guard var topCursor = objectOffset(at: topObject), topCursor < offsetTableOffset else {
      return nil
    }
    let topMarker = bytes[topCursor]
    topCursor += 1
    guard (topMarker & 0xF0) == 0xD0 else { return nil }
    guard let pairCount = readLength(nibble: topMarker & 0x0F, cursor: &topCursor) else {
      return nil
    }
    let (refsPerSideBytes, ov1) = pairCount.multipliedReportingOverflow(by: objectRefSize)
    let (totalRefBytes, ov2) = refsPerSideBytes.multipliedReportingOverflow(by: 2)
    guard !ov1, !ov2, totalRefBytes <= offsetTableOffset - topCursor else { return nil }

    let keysStart = topCursor
    let valsStart = topCursor + refsPerSideBytes
    var dict: [String: String] = [:]
    dict.reserveCapacity(pairCount)
    for k in 0..<pairCount {
      guard let keyRef = readBEInt(at: keysStart + k * objectRefSize, size: objectRefSize),
            let valRef = readBEInt(at: valsStart + k * objectRefSize, size: objectRefSize)
      else { return nil }
      if let key = readStringObject(at: keyRef), let val = readStringObject(at: valRef) {
        dict[key] = val
      }
    }
    return dict
  }

  // MARK: - XML Plist Dictionary Parser

  private static func findRange(of needle: String, in haystack: String, from start: String.Index) -> Range<String.Index>? {
    let needleChars = Array(needle)
    guard !needleChars.isEmpty else { return start..<start }
    var cursor = start
    while cursor < haystack.endIndex {
      if haystack[cursor] == needleChars[0] {
        var h = cursor
        var matched = true
        for ch in needleChars {
          if h == haystack.endIndex || haystack[h] != ch {
            matched = false
            break
          }
          h = haystack.index(after: h)
        }
        if matched {
          return cursor..<h
        }
      }
      cursor = haystack.index(after: cursor)
    }
    return nil
  }

  private static func trimWhitespace(_ s: Substring) -> String {
    var start = s.startIndex
    var end = s.endIndex
    while start < end, s[start].isWhitespace {
      start = s.index(after: start)
    }
    while end > start {
      let prev = s.index(before: end)
      if s[prev].isWhitespace {
        end = prev
      } else {
        break
      }
    }
    return String(s[start..<end])
  }

  private static func parseXMLPlist(_ xml: String) -> [String: String]? {
    guard let dictStart = findRange(of: "<dict>", in: xml, from: xml.startIndex)
      ?? findRange(of: "<dict ", in: xml, from: xml.startIndex)
    else {
      if findRange(of: "<dict/>", in: xml, from: xml.startIndex) != nil
        || findRange(of: "<dict />", in: xml, from: xml.startIndex) != nil
      {
        return [:]
      }
      return nil
    }
    var result: [String: String] = [:]
    var cursor = dictStart.upperBound
    var pendingKey: String? = nil

    while cursor < xml.endIndex {
      guard let lt = xml[cursor...].firstIndex(of: "<") else { break }
      let tagStart = xml.index(after: lt)
      guard let gt = xml[tagStart...].firstIndex(of: ">") else { break }
      let rawTag = trimWhitespace(xml[tagStart..<gt])
      cursor = xml.index(after: gt)

      if rawTag == "/dict" {
        break
      } else if rawTag == "key" {
        guard let close = findRange(of: "</key>", in: xml, from: cursor) else { break }
        pendingKey = decodeXMLEntities(String(xml[cursor..<close.lowerBound]))
        cursor = close.upperBound
      } else if rawTag == "key/" || rawTag == "key /" {
        pendingKey = ""
      } else if rawTag == "string" {
        guard let close = findRange(of: "</string>", in: xml, from: cursor) else { break }
        let value = decodeXMLEntities(String(xml[cursor..<close.lowerBound]))
        cursor = close.upperBound
        if let key = pendingKey {
          result[key] = value
          pendingKey = nil
        }
      } else if rawTag == "string/" || rawTag == "string /" {
        if let key = pendingKey {
          result[key] = ""
          pendingKey = nil
        }
      }
    }
    return result
  }

  private static func decodeXMLEntities(_ text: String) -> String {
    guard text.contains("&") else { return text }
    var out = ""
    out.reserveCapacity(text.count)
    var i = text.startIndex
    while i < text.endIndex {
      if text[i] == "&", let semi = text[i...].firstIndex(of: ";") {
        let entity = String(text[text.index(after: i)..<semi])
        switch entity {
        case "amp": out.append("&")
        case "lt": out.append("<")
        case "gt": out.append(">")
        case "quot": out.append("\"")
        case "apos": out.append("'")
        default:
          if entity.hasPrefix("#x") || entity.hasPrefix("#X"),
             let code = UInt32(entity.dropFirst(2), radix: 16),
             let scalar = UnicodeScalar(code)
          {
            out.unicodeScalars.append(scalar)
          } else if entity.hasPrefix("#"),
                    let code = UInt32(entity.dropFirst(1), radix: 10),
                    let scalar = UnicodeScalar(code)
          {
            out.unicodeScalars.append(scalar)
          } else {
            out.append("&\(entity);")
          }
        }
        i = text.index(after: semi)
      } else {
        out.append(text[i])
        i = text.index(after: i)
      }
    }
    return out
  }
}

// MARK: - Bundle Localization Resolver (.lproj & Virtual WASI Store)

/// Thread-safe resolver for Apple `.lproj/*.strings` bundles across filesystem
/// targets (Windows, Linux, HarmonyOS) and in-memory virtual bundles (WASI Web).
public final class BundleLocalizationResolver: @unchecked Sendable {
  public static let shared = BundleLocalizationResolver()

  private let lock = NSLock()
  /// Virtual `.lproj` tables keyed by normalized bundle root -> lowercased lang -> tableName -> pairs.
  private var virtualTables: [String: [String: [String: [String: String]]]] = [:]
  /// Original-case language names preserved per normalized bundle root (e.g. `"zh-Hans"`).
  private var virtualLanguageNames: [String: [String: String]] = [:]
  /// Cached parsed filesystem `.strings` tables keyed by file path.
  private var fileTableCache: [String: [String: String]] = [:]
  /// Optional override for `Bundle.main` root (e.g. HarmonyOS extracted sandbox resources).
  private var mainBundleOverrideURL: URL?
  /// Optional preferred language override synced from `XCStringsCatalog.shared.preferredLanguage`.
  private var preferredLanguageOverride: String?
  /// Optional system languages hook synced from `XCStringsCatalog.shared.systemLanguagesProvider`.
  private var systemLanguagesHook: (@Sendable () -> [String])?

  private static let legacyLanguageMap: [String: String] = [
    "english": "en",
    "french": "fr",
    "german": "de",
    "japanese": "ja",
    "spanish": "es",
    "italian": "it",
    "dutch": "nl",
    "chinese": "zh",
    "korean": "ko",
    "portuguese": "pt",
    "russian": "ru",
  ]

  public init() {}

  public var preferredLanguage: String? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return preferredLanguageOverride
    }
    set {
      lock.lock()
      preferredLanguageOverride = newValue
      lock.unlock()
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
    }
  }

  /// Configures the extracted application resource root for `Bundle.main` on
  /// embedded/sandboxed platforms (such as HarmonyOS and Android).
  public func configureMainBundle(directory: String) {
    let trimmed = Self.normalizePath(directory)
    guard !trimmed.isEmpty else { return }
    let url = URL(fileURLWithPath: trimmed)
    lock.lock()
    mainBundleOverrideURL = url
    fileTableCache.removeAll()
    lock.unlock()
  }

  /// Clears any configured main bundle override (for tests).
  public func resetMainBundleOverride() {
    lock.lock()
    mainBundleOverrideURL = nil
    fileTableCache.removeAll()
    lock.unlock()
  }

  /// Returns the configured main bundle root, checking `CROSS_SWIFTUI_RESOURCES_DIR`
  /// when no programmatic override has been installed.
  public var configuredMainBundleURL: URL? {
    lock.lock()
    let override = mainBundleOverrideURL
    lock.unlock()
    if let override { return override }
    if let envDir = ProcessInfo.processInfo.environment["CROSS_SWIFTUI_RESOURCES_DIR"],
       !envDir.isEmpty
    {
      return URL(fileURLWithPath: Self.normalizePath(envDir))
    }
    return nil
  }

  /// Resolves the resource root directory inside `bundleURL`, checking macOS-style
  /// `Contents/Resources`, desktop-style `Resources`, and finally `bundleURL` itself.
  public static func resolveResourceURL(for bundleURL: URL) -> URL {
    let fm = FileManager.default
    let contentsRes = bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
    if fm.fileExists(atPath: contentsRes.path) {
      return contentsRes
    }
    let directRes = bundleURL.appendingPathComponent("Resources", isDirectory: true)
    if fm.fileExists(atPath: directRes.path) {
      return directRes
    }
    return bundleURL
  }

  /// Registers a pre-parsed `.strings` table in the virtual in-memory bundle store
  /// (used on WASI Web where `.lproj/*.strings` are loaded from `web-manifest.json`).
  public func registerVirtualTable(
    _ table: [String: String],
    tableName: String = "Localizable",
    language: String,
    bundleRoot: String = "/"
  ) {
    let rootKey = Self.normalizePath(bundleRoot)
    let langKey = Self.normalizeLanguageTag(language)
    let resolvedTable = tableName.isEmpty ? "Localizable" : tableName
    guard !langKey.isEmpty else { return }
    lock.lock()
    if virtualLanguageNames[rootKey]?[langKey] == nil {
      virtualLanguageNames[rootKey, default: [:]][langKey] = language
    }
    var existing = virtualTables[rootKey]?[langKey]?[resolvedTable] ?? [:]
    for (k, v) in table {
      existing[k] = v
    }
    virtualTables[rootKey, default: [:]][langKey, default: [:]][resolvedTable] = existing
    lock.unlock()
  }

  /// Parses raw `.strings` data (text or binary/XML plist) and registers it in the virtual store.
  @discardableResult
  public func registerVirtualStringsData(
    _ data: Data,
    tableName: String = "Localizable",
    language: String,
    bundleRoot: String = "/"
  ) -> Bool {
    guard let parsed = StringsFileParser.parse(data: data) else { return false }
    registerVirtualTable(parsed, tableName: tableName, language: language, bundleRoot: bundleRoot)
    return true
  }

  /// Clears virtual `.lproj` tables (all roots when `bundleRoot` is `nil`).
  public func resetVirtualTables(bundleRoot: String? = nil) {
    lock.lock()
    if let bundleRoot {
      let key = Self.normalizePath(bundleRoot)
      virtualTables.removeValue(forKey: key)
      virtualLanguageNames.removeValue(forKey: key)
    } else {
      virtualTables.removeAll()
      virtualLanguageNames.removeAll()
    }
    lock.unlock()
  }

  /// Invalidates cached on-disk `.strings` tables so subsequent lookups re-read disk.
  public func invalidateCache() {
    lock.lock()
    fileTableCache.removeAll()
    lock.unlock()
  }

  /// Returns all virtual localization identifiers registered under `bundleRoot`.
  public func virtualLocalizations(forBundleRoot bundleRoot: String = "/") -> [String] {
    let key = Self.normalizePath(bundleRoot)
    lock.lock()
    let names = virtualLanguageNames[key].map { Array($0.values).sorted() } ?? []
    lock.unlock()
    return names
  }

  /// Resolves a virtual `.lproj` directory path (e.g. `"/Resources/zh-Hans.lproj"`)
  /// if `language` matches a registered virtual localization.
  public func virtualLprojURL(forLanguage language: String, bundleRoot: String = "/") -> URL? {
    let rootKey = Self.normalizePath(bundleRoot)
    let requested = Self.normalizeLanguageTag(language)
    guard !requested.isEmpty else { return nil }
    lock.lock()
    let langMap = virtualLanguageNames[rootKey]
    lock.unlock()
    guard let langMap, !langMap.isEmpty else { return nil }
    let matchedName: String?
    if let exact = langMap[requested] {
      matchedName = exact
    } else {
      let expanded = Self.expandedCandidateTags(for: language)
      matchedName = expanded.compactMap { langMap[$0] }.first
    }
    guard let name = matchedName else { return nil }
    let base = rootKey == "/" ? "/Resources" : "\(rootKey)/Resources"
    return URL(fileURLWithPath: "\(base)/\(name).lproj", isDirectory: true)
  }

  /// Resolves a virtual `.strings` file URL when present in the virtual store.
  public func virtualStringsURL(
    tableName: String,
    language: String? = nil,
    bundleURL: URL
  ) -> URL? {
    let resolvedTable = tableName.isEmpty ? "Localizable" : tableName
    if let (rootKey, langName) = parseVirtualLprojBundle(bundleURL) {
      let langKey = Self.normalizeLanguageTag(langName)
      lock.lock()
      let exists = virtualTables[rootKey]?[langKey]?[resolvedTable] != nil
      lock.unlock()
      if exists {
        return bundleURL.appendingPathComponent("\(resolvedTable).strings")
      }
      return nil
    }
    let rootKey = Self.normalizePath(bundleURL.path)
    if let language, !language.isEmpty {
      guard let lprojURL = virtualLprojURL(forLanguage: language, bundleRoot: rootKey) else {
        return nil
      }
      let langKey = Self.normalizeLanguageTag(lprojURL.deletingPathExtension().lastPathComponent)
      lock.lock()
      let exists = virtualTables[rootKey]?[langKey]?[resolvedTable] != nil
      lock.unlock()
      return exists ? lprojURL.appendingPathComponent("\(resolvedTable).strings") : nil
    }
    let candidates = Self.resolveCandidateLanguages(
      preferredLanguages: nil,
      developmentRegion: nil
    )
    lock.lock()
    let langs = virtualTables[rootKey]
    let names = virtualLanguageNames[rootKey]
    lock.unlock()
    guard let langs, let names else { return nil }
    for tag in candidates {
      if langs[tag]?[resolvedTable] != nil, let name = names[tag] {
        let base = rootKey == "/" ? "/Resources" : "\(rootKey)/Resources"
        return URL(fileURLWithPath: "\(base)/\(name).lproj/\(resolvedTable).strings")
      }
    }
    return nil
  }

  /// Discovers all `.lproj` localization names present on disk and/or in the virtual store.
  public func localizations(inBundleURL bundleURL: URL, resourceURL: URL? = nil) -> [String] {
    var seenLower: Set<String> = []
    var ordered: [String] = []
    func add(_ name: String) {
      let lower = Self.normalizeLanguageTag(name)
      guard !lower.isEmpty, seenLower.insert(lower).inserted else { return }
      ordered.append(name)
    }

    let fm = FileManager.default
    let roots = candidateSearchRoots(bundleURL: bundleURL, resourceURL: resourceURL)
    for root in roots {
      guard let items = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
      for item in items.sorted() where item.lowercased().hasSuffix(".lproj") {
        let lang = String(item.dropLast(".lproj".count))
        add(lang)
      }
    }
    for name in virtualLocalizations(forBundleRoot: bundleURL.path) {
      add(name)
    }
    return ordered
  }

  /// Computes preferred localizations matching `preferences` against `available`
  /// using Apple-compatible language/script/region fallback rules.
  public static func preferredLocalizations(
    from available: [String],
    forPreferences preferences: [String]?,
    developmentRegion: String? = nil
  ) -> [String] {
    guard !available.isEmpty else { return [] }
    let prefs = preferences ?? defaultUserLanguagePreferences()
    var byNormalized: [String: String] = [:]
    for loc in available {
      let norm = normalizeLanguageTag(loc)
      if byNormalized[norm] == nil {
        byNormalized[norm] = loc
      }
      if let legacy = legacyLanguageMap[norm], byNormalized[legacy] == nil {
        byNormalized[legacy] = loc
      }
    }

    var matches: [String] = []
    func appendUnique(_ loc: String) {
      if !matches.contains(loc) { matches.append(loc) }
    }

    for pref in prefs {
      for candidate in expandedCandidateTags(for: pref) {
        if let exact = byNormalized[candidate] {
          appendUnique(exact)
          break
        }
      }
    }

    if let dev = developmentRegion, !dev.isEmpty {
      for candidate in expandedCandidateTags(for: dev) {
        if let hit = byNormalized[candidate] {
          appendUnique(hit)
          break
        }
      }
    }

    if matches.isEmpty {
      if let en = byNormalized["en"] {
        appendUnique(en)
      } else if let base = byNormalized["base"] {
        appendUnique(base)
      } else {
        appendUnique(available[0])
      }
    }
    return matches
  }

  /// Resolves a localized string from `.lproj/*.strings` on disk or in the virtual store.
  public func localizedString(
    forKey key: String,
    value: String?,
    table tableName: String?,
    bundleURL: URL,
    resourceURL: URL? = nil,
    developmentRegion: String? = nil,
    preferredLanguages: [String]? = nil
  ) -> String {
    let resolvedTable = (tableName?.isEmpty == false) ? tableName! : "Localizable"
    let fallback = (value?.isEmpty == false) ? value! : key

    // 1. Direct `.lproj` bundle (e.g. `Bundle(path: ".../zh-Hans.lproj")`).
    if bundleURL.pathExtension.lowercased() == "lproj" {
      if let hit = lookupDirectLproj(
        lprojURL: bundleURL,
        tableName: resolvedTable,
        key: key
      ) {
        return hit
      }
      return fallback
    }

    let candidateTags = Self.resolveCandidateLanguages(
      preferredLanguages: preferredLanguages,
      developmentRegion: developmentRegion
    )

    // 2. Check virtual tables registered for this bundle root (WASI / tests).
    let rootKey = Self.normalizePath(bundleURL.path)
    lock.lock()
    let virtualByLang = virtualTables[rootKey]
    lock.unlock()
    if let virtualByLang, !virtualByLang.isEmpty {
      for tag in candidateTags {
        if let hit = virtualByLang[tag]?[resolvedTable]?[key] {
          return hit
        }
      }
    }

    // 3. Check on-disk `.lproj` directories under `resourceURL` / `bundleURL`.
    let roots = candidateSearchRoots(bundleURL: bundleURL, resourceURL: resourceURL)
    let fm = FileManager.default
    var visitedDirs: Set<String> = []
    for root in roots {
      guard let entries = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
      var lprojByTag: [String: String] = [:]
      for entry in entries where entry.lowercased().hasSuffix(".lproj") {
        let langName = String(entry.dropLast(".lproj".count))
        let tag = Self.normalizeLanguageTag(langName)
        if lprojByTag[tag] == nil {
          lprojByTag[tag] = entry
        }
        if let legacy = Self.legacyLanguageMap[tag], lprojByTag[legacy] == nil {
          lprojByTag[legacy] = entry
        }
      }
      for tag in candidateTags {
        guard let dirName = lprojByTag[tag] else { continue }
        let lprojDir = root.appendingPathComponent(dirName, isDirectory: true)
        let dirPath = Self.normalizePath(lprojDir.path)
        guard visitedDirs.insert(dirPath).inserted else { continue }
        let fileURL = lprojDir.appendingPathComponent("\(resolvedTable).strings")
        if let table = loadCachedDiskTable(at: fileURL), let hit = table[key] {
          return hit
        }
      }
    }

    // 4. Fallback: unlocalized `<table>.strings` directly inside resource/bundle root.
    for root in roots {
      let fileURL = root.appendingPathComponent("\(resolvedTable).strings")
      if let table = loadCachedDiskTable(at: fileURL), let hit = table[key] {
        return hit
      }
    }

    return fallback
  }

  private func lookupDirectLproj(
    lprojURL: URL,
    tableName: String,
    key: String
  ) -> String? {
    // Check filesystem first.
    let diskFile = lprojURL.appendingPathComponent("\(tableName).strings")
    if let table = loadCachedDiskTable(at: diskFile), let hit = table[key] {
      return hit
    }
    // Then check virtual `.lproj` bundle (e.g. `Bundle(path: "/Resources/zh-Hans.lproj")` on WASI).
    if let (rootKey, langName) = parseVirtualLprojBundle(lprojURL) {
      let langKey = Self.normalizeLanguageTag(langName)
      lock.lock()
      let hit = virtualTables[rootKey]?[langKey]?[tableName]?[key]
      lock.unlock()
      if let hit { return hit }
    }
    return nil
  }

  private func parseVirtualLprojBundle(_ url: URL) -> (rootKey: String, language: String)? {
    guard url.pathExtension.lowercased() == "lproj" else { return nil }
    let langName = url.deletingPathExtension().lastPathComponent
    guard !langName.isEmpty else { return nil }
    var parent = url.deletingLastPathComponent()
    if parent.lastPathComponent == "Resources" {
      parent = parent.deletingLastPathComponent()
      if parent.lastPathComponent == "Contents" {
        parent = parent.deletingLastPathComponent()
      }
    }
    return (Self.normalizePath(parent.path), langName)
  }

  private func candidateSearchRoots(bundleURL: URL, resourceURL: URL?) -> [URL] {
    var roots: [URL] = []
    var seen: Set<String> = []
    func add(_ url: URL) {
      let key = Self.normalizePath(url.path)
      if seen.insert(key).inserted {
        roots.append(url)
      }
    }
    if let resourceURL { add(resourceURL) }
    add(bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true))
    add(bundleURL.appendingPathComponent("Resources", isDirectory: true))
    add(bundleURL)
    return roots
  }

  private func loadCachedDiskTable(at url: URL) -> [String: String]? {
    let path = Self.normalizePath(url.path)
    lock.lock()
    if let cached = fileTableCache[path] {
      lock.unlock()
      return cached
    }
    lock.unlock()

    guard FileManager.default.fileExists(atPath: path),
          let data = try? Data(contentsOf: url),
          let parsed = StringsFileParser.parse(data: data)
    else {
      return nil
    }
    lock.lock()
    fileTableCache[path] = parsed
    lock.unlock()
    return parsed
  }

  private static func defaultUserLanguagePreferences() -> [String] {
    var prefs: [String] = []
    if let override = shared.preferredLanguage, !override.isEmpty {
      prefs.append(override)
    }
    if let apple = UserDefaults.standard.stringArray(forKey: "AppleLanguages"), !apple.isEmpty {
      for lang in apple where !prefs.contains(lang) {
        prefs.append(lang)
      }
    }
    if let sys = shared.systemLanguagesProvider?(), !sys.isEmpty {
      for lang in sys where !prefs.contains(lang) {
        prefs.append(lang)
      }
    }
    for lang in Locale.preferredLanguages where !prefs.contains(lang) {
      prefs.append(lang)
    }
    let currentID = Locale.current.identifier
    if !currentID.isEmpty && !prefs.contains(currentID) {
      prefs.append(currentID)
    }
    return prefs
  }

  private static func resolveCandidateLanguages(
    preferredLanguages: [String]?,
    developmentRegion: String?
  ) -> [String] {
    let prefs = preferredLanguages ?? defaultUserLanguagePreferences()
    var result: [String] = []
    func add(_ tag: String) {
      guard !tag.isEmpty, !result.contains(tag) else { return }
      result.append(tag)
    }
    for pref in prefs {
      for expanded in expandedCandidateTags(for: pref) {
        add(expanded)
      }
    }
    if let dev = developmentRegion, !dev.isEmpty {
      for expanded in expandedCandidateTags(for: dev) {
        add(expanded)
      }
    }
    add("en")
    add("base")
    return result
  }

  static func normalizeLanguageTag(_ identifier: String) -> String {
    var s = identifier[...]
    while let first = s.first, first.isWhitespace { s = s.dropFirst() }
    while let last = s.last, last.isWhitespace { s = s.dropLast() }
    let withoutModifiers = s.split(separator: "@", maxSplits: 1).first ?? s
    var out = ""
    out.reserveCapacity(withoutModifiers.count)
    for ch in withoutModifiers {
      out.append(ch == "_" ? "-" : ch)
    }
    return out.lowercased()
  }

  static func expandedCandidateTags(for identifier: String) -> [String] {
    let lower = normalizeLanguageTag(identifier)
    guard !lower.isEmpty else { return [] }
    var forms: [String] = []
    func add(_ s: String) {
      if !s.isEmpty && !forms.contains(s) { forms.append(s) }
    }
    add(lower)
    if let legacy = legacyLanguageMap[lower] {
      add(legacy)
    }
    let parts = lower.split(separator: "-").map(String.init)
    if lower.hasPrefix("zh-hans") || lower == "zh-cn" || lower == "zh-sg" || lower == "zh" {
      if parts.count >= 3 { add("\(parts[0])-\(parts[1])") }
      add("zh-hans")
      add("zh-cn")
      add("zh")
    } else if lower.hasPrefix("zh-hant") || lower == "zh-tw" || lower == "zh-hk" || lower == "zh-mo" {
      if parts.count >= 3 {
        add("\(parts[0])-\(parts[2])")
        add("\(parts[0])-\(parts[1])")
      }
      add("zh-hant")
      add("zh-tw")
      add("zh-hk")
      add("zh")
    } else if parts.count >= 3 {
      add("\(parts[0])-\(parts[1])")
      add("\(parts[0])-\(parts[2])")
    } else if parts.count == 2 {
      add("\(parts[0])-\(parts[1])")
    }
    if let base = parts.first {
      add(base)
      if base == "nb" { add("no") }
      if base == "no" { add("nb") }
    }
    return forms
  }

  static func normalizePath(_ path: String) -> String {
    guard path.count > 1 else { return path }
    var out = path
    while out.count > 1 && out.hasSuffix("/") {
      out.removeLast()
    }
    return out
  }
}
