import XCTest
@testable import CrossSwiftUIRuntime

final class DesktopVerticalTextFieldTests: XCTestCase {
  @MainActor
  private func makeDesktopMeasurer() -> DeterministicLeafMeasurer {
    DeterministicLeafMeasurer(
      singleLineTextMeasurer: { text, font in
        let lineH = font.size == 13 ? 17.0 : Double(font.size)
        return Size(width: Double(text.count) * 7.0, height: lineH)
      }
    )
  }

  @MainActor
  private func mount(
    _ view: some View,
    appearance: CrossSwiftUIAppearance = .macOS27,
    size: Size = Size(width: 260, height: 200),
    measurer: (any LeafMeasurer)? = nil
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    backend.environment.configureAppearance(appearance)
    backend.leafMeasurer = measurer ?? makeDesktopMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func parentID(of childID: NativeNodeID, in backend: FakeNativeBackend) -> NativeNodeID? {
    backend.childrenByParent.first(where: { $0.value.contains(childID) })?.key
  }

  @MainActor
  private func chromeFrame(for tfID: NativeNodeID, in backend: FakeNativeBackend) throws -> Rect {
    let containerID = try XCTUnwrap(parentID(of: tfID, in: backend))
    return try XCTUnwrap(backend.nodeFrames[containerID])
  }

  @MainActor
  func testMacOS27RoundedVerticalTextFieldAutoGrowsToMeasuredLinesNotContainerHeight() async throws {
    let containers: [(String, AnyView)] = [
      (
        "VStack",
        AnyView(
          VStack(alignment: .leading, spacing: 0) {
            TextField("Notes", text: .constant("Line 1\nLine 2"), axis: .vertical)
              .textFieldStyle(.roundedBorder)
            Spacer(minLength: 0)
          }
        )
      ),
      (
        "ZStack",
        AnyView(
          ZStack(alignment: .topLeading) {
            TextField("Notes", text: .constant("Line 1\nLine 2"), axis: .vertical)
              .textFieldStyle(.roundedBorder)
          }
        )
      ),
      (
        "HStack",
        AnyView(
          HStack(alignment: .top, spacing: 8) {
            Color.blue.frame(width: 24, height: 120)
            TextField("Notes", text: .constant("Line 1\nLine 2"), axis: .vertical)
              .textFieldStyle(.roundedBorder)
          }
        )
      ),
    ]

    for (name, view) in containers {
      let (renderer, backend) = mount(view, size: Size(width: 260, height: 180))
      defer { renderer.unmount() }

      let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField), name)
      let tfFrame = try XCTUnwrap(backend.nodeFrames[tfID], name)
      let boxFrame = try chromeFrame(for: tfID, in: backend)

      XCTAssertEqual(tfFrame.height, 34.0, accuracy: 0.5, "\(name): 13pt 2-line editor height should be 34pt")
      XCTAssertEqual(boxFrame.height, 40.0, accuracy: 0.5, "\(name): rounded chrome should be 34 + 3 + 3 = 40pt")
    }
  }

  @MainActor
  func testMacOS27VerticalTextFieldEmptyPlaceholderTrailingNewlineAndWrapping() async throws {
    // 1. Empty text with short placeholder vs empty placeholder -> 1 line (17pt + 6pt = 23pt).
    for placeholder in ["Notes", ""] {
      let (renderer, backend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField(placeholder, text: .constant(""), axis: .vertical)
            .textFieldStyle(.roundedBorder)
          Spacer(minLength: 0)
        }
      )
      defer { renderer.unmount() }

      let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
      XCTAssertEqual(try XCTUnwrap(backend.nodeFrames[tfID]).height, 17.0, accuracy: 0.5)
      XCTAssertEqual(try chromeFrame(for: tfID, in: backend).height, 23.0, accuracy: 0.5)
    }

    // 2. Empty text with long wrapping placeholder grows beyond 1 line at narrow width.
    let (phRenderer, phBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Summarize user-facing release notes in detail", text: .constant(""), axis: .vertical)
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      },
      size: Size(width: 150, height: 180)
    )
    defer { phRenderer.unmount() }
    let phTF = try XCTUnwrap(phRenderer.firstNodeID(of: .textField))
    XCTAssertGreaterThanOrEqual(try XCTUnwrap(phBackend.nodeFrames[phTF]).height, 34.0 - 0.5)
    XCTAssertGreaterThanOrEqual(try chromeFrame(for: phTF, in: phBackend).height, 40.0 - 0.5)

    // 3. Trailing newlines (\n, \r\n, \n\n) grow to include the empty trailing line.
    for (text, expectedLines) in [("Line 1\n", 2), ("Line 1\r\n", 2), ("Line 1\n\n", 3)] {
      let (renderer, backend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField("Notes", text: .constant(text), axis: .vertical)
            .textFieldStyle(.roundedBorder)
          Spacer(minLength: 0)
        }
      )
      defer { renderer.unmount() }

      let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
      let expectedContent = Double(expectedLines) * 17.0
      XCTAssertEqual(try XCTUnwrap(backend.nodeFrames[tfID]).height, expectedContent, accuracy: 0.5)
      XCTAssertEqual(try chromeFrame(for: tfID, in: backend).height, expectedContent + 6.0, accuracy: 0.5)
    }

    // 4. Wrapping reflows when container width changes.
    let (wrapRenderer, wrapBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Notes", text: .constant("Alpha beta gamma delta epsilon zeta"), axis: .vertical)
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      },
      size: Size(width: 130, height: 200)
    )
    defer { wrapRenderer.unmount() }
    let wrapTF = try XCTUnwrap(wrapRenderer.firstNodeID(of: .textField))
    let narrowHeight = try chromeFrame(for: wrapTF, in: wrapBackend).height
    XCTAssertGreaterThanOrEqual(narrowHeight, 40.0 - 0.5)

    wrapRenderer.resize(to: Size(width: 420, height: 200))
    wrapRenderer.renderIfNeeded()
    let wideHeight = try chromeFrame(for: wrapTF, in: wrapBackend).height
    XCTAssertEqual(wideHeight, 23.0, accuracy: 0.5)
  }

  @MainActor
  func testMacOS27VerticalTextFieldLineLimitsAndFrameConstraints() async throws {
    // 1. ClosedRange lineLimit(2...4): min 2 lines, grows to 3, caps at 4.
    for (text, expectedLines) in [
      ("One", 2),
      ("One\nTwo\nThree", 3),
      ("1\n2\n3\n4\n5\n6", 4),
    ] {
      let (renderer, backend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField("Notes", text: .constant(text), axis: .vertical)
            .lineLimit(2...4)
            .textFieldStyle(.roundedBorder)
          Spacer(minLength: 0)
        }
      )
      defer { renderer.unmount() }

      let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
      let expectedContent = Double(expectedLines) * 17.0
      XCTAssertEqual(try XCTUnwrap(backend.nodeFrames[tfID]).height, expectedContent, accuracy: 0.5)
      XCTAssertEqual(try chromeFrame(for: tfID, in: backend).height, expectedContent + 6.0, accuracy: 0.5)
    }

    // 2. PartialRangeFrom lineLimit(3...): reserves 3 lines minimum, grows unbounded above.
    for (text, expectedLines) in [("One", 3), ("1\n2\n3\n4\n5", 5)] {
      let (renderer, backend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField("Notes", text: .constant(text), axis: .vertical)
            .lineLimit(3...)
            .textFieldStyle(.roundedBorder)
          Spacer(minLength: 0)
        }
      )
      defer { renderer.unmount() }
      let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
      XCTAssertEqual(
        try chromeFrame(for: tfID, in: backend).height,
        Double(expectedLines) * 17.0 + 6.0,
        accuracy: 0.5
      )
    }

    // 3. lineLimit(2, reservesSpace: true) reserves and caps at 2 lines; lineLimit(2) caps without reserving.
    let (reservedRenderer, reservedBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Notes", text: .constant("One"), axis: .vertical)
          .lineLimit(2, reservesSpace: true)
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      }
    )
    defer { reservedRenderer.unmount() }
    let reservedTF = try XCTUnwrap(reservedRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(try chromeFrame(for: reservedTF, in: reservedBackend).height, 40.0, accuracy: 0.5)

    let (capRenderer, capBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Notes", text: .constant("1\n2\n3\n4"), axis: .vertical)
          .lineLimit(2)
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      }
    )
    defer { capRenderer.unmount() }
    let capTF = try XCTUnwrap(capRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(try chromeFrame(for: capTF, in: capBackend).height, 40.0, accuracy: 0.5)

    // 4. Explicit frame(height:) clamps when smaller, and frame(maxHeight:) caps without stretching short text.
    let (clampedRenderer, clampedBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Notes", text: .constant("Line 1\nLine 2"), axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .frame(height: 30)
        Spacer(minLength: 0)
      }
    )
    defer { clampedRenderer.unmount() }
    let clampedTF = try XCTUnwrap(clampedRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(try chromeFrame(for: clampedTF, in: clampedBackend).height, 30.0, accuracy: 0.5)
    XCTAssertEqual(try XCTUnwrap(clampedBackend.nodeFrames[clampedTF]).height, 24.0, accuracy: 0.5)

    let (maxRenderer, maxBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Notes", text: .constant("Line 1\nLine 2"), axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .frame(maxHeight: 100)
        Spacer(minLength: 0)
      }
    )
    defer { maxRenderer.unmount() }
    let maxTF = try XCTUnwrap(maxRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(try chromeFrame(for: maxTF, in: maxBackend).height, 40.0, accuracy: 0.5)

    // 5. Fallback LayoutEngine (without leafMeasurer) also auto-grows and clamps cleanly.
    let savedEnv = EnvironmentValues.current
    var desktopEnv = EnvironmentValues()
    desktopEnv.configureAppearance(.macOS27)
    EnvironmentValues.current = desktopEnv
    defer { EnvironmentValues.current = savedEnv }

    var fallbackTree = normalize(
      _render(
        ZStack(alignment: .topLeading) {
          TextField("Notes", text: .constant("Line 1\n"), axis: .vertical)
            .textFieldStyle(.roundedBorder)
        },
        path: ViewPath()
      )
    )
    resolveEnvironment(&fallbackTree, colorScheme: desktopEnv.colorScheme)
    LayoutEngine().layout(root: &fallbackTree, in: Size(width: 240, height: 180))
    let chromeEl = try XCTUnwrap(fallbackTree.children.first)
    let editorEl = try XCTUnwrap(chromeEl.children.first)
    XCTAssertEqual(editorEl.frame.height, 26.0, accuracy: 0.5, "13pt * 2 lines without leafMeasurer")
    XCTAssertEqual(chromeEl.frame.height, 32.0, accuracy: 0.5, "26pt + 6pt chrome padding")
  }

  @MainActor
  func testSingleLineTextFieldTextEditorAndIOS27RemainUnaffected() async throws {
    // 1. Single-line macOS27 TextField keeps single-line height (17 + 6 = 23pt).
    let (singleRenderer, singleBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Title", text: .constant("Hello"))
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      }
    )
    defer { singleRenderer.unmount() }
    let singleTF = try XCTUnwrap(singleRenderer.firstNodeID(of: .textField))
    XCTAssertFalse(try XCTUnwrap(singleBackend.liveNodes[singleTF]?.props.multiline))
    XCTAssertEqual(try chromeFrame(for: singleTF, in: singleBackend).height, 23.0, accuracy: 0.5)

    // 2. TextEditor on macOS27 still fills explicit height (both default and hidden scroll background).
    for hideBackground in [false, true] {
      let view: AnyView = hideBackground
        ? AnyView(TextEditor(text: .constant("Short")).scrollContentBackground(.hidden).frame(height: 90))
        : AnyView(TextEditor(text: .constant("Short")).frame(height: 90))
      let (editorRenderer, editorBackend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          view
          Spacer(minLength: 0)
        }
      )
      defer { editorRenderer.unmount() }
      let editorTF = try XCTUnwrap(editorRenderer.firstNodeID(of: .textField))
      let expectedEditorH = hideBackground ? 90.0 : 88.0
      XCTAssertEqual(try XCTUnwrap(editorBackend.nodeFrames[editorTF]).height, expectedEditorH, accuracy: 0.5)
    }

    // 3. iOS27 vertical TextField retains composed placeholder and wide reflow under lineLimit(2...4).
    let (iosRenderer, iosBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Summarize release notes", text: .constant(""), axis: .vertical)
          .lineLimit(2...4)
        Spacer(minLength: 0)
      },
      appearance: .iOS27,
      size: Size(width: 520, height: 180),
      measurer: DeterministicLeafMeasurer()
    )
    defer { iosRenderer.unmount() }
    let iosTF = try XCTUnwrap(iosRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(try XCTUnwrap(iosBackend.liveNodes[iosTF]?.props.placeholder), "")
    XCTAssertEqual(try XCTUnwrap(iosBackend.nodeFrames[iosTF]).height, 17.0, accuracy: 1.0)
  }
}
