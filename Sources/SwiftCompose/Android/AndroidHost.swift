import CrossUICore
import CSwiftComposeAndroid
import SwiftCompose

/// Android JNI host adapter for a `SwiftCompose` `ComposeSession`.
/// Bridges the zero-platform-dependency `SwiftCompose` runtime to the generated
/// Kotlin `ComposeWireStore` / `ComposeRoot` dispatcher over UTF-16 JNI strings.
public final class SwiftComposeAndroidHost: @unchecked Sendable {
  public let session: ComposeSession
  private let refreshLock = CoreLock()
  private var jniRefreshListener: OpaquePointer?
  private var jniDismissKeyboardListener: OpaquePointer?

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

  public func setRefreshCallback(_ callback: (@Sendable () -> Void)?) {
    session.setRefreshHandler(callback)
  }

  public func renderJSON(forceFull: Bool) -> String {
    let batch = session.render(forceFull: forceFull)
    return session.encodeBatchJSON(batch)
  }

  public func renderIfNeededJSON() -> String? {
    guard let batch = session.renderIfNeeded(forceFull: false),
          batch.mode != NativeCommitMode.noop.rawValue
    else {
      return nil
    }
    return session.encodeBatchJSON(batch)
  }

  public func dispatchEventAndRenderJSON(eventJSON: String) -> String {
    if let (_, batch) = try? session.dispatchEventJSONAndRender(eventJSON) {
      return session.encodeBatchJSON(batch)
    }
    let batch = session.render(forceFull: false)
    return session.encodeBatchJSON(batch)
  }

  public func beginNewSessionEpochAndRenderJSON() -> String {
    session.beginNewSessionEpoch()
    let batch = session.render(forceFull: true)
    return session.encodeBatchJSON(batch)
  }

  fileprivate func installJNIRefreshListener(
    env: SwiftComposeJNIEnv?,
    runnable: SwiftComposeJObject?
  ) {
    let nextListener = runnable.flatMap { sc_jni_create_refresh_listener(env, $0) }
    session.setRefreshHandler(nil)
    let previous = refreshLock.withLock { () -> OpaquePointer? in
      let old = jniRefreshListener
      jniRefreshListener = nextListener
      return old
    }
    if let previous {
      sc_jni_destroy_refresh_listener(env, previous)
    }
    if nextListener != nil {
      session.setRefreshHandler { [weak self] in
        self?.invokeJNIRefreshListener()
      }
    }
  }

  private func invokeJNIRefreshListener() {
    refreshLock.withLock {
      if let listener = jniRefreshListener {
        sc_jni_invoke_refresh_listener(listener)
      }
    }
  }

  fileprivate func installJNIDismissKeyboardListener(
    env: SwiftComposeJNIEnv?,
    runnable: SwiftComposeJObject?
  ) {
    let nextListener = runnable.flatMap { sc_jni_create_refresh_listener(env, $0) }
    ComposeKeyboardController.shared.setDismissHandler(nil)
    let previous = refreshLock.withLock { () -> OpaquePointer? in
      let old = jniDismissKeyboardListener
      jniDismissKeyboardListener = nextListener
      return old
    }
    if let previous {
      sc_jni_destroy_refresh_listener(env, previous)
    }
    if nextListener != nil {
      ComposeKeyboardController.shared.setDismissHandler { [weak self] in
        self?.invokeJNIDismissKeyboardListener()
      }
    }
  }

  private func invokeJNIDismissKeyboardListener() {
    refreshLock.withLock {
      if let listener = jniDismissKeyboardListener {
        sc_jni_invoke_refresh_listener(listener)
      }
    }
  }

  fileprivate func destroy(env: SwiftComposeJNIEnv?) {
    session.setRefreshHandler(nil)
    ComposeKeyboardController.shared.setDismissHandler(nil)
    session.close()
    let (previousRefresh, previousDismiss) = refreshLock.withLock { () -> (OpaquePointer?, OpaquePointer?) in
      let oldRefresh = jniRefreshListener
      let oldDismiss = jniDismissKeyboardListener
      jniRefreshListener = nil
      jniDismissKeyboardListener = nil
      return (oldRefresh, oldDismiss)
    }
    if let previousRefresh {
      sc_jni_destroy_refresh_listener(env, previousRefresh)
    }
    if let previousDismiss {
      sc_jni_destroy_refresh_listener(env, previousDismiss)
    }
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

// MARK: - JNI Exports (`dev.crossswift.compose.ComposeBridge`)

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeSchemaJson")
public func swiftComposeNativeSchemaJson(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return nil }
  return makeJNIString(env, ref.takeUnretainedValue().schemaJSON())
}

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeValidateHandshake")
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

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeSetRefreshCallback")
public func swiftComposeNativeSetRefreshCallback(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong,
  _ runnable: SwiftComposeJObject?
) {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return }
  ref.takeUnretainedValue().installJNIRefreshListener(env: env, runnable: runnable)
}

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeSetDismissKeyboardCallback")
public func swiftComposeNativeSetDismissKeyboardCallback(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong,
  _ runnable: SwiftComposeJObject?
) {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return }
  ref.takeUnretainedValue().installJNIDismissKeyboardListener(env: env, runnable: runnable)
}

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeOnKeyboardHeightChanged")
public func swiftComposeNativeOnKeyboardHeightChanged(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong,
  _ heightDp: SwiftComposeJDouble,
  _ viewportWidthDp: SwiftComposeJDouble,
  _ viewportHeightDp: SwiftComposeJDouble
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return nil }
  let changed = ComposeKeyboardController.shared.reportKeyboardHeight(
    heightDp,
    viewportWidthDp: viewportWidthDp,
    viewportHeightDp: viewportHeightDp
  )
  guard changed, let json = ref.takeUnretainedValue().renderIfNeededJSON() else { return nil }
  return makeJNIString(env, json)
}

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeSetSystemTheme")
public func swiftComposeNativeSetSystemTheme(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong,
  _ isDark: SwiftComposeJBoolean,
  _ lightColors: SwiftComposeJString?,
  _ darkColors: SwiftComposeJString?
) {
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return }
  ref.takeUnretainedValue().session.updateSystemTheme(ComposeSystemTheme(
    isDark: isDark != 0,
    light: readJNIString(env, lightColors) ?? "",
    dark: readJNIString(env, darkColors) ?? ""
  ))
}

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeRender")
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

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeRenderIfNeeded")
public func swiftComposeNativeRenderIfNeeded(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong
) -> SwiftComposeJString? {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return nil }
  guard let json = ref.takeUnretainedValue().renderIfNeededJSON() else { return nil }
  return makeJNIString(env, json)
}

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeDispatchEvent")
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

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeBeginNewSessionEpoch")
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

@_cdecl("Java_dev_crossswift_compose_ComposeBridge_nativeDestroy")
public func swiftComposeNativeDestroy(
  _ env: SwiftComposeJNIEnv?,
  _ clazz: SwiftComposeJObject?,
  _ handle: SwiftComposeJLong
) {
  _ = clazz
  guard let ref = SwiftComposeAndroidHost.fromHandle(handle) else { return }
  ref.takeUnretainedValue().destroy(env: env)
  ref.release()
}
