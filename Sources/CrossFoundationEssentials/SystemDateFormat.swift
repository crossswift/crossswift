import struct CrossSwiftUIRuntime.Locale
import FoundationEssentials
#if os(Windows)
  import WinSDK
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Use the host's ICU date data without shipping a second copy of ICU with the app.
/// Each call owns its formatter. ICU formatters cannot be shared between threads.
struct SystemDateFormat: Sendable {
  private typealias Open = @convention(c) (
    Int32, Int32, UnsafePointer<CChar>?, UnsafePointer<UInt16>?, Int32,
    UnsafePointer<UInt16>?, Int32, UnsafeMutablePointer<Int32>
  ) -> OpaquePointer?
  private typealias Format = @convention(c) (
    OpaquePointer, Double, UnsafeMutablePointer<UInt16>, Int32,
    UnsafeMutableRawPointer?, UnsafeMutablePointer<Int32>
  ) -> Int32
  private typealias Close = @convention(c) (OpaquePointer) -> Void

  private let open: Open
  private let format: Format
  private let close: Close

  private init?(symbol: (String) -> UnsafeMutableRawPointer?) {
    guard let opener = symbol("udat_open"), let formatter = symbol("udat_format"),
      let closer = symbol("udat_close")
    else { return nil }
    open = unsafeBitCast(opener, to: Open.self)
    format = unsafeBitCast(formatter, to: Format.self)
    close = unsafeBitCast(closer, to: Close.self)
  }

  static let shared: Self? = {
    // Keep the successful handle loaded for the lifetime of these function pointers.
    #if os(Windows)
      guard let module = "icu.dll".withCString(encodedAs: UTF16.self, {
        LoadLibraryExW($0, nil, DWORD(LOAD_LIBRARY_SEARCH_SYSTEM32))
      }) else { return nil }
      return Self { name in
        guard let address = GetProcAddress(module, name) else { return nil }
        return unsafeBitCast(address, to: UnsafeMutableRawPointer.self)
      }
    #elseif os(Linux)
      // Runtime packages usually install only the versioned SONAME. The same
      // major version is appended to the exported C symbols by default.
      for major in (60...99).reversed() {
        guard let handle = dlopen("libicui18n.so.\(major)", RTLD_LAZY | RTLD_LOCAL) else { continue }
        if let api = Self(symbol: { dlsym(handle, "\($0)_\(major)") ?? dlsym(handle, $0) }) {
          return api
        }
        dlclose(handle)
      }
      return nil
    #else
      return nil
    #endif
  }()

  func string(from date: Date, locale: Locale?, timeZone: TimeZone?, pattern: String?) -> String? {
    let zone = Array((timeZone?.identifier ?? "").utf16)
    let template = Array((pattern ?? "").utf16)
    var status: Int32 = 0
    // UDAT_NONE, UDAT_MEDIUM and UDAT_PATTERN from the stable ICU C ABI.
    let formatter = zone.withUnsafeBufferPointer { zone in
      template.withUnsafeBufferPointer { template in
        func create(_ identifier: UnsafePointer<CChar>?) -> OpaquePointer? {
          open(pattern == nil ? -1 : -2, pattern == nil ? 2 : -2, identifier,
               zone.isEmpty ? nil : zone.baseAddress, Int32(zone.count),
               template.baseAddress, Int32(template.count), &status)
        }
        if let locale { return locale.identifier.withCString(create) }
        return create(nil)
      }
    }
    guard let formatter else { return nil }
    defer { close(formatter) }
    guard status <= 0 else { return nil }
    var buffer = [UInt16](repeating: 0, count: 128)
    while true {
      status = 0
      let count = format(formatter, date.timeIntervalSince1970 * 1000, &buffer,
                         Int32(buffer.count), nil, &status)
      if status == 15 && count > buffer.count { // U_BUFFER_OVERFLOW_ERROR
        buffer = [UInt16](repeating: 0, count: Int(count))
        continue
      }
      guard status <= 0, count >= 0 else { return nil }
      return String(decoding: buffer.prefix(Int(count)), as: UTF16.self)
    }
  }
}
