import Foundation
#if !os(macOS)
  @_spi(CrossSwiftInternal) import CryptoKit
#endif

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
      blockSize = 64; digestLen = 20; hashFn = _CrossCryptoCore.sha1
    case kCCPRFHmacAlgSHA256:
      blockSize = 64; digestLen = 32; hashFn = _CrossCryptoCore.sha256
    case kCCPRFHmacAlgSHA384:
      blockSize = 128; digestLen = 48; hashFn = { _CrossCryptoCore.sha512($0, is384: true) }
    case kCCPRFHmacAlgSHA512:
      blockSize = 128; digestLen = 64; hashFn = { _CrossCryptoCore.sha512($0, is384: false) }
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
    guard let roundKeys = _CrossCryptoCore.aesExpandKey(keyBytes) else { return -4300 }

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
        let cipher = _CrossCryptoCore.aesEncryptBlock(block, roundKeys: roundKeys)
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

    static func gmul(_ a: UInt8, _ b: UInt8) -> UInt8 {
      var p: UInt8 = 0
      var aa = a
      var bb = b
      for _ in 0..<8 {
        if (bb & 1) != 0 { p ^= aa }
        aa = _CrossCryptoCore.xtime(aa)
        bb >>= 1
      }
      return p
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
  }
#endif
