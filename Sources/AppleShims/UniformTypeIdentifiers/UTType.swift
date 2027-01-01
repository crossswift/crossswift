@_exported import struct CrossSwiftUIRuntime.UTType
#if !CROSS_SWIFTUI_ESSENTIALS
  import Foundation
#endif

#if !os(macOS) && !CROSS_SWIFTUI_ESSENTIALS
  extension URLResourceKey {
    public static let contentTypeKey = URLResourceKey("NSURLContentTypeKey")
  }

  extension URLResourceValues {
    public var contentType: UTType? { nil }
  }
#endif
