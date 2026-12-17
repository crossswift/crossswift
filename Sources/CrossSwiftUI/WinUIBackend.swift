#if os(Windows)
  import CAppKitWindows
  import CSwiftUIWinUI
  import Foundation
  import NativeAPI
  import SwiftUIRuntime

  /// Pure-native WinUI 3 backend hosted inside a `NativeAPI.Window` via
  /// `DesktopWindowXamlSource` (XAML Islands) and `ItemsRepeater`.
  ///
  /// - Scrolling and animations run natively on Windows' DirectComposition thread.
  /// - `LazyVStack`/`LazyHStack`/`LazyVGrid`/`LazyHGrid` pull visible rows through
  ///   `ItemsRepeater` with zero-churn native control recycling.
  /// - No per-control Win32 `HWND`s, no GDI+ software rasterization, no fake
  ///   transparent `EDIT` hacks.
  @MainActor
  public final class WinUIBackend: NativeNodeBackend {
    /// Ensures NativeAPI's early Per-Monitor V2 DPI setup has run before any
    /// standalone HWNDs are created outside `Application`.
    public static func prepareApplication() {
      _ = NativeAPI.Application.shared.isRunning()
    }

    public static func setApplicationIdentifier(_ identifier: String) {
      cak_set_application_identifier(identifier)
    }

    public static var isAvailable: Bool {
      sui_winui_is_available() != 0
    }

    public static var lastError: String {
      guard let cstr = sui_winui_last_error() else { return "" }
      return String(cString: cstr)
    }

    public static func bootstrap() -> Bool {
      sui_winui_bootstrap() != 0
    }

    public var onTap: ((NativeNodeID) -> Void)?
    public var onDoubleTap: ((NativeNodeID) -> Void)?
    public var onLinkTap: ((NativeNodeID, Int) -> Void)?
    public var onHover: ((NativeNodeID, Bool) -> Void)?
    public var onSecondaryTap: ((NativeNodeID, SwiftUIRuntime.Point) -> Void)?
    public var onDrag: ((NativeNodeID, Int, SwiftUIRuntime.Point, SwiftUIRuntime.Point) -> Void)?
    public var onNodeSizeChanged: ((NativeNodeID, SwiftUIRuntime.Size) -> Void)?
    public var onNodeFrameChanged: ((NativeNodeID, CGRect) -> Void)?
    public var onTextChanged: ((NativeNodeID, String) -> Void)?
    public var onBoolChanged: ((NativeNodeID, Bool) -> Void)?
    public var onDoubleChanged: ((NativeNodeID, Double) -> Void)?
    public var onIntChanged: ((NativeNodeID, Int) -> Void)?
    public var onScrollGeometryChanged: ((NativeNodeID, SwiftUIRuntime.Point, SwiftUIRuntime.Size, SwiftUIRuntime.Size) -> Void)?
    public var onBindVirtualRow: ((NativeNodeID, UInt64, Int) -> NativeNodeID?)?
    public var onRecycleVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onTeardownVirtualRow: ((NativeNodeID, UInt64) -> Void)?
    public var onPreKeyDown: ((Int, EventModifiers) -> Bool)?
    public var onResize: ((SwiftUIRuntime.Size) -> Void)?

    public var environmentTransform: ((inout EnvironmentValues) -> Void)?
    private lazy var baseHostingEnvironment: EnvironmentValues = {
      var env = EnvironmentValues.hosting(window)
      env.usesNativeVirtualization = true
      env.usesNativeScroll = true
      env.usesNativeMenuPicker = false
      env.usesNativeDefaultButton = false
      return env
    }()
    public var environment: EnvironmentValues {
      var env = baseHostingEnvironment
      environmentTransform?(&env)
      return env
    }

    private let window: NativeAPI.Window
    private let contentView: NativeAPI.View
    private var host: OpaquePointer?
    private var contentListener: ListenerId?
    private var pendingRender: (() -> Void)?
    private var hostedMounts: [NativeNodeID: any _HostedViewMount] = [:]

    public convenience init?(window: NativeAPI.Window) {
      guard let content = window.contentView else { return nil }
      self.init(view: content, window: window, isWindowContent: true)
    }

    public init?(view: NativeAPI.View, window: NativeAPI.Window, isWindowContent: Bool = true) {
      guard Self.bootstrap() else { return nil }
      let hwnd = isWindowContent
        ? (window.nativeObject ?? view.nativeObject)
        : view.nativeObject
      guard let hwnd else {
        return nil
      }

      self.window = window
      self.contentView = view

      let context = Unmanaged.passUnretained(self).toOpaque()
      var callbacks = SuiWinUICallbacks(
        on_tap: { ctx, nodeID in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onTap?(NativeNodeID(rawValue: nodeID))
          }
        },
        on_hover: { ctx, nodeID, hovered in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onHover?(NativeNodeID(rawValue: nodeID), hovered != 0)
          }
        },
        on_text_changed: { ctx, nodeID, cText in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          let text = cText.map { String(cString: $0) } ?? ""
          MainActor.assumeIsolated {
            backend.onTextChanged?(NativeNodeID(rawValue: nodeID), text)
          }
        },
        on_bool_changed: { ctx, nodeID, value in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onBoolChanged?(NativeNodeID(rawValue: nodeID), value != 0)
          }
        },
        on_double_changed: { ctx, nodeID, value in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onDoubleChanged?(NativeNodeID(rawValue: nodeID), value)
          }
        },
        on_int_changed: { ctx, nodeID, value in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onIntChanged?(NativeNodeID(rawValue: nodeID), Int(value))
          }
        },
        on_bind_row: { ctx, listID, slotID, rowIndex in
          guard let ctx else { return 0 }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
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
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onRecycleVirtualRow?(NativeNodeID(rawValue: listID), slotID)
          }
        },
        on_teardown_row: { ctx, listID, slotID in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onTeardownVirtualRow?(NativeNodeID(rawValue: listID), slotID)
          }
        },
        on_key_down: { ctx, vk, modBits in
          guard let ctx else { return 0 }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          var mods: EventModifiers = []
          if (modBits & 1) != 0 { mods.insert(.shift) }
          if (modBits & 2) != 0 { mods.insert(.control) }
          if (modBits & 4) != 0 { mods.insert(.option) }
          if (modBits & 8) != 0 { mods.insert(.command) }
          return MainActor.assumeIsolated {
            (backend.onPreKeyDown?(Int(vk), mods) ?? false) ? 1 : 0
          }
        },
        on_scroll_geometry_changed: { ctx, scrollID, ox, oy, cw, ch, vw, vh in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onScrollGeometryChanged?(
              NativeNodeID(rawValue: scrollID),
              SwiftUIRuntime.Point(x: ox, y: oy),
              SwiftUIRuntime.Size(width: cw, height: ch),
              SwiftUIRuntime.Size(width: vw, height: vh)
            )
          }
        },
        on_secondary_tap: { ctx, nodeID, x, y in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onSecondaryTap?(
              NativeNodeID(rawValue: nodeID),
              SwiftUIRuntime.Point(x: x, y: y)
            )
          }
        },
        on_drag: { ctx, nodeID, phase, sx, sy, cx, cy in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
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
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onNodeSizeChanged?(
              NativeNodeID(rawValue: nodeID),
              SwiftUIRuntime.Size(width: w, height: h)
            )
          }
        },
        on_link_tap: { ctx, nodeID, linkIndex in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onLinkTap?(NativeNodeID(rawValue: nodeID), Int(linkIndex))
          }
        },
        on_double_tap: { ctx, nodeID in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onDoubleTap?(NativeNodeID(rawValue: nodeID))
          }
        },
        on_node_frame_changed: { ctx, nodeID, x, y, w, h in
          guard let ctx else { return }
          let backend = Unmanaged<WinUIBackend>.fromOpaque(ctx).takeUnretainedValue()
          MainActor.assumeIsolated {
            backend.onNodeFrameChanged?(
              NativeNodeID(rawValue: nodeID),
              CGRect(x: x, y: y, width: w, height: h)
            )
          }
        }
      )

      guard let created = sui_winui_host_create(hwnd, &callbacks, context) else {
        return nil
      }
      self.host = created

      self.contentListener = view.addListener { [weak self] event in
        guard let self else { return }
        switch event {
        case .resized(_, let size):
          self.resizeToCurrentContent(fallbackLogical: size)
        case .updating:
          let render = self.pendingRender
          self.pendingRender = nil
          render?()
        default:
          break
        }
      }
    }

    deinit {
      for mount in hostedMounts.values {
        mount.dismantle()
      }
      hostedMounts.removeAll()
      if let contentListener {
        _ = contentView.removeListener(contentListener)
      }
      if let host {
        sui_winui_host_destroy(host)
      }
    }

    public func syncSize() {
      guard let host else { return }
      sui_winui_host_resize(host, 0, 0)
    }

    public func scrollToOffset(scrollNodeID: NativeNodeID, x: Double, y: Double, animated: Bool = false) {
      guard let host else { return }
      sui_winui_scroll_to_offset(host, scrollNodeID.rawValue, x, y, animated ? 1 : 0)
    }

    private func resizeToCurrentContent(fallbackLogical size: NativeAPI.Size) {
      syncSize()
      if size.width > 0 && size.height > 0 {
        onResize?(SwiftUIRuntime.Size(width: size.width, height: size.height))
      }
    }

    public func requestRender(_ render: @escaping () -> Void) -> Bool {
      pendingRender = render
      if contentView.requestUpdate() { return true }
      pendingRender = nil
      return false
    }

    public func setColorScheme(_ scheme: ColorScheme?) {
      guard let host else { return }
      let mode: Int32
      switch scheme {
      case .none: mode = -1
      case .light: mode = 0
      case .dark: mode = 1
      }
      sui_winui_host_set_theme(host, mode)
    }

    public func setBackgroundColor(_ color: SwiftUIRuntime.Color?) {
      guard let host else { return }
      if let color {
        sui_winui_host_set_background(host, 1, packARGB(color))
      } else {
        sui_winui_host_set_background(host, 0, 0)
      }
    }

    public func setContentLayout(offsetX: Double, offsetY: Double, width: Double, height: Double) {
      guard let host else { return }
      sui_winui_host_set_content_layout(host, offsetX, offsetY, width, height)
    }

    public func focusPrimaryInput() {
      guard let host else { return }
      sui_winui_host_focus_primary_input(host)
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
        sui_winui_host_commit(host)
      }
    }

    private static let defaultProps = NativeNodeProps()

    public func apply(_ mutations: [NativeMutation]) {
      guard let host, !mutations.isEmpty else { return }
      for mutation in mutations {
        switch mutation {
        case .create(let id, let kind, let props):
          sui_winui_node_create(host, id.rawValue, kind.rawValue)
          var initialMask = props.changedFields(from: Self.defaultProps)
          switch kind {
          case .textField:
            initialMask.insert(.textFieldFlags)
          case .scrollView:
            initialMask.insert(.scroll)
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
          sui_winui_node_insert(host, parent?.rawValue ?? 0, id.rawValue, Int32(index))
        case .move(let id, let parent, let index):
          sui_winui_node_move(host, parent?.rawValue ?? 0, id.rawValue, Int32(index))
        case .remove(let id):
          sui_winui_node_remove(host, id.rawValue)
        case .updateProps(let id, let changed, let props):
          applyProps(host: host, id: id.rawValue, changed: changed, props: props)
        case .setRoot(let id):
          sui_winui_host_set_root(host, id.rawValue)
        case .scrollToItem(let listID, let index):
          sui_winui_virtual_list_scroll_to(host, listID.rawValue, Int32(index))
        }
      }
      sui_winui_host_commit(host)
    }

    private func applyProps(
      host: OpaquePointer,
      id: UInt32,
      changed: NativePropFields,
      props: NativeNodeProps
    ) {
      let needText = changed.contains(.text) || changed.contains(.font) || changed.contains(.textFieldFlags)
      let text = needText ? props.text : ""
      let placeholder = (changed.contains(.placeholder) || changed.contains(.textFieldFlags)) ? props.placeholder : ""
      let fontFamily = (changed.contains(.font) || changed.contains(.textFieldFlags)) ? (props.font?.family ?? "") : ""
      let imagePath = changed.contains(.image) ? props.imagePath : ""
      let a11yLabel = changed.contains(.accessibility) ? props.accessibilityLabel : ""
      let tooltip = changed.contains(.accessibility) ? props.tooltip : ""
      let pickerJoined = changed.contains(.pickerItems) ? props.pickerItems.joined(separator: "\n") : ""
      let needGrad = !changed.isDisjoint(with: [
        .gradient, .background, .border, .cornerRadius, .foreground, .glass, .path,
      ])
      let gradColors: [UInt32] = needGrad ? (props.gradient?.colors.map(packARGB) ?? []) : []
      let gradLocations: [Double] = needGrad ? (props.gradient?.locations ?? []) : []
      let needAlphaMask = changed.contains(.alphaMask)
      let alphaMaskColors: [UInt32] = needAlphaMask ? (props.alphaMaskGradient?.colors.map(packARGB) ?? []) : []
      let alphaMaskLocations: [Double] = needAlphaMask ? (props.alphaMaskGradient?.locations ?? []) : []
      let pathCmds = changed.contains(.path) ? props.pathCommands : []

      text.withCString { cText in
        placeholder.withCString { cPlaceholder in
          fontFamily.withCString { cFontFamily in
            imagePath.withCString { cImagePath in
              a11yLabel.withCString { cA11y in
                tooltip.withCString { cTooltip in
                  pickerJoined.withCString { cPickerItems in
                    gradColors.withUnsafeBufferPointer { cGradColors in
                      gradLocations.withUnsafeBufferPointer { cGradLocs in
                        alphaMaskColors.withUnsafeBufferPointer { cMaskColors in
                          alphaMaskLocations.withUnsafeBufferPointer { cMaskLocs in
                            pathCmds.withUnsafeBufferPointer { cPathCmds in
                              var raw = SuiWinUINodeProps()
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
                              raw.host_fill_width = props.hostFillWidth ? 1 : 0
                              raw.host_fill_height = props.hostFillHeight ? 1 : 0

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
                              raw.has_hover_action = props.hasHoverAction ? 1 : 0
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
                                raw.grad_locations = gradLocations.count == gradColors.count ? cGradLocs.baseAddress : nil
                                raw.grad_stop_count = Int32(gradColors.count)
                              }

                              raw.path_commands = cPathCmds.baseAddress
                              raw.path_command_count = Int32(pathCmds.count)
                              raw.path_fill_rule = Int32(props.pathFillRule)

                              if let sc = props.shadowColor, props.shadowRadius > 0 {
                                raw.has_shadow = 1
                                raw.shadow_argb = packARGB(sc)
                                raw.shadow_radius = props.shadowRadius
                                raw.shadow_offset_x = props.shadowOffsetX
                                raw.shadow_offset_y = props.shadowOffsetY
                              }
                              raw.non_sizing_layer = props.nonSizingLayer ? 1 : 0
                              raw.is_glass_surface = props.isGlassSurface ? 1 : 0
                              raw.has_scroll_geometry_handler = props.hasScrollGeometryHandler ? 1 : 0

                              if let maskGrad = props.alphaMaskGradient, !alphaMaskColors.isEmpty {
                                raw.has_alpha_mask = 1
                                raw.alpha_mask_start_x = maskGrad.start.x
                                raw.alpha_mask_start_y = maskGrad.start.y
                                raw.alpha_mask_end_x = maskGrad.end.x
                                raw.alpha_mask_end_y = maskGrad.end.y
                                raw.alpha_mask_colors_argb = cMaskColors.baseAddress
                                raw.alpha_mask_locations = alphaMaskLocations.count == alphaMaskColors.count ? cMaskLocs.baseAddress : nil
                                raw.alpha_mask_stop_count = Int32(alphaMaskColors.count)
                              }

                              raw.font_italic = (props.font?.isItalic ?? false) ? 1 : 0
                              raw.text_underline = props.underline ? 1 : 0
                              raw.text_tracking = props.tracking
                              raw.line_spacing = props.lineSpacing
                              raw.fixed_width = props.fixedWidth ? 1 : 0

                              raw.scale_x = props.scaleX
                              raw.scale_y = props.scaleY
                              raw.rotation_degrees = props.rotationDegrees

                              raw.grid_row = Int32(props.gridRow)
                              raw.grid_column = Int32(props.gridColumn)
                              raw.grid_column_span = Int32(props.gridColumnSpan)
                              raw.column_spacing = props.columnSpacing

                              raw.virtual_list_grid_min_extent = props.virtualListGridMinItemExtent

                              if let grad = props.gradient, !gradColors.isEmpty {
                                switch grad.kind {
                                case .linear: raw.grad_kind = 0
                                case .radial: raw.grad_kind = 1
                                case .angular: raw.grad_kind = 2
                                }
                                raw.grad_start_radius = grad.startRadius
                                raw.grad_end_radius = grad.endRadius
                                raw.grad_start_angle = grad.startAngle
                                raw.grad_end_angle = grad.endAngle
                              }

                              raw.has_secondary_action = props.hasSecondaryAction ? 1 : 0
                              raw.has_drag_action = props.hasDragAction ? 1 : 0
                              raw.focusable = props.focusable ? 1 : 0
                              raw.reports_size = props.reportsSize ? 1 : 0

                              raw.popup_anchor_id = props.popupAnchorID?.rawValue ?? 0
                              raw.popup_style = Int32(props.popupStyle)
                              raw.popup_edge = Int32(props.popupEdge)
                              raw.has_popup_point = props.hasPopupPoint ? 1 : 0
                              raw.popup_point_x = props.popupPointX
                              raw.popup_point_y = props.popupPointY

                              raw.text_strikethrough = props.strikethrough ? 1 : 0
                              raw.grid_column_alignment = props.gridColumnAlignment.map { mapHAlign($0) } ?? -1
                              raw.activates_on_press = props.activatesOnPress ? 1 : 0
                              raw.has_double_tap_action = props.hasDoubleTapAction ? 1 : 0

                              if !needText || props.textRuns.isEmpty {
                                raw.text_runs = nil
                                raw.text_run_count = 0
                                sui_winui_node_apply_props(host, id, changed.rawValue, &raw)
                              } else {
                                var ownedCStrings: [UnsafeMutablePointer<CChar>] = []
                                ownedCStrings.reserveCapacity(props.textRuns.count * 2)
                                defer {
                                  for ptr in ownedCStrings { ptr.deallocate() }
                                }
                                func copyCString(_ s: String) -> UnsafePointer<CChar> {
                                  let utf8 = Array(s.utf8CString)
                                  let buf = UnsafeMutablePointer<CChar>.allocate(capacity: utf8.count)
                                  buf.initialize(from: utf8, count: utf8.count)
                                  ownedCStrings.append(buf)
                                  return UnsafePointer(buf)
                                }
                                var cRuns: [SuiWinUITextRun] = []
                                cRuns.reserveCapacity(props.textRuns.count)
                                for run in props.textRuns {
                                  var r = SuiWinUITextRun()
                                  r.text = copyCString(run.text)
                                  if let fam = run.font?.family, !fam.isEmpty {
                                    r.font_family = copyCString(fam)
                                  } else {
                                    r.font_family = nil
                                  }
                                  r.font_size = Double(run.font?.size ?? 0)
                                  r.font_weight = Int32((run.font?.weight.value ?? 0).rounded())
                                  r.font_italic = (run.font?.isItalic ?? false) ? 1 : 0
                                  r.underline = run.underline ? 1 : 0
                                  r.strikethrough = run.strikethrough ? 1 : 0
                                  if let fg = run.foreground {
                                    r.has_foreground = 1
                                    r.foreground_argb = packARGB(fg)
                                  }
                                  if let bg = run.background {
                                    r.has_background = 1
                                    r.background_argb = packARGB(bg)
                                  }
                                  if let li = run.linkIndex {
                                    r.has_link = 1
                                    r.link_index = Int32(li)
                                  }
                                  r.tracking = run.tracking
                                  cRuns.append(r)
                                }
                                cRuns.withUnsafeBufferPointer { cRunBuf in
                                  raw.text_runs = cRunBuf.baseAddress
                                  raw.text_run_count = Int32(cRunBuf.count)
                                  sui_winui_node_apply_props(host, id, changed.rawValue, &raw)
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
      if align == .top || align == .firstTextBaseline { return 0 }
      if align == .bottom || align == .lastTextBaseline { return 2 }
      return 1
    }
  }
#endif
