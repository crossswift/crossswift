import Foundation

/// Pure-Swift PNG-backed Windows `.ico` multi-resolution encoder.
public enum ICOEncoder {
  public struct PNGEntry: Sendable {
    public let width: Int
    public let height: Int
    public let data: Data

    public init(width: Int, height: Int, data: Data) {
      self.width = width
      self.height = height
      self.data = data
    }
  }

  public static func readPNGDimensions(data: Data) -> (width: Int, height: Int)? {
    let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    guard data.count >= 24 else { return nil }
    let bytes = [UInt8](data.prefix(24))
    guard Array(bytes[0..<8]) == signature else { return nil }
    // IHDR chunk name: 'I', 'H', 'D', 'R'
    guard bytes[12] == 0x49, bytes[13] == 0x48, bytes[14] == 0x44, bytes[15] == 0x52 else {
      return nil
    }
    let width =
      (Int(bytes[16]) << 24)
      | (Int(bytes[17]) << 16)
      | (Int(bytes[18]) << 8)
      | Int(bytes[19])
    let height =
      (Int(bytes[20]) << 24)
      | (Int(bytes[21]) << 16)
      | (Int(bytes[22]) << 8)
      | Int(bytes[23])
    guard width > 0 && height > 0 else { return nil }
    return (width, height)
  }

  public static func encode(pngEntries: [PNGEntry]) -> Data? {
    guard !pngEntries.isEmpty else { return nil }
    let bounded = pngEntries.filter { $0.width <= 256 && $0.height <= 256 }
    let candidates = bounded.isEmpty
      ? [pngEntries.min(by: { $0.width * $0.height < $1.width * $1.height })!]
      : bounded.sorted(by: {
        if $0.width != $1.width { return $0.width < $1.width }
        return $0.height < $1.height
      })

    var unique: [PNGEntry] = []
    var seenDimensions = Set<String>()
    for item in candidates {
      let key = "\(item.width)x\(item.height)"
      if seenDimensions.insert(key).inserted {
        unique.append(item)
      }
    }
    guard !unique.isEmpty else { return nil }

    var output = Data()
    func appendUInt16LE(_ v: UInt16) {
      var le = v.littleEndian
      withUnsafeBytes(of: &le) { output.append(contentsOf: $0) }
    }
    func appendUInt32LE(_ v: UInt32) {
      var le = v.littleEndian
      withUnsafeBytes(of: &le) { output.append(contentsOf: $0) }
    }

    // ICONDIR header (6 bytes)
    appendUInt16LE(0) // reserved
    appendUInt16LE(1) // type: 1 = icon
    appendUInt16LE(UInt16(unique.count))

    var offset = 6 + unique.count * 16
    for entry in unique {
      let wByte: UInt8 = entry.width >= 256 ? 0 : UInt8(entry.width)
      let hByte: UInt8 = entry.height >= 256 ? 0 : UInt8(entry.height)
      output.append(wByte)
      output.append(hByte)
      output.append(0) // color count (0 = >=8bpp)
      output.append(0) // reserved
      appendUInt16LE(1) // color planes
      appendUInt16LE(32) // bits per pixel
      appendUInt32LE(UInt32(entry.data.count))
      appendUInt32LE(UInt32(offset))
      offset += entry.data.count
    }

    for entry in unique {
      output.append(entry.data)
    }
    return output
  }
}
