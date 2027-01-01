#if CROSS_SWIFTUI_ESSENTIALS || (!os(WASI) && !CROSS_SWIFTUI_HARMONY)
  @_exported import struct CrossSwiftUIRuntime.Locale
  // Desktop, WASI, and HarmonyOS packages share the same runtime geometry, locks, and bundles.
  @_exported import CrossSwiftUIRuntime
  @_exported import FoundationEssentials
  #if canImport(Dispatch)
    @_exported import Dispatch
  #endif
  #if canImport(Observation)
    @_exported import Observation
  #endif
#endif
