import JavaScriptKit
import CrossSwiftUIRuntime

struct DOMScrollSnapshot: Codable {
  let node: String?
  let index: Int
  let left: Double
  let top: Double
}

struct DOMFocusSnapshot: Codable {
  let node: String?
  let tag: String
  let kind: String?
  let index: Int
  let selectionStart: Int?
  let selectionEnd: Int?
  let selectionDirection: String?
}

struct DOMHotReloadState: Codable {
  let scrolls: [DOMScrollSnapshot]
  let focus: DOMFocusSnapshot?
}

final class WebBackend: RenderBackend, PopupViewport {
  var tapHandler: ((NodeID) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()

  let document: JSObject
  let host: JSObject
  let leafMeasurer: WebLeafMeasurer
  let styleDeduplicator: CSSStyleDeduplicator
  private var styleElement: JSObject?
  private var renderScheduled = false
  private var animationScheduled = false
  private var renderFrameID: Double?
  private var renderFrameClosure: JSOneshotClosure?
  private var animationFrameID: Double?
  private var animationFrameClosure: JSOneshotClosure?
  private var resizeObserver: JSObject?
  private var resizeClosure: JSClosure?
  private var colorSchemeMediaQuery: JSObject?
  private var syncingScrollID: NodeID?
  private var isDisconnected = false
  private var sweepPass: UInt64 = 0
  private var rootChildIDs: [NodeID] = []
  private let supportsWindowPopups: Bool
  private var popupNodes: [JSObject] = []
  private var cachedHostBounds: (left: Double, top: Double, scale: Double)?

  struct Node {
    let dom: JSObject
    let style: JSObject
    let drawing: JSObject?
    let content: JSObject?
    let contentStyle: JSObject?
    var vectorSVG: JSObject?
    var svgPathElement: JSObject?
    var svgDefsElement: JSObject?
    var svgGradientElement: JSObject?
    var svgGradientKind: String?
    var svgGradientStops: [JSObject] = []
    var svgHasStroke: Bool = false
    var svgHasDash: Bool = false
    var childIDs: [NodeID] = []
    var containsEditor = false
    var lastSeenPass: UInt64 = 0
    var styleClass: String = "cs-n"
    var dynamicInlineCSS: String = ""
    var isAnimating: Bool = false
    var props: NodeProps?
    var frame: Rect?
    var origin: Point?
    var parentOpacity: Double?
    var relativeOpacity: Double?
    var clipPath: String?
    var drawingPath: String?
    var acceptsPointer: Bool?
    var contentSize: Size?
    var textContent: String?
    var inert: Bool?
    var disabled: Bool?
    var tabIndex: Int?
    var ariaHidden: Bool = false
    var ariaLabel: String = ""
    var ariaDescription: String = ""
    var title: String = ""
    var role: String = ""
    var inputType: String?
    var placeholder: String?
    var imageAlt: String?
    var imageObjectFit: String?
    var imageSrc: String?
    var imageDisplay: String?
    var vectorKey: String?
  }

  private struct EventListenerRegistration {
    let target: JSObject
    let type: String
    let capture: Bool
    let closure: JSClosure
  }

  private var nodes: [NodeID: Node] = [:]
  private var eventListeners: [EventListenerRegistration] = []
  private var pressedButton: NodeID?
  private var trackingPointer: Int?
  private var composing: NodeID?

  init(document: JSObject, host: JSObject, windowID: UInt32? = nil) {
    styleDeduplicator = CSSStyleDeduplicator(classPrefix: windowID.map { "cs-w\($0)-" } ?? "cs-")
    self.document = document
    self.host = host
    supportsWindowPopups = windowID != nil && host.showPopover.function != nil
    let measureContext = document.createElement!("canvas").object!.getContext!("2d").object!
    self.leafMeasurer = WebLeafMeasurer(measureContext: measureContext)
    let jsOverride = JSObject.global.__crossSwiftUIPresentation.object?.appearance.string
    #if CROSS_SWIFTUI_DEFAULT_IOS27
      let overrideEnv: [String: String] = jsOverride.map {
        [CrossSwiftUIAppearance.environmentVariable: $0]
      } ?? [:]
      environment.configureHostAppearance(
        default: .iOS27,
        processEnvironment: overrideEnv
      )
    #else
      if let parsed = CrossSwiftUIAppearance.parse(jsOverride) {
        environment.configureAppearance(parsed)
      }
    #endif
  }

  var size: Size {
    Size(width: host.clientWidth.number ?? 0, height: host.clientHeight.number ?? 0)
  }

  // NativeAPI scales the client on narrow screens. Geometry and hit testing
  // both use the same unscaled, window-local coordinates.
  private var clientScale: Double { host.currentCSSZoom.number ?? 1 }

  var popupBounds: Rect? {
    guard supportsWindowPopups, let screen = document.documentElement.object else { return nil }
    let rect = host.getBoundingClientRect!().object!
    let scale = clientScale
    return Rect(
      x: -(rect.left.number ?? 0) / scale, y: -(rect.top.number ?? 0) / scale,
      width: (screen.clientWidth.number ?? 0) / scale,
      height: (screen.clientHeight.number ?? 0) / scale)
  }

  func measureText(_ text: String, _ font: Font) -> Size {
    leafMeasurer.measureText(TextMeasureRequest(text: text, font: font))
  }

  func invalidateMeasurementCaches() {
    leafMeasurer.invalidateCaches()
  }

  func requestRender(_ render: @escaping () -> Void) -> Bool {
    guard !isDisconnected else { return true }
    if !renderScheduled {
      renderScheduled = true
      let closure = JSOneshotClosure { [weak self] _ in
        guard let self, !self.isDisconnected else { return .undefined }
        self.renderScheduled = false
        self.renderFrameID = nil
        self.renderFrameClosure = nil
        render()
        return .undefined
      }
      renderFrameClosure = closure
      renderFrameID = JSObject.global.requestAnimationFrame!(closure).number
    }
    return true
  }

  func connect(_ renderer: Renderer) {
    isDisconnected = false
    if let matchMedia: ((ConvertibleToJSValue...) -> JSValue) = JSObject.global.window.object?["matchMedia"],
       let mq = matchMedia("(prefers-color-scheme: dark)").object
    {
      environment.colorScheme = mq.matches.boolean == true ? .dark : .light
      colorSchemeMediaQuery = mq
      listen("change", on: mq) { [weak self, weak renderer] event in
        guard let self, !self.isDisconnected else { return }
        let next: ColorScheme = event.matches.boolean == true ? .dark : .light
        guard self.environment.colorScheme != next else { return }
        self.environment.colorScheme = next
        renderer?.setNeedsRender()
        renderer?.renderIfNeeded()
      }
    }

    if let windowObj = JSObject.global.window.object {
      listen("blur", on: windowObj) { [weak renderer] _ in
        renderer?.cancelPointer()
      }
      listen("languagechange", on: windowObj) { [weak self, weak renderer] _ in
        guard let self, !self.isDisconnected else { return }
        let langs = readBrowserPreferredLanguages()
        if !langs.isEmpty {
          XCStringsCatalog.shared.systemLanguagesProvider = { langs }
          XCStringsCatalog.shared.preferredLanguage = langs[0]
          #if CROSS_SWIFTUI_ESSENTIALS || CROSS_SWIFTUI_ZERO_FOUNDATION
            Locale.hostPreferredLanguagesProvider = { langs }
          #endif
        }
        BundleLocalizationResolver.shared.invalidateCache()
        self.invalidateMeasurementCaches()
        renderer?.reloadResources()
        renderer?.renderIfNeeded()
      }
    }

    let resize = JSClosure { [weak self, weak renderer] _ in
      if let self, !self.isDisconnected {
        self.cachedHostBounds = nil
        renderer?.resize(to: self.size)
      }
      return .undefined
    }
    resizeClosure = resize
    let observer = JSObject.global.ResizeObserver.object!.new(resize)
    _ = observer.observe!(host)
    resizeObserver = observer

    for type in ["resize", "scroll"] {
      listen(type, on: JSObject.global) { [weak self, weak renderer] _ in
        guard let self else { return }
        self.cachedHostBounds = nil
        if self.supportsWindowPopups, !self.popupNodes.isEmpty {
          renderer?.tree?.popupPresentations.first?.dismiss?()
        }
      }
    }

    if supportsWindowPopups {
      // The owning frame's backdrop cannot receive a press on another window
      // or the surrounding page. Dismiss without swallowing that press.
      listen("pointerdown", on: document, capture: true) { [weak self, weak renderer] event in
        guard let self, !self.popupNodes.isEmpty, self.host.contains!(event.target).boolean != true
        else { return }
        renderer?.tree?.popupPresentations.first?.dismiss?()
      }
      listen("keydown", on: document, capture: true) { [weak self, weak renderer] event in
        guard let self, !self.popupNodes.isEmpty, event.key.string == "Escape",
          event.isComposing.boolean != true else { return }
        renderer?.tree?.popupPresentations.last?.dismiss?()
        _ = event.preventDefault!()
        _ = event.stopPropagation!()
      }
    }

    listen("click", on: host) { [weak self] event in
      guard let self, let id = self.targetID(event, selector: "button[data-node]") else { return }
      self.tapHandler?(id)
    }
    listen("pointerdown", on: host) { [weak self, weak renderer] event in
      guard let self, event.button.number == 0, event.isPrimary.boolean == true else { return }
      self.cachedHostBounds = nil
      self.trackingPointer = event.pointerId.number.map { Int($0) }
      if let id = self.targetID(event, selector: "button[data-node]") {
        self.pressedButton = id
        renderer?.interact(id, .pressed(true))
      } else if self.targetID(event, selector: "input[data-node], textarea[data-node]") == nil,
        let id = self.targetID(event)
      {
        renderer?.input(id: id, event: 2, point: self.point(event))
      }
    }
    listen("pointermove", on: document) { [weak self, weak renderer] event in
      guard let self, event.isPrimary.boolean == true,
        self.trackingPointer != nil || self.host.contains!(event.target).boolean == true
      else { return }
      renderer?.input(event: 1, point: self.point(event))
    }
    listen("pointerleave", on: host) { [weak renderer] _ in renderer?.input(event: 10) }
    for type in ["pointerup", "pointercancel"] {
      listen(type, on: document) { [weak self, weak renderer] event in
        guard let self, let pointer = self.trackingPointer,
          event.pointerId.number == Double(pointer)
        else { return }
        self.trackingPointer = nil
        if let id = self.pressedButton {
          self.pressedButton = nil
          renderer?.interact(id, .pressed(false))
        } else if type == "pointerup" {
          if self.host.contains!(event.target).boolean == true, let id = self.targetID(event) {
            renderer?.input(id: id, event: 3, point: self.point(event))
          } else {
            renderer?.endPointerOutside(at: self.point(event))
          }
        } else {
          renderer?.cancelPointer()
        }
      }
    }
    for (type, code) in [("dblclick", 4), ("contextmenu", 9)] {
      listen(type, on: host) { [weak self, weak renderer] event in
        guard let self else { return }
        if renderer?.input(id: self.targetID(event), event: code, point: self.point(event)) == true
        {
          _ = event.preventDefault!()
        }
      }
    }

    for (type, focused) in [("focusin", true), ("focusout", false)] {
      listen(type, on: host) { [weak self, weak renderer] event in
        guard let id = self?.targetID(event) else { return }
        if !focused, self?.composing == id { self?.composing = nil }
        renderer?.interact(id, .focus(focused))
      }
    }
    listen("compositionstart", on: host) { [weak self] event in
      self?.composing = self?.targetID(event)
    }
    for type in ["input", "compositionend"] {
      listen(type, on: host) { [weak self, weak renderer] event in
        guard let self, let id = self.targetID(event),
          let value = event.target.value.string
        else { return }
        if type == "compositionend" { self.composing = nil }
        guard self.composing != id else { return }
        renderer?.input(id: id, event: 7, text: value)
      }
    }
    // The window frame also receives focus when the user clicks its title.
    let keyTarget = host.closest!(".nativeapi-frame").object ?? document
    listen("keydown", on: keyTarget) { [weak self, weak renderer] event in
      guard let self, event.isComposing.boolean != true, let key = event.key.string else { return }
      let keys = [
        "Backspace": 8, "Tab": 9, "Enter": 13, "Escape": 27, " ": 32, "PageUp": 33,
        "PageDown": 34, "End": 35, "Home": 36, "ArrowLeft": 37, "ArrowUp": 38,
        "ArrowRight": 39, "ArrowDown": 40, "Delete": 46,
      ]
      let scalar = key.unicodeScalars.count == 1 ? key.unicodeScalars.first : nil
      guard let value = keys[key] ?? scalar.map({ Int($0.value) }) else { return }
      var modifiers: EventModifiers = []
      if event.shiftKey.boolean == true { modifiers.insert(.shift) }
      if event.ctrlKey.boolean == true { modifiers.insert(.control) }
      if event.altKey.boolean == true { modifiers.insert(.option) }
      if event.metaKey.boolean == true { modifiers.insert(.command) }
      let id = self.host.contains!(event.target).boolean == true ? self.targetID(event) : nil
      if renderer?.input(id: id, event: 6, value: value, modifiers: modifiers) == true {
        _ = event.preventDefault!()
      }
    }

    listen("scroll", on: host, capture: true) { [weak self, weak renderer] event in
      guard let self, let id = self.targetID(event, selector: "[data-scroll][data-node]"),
        self.syncingScrollID != id,
        let dom = self.nodes[id]?.dom, dom == event.target.object
      else { return }
      renderer?.scroll(
        id: id,
        to: Point(x: dom.scrollLeft.number ?? 0, y: dom.scrollTop.number ?? 0))
    }
  }

  func disconnect() {
    guard !isDisconnected else { return }
    isDisconnected = true

    if let id = renderFrameID {
      _ = JSObject.global.cancelAnimationFrame!(id)
      renderFrameID = nil
    }
    renderFrameClosure?.release()
    renderFrameClosure = nil
    renderScheduled = false

    if let id = animationFrameID {
      _ = JSObject.global.cancelAnimationFrame!(id)
      animationFrameID = nil
    }
    animationFrameClosure?.release()
    animationFrameClosure = nil
    animationScheduled = false

    if let observer = resizeObserver {
      _ = observer.disconnect!()
      resizeObserver = nil
    }
    resizeClosure = nil

    for reg in eventListeners {
      _ = reg.target.removeEventListener!(reg.type, reg.closure, reg.capture)
    }
    eventListeners.removeAll()
    colorSchemeMediaQuery = nil

    tapHandler = nil
    animationTickHandler = nil

    nodes.removeAll()
    rootChildIDs.removeAll()
    sweepPass = 0
    styleDeduplicator.reset()
    if let sheet = styleElement {
      _ = sheet.remove!()
      styleElement = nil
    }
    popupNodes.removeAll()
    cachedHostBounds = nil
    pressedButton = nil
    trackingPointer = nil
    composing = nil
    syncingScrollID = nil

    if let replaceChildren = host.replaceChildren.function {
      _ = replaceChildren.callAsFunction(this: host)
    } else {
      host.innerHTML = .string("")
    }
  }

  func captureDOMState() -> DOMHotReloadState {
    var scrolls: [DOMScrollSnapshot] = []
    if let scrollNodes = host.querySelectorAll!("[data-scroll]").object {
      let count = Int(scrollNodes.length.number ?? 0)
      for index in 0..<count {
        guard let el = scrollNodes[index].object else { continue }
        let left = el.scrollLeft.number ?? 0
        let top = el.scrollTop.number ?? 0
        if abs(left) > 0.5 || abs(top) > 0.5 {
          scrolls.append(
            DOMScrollSnapshot(
              node: el.getAttribute!("data-node").string,
              index: index,
              left: left,
              top: top
            ))
        }
      }
    }

    var focusSnapshot: DOMFocusSnapshot?
    if let active = document.activeElement.object,
       host.contains!(active).boolean == true,
       let tag = active.tagName.string, !tag.isEmpty
    {
      let nodeAttr = active.getAttribute!("data-node").string
      let kindAttr = active.getAttribute!("data-kind").string
      var tagIndex = 0
      if let sameTag = host.querySelectorAll!(tag).object {
        let count = Int(sameTag.length.number ?? 0)
        for index in 0..<count where sameTag[index].object == active {
          tagIndex = index
          break
        }
      }
      var selectionStart: Int?
      var selectionEnd: Int?
      var selectionDirection: String?
      if tag == "INPUT" || tag == "TEXTAREA" {
        selectionStart = active.selectionStart.number.map { Int($0) }
        selectionEnd = active.selectionEnd.number.map { Int($0) }
        selectionDirection = active.selectionDirection.string
      }
      focusSnapshot = DOMFocusSnapshot(
        node: nodeAttr,
        tag: tag,
        kind: kindAttr,
        index: tagIndex,
        selectionStart: selectionStart,
        selectionEnd: selectionEnd,
        selectionDirection: selectionDirection
      )
    }

    return DOMHotReloadState(scrolls: scrolls, focus: focusSnapshot)
  }

  func restoreDOMState(_ domState: DOMHotReloadState, renderer: Renderer) {
    guard !isDisconnected else { return }

    if !domState.scrolls.isEmpty {
      let scrollNodes = host.querySelectorAll!("[data-scroll]").object
      let scrollCount = Int(scrollNodes?.length.number ?? 0)
      for saved in domState.scrolls {
        var matched: JSObject?
        if let node = saved.node, isNumericIdentifier(node) {
          matched = host.querySelector!("[data-scroll][data-node=\"\(node)\"]").object
        }
        if matched == nil, let scrollNodes, saved.index >= 0, saved.index < scrollCount {
          matched = scrollNodes[saved.index].object
        }
        guard let dom = matched else { continue }
        let nodeID = dom.getAttribute!("data-node").string.flatMap(Int.init).map(NodeID.init(rawValue:))
        if let nodeID { syncingScrollID = nodeID }
        dom.scrollLeft = .number(saved.left)
        dom.scrollTop = .number(saved.top)
        syncingScrollID = nil
        if let nodeID {
          renderer.scroll(id: nodeID, to: Point(x: saved.left, y: saved.top))
        }
      }
    }

    if let savedFocus = domState.focus {
      var matched: JSObject?
      if let node = savedFocus.node, isNumericIdentifier(node),
         let byNode = host.querySelector!("[data-node=\"\(node)\"]").object,
         byNode.tagName.string == savedFocus.tag
      {
        matched = byNode
      }
      if matched == nil,
         let sameTag = host.querySelectorAll!(savedFocus.tag).object,
         savedFocus.index >= 0,
         savedFocus.index < Int(sameTag.length.number ?? 0)
      {
        matched = sameTag[savedFocus.index].object
      }
      if let el = matched {
        let options: JSObject = ["preventScroll": .boolean(true)]
        _ = el.focus!(options)
        if (savedFocus.tag == "INPUT" || savedFocus.tag == "TEXTAREA"),
           let start = savedFocus.selectionStart,
           let end = savedFocus.selectionEnd,
           let setSelectionRange = el.setSelectionRange.function
        {
          let maxOffset = el.value.string?.utf16.count ?? 0
          let clampedStart = max(0, min(start, maxOffset))
          let clampedEnd = max(clampedStart, min(end, maxOffset))
          if let dir = savedFocus.selectionDirection, !dir.isEmpty {
            _ = setSelectionRange.callAsFunction(this: el, clampedStart, clampedEnd, dir)
          } else {
            _ = setSelectionRange.callAsFunction(this: el, clampedStart, clampedEnd)
          }
        }
      }
    }
  }

  private func isNumericIdentifier(_ value: String) -> Bool {
    !value.isEmpty && value.allSatisfy { $0.isASCII && $0.isNumber }
  }

  private func listen(
    _ type: String, on target: JSObject, capture: Bool = false, handle: @escaping (JSObject) -> Void
  ) {
    let listener = JSClosure { [weak self] args in
      guard let self, !self.isDisconnected else { return .undefined }
      if let event = args.first?.object { handle(event) }
      return .undefined
    }
    eventListeners.append(
      EventListenerRegistration(target: target, type: type, capture: capture, closure: listener)
    )
    _ = target.addEventListener!(type, listener, capture)
  }

  private func resolveHostBounds() -> (left: Double, top: Double, scale: Double) {
    if let cached = cachedHostBounds {
      return cached
    }
    let rect = host.getBoundingClientRect!().object!
    let bounds = (
      left: rect.left.number ?? 0,
      top: rect.top.number ?? 0,
      scale: clientScale
    )
    cachedHostBounds = bounds
    return bounds
  }

  private func point(_ event: JSObject) -> CGPoint {
    let bounds = resolveHostBounds()
    return CGPoint(
      x: ((event.clientX.number ?? 0) - bounds.left) / bounds.scale,
      y: ((event.clientY.number ?? 0) - bounds.top) / bounds.scale)
  }

  private func targetID(_ event: JSObject, selector: String = "[data-node]") -> NodeID? {
    guard let target = event.target.object,
      let closest: ((ConvertibleToJSValue...) -> JSValue) = target["closest"],
      let match = closest(selector).object,
      let value = match.getAttribute!("data-node").string, let id = Int(value)
    else { return nil }
    return NodeID(rawValue: id)
  }

  private static let baseStyleSheetCSS =
    ".cs-n{position:absolute;box-sizing:border-box;isolation:isolate;}"
    + ".cs-n[popover]{position:fixed;inset:auto;margin:0;padding:0;border:0;"
    + "background:transparent;color:inherit;overflow:visible;}"
    + ".cs-svg{position:absolute;inset:0;width:100%;height:100%;overflow:visible;pointer-events:none;}"
    + ".cs-sf{position:absolute;inset:0;width:100%;height:100%;display:block;pointer-events:none;}"
    + ".cs-img{display:block;width:100%;height:100%;}"
    + ".cs-wrap{position:absolute;inset:0 auto auto 0;}"

  private func ensureStyleSheet() -> JSObject {
    if let existing = styleElement { return existing }
    let sheet = document.createElement!("style").object!
    _ = sheet.setAttribute!("data-crossswift-styles", "1")
    _ = sheet.appendChild!(document.createTextNode!(Self.baseStyleSheetCSS))
    if let container = document.head.object ?? document.documentElement.object {
      _ = container.appendChild!(sheet)
    }
    styleElement = sheet
    return sheet
  }

  private func flushStyles() {
    let batch = styleDeduplicator.drainBatch()
    guard batch.didReset || !batch.rules.isEmpty else { return }
    let sheet = ensureStyleSheet()
    if batch.didReset {
      sheet.textContent = .string(Self.baseStyleSheetCSS)
    }
    if !batch.rules.isEmpty {
      _ = sheet.appendChild!(document.createTextNode!("\n" + batch.rules.joined(separator: "\n")))
    }
  }

  private func markSubtreeVisited(_ id: NodeID) {
    guard let children = nodes[id]?.childIDs else { return }
    nodes[id]?.lastSeenPass = sweepPass
    for childID in children {
      markSubtreeVisited(childID)
    }
  }

  // Browser top-layer nodes retain their DOM parents, so event delegation,
  // nested menus and scroll views keep the same owner outside its clip.
  private func presentPopups(_ root: Element, in bounds: Rect?) {
    guard bounds != nil || !popupNodes.isEmpty else { return }
    var next: [JSObject] = []
    if let bounds {
      for child in root.children where child.popupPresentationRole == .content
        || child.popupPresentationRole == .chrome
      {
        guard let node = nodes[child.id] else { continue }
        node.style.translate = .string("\(-bounds.minX)px \(-bounds.minY)px")
        if node.dom.matches!(":popover-open").boolean != true {
          _ = node.dom.setAttribute!("popover", "manual")
          _ = node.dom.showPopover!()
        }
        next.append(node.dom)
      }
    }
    for dom in popupNodes where !next.contains(dom) {
      _ = dom.removeAttribute!("popover")
      dom.style.object?.translate = .string("")
    }
    popupNodes = next
  }

  func didRender(_ root: Element) {
    guard !isDisconnected else { return }
    let bounds = root.popupPresentations.isEmpty ? nil : popupBounds
    _ = ensureStyleSheet()
    var focus: JSObject?
    let expectedRoot = [root.id]
    let rootOrderChanged = rootChildIDs != expectedRoot
    var needsSweep = rootOrderChanged && !rootChildIDs.isEmpty
    let isAnimatingFrame = root.hasLayoutAnimation
    reconcile(
      root, parent: host, index: 0, needsMount: rootOrderChanged, origin: .zero, opacity: 1,
      isAnimatingFrame: isAnimatingFrame, focus: &focus, needsSweep: &needsSweep)
    rootChildIDs = expectedRoot

    // Only losing an edge can orphan a node. A presentation may move the old
    // root under a new parent, so check reachability after all moves finish.
    if needsSweep {
      sweepPass &+= 1
      if sweepPass == 0 { sweepPass = 1 }
      markSubtreeVisited(root.id)
      var removedIDs: [NodeID] = []
      for (id, node) in nodes where node.lastSeenPass != sweepPass {
        removedIDs.append(id)
      }
      for id in removedIDs {
        if let node = nodes.removeValue(forKey: id) { _ = node.dom.remove!() }
      }
    }

    flushStyles()
    presentPopups(root, in: bounds)

    if let focus, document.activeElement.object != focus {
      let options: JSObject = ["preventScroll": .boolean(true)]
      _ = focus.focus!(options)
    }
    if root.hasLayoutAnimation && !animationScheduled && !isDisconnected {
      animationScheduled = true
      let closure = JSOneshotClosure { [weak self] _ in
        guard let self, !self.isDisconnected else { return .undefined }
        self.animationScheduled = false
        self.animationFrameID = nil
        self.animationFrameClosure = nil
        _ = self.animationTickHandler?()
        return .undefined
      }
      animationFrameClosure = closure
      animationFrameID = JSObject.global.requestAnimationFrame!(closure).number
    }
  }

  private func reconcile(
    _ element: Element, parent: JSObject, index: Int, needsMount: Bool, origin: Point,
    opacity: Double, isAnimatingFrame: Bool, focus: inout JSObject?, needsSweep: inout Bool
  ) {
    let id = element.id
    if element.kind == .textField, let old = nodes[id],
      old.props?.multiline != element.props.multiline
    {
      if !old.childIDs.isEmpty { needsSweep = true }
      _ = old.dom.remove!()
      nodes.removeValue(forKey: id)
    }
    let isNew: Bool
    var node: Node
    if let existing = nodes[id] {
      isNew = false
      node = existing
    } else {
      isNew = true
      node = makeNode(element)
    }
    let dom = node.dom
    if isNew || needsMount {
      let current = parent.children[index]
      if current.object != dom { _ = parent.insertBefore!(dom, current.object?.jsValue ?? .null) }
    }

    let frame = Rect(
      x: element.frame.minX - origin.x, y: element.frame.minY - origin.y,
      width: element.frame.width, height: element.frame.height)
    let props = element.props

    // Reusing geometry does not imply an editor's bound value is unchanged.
    // Keep walking only the branches with inputs so the IME-aware update below
    // can reconcile same-size changes (including placeholder → short text).
    if !isNew, element.reusesLayout, !node.containsEditor,
      node.origin == origin, node.parentOpacity == opacity,
      node.frame == frame, node.props == props
    {
      return
    }

    let acceptsPointer =
      props.hitTesting
      && (element.handlesPointerInput || element.needsNativeFocus || element.kind == .textField
        || element.kind == .scroll)
    let prevDynamicInline = node.dynamicInlineCSS
    if node.props != props || node.frame?.size != frame.size
      || node.acceptsPointer != acceptsPointer || node.isAnimating != isAnimatingFrame
    {
      node.dynamicInlineCSS = updateStyle(
        &node, for: element, acceptsPointer: acceptsPointer, isAnimating: isAnimatingFrame)
      node.acceptsPointer = acceptsPointer
      node.isAnimating = isAnimatingFrame
    }

    let relativeOpacity = opacity > 0 ? props.opacity / opacity : 0
    let nextClipPath: String? = element.clipPathBuilder.map { clip in
      let rect = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
      return clip(rect).svgData
    }
    if node.frame != frame || node.relativeOpacity != relativeOpacity
      || node.clipPath != nextClipPath || node.dynamicInlineCSS != prevDynamicInline
    {
      var inlineCSS =
        "left:\(frame.minX)px;top:\(frame.minY)px;width:\(max(0, frame.width))px;height:\(max(0, frame.height))px;"
      if relativeOpacity != 1 {
        inlineCSS += "opacity:\(relativeOpacity);"
      }
      if let clip = nextClipPath {
        inlineCSS += "clip-path:path(\"\(clip)\");"
      }
      if !node.dynamicInlineCSS.isEmpty {
        inlineCSS += node.dynamicInlineCSS
      }
      node.style.cssText = .string(inlineCSS)
      node.clipPath = nextClipPath
    }

    if let drawing = node.drawing {
      let path = drawingPath(for: element)
      if node.drawingPath != path || node.props != props || node.frame?.size != frame.size {
        draw(element, path: path, node: &node, in: drawing)
        node.drawingPath = path
      }
    }
    if element.kind == .textField, composing != id, dom.value.string != props.text {
      dom.value = .string(props.text)
    }
    if props.focusRequested && node.props?.focusRequested != true && props.enabled
      && props.visible && props.hitTesting
    {
      focus = dom
    }

    var childOrigin = element.frame.origin
    if element.kind == .scroll {
      // Layout frames already include the model offset. The browser applies
      // the offset itself, so mount children at their unscrolled positions.
      childOrigin.x -= props.scrollOffset.x
      childOrigin.y -= props.scrollOffset.y
      let nextContentSize = element.children.first?.frame.size ?? .zero
      if node.contentSize != nextContentSize, let contentStyle = node.contentStyle {
        contentStyle.cssText = .string(
          "width:\(nextContentSize.width)px;height:\(nextContentSize.height)px;")
        node.contentSize = nextContentSize
      }
      if node.props?.scrollOffset != props.scrollOffset {
        let currentX = dom.scrollLeft.number ?? 0
        let currentY = dom.scrollTop.number ?? 0
        if abs(currentX - props.scrollOffset.x) > 1 || abs(currentY - props.scrollOffset.y) > 1 {
          syncingScrollID = id
          dom.scrollLeft = .number(props.scrollOffset.x)
          dom.scrollTop = .number(props.scrollOffset.y)
          syncingScrollID = nil
        }
      }
    }
    var children =
      element.kind == .layer && props.layerBehind
      ? Array(element.children.reversed()) : element.children
    if children.contains(where: { $0.props.zIndex != 0 }) {
      children.sort { $0.props.zIndex < $1.props.zIndex }
    }
    var expectedChildIDs: [NodeID] = []
    expectedChildIDs.reserveCapacity(children.count)
    for child in children { expectedChildIDs.append(child.id) }
    let childOrderChanged = isNew || node.childIDs != expectedChildIDs
    let childParent = node.content ?? dom

    if childOrderChanged && !node.childIDs.isEmpty { needsSweep = true }
    node.childIDs = expectedChildIDs
    node.props = props
    node.frame = frame
    node.origin = origin
    node.parentOpacity = opacity
    node.relativeOpacity = relativeOpacity
    node.containsEditor = element.kind == .textField
    for (childIndex, child) in children.enumerated() {
      reconcile(
        child, parent: childParent, index: childIndex, needsMount: childOrderChanged,
        origin: childOrigin, opacity: props.opacity, isAnimatingFrame: isAnimatingFrame,
        focus: &focus, needsSweep: &needsSweep)
      if nodes[child.id]?.containsEditor == true { node.containsEditor = true }
    }
    nodes[id] = node
  }
}
