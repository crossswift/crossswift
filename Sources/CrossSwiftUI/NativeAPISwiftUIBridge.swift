#if NATIVEAPI_WASI_WEB || NATIVEAPI_ANDROID || ((os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY && !os(Android))
  #if NATIVEAPI_WASI_WEB
    import JavaScriptKit
  #endif
  #if CROSS_SWIFTUI_ZERO_FOUNDATION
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
    /// content area, in logical points) to screen coordinates using `clientToScreen(_:)`.
    public func clientToScreen(_ clientRect: NativeAPI.Rectangle) -> NativeAPI.Rectangle {
      let origin = clientToScreen(NativeAPI.Point(x: clientRect.x, y: clientRect.y))
      return NativeAPI.Rectangle(
        x: origin.x,
        y: origin.y,
        width: clientRect.width,
        height: clientRect.height
      )
    }
  }

  // MARK: - NativeAPI.Image <-> SwiftUI Bridge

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
      return NativeAPI.Image.fromBytes(pngData)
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
      return NativeAPI.Image.fromBytes(pngData)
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
    private var onChangeHandlers: [UUID: (NativeAPI.Window?) -> Void] = [:]

    public init() {}

    deinit {
      if let window, let listenerId = windowListenerId {
        _ = window.removeListener(listenerId)
      }
    }

    @discardableResult
    fileprivate func addChangeHandler(_ handler: @escaping (NativeAPI.Window?) -> Void) -> UUID {
      let id = UUID()
      onChangeHandlers[id] = handler
      return id
    }

    fileprivate func removeChangeHandler(_ id: UUID) {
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
    @CrossSwiftUIRuntime.State private var handlerId: UUID?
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

  public struct NativeOverlayConfiguration: Equatable {
    public var frame: NativeAPI.Rectangle
    public var level: WindowLevel
    public var ignoresMouseEvents: Bool
    public var forwardsMouseMoveWhenIgnoring: Bool
    public var isFocusable: Bool
    public var hasShadow: Bool
    public var enablesInactiveHover: Bool
    public var lightDismiss: Bool
    public var backgroundColor: NativeAPI.Color

    public init(
      frame: NativeAPI.Rectangle,
      level: WindowLevel = .floating,
      ignoresMouseEvents: Bool = false,
      forwardsMouseMoveWhenIgnoring: Bool = false,
      isFocusable: Bool = false,
      hasShadow: Bool = true,
      enablesInactiveHover: Bool = true,
      lightDismiss: Bool = false,
      backgroundColor: NativeAPI.Color = NativeAPI.Color.fromRgba(0, green: 0, blue: 0, alpha: 0)
    ) {
      self.frame = frame
      self.level = level
      self.ignoresMouseEvents = ignoresMouseEvents
      self.forwardsMouseMoveWhenIgnoring = forwardsMouseMoveWhenIgnoring
      self.isFocusable = isFocusable
      self.hasShadow = hasShadow
      self.enablesInactiveHover = enablesInactiveHover
      self.lightDismiss = lightDismiss
      self.backgroundColor = backgroundColor
    }

    public static func == (lhs: NativeOverlayConfiguration, rhs: NativeOverlayConfiguration) -> Bool {
      lhs.frame.x == rhs.frame.x
        && lhs.frame.y == rhs.frame.y
        && lhs.frame.width == rhs.frame.width
        && lhs.frame.height == rhs.frame.height
        && lhs.level == rhs.level
        && lhs.ignoresMouseEvents == rhs.ignoresMouseEvents
        && lhs.forwardsMouseMoveWhenIgnoring == rhs.forwardsMouseMoveWhenIgnoring
        && lhs.isFocusable == rhs.isFocusable
        && lhs.hasShadow == rhs.hasShadow
        && lhs.enablesInactiveHover == rhs.enablesInactiveHover
        && lhs.lightDismiss == rhs.lightDismiss
        && lhs.backgroundColor.r == rhs.backgroundColor.r
        && lhs.backgroundColor.g == rhs.backgroundColor.g
        && lhs.backgroundColor.b == rhs.backgroundColor.b
        && lhs.backgroundColor.a == rhs.backgroundColor.a
    }
  }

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
      _ = overlayWindow.setFrameless(true)
      overlayWindow.setResizable(false)
      overlayWindow.setMinimizable(false)
      overlayWindow.setMaximizable(false)
      overlayWindow.setNonActivating(!configuration.isFocusable)
      _ = overlayWindow.setParentWindow(parent)

      let overlay = NativeOverlay(configuration: configuration, onClose: onClose)
      overlay.window = overlayWindow
      overlay.parentWindow = parent
      overlay.applyConfiguration(configuration, to: overlayWindow)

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

      if let contentView = overlayWindow.contentView {
        contentView.setInactiveHoverEnabled(configuration.enablesInactiveHover)
        contentView.dispose()
      }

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
      applyConfiguration(configuration, to: overlayWindow)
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
      if let contentView = overlayWindow.contentView {
        contentView.setInactiveHoverEnabled(configuration.enablesInactiveHover)
        contentView.dispose()
      }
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

    private func applyConfiguration(
      _ config: NativeOverlayConfiguration,
      to overlayWindow: NativeAPI.Window
    ) {
      overlayWindow.setFocusable(config.isFocusable)
      overlayWindow.setNonActivating(!config.isFocusable)
      _ = overlayWindow.setLevel(config.level)
      overlayWindow.setHasShadow(config.hasShadow)
      overlayWindow.setBackgroundColor(config.backgroundColor)
      overlayWindow.setBounds(config.frame)
      _ = overlayWindow.setIgnoreMouseEvents(
        config.ignoresMouseEvents,
        forward: config.forwardsMouseMoveWhenIgnoring
      )
      _ = overlayWindow.setLightDismiss(config.lightDismiss)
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
    @CrossSwiftUIRuntime.State private var handlerId: UUID?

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

  public enum ShortcutKeyDisposition: Equatable, Sendable {
    case consume
    case passThrough
  }

  public enum RecordedShortcutAction: Equatable {
    case cancel
    case clear
    case recorded(KeyboardAccelerator)
    case other(keyCode: Int32, keyDown: Bool, modifiers: ModifierKey, characters: String?)

    public static func == (lhs: RecordedShortcutAction, rhs: RecordedShortcutAction) -> Bool {
      switch (lhs, rhs) {
      case (.cancel, .cancel), (.clear, .clear):
        return true
      case let (.recorded(a), .recorded(b)):
        return a.modifiers == b.modifiers && a.key == b.key
      case let (.other(k1, d1, m1, c1), .other(k2, d2, m2, c2)):
        return k1 == k2 && d1 == d2 && m1 == m2 && c1 == c2
      default:
        return false
      }
    }
  }

  @MainActor
  public final class WindowShortcutRecorder: CrossSwiftUIRuntime.ObservableObject {
    @CrossSwiftUIRuntime.Published public private(set) var isRecording: Bool = false

    private var observedView: NativeAPI.View?
    private var viewListenerId: ListenerId?
    fileprivate var observedWindow: NativeAPI.Window?
    private var windowListenerId: ListenerId?
    private var onStop: (() -> Void)?

    public init() {}

    deinit {
      if let view = observedView, let viewID = viewListenerId {
        let window = observedWindow
        let windowID = windowListenerId
        Task { @MainActor in
          _ = view.removeListener(viewID)
          if let windowID { _ = window?.removeListener(windowID) }
          view.dispose()
        }
      }
    }

    @discardableResult
    public func start(
      in window: NativeAPI.Window,
      stopOnBlur: Bool = true,
      onStop: (() -> Void)? = nil,
      handler: @escaping (RecordedShortcutAction) -> ShortcutKeyDisposition
    ) -> Bool {
      stop()

      guard let contentView = window.contentView else {
        return false
      }

      self.observedView = contentView
      self.observedWindow = window
      self.viewListenerId = contentView.addListener { [weak self] event in
        guard let self, self.isRecording else { return }
        guard case let .key(_, keyCode, keyDown, rawModifiers, characters, request) = event else {
          return
        }
        let modifiers = ModifierKey(rawValue: UInt32(bitPattern: Int32(rawModifiers)))
        let action = Self.interpretKeyEvent(
          keyCode: Int32(keyCode),
          keyDown: keyDown,
          modifiers: modifiers,
          characters: characters
        )
        let disposition = handler(action)
        if disposition == .consume {
          _ = request?.cancel()
        }
      }

      self.windowListenerId = window.addListener { [weak self] event in
        guard let self else { return }
        switch event {
        case .blurred where stopOnBlur, .closed:
          Task { @MainActor [weak self] in
            self?.stop()
          }
        default:
          break
        }
      }

      guard viewListenerId != 0, windowListenerId != 0 else {
        stop()
        return false
      }
      self.onStop = onStop
      isRecording = true
      return true
    }

    public func stop() {
      let wasRecording = isRecording
      isRecording = false

      if let listenerId = viewListenerId {
        _ = observedView?.removeListener(listenerId)
        viewListenerId = nil
      }
      if let view = observedView {
        observedView = nil
        view.dispose()
      }

      if let listenerId = windowListenerId {
        _ = observedWindow?.removeListener(listenerId)
        windowListenerId = nil
      }
      observedWindow = nil

      if wasRecording {
        let callback = onStop
        onStop = nil
        callback?()
      } else {
        onStop = nil
      }
    }

    public static func interpretKeyEvent(
      keyCode: Int32,
      keyDown: Bool,
      modifiers: ModifierKey,
      characters: String?
    ) -> RecordedShortcutAction {
      let significantModifiers = modifiers.intersection([.shift, .ctrl, .alt, .meta, .fn])

      guard keyDown else {
        return .other(
          keyCode: keyCode,
          keyDown: false,
          modifiers: significantModifiers,
          characters: characters
        )
      }

      if let keyName = Self.normalizedCharacterKey(characters) {
        if keyName == "escape" && significantModifiers.isEmpty {
          return .cancel
        }
        if (keyName == "backspace" || keyName == "delete") && significantModifiers.isEmpty {
          return .clear
        }
        return .recorded(KeyboardAccelerator(modifiers: significantModifiers, key: keyName))
      }

      return .other(
        keyCode: keyCode,
        keyDown: true,
        modifiers: significantModifiers,
        characters: characters
      )
    }

    private static func normalizedCharacterKey(_ characters: String?) -> String? {
      guard let characters, !characters.isEmpty else { return nil }
      if characters == "\u{1B}" { return "escape" }
      if characters == "\u{7F}" || characters == "\u{08}" { return "backspace" }
      if characters == "\u{F728}" { return "delete" }
      if characters == " " { return "space" }
      if characters == "\t" { return "tab" }
      if characters == "\r" || characters == "\n" { return "return" }
      let trimmed = characters.lowercased()
      guard trimmed.unicodeScalars.allSatisfy({ $0.value >= 0x21 && $0.value <= 0x7E }) else {
        return nil
      }
      return trimmed
    }
  }

  private struct _NativeShortcutRecorderModifier: CrossSwiftUIRuntime.ViewModifier {
    @CrossSwiftUIRuntime.Binding var isRecording: Bool
    let stopOnBlur: Bool
    let handler: (RecordedShortcutAction) -> ShortcutKeyDisposition

    @CrossSwiftUIRuntime.StateObject private var anchor = HostWindowAnchor()
    @CrossSwiftUIRuntime.StateObject private var recorder = WindowShortcutRecorder()
    @CrossSwiftUIRuntime.State private var handlerId: UUID?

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
      return NativeAPI.Image.fromBytes(pngData)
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
