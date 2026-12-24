import Foundation

public enum CryptoKitError: Error, Sendable {
  case incorrectKeySize
  case incorrectParameterSize
  case authenticationFailure
  case underlyingCoreCryptoError(error: Int32)
}

public protocol ContiguousBytes {
  func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R
}

extension Data: ContiguousBytes {}
extension Array: ContiguousBytes where Element == UInt8 {}
extension ArraySlice: ContiguousBytes where Element == UInt8 {}
extension ContiguousArray: ContiguousBytes where Element == UInt8 {}

public protocol Digest: ContiguousBytes, Sequence, Equatable, Hashable, Sendable
where Element == UInt8 {
  static var byteCount: Int { get }
}

public struct DigestBytes: Digest {
  public static var byteCount: Int { 0 }
  private let bytes: [UInt8]
  public init(_ bytes: [UInt8]) { self.bytes = bytes }
  public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try bytes.withUnsafeBytes(body)
  }
}

public struct SHA256Digest: Digest {
  public static let byteCount = 32
  private let bytes: [UInt8]
  public init(_ bytes: [UInt8]) { self.bytes = bytes }
  public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try bytes.withUnsafeBytes(body)
  }
}

public struct SHA384Digest: Digest {
  public static let byteCount = 48
  private let bytes: [UInt8]
  public init(_ bytes: [UInt8]) { self.bytes = bytes }
  public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try bytes.withUnsafeBytes(body)
  }
}

public struct SHA512Digest: Digest {
  public static let byteCount = 64
  private let bytes: [UInt8]
  public init(_ bytes: [UInt8]) { self.bytes = bytes }
  public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try bytes.withUnsafeBytes(body)
  }
}

public protocol HashFunction {
  associatedtype Digest: CryptoKit.Digest
  static var blockByteCount: Int { get }
  init()
  mutating func update<D: DataProtocol>(data: D)
  mutating func update(bufferPointer: UnsafeRawBufferPointer)
  func finalize() -> Digest
}

extension HashFunction {
  public static func hash<D: DataProtocol>(data: D) -> Digest {
    var hasher = Self()
    hasher.update(data: data)
    return hasher.finalize()
  }
}

public struct SHA256: HashFunction, Sendable {
  public typealias Digest = SHA256Digest
  public static let blockByteCount = 64
  private var buffer: [UInt8] = []

  public init() {}

  public mutating func update<D: DataProtocol>(data: D) {
    buffer.append(contentsOf: data)
  }

  public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
    buffer.append(contentsOf: bufferPointer)
  }

  public func finalize() -> SHA256Digest {
    SHA256Digest(Self.pureSHA256(buffer))
  }

  static func pureSHA256(_ message: [UInt8]) -> [UInt8] {
    let k: [UInt32] = [
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]
    var h: [UInt32] = [
      0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ]
    var msg = message
    let bitLen = UInt64(msg.count) * 8
    msg.append(0x80)
    while (msg.count % 64) != 56 { msg.append(0) }
    for shift in stride(from: 56, through: 0, by: -8) {
      msg.append(UInt8((bitLen >> shift) & 0xff))
    }
    func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
    var w = [UInt32](repeating: 0, count: 64)
    for chunk in stride(from: 0, to: msg.count, by: 64) {
      for i in 0..<16 {
        let j = chunk + i * 4
        w[i] = (UInt32(msg[j]) << 24) | (UInt32(msg[j + 1]) << 16) | (UInt32(msg[j + 2]) << 8) | UInt32(msg[j + 3])
      }
      for i in 16..<64 {
        let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
        let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
        w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
      }
      var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
      for i in 0..<64 {
        let S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
        let ch = (e & f) ^ ((~e) & g)
        let temp1 = hh &+ S1 &+ ch &+ k[i] &+ w[i]
        let S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
        let maj = (a & b) ^ (a & c) ^ (b & c)
        let temp2 = S0 &+ maj
        hh = g; g = f; f = e; e = d &+ temp1
        d = c; c = b; b = a; a = temp1 &+ temp2
      }
      h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
      h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
    }
    var out: [UInt8] = []
    out.reserveCapacity(32)
    for word in h {
      out.append(UInt8((word >> 24) & 0xff))
      out.append(UInt8((word >> 16) & 0xff))
      out.append(UInt8((word >> 8) & 0xff))
      out.append(UInt8(word & 0xff))
    }
    return out
  }
}

public struct SHA384: HashFunction, Sendable {
  public typealias Digest = SHA384Digest
  public static let blockByteCount = 128
  private var buffer: [UInt8] = []
  public init() {}
  public mutating func update<D: DataProtocol>(data: D) { buffer.append(contentsOf: data) }
  public mutating func update(bufferPointer: UnsafeRawBufferPointer) { buffer.append(contentsOf: bufferPointer) }
  public func finalize() -> SHA384Digest {
    SHA384Digest(SHA512.pureSHA512(buffer, is384: true))
  }
}

public struct SHA512: HashFunction, Sendable {
  public typealias Digest = SHA512Digest
  public static let blockByteCount = 128
  private var buffer: [UInt8] = []
  public init() {}
  public mutating func update<D: DataProtocol>(data: D) { buffer.append(contentsOf: data) }
  public mutating func update(bufferPointer: UnsafeRawBufferPointer) { buffer.append(contentsOf: bufferPointer) }
  public func finalize() -> SHA512Digest {
    SHA512Digest(Self.pureSHA512(buffer, is384: false))
  }

  static func pureSHA512(_ message: [UInt8], is384: Bool) -> [UInt8] {
    let k: [UInt64] = [
      0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc,
      0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118,
      0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2,
      0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694,
      0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65,
      0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5,
      0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4,
      0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70,
      0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df,
      0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b,
      0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30,
      0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8,
      0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8,
      0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3,
      0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec,
      0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b,
      0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178,
      0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b,
      0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c,
      0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817,
    ]
    var h: [UInt64] = is384
      ? [
        0xcbbb9d5dc1059ed8, 0x629a292a367cd507, 0x9159015a3070dd17, 0x152fecd8f70e5939,
        0x67332667ffc00b31, 0x8eb44a8768581511, 0xdb0c2e0d64f98fa7, 0x47b5481dbefa4fa4,
      ]
      : [
        0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
        0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179,
      ]
    var msg = message
    let bitLenLo = UInt64(msg.count) &* 8
    let bitLenHi = UInt64(msg.count) >> 61
    msg.append(0x80)
    while (msg.count % 128) != 112 { msg.append(0) }
    for shift in stride(from: 56, through: 0, by: -8) {
      msg.append(UInt8((bitLenHi >> shift) & 0xff))
    }
    for shift in stride(from: 56, through: 0, by: -8) {
      msg.append(UInt8((bitLenLo >> shift) & 0xff))
    }
    func rotr(_ x: UInt64, _ n: UInt64) -> UInt64 { (x >> n) | (x << (64 - n)) }
    var w = [UInt64](repeating: 0, count: 80)
    for chunk in stride(from: 0, to: msg.count, by: 128) {
      for i in 0..<16 {
        let j = chunk + i * 8
        var word: UInt64 = 0
        for b in 0..<8 { word = (word << 8) | UInt64(msg[j + b]) }
        w[i] = word
      }
      for i in 16..<80 {
        let s0 = rotr(w[i - 15], 1) ^ rotr(w[i - 15], 8) ^ (w[i - 15] >> 7)
        let s1 = rotr(w[i - 2], 19) ^ rotr(w[i - 2], 61) ^ (w[i - 2] >> 6)
        w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
      }
      var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
      for i in 0..<80 {
        let S1 = rotr(e, 14) ^ rotr(e, 18) ^ rotr(e, 41)
        let ch = (e & f) ^ ((~e) & g)
        let temp1 = hh &+ S1 &+ ch &+ k[i] &+ w[i]
        let S0 = rotr(a, 28) ^ rotr(a, 34) ^ rotr(a, 39)
        let maj = (a & b) ^ (a & c) ^ (b & c)
        let temp2 = S0 &+ maj
        hh = g; g = f; f = e; e = d &+ temp1
        d = c; c = b; b = a; a = temp1 &+ temp2
      }
      h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
      h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
    }
    let wordCount = is384 ? 6 : 8
    var out: [UInt8] = []
    out.reserveCapacity(wordCount * 8)
    for idx in 0..<wordCount {
      let word = h[idx]
      for shift in stride(from: 56, through: 0, by: -8) {
        out.append(UInt8((word >> shift) & 0xff))
      }
    }
    return out
  }
}

public enum Insecure {
  public struct SHA1Digest: Digest {
    public static let byteCount = 20
    private let bytes: [UInt8]
    public init(_ bytes: [UInt8]) { self.bytes = bytes }
    public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
    public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
      try bytes.withUnsafeBytes(body)
    }
  }
  public struct MD5Digest: Digest {
    public static let byteCount = 16
    private let bytes: [UInt8]
    public init(_ bytes: [UInt8]) { self.bytes = bytes }
    public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
    public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
      try bytes.withUnsafeBytes(body)
    }
  }
  public struct SHA1: HashFunction, Sendable {
    public typealias Digest = SHA1Digest
    public static let blockByteCount = 64
    private var buffer: [UInt8] = []
    public init() {}
    public mutating func update<D: DataProtocol>(data: D) { buffer.append(contentsOf: data) }
    public mutating func update(bufferPointer: UnsafeRawBufferPointer) { buffer.append(contentsOf: bufferPointer) }
    public func finalize() -> SHA1Digest {
      SHA1Digest(Self.pureSHA1(buffer))
    }

    static func pureSHA1(_ message: [UInt8]) -> [UInt8] {
      var h0: UInt32 = 0x67452301
      var h1: UInt32 = 0xefcdab89
      var h2: UInt32 = 0x98badcfe
      var h3: UInt32 = 0x10325476
      var h4: UInt32 = 0xc3d2e1f0
      var msg = message
      let bitLen = UInt64(msg.count) * 8
      msg.append(0x80)
      while (msg.count % 64) != 56 { msg.append(0) }
      for shift in stride(from: 56, through: 0, by: -8) {
        msg.append(UInt8((bitLen >> shift) & 0xff))
      }
      func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }
      var w = [UInt32](repeating: 0, count: 80)
      for chunk in stride(from: 0, to: msg.count, by: 64) {
        for i in 0..<16 {
          let j = chunk + i * 4
          w[i] = (UInt32(msg[j]) << 24) | (UInt32(msg[j + 1]) << 16) | (UInt32(msg[j + 2]) << 8) | UInt32(msg[j + 3])
        }
        for i in 16..<80 {
          w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
        }
        var a = h0, b = h1, c = h2, d = h3, e = h4
        for i in 0..<80 {
          let f: UInt32
          let k: UInt32
          if i < 20 {
            f = (b & c) | ((~b) & d); k = 0x5a827999
          } else if i < 40 {
            f = b ^ c ^ d; k = 0x6ed9eba1
          } else if i < 60 {
            f = (b & c) | (b & d) | (c & d); k = 0x8f1bbcdc
          } else {
            f = b ^ c ^ d; k = 0xca62c1d6
          }
          let temp = rotl(a, 5) &+ f &+ e &+ k &+ w[i]
          e = d; d = c; c = rotl(b, 30); b = a; a = temp
        }
        h0 &+= a; h1 &+= b; h2 &+= c; h3 &+= d; h4 &+= e
      }
      var out: [UInt8] = []
      out.reserveCapacity(20)
      for word in [h0, h1, h2, h3, h4] {
        out.append(UInt8((word >> 24) & 0xff))
        out.append(UInt8((word >> 16) & 0xff))
        out.append(UInt8((word >> 8) & 0xff))
        out.append(UInt8(word & 0xff))
      }
      return out
    }
  }
  public struct MD5: HashFunction, Sendable {
    public typealias Digest = MD5Digest
    public static let blockByteCount = 64
    private var buffer: [UInt8] = []
    public init() {}
    public mutating func update<D: DataProtocol>(data: D) { buffer.append(contentsOf: data) }
    public mutating func update(bufferPointer: UnsafeRawBufferPointer) { buffer.append(contentsOf: bufferPointer) }
    public func finalize() -> MD5Digest {
      MD5Digest(Self.pureMD5(buffer))
    }

    static func pureMD5(_ message: [UInt8]) -> [UInt8] {
      let s: [UInt32] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
      ]
      let k: [UInt32] = [
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
        0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
        0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
        0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
        0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
      ]
      var a0: UInt32 = 0x67452301
      var b0: UInt32 = 0xefcdab89
      var c0: UInt32 = 0x98badcfe
      var d0: UInt32 = 0x10325476
      var msg = message
      let bitLen = UInt64(msg.count) * 8
      msg.append(0x80)
      while (msg.count % 64) != 56 { msg.append(0) }
      for shift in stride(from: 0, through: 56, by: 8) {
        msg.append(UInt8((bitLen >> shift) & 0xff))
      }
      func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }
      var m = [UInt32](repeating: 0, count: 16)
      for chunk in stride(from: 0, to: msg.count, by: 64) {
        for i in 0..<16 {
          let j = chunk + i * 4
          m[i] = UInt32(msg[j]) | (UInt32(msg[j + 1]) << 8) | (UInt32(msg[j + 2]) << 16) | (UInt32(msg[j + 3]) << 24)
        }
        var a = a0, b = b0, c = c0, d = d0
        for i in 0..<64 {
          let f: UInt32
          let g: Int
          if i < 16 {
            f = (b & c) | ((~b) & d); g = i
          } else if i < 32 {
            f = (d & b) | ((~d) & c); g = (5 * i + 1) % 16
          } else if i < 48 {
            f = b ^ c ^ d; g = (3 * i + 5) % 16
          } else {
            f = c ^ (b | (~d)); g = (7 * i) % 16
          }
          let temp = d
          d = c; c = b
          b = b &+ rotl(a &+ f &+ k[i] &+ m[g], s[i])
          a = temp
        }
        a0 &+= a; b0 &+= b; c0 &+= c; d0 &+= d
      }
      var out: [UInt8] = []
      out.reserveCapacity(16)
      for word in [a0, b0, c0, d0] {
        out.append(UInt8(word & 0xff))
        out.append(UInt8((word >> 8) & 0xff))
        out.append(UInt8((word >> 16) & 0xff))
        out.append(UInt8((word >> 24) & 0xff))
      }
      return out
    }
  }
}

public struct SymmetricKeySize: Sendable {
  public let bitCount: Int
  public init(bitsCount: Int) { self.bitCount = bitsCount }
  public static let bits128 = SymmetricKeySize(bitsCount: 128)
  public static let bits192 = SymmetricKeySize(bitsCount: 192)
  public static let bits256 = SymmetricKeySize(bitsCount: 256)
}

public struct SymmetricKey: ContiguousBytes, Equatable, Sendable {
  fileprivate let bytes: [UInt8]

  public init<D: ContiguousBytes>(data: D) {
    self.bytes = data.withUnsafeBytes { Array($0) }
  }

  public init(size: SymmetricKeySize) {
    let count = max(1, size.bitCount / 8)
    var rng = SystemRandomNumberGenerator()
    var random = [UInt8](repeating: 0, count: count)
    for i in 0..<count { random[i] = UInt8.random(in: 0...255, using: &rng) }
    self.bytes = random
  }

  public var bitCount: Int { bytes.count * 8 }

  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try bytes.withUnsafeBytes(body)
  }
}

public struct HashedAuthenticationCode<H: HashFunction>: ContiguousBytes, Sequence, Equatable, Hashable, Sendable {
  private let bytes: [UInt8]
  public init(_ bytes: [UInt8]) { self.bytes = bytes }
  public var byteCount: Int { bytes.count }
  public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try bytes.withUnsafeBytes(body)
  }
}

public struct HMAC<H: HashFunction & Sendable>: Sendable {
  private let ipad: [UInt8]
  private let opad: [UInt8]
  private var inner: H

  public init(key: SymmetricKey) {
    let blockSize = H.blockByteCount
    var keyBytes = key.bytes
    if keyBytes.count > blockSize {
      var h = H()
      h.update(data: keyBytes)
      keyBytes = Array(h.finalize())
    }
    if keyBytes.count < blockSize {
      keyBytes.append(contentsOf: repeatElement(0, count: blockSize - keyBytes.count))
    }
    self.ipad = keyBytes.map { $0 ^ 0x36 }
    self.opad = keyBytes.map { $0 ^ 0x5c }
    var innerHasher = H()
    innerHasher.update(data: self.ipad)
    self.inner = innerHasher
  }

  public mutating func update<D: DataProtocol>(data: D) {
    inner.update(data: data)
  }

  public func finalize() -> HashedAuthenticationCode<H> {
    let innerDigest = Array(inner.finalize())
    var outer = H()
    outer.update(data: opad)
    outer.update(data: innerDigest)
    return HashedAuthenticationCode(Array(outer.finalize()))
  }

  public static func authenticationCode<D: DataProtocol>(
    for data: D,
    using key: SymmetricKey
  ) -> HashedAuthenticationCode<H> {
    var hmac = HMAC<H>(key: key)
    hmac.update(data: data)
    return hmac.finalize()
  }

  public static func isValidAuthenticationCode<D: DataProtocol>(
    _ authenticationCode: HashedAuthenticationCode<H>,
    authenticating bufferPointer: D,
    using key: SymmetricKey
  ) -> Bool {
    Self.authenticationCode(for: bufferPointer, using: key) == authenticationCode
  }
}

public enum AES {
  public enum GCM {
    public struct Nonce: ContiguousBytes, Sequence, Sendable {
      fileprivate let bytes: [UInt8]

      public init() {
        var rng = SystemRandomNumberGenerator()
        var random = [UInt8](repeating: 0, count: 12)
        for i in 0..<12 { random[i] = UInt8.random(in: 0...255, using: &rng) }
        self.bytes = random
      }

      public init<D: DataProtocol>(data: D) throws {
        let b = Array(data)
        guard b.count >= 12 else { throw CryptoKitError.incorrectParameterSize }
        self.bytes = b
      }

      public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
      public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try bytes.withUnsafeBytes(body)
      }
    }

    public struct SealedBox: Sendable {
      public let nonce: Nonce
      public let ciphertext: Data
      public let tag: Data

      public var combined: Data? {
        var d = Data(nonce.bytes)
        d.append(ciphertext)
        d.append(tag)
        return d
      }

      public init<C: DataProtocol, T: DataProtocol>(nonce: Nonce, ciphertext: C, tag: T) throws {
        let tagData = Data(tag)
        guard tagData.count >= 12 && tagData.count <= 16 else {
          throw CryptoKitError.incorrectParameterSize
        }
        self.nonce = nonce
        self.ciphertext = Data(ciphertext)
        self.tag = tagData
      }

      public init<D: DataProtocol>(combined: D) throws {
        let raw = Data(combined)
        guard raw.count >= 28 else { throw CryptoKitError.incorrectParameterSize }
        self.nonce = try Nonce(data: raw.prefix(12))
        self.ciphertext = raw.dropFirst(12).dropLast(16)
        self.tag = raw.suffix(16)
      }
    }

    public static func open(_ sealedBox: SealedBox, using key: SymmetricKey) throws -> Data {
      try open(sealedBox, using: key, authenticating: Data())
    }

    public static func open<AD: DataProtocol>(
      _ sealedBox: SealedBox,
      using key: SymmetricKey,
      authenticating authenticatedData: AD
    ) throws -> Data {
      guard let roundKeys = _AESCore.expandKey(key.bytes) else {
        throw CryptoKitError.incorrectKeySize
      }
      let ct = Array(sealedBox.ciphertext)
      let aad = Array(authenticatedData)
      let tag = Array(sealedBox.tag)
      let (pt, expectedTag) = _AESGCM.process(
        roundKeys: roundKeys,
        nonce: sealedBox.nonce.bytes,
        input: ct,
        aad: aad,
        encrypt: false
      )
      guard tag.count >= 12, tag.count <= 16 else {
        throw CryptoKitError.authenticationFailure
      }
      var diff: UInt8 = 0
      for i in 0..<tag.count {
        diff |= tag[i] ^ expectedTag[i]
      }
      guard diff == 0 else {
        throw CryptoKitError.authenticationFailure
      }
      return Data(pt)
    }

    public static func seal<Plaintext: DataProtocol>(
      _ message: Plaintext,
      using key: SymmetricKey,
      nonce: Nonce? = nil
    ) throws -> SealedBox {
      try seal(message, using: key, nonce: nonce, authenticating: Data())
    }

    public static func seal<Plaintext: DataProtocol, AD: DataProtocol>(
      _ message: Plaintext,
      using key: SymmetricKey,
      nonce: Nonce? = nil,
      authenticating authenticatedData: AD
    ) throws -> SealedBox {
      guard let roundKeys = _AESCore.expandKey(key.bytes) else {
        throw CryptoKitError.incorrectKeySize
      }
      let useNonce = nonce ?? Nonce()
      let pt = Array(message)
      let aad = Array(authenticatedData)
      let (ct, tag) = _AESGCM.process(
        roundKeys: roundKeys,
        nonce: useNonce.bytes,
        input: pt,
        aad: aad,
        encrypt: true
      )
      return try SealedBox(nonce: useNonce, ciphertext: Data(ct), tag: Data(tag))
    }
  }
}

private enum _AESCore {
  static let sbox: [UInt8] = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ]

  static let rcon: [UInt8] = [0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36]

  static func xtime(_ x: UInt8) -> UInt8 {
    (x << 1) ^ ((x & 0x80) != 0 ? 0x1b : 0x00)
  }

  static func expandKey(_ key: [UInt8]) -> [UInt8]? {
    let nk: Int
    let nr: Int
    switch key.count {
    case 16: nk = 4; nr = 10
    case 24: nk = 6; nr = 12
    case 32: nk = 8; nr = 14
    default: return nil
    }
    let totalWords = 4 * (nr + 1)
    var w = [UInt8](repeating: 0, count: totalWords * 4)
    for i in 0..<key.count { w[i] = key[i] }
    var temp = [UInt8](repeating: 0, count: 4)
    for i in nk..<totalWords {
      let prev = (i - 1) * 4
      temp[0] = w[prev]; temp[1] = w[prev + 1]; temp[2] = w[prev + 2]; temp[3] = w[prev + 3]
      if i % nk == 0 {
        let t = temp[0]
        temp[0] = sbox[Int(temp[1])] ^ rcon[i / nk]
        temp[1] = sbox[Int(temp[2])]
        temp[2] = sbox[Int(temp[3])]
        temp[3] = sbox[Int(t)]
      } else if nk > 6 && i % nk == 4 {
        temp[0] = sbox[Int(temp[0])]
        temp[1] = sbox[Int(temp[1])]
        temp[2] = sbox[Int(temp[2])]
        temp[3] = sbox[Int(temp[3])]
      }
      let base = (i - nk) * 4
      let dst = i * 4
      w[dst] = w[base] ^ temp[0]
      w[dst + 1] = w[base + 1] ^ temp[1]
      w[dst + 2] = w[base + 2] ^ temp[2]
      w[dst + 3] = w[base + 3] ^ temp[3]
    }
    return w
  }

  static func encryptBlock(_ input: [UInt8], roundKeys: [UInt8]) -> [UInt8] {
    let nr = (roundKeys.count / 16) - 1
    var s = [UInt8](repeating: 0, count: 16)
    for i in 0..<16 { s[i] = input[i] ^ roundKeys[i] }
    for round in 1...nr {
      for i in 0..<16 { s[i] = sbox[Int(s[i])] }
      // ShiftRows (column-major layout)
      let t1 = s[1]; s[1] = s[5]; s[5] = s[9]; s[9] = s[13]; s[13] = t1
      let t2 = s[2]; let t6 = s[6]; s[2] = s[10]; s[6] = s[14]; s[10] = t2; s[14] = t6
      let t15 = s[15]; s[15] = s[11]; s[11] = s[7]; s[7] = s[3]; s[3] = t15
      if round < nr {
        for c in 0..<4 {
          let i = c * 4
          let a0 = s[i], a1 = s[i + 1], a2 = s[i + 2], a3 = s[i + 3]
          let t = a0 ^ a1 ^ a2 ^ a3
          s[i] ^= t ^ xtime(a0 ^ a1)
          s[i + 1] ^= t ^ xtime(a1 ^ a2)
          s[i + 2] ^= t ^ xtime(a2 ^ a3)
          s[i + 3] ^= t ^ xtime(a3 ^ a0)
        }
      }
      let rk = round * 16
      for i in 0..<16 { s[i] ^= roundKeys[rk + i] }
    }
    return s
  }
}

private enum _AESGCM {
  private static func gfMul(_ x: [UInt8], _ y: [UInt8]) -> [UInt8] {
    var zHi: UInt64 = 0
    var zLo: UInt64 = 0
    var vHi = loadBE64(y, 0)
    var vLo = loadBE64(y, 8)
    for byteIdx in 0..<16 {
      let b = x[byteIdx]
      for bit in 0..<8 {
        if (b & (0x80 >> bit)) != 0 {
          zHi ^= vHi
          zLo ^= vLo
        }
        let lsb = (vLo & 1) != 0
        vLo = (vLo >> 1) | ((vHi & 1) << 63)
        vHi >>= 1
        if lsb {
          vHi ^= 0xe100_0000_0000_0000
        }
      }
    }
    var out = [UInt8](repeating: 0, count: 16)
    storeBE64(zHi, into: &out, offset: 0)
    storeBE64(zLo, into: &out, offset: 8)
    return out
  }

  private static func loadBE64(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
    var v: UInt64 = 0
    for i in 0..<8 { v = (v << 8) | UInt64(bytes[offset + i]) }
    return v
  }

  private static func storeBE64(_ value: UInt64, into out: inout [UInt8], offset: Int) {
    for i in 0..<8 { out[offset + i] = UInt8((value >> ((7 - i) * 8)) & 0xff) }
  }

  private static func inc32(_ counter: inout [UInt8]) {
    var c = (UInt32(counter[12]) << 24)
      | (UInt32(counter[13]) << 16)
      | (UInt32(counter[14]) << 8)
      | UInt32(counter[15])
    c &+= 1
    counter[12] = UInt8((c >> 24) & 0xff)
    counter[13] = UInt8((c >> 16) & 0xff)
    counter[14] = UInt8((c >> 8) & 0xff)
    counter[15] = UInt8(c & 0xff)
  }

  private static func ghash(h: [UInt8], aad: [UInt8], ciphertext: [UInt8]) -> [UInt8] {
    var y = [UInt8](repeating: 0, count: 16)
    func absorb(_ data: [UInt8]) {
      var idx = 0
      while idx < data.count {
        let n = min(16, data.count - idx)
        for i in 0..<n { y[i] ^= data[idx + i] }
        y = gfMul(y, h)
        idx += 16
      }
    }
    absorb(aad)
    absorb(ciphertext)
    var lenBlock = [UInt8](repeating: 0, count: 16)
    storeBE64(UInt64(aad.count) &* 8, into: &lenBlock, offset: 0)
    storeBE64(UInt64(ciphertext.count) &* 8, into: &lenBlock, offset: 8)
    for i in 0..<16 { y[i] ^= lenBlock[i] }
    return gfMul(y, h)
  }

  static func process(
    roundKeys: [UInt8],
    nonce: [UInt8],
    input: [UInt8],
    aad: [UInt8],
    encrypt: Bool
  ) -> ([UInt8], [UInt8]) {
    let h = _AESCore.encryptBlock([UInt8](repeating: 0, count: 16), roundKeys: roundKeys)
    var j0 = [UInt8](repeating: 0, count: 16)
    if nonce.count == 12 {
      for i in 0..<12 { j0[i] = nonce[i] }
      j0[15] = 1
    } else {
      j0 = ghash(h: h, aad: [], ciphertext: nonce)
    }
    var ctr = j0
    var out = [UInt8](repeating: 0, count: input.count)
    var idx = 0
    while idx < input.count {
      inc32(&ctr)
      let ks = _AESCore.encryptBlock(ctr, roundKeys: roundKeys)
      let n = min(16, input.count - idx)
      for i in 0..<n { out[idx + i] = input[idx + i] ^ ks[i] }
      idx += 16
    }
    let ctForTag = encrypt ? out : input
    let s = ghash(h: h, aad: aad, ciphertext: ctForTag)
    let e0 = _AESCore.encryptBlock(j0, roundKeys: roundKeys)
    var tag = [UInt8](repeating: 0, count: 16)
    for i in 0..<16 { tag[i] = s[i] ^ e0[i] }
    return (out, tag)
  }
}

@_spi(CrossSwiftInternal)
public enum _CrossCryptoCore {
  public static func sha1(_ message: [UInt8]) -> [UInt8] {
    Insecure.SHA1.pureSHA1(message)
  }

  public static func sha256(_ message: [UInt8]) -> [UInt8] {
    SHA256.pureSHA256(message)
  }

  public static func sha512(_ message: [UInt8], is384: Bool) -> [UInt8] {
    SHA512.pureSHA512(message, is384: is384)
  }

  public static func xtime(_ x: UInt8) -> UInt8 {
    _AESCore.xtime(x)
  }

  public static func aesExpandKey(_ key: [UInt8]) -> [UInt8]? {
    _AESCore.expandKey(key)
  }

  public static func aesEncryptBlock(_ input: [UInt8], roundKeys: [UInt8]) -> [UInt8] {
    _AESCore.encryptBlock(input, roundKeys: roundKeys)
  }
}

public enum Curve25519 {
  public enum Signing {
    public struct PublicKey: Sendable {
      public let rawRepresentation: Data
      public init<D: ContiguousBytes>(rawRepresentation: D) throws {
        let data = rawRepresentation.withUnsafeBytes { Data($0) }
        guard data.count == 32 else { throw CryptoKitError.incorrectKeySize }
        self.rawRepresentation = data
      }
      public func isValidSignature<S: DataProtocol, D: DataProtocol>(_ signature: S, for data: D) -> Bool {
        false
      }
    }
    public struct PrivateKey: Sendable {
      public let rawRepresentation: Data
      public init() {
        var rng = SystemRandomNumberGenerator()
        var b = [UInt8](repeating: 0, count: 32)
        for i in 0..<32 { b[i] = UInt8.random(in: 0...255, using: &rng) }
        self.rawRepresentation = Data(b)
      }
      public init<D: ContiguousBytes>(rawRepresentation: D) throws {
        self.rawRepresentation = rawRepresentation.withUnsafeBytes { Data($0) }
      }
      public var publicKey: PublicKey { try! PublicKey(rawRepresentation: rawRepresentation) }
      public func signature<D: DataProtocol>(for data: D) throws -> Data { Data(repeating: 0, count: 64) }
    }
  }
}
