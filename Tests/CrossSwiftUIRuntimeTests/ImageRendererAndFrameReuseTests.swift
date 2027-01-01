import Foundation
import XCTest

#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

@testable import CrossSwiftUIRuntime

final class ImageRendererAndFrameReuseTests: XCTestCase {
  @MainActor
  func testImageRendererRespectsSizeScaleColorSchemeAndIsOpaque() async throws {
    struct AdaptiveBadge: View {
      @Environment(\.colorScheme) var colorScheme
      var body: some View {
        ZStack {
          Circle()
            .fill(colorScheme == .dark ? Color.red : Color.blue)
        }
      }
    }

    // Transparent 2x light render: center is blue, corner (0,0) is transparent.
    let lightRenderer = ImageRenderer(content: AdaptiveBadge())
    lightRenderer.proposedSize = ProposedViewSize(CGSize(width: 24, height: 24))
    lightRenderer.scale = 2.0
    lightRenderer.colorScheme = .light
    lightRenderer.isOpaque = false

    let lightPNG = try XCTUnwrap(lightRenderer.pngData)
    let lightDecoded = try XCTUnwrap(CrossImageCodec.decodePNG(lightPNG))
    XCTAssertEqual(lightDecoded.width, 48)
    XCTAssertEqual(lightDecoded.height, 48)

    // Corner pixel (0, 0) outside circle must remain transparent when isOpaque == false.
    XCTAssertEqual(lightDecoded.rgba[3], 0)

    // Center pixel (24, 24) must be opaque blue.
    let centerIdx = (24 * 48 + 24) * 4
    XCTAssertEqual(lightDecoded.rgba[centerIdx + 3], 255)
    XCTAssertGreaterThan(lightDecoded.rgba[centerIdx + 2], 180)
    XCTAssertLessThan(lightDecoded.rgba[centerIdx], 80)

    // Dark opaque render: center is red and every pixel has alpha == 255.
    let darkRenderer = ImageRenderer(content: AdaptiveBadge())
    darkRenderer.proposedSize = ProposedViewSize(CGSize(width: 24, height: 24))
    darkRenderer.scale = 1.0
    darkRenderer.colorScheme = .dark
    darkRenderer.isOpaque = true

    let darkPNG = try XCTUnwrap(darkRenderer.pngData)
    let darkDecoded = try XCTUnwrap(CrossImageCodec.decodePNG(darkPNG))
    XCTAssertEqual(darkDecoded.width, 24)
    XCTAssertEqual(darkDecoded.height, 24)

    // Corner pixel (0, 0) must be flattened to alpha == 255 when isOpaque == true.
    XCTAssertEqual(darkDecoded.rgba[3], 255)
    for idx in stride(from: 3, to: darkDecoded.rgba.count, by: 4) {
      XCTAssertEqual(darkDecoded.rgba[idx], 255)
    }

    let darkCenterIdx = (12 * 24 + 12) * 4
    XCTAssertGreaterThan(darkDecoded.rgba[darkCenterIdx], 180)
    XCTAssertLessThan(darkDecoded.rgba[darkCenterIdx + 2], 80)
  }

  @MainActor
  func testImageRendererRejectsInvalidDimensionsAndSupportsUnspecifiedIntrinsicSize() async throws {
    let invalidZero = ImageRenderer(content: Color.green)
    invalidZero.proposedSize = ProposedViewSize(CGSize(width: 0, height: 20))
    XCTAssertNil(invalidZero.pngData)

    let invalidScale = ImageRenderer(content: Color.green)
    invalidScale.proposedSize = ProposedViewSize(CGSize(width: 20, height: 20))
    invalidScale.scale = 0
    XCTAssertNil(invalidScale.pngData)

    let invalidNaN = ImageRenderer(content: Color.green)
    invalidNaN.proposedSize = ProposedViewSize(CGSize(width: CGFloat.nan, height: 20))
    XCTAssertNil(invalidNaN.pngData)

    // Unspecified proposedSize uses intrinsic frame dimensions.
    let intrinsic = ImageRenderer(
      content: RoundedRectangle(cornerRadius: 4)
        .fill(Color.green)
        .frame(width: 30, height: 18)
    )
    intrinsic.scale = 2.0
    let bitmap = try XCTUnwrap(intrinsic.rgbaBitmap)
    XCTAssertEqual(bitmap.width, 60)
    XCTAssertEqual(bitmap.height, 36)
  }

  @MainActor
  func testImageRendererCompositesGradientVectorSymbolAndMemoryImage() async throws {
    // Prepare a tiny 4x4 solid red PNG stored in ImageFrameStore.
    var redRGBA = [UInt8](repeating: 0, count: 4 * 4 * 4)
    for i in stride(from: 0, to: redRGBA.count, by: 4) {
      redRGBA[i] = 240
      redRGBA[i + 1] = 20
      redRGBA[i + 2] = 20
      redRGBA[i + 3] = 255
    }
    let redPNG = CrossImageCodec.encodePNG(rgba: redRGBA, width: 4, height: 4)
    let memImage = Image(
      data: redPNG,
      key: ImageFrameStore.contentKey(for: redPNG, namespace: "test-compose"),
      size: CGSize(width: 4, height: 4)
    ).resizable()

    let composite = ZStack {
      LinearGradient(colors: [.blue, .green], startPoint: .leading, endPoint: .trailing)
      memImage.frame(width: 12, height: 12)
      Image(systemName: "star.fill")
        .foregroundColor(.white)
        .frame(width: 10, height: 10)
    }

    let renderer = ImageRenderer(content: composite)
    renderer.proposedSize = ProposedViewSize(CGSize(width: 32, height: 32))
    renderer.scale = 1.0
    let renderedImage = try XCTUnwrap(renderer.image)
    let element = renderedImage._makeElement(path: ViewPath())
    XCTAssertTrue(element.props.imagePath.hasPrefix("mem://frame/"))
    XCTAssertEqual(element.props.intrinsicImageWidth, 32)
    XCTAssertEqual(element.props.intrinsicImageHeight, 32)

    let outBytes = try XCTUnwrap(ImageFrameStore.shared.bytes(for: element.props.imagePath))
    let decoded = try XCTUnwrap(CrossImageCodec.decodePNG(outBytes))
    XCTAssertEqual(decoded.width, 32)
    XCTAssertEqual(decoded.height, 32)

    // Left edge (2, 16) shows gradient blue; right edge (29, 16) shows gradient green.
    let leftIdx = (16 * 32 + 2) * 4
    let rightIdx = (16 * 32 + 29) * 4
    XCTAssertGreaterThan(decoded.rgba[leftIdx + 2], decoded.rgba[leftIdx + 1])
    XCTAssertGreaterThan(decoded.rgba[rightIdx + 1], decoded.rgba[rightIdx + 2])
  }

  func testImageFrameStoreContentKeyReuseAndBoundedLRUEvictionWithoutLeaks() {
    let store = ImageFrameStore(historyLimit: 4, keyLimit: 8, byteLimit: 4096)

    // Repeated identical bytes reuse the exact same token without growing retained memory.
    let payload = Data(repeating: 0xAB, count: 256)
    let key = ImageFrameStore.contentKey(for: payload, namespace: "nativeapi")
    let firstToken = store.store(payload, key: key)
    for _ in 0..<100 {
      let reused = store.store(Data(payload), key: key)
      XCTAssertEqual(reused, firstToken)
    }
    XCTAssertEqual(store.storedKeyCount, 1)
    XCTAssertEqual(store.retainedByteCount, 256)

    // Storing many unique images strictly respects keyLimit and byteLimit (no leak).
    var tokens: [String] = []
    for i in 0..<64 {
      var bytes = Data(repeating: UInt8(i & 0xFF), count: 256)
      bytes[0] = UInt8((i >> 8) & 0xFF)
      bytes[1] = UInt8(i & 0xFF)
      let contentKey = ImageFrameStore.contentKey(for: bytes, namespace: "nativeapi")
      tokens.append(store.store(bytes, key: contentKey))
    }

    XCTAssertLessThanOrEqual(store.storedKeyCount, 8)
    XCTAssertLessThanOrEqual(store.retainedByteCount, 4096)
    XCTAssertNil(store.bytes(for: tokens[0]), "evicted old keys must release their bytes")
    XCTAssertNotNil(store.bytes(for: tokens[63]), "most recent frame must stay resolvable")

    // Accessing an older live key refreshes its LRU recency so it survives subsequent inserts.
    let survivingOldToken = tokens[58]
    XCTAssertNotNil(store.bytes(for: survivingOldToken))
    for i in 64..<70 {
      let bytes = Data([UInt8(i), 0x42, 0x99, 0x10])
      let contentKey = ImageFrameStore.contentKey(for: bytes, namespace: "nativeapi")
      _ = store.store(bytes, key: contentKey)
    }
    XCTAssertNotNil(
      store.bytes(for: survivingOldToken),
      "recently-read key should stay retained via LRU refresh"
    )
    XCTAssertLessThanOrEqual(store.storedKeyCount, 8)
  }
}
