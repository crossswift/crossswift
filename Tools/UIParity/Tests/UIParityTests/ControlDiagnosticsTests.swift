import Foundation
import UIParity
import XCTest

final class ControlDiagnosticsTests: XCTestCase {
  private static func probeAppDirectoryURL() -> URL {
    // .../Tools/UIParity/Tests/UIParityTests/ControlDiagnosticsTests.swift
    // -> .../Tools/UIParity/Examples/ProbeApp
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Examples/ProbeApp", isDirectory: true)
  }

  private func sampleReport() -> ControlDiagnosticsReport {
    let features: [String: String] = [
      "fixedLineHeight": "native",
      "textTruncation": "approximate",
      "fontWeightResolution": "native",
      "roundedCornerClipping": "approximate",
      "antialiasing": "native",
      "partialCapture": "native",
      "frameNotification": "approximate",
    ]
    let host = ControlHostDiagnostics(
      requestedBackend: "winUi3",
      actualBackend: "native",
      backendFellBack: true,
      backendName: "Win32/GDI",
      diagnosticsValid: true,
      mounted: true,
      isVisible: true,
      windowScaleFactor: 1.5,
      hostWindowFocused: false,
      hostWindowIsKey: false,
      boundsInRoot: ControlDiagnosticRect(x: 0, y: 0, width: 304, height: 672),
      visibleBoundsInRoot: ControlDiagnosticRect(x: 0, y: 0, width: 304, height: 672),
      screenBounds: ControlDiagnosticRect(x: 100, y: 120, width: 304, height: 672),
      viewFeatureSupport: features,
      backendFeatureSupport: features
    )
    let clippedLabel = ControlNodeDiagnostics(
      nodeID: 10,
      parentID: nil,
      depth: 0,
      childCount: 0,
      kind: "Text",
      nativeViewID: 100,
      valid: true,
      mounted: true,
      isVisible: true,
      isEnabled: true,
      isClipToBounds: true,
      cornerRadius: 4,
      opacity: 1,
      requestedBackend: "winUi3",
      actualBackend: "native",
      backendFellBack: true,
      backendName: "Win32/GDI",
      windowScaleFactor: 1.5,
      logicalFrame: ControlDiagnosticRect(x: 10, y: 20, width: 120, height: 18),
      requestedFrame: ControlDiagnosticRect(x: 10, y: 20, width: 120, height: 18),
      actualFrame: ControlDiagnosticRect(x: 10, y: 18, width: 120, height: 22),
      frameDelta: ControlDiagnosticFrameDelta(dx: 0, dy: -2, dWidth: 0, dHeight: 4, maxAbsDeltaPt: 4),
      boundsInRoot: ControlDiagnosticRect(x: 10, y: 18, width: 120, height: 22),
      visibleBoundsInRoot: ControlDiagnosticRect(x: 10, y: 18, width: 100, height: 20),
      intrinsicSize: ControlDiagnosticSize(width: 148, height: 18),
      clipping: ControlDiagnosticClipping(
        clippedByParent: true,
        parentClipBoundsInRoot: ControlDiagnosticRect(x: 0, y: 0, width: 110, height: 38),
        insideScrollViewport: true,
        scrollViewportDepth: 1,
        clippedByScrollViewport: true,
        scrollViewportBoundsInRoot: ControlDiagnosticRect(x: 0, y: 0, width: 110, height: 38),
        hasContentOverflow: true,
        clippedBySelfOverflow: true,
        overflowsHorizontally: true,
        overflowsVertically: false
      ),
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: false,
        lineLimit: 1,
        requestedFontFamily: "MissingFamily",
        requestedFontSize: 14,
        requestedFontWeight: 600,
        requestedFontItalic: false,
        actualFontFamily: "Segoe UI",
        isFontFallback: true,
        actualFontWeight: 600,
        actualFontSize: 14,
        lineCount: 1,
        firstBaseline: 12.5,
        lastBaseline: 12.5,
        inkBounds: ControlDiagnosticRect(x: 0, y: 1.5, width: 118, height: 14.5),
        layoutBounds: ControlDiagnosticRect(x: 0, y: 0, width: 120, height: 18),
        isTruncated: true,
        labelContentInsets: ControlDiagnosticEdgeInsets(top: 1, right: 2, bottom: 1, left: 2),
        labelClipMargins: ControlDiagnosticEdgeInsets(top: 0, right: 1.5, bottom: 0.5, left: 0),
        fontMetrics: ControlDiagnosticFontMetrics(
          resolvedFamily: "Segoe UI",
          isFallback: true,
          fontSize: 14,
          ascent: 11.5,
          descent: 3.5,
          leading: 1.0,
          lineHeight: 16.0,
          capHeight: 10.0,
          xHeight: 7.0
        )
      ),
      featureSupport: features
    )
    let secureField = ControlNodeDiagnostics(
      nodeID: 11,
      parentID: nil,
      depth: 0,
      childCount: 0,
      kind: "TextField",
      nativeViewID: 101,
      valid: true,
      mounted: true,
      isVisible: true,
      requestedBackend: "native",
      actualBackend: "native",
      backendFellBack: false,
      backendName: "Win32/GDI",
      windowScaleFactor: 1.5,
      logicalFrame: ControlDiagnosticRect(x: 10, y: 50, width: 140, height: 24),
      actualFrame: ControlDiagnosticRect(x: 10, y: 50, width: 140, height: 24),
      frameDelta: ControlDiagnosticFrameDelta(dx: 0, dy: 0, dWidth: 0, dHeight: 0, maxAbsDeltaPt: 0),
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: true,
        hasTextRuns: false,
        requestedFontFamily: "Segoe UI",
        requestedFontSize: 13,
        requestedFontWeight: 400,
        requestedFontItalic: false,
        actualFontFamily: "Segoe UI"
      ),
      featureSupport: features
    )
    let nodes = [clippedLabel, secureField]
    let summary = ControlDiagnosticsReport.recomputeSummary(for: nodes)
    return ControlDiagnosticsReport(host: host, summary: summary, nodes: nodes)
  }

  func testControlDiagnosticsSchemaRoundTripValidationAndQueries() throws {
    let report = sampleReport()
    try report.validate()

    let encoded = try report.jsonData(prettyPrinted: true)
    let decoded = try ControlDiagnosticsReport.decode(from: encoded)
    XCTAssertEqual(decoded, report)
    try decoded.validate()

    XCTAssertEqual(decoded.summary.totalNodes, 2)
    XCTAssertEqual(decoded.summary.backendFallbackNodes, 1)
    XCTAssertEqual(decoded.summary.clippedByParentNodes, 1)
    XCTAssertEqual(decoded.summary.clippedByScrollViewportNodes, 1)
    XCTAssertEqual(decoded.summary.clippedBySelfOverflowNodes, 1)
    XCTAssertEqual(decoded.summary.fontFallbackNodes, 1)
    XCTAssertEqual(decoded.summary.truncatedTextNodes, 1)
    XCTAssertEqual(decoded.summary.secureTextNodes, 1)
    XCTAssertEqual(decoded.summary.geometryMismatchNodes, 1)
    XCTAssertEqual(decoded.summary.maxFrameDeltaPt, 4.0)
    XCTAssertEqual(decoded.clippedNodes.map(\.nodeID), [10])
    XCTAssertEqual(decoded.fontFallbackNodes.map(\.nodeID), [10])
    XCTAssertEqual(decoded.backendFallbackNodes.map(\.nodeID), [10])
  }

  func testValidationRejectsSecureGeometryLeakDuplicateNodesAndSummaryDrift() throws {
    let valid = sampleReport()

    let leakedSecure = ControlNodeDiagnostics(
      nodeID: 99,
      kind: "TextField",
      nativeViewID: 999,
      valid: true,
      mounted: true,
      isVisible: true,
      requestedBackend: "native",
      actualBackend: "native",
      backendFellBack: false,
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: true,
        hasTextRuns: false,
        lineCount: 1
      )
    )
    let leakedReport = ControlDiagnosticsReport(
      host: valid.host,
      summary: ControlDiagnosticsReport.recomputeSummary(for: [leakedSecure]),
      nodes: [leakedSecure]
    )
    XCTAssertThrowsError(try leakedReport.validate()) { error in
      XCTAssertEqual(error as? ControlDiagnosticsValidationError, .secureGeometryExposed(nodeID: 99))
    }

    let duplicateReport = ControlDiagnosticsReport(
      host: valid.host,
      summary: ControlDiagnosticsReport.recomputeSummary(for: [valid.nodes[0], valid.nodes[0]]),
      nodes: [valid.nodes[0], valid.nodes[0]]
    )
    XCTAssertThrowsError(try duplicateReport.validate()) { error in
      XCTAssertEqual(error as? ControlDiagnosticsValidationError, .duplicateNodeID(10))
    }

    let driftedSummary = ControlDiagnosticsSummary(
      totalNodes: 2,
      validDiagnosticsNodes: 2,
      invalidDiagnosticsNodes: 0,
      mountedNodes: 2,
      visibleNodes: 2,
      backendFallbackNodes: 0,
      clippedByParentNodes: 1,
      clippedByScrollViewportNodes: 1,
      clippedBySelfOverflowNodes: 1,
      overflowingNodes: 1,
      textControlNodes: 2,
      fontFallbackNodes: 1,
      truncatedTextNodes: 1,
      secureTextNodes: 1,
      geometryMismatchNodes: 1,
      maxFrameDeltaPt: 4.0
    )
    let driftedReport = ControlDiagnosticsReport(
      host: valid.host,
      summary: driftedSummary,
      nodes: valid.nodes
    )
    XCTAssertThrowsError(try driftedReport.validate()) { error in
      XCTAssertEqual(
        error as? ControlDiagnosticsValidationError,
        .summaryMismatch(field: "backendFallbackNodes")
      )
    }
  }

  func testProbeAppHasZeroConditionalCompilationDirectivesAndPreservesCaptureContracts() throws {
    let probeRoot = Self.probeAppDirectoryURL()
    let enumerator = try XCTUnwrap(
      FileManager.default.enumerator(
        at: probeRoot,
        includingPropertiesForKeys: [.isRegularFileKey]
      )
    )

    var swiftFiles: [URL] = []
    for case let url as URL in enumerator {
      if url.pathExtension == "swift" {
        swiftFiles.append(url)
      }
    }
    XCTAssertFalse(swiftFiles.isEmpty, "Expected ProbeApp Swift source files under \(probeRoot.path)")

    var violations: [String] = []
    for fileURL in swiftFiles.sorted(by: { $0.path < $1.path }) {
      let contents = try String(contentsOf: fileURL, encoding: .utf8)
      for (lineIndex, rawLine) in contents.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#if ")
          || trimmed == "#if"
          || trimmed.hasPrefix("#elseif ")
          || trimmed == "#else"
          || trimmed == "#endif"
        {
          violations.append("\(fileURL.lastPathComponent):\(lineIndex + 1): \(trimmed)")
        }
      }
    }
    XCTAssertEqual(
      violations,
      [],
      "ProbeApp must contain zero #if/#elseif/#else/#endif directives: \(violations)"
    )

    // Verify screenshot filenames and control-diagnostics integration in DesktopShapeProbe & NativeCapture.
    let probeSource = try String(
      contentsOf: probeRoot.appendingPathComponent("Desktop/DesktopShapeProbe.swift"),
      encoding: .utf8
    )
    let captureSource = try String(
      contentsOf: probeRoot.appendingPathComponent("Desktop/NativeCapture.swift"),
      encoding: .utf8
    )

    XCTAssertTrue(probeSource.contains("name: \"\\(name)-screen-\\(index)\""))
    XCTAssertTrue(probeSource.contains("name: \"\\(stem)-before\""))
    XCTAssertTrue(probeSource.contains("name: \"\\(stem)-after\""))
    XCTAssertTrue(probeSource.contains("backend.captureControlDiagnostics(orderedNodeIDs:"))
    XCTAssertTrue(probeSource.contains("-diagnostics.json"))
    XCTAssertTrue(captureSource.contains("image.saveToFile(name + \".png\")"))
    XCTAssertTrue(captureSource.contains("name + \"-host.json\""))
    XCTAssertTrue(captureSource.contains("NativeAPIViewDiagnostics.featureSupportMap(for: view)"))
    XCTAssertTrue(captureSource.contains("NativeAPIViewDiagnostics.backendFeatureSupportMap(for: backend)"))
  }
}
