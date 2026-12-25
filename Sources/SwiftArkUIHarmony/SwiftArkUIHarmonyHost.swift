import SwiftArkUI

/// C callback invoked by `SwiftArkUIHarmonyHost` whenever Swift produces a
/// non-noop `NativeCommitBatch` JSON payload for the ArkTS dispatcher.
public typealias SwiftArkUIBatchCallback = @convention(c) (
  UnsafeMutableRawPointer?,
  UnsafePointer<CChar>
) -> Void

/// HarmonyOS Channel-B host runtime bridge for `SwiftArkUI`.
/// Pure Swift standard library (zero Foundation / zero UIKit / zero SwiftUI)
/// so it cross-compiles cleanly to `aarch64-swift-linux-musl` and links into
/// a HarmonyOS Stage N-API shared library.
public enum SwiftArkUIHarmonyHost {
  private static var rootBuilder: (() -> any ArkUIElement)?
  private static var session: ArkUISession?
  private static var callbackContext: UnsafeMutableRawPointer?
  private static var onBatch: SwiftArkUIBatchCallback?

  /// Registers the root `SwiftArkUI` view builder before the ArkTS host mounts.
  public static func registerRoot(@ArkUIBuilder _ builder: @escaping () -> any ArkUIElement) {
    rootBuilder = builder
  }

  /// Marks the active `ArkUISession` dirty and flushes a `delta`/`full` batch
  /// if mounted.
  public static func markDirty() {
    session?.markDirty()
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
    guard batch.mode != "noop", let session, let onBatch else { return }
    let json = session.encodeBatchJSON(batch)
    json.withCString { cStr in
      onBatch(callbackContext, cStr)
    }
  }

  fileprivate static func mount(
    hostSchemaJSON: String,
    context: UnsafeMutableRawPointer?,
    callback: SwiftArkUIBatchCallback
  ) -> String? {
    guard let builder = rootBuilder else {
      return "SwiftArkUIHarmonyHost: no root registered before mount"
    }
    let hostSchema: ToolkitSchema
    do {
      hostSchema = try NativeWireJSON.decodeSchema(hostSchemaJSON)
    } catch {
      return "SwiftArkUIHarmonyHost: invalid host schema JSON (\(error))"
    }

    let newSession = ArkUISession(root: builder)
    do {
      try newSession.validateHandshake(hostSchema: hostSchema)
    } catch {
      return "SwiftArkUIHarmonyHost: handshake failed (\(error))"
    }

    session = newSession
    callbackContext = context
    onBatch = callback

    let initialBatch = newSession.render(forceFull: true)
    deliver(initialBatch)
    return nil
  }

  fileprivate static func dispatchEvent(json: String) -> Int32 {
    guard let session, !session.terminated else { return -1 }
    do {
      let handled = try session.dispatchEventJSON(json)
      let batch = session.render(forceFull: false)
      deliver(batch)
      return handled ? 1 : 0
    } catch {
      return -1
    }
  }

  fileprivate static func beginNewEpoch() -> Int32 {
    guard let session, !session.terminated else { return 0 }
    session.beginNewSessionEpoch()
    let batch = session.render(forceFull: true)
    deliver(batch)
    return 1
  }

  fileprivate static func unmount() {
    session = nil
    callbackContext = nil
    onBatch = nil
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

@_cdecl("swift_arkui_dispatch_event")
public func swiftArkUIDispatchEvent(_ eventJSON: UnsafePointer<CChar>?) -> Int32 {
  guard let eventJSON else { return -1 }
  return SwiftArkUIHarmonyHost.dispatchEvent(json: String(cString: eventJSON))
}

@_cdecl("swift_arkui_begin_new_epoch")
public func swiftArkUIBeginNewEpoch() -> Int32 {
  return SwiftArkUIHarmonyHost.beginNewEpoch()
}

@_cdecl("swift_arkui_unmount")
public func swiftArkUIUnmount() {
  SwiftArkUIHarmonyHost.unmount()
}
