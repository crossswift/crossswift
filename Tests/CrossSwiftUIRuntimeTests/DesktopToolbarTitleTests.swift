import XCTest
@testable import CrossSwiftUIRuntime

final class DesktopToolbarTitleTests: XCTestCase {
  @MainActor
  private func mountSplit<Detail: View>(
    windowTitle: String? = "Workspace",
    @ViewBuilder detail: () -> Detail
  ) -> (NativeRenderer, FakeNativeBackend) {
    let backend = FakeNativeBackend()
    backend.environment.configureDesktopControls()
    backend.environment.desktopWindowTitle = windowTitle
    backend.leafMeasurer = DeterministicLeafMeasurer()
    let split = NavigationSplitView {
      Text("Sidebar")
    } detail: {
      detail()
    }
    let renderer = NativeRenderer(backend: backend, root: AnyView(split))
    renderer.resize(to: Size(width: 800, height: 480))
    renderer.mount()
    return (renderer, backend)
  }

  @MainActor
  private func textProps(_ text: String, in backend: FakeNativeBackend) throws -> NativeNodeProps {
    let node = try XCTUnwrap(backend.liveNodes.values.first {
      $0.kind == .text && $0.props.text == text
    })
    return node.props
  }

  @MainActor
  func testInactiveWindowTitleTintRestoresAndPreservesLayoutAndBody() async throws {
    let (renderer, backend) = mountSplit { Text("Body") }
    defer { renderer.unmount() }
    let bounds = backend.nodeFrames

    for scheme in [ColorScheme.light, .dark] {
      for active in [true, false, true] {
        backend.environment.colorScheme = scheme
        backend.environment.desktopWindowActive = active
        renderer.setNeedsRender()
        renderer.renderIfNeeded()
        let env = backend.environment
        let title = try textProps("Workspace", in: backend)
        let expected: Color =
          active ? .primary : (scheme == .dark ? Color.white.opacity(0.25) : Color.black.opacity(0.28))
        XCTAssertEqual(title.foreground?.resolve(in: env), expected.resolve(in: env))
        XCTAssertEqual(title.font, .system(size: 15, weight: .semibold))
        let body = try textProps("Body", in: backend)
        XCTAssertEqual(body.foreground?.resolve(in: env), Color.primary.resolve(in: env))
        XCTAssertEqual(backend.nodeFrames, bounds)
      }
    }
  }

  @MainActor
  func testNavigationTitleIsUnaffectedWhenInactive() async throws {
    let (renderer, backend) = mountSplit {
      Text("Body").navigationTitle("Inspector")
    }
    defer { renderer.unmount() }

    for scheme in [ColorScheme.light, .dark] {
      for active in [true, false, true] {
        backend.environment.colorScheme = scheme
        backend.environment.desktopWindowActive = active
        renderer.setNeedsRender()
        renderer.renderIfNeeded()
        let env = backend.environment
        let title = try textProps("Inspector", in: backend)
        XCTAssertEqual(title.foreground?.resolve(in: env), Color.primary.resolve(in: env))
        XCTAssertNil(backend.liveNodes.values.first { $0.kind == .text && $0.props.text == "Workspace" })
        let body = try textProps("Body", in: backend)
        XCTAssertEqual(body.foreground?.resolve(in: env), Color.primary.resolve(in: env))
      }
    }
  }
}
