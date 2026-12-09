#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
import CrossAppKit
@testable import CrossSwiftUI
import CrossSwiftUIRuntime
import CrossUIKit
import Foundation
import NativeAPI
import XCTest

final class NativeAPIViewBackendTests: XCTestCase {
  @MainActor
  func testNativeAPIViewBackendMountsControlsAndVirtualList() async throws {
    NativeAPIViewBackend.prepareApplication()
    guard let window = NativeAPI.Window.create() else {
      throw XCTSkip("Native desktop display unavailable for NativeAPI.Window.create()")
    }
    window.setContentSize(NativeAPI.Size(width: 640, height: 480))
    guard let backend = NativeAPIViewBackend(window: window) else {
      _ = window.close()
      throw XCTSkip("NativeAPI.Window.contentView unavailable on this host")
    }

    var evaluatedRows = 0

    struct RowItem: CrossSwiftUIRuntime.View {
      let index: Int
      let onEval: () -> Void
      var body: some CrossSwiftUIRuntime.View {
        let _ = onEval()
        return HStack(spacing: 8) {
          Text("Item #\(index)")
          Spacer()
          Text("Value \(index)")
        }
        .padding(6)
      }
    }

    struct ProbeView: CrossSwiftUIRuntime.View {
      let onRowEval: () -> Void
      @State private var count = 0
      @State private var enabled = true

      var body: some CrossSwiftUIRuntime.View {
        VStack(spacing: 8) {
          HStack(spacing: 8) {
            Text("Count: \(count)")
            Button("Increment") { count += 1 }
            Toggle("Active", isOn: $enabled)
          }
          ScrollView {
            LazyVStack(spacing: 4) {
              ForEach(0..<10_000, id: \.self) { index in
                RowItem(index: index, onEval: onRowEval)
              }
            }
          }
        }
        .padding(12)
      }
    }

    let renderer = NativeRenderer(
      backend: backend,
      root: AnyView(ProbeView { evaluatedRows += 1 }),
      usesEngineLayout: true
    )
    defer {
      renderer.unmount()
      _ = window.close()
    }

    renderer.resize(to: CrossSwiftUIRuntime.Size(width: 640, height: 480))
    renderer.mount()
    window.show()
    backend.syncSize()

    XCTAssertNotNil(backend.leafMeasurer, "NativeAPIViewBackend must supply NativeAPILeafMeasurer")
    XCTAssertTrue(renderer.usesEngineLayout)
    let rootID = try XCTUnwrap(renderer.rootNodeID)
    XCTAssertNotNil(backend.queryNodeBounds(rootID))
    XCTAssertLessThan(evaluatedRows, 250, "VirtualList must not materialize all 10,000 rows eagerly")
    XCTAssertLessThan(renderer.liveNodeCount, 400, "Recycled virtual row pool must keep live nodes bounded")

    if let scrollID = renderer.firstNodeID(of: .scrollView) {
      backend.scrollToOffset(scrollNodeID: scrollID, x: 0, y: 240, animated: false)
    }
    backend.setBackgroundColor(CrossSwiftUIRuntime.Color(red: 0.1, green: 0.1, blue: 0.12, opacity: 1.0))
    backend.setBackgroundColor(nil)
    backend.setContentLayout(offsetX: 0, offsetY: 0, width: 640, height: 480)
    backend.resize(width: 640, height: 480)
    backend.focusPrimaryInput()
    backend.invalidateMeasurementCaches()
  }

  @MainActor
  func testNSHostingViewAndUIHostingControllerUseNativeAPIViewBackend() async throws {
    NativeAPIViewBackend.prepareApplication()

    let panel = CrossAppKit.NSPanel(
      contentRect: NSRect(x: 100, y: 100, width: 380, height: 180),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    guard panel.nativeWindow != nil else {
      throw XCTSkip("Native desktop display unavailable for NSPanel")
    }
    let nsHosting = NSHostingView(
      rootView: VStack(spacing: 8) {
        Text("NativeAPI AppKit Host")
        Button("OK") {}
      }.padding(12)
    )
    panel.contentView = nsHosting
    XCTAssertNotNil(nsHosting.nativeAPIBackend, "NSHostingView must attach NativeAPIViewBackend")
    XCTAssertNotNil(nsHosting.nativeRenderer, "NSHostingView must attach NativeRenderer")
    XCTAssertEqual(nsHosting.nativeRenderer?.usesEngineLayout, true)
    panel.close()

    let session = UISceneSession(role: .windowApplication)
    let scene = UIWindowScene(session: session, connectionOptions: .init())
    let uiWindow = UIWindow(windowScene: scene)
    uiWindow.frame = CGRect(x: 140, y: 140, width: 420, height: 240)
    let uiHosting = UIHostingController(
      rootView: VStack(spacing: 8) {
        Text("NativeAPI UIKit Host")
        Button("Done") {}
      }.padding(12)
    )
    uiWindow.rootViewController = uiHosting
    uiWindow.makeKeyAndVisible()
    XCTAssertNotNil(uiHosting.hostingView.nativeAPIBackend, "_UIHostingView must attach NativeAPIViewBackend")
    XCTAssertNotNil(uiHosting.hostingView.nativeRenderer, "_UIHostingView must attach NativeRenderer")
    XCTAssertEqual(uiHosting.hostingView.nativeRenderer?.usesEngineLayout, true)
    uiWindow.isHidden = true
  }

  @MainActor
  func testSFSymbolCatalogAndStringLocalizedOnDesktop() async {
    _ = NSHostingView(rootView: CrossSwiftUIRuntime.EmptyView())
    let sampleSymbols = [
      "magnifyingglass", "gearshape", "sparkles", "apple.intelligence",
      "doc.on.clipboard", "macwindow", "puzzlepiece.extension", "stop.fill",
    ]
    for sym in sampleSymbols {
      XCTAssertNotNil(
        CrossAppKit.NSImage(systemSymbolName: sym, accessibilityDescription: nil),
        "Missing symbol \(sym)"
      )
    }
    XCTAssertNil(CrossAppKit.NSImage(systemSymbolName: "CustomBrandAssetName", accessibilityDescription: nil))
    XCTAssertEqual(String(localized: "Found \(5) apps"), "Found 5 apps")
  }
}
#endif
