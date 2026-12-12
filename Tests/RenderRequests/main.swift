import CrossSwiftUIRuntime
import Foundation

/// Mimic the desktop backend's single pending callback on the main queue.
@MainActor
private final class QueueBackend: NativeNodeBackend {
  private let inner = FakeNativeBackend()
  private var pending: (() -> Void)?
  var requests = 0
  var wakeups = 0
  var environment: EnvironmentValues { inner.environment }

  func requestRender(_ render: @escaping () -> Void) -> Bool {
    requests += 1
    let scheduled = pending != nil
    pending = render
    if scheduled { return true }
    DispatchQueue.main.async {
      self.wakeups += 1
      let callback = self.pending
      self.pending = nil
      callback?()
    }
    return true
  }

  func apply(_ mutations: [NativeMutation]) { inner.apply(mutations) }
  func batchSetFrames(_ frames: [(NativeNodeID, Rect)]) { inner.batchSetFrames(frames) }
  func setScrollContentSize(_ id: NativeNodeID, size: Size) {
    inner.setScrollContentSize(id, size: size)
  }

  var onTap: ((NativeNodeID) -> Void)?
  var onLinkTap: ((NativeNodeID, Int) -> Void)?
  var onHover: ((NativeNodeID, Bool) -> Void)?
  var onSecondaryTap: ((NativeNodeID, Point) -> Void)?
  var onDrag: ((NativeNodeID, Int, Point, Point) -> Void)?
  var onRawPointer: ((PointerEvent) -> Void)?
  var onNodeSizeChanged: ((NativeNodeID, Size) -> Void)?
  var onTextChanged: ((NativeNodeID, String) -> Void)?
  var onFocusChanged: ((NativeNodeID, Bool) -> Void)?
  var onSubmit: ((NativeNodeID) -> Void)?
  var onPopupDismiss: ((NativeNodeID) -> Void)?
  var onBoolChanged: ((NativeNodeID, Bool) -> Void)?
  var onDoubleChanged: ((NativeNodeID, Double) -> Void)?
  var onIntChanged: ((NativeNodeID, Int) -> Void)?
  var onScrollGeometryChanged: ((NativeNodeID, Point, Size, Size) -> Void)?
  var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)?
  var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)?
  var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)?
}

@main
struct RenderRequests {
  @MainActor
  static func main() async {
    let backend = QueueBackend()
    let renderer = NativeRenderer(backend: backend, root: AnyView(Text("Stable")))
    renderer.mount()
    defer { renderer.unmount() }
    for _ in 0..<12 {
      let requests = backend.requests
      let wakeups = backend.wakeups
      let start = DispatchTime.now().uptimeNanoseconds
      for _ in 0..<10_000 { renderer.setNeedsRender() }
      let end = DispatchTime.now().uptimeNanoseconds
      await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
      }
      precondition(backend.wakeups == wakeups + 1)
      print(backend.requests - requests, backend.wakeups - wakeups, Double(end - start) / 1e6)
    }
  }
}
