// Re-export only `Binding` and `State` from `CrossUICore` so `CrossSwiftUIRuntime`
// and downstream `CrossSwiftUIRuntime` / `SwiftUI` consumers see `CrossUICore`'s
// conformances (such as `Never: CrossUICore.View` and `Binding: Collection`) and
// wrapper members in Swift 6 mode without importing `CrossUICore` directly or
// leaking `CrossUICore.View`, `CrossUICore.ViewBuilder`, or `ElementFamily`.
@_exported import struct CrossUICore.Binding
@_exported import struct CrossUICore.State
#if CROSS_SWIFTUI_ZERO_FOUNDATION
#elseif CROSS_SWIFTUI_ESSENTIALS
  @_exported import FoundationEssentials
#else
  @_exported import Foundation
#endif
#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(CoreGraphics)
  @_exported import CoreGraphics
#endif
#if (os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)) && canImport(UniformTypeIdentifiers)
  @_exported import UniformTypeIdentifiers
#endif
