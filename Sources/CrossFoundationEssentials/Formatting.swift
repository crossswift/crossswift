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
}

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
  public enum Style { case none, medium }
  public var dateStyle: Style = .none
  public var dateFormat = "yyyy-MM-dd"

  public init() {}

  public func string(from date: Date) -> String {
    if let formatted = SystemDateFormat.shared?.string(
      from: date, locale: explicitLocale, timeZone: explicitZone,
      pattern: dateStyle == .medium ? nil : dateFormat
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
    var result = ""
    var format = dateFormat
    if dateStyle == .medium {
      let language = locale.identifier.prefix(2)
      switch language {
      case "zh", "ja": format = "yyyy年M月d日"
      case "ko": format = "yyyy. M. d."
      case "en": format = "MMM d, yyyy"
      default: format = "dd/MM/yyyy"
      }
    }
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
}

public func NSLog(_ format: String, _ argument: String) {
  let line = format.replacingOccurrences(of: "%@", with: argument)
  FileHandle.standardError.write(Data((line + "\n").utf8))
}
