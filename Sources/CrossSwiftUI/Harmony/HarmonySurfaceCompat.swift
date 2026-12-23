// Harmony counterparts of the Android surface/host API surface.
//
// PhotoCraft's shared SwiftUI source (`mobile/Sources/PhotoCraftMobile`) is
// compiled unchanged for Android and Harmony. It names the Android-facing
// surface types directly. This file gives Harmony the same API shape so the
// same source compiles and mounts on both platforms without `#if os(...)`.
//
// The delegate/registry here is API-compatible with SwiftUIAndroid's
// `AndroidNativeSurface*`. The native XComponent host (see HarmonyBuilder and
// the PhotoCraft product module) drives these callbacks when an XComponent
// backing a `nativeSurface` semantic node is created / resized / destroyed.
// SwiftUI itself only positions the node; pixels stay on the native engine.

import Foundation
import CrossSwiftUIRuntime

/// Platform-neutral surface lifecycle contract. Mirrors
/// `AndroidNativeSurfaceDelegate` exactly so shared view code can implement it.
public protocol HarmonyNativeSurfaceDelegate: AnyObject {
  func surfaceDidCreate(rawWindow: UInt64, widthPoints: Double, heightPoints: Double, scale: Double)
  func surfaceDidChange(widthPoints: Double, heightPoints: Double, scale: Double)
  /// Called synchronously before the underlying `OHNativeWindow` is released.
  func surfaceWillDestroy()
  /// Called from the XComponent frame callback while active; `0` requests next
  /// vsync, `> 0` delays by milliseconds, `< 0` pauses until invalidated.
  func surfaceRenderFrame() -> Int32
}

@MainActor
public final class HarmonyNativeSurfaceRegistry {
  public static let shared = HarmonyNativeSurfaceRegistry()

  private struct WeakEntry {
    weak var delegate: (any HarmonyNativeSurfaceDelegate)?
  }

  private var nextToken: Int = 1
  private var entries: [Int: WeakEntry] = [:]

  private init() {}

  public func register(_ delegate: any HarmonyNativeSurfaceDelegate) -> Int {
    let token = nextToken
    nextToken &+= 1
    entries[token] = WeakEntry(delegate: delegate)
    return token
  }

  public func unregister(_ token: Int) {
    entries.removeValue(forKey: token)
  }

  public func delegate(for token: Int) -> (any HarmonyNativeSurfaceDelegate)? {
    guard let entry = entries[token] else { return nil }
    if entry.delegate == nil {
      entries.removeValue(forKey: token)
      return nil
    }
    return entry.delegate
  }
}

/// The shared source spells the surface view `AndroidNativeSurface`. On
/// Harmony we already have ``HarmonyNativeSurface`` with an identical shape;
/// alias the Android name so the shared source needs no platform branch.
public typealias AndroidNativeSurface = HarmonyNativeSurface
public typealias AndroidNativeSurfaceDelegate = HarmonyNativeSurfaceDelegate
public typealias AndroidNativeSurfaceRegistry = HarmonyNativeSurfaceRegistry

/// Native entry points used by the ArkTS / C++ XComponent host to notify the
/// SwiftUI-side surface delegate. Names mirror the Android JNI exports so the
/// same registry can be driven from the Harmony native module.
@MainActor @_cdecl("harmonySurfaceDidCreate")
public func harmonySurfaceDidCreate(
  _ token: Int32, _ rawWindow: UInt64,
  _ widthPoints: Double, _ heightPoints: Double, _ scale: Double
) {
  HarmonyNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceDidCreate(
    rawWindow: rawWindow,
    widthPoints: widthPoints,
    heightPoints: heightPoints,
    scale: scale
  )
}

@MainActor @_cdecl("harmonySurfaceDidChange")
public func harmonySurfaceDidChange(
  _ token: Int32, _ widthPoints: Double, _ heightPoints: Double, _ scale: Double
) {
  HarmonyNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceDidChange(
    widthPoints: widthPoints,
    heightPoints: heightPoints,
    scale: scale
  )
}

@MainActor @_cdecl("harmonySurfaceWillDestroy")
public func harmonySurfaceWillDestroy(_ token: Int32) {
  HarmonyNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceWillDestroy()
}

@MainActor @_cdecl("harmonySurfaceRenderFrame")
public func harmonySurfaceRenderFrame(_ token: Int32) -> Int32 {
  HarmonyNativeSurfaceRegistry.shared.delegate(for: Int(token))?.surfaceRenderFrame() ?? -1
}

/// Shared source calls `AndroidHost.retain(root:)` to hand its root view to the
/// platform host and get an opaque handle back. Harmony's host is
/// ``HarmonyHost`` (an enum of static mount APIs, no per-instance handle), so
/// we bridge: retain the view via `mountRootView` and return a stable handle.
public final class HarmonySurfaceHost {
  private static var retained: [Int64: AnyView] = [:]
  private static var nextHandle: Int64 = 1

  @MainActor
  public static func retain(root: AnyView) -> Int64 {
    let handle = nextHandle
    nextHandle &+= 1
    retained[handle] = root
    HarmonyHost.mountRootView(root)
    return handle
  }

  @MainActor
  public static func release(_ handle: Int64) {
    retained.removeValue(forKey: handle)
  }
}

public typealias AndroidHost = HarmonySurfaceHost
