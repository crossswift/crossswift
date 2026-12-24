import Foundation

/// Reusable Unicode-scalar scanner shared by text-format parsers
/// (`OpenStepPlistParser`, `XCProjParser`).
internal struct ScalarTextScanner {
  static let maxNestingDepth = 256

  let scalars: [UnicodeScalar]
  var index: Int = 0

  init(text: String) {
    self.scalars = Array(text.unicodeScalars)
  }

  var isAtEnd: Bool { index >= scalars.count }

  func peek(_ offset: Int = 0) -> UnicodeScalar? {
    let pos = index + offset
    return pos >= 0 && pos < scalars.count ? scalars[pos] : nil
  }

  @discardableResult
  mutating func advance() -> UnicodeScalar {
    let s = scalars[index]
    index += 1
    return s
  }

  mutating func skipWhitespaceAndComments() {
    while !isAtEnd {
      let s = scalars[index]
      if s == " " || s == "\t" || s == "\r" || s == "\n" {
        index += 1
        continue
      }
      if s == "/" && peek(1) == "/" {
        index += 2
        while !isAtEnd && scalars[index] != "\n" {
          index += 1
        }
        continue
      }
      if s == "/" && peek(1) == "*" {
        index += 2
        while !isAtEnd {
          if scalars[index] == "*" && peek(1) == "/" {
            index += 2
            break
          }
          index += 1
        }
        continue
      }
      break
    }
  }

  mutating func readHexUInt16Exact() -> UInt16? {
    var value: UInt16 = 0
    for _ in 0..<4 {
      guard let s = peek(), let nibble = Self.hexDigitValue(s) else {
        return nil
      }
      _ = advance()
      value = (value << 4) | UInt16(nibble)
    }
    return value
  }

  mutating func readHexUInt32(upTo maxDigits: Int) -> (value: UInt32, count: Int) {
    var value: UInt32 = 0
    var count = 0
    while count < maxDigits, let s = peek(), let nibble = Self.hexDigitValue(s) {
      _ = advance()
      value = (value << 4) | UInt32(nibble)
      count += 1
    }
    return (value, count)
  }

  static func combineUTF16Surrogates(high: UInt32, low: UInt32) -> UnicodeScalar? {
    guard high >= 0xD800 && high <= 0xDBFF, low >= 0xDC00 && low <= 0xDFFF else {
      return nil
    }
    let combined = 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
    return UnicodeScalar(combined)
  }

  static func isHexDigit(_ s: UnicodeScalar) -> Bool {
    hexDigitValue(s) != nil
  }

  static func hexDigitValue(_ s: UnicodeScalar) -> UInt32? {
    switch s.value {
    case 0x30...0x39: return s.value - 0x30
    case 0x61...0x66: return s.value - 0x61 + 10
    case 0x41...0x46: return s.value - 0x41 + 10
    default: return nil
    }
  }
}
