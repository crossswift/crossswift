import SwiftUI

@main
struct ParityPhoneApp: App {
  var body: some Scene {
    WindowGroup {
      PortableGalleryView(platform: .mobile)
    }
  }
}
