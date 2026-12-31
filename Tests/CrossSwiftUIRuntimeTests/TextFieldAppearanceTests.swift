import Foundation
import XCTest
@testable import CrossSwiftUIRuntime

private struct FocusableFieldHost: View {
  enum Field: Hashable { case primary }
  @Binding var text: String
  let onFocusChange: (Bool) -> Void
  let onSubmitAction: () -> Void
  @FocusState private var focused: Field?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      TextField("Username", text: $text)
        .textFieldStyle(.roundedBorder)
        .focused($focused, equals: .primary)
        .onSubmit(onSubmitAction)
        .onChange(of: focused) { next in
          onFocusChange(next == .primary)
        }
      Spacer(minLength: 0)
    }
  }
}

private struct ReleaseFormParityHost: View {
  enum Field: Hashable { case projectName, ownerEmail, releaseNotes }
  let onProjectNameChange: (String) -> Void
  let onOwnerEmailChange: (String) -> Void
  let onReleaseNotesChange: (String) -> Void
  let onFocusChange: (Field?) -> Void
  let onSubmitNotes: () -> Void
  @State private var projectName = ""
  @State private var ownerEmail = ""
  @State private var releaseNotes = ""
  @FocusState private var focusedField: Field?

  var body: some View {
    Form {
      Section("Project Identity") {
        TextField("Project Name", text: $projectName)
          .focused($focusedField, equals: .projectName)
        TextField("Owner Email", text: $ownerEmail)
          .focused($focusedField, equals: .ownerEmail)
      }
      Section("Release Notes") {
        TextField(
          "Summarize user-facing changes (min 12 chars)…",
          text: $releaseNotes,
          axis: .vertical
        )
        .lineLimit(2...4)
        .focused($focusedField, equals: .releaseNotes)
        .onSubmit(onSubmitNotes)
      }
    }
    .formStyle(.grouped)
    .onChange(of: projectName) { next in
      onProjectNameChange(next)
    }
    .onChange(of: ownerEmail) { next in
      onOwnerEmailChange(next)
    }
    .onChange(of: releaseNotes) { next in
      onReleaseNotesChange(next)
    }
    .onChange(of: focusedField) { next in
      onFocusChange(next)
    }
  }
}

private struct StatefulVerticalFieldHost: View {
  let prompt: String
  let roundedBorder: Bool
  let lineLimit: ClosedRange<Int>
  let horizontalPadding: CGFloat
  let onTextChange: (String) -> Void
  @State private var text = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if roundedBorder {
        TextField(prompt, text: $text, axis: .vertical)
          .lineLimit(lineLimit)
          .textFieldStyle(.roundedBorder)
      } else {
        TextField(prompt, text: $text, axis: .vertical)
          .lineLimit(lineLimit)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, horizontalPadding)
    .onChange(of: text) { next in
      onTextChange(next)
    }
  }
}

private struct StatefulLocalizedFieldsHost: View {
  let onSecretChange: (String) -> Void
  @State private var secret = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField("release.notes.prompt", text: .constant(""), axis: .vertical)
      SecureField("secret.passcode", text: $secret)
      TextField("Raw", text: .constant(""), prompt: Text("Custom Hint").foregroundColor(.orange))
      Spacer(minLength: 0)
    }
    .onChange(of: secret) { next in
      onSecretChange(next)
    }
  }
}

private final class ConfigurableRenderBackend: RenderBackend {
  var environment: EnvironmentValues
  var tapHandler: ((NodeID) -> Void)?
  var needsRenderCommands: Bool { true }
  private(set) var commands: [RenderCommand] = []

  init(configure: (inout EnvironmentValues) -> Void) {
    var env = EnvironmentValues()
    configure(&env)
    self.environment = env
  }

  func perform(_ commands: [RenderCommand]) {
    self.commands.append(contentsOf: commands)
  }
}

final class TextFieldAppearanceTests: XCTestCase {
  @MainActor
  private func mount(
    _ view: some View,
    configure: (inout EnvironmentValues) -> Void,
    size: Size = Size(width: 240, height: 160)
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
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
  private func parentID(of childID: NativeNodeID, in backend: FakeNativeBackend) -> NativeNodeID? {
    backend.childrenByParent.first(where: { $0.value.contains(childID) })?.key
  }

  /// Returns the dedicated chrome container directly wrapping `textFieldID`
  /// (containing `textFieldID` and at most its non-hit-testing composed
  /// placeholder overlay, while carrying rounded field chrome), excluding
  /// enclosing layout containers or `Section` cards.
  @MainActor
  private func chromeContainerID(
    for textFieldID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> NativeNodeID? {
    guard let containerID = parentID(of: textFieldID, in: backend),
      let container = backend.liveNodes[containerID],
      container.kind == .container,
      container.props.background != nil,
      container.props.cornerRadius > 0,
      let children = backend.childrenByParent[containerID]
    else {
      return nil
    }
    if children == [textFieldID] {
      return containerID
    }
    if children.count == 2,
      children[0] == textFieldID,
      let overlay = backend.liveNodes[children[1]],
      overlay.kind == .text,
      !overlay.props.hitTesting
    {
      return containerID
    }
    return nil
  }

  /// Returns the composed non-hit-testing placeholder `.text` node placed
  /// directly after `textFieldID` in the same parent container (higher zOrder
  /// in GTK so it paints above `GtkEntry` / `GtkTextView`).
  @MainActor
  private func placeholderOverlay(
    for textFieldID: NativeNodeID,
    in backend: FakeNativeBackend
  ) -> (NativeNodeID, NativeNodeProps)? {
    guard let containerID = parentID(of: textFieldID, in: backend),
      let siblings = backend.childrenByParent[containerID],
      let tfIdx = siblings.firstIndex(of: textFieldID),
      tfIdx + 1 < siblings.count
    else {
      return nil
    }
    let candidateID = siblings[tfIdx + 1]
    guard let candidate = backend.liveNodes[candidateID],
      candidate.kind == .text,
      !candidate.props.hitTesting
    else {
      return nil
    }
    return (candidateID, candidate.props)
  }

  /// Returns the rounded continuous inner-stroke `.shape` ring directly paired
  /// with `textFieldID`'s chrome container at the exact same root frame.
  @MainActor
  private func borderRing(
    for textFieldID: NativeNodeID,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeProps)? {
    guard let containerID = chromeContainerID(for: textFieldID, in: backend),
      let containerProps = backend.liveNodes[containerID]?.props,
      let parentOfContainer = parentID(of: containerID, in: backend),
      let siblings = backend.childrenByParent[parentOfContainer],
      let containerIdx = siblings.firstIndex(of: containerID),
      containerIdx + 1 < siblings.count
    else {
      return nil
    }
    let ringID = siblings[containerIdx + 1]
    guard let ringNode = backend.liveNodes[ringID],
      ringNode.kind == .shape,
      ringNode.props.shapeDrawing.box == .rounded(.continuous),
      ringNode.props.shapeDrawing.stroke == .inside,
      ringNode.props.borderWidth > 0,
      abs(ringNode.props.cornerRadius - containerProps.cornerRadius) < 0.01
    else {
      return nil
    }
    let containerFrame = try rootFrame(containerID, backend)
    let ringFrame = try rootFrame(ringID, backend)
    guard abs(ringFrame.minX - containerFrame.minX) < 0.01,
      abs(ringFrame.minY - containerFrame.minY) < 0.01,
      abs(ringFrame.width - containerFrame.width) < 0.01,
      abs(ringFrame.height - containerFrame.height) < 0.01
    else {
      return nil
    }
    return (ringID, ringNode.props)
  }

  @MainActor
  func testIOS27RoundedBorderTextFieldLightDarkGeometryAndEditing() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var value = "Release 2.4"
      let binding = Binding(get: { value }, set: { value = $0 })
      let view = VStack(alignment: .leading, spacing: 0) {
        TextField("Release title", text: binding)
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10)

      let (renderer, backend) = mount(
        view,
        configure: { env in
          env.configureHostAppearance(
            default: .macOS27,
            processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
          )
          env.colorScheme = scheme
        },
        size: Size(width: 152, height: 84)
      )
      defer { renderer.unmount() }

      let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
      let tfProps = try XCTUnwrap(backend.liveNodes[tfID]?.props)
      XCTAssertTrue(tfProps.plainTextField, "Composed iOS 27 rounded field uses borderless native editor")
      XCTAssertEqual(tfProps.font?.size, 17, "iOS 27 default field font size is 17pt")
      XCTAssertTrue(tfProps.enabled)
      XCTAssertEqual(tfProps.text, "Release 2.4")

      let containerID = try XCTUnwrap(chromeContainerID(for: tfID, in: backend))
      let containerProps = try XCTUnwrap(backend.liveNodes[containerID]?.props)
      let containerFrame = try rootFrame(containerID, backend)
      XCTAssertEqual(containerFrame.width, 132, accuracy: 0.5)
      XCTAssertGreaterThanOrEqual(containerFrame.height, 34.0 - 0.01)
      XCTAssertLessThanOrEqual(containerFrame.height, 35.0 + 0.01)
      XCTAssertGreaterThanOrEqual(containerProps.cornerRadius, 5.0)
      XCTAssertLessThanOrEqual(containerProps.cornerRadius, 6.0)
      XCTAssertEqual(containerProps.borderWidth, 0.0, accuracy: 0.001, "iOS 27 draws its 0.5pt border only via the overlay ring")

      let bg = try XCTUnwrap(containerProps.background).resolve(in: backend.environment)
      if scheme == .light {
        XCTAssertEqual(Double(bg.red), 1.0, accuracy: 0.01)
        XCTAssertEqual(Double(bg.green), 1.0, accuracy: 0.01)
        XCTAssertEqual(Double(bg.blue), 1.0, accuracy: 0.01)
        XCTAssertEqual(Double(bg.opacity), 1.0, accuracy: 0.01)
      } else {
        XCTAssertEqual(Double(bg.opacity), 0.0, accuracy: 0.01, "iOS 27 dark rounded field has transparent fill")
      }

      let (ringID, ringProps) = try XCTUnwrap(try borderRing(for: tfID, in: backend))
      let ringFrame = try rootFrame(ringID, backend)
      XCTAssertEqual(ringFrame, containerFrame)
      XCTAssertFalse(ringProps.hitTesting, "Outline ring must never block native editor pointer hits")
      XCTAssertEqual(ringProps.borderWidth, 0.5, accuracy: 0.01)
      XCTAssertEqual(ringProps.cornerRadius, containerProps.cornerRadius, accuracy: 0.01)
      let borderColor = try XCTUnwrap(ringProps.borderColor).resolve(in: backend.environment)
      XCTAssertGreaterThan(Double(borderColor.opacity), 0.1)
      XCTAssertLessThan(Double(borderColor.opacity), 0.4)

      // Native editing still updates the Swift binding and preserves node identity.
      backend.simulateText(tfID, "Release 3.0")
      XCTAssertEqual(value, "Release 3.0")
      XCTAssertEqual(renderer.firstNodeID(of: .textField), tfID)
    }
  }

  @MainActor
  func testIOS27PlainAndAutomaticTextFieldHaveNoChromeAndUse17ptFont() async throws {
    for styleChoice in ["plain", "automatic", "default"] {
      for scheme in [ColorScheme.light, .dark] {
        var text = "filters"
        let binding = Binding(get: { text }, set: { text = $0 })
        let view = VStack(alignment: .leading, spacing: 0) {
          if styleChoice == "plain" {
            TextField("Search", text: binding).textFieldStyle(.plain)
          } else if styleChoice == "automatic" {
            TextField("Tag", text: binding).textFieldStyle(.automatic)
          } else {
            TextField("Tag", text: binding)
          }
          Spacer(minLength: 0)
        }

        let (renderer, backend) = mount(view, configure: { env in
          env.configureAppearance(.iOS27)
          env.colorScheme = scheme
        })
        defer { renderer.unmount() }

        let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
        let tfProps = try XCTUnwrap(backend.liveNodes[tfID]?.props)
        XCTAssertTrue(tfProps.plainTextField, "\(styleChoice) must not enable native bordered box")
        XCTAssertEqual(tfProps.font?.size, 17, "\(styleChoice)")
        XCTAssertNil(tfProps.background, "\(styleChoice) must have no background fill")
        XCTAssertEqual(tfProps.borderWidth, 0, accuracy: 0.001, "\(styleChoice) must have no border")
        XCTAssertNil(try borderRing(for: tfID, in: backend), "\(styleChoice) must not emit rounded border ring")
      }
    }
  }

  @MainActor
  func testIOS27ExplicitFontControlSizeAndVerticalMultilinePreserved() async throws {
    // 1. Explicit font size is preserved on both single-line and vertical multiline fields.
    let (explicitRenderer, explicitBackend) = mount(
      VStack(alignment: .leading, spacing: 8) {
        TextField("Summary", text: .constant("Draft notes\nLine two"), axis: .vertical)
          .font(.system(size: 12))
          .lineLimit(2...3)
          .textFieldStyle(.roundedBorder)
          .frame(maxHeight: 58)
        TextField("Large", text: .constant("Headline"))
          .font(.system(size: 28))
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      },
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 240, height: 180)
    )
    defer { explicitRenderer.unmount() }

    let fields = explicitBackend.liveNodes.filter { $0.value.kind == .textField }
    let multilineEntry = try XCTUnwrap(fields.first { $0.value.props.multiline })
    let largeEntry = try XCTUnwrap(fields.first { !$0.value.props.multiline })
    XCTAssertEqual(multilineEntry.value.props.font?.size, 12)
    XCTAssertEqual(largeEntry.value.props.font?.size, 28)

    let largeRing = try XCTUnwrap(try borderRing(for: largeEntry.key, in: explicitBackend))
    let largeHeight = try rootFrame(largeRing.0, explicitBackend).height
    XCTAssertGreaterThan(largeHeight, 34, "Large explicit font expands field height beyond 34pt")
    XCTAssertLessThan(largeHeight, 100, "Large explicit font must not stretch to container height")

    // 2. ControlSize scaling remains monotonic in both regular VStack+Spacer and .fixedSize() layouts,
    //    with regular height in 34~35pt and never stretching to the container height.
    for useFixedSize in [false, true] {
      var heights: [Double] = []
      for controlSize in [ControlSize.mini, .small, .regular, .large] {
        let view = VStack(alignment: .leading, spacing: 0) {
          if useFixedSize {
            TextField("Value", text: .constant("Text"))
              .textFieldStyle(.roundedBorder)
              .controlSize(controlSize)
              .fixedSize()
          } else {
            TextField("Value", text: .constant("Text"))
              .textFieldStyle(.roundedBorder)
              .controlSize(controlSize)
          }
          Spacer(minLength: 0)
        }
        let (renderer, backend) = mount(
          view,
          configure: { env in
            env.configureAppearance(.iOS27)
          },
          size: Size(width: 240, height: 160)
        )
        defer { renderer.unmount() }

        let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
        let containerID = try XCTUnwrap(chromeContainerID(for: tfID, in: backend))
        let (ringID, _) = try XCTUnwrap(try borderRing(for: tfID, in: backend))
        let containerFrame = try rootFrame(containerID, backend)
        let ringFrame = try rootFrame(ringID, backend)
        XCTAssertEqual(containerFrame, ringFrame)
        XCTAssertLessThan(ringFrame.height, 100, "Field must not expand to fill stack height")
        if useFixedSize {
          XCTAssertLessThan(ringFrame.width, 240, ".fixedSize() field keeps intrinsic width")
        } else {
          XCTAssertEqual(ringFrame.width, 240, accuracy: 0.5)
        }
        if controlSize == .regular {
          XCTAssertGreaterThanOrEqual(ringFrame.height, 34.0 - 0.01)
          XCTAssertLessThanOrEqual(ringFrame.height, 35.0 + 0.01)
        }
        heights.append(ringFrame.height)
      }
      XCTAssertLessThan(heights[0], heights[1], "mini < small (fixedSize=\(useFixedSize))")
      XCTAssertLessThan(heights[1], heights[2], "small < regular (fixedSize=\(useFixedSize))")
      XCTAssertLessThan(heights[2], heights[3], "regular < large (fixedSize=\(useFixedSize))")
    }
  }

  @MainActor
  func testDisabledFieldsDimTextPreserveSecureMaskingAndIgnoreEdits() async throws {
    for appearance in [CrossSwiftUIAppearance.iOS27, .macOS27] {
      for scheme in [ColorScheme.light, .dark] {
        var plainValue = "Locked"
        var secretValue = "demo-secret"
        var editorValue = "Read only\nLine two"
        let view = VStack(spacing: 8) {
          TextField("Title", text: Binding(get: { plainValue }, set: { plainValue = $0 }))
            .textFieldStyle(.roundedBorder)
            .disabled(true)
          SecureField("Passcode", text: Binding(get: { secretValue }, set: { secretValue = $0 }))
            .textFieldStyle(.roundedBorder)
            .disabled(true)
          TextEditor(text: Binding(get: { editorValue }, set: { editorValue = $0 }))
            .frame(height: 56)
            .disabled(true)
        }

        let (renderer, backend) = mount(
          view,
          configure: { env in
            env.configureAppearance(appearance)
            env.colorScheme = scheme
          },
          size: Size(width: 240, height: 220)
        )
        defer { renderer.unmount() }

        let fields = backend.liveNodes.filter { $0.value.kind == .textField }
        XCTAssertEqual(fields.count, 3)

        let textEntry = try XCTUnwrap(fields.first { !$0.value.props.secure && !$0.value.props.multiline })
        let secureEntry = try XCTUnwrap(fields.first { $0.value.props.secure })
        let editorEntry = try XCTUnwrap(fields.first { $0.value.props.multiline })

        for entry in [textEntry, secureEntry, editorEntry] {
          XCTAssertFalse(entry.value.props.enabled)
          let fg = try XCTUnwrap(entry.value.props.foreground).resolve(in: backend.environment)
          XCTAssertGreaterThan(Double(fg.opacity), 0.2)
          XCTAssertLessThan(Double(fg.opacity), 0.5, "Disabled field text must be visibly weakened")
        }

        // SecureField keeps secure flag and never copies secret into accessibility strings.
        XCTAssertTrue(secureEntry.value.props.secure)
        XCTAssertFalse(secureEntry.value.props.accessibilityLabel.contains("demo-secret"))

        // Disabled editors do not write back text mutations.
        backend.simulateText(textEntry.key, "Mutated")
        backend.simulateText(secureEntry.key, "changed-secret")
        backend.simulateText(editorEntry.key, "Edited")
        XCTAssertEqual(plainValue, "Locked")
        XCTAssertEqual(secretValue, "demo-secret")
        XCTAssertEqual(editorValue, "Read only\nLine two")
      }
    }
  }

  @MainActor
  func testMacOS27ParentBorderSmallControlSizeFocusRetentionAndSubmit() async throws {
    var username = "Ada"
    var isFocused = false
    var submitCount = 0

    let host = FocusableFieldHost(
      text: Binding(get: { username }, set: { username = $0 }),
      onFocusChange: { isFocused = $0 },
      onSubmitAction: { submitCount += 1 }
    )
    let (renderer, backend) = mount(host, configure: { env in
      env.configureHostAppearance(default: .macOS27, processEnvironment: [:])
      env.colorScheme = .light
    })
    defer { renderer.unmount() }

    let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
    let tfProps = try XCTUnwrap(backend.liveNodes[tfID]?.props)
    XCTAssertTrue(tfProps.plainTextField)
    XCTAssertEqual(tfProps.font?.size, 13)

    let containerID = try XCTUnwrap(chromeContainerID(for: tfID, in: backend))
    let containerProps = try XCTUnwrap(backend.liveNodes[containerID]?.props)
    XCTAssertEqual(containerProps.cornerRadius, 6, accuracy: 0.01)
    XCTAssertEqual(containerProps.borderWidth, 1.0, accuracy: 0.01, "macOS 27 resting border lives on direct parent chrome at 1pt")
    XCTAssertNil(try borderRing(for: tfID, in: backend), "macOS 27 must not emit a duplicate overlay border ring")
    XCTAssertEqual(
      backend.liveNodes.values.filter { $0.props.borderWidth > 0 }.count,
      1,
      "Only the direct parent chrome container should draw the desktop field border"
    )
    let restingBorderColor = try XCTUnwrap(containerProps.borderColor).resolve(in: backend.environment)
    XCTAssertGreaterThan(Double(restingBorderColor.opacity), 0.1)
    XCTAssertLessThan(Double(restingBorderColor.opacity), 0.3)

    let regularHeight = try rootFrame(containerID, backend).height
    XCTAssertLessThan(regularHeight, 40)
    let originalEditorFrame = try XCTUnwrap(backend.nodeFrames[tfID])
    let lightBg = try XCTUnwrap(containerProps.background).resolve(in: backend.environment)
    XCTAssertEqual(Double(lightBg.red), 1.0, accuracy: 0.01)
    XCTAssertEqual(Double(lightBg.opacity), 1.0, accuracy: 0.01)

    // Focusing updates @FocusState and direct parent focus border (1pt -> 2pt) while keeping the
    // exact same native TextField node mounted and its frame stable.
    renderer.dispatchFocusChanged(tfID, focused: true)
    XCTAssertTrue(isFocused)
    XCTAssertEqual(renderer.firstNodeID(of: .textField), tfID, "Native editor must remain mounted on focus")
    XCTAssertEqual(backend.liveNodes[tfID]?.props.focusRequested, true)
    XCTAssertEqual(try XCTUnwrap(backend.liveNodes[containerID]?.props.borderWidth), 2.0, accuracy: 0.01)
    XCTAssertNil(try borderRing(for: tfID, in: backend))
    XCTAssertEqual(backend.nodeFrames[tfID], originalEditorFrame)

    backend.simulateSubmit(tfID)
    XCTAssertEqual(submitCount, 1)

    renderer.dispatchFocusChanged(tfID, focused: false)
    XCTAssertFalse(isFocused)
    XCTAssertEqual(backend.liveNodes[tfID]?.props.focusRequested, false)
    XCTAssertEqual(try XCTUnwrap(backend.liveNodes[containerID]?.props.borderWidth), 1.0, accuracy: 0.01)
    XCTAssertEqual(backend.nodeFrames[tfID], originalEditorFrame)

    // Small macOS 27 controlSize scales font to 11pt, radius to 5pt, and smaller height than regular.
    let (smallRenderer, smallBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Tag", text: .constant("v2.4"))
          .textFieldStyle(.roundedBorder)
          .controlSize(.small)
        Spacer(minLength: 0)
      },
      configure: { env in
        env.configureAppearance(.macOS27)
      }
    )
    defer { smallRenderer.unmount() }
    let smallTF = try XCTUnwrap(smallRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(smallBackend.liveNodes[smallTF]?.props.font?.size, 11)
    let smallContainerID = try XCTUnwrap(chromeContainerID(for: smallTF, in: smallBackend))
    let smallContainerProps = try XCTUnwrap(smallBackend.liveNodes[smallContainerID]?.props)
    XCTAssertEqual(smallContainerProps.cornerRadius, 5, accuracy: 0.01)
    XCTAssertEqual(smallContainerProps.borderWidth, 1.0, accuracy: 0.01)
    XCTAssertNil(try borderRing(for: smallTF, in: smallBackend))
    XCTAssertLessThan(try rootFrame(smallContainerID, smallBackend).height, regularHeight)
  }

  @MainActor
  func testIOS27TextEditorDefaultAndScrollContentBackgroundHidden() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let (defaultRenderer, defaultBackend) = mount(
        TextEditor(text: .constant("Line 1\nLine 2"))
          .frame(height: 56),
        configure: { env in
          env.configureAppearance(.iOS27)
          env.colorScheme = scheme
        }
      )
      defer { defaultRenderer.unmount() }

      let tfID = try XCTUnwrap(defaultRenderer.firstNodeID(of: .textField))
      let tfProps = try XCTUnwrap(defaultBackend.liveNodes[tfID]?.props)
      XCTAssertTrue(tfProps.multiline)
      XCTAssertTrue(tfProps.plainTextField, "iOS 27 TextEditor must not emit native GTK bordered box")
      XCTAssertEqual(tfProps.font?.size, 17)

      let surfaceNode = try XCTUnwrap(defaultBackend.liveNodes.values.first {
        $0.kind == .container && $0.props.background != nil
      })
      let bg = try XCTUnwrap(surfaceNode.props.background).resolve(in: defaultBackend.environment)
      let expectedChannel = scheme == .dark ? 0.0 : 1.0
      XCTAssertEqual(Double(bg.red), expectedChannel, accuracy: 0.01)
      XCTAssertEqual(Double(bg.green), expectedChannel, accuracy: 0.01)
      XCTAssertEqual(Double(bg.blue), expectedChannel, accuracy: 0.01)
      XCTAssertEqual(Double(bg.opacity), 1.0, accuracy: 0.01)
    }

    // Explicit font and .scrollContentBackground(.hidden) are preserved.
    let (hiddenRenderer, hiddenBackend) = mount(
      TextEditor(text: .constant("Notes"))
        .font(.system(size: 12))
        .scrollContentBackground(.hidden)
        .frame(height: 56),
      configure: { env in
        env.configureAppearance(.iOS27)
      }
    )
    defer { hiddenRenderer.unmount() }

    let hiddenTF = try XCTUnwrap(hiddenRenderer.firstNodeID(of: .textField))
    let hiddenProps = try XCTUnwrap(hiddenBackend.liveNodes[hiddenTF]?.props)
    XCTAssertTrue(hiddenProps.plainTextField)
    XCTAssertEqual(hiddenProps.font?.size, 12)
    XCTAssertFalse(hiddenBackend.liveNodes.values.contains { $0.props.background != nil })
  }

  @MainActor
  func testFormsLiveAppearanceSwitchAndUnconfiguredFallbackRemainIntact() async throws {
    // 1. Desktop macOS 27 grouped Form keeps inline trailing-aligned automatic TextField without
    //    field border (distinct from Section's 1pt/10pt card border), while explicit .roundedBorder
    //    still renders its own 1pt/6pt direct-parent field border inside the Section without a
    //    duplicate overlay ring.
    let (macFormRenderer, macFormBackend) = mount(
      Form {
        Section("App") {
          TextField("Application Name", text: .constant("CrossSwift"))
          TextField("Endpoint", text: .constant("https://example.com"))
            .textFieldStyle(.roundedBorder)
        }
      }
      .formStyle(.grouped),
      configure: { env in
        env.configureAppearance(.macOS27)
      },
      size: Size(width: 360, height: 240)
    )
    defer { macFormRenderer.unmount() }

    let formFields = macFormBackend.liveNodes.filter { $0.value.kind == .textField }
    let inlineEntry = try XCTUnwrap(formFields.first { $0.value.props.placeholder == "Application Name" })
    let roundedEntry = try XCTUnwrap(formFields.first { $0.value.props.placeholder == "Endpoint" })

    XCTAssertEqual(inlineEntry.value.props.textAlignment, .trailing)
    XCTAssertTrue(inlineEntry.value.props.plainTextField)
    XCTAssertEqual(inlineEntry.value.props.borderWidth, 0, accuracy: 0.001)
    XCTAssertNil(chromeContainerID(for: inlineEntry.key, in: macFormBackend))
    XCTAssertNil(try borderRing(for: inlineEntry.key, in: macFormBackend))
    XCTAssertTrue(macFormBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Application Name" })

    let roundedContainerID = try XCTUnwrap(chromeContainerID(for: roundedEntry.key, in: macFormBackend))
    let roundedContainerProps = try XCTUnwrap(macFormBackend.liveNodes[roundedContainerID]?.props)
    XCTAssertEqual(roundedContainerProps.borderWidth, 1.0, accuracy: 0.01)
    XCTAssertEqual(roundedContainerProps.cornerRadius, 6, accuracy: 0.01)
    XCTAssertNil(try borderRing(for: roundedEntry.key, in: macFormBackend))

    // 2. Compact iOS 27 grouped Form keeps placeholder-as-label plain row without extra label column,
    //    rendering the empty hint via a non-hit-testing composed overlay while keeping accessibility.
    let (compactFormRenderer, compactFormBackend) = mount(
      Form {
        Section("Profile") {
          TextField("Display Name", text: .constant(""))
        }
      }
      .formStyle(.grouped),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.horizontalSizeClass = .compact
      },
      size: Size(width: 360, height: 200)
    )
    defer { compactFormRenderer.unmount() }

    let compactTF = try XCTUnwrap(compactFormRenderer.firstNodeID(of: .textField))
    let compactProps = try XCTUnwrap(compactFormBackend.liveNodes[compactTF]?.props)
    XCTAssertTrue(compactProps.plainTextField)
    XCTAssertEqual(compactProps.placeholder, "")
    XCTAssertEqual(compactProps.accessibilityLabel, "Display Name")
    XCTAssertEqual(compactProps.font?.size, 17)
    XCTAssertNil(try borderRing(for: compactTF, in: compactFormBackend))
    let (compactPHID, compactPHProps) = try XCTUnwrap(
      placeholderOverlay(for: compactTF, in: compactFormBackend)
    )
    XCTAssertEqual(compactPHProps.text, "Display Name")
    XCTAssertFalse(compactPHProps.hitTesting)
    XCTAssertEqual(compactPHProps.lineLimit, 1)
    let compactTFFrame = try rootFrame(compactTF, compactFormBackend)
    let compactPHFrame = try rootFrame(compactPHID, compactFormBackend)
    XCTAssertEqual(compactPHFrame.minX, compactTFFrame.minX, accuracy: 0.5)
    XCTAssertEqual(
      compactFormBackend.liveNodes.values.filter { $0.kind == .text && $0.props.text == "Display Name" }.count,
      1,
      "Compact iOS 27 Form row must not emit a separate leading Form label column"
    )

    // 3. Live switching between .macOS27 and .iOS27 updates font, height, and dark background cleanly.
    let (liveRenderer, liveBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Mode", text: .constant("Value"))
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      },
      configure: { env in
        env.configureAppearance(.macOS27)
        env.colorScheme = .dark
      }
    )
    defer { liveRenderer.unmount() }

    let macTF = try XCTUnwrap(liveRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(liveBackend.liveNodes[macTF]?.props.font?.size, 13)
    let macContainer = try XCTUnwrap(chromeContainerID(for: macTF, in: liveBackend))
    XCTAssertEqual(try XCTUnwrap(liveBackend.liveNodes[macContainer]?.props.borderWidth), 1.0, accuracy: 0.01)
    XCTAssertNil(try borderRing(for: macTF, in: liveBackend))
    let macDarkBg = try XCTUnwrap(liveBackend.liveNodes[macContainer]?.props.background).resolve(in: liveBackend.environment)
    XCTAssertEqual(Double(macDarkBg.opacity), 1.0, accuracy: 0.01)

    liveBackend.environment.crossSwiftUIAppearance = .iOS27
    liveRenderer.setNeedsRender()
    liveRenderer.renderIfNeeded()

    let iosTF = try XCTUnwrap(liveRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(liveBackend.liveNodes[iosTF]?.props.font?.size, 17)
    let iosContainer = try XCTUnwrap(chromeContainerID(for: iosTF, in: liveBackend))
    XCTAssertEqual(try XCTUnwrap(liveBackend.liveNodes[iosContainer]?.props.borderWidth), 0.0, accuracy: 0.001)
    let (_, iosRingProps) = try XCTUnwrap(try borderRing(for: iosTF, in: liveBackend))
    XCTAssertEqual(iosRingProps.borderWidth, 0.5, accuracy: 0.01)
    let iosDarkBg = try XCTUnwrap(liveBackend.liveNodes[iosContainer]?.props.background).resolve(in: liveBackend.environment)
    XCTAssertEqual(Double(iosDarkBg.opacity), 0.0, accuracy: 0.01)
    let iosHeight = try rootFrame(iosContainer, liveBackend).height
    XCTAssertGreaterThanOrEqual(iosHeight, 34.0 - 0.01)
    XCTAssertLessThanOrEqual(iosHeight, 35.0 + 0.01)

    // 4. Unconfigured environment and native mobile takeover preserve legacy native bordered behavior.
    for configureNative in [false, true] {
      let (legacyRenderer, legacyBackend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField("Legacy", text: .constant("Val"))
            .textFieldStyle(.roundedBorder)
          Spacer(minLength: 0)
        },
        configure: { env in
          if configureNative {
            env.configureHostAppearance(
              default: .iOS27,
              processEnvironment: [:],
              disablesNativeControlOverrides: false
            )
          }
        }
      )
      defer { legacyRenderer.unmount() }

      let legacyTF = try XCTUnwrap(legacyRenderer.firstNodeID(of: .textField))
      let legacyProps = try XCTUnwrap(legacyBackend.liveNodes[legacyTF]?.props)
      XCTAssertFalse(legacyProps.plainTextField)
      XCTAssertNil(legacyProps.font)
      XCTAssertNil(try borderRing(for: legacyTF, in: legacyBackend))
    }
  }

  @MainActor
  func testIOS27ComposedPlaceholderColorsLightDarkDisabledAndIncreasedContrast() async throws {
    for scheme in [ColorScheme.light, .dark] {
      let (renderer, backend) = mount(
        Form {
          Section("Project Identity") {
            TextField("Project Name", text: .constant(""))
            TextField("Owner Email", text: .constant(""))
              .disabled(true)
          }
        }
        .formStyle(.grouped),
        configure: { env in
          env.configureAppearance(.iOS27)
          env.horizontalSizeClass = .compact
          env.colorScheme = scheme
        },
        size: Size(width: 360, height: 240)
      )
      defer { renderer.unmount() }

      let fields = backend.liveNodes.filter { $0.value.kind == .textField }
      let activeField = try XCTUnwrap(fields.first { $0.value.props.accessibilityLabel == "Project Name" })
      let disabledField = try XCTUnwrap(fields.first { $0.value.props.accessibilityLabel == "Owner Email" })

      XCTAssertEqual(activeField.value.props.placeholder, "")
      XCTAssertEqual(disabledField.value.props.placeholder, "")

      let (_, activePH) = try XCTUnwrap(placeholderOverlay(for: activeField.key, in: backend))
      let (_, disabledPH) = try XCTUnwrap(placeholderOverlay(for: disabledField.key, in: backend))

      XCTAssertEqual(activePH.text, "Project Name")
      XCTAssertEqual(activePH.lineLimit, 1)
      XCTAssertFalse(activePH.hitTesting)
      XCTAssertEqual(activePH.font?.size, 17)

      let activeColor = try XCTUnwrap(activePH.foreground).resolve(in: backend.environment)
      let disabledColor = try XCTUnwrap(disabledPH.foreground).resolve(in: backend.environment)
      XCTAssertEqual(Double(activeColor.opacity), 0.30, accuracy: 0.02, "iOS 27 placeholder opacity matches UIColor.placeholderText")
      XCTAssertLessThan(Double(disabledColor.opacity), Double(activeColor.opacity), "Disabled placeholder is softer than active placeholder")
      if scheme == .light {
        XCTAssertEqual(Double(activeColor.red), 60.0 / 255.0, accuracy: 0.02)
        XCTAssertEqual(Double(activeColor.green), 60.0 / 255.0, accuracy: 0.02)
        XCTAssertEqual(Double(activeColor.blue), 67.0 / 255.0, accuracy: 0.02)
      } else {
        XCTAssertEqual(Double(activeColor.red), 235.0 / 255.0, accuracy: 0.02)
        XCTAssertEqual(Double(activeColor.green), 235.0 / 255.0, accuracy: 0.02)
        XCTAssertEqual(Double(activeColor.blue), 245.0 / 255.0, accuracy: 0.02)
      }

      // Live contrast increase lifts placeholder opacity without losing editor identity.
      backend.environment.colorSchemeContrast = .increased
      renderer.setNeedsRender()
      renderer.renderIfNeeded()

      let (_, highContrastPH) = try XCTUnwrap(placeholderOverlay(for: activeField.key, in: backend))
      let highContrastColor = try XCTUnwrap(highContrastPH.foreground).resolve(in: backend.environment)
      XCTAssertGreaterThan(Double(highContrastColor.opacity), Double(activeColor.opacity))
    }
  }

  @MainActor
  func testIOS27VerticalMultilinePlaceholderWrapsReflowsAndRespectsLineLimit() async throws {
    let prompt = "Summarize user-facing changes (min 12 chars)…"

    // Narrow mobile width wraps the vertical placeholder to at least 2 lines and expands editor height.
    let (renderer, backend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField(prompt, text: .constant(""), axis: .vertical)
          .lineLimit(2...4)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 16),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.horizontalSizeClass = .compact
      },
      size: Size(width: 260, height: 200)
    )
    defer { renderer.unmount() }

    let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
    let tfProps = try XCTUnwrap(backend.liveNodes[tfID]?.props)
    XCTAssertTrue(tfProps.multiline)
    XCTAssertEqual(tfProps.placeholder, "")
    XCTAssertEqual(tfProps.accessibilityLabel, prompt)

    let (phID, phProps) = try XCTUnwrap(placeholderOverlay(for: tfID, in: backend))
    XCTAssertEqual(phProps.text, prompt)
    XCTAssertEqual(phProps.lineLimit, 4, ".lineLimit(2...4) propagates upper bound 4 to vertical placeholder")
    XCTAssertFalse(phProps.hitTesting)

    let narrowTFFrame = try rootFrame(tfID, backend)
    let narrowPHFrame = try rootFrame(phID, backend)
    XCTAssertGreaterThanOrEqual(narrowPHFrame.height, 34.0 - 0.5, "Wrapped 17pt placeholder spans at least 2 lines at narrow width")
    XCTAssertEqual(narrowTFFrame.height, narrowPHFrame.height, accuracy: 0.5, "Native multiline editor expands to full wrapped placeholder height")
    XCTAssertEqual(narrowTFFrame.minY, narrowPHFrame.minY, accuracy: 0.5, "Multiline placeholder aligns top-leading with editor")

    // Resizing wider allows the same placeholder to reflow naturally back to 1 line.
    renderer.resize(to: Size(width: 520, height: 200))
    renderer.renderIfNeeded()
    let (widePHID, _) = try XCTUnwrap(placeholderOverlay(for: tfID, in: backend))
    XCTAssertEqual(widePHID, phID)
    let widePHFrame = try rootFrame(widePHID, backend)
    XCTAssertLessThan(widePHFrame.height, narrowPHFrame.height, "Wider container reflows vertical placeholder to fewer lines")
    XCTAssertEqual(widePHFrame.height, 17.0, accuracy: 1.0)

    // Very narrow container with `.lineLimit(2)` caps placeholder height to 2 lines.
    let (cappedRenderer, cappedBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField(
          "Provide a thorough summary of every release note and migration detail for reviewers",
          text: .constant(""),
          axis: .vertical
        )
        .lineLimit(2)
        Spacer(minLength: 0)
      },
      configure: { env in
        env.configureAppearance(.iOS27)
      },
      size: Size(width: 140, height: 200)
    )
    defer { cappedRenderer.unmount() }

    let cappedTF = try XCTUnwrap(cappedRenderer.firstNodeID(of: .textField))
    let (cappedPHID, cappedPHProps) = try XCTUnwrap(placeholderOverlay(for: cappedTF, in: cappedBackend))
    XCTAssertEqual(cappedPHProps.lineLimit, 2)
    XCTAssertEqual(try rootFrame(cappedPHID, cappedBackend).height, 34.0, accuracy: 1.0)
  }

  @MainActor
  func testIOS27PlaceholderVisibilityTogglePreservesEditorIdentityFocusAndSiblings() async throws {
    var projectName = ""
    var ownerEmail = ""
    var releaseNotes = ""
    var currentFocus: ReleaseFormParityHost.Field? = nil
    var submitCount = 0

    let host = ReleaseFormParityHost(
      onProjectNameChange: { projectName = $0 },
      onOwnerEmailChange: { ownerEmail = $0 },
      onReleaseNotesChange: { releaseNotes = $0 },
      onFocusChange: { currentFocus = $0 },
      onSubmitNotes: { submitCount += 1 }
    )
    let (renderer, backend) = mount(
      host,
      configure: { env in
        env.configureAppearance(.iOS27)
        env.horizontalSizeClass = .compact
      },
      size: Size(width: 320, height: 420)
    )
    defer { renderer.unmount() }

    let initialFields = backend.liveNodes.filter { $0.value.kind == .textField }
    XCTAssertEqual(initialFields.count, 3)
    let projectTF = try XCTUnwrap(initialFields.first { $0.value.props.accessibilityLabel == "Project Name" }?.key)
    let emailTF = try XCTUnwrap(initialFields.first { $0.value.props.accessibilityLabel == "Owner Email" }?.key)
    let notesTF = try XCTUnwrap(initialFields.first { $0.value.props.multiline }?.key)

    // All three empty fields start with composed placeholder overlays.
    XCTAssertNotNil(placeholderOverlay(for: projectTF, in: backend))
    XCTAssertNotNil(placeholderOverlay(for: emailTF, in: backend))
    XCTAssertNotNil(placeholderOverlay(for: notesTF, in: backend))

    // Focus the multiline Release Notes field and verify @FocusState and onSubmit route through the zStack wrapper.
    renderer.dispatchFocusChanged(notesTF, focused: true)
    XCTAssertEqual(currentFocus, .releaseNotes)
    XCTAssertEqual(backend.liveNodes[notesTF]?.props.focusRequested, true)
    backend.simulateSubmit(notesTF)
    XCTAssertEqual(submitCount, 1)

    // Typing hides ONLY Release Notes' placeholder while keeping all three editors' NativeNodeIDs and focus intact.
    backend.simulateText(notesTF, "Shipped")
    XCTAssertEqual(releaseNotes, "Shipped")
    XCTAssertNil(placeholderOverlay(for: notesTF, in: backend), "Typing hides placeholder immediately")
    XCTAssertNotNil(placeholderOverlay(for: projectTF, in: backend))
    XCTAssertNotNil(placeholderOverlay(for: emailTF, in: backend))
    XCTAssertNotNil(backend.liveNodes[projectTF], "Sibling field 1 retains identity")
    XCTAssertNotNil(backend.liveNodes[emailTF], "Sibling field 2 retains identity")
    XCTAssertNotNil(backend.liveNodes[notesTF], "Active multiline editor retains identity on input")
    XCTAssertEqual(backend.liveNodes[notesTF]?.props.focusRequested, true)

    // Typing in Project Name hides its placeholder without affecting Owner Email's NativeNodeID.
    backend.simulateText(projectTF, "CrossSwift")
    XCTAssertEqual(projectName, "CrossSwift")
    XCTAssertEqual(ownerEmail, "", "Editing sibling fields must leave the owner email empty")
    XCTAssertNil(placeholderOverlay(for: projectTF, in: backend))
    XCTAssertNotNil(backend.liveNodes[emailTF])
    XCTAssertNotNil(placeholderOverlay(for: emailTF, in: backend))

    // Clearing Release Notes back to empty restores its wrapped placeholder while keeping identity and focus.
    backend.simulateText(notesTF, "")
    XCTAssertEqual(releaseNotes, "")
    let (restoredPHID, restoredPHProps) = try XCTUnwrap(placeholderOverlay(for: notesTF, in: backend))
    XCTAssertEqual(restoredPHProps.text, "Summarize user-facing changes (min 12 chars)…")
    XCTAssertFalse(restoredPHProps.hitTesting)
    XCTAssertNotNil(backend.liveNodes[notesTF])
    XCTAssertEqual(backend.liveNodes[notesTF]?.props.focusRequested, true)
    XCTAssertGreaterThanOrEqual(try rootFrame(restoredPHID, backend).height, 34.0 - 0.5)
  }

  @MainActor
  func testIOS27RoundedBorderEmptyPlaceholderZOrderAndMultilineExpansion() async throws {
    var notes = ""
    let prompt = "Summarize user-facing changes (min 12 chars)…"
    let (renderer, backend) = mount(
      StatefulVerticalFieldHost(
        prompt: prompt,
        roundedBorder: true,
        lineLimit: 2...3,
        horizontalPadding: 16,
        onTextChange: { notes = $0 }
      ),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .dark
      },
      size: Size(width: 260, height: 180)
    )
    defer { renderer.unmount() }

    let tfID = try XCTUnwrap(renderer.firstNodeID(of: .textField))
    let containerID = try XCTUnwrap(chromeContainerID(for: tfID, in: backend))
    let (phID, phProps) = try XCTUnwrap(placeholderOverlay(for: tfID, in: backend))
    let (ringID, ringProps) = try XCTUnwrap(try borderRing(for: tfID, in: backend))

    // zOrder: editor (index 0) < placeholder (index 1 inside chrome container) < overlay border ring (sibling after container).
    XCTAssertEqual(backend.childrenByParent[containerID], [tfID, phID])
    XCTAssertFalse(phProps.hitTesting)
    XCTAssertFalse(ringProps.hitTesting)

    let containerFrame = try rootFrame(containerID, backend)
    let ringFrame = try rootFrame(ringID, backend)
    let phFrame = try rootFrame(phID, backend)
    XCTAssertEqual(containerFrame, ringFrame)
    XCTAssertGreaterThan(containerFrame.height, 44.0, "Rounded border expands beyond 34pt single-line height to fit wrapped placeholder")
    XCTAssertGreaterThanOrEqual(phFrame.minX, containerFrame.minX + 7.5, "Placeholder respects rounded-field horizontal padding")
    XCTAssertGreaterThanOrEqual(phFrame.minY, containerFrame.minY + 5.5, "Placeholder respects rounded-field vertical padding")

    // Typing a short single line hides the placeholder, shrinks back to 34pt, and keeps node identity.
    backend.simulateText(tfID, "Done")
    XCTAssertEqual(notes, "Done")
    XCTAssertEqual(renderer.firstNodeID(of: .textField), tfID)
    XCTAssertEqual(backend.childrenByParent[containerID], [tfID])
    XCTAssertNil(placeholderOverlay(for: tfID, in: backend))
    let compactHeight = try rootFrame(containerID, backend).height
    XCTAssertGreaterThanOrEqual(compactHeight, 34.0 - 0.01)
    XCTAssertLessThanOrEqual(compactHeight, 35.0 + 0.01)
  }

  @MainActor
  func testIOS27PlaceholderLocalizationPromptStylingSecureAndDynamicTypeSize() async throws {
    let catalogJSON = """
    {
      "sourceLanguage": "en",
      "strings": {
        "release.notes.prompt": {
          "localizations": {
            "en": { "stringUnit": { "state": "translated", "value": "Describe user-facing release notes" } },
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "请输入面向用户的版本更新说明详情" } }
          }
        },
        "secret.passcode": {
          "localizations": {
            "en": { "stringUnit": { "state": "translated", "value": "Passcode" } },
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "安全口令" } }
          }
        }
      }
    }
    """
    XCStringsCatalog.shared.reset()
    XCStringsCatalog.shared.preferredLanguage = "en"
    defer {
      XCStringsCatalog.shared.reset()
      XCStringsCatalog.shared.preferredLanguage = nil
    }
    XCTAssertTrue(XCStringsCatalog.shared.load(data: Data(catalogJSON.utf8)))

    // 1. LocalizedStringKey & SecureField resolve dynamically with environment locale.
    var secret = ""
    let (locRenderer, locBackend) = mount(
      StatefulLocalizedFieldsHost(onSecretChange: { secret = $0 }),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.locale = Locale(identifier: "zh-Hans")
      },
      size: Size(width: 240, height: 220)
    )
    defer { locRenderer.unmount() }

    let locFields = locBackend.liveNodes.filter { $0.value.kind == .textField }
    let localizedMultiline = try XCTUnwrap(locFields.first { $0.value.props.multiline })
    let secureField = try XCTUnwrap(locFields.first { $0.value.props.secure })
    let customPromptField = try XCTUnwrap(locFields.first { !$0.value.props.multiline && !$0.value.props.secure })

    let (_, zhPH) = try XCTUnwrap(placeholderOverlay(for: localizedMultiline.key, in: locBackend))
    XCTAssertEqual(zhPH.text, "请输入面向用户的版本更新说明详情")
    XCTAssertEqual(localizedMultiline.value.props.accessibilityLabel, "请输入面向用户的版本更新说明详情")

    let (_, securePH) = try XCTUnwrap(placeholderOverlay(for: secureField.key, in: locBackend))
    XCTAssertEqual(securePH.text, "安全口令")
    XCTAssertTrue(secureField.value.props.secure)
    XCTAssertEqual(secureField.value.props.accessibilityLabel, "安全口令")
    locBackend.simulateText(secureField.key, "top-secret-42")
    XCTAssertEqual(secret, "top-secret-42")
    XCTAssertNil(placeholderOverlay(for: secureField.key, in: locBackend))
    XCTAssertFalse(try XCTUnwrap(locBackend.liveNodes[secureField.key]?.props.accessibilityLabel).contains("top-secret-42"))
    XCTAssertFalse(locBackend.liveNodes.values.contains { $0.kind == .text && $0.props.text.contains("top-secret-42") })

    let (_, customPH) = try XCTUnwrap(placeholderOverlay(for: customPromptField.key, in: locBackend))
    XCTAssertEqual(customPromptField.value.props.accessibilityLabel, "Raw", "accessibilityLabel uses real title, not prompt")
    XCTAssertEqual(customPromptField.value.props.placeholder, "")
    XCTAssertEqual(customPH.text, "Custom Hint")
    let customColor = try XCTUnwrap(customPH.foreground).resolve(in: locBackend.environment)
    let expectedOrange = Color.orange.resolve(in: locBackend.environment)
    XCTAssertEqual(Double(customColor.red), Double(expectedOrange.red), accuracy: 0.02)
    XCTAssertEqual(Double(customColor.green), Double(expectedOrange.green), accuracy: 0.02)

    // Switching locale back to English updates placeholder text dynamically.
    locBackend.environment.locale = Locale(identifier: "en")
    locRenderer.setNeedsRender()
    locRenderer.renderIfNeeded()
    let (_, enPH) = try XCTUnwrap(placeholderOverlay(for: localizedMultiline.key, in: locBackend))
    XCTAssertEqual(enPH.text, "Describe user-facing release notes")

    // 2. Dynamic Type scales both editor and placeholder fonts monotonically and grows multiline height.
    var fontSizes: [CGFloat] = []
    var multilineHeights: [Double] = []
    for typeSize in [DynamicTypeSize.xSmall, .large, .xxxLarge] {
      let (dtRenderer, dtBackend) = mount(
        VStack(alignment: .leading, spacing: 0) {
          TextField("Summarize user-facing changes (min 12 chars)…", text: .constant(""), axis: .vertical)
            .dynamicTypeSize(typeSize)
          Spacer(minLength: 0)
        },
        configure: { env in
          env.configureAppearance(.iOS27)
        },
        size: Size(width: 240, height: 220)
      )
      defer { dtRenderer.unmount() }

      let tfID = try XCTUnwrap(dtRenderer.firstNodeID(of: .textField))
      let (phID, phProps) = try XCTUnwrap(placeholderOverlay(for: tfID, in: dtBackend))
      let tfFontSize = try XCTUnwrap(dtBackend.liveNodes[tfID]?.props.font?.size)
      let phFontSize = try XCTUnwrap(phProps.font?.size)
      XCTAssertEqual(tfFontSize, phFontSize, "Editor and placeholder must share Dynamic Type font size")
      if typeSize == .large {
        XCTAssertEqual(tfFontSize, 17)
      }
      fontSizes.append(tfFontSize)
      multilineHeights.append(try rootFrame(phID, dtBackend).height)
    }
    XCTAssertLessThan(fontSizes[0], fontSizes[1], "xSmall < large")
    XCTAssertLessThan(fontSizes[1], fontSizes[2], "large < xxxLarge")
    XCTAssertLessThan(multilineHeights[0], multilineHeights[2], "Larger Dynamic Type expands wrapped placeholder height")
  }

  @MainActor
  func testIOS27PlaceholderHitTestPassthroughAndElementTreeStability() async throws {
    // Exercises the non-coalescing Renderer + Element tree path (used by HarmonyOS)
    // and verifies pointer hit-testing passes through line 2 of a wrapped placeholder
    // directly onto the native editor, while keeping NodeID stable across edits.
    var notes = ""
    let backend = ConfigurableRenderBackend { env in
      env.configureAppearance(.iOS27)
      env.horizontalSizeClass = .compact
    }
    let renderer = Renderer(
      backend: backend,
      root: AnyView(
        StatefulVerticalFieldHost(
          prompt: "Summarize user-facing changes (min 12 chars)…",
          roundedBorder: false,
          lineLimit: 2...4,
          horizontalPadding: 0,
          onTextChange: { notes = $0 }
        )
      ),
      size: Size(width: 240, height: 180),
      layoutEngine: LayoutEngine(leafMeasurer: DeterministicLeafMeasurer())
    )
    renderer.mount()
    defer { renderer.unmount() }

    func firstElement(in node: Element, matching predicate: (Element) -> Bool) -> Element? {
      if predicate(node) { return node }
      for child in node.children {
        if let found = firstElement(in: child, matching: predicate) { return found }
      }
      return nil
    }

    let rootTree = try XCTUnwrap(renderer.tree)
    let editorEl = try XCTUnwrap(firstElement(in: rootTree) { $0.kind == .textField })
    let placeholderEl = try XCTUnwrap(firstElement(in: rootTree) { $0.kind == .text && !$0.props.hitTesting })
    XCTAssertTrue(placeholderEl.props.accessibilityHidden)
    XCTAssertGreaterThanOrEqual(placeholderEl.frame.height, 34.0 - 0.5)

    // Pointer hit-testing on BOTH line 1 and line 2 of the placeholder must pass through to `.textField`.
    let line1Point = Point(x: placeholderEl.frame.minX + 12, y: placeholderEl.frame.minY + 8)
    let line2Point = Point(x: placeholderEl.frame.minX + 12, y: placeholderEl.frame.maxY - 6)
    let hit1 = PointerGestureArbiter().hitTest(rootTree, at: line1Point)
    let hit2 = PointerGestureArbiter().hitTest(rootTree, at: line2Point)
    XCTAssertEqual(hit1.first?.id, editorEl.id, "Line 1 tap passes through placeholder to editor")
    XCTAssertEqual(hit2.first?.id, editorEl.id, "Line 2 tap passes through placeholder to editor")

    // Typing hides the placeholder and preserves the editor's Element NodeID; clearing restores it.
    let initialEditorID = editorEl.id
    _ = renderer.input(id: initialEditorID, event: 7, text: "Typed")
    renderer.renderIfNeeded()
    XCTAssertEqual(notes, "Typed")
    let typedTree = try XCTUnwrap(renderer.tree)
    let typedEditor = try XCTUnwrap(firstElement(in: typedTree) { $0.kind == .textField })
    XCTAssertEqual(typedEditor.id, initialEditorID)
    XCTAssertNil(firstElement(in: typedTree) { $0.kind == .text && !$0.props.hitTesting })

    _ = renderer.input(id: initialEditorID, event: 7, text: "")
    renderer.renderIfNeeded()
    XCTAssertEqual(notes, "")
    let clearedTree = try XCTUnwrap(renderer.tree)
    let clearedEditor = try XCTUnwrap(firstElement(in: clearedTree) { $0.kind == .textField })
    XCTAssertEqual(clearedEditor.id, initialEditorID)
    XCTAssertNotNil(firstElement(in: clearedTree) { $0.kind == .text && !$0.props.hitTesting })
  }

  @MainActor
  func testIOS27EmptyFieldLiveAppearanceSwitchRestoresMacOS27AndNativeTakeover() async throws {
    // 1. Live switching .iOS27 -> .macOS27 -> .iOS27 on an empty field cleanly removes and restores composed placeholder.
    let (renderer, backend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Project Name", text: .constant(""))
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      },
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .light
      }
    )
    defer { renderer.unmount() }

    let iosTF = try XCTUnwrap(renderer.firstNodeID(of: .textField))
    XCTAssertEqual(backend.liveNodes[iosTF]?.props.placeholder, "")
    XCTAssertNotNil(placeholderOverlay(for: iosTF, in: backend))

    backend.environment.crossSwiftUIAppearance = .macOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let macTF = try XCTUnwrap(renderer.firstNodeID(of: .textField))
    XCTAssertEqual(backend.liveNodes[macTF]?.props.placeholder, "Project Name")
    XCTAssertNil(placeholderOverlay(for: macTF, in: backend), "macOS 27 must restore native placeholder with no composed text overlay")
    XCTAssertFalse(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Project Name" })

    backend.environment.crossSwiftUIAppearance = .iOS27
    renderer.setNeedsRender()
    renderer.renderIfNeeded()

    let restoredTF = try XCTUnwrap(renderer.firstNodeID(of: .textField))
    XCTAssertEqual(backend.liveNodes[restoredTF]?.props.placeholder, "")
    XCTAssertNotNil(placeholderOverlay(for: restoredTF, in: backend))

    // 2. Native mobile takeover (disablesNativeControlOverrides: false) keeps native placeholder untouched.
    let (nativeRenderer, nativeBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Native Hint", text: .constant(""), axis: .vertical)
        Spacer(minLength: 0)
      },
      configure: { env in
        env.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      }
    )
    defer { nativeRenderer.unmount() }

    let nativeTF = try XCTUnwrap(nativeRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(nativeBackend.liveNodes[nativeTF]?.props.placeholder, "Native Hint")
    XCTAssertNil(placeholderOverlay(for: nativeTF, in: nativeBackend))
  }

  @MainActor
  func testTextFieldTitleAndPromptSeparationAcrossFormLocalizationFallbackAndMacOS27() async throws {
    let catalogJSON = """
    {
      "sourceLanguage": "en",
      "strings": {
        "field.email.title": {
          "localizations": {
            "en": { "stringUnit": { "state": "translated", "value": "Work Email" } },
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "工作邮箱" } }
          }
        },
        "field.email.prompt": {
          "localizations": {
            "en": { "stringUnit": { "state": "translated", "value": "name@example.com" } },
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "请输入公司邮箱" } }
          }
        },
        "field.pass.title": {
          "localizations": {
            "en": { "stringUnit": { "state": "translated", "value": "Passcode" } },
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "登录口令" } }
          }
        },
        "field.pass.prompt": {
          "localizations": {
            "en": { "stringUnit": { "state": "translated", "value": "At least 8 chars" } },
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "最少8位字符" } }
          }
        },
        "field.fallback.prompt": {
          "localizations": {
            "en": { "stringUnit": { "state": "translated", "value": "Fallback Search Hint" } },
            "zh-Hans": { "stringUnit": { "state": "translated", "value": "无标题搜索提示" } }
          }
        }
      }
    }
    """
    XCStringsCatalog.shared.reset()
    XCStringsCatalog.shared.preferredLanguage = "en"
    defer {
      XCStringsCatalog.shared.reset()
      XCStringsCatalog.shared.preferredLanguage = nil
    }
    XCTAssertTrue(XCStringsCatalog.shared.load(data: Data(catalogJSON.utf8)))

    // 1. Wide iOS 27 Form: outer labels & accessibility use real localized titles;
    //    composed placeholders use localized custom-styled prompts; empty title falls back to prompt.
    let (wideRenderer, wideBackend) = mount(
      Form {
        Section("Account") {
          TextField(
            "field.email.title",
            text: .constant(""),
            prompt: Text("field.email.prompt")
              .foregroundColor(.orange)
              .font(.system(size: 15).italic(true))
              .kerning(0.5)
          )
          SecureField(
            "field.pass.title",
            text: .constant(""),
            prompt: Text("field.pass.prompt").fontWeight(.semibold)
          )
          TextField(
            "",
            text: .constant(""),
            prompt: Text("field.fallback.prompt")
          )
          TextField(
            "Explicit Empty Prompt",
            text: .constant(""),
            prompt: Text("")
          )
        }
      }
      .formStyle(.grouped),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.horizontalSizeClass = .regular
        env.locale = Locale(identifier: "zh-Hans")
      },
      size: Size(width: 680, height: 360)
    )
    defer { wideRenderer.unmount() }

    func formLabelTexts(in backend: FakeNativeBackend) -> Set<String> {
      Set(
        backend.liveNodes.values
          .filter { $0.kind == .text && $0.props.hitTesting }
          .map(\.props.text)
      )
    }

    let zhLabels = formLabelTexts(in: wideBackend)
    XCTAssertTrue(zhLabels.contains("工作邮箱"), "Form outer label must use real localized title")
    XCTAssertTrue(zhLabels.contains("登录口令"), "SecureField Form outer label must use real localized title")
    XCTAssertTrue(zhLabels.contains("Explicit Empty Prompt"))
    XCTAssertFalse(zhLabels.contains("请输入公司邮箱"), "Prompt must not replace outer Form label")
    XCTAssertFalse(zhLabels.contains("最少8位字符"), "SecureField prompt must not replace outer Form label")
    XCTAssertFalse(zhLabels.contains("无标题搜索提示"), "Empty title must not synthesize a Form outer label from prompt")

    let zhFields = wideBackend.liveNodes.filter { $0.value.kind == .textField }
    XCTAssertEqual(zhFields.count, 4)

    let emailField = try XCTUnwrap(zhFields.first { $0.value.props.accessibilityLabel == "工作邮箱" })
    let passField = try XCTUnwrap(zhFields.first { $0.value.props.secure && $0.value.props.accessibilityLabel == "登录口令" })
    let fallbackField = try XCTUnwrap(zhFields.first { $0.value.props.accessibilityLabel == "无标题搜索提示" })
    let emptyPromptField = try XCTUnwrap(zhFields.first { $0.value.props.accessibilityLabel == "Explicit Empty Prompt" })

    for field in [emailField, passField, fallbackField, emptyPromptField] {
      XCTAssertEqual(field.value.props.placeholder, "", "Composed iOS 27 field keeps native placeholder empty")
    }

    let (_, emailPH) = try XCTUnwrap(placeholderOverlay(for: emailField.key, in: wideBackend))
    XCTAssertEqual(emailPH.text, "请输入公司邮箱")
    XCTAssertEqual(emailPH.font?.size, 15)
    XCTAssertEqual(emailPH.font?.isItalic, true)
    XCTAssertEqual(emailPH.tracking, 0.5, accuracy: 0.01)
    XCTAssertFalse(emailPH.hitTesting)
    let emailPHColor = try XCTUnwrap(emailPH.foreground).resolve(in: wideBackend.environment)
    let orangeResolved = Color.orange.resolve(in: wideBackend.environment)
    XCTAssertEqual(Double(emailPHColor.red), Double(orangeResolved.red), accuracy: 0.02)
    XCTAssertEqual(Double(emailPHColor.green), Double(orangeResolved.green), accuracy: 0.02)

    let (_, passPH) = try XCTUnwrap(placeholderOverlay(for: passField.key, in: wideBackend))
    XCTAssertEqual(passPH.text, "最少8位字符")
    XCTAssertEqual(passPH.font?.weight, .semibold)
    XCTAssertFalse(passPH.hitTesting)

    let (_, fallbackPH) = try XCTUnwrap(placeholderOverlay(for: fallbackField.key, in: wideBackend))
    XCTAssertEqual(fallbackPH.text, "无标题搜索提示")
    XCTAssertFalse(fallbackPH.hitTesting)

    XCTAssertNil(
      placeholderOverlay(for: emptyPromptField.key, in: wideBackend),
      "Explicit empty prompt suppresses placeholder overlay while preserving title label & accessibility"
    )

    // Switching locale dynamically updates both Form outer labels and composed placeholders.
    wideBackend.environment.locale = Locale(identifier: "en")
    wideRenderer.setNeedsRender()
    wideRenderer.renderIfNeeded()

    let enLabels = formLabelTexts(in: wideBackend)
    XCTAssertTrue(enLabels.contains("Work Email"))
    XCTAssertTrue(enLabels.contains("Passcode"))
    XCTAssertFalse(enLabels.contains("name@example.com"))
    XCTAssertFalse(enLabels.contains("At least 8 chars"))

    XCTAssertEqual(wideBackend.liveNodes[emailField.key]?.props.accessibilityLabel, "Work Email")
    XCTAssertEqual(wideBackend.liveNodes[passField.key]?.props.accessibilityLabel, "Passcode")
    XCTAssertEqual(wideBackend.liveNodes[fallbackField.key]?.props.accessibilityLabel, "Fallback Search Hint")
    XCTAssertEqual(try XCTUnwrap(placeholderOverlay(for: emailField.key, in: wideBackend)).1.text, "name@example.com")
    XCTAssertEqual(try XCTUnwrap(placeholderOverlay(for: passField.key, in: wideBackend)).1.text, "At least 8 chars")
    XCTAssertEqual(try XCTUnwrap(placeholderOverlay(for: fallbackField.key, in: wideBackend)).1.text, "Fallback Search Hint")

    // 2. Compact iOS 27 Form: accessibility uses real title while composed placeholder displays prompt.
    let (compactRenderer, compactBackend) = mount(
      Form {
        Section("Contact") {
          TextField("Owner Email", text: .constant(""), prompt: Text("name@example.com").foregroundColor(.blue))
        }
      }
      .formStyle(.grouped),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.horizontalSizeClass = .compact
      },
      size: Size(width: 340, height: 220)
    )
    defer { compactRenderer.unmount() }

    let compactTF = try XCTUnwrap(compactRenderer.firstNodeID(of: .textField))
    XCTAssertEqual(compactBackend.liveNodes[compactTF]?.props.accessibilityLabel, "Owner Email")
    XCTAssertEqual(compactBackend.liveNodes[compactTF]?.props.placeholder, "")
    let (_, compactPH) = try XCTUnwrap(placeholderOverlay(for: compactTF, in: compactBackend))
    XCTAssertEqual(compactPH.text, "name@example.com")
    XCTAssertFalse(compactPH.hitTesting)
    XCTAssertFalse(formLabelTexts(in: compactBackend).contains("Owner Email"))

    // 3. macOS 27 desktop Form & roundedBorder field: title stays in outer label & accessibility,
    //    prompt stays in native placeholder, desktop chrome and custom font remain untouched.
    let (macFormRenderer, macFormBackend) = mount(
      Form {
        Section("Contact") {
          TextField("Owner Email", text: .constant(""), prompt: Text("name@example.com"))
        }
      }
      .formStyle(.grouped),
      configure: { env in
        env.configureAppearance(.macOS27)
        env.horizontalSizeClass = .regular
      },
      size: Size(width: 480, height: 220)
    )
    defer { macFormRenderer.unmount() }

    let macFormLabels = formLabelTexts(in: macFormBackend)
    XCTAssertTrue(macFormLabels.contains("Owner Email"))
    XCTAssertFalse(macFormLabels.contains("name@example.com"))
    let macFormTF = try XCTUnwrap(macFormRenderer.firstNodeID(of: .textField))
    let macFormProps = try XCTUnwrap(macFormBackend.liveNodes[macFormTF]?.props)
    XCTAssertEqual(macFormProps.placeholder, "name@example.com")
    XCTAssertEqual(macFormProps.accessibilityLabel, "Owner Email")
    XCTAssertEqual(macFormProps.textAlignment, .trailing)
    XCTAssertNil(placeholderOverlay(for: macFormTF, in: macFormBackend))

    let (macRoundedRenderer, macRoundedBackend) = mount(
      VStack(alignment: .leading, spacing: 0) {
        TextField("Release Tag", text: .constant(""), prompt: Text("v2.7.0"))
          .font(.system(size: 16))
          .textFieldStyle(.roundedBorder)
        Spacer(minLength: 0)
      },
      configure: { env in
        env.configureAppearance(.macOS27)
      },
      size: Size(width: 260, height: 120)
    )
    defer { macRoundedRenderer.unmount() }

    let macRoundedTF = try XCTUnwrap(macRoundedRenderer.firstNodeID(of: .textField))
    let macRoundedProps = try XCTUnwrap(macRoundedBackend.liveNodes[macRoundedTF]?.props)
    XCTAssertEqual(macRoundedProps.placeholder, "v2.7.0")
    XCTAssertEqual(macRoundedProps.accessibilityLabel, "Release Tag")
    XCTAssertEqual(macRoundedProps.font?.size, 16)
    XCTAssertNil(placeholderOverlay(for: macRoundedTF, in: macRoundedBackend))
    let macContainer = try XCTUnwrap(chromeContainerID(for: macRoundedTF, in: macRoundedBackend))
    XCTAssertEqual(try XCTUnwrap(macRoundedBackend.liveNodes[macContainer]?.props.cornerRadius), 6, accuracy: 0.01)
    XCTAssertEqual(try XCTUnwrap(macRoundedBackend.liveNodes[macContainer]?.props.borderWidth), 1.0, accuracy: 0.01)
    XCTAssertNil(try borderRing(for: macRoundedTF, in: macRoundedBackend))
  }
}
