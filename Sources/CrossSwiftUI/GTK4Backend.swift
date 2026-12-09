#if os(Linux) && !CROSS_SWIFTUI_HARMONY
  import CGTK4
  import CSwiftUIGTK4
  import Foundation
  import NativeAPI
  import SwiftUIRuntime

  /// Pure-native GTK 4 backend backed by `GtkWindow`, `GtkBox`, `GtkOverlay`,
  /// `GtkScrolledWindow`, `GtkListView` / `GtkGridView` (O(1) `GListModel` +
  /// `GtkSignalListItemFactory` zero-churn row recycling), `GtkCssProvider`,
  /// and anti-aliased Cairo vector path rendering.
  ///
  /// - Mirrors `WinUIBackend` over the retained `NativeRenderer` / `NativeTreeSession` engine.
  /// - Runs in-process via `libCrossSwiftUIGTK4.so` when no GTK 2/3 symbols exist in the process,
  ///   or transparently via `CrossSwiftUIGTK4Host` over `AF_UNIX` when an external library loads
  ///   GTK 2/3 symbols (since GTK 4 forbids GTK 2/3 symbols in the same process).
  @MainActor
  public final class GTK4Backend: NativeNodeBackend {
    public static var isAvailable: Bool {
      sui_gtk4_is_available() != 0
    }

    public static var lastError: String {
      guard let cstr = sui_gtk4_last_error() else { return "" }
      return String(cString: cstr)
    }

    public static func bootstrap() -> Bool {
      sui_gtk4_bootstrap() != 0
    }

    public var onTap: ((NativeNodeID) -> Void)?
    public var onDoubleTap: ((NativeNodeID) -> Void)?
    public var onHover: ((NativeNodeID, Bool) -> Void)?
    public var onSecondaryTap: ((NativeNodeID, SwiftUIRuntime.Point) -> Void)?
    public var onDrag: ((NativeNodeID, Int, SwiftUIRuntime.Point, SwiftUIRuntime.Point) -> Void)?
    public var onNodeSizeChanged: ((NativeNodeID, SwiftUIRuntime.Size) -> Void)?
    public var onTextChanged: ((NativeNodeID, String) -> Void)?
    public var onBoolChanged: ((NativeNodeID, Bool) -> Void)?
    public var onDoubleChanged: ((NativeNodeID, Double) -> Void)?
    public var onIntChanged: ((NativeNodeID, Int) -> Void)?
    public var onScrollGeometryChanged: ((NativeNodeID, SwiftUIRuntime.Point, SwiftUIRuntime.Size, SwiftUIRuntime.Size) -> Void)?
    public var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)?
    public var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onPreKeyDown: ((UInt32, EventModifiers) -> Bool)?
    private final class WeakBox {
      weak var value: GTK4Backend?
      init(_ value: GTK4Backend) { self.value = value }
    }

    private static var hostsByWindowId: [WindowId: WeakBox] = [:]
    public static weak var primaryHost: GTK4Backend?

    public static func host(for windowId: WindowId) -> GTK4Backend? {
      hostsByWindowId[windowId]?.value
    }

    public var onResize: ((SwiftUIRuntime.Size) -> Void)?
    public var onClose: (() -> Void)?
    public var onWindowStateChanged: ((Bool, Bool, Bool) -> Void)?

    public private(set) var isMaximized = false
    public private(set) var isFullScreen = false
    public private(set) var isFocused = true

    public var environmentTransform: ((inout EnvironmentValues) -> Void)?
    private lazy var baseHostingEnvironment: EnvironmentValues = {
      var env = window.map { EnvironmentValues.hosting($0) } ?? EnvironmentValues()
      env.usesNativeVirtualization = true
      env.usesNativeScroll = true
      return env
    }()
    public var environment: EnvironmentValues {
      var env = baseHostingEnvironment
      environmentTransform?(&env)
      return env
    }

    public var isInProcess: Bool {
      guard let host else { return false }
      return sui_gtk4_host_is_in_process(host) != 0
    }

    private let window: NativeAPI.Window?
    private var host: OpaquePointer?
    private var ioChannel: UnsafeMutablePointer<GIOChannel>?
    private var ioWatchSource: UInt32 = 0
    private var renderIdleSource: UInt32 = 0
    private var pendingRender: (() -> Void)?
    private var hostedMounts: [NativeNodeID: any _HostedViewMount] = [:]

    public convenience init?(window: NativeAPI.Window) {
      let size = window.contentSize
      let w = size.width > 1 ? size.width : 800
      let h = size.height > 1 ? size.height : 600
      self.init(
        window: window,
        title: window.title ?? "CrossSwiftUI",
        size: SwiftUIRuntime.Size(width: w, height: h),
        frameless: false
      )
    }

    public init?(
      window: NativeAPI.Window?,
      title: String = "CrossSwiftUI",
      size: SwiftUIRuntime.Size = SwiftUIRuntime.Size(width: 800, height: 600),
      frameless: Bool = false
    ) {
      guard Self.bootstrap() else { return nil }
      self.window = window

      let context = Unmanaged.passUnretained(self).toOpaque()
      var callbacks = SuiGTK4Callbacks(
        on_tap: { ctx, nodeID in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onTap?(NativeNodeID(rawValue: nodeID))
          }
        },
        on_double_tap: { ctx, nodeID in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onDoubleTap?(NativeNodeID(rawValue: nodeID))
          }
        },
        on_hover: { ctx, nodeID, hovered in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onHover?(NativeNodeID(rawValue: nodeID), hovered != 0)
          }
        },
        on_secondary_tap: { ctx, nodeID, x, y in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onSecondaryTap?(
              NativeNodeID(rawValue: nodeID),
              SwiftUIRuntime.Point(x: x, y: y)
            )
          }
        },
        on_drag: { ctx, nodeID, phase, sx, sy, cx, cy in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onDrag?(
              NativeNodeID(rawValue: nodeID),
              Int(phase),
              SwiftUIRuntime.Point(x: sx, y: sy),
              SwiftUIRuntime.Point(x: cx, y: cy)
            )
          }
        },
        on_node_size_changed: { ctx, nodeID, w, h in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onNodeSizeChanged?(
              NativeNodeID(rawValue: nodeID),
              SwiftUIRuntime.Size(width: w, height: h)
            )
          }
        },
        on_text_changed: { ctx, nodeID, cText in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          let text = cText.map { String(cString: $0) } ?? ""
          MainActor.assumeIsolated {
            backend.onTextChanged?(NativeNodeID(rawValue: nodeID), text)
          }
        },
        on_bool_changed: { ctx, nodeID, value in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onBoolChanged?(NativeNodeID(rawValue: nodeID), value != 0)
          }
        },
        on_double_changed: { ctx, nodeID, value in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onDoubleChanged?(NativeNodeID(rawValue: nodeID), value)
          }
        },
        on_int_changed: { ctx, nodeID, value in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onIntChanged?(NativeNodeID(rawValue: nodeID), Int(value))
          }
        },
        on_bind_row: { ctx, listID, slotID, rowIndex in
          guard let ctx else { return 0 }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          return MainActor.assumeIsolated {
            backend.onBindVirtualRow?(
              NativeNodeID(rawValue: listID),
              slotID,
              Int(rowIndex)
            )?.rawValue ?? 0
          }
        },
        on_recycle_row: { ctx, listID, slotID in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onRecycleVirtualRow?(NativeNodeID(rawValue: listID), slotID)
          }
        },
        on_teardown_row: { ctx, listID, slotID in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onTeardownVirtualRow?(NativeNodeID(rawValue: listID), slotID)
          }
        },
        on_key_down: { ctx, keyval, modBits in
          guard let ctx else { return 0 }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          var mods: EventModifiers = []
          if (modBits & 1) != 0 { mods.insert(.shift) }
          if (modBits & 2) != 0 { mods.insert(.control) }
          if (modBits & 4) != 0 { mods.insert(.option) }
          if (modBits & 8) != 0 { mods.insert(.command) }
          return MainActor.assumeIsolated {
            (backend.onPreKeyDown?(keyval, mods) ?? false) ? 1 : 0
          }
        },
        on_window_resized: { ctx, w, h in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onResize?(SwiftUIRuntime.Size(width: Double(w), height: Double(h)))
          }
        },
        on_window_closed: { ctx in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onClose?()
          }
        },
        on_window_state_changed: { ctx, isMax, isFs, isFocused in
          guard let ctx else { return }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            let maxBool = isMax != 0
            let fsBool = isFs != 0
            let focusBool = isFocused != 0
            backend.isMaximized = maxBool
            backend.isFullScreen = fsBool
            backend.isFocused = focusBool
            backend.onWindowStateChanged?(maxBool, fsBool, focusBool)
          }
        }
      )

      let hint = window?.nativeObject
      let w = Int32(max(1, size.width.rounded()))
      let h = Int32(max(1, size.height.rounded()))
      let created: OpaquePointer? = title.withCString { cTitle in
        sui_gtk4_host_create(hint, cTitle, w, h, frameless ? 1 : 0, &callbacks, context)
      }
      guard let created else {
        return nil
      }
      self.host = created
      if let window {
        Self.hostsByWindowId[window.id] = WeakBox(self)
      }
      if Self.primaryHost == nil {
        Self.primaryHost = self
      }
      installEventWatch()
    }

    deinit {
      if renderIdleSource != 0 {
        g_source_remove(renderIdleSource)
        renderIdleSource = 0
      }
      if ioWatchSource != 0 {
        g_source_remove(ioWatchSource)
        ioWatchSource = 0
      }
      if let ioChannel {
        g_io_channel_unref(ioChannel)
        self.ioChannel = nil
      }
      for mount in hostedMounts.values {
        mount.dismantle()
      }
      hostedMounts.removeAll()
      if let host {
        sui_gtk4_host_destroy(host)
        self.host = nil
      }
    }

    private func installEventWatch() {
      guard let host else { return }
      let fd = sui_gtk4_host_get_fd(host)
      guard fd >= 0 else { return }
      guard let channel = g_io_channel_unix_new(fd) else { return }
      self.ioChannel = channel
      let context = Unmanaged.passUnretained(self).toOpaque()
      let watchCb: GIOFunc = { _, cond, data in
        guard let data else { return 0 }
        let backend = Unmanaged<GTK4Backend>.fromOpaque(data).takeUnretainedValue()
        return MainActor.assumeIsolated {
          if (cond.rawValue & (G_IO_HUP.rawValue | G_IO_ERR.rawValue | G_IO_NVAL.rawValue)) != 0 {
            backend.ioWatchSource = 0
            backend.onClose?()
            return 0
          }
          let rc = backend.pollEvents(timeoutMs: 0)
          if rc < 0 {
            backend.ioWatchSource = 0
            backend.onClose?()
            return 0
          }
          return 1
        }
      }
      let cond = GIOCondition(rawValue: G_IO_IN.rawValue | G_IO_HUP.rawValue | G_IO_ERR.rawValue)
      ioWatchSource = g_io_add_watch(channel, cond, watchCb, context)
    }

    public func setTitle(_ title: String) {
      guard let host else { return }
      title.withCString { sui_gtk4_host_set_title(host, $0) }
    }

    public func resize(width: Double, height: Double) {
      guard let host else { return }
      sui_gtk4_host_resize(host, Int32(max(1, width.rounded())), Int32(max(1, height.rounded())))
    }

    public func show() {
      guard let host else { return }
      sui_gtk4_host_show(host)
    }

    public func hide() {
      guard let host else { return }
      sui_gtk4_host_hide(host)
    }

    public func setFrameless(_ frameless: Bool) {
      guard let host else { return }
      sui_gtk4_host_set_frameless(host, frameless ? 1 : 0)
    }

    public func setMinimumSize(width: Double, height: Double) {
      guard let host else { return }
      sui_gtk4_host_set_min_size(
        host,
        Int32(max(0, width.rounded())),
        Int32(max(0, height.rounded()))
      )
    }

    public func minimize() {
      guard let host else { return }
      sui_gtk4_host_minimize(host)
    }

    public func setMaximized(_ maximized: Bool) {
      guard let host else { return }
      sui_gtk4_host_set_maximized(host, maximized ? 1 : 0)
    }

    public func toggleMaximize() {
      setMaximized(!isMaximized)
    }

    public func close() {
      guard let host else { return }
      sui_gtk4_host_close(host)
    }

    public func startDragging() {
      guard let host else { return }
      sui_gtk4_host_start_dragging(host)
    }

    @discardableResult
    public func pollEvents(timeoutMs: Int32 = 0) -> Int32 {
      guard let host else { return 0 }
      return sui_gtk4_host_poll(host, timeoutMs)
    }

    @discardableResult
    public func sync(settleFrames: Int32 = 1, timeoutMs: Int32 = 2000) -> Bool {
      guard let host else { return false }
      return sui_gtk4_host_sync(host, settleFrames, timeoutMs) != 0
    }

    public func scrollToOffset(
      scrollNodeID: NativeNodeID,
      x: Double,
      y: Double,
      animated: Bool = false
    ) {
      guard let host else { return }
      sui_gtk4_scroll_to_offset(host, scrollNodeID.rawValue, x, y, animated ? 1 : 0)
    }

    public func requestRender(_ render: @escaping () -> Void) -> Bool {
      pendingRender = render
      guard renderIdleSource == 0 else { return true }
      let context = Unmanaged.passUnretained(self).toOpaque()
      renderIdleSource = g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE,
        { data in
          guard let data else { return 0 }
          let backend = Unmanaged<GTK4Backend>.fromOpaque(data).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.renderIdleSource = 0
            let fn = backend.pendingRender
            backend.pendingRender = nil
            fn?()
          }
          return 0
        },
        context,
        nil
      )
      return true
    }

    public func setColorScheme(_ scheme: ColorScheme?) {
      guard let host else { return }
      let mode: Int32
      switch scheme {
      case .none: mode = -1
      case .light: mode = 0
      case .dark: mode = 1
      }
      sui_gtk4_host_set_theme(host, mode)
    }

    public func setBackgroundColor(_ color: SwiftUIRuntime.Color?) {
      guard let host else { return }
      if let color {
        sui_gtk4_host_set_background(host, 1, packARGB(color))
      } else {
        sui_gtk4_host_set_background(host, 0, 0)
      }
    }

    public func syncHostedView(id: NativeNodeID, adapter: AnyObject?) {
      guard let adapter else {
        if let existing = hostedMounts.removeValue(forKey: id) {
          existing.dismantle()
        }
        return
      }
      guard let bridge = adapter as? _HostedViewBackendBridge else { return }
      if let existing = hostedMounts[id] {
        bridge.updateMount(existing, frame: .zero)
      } else {
        let (mount, _) = bridge.createMount(frame: .zero)
        hostedMounts[id] = mount
      }
      if let host, let mat = bridge.materialSurface() {
        var props = NativeNodeProps()
        props.background = mat.fillColor
        props.borderColor = mat.borderColor
        props.borderWidth = 1
        props.cornerRadius = mat.cornerRadius
        props.fillWidth = true
        props.fillHeight = true
        applyProps(
          host: host,
          id: id.rawValue,
          changed: [.background, .border, .cornerRadius, .size],
          props: props
        )
        sui_gtk4_host_commit(host)
      }
    }

    private static let defaultProps = NativeNodeProps()

    public func apply(_ mutations: [NativeMutation]) {
      guard let host, !mutations.isEmpty else { return }
      for mutation in mutations {
        switch mutation {
        case .create(let id, let kind, let props):
          sui_gtk4_node_create(host, id.rawValue, kind.rawValue)
          var initialMask = props.changedFields(from: Self.defaultProps)
          switch kind {
          case .slider, .progress:
            initialMask.insert(.controlValue)
          case .virtualList:
            initialMask.insert(.virtualList)
          default:
            break
          }
          if !initialMask.isEmpty {
            applyProps(host: host, id: id.rawValue, changed: initialMask, props: props)
          }
        case .insert(let id, let parent, let index):
          sui_gtk4_node_insert(host, parent?.rawValue ?? 0, id.rawValue, Int32(index))
        case .move(let id, let parent, let index):
          sui_gtk4_node_move(host, parent?.rawValue ?? 0, id.rawValue, Int32(index))
        case .remove(let id):
          sui_gtk4_node_remove(host, id.rawValue)
        case .updateProps(let id, let changed, let props):
          applyProps(host: host, id: id.rawValue, changed: changed, props: props)
        case .setRoot(let id):
          sui_gtk4_host_set_root(host, id.rawValue)
        case .scrollToItem(let listID, let index):
          sui_gtk4_virtual_list_scroll_to(host, listID.rawValue, Int32(index))
        }
      }
      sui_gtk4_host_commit(host)
    }

    private func applyProps(
      host: OpaquePointer,
      id: UInt32,
      changed: NativePropFields,
      props: NativeNodeProps
    ) {
      let needsText = !changed.isDisjoint(with: [.text, .placeholder, .textFieldFlags])
      let needsPlaceholder = !changed.isDisjoint(with: [.placeholder, .textFieldFlags])
      let needsFont = changed.contains(.font)
      let needsImage = changed.contains(.image)
      let needsA11y = changed.contains(.accessibility)
      let needsPicker = changed.contains(.pickerItems)
      let needsGradient = !changed.isDisjoint(with: [.background, .gradient])
      let needsPath = changed.contains(.path)

      let text = needsText ? props.text : ""
      let placeholder = needsPlaceholder ? props.placeholder : ""
      let fontFamily = needsFont ? (props.font?.family ?? "") : ""
      let imagePath = needsImage ? props.imagePath : ""
      let a11yLabel = needsA11y ? props.accessibilityLabel : ""
      let tooltip = needsA11y ? props.tooltip : ""
      let pickerJoined = needsPicker ? props.pickerItems.joined(separator: "\n") : ""
      let gradColors: [UInt32] = needsGradient ? (props.gradient?.colors.map(packARGB) ?? []) : []
      let gradLocations: [Double] = needsGradient ? (props.gradient?.locations ?? []) : []
      let pathCmds = needsPath ? props.pathCommands : []

      text.withCString { cText in
        placeholder.withCString { cPlaceholder in
          fontFamily.withCString { cFontFamily in
            imagePath.withCString { cImagePath in
              a11yLabel.withCString { cA11y in
                tooltip.withCString { cTooltip in
                  pickerJoined.withCString { cPickerItems in
                    gradColors.withUnsafeBufferPointer { cGradColors in
                      gradLocations.withUnsafeBufferPointer { cGradLocs in
                        pathCmds.withUnsafeBufferPointer { cPathCmds in
                          var raw = SuiGTK4NodeProps()
                          raw.text = cText
                          raw.placeholder = cPlaceholder
                          raw.font_family = cFontFamily
                          raw.font_size = Double(props.font?.size ?? 0)
                          raw.font_weight = Int32((props.font?.weight.value ?? 400).rounded())
                          raw.text_alignment = mapTextAlignment(props.textAlignment)
                          raw.line_limit = Int32(props.lineLimit ?? 0)
                          raw.multiline = props.multiline ? 1 : 0
                          raw.secure = props.secure ? 1 : 0
                          raw.plain_text_field = props.plainTextField ? 1 : 0
                          raw.focus_requested = props.focusRequested ? 1 : 0
                          raw.is_styled_button = props.isStyledButton ? 1 : 0

                          if let fg = props.foreground {
                            raw.has_foreground = 1
                            raw.foreground_argb = packARGB(fg)
                          }
                          if let bg = props.background {
                            raw.has_background = 1
                            raw.background_argb = packARGB(bg)
                          }
                          if let bc = props.borderColor, props.borderWidth > 0 {
                            raw.has_border = 1
                            raw.border_argb = packARGB(bc)
                            raw.border_width = props.borderWidth
                          }
                          raw.corner_radius = props.cornerRadius
                          raw.opacity = props.opacity
                          raw.visible = props.visible ? 1 : 0
                          raw.enabled = props.enabled ? 1 : 0
                          raw.hit_testing = props.hitTesting ? 1 : 0
                          raw.clipped = props.clipped ? 1 : 0

                          if let sc = props.shadowColor, props.shadowRadius > 0 {
                            raw.has_shadow = 1
                            raw.shadow_argb = packARGB(sc)
                            raw.shadow_radius = props.shadowRadius
                            raw.shadow_offset_x = props.shadowOffsetX
                            raw.shadow_offset_y = props.shadowOffsetY
                          }

                          raw.pad_top = props.padding.top
                          raw.pad_leading = props.padding.leading
                          raw.pad_bottom = props.padding.bottom
                          raw.pad_trailing = props.padding.trailing
                          raw.margin_top = props.margin.top
                          raw.margin_leading = props.margin.leading
                          raw.margin_bottom = props.margin.bottom
                          raw.margin_trailing = props.margin.trailing

                          raw.width = props.width ?? -1
                          raw.height = props.height ?? -1
                          raw.min_width = props.minWidth ?? -1
                          raw.min_height = props.minHeight ?? -1
                          raw.max_width = props.maxWidth ?? -1
                          raw.max_height = props.maxHeight ?? -1
                          raw.fill_width = props.fillWidth ? 1 : 0
                          raw.fill_height = props.fillHeight ? 1 : 0

                          raw.spacing = props.spacing
                          raw.horizontal_alignment = mapHAlign(props.horizontalAlignment)
                          raw.vertical_alignment = mapVAlign(props.verticalAlignment)
                          raw.offset_x = props.offsetX
                          raw.offset_y = props.offsetY
                          raw.flex = props.flex
                          raw.spacer_min_length = props.spacerMinLength

                          var axes: Int32 = 0
                          if props.scrollAxes.contains(.horizontal) { axes |= 1 }
                          if props.scrollAxes.contains(.vertical) { axes |= 2 }
                          raw.scroll_axes = axes
                          raw.shows_scroll_indicators = props.showsScrollIndicators ? 1 : 0

                          raw.bool_value = props.boolValue ? 1 : 0
                          raw.double_value = props.doubleValue
                          raw.min_value = props.minValue
                          raw.max_value = props.maxValue
                          raw.step_value = props.stepValue
                          raw.is_indeterminate = props.isIndeterminate ? 1 : 0

                          raw.image_path = cImagePath
                          raw.aspect_fit = props.aspectFit ? 1 : 0

                          raw.virtual_list_count = Int32(props.virtualListCount)
                          raw.virtual_list_axis = props.virtualListAxis == .horizontal ? 0 : 1
                          raw.virtual_list_spacing = props.virtualListSpacing
                          raw.virtual_list_grid_lanes = Int32(props.virtualListGridLanes)
                          raw.virtual_list_revision = props.virtualListRevision

                          raw.accessibility_label = cA11y
                          raw.tooltip = cTooltip
                          raw.has_tap_action = props.hasTapAction ? 1 : 0
                          raw.has_double_tap_action = props.hasDoubleTapAction ? 1 : 0
                          raw.has_hover_action = props.hasHoverAction ? 1 : 0
                          raw.has_secondary_action = props.hasSecondaryAction ? 1 : 0
                          raw.has_drag_action = props.hasDragAction ? 1 : 0
                          raw.reports_size = props.reportsSize ? 1 : 0
                          raw.has_text_action = props.hasTextAction ? 1 : 0
                          raw.has_bool_action = props.hasBoolAction ? 1 : 0
                          raw.has_double_action = props.hasDoubleAction ? 1 : 0
                          raw.has_int_action = props.hasIntAction ? 1 : 0
                          switch props.colorSchemeOverride {
                          case .none: raw.color_scheme = -1
                          case .light: raw.color_scheme = 0
                          case .dark: raw.color_scheme = 1
                          }

                          raw.picker_items_utf8 = cPickerItems
                          raw.picker_selected_index = Int32(props.selectedIndex)

                          if let grad = props.gradient, !gradColors.isEmpty {
                            raw.has_gradient = 1
                            raw.grad_start_x = grad.start.x
                            raw.grad_start_y = grad.start.y
                            raw.grad_end_x = grad.end.x
                            raw.grad_end_y = grad.end.y
                            raw.grad_colors_argb = cGradColors.baseAddress
                            raw.grad_locations =
                              gradLocations.count == gradColors.count ? cGradLocs.baseAddress : nil
                            raw.grad_stop_count = Int32(gradColors.count)
                          }

                          raw.path_commands = cPathCmds.baseAddress
                          raw.path_command_count = Int32(pathCmds.count)
                          raw.path_fill_rule = Int32(props.pathFillRule)
                          raw.non_sizing_layer = props.nonSizingLayer ? 1 : 0
                          raw.popup_anchor_id = props.popupAnchorID?.rawValue ?? 0
                          raw.popup_style = Int32(props.popupStyle)
                          raw.popup_edge = Int32(props.popupEdge)
                          raw.has_popup_point = props.hasPopupPoint ? 1 : 0
                          raw.popup_point_x = props.popupPointX
                          raw.popup_point_y = props.popupPointY

                          sui_gtk4_node_apply_props(host, id, changed.rawValue, &raw)
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    private func packARGB(_ c: SwiftUIRuntime.Color) -> UInt32 { c.argb }

    private func mapTextAlignment(_ align: SwiftUIRuntime.TextAlignment) -> Int32 {
      switch align {
      case .leading: return 0
      case .center: return 1
      case .trailing: return 2
      }
    }

    private func mapHAlign(_ align: HorizontalAlignment) -> Int32 {
      if align == .leading { return 0 }
      if align == .trailing { return 2 }
      return 1
    }

    private func mapVAlign(_ align: VerticalAlignment) -> Int32 {
      if align == .top { return 0 }
      if align == .bottom { return 2 }
      return 1
    }
  }
#endif
