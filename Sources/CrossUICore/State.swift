/// Reactive state property wrapper shared by `CrossSwiftUIRuntime`, `SwiftCompose`,
/// and `SwiftArkUI`.
///
/// Before a view is mounted, reads and writes operate on local storage holding the
/// initial value. Once mounted into a root store, reads and writes resolve through
/// the active thread-local mount scope (for shared or reused view values and native
/// event handlers) or the unique mounted binding (for single-mount views and
/// `CrossSwiftUIRuntime`). Writing to a mounted state never pollutes `localValue`.
@propertyWrapper
public struct State<Value>: @unchecked Sendable {
  private final class Storage: @unchecked Sendable {
    private enum Attachment {
      case unmounted
      /// Explicitly connected via `connect` (used by `CrossSwiftUIRuntime` and tests).
      /// `lastValue` caches the latest written value so same-location remounts and
      /// unmounted fallback reads preserve state without polluting `localValue`.
      case connected(
        locationID: Any,
        read: (Value) -> Value,
        write: (Value) -> Void,
        lastValue: Value?
      )
      /// Mounted at a single native slot `(storeID, generation)`.
      case singleMount(mountID: StateMountID, locationID: Any, binding: Binding<Value>)
      /// Mounted at more than one distinct slot or generation (e.g. reused across roots,
      /// siblings, or unmount/remount cycles). Direct outside-scope access is inert so
      /// later mounts cannot hijack existing closures or pollute `localValue`.
      case multipleMounts
    }

    private let lock = CoreLock()
    private var localValue: Value
    private var attachment: Attachment = .unmounted

    init(_ value: Value) {
      self.localValue = value
    }

    var id: ObjectIdentifier { ObjectIdentifier(self) }

    func connect(
      _ locationID: Any,
      read: @escaping (Value) -> Value,
      write: @escaping (Value) -> Void,
      seedValue: Value? = nil
    ) {
      let discarded: Attachment = lock.withLock {
        let old = attachment
        attachment = .connected(
          locationID: locationID,
          read: read,
          write: write,
          lastValue: seedValue
        )
        return old
      }
      withExtendedLifetime(discarded) {}
    }

    func attachMount(
      mountID: StateMountID,
      locationID: Any,
      binding: Binding<Value>
    ) {
      let discarded: Attachment? = lock.withLock {
        switch attachment {
        case .unmounted:
          attachment = .singleMount(mountID: mountID, locationID: locationID, binding: binding)
          return nil
        case .singleMount(let existingID, _, _):
          if existingID == mountID {
            return nil
          }
          let old = attachment
          attachment = .multipleMounts
          return old
        case .connected:
          let old = attachment
          attachment = .multipleMounts
          return old
        case .multipleMounts:
          return nil
        }
      }
      withExtendedLifetime(discarded) {}
    }

    func currentLocationID() -> Any? {
      if let scoped = StateMountContext.locationID(for: id) {
        return scoped
      }
      return lock.withLock {
        switch attachment {
        case .connected(let locationID, _, _, _), .singleMount(_, let locationID, _):
          return locationID
        case .unmounted, .multipleMounts:
          return nil
        }
      }
    }

    func readLocal() -> Value {
      lock.withLock { localValue }
    }

    func connectedValue<Location: Equatable>(for locationID: Location) -> Value? {
      let candidate: (locationID: Any, lastValue: Value)? = lock.withLock {
        guard case .connected(let existingLocationID, _, _, let lastValue) = attachment,
              let lastValue
        else {
          return nil
        }
        return (existingLocationID, lastValue)
      }
      guard let candidate,
            let existing = candidate.locationID as? Location,
            existing == locationID
      else {
        return nil
      }
      return candidate.lastValue
    }

    private enum ReadResolution {
      case connected((Value) -> Value, Value)
      case binding(Binding<Value>)
      case local(Value)
    }

    func read() -> Value {
      if let scoped = StateMountContext.binding(for: id, as: Value.self) {
        return scoped.getter()
      }
      let resolved: ReadResolution = lock.withLock {
        switch attachment {
        case .connected(_, let read, _, let lastValue):
          return .connected(read, lastValue ?? localValue)
        case .singleMount(_, _, let binding):
          return .binding(binding)
        case .unmounted, .multipleMounts:
          return .local(localValue)
        }
      }
      switch resolved {
      case .connected(let read, let fallback):
        return read(fallback)
      case .binding(let binding):
        return binding.getter()
      case .local(let value):
        return value
      }
    }

    func write(_ newValue: Value) {
      if let scoped = StateMountContext.binding(for: id, as: Value.self) {
        scoped.setter(newValue)
        return
      }
      let outcome: (writer: ((Value) -> Void)?, discardedValue: Value?) = lock.withLock {
        switch attachment {
        case .connected(let locationID, let read, let write, let oldLastValue):
          attachment = .connected(
            locationID: locationID,
            read: read,
            write: write,
            lastValue: newValue
          )
          return (write, oldLastValue)
        case .singleMount(_, _, let binding):
          return (binding.setter, nil)
        case .unmounted:
          let oldLocal = localValue
          localValue = newValue
          return (nil, oldLocal)
        case .multipleMounts:
          return (nil, nil)
        }
      }
      outcome.writer?(newValue)
      withExtendedLifetime(outcome.discardedValue) {}
    }

    func projectedBinding() -> Binding<Value> {
      if let scoped = StateMountContext.binding(for: id, as: Value.self) {
        return scoped
      }
      let resolved: (binding: Binding<Value>?, inertValue: Value?) = lock.withLock {
        switch attachment {
        case .singleMount(_, _, let binding):
          return (binding, nil)
        case .multipleMounts:
          return (nil, localValue)
        case .unmounted, .connected:
          return (nil, nil)
        }
      }
      if let binding = resolved.binding {
        return binding
      }
      if let inertValue = resolved.inertValue {
        return Binding(get: { inertValue }, set: { _ in })
      }
      return Binding(
        get: { self.read() },
        set: { self.write($0) }
      )
    }
  }

  private let storage: Storage

  public init(wrappedValue: Value) {
    self.storage = Storage(wrappedValue)
  }

  public init(initialValue: Value) {
    self.init(wrappedValue: initialValue)
  }

  package var storageID: ObjectIdentifier {
    storage.id
  }

  package func connect(_ locationID: Any, _ binding: Binding<Value>) {
    storage.connect(
      locationID,
      read: { _ in binding.getter() },
      write: binding.setter,
      seedValue: nil
    )
  }

  package func connect(
    _ locationID: Any,
    read: @escaping (Value) -> Value,
    write: @escaping (Value) -> Void,
    seedValue: Value? = nil
  ) {
    storage.connect(locationID, read: read, write: write, seedValue: seedValue)
  }

  package func connectedValue<Location: Equatable>(for locationID: Location) -> Value? {
    storage.connectedValue(for: locationID)
  }

  package func attachMount(
    mountID: StateMountID,
    locationID: Any,
    binding: Binding<Value>
  ) {
    storage.attachMount(mountID: mountID, locationID: locationID, binding: binding)
  }

  package var locationID: Any? {
    storage.currentLocationID()
  }

  package var initialValue: Value {
    storage.readLocal()
  }

  public var wrappedValue: Value {
    get { storage.read() }
    nonmutating set { storage.write(newValue) }
  }

  public var projectedValue: Binding<Value> {
    storage.projectedBinding()
  }
}
