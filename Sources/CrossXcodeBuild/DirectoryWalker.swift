import Foundation

/// Control flow returned by a `DirectoryWalker.walk` visitor.
public enum DirectoryWalkDecision: Sendable {
  case descend
  case skipDescendants
  case stop
}

/// Windows-safe recursive directory walker built on `contentsOfDirectory`.
///
/// Avoids `FileManager.enumerator` + `skipDescendants()`, which triggers a
/// `swift-foundation` bug on Windows where skipping a bundle directory (such as
/// `Assets.xcassets`) also skips descendants of subsequent sibling directories.
public enum DirectoryWalker {
  public static func walk(
    at root: URL,
    skipsHiddenFiles: Bool = true,
    includingPropertiesForKeys keys: [URLResourceKey] = [],
    visit: (URL, Bool) throws -> DirectoryWalkDecision
  ) rethrows {
    let fm = FileManager.default
    var rootIsDir: ObjCBool = false
    guard fm.fileExists(atPath: root.path, isDirectory: &rootIsDir), rootIsDir.boolValue else {
      return
    }
    var resourceKeys = Set(keys)
    resourceKeys.insert(.isDirectoryKey)
    let keyList = Array(resourceKeys)
    let options: FileManager.DirectoryEnumerationOptions = skipsHiddenFiles ? [.skipsHiddenFiles] : []

    var shouldStop = false

    func recurse(into directory: URL) throws {
      guard !shouldStop else { return }
      guard let children = try? fm.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: keyList,
        options: options
      ) else {
        return
      }
      for child in children {
        guard !shouldStop else { return }
        let isDirectory = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        switch try visit(child, isDirectory) {
        case .descend:
          if isDirectory {
            try recurse(into: child)
          }
        case .skipDescendants:
          continue
        case .stop:
          shouldStop = true
          return
        }
      }
    }

    try recurse(into: root)
  }

  public static func collectFiles(
    under root: URL,
    withExtension pathExtension: String,
    skipsHiddenFiles: Bool = true,
    skippingDirectoryNames: Set<String> = [".build", ".git", "node_modules"],
    skippingDirectoryExtensions: Set<String> = []
  ) -> [URL] {
    let targetExt = pathExtension.lowercased()
    var files: [URL] = []
    walk(at: root, skipsHiddenFiles: skipsHiddenFiles) { url, isDirectory in
      if isDirectory {
        if skippingDirectoryNames.contains(url.lastPathComponent)
          || skippingDirectoryExtensions.contains(url.pathExtension.lowercased())
        {
          return .skipDescendants
        }
        return .descend
      }
      if url.pathExtension.lowercased() == targetExt {
        files.append(url)
      }
      return .descend
    }
    return files.sorted { $0.path < $1.path }
  }
}
