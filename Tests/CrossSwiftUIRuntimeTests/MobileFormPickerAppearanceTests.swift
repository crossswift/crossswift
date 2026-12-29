import XCTest
@testable import CrossSwiftUIRuntime

private enum FormPickerPriority: String, CaseIterable, Hashable {
  case low = "Low"
  case medium = "Medium"
  case high = "High"
}

private struct FormPickerHost: View {
  @State private var priority: FormPickerPriority
  let pickerStyle: PickerStyle
  let formStyle: FormStyle?
  let tint: Color?
  let disabled: Bool
  let hideLabels: Bool
  let onPriorityChange: (FormPickerPriority) -> Void

  init(
    initial: FormPickerPriority = .medium,
    pickerStyle: PickerStyle = .automatic,
    formStyle: FormStyle? = nil,
    tint: Color? = nil,
    disabled: Bool = false,
    hideLabels: Bool = false,
    onPriorityChange: @escaping (FormPickerPriority) -> Void = { _ in }
  ) {
    self._priority = State(initialValue: initial)
    self.pickerStyle = pickerStyle
    self.formStyle = formStyle
    self.tint = tint
    self.disabled = disabled
    self.hideLabels = hideLabels
    self.onPriorityChange = onPriorityChange
  }

  var body: some View {
    let binding = Binding<FormPickerPriority>(
      get: { priority },
      set: { next in
        priority = next
        onPriorityChange(next)
      }
    )

    let picker = Picker("Priority", selection: binding) {
      ForEach(FormPickerPriority.allCases, id: \.self) { level in
        Text(verbatim: level.rawValue).tag(level)
      }
    }
    .pickerStyle(pickerStyle)
    .disabled(disabled)

    let form = Form {
      Section("Details") {
        if hideLabels {
          picker.labelsHidden()
        } else {
          picker
        }
      }
    }

    NavigationStack {
      if let formStyle {
        if let tint {
          form.formStyle(formStyle).tint(tint)
        } else {
          form.formStyle(formStyle)
        }
      } else if let tint {
        form.tint(tint)
      } else {
        form
      }
    }
  }
}

private final class FormPickerTestRenderBackend: RenderBackend {
  var tapHandler: ((NodeID) -> Void)?
  var transactionHandler: ((() -> Void) -> Void)?
  var animationTickHandler: (() -> Bool)?
  var environment = EnvironmentValues()
  var needsRenderCommands: Bool { false }
  func perform(_ commands: [RenderCommand]) {}
}

final class MobileFormPickerAppearanceTests: XCTestCase {
  private let mobileViewport = Size(width: 402, height: 874)

  @MainActor
  private func mountNative(
    _ view: some View,
    size: Size? = nil,
    configure: (inout EnvironmentValues) -> Void
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size ?? mobileViewport)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func rootFrame(_ id: NativeNodeID, in backend: FakeNativeBackend) throws -> Rect {
    var result = try XCTUnwrap(backend.nodeFrames[id])
    var node = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(node) })?.key {
      if let bounds = backend.nodeFrames[parent] {
        result.origin.x += bounds.minX
        result.origin.y += bounds.minY
      }
      node = parent
    }
    return result
  }

  @MainActor
  private func clickCenter(
    of id: NativeNodeID,
    in renderer: NativeRenderer,
    backend: FakeNativeBackend,
    timestamp: Double = 1
  ) throws {
    let rect = try rootFrame(id, in: backend)
    let point = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.08))
    renderer.renderIfNeeded()
  }

  @MainActor
  private func descendants(
    of parentID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> [(NativeNodeID, NativeNodeKind, NativeNodeProps)] {
    var result: [(NativeNodeID, NativeNodeKind, NativeNodeProps)] = []
    var stack = backend.childrenByParent[parentID] ?? []
    while let current = stack.popLast() {
      if let entry = backend.liveNodes[current] {
        result.append((current, entry.kind, entry.props))
        stack.append(contentsOf: backend.childrenByParent[current] ?? [])
      }
    }
    return result
  }

  @MainActor
  private func findAncestor(
    of id: NativeNodeID,
    in backend: FakeNativeBackend,
    matching: (NativeNodeID, NativeNodeKind, NativeNodeProps) -> Bool
  ) -> (NativeNodeID, NativeNodeKind, NativeNodeProps)? {
    var current = id
    while let parent = backend.childrenByParent.first(where: { $0.value.contains(current) })?.key {
      if let entry = backend.liveNodes[parent], matching(parent, entry.kind, entry.props) {
        return (parent, entry.kind, entry.props)
      }
      current = parent
    }
    return nil
  }

  @MainActor
  private func hasFilledOrBorderedChrome(
    _ buttonID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> Bool {
    if let button = backend.liveNodes[buttonID],
      (button.props.background?.opacity ?? 0) > 0.001 || button.props.borderWidth > 0
    {
      return true
    }
    return descendants(of: buttonID, in: backend).contains { _, kind, props in
      (kind == .shape || kind == .container)
        && ((props.background?.opacity ?? 0) > 0.001 || props.borderWidth > 0)
    }
  }

  private func findSemantic(_ kind: String, in element: Element?) -> Element? {
    guard let element else { return nil }
    if element.props.semanticControl?.kind == kind { return element }
    for child in element.children {
      if let found = findSemantic(kind, in: child) { return found }
    }
    return nil
  }

  private func collectElements(_ element: Element?, matching: (Element) -> Bool) -> [Element] {
    guard let element else { return [] }
    var out: [Element] = []
    if matching(element) { out.append(element) }
    for child in element.children {
      out.append(contentsOf: collectElements(child, matching: matching))
    }
    return out
  }

  private func assertColor(
    _ actual: Color?,
    matchesHex hex: UInt32,
    expectedOpacity: Double? = nil,
    in env: EnvironmentValues,
    accuracy: Double = 0.015,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let color = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    let expected = Color(hex: hex).resolve(in: env)
    XCTAssertEqual(Double(color.red), Double(expected.red), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.green), Double(expected.green), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(color.blue), Double(expected.blue), accuracy: accuracy, file: file, line: line)
    if let expectedOpacity {
      XCTAssertEqual(Double(color.opacity), expectedOpacity, accuracy: accuracy, file: file, line: line)
    }
  }

  @MainActor
  func testIOS27GroupedFormMenuPickerAppearanceLightDarkAndCustomTint() async throws {
    let tintCases: [(Color?, UInt32, UInt32, String)] = [
      (nil, 0x0088FF, 0x0091FF, "defaultBlue"),
      (.orange, 0xFF8D28, 0xFF9230, "semanticOrange"),
      (Color(hex: 0x16A085), 0x16A085, 0x16A085, "customHex"),
    ]

    for scheme in [ColorScheme.light, .dark] {
      for (tint, lightHex, darkHex, caseName) in tintCases {
        let expectedHex = scheme == .dark ? darkHex : lightHex
        let view = FormPickerHost(initial: .medium, pickerStyle: .automatic, tint: tint)

        let (renderer, backend) = mountNative(view) { env in
          env.configureHostAppearance(
            default: .macOS27,
            processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
          )
          env.colorScheme = scheme
          // Even if a host leaves native menu picker lowering enabled, explicit iOS 27
          // grouped Form must stay SwiftUI-composed rather than lowering to .picker.
          if tint == nil && scheme == .light {
            env.usesNativeMenuPicker = true
          }
        }
        defer { renderer.unmount() }

        // Composed SwiftUI presentation: never lowered to a native GTK/WinUI .picker widget.
        XCTAssertNil(renderer.firstNodeID(of: .picker), "\(caseName) (\(scheme))")

        // Leading row label uses 17pt typography at x=36 inside the 52pt grouped Form card.
        let labelNode = try XCTUnwrap(backend.liveNodes.first {
          $0.value.kind == .text && $0.value.props.text == "Priority"
        })
        XCTAssertEqual(Double(labelNode.value.props.font?.size ?? 0), 17, accuracy: 0.1, "\(caseName)")
        let labelFrame = try rootFrame(labelNode.key, in: backend)
        XCTAssertEqual(labelFrame.minX, 36, accuracy: 0.5, "\(caseName)")

        let card = try XCTUnwrap(
          findAncestor(of: labelNode.key, in: backend) { _, kind, props in
            kind == .container && props.clipped && abs(props.cornerRadius - 26) < 0.5
          }
        )
        let cardFrame = try rootFrame(card.0, in: backend)
        XCTAssertEqual(cardFrame.width, 370, accuracy: 0.5, "\(caseName)")
        XCTAssertEqual(cardFrame.height, 52, accuracy: 0.5, "\(caseName)")

        // Trailing trigger is a borderless, fill-free composed button aligned to the trailing row inset (x=366).
        let triggerButton = try XCTUnwrap(backend.liveNodes.first {
          $0.value.kind == .button && $0.value.props.accessibilityLabel == "Priority"
        })
        XCTAssertTrue(triggerButton.value.props.isStyledButton)
        XCTAssertTrue(triggerButton.value.props.enabled)
        XCTAssertTrue(triggerButton.value.props.focusable)
        XCTAssertNil(triggerButton.value.props.background)
        XCTAssertEqual(triggerButton.value.props.borderWidth, 0, accuracy: 0.01)

        let triggerFrame = try rootFrame(triggerButton.key, in: backend)
        XCTAssertGreaterThan(triggerFrame.minX, labelFrame.maxX, "\(caseName)")
        XCTAssertEqual(triggerFrame.maxX, 366, accuracy: 0.5, "\(caseName)")

        XCTAssertFalse(
          hasFilledOrBorderedChrome(triggerButton.key, in: backend),
          "iOS 27 grouped Form menu Picker must have no solid fill or border (\(caseName))"
        )
        let triggerDescendants = descendants(of: triggerButton.key, in: backend)
        let backgroundShapes = triggerDescendants.filter { $0.1 == .shape }
        XCTAssertTrue(
          backgroundShapes.isEmpty,
          "iOS 27 grouped Form menu Picker must not draw a filled background or border shape (\(caseName))"
        )

        // Trailing value text ("Medium") is ~17pt and follows the active tint.
        let valueNode = try XCTUnwrap(triggerDescendants.first {
          $0.1 == .text && $0.2.text == "Medium"
        })
        XCTAssertEqual(Double(valueNode.2.font?.size ?? 0), 17, accuracy: 0.1, "\(caseName)")
        try assertColor(
          valueNode.2.foreground,
          matchesHex: expectedHex,
          expectedOpacity: 1.0,
          in: backend.environment
        )

        // Trailing up/down chevron vector sits to the right of the value text and shares the same tint.
        let chevronNode = try XCTUnwrap(triggerDescendants.first {
          $0.1 == .path && $0.2.imagePath == "sf://chevron.up.chevron.down"
        })
        XCTAssertFalse(chevronNode.2.pathCommands.isEmpty)
        XCTAssertGreaterThan(chevronNode.2.borderWidth, 0)
        XCTAssertNil(chevronNode.2.background)
        try assertColor(
          chevronNode.2.borderColor,
          matchesHex: expectedHex,
          expectedOpacity: 1.0,
          in: backend.environment
        )

        let valueFrame = try rootFrame(valueNode.0, in: backend)
        let chevronFrame = try rootFrame(chevronNode.0, in: backend)
        XCTAssertGreaterThanOrEqual(chevronFrame.minX, valueFrame.maxX, "\(caseName)")
      }
    }
  }

  @MainActor
  func testIOS27GroupedFormMenuPickerRealPopoverSelectionBindingDismissAndAccessibility() async throws {
    var observed: FormPickerPriority = .medium
    let (renderer, backend) = mountNative(
      FormPickerHost(initial: .medium, pickerStyle: .menu, onPriorityChange: { observed = $0 })
    ) { env in
      env.configureAppearance(.iOS27)
      env.colorScheme = .light
    }
    defer { renderer.unmount() }

    XCTAssertTrue(backend.overlayRootIDs.isEmpty)

    // 1. Tapping the trigger opens a real menu popover anchored to the trigger button.
    let trigger = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Priority"
    })
    try clickCenter(of: trigger.key, in: renderer, backend: backend, timestamp: 1)

    XCTAssertEqual(backend.overlayRootIDs.count, 1, "Tapping Picker trigger must present real menu popover")
    let overlayID = try XCTUnwrap(backend.overlayRootIDs.first)
    let overlayNode = try XCTUnwrap(backend.liveNodes[overlayID])
    XCTAssertEqual(overlayNode.props.popupStyle, 2)
    XCTAssertEqual(overlayNode.props.popupAnchorID, trigger.key)

    let overlayNodes = descendants(of: overlayID, in: backend)
    let optionButtons = overlayNodes.filter { $0.1 == .button }
    XCTAssertEqual(
      Set(optionButtons.map(\.2.accessibilityLabel)),
      Set(["Low", "Medium", "High"])
    )

    // 2. Selecting "High" in the popup updates the binding, dismisses the popover, and updates the trigger label.
    let highButton = try XCTUnwrap(optionButtons.first { $0.2.accessibilityLabel == "High" })
    renderer.dispatchTap(highButton.0)
    renderer.renderIfNeeded()

    XCTAssertEqual(observed, .high)
    XCTAssertTrue(backend.overlayRootIDs.isEmpty, "Selecting a menu option must dismiss the popover")
    let updatedTriggerDescendants = descendants(of: trigger.key, in: backend)
    XCTAssertTrue(
      updatedTriggerDescendants.contains { $0.1 == .text && $0.2.text == "High" },
      "Trigger label must reflect updated selection binding"
    )

    // 3. Reopening and dismissing via popup dismiss leaves selection unchanged.
    try clickCenter(of: trigger.key, in: renderer, backend: backend, timestamp: 2)
    XCTAssertEqual(backend.overlayRootIDs.count, 1)
    let reopenedOverlayID = try XCTUnwrap(backend.overlayRootIDs.first)
    renderer.dispatchPopupDismiss(reopenedOverlayID)
    renderer.renderIfNeeded()
    XCTAssertTrue(backend.overlayRootIDs.isEmpty)
    XCTAssertEqual(observed, .high)

    // 4. Non-coalesced Renderer tree preserves SemanticControl metadata, accessibility label/value/traits, and intAction.
    var semanticSelection: FormPickerPriority = .medium
    let semanticBackend = FormPickerTestRenderBackend()
    semanticBackend.environment.configureAppearance(.iOS27)
    let semanticRenderer = Renderer(
      backend: semanticBackend,
      root: AnyView(
        FormPickerHost(initial: .medium, onPriorityChange: { semanticSelection = $0 })
      ),
      size: mobileViewport
    )
    defer { semanticRenderer.unmount() }
    semanticRenderer.mount()

    let menuNode = try XCTUnwrap(findSemantic("menu", in: semanticRenderer.tree))
    XCTAssertEqual(menuNode.props.semanticControl?.usesComposedContent, true)
    XCTAssertEqual(menuNode.props.semanticControl?.items, ["Low", "Medium", "High"])
    XCTAssertEqual(menuNode.props.semanticControl?.intValue, 1)
    XCTAssertEqual(menuNode.props.semanticControl?.title, "Medium")
    XCTAssertEqual(menuNode.props.accessibilityLabel, "Priority")
    XCTAssertEqual(menuNode.props.accessibilityValue, "Medium")

    let triggerElement = try XCTUnwrap(
      collectElements(menuNode, matching: { $0.kind == .styledButton }).first
    )
    XCTAssertEqual(triggerElement.props.accessibilityLabel, "Priority")
    XCTAssertEqual(triggerElement.props.accessibilityValue, "Medium")
    XCTAssertTrue(
      AccessibilityTraits(rawValue: triggerElement.props.accessibilityTraits).contains(.isButton)
    )

    semanticRenderer.performIntInput(menuNode.id, value: 0)
    semanticRenderer.renderIfNeeded()
    XCTAssertEqual(semanticSelection, .low)

    let updatedMenuNode = try XCTUnwrap(findSemantic("menu", in: semanticRenderer.tree))
    XCTAssertEqual(updatedMenuNode.props.semanticControl?.intValue, 0)
    XCTAssertEqual(updatedMenuNode.props.accessibilityValue, "Low")
  }

  @MainActor
  func testIOS27GroupedFormMenuPickerDisabledStateAndLabelsHidden() async throws {
    // 1. Disabled Picker dims ink via borderlessDisabledForeground without blanket opacity, and blocks all input.
    for scheme in [ColorScheme.light, .dark] {
      var observed: FormPickerPriority = .medium
      let (renderer, backend) = mountNative(
        FormPickerHost(initial: .medium, disabled: true, onPriorityChange: { observed = $0 })
      ) { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = scheme
      }
      defer { renderer.unmount() }

      let trigger = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Priority"
      })
      XCTAssertFalse(trigger.value.props.enabled)
      XCTAssertFalse(trigger.value.props.focusable)
      XCTAssertEqual(trigger.value.props.opacity, 1.0, accuracy: 0.001)
      XCTAssertNil(trigger.value.props.background)
      XCTAssertEqual(trigger.value.props.borderWidth, 0, accuracy: 0.01)

      let expectedHex: UInt32 = scheme == .dark ? 0xEBEBF5 : 0x3C3C43
      let triggerDescendants = descendants(of: trigger.key, in: backend)
      let valueNode = try XCTUnwrap(triggerDescendants.first {
        $0.1 == .text && $0.2.text == "Medium"
      })
      let chevronNode = try XCTUnwrap(triggerDescendants.first {
        $0.1 == .path && $0.2.imagePath == "sf://chevron.up.chevron.down"
      })
      try assertColor(
        valueNode.2.foreground,
        matchesHex: expectedHex,
        expectedOpacity: 0.30,
        in: backend.environment
      )
      try assertColor(
        chevronNode.2.borderColor,
        matchesHex: expectedHex,
        expectedOpacity: 0.30,
        in: backend.environment
      )

      try clickCenter(of: trigger.key, in: renderer, backend: backend, timestamp: 1)
      XCTAssertTrue(backend.overlayRootIDs.isEmpty, "Disabled Picker must not open menu popover")
      XCTAssertEqual(observed, .medium)

      // Semantic intAction is also blocked while disabled.
      var semanticSelection: FormPickerPriority = .medium
      let semanticBackend = FormPickerTestRenderBackend()
      semanticBackend.environment.configureAppearance(.iOS27)
      semanticBackend.environment.colorScheme = scheme
      let semanticRenderer = Renderer(
        backend: semanticBackend,
        root: AnyView(
          FormPickerHost(initial: .medium, disabled: true, onPriorityChange: { semanticSelection = $0 })
        ),
        size: mobileViewport
      )
      defer { semanticRenderer.unmount() }
      semanticRenderer.mount()

      let menuNode = try XCTUnwrap(findSemantic("menu", in: semanticRenderer.tree))
      semanticRenderer.performIntInput(menuNode.id, value: 2)
      semanticRenderer.renderIfNeeded()
      XCTAssertEqual(semanticSelection, .medium)
    }

    // 2. .labelsHidden() omits the visible leading label while preserving accessibilityLabel and popup selection.
    var hiddenObserved: FormPickerPriority = .medium
    let (hiddenRenderer, hiddenBackend) = mountNative(
      FormPickerHost(initial: .medium, hideLabels: true, onPriorityChange: { hiddenObserved = $0 })
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { hiddenRenderer.unmount() }

    XCTAssertFalse(hiddenBackend.liveNodes.values.contains {
      $0.kind == .text && $0.props.text == "Priority"
    })
    let hiddenTrigger = try XCTUnwrap(hiddenBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Priority"
    })
    try clickCenter(of: hiddenTrigger.key, in: hiddenRenderer, backend: hiddenBackend, timestamp: 1)
    XCTAssertEqual(hiddenBackend.overlayRootIDs.count, 1)
    let overlayID = try XCTUnwrap(hiddenBackend.overlayRootIDs.first)
    let lowButton = try XCTUnwrap(descendants(of: overlayID, in: hiddenBackend).first {
      $0.1 == .button && $0.2.accessibilityLabel == "Low"
    })
    hiddenRenderer.dispatchTap(lowButton.0)
    hiddenRenderer.renderIfNeeded()
    XCTAssertEqual(hiddenObserved, .low)
  }

  @MainActor
  func testProtectsDesktopDefaultNativeHostColumnsAndOutsideFormPickers() async throws {
    let baseForm = FormPickerHost(initial: .medium)

    // 1. macOS 27 grouped Form keeps desktop _MenuPickerButtonStyle chrome (rounded fill shape, non-17pt value).
    let (macRenderer, macBackend) = mountNative(baseForm) { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
    }
    defer { macRenderer.unmount() }

    let macValue = try XCTUnwrap(macBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Medium"
    })
    XCTAssertNotEqual(macValue.value.props.font?.size, 17)
    let macButton = try XCTUnwrap(
      findAncestor(of: macValue.key, in: macBackend) { _, kind, _ in kind == .button }
    )
    XCTAssertTrue(
      hasFilledOrBorderedChrome(macButton.0, in: macBackend),
      "macOS 27 Form menu Picker must retain desktop bordered button chrome"
    )

    // 2. Unconfigured default and native mobile host defaults keep native .picker control semantics.
    for configure in [
      { (_: inout EnvironmentValues) in },
      { (env: inout EnvironmentValues) in
        env.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      },
    ] {
      let (nativeRenderer, _) = mountNative(baseForm, configure: configure)
      defer { nativeRenderer.unmount() }
      XCTAssertNotNil(nativeRenderer.firstNodeID(of: .picker))
    }

    // 3. Explicit .iOS27 with .formStyle(.columns) does not activate iOS 27 grouped Form menu Picker.
    let (columnsRenderer, columnsBackend) = mountNative(
      FormPickerHost(initial: .medium, formStyle: .columns)
    ) { env in
      env.configureAppearance(.iOS27)
    }
    defer { columnsRenderer.unmount() }

    let columnsValue = try XCTUnwrap(columnsBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Medium"
    })
    XCTAssertNotEqual(columnsValue.value.props.font?.size, 17)
    let columnsButton = try XCTUnwrap(
      findAncestor(of: columnsValue.key, in: columnsBackend) { _, kind, _ in kind == .button }
    )
    XCTAssertTrue(
      hasFilledOrBorderedChrome(columnsButton.0, in: columnsBackend),
      ".formStyle(.columns) must not use grouped Form borderless Picker style"
    )

    // 4. Explicit .iOS27 outside Form (VStack and insetGrouped List) does not activate iOS 27 Form menu Picker.
    let standalonePicker = VStack {
      Picker("Priority", selection: .constant(FormPickerPriority.medium)) {
        ForEach(FormPickerPriority.allCases, id: \.self) { level in
          Text(verbatim: level.rawValue).tag(level)
        }
      }
    }
    let insetGroupedListPicker = List {
      Section("Details") {
        Picker("Priority", selection: .constant(FormPickerPriority.medium)) {
          ForEach(FormPickerPriority.allCases, id: \.self) { level in
            Text(verbatim: level.rawValue).tag(level)
          }
        }
      }
    }
    .listStyle(.insetGrouped)

    for outsideView in [AnyView(standalonePicker), AnyView(insetGroupedListPicker)] {
      let (outRenderer, outBackend) = mountNative(outsideView) { env in
        env.configureAppearance(.iOS27)
      }
      defer { outRenderer.unmount() }

      let value = try XCTUnwrap(outBackend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Medium"
      })
      XCTAssertNotEqual(value.value.props.font?.size, 17)
      let button = try XCTUnwrap(
        findAncestor(of: value.key, in: outBackend) { _, kind, _ in kind == .button }
      )
      XCTAssertTrue(
        hasFilledOrBorderedChrome(button.0, in: outBackend),
        "Picker outside grouped Form must retain its existing menu button style"
      )
    }

    // 5. Live appearance switching (.macOS27 -> .iOS27 -> .macOS27) toggles grouped Form Picker cleanly.
    let (switchRenderer, switchBackend) = mountNative(baseForm) { env in
      env.configureAppearance(.macOS27)
    }
    defer { switchRenderer.unmount() }

    let initialValue = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Medium"
    })
    XCTAssertNotEqual(initialValue.value.props.font?.size, 17)

    switchBackend.environment.crossSwiftUIAppearance = .iOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    let iosTrigger = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Priority"
    })
    XCTAssertFalse(hasFilledOrBorderedChrome(iosTrigger.key, in: switchBackend))
    let iosValue = try XCTUnwrap(descendants(of: iosTrigger.key, in: switchBackend).first {
      $0.1 == .text && $0.2.text == "Medium"
    })
    XCTAssertEqual(Double(iosValue.2.font?.size ?? 0), 17, accuracy: 0.1)

    switchBackend.environment.crossSwiftUIAppearance = .macOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    let restoredValue = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Medium"
    })
    XCTAssertNotEqual(restoredValue.value.props.font?.size, 17)
    let restoredButton = try XCTUnwrap(
      findAncestor(of: restoredValue.key, in: switchBackend) { _, kind, _ in kind == .button }
    )
    XCTAssertTrue(hasFilledOrBorderedChrome(restoredButton.0, in: switchBackend))
  }
}
