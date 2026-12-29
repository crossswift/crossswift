import Foundation
import SwiftUI

private final class GalleryPlatformBundleToken {}

enum GalleryHostPlatform {
  static let current: GalleryPlatform = .desktop
  @MainActor private static var resourceBundleOverride: Bundle?

  @MainActor
  static func configureSwiftPMResources(moduleBundle: Bundle) {
    let rootURL = moduleBundle.resourceURL ?? moduleBundle.bundleURL
    let imagesetURL = rootURL
      .appendingPathComponent("GalleryAssets.xcassets", isDirectory: true)
      .appendingPathComponent("SwiftLogo.imageset", isDirectory: true)
    if let imagesetBundle = Bundle(url: imagesetURL),
      imagesetBundle.url(forResource: "SwiftLogo", withExtension: "svg") != nil
    {
      resourceBundleOverride = imagesetBundle
    } else {
      resourceBundleOverride = moduleBundle
    }
  }

  @MainActor
  static func templateImage(named name: String) -> Image {
    if let override = resourceBundleOverride {
      if override.url(forResource: name, withExtension: "svg") != nil
        || override.url(forResource: name, withExtension: "pdf") != nil
        || override.url(forResource: name, withExtension: "png") != nil
      {
        return Image(name, bundle: override)
      }
      let rootURL = override.resourceURL ?? override.bundleURL
      let svgURL = rootURL
        .appendingPathComponent("GalleryAssets.xcassets", isDirectory: true)
        .appendingPathComponent("\(name).imageset", isDirectory: true)
        .appendingPathComponent("\(name).svg")
      if FileManager.default.fileExists(atPath: svgURL.path) {
        return Image(svgURL.path)
      }
    }
    let classBundle = Bundle(for: GalleryPlatformBundleToken.self)
    if classBundle.bundleURL.pathExtension == "xctest" {
      return Image(name, bundle: classBundle)
    }
    return Image(name)
  }
}

extension View {
  func galleryCheckboxToggleStyle() -> some View {
    toggleStyle(.checkbox)
  }

  func galleryRadioGroupPickerStyle() -> some View {
    pickerStyle(.radioGroup)
  }
}
