import SwiftUI

@main
struct ParityDeskApp: App {
  var body: some Scene {
    WindowGroup {
      PortableGalleryView(platform: .desktop)
    }
    .defaultSize(width: 360, height: 760)
  }
}
