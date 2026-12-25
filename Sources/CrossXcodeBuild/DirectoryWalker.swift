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
    let rootIsSymlink = (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    let startDirectory = rootIsSymlink ? root.resolvingSymlinksInPath() : root
    var rootIsDir: ObjCBool = false
    guard fm.fileExists(atPath: startDirectory.path, isDirectory: &rootIsDir), rootIsDir.boolValue else {
      return
    }
    var resourceKeys = Set(keys)
    resourceKeys.insert(.isDirectoryKey)
    resourceKeys.insert(.isSymbolicLinkKey)
    let keyList = Array(resourceKeys)
    let options: FileManager.DirectoryEnumerationOptions = skipsHiddenFiles ? [.skipsHiddenFiles] : []

    var shouldStop = false
    var visitedDirectories: Set<String> = [startDirectory.resolvingSymlinksInPath().standardizedFileURL.path]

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
        let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let isSymlink = values?.isSymbolicLink ?? false
        var isDirectory = values?.isDirectory ?? false
        var targetDirectory = child
        if isSymlink {
          let resolvedChild = child.resolvingSymlinksInPath()
          var childIsDir: ObjCBool = false
          if fm.fileExists(atPath: resolvedChild.path, isDirectory: &childIsDir), childIsDir.boolValue {
            isDirectory = true
            targetDirectory = resolvedChild
          }
        }
        switch try visit(child, isDirectory) {
        case .descend:
          if isDirectory {
            let canonical = targetDirectory.resolvingSymlinksInPath().standardizedFileURL.path
            if visitedDirectories.insert(canonical).inserted {
              try recurse(into: targetDirectory)
            }
          }
        case .skipDescendants:
          continue
        case .stop:
          shouldStop = true
          return
        }
      }
    }

    try recurse(into: startDirectory)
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
