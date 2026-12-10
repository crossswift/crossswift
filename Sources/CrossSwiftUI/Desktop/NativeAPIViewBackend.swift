#if !os(macOS)
  #if os(Windows)
    import WinSDK
  #endif
  import CrossSwiftUIRuntime
  import Foundation
  import NativeAPI

  /// Pure-Swift Layer-2 desktop backend implementing ``NativeNodeBackend`` solely
  /// over `NativeAPI` with zero C++ host glue.
  ///
  /// - Layout authority lives exclusively in Layer 3 (`LayoutEngine` via ``NativeRenderer``).
  /// - Leaf measurements flow through ``NativeAPILeafMeasurer`` backed by
  ///   `NativeAPI.View.measureText(_:options:)` and real native `intrinsicSize`.
  /// - Geometry placement commits in a single batch call via `NativeAPI.View.setFrames`.
  /// - Root-content-relative raw pointer events forward to ``onRawPointer`` for
  ///   Layer 3 ``PointerGestureArbiter`` arbitration.
  /// - Anchored popovers/menus/context menus present as Layer-1 owned light-dismiss
  ///   `NativeAPI.Window` popups positioned via ``AnchoredPopupBridge``.
  /// - Note on OS visual effects: plain Win32/GTK child views do not expose arbitrary
  ///   per-widget backdrop blur/vibrancy (`isGlassSurface` / `blurRadius`) or arbitrary
  ///   `alphaMaskGradient` shaders; those fall back cleanly to translucent fills/clipping.
  @MainActor
  public final class NativeAPIViewBackend: NativeNodeBackend {
    /// Ensures NativeAPI's early platform runtime setup has run before any
    /// standalone windows are created.
    public static func prepareApplication() {
      _ = NativeAPI.Application.shared.isRunning()
    }

    public static func setApplicationIdentifier(_ identifier: String) {
      #if os(Windows)
        guard !identifier.isEmpty else { return }
        typealias SetAUMIDFn = @convention(c) (UnsafePointer<WCHAR>?) -> HRESULT
        let dllWide = Array("shell32.dll".utf16) + [0]
        let mod: HMODULE? = dllWide.withUnsafeBufferPointer { buf in
          guard let base = buf.baseAddress else { return nil }
          return GetModuleHandleW(base) ?? LoadLibraryW(base)
        }
        guard let mod,
          let raw = "SetCurrentProcessExplicitAppUserModelID".withCString({ GetProcAddress(mod, $0) })
        else { return }
        let fn = unsafeBitCast(raw, to: SetAUMIDFn.self)
        let idWide = Array(identifier.utf16) + [0]
        idWide.withUnsafeBufferPointer { buf in
          _ = fn(buf.baseAddress)
        }
      #else
        _ = identifier
      #endif
    }

    public var onTap: ((NativeNodeID) -> Void)?
    public var onDoubleTap: ((NativeNodeID) -> Void)?
    public var onLinkTap: ((NativeNodeID, Int) -> Void)?
    public var onHover: ((NativeNodeID, Bool) -> Void)?
    public var onSecondaryTap: ((NativeNodeID, CrossSwiftUIRuntime.Point) -> Void)?
    public var onDrag: ((NativeNodeID, Int, CrossSwiftUIRuntime.Point, CrossSwiftUIRuntime.Point) -> Void)?
    public var onRawPointer: ((PointerEvent) -> Void)?
    public var onNodeSizeChanged: ((NativeNodeID, CrossSwiftUIRuntime.Size) -> Void)?
    public var onNodeFrameChanged: ((NativeNodeID, CGRect) -> Void)?
    public var onTextChanged: ((NativeNodeID, String) -> Void)?
    public var onSubmit: ((NativeNodeID) -> Void)?
    public var onPopupDismiss: ((NativeNodeID) -> Void)?
    public var onBoolChanged: ((NativeNodeID, Bool) -> Void)?
    public var onDoubleChanged: ((NativeNodeID, Double) -> Void)?
    public var onIntChanged: ((NativeNodeID, Int) -> Void)?
    public var onScrollGeometryChanged:
      ((NativeNodeID, CrossSwiftUIRuntime.Point, CrossSwiftUIRuntime.Size, CrossSwiftUIRuntime.Size) -> Void)?
    public var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)?
    public var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onPreKeyDown: ((Int, EventModifiers) -> Bool)?
    public var onResize: ((CrossSwiftUIRuntime.Size) -> Void)?

    public var environmentTransform: ((inout EnvironmentValues) -> Void)?
    private lazy var baseHostingEnvironment: EnvironmentValues = {
      var env = EnvironmentValues.hosting(window)
      env.usesNativeVirtualization = true
      env.supportsNativeVirtualGrid = false
      env.usesNativeScroll = true
      return env
    }()
    public var environment: EnvironmentValues {
      var env = baseHostingEnvironment
      environmentTransform?(&env)
      return env
    }

    private lazy var nativeLeafMeasurer: NativeAPILeafMeasurer = {
      NativeAPILeafMeasurer(controlMeasurer: { [weak self] request in
        self?.measureNativeControlIntrinsicSize(request)
      })
    }()
    public var leafMeasurer: (any LeafMeasurer)? { nativeLeafMeasurer }

    private let window: NativeAPI.Window
    private let hostView: NativeAPI.View
    private var hostListener: NativeAPI.ListenerId?
    private var windowListener: NativeAPI.ListenerId?
    private var pendingRender: (() -> Void)?
    private var renderScheduled = false
    private var animationTick: (() -> Bool)?
    private var animationTimer: NativeAPI.RunLoopTimer?

    private var views: [NativeNodeID: NativeAPI.View] = [:]
    private var kinds: [NativeNodeID: NativeNodeKind] = [:]
    private var propsCache: [NativeNodeID: NativeNodeProps] = [:]
    private var nodeFrames: [NativeNodeID: CrossSwiftUIRuntime.Rect] = [:]
    private var scrollContentSizes: [NativeNodeID: CrossSwiftUIRuntime.Size] = [:]
    private var parentMap: [NativeNodeID: NativeNodeID] = [:]
    private var childOrder: [NativeNodeID: [NativeNodeID]] = [:]
    private var viewListeners: [NativeNodeID: NativeAPI.ListenerId] = [:]
    private var activePopups: [NativeNodeID: (window: NativeAPI.Window, listener: NativeAPI.ListenerId, contentView: NativeAPI.View?, pointerListener: NativeAPI.ListenerId?)] = [:]
    private var overlayRootIDs: Set<NativeNodeID> = []
    private var modalOverlayViews: Set<NativeNodeID> = []
    private var virtualSlotParents: [NativeNodeID: (listID: NativeNodeID, slotID: Int64)] = [:]
    private var hostedMounts: [NativeNodeID: any _HostedViewMount] = [:]
    private var hostedBridges: [NativeNodeID: any _HostedViewBackendBridge] = [:]
    private var imageNaturalSizes: [NativeNodeID: CrossSwiftUIRuntime.Size] = [:]
    private var intrinsicChromeCache: [ControlMeasureKind: CrossSwiftUIRuntime.Size] = [:]
    private var rootNodeID: NativeNodeID?
    private var colorSchemeOverride: ColorScheme?

    public convenience init?(window: NativeAPI.Window) {
      guard let content = window.contentView else { return nil }
      self.init(view: content, window: window)
    }

    public init(view: NativeAPI.View, window: NativeAPI.Window) {
      self.window = window
      self.hostView = view
      view.setLayout(.absolute)
      #if os(Linux)
        // CrossSwiftUI's default EnvironmentValues.colorScheme is .light; keep
        // GTK's palette aligned so dark OS themes (e.g. Adwaita-dark) do not
        // paint dark chrome or light-on-light text until .preferredColorScheme(.dark)
        // is explicitly requested.
        _ = NativeAPI.Application.shared.setBrightness(.light)
      #endif
      installRootListeners()
    }

    deinit {
      if let hostListener {
        _ = hostView.removeListener(hostListener)
      }
      if let windowListener {
        _ = window.removeListener(windowListener)
      }
    }

    public func invalidateMeasurementCaches() {
      intrinsicChromeCache.removeAll()
      nativeLeafMeasurer.invalidateCaches()
    }

    /// Read-only geometry conformance query returning `id`'s actual logical bounds
    /// relative to the root content view via `NativeAPI.View.boundsInRoot`.
    public func queryNodeBounds(_ id: NativeNodeID) -> CrossSwiftUIRuntime.Rect? {
      guard let view = views[id] else { return nil }
      let r = view.boundsInRoot
      return CrossSwiftUIRuntime.Rect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    /// Presents or repositions an anchored popup window for `nodeID` using Layer 1
    /// (`AnchoredPopupBridge` -> `Window.clientToScreen` + `PositioningStrategy.computeAnchoredPopupLayout`
    /// + `Window.setLightDismiss(true)`).
    @discardableResult
    public func presentAnchoredPopup(
      nodeID: NativeNodeID,
      anchorID: NativeNodeID?,
      preferredEdge: CrossSwiftUIRuntime.Edge = .bottom,
      popupSize: CrossSwiftUIRuntime.Size,
      anchorPoint: CrossSwiftUIRuntime.Point? = nil,
      margin: Double = 8.0,
      gap: Double = 6.0,
      onDismiss: @escaping () -> Void
    ) -> AnchoredPopupSolution? {
      let anchorRect: CrossSwiftUIRuntime.Rect
      if let anchorPoint {
        // `anchorPoint` (e.g. secondary-click location for contextMenu) is local
        // to `anchorID`; offset by `anchorID`'s root bounds to get client coords.
        if let anchorID, let anchorBounds = queryNodeBounds(anchorID) ?? nodeFrames[anchorID] {
          anchorRect = CrossSwiftUIRuntime.Rect(
            x: anchorBounds.origin.x + anchorPoint.x,
            y: anchorBounds.origin.y + anchorPoint.y,
            width: 0,
            height: 0
          )
        } else {
          anchorRect = CrossSwiftUIRuntime.Rect(
            x: anchorPoint.x,
            y: anchorPoint.y,
            width: 0,
            height: 0
          )
        }
      } else if let anchorID, let measured = queryNodeBounds(anchorID) ?? nodeFrames[anchorID] {
        anchorRect = measured
      } else {
        anchorRect = CrossSwiftUIRuntime.Rect(x: 0, y: 0, width: 0, height: 0)
      }

      let solution = AnchoredPopupBridge.solve(
        in: window,
        anchorClientRect: anchorRect,
        popupSize: popupSize,
        preferredEdge: preferredEdge,
        margin: margin,
        gap: gap
      )

      if let existing = activePopups[nodeID] {
        existing.window.setContentBounds(
          NativeAPI.Rectangle(
            x: solution.screenBounds.origin.x,
            y: solution.screenBounds.origin.y,
            width: solution.screenBounds.width,
            height: solution.screenBounds.height
          )
        )
        if let popupRootView = views[nodeID] {
          popupRootView.setFrame(
            NativeAPI.Rectangle(
              x: 0,
              y: 0,
              width: solution.screenBounds.width,
              height: solution.screenBounds.height
            )
          )
        }
        return solution
      }

      guard let popupWindow = NativeAPI.Window.create() else {
        return solution
      }
      let listener = AnchoredPopupBridge.configurePopupWindow(
        popupWindow,
        owner: window,
        solution: solution
      ) { [weak self] in
        MainActor.assumeIsolated {
          self?.dismissAnchoredPopup(nodeID: nodeID)
          onDismiss()
        }
      }
      var popupContentView: NativeAPI.View?
      var popupPointerListener: NativeAPI.ListenerId?
      if let popupRootView = views[nodeID], let content = popupWindow.contentView {
        content.setLayout(.absolute)
        content.addSubview(popupRootView)
        popupRootView.setFrame(
          NativeAPI.Rectangle(
            x: 0,
            y: 0,
            width: solution.screenBounds.width,
            height: solution.screenBounds.height
          )
        )
        popupContentView = content
        popupPointerListener = content.addListener { [weak self] event in
          MainActor.assumeIsolated {
            switch event {
            case .pointer(_, let kind, let rootX, let rootY, let modifiers):
              // Layer 3 hit-tests popup overlays in host-root coordinates at
              // `nodeFrames[nodeID].origin`, while popup content reports local coords.
              let origin = self?.nodeFrames[nodeID]?.origin ?? .zero
              self?.dispatchRawPointer(
                kind: kind,
                rootX: rootX + origin.x,
                rootY: rootY + origin.y,
                modifiers: modifiers
              )
            case .key(_, let keyCode, let keyDown, let modifiers, _) where keyDown:
              _ = self?.onPreKeyDown?(Int(keyCode), EventModifiers(rawValue: Int(modifiers)))
            default:
              break
            }
          }
        }
      }
      #if os(Linux)
        // GTK 4 requires gtk_window_present() (show) for Xwayland/Wayland to
        // map, start the frame clock, and paint a newly created popup surface.
        popupWindow.show()
      #else
        popupWindow.showInactive()
      #endif
      activePopups[nodeID] = (popupWindow, listener, popupContentView, popupPointerListener)
      return solution
    }

    /// Dismisses and disposes any active Layer-1 popup window owned by `nodeID`.
    public func dismissAnchoredPopup(nodeID: NativeNodeID) {
      guard let entry = activePopups.removeValue(forKey: nodeID) else { return }
      if let content = entry.contentView, let ptrListener = entry.pointerListener {
        _ = content.removeListener(ptrListener)
      }
      _ = entry.window.removeListener(entry.listener)
      #if os(Linux)
        // Close before hiding so GTK 4's gtk_window_close() sees the mapped
        // window and destroys its X11/Wayland surface without touching a
        // destroyed widget via a subsequent hide().
        if !entry.window.close() {
          entry.window.hide()
        }
      #else
        entry.window.hide()
        _ = entry.window.close()
      #endif
    }

    public func syncSize() {
      let cs = window.contentSize
      if cs.width > 0 && cs.height > 0 {
        onResize?(CrossSwiftUIRuntime.Size(width: cs.width, height: cs.height))
      }
    }

    public func setContentLayout(offsetX: Double, offsetY: Double, width: Double, height: Double) {
      hostView.setFrame(
        NativeAPI.Rectangle(
          x: offsetX,
          y: offsetY,
          width: max(1, width),
          height: max(1, height)
        )
      )
    }

    public func resize(width: Double, height: Double) {
      let current = hostView.frame
      hostView.setFrame(
        NativeAPI.Rectangle(
          x: current.x,
          y: current.y,
          width: max(1, width),
          height: max(1, height)
        )
      )
    }

    public func setBackgroundColor(_ color: CrossSwiftUIRuntime.Color?) {
      if let color {
        hostView.setBackgroundColor(Self.nativeColor(color))
      } else {
        hostView.setBackgroundColor(.transparent)
      }
    }

    public func focusPrimaryInput() {
      for (id, kind) in kinds where kind == .textField {
        if let view = views[id] {
          view.focus()
          return
        }
      }
    }

    public func scrollToOffset(
      scrollNodeID: NativeNodeID,
      x: Double,
      y: Double,
      animated: Bool = false
    ) {
      if let scroll = views[scrollNodeID] as? NativeAPI.ScrollView {
        scroll.setScrollOffset(NativeAPI.Point(x: x, y: y), animated: animated)
      }
    }

    public func requestRender(_ render: @escaping () -> Void) -> Bool {
      pendingRender = render
      guard !renderScheduled else { return true }
      renderScheduled = true
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.renderScheduled = false
        let block = self.pendingRender
        self.pendingRender = nil
        block?()
      }
      return true
    }

    public func requestAnimationFrame(_ tick: @escaping () -> Bool) -> Bool {
      animationTick = tick
      guard animationTimer == nil else { return true }
      // Drive 60fps animation frames directly on the platform UI loop (GLib / Win32)
      // via RunLoopTimer to avoid libdispatch asyncAfter coalescing lag on Linux.
      animationTimer = NativeAPI.RunLoopTimer(milliseconds: 16) { [weak self] in
        guard let self else { return }
        guard let tick = self.animationTick else {
          self.animationTimer?.invalidate()
          self.animationTimer = nil
          return
        }
        let keepGoing = tick()
        if !keepGoing || self.animationTick == nil {
          self.animationTimer?.invalidate()
          self.animationTimer = nil
          if !keepGoing {
            self.animationTick = nil
          }
        }
      }
      return true
    }

    #if os(Linux)
      private func defaultLinuxPrimaryColor() -> NativeAPI.Color {
        if colorSchemeOverride == .dark {
          return NativeAPI.Color(r: 245, g: 245, b: 247, a: 255)
        }
        return NativeAPI.Color(r: 29, g: 29, b: 31, a: 255)
      }
    #endif

    public func setColorScheme(_ scheme: ColorScheme?) {
      colorSchemeOverride = scheme
      #if os(Windows)
        let brightness: NativeAPI.Brightness
        switch scheme {
        case .dark: brightness = .dark
        case .light: brightness = .light
        case nil: brightness = .system
        }
        _ = NativeAPI.Application.shared.setBrightness(brightness)
        if let scheme {
          hostView.setBackgroundColor(
            scheme == .dark
              ? NativeAPI.Color(r: 30, g: 30, b: 30, a: 255)
              : NativeAPI.Color(r: 255, g: 255, b: 255, a: 255)
          )
        }
      #elseif os(Linux)
        let brightness: NativeAPI.Brightness = (scheme == .dark) ? .dark : .light
        _ = NativeAPI.Application.shared.setBrightness(brightness)
        let primary = defaultLinuxPrimaryColor()
        for (id, kind) in kinds {
          guard let props = propsCache[id], props.foreground == nil else { continue }
          if kind == .text, let label = views[id] as? NativeAPI.Label {
            label.setTextColor(primary)
            if !props.textRuns.isEmpty || props.underline || props.strikethrough
              || (props.font?.isItalic ?? false)
            {
              applyLabelProps(label, changed: .foreground, props: props)
            }
          } else if kind == .textField, let tf = views[id] as? NativeAPI.TextField {
            tf.setTextColor(primary)
          }
        }
      #endif
    }

    public func syncHostedView(id: NativeNodeID, adapter: AnyObject?) {
      guard let adapter else {
        hostedBridges.removeValue(forKey: id)
        hostedMounts.removeValue(forKey: id)?.dismantle()
        return
      }
      guard let bridge = adapter as? _HostedViewBackendBridge else { return }
      let frame = rootCGRect(for: id)
      if let view = views[id], let surface = bridge.materialSurface() {
        view.setBackgroundColor(Self.nativeColor(surface.fillColor))
        view.setBorder(Self.nativeColor(surface.borderColor), width: 1.0)
        view.setCornerRadius(surface.cornerRadius)
      }
      hostedBridges[id] = bridge
      if let existing = hostedMounts[id] {
        bridge.updateMount(existing, frame: frame)
      } else {
        hostedMounts[id] = bridge.createMount(frame: frame)
      }
    }

    private func rootCGRect(for id: NativeNodeID) -> CGRect {
      if let measured = queryNodeBounds(id), measured.width > 0 || measured.height > 0 {
        return CGRect(
          x: measured.origin.x,
          y: measured.origin.y,
          width: measured.width,
          height: measured.height
        )
      }
      var rect = nodeFrames[id] ?? .zero
      var parent = parentMap[id]
      var guardDepth = 0
      while let pid = parent, guardDepth < 256 {
        if let pframe = nodeFrames[pid] {
          rect.origin.x += pframe.origin.x
          rect.origin.y += pframe.origin.y
        }
        parent = parentMap[pid]
        guardDepth += 1
      }
      return CGRect(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
    }

    private func presentOrUpdateOverlayPopup(id: NativeNodeID) {
      guard let props = propsCache[id], props.popupStyle > 0 else { return }
      let frameSize = nodeFrames[id]?.size ?? CrossSwiftUIRuntime.Size(width: 240, height: 180)
      let popupSize = CrossSwiftUIRuntime.Size(
        width: max(1, frameSize.width),
        height: max(1, frameSize.height)
      )
      let preferredEdge: CrossSwiftUIRuntime.Edge
      if props.popupStyle == 3 {
        // Right-click context menus open below the cursor (flipping upward only
        // when near the bottom of the screen).
        preferredEdge = .bottom
      } else {
        // SwiftUI `arrowEdge` names the edge of the *popover* where the arrow
        // attaches, which is the opposite side of the anchor button:
        // arrowEdge .top -> popover sits below (.bottom) the anchor, etc.
        switch props.popupEdge {
        case 0: preferredEdge = .bottom
        case 1: preferredEdge = .top
        case 2: preferredEdge = .trailing
        case 3: preferredEdge = .leading
        default: preferredEdge = .bottom
        }
      }
      let anchorPoint: CrossSwiftUIRuntime.Point? =
        props.hasPopupPoint
        ? CrossSwiftUIRuntime.Point(x: props.popupPointX, y: props.popupPointY)
        : nil
      _ = presentAnchoredPopup(
        nodeID: id,
        anchorID: props.popupAnchorID,
        preferredEdge: preferredEdge,
        popupSize: popupSize,
        anchorPoint: anchorPoint,
        onDismiss: { [weak self] in
          self?.onPopupDismiss?(id)
        }
      )
    }

    // MARK: - NativeNodeBackend mutations & batch layout

    public func apply(_ mutations: [NativeMutation]) {
      guard !mutations.isEmpty else { return }
      NativeAPI.View.beginUpdates()
      defer { NativeAPI.View.endUpdates(true) }

      for mutation in mutations {
        switch mutation {
        case .create(let id, let kind, let props):
          createNode(id: id, kind: kind, props: props)
        case .insert(let id, let parent, let index):
          insertNode(id: id, parent: parent, index: index)
        case .move(let id, let parent, let index):
          moveNode(id: id, parent: parent, index: index)
        case .remove(let id):
          removeNode(id: id)
        case .updateProps(let id, let changed, let props):
          updateNodeProps(id: id, changed: changed, props: props)
        case .setRoot(let id):
          setRootNode(id: id)
        case .scrollToItem(let listID, let index):
          if let list = views[listID] as? NativeAPI.VirtualList {
            list.scrollToIndex(CInt(index), animated: false)
          }
        }
      }
    }

    public func batchSetFrames(_ updates: [(NativeNodeID, CrossSwiftUIRuntime.Rect)]) {
      guard !updates.isEmpty else { return }
      var nativeUpdates: [NativeAPI.ViewFrameUpdate] = []
      nativeUpdates.reserveCapacity(updates.count)
      var canvasRefreshIDs: [NativeNodeID] = []
      var popupRefreshIDs: [NativeNodeID] = []
      var hostedRefreshIDs: [NativeNodeID] = []

      for (id, rect) in updates {
        nodeFrames[id] = rect
        guard let view = views[id] else { continue }
        if overlayRootIDs.contains(id), (propsCache[id]?.popupStyle ?? 0) > 0 {
          popupRefreshIDs.append(id)
          continue
        }
        if let slotBinding = virtualSlotParents[id] {
          // VirtualList owns each slot root's (x, y) position in viewport space;
          // updating its frame directly would reset it to (0, 0) and stack rows.
          if let list = views[slotBinding.listID] as? NativeAPI.VirtualList {
            let isVertical = propsCache[slotBinding.listID]?.virtualListAxis != .horizontal
            let extent = isVertical ? rect.height : rect.width
            if extent > 0 {
              list.setSlotExtent(slotBinding.slotID, extent: extent)
            }
          }
          continue
        }
        let effectiveRect: CrossSwiftUIRuntime.Rect
        if kinds[id] == .image, propsCache[id]?.aspectFit == true,
          let natural = imageNaturalSizes[id], natural.width > 0 && natural.height > 0
        {
          effectiveRect = Self.aspectFitRect(natural: natural, inside: rect)
        } else {
          effectiveRect = rect
        }
        let nativeRect = NativeAPI.Rectangle(
          x: effectiveRect.origin.x,
          y: effectiveRect.origin.y,
          width: max(0, effectiveRect.width),
          height: max(0, effectiveRect.height)
        )
        nativeUpdates.append(NativeAPI.ViewFrameUpdate(viewId: view.id, frame: nativeRect))
        if let kind = kinds[id], kind == .gradient || kind == .shape || kind == .path {
          canvasRefreshIDs.append(id)
        }
        if hostedMounts[id] != nil {
          hostedRefreshIDs.append(id)
        }
      }

      if !nativeUpdates.isEmpty {
        NativeAPI.View.setFrames(nativeUpdates)
      }

      for id in canvasRefreshIDs {
        if let canvas = views[id] as? NativeAPI.CanvasView, let props = propsCache[id] {
          applyCanvasDrawing(canvas, kind: kinds[id] ?? .shape, props: props, frame: nodeFrames[id])
        }
      }

      for id in popupRefreshIDs {
        presentOrUpdateOverlayPopup(id: id)
      }

      for id in hostedRefreshIDs {
        if let mount = hostedMounts[id], let bridge = hostedBridges[id] {
          bridge.updateMount(mount, frame: rootCGRect(for: id))
        }
      }
    }

    public func setScrollContentSize(_ scrollID: NativeNodeID, size: CrossSwiftUIRuntime.Size) {
      scrollContentSizes[scrollID] = size
      if let scroll = views[scrollID] as? NativeAPI.ScrollView {
        scroll.setContentSize(NativeAPI.Size(width: max(0, size.width), height: max(0, size.height)))
      }
    }

    public func setVirtualSlotExtent(_ listID: NativeNodeID, slotID: UInt64, extent: Double) {
      guard extent > 0, let list = views[listID] as? NativeAPI.VirtualList else { return }
      list.setSlotExtent(Int64(bitPattern: slotID), extent: extent)
    }

    // MARK: - Root & window listeners

    private func installRootListeners() {
      hostListener = hostView.addListener { [weak self] event in
        MainActor.assumeIsolated {
          self?.handleHostViewEvent(event)
        }
      }
      windowListener = window.addListener { [weak self] event in
        MainActor.assumeIsolated {
          if case .resized = event {
            self?.syncSize()
          } else if case .scaleFactorChanged = event {
            self?.invalidateMeasurementCaches()
          }
        }
      }
    }

    private func handleHostViewEvent(_ event: NativeAPI.ViewEvent) {
      switch event {
      case .resized(_, let newSize):
        if newSize.width > 0 && newSize.height > 0 {
          onResize?(CrossSwiftUIRuntime.Size(width: newSize.width, height: newSize.height))
        }
      case .pointer(_, let kind, let rootX, let rootY, let modifiers):
        if (kind == .down || kind == .secondaryDown) && !activePopups.isEmpty {
          // Clicking anywhere on the owner window while an anchored popup is open
          // dismisses it (handles WinUI 3 InputSite & GTK 4 Xwayland where raw OS
          // click hooks can be bypassed by child input islands).
          let openIDs = Array(activePopups.keys)
          for popupID in openIDs {
            dismissAnchoredPopup(nodeID: popupID)
            onPopupDismiss?(popupID)
          }
          return
        }
        dispatchRawPointer(kind: kind, rootX: rootX, rootY: rootY, modifiers: modifiers)
      case .key(_, let keyCode, let keyDown, let modifiers, _) where keyDown:
        _ = onPreKeyDown?(Int(keyCode), EventModifiers(rawValue: Int(modifiers)))
      default:
        break
      }
    }

    private func dispatchRawPointer(
      kind: NativeAPI.ViewPointerEventKind,
      rootX: Double,
      rootY: Double,
      modifiers: CInt
    ) {
      let mapped: PointerEventKind
      let location: CrossSwiftUIRuntime.Point
      switch kind {
      case .down:
        mapped = .down
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .move:
        mapped = .move
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .up:
        mapped = .up
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .cancel:
        mapped = .cancel
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .enter:
        mapped = .hover
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      case .leave:
        // Window/popup leave clears all hover & tooltips immediately.
        mapped = .hoverExit
        location = CrossSwiftUIRuntime.Point(x: -1e6, y: -1e6)
      case .secondaryDown:
        mapped = .secondaryDown
        location = CrossSwiftUIRuntime.Point(x: rootX, y: rootY)
      }
      onRawPointer?(
        PointerEvent(
          kind: mapped,
          location: location,
          timestamp: Date.timeIntervalSinceReferenceDate,
          modifiers: EventModifiers(rawValue: Int(modifiers))
        )
      )
    }

    // MARK: - Node lifecycle

    private func createNode(id: NativeNodeID, kind: NativeNodeKind, props: NativeNodeProps) {
      guard let view = makeNativeView(id: id, kind: kind, props: props) else { return }
      views[id] = view
      kinds[id] = kind
      propsCache[id] = props
      childOrder[id] = []
      applyProps(id: id, view: view, kind: kind, changed: .all, props: props)
    }

    private func makeNativeView(
      id: NativeNodeID,
      kind: NativeNodeKind,
      props: NativeNodeProps
    ) -> NativeAPI.View? {
      switch kind {
      case .container, .vStack, .hStack, .zStack, .spacer, .grid, .hostedView:
        guard let v = NativeAPI.View.create() else { return nil }
        v.setLayout(.absolute)
        return v

      case .scrollView:
        guard let sv = NativeAPI.ScrollView.create() else { return nil }
        sv.setLayout(.absolute)
        sv.contentView?.setLayout(.absolute)
        return sv

      case .virtualList:
        guard let vl = NativeAPI.VirtualList.create() else { return nil }
        vl.setBindSlotHandler { [weak self] slotID, rowIndex in
          MainActor.assumeIsolated {
            self?.handleBindVirtualSlot(listID: id, slotID: slotID, rowIndex: Int(rowIndex))
          }
        }
        vl.setRecycleSlotHandler { [weak self] slotID in
          MainActor.assumeIsolated {
            self?.onRecycleVirtualRow?(id, UInt64(bitPattern: slotID))
          }
        }
        vl.setTeardownSlotHandler { [weak self] slotID in
          MainActor.assumeIsolated {
            self?.onTeardownVirtualRow?(id, UInt64(bitPattern: slotID))
          }
        }
        return vl

      case .text:
        return NativeAPI.Label.create(props.text)

      case .button:
        if props.isStyledButton {
          guard let v = NativeAPI.View.create() else { return nil }
          v.setLayout(.absolute)
          return v
        }
        guard let btn = NativeAPI.Button.create(props.text) else { return nil }
        viewListeners[id] = btn.addListener { [weak self] event in
          MainActor.assumeIsolated {
            if case .buttonClicked = event {
              self?.onTap?(id)
            }
          }
        }
        return btn

      case .textField:
        guard let tf = NativeAPI.TextField.create(props.text) else { return nil }
        viewListeners[id] = tf.addListener { [weak self] event in
          MainActor.assumeIsolated {
            switch event {
            case .textFieldChanged(_, let text):
              self?.onTextChanged?(id, text ?? "")
            case .textFieldSubmitted:
              self?.onSubmit?(id)
            default:
              break
            }
          }
        }
        return tf

      case .toggle:
        guard let toggle = NativeAPI.Toggle.create(props.boolValue) else { return nil }
        toggle.setChangedHandler { [weak self] isOn in
          MainActor.assumeIsolated {
            self?.onBoolChanged?(id, isOn)
          }
        }
        return toggle

      case .checkbox:
        guard let cb = NativeAPI.Checkbox.create(props.text, isChecked: props.boolValue) else { return nil }
        cb.setChangedHandler { [weak self] isChecked in
          MainActor.assumeIsolated {
            self?.onBoolChanged?(id, isChecked)
          }
        }
        return cb

      case .slider:
        guard let slider = NativeAPI.Slider.create(props.minValue, maxValue: props.maxValue, value: props.doubleValue)
        else { return nil }
        slider.setValueChangedHandler { [weak self] newValue in
          MainActor.assumeIsolated {
            self?.onDoubleChanged?(id, newValue)
          }
        }
        return slider

      case .picker:
        guard let picker = NativeAPI.Picker.create() else { return nil }
        picker.setSelectionChangedHandler { [weak self] newIndex in
          MainActor.assumeIsolated {
            self?.onIntChanged?(id, Int(newIndex))
          }
        }
        return picker

      case .progress:
        return NativeAPI.ProgressBar.create(props.doubleValue)

      case .image:
        return NativeAPI.ImageView.create()

      case .shape, .path, .gradient:
        return NativeAPI.CanvasView.create()
      }
    }

    private func containerHostView(for parentID: NativeNodeID) -> NativeAPI.View? {
      guard let parentView = views[parentID] else { return nil }
      if let scroll = parentView as? NativeAPI.ScrollView {
        return scroll.contentView ?? scroll
      }
      return parentView
    }

    private func insertNode(id: NativeNodeID, parent: NativeNodeID?, index: Int) {
      guard let child = views[id] else { return }
      if let parent {
        parentMap[id] = parent
        var siblings = childOrder[parent] ?? []
        siblings.removeAll { $0 == id }
        let clamped = max(0, min(index, siblings.count))
        siblings.insert(id, at: clamped)
        childOrder[parent] = siblings
        if let container = containerHostView(for: parent) {
          let nativeIndex = CUnsignedLong(min(clamped, Int(container.subviewCount)))
          container.insertSubview(nativeIndex, subview: child)
        }
      } else {
        parentMap.removeValue(forKey: id)
        if id != rootNodeID {
          overlayRootIDs.insert(id)
          if (propsCache[id]?.popupStyle ?? 0) > 0 {
            if modalOverlayViews.remove(id) != nil {
              _ = hostView.removeSubview(child)
            }
            if let frame = nodeFrames[id], frame.width > 0 || frame.height > 0 {
              presentOrUpdateOverlayPopup(id: id)
            }
          } else {
            dismissAnchoredPopup(nodeID: id)
            if modalOverlayViews.insert(id).inserted {
              hostView.addSubview(child)
            }
          }
        }
      }
    }

    private func moveNode(id: NativeNodeID, parent: NativeNodeID?, index: Int) {
      guard let child = views[id] else { return }
      if let oldParent = parentMap[id], let oldContainer = containerHostView(for: oldParent) {
        _ = oldContainer.removeSubview(child)
        childOrder[oldParent]?.removeAll { $0 == id }
      }
      insertNode(id: id, parent: parent, index: index)
    }

    private func removeNode(id: NativeNodeID) {
      dismissAnchoredPopup(nodeID: id)
      overlayRootIDs.remove(id)
      virtualSlotParents.removeValue(forKey: id)
      hostedBridges.removeValue(forKey: id)
      hostedMounts.removeValue(forKey: id)?.dismantle()
      imageNaturalSizes.removeValue(forKey: id)
      scrollContentSizes.removeValue(forKey: id)
      if let children = childOrder[id] {
        for childID in children {
          parentMap.removeValue(forKey: childID)
        }
      }
      if let view = views[id] {
        if let listener = viewListeners.removeValue(forKey: id) {
          _ = view.removeListener(listener)
        }
        if let sv = view as? NativeAPI.ScrollView {
          sv.setScrolledHandler(nil)
        } else if let vl = view as? NativeAPI.VirtualList {
          vl.setBindSlotHandler(nil)
          vl.setRecycleSlotHandler(nil)
          vl.setTeardownSlotHandler(nil)
        } else if let toggle = view as? NativeAPI.Toggle {
          toggle.setChangedHandler(nil)
        } else if let cb = view as? NativeAPI.Checkbox {
          cb.setChangedHandler(nil)
        } else if let slider = view as? NativeAPI.Slider {
          slider.setValueChangedHandler(nil)
        } else if let picker = view as? NativeAPI.Picker {
          picker.setSelectionChangedHandler(nil)
        }
        if let parentID = parentMap.removeValue(forKey: id),
          let container = containerHostView(for: parentID)
        {
          _ = container.removeSubview(view)
          childOrder[parentID]?.removeAll { $0 == id }
        } else if rootNodeID == id {
          _ = hostView.removeSubview(view)
          rootNodeID = nil
        } else if modalOverlayViews.remove(id) != nil {
          _ = hostView.removeSubview(view)
        }
        view.dispose()
      }
      views.removeValue(forKey: id)
      kinds.removeValue(forKey: id)
      propsCache.removeValue(forKey: id)
      nodeFrames.removeValue(forKey: id)
      scrollContentSizes.removeValue(forKey: id)
      childOrder.removeValue(forKey: id)
    }

    private func setRootNode(id: NativeNodeID) {
      if let oldRoot = rootNodeID, oldRoot != id, let oldView = views[oldRoot] {
        _ = hostView.removeSubview(oldView)
      }
      rootNodeID = id
      if let view = views[id] {
        hostView.addSubview(view)
      }
    }

    private func handleBindVirtualSlot(listID: NativeNodeID, slotID: Int64, rowIndex: Int) {
      guard let list = views[listID] as? NativeAPI.VirtualList else { return }
      guard let rowNodeID = onBindVirtualRow?(listID, UInt64(bitPattern: slotID), rowIndex),
        let rowView = views[rowNodeID]
      else { return }
      virtualSlotParents[rowNodeID] = (listID: listID, slotID: slotID)
      list.setSlotContentView(slotID, contentView: rowView)
      if let frame = nodeFrames[rowNodeID] {
        let isVertical = propsCache[listID]?.virtualListAxis != .horizontal
        let extent = isVertical ? frame.height : frame.width
        if extent > 0 {
          list.setSlotExtent(slotID, extent: extent)
        }
      }
    }

    // MARK: - Property synchronization

    private func updateNodeProps(id: NativeNodeID, changed: NativePropFields, props: NativeNodeProps) {
      propsCache[id] = props
      guard let view = views[id], let kind = kinds[id] else { return }
      applyProps(id: id, view: view, kind: kind, changed: changed, props: props)
      if changed.contains(.popup), overlayRootIDs.contains(id) {
        if props.popupStyle > 0 {
          if modalOverlayViews.remove(id) != nil {
            _ = hostView.removeSubview(view)
          }
          presentOrUpdateOverlayPopup(id: id)
        } else {
          dismissAnchoredPopup(nodeID: id)
          if modalOverlayViews.insert(id).inserted {
            hostView.addSubview(view)
          }
        }
      }
    }

    private func applyProps(
      id: NativeNodeID,
      view: NativeAPI.View,
      kind: NativeNodeKind,
      changed: NativePropFields,
      props: NativeNodeProps
    ) {
      if changed.contains(.visibility) {
        view.setVisible(props.visible)
      }
      if changed.contains(.enabled) {
        view.setEnabled(props.enabled)
      }
      if changed.contains(.visibility) || changed.contains(.enabled) {
        view.setHitTestVisible(props.hitTesting && props.visible)
      }
      if changed.contains(.opacity) {
        view.setOpacity(props.opacity)
      }
      let isCanvas = (kind == .shape || kind == .path || kind == .gradient)
      if !isCanvas {
        if changed.contains(.background) {
          if let bg = props.background {
            view.setBackgroundColor(Self.nativeColor(bg))
          } else {
            view.setBackgroundColor(.transparent)
          }
        }
        if changed.contains(.border) {
          if props.borderWidth > 0, let bc = props.borderColor {
            view.setBorder(Self.nativeColor(bc), width: props.borderWidth)
          } else {
            view.setBorder(.transparent, width: 0)
          }
        }
        if changed.contains(.cornerRadius) {
          view.setCornerRadius(props.cornerRadius)
        }
      }
      if changed.contains(.clip) {
        view.setClipToBounds(props.clipped)
      }
      if changed.contains(.shadow) {
        if let sc = props.shadowColor, props.shadowRadius > 0 {
          view.setShadow(
            Self.nativeColor(sc),
            radius: props.shadowRadius,
            offsetX: props.shadowOffsetX,
            offsetY: props.shadowOffsetY
          )
        } else {
          view.clearShadow()
        }
      }
      if changed.contains(.layout) {
        if props.scaleX != 1 || props.scaleY != 1 || props.rotationDegrees != 0 {
          view.setTransform(props.scaleX, scaleY: props.scaleY, rotationDegrees: props.rotationDegrees)
        } else {
          view.resetTransform()
        }
      }
      if changed.contains(.accessibility) {
        view.setTooltip(props.tooltip.isEmpty ? nil : props.tooltip)
        view.setAccessibilityLabel(props.accessibilityLabel.isEmpty ? nil : props.accessibilityLabel)
      }

      switch kind {
      case .text:
        if let label = view as? NativeAPI.Label {
          applyLabelProps(label, changed: changed, props: props)
        }
      case .button:
        if let button = view as? NativeAPI.Button {
          applyButtonProps(button, changed: changed, props: props)
        }
      case .textField:
        if let tf = view as? NativeAPI.TextField {
          applyTextFieldProps(tf, changed: changed, props: props)
        }
      case .toggle:
        if let toggle = view as? NativeAPI.Toggle {
          if changed.contains(.controlValue) {
            toggle.setChecked(props.boolValue)
          }
          #if os(Windows) || os(Linux)
            if changed.contains(.foreground) || changed.contains(.background) {
              if let tint = props.foreground {
                toggle.setBackgroundColor(Self.nativeColor(tint))
              } else if props.background == nil {
                toggle.setBackgroundColor(.transparent)
              }
            }
          #endif
        }
      case .checkbox:
        if let cb = view as? NativeAPI.Checkbox {
          if changed.contains(.text) { cb.setText(props.text) }
          if changed.contains(.controlValue) { cb.setChecked(props.boolValue) }
        }
      case .slider:
        if let slider = view as? NativeAPI.Slider, changed.contains(.controlValue) {
          slider.setRange(props.minValue, maxValue: props.maxValue)
          if props.stepValue > 0 { slider.setStep(props.stepValue) }
          slider.setValue(props.doubleValue)
        }
      case .picker:
        if let picker = view as? NativeAPI.Picker, changed.contains(.pickerItems) {
          picker.setItems(props.pickerItems)
          picker.setSelectedIndex(CInt(props.selectedIndex))
        }
      case .progress:
        if let progress = view as? NativeAPI.ProgressBar {
          if changed.contains(.controlValue) {
            progress.setIndeterminate(props.isIndeterminate)
            progress.setValue(props.doubleValue)
          }
          #if os(Windows)
            if changed.contains(.foreground) || changed.contains(.background) {
              if let tint = props.foreground {
                progress.setBackgroundColor(Self.nativeColor(tint))
              } else if props.background == nil {
                progress.setBackgroundColor(.transparent)
              }
            }
          #endif
        }
      case .scrollView:
        if let scroll = view as? NativeAPI.ScrollView, changed.contains(.scroll) {
          scroll.setScrollAxes(
            props.scrollAxes.contains(.horizontal),
            vertical: props.scrollAxes.contains(.vertical)
          )
          scroll.setShowsScrollIndicators(props.showsScrollIndicators)
          // Always forward live scroll offsets to Layer 3 so raw-pointer hit
          // testing stays accurate inside scrolled viewports even when the
          // SwiftUI view did not attach an explicit onScrollGeometryChange.
          scroll.setScrolledHandler { [weak self] ox, oy in
            MainActor.assumeIsolated {
              guard let self else { return }
              let viewport = self.nodeFrames[id]?.size ?? .zero
              let contentSize = self.scrollContentSizes[id] ?? viewport
              self.onScrollGeometryChanged?(
                id,
                CrossSwiftUIRuntime.Point(x: ox, y: oy),
                contentSize,
                viewport
              )
            }
          }
        }
      case .virtualList:
        if let list = view as? NativeAPI.VirtualList, changed.contains(.virtualList) {
          list.setVertical(props.virtualListAxis != .horizontal)
          list.setSpacing(props.virtualListSpacing)
          list.setItemCount(CInt(max(0, props.virtualListCount)))
          list.reloadData()
        }
      case .image:
        if let iv = view as? NativeAPI.ImageView, changed.contains(.image) {
          if let img = Self.loadNativeImage(props: props) {
            let natural = img.size
            if natural.width > 0 && natural.height > 0 {
              imageNaturalSizes[id] = CrossSwiftUIRuntime.Size(
                width: natural.width,
                height: natural.height
              )
            } else {
              imageNaturalSizes.removeValue(forKey: id)
            }
            iv.setImage(img)
            if props.aspectFit, let frame = nodeFrames[id],
              let nat = imageNaturalSizes[id]
            {
              let fitted = Self.aspectFitRect(natural: nat, inside: frame)
              iv.setFrame(
                NativeAPI.Rectangle(
                  x: fitted.origin.x,
                  y: fitted.origin.y,
                  width: max(0, fitted.width),
                  height: max(0, fitted.height)
                )
              )
            }
          } else {
            imageNaturalSizes.removeValue(forKey: id)
            iv.setImage(nil)
          }
        }
      case .shape, .path, .gradient:
        if let canvas = view as? NativeAPI.CanvasView,
          changed.contains(.path) || changed.contains(.gradient) || changed.contains(.background)
            || changed.contains(.foreground) || changed.contains(.border)
            || changed.contains(.cornerRadius)
        {
          applyCanvasDrawing(canvas, kind: kind, props: props, frame: nodeFrames[id])
        }
      case .container, .vStack, .hStack, .zStack, .spacer, .grid, .hostedView:
        break
      }
    }

    private func applyLabelProps(
      _ label: NativeAPI.Label,
      changed: NativePropFields,
      props: NativeNodeProps
    ) {
      if changed.contains(.font) {
        let font = props.font ?? .body
        label.setFontFamily(font.family.isEmpty ? nil : font.family)
        label.setFontSize(Double(font.size))
        label.setFontWeight(CInt(font.weight.value.rounded()))
      }
      if changed.contains(.foreground) {
        if let fg = props.foreground {
          label.setTextColor(Self.nativeColor(fg))
        } else {
          #if os(Linux)
            label.setTextColor(defaultLinuxPrimaryColor())
          #else
            label.setTextColor(.transparent)
          #endif
        }
      }
      let needsSyntheticRun =
        props.textRuns.isEmpty && !props.text.isEmpty
        && (props.underline || props.strikethrough || (props.font?.isItalic ?? false))
      if changed.contains(.text) {
        label.setTextAlignment(Self.nativeTextAlignment(props.textAlignment))
        label.setLineLimit(CInt(max(0, props.lineLimit ?? 0)))
        label.setLineSpacing(props.lineSpacing)
        label.setTracking(props.tracking)
        if props.textRuns.isEmpty && !needsSyntheticRun {
          label.clearTextRuns()
          label.setText(props.text)
        }
      }
      if (!props.textRuns.isEmpty || needsSyntheticRun)
        && (changed.contains(.text) || changed.contains(.font) || changed.contains(.foreground))
      {
        let runs: [NativeAPI.TextRun]
        if !props.textRuns.isEmpty {
          runs = props.textRuns.map { run -> NativeAPI.TextRun in
            let rf = run.font ?? props.font
            let fg = run.foreground ?? props.foreground
            #if os(Linux)
              let resolvedColor = fg.map(Self.nativeColor) ?? defaultLinuxPrimaryColor()
              let hasFg = true
            #else
              let resolvedColor = fg.map(Self.nativeColor) ?? .black
              let hasFg = fg != nil
            #endif
            return NativeAPI.TextRun(
              text: run.text,
              fontFamily: rf.flatMap { $0.family.isEmpty ? nil : $0.family },
              fontSize: rf.map { Double($0.size) } ?? 0.0,
              fontWeight: rf.map { CInt($0.weight.value.rounded()) } ?? 400,
              italic: rf?.isItalic ?? false,
              underline: run.underline || props.underline,
              strikethrough: run.strikethrough || props.strikethrough,
              hasForeground: hasFg,
              foreground: resolvedColor,
              tracking: run.tracking != 0 ? run.tracking : props.tracking,
              linkIndex: CInt(run.linkIndex ?? -1)
            )
          }
        } else {
          let rf = props.font ?? .body
          let fg = props.foreground
          #if os(Linux)
            let resolvedColor = fg.map(Self.nativeColor) ?? defaultLinuxPrimaryColor()
            let hasFg = true
          #else
            let resolvedColor = fg.map(Self.nativeColor) ?? .black
            let hasFg = fg != nil
          #endif
          runs = [
            NativeAPI.TextRun(
              text: props.text,
              fontFamily: rf.family.isEmpty ? nil : rf.family,
              fontSize: Double(rf.size),
              fontWeight: CInt(rf.weight.value.rounded()),
              italic: rf.isItalic,
              underline: props.underline,
              strikethrough: props.strikethrough,
              hasForeground: hasFg,
              foreground: resolvedColor,
              tracking: props.tracking,
              linkIndex: -1
            )
          ]
        }
        label.setTextRuns(runs)
      }
    }

    private func applyButtonProps(
      _ button: NativeAPI.Button,
      changed: NativePropFields,
      props: NativeNodeProps
    ) {
      if changed.contains(.text) {
        button.setText(props.text)
      }
      if changed.contains(.font) {
        let font = props.font ?? .body
        button.setFontFamily(font.family.isEmpty ? nil : font.family)
        button.setFontSize(Double(font.size))
        button.setFontWeight(CInt(font.weight.value.rounded()))
      }
    }

    private func applyTextFieldProps(
      _ tf: NativeAPI.TextField,
      changed: NativePropFields,
      props: NativeNodeProps
    ) {
      if changed.contains(.text), tf.text != props.text {
        tf.setText(props.text)
      }
      if changed.contains(.placeholder) {
        tf.setPlaceholder(props.placeholder.isEmpty ? nil : props.placeholder)
      }
      if changed.contains(.font) {
        let font = props.font ?? .body
        tf.setFontFamily(font.family.isEmpty ? nil : font.family)
        tf.setFontSize(Double(font.size))
        tf.setFontWeight(CInt(font.weight.value.rounded()))
      }
      if changed.contains(.foreground) {
        if let fg = props.foreground {
          tf.setTextColor(Self.nativeColor(fg))
        } else {
          #if os(Linux)
            tf.setTextColor(defaultLinuxPrimaryColor())
          #else
            tf.setTextColor(.transparent)
          #endif
        }
      }
      if changed.contains(.textFieldFlags) {
        tf.setSecure(props.secure)
        tf.setMultiline(props.multiline)
        tf.setBordered(!props.plainTextField)
        if props.focusRequested {
          tf.focus()
        }
      }
    }

    private func applyCanvasDrawing(
      _ canvas: NativeAPI.CanvasView,
      kind: NativeNodeKind,
      props: NativeNodeProps,
      frame: CrossSwiftUIRuntime.Rect?
    ) {
      canvas.clearDrawing()
      let w = max(0, frame?.width ?? 0)
      let h = max(0, frame?.height ?? 0)

      if !props.pathCommands.isEmpty {
        let cmds = Self.decodePathCommands(props.pathCommands)
        canvas.setPath(cmds, evenOdd: props.pathFillRule == 0)
      } else if w > 0 && h > 0 {
        let rectPath = Path(
          roundedRect: CGRect(x: 0, y: 0, width: w, height: h),
          cornerRadius: props.cornerRadius
        )
        canvas.setPath(Self.decodePathCommands(rectPath.commands), evenOdd: false)
      }

      if let grad = props.gradient, !grad.colors.isEmpty {
        let stops = Self.nativeGradientStops(grad)
        switch grad.kind {
        case .linear:
          canvas.setLinearGradient(
            NativeAPI.Point(x: Double(grad.start.x) * w, y: Double(grad.start.y) * h),
            end: NativeAPI.Point(x: Double(grad.end.x) * w, y: Double(grad.end.y) * h),
            stops: stops
          )
        case .radial:
          canvas.setRadialGradient(
            NativeAPI.Point(x: Double(grad.start.x) * w, y: Double(grad.start.y) * h),
            startRadius: grad.startRadius,
            endRadius: grad.endRadius > 0 ? grad.endRadius : max(w, h) * 0.5,
            stops: stops
          )
        case .angular:
          canvas.setAngularGradient(
            NativeAPI.Point(x: Double(grad.start.x) * w, y: Double(grad.start.y) * h),
            startAngleDegrees: grad.startAngle,
            endAngleDegrees: grad.endAngle,
            stops: stops
          )
        }
      } else if let fill = props.background ?? props.foreground {
        canvas.setFillColor(Self.nativeColor(fill))
      } else {
        canvas.clearFill()
      }

      if props.borderWidth > 0, let stroke = props.borderColor {
        canvas.setStroke(Self.nativeColor(stroke), width: props.borderWidth)
      } else {
        canvas.clearStroke()
      }
      _ = kind
    }

    // MARK: - Native control intrinsic measurement

    private func measureNativeControlIntrinsicSize(
      _ request: ControlMeasureRequest
    ) -> CrossSwiftUIRuntime.Size? {
      switch request.kind {
      case .toggle:
        if let cached = intrinsicChromeCache[.toggle] {
          return request.label.isEmpty ? cached : nil
        }
        guard let toggle = NativeAPI.Toggle.create(false) else { return nil }
        defer { toggle.dispose() }
        let s = toggle.intrinsicSize
        guard s.width > 0 && s.height > 0 else { return nil }
        let size = CrossSwiftUIRuntime.Size(width: s.width, height: s.height)
        intrinsicChromeCache[.toggle] = size
        return request.label.isEmpty ? size : nil

      case .checkbox:
        guard let cb = NativeAPI.Checkbox.create(request.label, isChecked: false) else { return nil }
        defer { cb.dispose() }
        let s = cb.intrinsicSize
        guard s.width > 0 && s.height > 0 else { return nil }
        return CrossSwiftUIRuntime.Size(width: s.width, height: s.height)

      case .slider:
        if let cached = intrinsicChromeCache[.slider] {
          return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? cached.width, height: cached.height)
        }
        guard let slider = NativeAPI.Slider.create(0, maxValue: 1, value: 0.5) else { return nil }
        defer { slider.dispose() }
        let s = slider.intrinsicSize
        guard s.height > 0 else { return nil }
        let size = CrossSwiftUIRuntime.Size(width: max(120, s.width), height: s.height)
        intrinsicChromeCache[.slider] = size
        return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? size.width, height: size.height)

      case .progressIndicator:
        if let cached = intrinsicChromeCache[.progressIndicator] {
          return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? cached.width, height: cached.height)
        }
        guard let bar = NativeAPI.ProgressBar.create(0.5) else { return nil }
        defer { bar.dispose() }
        let s = bar.intrinsicSize
        guard s.height > 0 else { return nil }
        let size = CrossSwiftUIRuntime.Size(width: max(120, s.width), height: s.height)
        intrinsicChromeCache[.progressIndicator] = size
        return CrossSwiftUIRuntime.Size(width: request.maxWidth ?? size.width, height: size.height)

      case .button where !request.isPlain:
        guard let btn = NativeAPI.Button.create(request.label) else { return nil }
        defer { btn.dispose() }
        if let font = request.font {
          btn.setFontFamily(font.family.isEmpty ? nil : font.family)
          btn.setFontSize(Double(font.size))
          btn.setFontWeight(CInt(font.weight.value.rounded()))
        }
        let s = btn.intrinsicSize
        guard s.width > 0 && s.height > 0 else { return nil }
        return CrossSwiftUIRuntime.Size(width: s.width, height: s.height)

      case .picker:
        guard let picker = NativeAPI.Picker.create() else { return nil }
        defer { picker.dispose() }
        let sample = request.label.isEmpty ? request.placeholder : request.label
        if !sample.isEmpty {
          picker.setItems([sample])
          picker.setSelectedIndex(0)
        }
        let s = picker.intrinsicSize
        guard s.width > 0 && s.height > 0 else { return nil }
        return CrossSwiftUIRuntime.Size(width: s.width, height: s.height)

      default:
        return nil
      }
    }

    // MARK: - Conversion helpers

    private static func loadNativeImage(props: NativeNodeProps) -> NativeAPI.Image? {
      if let data = props.imageData, !data.isEmpty {
        return NativeAPI.Image.fromBase64(data.base64EncodedString())
      }
      if props.imagePath.hasPrefix("data:"),
        let comma = props.imagePath.firstIndex(of: ",")
      {
        let payload = String(props.imagePath[props.imagePath.index(after: comma)...])
        if !payload.isEmpty {
          return NativeAPI.Image.fromBase64(payload)
        }
      }
      if !props.imagePath.isEmpty {
        return NativeAPI.Image.fromFile(props.imagePath)
      }
      return nil
    }

    private static func aspectFitRect(
      natural: CrossSwiftUIRuntime.Size,
      inside container: CrossSwiftUIRuntime.Rect
    ) -> CrossSwiftUIRuntime.Rect {
      guard natural.width > 0 && natural.height > 0 && container.width > 0 && container.height > 0
      else {
        return container
      }
      let scale = min(container.width / natural.width, container.height / natural.height)
      let w = natural.width * scale
      let h = natural.height * scale
      return CrossSwiftUIRuntime.Rect(
        x: container.origin.x + (container.width - w) * 0.5,
        y: container.origin.y + (container.height - h) * 0.5,
        width: w,
        height: h
      )
    }

    private static func nativeColor(_ color: CrossSwiftUIRuntime.Color) -> NativeAPI.Color {
      func byte(_ v: Double) -> UInt8 {
        UInt8(max(0, min(255, (v * 255.0).rounded())))
      }
      return NativeAPI.Color(
        r: byte(color.red),
        g: byte(color.green),
        b: byte(color.blue),
        a: byte(color.opacity)
      )
    }

    private static func nativeTextAlignment(
      _ alignment: CrossSwiftUIRuntime.TextAlignment
    ) -> NativeAPI.TextAlignment {
      switch alignment {
      case .leading: return .start
      case .center: return .center
      case .trailing: return .end
      }
    }

    private static func nativeGradientStops(_ grad: LinearGradient.Data) -> [NativeAPI.GradientStop] {
      let count = grad.colors.count
      guard count > 0 else { return [] }
      return grad.colors.enumerated().map { idx, color in
        let location: Double
        if idx < grad.locations.count {
          location = grad.locations[idx]
        } else if count == 1 {
          location = 0.0
        } else {
          location = Double(idx) / Double(count - 1)
        }
        return NativeAPI.GradientStop(color: nativeColor(color), location: location)
      }
    }

    private static func decodePathCommands(_ raw: [Double]) -> [NativeAPI.PathCommand] {
      var result: [NativeAPI.PathCommand] = []
      var i = 0
      while i < raw.count {
        let op = Int(raw[i])
        switch op {
        case 0, 1:
          guard i + 2 < raw.count else { return result }
          result.append(
            NativeAPI.PathCommand(
              op: CInt(op),
              x1: raw[i + 1],
              y1: raw[i + 2],
              x2: 0,
              y2: 0,
              x3: 0,
              y3: 0
            )
          )
          i += 3
        case 2:
          guard i + 6 < raw.count else { return result }
          result.append(
            NativeAPI.PathCommand(
              op: 2,
              x1: raw[i + 1],
              y1: raw[i + 2],
              x2: raw[i + 3],
              y2: raw[i + 4],
              x3: raw[i + 5],
              y3: raw[i + 6]
            )
          )
          i += 7
        case 3:
          result.append(NativeAPI.PathCommand(op: 3, x1: 0, y1: 0, x2: 0, y2: 0, x3: 0, y3: 0))
          i += 1
        default:
          return result
        }
      }
      return result
    }
  }
#endif
