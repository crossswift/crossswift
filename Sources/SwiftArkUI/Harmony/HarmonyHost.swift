import CrossUICore
import SwiftArkUI

/// C callback invoked by `SwiftArkUIHarmonyHost` whenever Swift produces a
/// non-noop `NativeCommitBatch` JSON payload for the ArkTS dispatcher.
public typealias SwiftArkUIBatchCallback = @convention(c) (
  UnsafeMutableRawPointer?,
  UnsafePointer<CChar>
) -> Void

/// C callback invoked when asynchronous Swift state changes request a host-scheduled
/// render pass on the ArkTS JS main thread.
public typealias SwiftArkUIRefreshCallback = @convention(c) (
  UnsafeMutableRawPointer?
) -> Void

/// HarmonyOS host runtime bridge for `SwiftArkUI`.
/// Pure Swift standard library (zero Foundation / zero UIKit / zero SwiftUI)
/// so it cross-compiles cleanly to `aarch64-swift-linux-musl` and links into
/// a HarmonyOS Stage N-API shared library.
public enum SwiftArkUIHarmonyHost {
  private static let stateLock = CoreLock()
  private static let refreshLock = CoreLock()
  private static var sessionFactory: (() -> ArkUISession)?
  private static var session: ArkUISession?
  private static var callbackContext: UnsafeMutableRawPointer?
  private static var onBatch: SwiftArkUIBatchCallback?
  private static var refreshContext: UnsafeMutableRawPointer?
  private static var onRefresh: SwiftArkUIRefreshCallback?
  private static var dismissContext: UnsafeMutableRawPointer?
  private static var onDismissKeyboard: SwiftArkUIRefreshCallback?
  private static var _resourcesDirectory: String?
  private static var _preferredLanguage: String?

  /// Extracted sandbox resource root passed by `EntryAbility.onCreate` on HarmonyOS.
  public static var resourcesDirectory: String? {
    stateLock.withLock { _resourcesDirectory }
  }

  /// System locale passed by `EntryAbility.onCreate` on HarmonyOS.
  public static var preferredLanguage: String? {
    stateLock.withLock { _preferredLanguage }
  }

  /// Stores the extracted HarmonyOS resource root directory and preferred language.
  public static func configureResources(directory: String, preferredLanguage: String? = nil) {
    stateLock.withLock {
      if !directory.isEmpty {
        _resourcesDirectory = directory
      }
      if let preferredLanguage, !preferredLanguage.isEmpty {
        _preferredLanguage = preferredLanguage
      }
    }
  }

  /// Each mount receives a fresh session and its own application state.
  public static func registerSession(_ factory: @escaping () -> ArkUISession) {
    stateLock.withLock {
      sessionFactory = factory
    }
  }

  fileprivate static func allocateCString(_ string: String) -> UnsafeMutablePointer<CChar> {
    let utf8 = Array(string.utf8)
    let ptr = UnsafeMutablePointer<CChar>.allocate(capacity: utf8.count + 1)
    for index in 0..<utf8.count {
      ptr[index] = CChar(bitPattern: utf8[index])
    }
    ptr[utf8.count] = 0
    return ptr
  }

  fileprivate static func deliver(_ batch: NativeCommitBatch) {
    guard batch.mode != NativeCommitMode.noop.rawValue else { return }
    let target = stateLock.withLock { () -> (ArkUISession, UnsafeMutableRawPointer?, SwiftArkUIBatchCallback)? in
      guard let session, let onBatch else { return nil }
      return (session, callbackContext, onBatch)
    }
    guard let (activeSession, ctx, callback) = target else { return }
    let json = activeSession.encodeBatchJSON(batch)
    json.withCString { cStr in
      callback(ctx, cStr)
    }
  }

  fileprivate static func mount(
    hostSchemaJSON: String,
    context: UnsafeMutableRawPointer?,
    callback: SwiftArkUIBatchCallback
  ) -> String? {
    let factory = stateLock.withLock { sessionFactory }
    guard let factory else {
      return "SwiftArkUIHarmonyHost: no session factory registered before mount"
    }
    let hostSchema: BridgeSchema
    do {
      hostSchema = try NativeWireJSON.decodeSchema(hostSchemaJSON)
    } catch {
      return "SwiftArkUIHarmonyHost: invalid host schema JSON (\(error))"
    }

    let newSession = factory()
    do {
      try newSession.validateHandshake(hostSchema: hostSchema)
    } catch {
      return "SwiftArkUIHarmonyHost: handshake failed (\(error))"
    }

    stateLock.withLock {
      session = newSession
      callbackContext = context
      onBatch = callback
    }

    let hasRefresh = refreshLock.withLock { onRefresh != nil }
    if hasRefresh {
      newSession.setRefreshHandler {
        notifyRefreshRequested()
      }
    }

    let initialBatch = newSession.render(forceFull: true)
    deliver(initialBatch)
    return nil
  }

  fileprivate static func setRefreshCallback(
    context: UnsafeMutableRawPointer?,
    callback: SwiftArkUIRefreshCallback?
  ) {
    let activeSession = stateLock.withLock { session }
    activeSession?.setRefreshHandler(nil)
    refreshLock.withLock {
      refreshContext = context
      onRefresh = callback
    }
    if callback != nil {
      activeSession?.setRefreshHandler {
        notifyRefreshRequested()
      }
    }
  }

  private static func notifyRefreshRequested() {
    refreshLock.withLock {
      if let onRefresh {
        onRefresh(refreshContext)
      }
    }
  }

  fileprivate static func setDismissKeyboardCallback(
    context: UnsafeMutableRawPointer?,
    callback: SwiftArkUIRefreshCallback?
  ) {
    refreshLock.withLock {
      dismissContext = context
      onDismissKeyboard = callback
    }
    if callback != nil {
      ArkUIKeyboardController.shared.setDismissHandler {
        notifyDismissKeyboardRequested()
      }
    } else {
      ArkUIKeyboardController.shared.setDismissHandler(nil)
    }
  }

  private static func notifyDismissKeyboardRequested() {
    refreshLock.withLock {
      if let onDismissKeyboard {
        onDismissKeyboard(dismissContext)
      }
    }
  }

  fileprivate static func reportKeyboardHeight(
    heightVp: Double,
    viewportWidthVp: Double,
    viewportHeightVp: Double
  ) -> Int32 {
    let changed = ArkUIKeyboardController.shared.reportKeyboardHeight(
      heightVp,
      viewportWidthVp: viewportWidthVp,
      viewportHeightVp: viewportHeightVp
    )
    if changed {
      return renderIfNeeded()
    }
    return 0
  }

  fileprivate static func renderIfNeeded() -> Int32 {
    let activeSession = stateLock.withLock { session }
    guard let activeSession, !activeSession.terminated else { return 0 }
    guard let batch = activeSession.renderIfNeeded(forceFull: false) else { return 0 }
    deliver(batch)
    return batch.mode == NativeCommitMode.noop.rawValue ? 0 : 1
  }

  fileprivate static func dispatchEvent(json: String) -> Int32 {
    let activeSession = stateLock.withLock { session }
    guard let activeSession, !activeSession.terminated else { return -1 }
    do {
      let (handled, batch) = try activeSession.dispatchEventJSONAndRender(json)
      deliver(batch)
      return handled ? 1 : 0
    } catch {
      return -1
    }
  }

  fileprivate static func beginNewEpoch() -> Int32 {
    let activeSession = stateLock.withLock { session }
    guard let activeSession, !activeSession.terminated else { return 0 }
    activeSession.beginNewSessionEpoch()
    let batch = activeSession.render(forceFull: true)
    deliver(batch)
    return 1
  }

  fileprivate static func unmount() {
    let previous = stateLock.withLock { () -> ArkUISession? in
      let old = session
      session = nil
      callbackContext = nil
      onBatch = nil
      return old
    }
    previous?.setRefreshHandler(nil)
    ArkUIKeyboardController.shared.setDismissHandler(nil)
    refreshLock.withLock {
      refreshContext = nil
      onRefresh = nil
      dismissContext = nil
      onDismissKeyboard = nil
    }
    previous?.close()
  }
}

@_cdecl("swift_arkui_free_string")
public func swiftArkUIFreeString(_ ptr: UnsafeMutablePointer<CChar>?) {
  ptr?.deallocate()
}

@_cdecl("swift_arkui_get_schema_json")
public func swiftArkUIGetSchemaJson() -> UnsafeMutablePointer<CChar> {
  let json = NativeWireJSON.encodeSchema(ArkUISchema.schema)
  return SwiftArkUIHarmonyHost.allocateCString(json)
}

@_cdecl("swift_arkui_mount")
public func swiftArkUIMount(
  _ hostSchemaJSON: UnsafePointer<CChar>?,
  _ context: UnsafeMutableRawPointer?,
  _ onBatch: SwiftArkUIBatchCallback?
) -> UnsafeMutablePointer<CChar>? {
  guard let hostSchemaJSON, let onBatch else {
    return SwiftArkUIHarmonyHost.allocateCString("SwiftArkUIHarmonyHost: missing mount arguments")
  }
  let schemaStr = String(cString: hostSchemaJSON)
  if let error = SwiftArkUIHarmonyHost.mount(
    hostSchemaJSON: schemaStr,
    context: context,
    callback: onBatch
  ) {
    return SwiftArkUIHarmonyHost.allocateCString(error)
  }
  return nil
}

@_cdecl("swift_arkui_set_refresh_callback")
public func swiftArkUISetRefreshCallback(
  _ context: UnsafeMutableRawPointer?,
  _ onRefresh: SwiftArkUIRefreshCallback?
) {
  SwiftArkUIHarmonyHost.setRefreshCallback(context: context, callback: onRefresh)
}

@_cdecl("swift_arkui_set_dismiss_keyboard_callback")
public func swiftArkUISetDismissKeyboardCallback(
  _ context: UnsafeMutableRawPointer?,
  _ onDismiss: SwiftArkUIRefreshCallback?
) {
  SwiftArkUIHarmonyHost.setDismissKeyboardCallback(context: context, callback: onDismiss)
}

@_cdecl("swift_arkui_on_keyboard_height_change")
public func swiftArkUIOnKeyboardHeightChange(
  _ heightVp: Double,
  _ viewportWidthVp: Double,
  _ viewportHeightVp: Double
) -> Int32 {
  SwiftArkUIHarmonyHost.reportKeyboardHeight(
    heightVp: heightVp,
    viewportWidthVp: viewportWidthVp,
    viewportHeightVp: viewportHeightVp
  )
}

@_cdecl("swift_arkui_render_if_needed")
public func swiftArkUIRenderIfNeeded() -> Int32 {
  SwiftArkUIHarmonyHost.renderIfNeeded()
}

@_cdecl("swift_arkui_dispatch_event")
public func swiftArkUIDispatchEvent(_ eventJSON: UnsafePointer<CChar>?) -> Int32 {
  guard let eventJSON else { return -1 }
  return SwiftArkUIHarmonyHost.dispatchEvent(json: String(cString: eventJSON))
}

@_cdecl("swift_arkui_begin_new_epoch")
public func swiftArkUIBeginNewEpoch() -> Int32 {
  return SwiftArkUIHarmonyHost.beginNewEpoch()
}

@_cdecl("swift_arkui_configure_resources")
public func swiftArkUIConfigureResources(
  _ directory: UnsafePointer<CChar>?,
  _ language: UnsafePointer<CChar>?
) {
  let dir = directory.map(String.init(cString:)) ?? ""
  let lang = language.map(String.init(cString:))
  SwiftArkUIHarmonyHost.configureResources(directory: dir, preferredLanguage: lang)
}

@_cdecl("swift_arkui_unmount")
public func swiftArkUIUnmount() {
  SwiftArkUIHarmonyHost.unmount()
}
