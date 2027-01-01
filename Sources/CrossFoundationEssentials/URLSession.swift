import CrossSwiftUIRuntime
#if canImport(Dispatch)
  import Dispatch
#endif
import FoundationEssentials
#if os(WASI) && canImport(JavaScriptKit)
  import JavaScriptKit
  #if canImport(JavaScriptEventLoop)
    import JavaScriptEventLoop
  #endif
#endif
#if os(Windows)
  import WinSDK
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

// Lightweight, zero-extra-DLL `URLSession` / `URLRequest` / `HTTPURLResponse` / `URLError`
// for `CROSS_SWIFTUI_ESSENTIALS` builds across platforms:
// - Windows: `winhttp.dll` from System32 (built-in TLS + system proxy)
// - Linux: `libcurl.so.4` / `libcurl.so` via `dlopen` (no shipped libcurl/OpenSSL)
// - WASI Web: browser `fetch()` via JavaScriptKit (`AbortController` timeout + headers/body)
// - HarmonyOS: `@ohos.net.http` via C/NAPI bridge (`harmony_http_request`) with `libcurl` fallback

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
    var textEncoding: String? = nil
    var expectedLength = -1
    if let headerFields {
      for (k, v) in headerFields {
        fields[k] = v
        let lower = k.lowercased()
        if lower == "content-type" {
          let parts = v.split(separator: ";")
          mime = parts.first.map { String($0).trimmingCharacters(in: .whitespaces) }
          for param in parts.dropFirst() {
            let trimmed = String(param).trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("charset=") {
              let charset = String(trimmed.dropFirst("charset=".count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
              if !charset.isEmpty {
                textEncoding = charset
              }
            }
          }
        } else if lower == "content-length", let n = Int(v.trimmingCharacters(in: .whitespaces)) {
          expectedLength = n
        }
      }
    }
    self.allHeaderFields = fields
    super.init(url: url, mimeType: mime, expectedContentLength: expectedLength, textEncodingName: textEncoding)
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
    #if os(WASI)
      return try await _performWASIHTTPRequest(finalRequest, url: url)
    #elseif canImport(Dispatch)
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
    #else
      return try _performHTTPRequest(finalRequest, url: url)
    #endif
  }
}

// MARK: - Shared HTTP Header & Error Mapping Helpers

internal func _encodeHTTPHeadersJSON(_ headers: [String: String]?) -> String {
  guard let headers, !headers.isEmpty,
        let data = try? JSONEncoder().encode(headers),
        let text = String(data: data, encoding: .utf8)
  else {
    return "{}"
  }
  return text
}

private enum _JSONHeaderValue: Decodable {
  case string(String)
  case array([String])
  case int(Int)
  case double(Double)
  case bool(Bool)
  case null

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let str = try? container.decode(String.self) {
      self = .string(str)
    } else if let list = try? container.decode([String].self) {
      self = .array(list)
    } else if let b = try? container.decode(Bool.self) {
      self = .bool(b)
    } else if let i = try? container.decode(Int.self) {
      self = .int(i)
    } else if let d = try? container.decode(Double.self) {
      self = .double(d)
    } else {
      self = .null
    }
  }

  var headerString: String? {
    switch self {
    case .string(let s): return s
    case .array(let list): return list.joined(separator: ", ")
    case .int(let i): return String(i)
    case .double(let d): return String(d)
    case .bool(let b): return b ? "true" : "false"
    case .null: return nil
    }
  }
}

internal func _decodeHTTPHeadersJSON(_ rawJSON: String) -> [String: String] {
  guard let data = rawJSON.data(using: .utf8),
        let obj = try? JSONDecoder().decode([String: _JSONHeaderValue].self, from: data)
  else {
    return [:]
  }
  var result: [String: String] = [:]
  for (key, value) in obj {
    if let text = value.headerString {
      result[key] = text
    }
  }
  return result
}

internal func _mapHarmonyHTTPError(_ code: Int32, url: URL) -> URLError {
  // HarmonyOS `@ohos.net.http` error codes use base 2300000 + curl error code.
  switch code {
  case 2300001: return URLError(.unsupportedURL, failingURL: url)
  case 2300003: return URLError(.badURL, failingURL: url)
  case 2300006: return URLError(.cannotFindHost, failingURL: url)
  case 2300007: return URLError(.cannotConnectToHost, failingURL: url)
  case 2300018, 2300023: return URLError(.cannotDecodeRawData, failingURL: url)
  case 2300028: return URLError(.timedOut, failingURL: url)
  case 2300035, 2300051, 2300058, 2300059, 2300060, 2300077:
    return URLError(.secureConnectionFailed, failingURL: url)
  case 2300042: return URLError(.cancelled, failingURL: url)
  case 2300047: return URLError(.httpTooManyRedirects, failingURL: url)
  case 2300052, 2300056: return URLError(.networkConnectionLost, failingURL: url)
  case -1: return URLError(.resourceUnavailable, failingURL: url)
  case -2: return URLError(.badURL, failingURL: url)
  default: return URLError(.unknown, failingURL: url)
  }
}

internal func _mapWASIFetchError(
  name: String?,
  message: String?,
  timedOut: Bool,
  cancelled: Bool,
  url: URL
) -> URLError {
  if timedOut {
    return URLError(.timedOut, failingURL: url)
  }
  if cancelled {
    return URLError(.cancelled, failingURL: url)
  }
  let normalizedName = (name ?? "").lowercased()
  let normalizedMessage = (message ?? "").lowercased()
  if normalizedName == "timeouterror" || normalizedMessage.contains("timed out") || normalizedMessage.contains("timeout") {
    return URLError(.timedOut, failingURL: url)
  }
  if normalizedName == "aborterror" || normalizedMessage.contains("aborted") {
    return URLError(.cancelled, failingURL: url)
  }
  if normalizedName == "typeerror" {
    return URLError(.cannotConnectToHost, failingURL: url)
  }
  return URLError(.unknown, failingURL: url)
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

#elseif os(WASI)
#if canImport(JavaScriptKit) && canImport(JavaScriptEventLoop)
private final class _WASIFetchCancelState: @unchecked Sendable {
  var timedOut = false
  var cancelled = false
  let abortController: JSObject?

  init(abortController: JSObject?) {
    self.abortController = abortController
  }

  func cancelFromTask() {
    cancelled = true
    _ = abortController?.abort?()
  }

  func cancelFromTimeout() {
    timedOut = true
    _ = abortController?.abort?()
  }
}

private func _extractJSErrorDetails(_ error: Error) -> (name: String?, message: String?) {
  if let jsException = error as? JSException {
    let val = jsException.thrownValue
    if let obj = val.object {
      return (obj.name.string, obj.message.string)
    }
    return (nil, val.string)
  }
  return (nil, String(describing: error))
}

private func _performWASIHTTPRequest(_ request: URLRequest, url: URL) async throws -> (Data, URLResponse) {
  guard let fetchFn = JSObject.global.fetch.function else {
    throw URLError(.resourceUnavailable, failingURL: url)
  }
  guard let objectCtor = JSObject.global.Object.function else {
    throw URLError(.resourceUnavailable, failingURL: url)
  }

  let method = (request.httpMethod ?? "GET").uppercased()
  let initDict = objectCtor.new()
  initDict.method = .string(method)

  switch request.cachePolicy {
  case .useProtocolCachePolicy:
    break
  case .reloadIgnoringLocalCacheData:
    initDict.cache = .string("no-store")
  case .returnCacheDataElseLoad:
    initDict.cache = .string("force-cache")
  case .returnCacheDataDontLoad:
    initDict.cache = .string("only-if-cached")
  }

  if let headers = request.allHTTPHeaderFields, !headers.isEmpty {
    if let headersCtor = JSObject.global.Headers.function {
      let jsHeaders = headersCtor.new()
      for (k, v) in headers {
        _ = jsHeaders.set?(k, v)
      }
      initDict.headers = .object(jsHeaders)
    } else {
      let jsHeaders = objectCtor.new()
      for (k, v) in headers {
        jsHeaders[k] = .string(v)
      }
      initDict.headers = .object(jsHeaders)
    }
  }

  if method != "GET", method != "HEAD", let body = request.httpBody, !body.isEmpty {
    let bodyArray = JSTypedArray<UInt8>(Array(body))
    initDict.body = .object(bodyArray.jsObject)
  }

  let abortController = JSObject.global.AbortController.function?.new()
  if let abortController {
    initDict.signal = abortController.signal
  }
  let cancelState = _WASIFetchCancelState(abortController: abortController)

  var timerID: JSValue? = nil
  var timerClosure: JSClosure? = nil
  if abortController != nil,
     request.timeoutInterval.isFinite,
     request.timeoutInterval > 0,
     let setTimeoutFn = JSObject.global.setTimeout.function
  {
    let timeoutMs = max(1, Int((request.timeoutInterval * 1000.0).rounded()))
    let closure = JSClosure { _ in
      cancelState.cancelFromTimeout()
      return .undefined
    }
    timerClosure = closure
    timerID = setTimeoutFn(closure, timeoutMs)
  }
  defer {
    if let timerID, let clearTimeoutFn = JSObject.global.clearTimeout.function {
      _ = clearTimeoutFn(timerID)
    }
    _ = timerClosure
  }

  if Task.isCancelled {
    throw URLError(.cancelled, failingURL: url)
  }

  do {
    return try await withTaskCancellationHandler {
      let promiseValue = fetchFn(url.absoluteString, initDict)
      guard let fetchPromise = JSPromise(from: promiseValue) else {
        throw URLError(.badServerResponse, failingURL: url)
      }
      let responseValue = try await fetchPromise.value
      guard let responseObj = responseValue.object else {
        throw URLError(.badServerResponse, failingURL: url)
      }

      let statusCode = Int(responseObj.status.number ?? 200)
      let responseURL = responseObj.url.string.flatMap { URL(string: $0) } ?? url

      var headerFields: [String: String] = [:]
      if let headersObj = responseObj.headers.object {
        let collectHeader = JSClosure { args in
          if args.count >= 2,
             let value = args[0].string,
             let name = args[1].string,
             !name.isEmpty
          {
            headerFields[name] = value
          }
          return .undefined
        }
        _ = headersObj.forEach?(collectHeader)
      }

      guard let arrayBufferFn = responseObj.arrayBuffer.function else {
        throw URLError(.cannotDecodeRawData, failingURL: responseURL)
      }
      let bufferPromiseValue = arrayBufferFn.callAsFunction(this: responseObj)
      guard let bufferPromise = JSPromise(from: bufferPromiseValue) else {
        throw URLError(.cannotDecodeRawData, failingURL: responseURL)
      }
      let arrayBuffer = try await bufferPromise.value

      let responseData: Data
      if let uint8Ctor = JSObject.global.Uint8Array.function {
        let viewObj = uint8Ctor.new(arrayBuffer)
        let typed = JSTypedArray<UInt8>(unsafelyWrapping: viewObj)
        let count = typed.lengthInBytes
        if count > 0 {
          var bytes = [UInt8](repeating: 0, count: count)
          typed.withUnsafeBytes { raw in
            let copyCount = min(count, raw.count)
            for idx in 0..<copyCount {
              bytes[idx] = raw[idx]
            }
          }
          responseData = Data(bytes)
        } else {
          responseData = Data()
        }
      } else {
        responseData = Data()
      }

      guard let httpResponse = HTTPURLResponse(
        url: responseURL,
        statusCode: statusCode,
        httpVersion: "HTTP/1.1",
        headerFields: headerFields
      ) else {
        throw URLError(.badServerResponse, failingURL: responseURL)
      }
      return (responseData, httpResponse)
    } onCancel: {
      cancelState.cancelFromTask()
    }
  } catch let urlError as URLError {
    throw urlError
  } catch {
    let details = _extractJSErrorDetails(error)
    throw _mapWASIFetchError(
      name: details.name,
      message: details.message,
      timedOut: cancelState.timedOut,
      cancelled: cancelState.cancelled || Task.isCancelled,
      url: url
    )
  }
}
#else
private func _performWASIHTTPRequest(_ request: URLRequest, url: URL) async throws -> (Data, URLResponse) {
  throw URLError(.resourceUnavailable, failingURL: url)
}
#endif

#elseif CROSS_SWIFTUI_HARMONY || os(OpenHarmony)
private struct HarmonyHTTPBridgeAPI: Sendable {
  typealias PerformRequest = @convention(c) (
    UnsafePointer<CChar>?,                    // method
    UnsafePointer<CChar>?,                    // url
    UnsafePointer<CChar>?,                    // headersJson
    UnsafePointer<UInt8>?,                    // bodyData
    Int,                                      // bodyLength
    Int32,                                    // timeoutMs
    UnsafeMutablePointer<Int32>?,             // statusCodeOut
    UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,  // responseHeadersJsonOut
    UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,  // responseBodyOut
    UnsafeMutablePointer<Int>?                // responseBodyLengthOut
  ) -> Int32

  typealias FreeResponse = @convention(c) (
    UnsafeMutablePointer<CChar>?,
    UnsafeMutablePointer<UInt8>?
  ) -> Void

  let performRequest: PerformRequest
  let freeResponse: FreeResponse?

  static let shared: Self? = {
    let mainHandle = dlopen(nil, RTLD_LAZY)
    guard let reqSym = dlsym(mainHandle, "harmony_http_request") else {
      return nil
    }
    let freeSym = dlsym(mainHandle, "harmony_http_free_response")
    return Self(
      performRequest: unsafeBitCast(reqSym, to: PerformRequest.self),
      freeResponse: freeSym.map { unsafeBitCast($0, to: FreeResponse.self) }
    )
  }()
}

private func _performHTTPRequest(_ request: URLRequest, url: URL) throws -> (Data, URLResponse) {
  guard let bridge = HarmonyHTTPBridgeAPI.shared else {
    throw URLError(.resourceUnavailable, failingURL: url)
  }
  let method = (request.httpMethod ?? "GET").uppercased()
  let headersJSON = _encodeHTTPHeadersJSON(request.allHTTPHeaderFields)
  let bodyBytes = Array(request.httpBody ?? Data())
  let timeoutMs = Int32(max(1000, min(Int(request.timeoutInterval * 1000.0), Int(Int32.max))))

  var statusCode: Int32 = 0
  var responseHeadersPtr: UnsafeMutablePointer<CChar>? = nil
  var responseBodyPtr: UnsafeMutablePointer<UInt8>? = nil
  var responseBodyLen: Int = 0

  let resultCode: Int32 = method.withCString { cMethod in
    url.absoluteString.withCString { cURL in
      headersJSON.withCString { cHeaders in
        if bodyBytes.isEmpty {
          return bridge.performRequest(
            cMethod,
            cURL,
            cHeaders,
            nil,
            0,
            timeoutMs,
            &statusCode,
            &responseHeadersPtr,
            &responseBodyPtr,
            &responseBodyLen
          )
        }
        return bodyBytes.withUnsafeBufferPointer { buf in
          bridge.performRequest(
            cMethod,
            cURL,
            cHeaders,
            buf.baseAddress,
            buf.count,
            timeoutMs,
            &statusCode,
            &responseHeadersPtr,
            &responseBodyPtr,
            &responseBodyLen
          )
        }
      }
    }
  }

  defer {
    if let freeFn = bridge.freeResponse {
      freeFn(responseHeadersPtr, responseBodyPtr)
    } else {
      if let responseHeadersPtr { free(responseHeadersPtr) }
      if let responseBodyPtr { free(responseBodyPtr) }
    }
  }

  guard resultCode == 0 else {
    throw _mapHarmonyHTTPError(resultCode, url: url)
  }

  let responseHeaders: [String: String]
  if let responseHeadersPtr {
    responseHeaders = _decodeHTTPHeadersJSON(String(cString: responseHeadersPtr))
  } else {
    responseHeaders = [:]
  }

  let responseData: Data
  if let responseBodyPtr, responseBodyLen > 0 {
    responseData = Data(bytes: responseBodyPtr, count: responseBodyLen)
  } else {
    responseData = Data()
  }

  guard let response = HTTPURLResponse(
    url: url,
    statusCode: Int(statusCode),
    httpVersion: "HTTP/1.1",
    headerFields: responseHeaders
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
