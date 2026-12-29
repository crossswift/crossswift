import ImageIO
import SwiftUI
import UIParity
import XCTest

/// macOS-only active-state capture tests using a borderless orderBack window with SwiftUI's
/// `.environment(\.controlActiveState, .key)` override. Never steals focus or activates the app,
/// and explicitly marks outputs as simulated control-active environment rather than foreground.
@MainActor
final class MacGalleryActiveStateTests: XCTestCase {
  private struct ActiveDiffSummary: Encodable {
    struct CellDiff: Encodable {
      let id: String
      let row: Int
      let column: Int
      let changedPixels: Int
      let maxChannelDelta: Int
    }

    let pageID: String
    let displayScale: Double
    let inactiveMode: GalleryWindowActivityInfo
    let activeMode: GalleryWindowActivityInfo
    let totalChangedPixels: Int
    let maxChannelDelta: Int
    let cells: [CellDiff]
  }

  func testSimulatedActiveGalleryPages() async throws {
    try GalleryCatalog.validate()
    let env = ProcessInfo.processInfo.environment
    let pages = try GalleryCatalog.resolvePages(
      singlePageID: env["PARITY_GALLERY_PAGE"],
      pageList: env["PARITY_GALLERY_PAGES"],
      defaultPlatform: .desktop
    )
    XCTAssertFalse(pages.isEmpty)

    for page in pages {
      _ = try await capture(
        page,
        windowActivity: .active,
        attachmentPrefix: "\(page.id)-simulated-active",
        sceneSuffix: "/simulated-active"
      )
    }
  }

  func testActiveVsInactiveControlState() async throws {
    try GalleryCatalog.validate()
    let env = ProcessInfo.processInfo.environment
    let pages: [GalleryPage]
    if (env["PARITY_GALLERY_PAGE"] ?? "").isEmpty && (env["PARITY_GALLERY_PAGES"] ?? "").isEmpty {
      let defaultPage = try XCTUnwrap(GalleryCatalog.page(id: "desktop-buttons-light"))
      pages = [defaultPage]
    } else {
      pages = try GalleryCatalog.resolvePages(
        singlePageID: env["PARITY_GALLERY_PAGE"],
        pageList: env["PARITY_GALLERY_PAGES"],
        defaultPlatform: .desktop
      )
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]

    for page in pages {
      let inactive = try await capture(
        page,
        windowActivity: nil,
        attachmentPrefix: "\(page.id)-inactive",
        sceneSuffix: "/inactive"
      )
      let active = try await capture(
        page,
        windowActivity: .active,
        attachmentPrefix: "\(page.id)-simulated-active",
        sceneSuffix: "/simulated-active"
      )
      XCTAssertEqual(inactive.scale, active.scale)
      XCTAssertEqual(inactive.activity.mode, .hostInactiveWindow)
      XCTAssertFalse(inactive.activity.isSimulated)
      XCTAssertEqual(active.activity.mode, .simulatedControlActiveState)
      XCTAssertTrue(active.activity.isSimulated)

      let wholeDiff = try PixelMeasurements.difference(
        reference: inactive.image,
        actual: active.image
      )
      var cellDiffs: [ActiveDiffSummary.CellDiff] = []
      for cell in page.cells {
        let rect = CGRect(
          x: (Double(cell.column) * GalleryLayout.cellWidthPt * active.scale).rounded(),
          y: (Double(cell.row) * GalleryLayout.cellHeightPt * active.scale).rounded(),
          width: (GalleryLayout.cellWidthPt * active.scale).rounded(),
          height: (GalleryLayout.cellHeightPt * active.scale).rounded()
        )
        let diff = try PixelMeasurements.difference(
          reference: inactive.image,
          actual: active.image,
          referenceRegion: rect,
          actualRegion: rect
        )
        cellDiffs.append(
          ActiveDiffSummary.CellDiff(
            id: cell.id,
            row: cell.row,
            column: cell.column,
            changedPixels: diff.changedPixels,
            maxChannelDelta: diff.maximumChannelDelta
          )
        )
      }

      let summary = ActiveDiffSummary(
        pageID: page.id,
        displayScale: active.scale,
        inactiveMode: inactive.activity,
        activeMode: active.activity,
        totalChangedPixels: wholeDiff.changedPixels,
        maxChannelDelta: wholeDiff.maximumChannelDelta,
        cells: cellDiffs
      )
      let attachment = XCTAttachment(
        data: try encoder.encode(summary),
        uniformTypeIdentifier: "public.json"
      )
      attachment.name = "\(page.id)-active-vs-inactive-diff.json"
      attachment.lifetime = .keepAlways
      add(attachment)
    }
  }

  private func capture(
    _ page: GalleryPage,
    windowActivity: GalleryWindowActivity?,
    attachmentPrefix: String,
    sceneSuffix: String
  ) async throws -> (image: CGImage, scale: Double, activity: GalleryWindowActivityInfo) {
    let capture = try ChartCapture(galleryPage: page, windowActivity: windowActivity)
    defer { capture.close() }
    let scale = capture.scale
    let activity = capture.windowActivityInfo
    try await Task.sleep(for: .milliseconds(650))
    try await capture.prepare()

    let expectedWidth = Int((GalleryLayout.canvasSize.width * scale).rounded())
    let expectedHeight = Int((GalleryLayout.canvasSize.height * scale).rounded())
    var firstImage: CGImage?

    for index in 0..<3 {
      let png = try await capture.png()
      let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
      let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
      XCTAssertEqual(image.width, expectedWidth, "\(attachmentPrefix) width mismatch on frame \(index)")
      XCTAssertEqual(image.height, expectedHeight, "\(attachmentPrefix) height mismatch on frame \(index)")

      let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
      attachment.name = "\(attachmentPrefix)-screen-\(index).png"
      attachment.lifetime = .keepAlways
      add(attachment)

      if let firstImage {
        let diff = try PixelMeasurements.difference(reference: firstImage, actual: image)
        XCTAssertTrue(
          diff.isIdentical,
          "\(attachmentPrefix) had \(diff.changedPixels) unstable pixels on frame \(index)"
        )
      } else {
        firstImage = image
      }

      if index < 2 {
        try await Task.sleep(for: .milliseconds(120))
      }
    }

    let manifestData = try page.manifestJSONData(displayScale: scale, windowActivity: activity)
    let manifestAttachment = XCTAttachment(data: manifestData, uniformTypeIdentifier: "public.json")
    manifestAttachment.name = "\(attachmentPrefix)-manifest.json"
    manifestAttachment.lifetime = .keepAlways
    add(manifestAttachment)

    let frames = Dictionary(uniqueKeysWithValues: page.cells.map { ($0.id, $0.rect) })
    var report = try ParityReport(
      scene: "gallery/" + page.id + sceneSuffix,
      appearance: page.appearance.rawValue,
      imageSource: .screenshot,
      scale: scale,
      canvasSize: GalleryLayout.canvasSize,
      frames: frames
    )
    report.inputs = [
      "columns": Double(GalleryLayout.columns),
      "rows": Double(GalleryLayout.rows),
      "cellWidthPt": GalleryLayout.cellWidthPt,
      "cellHeightPt": GalleryLayout.cellHeightPt,
      "simulatedControlActiveState": activity.isSimulated ? 1 : 0,
      "effectiveWindowActive": activity.effective == .active ? 1 : 0,
    ]
    let reportAttachment = XCTAttachment(
      data: try report.jsonData(),
      uniformTypeIdentifier: "public.json"
    )
    reportAttachment.name = "\(attachmentPrefix)-screen-0.json"
    reportAttachment.lifetime = .keepAlways
    add(reportAttachment)

    return (try XCTUnwrap(firstImage), scale, activity)
  }
}
