#if !os(macOS)
  import CommonCrypto
  import CryptoKit
  import Foundation
  import JavaScriptCore
  import XCTest

  final class ShimsRegressionAndParityTests: XCTestCase {
    // MARK: - X7: JavaScriptCore Math.pow(2, 63) & Edge-Number Conversion Must Not Trap

    func testX7JavaScriptCoreLargeIntegersAndEdgeNumbersDoNotTrap() throws {
      let context = try XCTUnwrap(JSContext())

      // X7 counterexample: Math.pow(2, 63) == 9223372036854775808.0 rounds up from Int.max
      // and previously passed `d <= Double(Int.max)` before trapping in `Int(d)`!
      let pow63 = try XCTUnwrap(context.evaluateScript("Math.pow(2, 63)"))
      XCTAssertTrue(pow63.isNumber)
      let obj63 = pow63.toObject()
      XCTAssertNotNil(obj63, "X7: Math.pow(2, 63).toObject() must return a Double without trapping")
      XCTAssertEqual(obj63 as? Double, 9_223_372_036_854_775_808.0)

      let negPow63 = try XCTUnwrap(context.evaluateScript("-Math.pow(2, 63)"))
      let objNeg63 = negPow63.toObject()
      XCTAssertNotNil(objNeg63)
      if let i = objNeg63 as? Int {
        XCTAssertEqual(i, Int.min)
      } else {
        XCTAssertEqual(objNeg63 as? Double, -9_223_372_036_854_775_808.0)
      }

      // Sweep tricky IEEE-754 boundary numbers through toObject() and toArray().
      let script = """
      [
        0,
        -0,
        1,
        -1,
        Number.MAX_SAFE_INTEGER,
        Number.MIN_SAFE_INTEGER,
        Math.pow(2, 53),
        Math.pow(2, 62),
        Math.pow(2, 63),
        Math.pow(2, 63) - 1024,
        -Math.pow(2, 63) - 2048,
        Math.pow(2, 64),
        Number.MAX_VALUE,
        -Number.MAX_VALUE,
        Number.MIN_VALUE,
        Infinity,
        -Infinity,
        NaN
      ]
      """
      let arrayVal = try XCTUnwrap(context.evaluateScript(script))
      let arr = try XCTUnwrap(arrayVal.toArray())
      XCTAssertEqual(arr.count, 18)

      // Negative zero should remain a Double(-0.0) rather than silently becoming Int(0).
      if let negZero = arr[1] as? Double {
        XCTAssertEqual(negZero.sign, .minus)
      }
      // Safe integer should round-trip cleanly as Int.
      XCTAssertEqual(arr[4] as? Int, 9_007_199_254_740_991)
    }

    // MARK: - CommonCrypto vs CryptoKit SHA / PBKDF2 / AES Parity

    func testCommonCryptoPBKDF2MatchesCryptoKitHMACAcrossSHAAlgorithms() {
      let password = Array("correct horse battery staple".utf8)
      let salt = Array("salty-vector-2026".utf8)

      // PBKDF2-HMAC-SHA256 with 1 round == HMAC-SHA256(key: password, msg: salt || 0x00000001).
      var msg = salt
      msg.append(contentsOf: [0, 0, 0, 1])

      let expected256 = Data(
        HMAC<SHA256>.authenticationCode(for: msg, using: SymmetricKey(data: password))
      )
      var derived256 = [UInt8](repeating: 0, count: 32)
      let status256 = password.withUnsafeBytes { pwRaw in
        let pwPtr = pwRaw.bindMemory(to: CChar.self).baseAddress
        return salt.withUnsafeBufferPointer { saltBuf in
          CCKeyDerivationPBKDF(
            kCCPBKDF2,
            pwPtr, password.count,
            saltBuf.baseAddress, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            1,
            &derived256, derived256.count
          )
        }
      }
      XCTAssertEqual(status256, kCCSuccess)
      XCTAssertEqual(Data(derived256), expected256, "CommonCrypto PBKDF2-SHA256 diverged from CryptoKit HMAC-SHA256")

      // PBKDF2-HMAC-SHA512 with 1 round == HMAC-SHA512(key: password, msg: salt || 0x00000001).
      let expected512 = Data(
        HMAC<SHA512>.authenticationCode(for: msg, using: SymmetricKey(data: password))
      )
      var derived512 = [UInt8](repeating: 0, count: 64)
      let status512 = password.withUnsafeBytes { pwRaw in
        let pwPtr = pwRaw.bindMemory(to: CChar.self).baseAddress
        return salt.withUnsafeBufferPointer { saltBuf in
          CCKeyDerivationPBKDF(
            kCCPBKDF2,
            pwPtr, password.count,
            saltBuf.baseAddress, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512),
            1,
            &derived512, derived512.count
          )
        }
      }
      XCTAssertEqual(status512, kCCSuccess)
      XCTAssertEqual(Data(derived512), expected512, "CommonCrypto PBKDF2-SHA512 diverged from CryptoKit HMAC-SHA512")

      // RFC 6070 PBKDF2-HMAC-SHA1 test vector: password="password", salt="salt", c=2, dkLen=20.
      let rfcPw = Array("password".utf8)
      let rfcSalt = Array("salt".utf8)
      var derivedSha1 = [UInt8](repeating: 0, count: 20)
      let statusSha1 = rfcPw.withUnsafeBytes { pwRaw in
        let pwPtr = pwRaw.bindMemory(to: CChar.self).baseAddress
        return rfcSalt.withUnsafeBufferPointer { saltBuf in
          CCKeyDerivationPBKDF(
            kCCPBKDF2,
            pwPtr, rfcPw.count,
            saltBuf.baseAddress, rfcSalt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
            2,
            &derivedSha1, derivedSha1.count
          )
        }
      }
      XCTAssertEqual(statusSha1, kCCSuccess)
      let expectedHex = "ea6c014dc72d6f8ccd1ed92ace1d41f0d8de8957"
      let actualHex = derivedSha1.map { String(format: "%02x", $0) }.joined()
      XCTAssertEqual(actualHex, expectedHex, "CommonCrypto PBKDF2-SHA1 diverged from RFC 6070 vector")

      // PBKDF2-HMAC-SHA384 with 1 round == HMAC-SHA384.
      let expected384 = Data(
        HMAC<SHA384>.authenticationCode(for: msg, using: SymmetricKey(data: password))
      )
      var derived384 = [UInt8](repeating: 0, count: 48)
      let status384 = password.withUnsafeBytes { pwRaw in
        let pwPtr = pwRaw.bindMemory(to: CChar.self).baseAddress
        return salt.withUnsafeBufferPointer { saltBuf in
          CCKeyDerivationPBKDF(
            kCCPBKDF2,
            pwPtr, password.count,
            saltBuf.baseAddress, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA384),
            1,
            &derived384, derived384.count
          )
        }
      }
      XCTAssertEqual(status384, kCCSuccess)
      XCTAssertEqual(Data(derived384), expected384, "CommonCrypto PBKDF2-SHA384 diverged from CryptoKit HMAC-SHA384")
    }

    func testCommonCryptoAESRoundTripAndNISTVector() {
      // FIPS-197 Appendix B AES-128 ECB known answer test.
      let key128: [UInt8] = [
        0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6,
        0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c,
      ]
      let plain128: [UInt8] = [
        0x32, 0x43, 0xf6, 0xa8, 0x88, 0x5a, 0x30, 0x8d,
        0x31, 0x31, 0x98, 0xa2, 0xe0, 0x37, 0x07, 0x34,
      ]
      let expectedCipher128: [UInt8] = [
        0x39, 0x25, 0x84, 0x1d, 0x02, 0xdc, 0x09, 0xfb,
        0xdc, 0x11, 0x85, 0x97, 0x19, 0x6a, 0x0b, 0x32,
      ]

      var cipher = [UInt8](repeating: 0, count: 32)
      var outMoved = 0
      let encStatus = CCCrypt(
        kCCEncrypt, kCCAlgorithmAES, kCCOptionECBMode,
        key128, key128.count, nil,
        plain128, plain128.count,
        &cipher, cipher.count, &outMoved
      )
      XCTAssertEqual(encStatus, kCCSuccess)
      XCTAssertEqual(outMoved, 16)
      XCTAssertEqual(Array(cipher.prefix(16)), expectedCipher128, "AES-128 ECB failed FIPS-197 vector")

      // AES-256 CBC + PKCS7 round-trip across varying lengths (0..65 bytes).
      let key256 = (0..<32).map { UInt8(($0 &* 7) & 0xFF) }
      let iv = (0..<16).map { UInt8(($0 &* 13 + 5) & 0xFF) }
      for len in [0, 1, 15, 16, 17, 31, 32, 49, 65] {
        let pt = (0..<len).map { UInt8(($0 &* 31 + 3) & 0xFF) }
        var ct = [UInt8](repeating: 0, count: len + 32)
        var ctLen = 0
        let s1 = CCCrypt(
          kCCEncrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
          key256, key256.count, iv,
          pt.isEmpty ? [0] : pt, pt.count,
          &ct, ct.count, &ctLen
        )
        XCTAssertEqual(s1, kCCSuccess, "AES-256 CBC encrypt failed for len=\(len)")

        var rt = [UInt8](repeating: 0, count: ctLen + 16)
        var rtLen = 0
        let s2 = CCCrypt(
          kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
          key256, key256.count, iv,
          ct, ctLen,
          &rt, rt.count, &rtLen
        )
        XCTAssertEqual(s2, kCCSuccess, "AES-256 CBC decrypt failed for len=\(len)")
        XCTAssertEqual(Array(rt.prefix(rtLen)), pt, "AES-256 CBC round-trip mismatch for len=\(len)")
      }
    }
  }
#endif
