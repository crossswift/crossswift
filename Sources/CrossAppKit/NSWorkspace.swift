import func CrossSwiftUIRuntime.defaultApplicationIdentifier
import Foundation
import NativeAPI
#if !os(macOS)
  import UniformTypeIdentifiers
#endif
#if canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

open class NSRunningApplication: NSObject, @unchecked Sendable {
  public struct ActivationOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let activateAllWindows = ActivationOptions(rawValue: 1 << 0)
    public static let activateIgnoringOtherApps = ActivationOptions(rawValue: 1 << 1)
  }

  public let processIdentifier: Int32
  public let bundleIdentifier: String?
  public let bundleURL: URL?
  public let executableURL: URL?
  public let localizedName: String?
  public private(set) var isTerminated: Bool = false
  public private(set) var isHidden: Bool = false
  public var isActive: Bool {
    #if os(Windows)
      return Int32(_Win32AppKit.frontmostPID()) == processIdentifier
    #else
      return false
    #endif
  }
  public var activationPolicy: NSApplication.ActivationPolicy { .regular }

  public var icon: NSImage? {
    guard let path = executableURL?.path ?? bundleURL?.path else { return nil }
    return NSWorkspace.shared.icon(forFile: path)
  }

  public init(
    processIdentifier: Int32,
    bundleIdentifier: String?,
    bundleURL: URL?,
    executableURL: URL?,
    localizedName: String?
  ) {
    self.processIdentifier = processIdentifier
    self.bundleIdentifier = bundleIdentifier
    self.bundleURL = bundleURL
    self.executableURL = executableURL
    self.localizedName = localizedName
    super.init()
  }

  public convenience init?(processIdentifier pid: Int32) {
    guard pid > 0 else { return nil }
    #if os(Windows)
      guard let info = _Win32AppKit.processInfo(pid: UInt32(pid)), !info.exePath.isEmpty else {
        return nil
      }
      let exePath = info.exePath
      let url = URL(fileURLWithPath: exePath)
      let stem = url.deletingPathExtension().lastPathComponent
      let winTitle = info.title
      let id = exePath.lowercased()
      self.init(
        processIdentifier: pid,
        bundleIdentifier: id,
        bundleURL: url,
        executableURL: url,
        localizedName: stem.isEmpty ? (winTitle.isEmpty ? "Application" : winTitle) : stem
      )
    #elseif os(Linux)
      let exeLink = "/proc/\(pid)/exe"
      var buf = [CChar](repeating: 0, count: 1024)
      let len = readlink(exeLink, &buf, buf.count - 1)
      let exePath: String? = len > 0 ? String(cString: buf) : nil
      let comm = (try? String(contentsOfFile: "/proc/\(pid)/comm", encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard exePath != nil || (comm != nil && !comm!.isEmpty) else { return nil }
      let exeURL = exePath.map { URL(fileURLWithPath: $0) }
      let name = comm ?? exeURL?.lastPathComponent ?? "Process \(pid)"
      self.init(
        processIdentifier: pid,
        bundleIdentifier: exePath?.lowercased() ?? "pid.\(pid)",
        bundleURL: exeURL,
        executableURL: exeURL,
        localizedName: name
      )
    #else
      self.init(
        processIdentifier: pid,
        bundleIdentifier: "pid.\(pid)",
        bundleURL: nil,
        executableURL: nil,
        localizedName: "Process \(pid)"
      )
    #endif
  }

  public static var current: NSRunningApplication {
    #if os(Windows)
      let winPID = Int32(_Win32AppKit.currentPID())
      if let app = NSRunningApplication(processIdentifier: winPID) { return app }
    #endif
    let fallbackPID = ProcessInfo.processInfo.processIdentifier
    let executableStem = Bundle.main.executableURL?.deletingPathExtension().lastPathComponent
    let processName = ProcessInfo.processInfo.processName
    let resolvedName = (Bundle.main.infoDictionary?["CFBundleName"] as? String)
      ?? executableStem
      ?? (processName.isEmpty ? "CrossSwiftApp" : processName)
    let fallbackBundleID = defaultApplicationIdentifier(for: resolvedName)
    return NSRunningApplication(
      processIdentifier: fallbackPID,
      bundleIdentifier: Bundle.main.bundleIdentifier ?? fallbackBundleID,
      bundleURL: Bundle.main.bundleURL,
      executableURL: Bundle.main.executableURL,
      localizedName: resolvedName
    )
  }

  public static func runningApplications(withBundleIdentifier bundleIdentifier: String) -> [NSRunningApplication] {
    let target = bundleIdentifier.lowercased()
    return NSWorkspace.shared.runningApplications.filter {
      $0.bundleIdentifier?.lowercased() == target
    }
  }

  @discardableResult
  public func activate(options: ActivationOptions = []) -> Bool {
    #if os(Windows)
      return _Win32AppKit.activatePID(UInt32(processIdentifier))
    #else
      return true
    #endif
  }

  @discardableResult
  public func activate(from application: NSRunningApplication, options: ActivationOptions = []) -> Bool {
    activate(options: options)
  }

  @discardableResult
  public func hide() -> Bool {
    isHidden = true
    #if os(Windows)
      return _Win32AppKit.hidePID(UInt32(processIdentifier))
    #else
      return true
    #endif
  }

  @discardableResult
  public func unhide() -> Bool {
    isHidden = false
    return activate()
  }

  @discardableResult
  public func terminate() -> Bool {
    #if os(Windows)
      let ok = _Win32AppKit.terminatePID(UInt32(processIdentifier), force: false)
      if ok { isTerminated = true }
      return ok
    #elseif os(Linux)
      let ok = kill(pid_t(processIdentifier), SIGTERM) == 0
      if ok { isTerminated = true }
      return ok
    #else
      return false
    #endif
  }

  @discardableResult
  public func forceTerminate() -> Bool {
    #if os(Windows)
      let ok = _Win32AppKit.terminatePID(UInt32(processIdentifier), force: true)
      if ok { isTerminated = true }
      return ok
    #elseif os(Linux)
      let ok = kill(pid_t(processIdentifier), SIGKILL) == 0
      if ok { isTerminated = true }
      return ok
    #else
      return false
    #endif
  }
}

open class NSWorkspace: NSObject, @unchecked Sendable {
  open class OpenConfiguration: NSObject, @unchecked Sendable {
    public var activates: Bool = true
    public var addsToRecentItems: Bool = true
    public var createsNewApplicationInstance: Bool = false
    public var allowsRunningApplicationSubstitution: Bool = true
    public var arguments: [String] = []
    public var environment: [String: String] = [:]
    public override init() { super.init() }
  }

  public static let didLaunchApplicationNotification = Notification.Name("NSWorkspaceDidLaunchApplicationNotification")
  public static let didTerminateApplicationNotification = Notification.Name("NSWorkspaceDidTerminateApplicationNotification")
  public static let didActivateApplicationNotification = Notification.Name("NSWorkspaceDidActivateApplicationNotification")
  public static let didDeactivateApplicationNotification = Notification.Name("NSWorkspaceDidDeactivateApplicationNotification")
  public static let didWakeNotification = Notification.Name("NSWorkspaceDidWakeNotification")
  public static let willSleepNotification = Notification.Name("NSWorkspaceWillSleepNotification")
  public static let activeSpaceDidChangeNotification = Notification.Name("NSWorkspaceActiveSpaceDidChangeNotification")
  public static let sessionDidResignActiveNotification = Notification.Name("NSWorkspaceSessionDidResignActiveNotification")
  public static let sessionDidBecomeActiveNotification = Notification.Name("NSWorkspaceSessionDidBecomeActiveNotification")
  public static let applicationUserInfoKey = "NSWorkspaceApplicationKey"

  public static let shared = NSWorkspace()

  public let notificationCenter = NotificationCenter()

  public var accessibilityDisplayShouldReduceMotion: Bool { false }
  public var isVoiceOverEnabled: Bool { false }

  public var frontmostApplication: NSRunningApplication? {
    #if os(Windows)
      let pid = Int32(_Win32AppKit.frontmostRealPID())
      guard pid > 0 else { return nil }
      return NSRunningApplication(processIdentifier: pid)
    #else
      return nil
    #endif
  }

  public var menuBarOwningApplication: NSRunningApplication? {
    frontmostApplication
  }

  public var runningApplications: [NSRunningApplication] {
    #if os(Windows)
      let pids = _Win32AppKit.enumGUIPids()
      return pids.compactMap { NSRunningApplication(processIdentifier: Int32($0)) }
    #elseif os(Linux)
      guard let entries = try? FileManager.default.contentsOfDirectory(atPath: "/proc") else {
        return [NSRunningApplication.current]
      }
      var result: [NSRunningApplication] = []
      for name in entries {
        guard let pid = Int32(name), pid > 0 else { continue }
        if let app = NSRunningApplication(processIdentifier: pid) {
          result.append(app)
        }
      }
      return result
    #else
      return []
    #endif
  }

  @discardableResult
  public func open(_ url: URL) -> Bool {
    if url.isFileURL {
      return NativeAPI.FileManager.shared.openPath(url.path)
    }
    return NativeAPI.UrlOpener.shared.open(url.absoluteString).success
  }

  public func open(
    _ urls: [URL],
    withApplicationAt applicationURL: URL,
    configuration: OpenConfiguration,
    completionHandler: ((NSRunningApplication?, (any Error)?) -> Void)? = nil
  ) {
    #if os(Windows)
      let appPath = applicationURL.path
      if urls.isEmpty {
        let ok = NativeAPI.FileManager.shared.openPath(appPath)
        completionHandler?(ok ? frontmostApplication : nil, nil)
      } else {
        var ok = true
        for u in urls {
          let arg = u.isFileURL ? u.path : u.absoluteString
          if !_Win32AppKit.openWithApp(appPath, argument: arg) { ok = false }
        }
        completionHandler?(ok ? frontmostApplication : nil, nil)
      }
    #elseif os(Linux)
      let proc = Process()
      proc.executableURL = applicationURL
      proc.arguments = configuration.arguments + urls.map { $0.isFileURL ? $0.path : $0.absoluteString }
      do {
        try proc.run()
        completionHandler?(NSRunningApplication(processIdentifier: proc.processIdentifier), nil)
      } catch {
        completionHandler?(nil, error)
      }
    #else
      completionHandler?(nil, nil)
    #endif
  }

  public func open(
    _ url: URL,
    configuration: OpenConfiguration,
    completionHandler: ((NSRunningApplication?, (any Error)?) -> Void)? = nil
  ) {
    let ok = open(url)
    completionHandler?(ok ? frontmostApplication : nil, ok ? nil : NSError(domain: "CrossAppKit", code: 1))
  }

  @discardableResult
  public func open(_ url: URL, configuration: OpenConfiguration) async throws -> NSRunningApplication {
    guard open(url) else {
      throw NSError(domain: "CrossAppKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to open URL"])
    }
    return frontmostApplication ?? NSRunningApplication.current
  }

  @discardableResult
  public func open(
    _ urls: [URL],
    withApplicationAt applicationURL: URL,
    configuration: OpenConfiguration
  ) async throws -> NSRunningApplication {
    #if os(Windows)
      let appPath = applicationURL.path
      if urls.isEmpty {
        guard NativeAPI.FileManager.shared.openPath(appPath) else {
          throw NSError(domain: "CrossAppKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to launch application"])
        }
      } else {
        for u in urls {
          let arg = u.isFileURL ? u.path : u.absoluteString
          guard _Win32AppKit.openWithApp(appPath, argument: arg) else {
            throw NSError(domain: "CrossAppKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to open URL with application"])
          }
        }
      }
      return frontmostApplication ?? NSRunningApplication.current
    #else
      return NSRunningApplication.current
    #endif
  }

  public func openApplication(
    at applicationURL: URL,
    configuration: OpenConfiguration,
    completionHandler: ((NSRunningApplication?, (any Error)?) -> Void)? = nil
  ) {
    let ok = open(applicationURL)
    completionHandler?(ok ? frontmostApplication : nil, ok ? nil : NSError(domain: "CrossAppKit", code: 1))
  }

  @discardableResult
  public func openApplication(
    at applicationURL: URL,
    configuration: OpenConfiguration
  ) async throws -> NSRunningApplication {
    guard open(applicationURL) else {
      throw NSError(domain: "CrossAppKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to open application"])
    }
    return frontmostApplication ?? NSRunningApplication.current
  }

  public func activateFileViewerSelecting(_ fileURLs: [URL]) {
    guard let first = fileURLs.first else { return }
    _ = NativeAPI.FileManager.shared.reveal(first.path)
  }

  public func selectFile(_ fullPath: String?, inFileViewerRootedAtPath rootFullPath: String) -> Bool {
    guard let fullPath else { return false }
    return NativeAPI.FileManager.shared.reveal(fullPath)
  }

  public func urlForApplication(withBundleIdentifier bundleIdentifier: String) -> URL? {
    if FileManager.default.fileExists(atPath: bundleIdentifier) {
      return URL(fileURLWithPath: bundleIdentifier)
    }
    return nil
  }

  public func urlForApplication(toOpen url: URL) -> URL? {
    nil
  }

  public func urlsForApplications(toOpen url: URL) -> [URL] {
    []
  }

  #if !os(macOS)
    public func urlForApplication(toOpen contentType: UTType) -> URL? { nil }
    public func urlsForApplications(toOpen contentType: UTType) -> [URL] { [] }
  #endif

  public func icon(forFile fullPath: String) -> NSImage {
    #if os(Windows)
      if let data = _Win32AppKit.fileIconPNG(path: fullPath, sizePx: 64),
        let img = NSImage(data: data)
      {
        img.size = NSSize(width: 32, height: 32)
        return img
      }
    #elseif os(Linux)
      if let iconPath = Self.resolveLinuxFreedesktopIconPath(forFile: fullPath),
        let img = NSImage(contentsOfFile: iconPath)
      {
        img.size = NSSize(width: 32, height: 32)
        return img
      }
    #endif
    return NSImage(size: NSSize(width: 32, height: 32))
  }

  #if os(Linux)
    private static func resolveLinuxFreedesktopIconPath(forFile fullPath: String) -> String? {
      let fm = FileManager.default
      var iconNames: [String] = []
      if fullPath.hasSuffix(".desktop"),
        let text = try? String(contentsOfFile: fullPath, encoding: .utf8)
      {
        var inDesktopEntry = false
        for rawLine in text.split(whereSeparator: \.isNewline) {
          let line = rawLine.trimmingCharacters(in: .whitespaces)
          if line.hasPrefix("[") {
            inDesktopEntry = (line == "[Desktop Entry]")
            continue
          }
          if inDesktopEntry, line.hasPrefix("Icon=") {
            let val = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if !val.isEmpty {
              if val.hasPrefix("/"), fm.fileExists(atPath: val) { return val }
              iconNames.append(val)
              break
            }
          }
        }
      }

      if iconNames.isEmpty {
        var isDir = false
        if fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir {
          iconNames = ["folder", "inode-directory"]
        } else {
          let ext = URL(fileURLWithPath: fullPath).pathExtension.lowercased()
          switch ext {
          case "png", "jpg", "jpeg", "gif", "webp", "bmp", "svg":
            iconNames = ["image-x-generic"]
          case "mp3", "wav", "flac", "ogg", "m4a", "aac":
            iconNames = ["audio-x-generic"]
          case "mp4", "mkv", "mov", "avi", "webm":
            iconNames = ["video-x-generic"]
          case "pdf":
            iconNames = ["application-pdf", "x-office-document"]
          case "zip", "tar", "gz", "xz", "7z", "bz2", "zst":
            iconNames = ["package-x-generic", "application-x-archive"]
          case "txt", "md", "swift", "c", "cpp", "h", "py", "js", "ts", "json", "yaml", "yml", "xml", "html", "css", "sh":
            iconNames = ["text-x-generic"]
          default:
            if fm.isExecutableFile(atPath: fullPath) {
              iconNames = ["application-x-executable", "application-octet-stream"]
            } else {
              iconNames = ["application-octet-stream", "text-x-generic"]
            }
          }
        }
      }

      let home = fm.homeDirectoryForCurrentUser.path
      let themeRoots = [
        "\(home)/.local/share/icons/hicolor",
        "/usr/share/icons/Adwaita",
        "/usr/share/icons/hicolor",
        "/usr/share/icons/Papirus",
      ]
      let sizes = ["64x64", "48x48", "32x32", "128x128"]
      let categories = ["apps", "mimetypes", "places", "devices"]

      for name in iconNames {
        for root in themeRoots {
          for size in sizes {
            for cat in categories {
              let png = "\(root)/\(size)/\(cat)/\(name).png"
              if fm.fileExists(atPath: png) { return png }
            }
          }
        }
        let pixmap = "/usr/share/pixmaps/\(name).png"
        if fm.fileExists(atPath: pixmap) { return pixmap }
      }
      return nil
    }
  #endif

  #if !os(macOS)
    public func icon(for contentType: UTType) -> NSImage {
      if let ext = contentType.preferredFilenameExtension {
        return icon(forFile: "dummy.\(ext)")
      }
      return NSImage(size: NSSize(width: 32, height: 32))
    }
  #endif

  public func unmountAndEjectDevice(at url: URL) throws {}

  #if !os(macOS)
    public func observe<Value>(
      _ keyPath: KeyPath<NSWorkspace, Value>,
      options: NSKeyValueObservingOptions = [],
      changeHandler: @escaping @Sendable (NSWorkspace, NSKeyValueObservedChange<Value>) -> Void
    ) -> NSKeyValueObservation {
      if options.contains(.initial) {
        changeHandler(self, NSKeyValueObservedChange<Value>())
      }
      return NSKeyValueObservation {}
    }
  #endif
}
