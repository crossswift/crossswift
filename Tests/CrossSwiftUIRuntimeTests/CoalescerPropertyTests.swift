import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

// MARK: - Hoisted Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

private struct TestAnchorKey: PreferenceKey {
  static var defaultValue: [String: Anchor<CGRect>] { [:] }
  static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
    value.merge(nextValue()) { _, new in new }
  }
}

private struct CoalesceOpacityChainProbe: View {
  let opacities: [Double]

  var body: some View {
    Group {
      Text("Leaf")
        .frame(width: 80, height: 24)
        .opacity(opacities.count > 0 ? opacities[0] : 1.0)
        .padding(4)
        .opacity(opacities.count > 1 ? opacities[1] : 1.0)
        .background(Color.clear)
        .opacity(opacities.count > 2 ? opacities[2] : 1.0)
    }
    .opacity(opacities.count > 3 ? opacities[3] : 1.0)
  }
}

private struct CoalesceModifierSoupProbe: View {
  let useBackground: Bool
  let useOverlay: Bool
  let useFixedSize: Bool
  let useFragment: Bool
  let opacity: Double
  let zA: Double
  let zB: Double
  let tagValue: Int
  let explicitID: String

  var body: some View {
    VStack(spacing: 4) {
      if useFragment {
        Group {
          leafA
          leafB
        }
      } else {
        leafA
        leafB
      }
    }
    .frame(width: 220, height: 140)
  }

  @ViewBuilder
  private var leafA: some View {
    let base = Text("SoupA")
      .tag(tagValue)
      .id(explicitID)
      .opacity(opacity)
      .zIndex(zA)
    if useBackground && useOverlay {
      base
        .background(Color.blue)
        .overlay(Text("Ov"))
    } else if useBackground {
      base.background(Color.blue)
    } else if useOverlay {
      base.overlay(Text("Ov"))
    } else {
      base
    }
  }

  @ViewBuilder
  private var leafB: some View {
    if useFixedSize {
      Text("SoupB").fixedSize().zIndex(zB)
    } else {
      Text("SoupB").zIndex(zB)
    }
  }
}

private final class AnchorRecorder {
  var collectedRects: [String: CGRect] = [:]
}

private struct CoalesceAnchorPreferenceProbe: View {
  let pad: Double
  let width: Double
  let height: Double
  let recorder: AnchorRecorder

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Anchored")
        .frame(width: width, height: height)
        .padding(pad)
        .anchorPreference(key: TestAnchorKey.self, value: .bounds) { ["target": $0] }
    }
    .frame(width: 240, height: 160, alignment: .topLeading)
    .overlayPreferenceValue(TestAnchorKey.self) { anchors in
      GeometryReader { proxy in
        let _ = {
          if let a = anchors["target"] {
            recorder.collectedRects["target"] = proxy[a]
          }
        }()
        Color.clear
      }
    }
  }
}

private struct X3MultiNodeAnchorNestedPopoverProbe: View {
  @State private var outerOpen = true
  @State private var innerOpen = true

  var body: some View {
    // Plain VStack flattens into 2 sibling nodes in NativeNodeCoalescer, triggering
    // the multi-node anchor rollback + re-emit branch (X3).
    VStack(spacing: 4) {
      Text("AnchorPart1")
        .frame(width: 90, height: 28)
        .popover(isPresented: $innerOpen, arrowEdge: .bottom) {
          Text("InnerPopoverUnique")
            .frame(width: 220, height: 60)
        }
      Text("AnchorPart2")
        .frame(width: 90, height: 28)
    }
    .popover(isPresented: $outerOpen, arrowEdge: .top) {
      Text("OuterPopoverUnique")
        .frame(width: 220, height: 80)
    }
  }
}

// MARK: - Test Suite

@MainActor
final class CoalescerPropertyTests: XCTestCase {
  func testOpacityProductConservationAcrossCoalescedWrappers() async {
    await runMainActorProperty(name: "coalescer-opacity-product", iterations: 40) { rng, _, hint in
      StateRegistry.shared.reset()
      let factors = (0..<4).map { _ in rng.nextDouble(in: 0.15...1.0) }
      let expected = factors.reduce(1.0, *)

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(
        backend: backend,
        root: AnyView(CoalesceOpacityChainProbe(opacities: factors))
      )
      renderer.resize(to: Size(width: 200, height: 120))
      renderer.mount()
      defer { renderer.unmount() }

      guard let textEntry = backend.liveNodes.first(where: { $0.value.kind == .text }) else {
        XCTFail("Expected mounted .text node \(hint)")
        return
      }

      // Effective opacity of leaf along its mounted ancestor chain must equal product of all 4 opacities.
      var effective = textEntry.value.props.opacity
      var cur = textEntry.key
      var guardDepth = 0
      while guardDepth < 64,
        let parent = backend.childrenByParent.first(where: { $0.value.contains(cur) })?.key,
        let parentNode = backend.liveNodes[parent]
      {
        effective *= parentNode.props.opacity
        cur = parent
        guardDepth += 1
      }

      XCTAssertEqual(
        effective,
        expected,
        accuracy: 1e-3,
        "Opacity product drifted: got \(effective) expected \(expected) factors=\(factors) \(hint)"
      )
    }
  }

  func testRandomModifierSoupProducesValidTreeWithoutOrphansOrNonFiniteFrames() async {
    await runMainActorProperty(name: "coalescer-modifier-soup", iterations: 50) { rng, iter, hint in
      StateRegistry.shared.reset()
      let probe = CoalesceModifierSoupProbe(
        useBackground: rng.nextBool(),
        useOverlay: rng.nextBool(),
        useFixedSize: rng.nextBool(),
        useFragment: rng.nextBool(),
        opacity: rng.nextDouble(in: 0.1...1.0),
        zA: Double(rng.nextInt(in: -2...3)),
        zB: Double(rng.nextInt(in: -2...3)),
        tagValue: iter,
        explicitID: "id-\(rng.nextInt(in: 0...4))"
      )

      let backend = FakeNativeBackend()
      let renderer = NativeRenderer(backend: backend, root: AnyView(probe))
      renderer.resize(to: Size(width: 220, height: 140))
      renderer.mount()
      defer { renderer.unmount() }

      let texts = Set(backend.liveNodes.values.filter { $0.kind == .text }.map(\.props.text))
      XCTAssertTrue(texts.contains("SoupA"), "SoupA missing \(hint)")
      XCTAssertTrue(texts.contains("SoupB"), "SoupB missing \(hint)")
      if probe.useOverlay {
        XCTAssertTrue(texts.contains("Ov"), "Overlay text missing \(hint)")
      }

      for (id, frame) in backend.nodeFrames {
        XCTAssertTrue(
          frame.minX.isFinite && frame.minY.isFinite && frame.width.isFinite && frame.height.isFinite,
          "Non-finite frame for \(id): \(frame) \(hint)"
        )
        XCTAssertGreaterThanOrEqual(frame.width, 0, "Negative width for \(id) \(hint)")
        XCTAssertGreaterThanOrEqual(frame.height, 0, "Negative height for \(id) \(hint)")
      }
    }
  }

  func testAnchorPreferenceBoundsMatchLayout() async {
    await runMainActorProperty(name: "coalescer-anchor-preference", iterations: 25) { rng, _, hint in
      StateRegistry.shared.reset()
      let pad = Double(rng.nextInt(in: 0...16))
      let w = Double(rng.nextInt(in: 40...120))
      let h = Double(rng.nextInt(in: 20...60))
      let recorder = AnchorRecorder()

      let renderer = Renderer(
        backend: FakeBackend(),
        root: AnyView(CoalesceAnchorPreferenceProbe(pad: pad, width: w, height: h, recorder: recorder)),
        size: Size(width: 240, height: 160)
      )
      renderer.mount()
      defer { renderer.unmount() }

      guard let rect = recorder.collectedRects["target"] else {
        XCTFail("Expected anchor preference rect \(hint)")
        return
      }
      XCTAssertEqual(rect.width, w + pad * 2, accuracy: 1.0, "Anchor width mismatch \(hint)")
      XCTAssertEqual(rect.height, h + pad * 2, accuracy: 1.0, "Anchor height mismatch \(hint)")
    }
  }

  func testX3MultiNodeAnchorWithNestedActivePopoverEmitsExactlyOneInnerOverlay() async {
    StateRegistry.shared.reset()
    let backend = FakeNativeBackend()
    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(VStack { X3MultiNodeAnchorNestedPopoverProbe() }.frame(width: 320, height: 240))
    )
    renderer.resize(to: Size(width: 320, height: 240))
    renderer.mount()
    defer { renderer.unmount() }

    let innerMatches = backend.liveNodes.values.filter {
      $0.kind == .text && $0.props.text == "InnerPopoverUnique"
    }
    let outerMatches = backend.liveNodes.values.filter {
      $0.kind == .text && $0.props.text == "OuterPopoverUnique"
    }

    let summary = backend.liveNodes.values.map { "\($0.kind):'\($0.props.text)'" }.sorted().joined(separator: ", ")
    XCTAssertEqual(
      innerMatches.count,
      1,
      "X3: Nested active popover inside multi-node anchor must be emitted EXACTLY once, found \(innerMatches.count); nodes=[\(summary)], overlays=\(backend.overlayRootIDs)"
    )
    XCTAssertEqual(
      outerMatches.count,
      1,
      "X3: Outer popover must be emitted EXACTLY once, found \(outerMatches.count)"
    )
    XCTAssertEqual(
      Set(backend.overlayRootIDs).count,
      backend.overlayRootIDs.count,
      "X3: Duplicate overlay root IDs detected"
    )
  }
}
