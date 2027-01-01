#if CROSS_SWIFTUI_ESSENTIALS
#if !CROSS_SWIFTUI_ZERO_FOUNDATION
  @_exported import FoundationEssentials
#endif

#if os(Windows)
  import WinSDK
  @_exported import ucrt
#elseif canImport(Glibc)
  @_exported import Glibc
#elseif canImport(Musl)
  @_exported import Musl
#elseif canImport(WASILibc)
  @_exported import WASILibc
#elseif canImport(Darwin)
  @_exported import Darwin
#endif

// Lightweight, zero-ICU Foundation compatibility layer used when building with
// `CROSS_SWIFTUI_ESSENTIALS=1`. All core value types (`Data`, `Date`, `URL`,
// `UUID`, `Locale`, `Calendar`, `TimeZone`, `AttributedString`, `Decimal`,
// `FileManager`, `ProcessInfo`, `JSONDecoder`, `JSONEncoder`, `FormatStyle`)
// come directly from `FoundationEssentials` without linking `Foundation`,
// `FoundationInternationalization`, `_FoundationICU`, or `FoundationNetworking`.

// MARK: - CoreGraphics Geometry Types (missing from FoundationEssentials)

public typealias CGFloat = Double

public struct CGPoint: Equatable, Hashable, Codable, Sendable {
  public var x: CGFloat
  public var y: CGFloat

  public static let zero = CGPoint(x: 0, y: 0)

  public init() { self.x = 0; self.y = 0 }
  public init(x: CGFloat, y: CGFloat) { self.x = x; self.y = y }
  public init(x: Int, y: Int) { self.x = CGFloat(x); self.y = CGFloat(y) }
}

public struct CGSize: Equatable, Hashable, Codable, Sendable {
  public var width: CGFloat
  public var height: CGFloat

  public static let zero = CGSize(width: 0, height: 0)

  public init() { self.width = 0; self.height = 0 }
  public init(width: CGFloat, height: CGFloat) { self.width = width; self.height = height }
  public init(width: Int, height: Int) { self.width = CGFloat(width); self.height = CGFloat(height) }
}

public struct CGVector: Equatable, Hashable, Codable, Sendable {
  public var dx: CGFloat
  public var dy: CGFloat

  public static let zero = CGVector(dx: 0, dy: 0)

  public init() { self.dx = 0; self.dy = 0 }
  public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }
  public init(dx: Int, dy: Int) { self.dx = CGFloat(dx); self.dy = CGFloat(dy) }
}

public struct CGRect: Equatable, Hashable, Codable, Sendable {
  public var origin: CGPoint
  public var size: CGSize

  public static let zero = CGRect(origin: .zero, size: .zero)
  public static let null = CGRect(
    origin: CGPoint(x: .infinity, y: .infinity),
    size: CGSize(width: 0, height: 0)
  )
  public static let infinite = CGRect(
    origin: CGPoint(x: -.greatestFiniteMagnitude / 2, y: -.greatestFiniteMagnitude / 2),
    size: CGSize(width: .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
  )

  public init() { self.origin = .zero; self.size = .zero }
  public init(origin: CGPoint, size: CGSize) { self.origin = origin; self.size = size }
  public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
    self.origin = CGPoint(x: x, y: y)
    self.size = CGSize(width: width, height: height)
  }
  public init(x: Int, y: Int, width: Int, height: Int) {
    self.origin = CGPoint(x: CGFloat(x), y: CGFloat(y))
    self.size = CGSize(width: CGFloat(width), height: CGFloat(height))
  }

  public var width: CGFloat { abs(size.width) }
  public var height: CGFloat { abs(size.height) }
  public var minX: CGFloat { min(origin.x, origin.x + size.width) }
  public var midX: CGFloat { minX + width / 2 }
  public var maxX: CGFloat { max(origin.x, origin.x + size.width) }
  public var minY: CGFloat { min(origin.y, origin.y + size.height) }
  public var midY: CGFloat { minY + height / 2 }
  public var maxY: CGFloat { max(origin.y, origin.y + size.height) }
  public var isNull: Bool { origin.x.isInfinite || origin.y.isInfinite }
  public var isEmpty: Bool { isNull || size.width == 0 || size.height == 0 }
  public var standardized: CGRect {
    isNull ? .null : CGRect(x: minX, y: minY, width: width, height: height)
  }
  public var integral: CGRect {
    guard !isNull else { return .null }
    let x1 = floor(minX), y1 = floor(minY)
    let x2 = ceil(maxX), y2 = ceil(maxY)
    return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
  }

  public func insetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
    guard !isNull else { return .null }
    let s = standardized
    let nw = s.size.width - 2 * dx
    let nh = s.size.height - 2 * dy
    if nw < 0 || nh < 0 { return .null }
    return CGRect(x: s.origin.x + dx, y: s.origin.y + dy, width: nw, height: nh)
  }

  public func offsetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
    isNull ? .null : CGRect(origin: CGPoint(x: origin.x + dx, y: origin.y + dy), size: size)
  }

  public func contains(_ point: CGPoint) -> Bool {
    guard !isEmpty else { return false }
    return point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
  }

  public func contains(_ rect: CGRect) -> Bool {
    guard !isNull, !rect.isNull else { return false }
    return rect.minX >= minX && rect.maxX <= maxX && rect.minY >= minY && rect.maxY <= maxY
  }

  public func intersects(_ other: CGRect) -> Bool {
    !intersection(other).isNull
  }

  public func intersection(_ other: CGRect) -> CGRect {
    guard !isNull, !other.isNull else { return .null }
    let x1 = max(minX, other.minX)
    let y1 = max(minY, other.minY)
    let x2 = min(maxX, other.maxX)
    let y2 = min(maxY, other.maxY)
    if x2 < x1 || y2 < y1 { return .null }
    return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
  }

  public func union(_ other: CGRect) -> CGRect {
    if isNull { return other.standardized }
    if other.isNull { return standardized }
    let x1 = min(minX, other.minX)
    let y1 = min(minY, other.minY)
    let x2 = max(maxX, other.maxX)
    let y2 = max(maxY, other.maxY)
    return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
  }
}

// MARK: - NSObject & NSNull

open class NSObject: Hashable, CustomStringConvertible, @unchecked Sendable {
  public init() {}

  public static func == (lhs: NSObject, rhs: NSObject) -> Bool {
    lhs === rhs
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(ObjectIdentifier(self))
  }

  open var description: String {
    "<\(type(of: self)): \(ObjectIdentifier(self))>"
  }
}

public protocol NSObjectProtocol: AnyObject {}
extension NSObject: NSObjectProtocol {}

public final class NSNull: NSObject, @unchecked Sendable {
  public static let shared = NSNull()
}

// MARK: - NSLock & NSRecursiveLock

public final class NSLock: @unchecked Sendable {
  #if os(Windows)
    private var cs = CRITICAL_SECTION()
    public init() { InitializeCriticalSection(&cs) }
    deinit { DeleteCriticalSection(&cs) }
    public func `try`() -> Bool { TryEnterCriticalSection(&cs) }
    public func lock() { EnterCriticalSection(&cs) }
    public func unlock() { LeaveCriticalSection(&cs) }
  #elseif os(WASI)
    public init() {}
    public func lock() {}
    public func unlock() {}
  #else
    private var mutex = pthread_mutex_t()
    public init() { pthread_mutex_init(&mutex, nil) }
    deinit { pthread_mutex_destroy(&mutex) }
    public func `try`() -> Bool { pthread_mutex_trylock(&mutex) == 0 }
    public func lock() { pthread_mutex_lock(&mutex) }
    public func unlock() { pthread_mutex_unlock(&mutex) }
  #endif

  @_disfavoredOverload
  public func withLock<R>(_ body: () throws -> R) rethrows -> R {
    lock()
    defer { unlock() }
    return try body()
  }
}

public final class NSRecursiveLock: @unchecked Sendable {
  #if os(Windows)
    private var cs = CRITICAL_SECTION()
    public init() { InitializeCriticalSection(&cs) }
    deinit { DeleteCriticalSection(&cs) }
    public func lock() { EnterCriticalSection(&cs) }
    public func unlock() { LeaveCriticalSection(&cs) }
  #elseif os(WASI)
    public init() {}
    public func lock() {}
    public func unlock() {}
  #else
    private var mutex = pthread_mutex_t()
    public init() {
      var attr = pthread_mutexattr_t()
      pthread_mutexattr_init(&attr)
      #if canImport(Glibc) || canImport(Musl)
        pthread_mutexattr_settype(&attr, Int32(PTHREAD_MUTEX_RECURSIVE))
      #else
        pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE)
      #endif
      pthread_mutex_init(&mutex, &attr)
      pthread_mutexattr_destroy(&attr)
    }
    deinit { pthread_mutex_destroy(&mutex) }
    public func lock() { pthread_mutex_lock(&mutex) }
    public func unlock() { pthread_mutex_unlock(&mutex) }
  #endif

  public func withLock<R>(_ body: () throws -> R) rethrows -> R {
    lock()
    defer { unlock() }
    return try body()
  }
}

// MARK: - Thread

public enum Thread {
  #if os(Windows)
    private static let mainThreadID: DWORD = GetCurrentThreadId()
    public static var isMainThread: Bool {
      GetCurrentThreadId() == mainThreadID
    }
    public static func sleep(forTimeInterval ti: TimeInterval) {
      guard ti > 0 else { return }
      let ms = DWORD(min(Double(DWORD.max), (ti * 1000.0).rounded(.up)))
      WinSDK.Sleep(ms)
    }
  #elseif os(WASI)
    public static var isMainThread: Bool { true }
    public static func sleep(forTimeInterval ti: TimeInterval) {}
  #else
    private static let mainThreadID: pthread_t = pthread_self()
    public static var isMainThread: Bool {
      pthread_equal(pthread_self(), mainThreadID) != 0
    }
    public static func sleep(forTimeInterval ti: TimeInterval) {
      guard ti > 0 else { return }
      let secs = Int(ti)
      let nsecs = Int((ti - Double(secs)) * 1_000_000_000.0)
      var req = timespec(tv_sec: secs, tv_nsec: max(0, min(999_999_999, nsecs)))
      nanosleep(&req, nil)
    }
  #endif
}

// MARK: - CharacterSet

public struct CharacterSet: Sendable, Equatable {
  private let predicate: @Sendable (Unicode.Scalar) -> Bool
  private let idTag: String

  private init(idTag: String, predicate: @escaping @Sendable (Unicode.Scalar) -> Bool) {
    self.idTag = idTag
    self.predicate = predicate
  }

  public init(charactersIn string: String) {
    let set = Set(string.unicodeScalars)
    self.idTag = "chars:\(string)"
    self.predicate = { set.contains($0) }
  }

  public static func == (lhs: CharacterSet, rhs: CharacterSet) -> Bool {
    lhs.idTag == rhs.idTag
  }

  public func contains(_ member: Unicode.Scalar) -> Bool {
    predicate(member)
  }

  public func union(_ other: CharacterSet) -> CharacterSet {
    let p1 = predicate
    let p2 = other.predicate
    return CharacterSet(idTag: "(\(idTag)|\(other.idTag))") { p1($0) || p2($0) }
  }

  public var inverted: CharacterSet {
    let p = predicate
    return CharacterSet(idTag: "!\(idTag)") { !p($0) }
  }

  public static let whitespaces = CharacterSet(idTag: "whitespaces") { s in
    s == " " || s == "\t" || s == "\u{00A0}" || s.properties.isWhitespace && !Self.isNewlineScalar(s)
  }

  public static let newlines = CharacterSet(idTag: "newlines") { s in
    Self.isNewlineScalar(s)
  }

  public static let whitespacesAndNewlines = CharacterSet(idTag: "whitespacesAndNewlines") { s in
    s.properties.isWhitespace || Self.isNewlineScalar(s)
  }

  public static let decimalDigits = CharacterSet(idTag: "decimalDigits") { s in
    s.value >= 0x30 && s.value <= 0x39
  }

  public static let letters = CharacterSet(idTag: "letters") { s in
    s.properties.isAlphabetic
  }

  public static let alphanumerics = CharacterSet(idTag: "alphanumerics") { s in
    s.properties.isAlphabetic || (s.value >= 0x30 && s.value <= 0x39)
  }

  public static let controlCharacters = CharacterSet(idTag: "controlCharacters") { s in
    s.value < 0x20 || (s.value >= 0x7F && s.value <= 0x9F)
  }

  public static let punctuationCharacters = CharacterSet(idTag: "punctuationCharacters") { s in
    switch s.properties.generalCategory {
    case .connectorPunctuation, .dashPunctuation, .openPunctuation,
         .closePunctuation, .initialPunctuation, .finalPunctuation,
         .otherPunctuation:
      return true
    default:
      return false
    }
  }

  public static let symbols = CharacterSet(idTag: "symbols") { s in
    switch s.properties.generalCategory {
    case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
      return true
    default:
      return false
    }
  }

  public static let lowercaseLetters = CharacterSet(idTag: "lowercaseLetters") { s in
    s.properties.isLowercase
  }

  public static let uppercaseLetters = CharacterSet(idTag: "uppercaseLetters") { s in
    s.properties.isUppercase
  }

  public static let urlQueryAllowed = CharacterSet(idTag: "urlQueryAllowed") { s in
    let v = s.value
    return (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
      || v == 0x2D || v == 0x2E || v == 0x5F || v == 0x7E || v == 0x2F || v == 0x3F
      || v == 0x3D || v == 0x26 || v == 0x2B
  }

  private static func isNewlineScalar(_ s: Unicode.Scalar) -> Bool {
    s == "\n" || s == "\r" || s == "\u{000B}" || s == "\u{000C}"
      || s == "\u{0085}" || s == "\u{2028}" || s == "\u{2029}"
  }
}

// MARK: - IndexSet

public struct IndexSet: Collection, ExpressibleByArrayLiteral, Equatable, Hashable, Sendable {
  private var elements: [Int]

  public init() { self.elements = [] }
  public init(integer: Int) { self.elements = [integer] }
  public init(integersIn range: Range<Int>) { self.elements = Array(range) }
  public init(integersIn range: ClosedRange<Int>) { self.elements = Array(range) }
  public init(arrayLiteral elements: Int...) {
    self.elements = Array(Set(elements)).sorted()
  }

  public var startIndex: Int { elements.startIndex }
  public var endIndex: Int { elements.endIndex }
  public func index(after i: Int) -> Int { elements.index(after: i) }
  public subscript(position: Int) -> Int { elements[position] }

  public mutating func insert(_ integer: Int) {
    if !elements.contains(integer) {
      elements.append(integer)
      elements.sort()
    }
  }

  public mutating func remove(_ integer: Int) {
    elements.removeAll { $0 == integer }
  }

  public func contains(_ integer: Int) -> Bool {
    elements.contains(integer)
  }
}

public final class NSMutableIndexSet: @unchecked Sendable {
  private var storage = IndexSet()

  public init() {}
  public init(index: Int) { storage.insert(index) }
  public init(indexesIn range: NSRange) { add(in: range) }

  public var count: Int { storage.count }

  public func add(_ value: Int) {
    storage.insert(value)
  }

  public func add(in range: NSRange) {
    guard range.location >= 0, range.length > 0 else { return }
    for i in range.location..<(range.location + range.length) {
      storage.insert(i)
    }
  }

  public func remove(_ value: Int) {
    storage.remove(value)
  }

  public func remove(in range: NSRange) {
    guard range.location >= 0, range.length > 0 else { return }
    for i in range.location..<(range.location + range.length) {
      storage.remove(i)
    }
  }

  public func contains(_ value: Int) -> Bool {
    storage.contains(value)
  }

  public func contains(in range: NSRange) -> Bool {
    guard range.location >= 0, range.length > 0 else { return false }
    for i in range.location..<(range.location + range.length) {
      if !storage.contains(i) { return false }
    }
    return true
  }

  public func intersects(in range: NSRange) -> Bool {
    guard range.location >= 0, range.length > 0 else { return false }
    for i in range.location..<(range.location + range.length) {
      if storage.contains(i) { return true }
    }
    return false
  }
}

// MARK: - NSRange

public let NSNotFound: Int = Int.max

public func NSMaxRange(_ range: NSRange) -> Int {
  range.location + range.length
}

public struct NSRange: Equatable, Hashable, Sendable {
  public var location: Int
  public var length: Int

  public init(location: Int = 0, length: Int = 0) {
    self.location = location
    self.length = length
  }

  public init<R: RangeExpression>(_ region: R, in target: String) where R.Bound == String.Index {
    let r = region.relative(to: target)
    let start = target.utf16.distance(from: target.utf16.startIndex, to: r.lowerBound)
    let len = target.utf16.distance(from: r.lowerBound, to: r.upperBound)
    self.location = start
    self.length = len
  }
}

extension Range where Bound == String.Index {
  public init?(_ nsRange: NSRange, in string: String) {
    guard nsRange.location >= 0, nsRange.length >= 0 else { return nil }
    let utf16 = string.utf16
    guard let from16 = utf16.index(utf16.startIndex, offsetBy: nsRange.location, limitedBy: utf16.endIndex),
          let to16 = utf16.index(from16, offsetBy: nsRange.length, limitedBy: utf16.endIndex),
          let from = String.Index(from16, within: string),
          let to = String.Index(to16, within: string)
    else { return nil }
    self = from..<to
  }
}

// MARK: - String Helpers Missing from FoundationEssentials

extension String {
  public func replacingOccurrences(
    of target: String,
    with replacement: String,
    options: CompareOptions = [],
    range searchRange: Range<String.Index>? = nil
  ) -> String {
    guard !target.isEmpty else { return self }
    let bounds = searchRange ?? (startIndex..<endIndex)
    #if !CROSS_SWIFTUI_ZERO_FOUNDATION && !os(WASI)
      if options.contains(.regularExpression) {
        var regexOptions: NSRegularExpression.Options = []
        if options.contains(.caseInsensitive) { regexOptions.insert(.caseInsensitive) }
        guard let regex = try? NSRegularExpression(pattern: target, options: regexOptions) else {
          return self
        }
        return regex.stringByReplacingMatches(
          in: self,
          range: NSRange(bounds, in: self),
          withTemplate: replacement
        )
      }
    #endif
    let ci = options.contains(.caseInsensitive)
    var out = String(self[startIndex..<bounds.lowerBound])
    var cursor = bounds.lowerBound
    while cursor < bounds.upperBound {
      if let found = self._findRange(
        of: target, startingAt: cursor, endingAt: bounds.upperBound, caseInsensitive: ci
      ) {
        out.append(contentsOf: self[cursor..<found.lowerBound])
        out.append(replacement)
        cursor = found.upperBound
      } else {
        out.append(contentsOf: self[cursor..<bounds.upperBound])
        break
      }
    }
    out.append(contentsOf: self[bounds.upperBound..<endIndex])
    return out
  }

  public func trimmingCharacters(in set: CharacterSet) -> String {
    let scalars = unicodeScalars
    var start = scalars.startIndex
    while start < scalars.endIndex && set.contains(scalars[start]) {
      start = scalars.index(after: start)
    }
    var end = scalars.endIndex
    while end > start {
      let prev = scalars.index(before: end)
      if set.contains(scalars[prev]) {
        end = prev
      } else {
        break
      }
    }
    return String(scalars[start..<end])
  }

  public func components(separatedBy separator: CharacterSet) -> [String] {
    var result: [String] = []
    var current = String.UnicodeScalarView()
    for scalar in unicodeScalars {
      if separator.contains(scalar) {
        result.append(String(current))
        current = String.UnicodeScalarView()
      } else {
        current.append(scalar)
      }
    }
    result.append(String(current))
    return result
  }

  public func components(separatedBy separator: String) -> [String] {
    guard !separator.isEmpty else { return [self] }
    var result: [String] = []
    var cursor = startIndex
    while cursor < endIndex {
      if let found = _findRange(
        of: separator,
        startingAt: cursor,
        endingAt: endIndex,
        caseInsensitive: false
      ) {
        result.append(String(self[cursor..<found.lowerBound]))
        cursor = found.upperBound
      } else {
        result.append(String(self[cursor..<endIndex]))
        return result
      }
    }
    result.append("")
    return result
  }

  public func range(
    of aString: String,
    options mask: CompareOptions = [],
    range searchRange: Range<String.Index>? = nil
  ) -> Range<String.Index>? {
    let bounds = searchRange ?? (startIndex..<endIndex)
    guard !aString.isEmpty else { return nil }
    #if !CROSS_SWIFTUI_ZERO_FOUNDATION && !os(WASI)
      if mask.contains(.regularExpression) {
        var regexOptions: NSRegularExpression.Options = []
        if mask.contains(.caseInsensitive) { regexOptions.insert(.caseInsensitive) }
        guard let regex = try? NSRegularExpression(pattern: aString, options: regexOptions) else {
          return nil
        }
        let nsBounds = NSRange(bounds, in: self)
        let matchOptions: NSRegularExpression.MatchingOptions =
          mask.contains(.anchored) ? [.anchored] : []
        if mask.contains(.backwards) {
          guard let last = regex.matches(in: self, options: matchOptions, range: nsBounds).last
          else { return nil }
          return Range(last.range, in: self)
        }
        guard let first = regex.firstMatch(in: self, options: matchOptions, range: nsBounds)
        else { return nil }
        return Range(first.range, in: self)
      }
    #endif
    let ci = mask.contains(.caseInsensitive)
    if mask.contains(.backwards) {
      var lastMatch: Range<String.Index>?
      var cursor = bounds.lowerBound
      while cursor < bounds.upperBound {
        guard let m = _findRange(of: aString, startingAt: cursor, endingAt: bounds.upperBound, caseInsensitive: ci)
        else { break }
        lastMatch = m
        cursor = index(after: m.lowerBound)
      }
      return lastMatch
    }
    return _findRange(of: aString, startingAt: bounds.lowerBound, endingAt: bounds.upperBound, caseInsensitive: ci)
  }

  private func _findRange(
    of needle: String,
    startingAt start: String.Index,
    endingAt limit: String.Index? = nil,
    caseInsensitive: Bool
  ) -> Range<String.Index>? {
    let end = limit ?? endIndex
    let needleChars = caseInsensitive ? Array(needle.lowercased()) : Array(needle)
    let count = needleChars.count
    guard count > 0 else { return nil }
    var cursor = start
    while cursor < end {
      var h = cursor
      var matched = true
      for j in 0..<count {
        if h >= end { matched = false; break }
        let hc = caseInsensitive ? Character(String(self[h]).lowercased()) : self[h]
        if hc != needleChars[j] {
          matched = false
          break
        }
        h = index(after: h)
      }
      if matched {
        return cursor..<h
      }
      cursor = index(after: cursor)
    }
    return nil
  }

  public func localizedCaseInsensitiveContains<T: StringProtocol>(_ other: T) -> Bool {
    guard !other.isEmpty else { return false }
    return range(of: String(other), options: .caseInsensitive) != nil
  }

  public func localizedStandardContains<T: StringProtocol>(_ other: T) -> Bool {
    localizedCaseInsensitiveContains(other)
  }

  public var capitalized: String {
    var out = ""
    var atBoundary = true
    for ch in self {
      if ch.isLetter || ch.isNumber {
        out.append(atBoundary ? ch.uppercased() : ch.lowercased())
        atBoundary = false
      } else {
        out.append(ch)
        atBoundary = true
      }
    }
    return out
  }

  public init(format: String, _ arguments: any CVarArg...) {
    self.init(format: format, arguments: arguments)
  }

  public init(format: String, arguments: [any CVarArg]) {
    var out = ""
    var argIdx = 0
    var i = format.startIndex
    while i < format.endIndex {
      let ch = format[i]
      if ch != "%" {
        out.append(ch)
        i = format.index(after: i)
        continue
      }
      var j = format.index(after: i)
      if j < format.endIndex && format[j] == "%" {
        out.append("%")
        i = format.index(after: j)
        continue
      }
      var zeroPad = false
      var widthStr = ""
      var precStr: String? = nil
      while j < format.endIndex && (format[j] == "-" || format[j] == "+" || format[j] == " " || format[j] == "0") {
        if format[j] == "0" { zeroPad = true }
        j = format.index(after: j)
      }
      while j < format.endIndex && format[j].isASCII && format[j].isNumber {
        widthStr.append(format[j])
        j = format.index(after: j)
      }
      if j < format.endIndex && format[j] == "." {
        j = format.index(after: j)
        var p = ""
        while j < format.endIndex && format[j].isASCII && format[j].isNumber {
          p.append(format[j])
          j = format.index(after: j)
        }
        precStr = p
      }
      while j < format.endIndex && (format[j] == "l" || format[j] == "h" || format[j] == "z") {
        j = format.index(after: j)
      }
      guard j < format.endIndex else {
        out.append(contentsOf: format[i..<format.endIndex])
        break
      }
      let spec = format[j]
      let width = Int(widthStr) ?? 0
      let arg: (any CVarArg)? = argIdx < arguments.count ? arguments[argIdx] : nil
      argIdx += 1
      var rendered = ""
      switch spec {
      case "d", "i", "u":
        let val: Int64
        if let v = arg as? Int { val = Int64(v) }
        else if let v = arg as? Int64 { val = v }
        else if let v = arg as? Int32 { val = Int64(v) }
        else if let v = arg as? UInt { val = Int64(v) }
        else if let v = arg as? UInt32 { val = Int64(v) }
        else { val = 0 }
        let neg = val < 0
        var digits = String(neg ? -val : val)
        if zeroPad && width > 0 {
          let target = Swift.max(0, width - (neg ? 1 : 0))
          while digits.count < target { digits = "0" + digits }
        }
        rendered = (neg ? "-" : "") + digits
      case "x", "X":
        let val: UInt64
        if let v = arg as? Int { val = UInt64(bitPattern: Int64(v)) }
        else if let v = arg as? UInt { val = UInt64(v) }
        else if let v = arg as? UInt32 { val = UInt64(v) }
        else if let v = arg as? UInt64 { val = v }
        else { val = 0 }
        var hex = String(val, radix: 16, uppercase: spec == "X")
        if zeroPad && width > 0 {
          while hex.count < width { hex = "0" + hex }
        }
        rendered = hex
      case "f", "F", "g", "G":
        let val: Double
        if let v = arg as? Double { val = v }
        else if let v = arg as? Float { val = Double(v) }
        else if let v = arg as? Int { val = Double(v) }
        else { val = 0 }
        let prec = precStr.flatMap(Int.init) ?? 6
        if !val.isFinite {
          rendered = String(val)
        } else if prec <= 0 {
          rendered = String(Int64(val.rounded()))
        } else {
          let clamped = Swift.min(prec, 12)
          var factor = 1.0
          for _ in 0..<clamped { factor *= 10.0 }
          let rounded = (val * factor).rounded() / factor
          let neg = rounded < 0 || (rounded == 0 && val.sign == .minus)
          let absVal = abs(rounded)
          let whole = Int64(absVal)
          let frac = Int64(((absVal - Double(whole)) * factor).rounded())
          var fracStr = String(frac)
          while fracStr.count < clamped { fracStr = "0" + fracStr }
          if fracStr.count > clamped { fracStr = String(fracStr.prefix(clamped)) }
          rendered = "\(neg ? "-" : "")\(whole).\(fracStr)"
        }
      default:
        rendered = arg.map { String(describing: $0) } ?? ""
      }
      if !zeroPad && width > rendered.count {
        rendered = String(repeating: " ", count: width - rendered.count) + rendered
      }
      out.append(rendered)
      i = format.index(after: j)
    }
    self = out
  }
}

// MARK: - UserDefaults

/// Persistent backend for `UserDefaults`.
///
/// The runtime stays free of platform dependencies: a host that links `NativeAPI` installs a
/// provider (see `CrossAppKit.NativeAPIUserDefaultsStore`) so every suite is persisted by
/// `NativeAPI.Preferences` instead of the runtime's own files. Without a provider the runtime
/// falls back to its platform file store.
public protocol UserDefaultsStore: AnyObject, Sendable {
  /// Every persisted value, keyed by default name.
  func load() -> [String: Any]
  /// Persists `changes`; a `nil` value removes the key. Returns `false` when nothing was written.
  func persist(_ changes: [String: Any?]) -> Bool
}

extension UserDefaults {
  /// Returns the persistent store for a suite name (`nil` is the standard suite), or `nil` to
  /// keep the runtime's own file store.
  nonisolated(unsafe) public static var storeProvider: (@Sendable (String?) -> (any UserDefaultsStore)?)?
}

/// Encodes one default as JSON text for string-backed stores such as `NativeAPI.Preferences`.
/// `Data`, `URL` and `Date` are wrapped in a tagged object so they survive the round trip.
public enum UserDefaultsValueCoding {
  private static let dataTag = "__crossswift_data"
  private static let urlTag = "__crossswift_url"
  private static let dateTag = "__crossswift_date"

  public static func encode(_ value: Any) -> String? {
    guard let data = try? JSONSerialization.data(withJSONObject: tag(value)) else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  public static func decode(_ raw: String) -> Any? {
    guard let parsed = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) else { return nil }
    return untag(parsed)
  }

  private static func tag(_ value: Any) -> Any {
    switch value {
    case let data as Data:
      return [dataTag: data.base64EncodedString()]
    case let url as URL:
      return [urlTag: url.absoluteString]
    case let date as Date:
      return [dateTag: date.timeIntervalSinceReferenceDate]
    case let float as Float:
      return Double(float)
    case let int64 as Int64:
      return Int(exactly: int64) ?? Double(int64)
    case let uint as UInt:
      return Int(exactly: uint) ?? Double(uint)
    case let array as [Any]:
      return array.map(tag)
    case let dictionary as [String: Any]:
      return dictionary.mapValues(tag)
    default:
      return value
    }
  }

  private static func untag(_ value: Any) -> Any {
    guard let dictionary = value as? [String: Any], dictionary.count == 1 else { return value }
    if let base64 = dictionary[dataTag] as? String, let data = Data(base64Encoded: base64) {
      return data
    }
    if let url = dictionary[urlTag] as? String {
      return url
    }
    if let interval = dictionary[dateTag] as? Double {
      return Date(timeIntervalSinceReferenceDate: interval)
    }
    return value
  }
}

public final class UserDefaults: @unchecked Sendable {
  public static let standard = UserDefaults(suiteName: nil)

  public static var externalReader: ((String) -> String?)?
  public static var externalWriter: ((String, String?) -> Void)?

  private let lock = NSLock()
  private var storage: [String: Any] = [:]
  private let suiteName: String?
  /// Resolved from `storeProvider`; set once a provider has been consulted for this suite.
  private var store: (any UserDefaultsStore)?
  private var didResolveStore = false
  #if (os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)) && !CROSS_SWIFTUI_ZERO_FOUNDATION
    private var preferences: DesktopPreferences?
  #else
    private let persistenceURL: URL?
  #endif

  public init(suiteName: String? = nil) {
    self.suiteName = suiteName
    if let provider = Self.storeProvider {
      // A provider is consulted once per instance; one installed later still binds lazily.
      didResolveStore = true
      if let store = provider(suiteName) {
        #if !((os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)) && !CROSS_SWIFTUI_ZERO_FOUNDATION)
          self.persistenceURL = nil
        #endif
        self.store = store
        self.storage = store.load()
        return
      }
    }
    #if (os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)) && !CROSS_SWIFTUI_ZERO_FOUNDATION
      preferences = DesktopPreferences(suite: suiteName)
      _ = preferences?.synchronize(&storage)
    #elseif os(WASI)
      self.persistenceURL = nil
    #else
      let appName = ProcessInfo.processInfo.processName.isEmpty
        ? "CrossSwiftApp"
        : ProcessInfo.processInfo.processName
      let effectiveSuite = suiteName.flatMap { $0.isEmpty ? nil : $0 } ?? appName
      let fileName = effectiveSuite + ".defaults.json"
      let base = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/share/CrossSwift", isDirectory: true)
      let url = base.appendingPathComponent(fileName)
      self.persistenceURL = url
      if let data = try? Data(contentsOf: url),
         let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      {
        self.storage = dict
      }
    #endif
  }

  /// Binds a store that a provider installed after this instance was created (for example
  /// `UserDefaults.standard` touched before `runApp`). Values already set in memory win over
  /// the store's contents and are written through.
  private func bindLateStoreIfNeeded() {
    guard !didResolveStore, let provider = Self.storeProvider else { return }
    didResolveStore = true
    guard let store = provider(suiteName) else { return }
    self.store = store
    let pending = storage
    storage = store.load()
    guard !pending.isEmpty else { return }
    for (key, value) in pending { storage[key] = value }
    _ = store.persist(pending.mapValues { $0 })
  }

  @discardableResult
  public func synchronize() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return persistLocked()
  }

  @discardableResult
  private func persistLocked(changing key: String? = nil) -> Bool {
    bindLateStoreIfNeeded()
    if let store {
      guard let key else { return true }
      return store.persist([key: storage[key]])
    }
    #if (os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)) && !CROSS_SWIFTUI_ZERO_FOUNDATION
      return preferences?.synchronize(&storage, changing: key) ?? false
    #else
      guard let url = persistenceURL else { return true }
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      do {
        let data = try JSONSerialization.data(withJSONObject: storage)
        #if os(WASI)
          try data.write(to: url)
        #else
          try data.write(to: url, options: .atomic)
        #endif
        return true
      } catch {
        return false
      }
    #endif
  }

  public func object(forKey defaultName: String) -> Any? {
    lock.lock()
    bindLateStoreIfNeeded()
    let val = storage[defaultName]
    lock.unlock()
    if let val { return val }
    if let ext = Self.externalReader?(defaultName) {
      return ext
    }
    return nil
  }

  public func string(forKey defaultName: String) -> String? {
    if let s = object(forKey: defaultName) as? String { return s }
    return nil
  }

  public func stringArray(forKey defaultName: String) -> [String]? {
    if let arr = object(forKey: defaultName) as? [String] { return arr }
    if let raw = object(forKey: defaultName) as? [Any] {
      return raw.compactMap { $0 as? String }
    }
    return nil
  }

  public func bool(forKey defaultName: String) -> Bool {
    let val = object(forKey: defaultName)
    if let b = val as? Bool { return b }
    if let i = val as? Int { return i != 0 }
    if let d = val as? Double { return d != 0 }
    if let s = val as? String { return s == "true" || s == "1" }
    return false
  }

  public func integer(forKey defaultName: String) -> Int {
    let val = object(forKey: defaultName)
    if let i = val as? Int { return i }
    if let d = val as? Double { return Int(d) }
    if let s = val as? String, let i = Int(s) { return i }
    return 0
  }

  public func double(forKey defaultName: String) -> Double {
    let val = object(forKey: defaultName)
    if let d = val as? Double { return d }
    if let i = val as? Int { return Double(i) }
    if let s = val as? String, let d = Double(s) { return d }
    return 0
  }

  public func float(forKey defaultName: String) -> Float {
    Float(double(forKey: defaultName))
  }

  public func data(forKey defaultName: String) -> Data? {
    let val = object(forKey: defaultName)
    if let d = val as? Data { return d }
    if let s = val as? String { return Data(base64Encoded: s) }
    return nil
  }

  public func url(forKey defaultName: String) -> URL? {
    guard let s = string(forKey: defaultName) else { return nil }
    return URL(string: s)
  }

  public func set(_ value: Any?, forKey defaultName: String) {
    lock.lock()
    if let value {
      #if (os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)) && !CROSS_SWIFTUI_ZERO_FOUNDATION
        storage[defaultName] = (value as? URL)?.absoluteString ?? value
      #else
        if let data = value as? Data {
          storage[defaultName] = data.base64EncodedString()
        } else if let url = value as? URL {
          storage[defaultName] = url.absoluteString
        } else {
          storage[defaultName] = value
        }
      #endif
    } else {
      storage.removeValue(forKey: defaultName)
    }
    persistLocked(changing: defaultName)
    lock.unlock()
    if let writer = Self.externalWriter {
      if let s = value as? String {
        writer(defaultName, s)
      } else if let b = value as? Bool {
        writer(defaultName, b ? "true" : "false")
      } else if let i = value as? Int {
        writer(defaultName, String(i))
      } else if let d = value as? Double {
        writer(defaultName, String(d))
      } else if value == nil {
        writer(defaultName, nil)
      }
    }
  }

  public func removeObject(forKey defaultName: String) {
    set(nil, forKey: defaultName)
  }

  public func dictionaryRepresentation() -> [String: Any] {
    lock.lock()
    defer { lock.unlock() }
    bindLateStoreIfNeeded()
    return storage
  }
}

// MARK: - Bundle

public final class Bundle: NSObject, @unchecked Sendable {
  private static let defaultMainBundleURL: URL = {
    #if os(WASI)
      return URL(fileURLWithPath: "/")
    #else
      // A desktop launcher can provide just the program name in argv[0].
      // The preferences domain must still follow the executable's Info.plist.
      var exePath = CommandLine.arguments.first ?? FileManager.default.currentDirectoryPath
      #if os(Linux) && !CROSS_SWIFTUI_HARMONY
        if let path = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe") {
          exePath = path
        }
      #elseif os(Windows)
        var buffer = [WCHAR](repeating: 0, count: 32768)
        let count = GetModuleFileNameW(nil, &buffer, DWORD(buffer.count))
        if count > 0 && Int(count) < buffer.count {
          exePath = String(decoding: buffer.prefix(Int(count)), as: UTF16.self)
        }
      #endif
      return URL(fileURLWithPath: exePath).deletingLastPathComponent()
    #endif
  }()

  public static let main = Bundle(isMain: true)

  private let isMainBundle: Bool
  private let fixedBundleURL: URL
  private let fixedInfoDictionary: [String: Any]?

  public var bundleURL: URL {
    if isMainBundle, let configured = BundleLocalizationResolver.shared.configuredMainBundleURL {
      return configured
    }
    return fixedBundleURL
  }

  public var bundlePath: String { bundleURL.path }

  public var resourceURL: URL? {
    #if os(WASI)
      if isMainBundle && BundleLocalizationResolver.shared.configuredMainBundleURL == nil {
        let res = bundleURL.appendingPathComponent("Resources", isDirectory: true)
        if FileManager.default.fileExists(atPath: res.path) {
          return res
        }
        return res
      }
    #endif
    return BundleLocalizationResolver.resolveResourceURL(for: bundleURL)
  }

  public var resourcePath: String? { resourceURL?.path }
  public var bundleIdentifier: String? { infoDictionary?["CFBundleIdentifier"] as? String }
  public var developmentLocalization: String? {
    infoDictionary?["CFBundleDevelopmentRegion"] as? String
  }

  public var infoDictionary: [String: Any]? {
    if isMainBundle, let configured = BundleLocalizationResolver.shared.configuredMainBundleURL {
      return Self.readInfo(at: configured) ?? fixedInfoDictionary
    }
    return fixedInfoDictionary
  }

  public var localizations: [String] {
    BundleLocalizationResolver.shared.localizations(inBundleURL: bundleURL, resourceURL: resourceURL)
  }

  public var preferredLocalizations: [String] {
    BundleLocalizationResolver.preferredLocalizations(
      from: localizations,
      forPreferences: nil,
      developmentRegion: developmentLocalization
    )
  }

  public static func preferredLocalizations(
    from localizationsArray: [String],
    forPreferences preferencesArray: [String]? = nil
  ) -> [String] {
    BundleLocalizationResolver.preferredLocalizations(
      from: localizationsArray,
      forPreferences: preferencesArray
    )
  }

  public func object(forInfoDictionaryKey key: String) -> Any? {
    infoDictionary?[key]
  }

  private static func readInfo(at root: URL) -> [String: Any]? {
    #if !CROSS_SWIFTUI_ZERO_FOUNDATION && !os(WASI)
      for name in ["Contents/Info.plist", "Contents/Resources/Info.plist", "Resources/Info.plist", "Info.plist"] {
        let url = root.appendingPathComponent(name)
        if let data = try? Data(contentsOf: url),
          let info = try? PropertyListDecoder().decode([String: PlistValue].self, from: data)
        {
          return info.mapValues(\.value)
        }
      }
    #endif
    return nil
  }

  private init(isMain: Bool) {
    self.isMainBundle = isMain
    self.fixedBundleURL = Self.defaultMainBundleURL
    self.fixedInfoDictionary = Self.readInfo(at: Self.defaultMainBundleURL)
    super.init()
  }

  public init?(path: String) {
    guard !path.isEmpty else { return nil }
    self.isMainBundle = false
    self.fixedBundleURL = URL(fileURLWithPath: path)
    self.fixedInfoDictionary = Self.readInfo(at: fixedBundleURL)
    super.init()
  }

  public init?(url: URL) {
    self.isMainBundle = false
    self.fixedBundleURL = url
    self.fixedInfoDictionary = Self.readInfo(at: fixedBundleURL)
    super.init()
  }

  public func url(
    forResource name: String?,
    withExtension ext: String?,
    subdirectory subpath: String? = nil
  ) -> URL? {
    url(forResource: name, withExtension: ext, subdirectory: subpath, localization: nil)
  }

  public func url(
    forResource name: String?,
    withExtension ext: String?,
    subdirectory subpath: String?,
    localization localizationName: String?
  ) -> URL? {
    guard let name, !name.isEmpty else { return nil }
    let extLower = ext?.lowercased() ?? ""
    let fileName = (ext?.isEmpty == false) ? "\(name).\(ext!)" : name
    let fm = FileManager.default

    var roots: [URL] = []
    if let res = resourceURL { roots.append(res) }
    let contentsRes = bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
    if !roots.contains(contentsRes) { roots.append(contentsRes) }
    let directRes = bundleURL.appendingPathComponent("Resources", isDirectory: true)
    if !roots.contains(directRes) { roots.append(directRes) }
    if !roots.contains(bundleURL) { roots.append(bundleURL) }

    if let localizationName, !localizationName.isEmpty {
      let lprojSub = "\(localizationName).lproj"
      for root in roots {
        let lprojBase = root.appendingPathComponent(lprojSub, isDirectory: true)
        let base = (subpath?.isEmpty == false)
          ? lprojBase.appendingPathComponent(subpath!, isDirectory: true)
          : lprojBase
        let candidate = base.appendingPathComponent(fileName)
        if fm.fileExists(atPath: candidate.path) {
          return candidate
        }
      }
      if extLower == "strings",
         let virtualURL = BundleLocalizationResolver.shared.virtualStringsURL(
           tableName: name,
           language: localizationName,
           bundleURL: bundleURL
         )
      {
        return virtualURL
      }
    }

    for root in roots {
      let base = (subpath?.isEmpty == false)
        ? root.appendingPathComponent(subpath!, isDirectory: true)
        : root
      let candidate = base.appendingPathComponent(fileName)
      if fm.fileExists(atPath: candidate.path) {
        return candidate
      }
      // Case-insensitive match for `.lproj` directories on case-sensitive filesystems.
      if extLower == "lproj",
         let entries = try? fm.contentsOfDirectory(atPath: base.path)
      {
        let targetNorm = BundleLocalizationResolver.normalizeLanguageTag(name)
        for entry in entries where entry.lowercased().hasSuffix(".lproj") {
          let lang = String(entry.dropLast(".lproj".count))
          if BundleLocalizationResolver.normalizeLanguageTag(lang) == targetNorm {
            return base.appendingPathComponent(entry, isDirectory: true)
          }
        }
      }
    }

    // Virtual in-memory `.lproj` / `.strings` lookup (used on WASI Web).
    if extLower == "lproj", subpath == nil || subpath?.isEmpty == true {
      if let virtualURL = BundleLocalizationResolver.shared.virtualLprojURL(
        forLanguage: name,
        bundleRoot: bundleURL.path
      ) {
        return virtualURL
      }
    }
    if extLower == "strings", subpath == nil || subpath?.isEmpty == true {
      if let virtualURL = BundleLocalizationResolver.shared.virtualStringsURL(
        tableName: name,
        language: localizationName,
        bundleURL: bundleURL
      ) {
        return virtualURL
      }
    }
    return nil
  }

  public func path(
    forResource name: String?,
    ofType ext: String?,
    inDirectory subpath: String? = nil
  ) -> String? {
    url(forResource: name, withExtension: ext, subdirectory: subpath)?.path
  }

  public func path(
    forResource name: String?,
    ofType ext: String?,
    inDirectory subpath: String?,
    forLocalization localizationName: String?
  ) -> String? {
    url(
      forResource: name,
      withExtension: ext,
      subdirectory: subpath,
      localization: localizationName
    )?.path
  }

  public func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
    BundleLocalizationResolver.shared.localizedString(
      forKey: key,
      value: value,
      table: tableName,
      bundleURL: bundleURL,
      resourceURL: resourceURL,
      developmentRegion: developmentLocalization
    )
  }
}

public func NSLocalizedString(
  _ key: String,
  tableName: String? = nil,
  bundle: Bundle = .main,
  value: String = "",
  comment: String
) -> String {
  bundle.localizedString(forKey: key, value: value, table: tableName)
}

// MARK: - Formatter & NumberFormatter

public final class NSNumber: NSObject, @unchecked Sendable {
  public let doubleValue: Double
  public var intValue: Int { Int(doubleValue) }
  public var floatValue: Float { Float(doubleValue) }
  public var boolValue: Bool { doubleValue != 0 }

  public init(value: Double) { self.doubleValue = value; super.init() }
  public init(value: Int) { self.doubleValue = Double(value); super.init() }
}

open class Formatter: NSObject, @unchecked Sendable {
  open func string(for obj: Any?) -> String? {
    guard let obj else { return nil }
    return String(describing: obj)
  }
}

open class NumberFormatter: Formatter, @unchecked Sendable {
  public enum Style: UInt, Sendable {
    case none = 0
    case decimal = 1
    case currency = 2
    case percent = 3
    case scientific = 4
  }

  public var numberStyle: Style = .none
  public var minimumFractionDigits: Int = 0
  public var maximumFractionDigits: Int = 6
  public var usesGroupingSeparator: Bool = false

  open override func string(for obj: Any?) -> String? {
    guard let obj else { return nil }
    let value: Double
    if let d = obj as? Double {
      value = d
    } else if let i = obj as? Int {
      value = Double(i)
    } else if let f = obj as? Float {
      value = Double(f)
    } else if let n = obj as? NSNumber {
      value = n.doubleValue
    } else {
      return String(describing: obj)
    }
    switch numberStyle {
    case .percent:
      return "\(Int((value * 100).rounded()))%"
    case .currency:
      return "$\(Self.formatDecimal(value, minFrac: max(minimumFractionDigits, 2), maxFrac: max(maximumFractionDigits, 2)))"
    default:
      return Self.formatDecimal(value, minFrac: minimumFractionDigits, maxFrac: maximumFractionDigits)
    }
  }

  open func number(from string: String) -> NSNumber? {
    let cleaned = string
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: ",", with: "")
      .replacingOccurrences(of: "$", with: "")
    if cleaned.hasSuffix("%"), let d = Double(cleaned.dropLast()) {
      return NSNumber(value: d / 100.0)
    }
    guard let d = Double(cleaned) else { return nil }
    return NSNumber(value: d)
  }

  private static func formatDecimal(_ value: Double, minFrac: Int, maxFrac: Int) -> String {
    if value.isNaN || value.isInfinite { return String(value) }
    if maxFrac <= 0 {
      return String(Int(value.rounded()))
    }
    var factor = 1.0
    for _ in 0..<maxFrac { factor *= 10.0 }
    let rounded = (value * factor).rounded() / factor
    let raw = String(rounded)
    guard minFrac > 0 else {
      if raw.hasSuffix(".0") { return String(raw.dropLast(2)) }
      return raw
    }
    let parts = raw.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
    let intPart = String(parts[0])
    var fracPart = parts.count > 1 ? String(parts[1]) : ""
    while fracPart.count < minFrac { fracPart.append("0") }
    if fracPart.count > maxFrac { fracPart = String(fracPart.prefix(maxFrac)) }
    return "\(intPart).\(fracPart)"
  }
}

// MARK: - JSONSerialization

public enum JSONSerialization {
  public struct ReadingOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let mutableContainers = ReadingOptions(rawValue: 1 << 0)
    public static let fragmentsAllowed = ReadingOptions(rawValue: 1 << 2)
  }

  public enum JSONError: Error {
    case invalidJSON
  }

  public static func jsonObject(with data: Data, options: ReadingOptions = []) throws -> Any {
    var parser = Parser(bytes: Array(data))
    let value = try parser.parseValue()
    parser.skipWhitespace()
    guard parser.index == parser.bytes.count else { throw JSONError.invalidJSON }
    return value
  }

  public static func data(withJSONObject obj: Any) throws -> Data {
    var out = ""
    try serialize(obj, into: &out)
    return Data(out.utf8)
  }

  private static func serialize(_ obj: Any, into out: inout String) throws {
    if obj is NSNull {
      out.append("null")
    } else if let b = obj as? Bool {
      out.append(b ? "true" : "false")
    } else if let i = obj as? Int {
      out.append(String(i))
    } else if let d = obj as? Double {
      out.append(d.isFinite ? String(d) : "0")
    } else if let s = obj as? String {
      appendEscapedString(s, into: &out)
    } else if let arr = obj as? [Any] {
      out.append("[")
      for (idx, item) in arr.enumerated() {
        if idx > 0 { out.append(",") }
        try serialize(item, into: &out)
      }
      out.append("]")
    } else if let dict = obj as? [String: Any] {
      out.append("{")
      var first = true
      for (k, v) in dict {
        if !first { out.append(",") }
        first = false
        appendEscapedString(k, into: &out)
        out.append(":")
        try serialize(v, into: &out)
      }
      out.append("}")
    } else {
      appendEscapedString(String(describing: obj), into: &out)
    }
  }

  private static func appendEscapedString(_ s: String, into out: inout String) {
    out.append("\"")
    for ch in s {
      switch ch {
      case "\"": out.append("\\\"")
      case "\\": out.append("\\\\")
      case "\n": out.append("\\n")
      case "\r": out.append("\\r")
      case "\t": out.append("\\t")
      default: out.append(ch)
      }
    }
    out.append("\"")
  }

  private struct Parser {
    let bytes: [UInt8]
    var index: Int = 0

    mutating func skipWhitespace() {
      while index < bytes.count {
        switch bytes[index] {
        case 0x20, 0x09, 0x0A, 0x0D: index += 1
        default: return
        }
      }
    }

    mutating func parseValue() throws -> Any {
      skipWhitespace()
      guard index < bytes.count else { throw JSONError.invalidJSON }
      switch bytes[index] {
      case 0x7B: return try parseObject()
      case 0x5B: return try parseArray()
      case 0x22: return try parseString()
      case 0x74:
        try expect([0x74, 0x72, 0x75, 0x65])
        return true
      case 0x66:
        try expect([0x66, 0x61, 0x6C, 0x73, 0x65])
        return false
      case 0x6E:
        try expect([0x6E, 0x75, 0x6C, 0x6C])
        return NSNull.shared
      default:
        return try parseNumber()
      }
    }

    mutating func expect(_ seq: [UInt8]) throws {
      guard index + seq.count <= bytes.count else { throw JSONError.invalidJSON }
      for (offset, b) in seq.enumerated() {
        if bytes[index + offset] != b { throw JSONError.invalidJSON }
      }
      index += seq.count
    }

    mutating func parseObject() throws -> [String: Any] {
      index += 1 // '{'
      var dict: [String: Any] = [:]
      skipWhitespace()
      if index < bytes.count && bytes[index] == 0x7D {
        index += 1
        return dict
      }
      while true {
        skipWhitespace()
        guard index < bytes.count && bytes[index] == 0x22 else { throw JSONError.invalidJSON }
        let key = try parseString()
        skipWhitespace()
        guard index < bytes.count && bytes[index] == 0x3A else { throw JSONError.invalidJSON }
        index += 1
        let val = try parseValue()
        dict[key] = val
        skipWhitespace()
        guard index < bytes.count else { throw JSONError.invalidJSON }
        if bytes[index] == 0x7D {
          index += 1
          return dict
        }
        guard bytes[index] == 0x2C else { throw JSONError.invalidJSON }
        index += 1
      }
    }

    mutating func parseArray() throws -> [Any] {
      index += 1 // '['
      var arr: [Any] = []
      skipWhitespace()
      if index < bytes.count && bytes[index] == 0x5D {
        index += 1
        return arr
      }
      while true {
        let val = try parseValue()
        arr.append(val)
        skipWhitespace()
        guard index < bytes.count else { throw JSONError.invalidJSON }
        if bytes[index] == 0x5D {
          index += 1
          return arr
        }
        guard bytes[index] == 0x2C else { throw JSONError.invalidJSON }
        index += 1
      }
    }

    mutating func parseString() throws -> String {
      index += 1 // '"'
      var buf: [UInt8] = []
      while index < bytes.count {
        let b = bytes[index]
        index += 1
        if b == 0x22 {
          return String(decoding: buf, as: UTF8.self)
        }
        if b == 0x5C {
          guard index < bytes.count else { throw JSONError.invalidJSON }
          let esc = bytes[index]
          index += 1
          switch esc {
          case 0x22: buf.append(0x22)
          case 0x5C: buf.append(0x5C)
          case 0x2F: buf.append(0x2F)
          case 0x62: buf.append(0x08)
          case 0x66: buf.append(0x0C)
          case 0x6E: buf.append(0x0A)
          case 0x72: buf.append(0x0D)
          case 0x74: buf.append(0x09)
          case 0x75:
            let cp = try parseHex4()
            if cp >= 0xD800 && cp <= 0xDBFF,
               index + 5 < bytes.count, bytes[index] == 0x5C, bytes[index + 1] == 0x75
            {
              index += 2
              let low = try parseHex4()
              let combined = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
              if let scalar = Unicode.Scalar(combined) {
                buf.append(contentsOf: String(scalar).utf8)
              }
            } else if let scalar = Unicode.Scalar(cp) {
              buf.append(contentsOf: String(scalar).utf8)
            }
          default: throw JSONError.invalidJSON
          }
        } else {
          buf.append(b)
        }
      }
      throw JSONError.invalidJSON
    }

    mutating func parseHex4() throws -> UInt32 {
      guard index + 4 <= bytes.count else { throw JSONError.invalidJSON }
      var val: UInt32 = 0
      for _ in 0..<4 {
        let b = bytes[index]
        index += 1
        val <<= 4
        if b >= 0x30 && b <= 0x39 { val |= UInt32(b - 0x30) }
        else if b >= 0x41 && b <= 0x46 { val |= UInt32(b - 0x41 + 10) }
        else if b >= 0x61 && b <= 0x66 { val |= UInt32(b - 0x61 + 10) }
        else { throw JSONError.invalidJSON }
      }
      return val
    }

    mutating func parseNumber() throws -> Any {
      let start = index
      var isFloat = false
      if index < bytes.count && bytes[index] == 0x2D { index += 1 }
      while index < bytes.count && bytes[index] >= 0x30 && bytes[index] <= 0x39 { index += 1 }
      if index < bytes.count && bytes[index] == 0x2E {
        isFloat = true
        index += 1
        while index < bytes.count && bytes[index] >= 0x30 && bytes[index] <= 0x39 { index += 1 }
      }
      if index < bytes.count && (bytes[index] == 0x65 || bytes[index] == 0x45) {
        isFloat = true
        index += 1
        if index < bytes.count && (bytes[index] == 0x2B || bytes[index] == 0x2D) { index += 1 }
        while index < bytes.count && bytes[index] >= 0x30 && bytes[index] <= 0x39 { index += 1 }
      }
      let str = String(decoding: bytes[start..<index], as: UTF8.self)
      if !isFloat, let i = Int(str) { return i }
      guard let d = Double(str) else { throw JSONError.invalidJSON }
      return d
    }
  }
}

// MARK: - FileHandle

public final class FileHandle: @unchecked Sendable {
  #if os(WASI)
    public static let standardError = FileHandle()
    public static let standardOutput = FileHandle()
    private init() {}
    public convenience init?(forWritingAtPath path: String) { return nil }
    @discardableResult
    public func seekToEndOfFile() -> UInt64 { 0 }
    public func write(_ data: Data) {}
    public func synchronizeFile() {}
    public func closeFile() {}
    public func close() throws {}
  #else
    #if os(Windows)
      public static let standardError = FileHandle(stream: ucrt.__acrt_iob_func(2), ownsStream: false)
      public static let standardOutput = FileHandle(stream: ucrt.__acrt_iob_func(1), ownsStream: false)
    #else
      public static let standardError = FileHandle(stream: stderr, ownsStream: false)
      public static let standardOutput = FileHandle(stream: stdout, ownsStream: false)
    #endif

    private let stream: UnsafeMutablePointer<FILE>?
    private let ownsStream: Bool

    private init(stream: UnsafeMutablePointer<FILE>?, ownsStream: Bool) {
      self.stream = stream
      self.ownsStream = ownsStream
    }

    public convenience init?(forWritingAtPath path: String) {
      guard let f = fopen(path, "r+b") ?? fopen(path, "wb") else { return nil }
      self.init(stream: f, ownsStream: true)
    }

    deinit {
      if ownsStream, let stream {
        fclose(stream)
      }
    }

    @discardableResult
    public func seekToEndOfFile() -> UInt64 {
      guard let stream else { return 0 }
      fseek(stream, 0, SEEK_END)
      let pos = ftell(stream)
      return pos > 0 ? UInt64(pos) : 0
    }

    public func write(_ data: Data) {
      guard let stream, !data.isEmpty else { return }
      data.withUnsafeBytes { raw in
        if let base = raw.baseAddress {
          _ = fwrite(base, 1, raw.count, stream)
        }
      }
    }

    public func synchronizeFile() {
      if let stream { fflush(stream) }
    }

    public func closeFile() {
      if ownsStream, let stream {
        fflush(stream)
      }
    }

    public func close() throws {
      closeFile()
    }
  #endif
}

// MARK: - RunLoop & Timer

public final class RunLoop: @unchecked Sendable {
  public struct Mode: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let `default` = Mode(rawValue: "kCFRunLoopDefaultMode")
    public static let common = Mode(rawValue: "kCFRunLoopCommonModes")
  }

  public static let main = RunLoop()
  public static var current: RunLoop { main }

  public func add(_ timer: Timer, forMode mode: Mode) {
    timer._startIfNeeded()
  }

  @discardableResult
  public func run(mode: Mode, before limitDate: Date) -> Bool {
    let remaining = limitDate.timeIntervalSinceNow
    if remaining > 0 {
      Thread.sleep(forTimeInterval: remaining)
    }
    return false
  }

  public func run(until limitDate: Date) {
    _ = run(mode: .default, before: limitDate)
  }
}

public final class Timer: @unchecked Sendable {
  private let lock = NSLock()
  private var task: Task<Void, Never>?
  private var invalidated = false
  private let interval: TimeInterval
  private var leeway: TimeInterval = 0
  public var tolerance: TimeInterval {
    get { lock.withLock { leeway } }
    set { lock.withLock { leeway = max(0, newValue) } }
  }
  private let repeats: Bool
  private let block: @Sendable (Timer) -> Void

  public init(
    timeInterval interval: TimeInterval,
    repeats: Bool,
    block: @escaping @Sendable (Timer) -> Void
  ) {
    self.interval = max(0.001, interval)
    self.repeats = repeats
    self.block = block
  }

  @discardableResult
  public static func scheduledTimer(
    withTimeInterval interval: TimeInterval,
    repeats: Bool,
    block: @escaping @Sendable (Timer) -> Void
  ) -> Timer {
    let t = Timer(timeInterval: interval, repeats: repeats, block: block)
    t._startIfNeeded()
    return t
  }

  func _startIfNeeded() {
    lock.lock()
    defer { lock.unlock() }
    guard !invalidated, task == nil else { return }
    let ns = UInt64(interval * 1_000_000_000)
    let repeating = repeats
    let cb = block
    task = Task { @MainActor [weak self] in
      repeat {
        if let tolerance = self?.tolerance, tolerance > 0 {
          try? await Task.sleep(for: .nanoseconds(ns), tolerance: .seconds(tolerance))
        } else {
          try? await Task.sleep(nanoseconds: ns)
        }
        guard let strongSelf = self, !strongSelf.isInvalidated else { return }
        cb(strongSelf)
      } while repeating && !(self?.isInvalidated ?? true)
    }
  }

  private var isInvalidated: Bool {
    lock.lock()
    defer { lock.unlock() }
    return invalidated
  }

  public func invalidate() {
    lock.lock()
    invalidated = true
    let t = task
    task = nil
    lock.unlock()
    t?.cancel()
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

#if !CROSS_SWIFTUI_ZERO_FOUNDATION && !os(WASI)
// MARK: - NSRegularExpression

public final class NSTextCheckingResult: @unchecked Sendable {
  private let ranges: [NSRange]

  internal init(ranges: [NSRange]) {
    self.ranges = ranges
  }

  public var range: NSRange {
    ranges.first ?? NSRange(location: NSNotFound, length: 0)
  }

  public var numberOfRanges: Int {
    ranges.count
  }

  public func range(at idx: Int) -> NSRange {
    guard idx >= 0, idx < ranges.count else {
      return NSRange(location: NSNotFound, length: 0)
    }
    return ranges[idx]
  }
}

public final class NSRegularExpression: @unchecked Sendable {
  public struct Options: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let caseInsensitive = Options(rawValue: 1 << 0)
    public static let allowCommentsAndWhitespace = Options(rawValue: 1 << 1)
    public static let ignoreMetacharacters = Options(rawValue: 1 << 2)
    public static let dotMatchesLineSeparators = Options(rawValue: 1 << 3)
    public static let anchorsMatchLines = Options(rawValue: 1 << 4)
    public static let useUnixLineSeparators = Options(rawValue: 1 << 5)
    public static let useUnicodeWordBoundaries = Options(rawValue: 1 << 6)
  }

  public struct MatchingOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let reportProgress = MatchingOptions(rawValue: 1 << 0)
    public static let reportCompletion = MatchingOptions(rawValue: 1 << 1)
    public static let anchored = MatchingOptions(rawValue: 1 << 2)
    public static let withTransparentBounds = MatchingOptions(rawValue: 1 << 3)
    public static let withoutAnchoringBounds = MatchingOptions(rawValue: 1 << 4)
  }

  public struct MatchingFlags: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let progress = MatchingFlags(rawValue: 1 << 0)
    public static let completed = MatchingFlags(rawValue: 1 << 1)
    public static let hitEnd = MatchingFlags(rawValue: 1 << 2)
    public static let requiredEnd = MatchingFlags(rawValue: 1 << 3)
    public static let internalError = MatchingFlags(rawValue: 1 << 4)
  }

  private struct PatternFlags {
    var caseInsensitive: Bool
    var dotMatchesNewlines: Bool
    var anchorsMatchLineEndings: Bool
  }

  private struct LookbehindCheck: @unchecked Sendable {
    enum Mode: @unchecked Sendable {
      case alwaysMatch
      case singleScalar(Regex<AnyRegexOutput>)
      case endAnchored(Regex<AnyRegexOutput>)
    }

    let syntheticGroupIndex: Int
    let positive: Bool
    let mode: Mode

    func matches(at position: String.Index, in string: String) -> Bool {
      let matched: Bool
      switch mode {
      case .alwaysMatch:
        matched = true
      case .singleScalar(let atomRegex):
        if position == string.startIndex {
          matched = false
        } else {
          let prev = string.unicodeScalars.index(before: position)
          matched = string[prev..<position].wholeMatch(of: atomRegex) != nil
        }
      case .endAnchored(let suffixRegex):
        matched = string[string.startIndex..<position].firstMatch(of: suffixRegex) != nil
      }
      return matched == positive
    }
  }

  public let pattern: String
  public let options: Options
  private let regex: Regex<AnyRegexOutput>
  private let lookbehinds: [LookbehindCheck]
  private let syntheticGroupIndices: Set<Int>

  public init(pattern: String, options: Options = []) throws {
    self.pattern = pattern
    self.options = options
    var effectivePattern = options.contains(.ignoreMetacharacters)
      ? Self.escapedPattern(for: pattern)
      : Self.normalizeICUPattern(pattern)
    if options.contains(.allowCommentsAndWhitespace) {
      effectivePattern = "(?x)" + effectivePattern
    }
    let extracted: (pattern: String, checks: [LookbehindCheck])
    if options.contains(.ignoreMetacharacters) {
      extracted = (effectivePattern, [])
    } else {
      extracted = try Self.extractLookbehinds(
        from: effectivePattern,
        initialFlags: PatternFlags(
          caseInsensitive: options.contains(.caseInsensitive),
          dotMatchesNewlines: options.contains(.dotMatchesLineSeparators),
          anchorsMatchLineEndings: options.contains(.anchorsMatchLines)
        )
      )
    }
    var compiled = try Regex(extracted.pattern).matchingSemantics(.unicodeScalar)
    if options.contains(.caseInsensitive) {
      compiled = compiled.ignoresCase()
    }
    if options.contains(.dotMatchesLineSeparators) {
      compiled = compiled.dotMatchesNewlines()
    }
    if options.contains(.anchorsMatchLines) {
      compiled = compiled.anchorsMatchLineEndings()
    }
    if options.contains(.useUnicodeWordBoundaries) {
      compiled = compiled.wordBoundaryKind(.default)
    }
    self.regex = compiled
    self.lookbehinds = extracted.checks
    self.syntheticGroupIndices = Set(extracted.checks.map(\.syntheticGroupIndex))
  }

  public func matches(
    in string: String,
    options: MatchingOptions = [],
    range: NSRange
  ) -> [NSTextCheckingResult] {
    collectMatches(in: string, options: options, range: range, firstOnly: false)
  }

  public func firstMatch(
    in string: String,
    options: MatchingOptions = [],
    range: NSRange
  ) -> NSTextCheckingResult? {
    collectMatches(in: string, options: options, range: range, firstOnly: true).first
  }

  private func collectMatches(
    in string: String,
    options: MatchingOptions,
    range: NSRange,
    firstOnly: Bool
  ) -> [NSTextCheckingResult] {
    guard let bounds = Range(range, in: string) else { return [] }
    let anchored = options.contains(.anchored)
    if lookbehinds.isEmpty {
      let slice = string[bounds]
      if anchored {
        guard let match = slice.prefixMatch(of: regex) else { return [] }
        return [makeResult(match, in: string)]
      }
      if firstOnly {
        guard let match = slice.firstMatch(of: regex) else { return [] }
        return [makeResult(match, in: string)]
      }
      return slice.matches(of: regex).map { makeResult($0, in: string) }
    }

    if anchored {
      let slice = string[bounds]
      guard let match = slice.prefixMatch(of: regex),
            evaluateLookbehinds(for: match, in: string)
      else { return [] }
      return [makeResult(match, in: string)]
    }

    var results: [NSTextCheckingResult] = []
    var cursor = bounds.lowerBound
    while cursor <= bounds.upperBound {
      let slice = string[cursor..<bounds.upperBound]
      var restartAt: String.Index?
      for match in slice.matches(of: regex) {
        if evaluateLookbehinds(for: match, in: string) {
          results.append(makeResult(match, in: string))
          if firstOnly { return results }
        } else if match.range.lowerBound < bounds.upperBound {
          let nextStart = string.unicodeScalars.index(after: match.range.lowerBound)
          if nextStart < match.range.upperBound {
            // A multi-scalar rejected match may contain a valid match starting
            // at a later offset inside its span; resume scanning right after
            // its start instead of skipping to its end.
            restartAt = nextStart
            break
          }
        }
      }
      guard let nextCursor = restartAt else { break }
      cursor = nextCursor
    }
    return results
  }

  private func evaluateLookbehinds(
    for match: Regex<AnyRegexOutput>.Match,
    in string: String
  ) -> Bool {
    for check in lookbehinds {
      guard check.syntheticGroupIndex < match.output.count else { continue }
      guard let captured = match.output[check.syntheticGroupIndex].range else {
        // Lookbehind was inside an alternation branch that did not participate.
        continue
      }
      if !check.matches(at: captured.lowerBound, in: string) {
        return false
      }
    }
    return true
  }

  public func numberOfMatches(
    in string: String,
    options: MatchingOptions = [],
    range: NSRange
  ) -> Int {
    matches(in: string, options: options, range: range).count
  }

  public func rangeOfFirstMatch(
    in string: String,
    options: MatchingOptions = [],
    range: NSRange
  ) -> NSRange {
    firstMatch(in: string, options: options, range: range)?.range
      ?? NSRange(location: NSNotFound, length: 0)
  }

  public func enumerateMatches(
    in string: String,
    options: MatchingOptions = [],
    range: NSRange,
    using block: (NSTextCheckingResult?, MatchingFlags, UnsafeMutablePointer<Bool>) -> Void
  ) {
    var stop = false
    for result in matches(in: string, options: options, range: range) {
      block(result, [], &stop)
      if stop { return }
    }
    if options.contains(.reportCompletion) {
      block(nil, [.completed], &stop)
    }
  }

  public func stringByReplacingMatches(
    in string: String,
    options: MatchingOptions = [],
    range: NSRange,
    withTemplate templ: String
  ) -> String {
    let found = matches(in: string, options: options, range: range)
    guard !found.isEmpty else { return string }
    var out = ""
    var cursor = string.startIndex
    for result in found {
      guard let matchRange = Range(result.range, in: string), matchRange.lowerBound >= cursor else {
        continue
      }
      out.append(contentsOf: string[cursor..<matchRange.lowerBound])
      out.append(Self.expandTemplate(templ, for: result, in: string))
      cursor = matchRange.upperBound
    }
    out.append(contentsOf: string[cursor..<string.endIndex])
    return out
  }

  public static func escapedPattern(for string: String) -> String {
    let special: Set<Character> = [
      "\\", "*", "+", "?", "|", "{", "}", "[", "]", "(", ")", "^", "$", ".", "#",
    ]
    var out = ""
    out.reserveCapacity(string.count)
    for ch in string {
      if special.contains(ch) { out.append("\\") }
      out.append(ch)
    }
    return out
  }

  public static func escapedTemplate(for string: String) -> String {
    var out = ""
    out.reserveCapacity(string.count)
    for ch in string {
      if ch == "\\" || ch == "$" { out.append("\\") }
      out.append(ch)
    }
    return out
  }

  private func makeResult(
    _ match: Regex<AnyRegexOutput>.Match,
    in string: String
  ) -> NSTextCheckingResult {
    var ranges: [NSRange] = []
    ranges.reserveCapacity(match.output.count - syntheticGroupIndices.count)
    for i in 0..<match.output.count {
      if !syntheticGroupIndices.isEmpty, syntheticGroupIndices.contains(i) {
        continue
      }
      if let subRange = match.output[i].range {
        ranges.append(NSRange(subRange, in: string))
      } else {
        ranges.append(NSRange(location: NSNotFound, length: 0))
      }
    }
    return NSTextCheckingResult(ranges: ranges)
  }

  private static func expandTemplate(
    _ template: String,
    for result: NSTextCheckingResult,
    in string: String
  ) -> String {
    var out = ""
    var i = template.startIndex
    while i < template.endIndex {
      let ch = template[i]
      if ch == "\\" {
        let next = template.index(after: i)
        if next < template.endIndex {
          out.append(template[next])
          i = template.index(after: next)
        } else {
          i = next
        }
        continue
      }
      if ch == "$" {
        let next = template.index(after: i)
        if next < template.endIndex, template[next].isASCII, template[next].isNumber {
          var end = next
          while end < template.endIndex, template[end].isASCII, template[end].isNumber {
            end = template.index(after: end)
          }
          if let group = Int(template[next..<end]), group < result.numberOfRanges {
            let groupRange = result.range(at: group)
            if groupRange.location != NSNotFound, let r = Range(groupRange, in: string) {
              out.append(contentsOf: string[r])
            }
          }
          i = end
          continue
        }
      }
      out.append(ch)
      i = template.index(after: i)
    }
    return out
  }

  /// Rewrites ICU lookbehind assertions (`(?<=...)` / `(?<!...)`), which Swift
  /// `Regex` does not yet support, into zero-width synthetic capture groups
  /// verified against the input string at match time. Original capture group
  /// numbering and numeric backreferences are preserved.
  private static func extractLookbehinds(
    from pattern: String,
    initialFlags: PatternFlags
  ) throws -> (pattern: String, checks: [LookbehindCheck]) {
    guard pattern.contains("(?<=") || pattern.contains("(?<!") else {
      return (pattern, [])
    }

    let chars = Array(pattern)
    var out = ""
    out.reserveCapacity(pattern.count)
    var checks: [LookbehindCheck] = []
    var scopeFlags = [initialFlags]
    var origGroupCount = 0
    var rewrittenGroupCount = 0
    var origToRewritten: [Int: Int] = [:]

    var i = 0
    while i < chars.count {
      let ch = chars[i]
      if ch == "\\" {
        let next = skipEscape(chars, from: i)
        out.append(contentsOf: chars[i..<next])
        i = next
        continue
      }
      if ch == "[" {
        let next = skipCharClass(chars, from: i)
        out.append(contentsOf: chars[i..<next])
        i = next
        continue
      }
      if ch == ")" {
        if scopeFlags.count > 1 { scopeFlags.removeLast() }
        out.append(ch)
        i += 1
        continue
      }
      if ch == "(" {
        if i + 1 < chars.count, chars[i + 1] == "?" {
          // Comment `(?#...)`
          if i + 2 < chars.count, chars[i + 2] == "#" {
            let next = skipComment(chars, from: i)
            out.append(contentsOf: chars[i..<next])
            i = next
            continue
          }
          // Lookbehind `(?<=...)` or `(?<!...)`
          if i + 3 < chars.count,
             chars[i + 2] == "<",
             chars[i + 3] == "=" || chars[i + 3] == "!"
          {
            let positive = chars[i + 3] == "="
            if let close = findMatchingParen(chars, from: i + 4) {
              let sub = String(chars[(i + 4)..<close])
              rewrittenGroupCount += 1
              let check = try compileLookbehind(
                subpattern: sub,
                positive: positive,
                syntheticGroupIndex: rewrittenGroupCount,
                flags: scopeFlags[scopeFlags.count - 1]
              )
              checks.append(check)
              out.append("()")
              i = close + 1
              continue
            }
          }
          // Inline flags `(?im)` or scoped flags `(?im:...)`
          if let (nextFlags, terminator, nextIndex) = parseFlagModifier(
            chars,
            from: i + 2,
            current: scopeFlags[scopeFlags.count - 1]
          ) {
            out.append(contentsOf: chars[i..<nextIndex])
            if terminator == ")" {
              scopeFlags[scopeFlags.count - 1] = nextFlags
            } else {
              scopeFlags.append(nextFlags)
            }
            i = nextIndex
            continue
          }
          // Named capturing group `(?<name>...)`, `(?'name'...)`, `(?P<name>...)`
          if isNamedCaptureStart(chars, at: i) {
            origGroupCount += 1
            rewrittenGroupCount += 1
            origToRewritten[origGroupCount] = rewrittenGroupCount
          }
          scopeFlags.append(scopeFlags[scopeFlags.count - 1])
          out.append("(")
          i += 1
          continue
        }
        // Standard capturing group `(...)`
        origGroupCount += 1
        rewrittenGroupCount += 1
        origToRewritten[origGroupCount] = rewrittenGroupCount
        scopeFlags.append(scopeFlags[scopeFlags.count - 1])
        out.append("(")
        i += 1
        continue
      }
      out.append(ch)
      i += 1
    }

    guard !checks.isEmpty else {
      return (pattern, [])
    }

    let remapped = origToRewritten.contains { $0.key != $0.value }
      ? remapBackreferences(out, origGroupCount: origGroupCount, mapping: origToRewritten)
      : out
    return (remapped, checks)
  }

  private static func compileLookbehind(
    subpattern: String,
    positive: Bool,
    syntheticGroupIndex: Int,
    flags: PatternFlags
  ) throws -> LookbehindCheck {
    if subpattern.isEmpty {
      return LookbehindCheck(
        syntheticGroupIndex: syntheticGroupIndex,
        positive: positive,
        mode: .alwaysMatch
      )
    }
    func applyFlags(_ base: Regex<AnyRegexOutput>) -> Regex<AnyRegexOutput> {
      var r = base.matchingSemantics(.unicodeScalar)
      if flags.caseInsensitive { r = r.ignoresCase() }
      if flags.dotMatchesNewlines { r = r.dotMatchesNewlines() }
      if flags.anchorsMatchLineEndings { r = r.anchorsMatchLineEndings() }
      return r
    }
    if isSingleScalarAtom(subpattern),
       let atomRegex = try? Regex(subpattern)
    {
      return LookbehindCheck(
        syntheticGroupIndex: syntheticGroupIndex,
        positive: positive,
        mode: .singleScalar(applyFlags(atomRegex))
      )
    }
    let suffixRegex = try Regex("(?:" + subpattern + ")\\z")
    return LookbehindCheck(
      syntheticGroupIndex: syntheticGroupIndex,
      positive: positive,
      mode: .endAnchored(applyFlags(suffixRegex))
    )
  }

  /// Returns true when `sub` is guaranteed to match at most one Unicode scalar,
  /// allowing O(1) single-scalar verification instead of scanning the prefix.
  private static func isSingleScalarAtom(_ sub: String) -> Bool {
    let chars = Array(sub)
    guard !chars.isEmpty else { return false }
    if chars.count == 1 {
      let forbidden: Set<Character> = ["\\", "^", "$", "*", "+", "?", "(", ")", "[", "]", "{", "}", "|"]
      return !forbidden.contains(chars[0])
    }
    if chars[0] == "[" {
      let end = skipCharClass(chars, from: 0)
      return end == chars.count && !sub.contains("\\q{")
    }
    if chars[0] == "\\" {
      let second = chars[1]
      if chars.count == 2 {
        let singleScalarEscapes: Set<Character> = [
          "d", "D", "w", "W", "s", "S", "h", "H", "v", "V", "t", "n", "r", "f", "a", "e",
        ]
        if singleScalarEscapes.contains(second) { return true }
        return !second.isLetter && !second.isNumber
      }
      if (second == "p" || second == "P"),
         chars.count >= 4,
         chars[2] == "{",
         chars[chars.count - 1] == "}",
         !chars[3..<(chars.count - 1)].contains("}")
      {
        return true
      }
      if second == "u",
         chars.count >= 4,
         chars[2] == "{",
         chars[chars.count - 1] == "}",
         chars[3..<(chars.count - 1)].allSatisfy(\.isHexDigit)
      {
        return true
      }
      if second == "x",
         chars.count == 4,
         chars[2].isHexDigit,
         chars[3].isHexDigit
      {
        return true
      }
    }
    return false
  }

  private static func skipEscape(_ chars: [Character], from start: Int) -> Int {
    guard start + 1 < chars.count else { return chars.count }
    if chars[start + 1] == "Q" {
      var j = start + 2
      while j + 1 < chars.count {
        if chars[j] == "\\" && chars[j + 1] == "E" { return j + 2 }
        j += 1
      }
      return chars.count
    }
    return start + 2
  }

  private static func skipCharClass(_ chars: [Character], from start: Int) -> Int {
    var j = start + 1
    if j < chars.count, chars[j] == "^" { j += 1 }
    if j < chars.count, chars[j] == "]" { j += 1 }
    while j < chars.count {
      if chars[j] == "\\" {
        j = min(chars.count, j + 2)
        continue
      }
      if chars[j] == "[", j + 1 < chars.count,
         chars[j + 1] == ":" || chars[j + 1] == "." || chars[j + 1] == "="
      {
        let delim = chars[j + 1]
        j += 2
        while j + 1 < chars.count {
          if chars[j] == delim && chars[j + 1] == "]" {
            j += 2
            break
          }
          j += 1
        }
        continue
      }
      if chars[j] == "]" { return j + 1 }
      j += 1
    }
    return chars.count
  }

  private static func skipComment(_ chars: [Character], from start: Int) -> Int {
    var j = start + 3
    while j < chars.count {
      if chars[j] == "\\" {
        j = min(chars.count, j + 2)
        continue
      }
      if chars[j] == ")" { return j + 1 }
      j += 1
    }
    return chars.count
  }

  private static func findMatchingParen(_ chars: [Character], from start: Int) -> Int? {
    var depth = 1
    var j = start
    while j < chars.count {
      let ch = chars[j]
      if ch == "\\" {
        j = skipEscape(chars, from: j)
        continue
      }
      if ch == "[" {
        j = skipCharClass(chars, from: j)
        continue
      }
      if ch == "(", j + 2 < chars.count, chars[j + 1] == "?", chars[j + 2] == "#" {
        j = skipComment(chars, from: j)
        continue
      }
      if ch == "(" {
        depth += 1
      } else if ch == ")" {
        depth -= 1
        if depth == 0 { return j }
      }
      j += 1
    }
    return nil
  }

  private static func parseFlagModifier(
    _ chars: [Character],
    from start: Int,
    current: PatternFlags
  ) -> (PatternFlags, Character, Int)? {
    var flags = current
    var j = start
    var negating = false
    var sawFlag = false
    while j < chars.count {
      let ch = chars[j]
      if ch == ")" || ch == ":" {
        guard sawFlag else { return nil }
        return (flags, ch, j + 1)
      }
      if ch == "-" {
        guard !negating else { return nil }
        negating = true
        j += 1
        continue
      }
      switch ch {
      case "i":
        flags.caseInsensitive = !negating
        sawFlag = true
      case "s":
        flags.dotMatchesNewlines = !negating
        sawFlag = true
      case "m":
        flags.anchorsMatchLineEndings = !negating
        sawFlag = true
      case "x", "u", "w", "U":
        sawFlag = true
      default:
        return nil
      }
      j += 1
    }
    return nil
  }

  private static func isNamedCaptureStart(_ chars: [Character], at start: Int) -> Bool {
    guard start + 2 < chars.count, chars[start] == "(", chars[start + 1] == "?" else {
      return false
    }
    let c2 = chars[start + 2]
    if c2 == "<" {
      guard start + 3 < chars.count else { return false }
      let c3 = chars[start + 3]
      return c3 != "=" && c3 != "!"
    }
    if c2 == "'" { return true }
    if c2 == "P", start + 3 < chars.count, chars[start + 3] == "<" { return true }
    return false
  }

  private static func remapBackreferences(
    _ pattern: String,
    origGroupCount: Int,
    mapping: [Int: Int]
  ) -> String {
    let chars = Array(pattern)
    var out = ""
    out.reserveCapacity(pattern.count)
    var i = 0
    while i < chars.count {
      let ch = chars[i]
      if ch == "[" {
        let next = skipCharClass(chars, from: i)
        out.append(contentsOf: chars[i..<next])
        i = next
        continue
      }
      if ch == "(", i + 2 < chars.count, chars[i + 1] == "?", chars[i + 2] == "#" {
        let next = skipComment(chars, from: i)
        out.append(contentsOf: chars[i..<next])
        i = next
        continue
      }
      if ch == "\\", i + 1 < chars.count {
        let nextChar = chars[i + 1]
        if nextChar == "Q" {
          let next = skipEscape(chars, from: i)
          out.append(contentsOf: chars[i..<next])
          i = next
          continue
        }
        if nextChar >= "1" && nextChar <= "9" {
          var end = i + 1
          while end < chars.count, chars[end].isASCII, chars[end].isNumber {
            end += 1
          }
          var bestLen = 0
          var bestNum = 0
          var acc = 0
          for k in (i + 1)..<end {
            guard let d = chars[k].wholeNumberValue else { break }
            acc = acc * 10 + d
            if acc <= origGroupCount {
              bestLen = k - i
              bestNum = acc
            } else {
              break
            }
          }
          if bestLen > 0, let mapped = mapping[bestNum] {
            let afterRef = i + 1 + bestLen
            if afterRef < chars.count, chars[afterRef].isASCII, chars[afterRef].isNumber {
              out.append("(?:\\")
              out.append(String(mapped))
              out.append(")")
            } else {
              out.append("\\")
              out.append(String(mapped))
            }
            i = afterRef
            continue
          }
        }
        out.append("\\")
        out.append(nextChar)
        i += 2
        continue
      }
      out.append(ch)
      i += 1
    }
    return out
  }

  /// Translates ICU `\uXXXX` 4-hex-digit escapes (used by Apple `NSRegularExpression`)
  /// into Swift `Regex` `\u{XXXX}` syntax while preserving already-escaped `\\u`.
  private static func normalizeICUPattern(_ pattern: String) -> String {
    let chars = Array(pattern)
    var out = ""
    out.reserveCapacity(pattern.count)
    var i = 0
    while i < chars.count {
      if chars[i] == "\\", i + 1 < chars.count {
        let next = chars[i + 1]
        if next == "\\" {
          out.append("\\\\")
          i += 2
          continue
        }
        if next == "u", i + 5 < chars.count, chars[i + 2] != "{" {
          let hex = chars[(i + 2)...(i + 5)]
          if hex.allSatisfy({ $0.isHexDigit }) {
            out.append("\\u{")
            out.append(contentsOf: hex)
            out.append("}")
            i += 6
            continue
          }
        }
        out.append("\\")
        out.append(next)
        i += 2
        continue
      }
      out.append(chars[i])
      i += 1
    }
    return out
  }
}
#endif

// MARK: - Date.FormatStyle & Date.formatted (missing from FoundationEssentials / Zero-Foundation)

public typealias _CrossDateFormatStyleProtocol = FormatStyle

extension Date {
  public struct FormatStyle: _CrossDateFormatStyleProtocol, Codable, Equatable, Hashable, Sendable {
    public struct DateStyle: Codable, Equatable, Hashable, Sendable {
      let rawValue: Int
      public static let omitted = DateStyle(rawValue: 0)
      public static let numeric = DateStyle(rawValue: 1)
      public static let abbreviated = DateStyle(rawValue: 2)
      public static let long = DateStyle(rawValue: 3)
      public static let complete = DateStyle(rawValue: 4)
    }

    public struct TimeStyle: Codable, Equatable, Hashable, Sendable {
      let rawValue: Int
      public static let omitted = TimeStyle(rawValue: 0)
      public static let shortened = TimeStyle(rawValue: 1)
      public static let standard = TimeStyle(rawValue: 2)
      public static let complete = TimeStyle(rawValue: 3)
    }

    public var date: DateStyle
    public var time: TimeStyle

    public init(date: DateStyle = .numeric, time: TimeStyle = .shortened) {
      self.date = date
      self.time = time
    }

    public func locale(_ locale: Locale) -> Date.FormatStyle { self }

    public func format(_ value: Date) -> String {
      let comps = Calendar.current.dateComponents(
        [.year, .month, .day, .hour, .minute, .second, .weekday],
        from: value
      )
      let year = comps.year ?? 2001
      let month = max(1, min(12, comps.month ?? 1))
      let day = max(1, min(31, comps.day ?? 1))
      let hour24 = max(0, min(23, comps.hour ?? 0))
      let minute = max(0, min(59, comps.minute ?? 0))
      let second = max(0, min(59, comps.second ?? 0))
      let weekday = max(1, min(7, comps.weekday ?? 1))

      let shortMonths = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
      ]
      let fullMonths = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
      ]
      let weekdays = [
        "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
      ]

      let datePart: String
      switch date {
      case .omitted:
        datePart = ""
      case .numeric:
        datePart = "\(month)/\(day)/\(year)"
      case .abbreviated:
        datePart = "\(shortMonths[month - 1]) \(day), \(year)"
      case .long:
        datePart = "\(fullMonths[month - 1]) \(day), \(year)"
      case .complete:
        datePart = "\(weekdays[weekday - 1]), \(fullMonths[month - 1]) \(day), \(year)"
      default:
        datePart = "\(shortMonths[month - 1]) \(day), \(year)"
      }

      let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
      let period = hour24 < 12 ? "AM" : "PM"
      let minStr = minute < 10 ? "0\(minute)" : "\(minute)"
      let secStr = second < 10 ? "0\(second)" : "\(second)"

      let timePart: String
      switch time {
      case .omitted:
        timePart = ""
      case .shortened:
        timePart = "\(hour12):\(minStr) \(period)"
      case .standard:
        timePart = "\(hour12):\(minStr):\(secStr) \(period)"
      case .complete:
        timePart = "\(hour12):\(minStr):\(secStr) \(period) UTC"
      default:
        timePart = "\(hour12):\(minStr) \(period)"
      }

      if !datePart.isEmpty && !timePart.isEmpty {
        return "\(datePart), \(timePart)"
      }
      return datePart.isEmpty ? timePart : datePart
    }
  }

  public func formatted() -> String {
    FormatStyle().format(self)
  }

  public func formatted(
    date: FormatStyle.DateStyle,
    time: FormatStyle.TimeStyle
  ) -> String {
    FormatStyle(date: date, time: time).format(self)
  }

  public func formatted<F: _CrossDateFormatStyleProtocol>(_ style: F) -> F.FormatOutput where F.FormatInput == Date {
    style.format(self)
  }
}
#endif
