import Foundation
import CrossSwiftUIRuntime

/// Reserves layout space for an `XComponent` surface that the ArkTS host
/// creates at this node's frame. The surface is owned by the app's native
/// module (`HARMONY_SURFACE_LIBRARY`); SwiftUI only positions it, so engine
/// sizing and drawing stay on the native side.
public struct HarmonyNativeSurface: View {
  private let token: Int
  private let active: Bool
  private let revision: Int

  public init(token: Int, active: Bool = true, revision: Int = 0) {
    self.token = token
    self.active = active
    self.revision = revision
  }

  public var body: some View {
    Color.clear
      ._semanticNativeSurface(token: token, active: active, revision: revision)
  }
}
