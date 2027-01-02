import Foundation
import UIParity
import XCTest

final class TextDiagnosticsTests: XCTestCase {
  // MARK: - Helpers

  private func makeNode(
    nodeID: UInt32 = 5,
    kind: String = "Text",
    valid: Bool = true,
    clipping: ControlDiagnosticClipping = ControlDiagnosticClipping(clippedByParent: false),
    text: ControlDiagnosticText? = nil,
    featureSupport: [String: String] = [
      "textTruncation": "native",
      "fontWeightResolution": "native",
    ]
  ) -> ControlNodeDiagnostics {
    ControlNodeDiagnostics(
      nodeID: nodeID,
      parentID: 4,
      depth: 4,
      childCount: 0,
      kind: kind,
      nativeViewID: 335_544_326,
      valid: valid,
      mounted: true,
      isVisible: true,
      requestedBackend: "winUi3",
      actualBackend: "winUi3",
      backendFellBack: false,
      backendName: "WinUI3",
      windowScaleFactor: 1.5,
      logicalFrame: ControlDiagnosticRect(x: 14, y: 18, width: 119, height: 48),
      actualFrame: ControlDiagnosticRect(x: 14, y: 18.9, width: 119.33, height: 48),
      clipping: clipping,
      text: text,
      featureSupport: featureSupport
    )
  }

  private func makeFontMetrics(
    resolvedFamily: String? = "Segoe UI Variable Small",
    isFallback: Bool = false,
    fontSize: Double = 13,
    ascent: Double = 14.0283203125,
    descent: Double = 3.2626953125,
    lineHeight: Double = 17.291015625
  ) -> ControlDiagnosticFontMetrics {
    ControlDiagnosticFontMetrics(
      resolvedFamily: resolvedFamily,
      isFallback: isFallback,
      fontSize: fontSize,
      ascent: ascent,
      descent: descent,
      leading: 0,
      lineHeight: lineHeight,
      capHeight: 9.1025390625,
      xHeight: 6.65869140625
    )
  }

  // MARK: - 1. Font Requested vs Actual & Fallback

  func testFontFallbackSubstitutionAndMetricDeltas() {
    // Explicit font fallback.
    let fallbackNode = makeNode(
      nodeID: 10,
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: false,
        requestedFontFamily: "MissingFamily",
        requestedFontSize: 14,
        requestedFontWeight: 600,
        requestedFontItalic: false,
        actualFontFamily: "Segoe UI",
        isFontFallback: true,
        actualFontWeight: 400,
        actualFontSize: 13.5,
        fontMetrics: makeFontMetrics(resolvedFamily: "Segoe UI", isFallback: true, fontSize: 13.5)
      )
    )
    let fallbackResult = TextDiagnostics.evaluate(node: fallbackNode)
    XCTAssertEqual(fallbackResult.font.availability, .available)
    XCTAssertEqual(fallbackResult.font.status, .fallback)
    XCTAssertEqual(fallbackResult.font.reportedFallback, true)
    XCTAssertEqual(fallbackResult.font.familyMatches, false)
    XCTAssertEqual(fallbackResult.font.requested.family, "MissingFamily")
    XCTAssertEqual(fallbackResult.font.actual.family, "Segoe UI")
    XCTAssertEqual(fallbackResult.font.sizeDeltaPt, -0.5)
    XCTAssertEqual(fallbackResult.font.weightDelta, -200)
    XCTAssertTrue(fallbackResult.signals.contains { $0.code == "font-fallback" && $0.severity == .advisory })
    XCTAssertFalse(fallbackResult.hasFailure)

    // Family substitution without native fallback flag (observed on WinUI3: Segoe UI -> Segoe UI Variable Text).
    let substitutedNode = makeNode(
      nodeID: 27,
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: true,
        requestedFontFamily: "Segoe UI",
        requestedFontSize: 13,
        requestedFontWeight: 400,
        actualFontFamily: "Segoe UI Variable Text",
        isFontFallback: false,
        actualFontWeight: 400,
        actualFontSize: 13,
        fontMetrics: makeFontMetrics(resolvedFamily: "Segoe UI Variable Text", isFallback: false)
      )
    )
    let substitutedResult = TextDiagnostics.evaluate(node: substitutedNode)
    XCTAssertEqual(substitutedResult.font.status, .substituted)
    XCTAssertEqual(substitutedResult.font.reportedFallback, false)
    XCTAssertEqual(substitutedResult.font.familyMatches, false)
    XCTAssertTrue(
      substitutedResult.signals.contains { $0.code == "font-family-substituted" && $0.severity == .advisory }
    )

    // Matched family with weight delta (observed on WinUI3 node 5: 400 -> 510).
    let deltaNode = makeNode(
      nodeID: 5,
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: true,
        requestedFontFamily: "Segoe UI Variable Small",
        requestedFontSize: 13,
        requestedFontWeight: 400,
        actualFontFamily: "Segoe UI Variable Small",
        isFontFallback: false,
        actualFontWeight: 510,
        actualFontSize: 13
      )
    )
    let deltaResult = TextDiagnostics.evaluate(node: deltaNode)
    XCTAssertEqual(deltaResult.font.status, .matchedWithDelta)
    XCTAssertEqual(deltaResult.font.familyMatches, true)
    XCTAssertEqual(deltaResult.font.weightDelta, 110)
    XCTAssertEqual(deltaResult.font.sizeDeltaPt, 0)
  }

  // MARK: - 2. Native Truncation vs Visible Content Conflict (Signal, NOT Automatic Failure)

  func testNativeTruncationVsVisibleContentConflictsAreSignalsNotFailures() {
    // Case A: native reports isTruncated == true, but actual displayed text matches expected text completely.
    let truncatedNode = makeNode(
      nodeID: 20,
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: true,
        isTruncated: true
      )
    )
    let resultA = TextDiagnostics.evaluate(
      node: truncatedNode,
      sample: TextDiagnosticSampleInput(
        sampleID: "tail.conflict.native-true-visible-complete",
        expectedText: "Short label",
        actualDisplayedText: "Short label",
        displayedTextSource: .accessibility
      )
    )
    XCTAssertEqual(resultA.truncation.nativeTruncated, true)
    XCTAssertEqual(resultA.truncation.visibleContent, .complete)
    XCTAssertEqual(resultA.truncation.visibleContentSource, .displayedTextComparison)
    XCTAssertEqual(resultA.truncation.conflict, .nativeTruncatedButVisibleContentComplete)
    XCTAssertFalse(resultA.truncation.isAutomaticFailure)
    XCTAssertTrue(resultA.hasConflict)
    XCTAssertFalse(resultA.hasFailure)
    XCTAssertTrue(
      resultA.signals.contains {
        $0.code == "truncation-visible-content-conflict" && $0.severity == .conflict
      }
    )

    // Case B: native reports isTruncated == false, but visible content is incomplete/clipped.
    let unflaggedClippedNode = makeNode(
      nodeID: 21,
      clipping: ControlDiagnosticClipping(
        clippedByParent: false,
        hasContentOverflow: true,
        clippedBySelfOverflow: true,
        overflowsHorizontally: true
      ),
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: false,
        isTruncated: false
      )
    )
    let resultB = TextDiagnostics.evaluate(node: unflaggedClippedNode)
    XCTAssertEqual(resultB.truncation.nativeTruncated, false)
    XCTAssertEqual(resultB.truncation.visibleContent, .incomplete)
    XCTAssertEqual(resultB.truncation.visibleContentSource, .nodeClipping)
    XCTAssertEqual(resultB.truncation.conflict, .nativeNotTruncatedButVisibleContentIncomplete)
    XCTAssertFalse(resultB.truncation.isAutomaticFailure)
    XCTAssertTrue(resultB.hasConflict)
    XCTAssertFalse(resultB.hasFailure)

    // Case C: caller explicit visibleContent observation overrides clipping.
    let resultC = TextDiagnostics.evaluate(
      node: truncatedNode,
      sample: TextDiagnosticSampleInput(visibleContent: .incomplete)
    )
    XCTAssertEqual(resultC.truncation.conflict, .none)
    XCTAssertFalse(resultC.hasConflict)
    XCTAssertFalse(resultC.hasFailure)
  }

  // MARK: - 3. Expected vs Actual Displayed Text & Ellipsis

  func testExpectedVsActualDisplayedTextAndEllipsisVariants() {
    let node = makeNode(
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: true,
        isTruncated: true
      )
    )

    // Tail Unicode ellipsis introduced by truncation.
    let tailResult = TextDiagnostics.evaluate(
      node: node,
      sample: TextDiagnosticSampleInput(
        expectedText: "CrossSwift typography truncation sample",
        actualDisplayedText: "CrossSwift typography\u{2026}",
        displayedTextSource: .nativeControl
      )
    )
    XCTAssertEqual(tailResult.content.availability, .available)
    XCTAssertEqual(tailResult.content.comparison, .truncated)
    XCTAssertEqual(tailResult.content.displayedTextSource, .nativeControl)
    XCTAssertEqual(tailResult.content.expectedCharacterCount, 39)
    XCTAssertEqual(tailResult.content.actualCharacterCount, 22)
    XCTAssertEqual(tailResult.ellipsis.availability, .available)
    XCTAssertEqual(tailResult.ellipsis.kind, .unicodeEllipsis)
    XCTAssertEqual(tailResult.ellipsis.position, .tail)
    XCTAssertEqual(tailResult.ellipsis.detectedInDisplayedText, true)
    XCTAssertEqual(tailResult.ellipsis.expectedContainsEllipsis, false)
    XCTAssertEqual(tailResult.ellipsis.introducedByTruncation, true)
    XCTAssertFalse(tailResult.scope.inferredTextFromPixels)

    // Middle ASCII ellipsis.
    let middleResult = TextDiagnostics.evaluate(
      node: node,
      sample: TextDiagnosticSampleInput(
        expectedText: "alpha-beta-gamma",
        actualDisplayedText: "alpha...gamma",
        displayedTextSource: .accessibility
      )
    )
    XCTAssertEqual(middleResult.content.comparison, .truncated)
    XCTAssertEqual(middleResult.ellipsis.kind, .asciiEllipsis)
    XCTAssertEqual(middleResult.ellipsis.position, .middle)
    XCTAssertEqual(middleResult.ellipsis.introducedByTruncation, true)

    // Literal ellipsis already present in expected text (not introduced by truncation).
    let literalNode = makeNode(
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: false,
        isTruncated: false
      )
    )
    let literalResult = TextDiagnostics.evaluate(
      node: literalNode,
      sample: TextDiagnosticSampleInput(
        expectedText: "Loading...",
        actualDisplayedText: "Loading...",
        displayedTextSource: .nativeControl
      )
    )
    XCTAssertEqual(literalResult.content.comparison, .exactMatch)
    XCTAssertEqual(literalResult.ellipsis.kind, .asciiEllipsis)
    XCTAssertEqual(literalResult.ellipsis.expectedContainsEllipsis, true)
    XCTAssertEqual(literalResult.ellipsis.introducedByTruncation, false)

    // Native ellipsis reported without displayed string.
    let nativeOnlyResult = TextDiagnostics.evaluate(
      node: node,
      sample: TextDiagnosticSampleInput(nativeEllipsisReported: true)
    )
    XCTAssertEqual(nativeOnlyResult.content.availability, .unavailable)
    XCTAssertEqual(nativeOnlyResult.ellipsis.availability, .available)
    XCTAssertEqual(nativeOnlyResult.ellipsis.kind, .nativeReported)
    XCTAssertEqual(nativeOnlyResult.ellipsis.position, .unknown)
    XCTAssertEqual(nativeOnlyResult.ellipsis.introducedByTruncation, true)

    // Unrelated text mismatch.
    let mismatchResult = TextDiagnostics.evaluate(
      node: literalNode,
      sample: TextDiagnosticSampleInput(
        expectedText: "Submit",
        actualDisplayedText: "Cancel",
        displayedTextSource: .accessibility
      )
    )
    XCTAssertEqual(mismatchResult.content.comparison, .mismatch)
    XCTAssertTrue(mismatchResult.signals.contains { $0.code == "displayed-text-mismatch" })
  }

  // MARK: - 4. Line Count & Baseline

  func testLineCountAndBaselineDiagnostics() {
    let node = makeNode(
      nodeID: 6,
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: true,
        lineLimit: 2,
        lineCount: 3,
        firstBaseline: 11.833333,
        lastBaseline: 46.415364,
        fontMetrics: makeFontMetrics()
      )
    )
    let result = TextDiagnostics.evaluate(
      node: node,
      sample: TextDiagnosticSampleInput(
        expectedLineCount: 2,
        expectedFirstBaselinePt: 12.0,
        expectedLastBaselinePt: 29.291016
      )
    )

    XCTAssertEqual(result.lineCount.availability, .available)
    XCTAssertEqual(result.lineCount.actual, 3)
    XCTAssertEqual(result.lineCount.expected, 2)
    XCTAssertEqual(result.lineCount.lineLimit, 2)
    XCTAssertEqual(result.lineCount.delta, 1)
    XCTAssertEqual(result.lineCount.matchesExpected, false)
    XCTAssertEqual(result.lineCount.exceedsLineLimit, true)
    XCTAssertTrue(result.signals.contains { $0.code == "line-count-mismatch" })
    XCTAssertTrue(result.signals.contains { $0.code == "line-count-exceeds-limit" })

    XCTAssertEqual(result.baseline.availability, .available)
    XCTAssertEqual(result.baseline.firstBaselinePt ?? -1, 11.833333, accuracy: 1e-6)
    XCTAssertEqual(result.baseline.lastBaselinePt ?? -1, 46.415364, accuracy: 1e-6)
    XCTAssertEqual(result.baseline.baselineSpanPt ?? -1, 34.582031, accuracy: 1e-6)
    XCTAssertEqual(result.baseline.firstBaselineDeltaPt ?? 0, -0.166667, accuracy: 1e-6)
    XCTAssertEqual(result.baseline.ascentPt ?? -1, 14.0283203125, accuracy: 1e-6)
    XCTAssertEqual(result.baseline.descentPt ?? -1, 3.2626953125, accuracy: 1e-6)
    XCTAssertEqual(result.baseline.lineHeightPt ?? -1, 17.291015625, accuracy: 1e-6)
  }

  // MARK: - 5. Unavailable Data Representation

  func testUnavailableDataIsExplicitlyRepresentedWhenBackendOmitsFields() {
    let missingTextNode = makeNode(nodeID: 30, kind: "Text", text: nil)
    let missingResult = TextDiagnostics.evaluate(node: missingTextNode)
    XCTAssertEqual(missingResult.classification, .unavailable)
    XCTAssertEqual(missingResult.availability, .unavailable)
    XCTAssertEqual(missingResult.font.availability, .unavailable)
    XCTAssertEqual(missingResult.content.availability, .unavailable)
    XCTAssertEqual(missingResult.ellipsis.availability, .unavailable)
    XCTAssertEqual(missingResult.truncation.availability, .unavailable)
    XCTAssertEqual(missingResult.truncation.conflict, .unavailable)
    XCTAssertEqual(missingResult.lineCount.availability, .unavailable)
    XCTAssertEqual(missingResult.baseline.availability, .unavailable)
    XCTAssertTrue(missingResult.hasUnavailableData)
    XCTAssertTrue(missingResult.unavailableFields.contains("textDiagnostics"))
    XCTAssertTrue(missingResult.unavailableFields.contains("displayedText"))
    XCTAssertTrue(missingResult.unavailableFields.contains("lineCount"))
    XCTAssertTrue(missingResult.unavailableFields.contains("firstBaseline"))
    XCTAssertTrue(
      missingResult.signals.contains {
        $0.code == "text-diagnostics-unavailable" && $0.severity == .unavailable
      }
    )

    // Backend marks text.available == false.
    let unavailableTextNode = makeNode(
      nodeID: 31,
      text: ControlDiagnosticText(
        isTextControl: true,
        available: false,
        isSecure: false,
        hasTextRuns: false,
        lineCount: 2,
        firstBaseline: 12.0
      )
    )
    let unavailableResult = TextDiagnostics.evaluate(node: unavailableTextNode)
    XCTAssertEqual(unavailableResult.classification, .plainText)
    XCTAssertEqual(unavailableResult.availability, .unavailable)
    XCTAssertNil(unavailableResult.lineCount.actual)
    XCTAssertNil(unavailableResult.baseline.firstBaselinePt)
    XCTAssertTrue(unavailableResult.unavailableFields.contains("textDiagnostics"))
  }

  // MARK: - 6. Secure Text Handling (Zero Leakage & Misclassification Guard)

  func testSecureControlRedactsRawSecretsAndDetectsMisclassificationOrLeakedGeometry() throws {
    let secret = "S3cr3t-P@ssw0rd!"

    // Properly redacted secure node from backend, even if caller passes raw text in sample input.
    let secureNode = makeNode(
      nodeID: 40,
      kind: "TextField",
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: true,
        hasTextRuns: false,
        requestedFontFamily: "Segoe UI",
        requestedFontSize: 13,
        requestedFontWeight: 400,
        actualFontFamily: "Segoe UI",
        isFontFallback: false,
        actualFontWeight: 400,
        actualFontSize: 13
      )
    )
    let secureResult = TextDiagnostics.evaluate(
      node: secureNode,
      sample: TextDiagnosticSampleInput(
        sampleID: "secure.password",
        expectedText: secret,
        actualDisplayedText: secret,
        displayedTextSource: .nativeControl,
        expectedLineCount: 1,
        expectedFirstBaselinePt: 12.0
      )
    )
    XCTAssertEqual(secureResult.classification, .secureText)
    XCTAssertEqual(secureResult.availability, .redacted)
    XCTAssertTrue(secureResult.secureHandling.isSecureControl)
    XCTAssertTrue(secureResult.secureHandling.redacted)
    XCTAssertEqual(secureResult.secureHandling.sourceReportedSecure, true)
    XCTAssertFalse(secureResult.secureHandling.sourceLeakedSensitiveGeometry)
    XCTAssertTrue(secureResult.secureHandling.sourceSuppliedRawTextRedacted)
    XCTAssertFalse(secureResult.hasFailure)

    // Non-sensitive font styling remains available, while all sensitive text/geometry fields are redacted.
    XCTAssertEqual(secureResult.font.status, .exactMatch)
    XCTAssertEqual(secureResult.content.availability, .redacted)
    XCTAssertNil(secureResult.content.expectedText)
    XCTAssertNil(secureResult.content.actualDisplayedText)
    XCTAssertNil(secureResult.content.expectedCharacterCount)
    XCTAssertNil(secureResult.content.actualCharacterCount)
    XCTAssertEqual(secureResult.ellipsis.availability, .redacted)
    XCTAssertEqual(secureResult.truncation.availability, .redacted)
    XCTAssertEqual(secureResult.truncation.conflict, .redacted)
    XCTAssertEqual(secureResult.lineCount.availability, .redacted)
    XCTAssertEqual(secureResult.baseline.availability, .redacted)

    // Serialized JSON must never contain the raw secret.
    let encoded = try secureResult.jsonData(prettyPrinted: false)
    let jsonString = try XCTUnwrap(String(data: encoded, encoding: .utf8))
    XCTAssertFalse(jsonString.contains(secret))
    let decoded = try TextNodeDiagnostics.decode(from: encoded)
    XCTAssertEqual(decoded, secureResult)

    // Backend misclassifies a SecureField (isSecure == false) AND leaks lineCount/baseline.
    let misclassifiedSecureNode = makeNode(
      nodeID: 41,
      kind: "SecureField",
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: false,
        lineCount: 1,
        firstBaseline: 12.0,
        isTruncated: false
      )
    )
    let auditResult = TextDiagnostics.evaluate(
      node: misclassifiedSecureNode,
      sample: TextDiagnosticSampleInput(expectedText: secret)
    )
    XCTAssertEqual(auditResult.classification, .secureText)
    XCTAssertTrue(auditResult.secureHandling.redacted)
    XCTAssertTrue(auditResult.secureHandling.sourceLeakedSensitiveGeometry)
    XCTAssertNil(auditResult.lineCount.actual)
    XCTAssertNil(auditResult.baseline.firstBaselinePt)
    XCTAssertNil(auditResult.content.expectedText)
    XCTAssertTrue(auditResult.hasFailure)
    XCTAssertTrue(auditResult.signals.contains { $0.code == "secure-control-misclassified" && $0.severity == .failure })
    XCTAssertTrue(auditResult.signals.contains { $0.code == "secure-geometry-leaked" && $0.severity == .failure })
  }

  // MARK: - 7. Real/Representative ControlDiagnosticsReport Sample & JSON Round-Trip

  func testRepresentativeControlDiagnosticsReportEvaluationAndRoundTrip() throws {
    let host = ControlHostDiagnostics(
      requestedBackend: "winUi3",
      actualBackend: "winUi3",
      backendFellBack: false,
      backendName: "WinUI3",
      diagnosticsValid: true,
      mounted: true,
      isVisible: true,
      windowScaleFactor: 1.5,
      hostWindowFocused: false
    )
    // Mirrors nodes 1, 5, 24, 27 from desktop-text-tail-light-diagnostics.json.
    let container = makeNode(nodeID: 1, kind: "Container", text: nil)
    let node5 = makeNode(
      nodeID: 5,
      clipping: ControlDiagnosticClipping(
        clippedByParent: false,
        hasContentOverflow: true,
        clippedBySelfOverflow: true,
        overflowsVertically: true
      ),
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: true,
        requestedFontFamily: "Segoe UI Variable Small",
        requestedFontSize: 13,
        requestedFontWeight: 400,
        requestedFontItalic: false,
        actualFontFamily: "Segoe UI Variable Small",
        isFontFallback: false,
        actualFontWeight: 510,
        actualFontSize: 13,
        lineCount: 3,
        firstBaseline: 12.233328819274902,
        lastBaseline: 46.8153600692749,
        isTruncated: true,
        labelClipMargins: ControlDiagnosticEdgeInsets(top: 0, right: 0, bottom: 4.330242156982422, left: 0),
        fontMetrics: makeFontMetrics()
      )
    )
    let node24 = makeNode(
      nodeID: 24,
      clipping: ControlDiagnosticClipping(clippedByParent: false, hasContentOverflow: true),
      text: ControlDiagnosticText(
        isTextControl: true,
        available: true,
        isSecure: false,
        hasTextRuns: false,
        lineLimit: 2,
        requestedFontFamily: "Segoe UI",
        requestedFontSize: 13,
        requestedFontWeight: 400,
        requestedFontItalic: false,
        actualFontFamily: "Segoe UI Variable Text",
        isFontFallback: false,
        actualFontWeight: 400,
        actualFontSize: 13,
        lineCount: 2,
        firstBaseline: 14.113332748413086,
        lastBaseline: 31.448781967163086,
        isTruncated: true,
        labelClipMargins: ControlDiagnosticEdgeInsets(top: 0, right: 0, bottom: 0, left: 0),
        fontMetrics: makeFontMetrics(resolvedFamily: "Segoe UI Variable Text", isFallback: false)
      )
    )

    let nodes = [container, node5, node24]
    let report = ControlDiagnosticsReport(
      host: host,
      summary: ControlDiagnosticsReport.recomputeSummary(for: nodes),
      nodes: nodes
    )
    try report.validate()

    let results = TextDiagnostics.evaluateTextNodes(
      in: report,
      samplesByNodeID: [
        5: TextDiagnosticSampleInput(sampleID: "desktop.text.tail.rich.full"),
        24: TextDiagnosticSampleInput(
          sampleID: "desktop.text.tail.fallback.twoLines",
          expectedLineCount: 2
        ),
      ]
    )

    // Container node 1 is excluded; nodes 5 and 24 are evaluated independently in order.
    XCTAssertEqual(results.map(\.nodeID), [5, 24])

    let diag5 = results[0]
    XCTAssertEqual(diag5.sampleID, "desktop.text.tail.rich.full")
    XCTAssertEqual(diag5.font.status, .matchedWithDelta)
    XCTAssertEqual(diag5.truncation.nativeTruncated, true)
    XCTAssertEqual(diag5.truncation.visibleContent, .incomplete)
    XCTAssertEqual(diag5.truncation.conflict, .none)
    XCTAssertEqual(diag5.truncation.hasPositiveLabelClipMargins, true)
    XCTAssertEqual(diag5.lineCount.actual, 3)
    XCTAssertEqual(diag5.baseline.baselineSpanPt ?? -1, 34.58203125, accuracy: 1e-6)
    XCTAssertFalse(diag5.hasFailure)

    let diag24 = results[1]
    XCTAssertEqual(diag24.sampleID, "desktop.text.tail.fallback.twoLines")
    XCTAssertEqual(diag24.font.status, .substituted)
    XCTAssertEqual(diag24.truncation.nativeTruncated, true)
    XCTAssertEqual(diag24.truncation.visibleContent, .unavailable)
    XCTAssertEqual(diag24.truncation.conflict, .unavailable)
    XCTAssertEqual(diag24.truncation.hasPositiveLabelClipMargins, false)
    XCTAssertEqual(diag24.lineCount.matchesExpected, true)
    XCTAssertEqual(diag24.lineCount.exceedsLineLimit, false)
    XCTAssertFalse(diag24.hasFailure)

    // Codable JSON round-trip check.
    let encoded = try diag5.jsonData(prettyPrinted: true)
    let decoded = try TextNodeDiagnostics.decode(from: encoded)
    XCTAssertEqual(decoded, diag5)
  }
}

extension TextDiagnosticsTests {
  func testRendererLabelDoesNotCertifyVisibleGlyphsOrOverrideNativeFlag() {
    let node = makeNode(text: ControlDiagnosticText(
      isTextControl: true, available: true, isSecure: false, hasTextRuns: true, isTruncated: true))
    for (sample, count) in [("ﬁ…", 2), ("e\u{301}…", 2), ("👩🏽‍💻…", 2), ("A\r\n…", 3)] {
      let report = TextDiagnostics.evaluate(node: node, sample: .init(
        expectedText: sample, actualDisplayedText: sample, displayedTextSource: .rendererLabel,
        nativeTruncated: false))
      XCTAssertEqual(report.content.comparison, .exactMatch)
      XCTAssertEqual(report.content.actualCharacterCount, count)
      XCTAssertEqual(report.ellipsis.position, .tail)
      XCTAssertEqual(report.truncation.nativeTruncated, false)
      XCTAssertEqual(report.truncation.visibleContent, .unavailable)
      XCTAssertEqual(report.truncation.conflict, .unavailable)
    }
  }
}

extension TextDiagnosticsTests {
  func testSubmittedRangesRequireUnambiguousBreaksAndInkBands() throws {
    let lines = try XCTUnwrap(GalleryLabelRange.resolve("ﬁe\u{301}\r\n\n👩🏽‍💻…", nativeLines: 3, visibleBands: 2))
    XCTAssertEqual(lines.map(\.start), [0, 3, 4])
    XCTAssertEqual(lines.map(\.endExclusive), [2, 3, 6])
    XCTAssertEqual(lines.map(\.inkBand), [1, nil, 2])
    XCTAssertEqual(lines.last?.ellipsisOffset, 5)
    XCTAssertNil(GalleryLabelRange.resolve("word wrap", nativeLines: 2, visibleBands: 2))
    XCTAssertNil(GalleryLabelRange.resolve("A\nB", nativeLines: 2, visibleBands: 1))
  }
}
