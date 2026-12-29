import AppKit
import QuartzCore
@preconcurrency import ScreenCaptureKit
import SwiftUI
import UIParity
import XCTest

@MainActor
final class ChartCapture {
  static let hostPlatform: GalleryPlatform = .desktop

  static var inspectorScale: Double {
    _ = NSApplication.shared
    return 2
  }

  private let window: NSWindow
  private let canvasSize: CGSize
  private var galleryPageID: String?
  private var filter: SCContentFilter?
  private let configuration = SCStreamConfiguration()
  let scale: Double
  let windowActivityInfo: GalleryWindowActivityInfo

  init(page: ShapePage) throws {
    _ = NSApplication.shared
    canvasSize = ShapePage.size
    window = NSWindow(
      contentRect: CGRect(origin: .zero, size: ShapePage.size), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.ignoresMouseEvents = true
    window.hasShadow = false
    window.contentView = NSHostingView(rootView: ShapeChart(page: page))
    window.center()
    window.orderBack(nil)
    window.displayIfNeeded()
    scale = window.backingScaleFactor
    windowActivityInfo = GalleryWindowActivityInfo(
      requested: .inactive,
      effective: .inactive,
      mode: .hostInactiveWindow,
      isSimulated: false)
  }

  init(galleryPage: GalleryPage, windowActivity: GalleryWindowActivity? = nil) throws {
    _ = NSApplication.shared
    canvasSize = GalleryLayout.canvasSize
    galleryPageID = galleryPage.id
    window = NSWindow(
      contentRect: CGRect(origin: .zero, size: GalleryLayout.canvasSize), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.ignoresMouseEvents = true
    window.hasShadow = false
    window.appearance = NSAppearance(named: galleryPage.appearance == .dark ? .darkAqua : .aqua)
    window.backgroundColor = galleryPage.appearance == .dark ? .black : .white
    if let windowActivity {
      let state: ControlActiveState = windowActivity == .active ? .key : .inactive
      window.contentView = NSHostingView(
        rootView: GalleryChart(page: galleryPage).environment(\.controlActiveState, state))
      windowActivityInfo = GalleryWindowActivityInfo(
        requested: windowActivity,
        effective: windowActivity,
        mode: .simulatedControlActiveState,
        isSimulated: true)
    } else {
      window.contentView = NSHostingView(rootView: GalleryChart(page: galleryPage))
      windowActivityInfo = GalleryWindowActivityInfo(
        requested: .inactive,
        effective: .inactive,
        mode: .hostInactiveWindow,
        isSimulated: false)
    }
    window.center()
    window.orderBack(nil)
    Self.commitLayout(window)
    scale = window.backingScaleFactor
  }

  func prepare() async throws {
    if galleryPageID != nil { Self.commitLayout(window) }
    let content = try await SCShareableContent.currentProcess
    let target = try XCTUnwrap(content.windows.first { $0.windowID == window.windowNumber })
    filter = SCContentFilter(desktopIndependentWindow: target)
    configuration.width = Int((canvasSize.width * scale).rounded())
    configuration.height = Int((canvasSize.height * scale).rounded())
    configuration.showsCursor = false
    configuration.ignoreShadowsSingleWindow = true
    if let galleryPageID { try await settleGallery(pageID: galleryPageID) }
  }

  func png() async throws -> Data { try ShapeCaptureTests.pngData(try await captureImage()) }
  func close() { window.close() }

  private static func commitLayout(_ window: NSWindow) {
    window.contentView?.layoutSubtreeIfNeeded()
    window.layoutIfNeeded()
    window.displayIfNeeded()
    CATransaction.flush()
  }

  private func captureImage() async throws -> CGImage {
    try await SCScreenshotManager.captureImage(contentFilter: XCTUnwrap(filter), configuration: configuration)
  }

  private func settleGallery(pageID: String) async throws {
    let maxAttempts = 6, intervalMs = 110
    var previous = try await captureImage()
    var current = previous
    var diffs: [PixelDifference] = []
    for _ in 1...maxAttempts {
      try await Task.sleep(for: .milliseconds(intervalMs))
      Self.commitLayout(window)
      current = try await captureImage()
      let diff = try PixelMeasurements.difference(reference: previous, actual: current)
      if diff.isIdentical { return }
      diffs.append(diff)
      if diffs.count < maxAttempts { previous = current }
    }
    let files: [(String, String, Data)] = [
      ("\(pageID)-settle-prev.png", "public.png", try ShapeCaptureTests.pngData(previous)),
      ("\(pageID)-settle-last.png", "public.png", try ShapeCaptureTests.pngData(current)),
      ("\(pageID)-settle-diffs.json", "public.json", try JSONEncoder().encode(diffs)),
    ]
    XCTContext.runActivity(named: "\(pageID)-settle-diagnostics") { activity in
      for (name, uti, data) in files {
        let item = XCTAttachment(data: data, uniformTypeIdentifier: uti)
        item.name = name
        item.lifetime = .keepAlways
        activity.add(item)
      }
    }
    let detail = diffs.enumerated().map { "\($0.offset + 1):\($0.element.changedPixels)px/\($0.element.maximumChannelDelta)" }.joined(separator: ", ")
    throw ShapePage.SampleError(description: "\(pageID) did not settle after \(maxAttempts) checks (\(intervalMs)ms): \(detail)")
  }
}
