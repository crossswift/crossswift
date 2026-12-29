import XCTest

@MainActor
final class ChartCapture {
  static let hostPlatform: GalleryPlatform = .mobile
  static let inspectorScale = 3.0

  private let app: XCUIApplication
  private let element: XCUIElement
  private let expectedSize: CGSize
  private let validateWindowContainment: Bool
  let scale: Double
  let windowActivityInfo: GalleryWindowActivityInfo

  init(page: ShapePage) throws {
    let app = XCUIApplication()
    app.launchEnvironment["PARITY_SHAPE_CHART"] = page.rawValue
    app.launch()
    let element = app.descendants(matching: .any)["shape-chart-\(page.rawValue)"]
    guard element.waitForExistence(timeout: 10), element.frame.size == ShapePage.size else {
      app.terminate()
      throw ShapePage.SampleError(description: "Missing or clipped chart for \(page.rawValue)")
    }
    self.app = app
    self.element = element
    self.expectedSize = ShapePage.size
    self.validateWindowContainment = false
    scale = element.screenshot().image.scale
    windowActivityInfo = GalleryWindowActivityInfo(
      requested: .active,
      effective: .active,
      mode: .hostForeground,
      isSimulated: false)
  }

  init(galleryPage: GalleryPage, windowActivity: GalleryWindowActivity? = nil) throws {
    _ = windowActivity
    let app = XCUIApplication()
    app.launchEnvironment["PARITY_GALLERY_PAGE"] = galleryPage.id
    app.launch()
    let identifier = galleryPage.accessibilityIdentifier
    let expected = GalleryLayout.canvasSize
    let query = app.descendants(matching: .any).matching(identifier: identifier)
    let existed = query.firstMatch.waitForExistence(timeout: 10)
    let matches = existed ? query.allElementsBoundByIndex : []
    let appFrame = app.frame
    let windowElement = app.windows.firstMatch
    let windowFrame = windowElement.exists ? windowElement.frame : .zero
    let containerFrame = windowFrame.isEmpty ? appFrame : windowFrame

    guard matches.count == 1 else {
      let reason = matches.isEmpty
        ? "no matching accessibility element"
        : "ambiguous accessibility matches (\(matches.count))"
      let detail = Self.galleryDiagnostics(
        pageID: galleryPage.id,
        identifier: identifier,
        reason: reason,
        expectedSize: expected,
        windowFrame: windowFrame,
        appFrame: appFrame,
        windowCount: app.windows.count,
        matches: matches
      )
      app.terminate()
      throw ShapePage.SampleError(description: detail)
    }

    let element = matches[0]
    let actualFrame = element.frame
    guard actualFrame.size == expected else {
      let detail = Self.galleryDiagnostics(
        pageID: galleryPage.id,
        identifier: identifier,
        reason: "frame size mismatch (actual=\(Self.formatSize(actualFrame.size)), expected=\(Self.formatSize(expected)))",
        expectedSize: expected,
        windowFrame: windowFrame,
        appFrame: appFrame,
        windowCount: app.windows.count,
        matches: matches
      )
      app.terminate()
      throw ShapePage.SampleError(description: detail)
    }

    guard !containerFrame.isEmpty, containerFrame.contains(actualFrame) else {
      let detail = Self.galleryDiagnostics(
        pageID: galleryPage.id,
        identifier: identifier,
        reason: "chart frame extends outside window bounds",
        expectedSize: expected,
        windowFrame: windowFrame,
        appFrame: appFrame,
        windowCount: app.windows.count,
        matches: matches
      )
      app.terminate()
      throw ShapePage.SampleError(description: detail)
    }

    self.app = app
    self.element = element
    self.expectedSize = expected
    self.validateWindowContainment = true
    scale = element.screenshot().image.scale
    windowActivityInfo = GalleryWindowActivityInfo(
      requested: .active,
      effective: .active,
      mode: .hostForeground,
      isSimulated: false)
  }

  func prepare() async throws {
    let actualFrame = element.frame
    let windowFrame = app.windows.firstMatch.exists ? app.windows.firstMatch.frame : app.frame
    XCTAssertEqual(
      actualFrame.size,
      expectedSize,
      "Chart frame changed before capture: actual=\(Self.formatRect(actualFrame)), expected=\(Self.formatSize(expectedSize)), window=\(Self.formatRect(windowFrame))"
    )
    if validateWindowContainment {
      let bounds = windowFrame.isEmpty ? app.frame : windowFrame
      XCTAssertTrue(
        !bounds.isEmpty && bounds.contains(actualFrame),
        "Gallery chart clipped before capture: frame=\(Self.formatRect(actualFrame)), window=\(Self.formatRect(bounds))"
      )
    }
  }

  func png() async throws -> Data { element.screenshot().pngRepresentation }
  func close() { app.terminate() }

  private static func galleryDiagnostics(
    pageID: String,
    identifier: String,
    reason: String,
    expectedSize: CGSize,
    windowFrame: CGRect,
    appFrame: CGRect,
    windowCount: Int,
    matches: [XCUIElement]
  ) -> String {
    let matchLines: String
    if matches.isEmpty {
      matchLines = "none"
    } else {
      matchLines = matches.enumerated().map { idx, item in
        "[\(idx)] type=\(describeElementType(item.elementType)) id='\(item.identifier)' label='\(item.label)' frame=\(formatRect(item.frame)) exists=\(item.exists) hittable=\(item.isHittable)"
      }.joined(separator: "; ")
    }
    return "Missing or clipped gallery chart for \(pageID) (\(reason)): queryID='\(identifier)', expectedSize=\(formatSize(expectedSize)), windowFrame=\(formatRect(windowFrame)), appFrame=\(formatRect(appFrame)), windows=\(windowCount), matchCount=\(matches.count), matches=[\(matchLines)]"
  }

  private static func formatSize(_ size: CGSize) -> String {
    "\(size.width)x\(size.height)"
  }

  private static func formatRect(_ rect: CGRect) -> String {
    "(x:\(rect.origin.x), y:\(rect.origin.y), w:\(rect.size.width), h:\(rect.size.height))"
  }

  private static func describeElementType(_ type: XCUIElement.ElementType) -> String {
    switch type {
    case .other: return "other"
    case .window: return "window"
    case .textField: return "textField"
    case .secureTextField: return "secureTextField"
    case .textView: return "textView"
    case .staticText: return "staticText"
    case .button: return "button"
    case .switch: return "switch"
    case .slider: return "slider"
    case .stepper: return "stepper"
    case .scrollView: return "scrollView"
    default: return "type(\(type.rawValue))"
    }
  }
}
