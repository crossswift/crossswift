import XCTest
@testable import CrossSwiftUIRuntime

private struct PushedInlineNavigationHost: View {
  let title: String
  let trailingTitle: String
  let onTrailingTap: () -> Void

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 12) {
        NavigationLink("Open Detail") {
          VStack(alignment: .leading, spacing: 12) {
            Text("Detail Body")
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .navigationTitle(title)
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .primaryAction) {
              Button(trailingTitle) {
                onTrailingTap()
              }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .navigationTitle("Root Home")
      .navigationBarTitleDisplayMode(.inline)
    }
    .tint(.blue)
  }
}

private struct MultiToolbarControlsHost: View {
  let title: String
  let onIconTap: () -> Void
  let onPrimaryTap: () -> Void
  let onSecondaryTap: () -> Void

  var body: some View {
    NavigationStack {
      VStack {
        NavigationLink("Open Multi") {
          Text("Multi Body")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .primaryAction) {
                Button(action: onIconTap) {
                  Image(systemName: "plus")
                }
                .accessibilityLabel("Add Item")
              }
              ToolbarItem(placement: .primaryAction) {
                Button("Share") {
                  onPrimaryTap()
                }
              }
              ToolbarItem(placement: .cancellationAction) {
                Button("Info") {
                  onSecondaryTap()
                }
              }
            }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .navigationTitle("Root")
    }
    .tint(.blue)
  }
}

private struct DualTextTrailingHost: View {
  let title: String
  let firstButtonTitle: String
  let secondButtonTitle: String
  let onFirstTap: () -> Void
  let onSecondTap: () -> Void

  var body: some View {
    NavigationStack {
      VStack {
        NavigationLink("Open Dual") {
          Text("Dual Body")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .primaryAction) {
                Button(firstButtonTitle) {
                  onFirstTap()
                }
              }
              ToolbarItem(placement: .primaryAction) {
                Button(secondButtonTitle) {
                  onSecondTap()
                }
              }
            }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .navigationTitle("Home")
    }
    .tint(.blue)
  }
}

private struct ToolbarButtonVariantsHost: View {
  let onDestructiveTap: () -> Void
  let onDisabledTap: () -> Void
  let onProminentTap: () -> Void

  var body: some View {
    NavigationStack {
      VStack {
        Text("Root Variants")
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      .navigationTitle("Variants")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("A") {}
        }
        ToolbarItem(placement: .primaryAction) {
          Button("Delete", role: .destructive) {
            onDestructiveTap()
          }
        }
        ToolbarItem(placement: .primaryAction) {
          Button("Locked") {
            onDisabledTap()
          }
          .disabled(true)
        }
        ToolbarItem(placement: .primaryAction) {
          Button("Apply") {
            onProminentTap()
          }
          .buttonStyle(.borderedProminent)
        }
      }
    }
    .tint(.blue)
  }
}

private struct CustomForegroundToolbarHost: View {
  var body: some View {
    NavigationStack {
      Text("Custom Ink Content")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle("Custom Ink")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button {} label: {
              Image(systemName: "star.fill")
                .foregroundStyle(Color(hex: 0xFF8D28))
            }
            .accessibilityLabel("Favorite")
          }
          ToolbarItem(placement: .primaryAction) {
            Button {} label: {
              Text("Save")
                .foregroundColor(Color(hex: 0x34C759))
            }
          }
        }
    }
    .tint(.blue)
  }
}

private struct RootNoBackNavigationHost: View {
  let title: String
  let trailingTitle: String

  var body: some View {
    NavigationStack {
      Text("Root Content")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            Button(trailingTitle) {}
          }
        }
    }
    .tint(.blue)
  }
}

final class MobileNavigationParityTests: XCTestCase {
  private let mobileViewport = Size(width: 402, height: 874)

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
    renderer.resize(to: size ?? mobileViewport)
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
  private func buttonNode(
    containingText text: String,
    in backend: FakeNativeBackend
  ) throws -> (NativeNodeID, NativeNodeKind, NativeNodeProps) {
    if let direct = backend.liveNodes.first(where: {
      $0.value.kind == .button && $0.value.props.text == text
    }) {
      return (direct.key, direct.value.kind, direct.value.props)
    }
    let textNode = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == text
    })
    return try XCTUnwrap(
      findAncestor(of: textNode.key, in: backend) { _, kind, _ in kind == .button }
    )
  }

  @MainActor
  private func pushLink(
    titled linkTitle: String,
    in renderer: NativeRenderer,
    backend: FakeNativeBackend,
    timestamp: Double = 1
  ) throws {
    let linkBtn = try buttonNode(containingText: linkTitle, in: backend)
    try clickCenter(of: linkBtn.0, in: renderer, backend: backend, timestamp: timestamp)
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
  func testIOS27InlineNavigationBarBackControlTitleAndTrailingTextCapsuleLightAndDark() async throws {
    for scheme in [ColorScheme.light, .dark] {
      var trailingTapCount = 0
      let (renderer, backend) = mountNative(
        PushedInlineNavigationHost(
          title: "Controls & Styles",
          trailingTitle: "Clear",
          onTrailingTap: { trailingTapCount += 1 }
        ),
        configure: { env in
          env.configureHostAppearance(
            default: .macOS27,
            processEnvironment: [CrossSwiftUIAppearance.environmentVariable: "iOS27"]
          )
          env.colorScheme = scheme
        }
      )
      defer { renderer.unmount() }

      try pushLink(titled: "Open Detail", in: renderer, backend: backend, timestamp: 1)

      let expectedSurfaceHex: UInt32 = scheme == .dark ? 0x1C1C1E : 0xFFFFFF
      let expectedAccentHex: UInt32 = scheme == .dark ? 0x0091FF : 0x0088FF
      let expectedPrimaryHex: UInt32 = scheme == .dark ? 0xFFFFFF : 0x000000

      // 1. Back control is a 44x44 circle with a larger semibold chevron in primary ink and no glass surface.
      let backButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
      })
      let backFrame = try rootFrame(backButton.key, backend)
      XCTAssertEqual(backFrame.width, 44, accuracy: 0.5)
      XCTAssertEqual(backFrame.height, 44, accuracy: 0.5)
      XCTAssertEqual(backFrame.minX, 16, accuracy: 0.5)
      XCTAssertEqual(backFrame.minY + backFrame.height * 0.5, 28, accuracy: 0.5)

      let backDescendants = descendants(of: backButton.key, in: backend)
      let backSurface = try XCTUnwrap(backDescendants.first { id, kind, props in
        guard kind == .shape,
          let bg = props.background,
          bg.resolve(in: backend.environment).opacity > 0.5,
          props.borderWidth == 0,
          let rect = try? rootFrame(id, backend)
        else {
          return false
        }
        return abs(rect.width - 44) < 0.5
          && abs(rect.height - 44) < 0.5
          && (props.cornerRadius.isInfinite || props.cornerRadius >= 22)
      }, "Expected 44pt opaque circular background surface on iOS 27 back button")
      try assertColor(backSurface.2.background, matchesHex: expectedSurfaceHex, in: backend.environment)
      XCTAssertFalse(backSurface.2.isGlassSurface, "Mobile navigation chrome must exclude liquid glass")

      let backChevron = try XCTUnwrap(backDescendants.first { _, kind, props in
        kind == .path && !props.pathCommands.isEmpty
      }, "Expected chevron.left vector path inside iOS 27 back button")
      let backChevronFrame = try rootFrame(backChevron.0, backend)
      XCTAssertEqual(backChevronFrame.width, 18, accuracy: 0.5)
      XCTAssertEqual(backChevronFrame.height, 18, accuracy: 0.5)
      let chevronInk = backChevron.2.borderColor ?? backChevron.2.background
      try assertColor(chevronInk, matchesHex: expectedPrimaryHex, in: backend.environment)

      // 2. Inline title is 17pt semibold, single-line, optically centered, and non-overlapping.
      let titleNode = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == "Controls & Styles"
      })
      let titleFrame = try rootFrame(titleNode.key, backend)
      XCTAssertEqual(Double(titleNode.value.props.font?.size ?? 0), 17, accuracy: 0.1)
      XCTAssertEqual(titleNode.value.props.font?.weight, .semibold)
      XCTAssertEqual(titleNode.value.props.lineLimit, 1)
      XCTAssertEqual(titleFrame.minX + titleFrame.width * 0.5, mobileViewport.width * 0.5, accuracy: 0.5)
      XCTAssertEqual(titleFrame.minY + titleFrame.height * 0.5, backFrame.minY + backFrame.height * 0.5, accuracy: 0.5)
      try assertColor(titleNode.value.props.foreground, matchesHex: expectedPrimaryHex, in: backend.environment)

      // 3. Trailing text button renders inside a generic capsule surface (44pt tall, width ~70pt for 5-char text).
      let trailingBtn = try buttonNode(containingText: "Clear", in: backend)
      let trailingFrame = try rootFrame(trailingBtn.0, backend)
      XCTAssertEqual(trailingFrame.height, 44, accuracy: 0.5)
      XCTAssertGreaterThanOrEqual(trailingFrame.width, 66)
      XCTAssertLessThanOrEqual(trailingFrame.width, 76)
      XCTAssertEqual(mobileViewport.width - trailingFrame.maxX, 16, accuracy: 0.5)
      XCTAssertEqual(trailingFrame.minY + trailingFrame.height * 0.5, backFrame.minY + backFrame.height * 0.5, accuracy: 0.5)

      let trailingDescendants = descendants(of: trailingBtn.0, in: backend)
      let capsuleSurface = try XCTUnwrap(trailingDescendants.first { id, kind, props in
        guard kind == .shape,
          let bg = props.background,
          bg.resolve(in: backend.environment).opacity > 0.5,
          props.borderWidth == 0,
          let rect = try? rootFrame(id, backend)
        else {
          return false
        }
        return abs(rect.width - trailingFrame.width) < 0.5
          && abs(rect.height - 44) < 0.5
          && (props.cornerRadius.isInfinite || props.cornerRadius >= 22)
      }, "Expected opaque capsule background shape on iOS 27 trailing text toolbar button")
      try assertColor(capsuleSurface.2.background, matchesHex: expectedSurfaceHex, in: backend.environment)
      XCTAssertFalse(capsuleSurface.2.isGlassSurface, "Mobile navigation chrome must exclude liquid glass")

      let trailingText = try XCTUnwrap(trailingDescendants.first {
        $0.1 == .text && $0.2.text == "Clear"
      })
      XCTAssertEqual(Double(trailingText.2.font?.size ?? 0), 17, accuracy: 0.1)
      XCTAssertEqual(trailingText.2.lineLimit, 1)
      try assertColor(trailingText.2.foreground, matchesHex: expectedAccentHex, in: backend.environment)

      // No glass surface anywhere in the navigation bar subtree.
      XCTAssertFalse(backend.liveNodes.values.contains { $0.props.isGlassSurface })

      // Non-overlapping horizontal invariants.
      XCTAssertGreaterThanOrEqual(titleFrame.minX - backFrame.maxX, 8 - 0.5)
      XCTAssertGreaterThanOrEqual(trailingFrame.minX - titleFrame.maxX, 8 - 0.5)

      // 4. Interaction: trailing action fires and back control pops to root.
      try clickCenter(of: trailingBtn.0, in: renderer, backend: backend, timestamp: 2)
      XCTAssertEqual(trailingTapCount, 1)

      try clickCenter(of: backButton.key, in: renderer, backend: backend, timestamp: 3)
      XCTAssertTrue(backend.liveNodes.values.contains { $0.kind == .text && $0.props.text == "Open Detail" })
      XCTAssertNil(backend.liveNodes.first { $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back" })
    }
  }

  @MainActor
  func testIOS27ToolbarTextVsIconButtonsMultipleButtonsAndRoles() async throws {
    var iconTaps = 0
    var shareTaps = 0
    var infoTaps = 0

    let (renderer, backend) = mountNative(
      MultiToolbarControlsHost(
        title: "Gallery",
        onIconTap: { iconTaps += 1 },
        onPrimaryTap: { shareTaps += 1 },
        onSecondaryTap: { infoTaps += 1 }
      ),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { renderer.unmount() }

    try pushLink(titled: "Open Multi", in: renderer, backend: backend, timestamp: 1)

    let backButton = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
    })
    let infoButton = try buttonNode(containingText: "Info", in: backend)
    let iconButton = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Add Item"
    })
    let shareButton = try buttonNode(containingText: "Share", in: backend)
    let titleNode = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Gallery"
    })

    let backFrame = try rootFrame(backButton.key, backend)
    let infoFrame = try rootFrame(infoButton.0, backend)
    let iconFrame = try rootFrame(iconButton.key, backend)
    let shareFrame = try rootFrame(shareButton.0, backend)
    let titleFrame = try rootFrame(titleNode.key, backend)

    // Icon-only toolbar button is a 44x44 circle; text toolbar button is a wider 44pt capsule.
    XCTAssertEqual(iconFrame.width, 44, accuracy: 0.5)
    XCTAssertEqual(iconFrame.height, 44, accuracy: 0.5)
    XCTAssertEqual(shareFrame.height, 44, accuracy: 0.5)
    XCTAssertGreaterThan(shareFrame.width, iconFrame.width + 16)
    XCTAssertEqual(infoFrame.height, 44, accuracy: 0.5)

    // Leading cluster: Back + 8pt gap + Info; Trailing cluster: Icon + 8pt gap + Share.
    XCTAssertEqual(infoFrame.minX - backFrame.maxX, 8, accuracy: 0.5)
    XCTAssertEqual(shareFrame.minX - iconFrame.maxX, 8, accuracy: 0.5)
    XCTAssertEqual(mobileViewport.width - shareFrame.maxX, 16, accuracy: 0.5)

    // Title never collides with leading or trailing multi-button clusters.
    XCTAssertGreaterThanOrEqual(titleFrame.minX - infoFrame.maxX, 8 - 0.5)
    XCTAssertGreaterThanOrEqual(iconFrame.minX - titleFrame.maxX, 8 - 0.5)

    // Each button responds independently.
    try clickCenter(of: iconButton.key, in: renderer, backend: backend, timestamp: 2)
    try clickCenter(of: shareButton.0, in: renderer, backend: backend, timestamp: 3)
    try clickCenter(of: infoButton.0, in: renderer, backend: backend, timestamp: 4)
    XCTAssertEqual(iconTaps, 1)
    XCTAssertEqual(shareTaps, 1)
    XCTAssertEqual(infoTaps, 1)

    // Short 1-char text button keeps 44pt minWidth, destructive role uses red, disabled stays inactive,
    // and explicit .borderedProminent preserves its prominent style.
    var destructiveTaps = 0
    var disabledTaps = 0
    var prominentTaps = 0
    let (varRenderer, varBackend) = mountNative(
      ToolbarButtonVariantsHost(
        onDestructiveTap: { destructiveTaps += 1 },
        onDisabledTap: { disabledTaps += 1 },
        onProminentTap: { prominentTaps += 1 }
      ),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .light
      }
    )
    defer { varRenderer.unmount() }

    let shortBtn = try buttonNode(containingText: "A", in: varBackend)
    let shortFrame = try rootFrame(shortBtn.0, varBackend)
    XCTAssertGreaterThanOrEqual(shortFrame.width, 44 - 0.5)
    XCTAssertEqual(shortFrame.height, 44, accuracy: 0.5)

    let deleteBtn = try buttonNode(containingText: "Delete", in: varBackend)
    let deleteText = try XCTUnwrap(descendants(of: deleteBtn.0, in: varBackend).first {
      $0.1 == .text && $0.2.text == "Delete"
    })
    try assertColor(deleteText.2.foreground, matchesHex: 0xFF383C, in: varBackend.environment)

    let disabledBtn = try buttonNode(containingText: "Locked", in: varBackend)
    XCTAssertFalse(disabledBtn.2.enabled)
    try clickCenter(of: disabledBtn.0, in: varRenderer, backend: varBackend, timestamp: 1)
    XCTAssertEqual(disabledTaps, 0)

    let prominentBtn = try buttonNode(containingText: "Apply", in: varBackend)
    let prominentSurface = try XCTUnwrap(descendants(of: prominentBtn.0, in: varBackend).first { _, kind, props in
      guard kind == .shape,
        let bg = props.background,
        bg.resolve(in: varBackend.environment).opacity > 0.5,
        props.borderWidth == 0
      else {
        return false
      }
      return true
    })
    try assertColor(prominentSurface.2.background, matchesHex: 0x0088FF, in: varBackend.environment)
    try clickCenter(of: deleteBtn.0, in: varRenderer, backend: varBackend, timestamp: 2)
    try clickCenter(of: prominentBtn.0, in: varRenderer, backend: varBackend, timestamp: 3)
    XCTAssertEqual(destructiveTaps, 1)
    XCTAssertEqual(prominentTaps, 1)

    // Single-leaf toolbar labels with explicit foreground colors keep their custom ink instead of being overwritten by tint.
    let (customInkRenderer, customInkBackend) = mountNative(
      CustomForegroundToolbarHost(),
      configure: { env in
        env.configureAppearance(.iOS27)
        env.colorScheme = .light
      }
    )
    defer { customInkRenderer.unmount() }

    let favoriteBtn = try XCTUnwrap(customInkBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Favorite"
    })
    let favoritePath = try XCTUnwrap(descendants(of: favoriteBtn.key, in: customInkBackend).first {
      $0.1 == .path && !$0.2.pathCommands.isEmpty
    })
    try assertColor(
      favoritePath.2.borderColor ?? favoritePath.2.background,
      matchesHex: 0xFF8D28,
      in: customInkBackend.environment
    )

    let saveBtn = try buttonNode(containingText: "Save", in: customInkBackend)
    let saveText = try XCTUnwrap(descendants(of: saveBtn.0, in: customInkBackend).first {
      $0.1 == .text && $0.2.text == "Save"
    })
    try assertColor(saveText.2.foreground, matchesHex: 0x34C759, in: customInkBackend.environment)
  }

  @MainActor
  func testIOS27LongTitleNarrowScreenMultiButtonAndNoBackButtonEdgeCases() async throws {
    // 1. Long title with back button and trailing button stays single-line and never overlaps either side.
    let longTitle = "Comprehensive Interactive Component Showcase Title"
    let (longRenderer, longBackend) = mountNative(
      PushedInlineNavigationHost(
        title: longTitle,
        trailingTitle: "Revert",
        onTrailingTap: {}
      ),
      configure: { $0.configureAppearance(.iOS27) },
      size: Size(width: 320, height: 640)
    )
    defer { longRenderer.unmount() }

    try pushLink(titled: "Open Detail", in: longRenderer, backend: longBackend, timestamp: 1)

    let longBack = try XCTUnwrap(longBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
    })
    let longTrailing = try buttonNode(containingText: "Revert", in: longBackend)
    let longTitleNode = try XCTUnwrap(longBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == longTitle
    })
    let longBackFrame = try rootFrame(longBack.key, longBackend)
    let longTrailingFrame = try rootFrame(longTrailing.0, longBackend)
    let longTitleFrame = try rootFrame(longTitleNode.key, longBackend)

    XCTAssertEqual(longBackFrame.width, 44, accuracy: 0.5)
    XCTAssertEqual(longTrailingFrame.height, 44, accuracy: 0.5)
    XCTAssertEqual(longTitleNode.value.props.lineLimit, 1)
    XCTAssertLessThanOrEqual(longTitleFrame.height, 22)
    XCTAssertGreaterThanOrEqual(longTitleFrame.minX, longBackFrame.maxX + 8 - 0.5)
    XCTAssertLessThanOrEqual(longTitleFrame.maxX, longTrailingFrame.minX - 8 + 0.5)

    // 2. Narrow viewport with back button + two wide trailing buttons compresses cleanly with zero overlap.
    let (narrowRenderer, narrowBackend) = mountNative(
      DualTextTrailingHost(
        title: "Navigation Header Overflow Test",
        firstButtonTitle: "Configure",
        secondButtonTitle: "Restore",
        onFirstTap: {},
        onSecondTap: {}
      ),
      configure: { $0.configureAppearance(.iOS27) },
      size: Size(width: 280, height: 640)
    )
    defer { narrowRenderer.unmount() }

    try pushLink(titled: "Open Dual", in: narrowRenderer, backend: narrowBackend, timestamp: 1)

    let narrowBack = try XCTUnwrap(narrowBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
    })
    let firstTrailing = try buttonNode(containingText: "Configure", in: narrowBackend)
    let secondTrailing = try buttonNode(containingText: "Restore", in: narrowBackend)
    let narrowTitle = try XCTUnwrap(narrowBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Navigation Header Overflow Test"
    })

    let narrowBackFrame = try rootFrame(narrowBack.key, narrowBackend)
    let firstFrame = try rootFrame(firstTrailing.0, narrowBackend)
    let secondFrame = try rootFrame(secondTrailing.0, narrowBackend)
    let narrowTitleFrame = try rootFrame(narrowTitle.key, narrowBackend)

    XCTAssertEqual(narrowBackFrame.width, 44, accuracy: 0.5)
    XCTAssertEqual(firstFrame.height, 44, accuracy: 0.5)
    XCTAssertEqual(secondFrame.height, 44, accuracy: 0.5)
    XCTAssertGreaterThanOrEqual(firstFrame.minX, narrowBackFrame.maxX + 8 - 0.5)
    XCTAssertGreaterThanOrEqual(secondFrame.minX, firstFrame.maxX + 8 - 0.5)
    XCTAssertLessThanOrEqual(secondFrame.maxX, 280 - 16 + 0.5)
    XCTAssertGreaterThanOrEqual(narrowTitleFrame.minX, narrowBackFrame.maxX + 8 - 0.5)
    XCTAssertLessThanOrEqual(narrowTitleFrame.maxX, firstFrame.minX - 8 + 0.5)

    // 3. Root screen with no back button centers short title and avoids overlapping trailing button for long title.
    let (rootShortRenderer, rootShortBackend) = mountNative(
      RootNoBackNavigationHost(title: "Overview", trailingTitle: "Edit"),
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { rootShortRenderer.unmount() }

    XCTAssertNil(rootShortBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
    })
    let rootShortTitle = try XCTUnwrap(rootShortBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Overview"
    })
    let rootShortTrailing = try buttonNode(containingText: "Edit", in: rootShortBackend)
    let rootShortTitleFrame = try rootFrame(rootShortTitle.key, rootShortBackend)
    let rootShortTrailingFrame = try rootFrame(rootShortTrailing.0, rootShortBackend)
    XCTAssertEqual(rootShortTitleFrame.minX + rootShortTitleFrame.width * 0.5, mobileViewport.width * 0.5, accuracy: 0.5)
    XCTAssertLessThanOrEqual(rootShortTitleFrame.maxX, rootShortTrailingFrame.minX - 8 + 0.5)

    let rootLongText = "Extended Root Destination Header Beyond Half Width"
    let (rootLongRenderer, rootLongBackend) = mountNative(
      RootNoBackNavigationHost(title: rootLongText, trailingTitle: "Actions"),
      configure: { $0.configureAppearance(.iOS27) },
      size: Size(width: 320, height: 640)
    )
    defer { rootLongRenderer.unmount() }

    let rootLongTitle = try XCTUnwrap(rootLongBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == rootLongText
    })
    let rootLongTrailing = try buttonNode(containingText: "Actions", in: rootLongBackend)
    let rootLongTitleFrame = try rootFrame(rootLongTitle.key, rootLongBackend)
    let rootLongTrailingFrame = try rootFrame(rootLongTrailing.0, rootLongBackend)
    XCTAssertGreaterThanOrEqual(rootLongTitleFrame.minX, 16 - 0.5)
    XCTAssertLessThanOrEqual(rootLongTitleFrame.maxX, rootLongTrailingFrame.minX - 8 + 0.5)
  }

  @MainActor
  func testProtectsMacOS27UnconfiguredNativeTakeoverAndLiveAppearanceSwitch() async throws {
    // 1. macOS 27, unconfigured defaults, and native mobile host takeover must keep existing non-iOS27 chrome.
    let protectedConfigs: [(String, (inout EnvironmentValues) -> Void)] = [
      ("macOS27", { $0.configureAppearance(.macOS27) }),
      ("unconfigured", { _ in }),
      ("nativeMobileTakeover", {
        $0.configureHostAppearance(
          default: .iOS27,
          processEnvironment: [:],
          disablesNativeControlOverrides: false
        )
      }),
    ]

    for (label, configure) in protectedConfigs {
      let (renderer, backend) = mountNative(
        PushedInlineNavigationHost(
          title: "Details",
          trailingTitle: "Clear",
          onTrailingTap: {}
        ),
        configure: configure
      )
      defer { renderer.unmount() }

      XCTAssertFalse(backend.environment.usesIOS27ComposedNavigationBar, "\(label) must not enable iOS 27 composed nav bar")

      try pushLink(titled: "Open Detail", in: renderer, backend: backend, timestamp: 1)

      let backButton = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
      })
      let backFrame = try rootFrame(backButton.key, backend)
      XCTAssertEqual(backFrame.width, 28, accuracy: 0.5, "\(label) must retain 28pt legacy/desktop back button")
      XCTAssertEqual(backFrame.height, 28, accuracy: 0.5, "\(label) must retain 28pt legacy/desktop back button")

      let trailingBtn = try buttonNode(containingText: "Clear", in: backend)
      let trailingFrame = try rootFrame(trailingBtn.0, backend)
      XCTAssertLessThan(trailingFrame.height, 40, "\(label) must not apply 44pt iOS 27 capsule height")
    }

    // 2. Live appearance switching (.macOS27 -> .iOS27 -> .macOS27) updates navigation bar chrome cleanly.
    let (switchRenderer, switchBackend) = mountNative(
      PushedInlineNavigationHost(
        title: "Details",
        trailingTitle: "Clear",
        onTrailingTap: {}
      ),
      configure: { $0.configureAppearance(.macOS27) }
    )
    defer { switchRenderer.unmount() }

    try pushLink(titled: "Open Detail", in: switchRenderer, backend: switchBackend, timestamp: 1)

    let initialBack = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
    })
    let initialChevron = try XCTUnwrap(descendants(of: initialBack.key, in: switchBackend).first {
      $0.1 == .path && !$0.2.pathCommands.isEmpty
    })
    let initialChevronFrame = try rootFrame(initialChevron.0, switchBackend)
    let initialChevronStroke = initialChevron.2.borderWidth
    XCTAssertEqual(try rootFrame(initialBack.key, switchBackend).width, 28, accuracy: 0.5)

    switchBackend.environment.crossSwiftUIAppearance = .iOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    let ios27Back = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
    })
    let ios27Chevron = try XCTUnwrap(descendants(of: ios27Back.key, in: switchBackend).first {
      $0.1 == .path && !$0.2.pathCommands.isEmpty
    })
    let ios27ChevronFrame = try rootFrame(ios27Chevron.0, switchBackend)
    let ios27Trailing = try buttonNode(containingText: "Clear", in: switchBackend)
    XCTAssertEqual(try rootFrame(ios27Back.key, switchBackend).width, 44, accuracy: 0.5)
    XCTAssertGreaterThan(ios27ChevronFrame.height, initialChevronFrame.height + 4)
    if ios27Chevron.2.borderWidth > 0 && initialChevronStroke > 0 {
      XCTAssertGreaterThan(ios27Chevron.2.borderWidth, initialChevronStroke)
    }
    XCTAssertEqual(try rootFrame(ios27Trailing.0, switchBackend).height, 44, accuracy: 0.5)

    switchBackend.environment.crossSwiftUIAppearance = .macOS27
    switchRenderer.setNeedsRender()
    switchRenderer.renderIfNeeded()

    let revertedBack = try XCTUnwrap(switchBackend.liveNodes.first {
      $0.value.kind == .button && $0.value.props.accessibilityLabel == "Back"
    })
    let revertedTrailing = try buttonNode(containingText: "Clear", in: switchBackend)
    XCTAssertEqual(try rootFrame(revertedBack.key, switchBackend).width, 28, accuracy: 0.5)
    XCTAssertLessThan(try rootFrame(revertedTrailing.0, switchBackend).height, 40)
  }
}
