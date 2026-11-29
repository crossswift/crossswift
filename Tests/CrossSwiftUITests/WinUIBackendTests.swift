#if os(Windows)
import CrossAppKit
@testable import CrossSwiftUI
import CrossUIKit
import Foundation
import NativeAPI
import SwiftUIRuntime
import WinSDK
import XCTest

final class WinUIBackendTests: XCTestCase {
  func testWinUIBackendMountsCounterAndTenThousandRowVirtualList() throws {
    try MainActor.assumeIsolated {
      guard WinUIBackend.isAvailable && WinUIBackend.bootstrap() else {
        throw XCTSkip("WinUI 3 runtime unavailable (\(WinUIBackend.lastError)); run scripts/build-winui3.ps1 with Windows App Runtime")
      }

      WinUIBackend.prepareApplication()
      var evaluatedRows = 0

      struct ProbeView: SwiftUIRuntime.View {
        let onRowEval: () -> Void
        @State private var count = 0
        @State private var enabled = true

        var body: some SwiftUIRuntime.View {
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

      struct RowItem: SwiftUIRuntime.View {
        let index: Int
        let onEval: () -> Void
        var body: some SwiftUIRuntime.View {
          let _ = onEval()
          return HStack(spacing: 8) {
            Text("Item #\(index)")
            Spacer()
            Text("Value \(index)")
          }
          .padding(6)
        }
      }

      let window = try XCTUnwrap(NativeAPI.Window.create())
      window.setContentSize(NativeAPI.Size(width: 640, height: 480))
      guard let backend = WinUIBackend(window: window) else {
        XCTFail("WinUIBackend failed to initialize: \(WinUIBackend.lastError)")
        return
      }

      let renderer = NativeRenderer(
        backend: backend,
        root: AnyView(ProbeView { evaluatedRows += 1 })
      )
      renderer.mount()
      window.show()
      backend.syncSize()

      // Pump the Win32/DispatcherQueue message loop briefly so WinUI 3's
      // ItemsRepeater performs its initial viewport realization pass.
      let deadline = GetTickCount64() + 300
      var msg = MSG()
      while GetTickCount64() < deadline {
        while PeekMessageW(&msg, nil, 0, 0, UINT(PM_REMOVE)) {
          TranslateMessage(&msg)
          DispatchMessageW(&msg)
        }
        if evaluatedRows > 0 { break }
        Sleep(5)
      }

      defer {
        renderer.unmount()
        _ = window.close()
      }

      // ItemsRepeater must actually bind visible rows AND never materialize all 10,000.
      print("[WinUIBackendTests] 10,000-row virtual list initial evaluatedRows=\(evaluatedRows)")
      XCTAssertGreaterThan(evaluatedRows, 0, "WinUI 3 ItemsRepeater should bind visible viewport rows")
      XCTAssertLessThan(evaluatedRows, 200, "WinUI 3 ItemsRepeater must virtualize 10,000 rows")
      XCTAssertNotNil(renderer.rootNodeID)

      // Scroll 100 steps through the 10,000-row list on real WinUI 3 ScrollViewer + ItemsRepeater
      // and measure per-step frame times (median / P95) plus recycled slot stability.
      let scrollID = try XCTUnwrap(renderer.firstNodeID(of: .scrollView))
      var stepTimesMs: [Double] = []
      let beforeScrollEvals = evaluatedRows
      for step in 1...100 {
        let t0 = Date.timeIntervalSinceReferenceDate
        backend.scrollToOffset(scrollNodeID: scrollID, x: 0, y: Double(step * 48), animated: false)
        while PeekMessageW(&msg, nil, 0, 0, UINT(PM_REMOVE)) {
          TranslateMessage(&msg)
          DispatchMessageW(&msg)
        }
        let dt = (Date.timeIntervalSinceReferenceDate - t0) * 1000.0
        stepTimesMs.append(dt)
      }
      stepTimesMs.sort()
      let p50 = stepTimesMs[stepTimesMs.count / 2]
      let p95 = stepTimesMs[Int(Double(stepTimesMs.count) * 0.95)]
      let maxMs = stepTimesMs.last ?? 0
      print(String(
        format: "[WinUIBackendTests] 100-step 10k-row scroll: p50=%.2fms p95=%.2fms max=%.2fms evalDelta=%d liveNodes=%d",
        p50, p95, maxMs, evaluatedRows - beforeScrollEvals, renderer.liveNodeCount
      ))
      XCTAssertLessThan(renderer.liveNodeCount, 400, "Recycled WinUI 3 row pool must keep live node count bounded")
    }
  }

  @MainActor
  func testNSHostingViewAndUIHostingControllerUseWinUI3ByDefault() async throws {
    guard WinUIBackend.isAvailable && WinUIBackend.bootstrap() else {
      throw XCTSkip("WinUI 3 runtime unavailable (\(WinUIBackend.lastError)); run scripts/build-winui3.ps1 with Windows App Runtime")
    }

    WinUIBackend.prepareApplication()

    let panel = CrossAppKit.NSPanel(
      contentRect: NSRect(x: 100, y: 100, width: 380, height: 180),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    let nsHosting = NSHostingView(
      rootView: VStack(spacing: 8) {
        Text("WinUI 3 AppKit Host")
        Button("OK") {}
      }.padding(12)
    )
    panel.contentView = nsHosting
    XCTAssertNotNil(nsHosting.winuiBackend, "NSHostingView must attach WinUIBackend")
    XCTAssertNotNil(nsHosting.nativeRenderer, "NSHostingView must attach NativeRenderer")
    XCTAssertNil(nsHosting.renderer, "Legacy software Renderer must not be instantiated on Windows")
    panel.close()

    let session = UISceneSession(role: .windowApplication)
    let scene = UIWindowScene(session: session, connectionOptions: .init())
    let uiWindow = UIWindow(windowScene: scene)
    uiWindow.frame = CGRect(x: 140, y: 140, width: 420, height: 240)
    let uiHosting = UIHostingController(
      rootView: VStack(spacing: 8) {
        Text("WinUI 3 UIKit Host")
        Button("Done") {}
      }.padding(12)
    )
    uiWindow.rootViewController = uiHosting
    uiWindow.makeKeyAndVisible()
    XCTAssertNotNil(uiHosting.hostingView.winuiBackend, "_UIHostingView must attach WinUIBackend")
    XCTAssertNotNil(uiHosting.hostingView.nativeRenderer, "_UIHostingView must attach NativeRenderer")
    XCTAssertNil(uiHosting.hostingView.renderer, "Legacy software Renderer must not be instantiated on Windows")
    uiWindow.isHidden = true
  }

  @MainActor
  func testSFSymbolCatalogAndStringLocalizedOnWindows() async {
    _ = NSHostingView(rootView: SwiftUIRuntime.EmptyView())
    let sampleSymbols = [
      "magnifyingglass", "gearshape", "sparkles", "apple.intelligence",
      "doc.on.clipboard", "macwindow", "puzzlepiece.extension", "stop.fill"
    ]
    for sym in sampleSymbols {
      XCTAssertNotNil(CrossAppKit.NSImage(systemSymbolName: sym, accessibilityDescription: nil), "Missing symbol \(sym)")
    }
    XCTAssertNil(CrossAppKit.NSImage(systemSymbolName: "CustomBrandAssetName", accessibilityDescription: nil))

    let msg = String(localized: "Found \(5) apps")
    XCTAssertEqual(msg, "Found 5 apps")
  }

  func testPDFVectorParserHandlesUncompressedAndFlateDecodePDFs() throws {
    let rawStream = "q 1 0 0 1 0 0 cm 2 4 m 18 4 l 18 16 l 2 16 l h f Q"
    let uncompressedPDF = """
    %PDF-1.4
    1 0 obj << /Type /Page /MediaBox [0 0 20 20] >> endobj
    2 0 obj << /Length \(rawStream.utf8.count) >>
    stream
    \(rawStream)
    endstream
    endobj
    %%EOF
    """
    let img = try XCTUnwrap(PDFVectorParser.parse(data: Data(uncompressedPDF.utf8)))
    XCTAssertEqual(img.bounds, CGRect(x: 0, y: 0, width: 20, height: 20))
    XCTAssertEqual(img.paths.count, 1)

    let payload = Array(rawStream.utf8)
    var zlibBytes: [UInt8] = [0x78, 0x01]
    zlibBytes.append(0x01)
    let len = UInt16(payload.count)
    let nlen = ~len
    zlibBytes.append(UInt8(len & 0xFF))
    zlibBytes.append(UInt8((len >> 8) & 0xFF))
    zlibBytes.append(UInt8(nlen & 0xFF))
    zlibBytes.append(UInt8((nlen >> 8) & 0xFF))
    zlibBytes.append(contentsOf: payload)
    zlibBytes.append(contentsOf: [0, 0, 0, 0])

    var compressedPDF = Data("%PDF-1.4\n1 0 obj << /Type /Page /MediaBox [0 0 20 20] >> endobj\n2 0 obj << /Filter /FlateDecode /Length \(zlibBytes.count) >>\nstream\n".utf8)
    compressedPDF.append(contentsOf: zlibBytes)
    compressedPDF.append(Data("\nendstream\nendobj\n%%EOF\n".utf8))

    let flateImg = try XCTUnwrap(PDFVectorParser.parse(data: compressedPDF))
    XCTAssertEqual(flateImg.bounds, CGRect(x: 0, y: 0, width: 20, height: 20))
    XCTAssertEqual(flateImg.paths.count, 1)

    let tmpPDF = FileManager.default.temporaryDirectory
      .appendingPathComponent("crossswift-vector-\(UUID().uuidString).pdf")
    try compressedPDF.write(to: tmpPDF)
    defer { try? FileManager.default.removeItem(at: tmpPDF) }

    let loaded = try XCTUnwrap(VectorImage.load(tmpPDF.path))
    XCTAssertEqual(loaded.bounds, CGRect(x: 0, y: 0, width: 20, height: 20))
    XCTAssertEqual(loaded.paths.count, 1)
  }

  @MainActor
  func testOffscreenPNGAndTemplateSVGStatusItemIconOnWindows() async throws {
    _ = NSHostingView(rootView: SwiftUIRuntime.EmptyView())

    // Verify UIGraphicsImageRenderer produces real PNG bytes via CAppKitWindows offscreen canvas.
    let gfx = UIGraphicsImageRenderer(size: CGSize(width: 48, height: 32))
    let chartImg = gfx.image { _ in
      UIColor.systemBlue.setFill()
      UIBezierPath(roundedRect: CGRect(x: 2, y: 2, width: 44, height: 28), cornerRadius: 6).fill()
    }
    let png = try XCTUnwrap(chartImg.pngData())
    XCTAssertGreaterThan(png.count, 32)
    XCTAssertNotNil(UIImage(systemName: "sparkles"))

    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("CrossTraySVG-\(UUID().uuidString)")
    let imageset = tmp.appendingPathComponent("Assets.xcassets/MenuBarIcon.imageset")
    try fm.createDirectory(at: imageset, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    try """
    {
      "images": [{ "filename": "thunder.svg", "idiom": "universal" }],
      "properties": { "template-rendering-intent": "template" }
    }
    """.write(to: imageset.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    let svgURL = imageset.appendingPathComponent("thunder.svg")
    try """
    <svg xmlns="http://www.w3.org/2000/svg" width="10" height="14" viewBox="4.6 1.7 14.8 20.6"><path d="M18.82 9.18A2 2 0 0 0 17 8h-1.81l1.33-3.26a2 2 0 0 0-.19-1.84 2.06 2.06 0 0 0-1.71-.9h-4.34a2 2 0 0 0-1.91 1.27l-3.23 8a2 2 0 0 0 .2 1.83 2.06 2.06 0 0 0 1.71.9h2.76L8 20.74a1 1 0 0 0 .5 1.15A1.1 1.1 0 0 0 9 22a1 1 0 0 0 .76-.35l8.8-10.37a2 2 0 0 0 .26-2.1"/></svg>
    """.write(to: svgURL, atomically: true, encoding: .utf8)

    let nsImg = try XCTUnwrap(CrossAppKit.NSImage(contentsOfFile: svgURL.path))
    XCTAssertTrue(nsImg.isTemplate)
    XCTAssertNotNil(nsImg.toNativeImage())

    let item = CrossAppKit.NSStatusBar.system.statusItem(withLength: CrossAppKit.NSStatusItem.variableLength)
    defer { CrossAppKit.NSStatusBar.system.removeStatusItem(item) }
    item.button?.image = nsImg
    XCTAssertEqual(item.nativeTrayIcon?.isIconTemplate, true)
    XCTAssertNotNil(item.nativeTrayIcon?.icon)

    let symImg = try XCTUnwrap(CrossAppKit.NSImage(systemSymbolName: "calendar", accessibilityDescription: nil))
    XCTAssertTrue(symImg.isTemplate)
    item.button?.image = symImg
    XCTAssertNotNil(item.nativeTrayIcon?.icon)
  }
}
#endif
