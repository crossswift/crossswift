// Cross-platform SwiftUI Drag & Drop (`onDrag`, `onDrop`, `DropDelegate`,
// `DropInfo`, `DropProposal`, `DropOperation`), portable `UTType` (non-Apple),
// and `NSItemProvider` with text/URL/data payload support.

#if !(os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS))

  // MARK: - Portable UTType (re-exported by UniformTypeIdentifiers shim)

  public struct UTType: Hashable, Codable, Sendable, CustomStringConvertible {
    public let identifier: String
    public let preferredFilenameExtension: String?
    public let preferredMIMEType: String?
    private let supertypes: Set<String>

    public var description: String { identifier }
    public var isDynamic: Bool { identifier.hasPrefix("dyn.") }
    public var isDeclared: Bool { !isDynamic }
    public var localizedDescription: String? {
      if isDynamic {
        return preferredFilenameExtension.map { "\($0.uppercased()) File" }
      }
      return identifier.split(separator: ".").last.map { segment in
        String(segment.map { $0 == "-" ? " " : $0 })
      }
    }

    public init(
      _ identifier: String,
      preferredFilenameExtension: String? = nil,
      preferredMIMEType: String? = nil,
      supertypes: Set<String> = ["public.item", "public.data"]
    ) {
      self.identifier = identifier
      self.preferredFilenameExtension = preferredFilenameExtension
      self.preferredMIMEType = preferredMIMEType
      self.supertypes = supertypes
    }

    public init?(_ identifier: String) {
      if let known = Self.byIdentifier[identifier.lowercased()] {
        self = known
      } else {
        self.init(identifier, preferredFilenameExtension: nil, preferredMIMEType: nil)
      }
    }

    public init(exportedAs identifier: String, conformingTo parent: UTType? = nil) {
      var supers: Set<String> = ["public.item", "public.data"]
      if let parent {
        supers.insert(parent.identifier)
        supers.formUnion(parent.supertypes)
      }
      self.init(identifier, supertypes: supers)
    }

    public init(importedAs identifier: String, conformingTo parent: UTType? = nil) {
      self.init(exportedAs: identifier, conformingTo: parent)
    }

    public init?(filenameExtension: String, conformingTo supertype: UTType? = nil) {
      let ext = Self.trimDots(filenameExtension.lowercased())
      guard !ext.isEmpty else { return nil }
      if let match = Self.byExtension[ext] {
        if let supertype, !match.conforms(to: supertype) { return nil }
        self = match
        return
      }
      var supers: Set<String> = ["public.item", "public.data"]
      if let supertype {
        supers.insert(supertype.identifier)
        supers.formUnion(supertype.supertypes)
      }
      self.init("dyn.ext.\(ext)", preferredFilenameExtension: ext, supertypes: supers)
    }

    public init?(mimeType: String, conformingTo supertype: UTType? = nil) {
      let clean = mimeType.split(separator: ";").first.map {
        Self.trimWhitespace(String($0)).lowercased()
      } ?? ""
      guard !clean.isEmpty else { return nil }
      if let match = Self.byMIME[clean] {
        if let supertype, !match.conforms(to: supertype) { return nil }
        self = match
        return
      }
      var supers: Set<String> = ["public.item", "public.data"]
      if clean.hasPrefix("image/") { supers.insert("public.image") }
      if clean.hasPrefix("audio/") { supers.insert("public.audio") }
      if clean.hasPrefix("video/") { supers.insert("public.movie") }
      if clean.hasPrefix("text/") { supers.insert("public.text") }
      if let supertype {
        supers.insert(supertype.identifier)
        supers.formUnion(supertype.supertypes)
      }
      let ext = clean.split(separator: "/").last.map(String.init)
      self.init(
        "dyn.mime.\(clean)",
        preferredFilenameExtension: ext,
        preferredMIMEType: clean,
        supertypes: supers
      )
    }

    public func conforms(to type: UTType) -> Bool {
      if identifier == type.identifier || supertypes.contains(type.identifier) {
        return true
      }
      // Transitive conformance through known supertypes.
      var visited: Set<String> = [identifier]
      var queue = Array(supertypes)
      while let next = queue.popLast() {
        if next == type.identifier { return true }
        guard visited.insert(next).inserted else { continue }
        if let known = Self.byIdentifier[next.lowercased()] {
          for sup in known.supertypes where !visited.contains(sup) {
            queue.append(sup)
          }
        }
      }
      return false
    }

    private static func trimDots(_ s: String) -> String {
      var start = s.startIndex
      var end = s.endIndex
      while start < end && s[start] == "." { start = s.index(after: start) }
      while end > start && s[s.index(before: end)] == "." { end = s.index(before: end) }
      return String(s[start..<end])
    }

    private static func trimWhitespace(_ s: String) -> String {
      var start = s.startIndex
      var end = s.endIndex
      while start < end && s[start].isWhitespace { start = s.index(after: start) }
      while end > start && s[s.index(before: end)].isWhitespace { end = s.index(before: end) }
      return String(s[start..<end])
    }

    public static let item = UTType("public.item", supertypes: [])
    public static let content = UTType("public.content", supertypes: ["public.item"])
    public static let data = UTType("public.data", supertypes: ["public.item"])
    public static let directory = UTType("public.directory", supertypes: ["public.item"])
    public static let folder = UTType("public.folder", supertypes: ["public.directory", "public.item"])
    public static let volume = UTType("public.volume", supertypes: ["public.folder", "public.directory", "public.item"])
    public static let package = UTType("com.apple.package", supertypes: ["public.directory", "public.item"])
    public static let bundle = UTType("com.apple.bundle", supertypes: ["public.directory", "public.item"])
    public static let application = UTType("com.apple.application", preferredFilenameExtension: "exe", supertypes: ["public.executable", "public.item"])
    public static let applicationBundle = UTType("com.apple.application-bundle", preferredFilenameExtension: "app", supertypes: ["com.apple.application", "com.apple.package", "public.directory", "public.item"])
    public static let unixExecutable = UTType("public.unix-executable", preferredFilenameExtension: "exe", supertypes: ["public.executable", "public.data", "public.item"])
    public static let executable = UTType("public.executable", preferredFilenameExtension: "exe", supertypes: ["public.item"])
    public static let fileURL = UTType("public.file-url", supertypes: ["public.url", "public.data"])
    public static let url = UTType("public.url", supertypes: ["public.data"])
    public static let text = UTType("public.text", preferredMIMEType: "text/plain", supertypes: ["public.data", "public.content"])
    public static let plainText = UTType("public.plain-text", preferredFilenameExtension: "txt", preferredMIMEType: "text/plain", supertypes: ["public.text", "public.data", "public.content"])
    public static let utf8PlainText = UTType("public.utf8-plain-text", preferredFilenameExtension: "txt", preferredMIMEType: "text/plain", supertypes: ["public.plain-text", "public.text", "public.data", "public.content"])
    public static let sourceCode = UTType("public.source-code", supertypes: ["public.plain-text", "public.text", "public.data", "public.content"])
    public static let json = UTType("public.json", preferredFilenameExtension: "json", preferredMIMEType: "application/json", supertypes: ["public.text", "public.data", "public.content"])
    public static let xml = UTType("public.xml", preferredFilenameExtension: "xml", preferredMIMEType: "application/xml", supertypes: ["public.text", "public.data", "public.content"])
    public static let html = UTType("public.html", preferredFilenameExtension: "html", preferredMIMEType: "text/html", supertypes: ["public.text", "public.data", "public.content"])
    public static let rtf = UTType("public.rtf", preferredFilenameExtension: "rtf", preferredMIMEType: "application/rtf", supertypes: ["public.text", "public.data", "public.content"])
    public static let pdf = UTType("com.adobe.pdf", preferredFilenameExtension: "pdf", preferredMIMEType: "application/pdf", supertypes: ["public.data", "public.content"])
    public static let image = UTType("public.image", supertypes: ["public.data", "public.content"])
    public static let png = UTType("public.png", preferredFilenameExtension: "png", preferredMIMEType: "image/png", supertypes: ["public.image", "public.data", "public.content"])
    public static let jpeg = UTType("public.jpeg", preferredFilenameExtension: "jpg", preferredMIMEType: "image/jpeg", supertypes: ["public.image", "public.data", "public.content"])
    public static let gif = UTType("com.compuserve.gif", preferredFilenameExtension: "gif", preferredMIMEType: "image/gif", supertypes: ["public.image", "public.data", "public.content"])
    public static let tiff = UTType("public.tiff", preferredFilenameExtension: "tiff", preferredMIMEType: "image/tiff", supertypes: ["public.image", "public.data", "public.content"])
    public static let webP = UTType("org.webmproject.webp", preferredFilenameExtension: "webp", preferredMIMEType: "image/webp", supertypes: ["public.image", "public.data", "public.content"])
    public static let svg = UTType("public.svg-image", preferredFilenameExtension: "svg", preferredMIMEType: "image/svg+xml", supertypes: ["public.image", "public.xml", "public.text", "public.data"])
    public static let heic = UTType("public.heic", preferredFilenameExtension: "heic", preferredMIMEType: "image/heic", supertypes: ["public.image", "public.data"])
    public static let icns = UTType("com.apple.icns", preferredFilenameExtension: "icns", supertypes: ["public.image", "public.data"])
    public static let ico = UTType("com.microsoft.ico", preferredFilenameExtension: "ico", preferredMIMEType: "image/x-icon", supertypes: ["public.image", "public.data"])
    public static let audio = UTType("public.audio", supertypes: ["public.audiovisual-content", "public.data", "public.content"])
    public static let mp3 = UTType("public.mp3", preferredFilenameExtension: "mp3", preferredMIMEType: "audio/mpeg", supertypes: ["public.audio", "public.data"])
    public static let wav = UTType("com.microsoft.waveform-audio", preferredFilenameExtension: "wav", preferredMIMEType: "audio/wav", supertypes: ["public.audio", "public.data"])
    public static let movie = UTType("public.movie", supertypes: ["public.audiovisual-content", "public.data", "public.content"])
    public static let mpeg4Movie = UTType("public.mpeg-4", preferredFilenameExtension: "mp4", preferredMIMEType: "video/mp4", supertypes: ["public.movie", "public.data"])
    public static let quickTimeMovie = UTType("com.apple.quicktime-movie", preferredFilenameExtension: "mov", preferredMIMEType: "video/quicktime", supertypes: ["public.movie", "public.data"])
    public static let archive = UTType("public.archive", supertypes: ["public.data"])
    public static let zip = UTType("public.zip-archive", preferredFilenameExtension: "zip", preferredMIMEType: "application/zip", supertypes: ["public.archive", "public.data"])
    public static let gzip = UTType("org.gnu.gnu-zip-archive", preferredFilenameExtension: "gz", preferredMIMEType: "application/gzip", supertypes: ["public.archive", "public.data"])
    public static let compositeContent = UTType("public.composite-content", supertypes: ["public.content", "public.item"])
    public static let spreadsheet = UTType("public.spreadsheet", supertypes: ["public.content", "public.item"])
    public static let presentation = UTType("public.presentation", supertypes: ["public.composite-content", "public.content", "public.item"])
    public static let mpeg2TransportStream = UTType("public.mpeg-2-transport-stream", preferredFilenameExtension: "ts", preferredMIMEType: "video/mp2t", supertypes: ["public.movie", "public.audiovisual-content", "public.data", "public.content"])

    private static let allKnown: [UTType] = [
      .item, .content, .data, .directory, .folder, .volume, .package, .bundle, .application,
      .applicationBundle, .unixExecutable, .executable, .fileURL, .url, .text, .plainText,
      .utf8PlainText, .sourceCode, .json, .xml, .html, .rtf, .pdf, .image, .png, .jpeg, .gif,
      .tiff, .webP, .svg, .heic, .icns, .ico, .audio, .mp3, .wav, .movie, .mpeg4Movie,
      .quickTimeMovie, .archive, .zip, .gzip, .compositeContent, .spreadsheet, .presentation,
      .mpeg2TransportStream,
    ]

    private static let byIdentifier: [String: UTType] = Dictionary(
      uniqueKeysWithValues: allKnown.map { ($0.identifier.lowercased(), $0) }
    )

    private static let byExtension: [String: UTType] = {
      var map: [String: UTType] = [:]
      for t in allKnown {
        if let ext = t.preferredFilenameExtension { map[ext] = t }
      }
      map["jpeg"] = .jpeg
      map["tif"] = .tiff
      map["htm"] = .html
      map["md"] = UTType(
        "net.daringfireball.markdown",
        preferredFilenameExtension: "md",
        preferredMIMEType: "text/markdown",
        supertypes: ["public.plain-text", "public.text", "public.data"]
      )
      map["swift"] = .sourceCode
      map["js"] = .sourceCode
      map["ts"] = .sourceCode
      map["py"] = .sourceCode
      map["rs"] = .sourceCode
      map["c"] = .sourceCode
      map["cpp"] = .sourceCode
      map["h"] = .sourceCode
      map["sh"] = .sourceCode
      map["ps1"] = .sourceCode
      map["bat"] = .executable
      map["cmd"] = .executable
      map["lnk"] = .application
      return map
    }()

    private static let byMIME: [String: UTType] = {
      var map: [String: UTType] = [:]
      for t in allKnown {
        if let mime = t.preferredMIMEType { map[mime] = t }
      }
      map["image/jpg"] = .jpeg
      return map
    }()
  }

  // MARK: - Portable NSItemProvider & Supporting Types

  #if CROSS_SWIFTUI_ESSENTIALS || os(WASI)
    open class Progress: NSObject, @unchecked Sendable {
      open var totalUnitCount: Int64
      open var completedUnitCount: Int64 = 0
      open var isCancelled: Bool = false

      public init(totalUnitCount unitCount: Int64 = 0) {
        self.totalUnitCount = unitCount
        super.init()
      }

      open func cancel() {
        isCancelled = true
      }
    }
  #endif

  public enum NSItemProviderRepresentationVisibility: Int, Sendable {
    case all = 0
    case team = 1
    case group = 2
    case ownProcess = 3
  }

  public protocol NSItemProviderWriting: AnyObject {
    static var writableTypeIdentifiersForItemProvider: [String] { get }
    func loadData(
      withTypeIdentifier typeIdentifier: String,
      forItemProviderCompletionHandler completionHandler: @escaping @Sendable (Data?, (any Error)?) -> Void
    ) -> Progress?
  }

  public protocol NSItemProviderReading: AnyObject {
    static var readableTypeIdentifiersForItemProvider: [String] { get }
    static func object(withItemProviderData data: Data, typeIdentifier: String) throws -> Self
  }

  private struct _ItemProviderError: Error, Sendable {
    let message: String
  }

  #if !CROSS_SWIFTUI_ESSENTIALS && !CROSS_SWIFTUI_ZERO_FOUNDATION
    private func _castItemProviderObject<T>(_ value: Any) throws -> T {
      guard let typed = value as? T else {
        throw _ItemProviderError(message: "Failed to coerce item provider object to \(T.self)")
      }
      return typed
    }

    extension NSString: NSItemProviderWriting, NSItemProviderReading {
      public static var writableTypeIdentifiersForItemProvider: [String] {
        [UTType.utf8PlainText.identifier, UTType.plainText.identifier, UTType.text.identifier]
      }

      public static var readableTypeIdentifiersForItemProvider: [String] {
        [UTType.utf8PlainText.identifier, UTType.plainText.identifier, UTType.text.identifier]
      }

      public func loadData(
        withTypeIdentifier typeIdentifier: String,
        forItemProviderCompletionHandler completionHandler: @escaping @Sendable (Data?, (any Error)?) -> Void
      ) -> Progress? {
        let progress = Progress(totalUnitCount: 1)
        let data = Data((self as String).utf8)
        progress.completedUnitCount = 1
        completionHandler(data, nil)
        return progress
      }

      public static func object(withItemProviderData data: Data, typeIdentifier: String) throws -> Self {
        let decoded = String(decoding: data, as: UTF8.self)
        return try _castItemProviderObject(NSString(string: decoded))
      }
    }

    extension NSURL: NSItemProviderWriting, NSItemProviderReading {
      public static var writableTypeIdentifiersForItemProvider: [String] {
        [UTType.fileURL.identifier, UTType.url.identifier]
      }

      public static var readableTypeIdentifiersForItemProvider: [String] {
        [UTType.fileURL.identifier, UTType.url.identifier]
      }

      public func loadData(
        withTypeIdentifier typeIdentifier: String,
        forItemProviderCompletionHandler completionHandler: @escaping @Sendable (Data?, (any Error)?) -> Void
      ) -> Progress? {
        let progress = Progress(totalUnitCount: 1)
        let raw = (self as URL).absoluteString
        progress.completedUnitCount = 1
        completionHandler(Data(raw.utf8), nil)
        return progress
      }

      public static func object(withItemProviderData data: Data, typeIdentifier: String) throws -> Self {
        let raw = String(decoding: data, as: UTF8.self)
        guard let url = NSURL(string: raw) else {
          throw _ItemProviderError(message: "Invalid URL payload")
        }
        return try _castItemProviderObject(url)
      }
    }
  #endif

  open class NSItemProvider: NSObject, @unchecked Sendable {
    public typealias CompletionHandler = (Any?, (any Error)?) -> Void
    public typealias LoadHandler = (@escaping CompletionHandler) -> Void

    private struct DataRegistration {
      let typeIdentifier: String
      let visibility: NSItemProviderRepresentationVisibility
      let loadHandler: (@escaping (Data?, (any Error)?) -> Void) -> Progress?
    }

    private struct ItemRegistration {
      let typeIdentifier: String
      let loadHandler: LoadHandler
    }

    private let lock = NSLock()
    private var orderedTypeIdentifiers: [String] = []
    private var dataRegistrations: [DataRegistration] = []
    private var itemRegistrations: [ItemRegistration] = []
    private var stringPayload: String?
    private var urlPayload: URL?

    public var fileURL: URL? {
      get { lock.withLock { urlPayload } }
      set { lock.withLock { urlPayload = newValue } }
    }

    open var suggestedName: String?

    public override init() {
      super.init()
    }

    public convenience init?(contentsOf fileURL: URL?) {
      guard let fileURL else { return nil }
      self.init()
      registerURLPayload(fileURL)
    }

    public convenience init(object: any NSItemProviderWriting) {
      self.init()
      registerObject(object, visibility: .all)
    }

    public convenience init(object: String) {
      self.init()
      registerStringPayload(object, visibility: .all)
    }

    public convenience init(object: URL) {
      self.init()
      registerURLPayload(object)
    }

    public convenience init(item: Any?, typeIdentifier: String?) {
      self.init()
      if let str = item as? String {
        if let typeIdentifier, !typeIdentifier.isEmpty {
          registerTextForType(str, typeIdentifier: typeIdentifier)
        } else {
          registerStringPayload(str, visibility: .all)
        }
        return
      }
      #if !CROSS_SWIFTUI_ESSENTIALS && !CROSS_SWIFTUI_ZERO_FOUNDATION
        if let nsStr = item as? NSString {
          let str = nsStr as String
          if let typeIdentifier, !typeIdentifier.isEmpty {
            registerTextForType(str, typeIdentifier: typeIdentifier)
          } else {
            registerStringPayload(str, visibility: .all)
          }
          return
        }
      #endif
      if let url = item as? URL {
        registerURLPayload(url)
        if let typeIdentifier, !typeIdentifier.isEmpty {
          registerItem(forTypeIdentifier: typeIdentifier) { completion in
            completion(url, nil)
          }
        }
        return
      }
      if let data = item as? Data, let typeIdentifier, !typeIdentifier.isEmpty {
        registerDataRepresentation(forTypeIdentifier: typeIdentifier, visibility: .all) { completion in
          let p = Progress(totalUnitCount: 1)
          p.completedUnitCount = 1
          completion(data, nil)
          return p
        }
        return
      }
      if let typeIdentifier, !typeIdentifier.isEmpty {
        nonisolated(unsafe) let captured = item
        registerItem(forTypeIdentifier: typeIdentifier) { completion in
          completion(captured, nil)
        }
      }
    }

    open var registeredTypeIdentifiers: [String] {
      lock.withLock { orderedTypeIdentifiers }
    }

    open func hasItemConformingToTypeIdentifier(_ typeIdentifier: String) -> Bool {
      let registered = registeredTypeIdentifiers
      guard !registered.isEmpty else { return false }
      let targetType = UTType(typeIdentifier)
      for id in registered {
        if id == typeIdentifier { return true }
        if let targetType, let regType = UTType(id), regType.conforms(to: targetType) {
          return true
        }
      }
      return false
    }

    open func registerDataRepresentation(
      forTypeIdentifier typeIdentifier: String,
      visibility: NSItemProviderRepresentationVisibility,
      loadHandler: @escaping (@escaping (Data?, (any Error)?) -> Void) -> Progress?
    ) {
      lock.withLock {
        if !orderedTypeIdentifiers.contains(typeIdentifier) {
          orderedTypeIdentifiers.append(typeIdentifier)
        }
        dataRegistrations.append(
          DataRegistration(
            typeIdentifier: typeIdentifier,
            visibility: visibility,
            loadHandler: loadHandler
          )
        )
      }
    }

    open func registerItem(
      forTypeIdentifier typeIdentifier: String,
      loadHandler: @escaping LoadHandler
    ) {
      lock.withLock {
        if !orderedTypeIdentifiers.contains(typeIdentifier) {
          orderedTypeIdentifiers.append(typeIdentifier)
        }
        itemRegistrations.append(
          ItemRegistration(typeIdentifier: typeIdentifier, loadHandler: loadHandler)
        )
      }
    }

    open func registerObject(
      _ object: any NSItemProviderWriting,
      visibility: NSItemProviderRepresentationVisibility
    ) {
      #if !CROSS_SWIFTUI_ESSENTIALS && !CROSS_SWIFTUI_ZERO_FOUNDATION
        if let nsStr = object as? NSString {
          registerStringPayload(nsStr as String, visibility: visibility)
          return
        }
        if let nsURL = object as? NSURL, let url = nsURL as URL? {
          registerURLPayload(url)
          return
        }
      #endif
      let types = Swift.type(of: object).writableTypeIdentifiersForItemProvider
      nonisolated(unsafe) let writer = object
      for typeID in types {
        registerDataRepresentation(forTypeIdentifier: typeID, visibility: visibility) { completion in
          writer.loadData(withTypeIdentifier: typeID) { data, error in
            completion(data, error)
          }
        }
      }
    }

    open func registerObject(
      _ string: String,
      visibility: NSItemProviderRepresentationVisibility = .all
    ) {
      registerStringPayload(string, visibility: visibility)
    }

    @discardableResult
    open func loadDataRepresentation(
      forTypeIdentifier typeIdentifier: String,
      completionHandler: @escaping @Sendable (Data?, (any Error)?) -> Void
    ) -> Progress {
      let targetType = UTType(typeIdentifier)
      let match: DataRegistration? = lock.withLock {
        if let exact = dataRegistrations.first(where: { $0.typeIdentifier == typeIdentifier }) {
          return exact
        }
        guard let targetType else { return nil }
        return dataRegistrations.first { reg in
          UTType(reg.typeIdentifier)?.conforms(to: targetType) == true
        }
      }
      if let match {
        let progress = match.loadHandler { data, error in
          completionHandler(data, error)
        }
        return progress ?? Progress(totalUnitCount: 1)
      }
      if let fallbackText = lock.withLock({ stringPayload }),
        let targetType,
        UTType.utf8PlainText.conforms(to: targetType)
      {
        let p = Progress(totalUnitCount: 1)
        p.completedUnitCount = 1
        completionHandler(Data(fallbackText.utf8), nil)
        return p
      }
      let p = Progress(totalUnitCount: 1)
      completionHandler(
        nil,
        _ItemProviderError(message: "No data representation conforming to \(typeIdentifier)")
      )
      return p
    }

    open func loadItem(
      forTypeIdentifier typeIdentifier: String,
      options: [AnyHashable: Any]? = nil,
      completionHandler: CompletionHandler? = nil
    ) {
      _ = options
      guard let completionHandler else { return }
      let targetType = UTType(typeIdentifier)
      let itemMatch: ItemRegistration? = lock.withLock {
        if let exact = itemRegistrations.first(where: { $0.typeIdentifier == typeIdentifier }) {
          return exact
        }
        guard let targetType else { return nil }
        return itemRegistrations.first { reg in
          UTType(reg.typeIdentifier)?.conforms(to: targetType) == true
        }
      }
      if let itemMatch {
        itemMatch.loadHandler(completionHandler)
        return
      }
      if let str = lock.withLock({ stringPayload }),
        let targetType,
        UTType.utf8PlainText.conforms(to: targetType)
      {
        completionHandler(str, nil)
        return
      }
      if let url = lock.withLock({ urlPayload }),
        let targetType,
        UTType.fileURL.conforms(to: targetType) || UTType.url.conforms(to: targetType)
      {
        completionHandler(url, nil)
        return
      }
      _ = loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, error in
        completionHandler(data, error)
      }
    }

    open func canLoadObject(ofClass aClass: any NSItemProviderReading.Type) -> Bool {
      aClass.readableTypeIdentifiersForItemProvider.contains {
        hasItemConformingToTypeIdentifier($0)
      }
    }

    public func canLoadObject(ofClass aClass: String.Type) -> Bool {
      _ = aClass
      return hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier)
        || hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        || hasItemConformingToTypeIdentifier(UTType.text.identifier)
    }

    public func canLoadObject(ofClass aClass: URL.Type) -> Bool {
      _ = aClass
      return hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        || hasItemConformingToTypeIdentifier(UTType.url.identifier)
    }

    @discardableResult
    open func loadObject(
      ofClass aClass: any NSItemProviderReading.Type,
      completionHandler: @escaping @Sendable ((any NSItemProviderReading)?, (any Error)?) -> Void
    ) -> Progress {
      nonisolated(unsafe) let targetClass = aClass
      for typeID in aClass.readableTypeIdentifiersForItemProvider {
        if hasItemConformingToTypeIdentifier(typeID) {
          return loadDataRepresentation(forTypeIdentifier: typeID) { data, error in
            if let error {
              completionHandler(nil, error)
              return
            }
            guard let data else {
              completionHandler(nil, _ItemProviderError(message: "Empty data payload"))
              return
            }
            do {
              let object = try targetClass.object(withItemProviderData: data, typeIdentifier: typeID)
              completionHandler(object, nil)
            } catch {
              completionHandler(nil, error)
            }
          }
        }
      }
      let p = Progress(totalUnitCount: 1)
      completionHandler(
        nil,
        _ItemProviderError(message: "Cannot load object of class \(aClass)")
      )
      return p
    }

    @discardableResult
    public func loadObject(
      ofClass aClass: String.Type,
      completionHandler: @escaping @Sendable (String?, (any Error)?) -> Void
    ) -> Progress {
      _ = aClass
      if let direct = lock.withLock({ stringPayload }) {
        let p = Progress(totalUnitCount: 1)
        p.completedUnitCount = 1
        completionHandler(direct, nil)
        return p
      }
      for typeID in [
        UTType.utf8PlainText.identifier,
        UTType.plainText.identifier,
        UTType.text.identifier,
      ] {
        if hasItemConformingToTypeIdentifier(typeID) {
          return loadDataRepresentation(forTypeIdentifier: typeID) { data, error in
            if let error {
              completionHandler(nil, error)
              return
            }
            guard let data else {
              completionHandler(nil, _ItemProviderError(message: "Empty string data"))
              return
            }
            completionHandler(String(decoding: data, as: UTF8.self), nil)
          }
        }
      }
      let p = Progress(totalUnitCount: 1)
      completionHandler(nil, _ItemProviderError(message: "Cannot load String from NSItemProvider"))
      return p
    }

    @discardableResult
    public func loadObject(
      ofClass aClass: URL.Type,
      completionHandler: @escaping @Sendable (URL?, (any Error)?) -> Void
    ) -> Progress {
      _ = aClass
      if let direct = lock.withLock({ urlPayload }) {
        let p = Progress(totalUnitCount: 1)
        p.completedUnitCount = 1
        completionHandler(direct, nil)
        return p
      }
      for typeID in [UTType.fileURL.identifier, UTType.url.identifier] {
        if hasItemConformingToTypeIdentifier(typeID) {
          return loadDataRepresentation(forTypeIdentifier: typeID) { data, error in
            if let error {
              completionHandler(nil, error)
              return
            }
            guard let data else {
              completionHandler(nil, _ItemProviderError(message: "Empty URL data"))
              return
            }
            let raw = String(decoding: data, as: UTF8.self)
            completionHandler(URL(string: raw), nil)
          }
        }
      }
      let p = Progress(totalUnitCount: 1)
      completionHandler(nil, _ItemProviderError(message: "Cannot load URL from NSItemProvider"))
      return p
    }

    // MARK: - Internal helpers

    private func registerStringPayload(
      _ text: String,
      visibility: NSItemProviderRepresentationVisibility
    ) {
      lock.withLock {
        stringPayload = text
      }
      let data = Data(text.utf8)
      for typeID in [
        UTType.utf8PlainText.identifier,
        UTType.plainText.identifier,
        UTType.text.identifier,
      ] {
        registerDataRepresentation(forTypeIdentifier: typeID, visibility: visibility) { completion in
          let p = Progress(totalUnitCount: 1)
          p.completedUnitCount = 1
          completion(data, nil)
          return p
        }
        registerItem(forTypeIdentifier: typeID) { completion in
          completion(text, nil)
        }
      }
    }

    private func registerTextForType(_ text: String, typeIdentifier: String) {
      lock.withLock {
        if stringPayload == nil { stringPayload = text }
      }
      let data = Data(text.utf8)
      registerDataRepresentation(forTypeIdentifier: typeIdentifier, visibility: .all) { completion in
        let p = Progress(totalUnitCount: 1)
        p.completedUnitCount = 1
        completion(data, nil)
        return p
      }
      registerItem(forTypeIdentifier: typeIdentifier) { completion in
        completion(text, nil)
      }
    }

    private func registerURLPayload(_ url: URL) {
      lock.withLock {
        urlPayload = url
      }
      let data = Data(url.absoluteString.utf8)
      let primaryType = url.isFileURL ? UTType.fileURL.identifier : UTType.url.identifier
      registerDataRepresentation(forTypeIdentifier: primaryType, visibility: .all) { completion in
        let p = Progress(totalUnitCount: 1)
        p.completedUnitCount = 1
        completion(data, nil)
        return p
      }
      registerItem(forTypeIdentifier: primaryType) { completion in
        completion(url, nil)
      }
      if primaryType != UTType.url.identifier {
        registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) {
          completion in
          let p = Progress(totalUnitCount: 1)
          p.completedUnitCount = 1
          completion(data, nil)
          return p
        }
      }
      let ext = url.pathExtension
      if !ext.isEmpty, let extType = UTType(filenameExtension: ext) {
        registerItem(forTypeIdentifier: extType.identifier) { completion in
          completion(url, nil)
        }
      }
    }
  }
#endif

// MARK: - SwiftUI Drag & Drop Types

public enum DropOperation: Sendable, Hashable {
  case cancel
  case forbidden
  case copy
  case move
}

public struct DropProposal: Sendable, Hashable {
  public let operation: DropOperation
  public init(operation: DropOperation) {
    self.operation = operation
  }
}

public struct DropInfo: @unchecked Sendable {
  public let location: CGPoint
  private let providers: [NSItemProvider]

  public init(location: CGPoint = .zero, providers: [NSItemProvider] = []) {
    self.location = location
    self.providers = providers
  }

  public func hasItemsConforming(to contentTypes: [UTType]) -> Bool {
    !itemProviders(for: contentTypes).isEmpty
  }

  public func itemProviders(for contentTypes: [UTType]) -> [NSItemProvider] {
    guard !contentTypes.isEmpty else { return [] }
    return providers.filter { provider in
      contentTypes.contains { type in
        provider.hasItemConformingToTypeIdentifier(type.identifier)
      }
    }
  }

  @_disfavoredOverload
  public func hasItemsConforming(to contentTypes: [String]) -> Bool {
    !itemProviders(for: contentTypes).isEmpty
  }

  @_disfavoredOverload
  public func itemProviders(for contentTypes: [String]) -> [NSItemProvider] {
    guard !contentTypes.isEmpty else { return [] }
    return providers.filter { provider in
      contentTypes.contains { typeID in
        provider.hasItemConformingToTypeIdentifier(typeID)
      }
    }
  }
}

public protocol DropDelegate {
  func validateDrop(info: DropInfo) -> Bool
  func performDrop(info: DropInfo) -> Bool
  func dropEntered(info: DropInfo)
  func dropUpdated(info: DropInfo) -> DropProposal?
  func dropExited(info: DropInfo)
}

public extension DropDelegate {
  func validateDrop(info: DropInfo) -> Bool { true }
  func dropEntered(info: DropInfo) {}
  func dropUpdated(info: DropInfo) -> DropProposal? { nil }
  func dropExited(info: DropInfo) {}
}

public struct DragConfiguration: Sendable, Hashable {
  public struct Operations: Sendable, Hashable {
    public var allowCopy: Bool
    public var allowMove: Bool
    public var allowDelete: Bool
    public init(allowCopy: Bool = true, allowMove: Bool = true, allowDelete: Bool = false) {
      self.allowCopy = allowCopy
      self.allowMove = allowMove
      self.allowDelete = allowDelete
    }
  }
  public var operationsWithinApp: Operations
  public var operationsOutsideApp: Operations
  public init(
    operationsWithinApp: Operations = Operations(),
    operationsOutsideApp: Operations = Operations()
  ) {
    self.operationsWithinApp = operationsWithinApp
    self.operationsOutsideApp = operationsOutsideApp
  }
}

public struct DragSession: Sendable {
  public enum Phase: Sendable, Hashable {
    case initial
    case active
    case ended
  }
  public let phase: Phase
  public let location: CGPoint
  public init(phase: Phase = .ended, location: CGPoint = .zero) {
    self.phase = phase
    self.location = location
  }
}

public struct DropSession: Sendable {
  public enum Phase: Sendable, Hashable {
    case entering
    case active
    case exiting
    case ended
  }
  public let phase: Phase
  public let location: CGPoint
  public let size: CGSize
  public init(phase: Phase = .ended, location: CGPoint = .zero, size: CGSize = .zero) {
    self.phase = phase
    self.location = location
    self.size = size
  }
}

// MARK: - Active Drag Preview Descriptor

public struct ActiveDragPreview {
  public let id: UInt64
  public let view: AnyView
  public let environment: EnvironmentValues
  public let location: Point
  public let grabOffset: Point

  public init(
    id: UInt64,
    view: AnyView,
    environment: EnvironmentValues,
    location: Point,
    grabOffset: Point
  ) {
    self.id = id
    self.view = view
    self.environment = environment
    self.location = location
    self.grabOffset = grabOffset
  }
}

// MARK: - Closure-backed DropDelegate adapter

private struct _ClosureDropDelegate: DropDelegate {
  let supportedTypeIdentifiers: [String]
  let isTargeted: Binding<Bool>?
  let perform: ([NSItemProvider], CGPoint) -> Bool

  func validateDrop(info: DropInfo) -> Bool {
    info.hasItemsConforming(to: supportedTypeIdentifiers)
  }

  func dropEntered(info: DropInfo) {
    if isTargeted?.wrappedValue != true {
      isTargeted?.wrappedValue = true
    }
  }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    DropProposal(operation: .copy)
  }

  func dropExited(info: DropInfo) {
    if isTargeted?.wrappedValue != false {
      isTargeted?.wrappedValue = false
    }
  }

  func performDrop(info: DropInfo) -> Bool {
    if isTargeted?.wrappedValue != false {
      isTargeted?.wrappedValue = false
    }
    let providers = info.itemProviders(for: supportedTypeIdentifiers)
    guard !providers.isEmpty else { return false }
    return perform(providers, info.location)
  }
}

// MARK: - Primitive Drag & Drop Modifier Views

private struct _OnDragView<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let data: () -> NSItemProvider
  let preview: AnyView
  var body: Never { fatalError("_OnDragView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    let env = EnvironmentValues.current
    var element = _render(content, path: path)
    element.dragSource = Element.DragSourceConfig(
      provider: data,
      preview: preview,
      environment: env
    )
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}

extension _OnDragView: SingleCollectionElement where Content: SingleCollectionElement {}

private struct _OnDropView<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let supportedTypeIdentifiers: [String]
  let delegate: any DropDelegate
  var body: Never { fatalError("_OnDropView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    var element = _render(content, path: path)
    element.dropTargets.append(
      Element.DropTargetConfig(
        supportedTypeIdentifiers: supportedTypeIdentifiers,
        delegate: delegate
      )
    )
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}

extension _OnDropView: SingleCollectionElement where Content: SingleCollectionElement {}

private struct _OnDragSessionUpdatedView<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let action: (DragSession) -> Void
  var body: Never { fatalError("_OnDragSessionUpdatedView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    var element = _render(content, path: path)
    if let existing = element.dragSessionUpdatedAction {
      let next = action
      element.dragSessionUpdatedAction = { session in
        existing(session)
        next(session)
      }
    } else {
      element.dragSessionUpdatedAction = action
    }
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}

extension _OnDragSessionUpdatedView: SingleCollectionElement where Content: SingleCollectionElement {}

private struct _OnDropSessionUpdatedView<Content: View>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let action: (DropSession) -> Void
  var body: Never { fatalError("_OnDropSessionUpdatedView is primitive") }

  func _makeElement(path: ViewPath) -> Element {
    var element = _render(content, path: path)
    if let existing = element.dropSessionUpdatedAction {
      let next = action
      element.dropSessionUpdatedAction = { session in
        existing(session)
        next(session)
      }
    } else {
      element.dropSessionUpdatedAction = action
    }
    element.markExternallyTransformedIfEvaluated()
    return element
  }
}

extension _OnDropSessionUpdatedView: SingleCollectionElement where Content: SingleCollectionElement {}

// MARK: - View Drag & Drop Modifiers

extension View {
  public func onDrag(_ data: @escaping () -> NSItemProvider) -> some View {
    _OnDragView(content: self, data: data, preview: AnyView(self))
  }

  public func onDrag<V: View>(
    _ data: @escaping () -> NSItemProvider,
    @ViewBuilder preview: () -> V
  ) -> some View {
    _OnDragView(content: self, data: data, preview: AnyView(preview()))
  }

  public func onDrop(
    of supportedContentTypes: [UTType],
    delegate: any DropDelegate
  ) -> some View {
    _OnDropView(
      content: self,
      supportedTypeIdentifiers: supportedContentTypes.map(\.identifier),
      delegate: delegate
    )
  }

  @_disfavoredOverload
  public func onDrop(
    of supportedTypes: [String],
    delegate: any DropDelegate
  ) -> some View {
    _OnDropView(
      content: self,
      supportedTypeIdentifiers: supportedTypes,
      delegate: delegate
    )
  }

  public func onDrop(
    of supportedContentTypes: [UTType],
    isTargeted: Binding<Bool>?,
    perform action: @escaping ([NSItemProvider]) -> Bool
  ) -> some View {
    onDrop(
      of: supportedContentTypes,
      delegate: _ClosureDropDelegate(
        supportedTypeIdentifiers: supportedContentTypes.map(\.identifier),
        isTargeted: isTargeted,
        perform: { providers, _ in action(providers) }
      )
    )
  }

  @_disfavoredOverload
  public func onDrop(
    of supportedTypes: [String],
    isTargeted: Binding<Bool>?,
    perform action: @escaping ([NSItemProvider]) -> Bool
  ) -> some View {
    onDrop(
      of: supportedTypes,
      delegate: _ClosureDropDelegate(
        supportedTypeIdentifiers: supportedTypes,
        isTargeted: isTargeted,
        perform: { providers, _ in action(providers) }
      )
    )
  }

  public func onDrop(
    of supportedContentTypes: [UTType],
    isTargeted: Binding<Bool>?,
    perform action: @escaping ([NSItemProvider], CGPoint) -> Bool
  ) -> some View {
    onDrop(
      of: supportedContentTypes,
      delegate: _ClosureDropDelegate(
        supportedTypeIdentifiers: supportedContentTypes.map(\.identifier),
        isTargeted: isTargeted,
        perform: action
      )
    )
  }

  @_disfavoredOverload
  public func onDrop(
    of supportedTypes: [String],
    isTargeted: Binding<Bool>?,
    perform action: @escaping ([NSItemProvider], CGPoint) -> Bool
  ) -> some View {
    onDrop(
      of: supportedTypes,
      delegate: _ClosureDropDelegate(
        supportedTypeIdentifiers: supportedTypes,
        isTargeted: isTargeted,
        perform: action
      )
    )
  }

  public func dragConfiguration(_ configuration: DragConfiguration) -> some View { self }

  public func onDragSessionUpdated(_ action: @escaping (DragSession) -> Void) -> some View {
    _OnDragSessionUpdatedView(content: self, action: action)
  }

  public func onDropSessionUpdated(_ action: @escaping (DropSession) -> Void) -> some View {
    _OnDropSessionUpdatedView(content: self, action: action)
  }
}
