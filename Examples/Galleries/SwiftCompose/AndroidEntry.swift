import SwiftCompose
import SwiftComposeAndroid

@_cdecl("Java_dev_crossswift_compose_gallery_MainActivity_nativeCreate")
public func swiftComposeGalleryCreate(
  _ env: UnsafeMutableRawPointer?,
  _ activity: UnsafeMutableRawPointer?
) -> Int64 {
  _ = env
  _ = activity
  return SwiftComposeAndroidHost.retain(session: makeSwiftComposeGallerySession())
}
