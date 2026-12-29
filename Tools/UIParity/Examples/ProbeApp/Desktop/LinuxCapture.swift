import CrossSwiftUIRuntime
import CGTK4
import Foundation
import NativeAPI

extension DesktopShapeProbe {
  private enum LinuxCaptureFailure: Error, CustomStringConvertible {
    case emptySnapshotNode(name: String, attempts: Int)
    case renderTextureFailed(name: String, attempts: Int)

    var description: String {
      switch self {
      case .emptySnapshotNode(let name, let attempts):
        return "captureFailed(emptySnapshotNode, name: \(name), attempts: \(attempts))"
      case .renderTextureFailed(let name, let attempts):
        return "captureFailed(renderTextureFailed, name: \(name), attempts: \(attempts))"
      }
    }
  }

  @MainActor
  static func configure(_ window: NativeAPI.Window, canvas: CGSize, content: AnyView) -> (CGSize, AnyView) {
    window.setContentSize(.init(width: canvas.width, height: canvas.height))
    return (canvas, content)
  }

  static func hostScale(_ window: NativeAPI.Window) throws -> Double {
    guard let raw = window.nativeObject else { throw CaptureError.noWindow }
    return Double(gtk_widget_get_scale_factor(raw.assumingMemoryBound(to: GtkWidget.self)))
  }

  static func pump(milliseconds: Int) {
    let until = g_get_monotonic_time() + milliseconds * 1000
    while g_get_monotonic_time() < until {
      if g_main_context_iteration(nil, 0) == 0 { g_usleep(1_000) }
    }
  }

  // Reuse the mounted widget's GSK renderer. The widget is the only capture source.
  static func snapshot(_ window: NativeAPI.Window, canvas: CGSize, name: String) throws {
    guard window.nativeObject != nil else { throw CaptureError.noWindow }
    guard let raw = window.contentView?.nativeObject else { throw CaptureError.noContent }
    let widget = raw.assumingMemoryBound(to: GtkWidget.self)
    guard let paintable = gtk_widget_paintable_new(widget) else { throw CaptureError.noContent }
    defer { g_object_unref(UnsafeMutableRawPointer(paintable)) }
    let maxAttempts = 6
    let prePumpMs = 50
    let retryPumpMs = 40
    let deadline = g_get_monotonic_time() + 350 * 1000
    gtk_widget_queue_draw(widget)
    pump(milliseconds: prePumpMs)
    var failure: LinuxCaptureFailure?
    for attempt in 1...maxAttempts {
      guard window.nativeObject != nil else { throw CaptureError.noWindow }
      guard window.contentView?.nativeObject == raw else { throw CaptureError.noContent }
      let width = gtk_widget_get_width(widget)
      let height = gtk_widget_get_height(widget)
      let scale = gtk_widget_get_scale_factor(widget)
      if attempt == 1 { print("\(name) GTK \(width)×\(height) at \(scale)×") }
      guard width == Int32(canvas.width), height == Int32(canvas.height) else {
        throw CaptureError.wrongSize
      }
      guard let native = gtk_widget_get_native(widget),
        let renderer = gtk_native_get_renderer(native)
      else { throw CaptureError.noContent }
      let snapshot = gtk_snapshot_new()
      gtk_snapshot_scale(snapshot, Float(scale), Float(scale))
      gdk_paintable_snapshot(paintable, snapshot, Double(width), Double(height))
      if let node = gtk_snapshot_free_to_node(snapshot) {
        defer { gsk_render_node_unref(node) }
        if let texture = gsk_renderer_render_texture(renderer, node, nil) {
          defer { g_object_unref(UnsafeMutableRawPointer(texture)) }
          guard gdk_texture_get_width(texture) == width * scale,
            gdk_texture_get_height(texture) == height * scale
          else { throw CaptureError.wrongSize }
          guard gdk_texture_save_to_png(texture, name + ".png") != 0 else {
            throw CaptureError.encodingFailed
          }
          return
        }
        failure = .renderTextureFailed(name: name, attempts: attempt)
      } else {
        failure = .emptySnapshotNode(name: name, attempts: attempt)
      }
      let remainingUs = deadline - g_get_monotonic_time()
      if attempt == maxAttempts || remainingUs <= 0 { break }
      gtk_widget_queue_draw(widget)
      pump(milliseconds: min(retryPumpMs, max(1, Int(remainingUs / 1000))))
    }
    throw failure ?? CaptureError.captureFailed
  }
}
