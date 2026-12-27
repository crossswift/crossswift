#if os(Windows)
  import WinSDK
#elseif canImport(Android)
  import Android
#elseif canImport(Musl)
  import Musl
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// Platform-independent non-recursive mutex with zero Foundation or Apple SDK dependencies.
package final class CoreLock: @unchecked Sendable {
  #if os(Windows)
    private var cs = CRITICAL_SECTION()
    package init() { InitializeCriticalSection(&cs) }
    deinit { DeleteCriticalSection(&cs) }
    package func lock() { EnterCriticalSection(&cs) }
    package func unlock() { LeaveCriticalSection(&cs) }
  #elseif os(WASI)
    package init() {}
    package func lock() {}
    package func unlock() {}
  #else
    private var mutex = pthread_mutex_t()
    package init() { pthread_mutex_init(&mutex, nil) }
    deinit { pthread_mutex_destroy(&mutex) }
    package func lock() { pthread_mutex_lock(&mutex) }
    package func unlock() { pthread_mutex_unlock(&mutex) }
  #endif

  package func withLock<R>(_ body: () throws -> R) rethrows -> R {
    lock()
    defer { unlock() }
    return try body()
  }
}

/// Platform-independent recursive mutex for serializing root session operations.
package final class CoreRecursiveLock: @unchecked Sendable {
  #if os(Windows)
    private var cs = CRITICAL_SECTION()
    package init() { InitializeCriticalSection(&cs) }
    deinit { DeleteCriticalSection(&cs) }
    package func lock() { EnterCriticalSection(&cs) }
    package func unlock() { LeaveCriticalSection(&cs) }
  #elseif os(WASI)
    package init() {}
    package func lock() {}
    package func unlock() {}
  #else
    private var mutex = pthread_mutex_t()
    package init() {
      var attr = pthread_mutexattr_t()
      pthread_mutexattr_init(&attr)
      pthread_mutexattr_settype(&attr, Int32(PTHREAD_MUTEX_RECURSIVE))
      pthread_mutex_init(&mutex, &attr)
      pthread_mutexattr_destroy(&attr)
    }
    deinit { pthread_mutex_destroy(&mutex) }
    package func lock() { pthread_mutex_lock(&mutex) }
    package func unlock() { pthread_mutex_unlock(&mutex) }
  #endif

  package func withLock<R>(_ body: () throws -> R) rethrows -> R {
    lock()
    defer { unlock() }
    return try body()
  }
}

/// Portable identifier for the current OS thread.
package struct CoreThreadToken: Equatable, @unchecked Sendable {
  #if os(Windows)
    private let id: DWORD
    package static func current() -> CoreThreadToken { CoreThreadToken(id: GetCurrentThreadId()) }
    package static func == (lhs: CoreThreadToken, rhs: CoreThreadToken) -> Bool { lhs.id == rhs.id }
  #elseif os(WASI)
    package static func current() -> CoreThreadToken { CoreThreadToken() }
    package static func == (lhs: CoreThreadToken, rhs: CoreThreadToken) -> Bool { true }
  #else
    private let id: pthread_t
    package static func current() -> CoreThreadToken { CoreThreadToken(id: pthread_self()) }
    package static func == (lhs: CoreThreadToken, rhs: CoreThreadToken) -> Bool {
      pthread_equal(lhs.id, rhs.id) != 0
    }
  #endif
}

/// Hook implemented by a runtime's evaluation context to observe `Binding` reads.
package protocol ReadTracker: AnyObject {
  func trackBinding<T>(_ read: () -> T) -> T
}

/// Thread-local, stack-scoped evaluation context for shared `Binding` read tracking.
/// Unlike a process-wide singleton, concurrent evaluations on separate threads stay
/// isolated and spawned asynchronous tasks never inherit an active tracker.
package enum ReadTracking {
  private final class TrackerBox {
    let tracker: any ReadTracker
    init(_ tracker: any ReadTracker) {
      self.tracker = tracker
    }
  }

  private final class Slot: @unchecked Sendable {
    #if os(Windows)
      private let key: DWORD = TlsAlloc()
      func get() -> UnsafeMutableRawPointer? { TlsGetValue(key) }
      func set(_ value: UnsafeMutableRawPointer?) { _ = TlsSetValue(key, value) }
    #elseif os(WASI)
      private var pointer: UnsafeMutableRawPointer?
      func get() -> UnsafeMutableRawPointer? { pointer }
      func set(_ value: UnsafeMutableRawPointer?) { pointer = value }
    #else
      private let key: pthread_key_t
      init() {
        var created = pthread_key_t()
        pthread_key_create(&created, nil)
        self.key = created
      }
      func get() -> UnsafeMutableRawPointer? { pthread_getspecific(key) }
      func set(_ value: UnsafeMutableRawPointer?) { _ = pthread_setspecific(key, value) }
    #endif
  }

  private static let slot = Slot()

  package static var currentTracker: (any ReadTracker)? {
    guard let raw = slot.get() else { return nil }
    return Unmanaged<TrackerBox>.fromOpaque(raw).takeUnretainedValue().tracker
  }

  package static func withTracker<R>(
    _ tracker: (any ReadTracker)?,
    _ body: () throws -> R
  ) rethrows -> R {
    let previous = slot.get()
    if let tracker {
      let box = TrackerBox(tracker)
      slot.set(Unmanaged.passUnretained(box).toOpaque())
      defer { slot.set(previous) }
      return try withExtendedLifetime(box) {
        try body()
      }
    } else {
      slot.set(nil)
      defer { slot.set(previous) }
      return try body()
    }
  }
}

/// Compares two arbitrary values using `Equatable` conformance when `lhs` conforms.
package func coreExistentialEquals(_ lhs: Any, _ rhs: Any) -> Bool {
  func openEqual<T: Equatable>(_ a: T, _ b: Any) -> Bool {
    guard let b = b as? T else { return false }
    return a == b
  }
  guard let eq = lhs as? any Equatable else { return false }
  return openEqual(eq, rhs)
}

/// Identifies a single mounted slot generation across all native state stores.
package struct StateMountID: Hashable, Sendable {
  package let storeID: UInt64
  package let generation: UInt64

  package init(storeID: UInt64, generation: UInt64) {
    self.storeID = storeID
    self.generation = generation
  }
}

/// Type-erased binding entry stored inside a `StateMountScope`.
package struct StateMountBinding: @unchecked Sendable {
  package let storageID: ObjectIdentifier
  package let locationID: Any
  package let binding: Any

  package init<Value>(
    storageID: ObjectIdentifier,
    locationID: Any,
    binding: Binding<Value>
  ) {
    self.storageID = storageID
    self.locationID = locationID
    self.binding = binding
  }
}

/// Immutable `@State` bindings mounted for a single component instance during a render pass.
/// Safe to capture in event handler closures and reactivate on any thread when dispatched.
package final class StateMountScope: @unchecked Sendable {
  package let entries: [StateMountBinding]

  package init(entries: [StateMountBinding]) {
    self.entries = entries
  }

  package func binding<Value>(
    for storageID: ObjectIdentifier,
    as type: Value.Type
  ) -> Binding<Value>? {
    for entry in entries where entry.storageID == storageID {
      if let typed = entry.binding as? Binding<Value> {
        return typed
      }
    }
    return nil
  }

  package func locationID(for storageID: ObjectIdentifier) -> Any? {
    for entry in entries where entry.storageID == storageID {
      return entry.locationID
    }
    return nil
  }
}

/// Thread-local, stack-scoped active mount context for `CrossUICore.State`.
///
/// Concurrent renders and event dispatches on separate threads remain isolated,
/// nested evaluations replace and restore the outer frame cleanly, and spawned
/// async tasks never inherit a stale thread-local frame.
package enum StateMountContext {
  private final class FrameBox {
    let scopes: [StateMountScope]
    init(_ scopes: [StateMountScope]) {
      self.scopes = scopes
    }
  }

  private final class Slot: @unchecked Sendable {
    #if os(Windows)
      private let key: DWORD = TlsAlloc()
      func get() -> UnsafeMutableRawPointer? { TlsGetValue(key) }
      func set(_ value: UnsafeMutableRawPointer?) { _ = TlsSetValue(key, value) }
    #elseif os(WASI)
      private var pointer: UnsafeMutableRawPointer?
      func get() -> UnsafeMutableRawPointer? { pointer }
      func set(_ value: UnsafeMutableRawPointer?) { pointer = value }
    #else
      private let key: pthread_key_t
      init() {
        var created = pthread_key_t()
        pthread_key_create(&created, nil)
        self.key = created
      }
      func get() -> UnsafeMutableRawPointer? { pthread_getspecific(key) }
      func set(_ value: UnsafeMutableRawPointer?) { _ = pthread_setspecific(key, value) }
    #endif
  }

  private static let slot = Slot()

  package static func binding<Value>(
    for storageID: ObjectIdentifier,
    as type: Value.Type
  ) -> Binding<Value>? {
    guard let raw = slot.get() else { return nil }
    let scopes = Unmanaged<FrameBox>.fromOpaque(raw).takeUnretainedValue().scopes
    for scope in scopes.reversed() {
      if let found = scope.binding(for: storageID, as: type) {
        return found
      }
    }
    return nil
  }

  package static func locationID(for storageID: ObjectIdentifier) -> Any? {
    guard let raw = slot.get() else { return nil }
    let scopes = Unmanaged<FrameBox>.fromOpaque(raw).takeUnretainedValue().scopes
    for scope in scopes.reversed() {
      if let found = scope.locationID(for: storageID) {
        return found
      }
    }
    return nil
  }

  package static func withScopes<R>(
    _ scopes: [StateMountScope],
    _ body: () throws -> R
  ) rethrows -> R {
    let previous = slot.get()
    if scopes.isEmpty {
      slot.set(nil)
      defer { slot.set(previous) }
      return try body()
    }
    let box = FrameBox(scopes)
    return try withExtendedLifetime(box) {
      slot.set(Unmanaged.passUnretained(box).toOpaque())
      defer { slot.set(previous) }
      return try body()
    }
  }
}
