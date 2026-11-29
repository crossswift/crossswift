import Foundation

/// Reusable Unicode-scalar scanner shared by text-format parsers
/// (`OpenStepPlistParser`, `XCProjParser`).
internal struct ScalarTextScanner {
  let scalars: [UnicodeScalar]
  var index: Int = 0

  init(text: String) {
    self.scalars = Array(text.unicodeScalars)
  }

  var isAtEnd: Bool { index >= scalars.count }

  func peek(_ offset: Int = 0) -> UnicodeScalar? {
    let pos = index + offset
    return pos < scalars.count ? scalars[pos] : nil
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

  static func isHexDigit(_ s: UnicodeScalar) -> Bool {
    (s >= "0" && s <= "9") || (s >= "a" && s <= "f") || (s >= "A" && s <= "F")
  }
}
