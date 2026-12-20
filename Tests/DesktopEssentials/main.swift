#if CROSS_SWIFTUI_ESSENTIALS
  import CrossFoundation
  import FoundationEssentials
  import struct CrossSwiftUIRuntime.Locale
#else
  import Foundation
#endif

// The full Foundation binary and its lightweight counterpart share a test
// bundle ID and an isolated preferences directory. Compare their stdout.
let date = Date(timeIntervalSince1970: 1_707_264_000)
for language in ["en", "en-GB", "es", "fr", "ja", "ko", "zh-Hans", "zh-Hant"] {
  let formatter = DateFormatter()
  let locale: Locale = Locale(identifier: language)
  formatter.locale = locale
  formatter.dateStyle = .medium
  print(language, formatter.string(from: date))
  for pattern in ["yyyy 年 M 月 d 日", "yyyy-MM-dd HH:mm", "EEE, MMM d", "MMMM yyyy"] {
    let custom = DateFormatter()
    custom.locale = Locale(identifier: language)
    custom.dateFormat = pattern
    print(pattern, custom.string(from: date))
  }
}
let utc = DateFormatter()
utc.timeZone = TimeZone(secondsFromGMT: 0)!
utc.locale = Locale(identifier: "en_US_POSIX")
utc.dateFormat = "yyyy-MM-dd HH:mm:ss"
print("UTC", utc.string(from: date))

func suite() -> UserDefaults {
  #if CROSS_SWIFTUI_ESSENTIALS
    return UserDefaults(suiteName: "org.crossswift.defaults-probe")
  #else
    return UserDefaults(suiteName: "org.crossswift.defaults-probe")!
  #endif
}

#if CROSS_SWIFTUI_ESSENTIALS && os(Linux)
  precondition(Locale.preferredLanguages == ["fr-FR", "es"])
#endif

let bytes = Data([0, 1, 127, 255])
let domains = [UserDefaults.standard, suite()]
for (index, preferences) in domains.enumerated() {
  switch CommandLine.arguments.last {
  case "corrupt":
    preferences.set("unchanged", forKey: "test")
    precondition(!preferences.synchronize())
    continue
  case "write":
    preferences.set("中文", forKey: "language")
    preferences.set(17 + index, forKey: "count")
    preferences.set(true, forKey: "flag")
    preferences.set(["one", "two"], forKey: "array")
    preferences.set(bytes, forKey: "data")
    preferences.set(date, forKey: "date")
    preferences.set(["nested": [1, 2]], forKey: "dictionary")
    preferences.set("temporary", forKey: "obsolete")
  case "update", "verify":
    precondition(preferences.string(forKey: "language") == "中文")
    precondition(preferences.integer(forKey: "count") == 17 + index)
    precondition(preferences.bool(forKey: "flag"))
    precondition(preferences.stringArray(forKey: "array") == ["one", "two"])
    precondition(preferences.data(forKey: "data") == bytes)
    precondition(preferences.object(forKey: "date") as? Date == date)
    let dict = preferences.object(forKey: "dictionary") as? [String: [Int]]
    precondition(dict?["nested"] == [1, 2])
    if CommandLine.arguments.last == "update" {
      preferences.set(0.125, forKey: "scale")
      preferences.set(bytes, forKey: "newData")
      preferences.removeObject(forKey: "obsolete")
    } else {
      precondition(preferences.double(forKey: "scale") == 0.125)
      precondition(preferences.data(forKey: "newData") == bytes)
      precondition(preferences.object(forKey: "obsolete") == nil)
    }
  default: fatalError("Expected write, update or verify")
  }
  precondition(preferences.synchronize())
}
