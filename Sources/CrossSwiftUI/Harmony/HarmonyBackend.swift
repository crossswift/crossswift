import Dispatch
import Foundation
import CrossSwiftUIRuntime

public typealias HarmonyUpdate = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>) -> Void

@_silgen_name("harmony_measure_text")
private func harmonyMeasureText(
  _ text: UnsafePointer<CChar>, _ family: UnsafePointer<CChar>, _ fontSize: Double,
  _ weight: Int32, _ width: UnsafeMutablePointer<Double>, _ height: UnsafeMutablePointer<Double>
) -> Bool

public enum HarmonyHost {
  /// Shared by the single-window and multi-surface ArkTS hosts.
  @MainActor public static func dispatchInput(
    _ event: Int32, payload: String, id nodeID: NodeID, renderer: Renderer
  ) {
    switch event {
    case 1: renderer.performTap(nodeID)
    case 2, 3: renderer.interact(nodeID, .hover(event == 2))
    case 4, 5: renderer.interact(nodeID, .pressed(event == 4))
    case 7: renderer.input(id: nodeID, event: 7, text: payload)
    case 8, 9: renderer.interact(nodeID, .focus(event == 8))
    case 10: renderer.performBoolInput(nodeID, value: payload == "1" || payload == "true")
    case 11, 20:
      if let value = Double(payload), value.isFinite {
        renderer.performDoubleInput(nodeID, value: value, ended: event == 20)
      }
    case 12:
      if let idx = Int(payload) {
        renderer.performIntInput(nodeID, value: idx)
      }
    case 13:
      if let delta = Int(payload) {
        renderer.performStepInput(nodeID, delta: delta)
      }
    case 14: renderer.performBackInput(nodeID)
    case 15: renderer.dismissActivePresentation()
    case 16: _ = renderer.input(id: nodeID, event: 6, value: 13)
    case 17:
      if let code = Int(payload) {
        _ = renderer.input(id: nodeID, event: 6, value: code)
      }
    case 21:
      let parts = payload.split(separator: "|", omittingEmptySubsequences: false)
      guard parts.count == 5, let raw = Int(parts[0]), let phase = MagnifyPhase(rawValue: raw),
        let scale = Double(parts[1]), scale.isFinite, scale > 0,
        let velocity = Double(parts[2]), velocity.isFinite,
        let x = Double(parts[3]), x.isFinite, let y = Double(parts[4]), y.isFinite
      else { return }
      renderer.performMagnify(
        id: nodeID, phase: phase, magnification: scale, velocity: velocity, center: CGPoint(x: x, y: y))
    case 22:
      if payload == "cancel" {
        renderer.cancelPointer()
        return
      }
      let parts = payload.split(separator: "|", omittingEmptySubsequences: false)
      guard parts.count == 3, let phase = Int(parts[0]), (1...3).contains(phase),
        let x = Double(parts[1]), x.isFinite, let y = Double(parts[2]), y.isFinite
      else { return }
      _ = renderer.input(id: nodeID, event: phase, point: CGPoint(x: x, y: y))
    case 23:
      let parts = payload.split(separator: "|", omittingEmptySubsequences: false)
      guard let first = parts.first, let height = Double(first), height.isFinite else { return }
      let viewportWidth = parts.count >= 2 ? (Double(parts[1]) ?? 0) : 0
      let viewportHeight = parts.count >= 3 ? (Double(parts[2]) ?? 0) : 0
      CrossSoftKeyboard.shared.updateKeyboardHeight(
        max(0, height),
        viewportWidth: max(0, viewportWidth),
        viewportHeight: max(0, viewportHeight)
      )
      renderer.setNeedsRender()
    default: break
    }
  }

  public struct SurfaceConfig {
    public var isTransparent: Bool = false
    public var fixedContentSize: Size? = nil
    public var shadowBleed: Double = 0
  }

  @MainActor public private(set) static var resourcesDirectory: String?
  @MainActor public static var keyEventHandler: ((_ surfaceId: Int, _ keyCode: Int) -> Bool)?

  @MainActor private static var surfaceConfigs: [Int: SurfaceConfig] = [:]
  @MainActor private static var pendingRootViews: [Int: AnyView] = [:]
  @MainActor private static var mountHandlers: [Int: (AnyView) -> Void] = [:]
  @MainActor private static var sizeHandlers: [Int: (Size) -> Void] = [:]

  @MainActor public static var pendingRootView: AnyView? {
    get { pendingRootViews[0] }
    set {
      if let newValue { pendingRootViews[0] = newValue } else { pendingRootViews.removeValue(forKey: 0) }
    }
  }
  @MainActor public static var activeHostMountHandler: ((AnyView) -> Void)? {
    get { mountHandlers[0] }
    set { setMountHandler(forSurface: 0, newValue) }
  }
  @MainActor public static var onFixedContentSizeChanged: ((Size) -> Void)? {
    get { sizeHandlers[0] }
    set { setSizeHandler(forSurface: 0, newValue) }
  }
  @MainActor public static var isWindowTransparent: Bool { surfaceConfigs[0]?.isTransparent ?? false }
  @MainActor public static var fixedContentSize: Size? { surfaceConfigs[0]?.fixedContentSize }
  @MainActor public static var windowShadowBleed: Double { surfaceConfigs[0]?.shadowBleed ?? 0 }

  @MainActor
  public static func surfaceConfig(for surfaceId: Int) -> SurfaceConfig {
    surfaceConfigs[surfaceId] ?? SurfaceConfig()
  }

  @MainActor
  public static func configureWindowSurface(
    forSurface surfaceId: Int = 0,
    isTransparent: Bool,
    contentSize: Size?,
    shadowBleed: Double
  ) {
    surfaceConfigs[surfaceId] = SurfaceConfig(
      isTransparent: isTransparent,
      fixedContentSize: contentSize,
      shadowBleed: max(0, shadowBleed)
    )
    if let contentSize, contentSize.width > 0, contentSize.height > 0 {
      sizeHandlers[surfaceId]?(contentSize)
    }
  }

  @MainActor
  public static func mountRootView(_ view: AnyView, forSurface surfaceId: Int = 0) {
    pendingRootViews[surfaceId] = view
    mountHandlers[surfaceId]?(view)
  }

  @MainActor
  public static func pendingRootView(forSurface surfaceId: Int) -> AnyView? {
    pendingRootViews[surfaceId]
  }

  @MainActor
  public static func setMountHandler(forSurface surfaceId: Int, _ handler: ((AnyView) -> Void)?) {
    if let handler {
      mountHandlers[surfaceId] = handler
    } else {
      mountHandlers.removeValue(forKey: surfaceId)
    }
  }

  @MainActor
  public static func setSizeHandler(forSurface surfaceId: Int, _ handler: ((Size) -> Void)?) {
    if let handler {
      sizeHandlers[surfaceId] = handler
    } else {
      sizeHandlers.removeValue(forKey: surfaceId)
    }
  }

  @MainActor
  public static func clearSurface(_ surfaceId: Int) {
    mountHandlers.removeValue(forKey: surfaceId)
    sizeHandlers.removeValue(forKey: surfaceId)
  }

  @MainActor
  public static func resetMountedRoot() {
    pendingRootViews.removeAll()
    mountHandlers.removeAll()
    sizeHandlers.removeAll()
    surfaceConfigs.removeAll()
  }

  public static func measureText(_ text: String, _ font: Font) -> Size {
    var width = 0.0
    var height = 0.0
    let family: String
    switch font.family {
    case "Segoe UI", "-apple-system", "system-ui": family = ""
    case "Consolas": family = "monospace"
    case "Georgia": family = "serif"
    default: family = font.family
    }
    let weightValue = font.weight.value.isFinite
      ? Int((min(900, max(100, font.weight.value)) / 100).rounded()) * 100
      : 400
    let measured = text.withCString { string in
      family.withCString { fam in
        harmonyMeasureText(string, fam, font.size, Int32(weightValue / 100 - 1), &width, &height)
      }
    }
    if measured {
      return Size(width: width.rounded(.up) + 3, height: height.rounded(.up))
    }
    return Size(width: Double(text.count) * font.size * 0.6 + 3, height: font.size)
  }

  /// Installs extracted HarmonyOS app resources (`*.xcstrings` catalogs and `*.xcassets` imagesets)
  /// and preferred device language before mounting the root SwiftUI view tree.
  @MainActor
  public static func configureResources(directory: String, preferredLanguage: String? = nil) {
    resourcesDirectory = directory
    BundleResourceLoader.configureResources(
      directory: directory,
      preferredLanguage: preferredLanguage
    )
  }
}

public final class HarmonyBackend: RenderBackend {
  public var tapHandler: ((NodeID) -> Void)?
  public var animationTickHandler: (() -> Bool)?
  public var environment: EnvironmentValues {
    didSet { leafMeasurer.environment = environment }
  }

  public let surfaceId: Int
  /// When `true`, the HarmonyOS ArkTS host drives animation frames via display VSync
  /// (`event == 18` -> `tickAnimation()`), so `HarmonyBackend` skips its fallback timer.
  public var usesExternalFrameDriver: Bool = false
  private let context: UnsafeMutableRawPointer
  private let update: HarmonyUpdate
  private let pixelsPerPoint: Double
  private var renderScheduled = false
  private var animationTimer: DispatchSourceTimer?

  private struct VectorPathCacheKey: Hashable {
    let path: String
    let width: Int
    let height: Int
    let foreground: UInt32?
    let isTemplate: Bool
  }

  private struct VectorPathCacheValue {
    let svgPath: String
    let isStroked: Bool
    let strokeWidth: Double
    let color: UInt32?
  }

  private struct WindowMeta: Equatable {
    let isDark: Bool
    let transparent: Bool
    let bleed: Double?
    let cornerRadius: Double?
    let contentWidth: Double
    let contentHeight: Double
  }

  /// Structured ``LeafMeasurer`` adapter backed by `harmony_measure_text` with
  /// bounded 2048 text / 512 control two-generation caches.
  public let leafMeasurer: HarmonyLeafMeasurer
  private let vectorPaths = TwoGenerationCache<VectorPathCacheKey, VectorPathCacheValue>(generationLimit: 512)
  private let deltaTracker = SnapshotDeltaTracker<Int, Node>()
  private let jsonEncoder = JSONEncoder()
  private var lastRootId: Int = 0
  private var lastHasActiveAnimations = false
  private var lastWindowMeta: WindowMeta?
  private var lastDismissKeyboardToken: Int = 0

  private static func defaultEnvironment(
    processEnvironment: [String: String] = ProcessInfo.processInfo.environment
  ) -> EnvironmentValues {
    var env = EnvironmentValues()
    #if CROSS_SWIFTUI_HARMONY_DESKTOP
      env.configureHostAppearance(
        default: .macOS27,
        processEnvironment: processEnvironment
      )
    #else
      env.configureHostAppearance(
        default: .iOS27,
        processEnvironment: processEnvironment,
        disablesNativeControlOverrides: false
      )
    #endif
    return env
  }

  public init(
    context: UnsafeMutableRawPointer,
    update: @escaping HarmonyUpdate,
    pixelsPerPoint: Double,
    surfaceId: Int = 0
  ) {
    self.surfaceId = surfaceId
    self.context = context
    self.update = update
    self.pixelsPerPoint = pixelsPerPoint
    let initialEnvironment = Self.defaultEnvironment()
    self.environment = initialEnvironment
    let measurer = HarmonyLeafMeasurer(pixelsPerPoint: pixelsPerPoint)
    measurer.environment = initialEnvironment
    #if CROSS_SWIFTUI_HARMONY_DESKTOP
      measurer.mobileTrackingCalibrationEnabled = false
    #else
      measurer.mobileTrackingCalibrationEnabled = true
    #endif
    self.leafMeasurer = measurer
    if surfaceId == 0 {
      MainActor.assumeIsolated {
        self.lastDismissKeyboardToken = CrossSoftKeyboard.shared.resignRequestCount
        CrossSoftKeyboard.shared.registerDismissHandler { [weak self] in
          self?.emitDismissKeyboardEnvelopeIfNeeded()
        }
      }
    }
  }

  /// Creates a `LayoutEngine` pre-wired with ``leafMeasurer``.
  public func makeLayoutEngine(metrics: TextMetrics = .default) -> LayoutEngine {
    LayoutEngine(metrics: metrics, leafMeasurer: leafMeasurer)
  }

  /// Clears cached text and control measurements (for DPI, theme, or font-scale changes).
  public func invalidateMeasurementCaches() {
    leafMeasurer.invalidateCaches()
  }

  /// Resets the incremental delta baseline and increments `sessionGeneration`,
  /// forcing the next render to emit a `.full` snapshot envelope.
  public func resetDeltaBaseline() {
    deltaTracker.reset()
    lastWindowMeta = nil
  }

  /// Updates the environment's safe-area insets; returns `true` when the value changed.
  @discardableResult
  public func setSafeAreaInsets(_ insets: EdgeInsets) -> Bool {
    let normalized = EdgeInsets(
      top: max(0, insets.top),
      leading: max(0, insets.leading),
      bottom: max(0, insets.bottom),
      trailing: max(0, insets.trailing)
    )
    guard environment.safeAreaInsets != normalized else { return false }
    environment.safeAreaInsets = normalized
    return true
  }

  deinit {
    stopAnimationTimer()
  }

  @MainActor
  private func emitDismissKeyboardEnvelopeIfNeeded() {
    let token = CrossSoftKeyboard.shared.resignRequestCount
    guard token != lastDismissKeyboardToken else { return }
    lastDismissKeyboardToken = token
    guard lastRootId != 0 else { return }
    let meta = lastWindowMeta
    let envelope = FrameEnvelope(
      mode: .noop,
      sessionGeneration: deltaTracker.sessionGeneration,
      rootId: lastRootId,
      isDark: meta?.isDark ?? (environment.colorScheme == .dark),
      windowTransparent: (meta?.transparent ?? false) ? true : nil,
      windowBleed: meta?.bleed,
      windowCornerRadius: meta?.cornerRadius,
      contentWidth: meta?.contentWidth ?? 0,
      contentHeight: meta?.contentHeight ?? 0,
      hasActiveAnimations: lastHasActiveAnimations,
      dismissKeyboardToken: token,
      upserts: nil,
      childOrders: nil,
      removes: nil
    )
    if let data = try? jsonEncoder.encode(envelope) {
      String(decoding: data, as: UTF8.self).withCString { update(context, $0) }
    }
  }

  public func requestRender(_ render: @escaping () -> Void) -> Bool {
    if !renderScheduled {
      renderScheduled = true
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.renderScheduled = false
        render()
      }
    }
    return true
  }

  /// Advances one animation frame from an external VSync driver (ArkTS `displaySync`).
  @discardableResult
  public func tickAnimation() -> Bool {
    let keepRunning = animationTickHandler?() ?? false
    if !keepRunning && lastHasActiveAnimations {
      lastHasActiveAnimations = false
      let meta = lastWindowMeta
      let envelope = FrameEnvelope(
        mode: .noop,
        sessionGeneration: deltaTracker.sessionGeneration,
        rootId: lastRootId,
        isDark: meta?.isDark ?? (environment.colorScheme == .dark),
        windowTransparent: (meta?.transparent ?? false) ? true : nil,
        windowBleed: meta?.bleed,
        windowCornerRadius: meta?.cornerRadius,
        contentWidth: meta?.contentWidth ?? 0,
        contentHeight: meta?.contentHeight ?? 0,
        hasActiveAnimations: false,
        dismissKeyboardToken: nil,
        upserts: nil,
        childOrders: nil,
        removes: nil
      )
      if let data = try? jsonEncoder.encode(envelope) {
        String(decoding: data, as: UTF8.self).withCString { update(context, $0) }
      }
    }
    return keepRunning
  }

  private func ensureAnimationTimer() {
    guard !usesExternalFrameDriver, animationTimer == nil else { return }
    let timer: any DispatchSourceTimer = Dispatch.DispatchSource.makeTimerSource(
      flags: [], queue: .main)
    timer.schedule(deadline: .now() + .milliseconds(16), repeating: .milliseconds(16))
    timer.setEventHandler { [weak self] in
      guard let self else { return }
      let keepRunning = self.animationTickHandler?() ?? false
      if !keepRunning {
        self.stopAnimationTimer()
      }
    }
    animationTimer = timer
    timer.resume()
  }

  private func stopAnimationTimer() {
    animationTimer?.cancel()
    animationTimer = nil
  }

  public func measureText(_ text: String, _ font: Font) -> Size {
    leafMeasurer.measureText(TextMeasureRequest(text: text, font: font))
  }

  private func fontFamily(_ font: Font) -> String {
    HarmonyLeafMeasurer.mapFontFamily(font)
  }

  private func fontWeight(_ font: Font) -> Int {
    HarmonyLeafMeasurer.mapFontWeight(font)
  }

  private func hasClipPathDescendant(_ element: Element) -> Bool {
    if element.clipPathBuilder != nil { return true }
    return element.children.contains(where: hasClipPathDescendant)
  }

  public func didRender(_ root: Element) {
    var items: [SnapshotTreeItem<Int, Node>] = []
    let rootID = collectSnapshot(root, into: &items)

    // Presentation extraction can wrap the base content in a synthetic stack.
    let base = root.hasActivePresentation ? root.children.first ?? root : root
    let isDark = (base.props.colorSchemeOverride ?? environment.colorScheme) == .dark
    let cfg = MainActor.assumeIsolated { HarmonyHost.surfaceConfig(for: surfaceId) }
    var windowTransparent = false
    var windowBleed: Double? = nil
    var windowCornerRadius: Double? = nil
    if cfg.isTransparent {
      windowTransparent = true
      if cfg.shadowBleed > 0 { windowBleed = cfg.shadowBleed }
      let maxR = min(root.frame.width, root.frame.height) / 2
      let corner = root.shadowCornerRadius
      if root.frame.height >= 72, corner > 0, maxR > 0 {
        windowCornerRadius = min(corner, maxR)
      } else if root.frame.height >= 72, maxR > 0, hasClipPathDescendant(root) {
        windowCornerRadius = min(14, maxR)
      }
    }

    let contentWidth = root.frame.width.isFinite ? root.frame.width : 0
    let contentHeight = root.frame.height.isFinite ? root.frame.height : 0
    let windowMeta = WindowMeta(
      isDark: isDark,
      transparent: windowTransparent,
      bleed: windowBleed,
      cornerRadius: windowCornerRadius,
      contentWidth: contentWidth,
      contentHeight: contentHeight
    )
    let hasAnimations = root.hasLayoutAnimation
    let delta = deltaTracker.diff(rootOrder: [rootID], items: items)
    let metaChanged = windowMeta != lastWindowMeta
    let animChanged = hasAnimations != lastHasActiveAnimations
    let currentDismissToken = MainActor.assumeIsolated { CrossSoftKeyboard.shared.resignRequestCount }
    let dismissChanged = currentDismissToken != lastDismissKeyboardToken
    lastRootId = rootID
    lastWindowMeta = windowMeta
    lastHasActiveAnimations = hasAnimations
    if dismissChanged {
      lastDismissKeyboardToken = currentDismissToken
    }
    let dismissTokenOut: Int? = dismissChanged ? currentDismissToken : nil

    if delta.mode == .noop && !metaChanged && !animChanged && !dismissChanged {
      if hasAnimations {
        ensureAnimationTimer()
      } else {
        stopAnimationTimer()
      }
      return
    }

    let envelope: FrameEnvelope
    switch delta.mode {
    case .noop:
      envelope = FrameEnvelope(
        mode: .noop,
        sessionGeneration: delta.sessionGeneration,
        rootId: rootID,
        isDark: isDark,
        windowTransparent: windowTransparent ? true : nil,
        windowBleed: windowBleed,
        windowCornerRadius: windowCornerRadius,
        contentWidth: contentWidth,
        contentHeight: contentHeight,
        hasActiveAnimations: hasAnimations,
        dismissKeyboardToken: dismissTokenOut,
        upserts: nil,
        childOrders: nil,
        removes: nil
      )
    case .full:
      let orders = delta.childOrders.map { ChildOrderPatch(id: $0.key, children: $0.children) }
      envelope = FrameEnvelope(
        mode: .full,
        sessionGeneration: delta.sessionGeneration,
        rootId: rootID,
        isDark: isDark,
        windowTransparent: windowTransparent ? true : nil,
        windowBleed: windowBleed,
        windowCornerRadius: windowCornerRadius,
        contentWidth: contentWidth,
        contentHeight: contentHeight,
        hasActiveAnimations: hasAnimations,
        dismissKeyboardToken: dismissTokenOut,
        upserts: delta.upserts.map(\.payload),
        childOrders: orders.isEmpty ? nil : orders,
        removes: nil
      )
    case .delta:
      let orders = delta.childOrders.map { ChildOrderPatch(id: $0.key, children: $0.children) }
      envelope = FrameEnvelope(
        mode: .delta,
        sessionGeneration: delta.sessionGeneration,
        rootId: rootID,
        isDark: isDark,
        windowTransparent: windowTransparent ? true : nil,
        windowBleed: windowBleed,
        windowCornerRadius: windowCornerRadius,
        contentWidth: contentWidth,
        contentHeight: contentHeight,
        hasActiveAnimations: hasAnimations,
        dismissKeyboardToken: dismissTokenOut,
        upserts: delta.upserts.isEmpty ? nil : delta.upserts.map(\.payload),
        childOrders: orders.isEmpty ? nil : orders,
        removes: delta.removes.isEmpty ? nil : delta.removes
      )
    }

    guard let data = try? jsonEncoder.encode(envelope) else { return }
    String(decoding: data, as: UTF8.self).withCString { update(context, $0) }
    if hasAnimations {
      ensureAnimationTimer()
    } else {
      stopAnimationTimer()
    }
  }

  private struct ChildOrderPatch: Encodable {
    let id: Int
    let children: [Int]
  }

  private struct FrameEnvelope: Encodable {
    let mode: SnapshotDeltaMode
    let sessionGeneration: UInt64
    let rootId: Int
    let isDark: Bool
    let windowTransparent: Bool?
    let windowBleed: Double?
    let windowCornerRadius: Double?
    let contentWidth: Double
    let contentHeight: Double
    let hasActiveAnimations: Bool
    let dismissKeyboardToken: Int?
    let upserts: [Node]?
    let childOrders: [ChildOrderPatch]?
    let removes: [Int]?
  }

  private struct AlertActionNode: Equatable, Encodable {
    var title: String
    var role: String
    var enabled: Bool
  }

  private struct VectorIconLayerNode: Equatable, Encodable {
    var svgPath: String
    var fill: UInt32?
    var stroke: UInt32?
    var strokeWidth: Double
  }

  private struct VectorIconNode: Equatable, Encodable {
    var bounds: [Double]
    var layers: [VectorIconLayerNode]
  }

  private struct Node: Equatable, Encodable {
    var id: Int
    var kind: String
    var x, y, width, height: Double
    var text: String
    var label: String
    var placeholder: String
    var secure: Bool
    var multiline: Bool
    var keyboardType: String?
    var autocapitalization: String?
    var submitLabel: String?
    var boundFocus: Bool?
    var plainTextField: Bool?
    var dark: Bool?
    var magnifiable: Bool?
    var image: String
    var imageTemplate: Bool?
    var fontSize: Double
    var fontWeight: Int
    var fontFamily: String
    var textAlignment: String
    var lineSpacing: Double
    var tracking: Double
    var underline: Bool
    var lineLimit: Int
    var path: String
    var clipPath: String?
    var rotation, scaleX, scaleY: Double
    var dash: [Double]
    var foreground: UInt32?
    var background: UInt32?
    var border: UInt32?
    var borderWidth: Double
    var radius: Double
    var opacity: Double
    var blurRadius: Double
    var backdropBlurRadius: Double?
    var grayscale: Double?
    var shadowColor: UInt32?
    var shadowRadius: Double?
    var shadowX: Double?
    var shadowY: Double?
    var clip: Bool
    var scrollIndicators: Bool
    var scrollDirection: String
    var scrollOffsetX: Double
    var scrollOffsetY: Double
    var scrollBottomInset: Double
    var scrollDismissesKeyboard: String?
    var selected: Bool
    var enabled: Bool
    var hitTesting: Bool
    var gradientKind: String?
    var gradientAngle: Double?
    var gradientColors: [UInt32]?
    var boolValue: Bool
    var doubleValue: Double
    var dateOffsetSeconds: Int?
    var minValue: Double
    var maxValue: Double
    var stepValue: Double
    var intValue: Int
    var sheetDragging: Bool
    var items: [String]?
    var itemIcons: [String]?
    var itemIconVectors: [VectorIconNode?]?
    var title: String?
    var subtitle: String?
    var styleName: String?
    var tint: UInt32?
    var alertActions: [AlertActionNode]?

    private enum CodingKeys: String, CodingKey {
      case id, kind, x, y, width, height, text, label, placeholder
      case secure, multiline, keyboardType, autocapitalization, submitLabel, boundFocus, plainTextField, dark, magnifiable
      case image, imageTemplate
      case fontSize, fontWeight, fontFamily, textAlignment, lineSpacing, tracking, underline, lineLimit
      case path, clipPath, rotation, scaleX, scaleY, dash
      case foreground, background, border, borderWidth, radius, opacity
      case blurRadius, backdropBlurRadius, grayscale
      case shadowColor, shadowRadius, shadowX, shadowY
      case clip, scrollIndicators, scrollDirection, scrollOffsetX, scrollOffsetY, scrollBottomInset, scrollDismissesKeyboard
      case selected, enabled, hitTesting
      case gradientKind, gradientAngle, gradientColors
      case boolValue, doubleValue, dateOffsetSeconds, minValue, maxValue, stepValue, intValue, sheetDragging
      case items, itemIcons, itemIconVectors, title, subtitle, styleName, tint, alertActions
    }

    /// Compact encoding omits default/zero/false/empty values to minimize N-API JSON payloads.
    func encode(to encoder: Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(id, forKey: .id)
      try c.encode(kind, forKey: .kind)
      if x != 0 { try c.encode(x, forKey: .x) }
      if y != 0 { try c.encode(y, forKey: .y) }
      if width != 0 { try c.encode(width, forKey: .width) }
      if height != 0 { try c.encode(height, forKey: .height) }
      if !text.isEmpty { try c.encode(text, forKey: .text) }
      if !label.isEmpty { try c.encode(label, forKey: .label) }
      if !placeholder.isEmpty { try c.encode(placeholder, forKey: .placeholder) }
      if secure { try c.encode(true, forKey: .secure) }
      if multiline { try c.encode(true, forKey: .multiline) }
      try c.encodeIfPresent(keyboardType, forKey: .keyboardType)
      try c.encodeIfPresent(autocapitalization, forKey: .autocapitalization)
      try c.encodeIfPresent(submitLabel, forKey: .submitLabel)
      try c.encodeIfPresent(boundFocus, forKey: .boundFocus)
      try c.encodeIfPresent(plainTextField, forKey: .plainTextField)
      try c.encodeIfPresent(dark, forKey: .dark)
      try c.encodeIfPresent(magnifiable, forKey: .magnifiable)
      if !image.isEmpty { try c.encode(image, forKey: .image) }
      try c.encodeIfPresent(imageTemplate, forKey: .imageTemplate)
      if fontSize != 14 { try c.encode(fontSize, forKey: .fontSize) }
      if fontWeight != 400 { try c.encode(fontWeight, forKey: .fontWeight) }
      if !fontFamily.isEmpty { try c.encode(fontFamily, forKey: .fontFamily) }
      if textAlignment != "start" { try c.encode(textAlignment, forKey: .textAlignment) }
      if lineSpacing != 0 { try c.encode(lineSpacing, forKey: .lineSpacing) }
      if tracking != 0 { try c.encode(tracking, forKey: .tracking) }
      if underline { try c.encode(true, forKey: .underline) }
      if lineLimit != 0 { try c.encode(lineLimit, forKey: .lineLimit) }
      if !path.isEmpty { try c.encode(path, forKey: .path) }
      try c.encodeIfPresent(clipPath, forKey: .clipPath)
      if rotation != 0 { try c.encode(rotation, forKey: .rotation) }
      if scaleX != 1 { try c.encode(scaleX, forKey: .scaleX) }
      if scaleY != 1 { try c.encode(scaleY, forKey: .scaleY) }
      if !dash.isEmpty { try c.encode(dash, forKey: .dash) }
      try c.encodeIfPresent(foreground, forKey: .foreground)
      try c.encodeIfPresent(background, forKey: .background)
      try c.encodeIfPresent(border, forKey: .border)
      if borderWidth != 0 { try c.encode(borderWidth, forKey: .borderWidth) }
      if radius != 0 { try c.encode(radius, forKey: .radius) }
      if opacity != 1 { try c.encode(opacity, forKey: .opacity) }
      if blurRadius != 0 { try c.encode(blurRadius, forKey: .blurRadius) }
      try c.encodeIfPresent(backdropBlurRadius, forKey: .backdropBlurRadius)
      try c.encodeIfPresent(grayscale, forKey: .grayscale)
      try c.encodeIfPresent(shadowColor, forKey: .shadowColor)
      try c.encodeIfPresent(shadowRadius, forKey: .shadowRadius)
      try c.encodeIfPresent(shadowX, forKey: .shadowX)
      try c.encodeIfPresent(shadowY, forKey: .shadowY)
      if clip { try c.encode(true, forKey: .clip) }
      if !scrollIndicators { try c.encode(false, forKey: .scrollIndicators) }
      if scrollDirection != "vertical" { try c.encode(scrollDirection, forKey: .scrollDirection) }
      if scrollOffsetX != 0 { try c.encode(scrollOffsetX, forKey: .scrollOffsetX) }
      if scrollOffsetY != 0 { try c.encode(scrollOffsetY, forKey: .scrollOffsetY) }
      if scrollBottomInset != 0 { try c.encode(scrollBottomInset, forKey: .scrollBottomInset) }
      try c.encodeIfPresent(scrollDismissesKeyboard, forKey: .scrollDismissesKeyboard)
      if selected { try c.encode(true, forKey: .selected) }
      if !enabled { try c.encode(false, forKey: .enabled) }
      if !hitTesting { try c.encode(false, forKey: .hitTesting) }
      try c.encodeIfPresent(gradientKind, forKey: .gradientKind)
      try c.encodeIfPresent(gradientAngle, forKey: .gradientAngle)
      try c.encodeIfPresent(gradientColors, forKey: .gradientColors)
      if boolValue { try c.encode(true, forKey: .boolValue) }
      if doubleValue != 0 { try c.encode(doubleValue, forKey: .doubleValue) }
      try c.encodeIfPresent(dateOffsetSeconds, forKey: .dateOffsetSeconds)
      if minValue != 0 { try c.encode(minValue, forKey: .minValue) }
      if maxValue != 1 { try c.encode(maxValue, forKey: .maxValue) }
      if stepValue != 0 { try c.encode(stepValue, forKey: .stepValue) }
      if sheetDragging { try c.encode(true, forKey: .sheetDragging) }
      if intValue != 0 { try c.encode(intValue, forKey: .intValue) }
      try c.encodeIfPresent(items, forKey: .items)
      try c.encodeIfPresent(itemIcons, forKey: .itemIcons)
      try c.encodeIfPresent(itemIconVectors, forKey: .itemIconVectors)
      try c.encodeIfPresent(title, forKey: .title)
      try c.encodeIfPresent(subtitle, forKey: .subtitle)
      try c.encodeIfPresent(styleName, forKey: .styleName)
      try c.encodeIfPresent(tint, forKey: .tint)
      try c.encodeIfPresent(alertActions, forKey: .alertActions)
    }
  }

  #if CROSS_SWIFTUI_HARMONY_DESKTOP
  private static let nativeSemanticKinds: Set<String> = ["progressCircular"]
  #else
  private static let nativeSemanticKinds: Set<String> = [
    "switch", "checkbox", "slider", "segmented", "wheelPicker", "stepper",
    "progressLinear", "progressCircular", "button",
    "navBar", "tabBar", "alert", "confirmationDialog", "menu", "divider",
    "searchField", "datePicker", "nativeSurface",
  ]
  #endif

  private static func hasVisibleChildren(_ orderedChildren: [Element]) -> Bool {
    orderedChildren.contains { child in
      child.props.visible && !(child.props.clipped && child.frame.size.isEmpty)
    }
  }

  /// Preserves SwiftUI-styled button subtrees (configured iOS 27 / macOS 27
  /// styles and custom button styles) instead of discarding their children into
  /// a native `semanticButton` capsule, while keeping the fallback for bare
  /// semantic buttons that carry no SwiftUI-composed content.
  private static func prefersComposedButtonContent(
    _ element: Element,
    semantic: SemanticControl,
    orderedChildren: [Element]
  ) -> Bool {
    semantic.kind == "button"
      && element.kind == .styledButton
      && hasVisibleChildren(orderedChildren)
  }

  private func collectSnapshot(
    _ element: Element,
    into out: inout [SnapshotTreeItem<Int, Node>]
  ) -> Int {
    let props = element.props
    let font = props.font ?? .body
    let frame = element.frame
    let localFrame = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
    let orderedChildren = SnapshotBridgeHelpers.orderedChildren(of: element)
    func number(_ value: Double) -> Double { SnapshotBridgeHelpers.finite(value) }
    func color(_ value: Color?) -> UInt32? { SnapshotBridgeHelpers.argb(value) }
    let sem = props.semanticControl
    var kind: String
    var path = ""
    var resolvedBorder = color(props.borderColor)
    var resolvedBorderWidth = number(props.borderWidth)
    var resolvedBg = color(props.background)
    var resolvedGradientKind: String? = nil
    var resolvedGradientAngle: Double? = nil
    var resolvedGradient: [UInt32]? = nil
    var includeChildren = true

    var navBarSlotElements: [Element]? = nil
    if let sem, sem.kind == "navStack" || sem.kind == "sheet" || sem.kind == "listItem"
      || sem.kind == "bottomBar" || sem.kind == "keyboardToolbar" || sem.kind == "tabContent"
      || sem.kind == "navBarLeading" || sem.kind == "navBarPrincipal" || sem.kind == "navBarTrailing"
    {
      kind = sem.kind
      includeChildren = true
    } else if let sem, sem.kind == "navBar", Self.nativeSemanticKinds.contains("navBar") {
      kind = "navBar"
      includeChildren = false
      var slots: [Element] = []
      func findSlots(_ el: Element) {
        guard el.props.visible, !(el.props.clipped && el.frame.size.isEmpty) else { return }
        if let s = el.props.semanticControl,
          s.kind == "navBarLeading" || s.kind == "navBarPrincipal" || s.kind == "navBarTrailing"
        {
          slots.append(el)
          return
        }
        for c in el.children { findSlots(c) }
      }
      for c in orderedChildren { findSlots(c) }
      if !slots.isEmpty { navBarSlotElements = slots }
    } else if let sem, Self.nativeSemanticKinds.contains(sem.kind),
      !Self.prefersComposedButtonContent(element, semantic: sem, orderedChildren: orderedChildren)
    {
      kind = sem.kind == "button" ? "semanticButton" : sem.kind
      includeChildren = false
    } else {
      switch element.kind {
      case .text: kind = "text"
      case .button, .styledButton: kind = "button"
      case .textField: kind = "editor"
      case .gradient:
        kind = "gradient"
        if let grad = props.gradient {
          switch grad.kind {
          case .linear:
            resolvedGradientKind = "linear"
            let dx = Double(grad.end.x - grad.start.x)
            let dy = Double(grad.end.y - grad.start.y)
            if abs(dx) > 1e-6 || abs(dy) > 1e-6 {
              var deg = atan2(dx, -dy) * 180.0 / .pi
              if deg < 0 { deg += 360.0 }
              resolvedGradientAngle = deg
            }
          case .radial: resolvedGradientKind = "radial"
          case .angular: resolvedGradientKind = "angular"
          }
          resolvedGradient = grad.colors.compactMap { color($0) }
        }
      case .image:
        let rawPath = props.imagePath
        let isVector =
          rawPath.hasPrefix("sf://")
          || rawPath.lowercased().hasSuffix(".svg")
          || rawPath.lowercased().hasSuffix(".pdf")
        if isVector {
          let isTemplate = rawPath.hasPrefix("sf://") || props.imageTemplate
          let fgEncoded = color(props.foreground)
          let cacheKey = VectorPathCacheKey(
            path: rawPath,
            width: Int((number(frame.width) * 4).rounded()),
            height: Int((number(frame.height) * 4).rounded()),
            foreground: isTemplate ? fgEncoded : nil,
            isTemplate: isTemplate
          )
          if let cached = vectorPaths.value(forKey: cacheKey) {
            path = cached.svgPath
            if cached.isStroked {
              resolvedBorder = cached.color
              resolvedBorderWidth = cached.strokeWidth
              resolvedBg = nil
            } else if !cached.svgPath.isEmpty {
              resolvedBg = cached.color
              resolvedBorder = nil
              resolvedBorderWidth = 0
            }
            kind = path.isEmpty ? "image" : "path"
          } else if let vec = VectorImage.load(rawPath), !vec.layers.isEmpty {
            let vbW = max(0.001, vec.bounds.width)
            let vbH = max(0.001, vec.bounds.height)
            let scale = min(frame.width / vbW, frame.height / vbH)
            let tx = (frame.width - vbW * scale) / 2 - vec.bounds.minX * scale
            let ty = (frame.height - vbH * scale) / 2 - vec.bounds.minY * scale
            path = vec.layers.map { scaledCommands($0.path, scale: scale, tx: tx, ty: ty) }.joined(separator: " ")
            let tintCol = fgEncoded ?? 0xFF000000
            if let firstStroke = vec.layers.first?.stroke {
              let strokeCol = isTemplate ? tintCol : (color(firstStroke) ?? tintCol)
              let strokeW = max(1.0, (vec.layers.first?.strokeWidth ?? 2.0) * scale)
              resolvedBorder = strokeCol
              resolvedBorderWidth = strokeW
              resolvedBg = nil
              vectorPaths.setValue(
                VectorPathCacheValue(svgPath: path, isStroked: true, strokeWidth: strokeW, color: strokeCol),
                forKey: cacheKey
              )
            } else {
              let firstFill = vec.layers.first?.fill
              let fillCol = isTemplate ? tintCol : (color(firstFill) ?? tintCol)
              resolvedBg = fillCol
              resolvedBorder = nil
              resolvedBorderWidth = 0
              vectorPaths.setValue(
                VectorPathCacheValue(svgPath: path, isStroked: false, strokeWidth: 0, color: fillCol),
                forKey: cacheKey
              )
            }
            kind = path.isEmpty ? "image" : "path"
          } else {
            kind = "image"
          }
        } else {
          kind = "image"
        }
      case .scroll: kind = "scroll"
      case .path, .shape:
        if let builder = element.pathBuilder {
          path = commands(builder(localFrame))
        } else if element.kind == .path {
          path = commands(props.path)
        }
        kind = path.isEmpty ? "group" : "path"
      default: kind = "group"
      }
      // A pointer-input region with no tap action is a drag surface, not a
      // button. Calling it a button turned every DragGesture into a tap, so the
      // crop frame, the marquee and the canvas move did nothing on Harmony
      // while Android's `dragArea` handled them. Children stay in the tree: the
      // overlay is transparent and the content below still paints.
      if kind == "group" && element.acceptsPointerInput {
        kind = (element.hasDragGesture || element.hasMagnifyGesture)
          ? "dragArea"
          : (element.action != nil ? "button" : "dragArea")
      }
    }
    let effectiveCorner =
      props.shadows.isEmpty ? props.cornerRadius : max(props.cornerRadius, element.shadowCornerRadius)
    let nodeID = element.id.rawValue
    var childIDs: [Int] = []
    if let slotElements = navBarSlotElements {
      childIDs.reserveCapacity(slotElements.count)
      for slot in slotElements where slot.props.visible {
        childIDs.append(collectSnapshot(slot, into: &out))
      }
    } else if includeChildren {
      childIDs.reserveCapacity(orderedChildren.count)
      for child in orderedChildren where child.props.visible && !(child.props.clipped && child.frame.size.isEmpty) {
        if sem?.kind == "sheet",
          child.props.accessibilityIdentifier == "SwiftUI.SheetDragIndicator"
        {
          continue
        }
        childIDs.append(collectSnapshot(child, into: &out))
      }
    }
    let renderedText = props.renderedText ?? props.text
    let resolvedTracking: Double
    if kind == "text" {
      resolvedTracking = leafMeasurer.calibratedTextTracking(
        text: renderedText,
        font: props.font,
        tracking: props.tracking,
        hasRuns: !props.textRuns.isEmpty,
        layoutSize: frame.size,
        lineLimit: props.lineLimit
      )
    } else {
      resolvedTracking = props.tracking
    }
    let node = Node(
      id: nodeID, kind: kind,
      x: number(frame.minX), y: number(frame.minY), width: number(frame.width), height: number(frame.height),
      text: renderedText,
      label: (kind == "button" || kind == "semanticButton") ? buttonLabel(element) : props.accessibilityLabel,
      placeholder: props.placeholder,
      secure: props.secure,
      multiline: props.multiline,
      keyboardType: props.keyboardType,
      autocapitalization: props.autocapitalization,
      submitLabel: props.submitLabel,
      boundFocus: element.boundFocus,
      plainTextField: props.plainTextField ? true : nil,
      dark: props.colorSchemeOverride.map { $0 == .dark },
      magnifiable: element.hasMagnifyGesture ? true : nil,
      image: props.imagePath,
      imageTemplate: props.imageTemplate ? true : nil,
      fontSize: number(font.size), fontWeight: fontWeight(font), fontFamily: fontFamily(font),
      textAlignment: props.textAlignment == .center ? "center" : props.textAlignment == .trailing ? "end" : "start",
      lineSpacing: number(props.lineSpacing), tracking: number(resolvedTracking), underline: props.underline,
      lineLimit: props.lineLimit ?? 0, path: path,
      clipPath: element.clipPathBuilder.map { commands($0(localFrame)) },
      rotation: number(props.rotation), scaleX: number(props.scaleX), scaleY: number(props.scaleY),
      dash: props.dash.map(number),
      foreground: color(props.foreground),
      background: resolvedBg, border: resolvedBorder,
      borderWidth: resolvedBorderWidth,
      radius: SnapshotBridgeHelpers.clampedCornerRadius(effectiveCorner, width: frame.width, height: frame.height),
      opacity: number(props.opacity), blurRadius: number(props.blurRadius),
      backdropBlurRadius: props.backdropBlurRadius > 0 ? number(props.backdropBlurRadius) : nil,
      grayscale: props.saturation < 0.99 ? number(max(0, min(1, 1.0 - props.saturation))) : nil,
      shadowColor: props.shadows.first.flatMap { $0.radius > 0 ? color($0.color) : nil },
      shadowRadius: props.shadows.first.flatMap { $0.radius > 0 ? number($0.radius * pixelsPerPoint) : nil },
      shadowX: props.shadows.first.flatMap { $0.radius > 0 ? number($0.x * pixelsPerPoint) : nil },
      shadowY: props.shadows.first.flatMap { $0.radius > 0 ? number($0.y * pixelsPerPoint) : nil },
      clip: props.clipped,
      scrollIndicators: props.showsScrollIndicators,
      scrollDirection: props.scrollAxes.contains(.horizontal)
        ? (props.scrollAxes.contains(.vertical) ? "both" : "horizontal") : "vertical",
      scrollOffsetX: number(props.scrollOffset.x),
      scrollOffsetY: number(props.scrollOffset.y),
      scrollBottomInset: number(props.scrollContentInsets.bottom),
      scrollDismissesKeyboard: kind == "scroll" ? props.scrollDismissesKeyboard : nil,
      selected: AccessibilityTraits(rawValue: props.accessibilityTraits).contains(.isSelected),
      enabled: props.enabled, hitTesting: props.hitTesting,
      gradientKind: resolvedGradientKind,
      gradientAngle: resolvedGradientAngle,
      gradientColors: resolvedGradient,
      boolValue: sem?.boolValue ?? false,
      doubleValue: number(sem?.doubleValue ?? 0),
      dateOffsetSeconds: sem.flatMap { control in
        guard control.kind == "datePicker" else { return nil }
        return Calendar.current.timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: control.doubleValue))
      },
      minValue: number(sem?.minValue ?? 0),
      maxValue: number(sem?.maxValue ?? 1),
      stepValue: number(sem?.stepValue ?? 0),
      intValue: sem?.intValue ?? 0,
      sheetDragging: kind == "sheet" && (element.presentationConfig?.dragOffset ?? 0) != 0,
      items: sem.flatMap { $0.items.isEmpty ? nil : $0.items },
      itemIcons: sem.flatMap { $0.itemIcons.isEmpty ? nil : $0.itemIcons },
      itemIconVectors: sem.flatMap { encodeTabIconVectors($0) },
      title: sem.flatMap { $0.title.isEmpty ? nil : $0.title },
      subtitle: sem.flatMap { $0.subtitle.isEmpty ? nil : $0.subtitle },
      styleName: sem.flatMap { $0.styleName.isEmpty ? nil : $0.styleName },
      tint: SnapshotBridgeHelpers.resolvedTint(sem?.tint),
      alertActions: sem.flatMap { s in
        s.alertActions.isEmpty
          ? nil
          : s.alertActions.map { AlertActionNode(title: $0.title, role: $0.role, enabled: $0.enabled) }
      })
    out.append(SnapshotTreeItem(key: nodeID, payload: node, childKeys: childIDs))
    return nodeID
  }

  private func encodeTabIconVectors(_ sem: SemanticControl) -> [VectorIconNode?]? {
    guard sem.kind == "tabBar" else { return nil }
    let count = max(sem.items.count, max(sem.itemIcons.count, sem.itemIconVectors.count))
    guard count > 0 else { return nil }
    var out: [VectorIconNode?] = []
    out.reserveCapacity(count)
    var hasAny = false
    for i in 0..<count {
      let vec: VectorImage?
      if i < sem.itemIconVectors.count, let custom = sem.itemIconVectors[i], !custom.layers.isEmpty {
        vec = custom
      } else if i < sem.itemIcons.count, !sem.itemIcons[i].isEmpty {
        vec = VectorImage.load("sf://\(sem.itemIcons[i])")
      } else {
        vec = nil
      }
      if let vec, !vec.layers.isEmpty {
        let b = vec.bounds
        let layers = vec.layers.map { layer in
          VectorIconLayerNode(
            svgPath: layer.path.svgPathData(pixelScale: 1),
            fill: SnapshotBridgeHelpers.argb(layer.fill),
            stroke: SnapshotBridgeHelpers.argb(layer.stroke),
            strokeWidth: SnapshotBridgeHelpers.finite(layer.strokeWidth)
          )
        }
        out.append(VectorIconNode(
          bounds: [
            SnapshotBridgeHelpers.finite(b.minX),
            SnapshotBridgeHelpers.finite(b.minY),
            SnapshotBridgeHelpers.finite(b.width),
            SnapshotBridgeHelpers.finite(b.height),
          ],
          layers: layers
        ))
        hasAny = true
      } else {
        out.append(nil)
      }
    }
    return hasAny ? out : nil
  }

  private func scaledCommands(_ path: Path, scale: Double, tx: Double, ty: Double) -> String {
    path.svgPathData(scale: scale, offsetX: tx, offsetY: ty, pixelScale: 1)
  }

  private func buttonLabel(_ element: Element) -> String {
    element.resolvedAccessibilityLabel
  }

  private func commands(_ path: Path) -> String {
    path.svgPathData(pixelScale: 1)
  }
}
