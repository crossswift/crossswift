/// An object that creates images from SwiftUI views offscreen.
///
/// Mirrors Apple's `SwiftUI.ImageRenderer` configuration (`content`,
/// `proposedSize`, `scale`, `isOpaque`) and renders the evaluated SwiftUI
/// element tree through ``CrossOffscreenCanvas`` into RGBA bitmaps, PNG bytes,
/// or a content-addressed ``Image``.
@MainActor
public final class ImageRenderer<Content: View> {
  /// The root view rendered by this image renderer.
  public var content: Content

  /// The proposed size used when laying out `content`.
  /// Unspecified dimensions fall back to the view's measured intrinsic size.
  public var proposedSize: ProposedViewSize = .unspecified

  /// The pixel scale factor applied when rasterizing `content`.
  public var scale: CGFloat = 1.0

  /// When `true`, transparent pixels are flattened to opaque pixels (`alpha = 255`).
  public var isOpaque: Bool = false

  /// Optional color scheme override applied to the offscreen render environment.
  public var colorScheme: ColorScheme? = nil

  private static var maxPixelDimension: Int { 8192 }
  private static var maxTotalPixels: Int { 16_777_216 }

  public init(content: Content) {
    self.content = content
  }

  /// Renders `content` into a straight RGBA8888 bitmap at `scale`.
  public var rgbaBitmap: CrossImageCodec.DecodedPNG? {
    guard let (canvas, _) = renderToCanvas() else { return nil }
    let rgba = canvas.finishRGBA(isOpaque: isOpaque)
    return CrossImageCodec.DecodedPNG(width: canvas.width, height: canvas.height, rgba: rgba)
  }

  /// Renders `content` into PNG-encoded bytes at `scale`.
  public var pngData: Data? {
    guard let (canvas, _) = renderToCanvas() else { return nil }
    let data = canvas.finishPNG(isOpaque: isOpaque)
    return data.isEmpty ? nil : data
  }

  /// Renders `content` into a ``SwiftUI/Image`` backed by content-addressed
  /// PNG bytes in ``ImageFrameStore``.
  public var image: Image? {
    guard let (canvas, logicalSize) = renderToCanvas() else { return nil }
    let data = canvas.finishPNG(isOpaque: isOpaque)
    guard !data.isEmpty else { return nil }
    return Image(
      data: data,
      key: ImageFrameStore.contentKey(for: data, namespace: "imagerenderer"),
      size: CGSize(width: logicalSize.width, height: logicalSize.height)
    )
  }

  // MARK: - Offscreen Backend & Tree Rasterization

  private final class OffscreenRenderBackend: RenderBackend {
    var tapHandler: ((NodeID) -> Void)?
    var environment: EnvironmentValues

    init(colorScheme: ColorScheme?) {
      var env = EnvironmentValues()
      if let colorScheme {
        env.colorScheme = colorScheme
      }
      self.environment = env
    }

    func perform(_ commands: [RenderCommand]) {}
  }

  private func resolveLogicalSize(
    backend: OffscreenRenderBackend,
    rootView: AnyView
  ) -> Size? {
    let explicitW: Double? = proposedSize.width.map { Double($0) }
    let explicitH: Double? = proposedSize.height.map { Double($0) }

    if let w = explicitW {
      guard w.isFinite, w > 0 else { return nil }
    }
    if let h = explicitH {
      guard h.isFinite, h > 0 else { return nil }
    }
    if let w = explicitW, let h = explicitH {
      return Size(width: w, height: h)
    }

    // Measure intrinsic dimensions when one or both axes are `.unspecified`.
    let probeSize = Size(
      width: explicitW ?? 4096,
      height: explicitH ?? 4096
    )
    let probe = Renderer(backend: backend, root: rootView, size: probeSize)
    probe.mount()
    defer { probe.unmount() }
    guard let tree = probe.tree else { return nil }
    let measured = tree.frame.size
    let w = explicitW ?? measured.width
    let h = explicitH ?? measured.height
    guard w.isFinite, h.isFinite, w > 0, h > 0 else { return nil }
    return Size(width: w, height: h)
  }

  private func renderToCanvas() -> (CrossOffscreenCanvas, Size)? {
    let s = Double(scale)
    guard s.isFinite, s > 0 else { return nil }

    let backend = OffscreenRenderBackend(colorScheme: colorScheme)
    let rootView: AnyView
    if let colorScheme {
      rootView = AnyView(content.environment(\.colorScheme, colorScheme))
    } else {
      rootView = AnyView(content)
    }

    guard let logicalSize = resolveLogicalSize(backend: backend, rootView: rootView) else {
      return nil
    }
    let rawPxW = (logicalSize.width * s).rounded()
    let rawPxH = (logicalSize.height * s).rounded()
    guard
      rawPxW.isFinite, rawPxH.isFinite,
      let pxW = Int(exactly: rawPxW),
      let pxH = Int(exactly: rawPxH),
      pxW > 0, pxH > 0,
      pxW <= Self.maxPixelDimension, pxH <= Self.maxPixelDimension,
      pxW * pxH <= Self.maxTotalPixels
    else {
      return nil
    }

    let renderer = Renderer(backend: backend, root: rootView, size: logicalSize)
    renderer.mount()
    defer { renderer.unmount() }
    guard let tree = renderer.tree,
      let canvas = CrossOffscreenCanvas(width: pxW, height: pxH)
    else {
      return nil
    }

    paintElement(
      tree,
      originX: 0,
      originY: 0,
      inheritedOpacity: 1.0,
      scale: s,
      into: canvas
    )
    return (canvas, logicalSize)
  }

  private static func scaledARGB(_ color: Color?, opacity: Double) -> UInt32 {
    guard let color else { return 0 }
    let effectiveAlpha = max(0.0, min(1.0, color.opacity * opacity))
    let a = UInt32((effectiveAlpha * 255.0).rounded())
    let r = UInt32(max(0.0, min(255.0, (color.red * 255.0).rounded())))
    let g = UInt32(max(0.0, min(255.0, (color.green * 255.0).rounded())))
    let b = UInt32(max(0.0, min(255.0, (color.blue * 255.0).rounded())))
    return (a << 24) | (r << 16) | (g << 8) | b
  }

  private func paintElement(
    _ element: Element,
    originX: Double,
    originY: Double,
    inheritedOpacity: Double,
    scale s: Double,
    into canvas: CrossOffscreenCanvas
  ) {
    let props = element.props
    let effectiveOpacity = inheritedOpacity * props.opacity
    guard props.visible, effectiveOpacity > 0.001 else { return }

    let x = originX + element.frame.origin.x + props.offsetX
    let y = originY + element.frame.origin.y + props.offsetY
    let w = element.frame.size.width
    let h = element.frame.size.height

    let px = x * s
    let py = y * s
    let pw = w * s
    let ph = h * s
    let clampedRadius = SnapshotBridgeHelpers.clampedCornerRadius(
      props.cornerRadius,
      width: w,
      height: h
    ) * s

    switch element.kind {
    case .gradient:
      if let gradient = props.gradient {
        canvas.drawGradient(
          x: px,
          y: py,
          width: pw,
          height: ph,
          radius: clampedRadius,
          gradient: gradient,
          opacity: effectiveOpacity
        )
      }
      if props.borderWidth > 0 && props.borderColor.opacity > 0 {
        canvas.drawShape(
          x: px,
          y: py,
          width: pw,
          height: ph,
          radius: clampedRadius,
          fillARGB: 0,
          strokeARGB: Self.scaledARGB(props.borderColor, opacity: effectiveOpacity),
          strokeWidth: props.borderWidth * s
        )
      }

    case .path:
      if !props.path.commands.isEmpty {
        let transformed = props.path.transformed(x: px, y: py, sx: s, sy: s)
        let fillColor = props.foreground ?? props.background
        let fillARGB = Self.scaledARGB(fillColor, opacity: effectiveOpacity)
        let strokeARGB = (props.borderWidth > 0 && props.borderColor.opacity > 0)
          ? Self.scaledARGB(props.borderColor, opacity: effectiveOpacity)
          : 0
        canvas.drawPath(
          commands: transformed.commands,
          fillARGB: fillARGB,
          strokeARGB: strokeARGB,
          strokeWidth: props.borderWidth * s
        )
      }

    case .shape:
      let fillColor: Color?
      if let bg = props.background, bg.opacity > 0 {
        fillColor = bg
      } else {
        fillColor = props.foreground
      }
      let fillARGB = Self.scaledARGB(fillColor, opacity: effectiveOpacity)
      let strokeARGB = (props.borderWidth > 0 && props.borderColor.opacity > 0)
        ? Self.scaledARGB(props.borderColor, opacity: effectiveOpacity)
        : 0
      if !props.path.commands.isEmpty {
        let transformed = props.path.transformed(x: px, y: py, sx: s, sy: s)
        canvas.drawPath(
          commands: transformed.commands,
          fillARGB: fillARGB,
          strokeARGB: strokeARGB,
          strokeWidth: props.borderWidth * s
        )
      } else if pw > 0, ph > 0 {
        canvas.drawShape(
          x: px,
          y: py,
          width: pw,
          height: ph,
          radius: clampedRadius,
          fillARGB: fillARGB,
          strokeARGB: strokeARGB,
          strokeWidth: props.borderWidth * s
        )
      }

    case .image:
      if (props.background?.opacity ?? 0) > 0 || (props.borderWidth > 0 && props.borderColor.opacity > 0) {
        canvas.drawShape(
          x: px,
          y: py,
          width: pw,
          height: ph,
          radius: clampedRadius,
          fillARGB: Self.scaledARGB(props.background, opacity: effectiveOpacity),
          strokeARGB: Self.scaledARGB(props.borderColor, opacity: effectiveOpacity),
          strokeWidth: props.borderWidth * s
        )
      }
      paintImageElement(
        props: props,
        px: px,
        py: py,
        pw: pw,
        ph: ph,
        opacity: effectiveOpacity,
        scale: s,
        into: canvas
      )

    case .text:
      if (props.background?.opacity ?? 0) > 0 || (props.borderWidth > 0 && props.borderColor.opacity > 0) {
        canvas.drawShape(
          x: px,
          y: py,
          width: pw,
          height: ph,
          radius: clampedRadius,
          fillARGB: Self.scaledARGB(props.background, opacity: effectiveOpacity),
          strokeARGB: Self.scaledARGB(props.borderColor, opacity: effectiveOpacity),
          strokeWidth: props.borderWidth * s
        )
      }
      let displayText = props.renderedText ?? props.text
      if !displayText.isEmpty, pw > 0, ph > 0 {
        let fg = props.foreground ?? (colorScheme == .dark ? .white : .black)
        let fontSize = (props.font?.size ?? 14.0) * s
        canvas.drawText(
          displayText,
          x: px,
          y: py,
          width: pw,
          height: ph,
          fontSize: fontSize,
          colorARGB: Self.scaledARGB(fg, opacity: effectiveOpacity)
        )
      }

    default:
      if pw > 0, ph > 0,
        (props.background?.opacity ?? 0) > 0 || (props.borderWidth > 0 && props.borderColor.opacity > 0)
      {
        canvas.drawShape(
          x: px,
          y: py,
          width: pw,
          height: ph,
          radius: clampedRadius,
          fillARGB: Self.scaledARGB(props.background, opacity: effectiveOpacity),
          strokeARGB: Self.scaledARGB(props.borderColor, opacity: effectiveOpacity),
          strokeWidth: props.borderWidth * s
        )
      }
      if element.kind == .button, element.children.isEmpty {
        let title = props.renderedText ?? props.text
        if !title.isEmpty, pw > 0, ph > 0 {
          let fg = props.foreground ?? (colorScheme == .dark ? .white : .black)
          canvas.drawText(
            title,
            x: px,
            y: py,
            width: pw,
            height: ph,
            fontSize: (props.font?.size ?? 14.0) * s,
            colorARGB: Self.scaledARGB(fg, opacity: effectiveOpacity)
          )
        }
      }
    }

    for child in SnapshotBridgeHelpers.orderedChildren(of: element) {
      paintElement(
        child,
        originX: x,
        originY: y,
        inheritedOpacity: effectiveOpacity,
        scale: s,
        into: canvas
      )
    }
  }

  private func paintImageElement(
    props: NodeProps,
    px: Double,
    py: Double,
    pw: Double,
    ph: Double,
    opacity: Double,
    scale s: Double,
    into canvas: CrossOffscreenCanvas
  ) {
    guard pw > 0, ph > 0 else { return }
    let path = props.imagePath
    let isVector =
      path.hasPrefix("sf://")
      || path.lowercased().hasSuffix(".svg")
      || path.lowercased().hasSuffix(".pdf")

    if isVector,
      let vec = VectorImage.load(path),
      vec.bounds.width > 0,
      vec.bounds.height > 0
    {
      let isTemplate = path.hasPrefix("sf://") || props.imageTemplate
      let defaultTint = props.foreground ?? (colorScheme == .dark ? .white : .black)
      let fitScale = min(pw / vec.bounds.width, ph / vec.bounds.height)
      let tx = px + (pw - vec.bounds.width * fitScale) * 0.5 - vec.bounds.minX * fitScale
      let ty = py + (ph - vec.bounds.height * fitScale) * 0.5 - vec.bounds.minY * fitScale

      for layer in vec.layers {
        let tp = layer.path.transformed(x: tx, y: ty, sx: fitScale, sy: fitScale)
        let fillARGB: UInt32
        if let f = layer.fill, f.opacity > 0 {
          fillARGB = Self.scaledARGB(isTemplate ? defaultTint : f, opacity: opacity)
        } else if layer.stroke == nil && vec.strokeWidth == 0 {
          fillARGB = Self.scaledARGB(defaultTint, opacity: opacity)
        } else {
          fillARGB = 0
        }

        let strokeARGB: UInt32
        let strokeW: Double
        if let st = layer.stroke, st.opacity > 0 {
          strokeARGB = Self.scaledARGB(isTemplate ? defaultTint : st, opacity: opacity)
          strokeW = max(1.0, layer.strokeWidth * fitScale)
        } else if vec.strokeWidth > 0 && fillARGB == 0 {
          strokeARGB = Self.scaledARGB(defaultTint, opacity: opacity)
          strokeW = max(1.0, vec.strokeWidth * fitScale)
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
      return
    }

    let rawBytes: Data?
    if let data = props.imageData, !data.isEmpty {
      rawBytes = data
    } else if path.hasPrefix("mem://") {
      rawBytes = ImageFrameStore.shared.bytes(for: path)
    } else {
      rawBytes = nil
    }

    if let rawBytes, let decoded = CrossImageCodec.decodePNG(rawBytes) {
      let tintARGB: UInt32? = props.imageTemplate
        ? Self.scaledARGB(props.foreground ?? (colorScheme == .dark ? .white : .black), opacity: 1.0)
        : nil
      canvas.drawRGBAImage(
        decoded.rgba,
        srcWidth: decoded.width,
        srcHeight: decoded.height,
        dstX: px,
        dstY: py,
        dstWidth: pw,
        dstHeight: ph,
        aspectFit: props.aspectFit,
        opacity: opacity,
        templateTintARGB: tintARGB
      )
    }
  }
}
