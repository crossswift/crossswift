@_exported import Observation

@propertyWrapper @dynamicMemberLookup
public struct Bindable<Value: AnyObject & Observable> {
  public var wrappedValue: Value

  public init(wrappedValue: Value) {
    self.wrappedValue = wrappedValue
  }

  public init(_ wrappedValue: Value) {
    self.wrappedValue = wrappedValue
  }

  public init(_ projectedValue: Bindable<Value>) {
    self.wrappedValue = projectedValue.wrappedValue
  }

  public var projectedValue: Bindable<Value> { self }

  public subscript<Subject>(
    dynamicMember keyPath: ReferenceWritableKeyPath<Value, Subject>
  ) -> Binding<Subject> {
    let target = wrappedValue
    return Binding(
      get: { target[keyPath: keyPath] },
      set: { target[keyPath: keyPath] = $0 }
    )
  }
}

public protocol ObservableObject: AnyObject {}
public final class ObservableObjectPublisher: @unchecked Sendable {
  private let lock = NSLock()
  private let stateKey = StateRegistry.shared.makePublishedKey()
  private var listeners: [UUID: () -> Void] = [:]
  private var hasTrackedReaders = false

  public init() {}

  func _recordRead() {
    guard Thread.isMainThread, let graph = EvaluationGraph.active else { return }
    lock.lock()
    hasTrackedReaders = true
    lock.unlock()
    graph.read(stateKey)
  }

  public func send() {
    lock.lock()
    let current = Array(listeners.values)
    let tracked = hasTrackedReaders
    lock.unlock()
    for listener in current {
      listener()
    }
    let key = stateKey
    let notify: @MainActor () -> Void = {
      if tracked {
        StateRegistry.shared.notifyPublishedChange(key)
      } else {
        StateRegistry.shared.notifyChange()
      }
    }
    if Thread.isMainThread {
      MainActor.assumeIsolated { notify() }
    } else {
      Task { @MainActor in notify() }
    }
  }

  public func _subscribe(_ listener: @escaping () -> Void) -> () -> Void {
    let id = UUID()
    lock.lock()
    listeners[id] = listener
    lock.unlock()
    return { [weak self] in
      guard let self else { return }
      self.lock.lock()
      self.listeners.removeValue(forKey: id)
      self.lock.unlock()
    }
  }
}
private final class _ObservableObjectPublisherStore: @unchecked Sendable {
  static let shared = _ObservableObjectPublisherStore()

  private struct Entry {
    weak var owner: AnyObject?
    let publisher: ObservableObjectPublisher
  }

  private let lock = NSLock()
  private var entries: [ObjectIdentifier: Entry] = [:]
  private var insertCount = 0

  func publisher(for object: AnyObject) -> ObservableObjectPublisher {
    let key = ObjectIdentifier(object)
    lock.lock()
    defer { lock.unlock() }
    if let entry = entries[key], entry.owner === object {
      return entry.publisher
    }
    insertCount += 1
    if insertCount >= 64 {
      insertCount = 0
      entries = entries.filter { $0.value.owner != nil }
    }
    let publisher = ObservableObjectPublisher()
    entries[key] = Entry(owner: object, publisher: publisher)
    return publisher
  }
}

extension ObservableObject {
  public var objectWillChange: ObservableObjectPublisher {
    _ObservableObjectPublisherStore.shared.publisher(for: self)
  }
}
@propertyWrapper public struct Published<Value> {
  fileprivate final class Storage {
    let lock = NSLock()
    let key: StateKey
    var value: Value
    var listeners: [UUID: (Value) -> Void] = [:]
    init(_ value: Value) {
      self.key = StateRegistry.shared.makePublishedKey()
      self.value = value
    }

    func get() -> Value {
      if Thread.isMainThread {
        EvaluationGraph.active?.read(key)
      }
      lock.lock()
      defer { lock.unlock() }
      return value
    }

    func set(_ newValue: Value) {
      lock.lock()
      value = newValue
      let current = Array(listeners.values)
      lock.unlock()
      for listener in current {
        listener(newValue)
      }
    }

    func subscribe(_ listener: @escaping (Value) -> Void) -> () -> Void {
      let id = UUID()
      lock.lock()
      listeners[id] = listener
      let current = value
      lock.unlock()
      listener(current)
      return { [weak self] in
        guard let self else { return }
        self.lock.lock()
        self.listeners.removeValue(forKey: id)
        self.lock.unlock()
      }
    }
  }

  public struct Publisher {
    private let storage: Storage
    fileprivate init(storage: Storage) {
      self.storage = storage
    }

    public func _subscribe(_ listener: @escaping (Value) -> Void) -> () -> Void {
      storage.subscribe(listener)
    }
  }

  private let storage: Storage
  public var wrappedValue: Value {
    get { storage.get() }
    nonmutating set {
      storage.set(newValue)
      let key = storage.key
      if Thread.isMainThread {
        StateRegistry.shared.notifyPublishedChange(key)
      } else {
        Task { @MainActor in
          StateRegistry.shared.notifyPublishedChange(key)
        }
      }
    }
  }
  public var projectedValue: Publisher { Publisher(storage: storage) }
  public init(wrappedValue: Value) { storage = Storage(wrappedValue) }
  public init(initialValue: Value) { storage = Storage(initialValue) }
}
@propertyWrapper @dynamicMemberLookup public struct ObservedObject<Object: ObservableObject> {
  private var _wrappedValue: Object
  public var wrappedValue: Object {
    get {
      _wrappedValue.objectWillChange._recordRead()
      return _wrappedValue
    }
    set { _wrappedValue = newValue }
  }
  public init(wrappedValue: Object) { self._wrappedValue = wrappedValue }
  public init(initialValue: Object) { self._wrappedValue = initialValue }
  public var projectedValue: Self { self }
  public subscript<Value>(dynamicMember key: ReferenceWritableKeyPath<Object, Value>) -> Binding<
    Value
  > {
    let target = _wrappedValue
    return Binding(get: { target[keyPath: key] }, set: { target[keyPath: key] = $0 })
  }
}
public protocol DynamicProperty {
  mutating func update()
}

extension DynamicProperty {
  public mutating func update() {}
}

@propertyWrapper public struct StateObject<Object: ObservableObject>: _StateProperty, DynamicProperty {
  private final class Storage {
    let make: () -> Object
    var value: Object?
    init(make: @escaping () -> Object) { self.make = make }
    func get() -> Object {
      if let value { return value }
      let object = make()
      value = object
      return object
    }
  }
  private let storage: Storage
  public init(wrappedValue: @autoclosure @escaping () -> Object) {
    storage = Storage(make: wrappedValue)
  }
  public var wrappedValue: Object {
    let obj = storage.get()
    obj.objectWillChange._recordRead()
    return obj
  }
  public var projectedValue: ObservedObject<Object> { ObservedObject(wrappedValue: storage.get()) }
  func install(_ key: StateKey) {
    storage.value = StateRegistry.shared.installLazy(key) { storage.get() }
  }
}
protocol _EnvironmentProperty { func installEnvironment() }
@propertyWrapper @dynamicMemberLookup
public struct EnvironmentObject<Object: ObservableObject>: _EnvironmentProperty {
  private final class Storage { var object: Object? }
  private let storage = Storage()
  public init() {}
  public var wrappedValue: Object {
    guard
      let object = storage.object ?? EnvironmentValues.current.objects[
        ObjectIdentifier(Object.self)] as? Object
    else {
      preconditionFailure("Missing environment object \(Object.self)")
    }
    object.objectWillChange._recordRead()
    return object
  }
  public var projectedValue: ObservedObject<Object> { ObservedObject(wrappedValue: wrappedValue) }
  public subscript<Value>(dynamicMember key: KeyPath<Object, Value>) -> Value {
    wrappedValue[keyPath: key]
  }
  func installEnvironment() {
    storage.object = EnvironmentValues.current.objects[ObjectIdentifier(Object.self)] as? Object
  }
}
struct ObjectEnvironment<Content: View, Object: ObservableObject>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let object: Object
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    let old = EnvironmentValues.current
    EnvironmentValues.current.objects[ObjectIdentifier(Object.self)] = object
    defer { EnvironmentValues.current = old }
    return _render(content, path: path)
  }
}
extension View {
  public func environmentObject<Object: ObservableObject>(_ object: Object) -> some View {
    ObjectEnvironment(content: self, object: object)
  }

  public func environment<T: AnyObject & Observable>(_ object: T?) -> some View {
    ObservableEnvironment(content: self, object: object)
  }
}

struct ObservableEnvironment<Content: View, Object: AnyObject & Observable>: View, _PrimitiveView {
  typealias Body = Never
  let content: Content
  let object: Object?
  var body: Never { fatalError() }
  func _makeElement(path: ViewPath) -> Element {
    let old = EnvironmentValues.current
    if let object {
      EnvironmentValues.current.objects[ObjectIdentifier(Object.self)] = object
    } else {
      EnvironmentValues.current.objects.removeValue(forKey: ObjectIdentifier(Object.self))
    }
    defer { EnvironmentValues.current = old }
    return _render(content, path: path)
  }
}
