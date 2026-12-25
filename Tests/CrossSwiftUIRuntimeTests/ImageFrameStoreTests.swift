import Foundation
import XCTest

@testable import CrossSwiftUIRuntime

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

  func testHistoryRespectsByteAndCountBudgets() {
    let small = ImageFrameStore(historyLimit: 8, byteLimit: 200)
    var tokens: [String] = []
    for index in 0..<5 {
      tokens.append(small.store(Data(repeating: UInt8(index), count: 100), key: "test.bytes"))
    }
    XCTAssertNil(small.bytes(for: tokens[0]), "old frame is evicted once history exceeds the byte budget")
    XCTAssertEqual(small.bytes(for: tokens[4]), Data(repeating: 4, count: 100))

    let short = ImageFrameStore(historyLimit: 2, byteLimit: 1_000_000)
    var frameTokens: [String] = []
    for index in 0..<4 {
      frameTokens.append(short.store(Data([UInt8(index)]), key: "test.count"))
    }
    XCTAssertNil(short.bytes(for: frameTokens[0]), "frame beyond the count limit is evicted")
    XCTAssertEqual(short.bytes(for: frameTokens[3]), Data([3]))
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

  func testImageConformsToEquatable() {
    XCTAssertEqual(Image(systemName: "star"), Image(systemName: "star"))
    XCTAssertNotEqual(Image(systemName: "star"), Image(systemName: "heart"))
    XCTAssertNotEqual(Image("logo"), Image("logo").resizable())
    XCTAssertEqual(Image("logo").renderingMode(.template), Image("logo").renderingMode(.template))
    XCTAssertNotEqual(Image("logo").renderingMode(.template), Image("logo").renderingMode(.original))

    let bytes = Data([1, 2, 3, 4])
    XCTAssertEqual(Image(data: bytes, key: "cam"), Image(data: bytes, key: "cam"))
    XCTAssertNotEqual(Image(data: bytes, key: "cam"), Image(data: Data([1, 2, 3, 5]), key: "cam"))
    XCTAssertNotEqual(Image(data: bytes, key: "cam"), Image(data: bytes, key: "other"))
  }
}
