#if CROSS_SWIFTUI_ESSENTIALS || (!os(WASI) && !CROSS_SWIFTUI_HARMONY)
import CrossSwiftUIRuntime

extension Substring {
  public func trimmingCharacters(in set: CharacterSet) -> String {
    String(self).trimmingCharacters(in: set)
  }
}

extension String {
  public func rangeOfCharacter(from set: CharacterSet) -> Range<Index>? {
    let scalars = unicodeScalars
    guard let i = scalars.firstIndex(where: set.contains) else { return nil }
    return i..<scalars.index(after: i)
  }
}

#if os(Windows)
  import WinSDK
#elseif canImport(Glibc)
  import Glibc
#endif

extension String {
  public func caseInsensitiveCompare<T: StringProtocol>(_ other: T) -> ComparisonResult {
    let lhs = lowercased()
    let rhs = other.lowercased()
    return lhs == rhs ? .orderedSame : lhs < rhs ? .orderedAscending : .orderedDescending
  }

  public func localizedCaseInsensitiveCompare(_ other: String) -> ComparisonResult {
    #if os(Windows)
      let result = withCString(encodedAs: UTF16.self) { lhs in
        other.withCString(encodedAs: UTF16.self) { rhs in
          CompareStringW(GetUserDefaultLCID(), DWORD(NORM_IGNORECASE), lhs, -1, rhs, -1)
        }
      }
      if result == CSTR_EQUAL { return .orderedSame }
      if result == CSTR_LESS_THAN { return .orderedAscending }
      if result == CSTR_GREATER_THAN { return .orderedDescending }
    #elseif canImport(Glibc)
      let result = strcoll(lowercased(), other.lowercased())
      return result < 0 ? .orderedAscending : result > 0 ? .orderedDescending : .orderedSame
    #endif
    #if !canImport(Glibc)
      let lhs = lowercased(), rhs = other.lowercased()
      return lhs == rhs ? .orderedSame : lhs < rhs ? .orderedAscending : .orderedDescending
    #endif
  }
}
#endif
