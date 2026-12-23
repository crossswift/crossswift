import Foundation
import CrossSwiftUIRuntime

/// Copies the bytes behind a `mem://frame/…` image token into the caller's
/// buffer. Called from the Harmony N-API host (`imageBytes`), which wraps the
/// copy in an `ArrayBuffer` for ArkTS to decode with the system ImageKit.
/// Returns the payload length (or -1 when the token is unknown); passing a
/// null `out` queries the size first. Kept for the synchronous host path;
/// image decoding should prefer the retained zero-copy entry points below.
@_cdecl("crossswift_harmony_image_bytes")
public func crossSwiftHarmonyImageBytes(
  _ path: UnsafePointer<CChar>?,
  _ out: UnsafeMutablePointer<UInt8>?,
  _ capacity: Int
) -> Int64 {
  guard let path else { return -1 }
  guard let data = ImageFrameStore.shared.bytes(for: String(cString: path)) else { return -1 }
  if let out, capacity > 0 {
    let count = min(data.count, capacity)
    if count > 0 {
      data.copyBytes(to: out, count: count)
    }
  }
  return Int64(data.count)
}

/// Keeps a `Data` payload alive while an external ArrayBuffer points at its
/// bytes. `withUnsafeBytes` gives a contiguous view; retaining the `Data`
/// itself keeps that view valid until the N-API finalizer releases the token.
private final class RetainedImageBytes: @unchecked Sendable {
  let data: Data
  let pointer: UnsafeRawPointer

  init?(data: Data) {
    self.data = data
    var base: UnsafeRawPointer?
    data.withUnsafeBytes { base = $0.baseAddress }
    guard let base else { return nil }
    self.pointer = base
  }
}

private final class RetainedImageBytesStore: @unchecked Sendable {
  static let shared = RetainedImageBytesStore()
  private let lock = NSLock()
  private var entries: [Int64: RetainedImageBytes] = [:]
  private var nextToken: Int64 = 1

  func retain(_ data: Data) -> (Int64, UnsafeRawPointer)? {
    guard let entry = RetainedImageBytes(data: data) else { return nil }
    lock.lock()
    defer { lock.unlock() }
    let token = nextToken
    nextToken &+= 1
    entries[token] = entry
    return (token, entry.pointer)
  }

  func release(_ token: Int64) {
    lock.lock()
    defer { lock.unlock() }
    entries.removeValue(forKey: token)
  }
}

/// Resolves one frame with a single store lookup and returns a borrowed byte
/// pointer plus the token that keeps it alive. The N-API host passes this
/// pointer to `napi_create_external_arraybuffer`, so ArkTS decodes without a
/// UI-thread copy; `crossSwiftHarmonyImageBytesRelease` balances the token.
/// Returns the retain token, or -1 when the path is unknown or empty.
@_cdecl("crossswift_harmony_image_bytes_retain")
public func crossSwiftHarmonyImageBytesRetain(
  _ path: UnsafePointer<CChar>?,
  _ out: UnsafeMutablePointer<UnsafeRawPointer?>?,
  _ sizeOut: UnsafeMutablePointer<Int>?
) -> Int64 {
  guard let path else { return -1 }
  guard let data = ImageFrameStore.shared.bytes(for: String(cString: path)), !data.isEmpty else {
    return -1
  }
  guard let retained = RetainedImageBytesStore.shared.retain(data) else { return -1 }
  out?.pointee = retained.1
  sizeOut?.pointee = data.count
  return retained.0
}

/// Balances `crossSwiftHarmonyImageBytesRetain`. Called from the external
/// ArrayBuffer finalizer when ArkUI releases the decoded frame.
@_cdecl("crossswift_harmony_image_bytes_release")
public func crossSwiftHarmonyImageBytesRelease(_ token: Int64) {
  RetainedImageBytesStore.shared.release(token)
}
