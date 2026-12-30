import Foundation
import NativeAPI

extension DesktopShapeProbe {
  static func configureCaptureBackend() throws {
    guard let value = ProcessInfo.processInfo.environment["PARITY_VIEW_BACKEND"] else { return }
    let backend: NativeAPI.ViewBackend
    switch value.lowercased() {
    case "winui3": backend = .winUi3
    case "native": backend = .native
    default: throw CaptureError.invalidArguments("PARITY_VIEW_BACKEND must be winui3 or native")
    }
    guard NativeAPI.View.setDefaultBackend(backend) else {
      throw CaptureError.invalidArguments("Requested backend is unavailable: " + value)
    }
  }

  static func hostScale(_ window: NativeAPI.Window) throws -> Double {
    let scale = window.scaleFactor
    guard scale.isFinite, scale > 0 else { throw CaptureError.wrongSize }
    return scale
  }

  // NativeAPI callbacks are delivered on the UI loop driven by this probe.
  // A frame request is a readiness hint. The returned image is checked separately.
  private static func waitForFrame(_ view: NativeAPI.View) {
    let support = view.getFeatureSupport(.frameNotification)
    guard support == .native || support == .approximate else { return }
    var completed: UInt64?
    let listener = view.addListener { event in
      if case .frameNotification(_, let id, _, _, _, _, _) = event { completed = id }
    }
    defer { _ = view.removeListener(listener) }
    let request = view.requestFrameNotification(.capturable)
    guard request != 0 else { return }
    for _ in 0..<40 {
      if completed == request { return }
      pump(milliseconds: 5)
    }
    _ = view.cancelFrameNotification(request)
  }

  static func snapshot(_ window: NativeAPI.Window, canvas: CGSize, name: String) throws {
    guard let view = window.contentView else { throw CaptureError.noContent }
    let diagnostics = view.diagnostics
    let backend = view.backend
    let requested = NativeAPI.View.getDefaultBackend()
    let explicit = ProcessInfo.processInfo.environment["PARITY_VIEW_BACKEND"] != nil
    if (explicit || requested == .winUi3) && (requested != backend || diagnostics.backendFellBack) {
      throw CaptureError.invalidArguments("Requested \(requested) but the mounted view uses \(backend)")
    }
    let scale = try hostScale(window)
    let inset = Double(padding)
    let region = NativeAPI.Rectangle(
      x: inset, y: inset, width: Double(canvas.width), height: Double(canvas.height))
    var source = "platform"
    if NativeAPI.ScreenCapturer.isViewCaptureSupportedForBackend(backend, method: .directSnapshot) {
      waitForFrame(view)
      var result: NativeAPI.ViewCaptureResult?
      let request = NativeAPI.ScreenCapturer.captureView(view, options: .init(
        method: .directSnapshot, clipToAncestors: true, preserveTransparency: false,
        includeCursor: false, regionEnabled: true, region: region)) { result = $0 }
      for _ in 0..<200 {
        if result != nil { break }
        pump(milliseconds: 5)
      }
      if result == nil {
        _ = NativeAPI.ScreenCapturer.cancelViewCapture(request)
        throw CaptureError.captureFailed
      }
      if let shot = result, shot.status == .succeeded {
        guard shot.method == .directSnapshot, shot.viewBackend == backend,
          abs(shot.scaleFactor - scale) < 0.001,
          shot.pixelSize.width == (region.width * scale).rounded(),
          shot.pixelSize.height == (region.height * scale).rounded()
        else { throw CaptureError.wrongSize }
        guard let image = shot.image, image.saveToFile(name + ".png") else {
          throw CaptureError.encodingFailed
        }
        source = "directSnapshot"
      } else if result?.status != .unsupported && request != 0 {
        throw CaptureError.captureFailed
      }
    }
    if source == "platform" {
      // A standalone host may not have installed NativeAPI's dispatcher yet.
      try platformSnapshot(window, canvas: canvas, name: name)
    }
    guard try hostScale(window) == scale else { throw CaptureError.wrongSize }
    var metadata: [String: Any] = [
      "backend": String(describing: backend), "capture": source, "scaleFactor": scale,
      "requestedBackend": String(describing: requested),
      "backendFellBack": diagnostics.backendFellBack, "diagnosticsValid": diagnostics.valid,
      "hostWindowFocused": window.isFocused,
    ]
    let colors = NativeAPI.SystemColors.shared.getWindowSnapshot(
      window, backend: backend == .winUi3 ? .winUi3 : .native)
    if colors.valid {
      metadata["windowActive"] = colors.windowActive
      metadata["highContrast"] = colors.highContrast
      metadata["brightness"] = String(describing: colors.effectiveBrightness)
    }
    try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys]).write(
      to: URL(fileURLWithPath: name + "-host.json"), options: .atomic)
  }
}
