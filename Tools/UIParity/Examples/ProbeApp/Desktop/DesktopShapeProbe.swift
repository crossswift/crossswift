@_spi(UIParity) import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI

// The desktop runtime provides strokeBorder directly on Shape.
typealias InsettableShape = Shape

@main
struct DesktopShapeProbe {
  private static let interactiveCanvasSize = CGSize(width: 440, height: 560)
  private static let interactivePollStepMs = 20
  private static let interactiveAfterSettleSeconds = 0.18
  private static let interactiveSchemaVersion = 1

  private struct InteractiveStatusEvent: Encodable {
    let schemaVersion: Int
    let specimenID: String
    let appearance: String
    let controlKind: String
    let enabled: Bool
    let sequence: Int
    let event: String
    let status: String
    let activationCount: Int
    let callbackCount: Int
    let resetCount: Int
    let toggleValue: Bool?
    let pid: Int
  }

  @MainActor
  private final class InteractiveSessionState {
    var isWindowClosed = false
    var readyToEmit = false
    var didEmitInitial = false
    var pendingInitialEvent: GallerySingleDemoView.InteractionSnapshot?
    var pendingEvents: [GallerySingleDemoView.InteractionSnapshot] = []
    var sequence = 0
    var elapsedSeconds: Double = 0
    var lastEventVersion = 0
    var lastSnapshotVersion = 0
    var lastInteractionElapsed: Double?
    var hasCapturedAfterSnapshot = false
  }

  @MainActor
  static func main() {
    GalleryHostPlatform.configureSwiftPMResources(moduleBundle: .module)
    do {
      let command = try GalleryProbeCLI.parse(
        Array(CommandLine.arguments.dropFirst()),
        environment: ProcessInfo.processInfo.environment
      )
      switch command {
      case .shape(let name):
        guard let page = ShapePage(rawValue: name) else {
          throw CaptureError.expectedPaintOrCorners
        }
        try configureCaptureBackend()
        NativeAPIViewBackend.prepareApplication()
        try capture(page)
      case .gallery(let page, let windowActivity):
        try GalleryCatalog.validate()
        try configureCaptureBackend()
        NativeAPIViewBackend.prepareApplication()
        try captureGallery(page, requestedActivity: windowActivity)
      case .specimen(let specimen, let appearance, let windowActivity):
        try GalleryCatalog.validate()
        try configureCaptureBackend()
        NativeAPIViewBackend.prepareApplication()
        try captureSpecimen(specimen, appearance: appearance, requestedActivity: windowActivity)
      case .galleryList:
        try GalleryCatalog.validate()
        let listing = GalleryCatalog.pages.map(\.id).joined(separator: "\n") + "\n"
        FileHandle.standardOutput.write(Data(listing.utf8))
      case .galleryManifest(let page):
        try GalleryCatalog.validate()
        let data = try page?.manifestJSONData() ?? GalleryCatalog.manifestJSONData()
        FileHandle.standardOutput.write(data + Data([0x0A]))
      case .specimenList:
        try GalleryCatalog.validate()
        let listing = GalleryCatalog.specimens.map(\.id).joined(separator: "\n") + "\n"
        FileHandle.standardOutput.write(Data(listing.utf8))
      case .specimenManifest(let specimen, let appearance):
        try GalleryCatalog.validate()
        let data = try specimen.manifestJSONData(appearance: appearance)
        FileHandle.standardOutput.write(data + Data([0x0A]))
      }
    } catch {
      let message = Data("DesktopShapeProbe: \(error)\n".utf8)
      FileHandle.standardError.write(message)
      try? message.write(to: URL(fileURLWithPath: "probe-error.txt"), options: .atomic)
      exit(1)
    }
  }

  private struct CanvasCaptureResult {
    let displayScale: Double
    let hostWindowFocused: Bool
  }

  private struct FocusCyclePhaseSummary: Encodable {
    let phase: String
    let prefix: String
    let expectedFocused: Bool
    let hostWindowFocused: Bool
    let environmentDesktopWindowActive: Bool
    let windowActivity: GalleryWindowActivityInfo
  }

  private struct FocusCycleSummary: Encodable {
    let schemaVersion: Int
    let targetID: String
    let pid: Int
    let windowID: String
    let displayScale: Double
    let usedAuxiliaryFocusSink: Bool
    let phases: [FocusCyclePhaseSummary]
    let inactiveToActiveChangedPixels: Int?
    let activeToInactiveAfterChangedPixels: Int?
    let inactiveRoundTripChangedPixels: Int?
  }

  @MainActor
  private static func applyingFocusStrategy<Content: CrossSwiftUIRuntime.View>(
    _ strategy: GalleryDesktopFocusStrategy,
    to content: Content
  ) -> AnyView {
    if strategy.appliesSimulatedControlActiveOverride {
      return AnyView(content.environment(\.controlActiveState, .key))
    }
    return AnyView(content)
  }

  @MainActor
  private static func capture(_ page: ShapePage) throws {
    // A separate diagnostic run can match a fractional Windows pixel grid by
    // scaling the input geometry on GTK before rasterization.
    let factor = Double(ProcessInfo.processInfo.environment["PARITY_GEOMETRY_SCALE"] ?? "1")
    guard let factor, (1...3).contains(factor) else { throw CaptureError.wrongSize }
    let canvas = CGSize(width: ShapePage.size.width * factor, height: ShapePage.size.height * factor)
    _ = try captureCanvas(
      name: page.rawValue,
      isDark: false,
      canvas: canvas,
      geometryScale: factor,
      strategy: .legacyInactive
    ) { scale in
      AnyView(ShapeChart(page: page, hostScale: scale, geometryScale: factor))
    }
  }

  @MainActor
  private static func captureGallery(
    _ page: GalleryPage,
    requestedActivity: GalleryWindowActivity?
  ) throws {
    let environment = ProcessInfo.processInfo.environment
    let factor = Double(environment["PARITY_GEOMETRY_SCALE"] ?? "1")
    guard factor == 1 else { throw CaptureError.wrongSize }
    let focusOptions = try GalleryDesktopFocusOptions.parse(environment: environment)
    let strategy = focusOptions.strategy(for: requestedActivity)
    if strategy == .focusCycle {
      try captureFocusCycle(
        stem: page.id,
        isDark: page.appearance == .dark,
        canvas: GalleryLayout.canvasSize,
        makeContent: {
          AnyView(
            GalleryChart(page: page)
              .preferredColorScheme(page.appearance.colorScheme)
          )
        },
        writeManifest: { prefix, scale, activity in
          try page.manifestJSONData(displayScale: scale, windowActivity: activity).write(
            to: URL(fileURLWithPath: "\(prefix)-manifest.json"),
            options: .atomic
          )
        }
      )
      return
    }
    let capture = try captureCanvas(
      name: page.id,
      isDark: page.appearance == .dark,
      canvas: GalleryLayout.canvasSize,
      geometryScale: 1,
      strategy: strategy
    ) { _ in
      AnyView(
        applyingFocusStrategy(
          strategy,
          to: GalleryChart(page: page)
        )
        .preferredColorScheme(page.appearance.colorScheme)
      )
    }
    let activityInfo = strategy.windowActivityInfo(hostFocused: capture.hostWindowFocused)
    try page.manifestJSONData(displayScale: capture.displayScale, windowActivity: activityInfo).write(
      to: URL(fileURLWithPath: "\(page.id)-manifest.json"),
      options: .atomic
    )
  }

  @MainActor
  private static func captureSpecimen(
    _ specimen: GallerySpecimen,
    appearance: GalleryAppearance,
    requestedActivity: GalleryWindowActivity?
  ) throws {
    let environment = ProcessInfo.processInfo.environment
    let factor = Double(environment["PARITY_GEOMETRY_SCALE"] ?? "1")
    guard factor == 1 else { throw CaptureError.wrongSize }
    let focusOptions = try GalleryDesktopFocusOptions.parse(environment: environment)
    let strategy = focusOptions.strategy(for: requestedActivity)
    if let interactionSeconds = try parseInteractionSeconds(from: environment) {
      if strategy == .focusCycle {
        throw GalleryProbeArgumentError.incompatibleOptions(
          "PARITY_FOCUS_CYCLE=1 cannot be combined with PARITY_INTERACTION_SECONDS."
        )
      }
      try runInteractiveSpecimen(
        specimen,
        appearance: appearance,
        durationSeconds: interactionSeconds
      )
      return
    }
    let stem = "\(specimen.id)-\(appearance.rawValue)"
    if strategy == .focusCycle {
      try captureFocusCycle(
        stem: stem,
        isDark: appearance == .dark,
        canvas: GalleryLayout.cellSize,
        makeContent: {
          AnyView(
            GallerySingleSpecimenCanvas(specimen: specimen, appearance: appearance)
              .preferredColorScheme(appearance.colorScheme)
          )
        },
        writeManifest: { prefix, scale, activity in
          try specimen.manifestJSONData(
            appearance: appearance,
            displayScale: scale,
            windowActivity: activity
          ).write(
            to: URL(fileURLWithPath: "\(prefix)-manifest.json"),
            options: .atomic
          )
        }
      )
      return
    }
    let capture = try captureCanvas(
      name: stem,
      isDark: appearance == .dark,
      canvas: GalleryLayout.cellSize,
      geometryScale: 1,
      strategy: strategy
    ) { _ in
      AnyView(
        applyingFocusStrategy(
          strategy,
          to: GallerySingleSpecimenCanvas(specimen: specimen, appearance: appearance)
        )
        .preferredColorScheme(appearance.colorScheme)
      )
    }
    let activityInfo = strategy.windowActivityInfo(hostFocused: capture.hostWindowFocused)
    try specimen.manifestJSONData(
      appearance: appearance,
      displayScale: capture.displayScale,
      windowActivity: activityInfo
    ).write(
      to: URL(fileURLWithPath: "\(stem)-manifest.json"),
      options: .atomic
    )
  }

  private static func parseInteractionSeconds(
    from environment: [String: String]
  ) throws -> Int? {
    guard let raw = environment["PARITY_INTERACTION_SECONDS"] else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
      let seconds = Int(trimmed),
      (1...90).contains(seconds)
    else {
      throw CaptureError.invalidArguments(
        "Invalid PARITY_INTERACTION_SECONDS '\(raw)'. Expected an integer in 1...90."
      )
    }
    return seconds
  }

  @MainActor
  private static func runInteractiveSpecimen(
    _ specimen: GallerySpecimen,
    appearance: GalleryAppearance,
    durationSeconds: Int
  ) throws {
    let stem = "\(specimen.id)-\(appearance.rawValue)"
    let isDark = appearance == .dark
    let pid = Int(ProcessInfo.processInfo.processIdentifier)
    let windowTitle =
      "UI Parity Interactive · \(specimen.id) · \(appearance.rawValue) · pid=\(pid)"

    guard let window = NativeAPI.Window.create() else { throw CaptureError.noWindow }
    let state = InteractiveSessionState()
    let windowListener = window.addListener { event in
      MainActor.assumeIsolated {
        if case .closed = event {
          state.isWindowClosed = true
        }
      }
    }
    defer {
      _ = window.removeListener(windowListener)
      if !state.isWindowClosed {
        _ = window.close()
      }
    }

    _ = window.setFrameless(true)
    window.setVisibleInTaskbar(false)
    window.setTitle(windowTitle)
    window.setBackgroundColor(isDark ? .black : .white)

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

    func writeEvent(_ snapshot: GallerySingleDemoView.InteractionSnapshot) {
      state.sequence += 1
      let payload = InteractiveStatusEvent(
        schemaVersion: interactiveSchemaVersion,
        specimenID: snapshot.specimenID,
        appearance: snapshot.appearance.rawValue,
        controlKind: snapshot.controlKind,
        enabled: snapshot.isEnabled,
        sequence: state.sequence,
        event: snapshot.event.rawValue,
        status: snapshot.visibleStatus,
        activationCount: snapshot.activationCount,
        callbackCount: snapshot.callbackCount,
        resetCount: snapshot.resetCount,
        toggleValue: snapshot.toggleValue,
        pid: pid
      )
      if let data = try? encoder.encode(payload) {
        FileHandle.standardOutput.write(data + Data([0x0A]))
      }
    }

    let content = AnyView(
      GallerySingleDemoView(
        specimen: specimen,
        appearance: appearance,
        onInteractionChange: { snapshot in
          if snapshot.event == .initial {
            if state.didEmitInitial { return }
            if state.readyToEmit {
              state.didEmitInitial = true
              writeEvent(snapshot)
            } else {
              state.pendingInitialEvent = snapshot
            }
            return
          }
          if state.readyToEmit {
            writeEvent(snapshot)
            state.lastEventVersion += 1
            state.lastInteractionElapsed = state.elapsedSeconds
          } else {
            state.pendingEvents.append(snapshot)
          }
        }
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .background(appearance.canvasBackground)
      .preferredColorScheme(appearance.colorScheme)
    )

    let initialScale = try hostScale(window)
    let (initialSize, rootView) = configure(
      window,
      canvas: interactiveCanvasSize,
      content: content
    )
    let paddingDelta = CGSize(
      width: max(0, initialSize.width - interactiveCanvasSize.width),
      height: max(0, initialSize.height - interactiveCanvasSize.height)
    )
    guard let backend = NativeAPIViewBackend(window: window) else { throw CaptureError.noContent }
    backend.setBackgroundColor(isDark ? .black : .white)
    let renderer = NativeRenderer(backend: backend, root: rootView)
    defer { renderer.unmount() }
    backend.onResize = { [weak renderer] newSize in
      renderer?.resize(to: newSize)
    }
    renderer.resize(to: .init(width: initialSize.width, height: initialSize.height))
    renderer.mount()
    window.showInactive()
    backend.syncSize()

    func currentSnapshotCanvas() -> CGSize {
      let current = window.contentSize
      guard current.width > paddingDelta.width, current.height > paddingDelta.height else {
        return interactiveCanvasSize
      }
      if abs(current.width - initialSize.width) < 1
        && abs(current.height - initialSize.height) < 1
      {
        return interactiveCanvasSize
      }
      return CGSize(
        width: max(1, (current.width - paddingDelta.width).rounded()),
        height: max(1, (current.height - paddingDelta.height).rounded())
      )
    }

    func settleAnimations(maxMilliseconds: Int) {
      var waited = 0
      while !state.isWindowClosed && renderer.hasActiveAnimations && waited < maxMilliseconds {
        pump(milliseconds: interactivePollStepMs)
        renderer.renderIfNeeded()
        waited += interactivePollStepMs
      }
    }

    pump(milliseconds: 800)
    renderer.renderIfNeeded()
    guard !state.isWindowClosed else { return }
    pump(milliseconds: 140)
    renderer.renderIfNeeded()
    settleAnimations(maxMilliseconds: 400)
    guard !state.isWindowClosed else { return }

    let nodes = renderer.encodeTreeDelta(forceFull: true).upserts
    let nodeDump = nodes.map { node in
      "\(node.kind) \(node.frame) r=\(node.props.cornerRadius) w=\(node.props.borderWidth)"
    }.joined(separator: "\n")
    try Data(nodeDump.utf8).write(
      to: URL(fileURLWithPath: "\(stem)-nodes.txt"),
      options: .atomic
    )

    let beforeDiagnostics = backend.captureControlDiagnostics(orderedNodeIDs: nodes.map(\.id))
    let beforeDiagnosticsFile = "\(stem)-before-diagnostics.json"
    try writeControlDiagnostics(beforeDiagnostics, to: beforeDiagnosticsFile)

    let settledScale = (try? hostScale(window)) ?? initialScale
    let metadata = ["displayScale": settledScale, "geometryScale": 1.0]
    try JSONEncoder().encode(metadata).write(
      to: URL(fileURLWithPath: "\(stem)-scale.json"),
      options: .atomic
    )
    try snapshot(
      window,
      canvas: currentSnapshotCanvas(),
      name: "\(stem)-before",
      controlDiagnostics: beforeDiagnostics,
      controlDiagnosticsFile: beforeDiagnosticsFile
    )

    state.readyToEmit = true
    if !state.didEmitInitial {
      state.didEmitInitial = true
      let initialSnapshot = state.pendingInitialEvent
        ?? GallerySingleDemoView.initialInteractionSnapshot(
          for: specimen,
          appearance: appearance
        )
      state.pendingInitialEvent = nil
      writeEvent(initialSnapshot)
    }
    if !state.pendingEvents.isEmpty {
      let queued = state.pendingEvents
      state.pendingEvents.removeAll()
      for item in queued {
        writeEvent(item)
        state.lastEventVersion += 1
        state.lastInteractionElapsed = state.elapsedSeconds
      }
    }

    let deadlineSeconds = Double(durationSeconds)
    var lastTick = Date.timeIntervalSinceReferenceDate
    while !state.isWindowClosed && state.elapsedSeconds < deadlineSeconds {
      pump(milliseconds: interactivePollStepMs)
      renderer.renderIfNeeded()

      let now = Date.timeIntervalSinceReferenceDate
      let wallDelta = now - lastTick
      lastTick = now
      let step = wallDelta > 0 && wallDelta < 5.0
        ? wallDelta
        : Double(interactivePollStepMs) / 1000.0
      state.elapsedSeconds += step

      if !state.isWindowClosed,
        state.lastEventVersion > state.lastSnapshotVersion,
        let lastEventTime = state.lastInteractionElapsed,
        (state.elapsedSeconds - lastEventTime) >= interactiveAfterSettleSeconds,
        !renderer.hasActiveAnimations
      {
        pump(milliseconds: 40)
        renderer.renderIfNeeded()
        guard !state.isWindowClosed else { break }
        let targetVersion = state.lastEventVersion
        do {
          let afterNodes = renderer.encodeTreeDelta(forceFull: true).upserts
          let afterDiagnostics = backend.captureControlDiagnostics(orderedNodeIDs: afterNodes.map(\.id))
          let afterDiagnosticsFile = "\(stem)-after-diagnostics.json"
          try snapshot(
            window,
            canvas: currentSnapshotCanvas(),
            name: "\(stem)-after",
            controlDiagnostics: afterDiagnostics,
            controlDiagnosticsFile: afterDiagnosticsFile
          )
          try writeControlDiagnostics(afterDiagnostics, to: afterDiagnosticsFile)
          state.lastSnapshotVersion = targetVersion
          state.hasCapturedAfterSnapshot = true
        } catch {
          // Transient capture failure (for example an open popup obscuring the client surface);
          // defer and retry after the next quiet settle or before shutdown.
          state.lastInteractionElapsed = state.elapsedSeconds
        }
      }
    }

    if !state.isWindowClosed {
      pump(milliseconds: 140)
      renderer.renderIfNeeded()
      settleAnimations(maxMilliseconds: 300)
      if !state.isWindowClosed {
        let afterNodes = renderer.encodeTreeDelta(forceFull: true).upserts
        let afterDiagnostics = backend.captureControlDiagnostics(orderedNodeIDs: afterNodes.map(\.id))
        let afterDiagnosticsFile = "\(stem)-after-diagnostics.json"
        if state.hasCapturedAfterSnapshot && state.lastEventVersion == state.lastSnapshotVersion {
          try? snapshot(
            window,
            canvas: currentSnapshotCanvas(),
            name: "\(stem)-after",
            controlDiagnostics: afterDiagnostics,
            controlDiagnosticsFile: afterDiagnosticsFile
          )
          try? writeControlDiagnostics(afterDiagnostics, to: afterDiagnosticsFile)
        } else {
          try snapshot(
            window,
            canvas: currentSnapshotCanvas(),
            name: "\(stem)-after",
            controlDiagnostics: afterDiagnostics,
            controlDiagnosticsFile: afterDiagnosticsFile
          )
          try writeControlDiagnostics(afterDiagnostics, to: afterDiagnosticsFile)
          state.hasCapturedAfterSnapshot = true
        }
      }
    }
  }

  @MainActor
  private static func awaitWindowFocus(
    _ window: NativeAPI.Window,
    renderer: NativeRenderer,
    expected: Bool,
    timeoutMs: Int,
    phase: String
  ) throws {
    var elapsed = 0
    let stepMs = 20
    while elapsed <= timeoutMs {
      renderer.renderIfNeeded()
      if window.isFocused == expected {
        pump(milliseconds: 60)
        renderer.renderIfNeeded()
        if window.isFocused == expected {
          return
        }
      }
      pump(milliseconds: stepMs)
      elapsed += stepMs
    }
    throw CaptureError.focusNotSatisfied(
      expected: expected,
      actual: window.isFocused,
      phase: "\(phase) (after \(timeoutMs)ms)"
    )
  }

  @MainActor
  private static func ensureWindowUnfocused(
    _ window: NativeAPI.Window,
    renderer: NativeRenderer,
    focusSink: inout NativeAPI.Window?,
    usedFocusSink: inout Bool,
    phase: String
  ) throws {
    deactivateWindow(window)
    var elapsed = 0
    while elapsed < 350 {
      pump(milliseconds: 20)
      renderer.renderIfNeeded()
      if !window.isFocused {
        return
      }
      elapsed += 20
    }
    if focusSink == nil {
      guard let aux = NativeAPI.Window.create() else {
        throw CaptureError.focusNotSatisfied(
          expected: false,
          actual: window.isFocused,
          phase: "\(phase) (failed to create auxiliary focus sink)"
        )
      }
      aux.setTitle("UI Parity · focus-sink")
      aux.setContentSize(.init(width: 120, height: 60))
      aux.setPosition(.init(x: 0, y: 0))
      aux.setNonActivating(false)
      focusSink = aux
      usedFocusSink = true
    }
    if let aux = focusSink {
      activateWindow(aux)
      try awaitWindowFocus(
        window,
        renderer: renderer,
        expected: false,
        timeoutMs: 2500,
        phase: phase
      )
    }
  }

  @MainActor
  private static func captureThreeFrames(
    window: NativeAPI.Window,
    backend: NativeAPIViewBackend,
    renderer: NativeRenderer,
    canvas: CGSize,
    scale: Double,
    name: String,
    geometryScale factor: Double,
    requireDirectSnapshot: Bool,
    requiredHostFocus: Bool?,
    initialSettleMs: Int = 800
  ) throws -> Bool {
    var hostWindowFocused = window.isFocused
    var controlDiagnostics: NativeAPIControlDiagnosticsReport?
    var controlDiagnosticsFile: String?
    for index in 0..<3 {
      pump(milliseconds: index == 0 ? initialSettleMs : 140)
      renderer.renderIfNeeded()
      hostWindowFocused = window.isFocused
      if let expectedFocus = requiredHostFocus, hostWindowFocused != expectedFocus {
        throw CaptureError.focusNotSatisfied(
          expected: expectedFocus,
          actual: hostWindowFocused,
          phase: "frame \(index) (\(name))"
        )
      }
      if index == 0 {
        let nodes = renderer.encodeTreeDelta(forceFull: true).upserts
        let data = nodes.map { node in
          "\(node.kind) \(node.frame) r=\(node.props.cornerRadius) w=\(node.props.borderWidth)"
        }.joined(separator: "\n")
        try Data(data.utf8).write(to: URL(fileURLWithPath: "\(name)-nodes.txt"), options: .atomic)
        let report = backend.captureControlDiagnostics(orderedNodeIDs: nodes.map(\.id))
        let textURL = URL(fileURLWithPath: "\(name)-text.json")
        if ProcessInfo.processInfo.environment["PARITY_TEXT_EVIDENCE"] == "1" {
          struct Label: Encodable {
            let display: String
            let shortened: Bool
            let nativeTruncated: Bool?
          }
          struct Evidence: Encodable {
            let pid: Int32
            let labels: [String: Label]
          }
          var labels = [String: Label]()
          for node in report.nodes where node.kind == "Text" && node.text?.isSecure == false {
            let id = NativeNodeID(rawValue: node.nodeID)
            if let label = backend.parityLabelEvidence(for: id) {
              labels[String(node.nodeID)] = Label(
                display: label.display, shortened: label.shortened, nativeTruncated: label.nativeTruncated)
            }
          }
          let evidence = Evidence(pid: ProcessInfo.processInfo.processIdentifier, labels: labels)
          try JSONEncoder().encode(evidence).write(to: textURL, options: .atomic)
        } else if FileManager.default.fileExists(atPath: textURL.path) {
          try FileManager.default.removeItem(at: textURL)
        }
        let reportFile = "\(name)-diagnostics.json"
        try writeControlDiagnostics(report, to: reportFile)
        controlDiagnostics = report
        controlDiagnosticsFile = reportFile
      }
      guard try hostScale(window) == scale else { throw CaptureError.wrongSize }
      try snapshot(
        window,
        canvas: canvas,
        name: "\(name)-screen-\(index)",
        controlDiagnostics: index == 0 ? controlDiagnostics : nil,
        controlDiagnosticsFile: index == 0 ? controlDiagnosticsFile : nil,
        requireDirectSnapshot: requireDirectSnapshot,
        requiredHostFocus: requiredHostFocus
      )
      hostWindowFocused = window.isFocused
    }
    let metadata = ["displayScale": scale, "geometryScale": factor]
    try JSONEncoder().encode(metadata).write(
      to: URL(fileURLWithPath: "\(name)-scale.json"),
      options: .atomic
    )
    return hostWindowFocused
  }

  private static func changedPNGPixels(pathA: String, pathB: String) -> Int? {
    guard let dataA = try? Data(contentsOf: URL(fileURLWithPath: pathA)),
      let dataB = try? Data(contentsOf: URL(fileURLWithPath: pathB)),
      let pngA = CrossImageCodec.decodePNG(dataA),
      let pngB = CrossImageCodec.decodePNG(dataB),
      pngA.width == pngB.width,
      pngA.height == pngB.height,
      pngA.rgba.count == pngB.rgba.count
    else {
      return nil
    }
    var changed = 0
    for offset in stride(from: 0, to: pngA.rgba.count, by: 4) {
      if pngA.rgba[offset] != pngB.rgba[offset]
        || pngA.rgba[offset + 1] != pngB.rgba[offset + 1]
        || pngA.rgba[offset + 2] != pngB.rgba[offset + 2]
        || pngA.rgba[offset + 3] != pngB.rgba[offset + 3]
      {
        changed += 1
      }
    }
    return changed
  }

  @MainActor
  private static func captureFocusCycle(
    stem: String,
    isDark: Bool,
    canvas: CGSize,
    makeContent: () -> AnyView,
    writeManifest: (String, Double, GalleryWindowActivityInfo) throws -> Void
  ) throws {
    guard let window = NativeAPI.Window.create() else { throw CaptureError.noWindow }
    var focusSink: NativeAPI.Window?
    var usedFocusSink = false
    defer {
      if let aux = focusSink {
        _ = aux.close()
      }
      _ = window.close()
    }
    _ = window.setFrameless(true)
    window.setVisibleInTaskbar(true)
    window.setTitle("UI Parity Focus Cycle · \(stem)")
    window.setBackgroundColor(isDark ? .black : .white)
    let scale = try hostScale(window)
    let (size, chart) = configure(window, canvas: canvas, content: makeContent(), allowsActivation: true)
    guard let backend = NativeAPIViewBackend(window: window) else { throw CaptureError.noContent }
    backend.setBackgroundColor(isDark ? .black : .white)
    let renderer = NativeRenderer(backend: backend, root: chart)
    defer { renderer.unmount() }
    renderer.resize(to: .init(width: size.width, height: size.height))
    renderer.mount()

    // Keep one mounted renderer. Only native window events may invalidate its
    // appearance. A forced controlActiveState would hide a broken subscription.
    func record(_ phase: String, active: Bool) throws -> FocusCyclePhaseSummary {
      let prefix = "\(stem)-cycle-\(phase)"
      let focused = try captureThreeFrames(
        window: window, backend: backend, renderer: renderer,
        canvas: canvas, scale: scale, name: prefix, geometryScale: 1,
        requireDirectSnapshot: true, requiredHostFocus: active
      )
      let environmentActive = backend.environment.controlActiveState != .inactive
      guard environmentActive == focused else {
        throw CaptureError.focusNotSatisfied(
          expected: focused, actual: environmentActive, phase: "\(phase) renderer environment"
        )
      }
      let strategy: GalleryDesktopFocusStrategy = active ? .realActive : .realInactive
      let info = strategy.windowActivityInfo(hostFocused: focused)
      try writeManifest(prefix, scale, info)
      return FocusCyclePhaseSummary(
        phase: phase, prefix: prefix, expectedFocused: active, hostWindowFocused: focused,
        environmentDesktopWindowActive: environmentActive, windowActivity: info
      )
    }

    window.showInactive()
    backend.syncSize()
    if window.isFocused {
      try ensureWindowUnfocused(
        window, renderer: renderer, focusSink: &focusSink, usedFocusSink: &usedFocusSink,
        phase: "initial inactive"
      )
    }
    let inactivePhase = try record("inactive", active: false)
    activateWindow(window)
    backend.syncSize()
    try awaitWindowFocus(window, renderer: renderer, expected: true,
                         timeoutMs: 2500, phase: "active")
    let activePhase = try record("active", active: true)
    try ensureWindowUnfocused(
      window, renderer: renderer, focusSink: &focusSink, usedFocusSink: &usedFocusSink,
      phase: "return to inactive"
    )
    let inactiveAfterPhase = try record("inactive-after", active: false)
    let summary = FocusCycleSummary(
      schemaVersion: 1,
      targetID: stem,
      pid: Int(ProcessInfo.processInfo.processIdentifier),
      windowID: String(describing: window.id),
      displayScale: scale,
      usedAuxiliaryFocusSink: usedFocusSink,
      phases: [inactivePhase, activePhase, inactiveAfterPhase],
      inactiveToActiveChangedPixels: changedPNGPixels(
        pathA: "\(inactivePhase.prefix)-screen-0.png",
        pathB: "\(activePhase.prefix)-screen-0.png"
      ),
      activeToInactiveAfterChangedPixels: changedPNGPixels(
        pathA: "\(activePhase.prefix)-screen-0.png",
        pathB: "\(inactiveAfterPhase.prefix)-screen-0.png"
      ),
      inactiveRoundTripChangedPixels: changedPNGPixels(
        pathA: "\(inactivePhase.prefix)-screen-0.png",
        pathB: "\(inactiveAfterPhase.prefix)-screen-0.png"
      )
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let summaryData = try encoder.encode(summary) + Data([0x0A])
    try summaryData.write(
      to: URL(fileURLWithPath: "\(stem)-focus-cycle.json"),
      options: .atomic
    )
  }

  @MainActor
  private static func captureCanvas(
    name: String,
    isDark: Bool,
    canvas: CGSize,
    geometryScale factor: Double,
    strategy: GalleryDesktopFocusStrategy,
    makeContent: (Double) -> AnyView
  ) throws -> CanvasCaptureResult {
    guard let window = NativeAPI.Window.create() else { throw CaptureError.noWindow }
    defer { _ = window.close() }
    _ = window.setFrameless(true)
    window.setVisibleInTaskbar(strategy.allowsWindowActivation)
    window.setTitle("UI Parity · \(name)")
    window.setBackgroundColor(isDark ? .black : .white)
    let scale = try hostScale(window)
    let (size, chart) = configure(
      window,
      canvas: canvas,
      content: makeContent(scale),
      allowsActivation: strategy.allowsWindowActivation
    )
    guard let backend = NativeAPIViewBackend(window: window) else { throw CaptureError.noContent }
    backend.setBackgroundColor(isDark ? .black : .white)
    let renderer = NativeRenderer(backend: backend, root: chart)
    defer { renderer.unmount() }
    renderer.resize(to: .init(width: size.width, height: size.height))
    renderer.mount()
    switch strategy {
    case .realActive:
      activateWindow(window)
      backend.syncSize()
      try awaitWindowFocus(
        window,
        renderer: renderer,
        expected: true,
        timeoutMs: 2500,
        phase: "await real active focus"
      )
    case .realInactive:
      window.showInactive()
      backend.syncSize()
      try awaitWindowFocus(
        window,
        renderer: renderer,
        expected: false,
        timeoutMs: 1500,
        phase: "await real inactive focus"
      )
    case .legacyInactive, .simulatedActive, .focusCycle:
      window.showInactive()
      backend.syncSize()
    }
    let hostWindowFocused = try captureThreeFrames(
      window: window,
      backend: backend,
      renderer: renderer,
      canvas: canvas,
      scale: scale,
      name: name,
      geometryScale: factor,
      requireDirectSnapshot: strategy.requiresDirectSnapshot,
      requiredHostFocus: strategy.requiredHostFocusDuringCapture
    )
    return CanvasCaptureResult(displayScale: scale, hostWindowFocused: hostWindowFocused)
  }

  enum CaptureError: Error {
    case expectedPaintOrCorners, noWindow, noContent, captureFailed, wrongSize, encodingFailed
    case obscured([String])
    case invalidArguments(String)
    case unknownGalleryPage(String)
    case focusNotSatisfied(expected: Bool, actual: Bool, phase: String)
    case directSnapshotRequired(reason: String)
  }
}
