import Foundation

public enum XCProjParserError: Error, LocalizedError {
  case unexpectedEndOfInput
  case unexpectedCharacter(Character, offset: Int)
  case expectedToken(String, offset: Int)
  case invalidEscapeSequence(offset: Int)
  case invalidNumber(String, offset: Int)
  case invalidUTF8
  case nestingDepthExceeded(offset: Int)

  public var errorDescription: String? {
    switch self {
    case .unexpectedEndOfInput:
      return "Unexpected end of project.xcproj"
    case .unexpectedCharacter(let ch, let offset):
      return "Unexpected character '\(ch)' at offset \(offset) in project.xcproj"
    case .expectedToken(let expected, let offset):
      return "Expected '\(expected)' at offset \(offset) in project.xcproj"
    case .invalidEscapeSequence(let offset):
      return "Invalid string escape sequence at offset \(offset) in project.xcproj"
    case .invalidNumber(let raw, let offset):
      return "Invalid number '\(raw)' at offset \(offset) in project.xcproj"
    case .invalidUTF8:
      return "project.xcproj is not valid UTF-8 text"
    case .nestingDepthExceeded(let offset):
      return "Maximum nesting depth exceeded at offset \(offset) in project.xcproj"
    }
  }
}

/// Pure-Swift recursive-descent parser for Xcode 27 `project.xcproj` files.
///
/// `project.xcproj` uses JSON with trailing commas in objects and arrays
/// (JSON5/JSONC-style). This parser handles standard JSON values plus trailing
/// commas, `//` line comments, `/* ... */` block comments, and UTF-8 BOMs.
public struct XCProjParser {
  private var scanner: ScalarTextScanner
  private var depth: Int = 0

  public static func parse(fileAt url: URL) throws -> Any {
    let data = try Data(contentsOf: url)
    return try parse(data: data)
  }

  public static func parse(data: Data) throws -> Any {
    guard let text = String(data: data, encoding: .utf8) else {
      throw XCProjParserError.invalidUTF8
    }
    return try parse(string: text)
  }

  public static func parse(string: String) throws -> Any {
    let trimmed: Substring
    if string.unicodeScalars.first == "\u{FEFF}" {
      trimmed = string.dropFirst()
    } else {
      trimmed = string[...]
    }
    var parser = XCProjParser(text: String(trimmed))
    let value = try parser.parseValue()
    parser.skipWhitespaceAndComments()
    if let trailing = parser.peek() {
      throw XCProjParserError.unexpectedCharacter(Character(trailing), offset: parser.index)
    }
    return value
  }

  private init(text: String) {
    self.scanner = ScalarTextScanner(text: text)
  }

  private var index: Int { scanner.index }
  private var isAtEnd: Bool { scanner.isAtEnd }
  private func peek(_ offset: Int = 0) -> UnicodeScalar? { scanner.peek(offset) }
  @discardableResult
  private mutating func advance() -> UnicodeScalar { scanner.advance() }
  private mutating func skipWhitespaceAndComments() { scanner.skipWhitespaceAndComments() }

  private mutating func parseValue() throws -> Any {
    skipWhitespaceAndComments()
    guard let ch = peek() else {
      throw XCProjParserError.unexpectedEndOfInput
    }
    switch ch {
    case "{":
      return try parseObject()
    case "[":
      return try parseArray()
    case "\"":
      return try parseString()
    case "t":
      try expectLiteral("true")
      return true
    case "f":
      try expectLiteral("false")
      return false
    case "n":
      try expectLiteral("null")
      return NSNull()
    case "-", "0"..."9":
      return try parseNumber()
    default:
      throw XCProjParserError.unexpectedCharacter(Character(ch), offset: index)
    }
  }

  private mutating func parseObject() throws -> [String: Any] {
    guard depth < ScalarTextScanner.maxNestingDepth else {
      throw XCProjParserError.nestingDepthExceeded(offset: index)
    }
    depth += 1
    defer { depth -= 1 }

    _ = advance() // '{'
    var dict: [String: Any] = [:]
    while true {
      skipWhitespaceAndComments()
      guard let ch = peek() else {
        throw XCProjParserError.unexpectedEndOfInput
      }
      if ch == "}" {
        _ = advance()
        return dict
      }
      guard ch == "\"" else {
        throw XCProjParserError.expectedToken("\"", offset: index)
      }
      let key = try parseString()
      skipWhitespaceAndComments()
      guard peek() == ":" else {
        throw XCProjParserError.expectedToken(":", offset: index)
      }
      _ = advance()
      let value = try parseValue()
      dict[key] = value
      skipWhitespaceAndComments()
      if peek() == "," {
        _ = advance()
        // Allow trailing comma before '}'
        continue
      }
      if peek() == "}" {
        _ = advance()
        return dict
      }
      throw XCProjParserError.expectedToken(", or }", offset: index)
    }
  }

  private mutating func parseArray() throws -> [Any] {
    guard depth < ScalarTextScanner.maxNestingDepth else {
      throw XCProjParserError.nestingDepthExceeded(offset: index)
    }
    depth += 1
    defer { depth -= 1 }

    _ = advance() // '['
    var items: [Any] = []
    while true {
      skipWhitespaceAndComments()
      guard let ch = peek() else {
        throw XCProjParserError.unexpectedEndOfInput
      }
      if ch == "]" {
        _ = advance()
        return items
      }
      let value = try parseValue()
      items.append(value)
      skipWhitespaceAndComments()
      if peek() == "," {
        _ = advance()
        // Allow trailing comma before ']'
        continue
      }
      if peek() == "]" {
        _ = advance()
        return items
      }
      throw XCProjParserError.expectedToken(", or ]", offset: index)
    }
  }

  private mutating func parseString() throws -> String {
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
      let escOffset = index
      guard !isAtEnd else {
        throw XCProjParserError.unexpectedEndOfInput
      }
      let esc = advance()
      switch esc {
      case "\"": out.append("\"")
      case "\\": out.append("\\")
      case "/": out.append("/")
      case "b": out.append("\u{08}")
      case "f": out.append("\u{0C}")
      case "n": out.append("\n")
      case "r": out.append("\r")
      case "t": out.append("\t")
      case "u":
        guard let codeUnit = scanner.readHexUInt16Exact() else {
          throw XCProjParserError.invalidEscapeSequence(offset: escOffset)
        }
        if codeUnit >= 0xD800 && codeUnit <= 0xDBFF {
          guard peek() == "\\", peek(1) == "u" else {
            throw XCProjParserError.invalidEscapeSequence(offset: escOffset)
          }
          _ = advance()
          _ = advance()
          guard let low = scanner.readHexUInt16Exact(),
                let scalar = ScalarTextScanner.combineUTF16Surrogates(
                  high: UInt32(codeUnit), low: UInt32(low))
          else {
            throw XCProjParserError.invalidEscapeSequence(offset: escOffset)
          }
          out.append(Character(scalar))
        } else {
          guard let scalar = UnicodeScalar(codeUnit) else {
            throw XCProjParserError.invalidEscapeSequence(offset: escOffset)
          }
          out.append(Character(scalar))
        }
      default:
        throw XCProjParserError.invalidEscapeSequence(offset: escOffset)
      }
    }
    throw XCProjParserError.unexpectedEndOfInput
  }

  private mutating func parseNumber() throws -> Any {
    let startOffset = index
    var raw = ""
    var isFloat = false
    if peek() == "-" {
      raw.append(Character(advance()))
    }
    while let ch = peek(), ch >= "0" && ch <= "9" {
      raw.append(Character(advance()))
    }
    if peek() == "." {
      isFloat = true
      raw.append(Character(advance()))
      while let ch = peek(), ch >= "0" && ch <= "9" {
        raw.append(Character(advance()))
      }
    }
    if let ch = peek(), ch == "e" || ch == "E" {
      isFloat = true
      raw.append(Character(advance()))
      if let sign = peek(), sign == "+" || sign == "-" {
        raw.append(Character(advance()))
      }
      while let ch = peek(), ch >= "0" && ch <= "9" {
        raw.append(Character(advance()))
      }
    }
    if isFloat {
      guard let d = Double(raw) else {
        throw XCProjParserError.invalidNumber(raw, offset: startOffset)
      }
      return d
    } else {
      guard let i = Int64(raw) else {
        if let d = Double(raw) { return d }
        throw XCProjParserError.invalidNumber(raw, offset: startOffset)
      }
      return Int(i)
    }
  }

  private mutating func expectLiteral(_ literal: String) throws {
    let startOffset = index
    for expected in literal.unicodeScalars {
      guard let actual = peek(), actual == expected else {
        throw XCProjParserError.expectedToken(literal, offset: startOffset)
      }
      _ = advance()
    }
  }
}
