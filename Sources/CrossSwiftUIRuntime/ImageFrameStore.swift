/// Process-local store for images the runtime hands to a native host as bytes
/// instead of a file path.
///
/// `Image(data:)` registers its JPEG/PNG/HEIF payload here and puts the
/// returned `mem://` token on the node. Hosts resolve that token back to bytes
/// and decode in memory, so a live viewfinder frame never has to be written to
/// a temporary file and polled back from disk. Entries are content-addressed
/// per `key`: storing identical bytes for the same key returns the previous
/// token, so re-evaluating a view does not invalidate the host's decoded copy.
///
/// Both the streaming history queue and the distinct-key table are bounded by
/// entry count and byte budgets (with LRU eviction on distinct keys), ensuring
/// repeated `NativeAPI.Image.swiftUIImage` conversions and memory frame reuse
/// never grow process memory without bound.
public final class ImageFrameStore: @unchecked Sendable {
  public static let shared = ImageFrameStore()

  private struct Entry {
    let path: String
    let data: Data
  }

  private let lock = NSLock()
  private var latestByKey: [String: Entry] = [:]
  private var keyOrder: [String] = []
  private var latestBytes = 0
  private var history: [Entry] = []
  private var historyBytes = 0
  private var nextSequence: UInt64 = 1
  /// Old tokens stay resolvable for a few frames so a host still rendering
  /// the previous tree can finish its decode. History is bounded by both
  /// count and total payload bytes: viewfinders send small JPEGs, while a
  /// caller passing full-resolution frames must not retain eight copies.
  private let historyLimit: Int
  /// Maximum number of distinct keys retained simultaneously in `latestByKey`.
  private let keyLimit: Int
  private let byteLimit: Int

  internal init(
    historyLimit: Int = 8,
    keyLimit: Int = 128,
    byteLimit: Int = 32 * 1024 * 1024
  ) {
    self.historyLimit = max(1, historyLimit)
    self.keyLimit = max(1, keyLimit)
    self.byteLimit = max(1, byteLimit)
  }

  /// Computes a deterministic content-addressed key for encoded image bytes
  /// using 64-bit FNV-1a hashing combined with payload length.
  public static func contentKey(for data: Data, namespace: String = "frame") -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    data.withUnsafeBytes { raw in
      for byte in raw {
        hash ^= UInt64(byte)
        hash &*= 0x0000_0100_0000_01b3
      }
    }
    return "\(namespace)://\(data.count)_\(String(hash, radix: 16))"
  }

  /// Registers `data` under `key` and returns the `mem://` node path.
  public func store(_ data: Data, key: String = "image") -> String {
    lock.lock()
    defer { lock.unlock() }
    if let current = latestByKey[key], current.data == data {
      touchKeyLocked(key)
      return current.path
    }
    let sequence = nextSequence
    nextSequence &+= 1
    let path = "mem://frame/\(sequence)"
    let entry = Entry(path: path, data: data)

    if let replaced = latestByKey[key] {
      latestBytes -= replaced.data.count
    }
    latestByKey[key] = entry
    latestBytes += entry.data.count
    touchKeyLocked(key)

    history.append(entry)
    historyBytes += entry.data.count

    // Keep at least the newest entry for the current decode handoff; the
    // latest-per-key map still resolves it after older frames age out.
    while history.count > historyLimit || (historyBytes > byteLimit && history.count > 1) {
      let evicted = history.removeFirst()
      historyBytes -= evicted.data.count
    }

    // Evict least-recently-used distinct keys so converting many unique images
    // never retains unbounded memory.
    while keyOrder.count > keyLimit || (latestBytes > byteLimit && keyOrder.count > 1) {
      let oldestKey = keyOrder.removeFirst()
      if let evicted = latestByKey.removeValue(forKey: oldestKey) {
        latestBytes -= evicted.data.count
      }
    }

    return path
  }

  /// Resolves a `mem://` node path back to the bytes registered for it.
  public func bytes(for path: String) -> Data? {
    guard path.hasPrefix("mem://") else { return nil }
    lock.lock()
    defer { lock.unlock() }
    if let last = history.last(where: { $0.path == path }) {
      return last.data
    }
    for (key, entry) in latestByKey where entry.path == path {
      touchKeyLocked(key)
      return entry.data
    }
    return nil
  }

  package var storedKeyCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return latestByKey.count
  }

  package var historyCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return history.count
  }

  package var retainedByteCount: Int {
    lock.lock()
    defer { lock.unlock() }
    var seenPaths = Set<String>()
    var total = 0
    for entry in latestByKey.values {
      if seenPaths.insert(entry.path).inserted {
        total += entry.data.count
      }
    }
    for entry in history {
      if seenPaths.insert(entry.path).inserted {
        total += entry.data.count
      }
    }
    return total
  }

  package func removeAll() {
    lock.lock()
    defer { lock.unlock() }
    latestByKey.removeAll(keepingCapacity: false)
    keyOrder.removeAll(keepingCapacity: false)
    latestBytes = 0
    history.removeAll(keepingCapacity: false)
    historyBytes = 0
  }

  private func touchKeyLocked(_ key: String) {
    if let existingIdx = keyOrder.firstIndex(of: key) {
      keyOrder.remove(at: existingIdx)
    }
    keyOrder.append(key)
  }
}
