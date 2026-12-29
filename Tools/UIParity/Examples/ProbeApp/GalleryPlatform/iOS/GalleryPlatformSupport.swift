import Foundation
import SwiftUI

private final class GalleryPlatformBundleToken {}

enum GalleryHostPlatform {
  static let current: GalleryPlatform = .mobile

  @MainActor
  static func templateImage(named name: String) -> Image {
    let classBundle = Bundle(for: GalleryPlatformBundleToken.self)
    if classBundle.bundleURL.pathExtension == "xctest" {
      return Image(name, bundle: classBundle)
    }
    return Image(name)
  }
}

extension View {
  func galleryCheckboxToggleStyle() -> some View {
    toggleStyle(.automatic)
  }

  func galleryRadioGroupPickerStyle() -> some View {
    pickerStyle(.automatic)
  }
}
