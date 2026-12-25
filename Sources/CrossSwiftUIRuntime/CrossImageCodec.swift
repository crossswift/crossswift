
/// Fast pure-Swift RFC 1950 (zlib) / RFC 1951 (DEFLATE) inflater using a 9-bit
/// primary Huffman lookup table, 64-bit bit buffer, and block LZ77 copies.
public enum ZlibInflater {
  private static let lutBits = 9
  private static let lutSize = 1 << lutBits
  private static let lutMask = lutSize - 1
  private static let maxOutputBytes = 64 * 1024 * 1024

  private struct BitReader {
    let bytes: [UInt8]
    var bytePos: Int
    var bitBuf: UInt64 = 0
    var bitCount: Int = 0

    init(bytes: [UInt8], offset: Int) {
      self.bytes = bytes
      self.bytePos = offset
    }

    @inline(__always)
    mutating func refill() {
      let count = bytes.count
      while bitCount <= 56 && bytePos < count {
        bitBuf |= UInt64(bytes[bytePos]) << UInt64(bitCount)
        bytePos += 1
        bitCount += 8
      }
    }

    @inline(__always)
    mutating func readBits(_ n: Int) -> Int? {
      if n == 0 { return 0 }
      if bitCount < n {
        refill()
        if bitCount < n { return nil }
      }
      let mask = (UInt64(1) << UInt64(n)) - 1
      let val = Int(bitBuf & mask)
      bitBuf >>= UInt64(n)
      bitCount -= n
      return val
    }

    @inline(__always)
    mutating func alignToByte() {
      let drop = bitCount & 7
      bitBuf >>= UInt64(drop)
      bitCount -= drop
    }

    mutating func readUInt16LE() -> Int? {
      alignToByte()
      guard let lo = readBits(8), let hi = readBits(8) else { return nil }
      return lo | (hi << 8)
    }

    mutating func readAlignedBytes(_ length: Int, into output: inout [UInt8]) -> Bool {
      alignToByte()
      var remaining = length
      while remaining > 0 && bitCount >= 8 {
        output.append(UInt8(bitBuf & 0xFF))
        bitBuf >>= 8
        bitCount -= 8
        remaining -= 1
      }
      guard bytePos + remaining <= bytes.count else { return false }
      if remaining > 0 {
        output.append(contentsOf: bytes[bytePos..<(bytePos + remaining)])
        bytePos += remaining
      }
      return true
    }
  }

  private struct HuffmanTable {
    /// Entry packs `(symbol << 5) | bitLength`; `0` means code length > `lutBits` or invalid.
    var lut: [UInt16]
    var counts: [Int]
    var symbols: [Int]
    var maxCodeLen: Int

    init?(codeLengths: [Int]) {
      let maxBits = 15
      var blCount = [Int](repeating: 0, count: maxBits + 1)
      var maxLen = 0
      for len in codeLengths where len > 0 {
        guard len <= maxBits else { return nil }
        blCount[len] += 1
        if len > maxLen { maxLen = len }
      }

      // Guard against oversubscribed Huffman trees.
      if maxLen > 0 {
        var left = 1
        for bits in 1...maxLen {
          left <<= 1
          left -= blCount[bits]
          if left < 0 { return nil }
        }
      }

      var offsets = [Int](repeating: 0, count: maxBits + 1)
      var total = 0
      for bits in 1...maxBits {
        offsets[bits] = total
        total += blCount[bits]
      }
      var syms = [Int](repeating: 0, count: total)
      for (sym, len) in codeLengths.enumerated() where len > 0 {
        syms[offsets[len]] = sym
        offsets[len] += 1
      }

      var nextCode = [Int](repeating: 0, count: maxBits + 1)
      var code = 0
      for bits in 1...maxBits {
        code = (code + blCount[bits - 1]) << 1
        nextCode[bits] = code
      }

      var table = [UInt16](repeating: 0, count: ZlibInflater.lutSize)
      for (sym, len) in codeLengths.enumerated() where len > 0 && len <= ZlibInflater.lutBits {
        let canonical = nextCode[len]
        nextCode[len] = canonical + 1
        var reversed = 0
        var src = canonical
        for _ in 0..<len {
          reversed = (reversed << 1) | (src & 1)
          src >>= 1
        }
        let packed = UInt16((sym << 5) | len)
        let step = 1 << len
        var idx = reversed
        while idx < ZlibInflater.lutSize {
          table[idx] = packed
          idx += step
        }
      }

      self.lut = table
      self.counts = blCount
      self.symbols = syms
      self.maxCodeLen = maxLen
    }

    @inline(__always)
    func decode(_ reader: inout BitReader) -> Int? {
      if reader.bitCount < 15 {
        reader.refill()
      }
      if reader.bitCount > 0 {
        let entry = lut[Int(reader.bitBuf & UInt64(ZlibInflater.lutMask))]
        if entry != 0 {
          let len = Int(entry & 0x1F)
          if reader.bitCount >= len {
            reader.bitBuf >>= UInt64(len)
            reader.bitCount -= len
            return Int(entry >> 5)
          }
        }
      }
      guard maxCodeLen > 0 else { return nil }
      var code = 0
      var first = 0
      var index = 0
      for len in 1...maxCodeLen {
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

  private static let lengthBase = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
    35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
  ]
  private static let lengthExtra = [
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
  private static let codeLengthOrder = [
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
  ]

  private static let fixedLitTable: HuffmanTable = {
    var litLengths = [Int](repeating: 0, count: 288)
    for i in 0...143 { litLengths[i] = 8 }
    for i in 144...255 { litLengths[i] = 9 }
    for i in 256...279 { litLengths[i] = 7 }
    for i in 280...287 { litLengths[i] = 8 }
    return HuffmanTable(codeLengths: litLengths)!
  }()

  private static let fixedDistTable: HuffmanTable = {
    HuffmanTable(codeLengths: [Int](repeating: 5, count: 32))!
  }()

  /// Decompresses an RFC 1950 zlib stream (or raw DEFLATE fallback when header is absent).
  public static func decompress(_ input: [UInt8]) -> [UInt8]? {
    guard input.count >= 2 else { return nil }
    var offset = 0
    let cmf = Int(input[0])
    let flg = Int(input[1])
    if (cmf & 0x0F) == 8 && ((cmf << 8) | flg) % 31 == 0 {
      offset = 2
      if (flg & 0x20) != 0 {
        offset += 4
      }
    }
    guard offset < input.count else { return nil }
    return inflateRaw(input, offset: offset)
  }

  /// Decompresses a raw RFC 1951 DEFLATE stream starting at `offset`.
  public static func inflateRaw(_ input: [UInt8], offset: Int = 0) -> [UInt8]? {
    guard offset >= 0, offset < input.count else { return nil }
    var reader = BitReader(bytes: input, offset: offset)
    var output: [UInt8] = []
    output.reserveCapacity(min(maxOutputBytes, max(64, (input.count - offset) * 2)))

    while true {
      guard let bfinal = reader.readBits(1),
            let btype = reader.readBits(2)
      else { return nil }

      switch btype {
      case 0:
        guard let len = reader.readUInt16LE(),
              let nlen = reader.readUInt16LE(),
              (len ^ 0xFFFF) == nlen,
              output.count + len <= maxOutputBytes,
              reader.readAlignedBytes(len, into: &output)
        else { return nil }

      case 1:
        guard decodeBlock(&reader, litTable: fixedLitTable, distTable: fixedDistTable, output: &output)
        else { return nil }

      case 2:
        guard let hlitRaw = reader.readBits(5),
              let hdistRaw = reader.readBits(5),
              let hclenRaw = reader.readBits(4)
        else { return nil }
        let hlit = hlitRaw + 257
        let hdist = hdistRaw + 1
        let hclen = hclenRaw + 4
        guard hlit <= 286, hdist <= 30, hclen <= 19 else { return nil }

        var clLengths = [Int](repeating: 0, count: 19)
        for i in 0..<hclen {
          guard let v = reader.readBits(3) else { return nil }
          clLengths[codeLengthOrder[i]] = v
        }
        guard let clTable = HuffmanTable(codeLengths: clLengths) else { return nil }

        let totalCodes = hlit + hdist
        var lengths = [Int](repeating: 0, count: totalCodes)
        var pos = 0
        while pos < totalCodes {
          guard let sym = clTable.decode(&reader) else { return nil }
          if sym < 16 {
            lengths[pos] = sym
            pos += 1
          } else if sym == 16 {
            guard pos > 0, let rep = reader.readBits(2) else { return nil }
            let count = rep + 3
            let prev = lengths[pos - 1]
            guard pos + count <= totalCodes else { return nil }
            for _ in 0..<count { lengths[pos] = prev; pos += 1 }
          } else if sym == 17 {
            guard let rep = reader.readBits(3) else { return nil }
            let count = rep + 3
            guard pos + count <= totalCodes else { return nil }
            pos += count
          } else if sym == 18 {
            guard let rep = reader.readBits(7) else { return nil }
            let count = rep + 11
            guard pos + count <= totalCodes else { return nil }
            pos += count
          } else {
            return nil
          }
        }

        let litLengths = Array(lengths[0..<hlit])
        let distLengths = Array(lengths[hlit..<totalCodes])
        guard let litTable = HuffmanTable(codeLengths: litLengths),
              let distTable = HuffmanTable(codeLengths: distLengths),
              decodeBlock(&reader, litTable: litTable, distTable: distTable, output: &output)
        else { return nil }

      default:
        return nil
      }

      if bfinal == 1 { break }
    }

    return output
  }

  private static func decodeBlock(
    _ reader: inout BitReader,
    litTable: HuffmanTable,
    distTable: HuffmanTable,
    output: inout [UInt8]
  ) -> Bool {
    while true {
      guard let sym = litTable.decode(&reader) else { return false }
      if sym < 256 {
        guard output.count < maxOutputBytes else { return false }
        output.append(UInt8(sym))
      } else if sym == 256 {
        return true
      } else {
        let lenIdx = sym - 257
        guard lenIdx >= 0, lenIdx < lengthBase.count,
              let extraLen = reader.readBits(lengthExtra[lenIdx])
        else { return false }
        let length = lengthBase[lenIdx] + extraLen
        guard output.count + length <= maxOutputBytes else { return false }

        guard let distSym = distTable.decode(&reader),
              distSym >= 0, distSym < distBase.count,
              let extraDist = reader.readBits(distExtra[distSym])
        else { return false }
        let distance = distBase[distSym] + extraDist
        guard distance > 0, distance <= output.count else { return false }

        if distance == 1 {
          let byte = output[output.count - 1]
          output.append(contentsOf: repeatElement(byte, count: length))
        } else if distance >= length {
          let start = output.count - distance
          output.append(contentsOf: output[start..<(start + length)])
        } else {
          // Overlapping copy: copy in doubling/distance-sized chunks.
          var remaining = length
          while remaining > 0 {
            let chunk = min(remaining, distance)
            let start = output.count - distance
            output.append(contentsOf: output[start..<(start + chunk)])
            remaining -= chunk
          }
        }
      }
    }
  }
}

/// Shared pure-Swift PNG encoder/decoder, RFC 1950/1951 compressor, CRC32/Adler32,
/// image header dimension parser, and bilinear RGBA resizer.
public enum CrossImageCodec {
  public struct DecodedPNG: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// Straight (non-premultiplied) 8-bit RGBA pixels in row-major order (`width * height * 4`).
    public let rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
      self.width = width
      self.height = height
      self.rgba = rgba
    }
  }

  private static let maxDecodeDimension = 16_384
  private static let maxDecodePixels = 67_108_864

  // MARK: - Checksums (CRC32 + deferred-modulo Adler32)

  private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
    var c = UInt32(n)
    for _ in 0..<8 {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
    }
    return c
  }

  public static func crc32(_ bytes: [UInt8]) -> UInt32 {
    var c: UInt32 = 0xFFFFFFFF
    for b in bytes {
      c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8)
    }
    return c ^ 0xFFFFFFFF
  }

  public static func crc32(_ chunks: [[UInt8]]) -> UInt32 {
    var c: UInt32 = 0xFFFFFFFF
    for chunk in chunks {
      for b in chunk {
        c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8)
      }
    }
    return c ^ 0xFFFFFFFF
  }

  /// RFC 1950 Adler-32 with deferred modulo every 5552 bytes (zlib `NMAX`).
  public static func adler32(_ bytes: [UInt8]) -> UInt32 {
    let mod: UInt32 = 65521
    var s1: UInt32 = 1
    var s2: UInt32 = 0
    let count = bytes.count
    var i = 0
    while i < count {
      let end = min(count, i + 5552)
      while i < end {
        s1 &+= UInt32(bytes[i])
        s2 &+= s1
        i += 1
      }
      s1 %= mod
      s2 %= mod
    }
    return (s2 << 16) | s1
  }

  // MARK: - RFC 1950 / 1951 Compression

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

  private struct BitWriter {
    var out: [UInt8] = []
    var bitBuf: UInt64 = 0
    var bitCount: Int = 0

    @inline(__always)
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

  private static let fixedDistCodes: [UInt32] = (0..<32).map { reverseBits(UInt32($0), length: 5) }

  /// Wraps `raw` in uncompressed RFC 1950 zlib stored blocks (`BTYPE=00`).
  public static func zlibStore(_ raw: [UInt8]) -> [UInt8] {
    zlibStore(raw, checksum: adler32(raw))
  }

  private static func zlibStore(_ raw: [UInt8], checksum: UInt32) -> [UInt8] {
    var out = [UInt8]()
    out.reserveCapacity(raw.count + (raw.count / 65535 + 1) * 5 + 6)
    out.append(0x78)
    out.append(0x01)
    var offset = 0
    repeat {
      let blockLen = min(65535, raw.count - offset)
      let isFinal: UInt8 = (offset + blockLen >= raw.count) ? 1 : 0
      out.append(isFinal)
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
    appendUInt32BE(&out, checksum)
    return out
  }

  /// Compresses `raw` using RFC 1951 fixed-Huffman LZ77, falling back to stored
  /// blocks only when incompressible, with a single Adler-32 pass.
  public static func zlibCompress(_ raw: [UInt8]) -> [UInt8] {
    let checksum = adler32(raw)
    let storedSize = raw.count + (max(1, (raw.count + 65534) / 65535)) * 5 + 6
    if raw.count < 12 {
      return zlibStore(raw, checksum: checksum)
    }

    var writer = BitWriter()
    writer.out.reserveCapacity(max(32, raw.count / 3))
    writer.out.append(0x78)
    writer.out.append(0x01)
    writer.writeBits(1, count: 1) // BFINAL = 1
    writer.writeBits(1, count: 2) // BTYPE = 01 (fixed Huffman)

    let count = raw.count
    let hashSize = 4096
    let hashMask = hashSize - 1
    var head = [Int](repeating: -1, count: hashSize)
    var prev = [Int](repeating: -1, count: 32768)

    @inline(__always)
    func hash3(_ i: Int) -> Int {
      let h = (UInt32(raw[i]) << 8) ^ (UInt32(raw[i + 1]) << 4) ^ UInt32(raw[i + 2])
      return Int((h &* 2_654_435_761) & UInt32(hashMask))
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
      // Bail out early if output is already larger than stored representation.
      if writer.out.count + 6 >= storedSize {
        return zlibStore(raw, checksum: checksum)
      }
      var bestLen = 0
      var bestDist = 0
      if pos + 2 < count {
        let h = hash3(pos)
        var candidate = head[h]
        var chain = 0
        let maxLen = min(258, count - pos)
        while candidate >= 0 && chain < 24 {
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
        let lit = fixedLitCodes[257 + lenIdx]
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
    appendUInt32BE(&writer.out, checksum)
    return writer.out.count < storedSize ? writer.out : zlibStore(raw, checksum: checksum)
  }

  // MARK: - PNG Encode / Decode

  public static func encodePNG(bgra: [UInt8], width: Int, height: Int) -> Data {
    guard width > 0, height > 0, bgra.count >= width * height * 4 else { return Data() }
    let total = width * height * 4
    var rgba = [UInt8](repeating: 0, count: total)
    var i = 0
    while i < total {
      rgba[i] = bgra[i + 2]
      rgba[i + 1] = bgra[i + 1]
      rgba[i + 2] = bgra[i]
      rgba[i + 3] = bgra[i + 3]
      i += 4
    }
    return encodePNG(rgba: rgba, width: width, height: height)
  }

  public static func encodePNG(rgba: [UInt8], width: Int, height: Int) -> Data {
    guard width > 0, height > 0, rgba.count >= width * height * 4 else { return Data() }
    let rowBytes = width * 4
    var raw = [UInt8]()
    raw.reserveCapacity(height * (1 + rowBytes))
    for y in 0..<height {
      raw.append(1) // PNG Sub filter for strong LZ77 compression
      let start = y * rowBytes
      for x in 0..<rowBytes {
        let cur = rgba[start + x]
        let left: UInt8 = x >= 4 ? rgba[start + x - 4] : 0
        raw.append(cur &- left)
      }
    }

    let zlibData = zlibCompress(raw)
    var out = Data()
    out.reserveCapacity(64 + zlibData.count)
    out.append(contentsOf: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    var ihdr = [UInt8]()
    ihdr.reserveCapacity(13)
    appendUInt32BE(&ihdr, UInt32(width))
    appendUInt32BE(&ihdr, UInt32(height))
    ihdr.append(contentsOf: [8, 6, 0, 0, 0]) // 8-bit RGBA
    appendPNGChunk(&out, type: [0x49, 0x48, 0x44, 0x52], payload: ihdr)
    appendPNGChunk(&out, type: [0x49, 0x44, 0x41, 0x54], payload: zlibData)
    appendPNGChunk(&out, type: [0x49, 0x45, 0x4E, 0x44], payload: [])
    return out
  }

  /// Decodes a PNG image (non-interlaced or Adam7 interlaced; color types 0, 2, 3, 4, 6;
  /// bit depths 1, 2, 4, 8, 16; PLTE and tRNS) into 8-bit straight RGBA pixels.
  public static func decodePNG(_ data: Data) -> DecodedPNG? {
    decodePNG(bytes: [UInt8](data))
  }

  public static func decodePNG(bytes: [UInt8]) -> DecodedPNG? {
    guard bytes.count >= 33,
          bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47,
          bytes[4] == 0x0D, bytes[5] == 0x0A, bytes[6] == 0x1A, bytes[7] == 0x0A
    else { return nil }

    var width = 0
    var height = 0
    var bitDepth = 0
    var colorType = 0
    var interlaceMethod = 0
    var sawIHDR = false
    var palette: [UInt8] = []
    var trns: [UInt8] = []
    var idat: [UInt8] = []

    var pos = 8
    while pos + 12 <= bytes.count {
      guard let length = Int(exactly: readUInt32BE(bytes, pos)) else { return nil }
      let typeOffset = pos + 4
      let dataStart = pos + 8
      guard length >= 0, length <= bytes.count - dataStart - 4 else { return nil }
      let dataEnd = dataStart + length

      let c0 = bytes[typeOffset]
      let c1 = bytes[typeOffset + 1]
      let c2 = bytes[typeOffset + 2]
      let c3 = bytes[typeOffset + 3]

      if c0 == 0x49 && c1 == 0x48 && c2 == 0x44 && c3 == 0x52 { // IHDR
        guard length == 13,
              let parsedW = Int(exactly: readUInt32BE(bytes, dataStart)),
              let parsedH = Int(exactly: readUInt32BE(bytes, dataStart + 4))
        else { return nil }
        width = parsedW
        height = parsedH
        bitDepth = Int(bytes[dataStart + 8])
        colorType = Int(bytes[dataStart + 9])
        let compression = bytes[dataStart + 10]
        let filter = bytes[dataStart + 11]
        interlaceMethod = Int(bytes[dataStart + 12])
        guard width > 0, height > 0,
              width <= maxDecodeDimension, height <= maxDecodeDimension,
              width * height <= maxDecodePixels,
              compression == 0, filter == 0,
              interlaceMethod == 0 || interlaceMethod == 1
        else { return nil }
        sawIHDR = true
      } else if c0 == 0x50 && c1 == 0x4C && c2 == 0x54 && c3 == 0x45 { // PLTE
        palette.append(contentsOf: bytes[dataStart..<dataEnd])
      } else if c0 == 0x74 && c1 == 0x52 && c2 == 0x4E && c3 == 0x53 { // tRNS
        trns.append(contentsOf: bytes[dataStart..<dataEnd])
      } else if c0 == 0x49 && c1 == 0x44 && c2 == 0x41 && c3 == 0x54 { // IDAT
        idat.append(contentsOf: bytes[dataStart..<dataEnd])
      } else if c0 == 0x49 && c1 == 0x45 && c2 == 0x4E && c3 == 0x44 { // IEND
        break
      }
      pos = dataEnd + 4
    }

    guard sawIHDR, !idat.isEmpty else { return nil }
    let channels: Int
    switch colorType {
    case 0:
      guard [1, 2, 4, 8, 16].contains(bitDepth) else { return nil }
      channels = 1
    case 2:
      guard [8, 16].contains(bitDepth) else { return nil }
      channels = 3
    case 3:
      guard [1, 2, 4, 8].contains(bitDepth), palette.count >= 3 else { return nil }
      channels = 1
    case 4:
      guard [8, 16].contains(bitDepth) else { return nil }
      channels = 2
    case 6:
      guard [8, 16].contains(bitDepth) else { return nil }
      channels = 4
    default:
      return nil
    }

    guard let raw = ZlibInflater.decompress(idat) else { return nil }
    let bpp = max(1, (channels * bitDepth + 7) / 8)
    var rgba = [UInt8](repeating: 0, count: width * height * 4)

    let trnsGray: UInt16? = (colorType == 0 && trns.count >= 2)
      ? ((UInt16(trns[0]) << 8) | UInt16(trns[1]))
      : nil
    let trnsRGB: (UInt16, UInt16, UInt16)? = (colorType == 2 && trns.count >= 6)
      ? (
        (UInt16(trns[0]) << 8) | UInt16(trns[1]),
        (UInt16(trns[2]) << 8) | UInt16(trns[3]),
        (UInt16(trns[4]) << 8) | UInt16(trns[5])
      )
      : nil

    func decodePass(
      rawOffset: inout Int,
      xStart: Int,
      yStart: Int,
      xStep: Int,
      yStep: Int
    ) -> Bool {
      let passW = (width - xStart + xStep - 1) / xStep
      let passH = (height - yStart + yStep - 1) / yStep
      guard passW > 0, passH > 0 else { return true }

      let rowBytes = (passW * channels * bitDepth + 7) / 8
      guard rawOffset + passH * (1 + rowBytes) <= raw.count else { return false }

      var prevRow = [UInt8](repeating: 0, count: rowBytes)
      var currRow = [UInt8](repeating: 0, count: rowBytes)

      for py in 0..<passH {
        let filterType = raw[rawOffset]
        rawOffset += 1
        guard unfilterRow(
          filterType: filterType,
          src: raw,
          srcOffset: rawOffset,
          prev: prevRow,
          out: &currRow,
          rowBytes: rowBytes,
          bpp: bpp
        ) else {
          return false
        }
        rawOffset += rowBytes

        let dstY = yStart + py * yStep
        if interlaceMethod == 0 && colorType == 6 && bitDepth == 8 {
          let dstRow = dstY * width * 4
          for i in 0..<rowBytes { rgba[dstRow + i] = currRow[i] }
        } else {
          for px in 0..<passW {
            let dstX = xStart + px * xStep
            let dstIdx = (dstY * width + dstX) * 4
            writeDecodedPixel(
              row: currRow,
              px: px,
              colorType: colorType,
              bitDepth: bitDepth,
              palette: palette,
              trns: trns,
              trnsGray: trnsGray,
              trnsRGB: trnsRGB,
              out: &rgba,
              dstIdx: dstIdx
            )
          }
        }
        swap(&prevRow, &currRow)
      }
      return true
    }

    var rawOffset = 0
    if interlaceMethod == 0 {
      guard decodePass(rawOffset: &rawOffset, xStart: 0, yStart: 0, xStep: 1, yStep: 1) else {
        return nil
      }
    } else {
      let passes: [(Int, Int, Int, Int)] = [
        (0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4),
        (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2),
      ]
      for pass in passes {
        guard decodePass(
          rawOffset: &rawOffset,
          xStart: pass.0, yStart: pass.1, xStep: pass.2, yStep: pass.3
        ) else {
          return nil
        }
      }
    }

    return DecodedPNG(width: width, height: height, rgba: rgba)
  }

  // MARK: - Header Dimension Parsing (PNG, GIF, BMP, WebP, JPEG)

  public static func parseDimensions(_ data: Data) -> (width: Int, height: Int)? {
    let bytes = [UInt8](data)
    let count = bytes.count
    guard count >= 10 else { return nil }

    // PNG
    if count >= 24,
       bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47,
       bytes[4] == 0x0D, bytes[5] == 0x0A, bytes[6] == 0x1A, bytes[7] == 0x0A,
       bytes[12] == 0x49, bytes[13] == 0x48, bytes[14] == 0x44, bytes[15] == 0x52
    {
      guard let w = Int(exactly: readUInt32BE(bytes, 16)),
            let h = Int(exactly: readUInt32BE(bytes, 20))
      else { return nil }
      return (w > 0 && h > 0) ? (w, h) : nil
    }

    // GIF
    if count >= 10,
       bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38,
       (bytes[4] == 0x37 || bytes[4] == 0x39), bytes[5] == 0x61
    {
      let w = Int(readUInt16LE(bytes, 6))
      let h = Int(readUInt16LE(bytes, 8))
      return (w > 0 && h > 0) ? (w, h) : nil
    }

    // BMP
    if count >= 26, bytes[0] == 0x42, bytes[1] == 0x4D {
      guard let headerSize = Int(exactly: readUInt32LE(bytes, 14)) else { return nil }
      if headerSize == 12 && count >= 22 {
        let w = Int(readUInt16LE(bytes, 18))
        let h = Int(readUInt16LE(bytes, 20))
        return (w > 0 && h > 0) ? (w, h) : nil
      } else if headerSize >= 40 && count >= 26 {
        let rawW = Int32(bitPattern: readUInt32LE(bytes, 18))
        let rawH = Int32(bitPattern: readUInt32LE(bytes, 22))
        guard rawW > 0, let h = Int(exactly: rawH.magnitude), h > 0 else { return nil }
        return (Int(rawW), h)
      }
    }

    // WebP
    if count >= 30,
       bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
       bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50
    {
      if bytes[12] == 0x56, bytes[13] == 0x50, bytes[14] == 0x38, bytes[15] == 0x58 {
        let w = 1 + (Int(bytes[24]) | (Int(bytes[25]) << 8) | (Int(bytes[26]) << 16))
        let h = 1 + (Int(bytes[27]) | (Int(bytes[28]) << 8) | (Int(bytes[29]) << 16))
        return (w > 0 && h > 0) ? (w, h) : nil
      }
      if bytes[12] == 0x56, bytes[13] == 0x50, bytes[14] == 0x38, bytes[15] == 0x4C,
         count >= 25, bytes[20] == 0x2F
      {
        let bits = UInt32(bytes[21]) | (UInt32(bytes[22]) << 8)
          | (UInt32(bytes[23]) << 16) | (UInt32(bytes[24]) << 24)
        let w = Int(bits & 0x3FFF) + 1
        let h = Int((bits >> 14) & 0x3FFF) + 1
        return (w > 0 && h > 0) ? (w, h) : nil
      }
      if bytes[12] == 0x56, bytes[13] == 0x50, bytes[14] == 0x38, bytes[15] == 0x20,
         count >= 30, bytes[23] == 0x9D, bytes[24] == 0x01, bytes[25] == 0x2A
      {
        let w = Int(readUInt16LE(bytes, 26) & 0x3FFF)
        let h = Int(readUInt16LE(bytes, 28) & 0x3FFF)
        return (w > 0 && h > 0) ? (w, h) : nil
      }
    }

    // JPEG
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

  // MARK: - Bilinear RGBA Resize

  public static func resizeRGBA(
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
      let y0 = max(0, min(sh - 1, Int(fy.rounded(.down))))
      let y1 = max(0, min(sh - 1, y0 + 1))
      let wy = max(0.0, min(1.0, fy - Double(y0)))

      for x in 0..<dw {
        let fx = (Double(x) + 0.5) * scaleX - 0.5
        let x0 = max(0, min(sw - 1, Int(fx.rounded(.down))))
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

  public static func resizePNG(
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

  // MARK: - Internal helpers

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

  private static func appendPNGChunk(_ out: inout Data, type: [UInt8], payload: [UInt8]) {
    var header = [UInt8]()
    header.reserveCapacity(4)
    appendUInt32BE(&header, UInt32(payload.count))
    out.append(contentsOf: header)
    out.append(contentsOf: type)
    out.append(contentsOf: payload)
    var crcBytes = [UInt8]()
    crcBytes.reserveCapacity(4)
    appendUInt32BE(&crcBytes, crc32([type, payload]))
    out.append(contentsOf: crcBytes)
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

  private static func unfilterRow(
    filterType: UInt8,
    src: [UInt8],
    srcOffset: Int,
    prev: [UInt8],
    out: inout [UInt8],
    rowBytes: Int,
    bpp: Int
  ) -> Bool {
    switch filterType {
    case 0:
      for x in 0..<rowBytes { out[x] = src[srcOffset + x] }
    case 1:
      for x in 0..<rowBytes {
        let a: UInt8 = x >= bpp ? out[x - bpp] : 0
        out[x] = src[srcOffset + x] &+ a
      }
    case 2:
      for x in 0..<rowBytes {
        out[x] = src[srcOffset + x] &+ prev[x]
      }
    case 3:
      for x in 0..<rowBytes {
        let a: UInt8 = x >= bpp ? out[x - bpp] : 0
        let b = prev[x]
        out[x] = src[srcOffset + x] &+ UInt8((Int(a) + Int(b)) >> 1)
      }
    case 4:
      for x in 0..<rowBytes {
        let a: UInt8 = x >= bpp ? out[x - bpp] : 0
        let b = prev[x]
        let c: UInt8 = x >= bpp ? prev[x - bpp] : 0
        out[x] = src[srcOffset + x] &+ paethPredictor(a, b, c)
      }
    default:
      return false
    }
    return true
  }

  private static func extractSubByteSample(row: [UInt8], px: Int, bitDepth: Int) -> Int {
    let samplesPerByte = 8 / bitDepth
    let byteIdx = px / samplesPerByte
    let bitShift = (samplesPerByte - 1 - (px % samplesPerByte)) * bitDepth
    let mask = (1 << bitDepth) - 1
    return (Int(row[byteIdx]) >> bitShift) & mask
  }

  private static func writeDecodedPixel(
    row: [UInt8],
    px: Int,
    colorType: Int,
    bitDepth: Int,
    palette: [UInt8],
    trns: [UInt8],
    trnsGray: UInt16?,
    trnsRGB: (UInt16, UInt16, UInt16)?,
    out: inout [UInt8],
    dstIdx: Int
  ) {
    switch colorType {
    case 0:
      let rawVal: UInt16
      let g8: UInt8
      if bitDepth == 16 {
        let off = px * 2
        rawVal = (UInt16(row[off]) << 8) | UInt16(row[off + 1])
        g8 = row[off]
      } else if bitDepth == 8 {
        rawVal = UInt16(row[px])
        g8 = row[px]
      } else {
        let sample = extractSubByteSample(row: row, px: px, bitDepth: bitDepth)
        rawVal = UInt16(sample)
        let maxSample = (1 << bitDepth) - 1
        g8 = UInt8((sample * 255 + maxSample / 2) / maxSample)
      }
      out[dstIdx] = g8
      out[dstIdx + 1] = g8
      out[dstIdx + 2] = g8
      out[dstIdx + 3] = (trnsGray != nil && rawVal == trnsGray!) ? 0 : 255

    case 2:
      if bitDepth == 16 {
        let off = px * 6
        let r16 = (UInt16(row[off]) << 8) | UInt16(row[off + 1])
        let g16 = (UInt16(row[off + 2]) << 8) | UInt16(row[off + 3])
        let b16 = (UInt16(row[off + 4]) << 8) | UInt16(row[off + 5])
        out[dstIdx] = row[off]
        out[dstIdx + 1] = row[off + 2]
        out[dstIdx + 2] = row[off + 4]
        if let key = trnsRGB, key.0 == r16 && key.1 == g16 && key.2 == b16 {
          out[dstIdx + 3] = 0
        } else {
          out[dstIdx + 3] = 255
        }
      } else {
        let off = px * 3
        let r = row[off]
        let g = row[off + 1]
        let b = row[off + 2]
        out[dstIdx] = r
        out[dstIdx + 1] = g
        out[dstIdx + 2] = b
        if let key = trnsRGB, key.0 == UInt16(r) && key.1 == UInt16(g) && key.2 == UInt16(b) {
          out[dstIdx + 3] = 0
        } else {
          out[dstIdx + 3] = 255
        }
      }

    case 3:
      let idx = bitDepth == 8
        ? Int(row[px])
        : extractSubByteSample(row: row, px: px, bitDepth: bitDepth)
      let pOff = idx * 3
      if pOff + 2 < palette.count {
        out[dstIdx] = palette[pOff]
        out[dstIdx + 1] = palette[pOff + 1]
        out[dstIdx + 2] = palette[pOff + 2]
        out[dstIdx + 3] = idx < trns.count ? trns[idx] : 255
      } else {
        out[dstIdx] = 0
        out[dstIdx + 1] = 0
        out[dstIdx + 2] = 0
        out[dstIdx + 3] = 0
      }

    case 4:
      if bitDepth == 16 {
        let off = px * 4
        let g = row[off]
        out[dstIdx] = g
        out[dstIdx + 1] = g
        out[dstIdx + 2] = g
        out[dstIdx + 3] = row[off + 2]
      } else {
        let off = px * 2
        let g = row[off]
        out[dstIdx] = g
        out[dstIdx + 1] = g
        out[dstIdx + 2] = g
        out[dstIdx + 3] = row[off + 1]
      }

    case 6:
      if bitDepth == 16 {
        let off = px * 8
        out[dstIdx] = row[off]
        out[dstIdx + 1] = row[off + 2]
        out[dstIdx + 2] = row[off + 4]
        out[dstIdx + 3] = row[off + 6]
      } else {
        let off = px * 4
        out[dstIdx] = row[off]
        out[dstIdx + 1] = row[off + 1]
        out[dstIdx + 2] = row[off + 2]
        out[dstIdx + 3] = row[off + 3]
      }

    default:
      break
    }
  }
}
