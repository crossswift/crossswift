/// Fallback for projects and standalone executables without an explicit bundle ID.
package func defaultApplicationIdentifier(for name: String) -> String {
  var slug = name.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
  if slug.isEmpty { slug = "main" }
  if slug.first?.isNumber == true { slug = "a" + slug }
  return "dev.crossswift.app.\(slug)"
}
