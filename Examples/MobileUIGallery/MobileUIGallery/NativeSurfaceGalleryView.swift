import SwiftUI

/// Shows where a native `XComponent` surface lands in the SwiftUI layout.
/// The surface itself is produced by the ArkTS host; on HarmonyOS it renders as
/// a black rectangle until an engine module draws into it.
struct NativeSurfaceGalleryView: View {
  var body: some View {
    VStack(spacing: 14) {
      #if CROSS_SWIFTUI_HARMONY
      HarmonyNativeSurface(token: 0)
        .frame(height: 240)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.45)))
      Text("This rectangle is an XComponent positioned by SwiftUI. Set HARMONY_SURFACE_LIBRARY to the engine module that draws into it.")
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
      #else
      Text("A native XComponent surface renders here on HarmonyOS.")
        .foregroundStyle(.secondary)
      #endif
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .navigationTitle("Native Surface")
  }
}
