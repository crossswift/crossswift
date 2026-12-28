#if CROSS_SWIFTUI_ZERO_FOUNDATION
#if os(Windows)
  import ucrt
  import WinSDK
#elseif canImport(WASILibc)
  import WASILibc
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#elseif canImport(Darwin)
  import Darwin
#endif

// Pure-Swift, zero-Foundation core value types used when building with
// `CROSS_SWIFTUI_FOUNDATION=none` (WASI and Windows). Eliminates
// FoundationEssentials, _FoundationCollections, _StringProcessing, and
// _RegexParser from the linked image (or the shipped DLL set on Windows).

public typealias TimeInterval = Double

// MARK: - Platform primitives

#if os(WASI)
  private typealias _ZFFile = OpaquePointer
#else
  private typealias _ZFFile = UnsafeMutablePointer<FILE>
#endif

private func _zfOpen(_ path: String, _ mode: String) -> _ZFFile? {
  #if os(Windows)
    return path.withCString(encodedAs: UTF16.self) { p in
      mode.withCString(encodedAs: UTF16.self) { m in _wfopen(p, m) }
    }
  #else
    return fopen(path, mode)
  #endif
}

private func _zfSecondsSince1970() -> Double {
  #if os(Windows)
    var ft = FILETIME()
    GetSystemTimePreciseAsFileTime(&ft)
    let ticks = (UInt64(ft.dwHighDateTime) << 32) | UInt64(ft.dwLowDateTime)
    return Double(ticks) / 10_000_000.0 - 11_644_473_600.0
  #else
    var tv = timeval()
    gettimeofday(&tv, nil)
    return Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000.0
  #endif
}

private func _zfIsSeparator(_ c: Character) -> Bool {
  #if os(Windows)
    return c == "/" || c == "\\"
  #else
    return c == "/"
  #endif
}

private func _zfEnvironment() -> [String: String] {
  var result: [String: String] = [:]
  func add(_ entry: String) {
    guard let eq = entry.dropFirst().firstIndex(of: "=") else { return }
    result[String(entry[..<eq])] = String(entry[entry.index(after: eq)...])
  }
  #if os(Windows)
    guard let block = GetEnvironmentStringsW() else { return result }
    defer { FreeEnvironmentStringsW(block) }
    var p = block
    while p.pointee != 0 {
      var len = 0
      while p[len] != 0 { len += 1 }
      add(String(decoding: UnsafeBufferPointer(start: p, count: len), as: UTF16.self))
      p += len + 1
    }
  #elseif canImport(Glibc) || canImport(Musl)
    var p = environ
    while let entry = p.pointee {
      add(String(cString: entry))
      p += 1
    }
  #endif
  return result
}

// MARK: - LocalizedError

public protocol NSObjectProtocol: AnyObject {}
extension NSObject: NSObjectProtocol {}

public class NSError: NSObject, Error, @unchecked Sendable {
  public let domain: String
  public let code: Int
  public let userInfo: [String: Any]
  public init(domain: String, code: Int, userInfo: [String: Any]? = nil) {
    self.domain = domain
    self.code = code
    self.userInfo = userInfo ?? [:]
    super.init()
  }
}

public protocol LocalizedError: Error {
  var errorDescription: String? { get }
  var failureReason: String? { get }
  var recoverySuggestion: String? { get }
  var helpAnchor: String? { get }
}

extension LocalizedError {
  public var errorDescription: String? { nil }
  public var failureReason: String? { nil }
  public var recoverySuggestion: String? { nil }
  public var helpAnchor: String? { nil }
}

// MARK: - Data

public struct Data:
  RandomAccessCollection,
  MutableCollection,
  RangeReplaceableCollection,
  Equatable,
  Hashable,
  Codable,
  Sendable,
  ExpressibleByArrayLiteral
{
  public typealias Element = UInt8
  public typealias Index = Int
  public typealias Indices = Range<Int>

  public struct ReadingOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let mappedIfSafe = ReadingOptions(rawValue: 1 << 0)
    public static let uncached = ReadingOptions(rawValue: 1 << 1)
    public static let alwaysMapped = ReadingOptions(rawValue: 1 << 3)
  }

  public struct WritingOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let atomic = WritingOptions(rawValue: 1 << 0)
    public static let withoutOverwriting = WritingOptions(rawValue: 1 << 1)
  }

  public struct Base64EncodingOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let lineLength64Characters = Base64EncodingOptions(rawValue: 1 << 0)
    public static let lineLength76Characters = Base64EncodingOptions(rawValue: 1 << 1)
  }

  public struct Base64DecodingOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let ignoreUnknownCharacters = Base64DecodingOptions(rawValue: 1 << 0)
  }

  private var storage: [UInt8]

  public init() {
    self.storage = []
  }

  public init(capacity: Int) {
    self.storage = []
    self.storage.reserveCapacity(capacity)
  }

  public init(count: Int) {
    self.storage = Array(repeating: 0, count: Swift.max(0, count))
  }

  public init(repeating repeatedValue: UInt8, count: Int) {
    self.storage = Array(repeating: repeatedValue, count: Swift.max(0, count))
  }

  public init<S: Sequence>(_ elements: S) where S.Element == UInt8 {
    self.storage = Array(elements)
  }

  public init(arrayLiteral elements: UInt8...) {
    self.storage = elements
  }

  public init(bytes: UnsafeRawPointer, count: Int) {
    guard count > 0 else {
      self.storage = []
      return
    }
    let buf = UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: count)
    self.storage = Array(buf)
  }

  public init(bytesNoCopy bytes: UnsafeMutableRawPointer, count: Int) {
    self.init(bytes: bytes, count: count)
  }

  public init(buffer: UnsafeBufferPointer<UInt8>) {
    self.storage = Array(buffer)
  }

  public init(contentsOf url: URL, options: ReadingOptions = []) throws {
    let path = url.path
    guard let f = _zfOpen(path, "rb") else {
      throw NSError(domain: "NSCocoaErrorDomain", code: 260)
    }
    defer { fclose(f) }
    var out: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 4096)
    while true {
      let n = chunk.withUnsafeMutableBytes { raw -> Int in
        guard let base = raw.baseAddress else { return 0 }
        return fread(base, 1, raw.count, f)
      }
      if n > 0 {
        out.append(contentsOf: chunk[0..<n])
      }
      if n < chunk.count { break }
    }
    self.storage = out
  }

  public func write(to url: URL, options: WritingOptions = []) throws {
    guard let f = _zfOpen(url.path, "wb") else {
      throw NSError(domain: "NSCocoaErrorDomain", code: 512)
    }
    defer { fclose(f) }
    if !storage.isEmpty {
      storage.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        _ = fwrite(base, 1, raw.count, f)
      }
    }
  }

  public var startIndex: Int { 0 }
  public var endIndex: Int { storage.count }
  public var count: Int { storage.count }
  public var isEmpty: Bool { storage.isEmpty }

  public subscript(position: Int) -> UInt8 {
    get { storage[position] }
    set { storage[position] = newValue }
  }

  public mutating func replaceSubrange<C: Collection>(
    _ subrange: Range<Int>,
    with newElements: C
  ) where C.Element == UInt8 {
    storage.replaceSubrange(subrange, with: newElements)
  }

  public mutating func append(_ byte: UInt8) {
    storage.append(byte)
  }

  public mutating func append(_ other: Data) {
    storage.append(contentsOf: other.storage)
  }

  public mutating func append<S: Sequence>(contentsOf newElements: S) where S.Element == UInt8 {
    storage.append(contentsOf: newElements)
  }

  public mutating func append(_ pointer: UnsafePointer<UInt8>, count: Int) {
    guard count > 0 else { return }
    storage.append(contentsOf: UnsafeBufferPointer(start: pointer, count: count))
  }

  public mutating func reserveCapacity(_ minimumCapacity: Int) {
    storage.reserveCapacity(minimumCapacity)
  }

  public func subdata(in range: Range<Int>) -> Data {
    Data(storage[range])
  }

  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try storage.withUnsafeBytes(body)
  }

  public mutating func withUnsafeMutableBytes<R>(
    _ body: (UnsafeMutableRawBufferPointer) throws -> R
  ) rethrows -> R {
    try storage.withUnsafeMutableBytes(body)
  }

  public func copyBytes(to pointer: UnsafeMutablePointer<UInt8>, count: Int) {
    let n = Swift.min(count, storage.count)
    guard n > 0 else { return }
    storage.withUnsafeBufferPointer { buf in
      guard let base = buf.baseAddress else { return }
      pointer.update(from: base, count: n)
    }
  }

  // MARK: Base64

  private static let b64Alphabet: [UInt8] = Array(
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8
  )

  public func base64EncodedString(options: Base64EncodingOptions = []) -> String {
    guard !storage.isEmpty else { return "" }
    var out: [UInt8] = []
    out.reserveCapacity(((storage.count + 2) / 3) * 4)
    let table = Self.b64Alphabet
    var i = 0
    while i < storage.count {
      let b0 = UInt32(storage[i])
      let has1 = i + 1 < storage.count
      let has2 = i + 2 < storage.count
      let b1 = has1 ? UInt32(storage[i + 1]) : 0
      let b2 = has2 ? UInt32(storage[i + 2]) : 0
      let triple = (b0 << 16) | (b1 << 8) | b2
      out.append(table[Int((triple >> 18) & 0x3F)])
      out.append(table[Int((triple >> 12) & 0x3F)])
      out.append(has1 ? table[Int((triple >> 6) & 0x3F)] : 0x3D)
      out.append(has2 ? table[Int(triple & 0x3F)] : 0x3D)
      i += 3
    }
    return String(decoding: out, as: UTF8.self)
  }

  public func base64EncodedData(options: Base64EncodingOptions = []) -> Data {
    Data(base64EncodedString(options: options).utf8)
  }

  public init?(base64Encoded base64String: String, options: Base64DecodingOptions = []) {
    var vals: [UInt8] = []
    vals.reserveCapacity(base64String.utf8.count)
    var padding = 0
    for byte in base64String.utf8 {
      if byte == 0x3D { // '='
        padding += 1
        vals.append(0)
      } else if byte >= 0x41 && byte <= 0x5A {
        vals.append(byte - 0x41)
      } else if byte >= 0x61 && byte <= 0x7A {
        vals.append(byte - 0x61 + 26)
      } else if byte >= 0x30 && byte <= 0x39 {
        vals.append(byte - 0x30 + 52)
      } else if byte == 0x2B {
        vals.append(62)
      } else if byte == 0x2F {
        vals.append(63)
      } else if byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
        || options.contains(.ignoreUnknownCharacters)
      {
        continue
      } else {
        return nil
      }
    }
    guard vals.count % 4 == 0 else { return nil }
    var out: [UInt8] = []
    out.reserveCapacity((vals.count / 4) * 3)
    var i = 0
    while i < vals.count {
      let v0 = UInt32(vals[i])
      let v1 = UInt32(vals[i + 1])
      let v2 = UInt32(vals[i + 2])
      let v3 = UInt32(vals[i + 3])
      let triple = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3
      let isLast = (i + 4 == vals.count)
      out.append(UInt8((triple >> 16) & 0xFF))
      if !isLast || padding < 2 {
        out.append(UInt8((triple >> 8) & 0xFF))
      }
      if !isLast || padding < 1 {
        out.append(UInt8(triple & 0xFF))
      }
      i += 4
    }
    self.storage = out
  }

  public init?(base64Encoded base64Data: Data, options: Base64DecodingOptions = []) {
    self.init(base64Encoded: String(decoding: base64Data, as: UTF8.self), options: options)
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let str = try container.decode(String.self)
    guard let d = Data(base64Encoded: str) else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "Invalid base64 Data"
      )
    }
    self = d
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(base64EncodedString())
  }
}

// MARK: - String Encoding & CompareOptions

extension String {
  public struct Encoding: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let ascii = Encoding(rawValue: 1)
    public static let utf8 = Encoding(rawValue: 4)
    public static let isoLatin1 = Encoding(rawValue: 5)
    public static let unicode = Encoding(rawValue: 10)
    public static let utf16 = Encoding(rawValue: 10)
    public static let utf16BigEndian = Encoding(rawValue: 0x9000_0100)
    public static let utf16LittleEndian = Encoding(rawValue: 0x9400_0100)
    public static let utf32 = Encoding(rawValue: 0x8c00_0100)
  }

  public struct CompareOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let caseInsensitive = CompareOptions(rawValue: 1 << 0)
    public static let literal = CompareOptions(rawValue: 1 << 1)
    public static let backwards = CompareOptions(rawValue: 1 << 2)
    public static let anchored = CompareOptions(rawValue: 1 << 3)
    public static let numeric = CompareOptions(rawValue: 1 << 6)
    public static let diacriticInsensitive = CompareOptions(rawValue: 1 << 7)
    public static let regularExpression = CompareOptions(rawValue: 1 << 10)
  }

  public func data(using encoding: Encoding, allowLossyConversion: Bool = false) -> Data? {
    switch encoding {
    case .utf8, .ascii:
      return Data(self.utf8)
    case .isoLatin1:
      var bytes: [UInt8] = []
      bytes.reserveCapacity(unicodeScalars.count)
      for s in unicodeScalars {
        if s.value <= 0xFF {
          bytes.append(UInt8(s.value))
        } else if allowLossyConversion {
          bytes.append(0x3F)
        } else {
          return nil
        }
      }
      return Data(bytes)
    case .utf16, .utf16LittleEndian:
      var bytes: [UInt8] = []
      bytes.reserveCapacity(utf16.count * 2)
      for u in utf16 {
        bytes.append(UInt8(u & 0xFF))
        bytes.append(UInt8((u >> 8) & 0xFF))
      }
      return Data(bytes)
    case .utf16BigEndian:
      var bytes: [UInt8] = []
      bytes.reserveCapacity(utf16.count * 2)
      for u in utf16 {
        bytes.append(UInt8((u >> 8) & 0xFF))
        bytes.append(UInt8(u & 0xFF))
      }
      return Data(bytes)
    default:
      return Data(self.utf8)
    }
  }

  public init?(data: Data, encoding: Encoding) {
    switch encoding {
    case .utf8, .ascii:
      self = String(decoding: data, as: UTF8.self)
    case .isoLatin1:
      var scalars = String.UnicodeScalarView()
      scalars.reserveCapacity(data.count)
      for b in data {
        scalars.append(UnicodeScalar(b))
      }
      self = String(scalars)
    case .utf16, .utf16LittleEndian, .utf16BigEndian:
      guard data.count >= 2 else {
        if data.isEmpty { self = ""; return }
        return nil
      }
      var offset = 0
      var bigEndian = (encoding == .utf16BigEndian)
      if encoding == .utf16 && data.count >= 2 {
        if data[0] == 0xFE && data[1] == 0xFF {
          bigEndian = true
          offset = 2
        } else if data[0] == 0xFF && data[1] == 0xFE {
          bigEndian = false
          offset = 2
        }
      }
      var units: [UInt16] = []
      units.reserveCapacity((data.count - offset) / 2)
      var i = offset
      while i + 1 < data.count {
        let lo = UInt16(data[i])
        let hi = UInt16(data[i + 1])
        units.append(bigEndian ? ((lo << 8) | hi) : ((hi << 8) | lo))
        i += 2
      }
      self = String(decoding: units, as: UTF16.self)
    default:
      self = String(decoding: data, as: UTF8.self)
    }
  }

  public init?<S: Sequence>(bytes: S, encoding: Encoding) where S.Element == UInt8 {
    self.init(data: Data(bytes), encoding: encoding)
  }

  /// Concrete-type overload so plain substring checks never pull in `_StringProcessing`.
  public func contains(_ other: String) -> Bool {
    if other.isEmpty { return true }
    let hay = Array(utf8), needle = Array(other.utf8)
    guard needle.count <= hay.count else { return false }
    var i = 0
    while i + needle.count <= hay.count {
      if hay[i] == needle[0] && hay[i..<(i + needle.count)].elementsEqual(needle) { return true }
      i += 1
    }
    return false
  }

  public init(contentsOfFile path: String, encoding: Encoding = .utf8) throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    guard let s = String(data: data, encoding: encoding) else {
      throw NSError(domain: "NSCocoaErrorDomain", code: 261)
    }
    self = s
  }

  public init(contentsOf url: URL, encoding: Encoding = .utf8) throws {
    try self.init(contentsOfFile: url.path, encoding: encoding)
  }
}

// MARK: - URL

public struct URLResourceKey: Hashable, RawRepresentable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public init(_ rawValue: String) { self.rawValue = rawValue }
  public static let isDirectoryKey = URLResourceKey("NSURLIsDirectoryKey")
  public static let isRegularFileKey = URLResourceKey("NSURLIsRegularFileKey")
  public static let nameKey = URLResourceKey("NSURLNameKey")
  public static let fileSizeKey = URLResourceKey("NSURLFileSizeKey")
}

public struct URLResourceValues: Sendable {
  public var isDirectory: Bool?
  public var isRegularFile: Bool?
  public var name: String?
  public var fileSize: Int?
  public init() {}
}

public struct URL: Equatable, Hashable, Codable, Sendable, CustomStringConvertible {
  public let absoluteString: String
  public let isFileURL: Bool
  private let _path: String

  public init?(string: String) {
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    self.absoluteString = trimmed
    if trimmed.hasPrefix("file://") {
      self.isFileURL = true
      self._path = String(trimmed.dropFirst("file://".count))
    } else {
      self.isFileURL = false
      self._path = Self.extractPath(from: trimmed)
    }
  }

  public init(fileURLWithPath path: String, isDirectory: Bool = false) {
    let normalized = path.isEmpty ? "." : path
    self._path = normalized
    self.isFileURL = true
    if normalized.hasPrefix("/") {
      self.absoluteString = "file://\(normalized)"
    } else {
      self.absoluteString = "file:///\(normalized)"
    }
  }

  public init(filePath path: String) {
    self.init(fileURLWithPath: path)
  }

  private static func extractPath(from raw: String) -> String {
    var s = raw
    if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
    if let f = s.firstIndex(of: "#") { s = String(s[..<f]) }
    if let schemeRange = s.range(of: "://") {
      let afterScheme = s[schemeRange.upperBound...]
      if let slash = afterScheme.firstIndex(of: "/") {
        return String(afterScheme[slash...])
      }
      return ""
    }
    return s
  }

  public var path: String { _path }
  public var description: String { absoluteString }

  public var scheme: String? {
    guard let colon = absoluteString.firstIndex(of: ":") else { return nil }
    let prefix = String(absoluteString[..<colon])
    return prefix.isEmpty ? nil : prefix
  }

  public var host: String? {
    guard !isFileURL, let range = absoluteString.range(of: "://") else { return nil }
    let rest = absoluteString[range.upperBound...]
    let end = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" || $0 == ":" }) ?? rest.endIndex
    let h = String(rest[..<end])
    return h.isEmpty ? nil : h
  }

  public var query: String? {
    guard let q = absoluteString.firstIndex(of: "?") else { return nil }
    let rest = absoluteString[absoluteString.index(after: q)...]
    let end = rest.firstIndex(of: "#") ?? rest.endIndex
    return String(rest[..<end])
  }

  public var fragment: String? {
    guard let f = absoluteString.firstIndex(of: "#") else { return nil }
    return String(absoluteString[absoluteString.index(after: f)...])
  }

  public var lastPathComponent: String {
    var p = _path
    while p.count > 1 && p.last.map(_zfIsSeparator) == true { p.removeLast() }
    if let slash = p.lastIndex(where: _zfIsSeparator) {
      return String(p[p.index(after: slash)...])
    }
    return p
  }

  public var pathExtension: String {
    let last = lastPathComponent
    guard let dot = last.lastIndex(of: "."), dot != last.startIndex else { return "" }
    return String(last[last.index(after: dot)...])
  }

  public var pathComponents: [String] {
    guard !_path.isEmpty else { return [] }
    var out: [String] = []
    if _path.hasPrefix("/") { out.append("/") }
    for part in _path.split(whereSeparator: _zfIsSeparator) {
      out.append(String(part))
    }
    return out
  }

  public func deletingLastPathComponent() -> URL {
    var p = _path
    while p.count > 1 && p.last.map(_zfIsSeparator) == true { p.removeLast() }
    if let slash = p.lastIndex(where: _zfIsSeparator) {
      let parent = slash == p.startIndex ? "/" : String(p[..<slash])
      return URL(fileURLWithPath: parent)
    }
    return URL(fileURLWithPath: ".")
  }

  public func deletingPathExtension() -> URL {
    let ext = pathExtension
    guard !ext.isEmpty else { return self }
    let dropCount = ext.count + 1
    let newPath = String(_path.dropLast(dropCount))
    return URL(fileURLWithPath: newPath)
  }

  public func appendingPathComponent(_ component: String, isDirectory: Bool = false) -> URL {
    var base = _path
    while base.count > 1 && base.last.map(_zfIsSeparator) == true { base.removeLast() }
    let clean = component.hasPrefix("/") ? String(component.dropFirst()) : component
    let joined = base == "/" ? "/\(clean)" : (base.isEmpty ? clean : "\(base)/\(clean)")
    return URL(fileURLWithPath: joined, isDirectory: isDirectory)
  }

  public func appending(path component: String) -> URL {
    appendingPathComponent(component)
  }

  public var standardized: URL { self }
  public var standardizedFileURL: URL { self }

  public func resourceValues(forKeys keys: Set<URLResourceKey>) throws -> URLResourceValues {
    var values = URLResourceValues()
    if isFileURL && (keys.contains(.isDirectoryKey) || keys.contains(.isRegularFileKey)) {
      var isDir = false
      let exists = FileManager.default.fileExists(atPath: _path, isDirectory: &isDir)
      if keys.contains(.isDirectoryKey) { values.isDirectory = exists ? isDir : false }
      if keys.contains(.isRegularFileKey) { values.isRegularFile = exists ? !isDir : false }
    }
    if keys.contains(.nameKey) {
      values.name = lastPathComponent
    }
    return values
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let raw = try container.decode(String.self)
    guard let u = URL(string: raw) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid URL")
    }
    self = u
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(absoluteString)
  }
}

// MARK: - Date

public struct Date: Equatable, Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
  /// Seconds between 1970-01-01T00:00:00Z and 2001-01-01T00:00:00Z.
  public static let timeIntervalBetween1970AndReferenceDate: TimeInterval = 978_307_200.0

  public var timeIntervalSinceReferenceDate: TimeInterval

  public static var timeIntervalSinceReferenceDate: TimeInterval {
    _zfSecondsSince1970() - timeIntervalBetween1970AndReferenceDate
  }

  public static var now: Date { Date() }
  public static let distantPast = Date(timeIntervalSinceReferenceDate: -63_114_076_800.0)
  public static let distantFuture = Date(timeIntervalSinceReferenceDate: 63_113_904_000.0)

  public init() {
    self.timeIntervalSinceReferenceDate = Self.timeIntervalSinceReferenceDate
  }

  public init(timeIntervalSinceReferenceDate ti: TimeInterval) {
    self.timeIntervalSinceReferenceDate = ti
  }

  public init(timeIntervalSince1970 ti: TimeInterval) {
    self.timeIntervalSinceReferenceDate = ti - Self.timeIntervalBetween1970AndReferenceDate
  }

  public init(timeIntervalSinceNow ti: TimeInterval) {
    self.timeIntervalSinceReferenceDate = Self.timeIntervalSinceReferenceDate + ti
  }

  public init(timeInterval ti: TimeInterval, since date: Date) {
    self.timeIntervalSinceReferenceDate = date.timeIntervalSinceReferenceDate + ti
  }

  public var timeIntervalSince1970: TimeInterval {
    timeIntervalSinceReferenceDate + Self.timeIntervalBetween1970AndReferenceDate
  }

  public var timeIntervalSinceNow: TimeInterval {
    timeIntervalSinceReferenceDate - Self.timeIntervalSinceReferenceDate
  }

  public func timeIntervalSince(_ anotherDate: Date) -> TimeInterval {
    timeIntervalSinceReferenceDate - anotherDate.timeIntervalSinceReferenceDate
  }

  public func addingTimeInterval(_ timeInterval: TimeInterval) -> Date {
    Date(timeIntervalSinceReferenceDate: timeIntervalSinceReferenceDate + timeInterval)
  }

  public static func + (lhs: Date, rhs: TimeInterval) -> Date {
    lhs.addingTimeInterval(rhs)
  }

  public static func - (lhs: Date, rhs: TimeInterval) -> Date {
    lhs.addingTimeInterval(-rhs)
  }

  public static func < (lhs: Date, rhs: Date) -> Bool {
    lhs.timeIntervalSinceReferenceDate < rhs.timeIntervalSinceReferenceDate
  }

  public var description: String {
    let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: self)
    return String(
      format: "%04d-%02d-%02d %02d:%02d:%02d +0000",
      c.year ?? 2001, c.month ?? 1, c.day ?? 1,
      c.hour ?? 0, c.minute ?? 0, c.second ?? 0
    )
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    self.timeIntervalSinceReferenceDate = try container.decode(Double.self)
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(timeIntervalSinceReferenceDate)
  }
}

// MARK: - UUID

public struct UUID: Equatable, Hashable, Codable, Sendable, CustomStringConvertible {
  private let hi: UInt64
  private let lo: UInt64

  public init() {
    var a = UInt64.random(in: 0...UInt64.max)
    var b = UInt64.random(in: 0...UInt64.max)
    // RFC 4122 version 4 & variant 1
    a = (a & 0xFFFF_FFFF_FFFF_0FFF) | 0x0000_0000_0000_4000
    b = (b & 0x3FFF_FFFF_FFFF_FFFF) | 0x8000_0000_0000_0000
    self.hi = a
    self.lo = b
  }

  public init?(uuidString string: String) {
    let hex = string.filter { $0 != "-" }
    guard hex.count == 32 else { return nil }
    let idx = hex.index(hex.startIndex, offsetBy: 16)
    guard let a = UInt64(hex[..<idx], radix: 16),
          let b = UInt64(hex[idx...], radix: 16)
    else { return nil }
    self.hi = a
    self.lo = b
  }

  public var uuidString: String {
    let hex = Array("0123456789ABCDEF".utf8)
    var out: [UInt8] = []
    out.reserveCapacity(36)
    func emit(_ val: UInt64, nibbles: Int) {
      for shift in stride(from: (nibbles - 1) * 4, through: 0, by: -4) {
        out.append(hex[Int((val >> shift) & 0xF)])
      }
    }
    emit(hi >> 32, nibbles: 8)
    out.append(0x2D)
    emit((hi >> 16) & 0xFFFF, nibbles: 4)
    out.append(0x2D)
    emit(hi & 0xFFFF, nibbles: 4)
    out.append(0x2D)
    emit(lo >> 48, nibbles: 4)
    out.append(0x2D)
    emit(lo & 0xFFFF_FFFF_FFFF, nibbles: 12)
    return String(decoding: out, as: UTF8.self)
  }

  public var description: String { uuidString }

  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let str = try container.decode(String.self)
    guard let u = UUID(uuidString: str) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid UUID")
    }
    self = u
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(uuidString)
  }
}

// MARK: - Locale & TimeZone

public struct TimeZone: Equatable, Hashable, Sendable {
  public let identifier: String
  private let offsetSeconds: Int

  public static let current = TimeZone(secondsFromGMT: 0)
  public static let gmt = TimeZone(secondsFromGMT: 0)

  public init(secondsFromGMT seconds: Int) {
    self.offsetSeconds = seconds
    self.identifier = seconds == 0 ? "GMT" : "GMT\(seconds >= 0 ? "+" : "")\(seconds / 3600)"
  }

  public init?(identifier: String) {
    self.identifier = identifier
    self.offsetSeconds = 0
  }

  public func secondsFromGMT(for date: Date = Date()) -> Int {
    offsetSeconds
  }
}

// MARK: - Calendar & DateComponents (Exact Proleptic Gregorian)

public struct DateComponents: Equatable, Hashable, Sendable {
  public var year: Int?
  public var month: Int?
  public var day: Int?
  public var hour: Int?
  public var minute: Int?
  public var second: Int?
  public var weekday: Int?

  public init(
    year: Int? = nil,
    month: Int? = nil,
    day: Int? = nil,
    hour: Int? = nil,
    minute: Int? = nil,
    second: Int? = nil,
    weekday: Int? = nil
  ) {
    self.year = year
    self.month = month
    self.day = day
    self.hour = hour
    self.minute = minute
    self.second = second
    self.weekday = weekday
  }
}

public struct Calendar: Equatable, Hashable, Sendable {
  public enum Identifier: Equatable, Hashable, Sendable {
    case gregorian
    case iso8601
  }

  public enum Component: Equatable, Hashable, Sendable {
    case era, year, month, day, hour, minute, second, weekday, weekOfYear, weekOfMonth
  }

  public let identifier: Identifier
  public var timeZone: TimeZone = .current
  public var locale: Locale? = .current
  public var firstWeekday: Int = 1

  public static let current = Calendar(identifier: .gregorian)
  public static let autoupdatingCurrent = Calendar(identifier: .gregorian)

  public init(identifier: Identifier) {
    self.identifier = identifier
  }

  // Howard Hinnant's civil-from-days / days-from-civil (1970-01-01 = day 0).
  private static func civilFromDays(_ zInput: Int64) -> (year: Int, month: Int, day: Int) {
    let z = zInput + 719_468
    let era = (z >= 0 ? z : z - 146_096) / 146_097
    let doe = z - era * 146_097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
    let y = yoe + era * 400
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let d = doy - (153 * mp + 2) / 5 + 1
    let m = mp + (mp < 10 ? 3 : -9)
    let year = y + (m <= 2 ? 1 : 0)
    return (Int(year), Int(m), Int(d))
  }

  private static func daysFromCivil(year yInput: Int, month mInput: Int, day dInput: Int) -> Int64 {
    let y = Int64(yInput) - (mInput <= 2 ? 1 : 0)
    let m = Int64(mInput)
    let d = Int64(dInput)
    let era = (y >= 0 ? y : y - 399) / 400
    let yoe = y - era * 400
    let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    return era * 146_097 + doe - 719_468
  }

  private static func daysInMonth(year: Int, month: Int) -> Int {
    switch month {
    case 1, 3, 5, 7, 8, 10, 12: return 31
    case 4, 6, 9, 11: return 30
    case 2:
      let leap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
      return leap ? 29 : 28
    default:
      return 30
    }
  }

  public func dateComponents(_ components: Set<Component>, from date: Date) -> DateComponents {
    let totalSec = Int64(floor(date.timeIntervalSince1970)) + Int64(timeZone.secondsFromGMT(for: date))
    let days = totalSec >= 0 ? totalSec / 86_400 : (totalSec - 86_399) / 86_400
    let secOfDay = Int(totalSec - days * 86_400)
    let (year, month, day) = Self.civilFromDays(days)
    let hour = secOfDay / 3600
    let minute = (secOfDay % 3600) / 60
    let second = secOfDay % 60
    // 1970-01-01 was Thursday (weekday 5 in 1=Sun..7=Sat).
    let wd0 = Int(((days + 4) % 7 + 7) % 7) // 0=Sun..6=Sat
    var out = DateComponents()
    if components.contains(.year) { out.year = year }
    if components.contains(.month) { out.month = month }
    if components.contains(.day) { out.day = day }
    if components.contains(.hour) { out.hour = hour }
    if components.contains(.minute) { out.minute = minute }
    if components.contains(.second) { out.second = second }
    if components.contains(.weekday) { out.weekday = wd0 + 1 }
    return out
  }

  public func component(_ component: Component, from date: Date) -> Int {
    let c = dateComponents([component], from: date)
    switch component {
    case .year: return c.year ?? 0
    case .month: return c.month ?? 1
    case .day: return c.day ?? 1
    case .hour: return c.hour ?? 0
    case .minute: return c.minute ?? 0
    case .second: return c.second ?? 0
    case .weekday: return c.weekday ?? 1
    default: return 0
    }
  }

  public func date(from components: DateComponents) -> Date? {
    let year = components.year ?? 2001
    let month = components.month ?? 1
    let day = components.day ?? 1
    let hour = components.hour ?? 0
    let minute = components.minute ?? 0
    let second = components.second ?? 0
    let days = Self.daysFromCivil(year: year, month: month, day: day)
    let unix = Double(days * 86_400 + Int64(hour * 3600 + minute * 60 + second))
      - Double(timeZone.secondsFromGMT())
    return Date(timeIntervalSince1970: unix)
  }

  public func date(
    byAdding component: Component,
    value: Int,
    to date: Date,
    wrappingComponents: Bool = false
  ) -> Date? {
    switch component {
    case .second: return date.addingTimeInterval(Double(value))
    case .minute: return date.addingTimeInterval(Double(value) * 60)
    case .hour: return date.addingTimeInterval(Double(value) * 3600)
    case .day: return date.addingTimeInterval(Double(value) * 86_400)
    case .weekOfYear, .weekOfMonth: return date.addingTimeInterval(Double(value) * 7 * 86_400)
    case .month:
      let c = dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
      let totalMonths = (c.year ?? 2001) * 12 + ((c.month ?? 1) - 1) + value
      let newYear = totalMonths >= 0 ? totalMonths / 12 : (totalMonths - 11) / 12
      let newMonth = (totalMonths - newYear * 12) + 1
      let maxDay = Self.daysInMonth(year: newYear, month: newMonth)
      let newDay = Swift.min(c.day ?? 1, maxDay)
      return self.date(from: DateComponents(
        year: newYear, month: newMonth, day: newDay,
        hour: c.hour, minute: c.minute, second: c.second
      ))
    case .year:
      let c = dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
      let newYear = (c.year ?? 2001) + value
      let m = c.month ?? 1
      let newDay = Swift.min(c.day ?? 1, Self.daysInMonth(year: newYear, month: m))
      return self.date(from: DateComponents(
        year: newYear, month: m, day: newDay,
        hour: c.hour, minute: c.minute, second: c.second
      ))
    default:
      return date
    }
  }

  public func range(of smaller: Component, in larger: Component, for date: Date) -> Range<Int>? {
    if smaller == .day && larger == .month {
      let c = dateComponents([.year, .month], from: date)
      let days = Self.daysInMonth(year: c.year ?? 2001, month: c.month ?? 1)
      return 1..<(days + 1)
    }
    if smaller == .month && larger == .year {
      return 1..<13
    }
    return nil
  }

  public func startOfDay(for date: Date) -> Date {
    let c = dateComponents([.year, .month, .day], from: date)
    return self.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) ?? date
  }

  public func isDate(_ date1: Date, inSameDayAs date2: Date) -> Bool {
    let c1 = dateComponents([.year, .month, .day], from: date1)
    let c2 = dateComponents([.year, .month, .day], from: date2)
    return c1.year == c2.year && c1.month == c2.month && c1.day == c2.day
  }

  public func isDateInToday(_ date: Date) -> Bool {
    isDate(date, inSameDayAs: Date())
  }
}

// MARK: - ProcessInfo & FileManager

public final class ProcessInfo: @unchecked Sendable {
  public static let processInfo = ProcessInfo()
  public let environment: [String: String] = _zfEnvironment()
  public var arguments: [String] { CommandLine.arguments }
  public var processName: String {
    let last = CommandLine.arguments.first?.split(whereSeparator: _zfIsSeparator).last.map(String.init)
    guard var name = last, !name.isEmpty else { return "App" }
    if name.lowercased().hasSuffix(".exe") { name.removeLast(4) }
    return name
  }
  private init() {}
}

public final class FileManager: @unchecked Sendable {
  public static let `default` = FileManager()
  private init() {}

  public var temporaryDirectory: URL {
    let env = ProcessInfo.processInfo.environment
    return URL(fileURLWithPath: env["TEMP"] ?? env["TMPDIR"] ?? "/tmp", isDirectory: true)
  }
  public var homeDirectoryForCurrentUser: URL {
    let env = ProcessInfo.processInfo.environment
    return URL(fileURLWithPath: env["USERPROFILE"] ?? env["HOME"] ?? "/", isDirectory: true)
  }
  public var currentDirectoryPath: String { "/" }

  public func fileExists(atPath path: String) -> Bool {
    #if os(Windows)
      return path.withCString(encodedAs: UTF16.self) { GetFileAttributesW($0) } != DWORD.max
    #else
      var st = stat()
      return stat(path, &st) == 0
    #endif
  }

  public func fileExists(atPath path: String, isDirectory: inout Bool) -> Bool {
    #if os(Windows)
      let attrs = path.withCString(encodedAs: UTF16.self) { GetFileAttributesW($0) }
      guard attrs != DWORD.max else {
        isDirectory = false
        return false
      }
      isDirectory = (attrs & DWORD(FILE_ATTRIBUTE_DIRECTORY)) != 0
      return true
    #else
      var st = stat()
      guard stat(path, &st) == 0 else {
        isDirectory = false
        return false
      }
      isDirectory = (st.st_mode & S_IFMT) == S_IFDIR
      return true
    #endif
  }

  public func contentsOfDirectory(atPath path: String) throws -> [String] {
    #if os(WASI)
      return []
    #elseif os(Windows)
      var data = WIN32_FIND_DATAW()
      let pattern = (path.hasSuffix("\\") || path.hasSuffix("/")) ? path + "*" : path + "\\*"
      let handle = pattern.withCString(encodedAs: UTF16.self) { FindFirstFileW($0, &data) }
      guard let handle, handle != INVALID_HANDLE_VALUE else {
        throw NSError(domain: "NSCocoaErrorDomain", code: 260)
      }
      defer { FindClose(handle) }
      var names: [String] = []
      repeat {
        let name = withUnsafeBytes(of: &data.cFileName) { raw -> String in
          let units = raw.bindMemory(to: UInt16.self)
          let len = units.firstIndex(of: 0) ?? units.count
          return String(decoding: units[..<len], as: UTF16.self)
        }
        if name != "." && name != ".." { names.append(name) }
      } while FindNextFileW(handle, &data)
      return names
    #else
      guard let dir = opendir(path) else {
        throw NSError(domain: "NSCocoaErrorDomain", code: 260)
      }
      defer { closedir(dir) }
      var names: [String] = []
      while let entry = readdir(dir) {
        let name = withUnsafePointer(to: entry.pointee.d_name) { ptr -> String in
          ptr.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
        }
        if name != "." && name != ".." {
          names.append(name)
        }
      }
      return names
    #endif
  }

  public func createDirectory(
    at url: URL,
    withIntermediateDirectories createIntermediates: Bool,
    attributes: [String: Any]? = nil
  ) throws {
    try createDirectory(atPath: url.path, withIntermediateDirectories: createIntermediates)
  }

  public func createDirectory(
    atPath path: String,
    withIntermediateDirectories createIntermediates: Bool,
    attributes: [String: Any]? = nil
  ) throws {
    var targets = [path]
    if createIntermediates {
      targets = []
      var prefix = ""
      for (i, c) in path.enumerated() {
        if _zfIsSeparator(c) && i > 0 { targets.append(prefix) }
        prefix.append(c)
      }
      targets.append(path)
    }
    for dir in targets where !dir.isEmpty && !fileExists(atPath: dir) {
      #if os(Windows)
        _ = dir.withCString(encodedAs: UTF16.self) { CreateDirectoryW($0, nil) }
      #else
        _ = mkdir(dir, 0o755)
      #endif
    }
  }

  @discardableResult
  public func createFile(
    atPath path: String,
    contents data: Data?,
    attributes: [String: Any]? = nil
  ) -> Bool {
    guard let f = _zfOpen(path, "wb") else { return false }
    defer { fclose(f) }
    if let data, !data.isEmpty {
      data.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        _ = fwrite(base, 1, raw.count, f)
      }
    }
    return true
  }

  public func removeItem(at url: URL) throws {
    try removeItem(atPath: url.path)
  }

  public func removeItem(atPath path: String) throws {
    #if os(Windows)
      path.withCString(encodedAs: UTF16.self) { p in
        if !DeleteFileW(p) { _ = RemoveDirectoryW(p) }
      }
    #else
      _ = unlink(path)
    #endif
  }
}

// MARK: - Notification & NotificationCenter

public struct Notification: @unchecked Sendable {
  public struct Name: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(rawValue: String) { self.rawValue = rawValue }
  }

  public let name: Name
  public let object: Any?
  public let userInfo: [AnyHashable: Any]?

  public init(name: Name, object: Any? = nil, userInfo: [AnyHashable: Any]? = nil) {
    self.name = name
    self.object = object
    self.userInfo = userInfo
  }
}

public final class NotificationCenter: @unchecked Sendable {
  public static let `default` = NotificationCenter()

  private final class Token: NSObject, @unchecked Sendable {
    let id = UUID()
    let name: Notification.Name?
    let objectID: ObjectIdentifier?
    let handler: (Notification) -> Void

    init(name: Notification.Name?, object: AnyObject?, handler: @escaping (Notification) -> Void) {
      self.name = name
      self.objectID = object.map(ObjectIdentifier.init)
      self.handler = handler
    }
  }

  private let lock = NSLock()
  private var tokens: [Token] = []

  public init() {}

  @discardableResult
  public func addObserver(
    forName name: Notification.Name?,
    object obj: Any?,
    queue: Any? = nil,
    using block: @escaping (Notification) -> Void
  ) -> NSObjectProtocol {
    let tok = Token(name: name, object: obj as AnyObject?, handler: block)
    lock.lock()
    tokens.append(tok)
    lock.unlock()
    return tok
  }

  public func removeObserver(_ observer: Any) {
    guard let tok = observer as? Token else { return }
    lock.lock()
    tokens.removeAll { $0 === tok }
    lock.unlock()
  }

  public func post(_ notification: Notification) {
    let objID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
    lock.lock()
    let matched = tokens.filter { tok in
      (tok.name == nil || tok.name == notification.name)
        && (tok.objectID == nil || tok.objectID == objID)
    }
    lock.unlock()
    for tok in matched {
      tok.handler(notification)
    }
  }

  public func post(
    name: Notification.Name,
    object: Any? = nil,
    userInfo: [AnyHashable: Any]? = nil
  ) {
    post(Notification(name: name, object: object, userInfo: userInfo))
  }
}

// MARK: - FormatStyle & IndexPath & Decimal

public protocol FormatStyle: Decodable, Encodable, Hashable {
  associatedtype FormatInput
  associatedtype FormatOutput
  func format(_ value: FormatInput) -> FormatOutput
  func locale(_ locale: Locale) -> Self
}

extension FormatStyle {
  public func locale(_ locale: Locale) -> Self { self }
}

public struct IndexPath: Equatable, Hashable, Comparable, Codable, Sendable {
  public var indices: [Int]
  public init(indexes: [Int] = []) { self.indices = indexes }
  public init(row: Int, section: Int) { self.indices = [section, row] }
  public init(item: Int, section: Int) { self.indices = [section, item] }
  public var section: Int { indices.first ?? 0 }
  public var row: Int { indices.count > 1 ? indices[1] : 0 }
  public var item: Int { row }
  public static func < (lhs: IndexPath, rhs: IndexPath) -> Bool {
    lhs.indices.lexicographicallyPrecedes(rhs.indices)
  }
}

public struct Decimal: Equatable, Hashable, Comparable, Codable, Sendable, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
  public var doubleValue: Double
  public init(_ value: Int) { self.doubleValue = Double(value) }
  public init(_ value: Double) { self.doubleValue = value }
  public init(integerLiteral value: Int) { self.doubleValue = Double(value) }
  public init(floatLiteral value: Double) { self.doubleValue = value }
  public static func < (lhs: Decimal, rhs: Decimal) -> Bool { lhs.doubleValue < rhs.doubleValue }
}

// MARK: - AttributedString & AttributeScopes

public protocol AttributedStringKey {
  associatedtype Value: Hashable
  static var name: String { get }
}

public protocol EncodableAttributedStringKey: AttributedStringKey where Value: Encodable {}
public protocol DecodableAttributedStringKey: AttributedStringKey where Value: Decodable {}
public protocol CodableAttributedStringKey: EncodableAttributedStringKey, DecodableAttributedStringKey {}

public struct AttributeScopeCodableConfiguration: Sendable {
  public init() {}
}

public protocol DecodingConfigurationProviding {
  associatedtype DecodingConfiguration
  static var decodingConfiguration: DecodingConfiguration { get }
}

public protocol EncodingConfigurationProviding {
  associatedtype EncodingConfiguration
  static var encodingConfiguration: EncodingConfiguration { get }
}

public protocol AttributeScope: DecodingConfigurationProviding, EncodingConfigurationProviding {}

extension AttributeScope {
  public static var decodingConfiguration: AttributeScopeCodableConfiguration { .init() }
  public static var encodingConfiguration: AttributeScopeCodableConfiguration { .init() }
}

@dynamicMemberLookup
public enum AttributeDynamicLookup {
  public subscript<T: AttributedStringKey>(_: T.Type) -> T {
    fatalError("AttributeDynamicLookup keypath token")
  }
}

public struct AttributeScopes {
  public struct FoundationAttributes: AttributeScope {
    public let link: LinkAttribute

    public enum LinkAttribute: CodableAttributedStringKey {
      public typealias Value = URL
      public static let name = "NSLink"
    }
  }

  public var foundation: FoundationAttributes.Type { FoundationAttributes.self }
}

extension AttributeDynamicLookup {
  public subscript<T: AttributedStringKey>(
    dynamicMember keyPath: KeyPath<AttributeScopes.FoundationAttributes, T>
  ) -> T {
    self[T.self]
  }
}

@dynamicMemberLookup
public struct AttributeContainer: Equatable, Hashable, @unchecked Sendable {
  fileprivate var storage: [String: AnyHashable] = [:]

  public init() {}

  public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
    get { storage[K.name]?.base as? K.Value }
    set {
      if let newValue {
        storage[K.name] = AnyHashable(newValue)
      } else {
        storage.removeValue(forKey: K.name)
      }
    }
  }

  public subscript<K: AttributedStringKey>(
    dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>
  ) -> K.Value? {
    get { self[K.self] }
    set { self[K.self] = newValue }
  }

  public mutating func merge(_ other: AttributeContainer) {
    for (k, v) in other.storage {
      storage[k] = v
    }
  }
}

public protocol AttributedStringProtocol {}

@dynamicMemberLookup
public struct AttributedSubstring: AttributedStringProtocol, @unchecked Sendable {
  fileprivate let text: String
  fileprivate let attributes: AttributeContainer

  public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
    attributes[key]
  }

  public subscript<K: AttributedStringKey>(
    dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>
  ) -> K.Value? {
    attributes[K.self]
  }
}

@dynamicMemberLookup
public struct AttributedString:
  AttributedStringProtocol,
  ExpressibleByStringLiteral,
  Equatable,
  Hashable,
  @unchecked Sendable
{
  public typealias Index = Int

  fileprivate struct StoredRun: Equatable, Hashable, @unchecked Sendable {
    var text: String
    var attributes: AttributeContainer
  }

  fileprivate var storedRuns: [StoredRun]

  public init() {
    self.storedRuns = []
  }

  public init(_ string: String, attributes: AttributeContainer = AttributeContainer()) {
    self.storedRuns = string.isEmpty ? [] : [StoredRun(text: string, attributes: attributes)]
  }

  public init(stringLiteral value: String) {
    self.init(value)
  }

  public init(_ substring: AttributedSubstring) {
    self.init(substring.text, attributes: substring.attributes)
  }

  public mutating func append(_ other: AttributedString) {
    for run in other.storedRuns {
      if let last = storedRuns.last, last.attributes == run.attributes {
        storedRuns[storedRuns.count - 1].text += run.text
      } else {
        storedRuns.append(run)
      }
    }
  }

  public mutating func append(_ other: AttributedSubstring) {
    append(AttributedString(other))
  }

  public static func + (lhs: AttributedString, rhs: AttributedString) -> AttributedString {
    var copy = lhs
    copy.append(rhs)
    return copy
  }

  public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
    get { storedRuns.first?.attributes[key] }
    set {
      for idx in storedRuns.indices {
        storedRuns[idx].attributes[key] = newValue
      }
    }
  }

  public subscript<K: AttributedStringKey>(
    dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>
  ) -> K.Value? {
    get { self[K.self] }
    set { self[K.self] = newValue }
  }

  public subscript(_ range: Range<Index>) -> AttributedSubstring {
    var cursor = 0
    for run in storedRuns {
      let end = cursor + run.text.count
      if range.lowerBound >= cursor && range.upperBound <= end {
        let localStart = run.text.index(run.text.startIndex, offsetBy: range.lowerBound - cursor)
        let localEnd = run.text.index(run.text.startIndex, offsetBy: range.upperBound - cursor)
        return AttributedSubstring(text: String(run.text[localStart..<localEnd]), attributes: run.attributes)
      }
      cursor = end
    }
    let full = String(characters)
    let lo = Swift.max(0, Swift.min(range.lowerBound, full.count))
    let hi = Swift.max(lo, Swift.min(range.upperBound, full.count))
    let s = full.index(full.startIndex, offsetBy: lo)
    let e = full.index(full.startIndex, offsetBy: hi)
    return AttributedSubstring(text: String(full[s..<e]), attributes: storedRuns.first?.attributes ?? AttributeContainer())
  }

  public struct CharacterView: RandomAccessCollection {
    fileprivate let chars: [Character]
    public var startIndex: Int { 0 }
    public var endIndex: Int { chars.count }
    public subscript(position: Int) -> Character { chars[position] }
  }

  public var characters: CharacterView {
    var chars: [Character] = []
    for run in storedRuns {
      chars.append(contentsOf: run.text)
    }
    return CharacterView(chars: chars)
  }

  public struct Runs: RandomAccessCollection {
    @dynamicMemberLookup
    public struct Run {
      public let range: Range<Int>
      fileprivate let attributes: AttributeContainer

      public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
        attributes[key]
      }

      public subscript<K: AttributedStringKey>(
        dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>
      ) -> K.Value? {
        attributes[K.self]
      }
    }

    fileprivate let items: [Run]
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public subscript(position: Int) -> Run { items[position] }
  }

  public var runs: Runs {
    var items: [Runs.Run] = []
    items.reserveCapacity(storedRuns.count)
    var cursor = 0
    for run in storedRuns {
      let end = cursor + run.text.count
      items.append(Runs.Run(range: cursor..<end, attributes: run.attributes))
      cursor = end
    }
    return Runs(items: items)
  }
}

extension String {
  public init(_ characters: AttributedString.CharacterView) {
    self = String(Array(characters))
  }

  public init(_ slice: Slice<AttributedString.CharacterView>) {
    self = String(Array(slice))
  }
}

#endif
