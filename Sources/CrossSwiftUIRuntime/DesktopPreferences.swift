#if CROSS_SWIFTUI_ESSENTIALS && !CROSS_SWIFTUI_ZERO_FOUNDATION && !os(WASI)
import FoundationEssentials
#if canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Shared by Info.plist and preference domains. Keep Data and Date typed when
/// another process using swift-corelibs-foundation reads the same file.
struct PlistValue: Codable {
  let value: Any
  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let string = try? container.decode(String.self) { value = string }
    else if let flag = try? container.decode(Bool.self) { value = flag }
    else if let number = try? container.decode(Int.self) { value = number }
    else if let number = try? container.decode(UInt64.self) { value = number }
    else if let real = try? container.decode(Double.self) { value = real }
    else if let date = try? container.decode(Date.self) { value = date }
    else if let data = try? container.decode(Data.self) { value = data }
    else if let array = try? container.decode([PlistValue].self) { value = array.map(\.value) }
    else { value = try container.decode([String: PlistValue].self).mapValues(\.value) }
  }
  init(_ value: Any) { self.value = value }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch value {
    case let v as String: try container.encode(v)
    case let v as Bool: try container.encode(v)
    case let v as Int: try container.encode(v)
    case let v as Int64: try container.encode(v)
    case let v as UInt64: try container.encode(v)
    case let v as Float: try container.encode(v)
    case let v as Double: try container.encode(v)
    case let v as Date: try container.encode(v)
    case let v as Data: try container.encode(v)
    case let v as [Any]: try container.encode(v.map(PlistValue.init))
    case let v as [String: Any]: try container.encode(v.mapValues(PlistValue.init))
    default:
      throw EncodingError.invalidValue(value, .init(
        codingPath: encoder.codingPath, debugDescription: "Unsupported preferences value"))
    }
  }
}

#if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
/// Match the current-user, any-host domain used by swift-corelibs CFPreferences.
///
/// Fallback only: hosts that link `NativeAPI` install a `UserDefaultsStore` backed by
/// `NativeAPI.Preferences` (see `CrossAppKit.NativeAPIUserDefaultsStore`), and this file
/// store is used solely when no provider is available.
struct DesktopPreferences {
  private static let lock = NSLock()
  private let file: URL
  private let previousJSON: URL
  private var changed = Set<String>()

  init?(suite: String?) {
    let process = ProcessInfo.processInfo
    let app = process.processName.isEmpty ? "CrossSwiftApp" : process.processName
    let suite = suite?.isEmpty == false ? suite : nil
    let domain = suite ?? Bundle.main.bundleIdentifier ?? app
    guard !domain.isEmpty, !domain.contains("/"), !domain.contains("\\"),
      !domain.contains("\0"), !domain.contains(":") else { return nil }
    let env = process.environment
    #if os(Windows)
      guard let local = env["LOCALAPPDATA"], !local.isEmpty else { return nil }
      let base = URL(fileURLWithPath: local, isDirectory: true)
      let previous = base.appendingPathComponent("CrossSwift", isDirectory: true)
    #else
      let home = FileManager.default.homeDirectoryForCurrentUser
      let base = env["XDG_CONFIG_HOME"].flatMap {
        $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil
      } ?? home.appendingPathComponent(".config", isDirectory: true)
      let previous = home.appendingPathComponent(".local/share/CrossSwift", isDirectory: true)
    #endif
    file = base.appendingPathComponent(domain + ".plist")
    previousJSON = previous.appendingPathComponent((suite ?? app) + ".defaults.json")
  }

  private func read() throws -> [String: Any] {
    if FileManager.default.fileExists(atPath: file.path) {
      let data = try Data(contentsOf: file)
      return try PropertyListDecoder().decode([String: PlistValue].self, from: data).mapValues(\.value)
    }
    // Import an older lightweight build only if no Foundation domain exists.
    if FileManager.default.fileExists(atPath: previousJSON.path) {
      return try JSONSerialization.jsonObject(with: Data(contentsOf: previousJSON)) as? [String: Any] ?? [:]
    }
    return [:]
  }

  private func write(_ data: Data) throws {
    let directory = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    #if os(Linux)
      // CFPreferences creates user domains with mode 0600. Data.write(.atomic)
      // can otherwise create a new preferences file with the process umask.
      var template = Array((file.path + ".XXXXXX").utf8CString)
      let fd = mkstemp(&template)
      guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
      let temporary = String(decoding: template.dropLast().map { UInt8(bitPattern: $0) }, as: UTF8.self)
      defer { unlink(temporary) }
      guard let stream = fdopen(fd, "wb") else {
        close(fd)
        throw CocoaError(.fileWriteUnknown)
      }
      let written = data.withUnsafeBytes { fwrite($0.baseAddress, 1, $0.count, stream) }
      guard fclose(stream) == 0, written == data.count, rename(temporary, file.path) == 0 else {
        throw CocoaError(.fileWriteUnknown)
      }
    #else
      try data.write(to: file, options: .atomic)
    #endif
  }

  mutating func synchronize(_ storage: inout [String: Any], changing key: String? = nil) -> Bool {
    if let key { changed.insert(key) }
    Self.lock.lock()
    defer { Self.lock.unlock() }
    do {
      var merged = try read()
      if !changed.isEmpty {
        // Merge only dirty keys so another suite instance cannot lose its edits.
        for key in changed { merged[key] = storage[key] }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let data = try encoder.encode(merged.mapValues(PlistValue.init))
        try write(data)
        changed.removeAll()
      }
      storage = merged
      return true
    } catch {
      // Keep pending edits in memory. Never replace an unreadable property list.
      return false
    }
  }
}
#endif
#endif
