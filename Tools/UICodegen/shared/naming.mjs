const SWIFT_KEYWORDS = new Set([
  'switch', 'default', 'repeat', 'class', 'struct', 'enum', 'func', 'let', 'var',
  'in', 'for', 'while', 'if', 'else', 'return', 'case', 'break', 'continue',
  'protocol', 'extension', 'import', 'init', 'self', 'Self', 'true', 'false', 'nil',
  'as', 'is', 'try', 'throw', 'throws', 'rethrows', 'do', 'catch', 'where', 'guard',
  'defer', 'typealias', 'associatedtype', 'operator', 'static', 'public', 'private',
  'internal', 'fileprivate', 'open',
])

export function swiftIdent(name) {
  return SWIFT_KEYWORDS.has(name) ? `\`${name}\`` : name
}

export function toScreamingSnake(name) {
  return name.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase()
}
