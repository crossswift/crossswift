#if os(Linux) && CROSS_SWIFTUI_ESSENTIALS
  #if canImport(Glibc)
    import Glibc
  #elseif canImport(Musl)
    import Musl
  #endif
#endif

// MARK: - Linux FoundationEssentials System TimeZone Fallback for DatePicker

/// Resolves the local calendar and system timezone offset for `DatePicker`.
///
/// On Linux under `FoundationEssentials` (`CROSS_SWIFTUI_ESSENTIALS`),
/// `Calendar.current` and `TimeZone.current` fall back to GMT because ICU
/// timezone tables are intentionally omitted. This helper queries POSIX
/// `localtime_r` (`tm_gmtoff`) for each timestamp so local dates, year
/// boundaries, negative timestamps, and DST transitions match the host OS
/// without linking full `Foundation` or storing mutable global state.
///
/// On all other platforms and build modes, this is a zero-overhead pass-through
/// to `Calendar.current` and `TimeZone.current`.
enum DatePickerLocalCalendar {
  typealias OffsetResolver = @Sendable (Date) -> Int?

  /// Valid `TimeZone(secondsFromGMT:)` range in Foundation (±18 hours).
  private static let validOffsetRange = -64_800...64_800

  #if os(Linux) && CROSS_SWIFTUI_ESSENTIALS && (canImport(Glibc) || canImport(Musl))
    static let usesLinuxEssentialsSystemTimeZoneFallback = true

    // POSIX requires tzset() before localtime_r() for portable timezone
    // initialization. Swift initializes `static let` once in a thread-safe way.
    private static let initializeSystemTimeZone: Void = {
      tzset()
    }()

    static var defaultOffsetResolver: OffsetResolver? {
      { date in systemTimeZoneOffsetSeconds(for: date) }
    }

    static func systemTimeZoneOffsetSeconds(for date: Date) -> Int? {
      _ = initializeSystemTimeZone
      guard let timestamp = unixTimestamp(for: date) else {
        return nil
      }
      var rawTime = timestamp
      var localTM = tm()
      guard localtime_r(&rawTime, &localTM) != nil else {
        return nil
      }
      let offset = Int(localTM.tm_gmtoff)
      guard isValidTimeZoneOffset(offset) else {
        return nil
      }
      return offset
    }

    private static func unixTimestamp(for date: Date) -> time_t? {
      let rawSeconds = date.timeIntervalSince1970
      guard rawSeconds.isFinite else { return nil }
      // Floor toward -infinity so negative fractional timestamps (e.g. -0.5)
      // resolve to the preceding second (-1) rather than truncating to 0.
      let floored = rawSeconds.rounded(.down)
      return time_t(exactly: floored)
    }
  #else
    static let usesLinuxEssentialsSystemTimeZoneFallback = false

    static var defaultOffsetResolver: OffsetResolver? { nil }

    static func systemTimeZoneOffsetSeconds(for date: Date) -> Int? { nil }
  #endif

  static func isValidTimeZoneOffset(_ seconds: Int) -> Bool {
    validOffsetRange.contains(seconds)
  }

  static func makeFixedOffsetTimeZone(secondsFromGMT offset: Int) -> TimeZone? {
    guard isValidTimeZoneOffset(offset) else { return nil }
    // Keeps compatibility with both failable Foundation/FoundationEssentials
    // `TimeZone?(secondsFromGMT:)` and non-failable `FoundationZero`.
    let timeZone: TimeZone? = TimeZone(secondsFromGMT: offset)
    return timeZone
  }

  static func isFallbackGMT(_ timeZone: TimeZone, at date: Date) -> Bool {
    guard timeZone.secondsFromGMT(for: date) == 0 else { return false }
    switch timeZone.identifier.uppercased() {
    case "", "GMT", "UTC", "GMT0", "GMT+0", "GMT-0",
         "GMT+0000", "GMT-0000", "GMT+00:00", "GMT-00:00",
         "ETC/GMT", "ETC/GMT0", "ETC/GMT+0", "ETC/GMT-0", "ETC/UTC", "Z":
      return true
    default:
      return false
    }
  }

  static func defaultTimeZone(
    for date: Date = Date(),
    baseTimeZone: TimeZone = .current,
    offsetResolver: OffsetResolver? = defaultOffsetResolver
  ) -> TimeZone {
    guard let offsetResolver,
          isFallbackGMT(baseTimeZone, at: date),
          let offset = offsetResolver(date),
          let resolved = makeFixedOffsetTimeZone(secondsFromGMT: offset)
    else {
      return baseTimeZone
    }
    return resolved
  }

  static func defaultCalendar(
    for date: Date = Date(),
    baseCalendar: Calendar = .current,
    offsetResolver: OffsetResolver? = defaultOffsetResolver
  ) -> Calendar {
    guard let offsetResolver,
          isFallbackGMT(baseCalendar.timeZone, at: date),
          let offset = offsetResolver(date),
          let resolved = makeFixedOffsetTimeZone(secondsFromGMT: offset)
    else {
      return baseCalendar
    }
    var calendar = baseCalendar
    calendar.timeZone = resolved
    return calendar
  }
}

// MARK: - Environment Integration

private enum ExplicitCalendarKey: EnvironmentKey {
  static let defaultValue: Calendar? = nil
}

private enum ExplicitTimeZoneKey: EnvironmentKey {
  static let defaultValue: TimeZone? = nil
}

/// Internal test seam that lets unit tests inject a deterministic base calendar
/// and system-offset resolver without mutating process-global state.
struct _DatePickerSystemFallbackOverride: Equatable, Sendable {
  let baseCalendar: Calendar
  let offsetResolver: DatePickerLocalCalendar.OffsetResolver
  private let token = _EnvActionToken()

  init(
    baseCalendar: Calendar,
    offsetResolver: @escaping DatePickerLocalCalendar.OffsetResolver
  ) {
    self.baseCalendar = baseCalendar
    self.offsetResolver = offsetResolver
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.token == rhs.token
  }
}

private enum _DatePickerSystemFallbackOverrideKey: EnvironmentKey {
  static let defaultValue: _DatePickerSystemFallbackOverride? = nil
}

extension EnvironmentValues {
  public var calendar: Calendar {
    get { self[ExplicitCalendarKey.self] ?? DatePickerLocalCalendar.defaultCalendar() }
    set { self[ExplicitCalendarKey.self] = newValue }
  }

  public var timeZone: TimeZone {
    get { self[ExplicitTimeZoneKey.self] ?? DatePickerLocalCalendar.defaultTimeZone() }
    set { self[ExplicitTimeZoneKey.self] = newValue }
  }

  var explicitCalendar: Calendar? {
    self[ExplicitCalendarKey.self]
  }

  var explicitTimeZone: TimeZone? {
    self[ExplicitTimeZoneKey.self]
  }

  var _datePickerSystemFallbackOverride: _DatePickerSystemFallbackOverride? {
    get { self[_DatePickerSystemFallbackOverrideKey.self] }
    set { self[_DatePickerSystemFallbackOverrideKey.self] = newValue }
  }
}

// MARK: - DatePicker Calendar Context

/// Immutable, `Sendable` calendar resolver captured by `DatePicker` so compact
/// display, expanded calendar popover, day selection, and relative shifts all
/// interpret dates consistently.
struct DatePickerCalendarContext: Sendable {
  let baseCalendar: Calendar
  let explicitTimeZone: TimeZone?
  let hasExplicitCalendar: Bool
  let offsetResolver: DatePickerLocalCalendar.OffsetResolver?

  init(environment: EnvironmentValues) {
    let fallbackOverride = environment._datePickerSystemFallbackOverride
    if let envCalendar = environment.explicitCalendar {
      self.baseCalendar = envCalendar
      self.hasExplicitCalendar = true
    } else if let fallbackOverride {
      self.baseCalendar = fallbackOverride.baseCalendar
      self.hasExplicitCalendar = false
    } else {
      self.baseCalendar = .current
      self.hasExplicitCalendar = false
    }
    self.explicitTimeZone = environment.explicitTimeZone
    self.offsetResolver = fallbackOverride?.offsetResolver ?? DatePickerLocalCalendar.defaultOffsetResolver
  }

  init(
    baseCalendar: Calendar = .current,
    explicitTimeZone: TimeZone? = nil,
    hasExplicitCalendar: Bool = false,
    offsetResolver: DatePickerLocalCalendar.OffsetResolver? = DatePickerLocalCalendar.defaultOffsetResolver
  ) {
    self.baseCalendar = baseCalendar
    self.explicitTimeZone = explicitTimeZone
    self.hasExplicitCalendar = hasExplicitCalendar
    self.offsetResolver = offsetResolver
  }

  private func shouldUseOffsetFallback(at date: Date) -> Bool {
    guard offsetResolver != nil else { return false }
    if explicitTimeZone != nil || hasExplicitCalendar {
      return false
    }
    return DatePickerLocalCalendar.isFallbackGMT(baseCalendar.timeZone, at: date)
  }

  func calendar(for date: Date) -> Calendar {
    if let explicitTimeZone {
      var calendar = baseCalendar
      calendar.timeZone = explicitTimeZone
      return calendar
    }
    if hasExplicitCalendar {
      return baseCalendar
    }
    guard shouldUseOffsetFallback(at: date),
          let offset = offsetResolver?(date),
          let resolved = DatePickerLocalCalendar.makeFixedOffsetTimeZone(secondsFromGMT: offset)
    else {
      return baseCalendar
    }
    var calendar = baseCalendar
    calendar.timeZone = resolved
    return calendar
  }

  func dateComponents(_ components: Set<Calendar.Component>, from date: Date) -> DateComponents {
    calendar(for: date).dateComponents(components, from: date)
  }

  func daysInMonth(for date: Date) -> Int {
    calendar(for: date).range(of: .day, in: .month, for: date)?.count ?? 30
  }

  func date(from components: DateComponents, referenceDate: Date) -> Date? {
    let initialCalendar = calendar(for: referenceDate)
    guard let initialDate = initialCalendar.date(from: components) else {
      return nil
    }
    let initialOffset = initialCalendar.timeZone.secondsFromGMT(for: initialDate)
    return adjustAcrossDSTIfNeeded(
      candidate: initialDate,
      initialOffset: initialOffset,
      referenceDate: referenceDate
    )
  }

  func date(byAdding component: Calendar.Component, value: Int, to date: Date) -> Date? {
    let initialCalendar = calendar(for: date)
    guard let shifted = initialCalendar.date(byAdding: component, value: value, to: date) else {
      return nil
    }
    guard Self.preservesLocalWallClock(for: component) else {
      return shifted
    }
    let initialOffset = initialCalendar.timeZone.secondsFromGMT(for: date)
    return adjustAcrossDSTIfNeeded(
      candidate: shifted,
      initialOffset: initialOffset,
      referenceDate: date
    )
  }

  private func adjustAcrossDSTIfNeeded(
    candidate: Date,
    initialOffset: Int,
    referenceDate: Date
  ) -> Date {
    guard shouldUseOffsetFallback(at: referenceDate),
          let resolveOffset = offsetResolver,
          let targetOffset = resolveOffset(candidate),
          DatePickerLocalCalendar.isValidTimeZoneOffset(targetOffset),
          targetOffset != initialOffset
    else {
      return candidate
    }
    let adjusted = candidate.addingTimeInterval(TimeInterval(initialOffset - targetOffset))
    // Accept the offset-adjusted instant only when it lands inside the target
    // offset; nonexistent spring-forward wall times stay on the forward instant.
    if let verifiedOffset = resolveOffset(adjusted), verifiedOffset == targetOffset {
      return adjusted
    }
    return candidate
  }

  private static func preservesLocalWallClock(for component: Calendar.Component) -> Bool {
    switch component {
    case .year, .month, .day, .weekOfYear, .weekOfMonth:
      return true
    default:
      return false
    }
  }
}
