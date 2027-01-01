#if CROSS_SWIFTUI_ESSENTIALS
  import CrossFoundation
  import FoundationEssentials
  import struct CrossSwiftUIRuntime.Locale
#else
  import Foundation
#endif

// The full Foundation binary and its lightweight counterpart share a test
// bundle ID and an isolated preferences directory. Compare their stdout.
let date = Date(timeIntervalSince1970: 1_707_264_000)
for language in ["en", "en-GB", "es", "fr", "ja", "ko", "zh-Hans", "zh-Hant"] {
  let formatter = DateFormatter()
  let locale: Locale = Locale(identifier: language)
  formatter.locale = locale
  formatter.dateStyle = .medium
  print(language, formatter.string(from: date))
  for pattern in ["yyyy 年 M 月 d 日", "yyyy-MM-dd HH:mm", "EEE, MMM d", "MMMM yyyy"] {
    let custom = DateFormatter()
    custom.locale = Locale(identifier: language)
    custom.dateFormat = pattern
    print(pattern, custom.string(from: date))
  }
}
let utc = DateFormatter()
utc.timeZone = TimeZone(secondsFromGMT: 0)!
utc.locale = Locale(identifier: "en_US_POSIX")
utc.dateFormat = "yyyy-MM-dd HH:mm:ss"
print("UTC", utc.string(from: date))

func suite() -> UserDefaults {
  #if CROSS_SWIFTUI_ESSENTIALS
    return UserDefaults(suiteName: "dev.crossswift.tests.defaultsprobe")
  #else
    return UserDefaults(suiteName: "dev.crossswift.tests.defaultsprobe")!
  #endif
}

#if CROSS_SWIFTUI_ESSENTIALS && os(Linux)
  precondition(Locale.preferredLanguages == ["fr-FR", "es"])
#endif

let bytes = Data([0, 1, 127, 255])
let domains = [UserDefaults.standard, suite()]
for (index, preferences) in domains.enumerated() {
  switch CommandLine.arguments.last {
  case "corrupt":
    preferences.set("unchanged", forKey: "test")
    precondition(!preferences.synchronize())
    continue
  case "write":
    preferences.set("中文", forKey: "language")
    preferences.set(17 + index, forKey: "count")
    preferences.set(true, forKey: "flag")
    preferences.set(["one", "two"], forKey: "array")
    preferences.set(bytes, forKey: "data")
    preferences.set(date, forKey: "date")
    preferences.set(["nested": [1, 2]], forKey: "dictionary")
    preferences.set("temporary", forKey: "obsolete")
  case "update", "verify":
    precondition(preferences.string(forKey: "language") == "中文")
    precondition(preferences.integer(forKey: "count") == 17 + index)
    precondition(preferences.bool(forKey: "flag"))
    precondition(preferences.stringArray(forKey: "array") == ["one", "two"])
    precondition(preferences.data(forKey: "data") == bytes)
    precondition(preferences.object(forKey: "date") as? Date == date)
    let dict = preferences.object(forKey: "dictionary") as? [String: [Int]]
    precondition(dict?["nested"] == [1, 2])
    if CommandLine.arguments.last == "update" {
      preferences.set(0.125, forKey: "scale")
      preferences.set(bytes, forKey: "newData")
      preferences.removeObject(forKey: "obsolete")
    } else {
      precondition(preferences.double(forKey: "scale") == 0.125)
      precondition(preferences.data(forKey: "newData") == bytes)
      precondition(preferences.object(forKey: "obsolete") == nil)
    }
  default: fatalError("Expected write, update or verify")
  }
  precondition(preferences.synchronize())
}

// Verify FoundationEssentials compatibility extensions match Foundation semantics.
precondition("Hello".caseInsensitiveCompare("hello") == .orderedSame)
precondition("alpha".caseInsensitiveCompare("Beta") == .orderedAscending)
precondition(CharacterSet.punctuationCharacters.contains("!" as Unicode.Scalar))
precondition(Locale.commonISOCurrencyCodes.contains("USD"))
precondition(Locale(identifier: "en_US").currency?.identifier == "USD")
precondition(Locale(identifier: "zh_CN").currency?.identifier == "CNY")
precondition(Locale(identifier: "ja_JP").currency?.identifier == "JPY")

let folded = "LINE1\r\n LINE2".replacingOccurrences(
  of: #"\r?\n[ \t]"#, with: "", options: .regularExpression
)
precondition(folded == "LINE1LINE2")

let regex = try! NSRegularExpression(pattern: #"(\d+)\s*('|\u2032)\s*(\d+)["\u2033]"#)
let sample = #"5′10″"#
let match = regex.firstMatch(in: sample, range: NSRange(location: 0, length: sample.utf16.count))
precondition(match != nil && match?.numberOfRanges == 4)
precondition(NSMaxRange(match!.range) == sample.utf16.count)

// Verify ICU lookbehind assertions (negative, positive, alternation-branch,
// mid-pattern, multi-scalar, case-insensitive, and backreference remapping).
do {
  let payload = try! NSRegularExpression(
    pattern:
      #"(?im)(?:(?<![a-z0-9])WIFI:(?=[TSPH]:)[^\r\n]*|BEGIN:VCARD[\s\S]*?END:VCARD)"#
  )
  let wifiLine = "myWIFI:T:WPA; WIFI:T:WPA;S:Lab;P:secret;;"
  let wifiMatches = payload.matches(
    in: wifiLine, range: NSRange(location: 0, length: wifiLine.utf16.count))
  precondition(wifiMatches.count == 1)
  precondition(wifiMatches[0].numberOfRanges == 1)
  precondition(
    String(wifiLine[Range(wifiMatches[0].range, in: wifiLine)!]) == "WIFI:T:WPA;S:Lab;P:secret;;")

  let vcard = "BEGIN:VCARD\nFN:Demo\nEND:VCARD"
  let vcardMatch = payload.firstMatch(
    in: vcard, range: NSRange(location: 0, length: vcard.utf16.count))
  precondition(vcardMatch != nil && vcardMatch?.range.length == vcard.utf16.count)

  let reverseOtp = try! NSRegularExpression(
    pattern: #"(?i)(?<!\d)([0-9]{4,8})(?!\d)\s*(?:is\s+your\s+code)"#)
  let nineDigits = "123456789 is your code"
  precondition(
    reverseOtp.firstMatch(
      in: nineDigits, range: NSRange(location: 0, length: nineDigits.utf16.count)) == nil)
  let goodOtp = "Hi 839201 is your code"
  let otpMatch = reverseOtp.firstMatch(
    in: goodOtp, range: NSRange(location: 0, length: goodOtp.utf16.count))
  precondition(otpMatch != nil && otpMatch?.numberOfRanges == 2)
  precondition(String(goodOtp[Range(otpMatch!.range(at: 1), in: goodOtp)!]) == "839201")

  let email = try! NSRegularExpression(
    pattern: #"(?<![a-zA-Z0-9_.+\-])[a-zA-Z0-9_.+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}\b"#)
  let emailsText = "a@b.com,c@d.com"
  let emailMatches = email.matches(
    in: emailsText, range: NSRange(location: 0, length: emailsText.utf16.count))
  precondition(
    emailMatches.map { String(emailsText[Range($0.range, in: emailsText)!]) }
      == ["a@b.com", "c@d.com"])

  let unit = try! NSRegularExpression(
    pattern: #"(?i)(?<![\p{Latin}0-9.])(\d+)\s*(km/h|°\s*[fc])(?![a-z0-9])"#)
  let unitText = "abc86°F and 86°F"
  let unitMatches = unit.matches(
    in: unitText, range: NSRange(location: 0, length: unitText.utf16.count))
  precondition(unitMatches.count == 1)
  precondition(unitMatches[0].numberOfRanges == 3)
  precondition(String(unitText[Range(unitMatches[0].range, in: unitText)!]) == "86°F")

  let positive = try! NSRegularExpression(pattern: #"(?<=foo|bar)baz"#)
  let posText = "baz foobaz barbaz"
  let posMatches = positive.matches(
    in: posText, range: NSRange(location: 0, length: posText.utf16.count))
  precondition(posMatches.count == 2)
  precondition(posMatches.map { $0.range.location } == [7, 14])

  let backref = try! NSRegularExpression(pattern: #"(?<!x)([a-z]+)-\1"#)
  let brText = "xa-a bb-bb"
  let brMatch = backref.firstMatch(
    in: brText, range: NSRange(location: 0, length: brText.utf16.count))
  precondition(brMatch != nil && brMatch?.numberOfRanges == 2)
  precondition(String(brText[Range(brMatch!.range, in: brText)!]) == "bb-bb")

  let rangeFound = "foo123 bar456".range(of: #"(?<=bar)\d+"#, options: .regularExpression)
  precondition(rangeFound != nil && String("foo123 bar456"[rangeFound!]) == "456")
}

let occupied = NSMutableIndexSet()
occupied.add(in: NSRange(location: 2, length: 4))
precondition(occupied.intersects(in: NSRange(location: 5, length: 2)))
precondition(!occupied.intersects(in: NSRange(location: 6, length: 2)))

let parser = DateFormatter()
parser.locale = Locale(identifier: "en_US_POSIX")
parser.timeZone = TimeZone(secondsFromGMT: 0)!
parser.dateFormat = "yyyyMMdd'T'HHmmss"
precondition(parser.date(from: "20261225T093000") != nil)
precondition(parser.date(from: "not-a-date") == nil)

precondition(!date.formatted(date: .abbreviated, time: .shortened).isEmpty)
precondition(12.34567.formatted(.number.precision(.significantDigits(1...4))) == "12.35")
precondition(12.5.formatted(.currency(code: "USD").presentation(.isoCode)).contains("USD"))

#if CROSS_SWIFTUI_ESSENTIALS
  import Glibc
  // Verify CrossFoundationEssentials URLRequest / HTTPURLResponse / URLSession round-trip.
  do {
    var req = URLRequest(url: URL(string: "http://127.0.0.1/test")!, timeoutInterval: 5.0)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.addValue("v1", forHTTPHeaderField: "X-Trace")
    req.addValue("v2", forHTTPHeaderField: "x-trace")
    precondition(req.value(forHTTPHeaderField: "content-type") == "application/json")
    precondition(req.value(forHTTPHeaderField: "X-TRACE") == "v1,v2")

    let sampleResp = HTTPURLResponse(
      url: URL(string: "https://example.com/api")!,
      statusCode: 201,
      httpVersion: "HTTP/1.1",
      headerFields: [
        "Content-Type": "application/json; charset=utf-8",
        "Content-Length": "11",
        "X-Custom-Echo": "ok",
      ]
    )!
    precondition(sampleResp.statusCode == 201)
    precondition(sampleResp.mimeType == "application/json")
    precondition(sampleResp.textEncodingName == "utf-8")
    precondition(sampleResp.expectedContentLength == 11)
    precondition(sampleResp.value(forHTTPHeaderField: "x-custom-echo") == "ok")

    // Validate scheme rejection and real loopback HTTP request via URLSession.
    let done = DispatchSemaphore(value: 0)
    var schemeError: URLError?
    Task {
      do {
        _ = try await URLSession.shared.data(from: URL(string: "ftp://127.0.0.1/file")!)
      } catch let err as URLError {
        schemeError = err
      } catch {}
      done.signal()
    }
    done.wait()
    precondition(schemeError?.code == .unsupportedURL)

    // Local one-shot loopback HTTP server to exercise URLSession.data(for:) end-to-end.
    let listenFD = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
    precondition(listenFD >= 0)
    var reuse: Int32 = 1
    _ = setsockopt(listenFD, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    _ = inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr)
    let bound = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    precondition(bound == 0 && listen(listenFD, 4) == 0)
    var actualAddr = sockaddr_in()
    var actualLen = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &actualAddr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        getsockname(listenFD, $0, &actualLen)
      }
    }
    let port = UInt16(bigEndian: actualAddr.sin_port)

    final class RequestCapture: @unchecked Sendable {
      var raw = ""
    }
    let capture = RequestCapture()
    let serverReady = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      serverReady.signal()
      let clientFD = accept(listenFD, nil, nil)
      if clientFD >= 0 {
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = recv(clientFD, &buf, buf.count, 0)
        if n > 0 {
          capture.raw = String(decoding: buf.prefix(n), as: UTF8.self)
        }
        let body = "{\"ok\":true}"
        let httpResp =
          "HTTP/1.1 201 Created\r\n"
          + "Content-Type: application/json; charset=utf-8\r\n"
          + "X-Loopback: crossswift\r\n"
          + "Content-Length: \(body.utf8.count)\r\n"
          + "Connection: close\r\n\r\n"
          + body
        _ = httpResp.withCString { send(clientFD, $0, strlen($0), 0) }
        _ = close(clientFD)
      }
      _ = close(listenFD)
    }
    serverReady.wait()

    let cfg = URLSessionConfiguration.ephemeral
    cfg.httpAdditionalHeaders = ["X-Session-Header": "from-config"]
    let session = URLSession(configuration: cfg)
    var postReq = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/submit")!, timeoutInterval: 5.0)
    postReq.httpMethod = "POST"
    postReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
    postReq.httpBody = Data("{\"hello\":\"world\"}".utf8)

    final class ResultBox: @unchecked Sendable {
      var data: Data?
      var response: HTTPURLResponse?
      var error: Error?
    }
    let box = ResultBox()
    let reqDone = DispatchSemaphore(value: 0)
    Task {
      do {
        let (data, resp) = try await session.data(for: postReq)
        box.data = data
        box.response = resp as? HTTPURLResponse
      } catch {
        box.error = error
      }
      reqDone.signal()
    }
    reqDone.wait()

    precondition(box.error == nil, "Loopback URLSession failed: \(String(describing: box.error))")
    precondition(box.response?.statusCode == 201)
    precondition(box.response?.mimeType == "application/json")
    precondition(box.response?.textEncodingName == "utf-8")
    precondition(box.response?.value(forHTTPHeaderField: "x-loopback") == "crossswift")
    precondition(String(decoding: box.data ?? Data(), as: UTF8.self) == "{\"ok\":true}")
    precondition(capture.raw.contains("POST /submit HTTP/"))
    precondition(capture.raw.lowercased().contains("x-session-header: from-config"))

    // Verify lightweight Notification / NotificationCenter under CROSS_SWIFTUI_ESSENTIALS
    let noteName = Notification.Name("CrossSwiftEssentialsNotificationProbe")
    var observedPayloads: [String] = []
    let token = NotificationCenter.default.addObserver(forName: noteName, object: nil, queue: nil) { note in
      if let value = note.userInfo?["k"] as? String {
        observedPayloads.append(value)
      }
    }
    NotificationCenter.default.post(name: noteName, object: nil, userInfo: ["k": "first"])
    NotificationCenter.default.removeObserver(token)
    NotificationCenter.default.post(name: noteName, object: nil, userInfo: ["k": "second"])
    precondition(observedPayloads == ["first"])
  }
#endif
