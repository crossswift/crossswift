import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

/// Models a desktop text host whose single-line constrained measurement breaks
/// at word boundaries before clamping to `MaxLines = 1` (e.g. WinUI 3 `TextBlock`),
/// reporting the shorter first-word-run width rather than the full proposed budget.
private final class WordWrappingSingleLineHostMeasurer: LeafMeasurer {
  let charWidth: Double
  let lineHeight: Double

  init(charWidth: Double = 7.0, lineHeight: Double = 16.0) {
    self.charWidth = charWidth
    self.lineHeight = lineHeight
  }

  func measureText(_ request: TextMeasureRequest) -> Size {
    let text = request.runs.isEmpty ? request.text : request.runs.map(\.text).joined()
    let paragraphs = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard let maxW = request.maxWidth, maxW.isFinite, maxW > 0 else {
      let maxChars = paragraphs.map(\.count).max() ?? 0
      let lines = request.lineLimit.map { min(paragraphs.count, max(1, $0)) } ?? paragraphs.count
      return Size(
        width: Double(maxChars) * charWidth,
        height: Double(lines) * lineHeight + Double(max(0, lines - 1)) * request.lineSpacing
      )
    }

    var wrappedLines: [String] = []
    for paragraph in paragraphs {
      var current = ""
      for wordSlice in paragraph.split(separator: " ", omittingEmptySubsequences: false) {
        let word = String(wordSlice)
        let candidate = current.isEmpty ? word : current + " " + word
        if !current.isEmpty && Double(candidate.count) * charWidth > maxW {
          wrappedLines.append(current)
          current = word
        } else {
          current = candidate
        }
      }
      wrappedLines.append(current)
    }

    if let limit = request.lineLimit, limit > 0, wrappedLines.count > limit {
      wrappedLines = Array(wrappedLines.prefix(limit))
    }
    let widest = wrappedLines.map { min(maxW, Double($0.count) * charWidth) }.max() ?? 0
    let height =
      Double(wrappedLines.count) * lineHeight
      + Double(max(0, wrappedLines.count - 1)) * request.lineSpacing
    return Size(width: widest, height: height)
  }

  func measureControl(_ request: ControlMeasureRequest) -> Size {
    DeterministicLeafMeasurer().measureControl(request)
  }

  func invalidateCaches() {}
}

final class TextHorizontalAlignmentTests: XCTestCase {
  @MainActor
  private func mountNative(
    _ view: some View,
    size: Size,
    leafMeasurer: any LeafMeasurer = DeterministicLeafMeasurer(),
    configure: (inout EnvironmentValues) -> Void = { _ in }
  ) -> (NativeRenderer, FakeNativeBackend) {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    configure(&backend.environment)
    backend.leafMeasurer = leafMeasurer
    let renderer = NativeRenderer(backend: backend, root: AnyView(view))
    renderer.resize(to: size)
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
  func testOverflowingSingleLineTextPreservesProposedWidthAgainstWordWrappingHost() async throws {
    let hostMeasurer = WordWrappingSingleLineHostMeasurer(charWidth: 7.0, lineHeight: 16.0)
    // "Alpha beta gamma" = 16 chars -> 112pt; "Alpha beta gamma delta 18" = 25 chars -> 175pt.
    // A word-wrapping host reports 112pt for maxWidth=124, lineLimit=1, but character-level
    // truncation needs the full 124pt budget.
    let sample = "Alpha beta gamma delta 18"
    let cellSize = Size(width: 152, height: 84)

    for mode in [Text.TruncationMode.head, .middle, .tail] {
      let view = Text(verbatim: sample)
        .font(.system(size: 13))
        .lineLimit(1)
        .truncationMode(mode)
        .frame(width: 124, alignment: .leading)
        .frame(width: cellSize.width, height: cellSize.height, alignment: .center)

      let (renderer, backend) = mountNative(
        view,
        size: cellSize,
        leafMeasurer: hostMeasurer,
        configure: { $0.configureDesktopControls() }
      )
      defer { renderer.unmount() }

      let node = try XCTUnwrap(backend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == sample
      })
      let frame = try rootFrame(node.key, in: backend)
      XCTAssertEqual(frame.minX, 14.0, accuracy: 0.01, "Leading anchor mismatch for \(mode)")
      XCTAssertEqual(frame.width, 124.0, accuracy: 0.01, "Truncated width must preserve proposed budget for \(mode)")
      XCTAssertEqual(frame.height, 16.0, accuracy: 0.01)
    }

    // Non-overflowing single-line text retains its natural width (does not expand to 124pt).
    let shortView = Text(verbatim: "Short")
      .lineLimit(1)
      .frame(width: 124, alignment: .leading)
      .frame(width: cellSize.width, height: cellSize.height, alignment: .center)
    let (shortRenderer, shortBackend) = mountNative(
      shortView,
      size: cellSize,
      leafMeasurer: hostMeasurer,
      configure: { $0.configureDesktopControls() }
    )
    defer { shortRenderer.unmount() }
    let shortNode = try XCTUnwrap(shortBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Short"
    })
    let shortFrame = try rootFrame(shortNode.key, in: shortBackend)
    XCTAssertEqual(shortFrame.minX, 14.0, accuracy: 0.01)
    XCTAssertEqual(shortFrame.width, 35.0, accuracy: 0.01)

    // Multi-line wrapping (lineLimit: 2 or nil) still uses the host's wrapped width, not maxWidth.
    for limit in [nil, 2] as [Int?] {
      let wrappedView = Text(verbatim: sample)
        .lineLimit(limit)
        .frame(width: 124, alignment: .leading)
        .frame(width: cellSize.width, height: cellSize.height, alignment: .center)
      let (wrapRenderer, wrapBackend) = mountNative(
        wrappedView,
        size: cellSize,
        leafMeasurer: hostMeasurer,
        configure: { $0.configureDesktopControls() }
      )
      defer { wrapRenderer.unmount() }
      let wrapNode = try XCTUnwrap(wrapBackend.liveNodes.first {
        $0.value.kind == .text && $0.value.props.text == sample
      })
      let wrapFrame = try rootFrame(wrapNode.key, in: wrapBackend)
      XCTAssertEqual(wrapFrame.minX, 14.0, accuracy: 0.01)
      XCTAssertEqual(wrapFrame.width, 112.0, accuracy: 0.01)
    }

    // Explicit multi-paragraph text with lineLimit(1) is not widened past its first-line width.
    let multiParagraph = "Hi\nLong second paragraph beyond width"
    let paraView = Text(verbatim: multiParagraph)
      .lineLimit(1)
      .frame(width: 124, alignment: .leading)
      .frame(width: cellSize.width, height: cellSize.height, alignment: .center)
    let (paraRenderer, paraBackend) = mountNative(
      paraView,
      size: cellSize,
      leafMeasurer: hostMeasurer,
      configure: { $0.configureDesktopControls() }
    )
    defer { paraRenderer.unmount() }
    let paraNode = try XCTUnwrap(paraBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == multiParagraph
    })
    let paraFrame = try rootFrame(paraNode.key, in: paraBackend)
    XCTAssertEqual(paraFrame.width, 14.0, accuracy: 0.01)
  }

  @MainActor
  func testOverflowingSingleLineMixedRunsAndHStackPriorityPreserveBudget() async throws {
    let hostMeasurer = WordWrappingSingleLineHostMeasurer(charWidth: 7.0, lineHeight: 16.0)
    let cellSize = Size(width: 152, height: 84)

    // Mixed-run single-line overflowing text preserves the full 124pt width budget.
    let richView = (Text("Alpha beta ").bold() + Text("gamma delta 18"))
      .lineLimit(1)
      .frame(width: 124, alignment: .leading)
      .frame(width: cellSize.width, height: cellSize.height, alignment: .center)
    let (richRenderer, richBackend) = mountNative(
      richView,
      size: cellSize,
      leafMeasurer: hostMeasurer,
      configure: { $0.configureDesktopControls() }
    )
    defer { richRenderer.unmount() }
    let richNode = try XCTUnwrap(richBackend.liveNodes.first { $0.value.kind == .text })
    let richFrame = try rootFrame(richNode.key, in: richBackend)
    XCTAssertEqual(richFrame.minX, 14.0, accuracy: 0.01)
    XCTAssertEqual(richFrame.width, 124.0, accuracy: 0.01)

    // HStack with layoutPriority(1) trailing status preserves the full remaining width for
    // a space-separated overflowing single-line leading label.
    let hstackView = HStack(spacing: 6) {
      Text(verbatim: "Alpha beta gamma delta 18")
        .lineLimit(1)
        .truncationMode(.tail)
      Text(verbatim: "Ready")
        .layoutPriority(1)
    }
    .frame(maxWidth: 136)
    .frame(width: cellSize.width, height: cellSize.height, alignment: .center)

    let (hsRenderer, hsBackend) = mountNative(
      hstackView,
      size: cellSize,
      leafMeasurer: hostMeasurer,
      configure: { $0.configureDesktopControls() }
    )
    defer { hsRenderer.unmount() }
    let leadingNode = try XCTUnwrap(hsBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Alpha beta gamma delta 18"
    })
    let trailingNode = try XCTUnwrap(hsBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Ready"
    })
    let leadingFrame = try rootFrame(leadingNode.key, in: hsBackend)
    let trailingFrame = try rootFrame(trailingNode.key, in: hsBackend)

    // Ready is 5*7 = 35pt; remaining budget = 136 - 6 - 35 = 95pt.
    XCTAssertEqual(trailingFrame.width, 35.0, accuracy: 0.01)
    XCTAssertEqual(leadingFrame.width, 95.0, accuracy: 0.01)
    XCTAssertEqual(trailingFrame.minX - leadingFrame.maxX, 6.0, accuracy: 0.01)
    XCTAssertEqual(leadingFrame.minX, 8.0, accuracy: 0.01)
    XCTAssertEqual(trailingFrame.maxX, 144.0, accuracy: 0.01)
  }

  @MainActor
  func testStandaloneDesktopLabeledContentIsCompactWhileGroupedFormAndMobileExpand() async throws {
    let cellSize = Size(width: 152, height: 84)

    // 1. Standalone desktop LabeledContent with frame(maxWidth: 132) stays compact and centered.
    let pairView = LabeledContent("Target", value: "macOS")
      .font(.system(size: 12))
      .frame(maxWidth: 132)
      .frame(width: cellSize.width, height: cellSize.height, alignment: .center)
    let (pairRenderer, pairBackend) = mountNative(
      pairView,
      size: cellSize,
      configure: { $0.configureDesktopControls() }
    )
    defer { pairRenderer.unmount() }
    let targetNode = try XCTUnwrap(pairBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Target"
    })
    let macNode = try XCTUnwrap(pairBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "macOS"
    })
    let targetFrame = try rootFrame(targetNode.key, in: pairBackend)
    let macFrame = try rootFrame(macNode.key, in: pairBackend)
    XCTAssertEqual(macFrame.minX - targetFrame.maxX, 8.0, accuracy: 0.01)
    XCTAssertLessThan(macFrame.maxX - targetFrame.minX, 120.0)
    let pairCenter = (targetFrame.minX + macFrame.maxX) * 0.5
    XCTAssertEqual(pairCenter, cellSize.width * 0.5, accuracy: 0.5)

    // 2. Standalone desktop read-only LabeledContent with horizontal padding stays compact and centered.
    let readOnlyView = LabeledContent("Code") {
      Text(verbatim: "CS-204").textSelection(.enabled).lineLimit(1)
    }
    .font(.system(size: 12))
    .padding(.horizontal, 12)
    .frame(width: cellSize.width, height: cellSize.height, alignment: .center)
    let (roRenderer, roBackend) = mountNative(
      readOnlyView,
      size: cellSize,
      configure: { $0.configureDesktopControls() }
    )
    defer { roRenderer.unmount() }
    let codeNode = try XCTUnwrap(roBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Code"
    })
    let valueNode = try XCTUnwrap(roBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "CS-204"
    })
    let codeFrame = try rootFrame(codeNode.key, in: roBackend)
    let valueFrame = try rootFrame(valueNode.key, in: roBackend)
    XCTAssertEqual(valueFrame.minX - codeFrame.maxX, 8.0, accuracy: 0.01)
    let roCenter = (codeFrame.minX + valueFrame.maxX) * 0.5
    XCTAssertEqual(roCenter, cellSize.width * 0.5, accuracy: 0.5)

    // 3. Inside a desktop grouped Form, LabeledContent still expands across the row with a Spacer.
    let formView = Form {
      Section("Release") {
        LabeledContent("Channel", value: "Stable")
      }
    }
    .formStyle(.grouped)
    let (formRenderer, formBackend) = mountNative(
      formView,
      size: Size(width: 320, height: 180),
      configure: { $0.configureDesktopControls() }
    )
    defer { formRenderer.unmount() }
    let chanNode = try XCTUnwrap(formBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Channel"
    })
    let stableNode = try XCTUnwrap(formBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Stable"
    })
    let chanFrame = try rootFrame(chanNode.key, in: formBackend)
    let stableFrame = try rootFrame(stableNode.key, in: formBackend)
    XCTAssertGreaterThan(stableFrame.minX - chanFrame.maxX, 80.0)

    // 4. Mobile / non-desktop LabeledContent preserves full-width row expansion.
    let mobileView = LabeledContent("Min OS", value: "iOS 18")
      .frame(maxWidth: 132)
      .frame(width: cellSize.width, height: cellSize.height, alignment: .center)
    let (mobileRenderer, mobileBackend) = mountNative(
      mobileView,
      size: cellSize,
      configure: { $0.configureAppearance(.iOS27) }
    )
    defer { mobileRenderer.unmount() }
    let minOSNode = try XCTUnwrap(mobileBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Min OS"
    })
    let iosNode = try XCTUnwrap(mobileBackend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "iOS 18"
    })
    let minOSFrame = try rootFrame(minOSNode.key, in: mobileBackend)
    let iosFrame = try rootFrame(iosNode.key, in: mobileBackend)
    XCTAssertEqual(iosFrame.maxX - minOSFrame.minX, 132.0, accuracy: 0.5)
  }

  @MainActor
  func testLeadingVStackHierarchyAnchorsChildrenAtExactFrameLeadingEdge() async throws {
    let cellSize = Size(width: 152, height: 84)
    let view = VStack(alignment: .leading, spacing: 4) {
      Text(verbatim: "Headline · 15pt").font(.system(size: 15, weight: .semibold))
      Text(verbatim: "Caption · Secondary").font(.system(size: 12))
    }
    .frame(maxWidth: 136, alignment: .leading)
    .frame(width: cellSize.width, height: cellSize.height, alignment: .center)

    let (renderer, backend) = mountNative(
      view,
      size: cellSize,
      leafMeasurer: DeterministicLeafMeasurer(metrics: TextMetrics(characterWidth: 6.0, lineHeight: 16.0)),
      configure: { $0.configureDesktopControls() }
    )
    defer { renderer.unmount() }

    let primary = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Headline · 15pt"
    })
    let secondary = try XCTUnwrap(backend.liveNodes.first {
      $0.value.kind == .text && $0.value.props.text == "Caption · Secondary"
    })
    let primaryFrame = try rootFrame(primary.key, in: backend)
    let secondaryFrame = try rootFrame(secondary.key, in: backend)
    XCTAssertEqual(primaryFrame.minX, 8.0, accuracy: 0.01)
    XCTAssertEqual(secondaryFrame.minX, 8.0, accuracy: 0.01)
  }
}
