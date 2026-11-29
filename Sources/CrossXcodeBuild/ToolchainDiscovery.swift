import Foundation

/// Shared Swift toolchain, `swiftly`, and Swift SDK discovery utilities used across
/// desktop, Wasm, Android, and HarmonyOS builders.
internal enum ToolchainDiscovery {
  static func swiftlySearchDirectories(
    home: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> [URL] {
    [
      home.appendingPathComponent(".swiftly/bin"),
      home.appendingPathComponent(".local/share/swiftly/bin"),
      home.appendingPathComponent(".local/bin"),
    ]
  }

  static func candidateSwiftInvocations(
    toolchainEnvKey: String,
    fallbackSwift: URL? = nil
  ) -> [(executable: URL, prefixArgs: [String])] {
    let fm = FileManager.default
    var candidates: [(URL, [String])] = []

    if let toolchainBin = ProcessRunner.environmentValue("SWIFT_TOOLCHAIN_BIN"), !toolchainBin.isEmpty {
      let swiftBin = URL(fileURLWithPath: toolchainBin).appendingPathComponent("swift")
      if fm.isExecutableFile(atPath: swiftBin.path) {
        candidates.append((swiftBin, []))
      }
    }

    if let swiftly = ProcessRunner.findExecutable(
      named: ["swiftly"],
      extraDirectories: swiftlySearchDirectories()
    ) {
      let toolchain =
        ProcessRunner.environmentValue(toolchainEnvKey)
        ?? CrossSwiftCatalog.defaultSwiftToolchainVersion
      candidates.append((swiftly, ["run", "+\(toolchain)", "swift"]))
      candidates.append((swiftly, ["run", "swift"]))
    }

    if let fallbackSwift {
      candidates.append((fallbackSwift, []))
    } else if let defaultSwift = ProcessRunner.findExecutable(named: ["swift"]) {
      candidates.append((defaultSwift, []))
    }

    return candidates
  }

  static func listSwiftSDKs(
    executable: URL,
    prefixArgs: [String],
    sdksPath: String? = nil
  ) -> [String]? {
    var args = prefixArgs + ["sdk", "list"]
    if let sdksPath {
      args += ["--swift-sdks-path", sdksPath]
    }
    guard let res = try? ProcessRunner.run(executable: executable, arguments: args),
          res.exitCode == 0
    else {
      return nil
    }
    return res.stdout
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  static func parseDelimitedList(_ raw: String?, defaultValue: [String]) -> [String] {
    guard let raw else { return defaultValue }
    let parsed = raw
      .split(whereSeparator: { $0 == "," || $0 == " " })
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    return parsed.isEmpty ? defaultValue : parsed
  }
}
