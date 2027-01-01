import CrossAppKit
#if !os(macOS)
  import CrossFoundation
#endif
import CrossUIKit
import Foundation
import NativeAPI
import Observation
import CrossSwiftUIRuntime
#if CROSS_SWIFTUI_HARMONY
  @_silgen_name("harmony_offscreen_create")
  private func harmony_offscreen_create(_ width: Int32, _ height: Int32) -> UnsafeMutableRawPointer?

  @_silgen_name("harmony_offscreen_path")
  private func harmony_offscreen_path(
    _ canvas: UnsafeMutableRawPointer?,
    _ cmds: UnsafePointer<Double>?,
    _ count: Int32,
    _ fillARGB: UInt32,
    _ strokeARGB: UInt32,
    _ strokeWidth: Double
  )

  @_silgen_name("harmony_offscreen_finish_png")
  private func harmony_offscreen_finish_png(
    _ canvas: UnsafeMutableRawPointer?,
    _ outLen: UnsafeMutablePointer<Int32>?
  ) -> UnsafeMutablePointer<UInt8>?

  @_silgen_name("harmony_free_bytes")
  private func harmony_free_bytes(_ ptr: UnsafeMutablePointer<UInt8>?)
#endif

// MARK: - Hosted NSView / UIView Bridge Protocols

protocol _HostedViewMount: AnyObject {
  func dismantle()
}

struct _HostedMaterialSurface {
  let fillColor: CrossSwiftUIRuntime.Color
  let borderColor: CrossSwiftUIRuntime.Color
  let cornerRadius: Double
}

protocol _HostedViewBackendBridge: AnyObject {
  func createMount(frame: CGRect) -> any _HostedViewMount
  func updateMount(_ mount: any _HostedViewMount, frame: CGRect)
  func materialSurface() -> _HostedMaterialSurface?
}

extension _HostedViewBackendBridge {
  func materialSurface() -> _HostedMaterialSurface? { nil }
}

// MARK: - Shared Generic Representable Bridge & Hosting Lifecycle Helpers

@MainActor
internal protocol _HostedRepresentableAdapter {
  associatedtype HostContainer: AnyObject
  associatedtype Represented: AnyObject
  associatedtype Coordinator

  var registry: ActiveHostMountRegistry<HostContainer> { get }
  var environment: EnvironmentValues { get }

  func makeCoordinator() -> Coordinator
  func makeRepresented(coordinator: Coordinator) -> Represented
  func attachRepresented(_ represented: Represented, to container: HostContainer)
  func measureRepresented(
    _ represented: Represented,
    coordinator: Coordinator,
    proposal: ProposedViewSize
  ) -> CrossSwiftUIRuntime.Size
  func updateRepresented(
    _ represented: Represented,
    coordinator: Coordinator,
    frame: CGRect,
    isInitial: Bool,
    didAppear: inout Bool
  )
  func dismantleRepresented(_ represented: Represented, coordinator: Coordinator, didAppear: inout Bool)
  func hitTestRepresented(
    _ represented: Represented,
    hostContainer: HostContainer?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool
  func handleMouseRepresented(
    _ represented: Represented,
    hostContainer: HostContainer?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool
  func materialSurface(hostContainer: HostContainer?) -> _HostedMaterialSurface?
}

extension _HostedRepresentableAdapter {
  func materialSurface(hostContainer: HostContainer?) -> _HostedMaterialSurface? { nil }
}

internal final class _HostedRepresentableMount<Adapter: _HostedRepresentableAdapter>: _HostedViewMount {
  let adapter: Adapter
  let represented: Adapter.Represented
  let coordinator: Adapter.Coordinator
  weak var hostContainer: Adapter.HostContainer?
  let key: AnyHashable?
  var didAppear = false

  init(
    adapter: Adapter,
    represented: Adapter.Represented,
    coordinator: Adapter.Coordinator,
    hostContainer: Adapter.HostContainer?,
    key: AnyHashable?
  ) {
    self.adapter = adapter
    self.represented = represented
    self.coordinator = coordinator
    self.hostContainer = hostContainer
    self.key = key
  }

  func dismantle() {
    MainActor.assumeIsolated {
      adapter.registry.removeMount(for: hostContainer, key: key)
      adapter.dismantleRepresented(represented, coordinator: coordinator, didAppear: &didAppear)
    }
  }
}

internal final class _HostedRepresentableBridge<Adapter: _HostedRepresentableAdapter>: _HostedViewBackendBridge {
  let adapter: Adapter
  weak var hostContainer: Adapter.HostContainer?
  var viewKey: AnyHashable?
  private var fallbackInstance: _HostedRepresentableMount<Adapter>?

  init(adapter: Adapter, hostContainer: Adapter.HostContainer?) {
    self.adapter = adapter
    self.hostContainer = hostContainer
  }

  @MainActor
  private func lookupInstance(key: AnyHashable?) -> _HostedRepresentableMount<Adapter>? {
    let resolvedKey = key ?? viewKey
    if let existing = adapter.registry.mount(for: hostContainer, key: resolvedKey)
      as? _HostedRepresentableMount<Adapter>
    {
      return existing
    }
    return fallbackInstance
  }

  @MainActor
  private func ensureInstance(key: AnyHashable?) -> _HostedRepresentableMount<Adapter> {
    let resolvedKey = key ?? viewKey
    if let existing = lookupInstance(key: resolvedKey) {
      if let container = hostContainer {
        adapter.attachRepresented(existing.represented, to: container)
      }
      return existing
    }
    let coordinator = adapter.makeCoordinator()
    let represented = adapter.makeRepresented(coordinator: coordinator)
    if let container = hostContainer {
      adapter.attachRepresented(represented, to: container)
    }
    let instance = _HostedRepresentableMount(
      adapter: adapter,
      represented: represented,
      coordinator: coordinator,
      hostContainer: hostContainer,
      key: resolvedKey
    )
    if hostContainer != nil {
      adapter.registry.setMount(instance, for: hostContainer, key: resolvedKey)
    } else {
      fallbackInstance = instance
    }
    return instance
  }

  func measure(key: AnyHashable, proposal: ProposedViewSize) -> CrossSwiftUIRuntime.Size {
    MainActor.assumeIsolated {
      let instance = ensureInstance(key: key)
      return adapter.measureRepresented(instance.represented, coordinator: instance.coordinator, proposal: proposal)
    }
  }

  func createMount(frame: CGRect) -> any _HostedViewMount {
    MainActor.assumeIsolated {
      let instance = ensureInstance(key: viewKey)
      adapter.updateRepresented(
        instance.represented,
        coordinator: instance.coordinator,
        frame: frame,
        isInitial: true,
        didAppear: &instance.didAppear
      )
      return instance
    }
  }

  func updateMount(_ mount: any _HostedViewMount, frame: CGRect) {
    MainActor.assumeIsolated {
      guard let typed = mount as? _HostedRepresentableMount<Adapter> else { return }
      if let container = hostContainer {
        adapter.attachRepresented(typed.represented, to: container)
      }
      adapter.updateRepresented(
        typed.represented,
        coordinator: typed.coordinator,
        frame: frame,
        isInitial: false,
        didAppear: &typed.didAppear
      )
    }
  }

  func materialSurface() -> _HostedMaterialSurface? {
    MainActor.assumeIsolated {
      adapter.materialSurface(hostContainer: hostContainer)
    }
  }

  func hitTest(key: AnyHashable, event: Int, rootPoint: CGPoint, modifiers: EventModifiers) -> Bool {
    guard event == 2 || event == 3 || event == 4 || event == 9 else { return false }
    return MainActor.assumeIsolated {
      guard let instance = lookupInstance(key: key) else { return false }
      return adapter.hitTestRepresented(
        instance.represented,
        hostContainer: hostContainer,
        event: event,
        rootPoint: rootPoint,
        modifiers: modifiers
      )
    }
  }

  func handleMouseInput(key: AnyHashable, event: Int, rootPoint: CGPoint, modifiers: EventModifiers) -> Bool {
    guard event == 2 || event == 4 || event == 9 else { return false }
    return MainActor.assumeIsolated {
      guard let instance = lookupInstance(key: key) else { return false }
      return adapter.handleMouseRepresented(
        instance.represented,
        hostContainer: hostContainer,
        event: event,
        rootPoint: rootPoint,
        modifiers: modifiers
      )
    }
  }

  func makePrimitive() -> _HostedViewPrimitive {
    _HostedViewPrimitive(
      adapter: self,
      bindPath: { key in self.viewKey = key },
      measure: { key, proposal in self.measure(key: key, proposal: proposal) },
      hitTest: { key, ev, pt, mods in self.hitTest(key: key, event: ev, rootPoint: pt, modifiers: mods) },
      mouseInput: { key, ev, pt, mods in self.handleMouseInput(key: key, event: ev, rootPoint: pt, modifiers: mods) }
    )
  }
}

internal enum _DesktopHostingHelpers {
  @MainActor
  static func measureDetached(root: AnyView, isDark: Bool, proposal: ProposedViewSize) -> CGSize {
    #if CROSS_SWIFTUI_HARMONY
      let engine = LayoutEngine(textMeasurer: HarmonyHost.measureText)
    #else
      let engine = LayoutEngine()
    #endif
    let dummy = _HeadlessRenderBackend()
    dummy.environment.colorScheme = isDark ? .dark : .light
    let temp = Renderer(
      backend: dummy,
      root: root,
      size: CrossSwiftUIRuntime.Size(width: Double(proposal.width ?? 420), height: Double(proposal.height ?? 800)),
      layoutEngine: engine
    )
    let sz = temp.sizeThatFits(proposal)
    return CGSize(width: CGFloat(sz.width), height: CGFloat(sz.height))
  }

  #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
    @MainActor
    static func syncAppearance(
      on backend: NativeAPIViewBackend?,
      isDark: Bool,
      isOpaque: Bool,
      rgba: (r: Double, g: Double, b: Double, a: Double)
    ) {
      guard let backend else { return }
      let scheme: CrossSwiftUIRuntime.ColorScheme = isDark ? .dark : .light
      backend.environmentTransform = { env in
        env.colorScheme = scheme
      }
      backend.setColorScheme(scheme)
      if !isOpaque || rgba.a < 0.05 {
        backend.setBackgroundColor(nil)
      } else {
        backend.setBackgroundColor(CrossSwiftUIRuntime.Color(
          red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a
        ))
      }
    }

    @MainActor
    static func dispatchKeyPress(
      _ press: KeyPress,
      to renderer: NativeRenderer?,
      modifiers: EventModifiers
    ) -> Bool {
      if modifiers.contains(.control) && !modifiers.contains(.command) {
        var cmdMods = modifiers
        cmdMods.remove(.control)
        cmdMods.insert(.command)
        let cmdPress = KeyPress(key: press.key, characters: press.characters, modifiers: cmdMods)
        if renderer?.dispatchKeyPress(cmdPress) == true { return true }
      }
      return renderer?.dispatchKeyPress(press) == true
    }
  #endif
}

// MARK: - Color / Font / Image AppKit Interop

extension CrossSwiftUIRuntime.Color {
  public init(nsColor: CrossAppKit.NSColor) {
    if nsColor.isDynamic {
      self.init { scheme in
        let app = CrossAppKit.NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let c = nsColor.resolved(for: app)
        return (Double(c.r), Double(c.g), Double(c.b), Double(c.a))
      }
    } else {
      let c = nsColor.resolved()
      self.init(red: Double(c.r), green: Double(c.g), blue: Double(c.b), opacity: Double(c.a))
    }
  }

  public init(_ nsColor: CrossAppKit.NSColor) {
    self.init(nsColor: nsColor)
  }

  #if !os(macOS)
    public init(cgColor: CGColor) {
      self.init(
        red: Double(cgColor.red),
        green: Double(cgColor.green),
        blue: Double(cgColor.blue),
        opacity: Double(cgColor.alpha)
      )
    }

    public init(_ cgColor: CGColor) {
      self.init(cgColor: cgColor)
    }

    public var cgColor: CGColor? {
      let r = resolved(in: .light)
      return CGColor(
        red: CGFloat(r.red),
        green: CGFloat(r.green),
        blue: CGFloat(r.blue),
        alpha: CGFloat(r.opacity)
      )
    }
  #endif
}

extension CrossAppKit.NSColor {
  public convenience init(_ color: CrossSwiftUIRuntime.Color) {
    self.init(name: nil) { appearance in
      let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      let resolved = color.resolved(in: isDark ? .dark : .light)
      return CrossAppKit.NSColor(
        srgbRed: CGFloat(resolved.red),
        green: CGFloat(resolved.green),
        blue: CGFloat(resolved.blue),
        alpha: CGFloat(resolved.opacity)
      )
    }
  }
}

extension CrossSwiftUIRuntime.Font {
  public init(_ font: CrossAppKit.NSFont) {
    self.init(
      size: font.pointSize,
      weight: Weight(font.fontDescriptor.weight.cssWeight),
      family: font.fontName
    )
  }
}

extension CrossSwiftUIRuntime.Font.Resolved {
  public var ctFont: CrossAppKit.NSFont {
    let nsWeight: CrossAppKit.NSFont.Weight
    switch weight.value {
    case ..<150: nsWeight = .ultraLight
    case ..<250: nsWeight = .thin
    case ..<350: nsWeight = .light
    case ..<450: nsWeight = .regular
    case ..<550: nsWeight = .medium
    case ..<650: nsWeight = .semibold
    case ..<750: nsWeight = .bold
    case ..<850: nsWeight = .heavy
    default: nsWeight = .black
    }
    if family == "Consolas" || family.lowercased().contains("mono") {
      return CrossAppKit.NSFont.monospacedSystemFont(ofSize: pointSize, weight: nsWeight)
    }
    if family == "Georgia" || family.lowercased().contains("serif") {
      let base = CrossAppKit.NSFont.systemFont(ofSize: pointSize, weight: nsWeight)
      if let desc = base.fontDescriptor.withDesign(.serif),
         let serif = CrossAppKit.NSFont(descriptor: desc, size: pointSize)
      {
        return serif
      }
    }
    return CrossAppKit.NSFont(name: family, size: pointSize)
      ?? CrossAppKit.NSFont.systemFont(ofSize: pointSize, weight: nsWeight)
  }
}

extension CrossSwiftUIRuntime.Image {
  public init(nsImage: CrossAppKit.NSImage) {
    if let sym = nsImage.symbolName {
      self.init(systemName: sym)
    } else {
      let sz = CrossSwiftUIRuntime.Size(width: Double(nsImage.size.width), height: Double(nsImage.size.height))
      if let existingFile = nsImage.filePath {
        self.init(filePath: existingFile, size: sz, isTemplate: nsImage.isTemplate)
        return
      }
      if let data = nsImage.imageData, !data.isEmpty,
         let mem = nsImage._ensureMemoryImageKey()
      {
        self = CrossSwiftUIRuntime.Image._fromMemory(
          key: mem.key,
          data: data,
          size: CGSize(width: nsImage.size.width, height: nsImage.size.height),
          isTemplate: nsImage.isTemplate
        )
        return
      }
      let path = nsImage.ensureTemporaryFilePath() ?? ""
      self.init(filePath: path, size: sz, isTemplate: nsImage.isTemplate)
    }
  }
}

// MARK: - NSViewRepresentable

public struct NSViewRepresentableContext<Representable: NSViewRepresentable> {
  public let coordinator: Representable.Coordinator
  public let environment: EnvironmentValues
}

@MainActor @preconcurrency
public protocol NSViewRepresentable: CrossSwiftUIRuntime.View where Body == _HostedViewPrimitive {
  associatedtype NSViewType: CrossAppKit.NSView
  associatedtype Coordinator = Void
  typealias Context = NSViewRepresentableContext<Self>

  func makeCoordinator() -> Coordinator
  func makeNSView(context: NSViewRepresentableContext<Self>) -> NSViewType
  func updateNSView(_ nsView: NSViewType, context: NSViewRepresentableContext<Self>)
  static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator)
  func sizeThatFits(
    _ proposal: ProposedViewSize,
    nsView: NSViewType,
    context: NSViewRepresentableContext<Self>
  ) -> CGSize?
}

extension NSViewRepresentable where Coordinator == Void {
  public func makeCoordinator() -> Void { () }
}

extension NSViewRepresentable {
  public static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator) {}

  public func sizeThatFits(
    _ proposal: ProposedViewSize,
    nsView: NSViewType,
    context: NSViewRepresentableContext<Self>
  ) -> CGSize? {
    nil
  }
}

private struct WeakHostingView {
  weak var view: NSView?
}

private enum HostingViewEnvironmentKey: EnvironmentKey {
  static let defaultValue = WeakHostingView(view: nil)
}

extension EnvironmentValues {
  fileprivate var _currentHostingView: WeakHostingView {
    get { self[HostingViewEnvironmentKey.self] }
    set { self[HostingViewEnvironmentKey.self] = newValue }
  }
}

private let ActiveHostingContext = ActiveHostMountRegistry<NSView>()

private struct NSViewRepresentableAdapter<R: NSViewRepresentable>: _HostedRepresentableAdapter {
  let representable: R
  let environment: EnvironmentValues
  var registry: ActiveHostMountRegistry<NSView> { ActiveHostingContext }

  func makeCoordinator() -> R.Coordinator { representable.makeCoordinator() }

  func makeRepresented(coordinator: R.Coordinator) -> R.NSViewType {
    representable.makeNSView(context: NSViewRepresentableContext<R>(coordinator: coordinator, environment: environment))
  }

  func attachRepresented(_ represented: R.NSViewType, to container: NSView) {
    if represented.superview !== container { container.addSubview(represented) }
  }

  func measureRepresented(
    _ represented: R.NSViewType,
    coordinator: R.Coordinator,
    proposal: ProposedViewSize
  ) -> CrossSwiftUIRuntime.Size {
    let ctx = NSViewRepresentableContext<R>(coordinator: coordinator, environment: environment)
    if let custom = representable.sizeThatFits(proposal, nsView: represented, context: ctx) {
      return CrossSwiftUIRuntime.Size(width: Double(custom.width), height: Double(custom.height))
    }
    let intrinsic = represented.intrinsicContentSize
    let w = intrinsic.width >= 0 ? Double(intrinsic.width) : Double(proposal.width ?? 0)
    let h = intrinsic.height >= 0 ? Double(intrinsic.height) : Double(proposal.height ?? 0)
    return CrossSwiftUIRuntime.Size(width: max(0, w), height: max(0, h))
  }

  func updateRepresented(
    _ represented: R.NSViewType,
    coordinator: R.Coordinator,
    frame: CGRect,
    isInitial: Bool,
    didAppear: inout Bool
  ) {
    represented.managesNativeFrameExternally = true
    if isInitial || represented.frame != frame {
      represented.frame = frame
    }
    #if !os(macOS)
      if isInitial, let tv = represented as? NSTextView, !tv.isFieldEditorProxy {
        _ = tv.ensureStandaloneNativeEditor()
      }
    #endif
    let ctx = NSViewRepresentableContext<R>(coordinator: coordinator, environment: environment)
    representable.updateNSView(represented, context: ctx)
    #if !os(macOS)
      if let tv = represented as? NSTextView, !tv.isFieldEditorProxy {
        tv.syncStandaloneNativeEditor()
      }
    #endif
  }

  func dismantleRepresented(_ represented: R.NSViewType, coordinator: R.Coordinator, didAppear: inout Bool) {
    represented.managesNativeFrameExternally = false
    R.dismantleNSView(represented, coordinator: coordinator)
    represented.removeFromSuperview()
  }

  private static func makeMouseNSEvent(
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers,
    window: NSWindow?
  ) -> NSEvent? {
    let type: NSEvent.EventType
    let button: Int
    let clickCount: Int
    switch event {
    case 2: (type, button, clickCount) = (.leftMouseDown, 0, 1)
    case 3: (type, button, clickCount) = (.leftMouseUp, 0, 1)
    case 4: (type, button, clickCount) = (.leftMouseDown, 0, 2)
    case 9: (type, button, clickCount) = (.rightMouseDown, 1, 1)
    default: return nil
    }
    var flags: NSEvent.ModifierFlags = []
    if modifiers.contains(.shift) { flags.insert(.shift) }
    if modifiers.contains(.control) || modifiers.contains(.command) { flags.insert(.command) }
    if modifiers.contains(.option) { flags.insert(.option) }
    let winHeight = window?.contentLayoutRect.height ?? 0
    return NSEvent(
      type: type,
      locationInWindow: NSPoint(x: rootPoint.x, y: max(0, winHeight - rootPoint.y)),
      modifierFlags: flags,
      windowNumber: window?.windowNumber ?? 0,
      window: window,
      buttonNumber: button,
      clickCount: clickCount
    )
  }

  func materialSurface(hostContainer: NSView?) -> _HostedMaterialSurface? {
    guard R.NSViewType.self is NSGlassEffectView.Type || R.NSViewType.self is NSVisualEffectView.Type else {
      return nil
    }
    let isDark = environment.colorScheme == .dark
    let hostRadius = Double(hostContainer?.layer?.cornerRadius ?? hostContainer?.superview?.layer?.cornerRadius ?? 0)
    let fill = isDark
      ? CrossSwiftUIRuntime.Color(red: 0.145, green: 0.145, blue: 0.16, opacity: 0.96)
      : CrossSwiftUIRuntime.Color(red: 0.965, green: 0.965, blue: 0.975, opacity: 0.96)
    let border = isDark
      ? CrossSwiftUIRuntime.Color(red: 1.0, green: 1.0, blue: 1.0, opacity: 0.14)
      : CrossSwiftUIRuntime.Color(red: 0.0, green: 0.0, blue: 0.0, opacity: 0.12)
    return _HostedMaterialSurface(fillColor: fill, borderColor: border, cornerRadius: hostRadius > 0 ? hostRadius : 12.0)
  }

  func hitTestRepresented(
    _ represented: R.NSViewType,
    hostContainer: NSView?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool {
    guard represented.ownedNativeView == nil,
      let nsEv = Self.makeMouseNSEvent(
        event: event, rootPoint: rootPoint, modifiers: modifiers, window: represented.window ?? hostContainer?.window
      )
    else { return false }
    let prevEvent = NSApplication.shared.currentEvent
    NSApplication.shared.currentEvent = nsEv
    defer { NSApplication.shared.currentEvent = prevEvent }
    return represented.hitTest(NSPoint(x: rootPoint.x, y: rootPoint.y)) != nil
  }

  func handleMouseRepresented(
    _ represented: R.NSViewType,
    hostContainer: NSView?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool {
    guard represented.ownedNativeView == nil,
      let nsEv = Self.makeMouseNSEvent(
        event: event, rootPoint: rootPoint, modifiers: modifiers, window: represented.window ?? hostContainer?.window
      )
    else { return false }
    let prevEvent = NSApplication.shared.currentEvent
    NSApplication.shared.currentEvent = nsEv
    defer { NSApplication.shared.currentEvent = prevEvent }
    guard let hit = represented.hitTest(NSPoint(x: rootPoint.x, y: rootPoint.y)) else { return false }
    if event == 9 { hit.rightMouseDown(with: nsEv) } else { hit.mouseDown(with: nsEv) }
    return true
  }
}

extension NSViewRepresentable {
  public var body: _HostedViewPrimitive {
    let env = EnvironmentValues.current
    let host = env._currentHostingView.view ?? ActiveHostingContext.currentHostingView
    return _HostedRepresentableBridge(
      adapter: NSViewRepresentableAdapter(representable: self, environment: env),
      hostContainer: host
    ).makePrimitive()
  }
}

internal final class _HeadlessRenderBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var transactionHandler: ((() -> Void) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()
}

// MARK: - NSHostingView & NSHostingController

public struct NSHostingSizingOptions: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let minSize = NSHostingSizingOptions(rawValue: 1 << 0)
  public static let intrinsicContentSize = NSHostingSizingOptions(rawValue: 1 << 1)
  public static let maxSize = NSHostingSizingOptions(rawValue: 1 << 2)
  public static let preferredContentSize = NSHostingSizingOptions(rawValue: 1 << 3)
  public static let standardBounds: NSHostingSizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
}

@MainActor
open class NSHostingView<Content: CrossSwiftUIRuntime.View>: NSView {
  public typealias SizingOptions = NSHostingSizingOptions

  open override var isFlipped: Bool { true }

  public var sizingOptions: SizingOptions = .standardBounds
  public var rootView: Content {
    didSet {
      rebuildRenderer()
    }
  }

  #if os(Windows)
    internal private(set) var nativeAPIBackend: NativeAPIViewBackend?
    public private(set) var nativeRenderer: NativeRenderer?
    private var keyWindowObserver: NSObjectProtocol?
    private var surfaceContentOffset: NSPoint = .zero
    private var usesRetainedChildSurface = false
    private weak var retainedWindow: NSWindow?
    private var lastRenderedToolbarSelection: NSToolbarItem.Identifier?
    private var lastSyncedDarkMode: Bool?
  #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
    internal private(set) var nativeAPIBackend: NativeAPIViewBackend?
    public private(set) var nativeRenderer: NativeRenderer?
  #endif

  public init(rootView: Content) {
    self.rootView = rootView
    super.init(frame: .zero)
    installAssetResolversOnce()
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  open override var intrinsicContentSize: NSSize {
    let proposedWidth: CGFloat? = (sizingOptions == [.intrinsicContentSize] || frame.width <= 0) ? nil : frame.width
    return measureDetached(proposal: ProposedViewSize(width: proposedWidth, height: nil))
  }

  private func measureDetached(proposal: ProposedViewSize) -> NSSize {
    let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    return _DesktopHostingHelpers.measureDetached(
      root: AnyView(HostingScopeView(host: self, content: rootView, includeToolbar: false)),
      isDark: isDark,
      proposal: proposal
    )
  }

  open override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    #if os(Windows)
      if let win = window {
        if usesRetainedChildSurface, let nativeRenderer, let nativeAPIBackend {
          if retainedWindow === win {
            let targetSize = frame.width > 0 && frame.height > 0 ? frame.size : win.contentLayoutRect.size
            if targetSize.width > 0 && targetSize.height > 0 {
              if frame.size != targetSize || frame.origin != .zero {
                frame = NSRect(origin: .zero, size: targetSize)
              }
              ownedNativeView?.setFrame(NativeAPI.Rectangle(
                x: 0, y: 0, width: Double(targetSize.width), height: Double(targetSize.height)
              ))
              nativeRenderer.resize(to: CrossSwiftUIRuntime.Size(
                width: Double(targetSize.width), height: Double(targetSize.height)
              ))
            }
            let isDark = win.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            if lastSyncedDarkMode != isDark {
              syncAppearanceAndBackground()
              nativeRenderer.setNeedsRender()
            }
            let desiredSelection = win.toolbar?._effectiveSelectedItemIdentifier
            if lastRenderedToolbarSelection != desiredSelection {
              lastRenderedToolbarSelection = desiredSelection
              nativeRenderer.setNeedsRender()
            }
            win.toolbar?.onSelectionChanged = { [weak self, weak nativeRenderer, weak win] in
              self?.lastRenderedToolbarSelection = win?.toolbar?._effectiveSelectedItemIdentifier
              nativeRenderer?.setNeedsRender()
            }
            ownedNativeView?.setVisible(true)
            ActiveHostingContext.currentHostingView = self
            nativeRenderer.renderIfNeeded()
            ActiveHostingContext.currentHostingView = nil
            nativeAPIBackend.syncSize()
            return
          } else {
            teardownRenderer()
          }
        }
        attachIfPossible()
      } else {
        if usesRetainedChildSurface, retainedWindow != nil {
          ownedNativeView?.setVisible(false)
        } else {
          teardownRenderer()
        }
      }
    #else
      if window != nil {
        attachIfPossible()
      } else {
        teardownRenderer()
      }
    #endif
  }

  private var isFlushingLayout = false

  open override func layout() {
    super.layout()
    guard !isFlushingLayout else { return }
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      if nativeRenderer?.isRenderingNow == true { return }
    #endif
    isFlushingLayout = true
    defer { isFlushingLayout = false }
    ActiveHostingContext.currentHostingView = self
    defer { ActiveHostingContext.currentHostingView = nil }
    #if os(Windows)
      if let nativeRenderer {
        nativeRenderer.renderIfNeeded()
        nativeAPIBackend?.syncSize()
      }
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      nativeRenderer?.renderIfNeeded()
    #endif
  }

  open override func applySurfaceContentOffset(x: Double, y: Double) {
    #if os(Windows)
      surfaceContentOffset = NSPoint(x: x, y: y)
      if let nativeAPIBackend {
        let w = Double(max(1, frame.width > 0 ? frame.width : (window?.contentLayoutRect.width ?? 1)))
        let h = Double(max(1, frame.height > 0 ? frame.height : (window?.contentLayoutRect.height ?? 1)))
        nativeAPIBackend.setContentLayout(offsetX: x, offsetY: y, width: w, height: h)
      }
    #endif
  }

  open override func flushNativeWindowPaint() {
    #if os(Windows)
      if let nativeRenderer {
        ActiveHostingContext.currentHostingView = self
        defer { ActiveHostingContext.currentHostingView = nil }
        nativeRenderer.renderIfNeeded()
        nativeAPIBackend?.syncSize()
      }
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      if let nativeRenderer {
        ActiveHostingContext.currentHostingView = self
        defer { ActiveHostingContext.currentHostingView = nil }
        nativeRenderer.renderIfNeeded()
      }
    #endif
  }

  open override func applyWindowFrameChange(
    contentSize: NSSize,
    envelopeSize: NSSize? = nil,
    contentOffset: NSPoint = .zero,
    display: Bool,
    commitNativeBounds: @escaping () -> Void
  ) -> Bool {
    #if os(Windows)
      if let nativeAPIBackend {
        surfaceContentOffset = contentOffset
        if superview === window?.contentView, superview !== self {
          superview?.frame = NSRect(origin: .zero, size: contentSize)
        }
        self.frame = NSRect(origin: .zero, size: contentSize)
        let cw = Double(max(1, contentSize.width))
        let ch = Double(max(1, contentSize.height))
        commitNativeBounds()
        nativeAPIBackend.setContentLayout(
          offsetX: Double(contentOffset.x),
          offsetY: Double(contentOffset.y),
          width: cw,
          height: ch
        )
        nativeAPIBackend.syncSize()
        nativeRenderer?.resize(
          to: CrossSwiftUIRuntime.Size(width: cw, height: ch)
        )
        if display {
          ActiveHostingContext.currentHostingView = self
          nativeRenderer?.renderIfNeeded()
          ActiveHostingContext.currentHostingView = nil
        }
        return true
      }
      return false
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      if let nativeAPIBackend {
        if superview === window?.contentView, superview !== self {
          superview?.frame = NSRect(origin: .zero, size: contentSize)
        }
        self.frame = NSRect(origin: .zero, size: contentSize)
        commitNativeBounds()
        let w = Double(max(1, contentSize.width))
        let h = Double(max(1, contentSize.height))
        nativeAPIBackend.resize(width: w, height: h)
        nativeRenderer?.resize(to: CrossSwiftUIRuntime.Size(width: w, height: h))
        if display {
          ActiveHostingContext.currentHostingView = self
          nativeRenderer?.renderIfNeeded()
          ActiveHostingContext.currentHostingView = nil
        }
        return true
      }
      return false
    #else
      return false
    #endif
  }

  open override func viewDidChangeFrameSize(from oldSize: NSSize) {
    super.viewDidChangeFrameSize(from: oldSize)
    guard frame.width > 0 && frame.height > 0 else { return }
    #if os(Windows)
      if let nativeAPIBackend {
        if usesRetainedChildSurface {
          ownedNativeView?.setFrame(NativeAPI.Rectangle(
            x: Double(frame.origin.x), y: Double(frame.origin.y),
            width: Double(frame.width), height: Double(frame.height)
          ))
        }
        nativeAPIBackend.setContentLayout(
          offsetX: Double(surfaceContentOffset.x),
          offsetY: Double(surfaceContentOffset.y),
          width: Double(frame.width),
          height: Double(frame.height)
        )
        nativeAPIBackend.syncSize()
        nativeRenderer?.resize(
          to: CrossSwiftUIRuntime.Size(width: Double(frame.width), height: Double(frame.height))
        )
        return
      }
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      if let nativeAPIBackend {
        nativeAPIBackend.resize(width: Double(frame.width), height: Double(frame.height))
        nativeRenderer?.resize(
          to: CrossSwiftUIRuntime.Size(width: Double(frame.width), height: Double(frame.height))
        )
      }
    #endif
  }

  open override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    syncAppearanceAndBackground()
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      nativeRenderer?.setNeedsRender()
    #endif
  }

  private func syncAppearanceAndBackground() {
    guard let win = window else { return }
    let isDark = win.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    #if os(Windows)
      lastSyncedDarkMode = isDark
    #endif
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      let bg = win.backgroundColor.resolved(for: win.effectiveAppearance)
      _DesktopHostingHelpers.syncAppearance(
        on: nativeAPIBackend,
        isDark: isDark,
        isOpaque: win.isOpaque,
        rgba: (Double(bg.r), Double(bg.g), Double(bg.b), Double(bg.a))
      )
    #endif
  }

  private func attachIfPossible() {
    #if CROSS_SWIFTUI_HARMONY
      guard let win = window else { return }
      let publishToHarmony: @MainActor () -> Void = { [weak self, weak win] in
        guard let self, let win else { return }
        HarmonyHost.mountRootView(
          AnyView(HostingScopeView(host: self, content: self.rootView)),
          forSurface: win.harmonySurfaceId
        )
      }
      win.onDidOrderFront = publishToHarmony
      if win.isVisible {
        publishToHarmony()
      }
      return
    #else
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      guard nativeRenderer == nil, let win = window, let nativeWin = win.nativeWindow else { return }
    #endif
    let initialSize = frame.width > 0 && frame.height > 0 ? frame.size : win.contentLayoutRect.size
    let w = Double(max(1, initialSize.width))
    let h = Double(max(1, initialSize.height))

    let isDirectWindowContent = (win.contentView === self)
    let isContainerTabChild = !isDirectWindowContent
      && (superview === win.contentView && superview?.ownedNativeView == nil)

    #if os(Windows)
      let targetView: NativeAPI.View
      let useTopLevelHost = isDirectWindowContent
        || (isContainerTabChild
          && (!win.isOpaque || !win.styleMask.contains(.titled))
          && (superview?.subviews.count ?? 0) <= 1)
      if (isDirectWindowContent || useTopLevelHost), let cv = nativeWin.contentView {
        self.ownedNativeView = cv
        self.usesRetainedChildSurface = false
        self.retainedWindow = nil
        targetView = cv
      } else if let subNV = ensureNativeView() {
        if let parentNV = superview?.ownedNativeView ?? nativeWin.contentView {
          parentNV.addSubview(subNV)
        }
        subNV.setFrame(NativeAPI.Rectangle(
          x: Double(frame.origin.x), y: Double(frame.origin.y), width: w, height: h
        ))
        subNV.setVisible(true)
        self.usesRetainedChildSurface = isContainerTabChild
        self.retainedWindow = isContainerTabChild ? win : nil
        targetView = subNV
      } else {
        return
      }
      NativeAPIViewBackend.prepareApplication()
      let createdBackend = NativeAPIViewBackend(view: targetView, window: nativeWin)
      self.nativeAPIBackend = createdBackend
      let initOffset = win.nativeContentOffset
      if initOffset.x != 0 || initOffset.y != 0 {
        surfaceContentOffset = initOffset
        createdBackend.setContentLayout(
          offsetX: Double(initOffset.x),
          offsetY: Double(initOffset.y),
          width: w,
          height: h
        )
      }
      syncAppearanceAndBackground()
      if let obs = keyWindowObserver {
        NotificationCenter.default.removeObserver(obs)
      }
      keyWindowObserver = NotificationCenter.default.addObserver(
        forName: NSWindow.didBecomeKeyNotification, object: win, queue: nil
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.nativeAPIBackend?.syncSize()
          self?.nativeAPIBackend?.focusPrimaryInput()
        }
      }
      win.onDidOrderFront = { [weak self] in
        MainActor.assumeIsolated {
          self?.nativeAPIBackend?.syncSize()
          self?.nativeAPIBackend?.focusPrimaryInput()
        }
      }
      createdBackend.onPreKeyDown = { [weak self] vk, modifiers in
        guard let self, let nsWin = self.window else { return false }
        ActiveHostingContext.currentHostingView = self
        defer { ActiveHostingContext.currentHostingView = nil }
        if self.forwardKeyDownToNSWindowIfIntercepted(nsWin: nsWin, vk: vk, modifiers: modifiers) {
          return true
        }
        if let press = win32KeyPress(forVK: vk, modifiers: modifiers) {
          if _DesktopHostingHelpers.dispatchKeyPress(press, to: self.nativeRenderer, modifiers: modifiers) {
            return true
          }
        }
        return false
      }
      ActiveHostingContext.currentHostingView = self
      let createdNative = NativeRenderer(
        backend: createdBackend,
        root: AnyView(HostingScopeView(host: self, content: rootView))
      )
      self.nativeRenderer = createdNative
      createdBackend.onResize = { [weak createdNative] newSize in
        createdNative?.resize(to: newSize)
      }
      createdNative.resize(to: CrossSwiftUIRuntime.Size(width: w, height: h))
      createdNative.mount()
      createdBackend.syncSize()
      lastRenderedToolbarSelection = win.toolbar?._effectiveSelectedItemIdentifier
      lastSyncedDarkMode = win.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      win.toolbar?.onSelectionChanged = { [weak self, weak createdNative, weak win] in
        self?.lastRenderedToolbarSelection = win?.toolbar?._effectiveSelectedItemIdentifier
        createdNative?.setNeedsRender()
      }
      ActiveHostingContext.currentHostingView = nil
      return
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      guard let createdBackend = NativeAPIViewBackend(window: nativeWin) else {
        return
      }
      self.nativeAPIBackend = createdBackend
      syncAppearanceAndBackground()
      createdBackend.onPreKeyDown = { [weak self] rawKeyval, modifiers in
        guard let self, let nsWin = self.window else { return false }
        let keyval = UInt32(truncatingIfNeeded: rawKeyval)
        ActiveHostingContext.currentHostingView = self
        defer { ActiveHostingContext.currentHostingView = nil }
        let vk = gtk4KeyvalToWin32VK(keyval)
        if vk != 0,
          self.forwardKeyDownToNSWindowIfIntercepted(nsWin: nsWin, vk: vk, modifiers: modifiers)
        {
          return true
        }
        if let press = gtk4KeyPress(forKeyval: keyval, modifiers: modifiers) {
          if _DesktopHostingHelpers.dispatchKeyPress(press, to: self.nativeRenderer, modifiers: modifiers) {
            return true
          }
        }
        return false
      }
      ActiveHostingContext.currentHostingView = self
      let createdNative = NativeRenderer(
        backend: createdBackend,
        root: AnyView(HostingScopeView(host: self, content: rootView))
      )
      self.nativeRenderer = createdNative
      createdBackend.onResize = { [weak createdNative] newSize in
        createdNative?.resize(to: newSize)
      }
      createdNative.resize(to: CrossSwiftUIRuntime.Size(width: w, height: h))
      createdNative.mount()
      let prevOrderFront = win.onDidOrderFront
      win.onDidOrderFront = { [weak self] in
        prevOrderFront?()
        self?.syncAppearanceAndBackground()
      }
      win.toolbar?.onSelectionChanged = { [weak createdNative] in
        createdNative?.setNeedsRender()
      }
      ActiveHostingContext.currentHostingView = nil
    #endif
    #endif
  }

  private func rebuildRenderer() {
    #if CROSS_SWIFTUI_HARMONY
      if let win = window {
        if win.isVisible {
          HarmonyHost.mountRootView(
            AnyView(HostingScopeView(host: self, content: self.rootView)),
            forSurface: win.harmonySurfaceId
          )
        } else {
          attachIfPossible()
        }
      }
      return
    #endif
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      if let nativeRenderer {
        ActiveHostingContext.currentHostingView = self
        nativeRenderer.setRoot(AnyView(HostingScopeView(host: self, content: rootView)))
        ActiveHostingContext.currentHostingView = nil
        return
      }
      attachIfPossible()
    #endif
  }

  private func teardownRenderer() {
    #if os(Windows)
      if let obs = keyWindowObserver {
        NotificationCenter.default.removeObserver(obs)
        keyWindowObserver = nil
      }
      nativeRenderer?.unmount()
      nativeRenderer = nil
      nativeAPIBackend = nil
      if usesRetainedChildSurface, let nv = ownedNativeView {
        _ = retainedWindow?.nativeWindow?.contentView?.removeSubview(nv)
        ownedNativeView = nil
      }
      usesRetainedChildSurface = false
      retainedWindow = nil
      lastRenderedToolbarSelection = nil
      lastSyncedDarkMode = nil
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      nativeRenderer?.unmount()
      nativeRenderer = nil
      nativeAPIBackend = nil
    #endif
    ActiveHostingContext.removeAllMounts(for: self)
  }

  /// Translates key-down events into `CrossAppKit.NSEvent` and lets subclasses like
  /// `PalettePanel` or `DialogPanel` run their `sendEvent` hooks.
  private func forwardKeyDownToNSWindowIfIntercepted(
    nsWin: NSWindow, vk: Int, modifiers: EventModifiers
  ) -> Bool {
    var flags: NSEvent.ModifierFlags = []
    if modifiers.contains(.shift) { flags.insert(.shift) }
    if modifiers.contains(.control) {
      // On Windows/Linux, Ctrl acts as Command for app shortcuts (Ctrl+K, Ctrl+W, Ctrl+,)
      flags.insert(.command)
    }
    if modifiers.contains(.option) { flags.insert(.option) }
    if modifiers.contains(.command) { flags.insert(.command) }

    let appKitLoc = NSPoint(x: 0, y: max(0, nsWin.contentLayoutRect.height))
    let nsEv = NSEvent.win32KeyEvent(
      type: .keyDown,
      vk: vk,
      modifierFlags: flags,
      location: appKitLoc,
      windowNumber: nsWin.windowNumber,
      window: nsWin
    )
    guard NSEvent.dispatchLocalMonitors(nsEv) != nil else {
      return true
    }
    nsWin._eventReachedBaseSendEvent = false
    nsWin._suppressLocalMonitorInSendEvent = true
    nsWin.sendEvent(nsEv)
    nsWin._suppressLocalMonitorInSendEvent = false
    return !nsWin._eventReachedBaseSendEvent
  }
}

private struct WindowToolbarBarView: CrossSwiftUIRuntime.View {
  let toolbar: NSToolbar
  @Environment(\.colorScheme) private var colorScheme

  var body: some CrossSwiftUIRuntime.View {
    let items: [NSToolbarItem] = MainActor.assumeIsolated {
      toolbar.populateFromDelegateIfNeeded()
      return toolbar.items.filter {
        $0.itemIdentifier != .flexibleSpace && $0.itemIdentifier != .space
      }
    }
    let selectedID: NSToolbarItem.Identifier? = MainActor.assumeIsolated {
      toolbar._effectiveSelectedItemIdentifier
    }
    let isDark = colorScheme == .dark
    let barBg = isDark
      ? CrossSwiftUIRuntime.Color(red: 0.16, green: 0.16, blue: 0.175, opacity: 1.0)
      : CrossSwiftUIRuntime.Color(red: 0.94, green: 0.94, blue: 0.955, opacity: 1.0)
    let selectedBg = isDark
      ? CrossSwiftUIRuntime.Color(red: 1.0, green: 1.0, blue: 1.0, opacity: 0.14)
      : CrossSwiftUIRuntime.Color(red: 0.0, green: 0.0, blue: 0.0, opacity: 0.08)

    HStack(spacing: 4) {
      Spacer(minLength: 0)
      ForEach(Array(items.enumerated()), id: \.offset) { _, item in
        let isSelected = item.itemIdentifier == selectedID
        VStack(spacing: 3) {
          if let sym = item.image?.symbolName {
            Image(systemName: sym)
              .font(.system(size: 18, weight: .regular))
              .frame(width: 22, height: 22)
          }
          if !item.label.isEmpty {
            Text(verbatim: item.label)
              .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
              .lineLimit(1)
          }
        }
        .foregroundStyle(isSelected ? CrossSwiftUIRuntime.Color.accentColor : CrossSwiftUIRuntime.Color.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(isSelected ? selectedBg : CrossSwiftUIRuntime.Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture {
          DispatchQueue.main.async {
            toolbar._pendingSelectedItemIdentifier = item.itemIdentifier
            item.performAction()
            toolbar._pendingSelectedItemIdentifier = nil
            if let win = NSApplication.shared.windows.first(where: { $0.toolbar === toolbar }) {
              win._commitPendingTransitionFrameIfNeeded()
              win.contentView?.flushNativeWindowPaint()
            }
          }
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 12)
    .frame(maxWidth: .infinity, minHeight: 60, maxHeight: 60)
    .background(barBg)
  }
}

private struct HostingScopeView<Content: CrossSwiftUIRuntime.View>: CrossSwiftUIRuntime.View {
  weak var host: NSView?
  let content: Content
  let includeToolbar: Bool

  init(host: NSView?, content: Content, includeToolbar: Bool = true) {
    self.host = host
    self.content = content
    self.includeToolbar = includeToolbar
  }

  var body: some CrossSwiftUIRuntime.View {
    let _ = { ActiveHostingContext.currentHostingView = host }()
    let activeToolbar: NSToolbar? = MainActor.assumeIsolated {
      guard includeToolbar, let host, let win = host.window, let tb = win.toolbar, tb.isVisible else {
        return nil
      }
      let isRootHost = (win.contentView === host)
        || (host.superview === win.contentView && host.superview?.ownedNativeView == nil)
      guard isRootHost else { return nil }
      tb.populateFromDelegateIfNeeded()
      return tb.items.isEmpty ? nil : tb
    }
    let scale: CGFloat = MainActor.assumeIsolated {
      max(1.0, host?.window?.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1.0)
    }
    Group {
      if let toolbar = activeToolbar {
        VStack(spacing: 0) {
          WindowToolbarBarView(toolbar: toolbar)
          Divider()
          content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
      } else {
        content
      }
    }
    .environment(\._currentHostingView, WeakHostingView(view: host))
    .environment(\.displayScale, scale)
    .environment(\.pixelLength, 1.0 / scale)
  }
}

public struct NSHostingSceneBridgingOptions: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let toolbars = NSHostingSceneBridgingOptions(rawValue: 1 << 0)
  public static let title = NSHostingSceneBridgingOptions(rawValue: 1 << 1)
  public static let all: NSHostingSceneBridgingOptions = [.toolbars, .title]
}

@MainActor
open class NSHostingController<Content: CrossSwiftUIRuntime.View>: NSViewController {
  public typealias SizingOptions = NSHostingSizingOptions

  public var sizingOptions: SizingOptions = .standardBounds {
    didSet { hostingView.sizingOptions = sizingOptions }
  }
  public var sceneBridgingOptions: NSHostingSceneBridgingOptions = .all

  public var rootView: Content {
    get { hostingView.rootView }
    set { hostingView.rootView = newValue }
  }

  private let hostingView: NSHostingView<Content>

  public init(rootView: Content) {
    self.hostingView = NSHostingView(rootView: rootView)
    super.init(nibName: nil, bundle: nil)
    self.view = hostingView
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

// MARK: - @NSApplicationDelegateAdaptor

public protocol _ApplicationDelegateProvider {
  @MainActor func _installDelegate()
}

@MainActor
@propertyWrapper
public struct NSApplicationDelegateAdaptor<DelegateType: NSObject & NSApplicationDelegate>: _ApplicationDelegateProvider {
  public let wrappedValue: DelegateType

  public init(_ delegateType: DelegateType.Type = DelegateType.self) {
    self.wrappedValue = delegateType.init()
  }

  public init(_ makeDelegate: @autoclosure @escaping () -> DelegateType) {
    self.wrappedValue = makeDelegate()
  }

  public func _installDelegate() {
    installAssetResolversOnce()
    NSApplication.shared.delegate = wrappedValue
  }
}

nonisolated(unsafe) private var didInstallAssetResolvers = false

internal func installAssetResolversOnce() {
  guard !didInstallAssetResolvers else { return }
  didInstallAssetResolvers = true
  #if !os(macOS)
    bootstrapAppResources()
  #endif
  _ = VectorImage.hasSymbol("circle")
  #if !os(macOS)
    CrossSwiftUIRuntime.Text.inlineIntentExtractor = { run in
      run.inlinePresentationIntent?.rawValue ?? 0
    }
  #endif
  let previousAssetResolver = CrossSwiftUIRuntime.Image.assetPathResolver
  CrossSwiftUIRuntime.Image.assetPathResolver = { name, bundle in
    CrossAppKit.NSImage.resolveAssetPath(named: name, in: bundle)
      ?? previousAssetResolver?(name, bundle)
  }
  CrossAppKit.NSImage.symbolLookupHandler = { symbolName in
    VectorImage.hasSymbol(symbolName)
  }
  CrossUIKit.UIImage.symbolLookupHandler = { symbolName in
    VectorImage.hasSymbol(symbolName)
  }
  CrossUIKit.UIApplication._hostBootstrapHook = {
    installAssetResolversOnce()
  }
  #if !os(macOS) && !CROSS_SWIFTUI_HARMONY
    #if os(Windows)
      CrossAppKit.CrossOffscreenWindowsTextBridge.ensureInstalled()
    #endif
    CrossAppKit.NSImage.offscreenRenderer = { size, flipped, ops in
      let scale = 2.0
      let pxW = max(1, Int(ceil(Double(size.width) * scale)))
      let pxH = max(1, Int(ceil(Double(size.height) * scale)))
      guard let canvas = CrossOffscreenCanvas(width: pxW, height: pxH) else { return nil }

      func mapRect(_ r: NSRect) -> CGRect {
        let y = flipped ? Double(r.origin.y) : Double(size.height - r.origin.y - r.size.height)
        return CGRect(
          x: Double(r.origin.x) * scale,
          y: y * scale,
          width: Double(r.size.width) * scale,
          height: Double(r.size.height) * scale
        )
      }

      func mapCommands(_ cmds: [Double]) -> [Double] {
        var out = cmds
        var i = 0
        while i < cmds.count {
          let n = cmds[i] == 2 ? 6 : cmds[i] == 3 ? 0 : 2
          for j in stride(from: 1, through: n, by: 2) where i + j + 1 < cmds.count {
            let x = cmds[i + j]
            let y = cmds[i + j + 1]
            out[i + j] = x * scale
            out[i + j + 1] = (flipped ? y : (Double(size.height) - y)) * scale
          }
          i += n + 1
        }
        return out
      }

      for op in ops {
        switch op {
        case .shape(let rect, let radius, let fillARGB, let strokeARGB, let strokeWidth):
          let mr = mapRect(rect)
          canvas.drawShape(
            x: mr.minX, y: mr.minY, width: mr.width, height: mr.height,
            radius: Double(radius) * scale,
            fillARGB: fillARGB, strokeARGB: strokeARGB, strokeWidth: Double(strokeWidth) * scale
          )
        case .path(let commands, let fillARGB, let strokeARGB, let strokeWidth):
          canvas.drawPath(
            commands: mapCommands(commands),
            fillARGB: fillARGB, strokeARGB: strokeARGB, strokeWidth: Double(strokeWidth) * scale
          )
        case .symbol(let name, let rect, let colorARGB, _, let weight):
          guard let vec = VectorImage.loadSymbol(name), vec.bounds.width > 0, vec.bounds.height > 0
          else { continue }
          let mr = mapRect(rect)
          let s = min(mr.width / vec.bounds.width, mr.height / vec.bounds.height)
          let weightBoost = (weight - 400.0) / 500.0 * 0.45
          let sw = vec.strokeWidth > 0 ? max(1.1 * scale, (vec.strokeWidth + weightBoost) * s) : 0
          let tx = mr.minX + (mr.width - vec.bounds.width * s) / 2 - vec.bounds.minX * s
          let ty = mr.minY + (mr.height - vec.bounds.height * s) / 2 - vec.bounds.minY * s
          for p in vec.paths {
            let tp = p.transformed(x: tx, y: ty, sx: s, sy: s)
            canvas.drawPath(
              commands: tp.commands,
              fillARGB: sw > 0 ? 0 : colorARGB,
              strokeARGB: sw > 0 ? colorARGB : 0,
              strokeWidth: sw
            )
          }
        case .image:
          break
        case .text(let string, let rect, let fontSize, let colorARGB):
          let mr = mapRect(rect)
          canvas.drawText(
            string,
            x: mr.minX, y: mr.minY, width: mr.width, height: mr.height,
            fontSize: Double(fontSize) * scale,
            colorARGB: colorARGB
          )
        }
      }

      let data = canvas.finishPNG()
      return data.isEmpty ? nil : data
    }
    CrossUIKit.UIImage.offscreenRenderer = CrossAppKit.NSImage.offscreenRenderer
    CrossAppKit.NSImage.vectorRasterizer = { spec, size in
      let pxSide = max(64, Int(ceil(Double(max(size.width, size.height)) * 2.0)))
      guard let vec = VectorImage.load(spec), vec.bounds.width > 0, vec.bounds.height > 0,
        let canvas = CrossOffscreenCanvas(width: pxSide, height: pxSide)
      else { return nil }
      let box = Double(pxSide)
      let pad = box * 0.08
      let avail = max(1.0, box - pad * 2.0)
      let s = min(avail / vec.bounds.width, avail / vec.bounds.height)
      let tx = pad + (avail - vec.bounds.width * s) * 0.5 - vec.bounds.minX * s
      let ty = pad + (avail - vec.bounds.height * s) * 0.5 - vec.bounds.minY * s
      for layer in vec.layers {
        let tp = layer.path.transformed(x: tx, y: ty, sx: s, sy: s)
        let fillARGB: UInt32
        if let f = layer.fill, f.opacity > 0 {
          fillARGB = f.argb
        } else if layer.stroke == nil && vec.strokeWidth == 0 {
          fillARGB = 0xFF000000
        } else {
          fillARGB = 0
        }
        let strokeARGB: UInt32
        let strokeW: Double
        if let st = layer.stroke, st.opacity > 0 {
          strokeARGB = st.argb
          strokeW = max(1.5, layer.strokeWidth * s)
        } else if vec.strokeWidth > 0 && fillARGB == 0 {
          strokeARGB = 0xFF000000
          strokeW = max(1.5, vec.strokeWidth * s)
        } else {
          strokeARGB = 0
          strokeW = 0
        }
        canvas.drawPath(
          commands: tp.commands,
          fillARGB: fillARGB,
          strokeARGB: strokeARGB,
          strokeWidth: strokeW
        )
      }
      let data = canvas.finishPNG()
      return data.isEmpty ? nil : data
    }
  #elseif CROSS_SWIFTUI_HARMONY
    MainActor.assumeIsolated {
      CrossAppKit.NSWindow._harmonyWindowSurfaceHandler = { surfaceId, isTransparent, width, height, bleed in
        let fixedSize: CrossSwiftUIRuntime.Size? =
          (isTransparent && width > 0 && height > 0)
          ? CrossSwiftUIRuntime.Size(width: width, height: height)
          : nil
        MainActor.assumeIsolated {
          HarmonyHost.configureWindowSurface(
            forSurface: surfaceId,
            isTransparent: isTransparent,
            contentSize: fixedSize,
            shadowBleed: bleed
          )
        }
      }
      HarmonyHost.keyEventHandler = { surfaceId, keyCode in
        CrossAppKit._harmonyHandleKeyEvent(surfaceId: surfaceId, keyCode: keyCode)
      }
    }
    CrossAppKit.NSImage.vectorRasterizer = { spec, size in
      // HarmonyOS PC statusBarManager recommends 24vp (48px @2x) and enforces a PixelMap size cap.
      let pxSide = Int32(max(32, min(48, Int(ceil(Double(max(size.width, size.height)) * 1.5)))))
      return _rasterizeVectorToPNG(
        spec: spec,
        pxSide: pxSide,
        create: { harmony_offscreen_create($0, $1) },
        drawPath: { harmony_offscreen_path($0, $1, $2, $3, $4, $5) },
        finishPNG: { harmony_offscreen_finish_png($0, $1) },
        freeBytes: { harmony_free_bytes($0) }
      )
    }
  #endif
}

#if CROSS_SWIFTUI_HARMONY
  private func _rasterizeVectorToPNG(
    spec: String,
    pxSide: Int32,
    create: (Int32, Int32) -> UnsafeMutableRawPointer?,
    drawPath: (
      UnsafeMutableRawPointer?,
      UnsafePointer<Double>?,
      Int32,
      UInt32,
      UInt32,
      Double
    ) -> Void,
    finishPNG: (UnsafeMutableRawPointer?, UnsafeMutablePointer<Int32>?) -> UnsafeMutablePointer<UInt8>?,
    freeBytes: (UnsafeMutablePointer<UInt8>?) -> Void
  ) -> Data? {
    guard let vec = VectorImage.load(spec), vec.bounds.width > 0, vec.bounds.height > 0 else {
      return nil
    }
    guard let canvas = create(pxSide, pxSide) else { return nil }
    let box = Double(pxSide)
    let pad = box * 0.08
    let avail = max(1.0, box - pad * 2.0)
    let s = min(avail / vec.bounds.width, avail / vec.bounds.height)
    let tx = pad + (avail - vec.bounds.width * s) * 0.5 - vec.bounds.minX * s
    let ty = pad + (avail - vec.bounds.height * s) * 0.5 - vec.bounds.minY * s
    for layer in vec.layers {
      let tp = layer.path.transformed(x: tx, y: ty, sx: s, sy: s)
      let fillARGB: UInt32
      if let f = layer.fill, f.opacity > 0 {
        fillARGB = f.argb
      } else if layer.stroke == nil && vec.strokeWidth == 0 {
        fillARGB = 0xFF000000
      } else {
        fillARGB = 0
      }
      let strokeARGB: UInt32
      let strokeW: Double
      if let st = layer.stroke, st.opacity > 0 {
        strokeARGB = st.argb
        strokeW = max(1.5, layer.strokeWidth * s)
      } else if vec.strokeWidth > 0 && fillARGB == 0 {
        strokeARGB = 0xFF000000
        strokeW = max(1.5, vec.strokeWidth * s)
      } else {
        strokeARGB = 0
        strokeW = 0
      }
      tp.commands.withUnsafeBufferPointer { buf in
        drawPath(canvas, buf.baseAddress, Int32(buf.count), fillARGB, strokeARGB, strokeW)
      }
    }
    var outLen: Int32 = 0
    guard let ptr = finishPNG(canvas, &outLen), outLen > 0 else { return nil }
    let data = Data(bytes: ptr, count: Int(outLen))
    freeBytes(ptr)
    return data
  }
#endif

#if !os(macOS)
  private func bootstrapAppResources() {
    let fm = FileManager.default
    let exeDir = URL(fileURLWithPath: CommandLine.arguments.first ?? ".").deletingLastPathComponent()
    let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
    var candidates: [URL] = [exeDir, cwd]
    #if CROSS_SWIFTUI_HARMONY
      if let resDir = MainActor.assumeIsolated({ HarmonyHost.resourcesDirectory }), !resDir.isEmpty {
        candidates.insert(URL(fileURLWithPath: resDir), at: 0)
      }
    #endif
    var cursor = exeDir
    for _ in 0..<5 {
      cursor = cursor.deletingLastPathComponent()
      candidates.append(cursor)
    }
    var searchPaths = CrossAppKit.NSImage.resourceSearchPaths
    var didLoadStringsCatalog = false
    var didConfigureAppIcon = false
    if XCStringsCatalog.shared.systemLanguagesProvider == nil {
      XCStringsCatalog.shared.systemLanguagesProvider = { NSApplication._systemPreferredLanguages }
    }
    for root in candidates {
      var bases: [URL] = [root]
      if let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
        for child in children {
          if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            bases.append(child)
          }
        }
      }
      for base in bases {
        let hasCatalog: Bool = {
          if fm.fileExists(atPath: base.appendingPathComponent("Assets.xcassets").path) {
            return true
          }
          if let items = try? fm.contentsOfDirectory(atPath: base.path) {
            return items.contains { $0.lowercased().hasSuffix(".xcassets") }
          }
          return false
        }()
        if hasCatalog, !searchPaths.contains(base.path) {
          searchPaths.append(base.path)
        }
        if !didLoadStringsCatalog {
          let infoStrings = base.appendingPathComponent("Resources/InfoPlist.xcstrings")
          let mainStrings = base.appendingPathComponent("Resources/Localizable.xcstrings")
          var loadedHere = false
          if fm.fileExists(atPath: infoStrings.path), let data = try? Data(contentsOf: infoStrings) {
            loadedHere = XCStringsCatalog.shared.load(data: data, merge: true) || loadedHere
          }
          if fm.fileExists(atPath: mainStrings.path), let data = try? Data(contentsOf: mainStrings) {
            loadedHere = XCStringsCatalog.shared.load(data: data, merge: true) || loadedHere
          }
          if loadedHere {
            didLoadStringsCatalog = true
          }
        }
        if !didConfigureAppIcon {
          let pngURL = fm.fileExists(atPath: base.appendingPathComponent("Resources/AppIcon.png").path)
            ? base.appendingPathComponent("Resources/AppIcon.png")
            : base.appendingPathComponent("AppIcon.png")
          let icoURL = fm.fileExists(atPath: base.appendingPathComponent("Resources/AppIcon.ico").path)
            ? base.appendingPathComponent("Resources/AppIcon.ico")
            : base.appendingPathComponent("AppIcon.ico")
          if fm.fileExists(atPath: pngURL.path), let nsImg = CrossAppKit.NSImage(contentsOf: pngURL) {
            didConfigureAppIcon = true
            if Thread.isMainThread {
              MainActor.assumeIsolated {
                CrossAppKit.NSApplication.shared.applicationIconImage = nsImg
              }
            } else {
              DispatchQueue.main.async {
                CrossAppKit.NSApplication.shared.applicationIconImage = nsImg
              }
            }
            #if os(Windows)
              if fm.fileExists(atPath: icoURL.path) {
                _ = NativeAPI.Application.shared.setIcon(icoURL.path)
              }
            #else
              _ = NativeAPI.Application.shared.setIcon(pngURL.path)
            #endif
          } else if fm.fileExists(atPath: icoURL.path) {
            didConfigureAppIcon = true
            _ = NativeAPI.Application.shared.setIcon(icoURL.path)
          }
        }
      }
    }
    XCStringsCatalog.shared.latchLaunchLanguageIfNeeded()
    CrossAppKit.NSImage.resourceSearchPaths = searchPaths
  }
#endif
