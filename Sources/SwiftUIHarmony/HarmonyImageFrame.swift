import Foundation
import SwiftUIRuntime

/// Copies the bytes behind a `mem://frame/…` image token into the caller's
/// buffer. Called from the Harmony N-API host (`imageBytes`), which wraps the
/// copy in an `ArrayBuffer` for ArkTS to decode with the system ImageKit.
/// Returns the payload length (or -1 when the token is unknown); passing a
/// null `out` queries the size first.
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
