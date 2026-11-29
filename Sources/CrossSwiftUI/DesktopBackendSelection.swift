import Foundation
import SwiftUIRuntime

/// Centralized selection policy for desktop backends on Linux.
///
/// Windows unconditionally uses the pure-native **WinUI 3** backend. On Linux,
/// pure-native **GTK 4** is the default whenever `CROSS_SWIFTUI_BACKEND` is
/// unset, empty, or set to `"default"` / `"auto"` / `"native"`. Set
/// `CROSS_SWIFTUI_BACKEND=legacy` (or `"gtk3"` / `"cairo"`) on Linux to opt out
/// to the legacy GTK 3/Cairo drawing backend.
enum DesktopBackendSelection {
  enum Mode: Equatable {
    case defaultNative
    case explicitNative
    case legacy
  }

  private static let warningLock = NSLock()
  nonisolated(unsafe) private static var didWarnFallback = false
  nonisolated(unsafe) static var overrideModeForTesting: Mode?

  static func withBackendMode<T>(_ mode: Mode?, perform body: () throws -> T) rethrows -> T {
    let previous = overrideModeForTesting
    overrideModeForTesting = mode
    defer { overrideModeForTesting = previous }
    return try body()
  }

  static func withBackendMode<T>(
    _ mode: Mode?,
    perform body: () async throws -> T
  ) async rethrows -> T {
    let previous = overrideModeForTesting
    overrideModeForTesting = mode
    defer { overrideModeForTesting = previous }
    return try await body()
  }

  static var rawValue: String? {
    guard let raw = ProcessInfo.processInfo.environment["CROSS_SWIFTUI_BACKEND"]?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased(),
      !raw.isEmpty
    else {
      return nil
    }
    return raw
  }

  #if os(Linux) && !CROSS_SWIFTUI_HARMONY
    static var linuxMode: Mode {
      if let override = overrideModeForTesting {
        return override
      }
      switch rawValue {
      case nil, "default", "auto", "native":
        return .defaultNative
      case "gtk4":
        return .explicitNative
      case "legacy", "gtk3", "cairo", "linux-drawing", "drawing":
        return .legacy
      default:
        return .defaultNative
      }
    }

    static var requiresGTK4: Bool {
      linuxMode == .explicitNative
    }

    @MainActor
    static var prefersGTK4: Bool {
      switch linuxMode {
      case .legacy:
        return false
      case .explicitNative:
        return true
      case .defaultNative:
        if GTK4Backend.isAvailable {
          return true
        }
        warnFallbackOnce(
          backend: "GTK 4",
          fallback: "legacy GTK 3/Cairo drawing",
          reason: GTK4Backend.lastError,
          hint: "Run scripts/build-gtk4.sh or set CROSS_SWIFTUI_BACKEND=legacy to silence."
        )
        return false
      }
    }
  #endif

  static func warnFallbackOnce(backend: String, fallback: String, reason: String, hint: String) {
    warningLock.lock()
    let shouldPrint = !didWarnFallback
    didWarnFallback = true
    warningLock.unlock()
    guard shouldPrint else { return }
    let detail = reason.isEmpty ? "host binary not available" : reason
    let msg = "[CrossSwiftUI] Default \(backend) backend unavailable (\(detail)); falling back to \(fallback). \(hint)\n"
    if let data = msg.data(using: .utf8) {
      FileHandle.standardError.write(data)
    }
  }
}

/// Shared host-scoped registry for active `NSViewRepresentable` / `UIViewRepresentable`
/// mounted views, keyed by host identity and view path.
internal final class ActiveHostMountRegistry<Host: AnyObject>: @unchecked Sendable {
  nonisolated(unsafe) weak var currentHostingView: Host?
  @MainActor var mountsByHost: [ObjectIdentifier: [AnyHashable: any _HostedViewMount]] = [:]

  @MainActor func mount(for host: Host?, key: AnyHashable?) -> (any _HostedViewMount)? {
    guard let host, let key else { return nil }
    return mountsByHost[ObjectIdentifier(host)]?[key]
  }

  @MainActor func setMount(_ mount: any _HostedViewMount, for host: Host?, key: AnyHashable?) {
    guard let host, let key else { return }
    mountsByHost[ObjectIdentifier(host), default: [:]][key] = mount
  }

  @MainActor func removeMount(for host: Host?, key: AnyHashable?) {
    guard let host, let key else { return }
    let id = ObjectIdentifier(host)
    mountsByHost[id]?.removeValue(forKey: key)
    if mountsByHost[id]?.isEmpty == true {
      mountsByHost.removeValue(forKey: id)
    }
  }

  @MainActor func removeAllMounts(for host: Host) {
    mountsByHost.removeValue(forKey: ObjectIdentifier(host))
  }
}
