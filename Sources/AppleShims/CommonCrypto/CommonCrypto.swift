import Foundation

#if !os(macOS)
  public typealias CCPBKDFAlgorithm = UInt32
  public typealias CCPseudoRandomAlgorithm = UInt32
  public typealias CCOperation = UInt32
  public typealias CCAlgorithm = UInt32
  public typealias CCOptions = UInt32
  public typealias CCCryptorStatus = Int32

  public let kCCSuccess: Int32 = 0
  public let kCCBufferTooSmall: Int = -4301
  public let kCCAlignmentError: Int = -4303
  public let kCCDecodeError: Int = -4304
  public let kCCAlgorithmAES: UInt32 = 0
  public let kCCBlockSizeAES128: Int = 16
  public let kCCOptionPKCS7Padding: UInt32 = 1
  public let kCCOptionECBMode: UInt32 = 2
  public let kCCEncrypt: UInt32 = 0
  public let kCCDecrypt: UInt32 = 1

  public let kCCPBKDF2: UInt32 = 2
  public let kCCPRFHmacAlgSHA1: Int = 1
  public let kCCPRFHmacAlgSHA224: Int = 2
  public let kCCPRFHmacAlgSHA256: Int = 3
  public let kCCPRFHmacAlgSHA384: Int = 4
  public let kCCPRFHmacAlgSHA512: Int = 5

  public func CCKeyDerivationPBKDF(
    _ algorithm: CCPBKDFAlgorithm,
    _ password: UnsafePointer<CChar>?,
    _ passwordLen: Int,
    _ salt: UnsafePointer<UInt8>?,
    _ saltLen: Int,
    _ prf: CCPseudoRandomAlgorithm,
    _ rounds: UInt32,
    _ derivedKey: UnsafeMutablePointer<UInt8>?,
    _ derivedKeyLen: Int
  ) -> Int32 {
    guard algorithm == kCCPBKDF2, let derivedKey, derivedKeyLen > 0, rounds > 0 else {
      return derivedKeyLen == 0 ? kCCSuccess : -4300
    }
    let pw: [UInt8] = passwordLen > 0 && password != nil
      ? Array(UnsafeRawBufferPointer(start: password, count: passwordLen))
      : []
    let saltBytes: [UInt8] = saltLen > 0 && salt != nil
      ? Array(UnsafeBufferPointer(start: salt, count: saltLen))
      : []

    let blockSize: Int
    let digestLen: Int
    let hashFn: ([UInt8]) -> [UInt8]
    switch Int(prf) {
    case kCCPRFHmacAlgSHA1:
      blockSize = 64; digestLen = 20; hashFn = _CCPureCrypto.sha1
    case kCCPRFHmacAlgSHA256:
      blockSize = 64; digestLen = 32; hashFn = _CCPureCrypto.sha256
    case kCCPRFHmacAlgSHA384:
      blockSize = 128; digestLen = 48; hashFn = { _CCPureCrypto.sha512($0, is384: true) }
    case kCCPRFHmacAlgSHA512:
      blockSize = 128; digestLen = 64; hashFn = { _CCPureCrypto.sha512($0, is384: false) }
    default:
      return -4300
    }

    var keyBlock = pw.count > blockSize ? hashFn(pw) : pw
    if keyBlock.count < blockSize {
      keyBlock.append(contentsOf: repeatElement(0, count: blockSize - keyBlock.count))
    }
    let ipad = keyBlock.map { $0 ^ 0x36 }
    let opad = keyBlock.map { $0 ^ 0x5c }
    func hmac(_ data: [UInt8]) -> [UInt8] {
      var inner = ipad
      inner.append(contentsOf: data)
      let innerHash = hashFn(inner)
      var outer = opad
      outer.append(contentsOf: innerHash)
      return hashFn(outer)
    }

    let blockCount = (derivedKeyLen + digestLen - 1) / digestLen
    var written = 0
    for blockIndex in 1...blockCount {
      var seed = saltBytes
      let be = UInt32(blockIndex)
      seed.append(UInt8((be >> 24) & 0xff))
      seed.append(UInt8((be >> 16) & 0xff))
      seed.append(UInt8((be >> 8) & 0xff))
      seed.append(UInt8(be & 0xff))
      var u = hmac(seed)
      var t = u
      if rounds > 1 {
        for _ in 2...rounds {
          u = hmac(u)
          for i in 0..<digestLen { t[i] ^= u[i] }
        }
      }
      let take = min(digestLen, derivedKeyLen - written)
      for i in 0..<take { derivedKey[written + i] = t[i] }
      written += take
    }
    return kCCSuccess
  }

  public func CCCrypt(
    _ op: CCOperation,
    _ alg: CCAlgorithm,
    _ options: CCOptions,
    _ key: UnsafeRawPointer?,
    _ keyLength: Int,
    _ iv: UnsafeRawPointer?,
    _ dataIn: UnsafeRawPointer?,
    _ dataInLength: Int,
    _ dataOut: UnsafeMutableRawPointer?,
    _ dataOutAvailable: Int,
    _ dataOutMoved: UnsafeMutablePointer<Int>?
  ) -> CCCryptorStatus {
    dataOutMoved?.pointee = 0
    guard alg == kCCAlgorithmAES, let key, let dataOut else { return -4300 }
    let keyBytes = Array(UnsafeRawBufferPointer(start: key, count: keyLength))
    guard let roundKeys = _CCPureCrypto.aesExpandKey(keyBytes) else { return -4300 }

    let decrypt = op == kCCDecrypt
    let ecb = (options & kCCOptionECBMode) != 0
    let pad = (options & kCCOptionPKCS7Padding) != 0
    if (!pad || decrypt) && (dataInLength % kCCBlockSizeAES128) != 0 {
      return CCCryptorStatus(kCCAlignmentError)
    }
    if decrypt && pad && dataInLength == 0 {
      return CCCryptorStatus(kCCDecodeError)
    }

    var input: [UInt8] = dataInLength > 0 && dataIn != nil
      ? Array(UnsafeRawBufferPointer(start: dataIn, count: dataInLength))
      : []
    if !decrypt && pad {
      let padLen = kCCBlockSizeAES128 - (input.count % kCCBlockSizeAES128)
      input.append(contentsOf: repeatElement(UInt8(padLen), count: padLen))
    }

    var chain: [UInt8] = if !ecb, let iv {
      Array(UnsafeRawBufferPointer(start: iv, count: kCCBlockSizeAES128))
    } else {
      [UInt8](repeating: 0, count: kCCBlockSizeAES128)
    }

    var out = [UInt8]()
    out.reserveCapacity(input.count)
    for offset in stride(from: 0, to: input.count, by: kCCBlockSizeAES128) {
      var block = Array(input[offset..<(offset + kCCBlockSizeAES128)])
      if decrypt {
        let cipherCopy = block
        var plain = _CCPureCrypto.aesDecryptBlock(block, roundKeys: roundKeys)
        if !ecb {
          for i in 0..<16 { plain[i] ^= chain[i] }
          chain = cipherCopy
        }
        out.append(contentsOf: plain)
      } else {
        if !ecb {
          for i in 0..<16 { block[i] ^= chain[i] }
        }
        let cipher = _CCPureCrypto.aesEncryptBlock(block, roundKeys: roundKeys)
        if !ecb { chain = cipher }
        out.append(contentsOf: cipher)
      }
    }

    if decrypt && pad {
      guard let last = out.last else { return CCCryptorStatus(kCCDecodeError) }
      let padLen = Int(last)
      guard padLen >= 1 && padLen <= kCCBlockSizeAES128 && padLen <= out.count else {
        return CCCryptorStatus(kCCDecodeError)
      }
      var invalid: UInt8 = 0
      for i in (out.count - padLen)..<out.count {
        invalid |= out[i] ^ last
      }
      guard invalid == 0 else { return CCCryptorStatus(kCCDecodeError) }
      out.removeLast(padLen)
    }

    dataOutMoved?.pointee = out.count
    guard out.count <= dataOutAvailable else {
      return CCCryptorStatus(kCCBufferTooSmall)
    }
    if !out.isEmpty {
      let dst = dataOut.assumingMemoryBound(to: UInt8.self)
      for i in 0..<out.count { dst[i] = out[i] }
    }
    return kCCSuccess
  }

  private enum _CCPureCrypto {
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
    static let invSbox: [UInt8] = [
      0x52, 0x09, 0x6a, 0xd5, 0x30, 0x36, 0xa5, 0x38, 0xbf, 0x40, 0xa3, 0x9e, 0x81, 0xf3, 0xd7, 0xfb,
      0x7c, 0xe3, 0x39, 0x82, 0x9b, 0x2f, 0xff, 0x87, 0x34, 0x8e, 0x43, 0x44, 0xc4, 0xde, 0xe9, 0xcb,
      0x54, 0x7b, 0x94, 0x32, 0xa6, 0xc2, 0x23, 0x3d, 0xee, 0x4c, 0x95, 0x0b, 0x42, 0xfa, 0xc3, 0x4e,
      0x08, 0x2e, 0xa1, 0x66, 0x28, 0xd9, 0x24, 0xb2, 0x76, 0x5b, 0xa2, 0x49, 0x6d, 0x8b, 0xd1, 0x25,
      0x72, 0xf8, 0xf6, 0x64, 0x86, 0x68, 0x98, 0x16, 0xd4, 0xa4, 0x5c, 0xcc, 0x5d, 0x65, 0xb6, 0x92,
      0x6c, 0x70, 0x48, 0x50, 0xfd, 0xed, 0xb9, 0xda, 0x5e, 0x15, 0x46, 0x57, 0xa7, 0x8d, 0x9d, 0x84,
      0x90, 0xd8, 0xab, 0x00, 0x8c, 0xbc, 0xd3, 0x0a, 0xf7, 0xe4, 0x58, 0x05, 0xb8, 0xb3, 0x45, 0x06,
      0xd0, 0x2c, 0x1e, 0x8f, 0xca, 0x3f, 0x0f, 0x02, 0xc1, 0xaf, 0xbd, 0x03, 0x01, 0x13, 0x8a, 0x6b,
      0x3a, 0x91, 0x11, 0x41, 0x4f, 0x67, 0xdc, 0xea, 0x97, 0xf2, 0xcf, 0xce, 0xf0, 0xb4, 0xe6, 0x73,
      0x96, 0xac, 0x74, 0x22, 0xe7, 0xad, 0x35, 0x85, 0xe2, 0xf9, 0x37, 0xe8, 0x1c, 0x75, 0xdf, 0x6e,
      0x47, 0xf1, 0x1a, 0x71, 0x1d, 0x29, 0xc5, 0x89, 0x6f, 0xb7, 0x62, 0x0e, 0xaa, 0x18, 0xbe, 0x1b,
      0xfc, 0x56, 0x3e, 0x4b, 0xc6, 0xd2, 0x79, 0x20, 0x9a, 0xdb, 0xc0, 0xfe, 0x78, 0xcd, 0x5a, 0xf4,
      0x1f, 0xdd, 0xa8, 0x33, 0x88, 0x07, 0xc7, 0x31, 0xb1, 0x12, 0x10, 0x59, 0x27, 0x80, 0xec, 0x5f,
      0x60, 0x51, 0x7f, 0xa9, 0x19, 0xb5, 0x4a, 0x0d, 0x2d, 0xe5, 0x7a, 0x9f, 0x93, 0xc9, 0x9c, 0xef,
      0xa0, 0xe0, 0x3b, 0x4d, 0xae, 0x2a, 0xf5, 0xb0, 0xc8, 0xeb, 0xbb, 0x3c, 0x83, 0x53, 0x99, 0x61,
      0x17, 0x2b, 0x04, 0x7e, 0xba, 0x77, 0xd6, 0x26, 0xe1, 0x69, 0x14, 0x63, 0x55, 0x21, 0x0c, 0x7d,
    ]
    static let rcon: [UInt8] = [0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36]

    static func xtime(_ x: UInt8) -> UInt8 { (x << 1) ^ ((x & 0x80) != 0 ? 0x1b : 0x00) }
    static func gmul(_ a: UInt8, _ b: UInt8) -> UInt8 {
      var p: UInt8 = 0
      var aa = a
      var bb = b
      for _ in 0..<8 {
        if (bb & 1) != 0 { p ^= aa }
        aa = xtime(aa)
        bb >>= 1
      }
      return p
    }

    static func aesExpandKey(_ key: [UInt8]) -> [UInt8]? {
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

    static func aesEncryptBlock(_ input: [UInt8], roundKeys: [UInt8]) -> [UInt8] {
      let nr = (roundKeys.count / 16) - 1
      var s = [UInt8](repeating: 0, count: 16)
      for i in 0..<16 { s[i] = input[i] ^ roundKeys[i] }
      for round in 1...nr {
        for i in 0..<16 { s[i] = sbox[Int(s[i])] }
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

    static func aesDecryptBlock(_ input: [UInt8], roundKeys: [UInt8]) -> [UInt8] {
      let nr = (roundKeys.count / 16) - 1
      var s = [UInt8](repeating: 0, count: 16)
      let lastRk = nr * 16
      for i in 0..<16 { s[i] = input[i] ^ roundKeys[lastRk + i] }
      for round in stride(from: nr - 1, through: 0, by: -1) {
        // InvShiftRows
        let t13 = s[13]; s[13] = s[9]; s[9] = s[5]; s[5] = s[1]; s[1] = t13
        let t2 = s[2]; let t6 = s[6]; s[2] = s[10]; s[6] = s[14]; s[10] = t2; s[14] = t6
        let t3 = s[3]; s[3] = s[7]; s[7] = s[11]; s[11] = s[15]; s[15] = t3
        for i in 0..<16 { s[i] = invSbox[Int(s[i])] }
        let rk = round * 16
        for i in 0..<16 { s[i] ^= roundKeys[rk + i] }
        if round > 0 {
          for c in 0..<4 {
            let i = c * 4
            let a0 = s[i], a1 = s[i + 1], a2 = s[i + 2], a3 = s[i + 3]
            s[i] = gmul(a0, 14) ^ gmul(a1, 11) ^ gmul(a2, 13) ^ gmul(a3, 9)
            s[i + 1] = gmul(a0, 9) ^ gmul(a1, 14) ^ gmul(a2, 11) ^ gmul(a3, 13)
            s[i + 2] = gmul(a0, 13) ^ gmul(a1, 9) ^ gmul(a2, 14) ^ gmul(a3, 11)
            s[i + 3] = gmul(a0, 11) ^ gmul(a1, 13) ^ gmul(a2, 9) ^ gmul(a3, 14)
          }
        }
      }
      return s
    }

    static func sha1(_ message: [UInt8]) -> [UInt8] {
      var h0: UInt32 = 0x67452301, h1: UInt32 = 0xefcdab89
      var h2: UInt32 = 0x98badcfe, h3: UInt32 = 0x10325476, h4: UInt32 = 0xc3d2e1f0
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
        for i in 16..<80 { w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1) }
        var a = h0, b = h1, c = h2, d = h3, e = h4
        for i in 0..<80 {
          let f: UInt32
          let k: UInt32
          if i < 20 { f = (b & c) | ((~b) & d); k = 0x5a827999 }
          else if i < 40 { f = b ^ c ^ d; k = 0x6ed9eba1 }
          else if i < 60 { f = (b & c) | (b & d) | (c & d); k = 0x8f1bbcdc }
          else { f = b ^ c ^ d; k = 0xca62c1d6 }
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

    static func sha256(_ message: [UInt8]) -> [UInt8] {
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

    static func sha512(_ message: [UInt8], is384: Bool) -> [UInt8] {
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
#endif
