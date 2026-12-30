import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

final class PNGBackReferenceTests: XCTestCase {
  func testRepeatedPixelsAndScanlinesRoundTrip() throws {
    // Both overlapping pixel matches and non-overlapping row matches occur
    // in screenshots with large flat backgrounds and repeated edges.
    let width = 456
    let height = 128
    var row = [UInt8]()
    for x in 0..<width {
      let shade = UInt8((x / 15) % 3 * 75)
      row.append(contentsOf: [shade, 17, 88, 255])
    }
    let rgba = Array(repeating: row, count: height).flatMap { $0 }
    let data = CrossImageCodec.encodePNG(rgba: rgba, width: width, height: height)
    let decoded = try XCTUnwrap(CrossImageCodec.decodePNG(data))
    XCTAssertEqual(decoded.width, width)
    XCTAssertEqual(decoded.height, height)
    XCTAssertEqual(decoded.rgba, rgba)
  }
}
