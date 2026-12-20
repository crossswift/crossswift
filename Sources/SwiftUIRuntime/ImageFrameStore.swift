import Foundation

/// Process-local store for images the runtime hands to a native host as bytes
/// instead of a file path.
///
/// `Image(data:)` registers its JPEG/PNG/HEIF payload here and puts the
/// returned `mem://` token on the node. Hosts resolve that token back to bytes
/// and decode in memory, so a live viewfinder frame never has to be written to
/// a temporary file and polled back from disk. Entries are content-addressed
/// per `key`: storing identical bytes for the same key returns the previous
/// token, so re-evaluating a view does not invalidate the host's decoded copy.
public final class ImageFrameStore: @unchecked Sendable {
  public static let shared = ImageFrameStore()

  private struct Entry {
    let path: String
    let data: Data
  }

  private let lock = NSLock()
  private var latestByKey: [String: Entry] = [:]
  private var history: [Entry] = []
  private var nextSequence: UInt64 = 1
  /// Old tokens stay resolvable for a few frames so a host still rendering
  /// the previous tree can finish its decode. Each entry keeps the JPEG
  /// payload alive until it ages out.
  private let historyLimit = 8

  private init() {}

  /// Registers `data` under `key` and returns the `mem://` node path.
  public func store(_ data: Data, key: String = "image") -> String {
    lock.lock()
    defer { lock.unlock() }
    if let current = latestByKey[key], current.data == data {
      return current.path
    }
    let sequence = nextSequence
    nextSequence &+= 1
    let path = "mem://frame/\(sequence)"
    let entry = Entry(path: path, data: data)
    latestByKey[key] = entry
    history.append(entry)
    if history.count > historyLimit {
      history.removeFirst(history.count - historyLimit)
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
    for entry in latestByKey.values where entry.path == path {
      return entry.data
    }
    return nil
  }
}
