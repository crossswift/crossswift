import Foundation
import NativeAPI

public final class SMAppService: @unchecked Sendable {
  public enum Status: Int, Sendable {
    case notRegistered = 0
    case enabled = 1
    case requiresApproval = 2
    case notFound = 3
  }

  public static let mainApp = SMAppService()

  private static let ioErrorCode = 5 // POSIX EIO

  public var status: Status {
    guard let item = makeLoginItem() else { return .notRegistered }
    defer { item.dispose() }
    return item.isEnabled ? .enabled : .notRegistered
  }

  public func register() throws {
    let exe = Bundle.main.executableURL?.path ?? CommandLine.arguments.first ?? ""
    guard !exe.isEmpty else { return }
    guard let item = makeLoginItem() else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Self.ioErrorCode)
    }
    defer { item.dispose() }
    #if os(Windows)
      _ = item.setProgram(exe, arguments: ["--background"])
    #else
      _ = item.setProgram(exe, arguments: [])
    #endif
    if !item.enable() {
      throw NSError(domain: NSPOSIXErrorDomain, code: Self.ioErrorCode)
    }
  }

  public func unregister() throws {
    guard let item = makeLoginItem() else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Self.ioErrorCode)
    }
    defer { item.dispose() }
    if !item.disable() {
      throw NSError(domain: NSPOSIXErrorDomain, code: Self.ioErrorCode)
    }
  }

  private func makeLoginItem() -> NativeAPI.LaunchAtLogin? {
    NativeAPI.LaunchAtLogin.createWithIdAndDisplayName(loginItemId, displayName: appName)
  }

  private var loginItemId: String {
    #if os(Linux)
      return (Bundle.main.bundleIdentifier ?? appName)
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: " ", with: "-")
    #else
      return appName
    #endif
  }

  private var appName: String {
    (Bundle.main.infoDictionary?["CFBundleName"] as? String)
      ?? Bundle.main.executableURL?.deletingPathExtension().lastPathComponent
      ?? ProcessInfo.processInfo.processName
  }
}
