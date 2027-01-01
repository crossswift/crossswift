#if CROSS_SWIFTUI_ESSENTIALS || (!os(WASI) && !CROSS_SWIFTUI_HARMONY)
import struct CrossSwiftUIRuntime.Locale
import CrossSwiftUIRuntime
import FoundationEssentials

extension Error {
  public var localizedDescription: String {
    (self as? any LocalizedError)?.errorDescription ?? String(describing: self)
  }
}

extension BinaryInteger {
  public func formatted() -> String { String(describing: self) }
}

extension BinaryFloatingPoint {
  public func formatted() -> String {
    let text = String(describing: self)
    return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
  }

  public func formatted(_ style: FloatingPointFormatStyle<Self>) -> String {
    style.format(self)
  }

  public func formatted(_ style: FloatingPointFormatStyle<Self>.Currency) -> String {
    style.format(self)
  }
}

// MARK: - FloatingPointFormatStyle

public enum NumberFormatStyleConfiguration {
  public enum Precision: Equatable, Hashable, Sendable {
    case significantDigits(ClosedRange<Int>)
    case fractionLength(ClosedRange<Int>)

    public static func significantDigits(_ digits: Int) -> Precision {
      .significantDigits(digits...digits)
    }

    public static func fractionLength(_ digits: Int) -> Precision {
      .fractionLength(digits...digits)
    }
  }

  public enum Grouping: Equatable, Hashable, Sendable {
    case automatic
    case never
  }
}

public struct FloatingPointFormatStyle<Value: BinaryFloatingPoint>: Equatable, Hashable, Sendable {
  public typealias Precision = NumberFormatStyleConfiguration.Precision
  public typealias Grouping = NumberFormatStyleConfiguration.Grouping

  public var precisionValue: Precision?
  public var groupingValue: Grouping = .automatic

  public init() {}

  public static var number: FloatingPointFormatStyle<Value> {
    FloatingPointFormatStyle<Value>()
  }

  public func precision(_ precision: Precision) -> Self {
    var copy = self
    copy.precisionValue = precision
    return copy
  }

  public func grouping(_ grouping: Grouping) -> Self {
    var copy = self
    copy.groupingValue = grouping
    return copy
  }

  public func format(_ value: Value) -> String {
    let doubleValue = Double(value)
    guard doubleValue.isFinite else { return String(doubleValue) }
    let useGrouping = groupingValue != .never
    switch precisionValue {
    case .significantDigits(let range):
      return _formatSignificantDigits(doubleValue, minDigits: range.lowerBound, maxDigits: range.upperBound, grouping: useGrouping)
    case .fractionLength(let range):
      return _formatFractionLength(doubleValue, minFrac: range.lowerBound, maxFrac: range.upperBound, grouping: useGrouping)
    case nil:
      return _formatFractionLength(doubleValue, minFrac: 0, maxFrac: 6, grouping: useGrouping)
    }
  }

  public struct Currency: Equatable, Hashable, Sendable {
    public enum Presentation: Equatable, Hashable, Sendable {
      case narrow
      case standard
      case isoCode
      case fullName
    }

    public var currencyCode: String
    public var presentationValue: Presentation = .standard
    public var precisionValue: Precision?
    public var groupingValue: Grouping = .automatic

    public init(code: String) {
      self.currencyCode = code
    }

    public static func currency(code: String) -> Self {
      Self(code: code)
    }

    public func presentation(_ presentation: Presentation) -> Self {
      var copy = self
      copy.presentationValue = presentation
      return copy
    }

    public func precision(_ precision: Precision) -> Self {
      var copy = self
      copy.precisionValue = precision
      return copy
    }

    public func grouping(_ grouping: Grouping) -> Self {
      var copy = self
      copy.groupingValue = grouping
      return copy
    }

    public func format(_ value: Value) -> String {
      let doubleValue = Double(value)
      guard doubleValue.isFinite else { return "\(currencyCode) \(doubleValue)" }
      let zeroDecimal: Set<String> = ["BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG", "RWF", "UGX", "VND", "VUV", "XAF", "XOF", "XPF"]
      let defaultDecimals = zeroDecimal.contains(currencyCode.uppercased()) ? 0 : 2
      let negative = doubleValue < 0
      let magnitude = abs(doubleValue)
      let useGrouping = groupingValue != .never
      let numberText: String
      switch precisionValue {
      case .significantDigits(let range):
        numberText = _formatSignificantDigits(magnitude, minDigits: range.lowerBound, maxDigits: range.upperBound, grouping: useGrouping)
      case .fractionLength(let range):
        numberText = _formatFractionLength(magnitude, minFrac: range.lowerBound, maxFrac: range.upperBound, grouping: useGrouping)
      case nil:
        numberText = _formatFractionLength(magnitude, minFrac: defaultDecimals, maxFrac: defaultDecimals, grouping: useGrouping)
      }
      let sign = negative ? "-" : ""
      let code = currencyCode.uppercased()
      switch presentationValue {
      case .isoCode, .fullName:
        return "\(sign)\(code) \(numberText)"
      case .narrow, .standard:
        let symbols: [String: String] = [
          "USD": "$", "EUR": "€", "GBP": "£", "JPY": "¥", "CNY": "¥",
          "KRW": "₩", "HKD": "HK$", "TWD": "NT$", "CAD": "CA$", "AUD": "A$",
          "INR": "₹", "RUB": "₽", "TRY": "₺", "THB": "฿", "VND": "₫",
        ]
        if let symbol = symbols[code] {
          return "\(sign)\(symbol)\(numberText)"
        }
        return "\(sign)\(code) \(numberText)"
      }
    }
  }
}

private func _insertGrouping(_ intDigits: String) -> String {
  guard intDigits.count > 3 else { return intDigits }
  var out = ""
  out.reserveCapacity(intDigits.count + intDigits.count / 3)
  let chars = Array(intDigits)
  for (idx, ch) in chars.enumerated() {
    if idx > 0 && (chars.count - idx) % 3 == 0 {
      out.append(",")
    }
    out.append(ch)
  }
  return out
}

private func _decimalDigits(of absValue: Double, fractionDigits: Int) -> (intPart: String, fracPart: String) {
  let clamped = max(0, min(12, fractionDigits))
  if clamped == 0 {
    let rounded = absValue.rounded()
    if rounded <= Double(UInt64.max / 2) {
      return (String(UInt64(rounded)), "")
    }
    return (String(format: "%.0f", rounded), "")
  }
  var factor: UInt64 = 1
  for _ in 0..<clamped { factor *= 10 }
  let scaled = (absValue * Double(factor)).rounded()
  if scaled <= Double(UInt64.max / 2) {
    let total = UInt64(scaled)
    let whole = total / factor
    let frac = total % factor
    var fracStr = String(frac)
    if fracStr.count < clamped {
      fracStr = String(repeating: "0", count: clamped - fracStr.count) + fracStr
    }
    return (String(whole), fracStr)
  }
  let formatted = String(format: "%.\(clamped)f", absValue)
  let parts = formatted.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
  let intPart = String(parts[0])
  let fracPart = parts.count > 1 ? String(parts[1]) : String(repeating: "0", count: clamped)
  return (intPart, fracPart)
}

private func _formatFractionLength(_ value: Double, minFrac: Int, maxFrac: Int, grouping: Bool) -> String {
  let negative = value < 0
  let absValue = abs(value)
  let clampedMin = max(0, minFrac)
  let clampedMax = max(clampedMin, maxFrac)
  var (intPart, fracPart) = _decimalDigits(of: absValue, fractionDigits: clampedMax)
  while fracPart.count > clampedMin && fracPart.hasSuffix("0") {
    fracPart.removeLast()
  }
  let grouped = grouping ? _insertGrouping(intPart) : intPart
  let sign = (negative && (intPart != "0" || fracPart.contains(where: { $0 != "0" }))) ? "-" : ""
  return fracPart.isEmpty ? "\(sign)\(grouped)" : "\(sign)\(grouped).\(fracPart)"
}

private func _formatSignificantDigits(_ value: Double, minDigits: Int, maxDigits: Int, grouping: Bool) -> String {
  let minSig = max(1, minDigits)
  let maxSig = max(minSig, maxDigits)
  if value == 0 {
    if minSig <= 1 { return "0" }
    return "0." + String(repeating: "0", count: minSig - 1)
  }
  let negative = value < 0
  let absValue = abs(value)
  let exponent = Int(floor(log10(absValue)))
  let fracForMax = max(0, maxSig - 1 - exponent)
  let scale = pow(10.0, Double(maxSig - 1 - exponent))
  let rounded = (absValue * scale).rounded() / scale
  let finalExponent = rounded > 0 ? Int(floor(log10(rounded))) : 0
  let maxFrac = max(0, maxSig - 1 - finalExponent)
  let minFrac = max(0, minSig - 1 - finalExponent)
  var (intPart, fracPart) = _decimalDigits(of: rounded, fractionDigits: max(maxFrac, fracForMax > 0 ? maxFrac : 0))
  while fracPart.count > minFrac && fracPart.hasSuffix("0") {
    fracPart.removeLast()
  }
  let grouped = grouping ? _insertGrouping(intPart) : intPart
  let sign = negative ? "-" : ""
  return fracPart.isEmpty ? "\(sign)\(grouped)" : "\(sign)\(grouped).\(fracPart)"
}

// MARK: - Date.FormatStyle & Date.formatted

// Under `CROSS_SWIFTUI_ESSENTIALS`, `CrossSwiftUIRuntime/FoundationCompat.swift`
// already provides `Date.FormatStyle` and `Date.formatted(...)` (and is
// re-exported by `CrossFoundationEssentials/Exports.swift`).
#if !os(WASI) && !CROSS_SWIFTUI_ESSENTIALS
extension Date {
  public struct FormatStyle: Equatable, Hashable, Sendable {
    public enum DateStyle: Equatable, Hashable, Sendable {
      case omitted
      case numeric
      case abbreviated
      case long
      case complete
    }

    public enum TimeStyle: Equatable, Hashable, Sendable {
      case omitted
      case shortened
      case standard
      case complete
    }

    public var date: DateStyle
    public var time: TimeStyle

    public init(date: DateStyle = .numeric, time: TimeStyle = .shortened) {
      self.date = date
      self.time = time
    }
  }

  public func formatted() -> String {
    formatted(date: .numeric, time: .shortened)
  }

  public func formatted(
    date: Date.FormatStyle.DateStyle,
    time: Date.FormatStyle.TimeStyle
  ) -> String {
    let formatter = DateFormatter()
    switch date {
    case .omitted: formatter.dateStyle = .none
    case .numeric: formatter.dateStyle = .short
    case .abbreviated: formatter.dateStyle = .medium
    case .long: formatter.dateStyle = .long
    case .complete: formatter.dateStyle = .full
    }
    switch time {
    case .omitted: formatter.timeStyle = .none
    case .shortened: formatter.timeStyle = .short
    case .standard: formatter.timeStyle = .medium
    case .complete: formatter.timeStyle = .full
    }
    return formatter.string(from: self)
  }
}
#endif

// MARK: - DateFormatter

/// Leave the default locale and time zone to the OS. FoundationEssentials
/// alone can report en_001 and GMT regardless of the user's settings.
public final class DateFormatter {
  private var explicitLocale: Locale?
  private var explicitZone: TimeZone?
  public var locale: Locale {
    get { explicitLocale ?? .current }
    set { explicitLocale = newValue }
  }
  public var timeZone: TimeZone {
    get { explicitZone ?? .current }
    set { explicitZone = newValue }
  }
  public enum Style: UInt, Sendable {
    case none = 0
    case short = 1
    case medium = 2
    case long = 3
    case full = 4

    var icuStyle: Int32 {
      switch self {
      case .none: return -1
      case .full: return 0
      case .long: return 1
      case .medium: return 2
      case .short: return 3
      }
    }
  }
  public var dateStyle: Style = .none
  public var timeStyle: Style = .none
  public var dateFormat = "yyyy-MM-dd"
  public var isLenient = false
  public var defaultDate: Date? = nil

  public init() {}

  public func string(from date: Date) -> String {
    let useStyles = dateStyle != .none || timeStyle != .none
    if let formatted = SystemDateFormat.shared?.string(
      from: date,
      locale: explicitLocale,
      timeZone: explicitZone,
      dateStyle: dateStyle.icuStyle,
      timeStyle: timeStyle.icuStyle,
      pattern: useStyles ? nil : dateFormat
    ) { return formatted }
    // Minimal Gregorian fallback for installations without a system ICU.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.year, .month, .day, .weekday, .hour, .minute, .second], from: date)
    guard let year = parts.year, let month = parts.month, let day = parts.day,
      let weekday = parts.weekday, (1...12).contains(month), (1...7).contains(weekday)
    else { return "" }
    let months = ["January", "February", "March", "April", "May", "June",
                  "July", "August", "September", "October", "November", "December"]
    let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    func padded(_ value: Int, width: Int) -> String {
      let digits = String(value)
      return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
    var format = dateFormat
    if useStyles {
      let language = locale.identifier.prefix(2)
      let datePart: String
      switch dateStyle {
      case .none: datePart = ""
      case .short:
        datePart = (language == "zh" || language == "ja") ? "yyyy/M/d" : "M/d/yy"
      case .medium, .long, .full:
        switch language {
        case "zh", "ja": datePart = "yyyy年M月d日"
        case "ko": datePart = "yyyy. M. d."
        case "en": datePart = "MMM d, yyyy"
        default: datePart = "dd/MM/yyyy"
        }
      }
      let timePart: String
      switch timeStyle {
      case .none: timePart = ""
      case .short: timePart = "HH:mm"
      case .medium, .long, .full: timePart = "HH:mm:ss"
      }
      if !datePart.isEmpty && !timePart.isEmpty {
        format = "\(datePart) \(timePart)"
      } else if !datePart.isEmpty {
        format = datePart
      } else {
        format = timePart
      }
    }
    var result = ""
    var pattern = format[...]
    var quoted = false
    while let token = pattern.popFirst() {
      if token == "'" {
        if pattern.first == "'" { result.append(token); pattern.removeFirst() }
        else { quoted.toggle() }
        continue
      }
      if quoted { result.append(token); continue }
      let count = 1 + pattern.prefix(while: { $0 == token }).count
      pattern = pattern.dropFirst(count - 1)
      switch token {
      case "y": result += padded(count == 2 ? year % 100 : year, width: count)
      case "M" where count >= 4: result += months[month - 1]
      case "M" where count == 3: result += months[month - 1].prefix(3)
      case "M": result += padded(month, width: count)
      case "d": result += padded(day, width: count)
      case "E" where count >= 4: result += days[weekday - 1]
      case "E": result += days[weekday - 1].prefix(3)
      case "H": result += padded(parts.hour ?? 0, width: count)
      case "m": result += padded(parts.minute ?? 0, width: count)
      case "s": result += padded(parts.second ?? 0, width: count)
      default: result += String(repeating: token, count: count)
      }
    }
    return result
  }

  public func date(from string: String) -> Date? {
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let useStyles = dateStyle != .none || timeStyle != .none
    if !useStyles, let parsed = SystemDateFormat.shared?.parse(
      trimmed,
      locale: explicitLocale,
      timeZone: explicitZone,
      pattern: dateFormat,
      isLenient: isLenient
    ) {
      return parsed
    }
    return Self.parseFallback(
      trimmed,
      format: dateFormat,
      timeZone: timeZone,
      defaultDate: defaultDate
    )
  }

  private static let tzAbbreviationOffsets: [String: Int] = [
    "UTC": 0, "GMT": 0, "Z": 0,
    "BST": 3600, "WET": 0, "WEST": 3600, "CET": 3600, "CEST": 7200, "EET": 7200, "EEST": 10800,
    "EST": -5 * 3600, "EDT": -4 * 3600, "CST": -6 * 3600, "CDT": -5 * 3600,
    "MST": -7 * 3600, "MDT": -6 * 3600, "PST": -8 * 3600, "PDT": -7 * 3600,
    "AKST": -9 * 3600, "AKDT": -8 * 3600, "HST": -10 * 3600,
    "IST": 5 * 3600 + 1800, "SGT": 8 * 3600, "HKT": 8 * 3600, "PHT": 8 * 3600,
    "JST": 9 * 3600, "KST": 9 * 3600, "AEST": 10 * 3600, "AEDT": 11 * 3600, "NZST": 12 * 3600,
  ]

  private static func parseFallback(
    _ input: String,
    format: String,
    timeZone: TimeZone,
    defaultDate: Date?
  ) -> Date? {
    let months = ["january", "february", "march", "april", "may", "june",
                  "july", "august", "september", "october", "november", "december"]
    var cursor = input.startIndex
    var pattern = format[...]
    var quoted = false

    var baseCal = Calendar(identifier: .gregorian)
    baseCal.timeZone = timeZone
    let defaults = defaultDate.map {
      baseCal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: $0)
    }

    var year: Int? = defaults?.year
    var month: Int? = defaults?.month
    var day: Int? = defaults?.day
    var hour: Int? = defaults?.hour
    var minute: Int? = defaults?.minute
    var second: Int? = defaults?.second
    var is12Hour = false
    var isPM: Bool? = nil
    var parsedZone: TimeZone? = nil

    func readDigits(minLen: Int, maxLen: Int) -> Int? {
      var end = cursor
      var count = 0
      while end < input.endIndex && count < maxLen && input[end].isASCII && input[end].isNumber {
        end = input.index(after: end)
        count += 1
      }
      guard count >= minLen, let v = Int(input[cursor..<end]) else { return nil }
      cursor = end
      return v
    }

    func matchLiteral(_ ch: Character) -> Bool {
      guard cursor < input.endIndex && input[cursor] == ch else { return false }
      cursor = input.index(after: cursor)
      return true
    }

    while let token = pattern.popFirst() {
      if token == "'" {
        if pattern.first == "'" {
          pattern.removeFirst()
          guard matchLiteral("'") else { return nil }
        } else {
          quoted.toggle()
        }
        continue
      }
      if quoted {
        guard matchLiteral(token) else { return nil }
        continue
      }
      let count = 1 + pattern.prefix(while: { $0 == token }).count
      pattern = pattern.dropFirst(count - 1)
      switch token {
      case "y":
        if count == 2 {
          guard let y = readDigits(minLen: 2, maxLen: 2) else { return nil }
          year = y >= 70 ? 1900 + y : 2000 + y
        } else {
          guard let y = readDigits(minLen: count, maxLen: max(4, count)) else { return nil }
          year = y
        }
      case "M":
        if count >= 3 {
          var end = cursor
          while end < input.endIndex && input[end].isLetter { end = input.index(after: end) }
          let word = input[cursor..<end].lowercased()
          if let idx = months.firstIndex(where: { count >= 4 ? $0 == word : $0.hasPrefix(word) && word.count >= 3 }) {
            month = idx + 1
            cursor = end
          } else {
            return nil
          }
        } else {
          let maxL = count == 1 ? 2 : count
          guard let m = readDigits(minLen: count, maxLen: maxL), (1...12).contains(m) else { return nil }
          month = m
        }
      case "d":
        let maxL = count == 1 ? 2 : count
        guard let d = readDigits(minLen: count, maxLen: maxL), (1...31).contains(d) else { return nil }
        day = d
      case "H":
        let maxL = count == 1 ? 2 : count
        guard let h = readDigits(minLen: count, maxLen: maxL), (0...23).contains(h) else { return nil }
        hour = h
        is12Hour = false
      case "h":
        let maxL = count == 1 ? 2 : count
        guard let h = readDigits(minLen: count, maxLen: maxL), (1...12).contains(h) else { return nil }
        hour = h
        is12Hour = true
      case "m":
        let maxL = count == 1 ? 2 : count
        guard let m = readDigits(minLen: count, maxLen: maxL), (0...59).contains(m) else { return nil }
        minute = m
      case "s":
        let maxL = count == 1 ? 2 : count
        guard let s = readDigits(minLen: count, maxLen: maxL), (0...60).contains(s) else { return nil }
        second = s
      case "a":
        let rem = input[cursor...].lowercased()
        if rem.hasPrefix("am") {
          isPM = false
          cursor = input.index(cursor, offsetBy: 2)
        } else if rem.hasPrefix("pm") {
          isPM = true
          cursor = input.index(cursor, offsetBy: 2)
        } else {
          return nil
        }
      case "X", "Z", "z":
        guard cursor < input.endIndex else { return nil }
        if input[cursor] == "Z" || input[cursor] == "z" {
          parsedZone = TimeZone(secondsFromGMT: 0)
          cursor = input.index(after: cursor)
        } else if input[cursor] == "+" || input[cursor] == "-" {
          let sign = input[cursor] == "-" ? -1 : 1
          cursor = input.index(after: cursor)
          guard let tzH = readDigits(minLen: 2, maxLen: 2) else { return nil }
          var tzM = 0
          if cursor < input.endIndex && input[cursor] == ":" {
            cursor = input.index(after: cursor)
            guard let m = readDigits(minLen: 2, maxLen: 2) else { return nil }
            tzM = m
          } else if cursor < input.endIndex && input[cursor].isASCII && input[cursor].isNumber {
            guard let m = readDigits(minLen: 2, maxLen: 2) else { return nil }
            tzM = m
          }
          parsedZone = TimeZone(secondsFromGMT: sign * (tzH * 3600 + tzM * 60))
        } else {
          var end = cursor
          while end < input.endIndex && (input[end].isLetter || input[end] == "/" || input[end] == "_") {
            end = input.index(after: end)
          }
          let abbr = String(input[cursor..<end])
          guard !abbr.isEmpty else { return nil }
          if let tz = TimeZone(identifier: abbr) {
            parsedZone = tz
          } else if let offset = tzAbbreviationOffsets[abbr.uppercased()] {
            parsedZone = TimeZone(secondsFromGMT: offset)
          } else {
            return nil
          }
          cursor = end
        }
      default:
        for _ in 0..<count {
          guard matchLiteral(token) else { return nil }
        }
      }
    }

    guard cursor == input.endIndex else { return nil }
    var resolvedHour = hour ?? 0
    if is12Hour, let isPM {
      if isPM {
        resolvedHour = resolvedHour == 12 ? 12 : resolvedHour + 12
      } else {
        resolvedHour = resolvedHour == 12 ? 0 : resolvedHour
      }
    }
    var calendar = Calendar(identifier: .gregorian)
    let resolvedZone = parsedZone ?? timeZone
    calendar.timeZone = resolvedZone
    let components = DateComponents(
      calendar: calendar,
      timeZone: resolvedZone,
      year: year ?? 2000,
      month: month ?? 1,
      day: day ?? 1,
      hour: resolvedHour,
      minute: minute ?? 0,
      second: second ?? 0
    )
    guard let result = calendar.date(from: components) else { return nil }
    let check = calendar.dateComponents([.year, .month, .day], from: result)
    if let y = year, check.year != y { return nil }
    if let m = month, check.month != m { return nil }
    if let d = day, check.day != d { return nil }
    return result
  }
}

public func NSLog(_ format: String, _ argument: String) {
  let line = format.replacingOccurrences(of: "%@", with: argument)
  FileHandle.standardError.write(Data((line + "\n").utf8))
}
#endif
