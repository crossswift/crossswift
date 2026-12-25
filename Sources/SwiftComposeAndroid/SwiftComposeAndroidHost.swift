import CSwiftComposeAndroid
import SwiftCompose

/// Android JNI host adapter for a Channel-B `SwiftCompose` `ComposeSession`.
/// Bridges the zero-platform-dependency `SwiftCompose` runtime to the generated
/// Kotlin `ComposeWireStore` / `ComposeToolkitRoot` dispatcher over UTF-16 JNI strings.
public final class SwiftComposeAndroidHost {
  public let session: ComposeSession

  public init(session: ComposeSession) {
    self.session = session
  }

  public convenience init(@ComposeBuilder root: @escaping () -> any ComposeElement) {
    self.init(session: ComposeSession(root: root))
  }

  /// Retains a new host instance and returns an opaque handle for Kotlin/JNI.
  public static func retain(session: ComposeSession) -> Int64 {
    let host = SwiftComposeAndroidHost(session: session)
    let raw = Unmanaged.passRetained(host).toOpaque()
    return Int64(Int(bitPattern: raw))
  }

  /// Retains a new host instance from a declarative `SwiftCompose` root builder.
  public static func retain(@ComposeBuilder root: @escaping () -> any ComposeElement) -> Int64 {
    retain(session: ComposeSession(root: root))
  }

  static func fromHandle(_ handle: Int64) -> Unmanaged<SwiftComposeAndroidHost>? {
    guard handle != 0, let ptr = UnsafeMutableRawPointer(bitPattern: Int(handle)) else {
      return nil
    }
    return Unmanaged<SwiftComposeAndroidHost>.fromOpaque(ptr)
  }

  public func schemaJSON() -> String {
    NativeWireJSON.encodeSchema(session.schema)
  }

  public func validateHandshake(hostSchemaJSON: String) -> String? {
    do {
      let hostSchema = try NativeWireJSON.decodeSchema(hostSchemaJSON)
      try session.validateHandshake(hostSchema: hostSchema)
      return nil
    } catch {
      return "\(error)"
    }
  }

  public func renderJSON(forceFull: Bool) -> String {
    let batch = session.render(forceFull: forceFull)
    return session.encodeBatchJSON(batch)
  }

  public func dispatchEventAndRenderJSON(eventJSON: String) -> String {
    _ = try? session.dispatchEventJSON(eventJSON)
    let batch = session.render(forceFull: false)
    return session.encodeBatchJSON(batch)
  }

  public func beginNewSessionEpochAndRenderJSON() -> String {
    session.beginNewSessionEpoch()
    let batch = session.render(forceFull: true)
    return session.encodeBatchJSON(batch)
  }
}

// MARK: - JNI String Marshaling

private func makeJNIString(_ env: SwiftComposeJNIEnv?, _ string: String) -> SwiftComposeJString? {
  guard let env else { return nil }
  let units = Array(string.utf16)
  return units.withUnsafeBufferPointer { buf in
    sc_jni_new_string_utf16(env, buf.baseAddress, Int32(buf.count))
  }
}

private func readJNIString(_ env: SwiftComposeJNIEnv?, _ jstr: SwiftComposeJString?) -> String? {
  guard let env, let jstr else { return nil }
  var length: Int32 = 0
  guard let ptr = sc_jni_get_string_utf16(env, jstr, &length) else { return nil }
  defer { sc_jni_release_string_utf16(env, jstr, ptr) }
  let buffer = UnsafeBufferPointer(start: ptr, count: Int(length))
  return String(decoding: buffer, as: UTF16.self)
}

// MARK: - JNI Exports (`dev.crossswiftui.compose.SwiftComposeBridge`)

@_cdecl("Java_dev_crossswiftui_compose_SwiftComposeBridge_nativeSchemaJson")
public func swiftComposeNativeSchemaJson(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return nil }
  return makeJNIString(env, ref.takeUnretainedValue().schemaJSON())
}

@_cdecl("Java_dev_crossswiftui_compose_SwiftComposeBridge_nativeValidateHandshake")
public func swiftComposeNativeValidateHandshake(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong,
  _ hostSchemaJson: SwiftComposeJString?
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else {
    return makeJNIString(env, "Invalid SwiftComposeAndroidHost handle")
  }
  guard let json = readJNIString(env, hostSchemaJson) else {
    return makeJNIString(env, "Missing host schema JSON")
  }
  if let error = ref.takeUnretainedValue().validateHandshake(hostSchemaJSON: json) {
    return makeJNIString(env, error)
  }
  return nil
}

@_cdecl("Java_dev_crossswiftui_compose_SwiftComposeBridge_nativeRender")
public func swiftComposeNativeRender(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong,
  _ forceFull: SwiftComposeJBoolean
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return nil }
  let json = ref.takeUnretainedValue().renderJSON(forceFull: forceFull != 0)
  return makeJNIString(env, json)
}

@_cdecl("Java_dev_crossswiftui_compose_SwiftComposeBridge_nativeDispatchEvent")
public func swiftComposeNativeDispatchEvent(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong,
  _ eventJson: SwiftComposeJString?
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return nil }
  guard let json = readJNIString(env, eventJson) else { return nil }
  let batchJSON = ref.takeUnretainedValue().dispatchEventAndRenderJSON(eventJSON: json)
  return makeJNIString(env, batchJSON)
}

@_cdecl("Java_dev_crossswiftui_compose_SwiftComposeBridge_nativeBeginNewSessionEpoch")
public func swiftComposeNativeBeginNewSessionEpoch(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return nil }
  let batchJSON = ref.takeUnretainedValue().beginNewSessionEpochAndRenderJSON()
  return makeJNIString(env, batchJSON)
}

@_cdecl("Java_dev_crossswiftui_compose_SwiftComposeBridge_nativeDestroy")
public func swiftComposeNativeDestroy(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong
) {
  _ = env
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return }
  ref.release()
}
