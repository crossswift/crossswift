#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class NativeAPIViewDiagnosticsTests: XCTestCase {
  private final class FakeDiagnosticView: DesktopDiagnosticViewSource {
    var diagnosticViewID: NativeAPI.ViewId
    var diagnosticBackend: NativeAPI.ViewBackend
    var diagnosticSnapshot: NativeAPI.ViewDiagnostics
    var diagnosticIsEnabled: Bool
    var diagnosticIsClipToBounds: Bool
    var diagnosticCornerRadius: Double
    var diagnosticOpacity: Double
    var diagnosticIntrinsicSize: NativeAPI.Size
    var diagnosticLabelTextLayoutMetrics: NativeAPI.TextLayoutMetrics?
    var featureSupport: [NativeAPI.ViewFeature: NativeAPI.ViewFeatureSupport]

    init(
      viewID: NativeAPI.ViewId,
      backend: NativeAPI.ViewBackend = .native,
      snapshot: NativeAPI.ViewDiagnostics,
      isEnabled: Bool = true,
      isClipToBounds: Bool = false,
      cornerRadius: Double = 0,
      opacity: Double = 1,
      intrinsicSize: NativeAPI.Size = NativeAPI.Size(width: 0, height: 0),
      labelTextLayoutMetrics: NativeAPI.TextLayoutMetrics? = nil,
      featureSupport: [NativeAPI.ViewFeature: NativeAPI.ViewFeatureSupport] = [:]
    ) {
      self.diagnosticViewID = viewID
      self.diagnosticBackend = backend
      self.diagnosticSnapshot = snapshot
      self.diagnosticIsEnabled = isEnabled
      self.diagnosticIsClipToBounds = isClipToBounds
      self.diagnosticCornerRadius = cornerRadius
      self.diagnosticOpacity = opacity
      self.diagnosticIntrinsicSize = intrinsicSize
      self.diagnosticLabelTextLayoutMetrics = labelTextLayoutMetrics
      self.featureSupport = featureSupport
    }

    func diagnosticFeatureSupport(
      _ feature: NativeAPI.ViewFeature
    ) -> NativeAPI.ViewFeatureSupport {
      featureSupport[feature] ?? .native
    }
  }

  private static let zeroRect = NativeAPI.Rectangle(x: 0, y: 0, width: 0, height: 0)
  private static let zeroInsets = NativeAPI.EdgeInsets(top: 0, right: 0, bottom: 0, left: 0)

  private static func emptyTextDiagnostics(
    isTextControl: Bool = false,
    available: Bool = false,
    isSecure: Bool = false,
    requestedFontFamily: String? = nil,
    hasActualFontFamily: Bool = false,
    actualFontFamily: String? = nil,
    hasFontFallback: Bool = false,
    isFontFallback: Bool = false,
    hasActualFontWeight: Bool = false,
    actualFontWeight: CInt = 0,
    hasActualFontSize: Bool = false,
    actualFontSize: Double = 0,
    hasLineCount: Bool = false,
    lineCount: CInt = 0,
    hasBaselines: Bool = false,
    firstBaseline: Double = 0,
    lastBaseline: Double = 0,
    hasInkBounds: Bool = false,
    inkBounds: NativeAPI.Rectangle = zeroRect,
    hasLayoutBounds: Bool = false,
    layoutBounds: NativeAPI.Rectangle = zeroRect,
    hasTruncation: Bool = false,
    isTruncated: Bool = false
  ) -> NativeAPI.ViewTextDiagnostics {
    NativeAPI.ViewTextDiagnostics(
      isTextControl: isTextControl,
      available: available,
      isSecure: isSecure,
      requestedFontFamily: requestedFontFamily,
      hasActualFontFamily: hasActualFontFamily,
      actualFontFamily: actualFontFamily,
      hasFontFallback: hasFontFallback,
      isFontFallback: isFontFallback,
      hasActualFontWeight: hasActualFontWeight,
      actualFontWeight: actualFontWeight,
      hasActualFontSize: hasActualFontSize,
      actualFontSize: actualFontSize,
      hasLineCount: hasLineCount,
      lineCount: lineCount,
      hasBaselines: hasBaselines,
      firstBaseline: firstBaseline,
      lastBaseline: lastBaseline,
      hasInkBounds: hasInkBounds,
      inkBounds: inkBounds,
      hasLayoutBounds: hasLayoutBounds,
      layoutBounds: layoutBounds,
      hasTruncation: hasTruncation,
      isTruncated: isTruncated
    )
  }

  private static func makeViewDiagnostics(
    valid: Bool = true,
    mounted: Bool = true,
    isVisible: Bool = true,
    viewId: NativeAPI.ViewId = 1,
    requestedBackend: NativeAPI.ViewBackend = .winUi3,
    actualBackend: NativeAPI.ViewBackend = .winUi3,
    backendFellBack: Bool = false,
    backendName: String? = "WinUI 3",
    windowScaleFactor: Double? = 2.0,
    requestedFrame: NativeAPI.Rectangle? = nil,
    actualFrame: NativeAPI.Rectangle? = nil,
    boundsInRoot: NativeAPI.Rectangle? = nil,
    visibleBoundsInRoot: NativeAPI.Rectangle? = nil,
    screenBounds: NativeAPI.Rectangle? = nil,
    visibleScreenBounds: NativeAPI.Rectangle? = nil,
    clippedByParent: Bool = false,
    parentClipBoundsInRoot: NativeAPI.Rectangle? = nil,
    insideScrollViewport: Bool = false,
    scrollViewportDepth: CInt = 0,
    clippedByScrollViewport: Bool = false,
    scrollViewportBoundsInRoot: NativeAPI.Rectangle? = nil,
    hasContentOverflow: Bool = false,
    clippedBySelfOverflow: Bool = false,
    overflowsHorizontally: Bool = false,
    overflowsVertically: Bool = false,
    text: NativeAPI.ViewTextDiagnostics = emptyTextDiagnostics()
  ) -> NativeAPI.ViewDiagnostics {
    NativeAPI.ViewDiagnostics(
      valid: valid,
      mounted: mounted,
      isVisible: isVisible,
      viewId: viewId,
      requestedBackend: requestedBackend,
      actualBackend: actualBackend,
      backendFellBack: backendFellBack,
      backendName: backendName,
      hasWindowScaleFactor: windowScaleFactor != nil,
      windowScaleFactor: windowScaleFactor ?? 0,
      hasRequestedFrame: requestedFrame != nil,
      requestedFrame: requestedFrame ?? zeroRect,
      hasActualFrame: actualFrame != nil,
      actualFrame: actualFrame ?? zeroRect,
      hasBoundsInRoot: boundsInRoot != nil,
      boundsInRoot: boundsInRoot ?? zeroRect,
      hasVisibleBounds: visibleBoundsInRoot != nil,
      visibleBoundsInRoot: visibleBoundsInRoot ?? zeroRect,
      hasScreenBounds: screenBounds != nil,
      screenBounds: screenBounds ?? zeroRect,
      hasVisibleScreenBounds: visibleScreenBounds != nil,
      visibleScreenBounds: visibleScreenBounds ?? zeroRect,
      clippedByParent: clippedByParent,
      hasParentClipBounds: parentClipBoundsInRoot != nil,
      parentClipBoundsInRoot: parentClipBoundsInRoot ?? zeroRect,
      insideScrollViewport: insideScrollViewport,
      scrollViewportDepth: scrollViewportDepth,
      clippedByScrollViewport: clippedByScrollViewport,
      hasScrollViewportBounds: scrollViewportBoundsInRoot != nil,
      scrollViewportBoundsInRoot: scrollViewportBoundsInRoot ?? zeroRect,
      hasContentOverflow: hasContentOverflow,
      clippedBySelfOverflow: clippedBySelfOverflow,
      overflowsHorizontally: overflowsHorizontally,
      overflowsVertically: overflowsVertically,
      text: text
    )
  }

  @MainActor
  func testExtractsGeometryClippingFontFallbackSecureRedactionAndBackendCapabilities() async throws {
    let hostView = FakeDiagnosticView(
      viewID: 1,
      backend: .native,
      snapshot: Self.makeViewDiagnostics(
        viewId: 1,
        requestedBackend: .winUi3,
        actualBackend: .native,
        backendFellBack: true,
        backendName: "Win32/GDI",
        windowScaleFactor: 1.5,
        boundsInRoot: NativeAPI.Rectangle(x: 0, y: 0, width: 304, height: 672),
        visibleBoundsInRoot: NativeAPI.Rectangle(x: 0, y: 0, width: 304, height: 672),
        screenBounds: NativeAPI.Rectangle(x: 100, y: 120, width: 304, height: 672)
      ),
      featureSupport: [
        .textTruncation: .approximate,
        .roundedCornerClipping: .approximate,
        .antialiasing: .unavailable,
      ]
    )

    // Node 10: Clipped text label with font fallback, truncation, and label clip margins.
    var labelProps = NativeNodeProps()
    labelProps.text = "Secret must never appear in diagnostics"
    var labelFont = CrossSwiftUIRuntime.Font.custom("NonExistentFace", size: 14)
    labelFont.weight = .semibold
    labelProps.font = labelFont
    labelProps.lineLimit = 1
    let labelView = FakeDiagnosticView(
      viewID: 100,
      backend: .native,
      snapshot: Self.makeViewDiagnostics(
        viewId: 100,
        requestedBackend: .winUi3,
        actualBackend: .native,
        backendFellBack: true,
        backendName: "Win32/GDI",
        windowScaleFactor: 1.5,
        requestedFrame: NativeAPI.Rectangle(x: 10, y: 20, width: 120, height: 18),
        actualFrame: NativeAPI.Rectangle(x: 10, y: 18, width: 120, height: 22),
        boundsInRoot: NativeAPI.Rectangle(x: 10, y: 18, width: 120, height: 22),
        visibleBoundsInRoot: NativeAPI.Rectangle(x: 10, y: 18, width: 100, height: 20),
        clippedByParent: true,
        parentClipBoundsInRoot: NativeAPI.Rectangle(x: 0, y: 0, width: 110, height: 38),
        insideScrollViewport: true,
        scrollViewportDepth: 1,
        clippedByScrollViewport: true,
        scrollViewportBoundsInRoot: NativeAPI.Rectangle(x: 0, y: 0, width: 110, height: 38),
        hasContentOverflow: true,
        clippedBySelfOverflow: true,
        overflowsHorizontally: true,
        overflowsVertically: false,
        text: Self.emptyTextDiagnostics(
          isTextControl: true,
          available: true,
          isSecure: false,
          requestedFontFamily: "NonExistentFace",
          hasActualFontFamily: true,
          actualFontFamily: "Segoe UI",
          hasFontFallback: true,
          isFontFallback: true,
          hasActualFontWeight: true,
          actualFontWeight: 600,
          hasActualFontSize: true,
          actualFontSize: 14.0,
          hasLineCount: true,
          lineCount: 1,
          hasBaselines: true,
          firstBaseline: 12.5,
          lastBaseline: 12.5,
          hasInkBounds: true,
          inkBounds: NativeAPI.Rectangle(x: 0, y: 1.5, width: 118, height: 14.5),
          hasLayoutBounds: true,
          layoutBounds: NativeAPI.Rectangle(x: 0, y: 0, width: 120, height: 18),
          hasTruncation: true,
          isTruncated: true
        )
      ),
      isClipToBounds: true,
      cornerRadius: 4,
      opacity: 0.9,
      intrinsicSize: NativeAPI.Size(width: 148, height: 18),
      labelTextLayoutMetrics: NativeAPI.TextLayoutMetrics(
        valid: true,
        backend: .native,
        scaleFactor: 1.5,
        size: NativeAPI.Size(width: 120, height: 18),
        lineCount: 1,
        firstBaseline: 12.5,
        lastBaseline: 12.5,
        logicalBounds: NativeAPI.Rectangle(x: 0, y: 0, width: 120, height: 18),
        inkBounds: NativeAPI.Rectangle(x: 0, y: 1.5, width: 118, height: 14.5),
        contentInsets: NativeAPI.EdgeInsets(top: 1, right: 2, bottom: 1, left: 2),
        clipMargins: NativeAPI.EdgeInsets(top: 0, right: 1.5, bottom: 0.5, left: 0)
      ),
      featureSupport: [.textTruncation: .approximate]
    )

    // Node 11: Secure text field — must strip all sensitive text geometry even if populated.
    var secureProps = NativeNodeProps()
    secureProps.text = "SuperSecretPassword123"
    secureProps.secure = true
    secureProps.font = CrossSwiftUIRuntime.Font.system(size: 13, weight: .regular)
    let secureView = FakeDiagnosticView(
      viewID: 101,
      backend: .native,
      snapshot: Self.makeViewDiagnostics(
        viewId: 101,
        requestedBackend: .native,
        actualBackend: .native,
        backendFellBack: false,
        backendName: "Win32/GDI",
        windowScaleFactor: 1.5,
        requestedFrame: NativeAPI.Rectangle(x: 10, y: 50, width: 140, height: 24),
        actualFrame: NativeAPI.Rectangle(x: 10, y: 50, width: 140, height: 24),
        text: Self.emptyTextDiagnostics(
          isTextControl: true,
          available: true,
          isSecure: true,
          requestedFontFamily: "Segoe UI",
          hasActualFontFamily: true,
          actualFontFamily: "Segoe UI",
          hasLineCount: true,
          lineCount: 1,
          hasBaselines: true,
          firstBaseline: 14,
          lastBaseline: 14,
          hasInkBounds: true,
          inkBounds: NativeAPI.Rectangle(x: 2, y: 2, width: 80, height: 12),
          hasTruncation: true,
          isTruncated: false
        )
      )
    )

    // Node 12: Non-finite values must be sanitized so JSON serialization never fails.
    let invalidMetricsView = FakeDiagnosticView(
      viewID: 102,
      backend: .native,
      snapshot: Self.makeViewDiagnostics(
        valid: false,
        mounted: false,
        isVisible: false,
        viewId: 102,
        requestedBackend: .native,
        actualBackend: .native,
        windowScaleFactor: .nan,
        actualFrame: NativeAPI.Rectangle(x: .nan, y: 0, width: .infinity, height: 10)
      ),
      cornerRadius: .nan,
      opacity: .infinity,
      intrinsicSize: NativeAPI.Size(width: -1, height: .nan)
    )

    var fontMetricsCalls = 0
    let report = NativeAPIViewDiagnostics.buildReport(
      hostView: hostView,
      hostWindowFocused: false,
      hostWindowIsKey: false,
      windowScaleFactor: 1.5,
      nodes: [
        .init(
          nodeID: NativeNodeID(rawValue: 10),
          parentID: nil,
          depth: 0,
          childCount: 0,
          kind: .text,
          props: labelProps,
          logicalFrame: CrossSwiftUIRuntime.Rect(x: 10, y: 20, width: 120, height: 18),
          view: labelView
        ),
        .init(
          nodeID: NativeNodeID(rawValue: 11),
          parentID: nil,
          depth: 0,
          childCount: 0,
          kind: .textField,
          props: secureProps,
          logicalFrame: CrossSwiftUIRuntime.Rect(x: 10, y: 50, width: 140, height: 24),
          view: secureView
        ),
        .init(
          nodeID: NativeNodeID(rawValue: 12),
          parentID: NativeNodeID(rawValue: 10),
          depth: 1,
          childCount: 0,
          kind: .container,
          props: nil,
          logicalFrame: nil,
          view: invalidMetricsView
        ),
      ],
      backendFeatureSupportProvider: { _, feature in
        feature == .antialiasing ? .unavailable : .native
      },
      fontMetricsProvider: { options in
        fontMetricsCalls += 1
        return NativeAPI.FontMetrics(
          valid: true,
          isFallback: options.fontFamily == "NonExistentFace",
          resolvedFamily: "Segoe UI",
          fontSize: options.fontSize,
          ascent: 11.5,
          descent: 3.5,
          leading: 1.0,
          lineHeight: 16.0,
          capHeight: 10.0,
          xHeight: 7.0
        )
      }
    )

    // Host checks.
    XCTAssertEqual(report.schemaVersion, 1)
    XCTAssertEqual(report.host.requestedBackend, "winUi3")
    XCTAssertEqual(report.host.actualBackend, "native")
    XCTAssertTrue(report.host.backendFellBack)
    XCTAssertEqual(report.host.backendName, "Win32/GDI")
    XCTAssertEqual(report.host.windowScaleFactor, 1.5)
    XCTAssertEqual(report.host.viewFeatureSupport["textTruncation"], "approximate")
    XCTAssertEqual(report.host.backendFeatureSupport["antialiasing"], "unavailable")
    XCTAssertEqual(report.host.viewFeatureSupport.count, NativeAPIViewDiagnostics.allFeatures.count)

    // Summary checks.
    XCTAssertEqual(report.summary.totalNodes, 3)
    XCTAssertEqual(report.summary.validDiagnosticsNodes, 2)
    XCTAssertEqual(report.summary.invalidDiagnosticsNodes, 1)
    XCTAssertEqual(report.summary.backendFallbackNodes, 1)
    XCTAssertEqual(report.summary.clippedByParentNodes, 1)
    XCTAssertEqual(report.summary.clippedByScrollViewportNodes, 1)
    XCTAssertEqual(report.summary.clippedBySelfOverflowNodes, 1)
    XCTAssertEqual(report.summary.overflowingNodes, 1)
    XCTAssertEqual(report.summary.textControlNodes, 2)
    XCTAssertEqual(report.summary.fontFallbackNodes, 1)
    XCTAssertEqual(report.summary.truncatedTextNodes, 1)
    XCTAssertEqual(report.summary.secureTextNodes, 1)
    XCTAssertEqual(report.summary.geometryMismatchNodes, 1)
    XCTAssertEqual(report.summary.maxFrameDeltaPt, 4.0)

    // Label node checks.
    let labelNode = report.nodes[0]
    XCTAssertEqual(labelNode.frameDelta?.dy, -2.0)
    XCTAssertEqual(labelNode.frameDelta?.dHeight, 4.0)
    XCTAssertEqual(labelNode.frameDelta?.maxAbsDeltaPt, 4.0)
    XCTAssertTrue(labelNode.clipping.clippedByParent)
    XCTAssertTrue(labelNode.clipping.clippedByScrollViewport)
    XCTAssertTrue(labelNode.clipping.clippedBySelfOverflow)
    XCTAssertEqual(labelNode.text?.actualFontFamily, "Segoe UI")
    XCTAssertEqual(labelNode.text?.isFontFallback, true)
    XCTAssertEqual(labelNode.text?.isTruncated, true)
    XCTAssertEqual(labelNode.text?.labelClipMargins?.right, 1.5)
    XCTAssertEqual(labelNode.text?.fontMetrics?.resolvedFamily, "Segoe UI")
    XCTAssertEqual(labelNode.text?.fontMetrics?.isFallback, true)

    // Secure node checks: sensitive geometry is completely redacted and fontMetrics not probed.
    let secureNode = report.nodes[1]
    XCTAssertEqual(secureNode.text?.isSecure, true)
    XCTAssertNil(secureNode.text?.lineCount)
    XCTAssertNil(secureNode.text?.firstBaseline)
    XCTAssertNil(secureNode.text?.lastBaseline)
    XCTAssertNil(secureNode.text?.inkBounds)
    XCTAssertNil(secureNode.text?.layoutBounds)
    XCTAssertNil(secureNode.text?.isTruncated)
    XCTAssertNil(secureNode.text?.fontMetrics)
    XCTAssertEqual(fontMetricsCalls, 1)

    // Invalid/non-finite node sanitized cleanly.
    let invalidNode = report.nodes[2]
    XCTAssertFalse(invalidNode.valid)
    XCTAssertNil(invalidNode.windowScaleFactor)
    XCTAssertNil(invalidNode.actualFrame)
    XCTAssertNil(invalidNode.intrinsicSize)
    XCTAssertEqual(invalidNode.cornerRadius, 0)
    XCTAssertEqual(invalidNode.opacity, 1)

    // JSON round-trip succeeds and never leaks raw text or passwords.
    let jsonData = try report.jsonData(prettyPrinted: true)
    let jsonString = try XCTUnwrap(String(data: jsonData, encoding: .utf8))
    XCTAssertFalse(jsonString.contains("Secret must never appear"))
    XCTAssertFalse(jsonString.contains("SuperSecretPassword123"))
    let decoded = try JSONDecoder().decode(NativeAPIControlDiagnosticsReport.self, from: jsonData)
    XCTAssertEqual(decoded, report)
  }

  @MainActor
  func testLiveBackendCaptureControlDiagnosticsReportsMountedNodes() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable")
    }
    defer { _ = window.close() }
    window.setContentSize(NativeAPI.Size(width: 320, height: 180))
    guard let backend = NativeAPIViewBackend(window: window) else {
      throw XCTSkip("NativeAPI.Window.contentView unavailable")
    }

    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(
        VStack(spacing: 6) {
          Text("Diagnostics Probe")
          Button("Apply") {}
        }
        .padding(8)
      )
    )
    defer { renderer.unmount() }

    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 320, height: 180))
    renderer.mount()
    let upserts = renderer.encodeTreeDelta(forceFull: true).upserts

    let report = backend.captureControlDiagnostics(orderedNodeIDs: upserts.map(\.id))
    XCTAssertEqual(report.schemaVersion, NativeAPIControlDiagnosticsReport.currentSchemaVersion)
    XCTAssertGreaterThanOrEqual(report.summary.totalNodes, 2)
    XCTAssertEqual(report.summary.totalNodes, report.nodes.count)
    XCTAssertGreaterThanOrEqual(report.summary.textControlNodes, 1)
    XCTAssertEqual(report.host.viewFeatureSupport.count, NativeAPIViewDiagnostics.allFeatures.count)
    XCTAssertEqual(report.host.backendFeatureSupport.count, NativeAPIViewDiagnostics.allFeatures.count)

    let encoded = try report.jsonData(prettyPrinted: false)
    let roundTripped = try JSONDecoder().decode(NativeAPIControlDiagnosticsReport.self, from: encoded)
    XCTAssertEqual(roundTripped, report)
  }
}
#endif
