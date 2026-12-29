import XCTest
@testable import CrossSwiftUIRuntime

private struct SampleBorderedFilesListHost: View {
  @State private var selectedFile: String? = "README.md"
  let hideBackground: Bool
  let sectionSpacing: ListSectionSpacing?
  let onSelectionChange: ((String?) -> Void)?

  private let files = [
    "Package.swift",
    "README.md",
    "GalleryRootView.swift",
    "ControlsGalleryViews.swift",
  ]

  init(
    initialSelection: String? = "README.md",
    hideBackground: Bool = false,
    sectionSpacing: ListSectionSpacing? = nil,
    onSelectionChange: ((String?) -> Void)? = nil
  ) {
    self._selectedFile = State(wrappedValue: initialSelection)
    self.hideBackground = hideBackground
    self.sectionSpacing = sectionSpacing
    self.onSelectionChange = onSelectionChange
  }

  @ViewBuilder
  var body: some View {
    let selectionBinding = Binding<String?>(
      get: { selectedFile },
      set: { newValue in
        selectedFile = newValue
        onSelectionChange?(newValue)
      }
    )
    let list = List(selection: selectionBinding) {
      Section {
        ForEach(files, id: \.self) { file in
          Label {
            Text(verbatim: file)
          } icon: {
            Image(systemName: "doc.text")
              .foregroundStyle(Color.blue)
          }
          .tag(file)
        }
      } header: {
        Text("Workspace Files")
      } footer: {
        Text(verbatim: "Selected: \(selectedFile ?? "None")")
      }
    }
    .listStyle(.bordered)
    .scrollContentBackground(hideBackground ? .hidden : .visible)
    .frame(width: 480, height: 190)

    if let sectionSpacing {
      list.listSectionSpacing(sectionSpacing)
    } else {
      list
    }
  }
}

private struct DirectRowsBorderedListHost: View {
  @State private var selectedItem: Int? = 2

  var body: some View {
    List(selection: $selectedItem) {
      Text("Alpha").tag(1)
      Text("Beta").tag(2)
      Text("Gamma").tag(3)
    }
    .listStyle(.bordered)
    .frame(width: 360, height: 140)
  }
}

final class DesktopListParityTests: XCTestCase {
  private let desktopViewport = Size(width: 640, height: 320)

  @MainActor
  private func mountNative(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size? = nil
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size ?? desktopViewport)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func rootFrame(_ id: NativeNodeID, _ backend: FakeNativeBackend) throws -> Rect {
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
    let rect = try rootFrame(id, backend)
    let point = Point(x: rect.minX + rect.width * 0.5, y: rect.minY + rect.height * 0.5)
    renderer.dispatchPointer(PointerEvent(kind: .down, location: point, timestamp: timestamp))
    renderer.dispatchPointer(PointerEvent(kind: .up, location: point, timestamp: timestamp + 0.1))
    renderer.renderIfNeeded()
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
  private func textNode(
    _ label: String,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps) {
    let match = try XCTUnwrap(
      backend.liveNodes.first { $0.value.kind == .text && $0.value.props.text == label },
      "Expected text node '\(label)'"
    )
    return (match.key, match.value.props)
  }

  @MainActor
  private func rowButton(
    containingText label: String,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps) {
    let (textID, _) = try textNode(label, in: backend)
    let btn = try XCTUnwrap(
      findAncestor(of: textID, in: backend) { _, kind, _ in kind == .button },
      "Expected selectable row button ancestor for '\(label)'"
    )
    return (btn.0, btn.2)
  }

  private func sRGBBytes(_ color: Color) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
    func byte(_ v: Double) -> UInt8 {
      UInt8(max(0, min(255, (v * 255.0).rounded())))
    }
    return (
      r: byte(color.red),
      g: byte(color.green),
      b: byte(color.blue),
      a: byte(color.opacity)
    )
  }

  private func assertSRGBHex(
    _ actual: Color?,
    hex: UInt32,
    alpha: UInt8 = 255,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let color = try XCTUnwrap(actual, file: file, line: line)
    let bytes = sRGBBytes(color)
    let expectedR = UInt8((hex >> 16) & 0xFF)
    let expectedG = UInt8((hex >> 8) & 0xFF)
    let expectedB = UInt8(hex & 0xFF)
    XCTAssertEqual(bytes.r, expectedR, "Red channel mismatch", file: file, line: line)
    XCTAssertEqual(bytes.g, expectedG, "Green channel mismatch", file: file, line: line)
    XCTAssertEqual(bytes.b, expectedB, "Blue channel mismatch", file: file, line: line)
    XCTAssertEqual(bytes.a, alpha, "Alpha channel mismatch", file: file, line: line)
  }

  private func assertColorResolved(
    _ actual: Color?,
    equals expected: Color,
    in env: EnvironmentValues,
    accuracy: Double = 0.004,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let lhs = try XCTUnwrap(actual, file: file, line: line).resolve(in: env)
    let rhs = expected.resolve(in: env)
    XCTAssertEqual(Double(lhs.red), Double(rhs.red), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(lhs.green), Double(rhs.green), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(lhs.blue), Double(rhs.blue), accuracy: accuracy, file: file, line: line)
    XCTAssertEqual(Double(lhs.opacity), Double(rhs.opacity), accuracy: accuracy, file: file, line: line)
  }

  @MainActor
  func testDesktopBorderedListBackgroundBorderHeaderDividersAndSelectionInDarkAndLight() async throws {
    for scheme in [ColorScheme.dark, .light] {
      let (renderer, backend) = mountNative(
        SampleBorderedFilesListHost(),
        configure: { env in
          env.configureAppearance(.macOS27)
          env.colorScheme = scheme
          env.desktopWindowActive = false
        }
      )
      defer { renderer.unmount() }

      let env = backend.environment
      let expectedBgHex: UInt32 = scheme == .dark ? 0x242123 : 0xFFFFFF
      let expectedSelectionHex: UInt32 = scheme == .dark ? 0x4A494B : 0xD4D4D4
      let expectedSeparator = SeparatorShapeStyle()._resolvePrimaryColor(in: env)

      let scrollID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .scrollView }?.key)
      let listFrame = try rootFrame(scrollID, backend)
      XCTAssertEqual(listFrame.width, 480, accuracy: 0.5)
      XCTAssertEqual(listFrame.height, 190, accuracy: 0.5)

      // 1. Bordered List background matches #242123 (dark) / #FFFFFF (light)
      //    reusing DesktopSplitViewPalette.detailBackground.
      let bgShape = try XCTUnwrap(
        backend.liveNodes.first { id, node in
          guard node.kind == .shape,
            (node.props.background?.opacity ?? 0) > 0.5,
            node.props.borderWidth == 0,
            let rect = try? rootFrame(id, backend)
          else {
            return false
          }
          return abs(rect.width - listFrame.width) < 0.5
            && abs(rect.height - listFrame.height) < 0.5
        },
        "Expected bordered List background shape (\(scheme))"
      )
      try assertSRGBHex(bgShape.value.props.background, hex: expectedBgHex)
      try assertColorResolved(
        bgShape.value.props.background,
        equals: DesktopSplitViewPalette.detailBackground,
        in: env
      )

      // 2. Outer 1pt border stroke reuses SeparatorShapeStyle and ignores hit testing.
      let strokeShape = try XCTUnwrap(
        backend.liveNodes.first { id, node in
          guard node.kind == .shape,
            abs(node.props.borderWidth - 1) < 0.05,
            let rect = try? rootFrame(id, backend)
          else {
            return false
          }
          return abs(rect.width - listFrame.width) < 0.5
            && abs(rect.height - listFrame.height) < 0.5
        },
        "Expected bordered List outer stroke shape (\(scheme))"
      )
      XCTAssertFalse(strokeShape.value.props.hitTesting)
      try assertColorResolved(strokeShape.value.props.borderColor, equals: expectedSeparator, in: env)

      // 3. Header and footer share 11pt semibold .secondary typography and 10pt horizontal inset.
      let (headerID, headerProps) = try textNode("Workspace Files", in: backend)
      let (footerID, footerProps) = try textNode("Selected: README.md", in: backend)
      let headerFrame = try rootFrame(headerID, backend)
      let footerFrame = try rootFrame(footerID, backend)

      XCTAssertEqual(headerProps.font, .system(size: 11, weight: .semibold))
      XCTAssertEqual(footerProps.font, .system(size: 11, weight: .semibold))
      try assertColorResolved(headerProps.foreground, equals: .secondary, in: env)
      try assertColorResolved(footerProps.foreground, equals: .secondary, in: env)
      XCTAssertEqual(headerFrame.minX - listFrame.minX, 10, accuracy: 0.5)
      XCTAssertEqual(footerFrame.minX - listFrame.minX, 10, accuracy: 0.5)
      XCTAssertEqual(headerFrame.minY - listFrame.minY, 8, accuracy: 0.5)

      // 4. Selected row ("README.md") has full-width square highlight reusing env.inactiveSelection,
      //    >= 24pt height, and preserves primary label ink (not inverted to white).
      let (pkgBtnID, pkgBtnProps) = try rowButton(containingText: "Package.swift", in: backend)
      let (readmeBtnID, readmeBtnProps) = try rowButton(containingText: "README.md", in: backend)
      let (galleryBtnID, galleryBtnProps) = try rowButton(
        containingText: "GalleryRootView.swift",
        in: backend
      )
      let (controlsBtnID, controlsBtnProps) = try rowButton(
        containingText: "ControlsGalleryViews.swift",
        in: backend
      )

      let pkgFrame = try rootFrame(pkgBtnID, backend)
      let readmeFrame = try rootFrame(readmeBtnID, backend)
      let galleryFrame = try rootFrame(galleryBtnID, backend)
      let controlsFrame = try rootFrame(controlsBtnID, backend)

      XCTAssertEqual(readmeBtnProps.cornerRadius, 0, accuracy: 0.01)
      XCTAssertEqual(pkgBtnProps.cornerRadius, 0, accuracy: 0.01)
      try assertSRGBHex(readmeBtnProps.background, hex: expectedSelectionHex)
      try assertColorResolved(readmeBtnProps.background, equals: env.inactiveSelection, in: env)
      XCTAssertEqual(pkgBtnProps.background?.opacity ?? 0, 0, accuracy: 0.01)
      XCTAssertEqual(galleryBtnProps.background?.opacity ?? 0, 0, accuracy: 0.01)
      XCTAssertEqual(controlsBtnProps.background?.opacity ?? 0, 0, accuracy: 0.01)

      XCTAssertEqual(readmeFrame.minX, listFrame.minX, accuracy: 0.5)
      XCTAssertEqual(readmeFrame.width, listFrame.width, accuracy: 0.5)
      XCTAssertGreaterThanOrEqual(readmeFrame.height, 24 - 0.5)
      XCTAssertEqual(pkgFrame.height, readmeFrame.height, accuracy: 0.5)

      let (_, readmeTextProps) = try textNode("README.md", in: backend)
      try assertColorResolved(readmeTextProps.foreground, equals: .primary, in: env)

      // 5. Dividers: 1pt tall, 10pt inset from both list edges, SeparatorShapeStyle color;
      //    visible below header, between rows 2 and 3, and below row 3 (3 visible dividers);
      //    suppressed immediately above and below selected row 1 while preserving 1pt pitch.
      let visibleDividers = backend.liveNodes
        .compactMap { id, node -> (NativeNodeID, NativeNodeProps, Rect)? in
          guard node.kind == .shape,
            !node.props.hitTesting,
            (node.props.background?.opacity ?? 0) > 0.01,
            let rect = try? rootFrame(id, backend),
            abs(rect.height - 1) < 0.2,
            rect.width > 100
          else {
            return nil
          }
          return (id, node.props, rect)
        }
        .sorted { $0.2.minY < $1.2.minY }

      XCTAssertEqual(
        visibleDividers.count,
        3,
        "Expected 3 visible dividers (header, between Gallery/Controls, before footer) in \(scheme)"
      )
      for (_, dividerProps, dividerRect) in visibleDividers {
        try assertColorResolved(dividerProps.background, equals: expectedSeparator, in: env)
        XCTAssertEqual(dividerRect.minX - listFrame.minX, 10, accuracy: 0.5)
        XCTAssertEqual(listFrame.maxX - dividerRect.maxX, 10, accuracy: 0.5)
        XCTAssertEqual(dividerRect.height, 1, accuracy: 0.1)
      }

      XCTAssertEqual(visibleDividers[0].2.minY - headerFrame.maxY, 6, accuracy: 0.5)
      XCTAssertEqual(pkgFrame.minY - visibleDividers[0].2.maxY, 0, accuracy: 0.5)
      XCTAssertEqual(readmeFrame.minY - pkgFrame.maxY, 1, accuracy: 0.5)
      XCTAssertEqual(galleryFrame.minY - readmeFrame.maxY, 1, accuracy: 0.5)
      XCTAssertEqual(visibleDividers[1].2.minY - galleryFrame.maxY, 0, accuracy: 0.5)
      XCTAssertEqual(controlsFrame.minY - visibleDividers[1].2.maxY, 0, accuracy: 0.5)
      XCTAssertEqual(visibleDividers[2].2.minY - controlsFrame.maxY, 0, accuracy: 0.5)
      XCTAssertEqual(footerFrame.minY - visibleDividers[2].2.maxY, 6, accuracy: 0.5)
    }
  }

  @MainActor
  func testDesktopBorderedListSelectionClickColorSchemeSwitchAndHiddenBackground() async throws {
    var selections: [String?] = []
    let (renderer, backend) = mountNative(
      SampleBorderedFilesListHost(
        initialSelection: "README.md",
        onSelectionChange: { selections.append($0) }
      ),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
      }
    )
    defer { renderer.unmount() }

    let rowNames = [
      "Package.swift",
      "README.md",
      "GalleryRootView.swift",
      "ControlsGalleryViews.swift",
    ]
    let framesBefore = try rowNames.map {
      try rootFrame(try rowButton(containingText: $0, in: backend).0, backend)
    }

    // Clicking "ControlsGalleryViews.swift" updates selection without shifting any row frame.
    let (controlsID, _) = try rowButton(containingText: "ControlsGalleryViews.swift", in: backend)
    try clickCenter(of: controlsID, in: renderer, backend: backend, timestamp: 1)

    XCTAssertEqual(selections, ["ControlsGalleryViews.swift"])
    XCTAssertTrue(
      backend.liveNodes.values.contains {
        $0.kind == .text && $0.props.text == "Selected: ControlsGalleryViews.swift"
      }
    )

    let framesAfter = try rowNames.map {
      try rootFrame(try rowButton(containingText: $0, in: backend).0, backend)
    }
    for (before, after) in zip(framesBefore, framesAfter) {
      XCTAssertEqual(before.minY, after.minY, accuracy: 0.5)
      XCTAssertEqual(before.height, after.height, accuracy: 0.5)
    }

    // Switching light -> dark -> light updates both bordered background and selection highlight.
    let scrollID = try XCTUnwrap(backend.liveNodes.first { $0.value.kind == .scrollView }?.key)
    let listFrame = try rootFrame(scrollID, backend)
    func currentListBackground() throws -> Color? {
      try XCTUnwrap(
        backend.liveNodes.first { id, node in
          guard node.kind == .shape,
            node.props.borderWidth == 0,
            (node.props.background?.opacity ?? 0) > 0.5,
            let rect = try? rootFrame(id, backend)
          else {
            return false
          }
          return abs(rect.width - listFrame.width) < 0.5
            && abs(rect.height - listFrame.height) < 0.5
        }
      ).value.props.background
    }

    try assertSRGBHex(try currentListBackground(), hex: 0xFFFFFF)
    try assertSRGBHex(
      try rowButton(containingText: "ControlsGalleryViews.swift", in: backend).1.background,
      hex: 0xD4D4D4
    )

    backend.environment.colorScheme = .dark
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    try assertSRGBHex(try currentListBackground(), hex: 0x242123)
    try assertSRGBHex(
      try rowButton(containingText: "ControlsGalleryViews.swift", in: backend).1.background,
      hex: 0x4A494B
    )

    backend.environment.colorScheme = .light
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    try assertSRGBHex(try currentListBackground(), hex: 0xFFFFFF)
    try assertSRGBHex(
      try rowButton(containingText: "ControlsGalleryViews.swift", in: backend).1.background,
      hex: 0xD4D4D4
    )

    // .scrollContentBackground(.hidden) clears the opaque list background while keeping border & rows.
    let (hiddenRenderer, hiddenBackend) = mountNative(
      SampleBorderedFilesListHost(hideBackground: true),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { hiddenRenderer.unmount() }

    let hiddenScrollID = try XCTUnwrap(
      hiddenBackend.liveNodes.first { $0.value.kind == .scrollView }?.key
    )
    let hiddenListFrame = try rootFrame(hiddenScrollID, hiddenBackend)
    let hasOpaqueBackground = hiddenBackend.liveNodes.contains { id, node in
      guard node.kind == .shape,
        node.props.borderWidth == 0,
        (node.props.background?.opacity ?? 0) > 0.5,
        let rect = try? rootFrame(id, hiddenBackend)
      else {
        return false
      }
      return abs(rect.width - hiddenListFrame.width) < 0.5
        && abs(rect.height - hiddenListFrame.height) < 0.5
    }
    XCTAssertFalse(
      hasOpaqueBackground,
      ".scrollContentBackground(.hidden) must suppress bordered List opaque background"
    )
  }

  @MainActor
  func testDesktopBorderedListDirectRowsWithoutSectionUseSquareSelectionAndDividers() async throws {
    let (renderer, backend) = mountNative(
      DirectRowsBorderedListHost(),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { renderer.unmount() }

    let (alphaID, alphaProps) = try rowButton(containingText: "Alpha", in: backend)
    let (betaID, betaProps) = try rowButton(containingText: "Beta", in: backend)
    let (gammaID, gammaProps) = try rowButton(containingText: "Gamma", in: backend)

    XCTAssertEqual(betaProps.cornerRadius, 0, accuracy: 0.01)
    try assertSRGBHex(betaProps.background, hex: 0x4A494B)
    XCTAssertEqual(alphaProps.background?.opacity ?? 0, 0, accuracy: 0.01)
    XCTAssertEqual(gammaProps.background?.opacity ?? 0, 0, accuracy: 0.01)

    let alphaFrame = try rootFrame(alphaID, backend)
    let betaFrame = try rootFrame(betaID, backend)
    let gammaFrame = try rootFrame(gammaID, backend)
    XCTAssertGreaterThanOrEqual(betaFrame.height, 24 - 0.5)
    XCTAssertEqual(betaFrame.minY - alphaFrame.maxY, 1, accuracy: 0.5)
    XCTAssertEqual(gammaFrame.minY - betaFrame.maxY, 1, accuracy: 0.5)

    // Clicking "Alpha" suppresses the Alpha/Beta divider and reveals the Beta/Gamma divider.
    try clickCenter(of: alphaID, in: renderer, backend: backend, timestamp: 1)

    let visibleDividers = backend.liveNodes.filter { id, node in
      guard node.kind == .shape,
        !node.props.hitTesting,
        (node.props.background?.opacity ?? 0) > 0.01,
        let rect = try? rootFrame(id, backend)
      else {
        return false
      }
      return abs(rect.height - 1) < 0.2 && rect.width > 100
    }
    XCTAssertEqual(visibleDividers.count, 1)
  }

  @MainActor
  func testDesktopBorderedListRowInsetsRowSeparatorAndSectionSpacingModifiers() async throws {
    // 1. Custom .listSectionSpacing removes section header top padding while retaining dividers.
    let (spacedRenderer, spacedBackend) = mountNative(
      SampleBorderedFilesListHost(sectionSpacing: .compact),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { spacedRenderer.unmount() }

    let spacedScrollID = try XCTUnwrap(
      spacedBackend.liveNodes.first { $0.value.kind == .scrollView }?.key
    )
    let spacedListFrame = try rootFrame(spacedScrollID, spacedBackend)
    let (spacedHeaderID, _) = try textNode("Workspace Files", in: spacedBackend)
    let spacedHeaderFrame = try rootFrame(spacedHeaderID, spacedBackend)
    XCTAssertEqual(spacedHeaderFrame.minY - spacedListFrame.minY, 0, accuracy: 0.5)

    // 2. Row-level .listRowInsets and .listRowSeparator(.hidden, edges: .bottom).
    let customRowsView = List(selection: Binding<Int?>.constant(nil)) {
      Section("Custom") {
        Text("Indented Row")
          .tag(1)
          .listRowInsets(EdgeInsets(top: 8, leading: 22, bottom: 8, trailing: 18))
          .listRowSeparator(.hidden, edges: .bottom)
        Text("Standard Row")
          .tag(2)
      }
    }
    .listStyle(.bordered)
    .frame(width: 400, height: 150)

    let (rowModRenderer, rowModBackend) = mountNative(
      customRowsView,
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { rowModRenderer.unmount() }

    let modScrollID = try XCTUnwrap(
      rowModBackend.liveNodes.first { $0.value.kind == .scrollView }?.key
    )
    let modListFrame = try rootFrame(modScrollID, rowModBackend)
    let (indentedTextID, _) = try textNode("Indented Row", in: rowModBackend)
    let (standardTextID, _) = try textNode("Standard Row", in: rowModBackend)
    let indentedTextFrame = try rootFrame(indentedTextID, rowModBackend)
    let standardTextFrame = try rootFrame(standardTextID, rowModBackend)

    XCTAssertEqual(indentedTextFrame.minX - modListFrame.minX, 22, accuracy: 0.5)
    XCTAssertEqual(standardTextFrame.minX - modListFrame.minX, 10, accuracy: 0.5)

    let (indentedBtnID, _) = try rowButton(containingText: "Indented Row", in: rowModBackend)
    let indentedBtnFrame = try rootFrame(indentedBtnID, rowModBackend)
    XCTAssertEqual(indentedBtnFrame.height, indentedTextFrame.height + 16, accuracy: 0.5)

    // Only the header divider remains visible; the divider between row 1 and row 2 is suppressed.
    let modVisibleDividers = rowModBackend.liveNodes.filter { id, node in
      guard node.kind == .shape,
        !node.props.hitTesting,
        (node.props.background?.opacity ?? 0) > 0.01,
        let rect = try? rootFrame(id, rowModBackend)
      else {
        return false
      }
      return abs(rect.height - 1) < 0.2 && rect.width > 100
    }
    XCTAssertEqual(modVisibleDividers.count, 1)

    // 3. Section-level .listRowSeparator(.hidden) suppresses all section dividers (including header/footer).
    let hiddenAllView = List {
      Section {
        Text("Row A")
        Text("Row B")
      } header: {
        Text("Header")
      } footer: {
        Text("Footer")
      }
      .listRowSeparator(.hidden)
      .listRowInsets(EdgeInsets(top: 5, leading: 18, bottom: 5, trailing: 18))
    }
    .listStyle(.bordered)
    .frame(width: 400, height: 150)

    let (hiddenSepRenderer, hiddenSepBackend) = mountNative(
      hiddenAllView,
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .light
      }
    )
    defer { hiddenSepRenderer.unmount() }

    let hiddenSepScrollID = try XCTUnwrap(
      hiddenSepBackend.liveNodes.first { $0.value.kind == .scrollView }?.key
    )
    let hiddenSepListFrame = try rootFrame(hiddenSepScrollID, hiddenSepBackend)
    let (rowATextID, _) = try textNode("Row A", in: hiddenSepBackend)
    XCTAssertEqual(try rootFrame(rowATextID, hiddenSepBackend).minX - hiddenSepListFrame.minX, 18, accuracy: 0.5)

    let hiddenSepVisibleDividers = hiddenSepBackend.liveNodes.filter { id, node in
      guard node.kind == .shape,
        !node.props.hitTesting,
        (node.props.background?.opacity ?? 0) > 0.01,
        let rect = try? rootFrame(id, hiddenSepBackend)
      else {
        return false
      }
      return abs(rect.height - 1) < 0.2 && rect.width > 100
    }
    XCTAssertTrue(
      hiddenSepVisibleDividers.isEmpty,
      "Section-level .listRowSeparator(.hidden) must suppress all bordered dividers"
    )
  }

  @MainActor
  func testPreservesSidebarPlainIOS27InsetGroupedAndNonDesktopBorderedModes() async throws {
    // 1. Desktop sidebar list retains rounded 7pt selection pill, sidebar fill, and no outer border.
    let sidebarView = List(selection: Binding<Int?>.constant(1)) {
      Section("Library") {
        Text("Home").tag(1)
        Text("Recent").tag(2)
      }
    }
    .listStyle(.sidebar)
    .frame(width: 240, height: 180)

    let (sidebarRenderer, sidebarBackend) = mountNative(
      sidebarView,
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
        env.desktopWindowActive = false
      }
    )
    defer { sidebarRenderer.unmount() }

    let (_, homeProps) = try rowButton(containingText: "Home", in: sidebarBackend)
    XCTAssertEqual(homeProps.cornerRadius, 7, accuracy: 0.01)
    try assertSRGBHex(homeProps.background, hex: 0x383438)

    let sidebarScrollID = try XCTUnwrap(
      sidebarBackend.liveNodes.first { $0.value.kind == .scrollView }?.key
    )
    let sidebarFrame = try rootFrame(sidebarScrollID, sidebarBackend)
    let sidebarHasOuterBorder = sidebarBackend.liveNodes.contains { id, node in
      guard node.kind == .shape,
        abs(node.props.borderWidth - 1) < 0.05,
        let rect = try? rootFrame(id, sidebarBackend)
      else {
        return false
      }
      return abs(rect.width - sidebarFrame.width) < 0.5
        && abs(rect.height - sidebarFrame.height) < 0.5
    }
    XCTAssertFalse(sidebarHasOuterBorder, "Sidebar list must not acquire bordered list outer stroke")

    // 2. Desktop plain list retains rounded 7pt accent selection with white text.
    let plainView = List(selection: Binding<Int?>.constant(1)) {
      Text("First").tag(1)
      Text("Second").tag(2)
    }
    .listStyle(.plain)
    .frame(width: 320, height: 140)

    let (plainRenderer, plainBackend) = mountNative(
      plainView,
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { plainRenderer.unmount() }

    let (_, firstBtnProps) = try rowButton(containingText: "First", in: plainBackend)
    let (_, firstTextProps) = try textNode("First", in: plainBackend)
    XCTAssertEqual(firstBtnProps.cornerRadius, 7, accuracy: 0.01)
    try assertColorResolved(firstBtnProps.background, equals: .accentColor, in: plainBackend.environment)
    try assertSRGBHex(firstTextProps.foreground, hex: 0xFFFFFF)

    // 3. Mobile iOS 27 insetGrouped list keeps 26pt continuous-rounded cards.
    let iosInsetGrouped = List {
      Section("Settings") {
        Text("General")
        Text("Display")
      }
    }
    .listStyle(.insetGrouped)

    let (iosRenderer, iosBackend) = mountNative(
      iosInsetGrouped,
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .dark
      },
      size: Size(width: 402, height: 600)
    )
    defer { iosRenderer.unmount() }

    XCTAssertTrue(
      iosBackend.liveNodes.values.contains {
        $0.kind == .container && $0.props.clipped && abs($0.props.cornerRadius - 26) < 0.5
      }
    )

    // 4. Non-desktop (.iOS27 and unconfigured) bordered list does not activate macOS 27 bordered chrome.
    for configure in [
      { (env: inout EnvironmentValues) in
        env.configureAppearance(.iOS27)
        env.colorScheme = .dark
      },
      { (env: inout EnvironmentValues) in
        env.colorScheme = .dark
      },
    ] {
      let (nonDesktopRenderer, nonDesktopBackend) = mountNative(
        SampleBorderedFilesListHost(),
        configure: configure
      )
      defer { nonDesktopRenderer.unmount() }

      let scrollID = try XCTUnwrap(
        nonDesktopBackend.liveNodes.first { $0.value.kind == .scrollView }?.key
      )
      let frame = try rootFrame(scrollID, nonDesktopBackend)
      let hasDesktopBorderedBg = nonDesktopBackend.liveNodes.contains { id, node in
        guard node.kind == .shape,
          node.props.borderWidth == 0,
          let bg = node.props.background,
          bg.opacity > 0.5,
          let rect = try? rootFrame(id, nonDesktopBackend)
        else {
          return false
        }
        let b = sRGBBytes(bg)
        return abs(rect.width - frame.width) < 0.5
          && abs(rect.height - frame.height) < 0.5
          && b.r == 0x24 && b.g == 0x21 && b.b == 0x23
      }
      XCTAssertFalse(
        hasDesktopBorderedBg,
        "Non-desktop environment must not activate macOS 27 bordered List surface"
      )
    }
  }
}
