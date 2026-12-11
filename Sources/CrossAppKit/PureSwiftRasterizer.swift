import Foundation
#if os(Windows)
  import WinSDK
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Pure-Swift image header parser, PNG encoder/decoder, RGBA resizer, and 2D
/// software rasterizer shared across macOS, Windows, and Linux with zero C/C++
/// or GDI+ dependencies.
package enum CrossImageCodec {
  // MARK: - Header dimension parsing (PNG, JPEG, GIF, BMP, WebP)

  package static func parseDimensions(_ data: Data) -> (width: Int, height: Int)? {
    let bytes = [UInt8](data)
    let count = bytes.count
    guard count >= 10 else { return nil }

    // PNG: 8-byte signature + IHDR chunk (width @ 16..19, height @ 20..23)
    if count >= 24,
      bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47,
      bytes[4] == 0x0D, bytes[5] == 0x0A, bytes[6] == 0x1A, bytes[7] == 0x0A,
      bytes[12] == 0x49, bytes[13] == 0x48, bytes[14] == 0x44, bytes[15] == 0x52
    {
      let w = Int(readUInt32BE(bytes, 16))
      let h = Int(readUInt32BE(bytes, 20))
      return (w > 0 && h > 0) ? (w, h) : nil
    }

    // GIF: "GIF87a" or "GIF89a"
    if count >= 10,
      bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38,
      (bytes[4] == 0x37 || bytes[4] == 0x39), bytes[5] == 0x61
    {
      let w = Int(readUInt16LE(bytes, 6))
      let h = Int(readUInt16LE(bytes, 8))
      return (w > 0 && h > 0) ? (w, h) : nil
    }

    // BMP: "BM" + DIB header
    if count >= 26, bytes[0] == 0x42, bytes[1] == 0x4D {
      let headerSize = Int(readUInt32LE(bytes, 14))
      if headerSize == 12 && count >= 22 {
        let w = Int(readUInt16LE(bytes, 18))
        let h = Int(readUInt16LE(bytes, 20))
        return (w > 0 && h > 0) ? (w, h) : nil
      } else if headerSize >= 40 && count >= 26 {
        let w = Int(Int32(bitPattern: readUInt32LE(bytes, 18)))
        let h = abs(Int(Int32(bitPattern: readUInt32LE(bytes, 22))))
        return (w > 0 && h > 0) ? (w, h) : nil
      }
    }

    // WebP: "RIFF" .... "WEBP"
    if count >= 30,
      bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
      bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50
    {
      // VP8X (extended)
      if bytes[12] == 0x56, bytes[13] == 0x50, bytes[14] == 0x38, bytes[15] == 0x58 {
        let w = 1 + (Int(bytes[24]) | (Int(bytes[25]) << 8) | (Int(bytes[26]) << 16))
        let h = 1 + (Int(bytes[27]) | (Int(bytes[28]) << 8) | (Int(bytes[29]) << 16))
        return (w > 0 && h > 0) ? (w, h) : nil
      }
      // VP8L (lossless)
      if bytes[12] == 0x56, bytes[13] == 0x50, bytes[14] == 0x38, bytes[15] == 0x4C,
        count >= 25, bytes[20] == 0x2F
      {
        let b0 = UInt32(bytes[21])
        let b1 = UInt32(bytes[22])
        let b2 = UInt32(bytes[23])
        let b3 = UInt32(bytes[24])
        let bits = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
        let w = Int(bits & 0x3FFF) + 1
        let h = Int((bits >> 14) & 0x3FFF) + 1
        return (w > 0 && h > 0) ? (w, h) : nil
      }
      // VP8  (lossy)
      if bytes[12] == 0x56, bytes[13] == 0x50, bytes[14] == 0x38, bytes[15] == 0x20,
        count >= 30, bytes[23] == 0x9D, bytes[24] == 0x01, bytes[25] == 0x2A
      {
        let w = Int(readUInt16LE(bytes, 26) & 0x3FFF)
        let h = Int(readUInt16LE(bytes, 28) & 0x3FFF)
        return (w > 0 && h > 0) ? (w, h) : nil
      }
    }

    // JPEG: SOI (FF D8) + SOF0..SOF15 markers
    if count >= 4, bytes[0] == 0xFF, bytes[1] == 0xD8 {
      var i = 2
      while i + 4 <= count {
        if bytes[i] != 0xFF {
          i += 1
          continue
        }
        while i < count && bytes[i] == 0xFF { i += 1 }
        guard i < count else { break }
        let marker = bytes[i]
        i += 1
        if marker == 0xD9 || marker == 0xDA { break }
        if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8) { continue }
        guard i + 2 <= count else { break }
        let segLen = Int(readUInt16BE(bytes, i))
        guard segLen >= 2, i + segLen <= count else { break }
        let isSOF =
          (marker >= 0xC0 && marker <= 0xC3)
          || (marker >= 0xC5 && marker <= 0xC7)
          || (marker >= 0xC9 && marker <= 0xCB)
          || (marker >= 0xCD && marker <= 0xCF)
        if isSOF && segLen >= 7 {
          let h = Int(readUInt16BE(bytes, i + 3))
          let w = Int(readUInt16BE(bytes, i + 5))
          return (w > 0 && h > 0) ? (w, h) : nil
        }
        i += segLen
      }
    }

    return nil
  }

  package static func parseFileDimensions(_ path: String) -> (width: Int, height: Int)? {
    guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? fh.close() }
    let header = fh.readData(ofLength: 65536)
    if let dims = parseDimensions(header) {
      return dims
    }
    if header.count == 65536, let full = try? Data(contentsOf: URL(fileURLWithPath: path)) {
      return parseDimensions(full)
    }
    return nil
  }

  // MARK: - Pure-Swift PNG Encoder (8-bit RGBA, PNG Sub filter + RFC 1951 DEFLATE)

  package static func encodePNG(bgra: [UInt8], width: Int, height: Int) -> Data {
    guard width > 0, height > 0, bgra.count >= width * height * 4 else { return Data() }
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    var i = 0
    let total = width * height * 4
    while i < total {
      rgba[i] = bgra[i + 2]
      rgba[i + 1] = bgra[i + 1]
      rgba[i + 2] = bgra[i]
      rgba[i + 3] = bgra[i + 3]
      i += 4
    }
    return encodePNG(rgba: rgba, width: width, height: height)
  }

  package static func encodePNG(rgba: [UInt8], width: Int, height: Int) -> Data {
    guard width > 0, height > 0, rgba.count >= width * height * 4 else { return Data() }

    let rowBytes = width * 4
    var raw = [UInt8]()
    raw.reserveCapacity(height * (1 + rowBytes))
    for y in 0..<height {
      raw.append(1)  // Filter type 1 (Sub) for high LZ77 compressibility
      let start = y * rowBytes
      for x in 0..<rowBytes {
        let cur = rgba[start + x]
        let left: UInt8 = x >= 4 ? rgba[start + x - 4] : 0
        raw.append(cur &- left)
      }
    }

    let deflated = zlibDeflateFixed(raw)
    let stored = zlibStore(raw)
    let zlibData = deflated.count < stored.count ? deflated : stored
    var out = Data()
    out.reserveCapacity(64 + zlibData.count)
    out.append(contentsOf: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    var ihdr = [UInt8]()
    ihdr.reserveCapacity(13)
    appendUInt32BE(&ihdr, UInt32(width))
    appendUInt32BE(&ihdr, UInt32(height))
    ihdr.append(8)  // bit depth
    ihdr.append(6)  // color type: RGBA
    ihdr.append(0)  // compression
    ihdr.append(0)  // filter
    ihdr.append(0)  // interlace
    appendPNGChunk(&out, type: [0x49, 0x48, 0x44, 0x52], payload: ihdr)
    appendPNGChunk(&out, type: [0x49, 0x44, 0x41, 0x54], payload: zlibData)
    appendPNGChunk(&out, type: [0x49, 0x45, 0x4E, 0x44], payload: [])
    return out
  }

  // MARK: - Pure-Swift PNG Decoder (RFC 1950/1951 DEFLATE + PNG unfiltering)

  package static func decodePNG(_ data: Data) -> (rgba: [UInt8], width: Int, height: Int)? {
    let bytes = [UInt8](data)
    guard bytes.count >= 33,
      bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47,
      bytes[4] == 0x0D, bytes[5] == 0x0A, bytes[6] == 0x1A, bytes[7] == 0x0A
    else { return nil }

    var width = 0
    var height = 0
    var bitDepth: UInt8 = 0
    var colorType: UInt8 = 0
    var interlace: UInt8 = 0
    var idat = [UInt8]()
    var palette = [UInt8]()
    var trns = [UInt8]()

    var pos = 8
    while pos + 12 <= bytes.count {
      let len = Int(readUInt32BE(bytes, pos))
      guard len >= 0, pos + 12 + len <= bytes.count else { break }
      let t0 = bytes[pos + 4]
      let t1 = bytes[pos + 5]
      let t2 = bytes[pos + 6]
      let t3 = bytes[pos + 7]
      let dataStart = pos + 8
      let dataEnd = dataStart + len

      if t0 == 0x49 && t1 == 0x48 && t2 == 0x44 && t3 == 0x52 {  // IHDR
        guard len >= 13 else { return nil }
        width = Int(readUInt32BE(bytes, dataStart))
        height = Int(readUInt32BE(bytes, dataStart + 4))
        bitDepth = bytes[dataStart + 8]
        colorType = bytes[dataStart + 9]
        interlace = bytes[dataStart + 12]
      } else if t0 == 0x50 && t1 == 0x4C && t2 == 0x54 && t3 == 0x45 {  // PLTE
        palette.append(contentsOf: bytes[dataStart..<dataEnd])
      } else if t0 == 0x74 && t1 == 0x52 && t2 == 0x4E && t3 == 0x53 {  // tRNS
        trns.append(contentsOf: bytes[dataStart..<dataEnd])
      } else if t0 == 0x49 && t1 == 0x44 && t2 == 0x41 && t3 == 0x54 {  // IDAT
        idat.append(contentsOf: bytes[dataStart..<dataEnd])
      } else if t0 == 0x49 && t1 == 0x45 && t2 == 0x4E && t3 == 0x44 {  // IEND
        break
      }
      pos = dataEnd + 4
    }

    guard width > 0, height > 0, bitDepth == 8, interlace == 0, !idat.isEmpty else { return nil }
    let channels: Int
    switch colorType {
    case 0: channels = 1
    case 2: channels = 3
    case 3: channels = 1
    case 4: channels = 2
    case 6: channels = 4
    default: return nil
    }

    guard let raw = zlibInflate(idat) else { return nil }
    let stride = width * channels
    guard raw.count >= height * (stride + 1) else { return nil }

    var unfiltered = [UInt8](repeating: 0, count: height * stride)
    for y in 0..<height {
      let filter = raw[y * (stride + 1)]
      let srcRow = y * (stride + 1) + 1
      let dstRow = y * stride
      for x in 0..<stride {
        let cur = raw[srcRow + x]
        let a: UInt8 = x >= channels ? unfiltered[dstRow + x - channels] : 0
        let b: UInt8 = y > 0 ? unfiltered[dstRow - stride + x] : 0
        let c: UInt8 = (x >= channels && y > 0) ? unfiltered[dstRow - stride + x - channels] : 0
        let recon: UInt8
        switch filter {
        case 0: recon = cur
        case 1: recon = cur &+ a
        case 2: recon = cur &+ b
        case 3: recon = cur &+ UInt8((Int(a) + Int(b)) >> 1)
        case 4: recon = cur &+ paethPredictor(a, b, c)
        default: return nil
        }
        unfiltered[dstRow + x] = recon
      }
    }

    var rgba = [UInt8](repeating: 255, count: width * height * 4)
    switch colorType {
    case 6:
      rgba = unfiltered
    case 2:
      for p in 0..<(width * height) {
        rgba[p * 4] = unfiltered[p * 3]
        rgba[p * 4 + 1] = unfiltered[p * 3 + 1]
        rgba[p * 4 + 2] = unfiltered[p * 3 + 2]
        rgba[p * 4 + 3] = 255
      }
    case 0:
      for p in 0..<(width * height) {
        let g = unfiltered[p]
        rgba[p * 4] = g
        rgba[p * 4 + 1] = g
        rgba[p * 4 + 2] = g
        rgba[p * 4 + 3] = 255
      }
    case 4:
      for p in 0..<(width * height) {
        let g = unfiltered[p * 2]
        rgba[p * 4] = g
        rgba[p * 4 + 1] = g
        rgba[p * 4 + 2] = g
        rgba[p * 4 + 3] = unfiltered[p * 2 + 1]
      }
    case 3:
      for p in 0..<(width * height) {
        let idx = Int(unfiltered[p])
        if idx * 3 + 2 < palette.count {
          rgba[p * 4] = palette[idx * 3]
          rgba[p * 4 + 1] = palette[idx * 3 + 1]
          rgba[p * 4 + 2] = palette[idx * 3 + 2]
        }
        rgba[p * 4 + 3] = idx < trns.count ? trns[idx] : 255
      }
    default:
      return nil
    }
    return (rgba, width, height)
  }

  // MARK: - Bilinear RGBA Resize

  package static func resizeRGBA(
    _ src: [UInt8],
    width sw: Int,
    height sh: Int,
    toWidth dw: Int,
    toHeight dh: Int
  ) -> [UInt8] {
    guard sw > 0, sh > 0, dw > 0, dh > 0, src.count >= sw * sh * 4 else { return [] }
    if sw == dw && sh == dh { return Array(src.prefix(sw * sh * 4)) }

    var dst = [UInt8](repeating: 0, count: dw * dh * 4)
    let scaleX = Double(sw) / Double(dw)
    let scaleY = Double(sh) / Double(dh)

    for y in 0..<dh {
      let fy = (Double(y) + 0.5) * scaleY - 0.5
      let y0 = max(0, min(sh - 1, Int(floor(fy))))
      let y1 = max(0, min(sh - 1, y0 + 1))
      let wy = max(0.0, min(1.0, fy - Double(y0)))

      for x in 0..<dw {
        let fx = (Double(x) + 0.5) * scaleX - 0.5
        let x0 = max(0, min(sw - 1, Int(floor(fx))))
        let x1 = max(0, min(sw - 1, x0 + 1))
        let wx = max(0.0, min(1.0, fx - Double(x0)))

        let i00 = (y0 * sw + x0) * 4
        let i10 = (y0 * sw + x1) * 4
        let i01 = (y1 * sw + x0) * 4
        let i11 = (y1 * sw + x1) * 4

        let w00 = (1.0 - wx) * (1.0 - wy)
        let w10 = wx * (1.0 - wy)
        let w01 = (1.0 - wx) * wy
        let w11 = wx * wy

        let out = (y * dw + x) * 4
        for c in 0..<4 {
          let v =
            Double(src[i00 + c]) * w00
            + Double(src[i10 + c]) * w10
            + Double(src[i01 + c]) * w01
            + Double(src[i11 + c]) * w11
          dst[out + c] = UInt8(max(0, min(255, Int(v.rounded()))))
        }
      }
    }
    return dst
  }

  package static func resizePNG(
    _ data: Data,
    maxDimension: Int
  ) -> (data: Data, width: Int, height: Int)? {
    guard maxDimension > 0, let decoded = decodePNG(data) else { return nil }
    let w = decoded.width
    let h = decoded.height
    if w <= maxDimension && h <= maxDimension {
      return (data, w, h)
    }
    let scale = Double(maxDimension) / Double(max(w, h))
    let nw = max(1, Int((Double(w) * scale).rounded()))
    let nh = max(1, Int((Double(h) * scale).rounded()))
    let resized = resizeRGBA(decoded.rgba, width: w, height: h, toWidth: nw, toHeight: nh)
    let encoded = encodePNG(rgba: resized, width: nw, height: nh)
    return encoded.isEmpty ? nil : (encoded, nw, nh)
  }

  // MARK: - Internal byte / checksum / zlib helpers

  private static func readUInt16LE(_ b: [UInt8], _ o: Int) -> UInt16 {
    UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
  }

  private static func readUInt16BE(_ b: [UInt8], _ o: Int) -> UInt16 {
    (UInt16(b[o]) << 8) | UInt16(b[o + 1])
  }

  private static func readUInt32LE(_ b: [UInt8], _ o: Int) -> UInt32 {
    UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
  }

  private static func readUInt32BE(_ b: [UInt8], _ o: Int) -> UInt32 {
    (UInt32(b[o]) << 24) | (UInt32(b[o + 1]) << 16) | (UInt32(b[o + 2]) << 8) | UInt32(b[o + 3])
  }

  private static func appendUInt32BE(_ out: inout [UInt8], _ v: UInt32) {
    out.append(UInt8((v >> 24) & 0xFF))
    out.append(UInt8((v >> 16) & 0xFF))
    out.append(UInt8((v >> 8) & 0xFF))
    out.append(UInt8(v & 0xFF))
  }

  private static let crcTable: [UInt32] = {
    (0..<256).map { n in
      var c = UInt32(n)
      for _ in 0..<8 {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
      }
      return c
    }
  }()

  private static func crc32(_ chunks: [[UInt8]]) -> UInt32 {
    var c: UInt32 = 0xFFFFFFFF
    for chunk in chunks {
      for b in chunk {
        c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8)
      }
    }
    return c ^ 0xFFFFFFFF
  }

  private static func adler32(_ bytes: [UInt8]) -> UInt32 {
    var s1: UInt32 = 1
    var s2: UInt32 = 0
    for b in bytes {
      s1 = (s1 + UInt32(b)) % 65521
      s2 = (s2 + s1) % 65521
    }
    return (s2 << 16) | s1
  }

  private static func appendPNGChunk(_ out: inout Data, type: [UInt8], payload: [UInt8]) {
    var header = [UInt8]()
    appendUInt32BE(&header, UInt32(payload.count))
    out.append(contentsOf: header)
    out.append(contentsOf: type)
    out.append(contentsOf: payload)
    var crcBytes = [UInt8]()
    appendUInt32BE(&crcBytes, crc32([type, payload]))
    out.append(contentsOf: crcBytes)
  }

  private static func zlibStore(_ raw: [UInt8]) -> [UInt8] {
    var out = [UInt8]()
    out.reserveCapacity(raw.count + (raw.count / 65535 + 1) * 5 + 6)
    // Zlib header: CMF=0x78 (DEFLATE, 32K window), FLG=0x01 (check bits)
    out.append(0x78)
    out.append(0x01)
    var offset = 0
    repeat {
      let blockLen = min(65535, raw.count - offset)
      let isFinal: UInt8 = (offset + blockLen >= raw.count) ? 1 : 0
      out.append(isFinal)  // BFINAL | BTYPE=00 (stored)
      let len16 = UInt16(blockLen)
      let nlen16 = ~len16
      out.append(UInt8(len16 & 0xFF))
      out.append(UInt8((len16 >> 8) & 0xFF))
      out.append(UInt8(nlen16 & 0xFF))
      out.append(UInt8((nlen16 >> 8) & 0xFF))
      if blockLen > 0 {
        out.append(contentsOf: raw[offset..<(offset + blockLen)])
      }
      offset += blockLen
    } while offset < raw.count
    appendUInt32BE(&out, adler32(raw))
    return out
  }

  private struct BitWriter {
    var out: [UInt8] = []
    var bitBuf: UInt64 = 0
    var bitCount: Int = 0

    mutating func writeBits(_ value: UInt32, count: Int) {
      guard count > 0 else { return }
      bitBuf |= UInt64(value & ((1 << count) - 1)) << UInt64(bitCount)
      bitCount += count
      while bitCount >= 8 {
        out.append(UInt8(bitBuf & 0xFF))
        bitBuf >>= 8
        bitCount -= 8
      }
    }

    mutating func flushToByte() {
      if bitCount > 0 {
        out.append(UInt8(bitBuf & 0xFF))
        bitBuf = 0
        bitCount = 0
      }
    }
  }

  private static func reverseBits(_ code: UInt32, length: Int) -> UInt32 {
    var src = code
    var dst: UInt32 = 0
    for _ in 0..<length {
      dst = (dst << 1) | (src & 1)
      src >>= 1
    }
    return dst
  }

  private static let fixedLitCodes: [(code: UInt32, bits: Int)] = {
    var table = [(code: UInt32, bits: Int)](repeating: (0, 0), count: 288)
    for s in 0...143 { table[s] = (reverseBits(UInt32(0x30 + s), length: 8), 8) }
    for s in 144...255 { table[s] = (reverseBits(UInt32(0x190 + (s - 144)), length: 9), 9) }
    for s in 256...279 { table[s] = (reverseBits(UInt32(s - 256), length: 7), 7) }
    for s in 280...287 { table[s] = (reverseBits(UInt32(0xC0 + (s - 280)), length: 8), 8) }
    return table
  }()

  private static let fixedDistCodes: [UInt32] = {
    (0..<32).map { reverseBits(UInt32($0), length: 5) }
  }()

  private static func zlibDeflateFixed(_ raw: [UInt8]) -> [UInt8] {
    var writer = BitWriter()
    writer.out.reserveCapacity(max(32, raw.count / 3))
    writer.out.append(0x78)
    writer.out.append(0x01)

    // Single RFC 1951 fixed-Huffman block: BFINAL = 1, BTYPE = 01
    writer.writeBits(1, count: 1)
    writer.writeBits(1, count: 2)

    let count = raw.count
    let hashSize = 4096
    let hashMask = hashSize - 1
    var head = [Int](repeating: -1, count: hashSize)
    var prev = [Int](repeating: -1, count: 32768)

    @inline(__always)
    func hash3(_ i: Int) -> Int {
      let h = (Int(raw[i]) << 8) ^ (Int(raw[i + 1]) << 4) ^ Int(raw[i + 2])
      return (h &* 2654435761) & hashMask
    }

    @inline(__always)
    func insertHash(_ i: Int) {
      guard i + 2 < count else { return }
      let h = hash3(i)
      prev[i & 32767] = head[h]
      head[h] = i
    }

    var pos = 0
    while pos < count {
      var bestLen = 0
      var bestDist = 0
      if pos + 2 < count {
        let h = hash3(pos)
        var candidate = head[h]
        var chain = 0
        let maxLen = min(258, count - pos)
        while candidate >= 0 && chain < 32 {
          let dist = pos - candidate
          if dist <= 0 || dist > 32768 { break }
          if raw[candidate] == raw[pos] && raw[candidate + 1] == raw[pos + 1]
            && raw[candidate + 2] == raw[pos + 2]
          {
            var len = 3
            while len < maxLen && raw[candidate + len] == raw[pos + len] {
              len += 1
            }
            if len > bestLen {
              bestLen = len
              bestDist = dist
              if bestLen == maxLen { break }
            }
          }
          let next = prev[candidate & 32767]
          if next >= candidate { break }
          candidate = next
          chain += 1
        }
      }

      if bestLen >= 3 {
        var lenIdx = 0
        while lenIdx + 1 < lenBase.count && lenBase[lenIdx + 1] <= bestLen {
          lenIdx += 1
        }
        let litSym = 257 + lenIdx
        let lit = fixedLitCodes[litSym]
        writer.writeBits(lit.code, count: lit.bits)
        let lExtra = lenExtra[lenIdx]
        if lExtra > 0 {
          writer.writeBits(UInt32(bestLen - lenBase[lenIdx]), count: lExtra)
        }

        var distIdx = 0
        while distIdx + 1 < distBase.count && distBase[distIdx + 1] <= bestDist {
          distIdx += 1
        }
        writer.writeBits(fixedDistCodes[distIdx], count: 5)
        let dExtra = distExtra[distIdx]
        if dExtra > 0 {
          writer.writeBits(UInt32(bestDist - distBase[distIdx]), count: dExtra)
        }

        for k in 0..<bestLen {
          insertHash(pos + k)
        }
        pos += bestLen
      } else {
        insertHash(pos)
        let lit = fixedLitCodes[Int(raw[pos])]
        writer.writeBits(lit.code, count: lit.bits)
        pos += 1
      }
    }

    let eob = fixedLitCodes[256]
    writer.writeBits(eob.code, count: eob.bits)
    writer.flushToByte()
    appendUInt32BE(&writer.out, adler32(raw))
    return writer.out
  }

  private static func paethPredictor(_ a: UInt8, _ b: UInt8, _ c: UInt8) -> UInt8 {
    let ia = Int(a)
    let ib = Int(b)
    let ic = Int(c)
    let p = ia + ib - ic
    let pa = abs(p - ia)
    let pb = abs(p - ib)
    let pc = abs(p - ic)
    if pa <= pb && pa <= pc { return a }
    if pb <= pc { return b }
    return c
  }

  // MARK: - Minimal RFC 1951 DEFLATE Inflater

  private struct BitReader {
    let bytes: [UInt8]
    var bytePos: Int
    var bitBuf: UInt32 = 0
    var bitCount: Int = 0

    mutating func readBits(_ n: Int) -> Int? {
      while bitCount < n {
        guard bytePos < bytes.count else { return nil }
        bitBuf |= UInt32(bytes[bytePos]) << UInt32(bitCount)
        bytePos += 1
        bitCount += 8
      }
      let mask: UInt32 = (n == 32) ? 0xFFFFFFFF : ((1 << UInt32(n)) - 1)
      let val = Int(bitBuf & mask)
      bitBuf >>= UInt32(n)
      bitCount -= n
      return val
    }

    mutating func alignToByte() {
      let drop = bitCount & 7
      if drop > 0 {
        bitBuf >>= UInt32(drop)
        bitCount -= drop
      }
      while bitCount >= 8 {
        bytePos -= 1
        bitCount -= 8
      }
      bitBuf = 0
      bitCount = 0
    }
  }

  private struct HuffmanTable {
    var counts = [Int](repeating: 0, count: 16)
    var symbols = [Int]()

    init?(lengths: [Int]) {
      var maxBits = 0
      for l in lengths {
        guard l >= 0 && l <= 15 else { return nil }
        if l > 0 {
          counts[l] += 1
          if l > maxBits { maxBits = l }
        }
      }
      var offsets = [Int](repeating: 0, count: 16)
      var total = 0
      for b in 1...15 {
        offsets[b] = total
        total += counts[b]
      }
      symbols = [Int](repeating: 0, count: total)
      for (sym, l) in lengths.enumerated() where l > 0 {
        symbols[offsets[l]] = sym
        offsets[l] += 1
      }
    }

    func decode(_ reader: inout BitReader) -> Int? {
      var code = 0
      var first = 0
      var index = 0
      for len in 1...15 {
        guard let bit = reader.readBits(1) else { return nil }
        code |= bit
        let count = counts[len]
        if code - count < first {
          return symbols[index + (code - first)]
        }
        index += count
        first = (first + count) << 1
        code <<= 1
      }
      return nil
    }
  }

  private static let fixedLitTable: HuffmanTable = {
    var lens = [Int](repeating: 0, count: 288)
    for i in 0...143 { lens[i] = 8 }
    for i in 144...255 { lens[i] = 9 }
    for i in 256...279 { lens[i] = 7 }
    for i in 280...287 { lens[i] = 8 }
    return HuffmanTable(lengths: lens)!
  }()

  private static let fixedDistTable: HuffmanTable = {
    HuffmanTable(lengths: [Int](repeating: 5, count: 32))!
  }()

  private static let lenBase = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
    35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
  ]
  private static let lenExtra = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
    3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
  ]
  private static let distBase = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
    257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
  ]
  private static let distExtra = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
    7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
  ]
  private static let codeLenOrder = [
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
  ]

  private static func zlibInflate(_ data: [UInt8]) -> [UInt8]? {
    guard data.count >= 6 else { return nil }
    let cmf = data[0]
    let flg = data[1]
    guard (cmf & 0x0F) == 8, ((Int(cmf) << 8) + Int(flg)) % 31 == 0 else { return nil }
    var start = 2
    if (flg & 0x20) != 0 { start += 4 }  // FDICT
    guard start < data.count else { return nil }

    var reader = BitReader(bytes: data, bytePos: start)
    var out = [UInt8]()

    while true {
      guard let bfinal = reader.readBits(1), let btype = reader.readBits(2) else { return nil }
      if btype == 0 {
        reader.alignToByte()
        guard reader.bytePos + 4 <= data.count else { return nil }
        let len = Int(data[reader.bytePos]) | (Int(data[reader.bytePos + 1]) << 8)
        let nlen = Int(data[reader.bytePos + 2]) | (Int(data[reader.bytePos + 3]) << 8)
        guard (len ^ 0xFFFF) == nlen else { return nil }
        reader.bytePos += 4
        guard reader.bytePos + len <= data.count else { return nil }
        out.append(contentsOf: data[reader.bytePos..<(reader.bytePos + len)])
        reader.bytePos += len
      } else if btype == 1 || btype == 2 {
        let litTable: HuffmanTable
        let distTable: HuffmanTable
        if btype == 1 {
          litTable = fixedLitTable
          distTable = fixedDistTable
        } else {
          guard let hlit = reader.readBits(5),
            let hdist = reader.readBits(5),
            let hclen = reader.readBits(4)
          else { return nil }
          let numLit = hlit + 257
          let numDist = hdist + 1
          let numCode = hclen + 4
          var clLens = [Int](repeating: 0, count: 19)
          for i in 0..<numCode {
            guard let v = reader.readBits(3) else { return nil }
            clLens[codeLenOrder[i]] = v
          }
          guard let clTable = HuffmanTable(lengths: clLens) else { return nil }
          var allLens = [Int]()
          allLens.reserveCapacity(numLit + numDist)
          while allLens.count < numLit + numDist {
            guard let sym = clTable.decode(&reader) else { return nil }
            if sym < 16 {
              allLens.append(sym)
            } else if sym == 16 {
              guard let rep = reader.readBits(2), let prev = allLens.last else { return nil }
              for _ in 0..<(rep + 3) { allLens.append(prev) }
            } else if sym == 17 {
              guard let rep = reader.readBits(3) else { return nil }
              for _ in 0..<(rep + 3) { allLens.append(0) }
            } else if sym == 18 {
              guard let rep = reader.readBits(7) else { return nil }
              for _ in 0..<(rep + 11) { allLens.append(0) }
            } else {
              return nil
            }
          }
          guard let lt = HuffmanTable(lengths: Array(allLens.prefix(numLit))),
            let dt = HuffmanTable(lengths: Array(allLens[numLit..<(numLit + numDist)]))
          else { return nil }
          litTable = lt
          distTable = dt
        }

        while true {
          guard let sym = litTable.decode(&reader) else { return nil }
          if sym < 256 {
            out.append(UInt8(sym))
          } else if sym == 256 {
            break
          } else {
            let lIdx = sym - 257
            guard lIdx >= 0 && lIdx < lenBase.count else { return nil }
            let extraL = lenExtra[lIdx]
            let addL = extraL > 0 ? (reader.readBits(extraL) ?? -1) : 0
            guard addL >= 0 else { return nil }
            let length = lenBase[lIdx] + addL

            guard let dSym = distTable.decode(&reader), dSym >= 0 && dSym < distBase.count else {
              return nil
            }
            let extraD = distExtra[dSym]
            let addD = extraD > 0 ? (reader.readBits(extraD) ?? -1) : 0
            guard addD >= 0 else { return nil }
            let dist = distBase[dSym] + addD
            guard dist > 0 && dist <= out.count else { return nil }
            for _ in 0..<length {
              out.append(out[out.count - dist])
            }
          }
        }
      } else {
        return nil
      }
      if bfinal == 1 { break }
    }
    return out
  }
}

/// Pure-Swift 2D antialiased software rasterizer for offscreen vector symbols,
/// rounded-rect shapes, Bézier paths, and text rendering to PNG bytes.
package final class CrossOffscreenCanvas {
  package let width: Int
  package let height: Int
  private var pixels: [UInt8]

  package init?(width: Int, height: Int) {
    guard width > 0, height > 0 else { return nil }
    self.width = width
    self.height = height
    self.pixels = [UInt8](repeating: 0, count: width * height * 4)
  }

  private struct RGBA {
    let r: Double
    let g: Double
    let b: Double
    let a: Double

    init(argb: UInt32) {
      self.a = Double((argb >> 24) & 0xFF) / 255.0
      self.r = Double((argb >> 16) & 0xFF) / 255.0
      self.g = Double((argb >> 8) & 0xFF) / 255.0
      self.b = Double(argb & 0xFF) / 255.0
    }
  }

  @inline(__always)
  private func blendPixel(x: Int, y: Int, color: RGBA, coverage: Double) {
    guard x >= 0, x < width, y >= 0, y < height else { return }
    let sa = max(0.0, min(1.0, color.a * coverage))
    guard sa > 1e-4 else { return }
    let idx = (y * width + x) * 4
    let da = Double(pixels[idx + 3]) / 255.0
    let outA = sa + da * (1.0 - sa)
    guard outA > 1e-6 else { return }
    let dr = Double(pixels[idx]) / 255.0
    let dg = Double(pixels[idx + 1]) / 255.0
    let db = Double(pixels[idx + 2]) / 255.0
    let inv = 1.0 - sa
    let r = (color.r * sa + dr * da * inv) / outA
    let g = (color.g * sa + dg * da * inv) / outA
    let b = (color.b * sa + db * da * inv) / outA
    pixels[idx] = UInt8(max(0, min(255, Int((r * 255.0).rounded()))))
    pixels[idx + 1] = UInt8(max(0, min(255, Int((g * 255.0).rounded()))))
    pixels[idx + 2] = UInt8(max(0, min(255, Int((b * 255.0).rounded()))))
    pixels[idx + 3] = UInt8(max(0, min(255, Int((outA * 255.0).rounded()))))
  }

  package func drawShape(
    x: Double,
    y: Double,
    width w: Double,
    height h: Double,
    radius: Double,
    fillARGB: UInt32,
    strokeARGB: UInt32,
    strokeWidth: Double
  ) {
    guard w > 0, h > 0 else { return }
    let fill = RGBA(argb: fillARGB)
    let stroke = RGBA(argb: strokeARGB)
    let hasFill = fill.a > 0
    let hasStroke = strokeWidth > 0 && stroke.a > 0
    guard hasFill || hasStroke else { return }

    let rad = max(0.0, min(radius.isFinite ? radius : min(w, h) * 0.5, min(w, h) * 0.5))
    let cx = x + w * 0.5
    let cy = y + h * 0.5
    let halfW = w * 0.5 - rad
    let halfH = h * 0.5 - rad
    let halfStroke = strokeWidth * 0.5
    let pad = ceil(halfStroke) + 2.0

    let minX = max(0, Int(floor(x - pad)))
    let maxX = min(self.width - 1, Int(ceil(x + w + pad)))
    let minY = max(0, Int(floor(y - pad)))
    let maxY = min(self.height - 1, Int(ceil(y + h + pad)))
    guard minX <= maxX && minY <= maxY else { return }

    for py in minY...maxY {
      let dy = abs((Double(py) + 0.5) - cy) - halfH
      for px in minX...maxX {
        let dx = abs((Double(px) + 0.5) - cx) - halfW
        let ox = max(dx, 0.0)
        let oy = max(dy, 0.0)
        let dist = hypot(ox, oy) + min(max(dx, dy), 0.0) - rad

        if hasFill {
          let cov = max(0.0, min(1.0, 0.5 - dist))
          if cov > 0 {
            blendPixel(x: px, y: py, color: fill, coverage: cov)
          }
        }
        if hasStroke {
          let strokeDist = abs(dist) - halfStroke
          let cov = max(0.0, min(1.0, 0.5 - strokeDist))
          if cov > 0 {
            blendPixel(x: px, y: py, color: stroke, coverage: cov)
          }
        }
      }
    }
  }

  private struct Seg {
    let x0: Double
    let y0: Double
    let x1: Double
    let y1: Double
  }

  private static func flattenPath(_ commands: [Double]) -> ([Seg], [Seg]) {
    var strokeSegs = [Seg]()
    var fillSegs = [Seg]()
    var curX = 0.0
    var curY = 0.0
    var startX = 0.0
    var startY = 0.0
    var hasSubpath = false

    func closeIfNeeded() {
      if hasSubpath && (abs(curX - startX) > 1e-6 || abs(curY - startY) > 1e-6) {
        fillSegs.append(Seg(x0: curX, y0: curY, x1: startX, y1: startY))
      }
    }

    var i = 0
    while i < commands.count {
      let op = Int(commands[i])
      i += 1
      if op == 3 {
        if hasSubpath && (abs(curX - startX) > 1e-6 || abs(curY - startY) > 1e-6) {
          let s = Seg(x0: curX, y0: curY, x1: startX, y1: startY)
          strokeSegs.append(s)
          fillSegs.append(s)
        }
        curX = startX
        curY = startY
        hasSubpath = false
        continue
      }
      let needed = (op == 2) ? 6 : 2
      guard i + needed <= commands.count else { break }
      let x1 = commands[i]
      let y1 = commands[i + 1]
      i += 2

      if op == 0 {
        closeIfNeeded()
        curX = x1
        curY = y1
        startX = x1
        startY = y1
        hasSubpath = true
      } else if op == 1 {
        if abs(curX - x1) > 1e-6 || abs(curY - y1) > 1e-6 {
          let s = Seg(x0: curX, y0: curY, x1: x1, y1: y1)
          strokeSegs.append(s)
          fillSegs.append(s)
        }
        curX = x1
        curY = y1
        hasSubpath = true
      } else if op == 2 {
        let c2x = commands[i]
        let c2y = commands[i + 1]
        let ex = commands[i + 2]
        let ey = commands[i + 3]
        i += 4
        let chord = hypot(ex - curX, ey - curY)
        let poly = hypot(x1 - curX, y1 - curY) + hypot(c2x - x1, c2y - y1) + hypot(ex - c2x, ey - c2y)
        let steps = max(4, min(32, Int(ceil((poly + chord) * 0.35))))
        var px = curX
        var py = curY
        for step in 1...steps {
          let t = Double(step) / Double(steps)
          let mt = 1.0 - t
          let mt2 = mt * mt
          let t2 = t * t
          let nx = mt2 * mt * curX + 3.0 * mt2 * t * x1 + 3.0 * mt * t2 * c2x + t2 * t * ex
          let ny = mt2 * mt * curY + 3.0 * mt2 * t * y1 + 3.0 * mt * t2 * c2y + t2 * t * ey
          if abs(px - nx) > 1e-6 || abs(py - ny) > 1e-6 {
            let s = Seg(x0: px, y0: py, x1: nx, y1: ny)
            strokeSegs.append(s)
            fillSegs.append(s)
          }
          px = nx
          py = ny
        }
        curX = ex
        curY = ey
        hasSubpath = true
      }
    }
    closeIfNeeded()
    return (strokeSegs, fillSegs)
  }

  package func drawPath(
    commands: [Double],
    fillARGB: UInt32,
    strokeARGB: UInt32,
    strokeWidth: Double
  ) {
    guard !commands.isEmpty else { return }
    let fill = RGBA(argb: fillARGB)
    let stroke = RGBA(argb: strokeARGB)
    let hasFill = fill.a > 0
    let hasStroke = strokeWidth > 0 && stroke.a > 0
    guard hasFill || hasStroke else { return }

    let (strokeSegs, fillSegs) = Self.flattenPath(commands)

    if hasFill && !fillSegs.isEmpty {
      var minY = Double.greatestFiniteMagnitude
      var maxY = -Double.greatestFiniteMagnitude
      var minX = Double.greatestFiniteMagnitude
      var maxX = -Double.greatestFiniteMagnitude
      for s in fillSegs {
        minX = min(minX, min(s.x0, s.x1))
        maxX = max(maxX, max(s.x0, s.x1))
        minY = min(minY, min(s.y0, s.y1))
        maxY = max(maxY, max(s.y0, s.y1))
      }
      let yStart = max(0, Int(floor(minY)))
      let yEnd = min(height - 1, Int(ceil(maxY)))
      let xStart = max(0, Int(floor(minX)))
      let xEnd = min(width - 1, Int(ceil(maxX)))
      if xStart <= xEnd && yStart <= yEnd {
        let samples = 4
        let invSamples2 = 1.0 / Double(samples * samples)
        var crossings = [(x: Double, dir: Int)]()
        for py in yStart...yEnd {
          var rowCov = [Int](repeating: 0, count: xEnd - xStart + 1)
          for sy in 0..<samples {
            let y = Double(py) + (Double(sy) + 0.5) / Double(samples)
            crossings.removeAll(keepingCapacity: true)
            for s in fillSegs {
              if (s.y0 <= y && s.y1 > y) || (s.y1 <= y && s.y0 > y) {
                let t = (y - s.y0) / (s.y1 - s.y0)
                let ix = s.x0 + t * (s.x1 - s.x0)
                crossings.append((ix, s.y1 > s.y0 ? 1 : -1))
              }
            }
            if crossings.isEmpty { continue }
            crossings.sort { $0.x < $1.x }
            var winding = 0
            var ci = 0
            for px in xStart...xEnd {
              for sx in 0..<samples {
                let x = Double(px) + (Double(sx) + 0.5) / Double(samples)
                while ci < crossings.count && crossings[ci].x <= x {
                  winding += crossings[ci].dir
                  ci += 1
                }
                if winding != 0 {
                  rowCov[px - xStart] += 1
                }
              }
            }
          }
          for idx in 0..<rowCov.count where rowCov[idx] > 0 {
            blendPixel(
              x: xStart + idx,
              y: py,
              color: fill,
              coverage: Double(rowCov[idx]) * invSamples2
            )
          }
        }
      }
    }

    if hasStroke && !strokeSegs.isEmpty {
      let halfW = strokeWidth * 0.5
      let pad = ceil(halfW) + 1.5
      var minY = Double.greatestFiniteMagnitude
      var maxY = -Double.greatestFiniteMagnitude
      var minX = Double.greatestFiniteMagnitude
      var maxX = -Double.greatestFiniteMagnitude
      for s in strokeSegs {
        minX = min(minX, min(s.x0, s.x1))
        maxX = max(maxX, max(s.x0, s.x1))
        minY = min(minY, min(s.y0, s.y1))
        maxY = max(maxY, max(s.y0, s.y1))
      }
      let yStart = max(0, Int(floor(minY - pad)))
      let yEnd = min(height - 1, Int(ceil(maxY + pad)))
      let xStart = max(0, Int(floor(minX - pad)))
      let xEnd = min(width - 1, Int(ceil(maxX + pad)))
      if xStart <= xEnd && yStart <= yEnd {
        for py in yStart...yEnd {
          let y = Double(py) + 0.5
          for px in xStart...xEnd {
            let x = Double(px) + 0.5
            var bestDist = Double.greatestFiniteMagnitude
            for s in strokeSegs {
              let dx = s.x1 - s.x0
              let dy = s.y1 - s.y0
              let len2 = dx * dx + dy * dy
              let t = len2 > 1e-12 ? max(0.0, min(1.0, ((x - s.x0) * dx + (y - s.y0) * dy) / len2)) : 0.0
              let d = hypot(x - (s.x0 + t * dx), y - (s.y0 + t * dy))
              if d < bestDist { bestDist = d }
            }
            let cov = max(0.0, min(1.0, halfW + 0.5 - bestDist))
            if cov > 0 {
              blendPixel(x: px, y: py, color: stroke, coverage: cov)
            }
          }
        }
      }
    }
  }

  /// Renders text into the offscreen canvas using native system fonts on Windows
  /// (GDI `DrawTextW`) and Linux (dynamically loaded Pango/Cairo), falling back
  /// to the built-in 5x7 bitmap font when system text rendering is unavailable.
  package func drawText(
    _ text: String,
    x: Double,
    y: Double,
    width maxW: Double,
    height maxH: Double,
    fontSize: Double,
    colorARGB: UInt32
  ) {
    let color = RGBA(argb: colorARGB)
    guard color.a > 0, !text.isEmpty, maxW > 0, maxH > 0 else { return }

    #if os(Windows)
      if drawTextWindowsGDI(text, x: x, y: y, width: maxW, height: maxH, fontSize: fontSize, color: color) {
        return
      }
    #elseif os(Linux)
      if drawTextLinuxPangoCairo(text, x: x, y: y, width: maxW, height: maxH, fontSize: fontSize, color: color) {
        return
      }
    #endif

    drawTextBitmapFallback(text, x: x, y: y, width: maxW, height: maxH, fontSize: fontSize, color: color)
  }

  #if os(Windows)
    private func drawTextWindowsGDI(
      _ text: String,
      x: Double,
      y: Double,
      width maxW: Double,
      height maxH: Double,
      fontSize: Double,
      color: RGBA
    ) -> Bool {
      let bx = Int(floor(x))
      let by = Int(floor(y))
      let bw = max(1, min(width, Int(ceil(maxW))))
      let bh = max(1, min(height, Int(ceil(maxH))))
      guard let hdc = CreateCompatibleDC(nil) else { return false }
      defer { _ = DeleteDC(hdc) }

      var bmi = BITMAPINFO()
      bmi.bmiHeader.biSize = DWORD(MemoryLayout<BITMAPINFOHEADER>.size)
      bmi.bmiHeader.biWidth = Int32(bw)
      bmi.bmiHeader.biHeight = -Int32(bh)  // top-down
      bmi.bmiHeader.biPlanes = 1
      bmi.bmiHeader.biBitCount = 32
      bmi.bmiHeader.biCompression = DWORD(BI_RGB)

      var bitsPtr: UnsafeMutableRawPointer?
      guard let dib = CreateDIBSection(hdc, &bmi, UINT(DIB_RGB_COLORS), &bitsPtr, nil, 0),
        let rawBits = bitsPtr
      else { return false }
      defer { _ = DeleteObject(dib) }

      let oldBmp = SelectObject(hdc, dib)
      defer { _ = SelectObject(hdc, oldBmp) }
      _ = memset(rawBits, 0, bw * bh * 4)

      let fontName = Array("Segoe UI".utf16) + [0]
      let pixelHeight = -max(8, Int32(fontSize.rounded()))
      let hfont: HFONT? = fontName.withUnsafeBufferPointer { buf in
        CreateFontW(
          pixelHeight, 0, 0, 0, FW_NORMAL, 0, 0, 0,
          DWORD(DEFAULT_CHARSET),
          DWORD(OUT_DEFAULT_PRECIS),
          DWORD(CLIP_DEFAULT_PRECIS),
          DWORD(ANTIALIASED_QUALITY),
          DWORD(DEFAULT_PITCH | FF_SWISS),
          buf.baseAddress
        )
      }
      let oldFont = hfont.map { SelectObject(hdc, $0) }
      defer {
        if let oldFont { _ = SelectObject(hdc, oldFont) }
        if let hfont { _ = DeleteObject(hfont) }
      }

      _ = SetBkMode(hdc, TRANSPARENT)
      _ = SetTextColor(hdc, 0x00FF_FFFF)

      var rect = RECT(left: 0, top: 0, right: Int32(bw), bottom: Int32(bh))
      var wideText = Array(text.utf16)
      let flags = UINT(DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX)
      let drawn = wideText.withUnsafeMutableBufferPointer { buf in
        DrawTextW(hdc, buf.baseAddress, Int32(buf.count), &rect, flags)
      }
      guard drawn > 0 else { return false }
      _ = GdiFlush()

      let pxBytes = rawBits.assumingMemoryBound(to: UInt8.self)
      for py in 0..<bh {
        let rowOff = py * bw * 4
        for px in 0..<bw {
          let i = rowOff + px * 4
          let lum = max(pxBytes[i], max(pxBytes[i + 1], pxBytes[i + 2]))
          if lum > 0 {
            blendPixel(x: bx + px, y: by + py, color: color, coverage: Double(lum) / 255.0)
          }
        }
      }
      return true
    }
  #endif

  #if os(Linux)
    private enum _LinuxPangoCairo {
      typealias CairoCreateForDataFn = @convention(c) (
        UnsafeMutablePointer<UInt8>?, Int32, Int32, Int32, Int32
      ) -> UnsafeMutableRawPointer?
      typealias CairoCreateFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
      typealias CairoDestroyFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
      typealias CairoSurfaceFlushFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
      typealias CairoSetSourceRGBAFn = @convention(c) (
        UnsafeMutableRawPointer?, Double, Double, Double, Double
      ) -> Void
      typealias CairoMoveToFn = @convention(c) (UnsafeMutableRawPointer?, Double, Double) -> Void
      typealias PangoCairoCreateLayoutFn = @convention(c) (
        UnsafeMutableRawPointer?
      ) -> UnsafeMutableRawPointer?
      typealias PangoCairoShowLayoutFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
      ) -> Void
      typealias PangoFontDescFromStringFn = @convention(c) (
        UnsafePointer<CChar>?
      ) -> UnsafeMutableRawPointer?
      typealias PangoFontDescFreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
      typealias PangoLayoutSetFontDescFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
      ) -> Void
      typealias PangoLayoutSetTextFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafePointer<CChar>?, Int32
      ) -> Void
      typealias PangoLayoutSetWidthFn = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
      typealias PangoLayoutGetPixelSizeFn = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?
      ) -> Void
      typealias GObjectUnrefFn = @convention(c) (UnsafeMutableRawPointer?) -> Void

      final class Loaded: @unchecked Sendable {
        let surfaceForData: CairoCreateForDataFn?
        let cairoCreate: CairoCreateFn?
        let cairoDestroy: CairoDestroyFn?
        let surfaceDestroy: CairoDestroyFn?
        let surfaceFlush: CairoSurfaceFlushFn?
        let setSourceRGBA: CairoSetSourceRGBAFn?
        let moveTo: CairoMoveToFn?
        let createLayout: PangoCairoCreateLayoutFn?
        let showLayout: PangoCairoShowLayoutFn?
        let fontDescFromString: PangoFontDescFromStringFn?
        let fontDescFree: PangoFontDescFreeFn?
        let layoutSetFontDesc: PangoLayoutSetFontDescFn?
        let layoutSetText: PangoLayoutSetTextFn?
        let layoutSetWidth: PangoLayoutSetWidthFn?
        let layoutGetPixelSize: PangoLayoutGetPixelSizeFn?
        let objectUnref: GObjectUnrefFn?

        init() {
          let pc = dlopen("libpangocairo-1.0.so.0", RTLD_LAZY)
          let cr = dlopen("libcairo.so.2", RTLD_LAZY) ?? pc
          let pg = dlopen("libpango-1.0.so.0", RTLD_LAZY) ?? pc
          let go = dlopen("libgobject-2.0.so.0", RTLD_LAZY) ?? pc
          func sym<T>(_ h: UnsafeMutableRawPointer?, _ name: String, as type: T.Type) -> T? {
            guard let h, let raw = dlsym(h, name) else { return nil }
            return unsafeBitCast(raw, to: type)
          }
          surfaceForData = sym(cr, "cairo_image_surface_create_for_data", as: CairoCreateForDataFn.self)
          cairoCreate = sym(cr, "cairo_create", as: CairoCreateFn.self)
          cairoDestroy = sym(cr, "cairo_destroy", as: CairoDestroyFn.self)
          surfaceDestroy = sym(cr, "cairo_surface_destroy", as: CairoDestroyFn.self)
          surfaceFlush = sym(cr, "cairo_surface_flush", as: CairoSurfaceFlushFn.self)
          setSourceRGBA = sym(cr, "cairo_set_source_rgba", as: CairoSetSourceRGBAFn.self)
          moveTo = sym(cr, "cairo_move_to", as: CairoMoveToFn.self)
          createLayout = sym(pc, "pango_cairo_create_layout", as: PangoCairoCreateLayoutFn.self)
          showLayout = sym(pc, "pango_cairo_show_layout", as: PangoCairoShowLayoutFn.self)
          fontDescFromString = sym(pg, "pango_font_description_from_string", as: PangoFontDescFromStringFn.self)
          fontDescFree = sym(pg, "pango_font_description_free", as: PangoFontDescFreeFn.self)
          layoutSetFontDesc = sym(pg, "pango_layout_set_font_description", as: PangoLayoutSetFontDescFn.self)
          layoutSetText = sym(pg, "pango_layout_set_text", as: PangoLayoutSetTextFn.self)
          layoutSetWidth = sym(pg, "pango_layout_set_width", as: PangoLayoutSetWidthFn.self)
          layoutGetPixelSize = sym(pg, "pango_layout_get_pixel_size", as: PangoLayoutGetPixelSizeFn.self)
          objectUnref = sym(go, "g_object_unref", as: GObjectUnrefFn.self)
        }
      }

      static let shared = Loaded()
    }

    private func drawTextLinuxPangoCairo(
      _ text: String,
      x: Double,
      y: Double,
      width maxW: Double,
      height maxH: Double,
      fontSize: Double,
      color: RGBA
    ) -> Bool {
      let api = _LinuxPangoCairo.shared
      guard let surfaceForData = api.surfaceForData,
        let cairoCreate = api.cairoCreate,
        let cairoDestroy = api.cairoDestroy,
        let surfaceDestroy = api.surfaceDestroy,
        let surfaceFlush = api.surfaceFlush,
        let setSourceRGBA = api.setSourceRGBA,
        let moveTo = api.moveTo,
        let createLayout = api.createLayout,
        let showLayout = api.showLayout,
        let fontDescFromString = api.fontDescFromString,
        let fontDescFree = api.fontDescFree,
        let layoutSetFontDesc = api.layoutSetFontDesc,
        let layoutSetText = api.layoutSetText,
        let layoutSetWidth = api.layoutSetWidth,
        let layoutGetPixelSize = api.layoutGetPixelSize,
        let objectUnref = api.objectUnref
      else { return false }

      let bx = Int(floor(x))
      let by = Int(floor(y))
      let bw = max(1, min(width, Int(ceil(maxW))))
      let bh = max(1, min(height, Int(ceil(maxH))))
      var scratch = [UInt8](repeating: 0, count: bw * bh * 4)

      let ok: Bool = scratch.withUnsafeMutableBufferPointer { buf in
        // CAIRO_FORMAT_ARGB32 = 0 (premultiplied BGRA on little-endian)
        guard let surface = surfaceForData(buf.baseAddress, 0, Int32(bw), Int32(bh), Int32(bw * 4))
        else { return false }
        defer { surfaceDestroy(surface) }
        guard let cr = cairoCreate(surface) else { return false }
        defer { cairoDestroy(cr) }
        guard let layout = createLayout(cr) else { return false }
        defer { objectUnref(layout) }

        let descStr = "Sans \(max(6, Int(fontSize.rounded())))px"
        if let desc = descStr.withCString({ fontDescFromString($0) }) {
          layoutSetFontDesc(layout, desc)
          fontDescFree(desc)
        }
        layoutSetWidth(layout, Int32(bw) * 1024)  // PANGO_SCALE = 1024
        text.withCString { cstr in
          layoutSetText(layout, cstr, -1)
        }
        var tw: Int32 = 0
        var th: Int32 = 0
        layoutGetPixelSize(layout, &tw, &th)
        let offsetY = max(0.0, (Double(bh) - Double(th)) * 0.5)
        moveTo(cr, 0.0, offsetY)
        setSourceRGBA(cr, 1.0, 1.0, 1.0, 1.0)
        showLayout(cr, layout)
        surfaceFlush(surface)
        return true
      }
      guard ok else { return false }

      for py in 0..<bh {
        let rowOff = py * bw * 4
        for px in 0..<bw {
          let a = scratch[rowOff + px * 4 + 3]
          if a > 0 {
            blendPixel(x: bx + px, y: by + py, color: color, coverage: Double(a) / 255.0)
          }
        }
      }
      return true
    }
  #endif

  private func drawTextBitmapFallback(
    _ text: String,
    x: Double,
    y: Double,
    width maxW: Double,
    height maxH: Double,
    fontSize: Double,
    color: RGBA
  ) {
    let scale = max(1.0, fontSize / 7.0)
    let advance = 6.0 * scale
    let glyphH = 7.0 * scale
    let baseY = y + max(0.0, (maxH - glyphH) * 0.5)
    var penX = x

    for scalar in text.unicodeScalars {
      if penX + 5.0 * scale > x + maxW + 1.0 { break }
      let rows = Self.bitmap5x7(for: scalar)
      for (ry, bits) in rows.enumerated() {
        for rx in 0..<5 where (bits & (1 << (4 - rx))) != 0 {
          let gx0 = Int(floor(penX + Double(rx) * scale))
          let gy0 = Int(floor(baseY + Double(ry) * scale))
          let gx1 = max(gx0, Int(ceil(penX + Double(rx + 1) * scale)) - 1)
          let gy1 = max(gy0, Int(ceil(baseY + Double(ry + 1) * scale)) - 1)
          for py in gy0...gy1 {
            for px in gx0...gx1 {
              blendPixel(x: px, y: py, color: color, coverage: 1.0)
            }
          }
        }
      }
      penX += advance
    }
  }

  package func finishPNG() -> Data {
    CrossImageCodec.encodePNG(rgba: pixels, width: width, height: height)
  }

  private static func bitmap5x7(for scalar: UnicodeScalar) -> [UInt8] {
    let code = scalar.value
    guard code >= 32 && code <= 126 else {
      return [0x1F, 0x11, 0x11, 0x11, 0x11, 0x11, 0x1F]
    }
    switch code {
    case 32: return [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]  // ' '
    case 33: return [0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04]  // '!'
    case 43: return [0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00]  // '+'
    case 45: return [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00]  // '-'
    case 46: return [0x00, 0x00, 0x00, 0x00, 0x00, 0x06, 0x06]  // '.'
    case 47: return [0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10]  // '/'
    case 48: return [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E]  // '0'
    case 49: return [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E]  // '1'
    case 50: return [0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F]  // '2'
    case 51: return [0x1F, 0x02, 0x04, 0x06, 0x01, 0x11, 0x0E]  // '3'
    case 52: return [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02]  // '4'
    case 53: return [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E]  // '5'
    case 54: return [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E]  // '6'
    case 55: return [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08]  // '7'
    case 56: return [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E]  // '8'
    case 57: return [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C]  // '9'
    case 58: return [0x00, 0x06, 0x06, 0x00, 0x06, 0x06, 0x00]  // ':'
    case 65, 97: return [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11]   // A/a
    case 66, 98: return [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E]   // B/b
    case 67, 99: return [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E]   // C/c
    case 68, 100: return [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C]  // D/d
    case 69, 101: return [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F]  // E/e
    case 70, 102: return [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10]  // F/f
    case 71, 103: return [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F]  // G/g
    case 72, 104: return [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11]  // H/h
    case 73, 105: return [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E]  // I/i
    case 74, 106: return [0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C]  // J/j
    case 75, 107: return [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11]  // K/k
    case 76, 108: return [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F]  // L/l
    case 77, 109: return [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11]  // M/m
    case 78, 110: return [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11]  // N/n
    case 79, 111: return [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E]  // O/o
    case 80, 112: return [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10]  // P/p
    case 81, 113: return [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D]  // Q/q
    case 82, 114: return [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11]  // R/r
    case 83, 115: return [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E]  // S/s
    case 84, 116: return [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04]  // T/t
    case 85, 117: return [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E]  // U/u
    case 86, 118: return [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04]  // V/v
    case 87, 119: return [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11]  // W/w
    case 88, 120: return [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11]  // X/x
    case 89, 121: return [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04]  // Y/y
    case 90, 122: return [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F]  // Z/z
    default: return [0x0E, 0x11, 0x02, 0x04, 0x04, 0x00, 0x04]  // '?'
    }
  }
}
