import Foundation
import XCTest

@testable import SwiftUIRuntime

final class ImageFrameStoreTests: XCTestCase {
  private let path = ViewPath()

  func testImageDataPublishesMemoryTokenInsteadOfAFilePath() {
    let frame = Data([0xFF, 0xD8, 0xFF, 0xD9])
    let image = Image(data: frame, key: "test.publishes").resizable()
    let first = image._makeElement(path: path)
    XCTAssertTrue(first.props.imagePath.hasPrefix("mem://frame/"))
    XCTAssertEqual(ImageFrameStore.shared.bytes(for: first.props.imagePath), frame)
    XCTAssertTrue(first.props.fillWidth)

    let second = image._makeElement(path: path)
    XCTAssertEqual(second.props.imagePath, first.props.imagePath)
    XCTAssertFalse(first.props.imagePath.contains(".jpg"))
  }

  func testIdenticalBytesUnderOneKeyKeepTheSameToken() {
    let key = "test.same-bytes"
    let frame = Data(repeating: 0x5A, count: 64)
    let first = ImageFrameStore.shared.store(frame, key: key)
    let again = ImageFrameStore.shared.store(Data(frame), key: key)
    XCTAssertEqual(first, again)

    let next = ImageFrameStore.shared.store(Data(repeating: 0x5B, count: 64), key: key)
    XCTAssertNotEqual(next, first)
    XCTAssertEqual(ImageFrameStore.shared.bytes(for: next), Data(repeating: 0x5B, count: 64))
    // The previous frame stays resolvable while a host finishes decoding it.
    XCTAssertEqual(ImageFrameStore.shared.bytes(for: first), frame)
  }

  func testKeysAreIndependentStreams() {
    let frame = Data([1, 2, 3, 4])
    let a = ImageFrameStore.shared.store(frame, key: "test.stream-a")
    let b = ImageFrameStore.shared.store(frame, key: "test.stream-b")
    XCTAssertNotEqual(a, b)
    let a2 = ImageFrameStore.shared.store(Data([9, 9]), key: "test.stream-a")
    XCTAssertNotEqual(a2, a)
    XCTAssertEqual(ImageFrameStore.shared.bytes(for: b), frame)
  }

  func testUnknownAndNonMemoryTokensResolveToNil() {
    XCTAssertNil(ImageFrameStore.shared.bytes(for: "/tmp/live-0.jpg"))
    XCTAssertNil(ImageFrameStore.shared.bytes(for: "sf://camera"))
    XCTAssertNil(ImageFrameStore.shared.bytes(for: "mem://frame/999999999"))
  }

  func testOldFramesAgeOutButTheLatestTokenStaysResolvable() {
    let key = "test.aging"
    var first = ""
    var frames: [String: Data] = [:]
    for index in 0..<20 {
      let data = Data([UInt8(index), UInt8(index &+ 1)])
      let token = ImageFrameStore.shared.store(data, key: key)
      if first.isEmpty { first = token }
      frames[token] = data
    }
    guard let latest = frames.keys.sorted(by: { lhs, rhs in
      (Int(lhs.split(separator: "/").last ?? "") ?? 0) < (Int(rhs.split(separator: "/").last ?? "") ?? 0)
    }).last else {
      return XCTFail("no frames stored")
    }
    XCTAssertNil(ImageFrameStore.shared.bytes(for: first))
    XCTAssertEqual(ImageFrameStore.shared.bytes(for: latest), frames[latest])
  }
}
