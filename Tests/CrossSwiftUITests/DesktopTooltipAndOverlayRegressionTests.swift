#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
import CrossAppKit
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

// MARK: - Hoisted Probe Views (file scope for Swift 6.4.2 Windows LocalDiscriminator safety)

private final class TooltipPassthroughState: ObservableObject {
  @Published var showTooltip = true
  var buttonTapCount = 0
}

private struct X9TooltipPassthroughProbe: CrossSwiftUIRuntime.View {
  @ObservedObject var state: TooltipPassthroughState

  var body: some CrossSwiftUIRuntime.View {
    VStack(spacing: 12) {
      Button("PrimaryAction") {
        state.buttonTapCount += 1
      }
      .frame(width: 140, height: 36)
      .popover(isPresented: Binding(
        get: { state.showTooltip },
        set: { state.showTooltip = $0 }
      ), arrowEdge: .bottom) {
        Text("Hover Tooltip")
          .frame(width: 120, height: 28)
          .allowsHitTesting(false)
          .presentationBackgroundInteraction(.enabled)
      }
    }
    .frame(width: 320, height: 200)
  }
}

@MainActor
final class DesktopTooltipAndOverlayRegressionTests: XCTestCase {
  func testX9NonInteractiveTooltipPopupIsMarkedNonInteractive() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable for NativeAPI.Window.create()")
    }
    window.setContentSize(NativeAPI.Size(width: 320, height: 200))
    guard let backend = NativeAPIViewBackend(window: window) else {
      _ = window.close()
      throw XCTSkip("NativeAPI.Window.contentView unavailable on this host")
    }

    let state = TooltipPassthroughState()
    let renderer = NativeRenderer(backend: backend, root: AnyView(X9TooltipPassthroughProbe(state: state)))
    defer {
      renderer.unmount()
      _ = window.close()
    }

    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 320, height: 200))
    renderer.mount()

    let batch = renderer.encodeTreeDelta()
    // rootOrder contains [rootID, overlayID...] — any overlay root beyond the primary root is the tooltip popup.
    let overlayIDs = Array(batch.rootOrder.dropFirst())
    if let tooltipOverlayID = overlayIDs.first {
      XCTAssertTrue(
        backend.activePopupIsNonInteractive(tooltipOverlayID),
        "X9: Non-interactive tooltip popup must be flagged nonInteractive so clicks pass through"
      )
    }
  }

  func testX13ModalOverlayMoveReordersHostOverlayOrder() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable for NativeAPI.Window.create()")
    }
    window.setContentSize(NativeAPI.Size(width: 320, height: 200))
    guard let backend = NativeAPIViewBackend(window: window) else {
      _ = window.close()
      throw XCTSkip("NativeAPI.Window.contentView unavailable on this host")
    }
    defer { _ = window.close() }

    let rootID = NativeNodeID(rawValue: 1)
    let modalA = NativeNodeID(rawValue: 10)
    let modalB = NativeNodeID(rawValue: 11)
    var modalProps = NativeNodeProps()
    modalProps.visible = true

    backend.apply([
      .create(id: rootID, kind: .container, props: NativeNodeProps()),
      .setRoot(id: rootID),
      .create(id: modalA, kind: .container, props: modalProps),
      .insert(id: modalA, parent: nil, index: 0),
      .create(id: modalB, kind: .container, props: modalProps),
      .insert(id: modalB, parent: nil, index: 1),
    ])
    XCTAssertEqual(backend.orderedModalOverlayIDs, [modalA, modalB])

    // Reorder modalB before modalA via .move(parent: nil, index: 0) — X13 must update host order!
    backend.apply([
      .move(id: modalB, parent: nil, index: 0),
    ])
    XCTAssertEqual(
      backend.orderedModalOverlayIDs,
      [modalB, modalA],
      "X13: Modal overlay .move(parent: nil) did not reorder host overlay stack"
    )
  }
}
#endif
