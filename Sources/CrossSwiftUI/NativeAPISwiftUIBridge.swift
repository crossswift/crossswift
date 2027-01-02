#if NATIVEAPI_WASI_WEB || NATIVEAPI_ANDROID || ((os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android))
  #if NATIVEAPI_WASI_WEB
    import JavaScriptKit
  #endif
  #if CROSS_SWIFTUI_ZERO_FOUNDATION
    import FoundationEssentials
  #elseif CROSS_SWIFTUI_ESSENTIALS
    import FoundationEssentials
  #else
    import Foundation
  #endif
  import CrossSwiftUIRuntime
  import NativeAPI

  #if NATIVEAPI_ANDROID
    private struct AndroidNativeWindowKey: CrossSwiftUIRuntime.EnvironmentKey {
      static let defaultValue: NativeAPI.Window? = nil
    }

    extension CrossSwiftUIRuntime.EnvironmentValues {
      public var nativeWindow: NativeAPI.Window? {
        get { self[AndroidNativeWindowKey.self] }
        set { self[AndroidNativeWindowKey.self] = newValue }
      }
    }
  #endif

  // MARK: - Window Coordinate Convenience

  extension NativeAPI.Window {
    /// Converts a client-space rectangle (top-left origin relative to the window's
    /// content area, in logical points) to screen coordinates using `clientRectToScreen(_:)`.
    public func clientToScreen(_ clientRect: NativeAPI.Rectangle) -> NativeAPI.Rectangle {
      clientRectToScreen(clientRect)
    }
  }

  // MARK: - SwiftUI.Color <-> NativeAPI.Color Bridge

  /// Concrete, non-premultiplied sRGB components, each in the range `0...1`.
  /// Mirrors `NativeAPI.ResolvedRGBA` on Apple platforms.
  public struct ResolvedRGBA: Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    fileprivate init(_ r: Double, _ g: Double, _ b: Double, _ a: Double) {
      func clamp(_ v: Double) -> Double { v.isFinite ? min(1, max(0, v)) : 0 }
      red = clamp(r)
      green = clamp(g)
      blue = clamp(b)
      alpha = clamp(a)
    }

    public var nativeColor: NativeAPI.Color {
      func byte(_ v: Double) -> UInt8 { UInt8((v * 255).rounded()) }
      return NativeAPI.Color(r: byte(red), g: byte(green), b: byte(blue), a: byte(alpha))
    }
  }

  extension CrossSwiftUIRuntime.Color {
    /// Resolves the color for the requested appearance, matching
    /// `NativeAPI/SwiftUI/Color+SwiftUI.swift` on Apple platforms.
    @MainActor
    public func nativeResolvedRGBA(dark: Bool) -> ResolvedRGBA? {
      var environment = CrossSwiftUIRuntime.EnvironmentValues()
      environment.colorScheme = dark ? .dark : .light
      let value = resolve(in: environment)
      return ResolvedRGBA(
        Double(value.red),
        Double(value.green),
        Double(value.blue),
        Double(value.opacity)
      )
    }
  }

  // MARK: - NativeAPI.Image <-> SwiftUI Bridge

  #if CROSS_SWIFTUI_ZERO_FOUNDATION
    internal func toRuntimeData(_ data: FoundationEssentials.Data) -> CrossSwiftUIRuntime.Data {
      CrossSwiftUIRuntime.Data(data)
    }

    internal func toNativeData(_ data: CrossSwiftUIRuntime.Data) -> FoundationEssentials.Data {
      FoundationEssentials.Data(data)
    }
  #else
    internal func toRuntimeData(_ data: Data) -> Data { data }
    internal func toNativeData(_ data: Data) -> Data { data }
  #endif

  extension NativeAPI.Image {
    /// Converts this `NativeAPI.Image` into a `SwiftUI.Image` backed by encoded
    /// PNG bytes stored in `ImageFrameStore` under a content-addressed key.
    ///
    /// Identical image bytes reuse the same `mem://` token, and `ImageFrameStore`
    /// bounds retained keys and bytes via LRU eviction so repeated conversions
    /// do not leak memory.
    public var swiftUIImage: CrossSwiftUIRuntime.Image? {
      guard let pngData = toPNGData(), !pngData.isEmpty else {
        return nil
      }
      let runtimeData = toRuntimeData(pngData)
      let sz = self.size
      let naturalSize: CGSize? =
        (sz.width > 0 && sz.height > 0)
        ? CGSize(width: sz.width, height: sz.height)
        : nil
      return CrossSwiftUIRuntime.Image(
        data: runtimeData,
        key: CrossSwiftUIRuntime.ImageFrameStore.contentKey(for: runtimeData, namespace: "nativeapi"),
        size: naturalSize
      )
    }

    /// Renders a SwiftUI view into a PNG offscreen via `ImageRenderer` and
    /// returns a `NativeAPI.Image` via `Image.fromBytes(_:)`, respecting target
    /// logical `size`, display `scale`, alpha channel (`isOpaque`), and optional
    /// `colorScheme`.
    ///
    /// Returns `nil` if `size` or `scale` is non-positive/non-finite or if
    /// rasterization fails, matching `NativeAPI/SwiftUI/Image+SwiftUI.swift` on
    /// Apple platforms.
    @MainActor
    public static func fromSwiftUIView<Content: CrossSwiftUIRuntime.View>(
      size: CGSize,
      scale: CGFloat = 2.0,
      colorScheme: CrossSwiftUIRuntime.ColorScheme? = nil,
      isOpaque: Bool = false,
      @CrossSwiftUIRuntime.ViewBuilder content: () -> Content
    ) -> NativeAPI.Image? {
      guard
        size.width.isFinite, size.height.isFinite, scale.isFinite,
        size.width > 0, size.height > 0, scale > 0,
        Int(exactly: (size.width * scale).rounded()) != nil,
        Int(exactly: (size.height * scale).rounded()) != nil
      else {
        return nil
      }
      let framed = content().frame(width: Double(size.width), height: Double(size.height))
      let renderer = CrossSwiftUIRuntime.ImageRenderer(content: framed)
      renderer.proposedSize = CrossSwiftUIRuntime.ProposedViewSize(size)
      renderer.scale = scale
      renderer.isOpaque = isOpaque
      renderer.colorScheme = colorScheme
      guard let pngData = renderer.pngData, !pngData.isEmpty else {
        return nil
      }
      return NativeAPI.Image.fromBytes(toNativeData(pngData))
    }

    /// Overload accepting `NativeAPI.Size` and `Double` so callers only need
    /// `import SwiftUI` and `import NativeAPI`.
    @MainActor
    public static func fromSwiftUIView<Content: CrossSwiftUIRuntime.View>(
      size: NativeAPI.Size,
      scale: Double = 2.0,
      colorScheme: CrossSwiftUIRuntime.ColorScheme? = nil,
      isOpaque: Bool = false,
      @CrossSwiftUIRuntime.ViewBuilder content: () -> Content
    ) -> NativeAPI.Image? {
      fromSwiftUIView(
        size: CGSize(width: size.width, height: size.height),
        scale: CGFloat(scale),
        colorScheme: colorScheme,
        isOpaque: isOpaque,
        content: content
      )
    }
  }

  extension CrossSwiftUIRuntime.ImageRenderer {
    /// Renders `content` into a `NativeAPI.Image` via PNG bytes.
    public var nativeImage: NativeAPI.Image? {
      guard let pngData, !pngData.isEmpty else { return nil }
      return NativeAPI.Image.fromBytes(toNativeData(pngData))
    }
  }

  // MARK: - HostWindowAnchor

  /// Tracks the owning `NativeAPI.Window` and global client-space frame for a
  /// mounted SwiftUI view on a NativeAPI-backed host.
  @MainActor
  public final class HostWindowAnchor: CrossSwiftUIRuntime.ObservableObject {
    public private(set) var window: NativeAPI.Window?

    public var isAvailable: Bool {
      window != nil
    }

    fileprivate var globalFrame: CGRect = .zero
    private var windowListenerId: ListenerId?
    private var onChangeHandlers: [CrossSwiftUIRuntime.UUID: (NativeAPI.Window?) -> Void] = [:]

    public init() {}

    deinit {
      if let window, let listenerId = windowListenerId {
        _ = window.removeListener(listenerId)
      }
    }

    @discardableResult
    fileprivate func addChangeHandler(_ handler: @escaping (NativeAPI.Window?) -> Void) -> CrossSwiftUIRuntime.UUID {
      let id = CrossSwiftUIRuntime.UUID()
      onChangeHandlers[id] = handler
      return id
    }

    fileprivate func removeChangeHandler(_ id: CrossSwiftUIRuntime.UUID) {
      onChangeHandlers.removeValue(forKey: id)
    }

    fileprivate func update(window newWindow: NativeAPI.Window?, frame: CGRect) {
      globalFrame = frame
      if window?.id == newWindow?.id {
        if window == nil && newWindow != nil {
          attach(window: newWindow)
        }
        return
      }
      attach(window: newWindow)
    }

    fileprivate func detach() {
      globalFrame = .zero
      attach(window: nil)
    }

    private func attach(window newWindow: NativeAPI.Window?) {
      if let oldWindow = window, let listenerId = windowListenerId {
        _ = oldWindow.removeListener(listenerId)
        windowListenerId = nil
      }
      let previousId = window?.id
      window = newWindow
      if let newWindow {
        windowListenerId = newWindow.addListener { [weak self] event in
          guard case .closed = event else { return }
          Task { @MainActor [weak self] in
            self?.detach()
          }
        }
      }
      if previousId != newWindow?.id {
        objectWillChange.send()
        let handlers = Array(onChangeHandlers.values)
        for handler in handlers {
          handler(newWindow)
        }
      }
    }

    public func clientRect(for localRect: NativeAPI.Rectangle? = nil) -> NativeAPI.Rectangle? {
      guard window != nil else { return nil }
      if let localRect {
        return NativeAPI.Rectangle(
          x: Double(globalFrame.minX) + localRect.x,
          y: Double(globalFrame.minY) + localRect.y,
          width: localRect.width,
          height: localRect.height
        )
      }
      return NativeAPI.Rectangle(
        x: Double(globalFrame.minX),
        y: Double(globalFrame.minY),
        width: Double(globalFrame.width),
        height: Double(globalFrame.height)
      )
    }

    public func screenRect(for localRect: NativeAPI.Rectangle? = nil) -> NativeAPI.Rectangle? {
      guard let window, let client = clientRect(for: localRect) else {
        return nil
      }
      return window.clientToScreen(client)
    }

    public func screenRect(for localRect: CGRect) -> NativeAPI.Rectangle? {
      screenRect(
        for: NativeAPI.Rectangle(
          x: Double(localRect.origin.x),
          y: Double(localRect.origin.y),
          width: Double(localRect.size.width),
          height: Double(localRect.size.height)
        )
      )
    }

    public func screenPoint(for localPoint: NativeAPI.Point) -> NativeAPI.Point? {
      guard let rect = screenRect(
        for: NativeAPI.Rectangle(x: localPoint.x, y: localPoint.y, width: 0, height: 0)
      ) else {
        return nil
      }
      return NativeAPI.Point(x: rect.x, y: rect.y)
    }

    public func screenPoint(for localPoint: CGPoint) -> NativeAPI.Point? {
      screenPoint(for: NativeAPI.Point(x: Double(localPoint.x), y: Double(localPoint.y)))
    }
  }

  private struct _NativeWindowAnchorModifier: CrossSwiftUIRuntime.ViewModifier {
    let anchor: HostWindowAnchor
    @CrossSwiftUIRuntime.Environment(\.nativeWindow) private var envWindow

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content.background(
        CrossSwiftUIRuntime.GeometryReader { proxy in
          let frame = proxy.frame(in: .global)
          CrossSwiftUIRuntime.Color.clear
            .onAppear { anchor.update(window: envWindow, frame: frame) }
            .onChange(of: frame) { newFrame in
              anchor.update(window: envWindow, frame: newFrame)
            }
            .onChange(of: envWindow?.id) { _ in
              anchor.update(window: envWindow, frame: frame)
            }
            .onDisappear { anchor.detach() }
        }
      )
    }
  }

  private struct _OnNativeWindowChangeModifier: CrossSwiftUIRuntime.ViewModifier {
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.State private var handlerId: CrossSwiftUIRuntime.UUID?
    let onChange: (NativeAPI.Window?) -> Void

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content
        .modifier(_NativeWindowAnchorModifier(anchor: anchor))
        .onAppear {
          if handlerId == nil {
            handlerId = anchor.addChangeHandler(onChange)
          }
          onChange(anchor.window)
        }
        .onDisappear {
          if let id = handlerId {
            anchor.removeChangeHandler(id)
            handlerId = nil
          }
          onChange(nil)
        }
    }
  }

  private struct _ResolveNativeWindowModifier: CrossSwiftUIRuntime.ViewModifier {
    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content
        .modifier(_NativeWindowAnchorModifier(anchor: anchor))
        .environment(\.nativeWindow, anchor.window)
    }
  }

  extension CrossSwiftUIRuntime.View {
    public func nativeWindow(_ window: NativeAPI.Window?) -> some CrossSwiftUIRuntime.View {
      environment(\.nativeWindow, window)
    }

    public func nativeWindowAnchor(_ anchor: HostWindowAnchor) -> some CrossSwiftUIRuntime.View {
      modifier(_NativeWindowAnchorModifier(anchor: anchor))
    }

    public func onNativeWindowChange(
      _ onChange: @escaping (NativeAPI.Window?) -> Void
    ) -> some CrossSwiftUIRuntime.View {
      modifier(_OnNativeWindowChangeModifier(onChange: onChange))
    }

    public func resolveNativeWindow() -> some CrossSwiftUIRuntime.View {
      modifier(_ResolveNativeWindowModifier())
    }
  }

  // MARK: - NativeOverlay

  public typealias NativeOverlayConfiguration = NativeAPI.NativeOverlayConfiguration

  @MainActor
  public final class NativeOverlay {
    private final class ContentModel: CrossSwiftUIRuntime.ObservableObject {
      @CrossSwiftUIRuntime.Published var content: CrossSwiftUIRuntime.AnyView
      init(_ content: CrossSwiftUIRuntime.AnyView) { self.content = content }
    }

    private struct ContentView: CrossSwiftUIRuntime.View {
      @CrossSwiftUIRuntime.ObservedObject var model: ContentModel
      var body: some CrossSwiftUIRuntime.View { model.content }
    }

    public private(set) var window: NativeAPI.Window?
    public private(set) var isPresented: Bool = false
    public private(set) var configuration: NativeOverlayConfiguration
    public private(set) weak var parentOverlay: NativeOverlay?
    public private(set) var childOverlays: [NativeOverlay] = []

    fileprivate var parentWindow: NativeAPI.Window?
    private var contentModel: ContentModel?
    #if NATIVEAPI_WASI_WEB
      private var webWindow: WebSceneCoordinator.MountedWindow?
    #elseif !NATIVEAPI_ANDROID
      private var nativeRenderer: NativeRenderer?
      private var nativeAPIBackend: NativeAPIViewBackend?
    #endif
    private var parentWindowListenerId: ListenerId?
    private var overlayWindowListenerId: ListenerId?
    private var onClose: (() -> Void)?

    private init(configuration: NativeOverlayConfiguration, onClose: (() -> Void)?) {
      self.configuration = configuration
      self.onClose = onClose
    }

    deinit {
      if let window {
        let parent = parentWindow
        let parentID = parentWindowListenerId
        let windowID = overlayWindowListenerId
        let children = childOverlays
        #if NATIVEAPI_WASI_WEB
          let mounted = webWindow
        #endif
        Task { @MainActor in
          #if NATIVEAPI_WASI_WEB
            mounted?.disconnect()
          #endif
          for child in children.reversed() { child.close() }
          if let parentID { _ = parent?.removeListener(parentID) }
          if let windowID { _ = window.removeListener(windowID) }
          _ = window.setParentWindow(nil)
          _ = window.close()
          window.dispose()
        }
      }
    }

    public static func present<Content: CrossSwiftUIRuntime.View>(
      parent: NativeAPI.Window,
      configuration: NativeOverlayConfiguration,
      onClose: (() -> Void)? = nil,
      @CrossSwiftUIRuntime.ViewBuilder content: () -> Content
    ) -> NativeOverlay? {
      #if NATIVEAPI_ANDROID
        _ = (parent, configuration, onClose, content)
        return nil
      #else
      #if NATIVEAPI_WASI_WEB
        // The browser's window host paints an opaque frame and cannot forward
        // pointer events or dismiss on focus loss. Let callers use a popover
        // for these cases instead of covering the parent with an opaque shield.
        guard configuration.backgroundColor.a == 255,
          !configuration.ignoresMouseEvents, !configuration.lightDismiss
        else { return nil }
      #else
        NativeAPIViewBackend.prepareApplication()
      #endif
      guard let overlayWindow = NativeAPI.Window.create() else { return nil }
      overlayWindow.setResizable(false)
      overlayWindow.setMinimizable(false)
      overlayWindow.setMaximizable(false)
      _ = configuration.configurePopupWindow(overlayWindow, parent: parent)

      let overlay = NativeOverlay(configuration: configuration, onClose: onClose)

      #if NATIVEAPI_WASI_WEB
        guard let document = JSObject.global.document.object,
          let host = JSObject.global.__crossSwiftUIWindowHost.object,
          let container = host.content!(Double(overlayWindow.id)).object
        else {
          _ = overlayWindow.setParentWindow(nil)
          _ = overlayWindow.close()
          overlayWindow.dispose()
          return nil
        }
        let backend = WebBackend(document: document, host: container, windowID: overlayWindow.id)
        backend.environment.nativeWindow = overlayWindow
      #else
        guard let backend = NativeAPIViewBackend(window: overlayWindow) else {
          _ = overlayWindow.setParentWindow(nil)
          _ = overlayWindow.close()
          overlayWindow.dispose()
          return nil
        }
      #endif
      overlay.window = overlayWindow
      overlay.parentWindow = parent
      let model = ContentModel(
        CrossSwiftUIRuntime.AnyView(content().nativeWindow(overlayWindow))
      )
      overlay.contentModel = model
      #if NATIVEAPI_WASI_WEB
        let item = WebSceneCoordinator.MountedWindow(
          sceneID: nil, backend: backend, root: CrossSwiftUIRuntime.AnyView(ContentView(model: model))
        )
        overlay.webWindow = item
        backend.connect(item.renderer)
        item.renderer.mount()
      #else
        let renderer = NativeRenderer(
          backend: backend,
          root: CrossSwiftUIRuntime.AnyView(ContentView(model: model))
        )
        overlay.nativeAPIBackend = backend
        overlay.nativeRenderer = renderer

        let initialSize = CrossSwiftUIRuntime.Size(
          width: max(1, configuration.frame.width),
          height: max(1, configuration.frame.height)
        )
        backend.onResize = { [weak renderer] size in
          guard size.width > 0, size.height > 0 else { return }
          renderer?.resize(to: size)
        }
        renderer.resize(to: initialSize)
        renderer.mount()
      #endif

      configuration.applyContentViewSettings(to: overlayWindow)

      overlay.parentWindowListenerId = parent.addListener { [weak overlay] event in
        guard case .closed = event else { return }
        Task { @MainActor [weak overlay] in
          overlay?.close(alreadyClosing: false)
        }
      }
      overlay.overlayWindowListenerId = overlayWindow.addListener { [weak overlay] event in
        switch event {
        case .closed:
          Task { @MainActor [weak overlay] in
            overlay?.close(alreadyClosing: true)
          }
        case .dismissRequested:
          Task { @MainActor [weak overlay] in
            overlay?.close(alreadyClosing: false)
          }
        default:
          break
        }
      }

      overlay.isPresented = true
      if configuration.isFocusable {
        overlayWindow.show()
      } else {
        overlayWindow.showInactive()
      }
      return overlay
      #endif
    }

    @discardableResult
    public func presentChild<Content: CrossSwiftUIRuntime.View>(
      configuration: NativeOverlayConfiguration,
      onClose: (() -> Void)? = nil,
      @CrossSwiftUIRuntime.ViewBuilder content: () -> Content
    ) -> NativeOverlay? {
      guard isPresented, let selfWindow = window else { return nil }
      guard let child = NativeOverlay.present(
        parent: selfWindow,
        configuration: configuration,
        onClose: onClose,
        content: content
      ) else {
        return nil
      }
      child.parentOverlay = self
      childOverlays.append(child)
      return child
    }

    public func updateContent<Content: CrossSwiftUIRuntime.View>(
      @CrossSwiftUIRuntime.ViewBuilder _ content: () -> Content
    ) {
      guard isPresented, let overlayWindow = window, let contentModel else { return }
      contentModel.content = CrossSwiftUIRuntime.AnyView(content().nativeWindow(overlayWindow))
    }

    public func update(configuration: NativeOverlayConfiguration) {
      guard isPresented, let overlayWindow = window else { return }
      self.configuration = configuration
      configuration.apply(to: overlayWindow)
      #if NATIVEAPI_WASI_WEB
        let renderer = webWindow?.renderer
        renderer?.resize(
          to: CrossSwiftUIRuntime.Size(
            width: max(1, configuration.frame.width),
            height: max(1, configuration.frame.height)
          )
        )
      #elseif !NATIVEAPI_ANDROID
        let renderer = nativeRenderer
        renderer?.resize(
          to: CrossSwiftUIRuntime.Size(
            width: max(1, configuration.frame.width),
            height: max(1, configuration.frame.height)
          )
        )
      #endif
      configuration.applyContentViewSettings(to: overlayWindow)
    }

    public func close() {
      close(alreadyClosing: false)
    }

    private func close(alreadyClosing: Bool) {
      guard isPresented else { return }
      isPresented = false

      let children = childOverlays
      childOverlays.removeAll()
      for child in children.reversed() {
        child.parentOverlay = nil
        child.close()
      }

      if let parentOverlay {
        parentOverlay.childOverlays.removeAll { $0 === self }
        self.parentOverlay = nil
      }

      if let listenerId = parentWindowListenerId {
        _ = parentWindow?.removeListener(listenerId)
        parentWindowListenerId = nil
      }
      if let listenerId = overlayWindowListenerId {
        _ = window?.removeListener(listenerId)
        overlayWindowListenerId = nil
      }
      parentWindow = nil

      #if NATIVEAPI_WASI_WEB
        webWindow?.disconnect()
        webWindow = nil
      #elseif !NATIVEAPI_ANDROID
        nativeRenderer?.unmount()
        nativeRenderer = nil
        nativeAPIBackend = nil
      #endif
      contentModel = nil

      if let overlayWindow = window {
        window = nil
        _ = overlayWindow.setParentWindow(nil)
        if !alreadyClosing {
          _ = overlayWindow.close()
        }
        overlayWindow.dispose()
      }

      let callback = onClose
      onClose = nil
      callback?()
    }

  }

  @MainActor
  private final class _NativeOverlayHolder: CrossSwiftUIRuntime.ObservableObject {
    var overlay: NativeOverlay?

    func sync<Content: CrossSwiftUIRuntime.View>(
      isPresented: Bool,
      parent: NativeAPI.Window?,
      configuration: NativeOverlayConfiguration,
      onDismiss: @escaping () -> Void,
      content: () -> Content
    ) {
      guard isPresented, let parent else {
        teardown()
        return
      }
      if let existing = overlay, existing.isPresented {
        guard existing.parentWindow?.id == parent.id else {
          teardown()
          return
        }
        existing.update(configuration: configuration)
        existing.updateContent(content)
      } else {
        overlay = NativeOverlay.present(
          parent: parent,
          configuration: configuration,
          onClose: onDismiss,
          content: content
        )
      }
    }

    func teardown() {
      overlay?.close()
      overlay = nil
    }
  }

  private struct _NativeOverlayModifier<OverlayContent: CrossSwiftUIRuntime.View>:
    CrossSwiftUIRuntime.ViewModifier
  {
    @CrossSwiftUIRuntime.Binding var isPresented: Bool
    let configuration: NativeOverlayConfiguration
    let onClose: (() -> Void)?
    let overlayContent: () -> OverlayContent

    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var holder = _NativeOverlayHolder()
    @CrossSwiftUIRuntime.State private var handlerId: CrossSwiftUIRuntime.UUID?

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content
        .nativeWindowAnchor(anchor)
        .onAppear {
          if handlerId == nil {
            handlerId = anchor.addChangeHandler { _ in syncOverlay() }
          }
          syncOverlay()
        }
        .onChange(of: isPresented) { _ in syncOverlay() }
        .onChange(of: configuration) { _ in syncOverlay() }
        .onDisappear {
          if let id = handlerId {
            anchor.removeChangeHandler(id)
            handlerId = nil
          }
          holder.teardown()
        }
    }

    private func syncOverlay() {
      holder.sync(
        isPresented: isPresented,
        parent: anchor.window,
        configuration: configuration,
        onDismiss: { [binding = $isPresented, onClose] in
          if binding.wrappedValue { binding.wrappedValue = false }
          onClose?()
        },
        content: overlayContent
      )
    }
  }

  extension CrossSwiftUIRuntime.View {
    public func nativeOverlay<OverlayContent: CrossSwiftUIRuntime.View>(
      isPresented: CrossSwiftUIRuntime.Binding<Bool>,
      configuration: NativeOverlayConfiguration,
      onClose: (() -> Void)? = nil,
      @CrossSwiftUIRuntime.ViewBuilder content: @escaping () -> OverlayContent
    ) -> some CrossSwiftUIRuntime.View {
      modifier(
        _NativeOverlayModifier(
          isPresented: isPresented,
          configuration: configuration,
          onClose: onClose,
          overlayContent: content
        )
      )
    }
  }

  // MARK: - WindowShortcutRecorder

  public typealias ShortcutKeyDisposition = NativeAPI.ShortcutKeyDisposition
  public typealias RecordedShortcutAction = NativeAPI.RecordedShortcutAction

  @MainActor
  public final class WindowShortcutRecorder: CrossSwiftUIRuntime.ObservableObject {
    @CrossSwiftUIRuntime.Published public private(set) var isRecording: Bool = false

    private let session = NativeAPI.WindowShortcutSession()

    fileprivate var observedWindow: NativeAPI.Window? {
      session.observedWindow
    }

    public init() {}

    @discardableResult
    public func start(
      in window: NativeAPI.Window,
      stopOnBlur: Bool = true,
      onModifiersChange: ((ModifierKey) -> Void)? = nil,
      onStop: (() -> Void)? = nil,
      handler: @escaping (RecordedShortcutAction) -> ShortcutKeyDisposition
    ) -> Bool {
      stop()

      let started = session.start(
        in: window,
        stopOnBlur: stopOnBlur,
        onModifiersChange: onModifiersChange,
        onStop: { [weak self] in
          if let self, self.isRecording {
            self.isRecording = false
          }
          onStop?()
        },
        handler: handler
      )
      guard started else {
        return false
      }
      isRecording = true
      return true
    }

    @discardableResult
    public func startCancel(
      in window: NativeAPI.Window,
      stopOnBlur: Bool = false,
      onStop: (() -> Void)? = nil,
      onCancel: @escaping () -> Bool
    ) -> Bool {
      start(in: window, stopOnBlur: stopOnBlur, onStop: onStop) { action in
        guard NativeAPI.WindowShortcutSession.shouldHandleCancel(action, in: window) else {
          return .passThrough
        }
        return onCancel() ? .consume : .passThrough
      }
    }

    public func stop() {
      session.stop()
      if isRecording {
        isRecording = false
      }
    }

    public static func interpretKeyEvent(
      keyCode: Int32,
      keyDown: Bool,
      modifiers: ModifierKey,
      characters: String?
    ) -> RecordedShortcutAction {
      NativeAPI.WindowShortcutSession.interpretKeyEvent(
        keyCode: keyCode,
        keyDown: keyDown,
        modifiers: modifiers,
        characters: characters
      )
    }
  }

  private struct _NativeShortcutRecorderModifier: CrossSwiftUIRuntime.ViewModifier {
    @CrossSwiftUIRuntime.Binding var isRecording: Bool
    let stopOnBlur: Bool
    let handler: (RecordedShortcutAction) -> ShortcutKeyDisposition

    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var recorder = WindowShortcutRecorder()
    @CrossSwiftUIRuntime.State private var handlerId: CrossSwiftUIRuntime.UUID?

    func body(content: Content) -> some CrossSwiftUIRuntime.View {
      content
        .nativeWindowAnchor(anchor)
        .onAppear {
          if handlerId == nil {
            handlerId = anchor.addChangeHandler { _ in syncRecording() }
          }
          syncRecording()
        }
        .onChange(of: isRecording) { _ in syncRecording() }
        .onDisappear {
          if let id = handlerId {
            anchor.removeChangeHandler(id)
            handlerId = nil
          }
          recorder.stop()
        }
    }

    private func syncRecording() {
      guard isRecording, let window = anchor.window else {
        recorder.stop()
        return
      }
      if recorder.isRecording && recorder.observedWindow?.id != window.id {
        recorder.stop()
        return
      }
      if !recorder.isRecording {
        let started = recorder.start(
          in: window,
          stopOnBlur: stopOnBlur,
          onStop: { [binding = $isRecording] in
            if binding.wrappedValue { binding.wrappedValue = false }
          },
          handler: handler
        )
        if !started {
          isRecording = false
        }
      }
    }
  }

  extension CrossSwiftUIRuntime.View {
    public func nativeShortcutRecorder(
      isRecording: CrossSwiftUIRuntime.Binding<Bool>,
      stopOnBlur: Bool = true,
      handler: @escaping (RecordedShortcutAction) -> ShortcutKeyDisposition
    ) -> some CrossSwiftUIRuntime.View {
      modifier(
        _NativeShortcutRecorderModifier(
          isRecording: isRecording,
          stopOnBlur: stopOnBlur,
          handler: handler
        )
      )
    }
  }
#elseif CROSS_SWIFTUI_HARMONY && canImport(NativeAPI)
  import CrossSwiftUIRuntime
  import NativeAPI

  // MARK: - HarmonyOS NativeAPI.Image <-> SwiftUI Bridge

  extension NativeAPI.Image {
    public var swiftUIImage: CrossSwiftUIRuntime.Image? {
      guard let pngData = toPNGData(), !pngData.isEmpty else {
        return nil
      }
      let sz = self.size
      let naturalSize: CGSize? =
        (sz.width > 0 && sz.height > 0)
        ? CGSize(width: sz.width, height: sz.height)
        : nil
      return CrossSwiftUIRuntime.Image(
        data: pngData,
        key: CrossSwiftUIRuntime.ImageFrameStore.contentKey(for: pngData, namespace: "nativeapi"),
        size: naturalSize
      )
    }

    @MainActor
    public static func fromSwiftUIView<Content: CrossSwiftUIRuntime.View>(
      size: CGSize,
      scale: CGFloat = 2.0,
      colorScheme: CrossSwiftUIRuntime.ColorScheme? = nil,
      isOpaque: Bool = false,
      @CrossSwiftUIRuntime.ViewBuilder content: () -> Content
    ) -> NativeAPI.Image? {
      guard
        size.width.isFinite, size.height.isFinite, scale.isFinite,
        size.width > 0, size.height > 0, scale > 0,
        Int(exactly: (size.width * scale).rounded()) != nil,
        Int(exactly: (size.height * scale).rounded()) != nil
      else {
        return nil
      }
      let framed = content().frame(width: Double(size.width), height: Double(size.height))
      let renderer = CrossSwiftUIRuntime.ImageRenderer(content: framed)
      renderer.proposedSize = CrossSwiftUIRuntime.ProposedViewSize(size)
      renderer.scale = scale
      renderer.isOpaque = isOpaque
      renderer.colorScheme = colorScheme
      guard let pngData = renderer.pngData, !pngData.isEmpty else {
        return nil
      }
      return NativeAPI.Image.fromBytes(toNativeData(pngData))
    }

    @MainActor
    public static func fromSwiftUIView<Content: CrossSwiftUIRuntime.View>(
      size: NativeAPI.Size,
      scale: Double = 2.0,
      colorScheme: CrossSwiftUIRuntime.ColorScheme? = nil,
      isOpaque: Bool = false,
      @CrossSwiftUIRuntime.ViewBuilder content: () -> Content
    ) -> NativeAPI.Image? {
      fromSwiftUIView(
        size: CGSize(width: size.width, height: size.height),
        scale: CGFloat(scale),
        colorScheme: colorScheme,
        isOpaque: isOpaque,
        content: content
      )
    }
  }

  extension CrossSwiftUIRuntime.ImageRenderer {
    public var nativeImage: NativeAPI.Image? {
      guard let pngData, !pngData.isEmpty else { return nil }
      return NativeAPI.Image.fromBytes(pngData)
    }
  }
#endif
