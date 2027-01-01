import JavaScriptKit
import CrossSwiftUIRuntime

extension WebBackend {
  func makeNode(_ element: Element) -> Node {
    let tag: String
    switch element.kind {
    case .button, .styledButton: tag = "button"
    case .textField: tag = element.props.multiline ? "textarea" : "input"
    default: tag = "div"
    }
    let dom = document.createElement!(tag).object!
    _ = dom.setAttribute!("data-node", String(element.id.rawValue))
    _ = dom.setAttribute!("data-kind", element.kind.description)
    if tag == "button" { dom.type = .string("button") }
    dom.className = .string("cs-n")
    let style = dom.style.object!

    var drawing: JSObject?
    if element.kind == .shape || element.kind == .path || element.kind == .gradient {
      let svg = svgElement("svg")
      _ = svg.setAttribute!("aria-hidden", "true")
      _ = svg.setAttribute!("class", "cs-svg")
      _ = dom.appendChild!(svg)
      drawing = svg
    }

    // Put layout children in their own DOM container when the node also
    // contains a drawing, or needs a browser-managed scrollable extent.
    var content: JSObject?
    var contentStyle: JSObject?
    if element.kind == .image {
      let image = document.createElement!("img").object!
      image.draggable = .boolean(false)
      image.className = .string("cs-img")
      _ = dom.appendChild!(image)
      content = image
      contentStyle = image.style.object!
    } else if drawing != nil || element.kind == .scroll {
      let wrapper = document.createElement!("div").object!
      wrapper.className = .string("cs-wrap")
      _ = dom.appendChild!(wrapper)
      content = wrapper
      contentStyle = wrapper.style.object!
    }
    if element.kind == .scroll {
      _ = dom.setAttribute!("data-scroll", "")
    }
    return Node(
      dom: dom, style: style, drawing: drawing, content: content, contentStyle: contentStyle)
  }

  func updateStyle(
    _ node: inout Node,
    for element: Element,
    acceptsPointer: Bool,
    isAnimating: Bool
  ) -> String {
    let props = element.props
    let dom = node.dom
    let kind = element.kind
    let isButton = kind == .button || kind == .styledButton
    let isControl = isButton || kind == .textField
    let interactive = props.enabled && props.hitTesting && props.visible

    var decl = ""
    // High-entropy / continuously animated properties must go straight to inline
    // styles instead of CSSStyleDeduplicator to keep `<style>` strictly bounded.
    var dynamicInline = ""
    if !props.visible { decl += "visibility:hidden;" }
    decl += acceptsPointer ? "pointer-events:auto;" : "pointer-events:none;"

    let nextInert = !props.hitTesting || !props.visible
    if node.inert != nextInert {
      dom.inert = .boolean(nextInert)
      node.inert = nextInert
    }

    if props.rotation != 0 || props.scaleX != 1 || props.scaleY != 1 {
      dynamicInline += "transform:rotate(\(props.rotation)deg) scale(\(props.scaleX), \(props.scaleY));"
    }
    if let anim = props.animation ?? props.transition?.animationOverride,
      anim.duration > 0, !anim.repeats
    {
      let timing = "cubic-bezier(\(anim.x1),\(anim.y1),\(anim.x2),\(anim.y2))"
      let dur = "\(anim.duration)s"
      let delay = anim.delay > 0 ? " \(anim.delay)s" : ""
      decl += "transition:opacity \(dur) \(timing)\(delay), transform \(dur) \(timing)\(delay);"
      if let phase = props.transition?.insertion, !phase.isIdentity {
        var start = ""
        if phase.opacity != 1 { start += "opacity:\(phase.opacity);" }
        if phase.scale != 1 { start += "transform:scale(\(phase.scale),\(phase.scale));" }
        if !start.isEmpty { decl += "@starting-style{\(start)}" }
      }
    }

    var filters: [String] = []
    if props.blurRadius > 0.01 { filters.append("blur(\(px(props.blurRadius)))") }
    if abs(props.brightness) > 0.001 {
      filters.append("brightness(\(max(0.0, 1.0 + props.brightness)))")
    }
    if abs(props.contrast - 1.0) > 0.001 {
      filters.append("contrast(\(max(0.0, props.contrast)))")
    }
    if !filters.isEmpty {
      dynamicInline += "filter:\(filters.joined(separator: " "));"
    }

    if props.gradient?.kind == .angular, let gradient = props.gradient, gradient.colors.count >= 2 {
      let cx = gradient.start.x * 100
      let cy = gradient.start.y * 100
      let span = max(1.0, gradient.endAngle - gradient.startAngle)
      let stops = gradient.colors.enumerated().map { idx, color -> String in
        let loc = idx < gradient.locations.count
          ? gradient.locations[idx]
          : Double(idx) / Double(max(1, gradient.colors.count - 1))
        let deg = loc * span
        return "\(color.css) \(deg)deg"
      }.joined(separator: ", ")
      dynamicInline +=
        "background-image:conic-gradient(from \(gradient.startAngle + 90)deg at \(cx)% \(cy)%, \(stops));"
    }

    let routeDynamicVisualsInline = isAnimating || element.hasLayoutAnimation || props.animation != nil
    if let fg = props.foreground {
      if routeDynamicVisualsInline {
        dynamicInline += "color:\(fg.css);"
      } else {
        decl += "color:\(fg.css);"
      }
    }
    let effectiveCorner =
      props.shadows.isEmpty ? props.cornerRadius : max(props.cornerRadius, element.shadowCornerRadius)
    let radius = max(0, min(effectiveCorner, min(element.frame.width, element.frame.height) / 2))
    if radius > 0 || props.clipped {
      if routeDynamicVisualsInline {
        dynamicInline += "border-radius:\(px(radius));"
      } else {
        decl += "border-radius:\(px(radius));"
      }
    }

    var bgColor: String? = node.drawing == nil ? props.background?.css : nil

    var shadowParts: [String] = []
    if props.borderWidth > 0, node.drawing == nil {
      // An inset shadow preserves the content box and the runtime's child coordinates.
      shadowParts.append("inset 0 0 0 \(px(props.borderWidth)) \(props.borderColor.css)")
    }
    if !props.shadows.isEmpty {
      for shadow in props.shadows {
        // SwiftUI's shadow radius is half the CSS box-shadow blur diameter.
        shadowParts.append(
          "\(px(shadow.x)) \(px(shadow.y)) \(px(max(0, shadow.radius * 2))) \(shadow.color.css)")
      }
    }
    if !shadowParts.isEmpty {
      if routeDynamicVisualsInline {
        dynamicInline += "box-shadow:\(shadowParts.joined(separator: ", "));"
      } else {
        decl += "box-shadow:\(shadowParts.joined(separator: ", "));"
      }
    }
    if props.clipped {
      decl += "overflow:clip;"
    }

    if isControl {
      let nextDisabled = !interactive
      if node.disabled != nextDisabled {
        dom.disabled = .boolean(nextDisabled)
        node.disabled = nextDisabled
      }
    }
    let nextTabIndex: Int? = (!isControl && element.needsNativeFocus) ? (interactive ? 0 : -1) : nil
    if node.tabIndex != nextTabIndex {
      if let tabIndex = nextTabIndex {
        dom.tabIndex = .number(Double(tabIndex))
      } else {
        _ = dom.removeAttribute!("tabindex")
      }
      node.tabIndex = nextTabIndex
    }
    if node.ariaHidden != props.accessibilityHidden {
      if props.accessibilityHidden {
        _ = dom.setAttribute!("aria-hidden", "true")
      } else {
        _ = dom.removeAttribute!("aria-hidden")
      }
      node.ariaHidden = props.accessibilityHidden
    }
    let label =
      props.accessibilityLabel.isEmpty && kind == .textField
      ? props.placeholder : props.accessibilityLabel
    if node.ariaLabel != label {
      setAttribute("aria-label", label, on: dom)
      node.ariaLabel = label
    }
    if node.ariaDescription != props.accessibilityValue {
      setAttribute("aria-description", props.accessibilityValue, on: dom)
      node.ariaDescription = props.accessibilityValue
    }
    if node.title != props.help {
      setAttribute("title", props.help, on: dom)
      node.title = props.help
    }

    if kind == .text || kind == .button || kind == .textField {
      let font = props.font ?? .body
      decl += "font:\(font.css);line-height:\(px(font.lineHeight + props.lineSpacing));"
      if props.tracking != 0 { decl += "letter-spacing:\(px(props.tracking));" }
      if props.underline { decl += "text-decoration:underline;" }
      let align =
        props.textAlignment == .center
        ? "center"
        : props.textAlignment == .trailing ? "end" : kind == .button ? "center" : "start"
      decl += "text-align:\(align);"
    }

    switch kind {
    case .text:
      let text = leafMeasurer.renderedText(props, width: element.frame.width)
      if node.textContent != text {
        dom.textContent = .string(text)
        node.textContent = text
      }
      decl += "white-space:pre;"
    case .button:
      if node.textContent != props.text {
        dom.textContent = .string(props.text)
        node.textContent = props.text
      }
      decl += "padding:0;white-space:pre;"
    case .styledButton:
      decl += "padding:0;border:0;"
      if props.background == nil { bgColor = "transparent" }
    case .textField:
      if !props.multiline {
        let nextType = props.secure ? "password" : "text"
        if node.inputType != nextType {
          dom.type = .string(nextType)
          node.inputType = nextType
        }
      }
      if node.placeholder != props.placeholder {
        dom.placeholder = .string(props.placeholder)
        node.placeholder = props.placeholder
      }
      if props.plainTextField {
        decl += "padding:0;border:0;outline:none;caret-color:currentColor;resize:none;"
        if props.background == nil { bgColor = "transparent" }
      } else {
        decl += "padding:0 3px;resize:none;"
      }
    case .image:
      if let image = node.content, let imageStyle = node.contentStyle {
        if node.imageAlt != props.accessibilityLabel {
          image.alt = .string(props.accessibilityLabel)
          node.imageAlt = props.accessibilityLabel
        }
        let nextFit = props.aspectFit ? "contain" : "fill"
        if node.imageObjectFit != nextFit {
          imageStyle.objectFit = .string(nextFit)
          node.imageObjectFit = nextFit
        }
        let isVector =
          props.imagePath.hasPrefix("sf://")
          || props.imagePath.lowercased().hasSuffix(".svg")
          || props.imagePath.lowercased().hasSuffix(".pdf")
        if isVector,
           let vector = VectorImage.load(props.imagePath),
           !vector.layers.isEmpty
        {
          if node.imageDisplay != "none" {
            imageStyle.display = .string("none")
            node.imageDisplay = "none"
          }
          if node.imageSrc != nil {
            _ = image.removeAttribute!("src")
            node.imageSrc = nil
          }
          let key = "\(props.imagePath)|\(props.aspectFit ? 1 : 0)|\(props.imageTemplate ? 1 : 0)"
          if node.vectorKey != key || node.vectorSVG == nil {
            let svg: JSObject
            if let existing = node.vectorSVG {
              svg = existing
            } else {
              let created = svgElement("svg")
              _ = created.setAttribute!("data-sf", "1")
              _ = created.setAttribute!("aria-hidden", "true")
              _ = created.setAttribute!("class", "cs-sf")
              _ = dom.appendChild!(created)
              node.vectorSVG = created
              svg = created
            }
            let b = vector.bounds
            _ = svg.setAttribute!("viewBox", "\(b.minX) \(b.minY) \(b.width) \(b.height)")
            _ = svg.setAttribute!("preserveAspectRatio", props.aspectFit ? "xMidYMid meet" : "none")
            _ = svg.replaceChildren!()
            let isTemplate = props.imagePath.hasPrefix("sf://") || props.imageTemplate
            for layer in vector.layers {
              let d = layer.path.svgData
              guard !d.isEmpty else { continue }
              let pathEl = svgElement("path")
              _ = pathEl.setAttribute!("d", d)
              if let fill = layer.fill {
                _ = pathEl.setAttribute!("fill", isTemplate ? "currentColor" : fill.css)
                _ = pathEl.setAttribute!("fill-rule", "evenodd")
              } else {
                _ = pathEl.setAttribute!("fill", "none")
              }
              if let stroke = layer.stroke, layer.strokeWidth > 0 {
                _ = pathEl.setAttribute!("stroke", isTemplate ? "currentColor" : stroke.css)
                _ = pathEl.setAttribute!("stroke-width", layer.strokeWidth)
                _ = pathEl.setAttribute!("stroke-linecap", "round")
                _ = pathEl.setAttribute!("stroke-linejoin", "round")
              }
              _ = svg.appendChild!(pathEl)
            }
            node.vectorKey = key
          }
          let nextRole = props.accessibilityHidden ? "" : "img"
          if node.role != nextRole {
            setAttribute("role", nextRole, on: dom)
            node.role = nextRole
          }
        } else {
          if let existingSF = node.vectorSVG {
            _ = existingSF.remove!()
            node.vectorSVG = nil
            node.vectorKey = nil
          }
          if props.imageTemplate {
            if node.imageDisplay != "none" {
              imageStyle.display = .string("none")
              node.imageDisplay = "none"
            }
            if node.imageSrc != nil {
              _ = image.removeAttribute!("src")
              node.imageSrc = nil
            }
            let encoded = JSObject.global.JSON.stringify(props.imagePath).string ?? "\"\""
            let maskURL = "url(\(encoded))"
            let maskSize = props.aspectFit ? "contain" : "100% 100%"
            decl +=
              "mask-image:\(maskURL);-webkit-mask-image:\(maskURL);"
              + "mask-size:\(maskSize);-webkit-mask-size:\(maskSize);"
              + "mask-position:center;-webkit-mask-position:center;"
              + "mask-repeat:no-repeat;-webkit-mask-repeat:no-repeat;"
            bgColor = "currentColor"
            let nextRole = props.accessibilityHidden ? "" : "img"
            if node.role != nextRole {
              setAttribute("role", nextRole, on: dom)
              node.role = nextRole
            }
          } else {
            if node.imageDisplay != "block" {
              imageStyle.display = .string("")
              node.imageDisplay = "block"
            }
            if node.imageSrc != props.imagePath {
              let resolvedSrc: String
              if props.imagePath.hasPrefix("mem://"),
                let raw = ImageFrameStore.shared.bytes(for: props.imagePath),
                !raw.isEmpty
              {
                let mime = Self.sniffImageMIME(raw)
                resolvedSrc = "data:\(mime);base64,\(raw.base64EncodedString())"
              } else if let raw = props.imageData, !raw.isEmpty {
                let mime = Self.sniffImageMIME(raw)
                resolvedSrc = "data:\(mime);base64,\(raw.base64EncodedString())"
              } else {
                resolvedSrc = props.imagePath
              }
              setAttribute("src", resolvedSrc, on: image)
              node.imageSrc = props.imagePath
            }
            if !node.role.isEmpty {
              _ = dom.removeAttribute!("role")
              node.role = ""
            }
          }
        }
      }
    case .scroll:
      decl +=
        "overflow-x:\(props.scrollAxes.contains(.horizontal) ? "auto" : "hidden");"
        + "overflow-y:\(props.scrollAxes.contains(.vertical) ? "auto" : "hidden");"
        + "scrollbar-width:\(props.showsScrollIndicators ? "thin" : "none");"
    default: break
    }

    if let bgColor {
      if routeDynamicVisualsInline {
        dynamicInline += "background-color:\(bgColor);"
      } else {
        decl += "background-color:\(bgColor);"
      }
    }

    let nextClass: String
    if decl.isEmpty {
      nextClass = "cs-n"
    } else if let cls = styleDeduplicator.tryClassName(for: decl) {
      nextClass = "cs-n \(cls)"
    } else {
      // Deduplicator hit its bounded rule cap: fall back to inline declarations
      // so the stylesheet stays bounded while rendering stays visually identical.
      nextClass = "cs-n"
      dynamicInline = decl + dynamicInline
    }
    if node.styleClass != nextClass {
      dom.className = .string(nextClass)
      node.styleClass = nextClass
    }
    return dynamicInline
  }

  func drawingPath(for node: Element) -> String {
    let rect = CGRect(x: 0, y: 0, width: node.frame.width, height: node.frame.height)
    let path =
      node.pathBuilder?(rect)
      ?? (node.kind == .path
        ? node.props.path : Path(roundedRect: rect, cornerRadius: node.props.cornerRadius))
    return path.svgData
  }

  func draw(_ element: Element, path: String, node: inout Node, in svg: JSObject) {
    let props = element.props
    let shape: JSObject
    if let existing = node.svgPathElement {
      shape = existing
    } else {
      let created = svgElement("path")
      _ = svg.appendChild!(created)
      node.svgPathElement = created
      shape = created
    }

    _ = shape.setAttribute!("d", path)
    if props.borderWidth > 0 {
      _ = shape.setAttribute!("stroke", props.borderColor.css)
      _ = shape.setAttribute!("stroke-width", props.borderWidth)
      node.svgHasStroke = true
      if !props.dash.isEmpty {
        _ = shape.setAttribute!(
          "stroke-dasharray", props.dash.map { String($0) }.joined(separator: " "))
        node.svgHasDash = true
      } else if node.svgHasDash {
        _ = shape.removeAttribute!("stroke-dasharray")
        node.svgHasDash = false
      }
    } else if node.svgHasStroke {
      _ = shape.removeAttribute!("stroke")
      _ = shape.removeAttribute!("stroke-width")
      node.svgHasStroke = false
      if node.svgHasDash {
        _ = shape.removeAttribute!("stroke-dasharray")
        node.svgHasDash = false
      }
    }

    func clearGradientDefs() {
      if let defs = node.svgDefsElement {
        _ = defs.remove!()
        node.svgDefsElement = nil
        node.svgGradientElement = nil
        node.svgGradientKind = nil
        node.svgGradientStops.removeAll(keepingCapacity: true)
      }
    }

    guard let gradient = props.gradient, !gradient.colors.isEmpty else {
      clearGradientDefs()
      _ = shape.setAttribute!("fill", (props.background ?? .clear).css)
      return
    }
    if gradient.colors.count == 1 {
      clearGradientDefs()
      _ = shape.setAttribute!("fill", gradient.colors.last!.css)
      return
    }
    if gradient.kind == .angular {
      // Rendered via native CSS conic-gradient on the element box.
      clearGradientDefs()
      _ = shape.setAttribute!("fill", "none")
      return
    }
    if gradient.kind != .radial && gradient.start == gradient.end {
      clearGradientDefs()
      _ = shape.setAttribute!("fill", gradient.colors.last!.css)
      return
    }

    let id = "\(styleDeduplicator.classPrefix)gradient-\(element.id.rawValue)"
    let targetTag = gradient.kind == .radial ? "radialGradient" : "linearGradient"
    let fill: JSObject
    if node.svgGradientKind == targetTag, let existingGrad = node.svgGradientElement {
      fill = existingGrad
    } else {
      clearGradientDefs()
      let defs = svgElement("defs")
      let createdGrad = svgElement(targetTag)
      _ = createdGrad.setAttribute!("id", id)
      _ = createdGrad.setAttribute!("gradientUnits", "userSpaceOnUse")
      _ = defs.appendChild!(createdGrad)
      _ = svg.insertBefore!(defs, shape)
      node.svgDefsElement = defs
      node.svgGradientElement = createdGrad
      node.svgGradientKind = targetTag
      fill = createdGrad
    }

    let colorCount = gradient.colors.count
    var innerRatio = 0.0
    if gradient.kind == .radial {
      let cx = gradient.start.x * element.frame.width
      let cy = gradient.start.y * element.frame.height
      let fallbackR = max(1.0, hypot(element.frame.width, element.frame.height) * 0.5)
      let r1 = gradient.endRadius > 0 ? gradient.endRadius : fallbackR
      let r0 = max(0.0, min(gradient.startRadius, r1))
      _ = fill.setAttribute!("cx", cx)
      _ = fill.setAttribute!("cy", cy)
      _ = fill.setAttribute!("fx", cx)
      _ = fill.setAttribute!("fy", cy)
      _ = fill.setAttribute!("r", r1)
      innerRatio = r1 > 1e-6 ? r0 / r1 : 0.0
    } else {
      _ = fill.setAttribute!("x1", gradient.start.x * element.frame.width)
      _ = fill.setAttribute!("y1", gradient.start.y * element.frame.height)
      _ = fill.setAttribute!("x2", gradient.end.x * element.frame.width)
      _ = fill.setAttribute!("y2", gradient.end.y * element.frame.height)
    }

    while node.svgGradientStops.count > colorCount {
      if let extra = node.svgGradientStops.popLast() {
        _ = extra.remove!()
      }
    }
    for (index, color) in gradient.colors.enumerated() {
      let stop: JSObject
      if index < node.svgGradientStops.count {
        stop = node.svgGradientStops[index]
      } else {
        let createdStop = svgElement("stop")
        _ = fill.appendChild!(createdStop)
        node.svgGradientStops.append(createdStop)
        stop = createdStop
      }
      let rawLoc = index < gradient.locations.count
        ? gradient.locations[index]
        : Double(index) / Double(colorCount - 1)
      let offset = gradient.kind == .radial ? (innerRatio + rawLoc * (1.0 - innerRatio)) : rawLoc
      _ = stop.setAttribute!("offset", offset)
      _ = stop.setAttribute!("stop-color", color.css)
    }
    _ = shape.setAttribute!("fill", "url(#\(id))")
  }

  private func svgElement(_ name: String) -> JSObject {
    document.createElementNS!("http://www.w3.org/2000/svg", name).object!
  }

  private func setAttribute(_ name: String, _ value: String, on node: JSObject) {
    if value.isEmpty {
      _ = node.removeAttribute!(name)
    } else {
      _ = node.setAttribute!(name, value)
    }
  }

  private static func sniffImageMIME(_ data: Data) -> String {
    guard data.count >= 4 else { return "image/png" }
    let b0 = data[data.startIndex]
    let b1 = data[data.index(after: data.startIndex)]
    let b2 = data[data.index(data.startIndex, offsetBy: 2)]
    let b3 = data[data.index(data.startIndex, offsetBy: 3)]
    if b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47 { return "image/png" }
    if b0 == 0xFF && b1 == 0xD8 && b2 == 0xFF { return "image/jpeg" }
    if b0 == 0x47 && b1 == 0x49 && b2 == 0x46 && b3 == 0x38 { return "image/gif" }
    if b0 == 0x52 && b1 == 0x49 && b2 == 0x46 && b3 == 0x46, data.count >= 12 {
      let b8 = data[data.index(data.startIndex, offsetBy: 8)]
      let b9 = data[data.index(data.startIndex, offsetBy: 9)]
      let b10 = data[data.index(data.startIndex, offsetBy: 10)]
      let b11 = data[data.index(data.startIndex, offsetBy: 11)]
      if b8 == 0x57 && b9 == 0x45 && b10 == 0x42 && b11 == 0x50 { return "image/webp" }
    }
    return "image/png"
  }
}

func px(_ value: Double) -> String { "\(value)px" }

extension Font {
  var css: String {
    let fallback = family == "Consolas" ? "monospace" : family == "Georgia" ? "serif" : "system-ui"
    let quoted = family.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    return "\(weight.value) \(px(size)) \"\(quoted)\", \(fallback)"
  }

  var lineHeight: Double { ceil(size * 1.25) }
}

extension Color {
  fileprivate var css: String { "rgba(\(red * 255), \(green * 255), \(blue * 255), \(opacity))" }
}
