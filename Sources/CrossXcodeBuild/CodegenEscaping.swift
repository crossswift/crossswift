import Foundation

/// Authoritative string-escaping utilities for generated build manifests,
/// resource scripts, Swift/Kotlin/Groovy/JSON sources, and HTML/XML files.
public enum CodegenEscaping {
  public static func xml(_ value: String) -> String {
    value
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&apos;")
  }

  public static func html(_ value: String) -> String {
    value
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
  }

  public static func doubleQuoted(_ value: String) -> String {
    value
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
  }

  public static func singleQuoted(_ value: String) -> String {
    value
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "'", with: "\\'")
  }

  /// Escapes a string for embedding inside a Windows `.rc` double-quoted literal.
  /// Windows RC uses doubled quotes (`""`) for literal `"` rather than `\"`.
  public static func windowsRC(_ value: String) -> String {
    var out = ""
    out.reserveCapacity(value.count)
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\\": out.append("\\\\")
      case "\"": out.append("\"\"")
      case "\n": out.append("\\n")
      case "\r": out.append("\\r")
      case "\t": out.append("\\t")
      default:
        if scalar.value < 0x20 {
          out.append(String(format: "\\x%02x", scalar.value))
        } else {
          out.append(Character(scalar))
        }
      }
    }
    return out
  }

  /// Escapes a string for embedding inside a Kotlin double-quoted string literal,
  /// neutralizing `$` template interpolation as well as newlines and control characters.
  public static func kotlinString(_ value: String) -> String {
    var out = ""
    out.reserveCapacity(value.count)
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\\": out.append("\\\\")
      case "\"": out.append("\\\"")
      case "$": out.append("\\$")
      case "\n": out.append("\\n")
      case "\r": out.append("\\r")
      case "\t": out.append("\\t")
      default:
        if scalar.value < 0x20 {
          out.append(String(format: "\\u%04x", scalar.value))
        } else {
          out.append(Character(scalar))
        }
      }
    }
    return out
  }

  /// Escapes a string for embedding inside a Swift double-quoted string literal.
  /// Escaping `\` to `\\` also neutralizes `\(...)` string interpolation.
  public static func swiftString(_ value: String) -> String {
    var out = ""
    out.reserveCapacity(value.count)
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\\": out.append("\\\\")
      case "\"": out.append("\\\"")
      case "\n": out.append("\\n")
      case "\r": out.append("\\r")
      case "\t": out.append("\\t")
      case "\0": out.append("\\0")
      default:
        if scalar.value < 0x20 {
          out.append(String(format: "\\u{%x}", scalar.value))
        } else {
          out.append(Character(scalar))
        }
      }
    }
    return out
  }

  /// Wraps `value` in double quotes escaped as a valid Swift string literal.
  public static func swiftStringLiteral(_ value: String) -> String {
    "\"\(swiftString(value))\""
  }

  /// Escapes a string for embedding inside a Groovy single-quoted literal (`'...'`),
  /// where `$` is literal and `\'`, `\\`, `\n`, `\r`, `\t` must be escaped.
  public static func groovySingleQuoted(_ value: String) -> String {
    var out = ""
    out.reserveCapacity(value.count)
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\\": out.append("\\\\")
      case "'": out.append("\\'")
      case "\n": out.append("\\n")
      case "\r": out.append("\\r")
      case "\t": out.append("\\t")
      default:
        if scalar.value < 0x20 {
          out.append(String(format: "\\u%04x", scalar.value))
        } else {
          out.append(Character(scalar))
        }
      }
    }
    return out
  }

  /// Escapes a string for embedding inside a Groovy double-quoted GString (`"..."`),
  /// neutralizing `$` interpolation as well as quotes and line breaks.
  public static func groovyDoubleQuoted(_ value: String) -> String {
    kotlinString(value)
  }

  public static func json(_ value: String) -> String {
    var out = ""
    out.reserveCapacity(value.count)
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\\": out.append("\\\\")
      case "\"": out.append("\\\"")
      case "\n": out.append("\\n")
      case "\r": out.append("\\r")
      case "\t": out.append("\\t")
      case "\u{08}": out.append("\\b")
      case "\u{0C}": out.append("\\f")
      default:
        if scalar.value < 0x20 {
          out.append(String(format: "\\u%04x", scalar.value))
        } else {
          out.append(Character(scalar))
        }
      }
    }
    return out
  }
}
