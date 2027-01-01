import Foundation
import NativeAPI

public protocol NSPasteboardWriting: NSObjectProtocol {}
public protocol NSPasteboardReading: NSObjectProtocol {}

extension NSString: NSPasteboardWriting, NSPasteboardReading {}
extension NSURL: NSPasteboardWriting, NSPasteboardReading {}
extension NSImage: NSPasteboardWriting, NSPasteboardReading {}

open class NSPasteboardItem: NSObject, NSPasteboardWriting, NSPasteboardReading {
  private var storage: [NSPasteboard.PasteboardType: Data] = [:]

  open var types: [NSPasteboard.PasteboardType] {
    Array(storage.keys)
  }

  public override init() {
    super.init()
  }

  @discardableResult
  open func setData(_ data: Data, forType type: NSPasteboard.PasteboardType) -> Bool {
    storage[type] = data
    return true
  }

  @discardableResult
  open func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
    storage[type] = Data(string.utf8)
    return true
  }

  open func data(forType type: NSPasteboard.PasteboardType) -> Data? {
    storage[type]
  }

  open func string(forType type: NSPasteboard.PasteboardType) -> String? {
    guard let data = storage[type] else { return nil }
    return String(data: data, encoding: .utf8)
  }
}

#if os(Windows)
  private final class WindowsSystemPasteboardItem: NSPasteboardItem {
    private unowned let board: NSPasteboard
    private let resolvedTypes: [NSPasteboard.PasteboardType]

    init(board: NSPasteboard, types: [NSPasteboard.PasteboardType]) {
      self.board = board
      self.resolvedTypes = types
      super.init()
    }

    override var types: [NSPasteboard.PasteboardType] {
      let extra = super.types.filter { !resolvedTypes.contains($0) }
      return resolvedTypes + extra
    }

    override func data(forType type: NSPasteboard.PasteboardType) -> Data? {
      if let local = super.data(forType: type) { return local }
      return board.readSystemData(forType: type)
    }

    override func string(forType type: NSPasteboard.PasteboardType) -> String? {
      if let local = super.string(forType: type) { return local }
      return board.readSystemString(forType: type)
    }
  }
#endif

open class NSPasteboard: NSObject, @unchecked Sendable {
  public struct Name: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let general = Name("Apple CFPasteboard general")
  }

  public struct PasteboardType: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let string = PasteboardType("public.utf8-plain-text")
    public static let fileURL = PasteboardType("public.file-url")
    public static let URL = PasteboardType("public.url")
    public static let png = PasteboardType("public.png")
    public static let tiff = PasteboardType("public.tiff")
    public static let html = PasteboardType("public.html")
    public static let rtf = PasteboardType("public.rtf")
    public static let pdf = PasteboardType("com.adobe.pdf")
  }

  public struct ReadingOptionKey: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let urlReadingFileURLsOnly = ReadingOptionKey("NSPasteboardURLReadingFileURLsOnlyKey")
    public static let urlReadingContentsConformToTypes = ReadingOptionKey("NSPasteboardURLReadingContentsConformToTypesKey")
  }

  public static let general = NSPasteboard(name: .general, isSystemGeneral: true)

  public let name: Name
  private let isSystemGeneral: Bool
  private let lock = NSRecursiveLock()
  private var localChangeCount: Int = 0
  private var localItems: [NSPasteboardItem] = []
  private var knownCustomTypes: Set<PasteboardType> = [
    PasteboardType("org.nspasteboard.ConcealedType"),
    PasteboardType("org.nspasteboard.TransientType"),
    PasteboardType("com.apple.is-sensitive"),
  ]

  public init(name: Name, isSystemGeneral: Bool = false) {
    self.name = name
    self.isSystemGeneral = isSystemGeneral
    super.init()
  }

  public static func withUniqueName() -> NSPasteboard {
    NSPasteboard(name: Name("CrossAppKit.\(UUID().uuidString)"), isSystemGeneral: false)
  }

  public var changeCount: Int {
    lock.lock()
    defer { lock.unlock() }
    if isSystemGeneral {
      let count = Int(NativeAPI.Clipboard.shared.getChangeCount())
      if count > 0 { return count }
    }
    return localChangeCount
  }

  @discardableResult
  public func clearContents() -> Int {
    lock.lock()
    defer { lock.unlock() }
    localItems.removeAll()
    if isSystemGeneral {
      _ = NativeAPI.Clipboard.shared.clear()
    }
    localChangeCount += 1
    return localChangeCount
  }

  @discardableResult
  public func declareTypes(_ newTypes: [PasteboardType], owner newOwner: Any?) -> Int {
    lock.lock()
    defer { lock.unlock() }
    for t in newTypes where !Self.isStandardType(t) {
      knownCustomTypes.insert(t)
    }
    return clearContents()
  }

  private static func isStandardType(_ type: PasteboardType) -> Bool {
    switch type {
    case .string, .fileURL, .URL, .png, .tiff, .html, .rtf, .pdf:
      return true
    default:
      return false
    }
  }

  private static func decodeFileURL(from data: Data) -> URL? {
    if let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
      return url
    }
    if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
      if let url = URL(string: str), url.isFileURL {
        return url
      }
      if !str.isEmpty && FileManager.default.fileExists(atPath: str) {
        return URL(fileURLWithPath: str)
      }
    }
    return nil
  }

  @discardableResult
  public func setString(_ string: String, forType dataType: PasteboardType) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if localItems.isEmpty { localItems.append(NSPasteboardItem()) }
    _ = localItems[0].setString(string, forType: dataType)
    #if os(Windows) || os(Linux)
      if isSystemGeneral {
        let clipboard = NativeAPI.Clipboard.shared
        let ok: Bool
        switch dataType {
        case .string, .URL:
          ok = clipboard.writeText(string)
        case .html:
          ok = clipboard.writeHtml(string)
        case .rtf:
          ok = clipboard.writeRtf(string)
        case .fileURL:
          let path = (URL(string: string)?.isFileURL == true) ? URL(string: string)!.path : string
          ok = clipboard.writeFilePaths([path])
        default:
          knownCustomTypes.insert(dataType)
          ok = clipboard.writeFormatBase64(dataType.rawValue, base64Data: Data(string.utf8).base64EncodedString())
        }
        localChangeCount += 1
        return ok
      }
    #endif
    localChangeCount += 1
    return true
  }

  public func string(forType dataType: PasteboardType) -> String? {
    lock.lock()
    defer { lock.unlock() }
    #if os(Windows) || os(Linux)
      if isSystemGeneral {
        if let local = localItems.first?.string(forType: dataType) {
          return local
        }
        return readSystemString(forType: dataType)
      }
    #endif
    return localItems.first?.string(forType: dataType)
  }

  @discardableResult
  public func setData(_ data: Data?, forType dataType: PasteboardType) -> Bool {
    guard let data else { return false }
    lock.lock()
    defer { lock.unlock() }
    if localItems.isEmpty { localItems.append(NSPasteboardItem()) }
    _ = localItems[0].setData(data, forType: dataType)
    #if os(Windows) || os(Linux)
      if isSystemGeneral {
        let clipboard = NativeAPI.Clipboard.shared
        let ok: Bool
        switch dataType {
        case .fileURL:
          if let url = Self.decodeFileURL(from: data) {
            ok = clipboard.writeFilePaths([url.path])
          } else {
            ok = false
          }
        case .string, .URL:
          ok = String(data: data, encoding: .utf8).map { clipboard.writeText($0) } ?? false
        case .html:
          ok = String(data: data, encoding: .utf8).map { clipboard.writeHtml($0) } ?? false
        case .rtf:
          ok = String(data: data, encoding: .utf8).map { clipboard.writeRtf($0) } ?? false
        case .png, .tiff:
          ok = NativeAPI.Image.fromBytes(data).map { clipboard.writeImage($0) } ?? false
        default:
          knownCustomTypes.insert(dataType)
          ok = clipboard.writeFormatBase64(dataType.rawValue, base64Data: data.base64EncodedString())
        }
        localChangeCount += 1
        return ok
      }
    #endif
    localChangeCount += 1
    return true
  }

  public func data(forType dataType: PasteboardType) -> Data? {
    lock.lock()
    defer { lock.unlock() }
    #if os(Windows) || os(Linux)
      if isSystemGeneral {
        if let local = localItems.first?.data(forType: dataType) {
          return local
        }
        return readSystemData(forType: dataType)
      }
    #endif
    return localItems.first?.data(forType: dataType)
  }

  @discardableResult
  public func writeObjects(_ objects: [any NSPasteboardWriting]) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    var urls: [URL] = []
    var strings: [String] = []
    var images: [NSImage] = []
    var items: [NSPasteboardItem] = []

    for obj in objects {
      if let u = obj as? NSURL, let swiftURL = u as URL? {
        if swiftURL.isFileURL { urls.append(swiftURL) } else { strings.append(swiftURL.absoluteString) }
      } else if let s = obj as? NSString {
        strings.append(s as String)
      } else if let attr = obj as? NSAttributedString {
        strings.append(attr.string)
      } else if let img = obj as? NSImage {
        images.append(img)
      } else if let item = obj as? NSPasteboardItem {
        items.append(item)
      }
    }

    #if os(Windows) || os(Linux)
      if isSystemGeneral {
        _ = clearContents()
        var wroteAny = false
        if !urls.isEmpty, NativeAPI.Clipboard.shared.writeFilePaths(urls.map(\.path)) {
          wroteAny = true
        }
        if let firstImg = images.first, let data = firstImg.imageData {
          if setData(data, forType: .png) { wroteAny = true }
        }
        if let firstStr = strings.first {
          if setString(firstStr, forType: .string) { wroteAny = true }
        }
        for item in items {
          for t in item.types {
            if let d = item.data(forType: t), setData(d, forType: t) {
              wroteAny = true
            }
          }
        }
        return wroteAny
      }
    #endif

    localItems.removeAll()
    if !items.isEmpty {
      localItems = items
    } else if !urls.isEmpty {
      localItems = urls.map { u in
        let item = NSPasteboardItem()
        item.setData(u.dataRepresentation, forType: .fileURL)
        return item
      }
    } else if let firstImg = images.first, let data = firstImg.imageData {
      let item = NSPasteboardItem()
      item.setData(data, forType: .png)
      localItems = [item]
    } else if let firstStr = strings.first {
      let item = NSPasteboardItem()
      item.setString(firstStr, forType: .string)
      localItems = [item]
    }
    localChangeCount += 1
    return !localItems.isEmpty
  }

  /// Installs `item` as the board's local content (used for drag payloads that never pass
  /// through the system clipboard).
  func adoptLocalItem(_ item: NSPasteboardItem) {
    lock.lock()
    localItems = [item]
    localChangeCount += 1
    lock.unlock()
  }

  public func readObjects(forClasses classArray: [AnyClass], options: [ReadingOptionKey: Any]? = nil) -> [Any]? {
    var results: [Any] = []
    let wantsURL = classArray.contains { $0 === NSURL.self }
    let wantsString = classArray.contains { $0 === NSString.self }
    let wantsImage = classArray.contains { $0 === NSImage.self }

    if wantsURL {
      let urls = readFileURLs()
      if !urls.isEmpty { results.append(contentsOf: urls) }
    }
    if wantsImage, let data = data(forType: .png), let img = NSImage(data: data) {
      results.append(img)
    }
    if wantsString, let str = string(forType: .string) {
      results.append(str)
    }
    return results.isEmpty ? nil : results
  }

  public var pasteboardItems: [NSPasteboardItem]? {
    lock.lock()
    defer { lock.unlock() }
    #if os(Windows)
      if isSystemGeneral {
        let sysTypes = querySystemTypes()
        if sysTypes.contains(.fileURL) {
          let urls = readSystemFileURLs()
          if !urls.isEmpty {
            let extraTypes = sysTypes.filter { $0 != .fileURL }
            return urls.enumerated().map { idx, u in
              let item: NSPasteboardItem =
                idx == 0
                ? WindowsSystemPasteboardItem(board: self, types: [.fileURL] + extraTypes)
                : NSPasteboardItem()
              item.setData(u.dataRepresentation, forType: .fileURL)
              return item
            }
          }
        }
        guard !sysTypes.isEmpty else { return nil }
        return [WindowsSystemPasteboardItem(board: self, types: sysTypes)]
      }
    #endif
    return localItems.isEmpty ? nil : localItems
  }

  public var types: [PasteboardType]? {
    lock.lock()
    defer { lock.unlock() }
    #if os(Windows) || os(Linux)
      if isSystemGeneral {
        let sys = querySystemTypes()
        if !sys.isEmpty { return sys }
      }
    #endif
    guard let items = pasteboardItems, let first = items.first else { return nil }
    return first.types
  }

  public func canReadObject(forClasses classArray: [AnyClass], options: [ReadingOptionKey: Any]? = nil) -> Bool {
    if classArray.contains(where: { $0 == NSURL.self }) {
      return !readFileURLs().isEmpty
    }
    if classArray.contains(where: { $0 == NSString.self }) {
      return (types?.contains(.string) == true) || string(forType: .string) != nil
    }
    if classArray.contains(where: { $0 == NSImage.self }) {
      return availableType(from: [.png, .tiff]) != nil
    }
    return false
  }

  public func availableType(from candidateTypes: [PasteboardType]) -> PasteboardType? {
    let available = Set(self.types ?? [])
    return candidateTypes.first { available.contains($0) }
  }

  private func readFileURLs() -> [URL] {
    lock.lock()
    defer { lock.unlock() }
    #if os(Windows)
      if isSystemGeneral {
        return readSystemFileURLs()
      }
    #endif
    return localItems.compactMap { item in
      if let d = item.data(forType: .fileURL), let u = Self.decodeFileURL(from: d) {
        return u
      }
      guard let str = item.string(forType: .fileURL) else { return nil }
      return URL(string: str)
    }
  }

  #if os(Windows) || os(Linux)
    private func querySystemTypes() -> [PasteboardType] {
      lock.lock()
      let customSnapshot = knownCustomTypes
      lock.unlock()
      let clipboard = NativeAPI.Clipboard.shared
      var out: [PasteboardType] = []
      if clipboard.isConcealed() {
        out.append(PasteboardType("org.nspasteboard.ConcealedType"))
      }
      for custom in customSnapshot {
        if !out.contains(custom) && clipboard.hasFormat(custom.rawValue) {
          out.append(custom)
        }
      }
      if clipboard.hasFilePaths() { out.append(.fileURL) }
      if clipboard.hasText() { out.append(.string) }
      if clipboard.hasImage() { out.append(.png) }
      if clipboard.hasRtf() { out.append(.rtf) }
      if clipboard.hasHtml() { out.append(.html) }
      return out
    }
  #endif

  #if os(Linux)
    private func runClipboardReader(_ args: [String]) -> Data? {
      let candidates = ["/usr/bin/wl-paste", "/usr/bin/xclip", "/usr/bin/xsel"]
      for tool in candidates where FileManager.default.isExecutableFile(atPath: tool) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: tool)
        if tool.hasSuffix("wl-paste") {
          proc.arguments = ["--no-newline"] + args
        } else if tool.hasSuffix("xclip") {
          proc.arguments = ["-o", "-selection", "clipboard"] + args
        } else {
          proc.arguments = ["-ob"]
        }
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
          try proc.run()
          proc.waitUntilExit()
          if proc.terminationStatus == 0 {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if !data.isEmpty { return data }
          }
        } catch {
          continue
        }
      }
      return nil
    }

    private func readSystemData(forType dataType: PasteboardType) -> Data? {
      switch dataType {
      case .string, .URL:
        return runClipboardReader([])
      case .png:
        return runClipboardReader(["-t", "image/png"])
      case .html:
        return runClipboardReader(["-t", "text/html"])
      case .fileURL:
        return runClipboardReader(["-t", "text/uri-list"])
      default:
        return runClipboardReader(["-t", dataType.rawValue])
      }
    }

    private func readSystemString(forType dataType: PasteboardType) -> String? {
      guard let data = readSystemData(forType: dataType) else { return nil }
      return String(data: data, encoding: .utf8)
    }
  #endif

  #if os(Windows)
    /// `NativeAPI.Clipboard` completes reads on the UI thread's dispatch queue. AppKit's
    /// pasteboard API is synchronous, so wait for the completion while draining pending
    /// window messages when the caller already is the UI thread.
    private final class SyncOutcome<T> {
      var value: T?
    }

    private func readSystemSync<T>(_ start: (@escaping (Bool, T?) -> Void) -> Void) -> T? {
      let outcome = SyncOutcome<T>()
      let done = DispatchSemaphore(value: 0)
      start { ok, value in
        if ok { outcome.value = value }
        done.signal()
      }
      let deadline = Date().addingTimeInterval(5)
      while done.wait(timeout: .now() + .milliseconds(15)) == .timedOut {
        guard Date() < deadline else { break }
        if Thread.isMainThread {
          _Win32AppKit.pumpPendingWindowMessages()
        }
      }
      return outcome.value
    }

    private func readSystemFileURLs() -> [URL] {
      readSystemSync { completion in
        NativeAPI.Clipboard.shared.readFilePaths { ok, paths in completion(ok, paths) }
      }?.map { URL(fileURLWithPath: $0) } ?? []
    }

    fileprivate func readSystemString(forType dataType: PasteboardType) -> String? {
      switch dataType {
      case .fileURL:
        return readSystemFileURLs().first?.absoluteString
      case .html, .rtf, .png, .tiff:
        guard let d = readSystemData(forType: dataType) else { return nil }
        return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1)
      default:
        return readSystemData(forType: dataType).flatMap { String(data: $0, encoding: .utf8) }
      }
    }

    fileprivate func readSystemData(forType dataType: PasteboardType) -> Data? {
      let clipboard = NativeAPI.Clipboard.shared
      switch dataType {
      case .png, .tiff:
        return readSystemSync { completion in
          clipboard.readImage { ok, image in completion(ok, image?.toPngData()) }
        }
      case .fileURL:
        return readSystemFileURLs().first?.dataRepresentation
      case .string, .URL:
        return readSystemSync { completion in
          clipboard.readText { ok, text in completion(ok, text) }
        }.map { Data($0.utf8) }
      case .rtf:
        return readSystemSync { completion in
          clipboard.readRtf { ok, rtf in completion(ok, rtf) }
        }.map { Data($0.utf8) }
      case .html:
        return readSystemSync { completion in
          clipboard.readHtml { ok, html in completion(ok, html) }
        }.map { Data($0.utf8) }
      default:
        return readSystemSync { completion in
          clipboard.readFormatBase64(dataType.rawValue) { ok, base64 in
            completion(ok, base64.flatMap { Data(base64Encoded: $0, options: []) })
          }
        }
      }
    }
  #endif
}
