#if CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
import CrossSwiftUIRuntime

#if CROSS_SWIFTUI_ESSENTIALS
  protocol _HostedViewMount: AnyObject {
    func dismantle()
  }

  struct _HostedMaterialSurface {
    let fillColor: CrossSwiftUIRuntime.Color
    let borderColor: CrossSwiftUIRuntime.Color
    let cornerRadius: Double
  }

  protocol _HostedViewBackendBridge: AnyObject {
    func createMount(frame: CGRect) -> any _HostedViewMount
    func updateMount(_ mount: any _HostedViewMount, frame: CGRect)
    func materialSurface() -> _HostedMaterialSurface?
  }

  extension _HostedViewBackendBridge {
    func materialSurface() -> _HostedMaterialSurface? { nil }
  }

  internal final class _HeadlessRenderBackend: RenderBackend {
    var tapHandler: ((NodeID) -> Void)?
    var transactionHandler: ((() -> Void) -> Void)?
    var animationTickHandler: (() -> Bool)?
    var environment = EnvironmentValues()
    var needsRenderCommands: Bool { false }
    func perform(_ commands: [RenderCommand]) {}
    func didRender(_ root: Element) {}
  }
#endif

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
