import CrossAppKit
import CrossUIKit
import Foundation
import NativeAPI
import Observation
import CrossSwiftUIRuntime

/// Ensures CrossSwiftUI's SF Symbol catalog, `.xcassets` search paths, and offscreen
/// PNG rasterizer are installed before UIKit delegates or asset symbols run.
public func _installCrossSwiftUIBootstrap() {
  installAssetResolversOnce()
}

// MARK: - Color / Font / Image / EdgeInsets UIKit Interop

extension CrossSwiftUIRuntime.Color {
  public init(uiColor: CrossUIKit.UIColor) {
    installAssetResolversOnce()
    if uiColor.isDynamic {
      self.init { scheme in
        let tc = CrossUIKit.UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let c = uiColor.resolved(for: tc)
        return (Double(c.r), Double(c.g), Double(c.b), Double(c.a))
      }
    } else {
      let c = uiColor.resolved()
      self.init(red: Double(c.r), green: Double(c.g), blue: Double(c.b), opacity: Double(c.a))
    }
  }

  public init(_ uiColor: CrossUIKit.UIColor) {
    self.init(uiColor: uiColor)
  }
}

extension CrossUIKit.UIColor {
  public convenience init(_ color: CrossSwiftUIRuntime.Color) {
    installAssetResolversOnce()
    self.init { traits in
      let isDark = traits.userInterfaceStyle == .dark
      let resolved = color.resolved(in: isDark ? .dark : .light)
      return CrossUIKit.UIColor(
        red: CGFloat(resolved.red),
        green: CGFloat(resolved.green),
        blue: CGFloat(resolved.blue),
        alpha: CGFloat(resolved.opacity)
      )
    }
  }
}

extension CrossSwiftUIRuntime.Font {
  public init(_ font: CrossUIKit.UIFont) {
    self.init(
      size: font.pointSize,
      weight: Weight(font.fontDescriptor.weight.cssWeight),
      family: font.fontName
    )
  }
}

extension CrossSwiftUIRuntime.Image {
  public init(uiImage: CrossUIKit.UIImage) {
    installAssetResolversOnce()
    if let sym = uiImage.symbolName, uiImage.tintColorOverride == nil {
      self.init(systemName: sym)
    } else {
      let sz = CrossSwiftUIRuntime.Size(width: Double(uiImage.size.width), height: Double(uiImage.size.height))
      let isTemplate = uiImage.renderingMode == .alwaysTemplate
      if let existingFile = uiImage.filePath {
        self.init(filePath: existingFile, size: sz, isTemplate: isTemplate)
        return
      }
      if let data = uiImage.imageData, !data.isEmpty {
        let hash = _crossSampledFNV1aHash(data)
        let key = "mem://uiimg_\(data.count)_\(String(hash, radix: 16))"
        self = CrossSwiftUIRuntime.Image._fromMemory(
          key: key,
          data: data,
          size: CGSize(width: uiImage.size.width, height: uiImage.size.height),
          isTemplate: isTemplate
        )
        return
      }
      let path = uiImage.ensureTemporaryFilePath() ?? ""
      self.init(
        filePath: path,
        size: sz,
        isTemplate: isTemplate
      )
    }
  }
}

extension CrossSwiftUIRuntime.EdgeInsets {
  public init(_ insets: CrossUIKit.UIEdgeInsets) {
    self.init(
      top: Double(insets.top),
      leading: Double(insets.left),
      bottom: Double(insets.bottom),
      trailing: Double(insets.right)
    )
  }

  public init(_ insets: CrossUIKit.NSDirectionalEdgeInsets) {
    self.init(
      top: Double(insets.top),
      leading: Double(insets.leading),
      bottom: Double(insets.bottom),
      trailing: Double(insets.trailing)
    )
  }
}

// MARK: - Active UIKit Hosting Scope

private struct WeakUIHostingView {
  weak var view: UIView?
}

private enum UIHostingViewEnvironmentKey: EnvironmentKey {
  static let defaultValue = WeakUIHostingView(view: nil)
}

extension EnvironmentValues {
  fileprivate var _currentUIHostingView: WeakUIHostingView {
    get { self[UIHostingViewEnvironmentKey.self] }
    set { self[UIHostingViewEnvironmentKey.self] = newValue }
  }
}

private let ActiveUIHostingContext = ActiveHostMountRegistry<UIView>()

@MainActor
private func _syncTraitCollection(_ view: UIView, environment: EnvironmentValues) {
  let desired: UIUserInterfaceStyle = environment.colorScheme == .dark ? .dark : .light
  if view.overrideUserInterfaceStyle != desired {
    view.overrideUserInterfaceStyle = desired
  }
}

@MainActor
private func _dispatchHostedUIViewMouse(
  rootView: UIView,
  event: Int,
  rootPoint: CGPoint,
  modifiers: EventModifiers
) -> Bool {
  let localPt = CGPoint(x: rootPoint.x - rootView.frame.minX, y: rootPoint.y - rootView.frame.minY)
  var keyFlags: UIKeyModifierFlags = []
  if modifiers.contains(.shift) { keyFlags.insert(.shift) }
  if modifiers.contains(.control) { keyFlags.insert(.control) }
  if modifiers.contains(.option) { keyFlags.insert(.alternate) }
  if modifiers.contains(.command) { keyFlags.insert(.command) }

  let buttonMask: UIEvent.ButtonMask = (event == 9) ? .secondary : .primary
  let tapCount = (event == 4) ? 2 : 1
  let dummyEvent = UIEvent(type: .touches, modifierFlags: keyFlags, buttonMask: buttonMask)
  guard let hit = rootView.hitTest(localPt, with: dummyEvent) else {
    return false
  }

  // Dispatch gesture recognizers up the view hierarchy
  var recognizedGesture = false
  var cursor: UIView? = hit
  while let v = cursor {
    for gr in v.gestureRecognizers ?? [] where gr.isEnabled {
      if let tap = gr as? UITapGestureRecognizer {
        if tap.buttonMaskRequired == buttonMask && tapCount >= tap.numberOfTapsRequired {
          tap._fireRecognized(at: rootPoint, state: .ended)
          recognizedGesture = true
        }
      } else if event == 9, let lp = gr as? UILongPressGestureRecognizer {
        lp._fireRecognized(at: rootPoint, state: .ended)
        recognizedGesture = true
      }
    }
    if v === rootView { break }
    cursor = v.superview
  }

  if let control = hit as? UIControl, control.isEnabled, event != 9 {
    control.sendActions(for: [.touchUpInside, .primaryActionTriggered])
    return true
  }

  let beganTouch = UITouch(
    locationInWindow: rootPoint,
    phase: .began,
    tapCount: tapCount,
    window: rootView.window,
    view: hit
  )
  let beganEv = UIEvent(type: .touches, touches: [beganTouch], modifierFlags: keyFlags, buttonMask: buttonMask)
  hit.touchesBegan([beganTouch], with: beganEv)

  let endedTouch = UITouch(
    locationInWindow: rootPoint,
    phase: .ended,
    tapCount: tapCount,
    window: rootView.window,
    view: hit
  )
  let endedEv = UIEvent(type: .touches, touches: [endedTouch], modifierFlags: keyFlags, buttonMask: buttonMask)
  hit.touchesEnded([endedTouch], with: endedEv)

  return recognizedGesture || true
}

// MARK: - UIViewRepresentable

public struct UIViewRepresentableContext<Representable: UIViewRepresentable> {
  public let coordinator: Representable.Coordinator
  public let transaction: Transaction
  public let environment: EnvironmentValues

  public init(
    coordinator: Representable.Coordinator,
    transaction: Transaction = Transaction(),
    environment: EnvironmentValues
  ) {
    self.coordinator = coordinator
    self.transaction = transaction
    self.environment = environment
  }
}

@MainActor @preconcurrency
public protocol UIViewRepresentable: CrossSwiftUIRuntime.View where Body == _HostedViewPrimitive {
  associatedtype UIViewType: CrossUIKit.UIView
  associatedtype Coordinator = Void
  typealias Context = UIViewRepresentableContext<Self>

  func makeCoordinator() -> Coordinator
  func makeUIView(context: UIViewRepresentableContext<Self>) -> UIViewType
  func updateUIView(_ uiView: UIViewType, context: UIViewRepresentableContext<Self>)
  static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator)
  func sizeThatFits(
    _ proposal: ProposedViewSize,
    uiView: UIViewType,
    context: UIViewRepresentableContext<Self>
  ) -> CGSize?
}

extension UIViewRepresentable where Coordinator == Void {
  public func makeCoordinator() -> Void { () }
}

extension UIViewRepresentable {
  public static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator) {}

  public func sizeThatFits(
    _ proposal: ProposedViewSize,
    uiView: UIViewType,
    context: UIViewRepresentableContext<Self>
  ) -> CGSize? {
    nil
  }
}

@MainActor
private func _hitTestHostedUIView(
  _ rootView: UIView,
  rootPoint: CGPoint
) -> Bool {
  guard rootView.ownedNativeView == nil else { return false }
  let localPt = CGPoint(x: rootPoint.x - rootView.frame.minX, y: rootPoint.y - rootView.frame.minY)
  return rootView.hitTest(localPt, with: nil) != nil
}

@MainActor
private func _layoutHostedUIView(_ view: UIView, frame: CGRect, isInitial: Bool) {
  if isInitial || view.frame != frame {
    view.frame = frame
  }
  if isInitial {
    view.layoutIfNeeded()
    if view.prefersNativeBacking {
      _ = view.ensureNativeSubtree()
      view.layoutIfNeeded()
    }
  } else {
    if view.prefersNativeBacking {
      _ = view.ensureNativeSubtree()
    }
    view.layoutIfNeeded()
  }
}

private struct UIViewRepresentableAdapter<R: UIViewRepresentable>: _HostedRepresentableAdapter {
  let representable: R
  let environment: EnvironmentValues
  var registry: ActiveHostMountRegistry<UIView> { ActiveUIHostingContext }

  func makeCoordinator() -> R.Coordinator { representable.makeCoordinator() }

  func makeRepresented(coordinator: R.Coordinator) -> R.UIViewType {
    let view = representable.makeUIView(
      context: UIViewRepresentableContext<R>(coordinator: coordinator, environment: environment)
    )
    _syncTraitCollection(view, environment: environment)
    return view
  }

  func attachRepresented(_ represented: R.UIViewType, to container: UIView) {
    if represented.superview !== container { container.addSubview(represented) }
  }

  func measureRepresented(
    _ represented: R.UIViewType,
    coordinator: R.Coordinator,
    proposal: ProposedViewSize
  ) -> CrossSwiftUIRuntime.Size {
    _syncTraitCollection(represented, environment: environment)
    let ctx = UIViewRepresentableContext<R>(coordinator: coordinator, environment: environment)
    if let custom = representable.sizeThatFits(proposal, uiView: represented, context: ctx) {
      return CrossSwiftUIRuntime.Size(width: max(0, Double(custom.width)), height: max(0, Double(custom.height)))
    }
    let intrinsic = represented.intrinsicContentSize
    let targetSize = CGSize(
      width: proposal.width ?? (intrinsic.width >= 0 ? intrinsic.width : 0),
      height: proposal.height ?? (intrinsic.height >= 0 ? intrinsic.height : 0)
    )
    let fitted = represented.sizeThatFits(targetSize)
    let w = proposal.width.map(Double.init) ?? (intrinsic.width >= 0 ? Double(intrinsic.width) : Double(max(0, fitted.width)))
    let h = proposal.height.map(Double.init) ?? (intrinsic.height >= 0 ? Double(intrinsic.height) : Double(max(0, fitted.height)))
    return CrossSwiftUIRuntime.Size(width: max(0, w), height: max(0, h))
  }

  func updateRepresented(
    _ represented: R.UIViewType,
    coordinator: R.Coordinator,
    frame: CGRect,
    isInitial: Bool,
    didAppear: inout Bool
  ) {
    _syncTraitCollection(represented, environment: environment)
    if isInitial || represented.frame != frame {
      represented.frame = frame
    }
    let ctx = UIViewRepresentableContext<R>(coordinator: coordinator, environment: environment)
    representable.updateUIView(represented, context: ctx)
    _layoutHostedUIView(represented, frame: frame, isInitial: isInitial)
  }

  func dismantleRepresented(_ represented: R.UIViewType, coordinator: R.Coordinator, didAppear: inout Bool) {
    R.dismantleUIView(represented, coordinator: coordinator)
    represented.removeFromSuperview()
  }

  func hitTestRepresented(
    _ represented: R.UIViewType,
    hostContainer: UIView?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool {
    _hitTestHostedUIView(represented, rootPoint: rootPoint)
  }

  func handleMouseRepresented(
    _ represented: R.UIViewType,
    hostContainer: UIView?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool {
    guard represented.ownedNativeView == nil else { return false }
    return _dispatchHostedUIViewMouse(rootView: represented, event: event, rootPoint: rootPoint, modifiers: modifiers)
  }
}

extension UIViewRepresentable {
  public var body: _HostedViewPrimitive {
    installAssetResolversOnce()
    let env = EnvironmentValues.current
    let host = env._currentUIHostingView.view ?? ActiveUIHostingContext.currentHostingView
    return _HostedRepresentableBridge(
      adapter: UIViewRepresentableAdapter(representable: self, environment: env),
      hostContainer: host
    ).makePrimitive()
  }
}

// MARK: - UIViewControllerRepresentable

public struct UIViewControllerRepresentableContext<Representable: UIViewControllerRepresentable> {
  public let coordinator: Representable.Coordinator
  public let transaction: Transaction
  public let environment: EnvironmentValues

  public init(
    coordinator: Representable.Coordinator,
    transaction: Transaction = Transaction(),
    environment: EnvironmentValues
  ) {
    self.coordinator = coordinator
    self.transaction = transaction
    self.environment = environment
  }
}

@MainActor @preconcurrency
public protocol UIViewControllerRepresentable: CrossSwiftUIRuntime.View where Body == _HostedViewPrimitive {
  associatedtype UIViewControllerType: CrossUIKit.UIViewController
  associatedtype Coordinator = Void
  typealias Context = UIViewControllerRepresentableContext<Self>

  func makeCoordinator() -> Coordinator
  func makeUIViewController(context: UIViewControllerRepresentableContext<Self>) -> UIViewControllerType
  func updateUIViewController(_ uiViewController: UIViewControllerType, context: UIViewControllerRepresentableContext<Self>)
  static func dismantleUIViewController(_ uiViewController: UIViewControllerType, coordinator: Coordinator)
  func sizeThatFits(
    _ proposal: ProposedViewSize,
    uiViewController: UIViewControllerType,
    context: UIViewControllerRepresentableContext<Self>
  ) -> CGSize?
}

extension UIViewControllerRepresentable where Coordinator == Void {
  public func makeCoordinator() -> Void { () }
}

extension UIViewControllerRepresentable {
  public static func dismantleUIViewController(_ uiViewController: UIViewControllerType, coordinator: Coordinator) {}

  public func sizeThatFits(
    _ proposal: ProposedViewSize,
    uiViewController: UIViewControllerType,
    context: UIViewControllerRepresentableContext<Self>
  ) -> CGSize? {
    nil
  }
}

private struct UIViewControllerRepresentableAdapter<R: UIViewControllerRepresentable>: _HostedRepresentableAdapter {
  let representable: R
  let environment: EnvironmentValues
  var registry: ActiveHostMountRegistry<UIView> { ActiveUIHostingContext }

  func makeCoordinator() -> R.Coordinator { representable.makeCoordinator() }

  func makeRepresented(coordinator: R.Coordinator) -> R.UIViewControllerType {
    let vc = representable.makeUIViewController(
      context: UIViewControllerRepresentableContext<R>(coordinator: coordinator, environment: environment)
    )
    vc.loadViewIfNeeded()
    _syncTraitCollection(vc.view, environment: environment)
    return vc
  }

  func attachRepresented(_ represented: R.UIViewControllerType, to container: UIView) {
    if represented.view.superview !== container { container.addSubview(represented.view) }
  }

  func measureRepresented(
    _ represented: R.UIViewControllerType,
    coordinator: R.Coordinator,
    proposal: ProposedViewSize
  ) -> CrossSwiftUIRuntime.Size {
    _syncTraitCollection(represented.view, environment: environment)
    let ctx = UIViewControllerRepresentableContext<R>(coordinator: coordinator, environment: environment)
    if let custom = representable.sizeThatFits(proposal, uiViewController: represented, context: ctx) {
      return CrossSwiftUIRuntime.Size(width: max(0, Double(custom.width)), height: max(0, Double(custom.height)))
    }
    let pref = represented.preferredContentSize
    let w = proposal.width.map(Double.init) ?? (pref.width > 0 ? Double(pref.width) : 240.0)
    let h = proposal.height.map(Double.init) ?? (pref.height > 0 ? Double(pref.height) : 140.0)
    return CrossSwiftUIRuntime.Size(width: max(0, w), height: max(0, h))
  }

  func updateRepresented(
    _ represented: R.UIViewControllerType,
    coordinator: R.Coordinator,
    frame: CGRect,
    isInitial: Bool,
    didAppear: inout Bool
  ) {
    _syncTraitCollection(represented.view, environment: environment)
    let needsAppear = isInitial && !didAppear
    if needsAppear {
      represented.viewWillAppear(false)
    }
    if isInitial || represented.view.frame != frame {
      represented.view.frame = frame
    }
    let ctx = UIViewControllerRepresentableContext<R>(coordinator: coordinator, environment: environment)
    representable.updateUIViewController(represented, context: ctx)
    _layoutHostedUIView(represented.view, frame: frame, isInitial: isInitial)
    if needsAppear {
      didAppear = true
      represented.viewDidAppear(false)
    }
  }

  func dismantleRepresented(_ represented: R.UIViewControllerType, coordinator: R.Coordinator, didAppear: inout Bool) {
    if didAppear {
      represented.viewWillDisappear(false)
    }
    R.dismantleUIViewController(represented, coordinator: coordinator)
    represented.viewIfLoaded?.removeFromSuperview()
    if didAppear {
      represented.viewDidDisappear(false)
      didAppear = false
    }
  }

  func hitTestRepresented(
    _ represented: R.UIViewControllerType,
    hostContainer: UIView?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool {
    _hitTestHostedUIView(represented.view!, rootPoint: rootPoint)
  }

  func handleMouseRepresented(
    _ represented: R.UIViewControllerType,
    hostContainer: UIView?,
    event: Int,
    rootPoint: CGPoint,
    modifiers: EventModifiers
  ) -> Bool {
    let rootView = represented.view!
    guard rootView.ownedNativeView == nil else { return false }
    return _dispatchHostedUIViewMouse(rootView: rootView, event: event, rootPoint: rootPoint, modifiers: modifiers)
  }
}

extension UIViewControllerRepresentable {
  public var body: _HostedViewPrimitive {
    installAssetResolversOnce()
    let env = EnvironmentValues.current
    let host = env._currentUIHostingView.view ?? ActiveUIHostingContext.currentHostingView
    return _HostedRepresentableBridge(
      adapter: UIViewControllerRepresentableAdapter(representable: self, environment: env),
      hostContainer: host
    ).makePrimitive()
  }
}

// MARK: - UIHostingSizingOptions, _UIHostingView & UIHostingController

public struct UIHostingSizingOptions: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let intrinsicContentSize = UIHostingSizingOptions(rawValue: 1 << 0)
  public static let preferredContentSize = UIHostingSizingOptions(rawValue: 1 << 1)
}

private struct UIHostingScopeView<Content: CrossSwiftUIRuntime.View>: CrossSwiftUIRuntime.View {
  weak var host: UIView?
  let content: Content

  var body: some CrossSwiftUIRuntime.View {
    let _ = { ActiveUIHostingContext.currentHostingView = host }()
    content.environment(\._currentUIHostingView, WeakUIHostingView(view: host))
  }
}

@MainActor
open class _UIHostingView<Content: CrossSwiftUIRuntime.View>: UIView {
  public var sizingOptions: UIHostingSizingOptions = []
  public var safeAreaRegions: SafeAreaRegions = .all
  public var rootView: Content {
    didSet {
      rebuildRenderer()
    }
  }

  #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
    internal private(set) var nativeAPIBackend: NativeAPIViewBackend?
    public private(set) var nativeRenderer: NativeRenderer?
  #endif
  private var isFlushingLayout = false

  #if !os(macOS)
    open override var prefersNativeBacking: Bool { true }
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

  open override var intrinsicContentSize: CGSize {
    let proposal = ProposedViewSize(width: bounds.width > 0 ? bounds.width : nil, height: nil)
    return measureDetached(proposal: proposal)
  }

  open override func sizeThatFits(_ size: CGSize) -> CGSize {
    let proposal = ProposedViewSize(
      width: size.width.isFinite && size.width > 0 ? size.width : nil,
      height: size.height.isFinite && size.height > 0 ? size.height : nil
    )
    return measureDetached(proposal: proposal)
  }

  private func measureDetached(proposal: ProposedViewSize) -> CGSize {
    _DesktopHostingHelpers.measureDetached(
      root: AnyView(rootView),
      isDark: traitCollection.userInterfaceStyle == .dark,
      proposal: proposal
    )
  }

  open override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      attachIfPossible()
    } else {
      teardownRenderer()
    }
  }

  open override func layoutSubviews() {
    super.layoutSubviews()
    guard !isFlushingLayout else { return }
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      if nativeRenderer == nil && window != nil {
        attachIfPossible()
      }
      if let nativeRenderer {
        if bounds.width > 0 && bounds.height > 0 {
          let sz = CrossSwiftUIRuntime.Size(width: Double(bounds.width), height: Double(bounds.height))
          nativeRenderer.resize(to: sz)
          #if os(Windows)
            nativeAPIBackend?.syncSize()
          #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
            nativeAPIBackend?.resize(width: sz.width, height: sz.height)
          #endif
        }
        if nativeRenderer.isRenderingNow { return }
        isFlushingLayout = true
        defer { isFlushingLayout = false }
        nativeRenderer.renderIfNeeded()
      }
    #endif
  }

  open override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
    super.traitCollectionDidChange(previousTraitCollection)
    syncAppearanceAndBackground()
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      nativeRenderer?.setNeedsRender()
    #endif
  }

  private func syncAppearanceAndBackground() {
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      let bgUIColor = backgroundColor ?? window?.backgroundColor ?? .systemBackground
      let bg = bgUIColor.resolved(for: traitCollection)
      _DesktopHostingHelpers.syncAppearance(
        on: nativeAPIBackend,
        isDark: traitCollection.userInterfaceStyle == .dark,
        isOpaque: isOpaque,
        rgba: (Double(bg.r), Double(bg.g), Double(bg.b), Double(bg.a))
      )
    #endif
  }

  private func attachIfPossible() {
    #if CROSS_SWIFTUI_HARMONY
      guard window != nil else { return }
      HarmonyHost.mountRootView(AnyView(UIHostingScopeView(host: self, content: rootView)))
      return
    #else
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      guard nativeRenderer == nil, let win = window, let nativeWin = win.nativeWindow else { return }
    #endif
    let isWindowRootHost = (win.rootViewController?.viewIfLoaded === self)
      || (superview === win && win.subviews.count == 1)
    let initialSize = bounds.width > 0 && bounds.height > 0 ? bounds.size : win.bounds.size
    let w = Double(max(1, initialSize.width))
    let h = Double(max(1, initialSize.height))

    #if os(Windows)
      let targetView: NativeAPI.View
      if isWindowRootHost, let cv = nativeWin.contentView {
        self.ownedNativeView = cv
        targetView = cv
      } else if let subNV = ensureNativeView() {
        if let parentNV = superview?.ownedNativeView ?? nativeWin.contentView {
          if subNV.parent?.nativeHandle != parentNV.nativeHandle {
            parentNV.addSubview(subNV)
          }
        }
        targetView = subNV
      } else {
        return
      }
      NativeAPIViewBackend.prepareApplication()
      let createdBackend = NativeAPIViewBackend(view: targetView, window: nativeWin)
      self.nativeAPIBackend = createdBackend
      syncAppearanceAndBackground()
      ActiveUIHostingContext.currentHostingView = self
      let createdNative = NativeRenderer(
        backend: createdBackend,
        root: AnyView(UIHostingScopeView(host: self, content: rootView))
      )
      self.nativeRenderer = createdNative
      createdBackend.onResize = { [weak createdNative] newSize in
        createdNative?.resize(to: newSize)
      }
      createdNative.resize(to: CrossSwiftUIRuntime.Size(width: w, height: h))
      createdNative.mount()
      createdBackend.syncSize()
      ActiveUIHostingContext.currentHostingView = nil
      return
    #elseif os(Linux) && !CROSS_SWIFTUI_HARMONY
      guard let createdBackend = NativeAPIViewBackend(window: nativeWin) else {
        return
      }
      self.nativeAPIBackend = createdBackend
      syncAppearanceAndBackground()
      ActiveUIHostingContext.currentHostingView = self
      let createdNative = NativeRenderer(
        backend: createdBackend,
        root: AnyView(UIHostingScopeView(host: self, content: rootView))
      )
      self.nativeRenderer = createdNative
      createdBackend.onResize = { [weak self, weak createdNative] newSize in
        guard let self, let createdNative else { return }
        if isWindowRootHost {
          self.frame = CGRect(x: 0, y: 0, width: newSize.width, height: newSize.height)
        }
        createdNative.resize(to: newSize)
      }
      createdNative.resize(to: CrossSwiftUIRuntime.Size(width: w, height: h))
      createdNative.mount()
      ActiveUIHostingContext.currentHostingView = nil
    #endif
    #endif
  }

  private func rebuildRenderer() {
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      if let nativeRenderer {
        ActiveUIHostingContext.currentHostingView = self
        nativeRenderer.setRoot(AnyView(UIHostingScopeView(host: self, content: rootView)))
        ActiveUIHostingContext.currentHostingView = nil
        return
      }
      attachIfPossible()
    #endif
  }

  private func teardownRenderer() {
    #if os(Windows) || (os(Linux) && !CROSS_SWIFTUI_HARMONY)
      nativeRenderer?.unmount()
      nativeRenderer = nil
      nativeAPIBackend = nil
    #endif
    ActiveUIHostingContext.removeAllMounts(for: self)
  }
}

@MainActor
open class UIHostingController<Content: CrossSwiftUIRuntime.View>: UIViewController {
  public var sizingOptions: UIHostingSizingOptions = [] {
    didSet {
      hostingView.sizingOptions = sizingOptions
      syncPreferredContentSizeIfNeeded()
    }
  }

  public var safeAreaRegions: SafeAreaRegions = .all {
    didSet { hostingView.safeAreaRegions = safeAreaRegions }
  }

  public var rootView: Content {
    get { hostingView.rootView }
    set {
      hostingView.rootView = newValue
      syncPreferredContentSizeIfNeeded()
    }
  }

  public let hostingView: _UIHostingView<Content>

  public init(rootView: Content) {
    installAssetResolversOnce()
    self.hostingView = _UIHostingView(rootView: rootView)
    super.init(nibName: nil, bundle: nil)
    self.view = hostingView
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func sizeThatFits(in size: CGSize) -> CGSize {
    hostingView.sizeThatFits(size)
  }

  private func syncPreferredContentSizeIfNeeded() {
    if sizingOptions.contains(.preferredContentSize) {
      preferredContentSize = hostingView.intrinsicContentSize
    }
  }
}

// MARK: - UIHostingConfiguration

@MainActor
private final class _UIHostingCellContentView: UIView, UIContentView {
  var configuration: any UIContentConfiguration {
    didSet { applyConfiguration() }
  }

  private var hostedView: UIView?

  init(configuration: any UIContentConfiguration, makeHosted: () -> UIView) {
    self.configuration = configuration
    super.init(frame: .zero)
    let hv = makeHosted()
    hv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(hv)
    self.hostedView = hv
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    hostedView?.frame = bounds
  }

  private func applyConfiguration() {
    if let updater = configuration as? any _UIHostingConfigurationUpdating {
      updater._apply(to: &hostedView, in: self)
    }
  }
}

@MainActor
private protocol _UIHostingConfigurationUpdating {
  func _apply(to hostedView: inout UIView?, in container: UIView)
}

@MainActor
public struct UIHostingConfiguration<
  Content: CrossSwiftUIRuntime.View,
  Background: CrossSwiftUIRuntime.View
>: UIContentConfiguration, _UIHostingConfigurationUpdating {
  fileprivate let content: Content
  fileprivate let backgroundView: Background
  fileprivate var edgeInsets: CrossSwiftUIRuntime.EdgeInsets = CrossSwiftUIRuntime.EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
  fileprivate var minWidth: CGFloat?
  fileprivate var minHeight: CGFloat?

  public init(@ViewBuilder content: () -> Content) where Background == EmptyView {
    installAssetResolversOnce()
    self.content = content()
    self.backgroundView = EmptyView()
  }

  fileprivate init(
    content: Content,
    backgroundView: Background,
    edgeInsets: CrossSwiftUIRuntime.EdgeInsets,
    minWidth: CGFloat?,
    minHeight: CGFloat?
  ) {
    self.content = content
    self.backgroundView = backgroundView
    self.edgeInsets = edgeInsets
    self.minWidth = minWidth
    self.minHeight = minHeight
  }

  public func margins(_ edges: Edge.Set = .all, _ length: CGFloat) -> Self {
    var copy = self
    let v = Double(length)
    if edges.contains(.top) { copy.edgeInsets.top = v }
    if edges.contains(.leading) { copy.edgeInsets.leading = v }
    if edges.contains(.bottom) { copy.edgeInsets.bottom = v }
    if edges.contains(.trailing) { copy.edgeInsets.trailing = v }
    return copy
  }

  public func margins(_ edges: Edge.Set = .all, _ insets: CrossSwiftUIRuntime.EdgeInsets) -> Self {
    var copy = self
    if edges.contains(.top) { copy.edgeInsets.top = insets.top }
    if edges.contains(.leading) { copy.edgeInsets.leading = insets.leading }
    if edges.contains(.bottom) { copy.edgeInsets.bottom = insets.bottom }
    if edges.contains(.trailing) { copy.edgeInsets.trailing = insets.trailing }
    return copy
  }

  public func margins(_ edges: Edge.Set = .all, _ insets: NSDirectionalEdgeInsets) -> Self {
    margins(edges, CrossSwiftUIRuntime.EdgeInsets(insets))
  }

  public func minSize(width: CGFloat? = nil, height: CGFloat? = nil) -> Self {
    var copy = self
    if let width { copy.minWidth = width }
    if let height { copy.minHeight = height }
    return copy
  }

  public func background<B: CrossSwiftUIRuntime.View>(
    @ViewBuilder _ background: () -> B
  ) -> UIHostingConfiguration<Content, B> {
    UIHostingConfiguration<Content, B>(
      content: content,
      backgroundView: background(),
      edgeInsets: edgeInsets,
      minWidth: minWidth,
      minHeight: minHeight
    )
  }

  private func composedRootView() -> AnyView {
    let padded = content
      .padding(edgeInsets)
      .frame(minWidth: minWidth, minHeight: minHeight, alignment: .leading)
      .background { backgroundView }
    return AnyView(padded)
  }

  public func makeContentView() -> any UIView & UIContentView {
    let root = composedRootView()
    return _UIHostingCellContentView(configuration: self) {
      _UIHostingView(rootView: root)
    }
  }

  public func updated(for state: any UIConfigurationState) -> Self {
    self
  }

  fileprivate func _apply(to hostedView: inout UIView?, in container: UIView) {
    let root = composedRootView()
    if let existing = hostedView as? _UIHostingView<AnyView> {
      existing.rootView = root
    } else {
      hostedView?.removeFromSuperview()
      let created = _UIHostingView(rootView: root)
      created.frame = container.bounds
      created.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      container.addSubview(created)
      hostedView = created
    }
  }
}

// MARK: - @UIApplicationDelegateAdaptor

@MainActor
@propertyWrapper
public struct UIApplicationDelegateAdaptor<
  DelegateType: NSObject & UIApplicationDelegate
>: _ApplicationDelegateProvider {
  public let wrappedValue: DelegateType

  public init(_ delegateType: DelegateType.Type = DelegateType.self) {
    installAssetResolversOnce()
    self.wrappedValue = delegateType.init()
  }

  public init(_ makeDelegate: @autoclosure @escaping () -> DelegateType) {
    installAssetResolversOnce()
    self.wrappedValue = makeDelegate()
  }

  public func _installDelegate() {
    installAssetResolversOnce()
    UIApplication.shared._installRetainedDelegate(wrappedValue)
  }
}
