#if (os(Windows) || os(Linux)) && !CROSS_SWIFTUI_HARMONY
@testable import CrossSwiftUI
@testable import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import XCTest

final class NativeAPIImageBridgeTests: XCTestCase {
  @MainActor
  func testFromSwiftUIViewAndSwiftUIImageRoundTripWithoutLeaks() async throws {
    struct SwatchView: CrossSwiftUIRuntime.View {
      @Environment(\.colorScheme) var colorScheme
      var body: some CrossSwiftUIRuntime.View {
        ZStack {
          Circle().fill(colorScheme == .dark ? Color.red : Color.blue)
        }
      }
    }

    // CGSize / CGFloat overload with transparent background.
    let lightImage = try XCTUnwrap(
      NativeAPI.Image.fromSwiftUIView(
        size: CGSize(width: 24, height: 24),
        scale: 2.0,
        colorScheme: .light,
        isOpaque: false
      ) {
        SwatchView()
      }
    )
    defer { lightImage.dispose() }
    XCTAssertEqual(lightImage.size.width, 48, accuracy: 1.0)
    XCTAssertEqual(lightImage.size.height, 48, accuracy: 1.0)

    let lightRGBA = try XCTUnwrap(lightImage.decodeOrientedRGBA())
    XCTAssertEqual(lightRGBA.width, 48)
    XCTAssertEqual(lightRGBA.height, 48)
    let centerIdx = (24 * 48 + 24) * 4
    XCTAssertEqual(lightRGBA.pixels[centerIdx + 3], 255)
    XCTAssertGreaterThan(lightRGBA.pixels[centerIdx + 2], 180)
    XCTAssertEqual(lightRGBA.pixels[3], 0)

    // NativeAPI.Size / Double overload with opaque dark background.
    let darkImage = try XCTUnwrap(
      NativeAPI.Image.fromSwiftUIView(
        size: NativeAPI.Size(width: 20, height: 20),
        scale: 1.0,
        colorScheme: .dark,
        isOpaque: true
      ) {
        SwatchView()
      }
    )
    defer { darkImage.dispose() }
    let darkRGBA = try XCTUnwrap(darkImage.decodeOrientedRGBA())
    XCTAssertEqual(darkRGBA.width, 20)
    XCTAssertEqual(darkRGBA.height, 20)
    XCTAssertEqual(darkRGBA.pixels[3], 255)

    // Invalid dimensions return nil cleanly.
    XCTAssertNil(
      NativeAPI.Image.fromSwiftUIView(size: CGSize(width: 0, height: 16), scale: 2.0) {
        Color.red
      }
    )
    XCTAssertNil(
      NativeAPI.Image.fromSwiftUIView(size: NativeAPI.Size(width: 16, height: 16), scale: 0) {
        Color.red
      }
    )

    // NativeAPI.Image -> SwiftUI.Image conversion reuses memory frames without leaks.
    ImageFrameStore.shared.removeAll()
    let swiftImage1 = try XCTUnwrap(lightImage.swiftUIImage)
    let swiftImage2 = try XCTUnwrap(lightImage.swiftUIImage)
    let el1 = swiftImage1._makeElement(path: ViewPath())
    let el2 = swiftImage2._makeElement(path: ViewPath())
    XCTAssertTrue(el1.props.imagePath.hasPrefix("mem://frame/"))
    XCTAssertEqual(el1.props.imagePath, el2.props.imagePath)
    XCTAssertEqual(el1.props.intrinsicImageWidth, lightImage.size.width)
    XCTAssertEqual(el1.props.intrinsicImageHeight, lightImage.size.height)
    XCTAssertEqual(ImageFrameStore.shared.storedKeyCount, 1)

    let storedBytes = try XCTUnwrap(ImageFrameStore.shared.bytes(for: el1.props.imagePath))
    let roundTripped = try XCTUnwrap(NativeAPI.Image.fromBytes(storedBytes))
    defer { roundTripped.dispose() }
    XCTAssertEqual(roundTripped.size.width, 48, accuracy: 1.0)
    XCTAssertEqual(roundTripped.size.height, 48, accuracy: 1.0)

    // Converting 160 distinct NativeAPI.Image instances stays bounded by ImageFrameStore's keyLimit (128).
    for i in 0..<160 {
      var rgba = [UInt8](repeating: 0, count: 4 * 4 * 4)
      for p in stride(from: 0, to: rgba.count, by: 4) {
        rgba[p] = UInt8(i & 0xFF)
        rgba[p + 1] = UInt8((i * 3) & 0xFF)
        rgba[p + 2] = 0x80
        rgba[p + 3] = 255
      }
      let png = CrossImageCodec.encodePNG(rgba: rgba, width: 4, height: 4)
      let native = try XCTUnwrap(NativeAPI.Image.fromBytes(png))
      defer { native.dispose() }
      let bridged = try XCTUnwrap(native.swiftUIImage)
      _ = bridged._makeElement(path: ViewPath())
    }
    XCTAssertLessThanOrEqual(ImageFrameStore.shared.storedKeyCount, 128)
  }
}
#endif
