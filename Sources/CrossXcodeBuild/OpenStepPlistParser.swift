import Foundation

public enum OpenStepPlistError: Error, LocalizedError {
  case unexpectedEndOfInput
  case unexpectedCharacter(Character, offset: Int)
  case invalidDataLiteral(offset: Int)
  case expectedToken(String, offset: Int)
  case nestingDepthExceeded(offset: Int)

  public var errorDescription: String? {
    switch self {
    case .unexpectedEndOfInput:
      return "Unexpected end of OpenStep property list"
    case .unexpectedCharacter(let ch, let offset):
      return "Unexpected character '\(ch)' at offset \(offset)"
    case .invalidDataLiteral(let offset):
      return "Invalid hex data literal at offset \(offset)"
    case .expectedToken(let expected, let offset):
      return "Expected '\(expected)' at offset \(offset)"
    case .nestingDepthExceeded(let offset):
      return "Maximum nesting depth exceeded at offset \(offset)"
    }
  }
}

/// Pure-Swift parser for OpenStep ASCII property lists (`.pbxproj` and `.plist`),
/// with automatic fallback to `PropertyListSerialization` for XML/binary plists.
public struct OpenStepPlistParser {
  private var scanner: ScalarTextScanner
  private var depth: Int = 0

  public static func parse(fileAt url: URL) throws -> Any {
    let data = try Data(contentsOf: url)
    return try parse(data: data)
  }

  public static func parse(data: Data) throws -> Any {
    if data.starts(with: Array("bplist".utf8)) {
      return try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }
    guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
      return try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }
    let trimmed = text.drop(while: { $0 == "\u{FEFF}" || $0.isWhitespace })
    if trimmed.hasPrefix("<?xml") || trimmed.hasPrefix("<plist") {
      return try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }
    var parser = OpenStepPlistParser(text: String(trimmed))
    return try parser.parseRoot()
  }

  private init(text: String) {
    self.scanner = ScalarTextScanner(text: text)
  }

  private mutating func parseRoot() throws -> Any {
    scanner.skipWhitespaceAndComments()
    let value = try parseValue()
    scanner.skipWhitespaceAndComments()
    if let trailing = peek() {
      throw OpenStepPlistError.unexpectedCharacter(Character(trailing), offset: index)
    }
    return value
  }

  private var index: Int { scanner.index }
  private var isAtEnd: Bool { scanner.isAtEnd }
  private func peek(_ offset: Int = 0) -> UnicodeScalar? { scanner.peek(offset) }
  private mutating func advance() -> UnicodeScalar { scanner.advance() }
  private mutating func skipWhitespaceAndComments() { scanner.skipWhitespaceAndComments() }

  private mutating func parseValue() throws -> Any {
    skipWhitespaceAndComments()
    guard let ch = peek() else {
      throw OpenStepPlistError.unexpectedEndOfInput
    }
    switch ch {
    case "{":
      return try parseDictionary()
    case "(":
      return try parseArray()
    case "<":
      return try parseDataLiteral()
    case "\"":
      return try parseQuotedString()
    default:
      return try parseUnquotedString()
    }
  }

  private mutating func parseDictionary() throws -> [String: Any] {
    guard depth < ScalarTextScanner.maxNestingDepth else {
      throw OpenStepPlistError.nestingDepthExceeded(offset: index)
    }
    depth += 1
    defer { depth -= 1 }

    _ = advance() // '{'
    var dict: [String: Any] = [:]
    while true {
      skipWhitespaceAndComments()
      guard let ch = peek() else {
        throw OpenStepPlistError.unexpectedEndOfInput
      }
      if ch == "}" {
        _ = advance()
        return dict
      }
      let key: String
      if ch == "\"" {
        key = try parseQuotedString()
      } else {
        key = try parseUnquotedString()
      }
      skipWhitespaceAndComments()
      guard peek() == "=" else {
        throw OpenStepPlistError.expectedToken("=", offset: index)
      }
      _ = advance()
      let value = try parseValue()
      dict[key] = value
      skipWhitespaceAndComments()
      if peek() == ";" || peek() == "," {
        _ = advance()
      }
    }
  }

  private mutating func parseArray() throws -> [Any] {
    guard depth < ScalarTextScanner.maxNestingDepth else {
      throw OpenStepPlistError.nestingDepthExceeded(offset: index)
    }
    depth += 1
    defer { depth -= 1 }

    _ = advance() // '('
    var items: [Any] = []
    while true {
      skipWhitespaceAndComments()
      guard let ch = peek() else {
        throw OpenStepPlistError.unexpectedEndOfInput
      }
      if ch == ")" {
        _ = advance()
        return items
      }
      let value = try parseValue()
      items.append(value)
      skipWhitespaceAndComments()
      if peek() == "," {
        _ = advance()
      }
    }
  }

  private mutating func parseDataLiteral() throws -> Data {
    let startOffset = index
    _ = advance() // '<'
    var hex = ""
    while !isAtEnd {
      let ch = advance()
      if ch == ">" {
        if hex.count % 2 != 0 {
          throw OpenStepPlistError.invalidDataLiteral(offset: startOffset)
        }
        var data = Data()
        data.reserveCapacity(hex.count / 2)
        var i = hex.startIndex
        while i < hex.endIndex {
          let next = hex.index(i, offsetBy: 2)
          guard let byte = UInt8(hex[i..<next], radix: 16) else {
            throw OpenStepPlistError.invalidDataLiteral(offset: startOffset)
          }
          data.append(byte)
          i = next
        }
        return data
      }
      if ch == " " || ch == "\t" || ch == "\r" || ch == "\n" {
        continue
      }
      hex.append(Character(ch))
    }
    throw OpenStepPlistError.unexpectedEndOfInput
  }

  private mutating func parseQuotedString() throws -> String {
    _ = advance() // '"'
    var out = ""
    while !isAtEnd {
      let ch = advance()
      if ch == "\"" {
        return out
      }
      if ch != "\\" {
        out.append(Character(ch))
        continue
      }
      guard !isAtEnd else {
        throw OpenStepPlistError.unexpectedEndOfInput
      }
      let esc = advance()
      switch esc {
      case "n": out.append("\n")
      case "r": out.append("\r")
      case "t": out.append("\t")
      case "\"": out.append("\"")
      case "\\": out.append("\\")
      case "a": out.append("\u{07}")
      case "b": out.append("\u{08}")
      case "f": out.append("\u{0C}")
      case "v": out.append("\u{0B}")
      case "U", "u":
        let (code, digitCount) = scanner.readHexUInt32(upTo: 4)
        guard digitCount > 0 else { break }
        if code >= 0xD800 && code <= 0xDBFF {
          // Decode UTF-16 surrogate pair (\UXXXX\UYYYY or \uXXXX\uYYYY) when followed by a low surrogate.
          let savedIndex = scanner.index
          if peek() == "\\", let nextEsc = peek(1), nextEsc == "U" || nextEsc == "u" {
            _ = advance()
            _ = advance()
            let (low, lowCount) = scanner.readHexUInt32(upTo: 4)
            if lowCount > 0, let scalar = ScalarTextScanner.combineUTF16Surrogates(high: code, low: low) {
              out.append(Character(scalar))
              break
            }
          }
          scanner.index = savedIndex
          out.append("\u{FFFD}")
        } else if code >= 0xDC00 && code <= 0xDFFF {
          out.append("\u{FFFD}")
        } else if let scalar = UnicodeScalar(code) {
          out.append(Character(scalar))
        }
      case "x":
        let (code, digitCount) = scanner.readHexUInt32(upTo: 2)
        if digitCount > 0, let scalar = UnicodeScalar(code) {
          out.append(Character(scalar))
        }
      case "0"..."7":
        var code = esc.value - 0x30
        for _ in 0..<2 where !isAtEnd {
          if let p = peek(), p >= "0" && p <= "7" {
            code = (code << 3) | (advance().value - 0x30)
          } else {
            break
          }
        }
        if let scalar = UnicodeScalar(code) {
          out.append(Character(scalar))
        }
      default:
        out.append(Character(esc))
      }
    }
    throw OpenStepPlistError.unexpectedEndOfInput
  }

  private mutating func parseUnquotedString() throws -> String {
    let startOffset = index
    var out = ""
    while let ch = peek() {
      if ch == "/" && (peek(1) == "/" || peek(1) == "*") {
        break
      }
      if isUnquotedScalar(ch) {
        out.append(Character(advance()))
      } else {
        break
      }
    }
    if out.isEmpty {
      let bad = peek().map { Character($0) } ?? "?"
      throw OpenStepPlistError.unexpectedCharacter(bad, offset: startOffset)
    }
    return out
  }

  private func isUnquotedScalar(_ s: UnicodeScalar) -> Bool {
    (s >= "a" && s <= "z")
      || (s >= "A" && s <= "Z")
      || (s >= "0" && s <= "9")
      || s == "_" || s == "$" || s == "/" || s == "." || s == "-" || s == "+" || s == ":"
  }
}
