import Foundation
import CrossSwiftUIRuntime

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
