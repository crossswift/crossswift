import CrossSwiftUIRuntime
import Dispatch
import FoundationEssentials
#if os(Windows)
  import WinSDK
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

// Lightweight, zero-extra-DLL `URLSession` / `URLRequest` / `HTTPURLResponse` / `URLError`
// for `CROSS_SWIFTUI_ESSENTIALS` desktop builds. Loads the OS HTTP stack dynamically:
// - Windows: `winhttp.dll` from System32 (built-in TLS + system proxy)
// - Linux: `libcurl.so.4` / `libcurl.so` via `dlopen` (no shipped libcurl/OpenSSL)

public struct URLError: Error, Equatable, Hashable, Sendable {
  public enum Code: Int, Equatable, Hashable, Sendable {
    case unknown = -1
    case cancelled = -999
    case badURL = -1000
    case timedOut = -1001
    case unsupportedURL = -1002
    case cannotFindHost = -1003
    case cannotConnectToHost = -1004
    case networkConnectionLost = -1005
    case dnsLookupFailed = -1006
    case httpTooManyRedirects = -1007
    case resourceUnavailable = -1008
    case notConnectedToInternet = -1009
    case badServerResponse = -1011
    case cannotDecodeRawData = -1015
    case cannotDecodeContentData = -1016
    case cannotParseResponse = -1017
    case secureConnectionFailed = -1200
  }

  public let code: Code
  public let failingURL: URL?

  public init(_ code: Code, failingURL: URL? = nil) {
    self.code = code
    self.failingURL = failingURL
  }
}

public struct URLRequest: Equatable, Hashable, Sendable {
  public enum CachePolicy: UInt, Equatable, Hashable, Sendable {
    case useProtocolCachePolicy = 0
    case reloadIgnoringLocalCacheData = 1
    case returnCacheDataElseLoad = 2
    case returnCacheDataDontLoad = 3
  }

  public var url: URL?
  public var cachePolicy: CachePolicy
  public var timeoutInterval: TimeInterval
  public var httpMethod: String? = "GET"
  public var allHTTPHeaderFields: [String: String]? = nil
  public var httpBody: Data? = nil

  public init(
    url: URL,
    cachePolicy: CachePolicy = .useProtocolCachePolicy,
    timeoutInterval: TimeInterval = 60.0
  ) {
    self.url = url
    self.cachePolicy = cachePolicy
    self.timeoutInterval = timeoutInterval
  }

  public mutating func setValue(_ value: String?, forHTTPHeaderField field: String) {
    var headers = allHTTPHeaderFields ?? [:]
    headers.keys.filter { $0.lowercased() == field.lowercased() }.forEach { headers.removeValue(forKey: $0) }
    if let value { headers[field] = value }
    allHTTPHeaderFields = headers.isEmpty ? nil : headers
  }

  public mutating func addValue(_ value: String, forHTTPHeaderField field: String) {
    var headers = allHTTPHeaderFields ?? [:]
    if let existingKey = headers.keys.first(where: { $0.lowercased() == field.lowercased() }),
      let existing = headers[existingKey]
    {
      headers[existingKey] = "\(existing),\(value)"
    } else {
      headers[field] = value
    }
    allHTTPHeaderFields = headers
  }

  public func value(forHTTPHeaderField field: String) -> String? {
    allHTTPHeaderFields?.first(where: { $0.key.lowercased() == field.lowercased() })?.value
  }
}

open class URLResponse: @unchecked Sendable {
  public let url: URL?
  public let mimeType: String?
  public let expectedContentLength: Int64
  public let textEncodingName: String?

  public init(
    url: URL?,
    mimeType: String?,
    expectedContentLength: Int,
    textEncodingName: String?
  ) {
    self.url = url
    self.mimeType = mimeType
    self.expectedContentLength = Int64(expectedContentLength)
    self.textEncodingName = textEncodingName
  }
}

open class HTTPURLResponse: URLResponse, @unchecked Sendable {
  public let statusCode: Int
  public let allHeaderFields: [AnyHashable: Any]

  public init?(
    url: URL,
    statusCode: Int,
    httpVersion: String?,
    headerFields: [String: String]?
  ) {
    self.statusCode = statusCode
    var fields: [AnyHashable: Any] = [:]
    var mime: String? = nil
    var expectedLength = -1
    if let headerFields {
      for (k, v) in headerFields {
        fields[k] = v
        let lower = k.lowercased()
        if lower == "content-type" {
          mime = v.split(separator: ";", maxSplits: 1).first.map { String($0).trimmingCharacters(in: .whitespaces) }
        } else if lower == "content-length", let n = Int(v.trimmingCharacters(in: .whitespaces)) {
          expectedLength = n
        }
      }
    }
    self.allHeaderFields = fields
    super.init(url: url, mimeType: mime, expectedContentLength: expectedLength, textEncodingName: nil)
  }

  public func value(forHTTPHeaderField field: String) -> String? {
    let needle = field.lowercased()
    for (k, v) in allHeaderFields {
      if let key = k as? String, key.lowercased() == needle, let value = v as? String {
        return value
      }
    }
    return nil
  }
}

public final class URLSessionConfiguration: @unchecked Sendable {
  public var timeoutIntervalForRequest: TimeInterval = 60.0
  public var timeoutIntervalForResource: TimeInterval = 604_800.0
  public var httpAdditionalHeaders: [AnyHashable: Any]? = nil

  public static var `default`: URLSessionConfiguration { URLSessionConfiguration() }
  public static var ephemeral: URLSessionConfiguration { URLSessionConfiguration() }

  public init() {}
}

public final class URLSession: @unchecked Sendable {
  public static let shared = URLSession(configuration: .default)

  public let configuration: URLSessionConfiguration

  public init(configuration: URLSessionConfiguration = .default) {
    self.configuration = configuration
  }

  public func finishTasksAndInvalidate() {}
  public func invalidateAndCancel() {}

  public func data(from url: URL) async throws -> (Data, URLResponse) {
    try await data(for: URLRequest(url: url, timeoutInterval: configuration.timeoutIntervalForRequest))
  }

  public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
    guard let url = request.url else {
      throw URLError(.badURL)
    }
    let scheme = url.scheme?.lowercased() ?? ""
    guard scheme == "http" || scheme == "https" else {
      throw URLError(.unsupportedURL, failingURL: url)
    }
    var merged = request
    if let extra = configuration.httpAdditionalHeaders {
      for (k, v) in extra {
        if let key = k as? String, let val = v as? String, merged.value(forHTTPHeaderField: key) == nil {
          merged.setValue(val, forHTTPHeaderField: key)
        }
      }
    }
    let finalRequest = merged
    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let result = try _performHTTPRequest(finalRequest, url: url)
          continuation.resume(returning: result)
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }
}

// MARK: - Platform HTTP Backends

#if os(Windows)
private struct WinHTTPAPI: Sendable {
  typealias Open = @convention(c) (
    UnsafePointer<UInt16>?, DWORD, UnsafePointer<UInt16>?, UnsafePointer<UInt16>?, DWORD
  ) -> UnsafeMutableRawPointer?
  typealias SetTimeouts = @convention(c) (
    UnsafeMutableRawPointer?, Int32, Int32, Int32, Int32
  ) -> WindowsBool
  typealias Connect = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<UInt16>?, UInt16, DWORD
  ) -> UnsafeMutableRawPointer?
  typealias OpenRequest = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<UInt16>?, UnsafePointer<UInt16>?,
    UnsafePointer<UInt16>?, UnsafePointer<UInt16>?, UnsafePointer<UnsafePointer<UInt16>?>?, DWORD
  ) -> UnsafeMutableRawPointer?
  typealias AddRequestHeaders = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<UInt16>?, DWORD, DWORD
  ) -> WindowsBool
  typealias SendRequest = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<UInt16>?, DWORD,
    UnsafeMutableRawPointer?, DWORD, DWORD, UInt
  ) -> WindowsBool
  typealias ReceiveResponse = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
  ) -> WindowsBool
  typealias QueryHeaders = @convention(c) (
    UnsafeMutableRawPointer?, DWORD, UnsafePointer<UInt16>?,
    UnsafeMutableRawPointer?, UnsafeMutablePointer<DWORD>?, UnsafeMutablePointer<DWORD>?
  ) -> WindowsBool
  typealias QueryDataAvailable = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutablePointer<DWORD>?
  ) -> WindowsBool
  typealias ReadData = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, DWORD, UnsafeMutablePointer<DWORD>?
  ) -> WindowsBool
  typealias CloseHandle = @convention(c) (UnsafeMutableRawPointer?) -> WindowsBool

  let open: Open
  let setTimeouts: SetTimeouts
  let connect: Connect
  let openRequest: OpenRequest
  let addRequestHeaders: AddRequestHeaders
  let sendRequest: SendRequest
  let receiveResponse: ReceiveResponse
  let queryHeaders: QueryHeaders
  let queryDataAvailable: QueryDataAvailable
  let readData: ReadData
  let closeHandle: CloseHandle

  static let shared: Self? = {
    guard let module = "winhttp.dll".withCString(encodedAs: UTF16.self, {
      LoadLibraryExW($0, nil, DWORD(LOAD_LIBRARY_SEARCH_SYSTEM32))
    }) else { return nil }
    func sym<T>(_ name: String, as _: T.Type) -> T? {
      guard let addr = GetProcAddress(module, name) else { return nil }
      return unsafeBitCast(addr, to: T.self)
    }
    guard let open = sym("WinHttpOpen", as: Open.self),
      let setTimeouts = sym("WinHttpSetTimeouts", as: SetTimeouts.self),
      let connect = sym("WinHttpConnect", as: Connect.self),
      let openRequest = sym("WinHttpOpenRequest", as: OpenRequest.self),
      let addRequestHeaders = sym("WinHttpAddRequestHeaders", as: AddRequestHeaders.self),
      let sendRequest = sym("WinHttpSendRequest", as: SendRequest.self),
      let receiveResponse = sym("WinHttpReceiveResponse", as: ReceiveResponse.self),
      let queryHeaders = sym("WinHttpQueryHeaders", as: QueryHeaders.self),
      let queryDataAvailable = sym("WinHttpQueryDataAvailable", as: QueryDataAvailable.self),
      let readData = sym("WinHttpReadData", as: ReadData.self),
      let closeHandle = sym("WinHttpCloseHandle", as: CloseHandle.self)
    else { return nil }
    return Self(
      open: open, setTimeouts: setTimeouts, connect: connect, openRequest: openRequest,
      addRequestHeaders: addRequestHeaders, sendRequest: sendRequest,
      receiveResponse: receiveResponse, queryHeaders: queryHeaders,
      queryDataAvailable: queryDataAvailable, readData: readData, closeHandle: closeHandle
    )
  }()
}

private func _mapWinHTTPError(_ code: DWORD, url: URL) -> URLError {
  switch code {
  case 12002: return URLError(.timedOut, failingURL: url)
  case 12007: return URLError(.cannotFindHost, failingURL: url)
  case 12029: return URLError(.cannotConnectToHost, failingURL: url)
  case 12030: return URLError(.networkConnectionLost, failingURL: url)
  case 12152: return URLError(.badServerResponse, failingURL: url)
  case 12156: return URLError(.httpTooManyRedirects, failingURL: url)
  case 12175, 12037, 12038, 12044, 12045: return URLError(.secureConnectionFailed, failingURL: url)
  default: return URLError(.unknown, failingURL: url)
  }
}

private func _performHTTPRequest(_ request: URLRequest, url: URL) throws -> (Data, URLResponse) {
  guard let api = WinHTTPAPI.shared else {
    throw URLError(.resourceUnavailable, failingURL: url)
  }
  guard let host = url.host, !host.isEmpty else {
    throw URLError(.badURL, failingURL: url)
  }
  let isHTTPS = url.scheme?.lowercased() == "https"
  let port = UInt16(url.port ?? (isHTTPS ? 443 : 80))
  var targetPath = url.path.isEmpty ? "/" : url.path
  if let query = url.query, !query.isEmpty {
    targetPath += "?\(query)"
  }
  let method = (request.httpMethod ?? "GET").uppercased()
  let userAgent = request.value(forHTTPHeaderField: "User-Agent") ?? "CrossSwift/1.0"

  let session = userAgent.withCString(encodedAs: UTF16.self) { ua in
    api.open(ua, 4, nil, nil, 0) ?? api.open(ua, 0, nil, nil, 0)
  }
  guard let session else {
    throw _mapWinHTTPError(GetLastError(), url: url)
  }
  defer { _ = api.closeHandle(session) }

  let timeoutMs = Int32(max(1000, min(Int(request.timeoutInterval * 1000), Int(Int32.max))))
  _ = api.setTimeouts(session, timeoutMs, timeoutMs, timeoutMs, timeoutMs)

  let connection = host.withCString(encodedAs: UTF16.self) { h in
    api.connect(session, h, port, 0)
  }
  guard let connection else {
    throw _mapWinHTTPError(GetLastError(), url: url)
  }
  defer { _ = api.closeHandle(connection) }

  let flags: DWORD = isHTTPS ? 0x0080_0000 : 0
  let reqHandle = method.withCString(encodedAs: UTF16.self) { m in
    targetPath.withCString(encodedAs: UTF16.self) { p in
      api.openRequest(connection, m, p, nil, nil, nil, flags)
    }
  }
  guard let reqHandle else {
    throw _mapWinHTTPError(GetLastError(), url: url)
  }
  defer { _ = api.closeHandle(reqHandle) }

  if let headers = request.allHTTPHeaderFields {
    for (k, v) in headers {
      let line = "\(k): \(v)\r\n"
      _ = line.withCString(encodedAs: UTF16.self) { ptr in
        api.addRequestHeaders(reqHandle, ptr, DWORD(bitPattern: -1), 0xA000_0000)
      }
    }
  }

  let bodyBytes = Array(request.httpBody ?? Data())
  let sent: Bool = bodyBytes.withUnsafeBytes { raw in
    let ptr = raw.baseAddress.map { UnsafeMutableRawPointer(mutating: $0) }
    let len = DWORD(bodyBytes.count)
    return api.sendRequest(reqHandle, nil, 0, ptr, len, len, 0).boolValue
  }
  guard sent else {
    throw _mapWinHTTPError(GetLastError(), url: url)
  }

  guard api.receiveResponse(reqHandle, nil).boolValue else {
    throw _mapWinHTTPError(GetLastError(), url: url)
  }

  var statusCode: DWORD = 0
  var statusSize = DWORD(MemoryLayout<DWORD>.size)
  let gotStatus = withUnsafeMutablePointer(to: &statusCode) { ptr in
    api.queryHeaders(reqHandle, 19 | 0x2000_0000, nil, ptr, &statusSize, nil).boolValue
  }
  guard gotStatus else {
    throw URLError(.badServerResponse, failingURL: url)
  }

  var headerFields: [String: String] = [:]
  var rawSize: DWORD = 0
  _ = api.queryHeaders(reqHandle, 22, nil, nil, &rawSize, nil)
  if rawSize > 0 {
    var headerBuf = [UInt16](repeating: 0, count: Int(rawSize) / 2 + 1)
    let ok = headerBuf.withUnsafeMutableBytes { buf in
      api.queryHeaders(reqHandle, 22, nil, buf.baseAddress, &rawSize, nil).boolValue
    }
    if ok {
      let rawText = String(decoding: headerBuf.prefix(Int(rawSize) / 2), as: UTF16.self)
      for line in rawText.split(whereSeparator: { $0 == "\r" || $0 == "\n" }) {
        guard let colon = line.firstIndex(of: ":") else { continue }
        let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { headerFields[name] = value }
      }
    }
  }

  var responseData = Data()
  while true {
    var available: DWORD = 0
    guard api.queryDataAvailable(reqHandle, &available).boolValue else {
      throw _mapWinHTTPError(GetLastError(), url: url)
    }
    if available == 0 { break }
    var chunk = [UInt8](repeating: 0, count: Int(available))
    var bytesRead: DWORD = 0
    let readOK = chunk.withUnsafeMutableBytes { buf in
      api.readData(reqHandle, buf.baseAddress, available, &bytesRead).boolValue
    }
    guard readOK else {
      throw _mapWinHTTPError(GetLastError(), url: url)
    }
    if bytesRead == 0 { break }
    responseData.append(contentsOf: chunk.prefix(Int(bytesRead)))
  }

  guard let response = HTTPURLResponse(
    url: url,
    statusCode: Int(statusCode),
    httpVersion: "HTTP/1.1",
    headerFields: headerFields
  ) else {
    throw URLError(.badServerResponse, failingURL: url)
  }
  return (responseData, response)
}

#elseif os(Linux)
private struct CurlAPI: Sendable {
  typealias EasyInit = @convention(c) () -> OpaquePointer?
  typealias EasySetOptLong = @convention(c) (OpaquePointer, Int32, Int) -> Int32
  typealias EasySetOptPtr = @convention(c) (OpaquePointer, Int32, UnsafeRawPointer?) -> Int32
  typealias EasyPerform = @convention(c) (OpaquePointer) -> Int32
  typealias EasyGetInfoLong = @convention(c) (OpaquePointer, Int32, UnsafeMutablePointer<Int>) -> Int32
  typealias EasyCleanup = @convention(c) (OpaquePointer) -> Void
  typealias SListAppend = @convention(c) (OpaquePointer?, UnsafePointer<CChar>) -> OpaquePointer?
  typealias SListFreeAll = @convention(c) (OpaquePointer?) -> Void

  let easyInit: EasyInit
  let setOptLong: EasySetOptLong
  let setOptPtr: EasySetOptPtr
  let perform: EasyPerform
  let getInfoLong: EasyGetInfoLong
  let cleanup: EasyCleanup
  let slistAppend: SListAppend
  let slistFreeAll: SListFreeAll

  static let shared: Self? = {
    for name in ["libcurl.so.4", "libcurl.so", "libcurl-gnutls.so.4"] {
      guard let handle = dlopen(name, RTLD_LAZY | RTLD_LOCAL) else { continue }
      guard let initSym = dlsym(handle, "curl_easy_init"),
        let setOptSym = dlsym(handle, "curl_easy_setopt"),
        let performSym = dlsym(handle, "curl_easy_perform"),
        let getInfoSym = dlsym(handle, "curl_easy_getinfo"),
        let cleanupSym = dlsym(handle, "curl_easy_cleanup"),
        let slistAppendSym = dlsym(handle, "curl_slist_append"),
        let slistFreeSym = dlsym(handle, "curl_slist_free_all")
      else {
        dlclose(handle)
        continue
      }
      return Self(
        easyInit: unsafeBitCast(initSym, to: EasyInit.self),
        setOptLong: unsafeBitCast(setOptSym, to: EasySetOptLong.self),
        setOptPtr: unsafeBitCast(setOptSym, to: EasySetOptPtr.self),
        perform: unsafeBitCast(performSym, to: EasyPerform.self),
        getInfoLong: unsafeBitCast(getInfoSym, to: EasyGetInfoLong.self),
        cleanup: unsafeBitCast(cleanupSym, to: EasyCleanup.self),
        slistAppend: unsafeBitCast(slistAppendSym, to: SListAppend.self),
        slistFreeAll: unsafeBitCast(slistFreeSym, to: SListFreeAll.self)
      )
    }
    return nil
  }()
}

private final class _CurlBufferBox {
  var body = Data()
  var headers: [String: String] = [:]
}

private let _curlWriteCallback: @convention(c) (
  UnsafeMutableRawPointer?, Int, Int, UnsafeMutableRawPointer?
) -> Int = { ptr, size, nmemb, userdata in
  let total = size * nmemb
  guard let ptr, let userdata, total > 0 else { return total }
  let box = Unmanaged<_CurlBufferBox>.fromOpaque(userdata).takeUnretainedValue()
  box.body.append(ptr.assumingMemoryBound(to: UInt8.self), count: total)
  return total
}

private let _curlHeaderCallback: @convention(c) (
  UnsafeMutableRawPointer?, Int, Int, UnsafeMutableRawPointer?
) -> Int = { ptr, size, nmemb, userdata in
  let total = size * nmemb
  guard let ptr, let userdata, total > 0 else { return total }
  let box = Unmanaged<_CurlBufferBox>.fromOpaque(userdata).takeUnretainedValue()
  let bytes = UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: UInt8.self), count: total)
  if let line = String(bytes: bytes, encoding: .utf8) {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("HTTP/") {
      box.headers.removeAll()
    } else if let colon = trimmed.firstIndex(of: ":") {
      let name = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
      let value = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
      if !name.isEmpty { box.headers[name] = value }
    }
  }
  return total
}

private func _mapCurlError(_ code: Int32, url: URL) -> URLError {
  switch code {
  case 6: return URLError(.cannotFindHost, failingURL: url)
  case 7: return URLError(.cannotConnectToHost, failingURL: url)
  case 28: return URLError(.timedOut, failingURL: url)
  case 35, 51, 58, 59, 60: return URLError(.secureConnectionFailed, failingURL: url)
  case 47: return URLError(.httpTooManyRedirects, failingURL: url)
  default: return URLError(.unknown, failingURL: url)
  }
}

private func _performHTTPRequest(_ request: URLRequest, url: URL) throws -> (Data, URLResponse) {
  guard let api = CurlAPI.shared, let curl = api.easyInit() else {
    throw URLError(.resourceUnavailable, failingURL: url)
  }
  defer { api.cleanup(curl) }

  let box = _CurlBufferBox()
  let timeoutMs = max(1000, Int(request.timeoutInterval * 1000))
  _ = api.setOptLong(curl, 52, 1)         // CURLOPT_FOLLOWLOCATION
  _ = api.setOptLong(curl, 68, 10)        // CURLOPT_MAXREDIRS
  _ = api.setOptLong(curl, 99, 1)         // CURLOPT_NOSIGNAL
  _ = api.setOptLong(curl, 155, timeoutMs) // CURLOPT_TIMEOUT_MS
  _ = api.setOptLong(curl, 156, timeoutMs) // CURLOPT_CONNECTTIMEOUT_MS

  url.absoluteString.withCString { cURL in
    _ = api.setOptPtr(curl, 10002, cURL)  // CURLOPT_URL
  }

  let method = (request.httpMethod ?? "GET").uppercased()
  if method != "GET" {
    method.withCString { cMethod in
      _ = api.setOptPtr(curl, 10036, cMethod) // CURLOPT_CUSTOMREQUEST
    }
  }

  var slist: OpaquePointer? = nil
  if let headers = request.allHTTPHeaderFields {
    for (k, v) in headers {
      "\(k): \(v)".withCString { cLine in
        slist = api.slistAppend(slist, cLine)
      }
    }
    if let slist {
      _ = api.setOptPtr(curl, 10023, UnsafeRawPointer(slist)) // CURLOPT_HTTPHEADER
    }
  }
  defer {
    if let slist { api.slistFreeAll(slist) }
  }

  let writePtr = unsafeBitCast(_curlWriteCallback, to: UnsafeRawPointer.self)
  let headerPtr = unsafeBitCast(_curlHeaderCallback, to: UnsafeRawPointer.self)
  let userdata = Unmanaged.passUnretained(box).toOpaque()
  _ = api.setOptPtr(curl, 20011, writePtr)  // CURLOPT_WRITEFUNCTION
  _ = api.setOptPtr(curl, 10001, userdata)  // CURLOPT_WRITEDATA
  _ = api.setOptPtr(curl, 20079, headerPtr) // CURLOPT_HEADERFUNCTION
  _ = api.setOptPtr(curl, 10029, userdata)  // CURLOPT_HEADERDATA

  let bodyBytes = Array(request.httpBody ?? Data())
  let resultCode: Int32 = withExtendedLifetime(box) {
    if !bodyBytes.isEmpty {
      return bodyBytes.withUnsafeBytes { raw in
        _ = api.setOptLong(curl, 60, bodyBytes.count) // CURLOPT_POSTFIELDSIZE
        _ = api.setOptPtr(curl, 10015, raw.baseAddress) // CURLOPT_POSTFIELDS
        return api.perform(curl)
      }
    }
    return api.perform(curl)
  }
  guard resultCode == 0 else {
    throw _mapCurlError(resultCode, url: url)
  }

  var statusCode = 0
  _ = api.getInfoLong(curl, 0x0020_0002, &statusCode) // CURLINFO_RESPONSE_CODE
  guard let response = HTTPURLResponse(
    url: url,
    statusCode: statusCode,
    httpVersion: "HTTP/1.1",
    headerFields: box.headers
  ) else {
    throw URLError(.badServerResponse, failingURL: url)
  }
  return (box.body, response)
}

#else
private func _performHTTPRequest(_ request: URLRequest, url: URL) throws -> (Data, URLResponse) {
  throw URLError(.resourceUnavailable, failingURL: url)
}
#endif
