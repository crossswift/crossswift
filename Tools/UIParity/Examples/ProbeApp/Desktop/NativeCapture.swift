import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import UIParityFrameDiagnostics

extension DesktopShapeProbe {
  static func configureCaptureBackend() throws {
    guard let value = ProcessInfo.processInfo.environment["PARITY_VIEW_BACKEND"] else { return }
    let backend: NativeAPI.ViewBackend
    switch value.lowercased() {
    case "winui3": backend = .winUi3
    case "native": backend = .native
    default: throw CaptureError.invalidArguments("PARITY_VIEW_BACKEND must be winui3 or native")
    }
    // Initialize the requested XAML provider before creating the application.
    guard NativeAPI.View.isBackendSupported(backend),
      NativeAPI.View.setDefaultBackend(backend)
    else {
      throw CaptureError.invalidArguments("Requested backend is unavailable: " + value)
    }
  }

  static func hostScale(_ window: NativeAPI.Window) throws -> Double {
    let scale = window.scaleFactor
    guard scale.isFinite, scale > 0 else { throw CaptureError.wrongSize }
    return scale
  }

  private static func frameCaptureStage(_ stage: NativeAPI.ViewFrameStage) -> FrameCaptureStage {
    switch stage {
    case .none:
      return .none
    case .layoutCommitted:
      return .layoutCommitted
    case .painted:
      return .painted
    case .presented:
      return .presented
    case .capturable:
      return .capturable
    }
  }

  private static func frameNotificationStatus(
    _ status: NativeAPI.ViewFrameNotificationStatus
  ) -> FrameNotificationStatus {
    switch status {
    case .none:
      return .none
    case .completed:
      return .completed
    case .coalesced:
      return .coalesced
    case .windowHidden:
      return .windowHidden
    case .windowMinimized:
      return .windowMinimized
    case .windowClosed:
      return .windowClosed
    case .viewDetached:
      return .viewDetached
    case .unsupported:
      return .unsupported
    case .unavailable:
      return .unavailable
    }
  }

  // NativeAPI callbacks are delivered on the UI loop driven by this probe.
  // A frame request is a readiness hint. The returned image is checked separately.
  private static func waitForFrame(_ view: NativeAPI.View) -> FrameCaptureMetadata {
    let requiredStage: NativeAPI.ViewFrameStage = .capturable
    let support = view.getFeatureSupport(.frameNotification)
    let guaranteedStage = view.guaranteedFrameStage
    guard support == .native || support == .approximate else {
      return FrameCaptureMetadata(
        outcome: .unsupported,
        featureSupport: String(describing: support),
        guaranteedStage: String(describing: guaranteedStage),
        requestedStage: String(describing: requiredStage),
        requestId: nil,
        matchedUpdateId: nil,
        presentedUpdateId: nil,
        reachedStage: nil,
        status: nil,
        timedOut: false,
        cancelled: false
      )
    }
    let targetViewId = view.id
    var pendingEvents: [FrameNotificationRecord] = []
    let listener = view.addListener { event in
      guard case .frameNotification(
        let viewId,
        let updateId,
        let presentedUpdateId,
        _,
        let requestedStage,
        let reachedStage,
        let status
      ) = event, viewId == targetViewId else {
        return
      }
      pendingEvents.append(
        FrameNotificationRecord(
          viewId: viewId,
          updateId: updateId,
          presentedUpdateId: presentedUpdateId,
          requestedStage: frameCaptureStage(requestedStage),
          reachedStage: frameCaptureStage(reachedStage),
          status: frameNotificationStatus(status)
        )
      )
    }
    defer { _ = view.removeListener(listener) }
    let request = view.requestFrameNotification(requiredStage)
    guard request != 0 else {
      return FrameCaptureMetadata(
        outcome: .failed,
        featureSupport: String(describing: support),
        guaranteedStage: String(describing: guaranteedStage),
        requestedStage: String(describing: requiredStage),
        requestId: 0,
        matchedUpdateId: nil,
        presentedUpdateId: nil,
        reachedStage: nil,
        status: nil,
        timedOut: false,
        cancelled: false
      )
    }
    let result = FrameCaptureClassifier.resolveWait(
      targetViewId: targetViewId,
      requestId: request,
      requiredStage: frameCaptureStage(requiredStage),
      maxPumps: 40,
      drainEvents: {
        let batch = pendingEvents
        pendingEvents.removeAll(keepingCapacity: true)
        return batch
      },
      pump: {
        pump(milliseconds: 5)
      }
    )
    let timedOut = result.outcome == .timeout
    let cancelled = timedOut ? view.cancelFrameNotification(request) : false
    return FrameCaptureMetadata(
      outcome: result.outcome,
      featureSupport: String(describing: support),
      guaranteedStage: String(describing: guaranteedStage),
      requestedStage: result.matched?.requestedStage.rawValue ?? String(describing: requiredStage),
      requestId: request,
      matchedUpdateId: result.matched?.updateId,
      presentedUpdateId: result.matched?.presentedUpdateId,
      reachedStage: result.matched?.reachedStage.rawValue,
      status: result.matched?.status.rawValue,
      timedOut: timedOut,
      cancelled: cancelled
    )
  }

  static func writeControlDiagnostics(
    _ report: NativeAPIControlDiagnosticsReport,
    to path: String
  ) throws {
    let data = try report.jsonData(prettyPrinted: true) + Data([0x0A])
    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
  }

  static func validatedSourceRevision(
    from environment: [String: String] = ProcessInfo.processInfo.environment
  ) throws -> String? {
    guard let raw = environment["PARITY_SOURCE_REVISION"] else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let isHexSHA =
      (7...40).contains(trimmed.count)
      && trimmed.unicodeScalars.allSatisfy { scalar in
        (scalar.value >= 48 && scalar.value <= 57)
          || (scalar.value >= 65 && scalar.value <= 70)
          || (scalar.value >= 97 && scalar.value <= 102)
      }
    guard isHexSHA else {
      throw CaptureError.invalidArguments(
        "PARITY_SOURCE_REVISION must be a 7-40 character hexadecimal git SHA"
      )
    }
    return trimmed.lowercased()
  }

  private static func hostOSMetadata() -> [String: Any] {
    #if os(Windows)
    let platform = "windows"
    #elseif os(Linux)
    let platform = "linux"
    #elseif os(macOS)
    let platform = "macOS"
    #else
    let platform = "unknown"
    #endif
    let version = ProcessInfo.processInfo.operatingSystemVersion
    return [
      "platform": platform,
      "operatingSystemVersion": "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
      "operatingSystemVersionString": ProcessInfo.processInfo.operatingSystemVersionString,
    ]
  }

  static func snapshot(
    _ window: NativeAPI.Window,
    canvas: CGSize,
    name: String,
    controlDiagnostics: NativeAPIControlDiagnosticsReport? = nil,
    controlDiagnosticsFile: String? = nil,
    requireDirectSnapshot: Bool = false,
    requiredHostFocus: Bool? = nil
  ) throws {
    guard let view = window.contentView else { throw CaptureError.noContent }
    let sourceRevision = try validatedSourceRevision()
    let osMetadata = hostOSMetadata()
    if let expectedFocus = requiredHostFocus, window.isFocused != expectedFocus {
      throw CaptureError.focusNotSatisfied(
        expected: expectedFocus,
        actual: window.isFocused,
        phase: "before directSnapshot (\(name))"
      )
    }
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
    var fallbackReason: String?
    var frameCapture: FrameCaptureMetadata?

    func writeHostMetadata(
      hostWindowFocused: Bool,
      captureSucceeded: Bool,
      captureError: Error? = nil
    ) throws {
      var metadata: [String: Any] = [
        "pid": Int(ProcessInfo.processInfo.processIdentifier),
        "backend": String(describing: backend), "capture": source, "scaleFactor": scale,
        "requestedBackend": String(describing: requested),
        "backendFellBack": diagnostics.backendFellBack, "diagnosticsValid": diagnostics.valid,
        "hostWindowFocused": hostWindowFocused,
        "captureSucceeded": captureSucceeded,
        "os": osMetadata,
        "featureSupport": NativeAPIViewDiagnostics.featureSupportMap(for: view),
        "backendFeatureSupport": NativeAPIViewDiagnostics.backendFeatureSupportMap(for: backend),
      ]
      if let sourceRevision {
        metadata["sourceRevision"] = sourceRevision
      }
      if let backendName = diagnostics.backendName, !backendName.isEmpty {
        metadata["backendName"] = backendName
      }
      if let controlDiagnosticsFile {
        metadata["controlDiagnosticsFile"] = controlDiagnosticsFile
      }
      if let summary = controlDiagnostics?.summary {
        metadata["controlDiagnosticsSummary"] = [
          "totalNodes": summary.totalNodes,
          "validDiagnosticsNodes": summary.validDiagnosticsNodes,
          "invalidDiagnosticsNodes": summary.invalidDiagnosticsNodes,
          "backendFallbackNodes": summary.backendFallbackNodes,
          "clippedByParentNodes": summary.clippedByParentNodes,
          "clippedByScrollViewportNodes": summary.clippedByScrollViewportNodes,
          "clippedBySelfOverflowNodes": summary.clippedBySelfOverflowNodes,
          "overflowingNodes": summary.overflowingNodes,
          "textControlNodes": summary.textControlNodes,
          "fontFallbackNodes": summary.fontFallbackNodes,
          "truncatedTextNodes": summary.truncatedTextNodes,
          "secureTextNodes": summary.secureTextNodes,
          "geometryMismatchNodes": summary.geometryMismatchNodes,
          "maxFrameDeltaPt": summary.maxFrameDeltaPt,
        ]
      }
      metadata["captureFallbackReason"] = fallbackReason
      if let frameCapture {
        metadata["frameCapture"] = frameCapture.jsonObject
      }
      if let captureError {
        metadata["captureError"] = String(describing: captureError)
      }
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

    let hostWindowFocused: Bool
    do {
      if NativeAPI.ScreenCapturer.isViewCaptureSupportedForBackend(backend, method: .directSnapshot) {
        frameCapture = waitForFrame(view)
        var result: NativeAPI.ViewCaptureResult?
        let request = NativeAPI.ScreenCapturer.captureView(view, options: .init(
          method: .directSnapshot, clipToAncestors: true, preserveTransparency: false,
          includeCursor: false, regionEnabled: true, region: region)) { result = $0 }
        for _ in 0..<200 {
          if request == 0 || result != nil { break }
          pump(milliseconds: 5)
        }
        if request != 0 && result == nil {
          _ = NativeAPI.ScreenCapturer.cancelViewCapture(request)
          fallbackReason = "timeout"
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
          if try acceptsDirectSnapshot(at: name + ".png") {
            source = "directSnapshot"
          } else {
            fallbackReason = "empty or diagnostic frame"
          }
        } else if let shot = result {
          guard shot.status == .unsupported || shot.status == .failed else {
            throw CaptureError.invalidArguments("View capture \(shot.status): \(shot.errorMessage ?? "")")
          }
          fallbackReason = shot.errorMessage ?? String(describing: shot.status)
        } else if request == 0 {
          fallbackReason = "unavailable"
        }
      }
      if requireDirectSnapshot && source != "directSnapshot" {
        throw CaptureError.directSnapshotRequired(
          reason: fallbackReason ?? "directSnapshot unsupported for backend \(backend)"
        )
      }
      if source == "platform" {
        // A standalone host may not have installed NativeAPI's dispatcher yet.
        try platformSnapshot(window, canvas: canvas, name: name)
      }
      guard try hostScale(window) == scale else { throw CaptureError.wrongSize }
      hostWindowFocused = window.isFocused
      if let expectedFocus = requiredHostFocus, hostWindowFocused != expectedFocus {
        throw CaptureError.focusNotSatisfied(
          expected: expectedFocus,
          actual: hostWindowFocused,
          phase: "after directSnapshot (\(name))"
        )
      }
    } catch {
      try? writeHostMetadata(
        hostWindowFocused: window.isFocused,
        captureSucceeded: false,
        captureError: error
      )
      throw error
    }
    try writeHostMetadata(hostWindowFocused: hostWindowFocused, captureSucceeded: true)
  }
}
