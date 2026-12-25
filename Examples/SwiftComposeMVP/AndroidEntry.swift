import SwiftCompose
import SwiftComposeAndroid

@_cdecl("Java_dev_crossswiftui_composemvp_MainActivity_nativeCreate")
public func swiftComposeMVPCreate(
  _ env: UnsafeMutableRawPointer?,
  _ activity: UnsafeMutableRawPointer?
) -> Int64 {
  _ = env
  _ = activity
  return SwiftComposeAndroidHost.retain(session: makeSwiftComposeMVPSession())
}
