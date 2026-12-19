#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  import FoundationEssentials
#else
  import Foundation
#endif
#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  import CoreGraphics
#endif

/// Registrations belonging to content evaluated during layout. Retaining a
/// geometry subtree must retain its state/tasks without replaying appearances.
final class GeometrySnapshot {
  static var active: GeometrySnapshot?
  var state = Set<StateKey>()
  var lifecycle = Set<StateKey>()
  var dependsOnPosition = false
  var rect: CGRect
  var safeAreaInsets: EdgeInsets
  var namedOrigins: [AnyHashable: CGPoint]
  init(rect: CGRect, namedOrigins: [AnyHashable: CGPoint], safeAreaInsets: EdgeInsets = .zero) {
    self.rect = rect
    self.namedOrigins = namedOrigins
    self.safeAreaInsets = safeAreaInsets
  }
  func retain() {
    StateRegistry.shared.retain(state)
    LifecycleRegistry.shared.retain(lifecycle)
  }
  func capture<T>(_ body: () -> T) -> T {
    let previous = Self.active
    Self.active = self
    defer {
      Self.active = previous
      previous?.state.formUnion(state)
      previous?.lifecycle.formUnion(lifecycle)
      if dependsOnPosition { previous?.dependsOnPosition = true }
    }
    return body()
  }
}
