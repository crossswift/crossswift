import Foundation

public enum UniFFILibraryKind: String, CaseIterable, Codable, Hashable, Sendable {
  case auto
  case staticlib
  case cdylib
}

public enum UniFFIHostOS: String, CaseIterable, Codable, Hashable, Sendable {
  case macos
  case linux
  case windows

  public static var current: UniFFIHostOS? {
    #if os(macOS)
      return .macos
    #elseif os(Linux)
      return .linux
    #elseif os(Windows)
      return .windows
    #else
      return nil
    #endif
  }
}

public enum UniFFIHostArch: String, CaseIterable, Codable, Hashable, Sendable {
  case arm64
  case x86_64

  public static var current: UniFFIHostArch {
    #if arch(arm64)
      return .arm64
    #else
      return .x86_64
    #endif
  }
}

public enum UniFFITarget: String, CaseIterable, Codable, Hashable, Sendable {
  case macosArm64 = "macos-arm64"
  case macosX86_64 = "macos-x86_64"
  case macosUniversal = "macos-universal"
  case iosArm64 = "ios-arm64"
  case iosSimArm64 = "ios-sim-arm64"
  case iosSimX86_64 = "ios-sim-x86_64"
  case iosSimUniversal = "ios-sim-universal"
  case linuxX86_64 = "linux-x86_64"
  case linuxArm64 = "linux-arm64"
  case windowsX86_64 = "windows-x86_64"
  case windowsArm64 = "windows-arm64"
  case androidArm64 = "android-arm64"
  case androidX86_64 = "android-x86_64"
  case androidArmv7 = "android-armv7"

  public init?(cliValue: String) {
    let normalized = cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if let direct = UniFFITarget(rawValue: normalized) {
      self = direct
      return
    }
    switch normalized {
    case "aarch64-apple-darwin":
      self = .macosArm64
    case "x86_64-apple-darwin":
      self = .macosX86_64
    case "aarch64-apple-ios":
      self = .iosArm64
    case "aarch64-apple-ios-sim":
      self = .iosSimArm64
    case "x86_64-apple-ios":
      self = .iosSimX86_64
    case "x86_64-unknown-linux-gnu":
      self = .linuxX86_64
    case "aarch64-unknown-linux-gnu":
      self = .linuxArm64
    case "x86_64-pc-windows-msvc":
      self = .windowsX86_64
    case "aarch64-pc-windows-msvc":
      self = .windowsArm64
    case "aarch64-linux-android":
      self = .androidArm64
    case "x86_64-linux-android":
      self = .androidX86_64
    case "armv7-linux-androideabi":
      self = .androidArmv7
    default:
      return nil
    }
  }

  public var rustTriples: [String] {
    switch self {
    case .macosArm64:
      return ["aarch64-apple-darwin"]
    case .macosX86_64:
      return ["x86_64-apple-darwin"]
    case .macosUniversal:
      return ["aarch64-apple-darwin", "x86_64-apple-darwin"]
    case .iosArm64:
      return ["aarch64-apple-ios"]
    case .iosSimArm64:
      return ["aarch64-apple-ios-sim"]
    case .iosSimX86_64:
      return ["x86_64-apple-ios"]
    case .iosSimUniversal:
      return ["aarch64-apple-ios-sim", "x86_64-apple-ios"]
    case .linuxX86_64:
      return ["x86_64-unknown-linux-gnu"]
    case .linuxArm64:
      return ["aarch64-unknown-linux-gnu"]
    case .windowsX86_64:
      return ["x86_64-pc-windows-msvc"]
    case .windowsArm64:
      return ["aarch64-pc-windows-msvc"]
    case .androidArm64:
      return ["aarch64-linux-android"]
    case .androidX86_64:
      return ["x86_64-linux-android"]
    case .androidArmv7:
      return ["armv7-linux-androideabi"]
    }
  }

  public var requiresLipo: Bool {
    rustTriples.count > 1
  }

  public var isApple: Bool {
    switch self {
    case .macosArm64, .macosX86_64, .macosUniversal,
      .iosArm64, .iosSimArm64, .iosSimX86_64, .iosSimUniversal:
      return true
    default:
      return false
    }
  }

  public var isMacOS: Bool {
    switch self {
    case .macosArm64, .macosX86_64, .macosUniversal:
      return true
    default:
      return false
    }
  }

  public var isIOS: Bool {
    switch self {
    case .iosArm64, .iosSimArm64, .iosSimX86_64, .iosSimUniversal:
      return true
    default:
      return false
    }
  }

  public var isAndroid: Bool {
    switch self {
    case .androidArm64, .androidX86_64, .androidArmv7:
      return true
    default:
      return false
    }
  }

  public var androidABI: String? {
    switch self {
    case .androidArm64:
      return "arm64-v8a"
    case .androidX86_64:
      return "x86_64"
    case .androidArmv7:
      return "armeabi-v7a"
    default:
      return nil
    }
  }

  public var defaultLibraryKind: UniFFILibraryKind {
    switch self {
    case .iosArm64, .iosSimArm64, .iosSimX86_64, .iosSimUniversal:
      return .staticlib
    case .macosArm64, .macosX86_64, .macosUniversal,
      .linuxX86_64, .linuxArm64,
      .windowsX86_64, .windowsArm64,
      .androidArm64, .androidX86_64, .androidArmv7:
      return .cdylib
    }
  }

  public func resolvedLibraryKind(requested: UniFFILibraryKind) throws -> UniFFILibraryKind {
    let effective = requested == .auto ? defaultLibraryKind : requested
    if isIOS && effective != .staticlib {
      throw UniFFIError.unsupportedLibraryKind(target: self, kind: effective)
    }
    if isAndroid && effective != .cdylib {
      throw UniFFIError.unsupportedLibraryKind(target: self, kind: effective)
    }
    return effective
  }

  public func artifactFileName(crateName: String, kind: UniFFILibraryKind) -> String {
    let libName = crateName.replacingOccurrences(of: "-", with: "_")
    switch kind {
    case .staticlib:
      switch self {
      case .windowsX86_64, .windowsArm64:
        return "\(libName).lib"
      default:
        return "lib\(libName).a"
      }
    case .cdylib, .auto:
      switch self {
      case .macosArm64, .macosX86_64, .macosUniversal,
        .iosArm64, .iosSimArm64, .iosSimX86_64, .iosSimUniversal:
        return "lib\(libName).dylib"
      case .linuxX86_64, .linuxArm64,
        .androidArm64, .androidX86_64, .androidArmv7:
        return "lib\(libName).so"
      case .windowsX86_64, .windowsArm64:
        return "\(libName).dll"
      }
    }
  }

  public var stageSubdirectory: String {
    androidABI ?? rawValue
  }
}

public struct UniFFIOptions: Equatable, Sendable {
  public var manifestPath: URL?
  public var crateName: String?
  public var packageName: String?
  public var profile: String
  public var targets: [UniFFITarget]
  public var libraryKind: UniFFILibraryKind
  public var targetDirectory: URL?
  public var stageDirectory: URL?
  public var generateSwift: Bool
  public var swiftOutputDirectory: URL?
  public var ffiOutputDirectory: URL?
  public var hostLibraryPath: URL?
  public var bindgenExecutable: URL?
  public var bindgenCargoBin: String
  public var embedDirectory: URL?
  public var signIdentity: String?
  public var hardenedRuntime: Bool
  public var setInstallName: Bool
  public var strip: Bool
  public var dryRun: Bool
  public var jsonOutput: Bool
  public var quiet: Bool

  public init(
    manifestPath: URL? = nil,
    crateName: String? = nil,
    packageName: String? = nil,
    profile: String = "release",
    targets: [UniFFITarget] = [],
    libraryKind: UniFFILibraryKind = .auto,
    targetDirectory: URL? = nil,
    stageDirectory: URL? = nil,
    generateSwift: Bool = false,
    swiftOutputDirectory: URL? = nil,
    ffiOutputDirectory: URL? = nil,
    hostLibraryPath: URL? = nil,
    bindgenExecutable: URL? = nil,
    bindgenCargoBin: String = "uniffi-bindgen",
    embedDirectory: URL? = nil,
    signIdentity: String? = nil,
    hardenedRuntime: Bool = false,
    setInstallName: Bool = true,
    strip: Bool = false,
    dryRun: Bool = false,
    jsonOutput: Bool = false,
    quiet: Bool = false
  ) {
    self.manifestPath = manifestPath
    self.crateName = crateName
    self.packageName = packageName
    self.profile = profile
    self.targets = targets
    self.libraryKind = libraryKind
    self.targetDirectory = targetDirectory
    self.stageDirectory = stageDirectory
    self.generateSwift = generateSwift
    self.swiftOutputDirectory = swiftOutputDirectory
    self.ffiOutputDirectory = ffiOutputDirectory
    self.hostLibraryPath = hostLibraryPath
    self.bindgenExecutable = bindgenExecutable
    self.bindgenCargoBin = bindgenCargoBin
    self.embedDirectory = embedDirectory
    self.signIdentity = signIdentity
    self.hardenedRuntime = hardenedRuntime
    self.setInstallName = setInstallName
    self.strip = strip
    self.dryRun = dryRun
    self.jsonOutput = jsonOutput
    self.quiet = quiet
  }
}

public enum UniFFIError: Error, LocalizedError, Equatable {
  case invalidArguments(String)
  case missingRequiredOption(String)
  case unsafeIdentifier(label: String, value: String)
  case unsafePath(label: String, value: String)
  case unsupportedTarget(String)
  case unsupportedLibraryKind(target: UniFFITarget, kind: UniFFILibraryKind)
  case unsupportedHostOS
  case unsupportedEmbedTarget(UniFFITarget, UniFFILibraryKind)
  case unsupportedSigningTarget(UniFFITarget, UniFFILibraryKind)
  case outputCollision(path: String, detail: String)
  case missingArtifact(String)

  public var errorDescription: String? {
    switch self {
    case .invalidArguments(let msg):
      return msg
    case .missingRequiredOption(let name):
      return "Missing required option '\(name)'."
    case .unsafeIdentifier(let label, let value):
      return "Invalid \(label) '\(value)': expected ASCII letters, digits, '_' or '-' (not starting with '-') without path separators."
    case .unsafePath(let label, let value):
      return "Unsafe \(label) path '\(value)'."
    case .unsupportedTarget(let raw):
      let allowed = UniFFITarget.allCases.map(\.rawValue).joined(separator: ", ")
      return "Unsupported UniFFI target '\(raw)'. Supported targets: \(allowed)"
    case .unsupportedLibraryKind(let target, let kind):
      return "Library kind '\(kind.rawValue)' is not supported for target '\(target.rawValue)'."
    case .unsupportedHostOS:
      return "Unsupported host OS for UniFFI host library resolution."
    case .unsupportedEmbedTarget(let target, let kind):
      return "Embedding is only supported for dynamic libraries (cdylib), not '\(kind.rawValue)' for target '\(target.rawValue)'."
    case .unsupportedSigningTarget(let target, let kind):
      return "Code signing is only supported for Apple dynamic libraries, not '\(kind.rawValue)' for target '\(target.rawValue)'."
    case .outputCollision(let path, let detail):
      return "Output path collision at '\(path)': \(detail)."
    case .missingArtifact(let path):
      return "Expected UniFFI artifact not found: \(path)"
    }
  }
}

public struct UniFFICommandSpec: Codable, Equatable, Sendable {
  public let executable: String
  public let arguments: [String]
  public let workingDirectory: String?

  public init(executable: String, arguments: [String], workingDirectory: String? = nil) {
    self.executable = executable
    self.arguments = arguments
    self.workingDirectory = workingDirectory
  }
}

public struct UniFFITargetBuildPlan: Codable, Equatable, Sendable {
  public let target: UniFFITarget
  public let libraryKind: UniFFILibraryKind
  public let artifactFileName: String
  public let sliceCommands: [UniFFICommandSpec]
  public let sliceArtifactPaths: [String]
  public let lipoCommand: UniFFICommandSpec?
  public let stagedOutputPath: String?
  public let embeddedOutputPath: String?
  public let stripCommand: UniFFICommandSpec?
  public let installNameCommand: UniFFICommandSpec?
  public let codesignCommand: UniFFICommandSpec?
}

public struct UniFFIBindgenPlan: Codable, Equatable, Sendable {
  public let hostBuildCommand: UniFFICommandSpec?
  public let hostLibraryPath: String
  public let bindgenCommand: UniFFICommandSpec
  public let swiftOutputDirectory: String
  public let ffiOutputDirectory: String
  public let ffiIncludeDirectory: String
  public let dummyCPath: String
}

public struct UniFFIExecutionPlan: Codable, Equatable, Sendable {
  public let manifestPath: String
  public let crateName: String
  public let profile: String
  public let targetDirectory: String
  public let targetBuilds: [UniFFITargetBuildPlan]
  public let bindgen: UniFFIBindgenPlan?
}

public enum UniFFIArtifactSanitizer {
  private static let uniffiAutogenComment =
    "// This file was autogenerated by some hot garbage in the `uniffi` crate.\n"
    + "// Trust me, you don't want to mess with it!\n\n"

  public static let defaultDummyCContents =
    "// Intentionally empty placeholder for SwiftPM C target.\n"

  /// Strips standalone `use ...` directives from a generated UniFFI modulemap
  /// so it compiles portably across SwiftPM toolchains.
  public static func sanitizeModuleMap(_ content: String) -> String {
    let lines = content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    var filtered: [String] = []
    filtered.reserveCapacity(lines.count)
    for line in lines {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed == "use" || trimmed.hasPrefix("use ") {
        continue
      }
      filtered.append(String(line))
    }
    while filtered.last?.isEmpty == true {
      filtered.removeLast()
    }
    return filtered.joined(separator: "\n") + "\n"
  }

  /// Replaces the default uniffi-rs autogenerated header comment with a clean banner.
  public static func sanitizeGeneratedSource(_ content: String, isHeader: Bool = false) -> String {
    let replacement = isHeader
      ? "// This file is automatically generated. Do not edit by hand.\n"
      : "// This file is automatically generated. Do not edit by hand.\n\n"
    guard let range = content.range(of: uniffiAutogenComment) else {
      return content
    }
    return content.replacingCharacters(in: range, with: replacement)
  }
}

public enum UniFFIBuilder {
  public static func usageText(programName: String = "crossxcodebuild") -> String {
    """
    \(programName) uniffi — build Rust UniFFI libraries, generate Swift bindings, and optionally embed/sign

    Usage:
      \(programName) uniffi --manifest-path <Cargo.toml> --crate-name <name> [options]

    Options:
      --manifest-path <file>      Path to Rust Cargo.toml (required)
      --crate-name <name>         Rust library crate name (defaults to --package if provided)
      -p, --package <name>        Optional Cargo package name (-p <name>)
      --profile <name>            Cargo profile: dev, release, or custom profile (default: release)
      --target <target>           Target to build (repeatable, comma-separated):
                                  macos-arm64, macos-x86_64, macos-universal,
                                  ios-arm64, ios-sim-arm64, ios-sim-x86_64, ios-sim-universal,
                                  linux-x86_64, linux-arm64,
                                  windows-x86_64, windows-arm64,
                                  android-arm64, android-x86_64, android-armv7
                                  (or canonical Rust triples)
      --library-kind <kind>       Library kind: auto, staticlib, or cdylib (default: auto)
      --target-dir <dir>          Cargo target directory (default: <manifest-dir>/target)
      --stage-dir <dir>           Directory to stage built/lipo'd artifacts
      --generate-swift            Generate and deploy Swift/header/modulemap bindings
      --swift-out <dir>           Destination directory for generated .swift files
      --ffi-out <dir>             Destination C FFI target directory (writes include/*.h, include/module.modulemap, dummy.c)
      --host-library <file>       Use an existing host cdylib for bindgen instead of building it
      --bindgen-bin <file>        Use an explicit uniffi-bindgen executable instead of cargo run
      --bindgen-cargo-bin <name>  Cargo binary target name for bindgen (default: uniffi-bindgen)
      --embed-dir <dir>           Optional directory to embed dynamic libraries (e.g. Frameworks or jniLibs)
      --sign-identity <id>        Explicit codesign identity for embedded Apple dynamic libraries
      --hardened-runtime          Pass --options runtime to codesign
      --no-install-name           Skip install_name_tool -id @rpath/<dylib> on macOS dylibs
      --strip                     Strip local symbols (strip -x) from staged/embedded macOS dylibs before signing
      --dry-run                   Print the execution plan without running tools or writing files
      -json, --json               Emit dry-run plan as JSON (implies --dry-run)
      -quiet, --quiet             Suppress non-error output
      -h, -help, --help           Show this help message
    """
  }

  public static func parse(
    arguments: [String],
    currentDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
  ) throws -> (showHelp: Bool, options: UniFFIOptions) {
    var options = UniFFIOptions()
    var i = 0

    func nextValue(_ flag: String, allowDashValue: Bool = false) throws -> String {
      i += 1
      guard i < arguments.count else {
        throw UniFFIError.invalidArguments("Missing value for '\(flag)'")
      }
      let value = arguments[i]
      if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        throw UniFFIError.invalidArguments("Value for '\(flag)' must not be empty.")
      }
      if value.hasPrefix("-") && !(allowDashValue && value == "-") {
        throw UniFFIError.invalidArguments("Missing value for '\(flag)' (got flag '\(value)')")
      }
      return value
    }

    let baseDirectory = URL(fileURLWithPath: currentDirectory.path, isDirectory: true)

    func resolvePath(_ raw: String, label: String) throws -> URL {
      guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !raw.contains("\0") else {
        throw UniFFIError.unsafePath(label: label, value: raw)
      }
      return URL(fileURLWithPath: raw, relativeTo: baseDirectory).standardizedFileURL
    }

    while i < arguments.count {
      let arg = arguments[i]
      if arg == "-h" || arg == "-help" || arg == "--help" {
        return (true, options)
      }

      switch arg {
      case "--manifest-path":
        options.manifestPath = try resolvePath(try nextValue(arg), label: "manifest-path")
      case "--crate-name":
        options.crateName = try nextValue(arg)
      case "-p", "--package":
        options.packageName = try nextValue(arg)
      case "--profile":
        options.profile = try nextValue(arg)
      case "--target":
        let raw = try nextValue(arg)
        var parsedAny = false
        for token in raw.split(separator: ",") {
          let trimmed = String(token).trimmingCharacters(in: .whitespacesAndNewlines)
          guard !trimmed.isEmpty else { continue }
          guard let target = UniFFITarget(cliValue: trimmed) else {
            throw UniFFIError.unsupportedTarget(trimmed)
          }
          parsedAny = true
          if !options.targets.contains(target) {
            options.targets.append(target)
          }
        }
        guard parsedAny else {
          throw UniFFIError.invalidArguments("Value for '--target' must not be empty.")
        }
      case "--library-kind":
        let raw = try nextValue(arg).lowercased()
        guard let kind = UniFFILibraryKind(rawValue: raw) else {
          throw UniFFIError.invalidArguments(
            "Invalid --library-kind '\(raw)' (expected auto, staticlib, or cdylib)"
          )
        }
        options.libraryKind = kind
      case "--target-dir":
        options.targetDirectory = try resolvePath(try nextValue(arg), label: "target-dir")
      case "--stage-dir":
        options.stageDirectory = try resolvePath(try nextValue(arg), label: "stage-dir")
      case "--generate-swift":
        options.generateSwift = true
      case "--swift-out":
        options.swiftOutputDirectory = try resolvePath(try nextValue(arg), label: "swift-out")
        options.generateSwift = true
      case "--ffi-out":
        options.ffiOutputDirectory = try resolvePath(try nextValue(arg), label: "ffi-out")
        options.generateSwift = true
      case "--host-library":
        options.hostLibraryPath = try resolvePath(try nextValue(arg), label: "host-library")
      case "--bindgen-bin":
        options.bindgenExecutable = try resolvePath(try nextValue(arg), label: "bindgen-bin")
      case "--bindgen-cargo-bin":
        options.bindgenCargoBin = try nextValue(arg)
      case "--embed-dir":
        options.embedDirectory = try resolvePath(try nextValue(arg), label: "embed-dir")
      case "--sign-identity":
        let identity = try nextValue(arg, allowDashValue: true).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identity.isEmpty else {
          throw UniFFIError.invalidArguments("--sign-identity must not be empty.")
        }
        options.signIdentity = identity
      case "--hardened-runtime":
        options.hardenedRuntime = true
      case "--no-install-name":
        options.setInstallName = false
      case "--strip":
        options.strip = true
      case "--dry-run":
        options.dryRun = true
      case "-json", "--json":
        options.jsonOutput = true
        options.dryRun = true
      case "-quiet", "--quiet":
        options.quiet = true
      default:
        throw UniFFIError.invalidArguments("Unknown uniffi option '\(arg)'")
      }
      i += 1
    }

    return (false, options)
  }

  public static func makePlan(
    options: UniFFIOptions,
    hostOS: UniFFIHostOS? = UniFFIHostOS.current,
    hostArch: UniFFIHostArch = UniFFIHostArch.current
  ) throws -> UniFFIExecutionPlan {
    guard let manifestPath = options.manifestPath else {
      throw UniFFIError.missingRequiredOption("--manifest-path")
    }
    let resolvedCrateName: String
    if let explicit = options.crateName, !explicit.isEmpty {
      resolvedCrateName = explicit
    } else if let pkg = options.packageName, !pkg.isEmpty {
      resolvedCrateName = pkg.replacingOccurrences(of: "-", with: "_")
    } else {
      throw UniFFIError.missingRequiredOption("--crate-name")
    }
    try validateIdentifier(resolvedCrateName, label: "crate name")
    if let pkg = options.packageName {
      try validateIdentifier(pkg, label: "package name")
    }
    let normalizedProfile = options.profile.trimmingCharacters(in: .whitespacesAndNewlines)
    try validateIdentifier(normalizedProfile, label: "profile")
    try validateIdentifier(options.bindgenCargoBin, label: "bindgen-cargo-bin")

    if options.targets.isEmpty && !options.generateSwift {
      throw UniFFIError.invalidArguments(
        "Nothing to do: specify at least one --target or --generate-swift."
      )
    }

    if options.signIdentity != nil && options.embedDirectory == nil && options.stageDirectory == nil {
      throw UniFFIError.invalidArguments(
        "--sign-identity requires --embed-dir or --stage-dir."
      )
    }

    if options.strip && options.embedDirectory == nil && options.stageDirectory == nil {
      throw UniFFIError.invalidArguments(
        "--strip requires --stage-dir or --embed-dir."
      )
    }

    if let signIdentity = options.signIdentity {
      let trimmed = signIdentity.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else {
        throw UniFFIError.invalidArguments("--sign-identity must not be empty.")
      }
      if trimmed.hasPrefix("-") && trimmed != "-" {
        throw UniFFIError.invalidArguments(
          "Invalid --sign-identity '\(signIdentity)': must not start with '-' unless using '-' for ad-hoc signing."
        )
      }
    }

    let manifestDir = manifestPath.deletingLastPathComponent().standardizedFileURL
    let targetDir = (options.targetDirectory ?? manifestDir.appendingPathComponent("target"))
      .standardizedFileURL
    let profileDirName = cargoProfileDirectoryName(for: normalizedProfile)

    var targetBuilds: [UniFFITargetBuildPlan] = []
    for target in options.targets {
      let kind = try target.resolvedLibraryKind(requested: options.libraryKind)
      let artifactName = target.artifactFileName(crateName: resolvedCrateName, kind: kind)

      if options.embedDirectory != nil && kind != .cdylib {
        throw UniFFIError.unsupportedEmbedTarget(target, kind)
      }
      if options.signIdentity != nil && (!target.isApple || kind != .cdylib) {
        throw UniFFIError.unsupportedSigningTarget(target, kind)
      }

      var sliceCommands: [UniFFICommandSpec] = []
      var sliceArtifactPaths: [String] = []

      for triple in target.rustTriples {
        var args = ["build", "--manifest-path", manifestPath.path, "--lib"]
        if let pkg = options.packageName {
          args.append(contentsOf: ["-p", pkg])
        }
        args.append(contentsOf: cargoProfileFlags(for: normalizedProfile))
        args.append(contentsOf: ["--target", triple, "--target-dir", targetDir.path])
        sliceCommands.append(
          UniFFICommandSpec(
            executable: "cargo",
            arguments: args,
            workingDirectory: manifestDir.path
          )
        )
        let artifactPath = targetDir
          .appendingPathComponent(triple)
          .appendingPathComponent(profileDirName)
          .appendingPathComponent(artifactName)
          .standardizedFileURL.path
        sliceArtifactPaths.append(artifactPath)
      }

      let stagedOutputPath: String?
      if let stageDir = options.stageDirectory {
        stagedOutputPath = stageDir
          .appendingPathComponent(target.stageSubdirectory)
          .appendingPathComponent(artifactName)
          .standardizedFileURL.path
      } else {
        stagedOutputPath = nil
      }

      let lipoCommand: UniFFICommandSpec?
      if target.requiresLipo {
        guard let outputForLipo = stagedOutputPath else {
          throw UniFFIError.missingRequiredOption("--stage-dir (required for universal target '\(target.rawValue)')")
        }
        lipoCommand = UniFFICommandSpec(
          executable: "lipo",
          arguments: ["-create"] + sliceArtifactPaths + ["-output", outputForLipo]
        )
      } else {
        lipoCommand = nil
      }

      let embeddedOutputPath: String?
      if let embedDir = options.embedDirectory {
        if let abi = target.androidABI {
          embeddedOutputPath = embedDir
            .appendingPathComponent(abi)
            .appendingPathComponent(artifactName)
            .standardizedFileURL.path
        } else {
          embeddedOutputPath = embedDir
            .appendingPathComponent(artifactName)
            .standardizedFileURL.path
        }
      } else {
        embeddedOutputPath = nil
      }

      let postStageTarget = stagedOutputPath ?? embeddedOutputPath
      let stripCommand: UniFFICommandSpec?
      if target.isMacOS && kind == .cdylib && options.strip, let dest = postStageTarget {
        stripCommand = UniFFICommandSpec(
          executable: "strip",
          arguments: ["-x", dest]
        )
      } else {
        stripCommand = nil
      }

      let installNameCommand: UniFFICommandSpec?
      if target.isMacOS && kind == .cdylib && options.setInstallName, let dest = postStageTarget {
        installNameCommand = UniFFICommandSpec(
          executable: "install_name_tool",
          arguments: ["-id", "@rpath/\(artifactName)", dest]
        )
      } else {
        installNameCommand = nil
      }

      let codesignCommand: UniFFICommandSpec?
      if let identity = options.signIdentity, let dest = postStageTarget {
        var args = ["--force", "--sign", identity, "--timestamp=none"]
        if options.hardenedRuntime {
          args.append(contentsOf: ["--options", "runtime"])
        }
        args.append(dest)
        codesignCommand = UniFFICommandSpec(executable: "codesign", arguments: args)
      } else {
        codesignCommand = nil
      }

      targetBuilds.append(
        UniFFITargetBuildPlan(
          target: target,
          libraryKind: kind,
          artifactFileName: artifactName,
          sliceCommands: sliceCommands,
          sliceArtifactPaths: sliceArtifactPaths,
          lipoCommand: lipoCommand,
          stagedOutputPath: stagedOutputPath,
          embeddedOutputPath: embeddedOutputPath,
          stripCommand: stripCommand,
          installNameCommand: installNameCommand,
          codesignCommand: codesignCommand
        )
      )
    }

    let bindgenPlan: UniFFIBindgenPlan?
    if options.generateSwift {
      guard let swiftOut = options.swiftOutputDirectory else {
        throw UniFFIError.missingRequiredOption("--swift-out")
      }
      guard let ffiOut = options.ffiOutputDirectory else {
        throw UniFFIError.missingRequiredOption("--ffi-out")
      }

      let hostBuildCommand: UniFFICommandSpec?
      let hostLibraryPath: String

      if let explicitHostLib = options.hostLibraryPath {
        hostBuildCommand = nil
        hostLibraryPath = explicitHostLib.path
      } else {
        let hostTarget = try resolveHostTarget(hostOS: hostOS, hostArch: hostArch)
        let hostTriple = hostTarget.rustTriples[0]
        let hostArtifactName = hostTarget.artifactFileName(crateName: resolvedCrateName, kind: .cdylib)
        var buildArgs = ["build", "--manifest-path", manifestPath.path, "--lib"]
        if let pkg = options.packageName {
          buildArgs.append(contentsOf: ["-p", pkg])
        }
        buildArgs.append(contentsOf: cargoProfileFlags(for: normalizedProfile))
        buildArgs.append(contentsOf: ["--target", hostTriple, "--target-dir", targetDir.path])
        hostBuildCommand = UniFFICommandSpec(
          executable: "cargo",
          arguments: buildArgs,
          workingDirectory: manifestDir.path
        )
        hostLibraryPath = targetDir
          .appendingPathComponent(hostTriple)
          .appendingPathComponent(profileDirName)
          .appendingPathComponent(hostArtifactName)
          .standardizedFileURL.path
      }

      let bindgenCommand: UniFFICommandSpec
      let stagingPlaceholder = "<staging-dir>"
      if let explicitBindgen = options.bindgenExecutable {
        bindgenCommand = UniFFICommandSpec(
          executable: explicitBindgen.path,
          arguments: [
            "generate",
            "--library", hostLibraryPath,
            "--language", "swift",
            "--out-dir", stagingPlaceholder,
          ],
          workingDirectory: manifestDir.path
        )
      } else {
        var args = ["run", "--quiet"]
        args.append(contentsOf: cargoProfileFlags(for: normalizedProfile))
        args.append(contentsOf: [
          "--manifest-path", manifestPath.path,
          "--bin", options.bindgenCargoBin,
          "--target-dir", targetDir.path,
        ])
        args.append(contentsOf: [
          "--",
          "generate",
          "--library", hostLibraryPath,
          "--language", "swift",
          "--out-dir", stagingPlaceholder,
        ])
        bindgenCommand = UniFFICommandSpec(
          executable: "cargo",
          arguments: args,
          workingDirectory: manifestDir.path
        )
      }

      bindgenPlan = UniFFIBindgenPlan(
        hostBuildCommand: hostBuildCommand,
        hostLibraryPath: hostLibraryPath,
        bindgenCommand: bindgenCommand,
        swiftOutputDirectory: swiftOut.path,
        ffiOutputDirectory: ffiOut.path,
        ffiIncludeDirectory: ffiOut.appendingPathComponent("include").standardizedFileURL.path,
        dummyCPath: ffiOut.appendingPathComponent("dummy.c").standardizedFileURL.path
      )
    } else {
      bindgenPlan = nil
    }

    try validatePlanPaths(
      manifestPath: manifestPath,
      targetBuilds: targetBuilds,
      bindgen: bindgenPlan,
      bindgenExecutable: options.bindgenExecutable
    )

    return UniFFIExecutionPlan(
      manifestPath: manifestPath.path,
      crateName: resolvedCrateName,
      profile: normalizedProfile,
      targetDirectory: targetDir.path,
      targetBuilds: targetBuilds,
      bindgen: bindgenPlan
    )
  }

  public static func formatPlan(_ plan: UniFFIExecutionPlan, json: Bool) throws -> String {
    if json {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      let data = try encoder.encode(plan)
      return String(data: data, encoding: .utf8) ?? "{}"
    }

    var lines: [String] = []
    lines.append("UniFFI execution plan (dry-run):")
    lines.append("  manifest: \(plan.manifestPath)")
    lines.append("  crate: \(plan.crateName)")
    lines.append("  profile: \(plan.profile)")
    lines.append("  target-dir: \(plan.targetDirectory)")

    for build in plan.targetBuilds {
      lines.append("")
      lines.append("  [target \(build.target.rawValue) (\(build.libraryKind.rawValue)) -> \(build.artifactFileName)]")
      for cmd in build.sliceCommands {
        lines.append("    $ \(formatCommand(cmd))")
      }
      if let lipo = build.lipoCommand {
        lines.append("    $ \(formatCommand(lipo))")
      }
      if let staged = build.stagedOutputPath {
        lines.append("    stage -> \(staged)")
        if let strip = build.stripCommand {
          lines.append("    $ \(formatCommand(strip))")
        }
        if let installName = build.installNameCommand {
          lines.append("    $ \(formatCommand(installName))")
        }
        if let codesign = build.codesignCommand {
          lines.append("    $ \(formatCommand(codesign))")
        }
        if let embedded = build.embeddedOutputPath {
          lines.append("    embed -> \(embedded)")
        }
      } else {
        if let embedded = build.embeddedOutputPath {
          lines.append("    embed -> \(embedded)")
        }
        if let strip = build.stripCommand {
          lines.append("    $ \(formatCommand(strip))")
        }
        if let installName = build.installNameCommand {
          lines.append("    $ \(formatCommand(installName))")
        }
        if let codesign = build.codesignCommand {
          lines.append("    $ \(formatCommand(codesign))")
        }
      }
    }

    if let bindgen = plan.bindgen {
      lines.append("")
      lines.append("  [bindgen swift]")
      if let hostCmd = bindgen.hostBuildCommand {
        lines.append("    $ \(formatCommand(hostCmd))")
      }
      lines.append("    host-lib: \(bindgen.hostLibraryPath)")
      lines.append("    $ \(formatCommand(bindgen.bindgenCommand))")
      lines.append("    deploy swift -> \(bindgen.swiftOutputDirectory)")
      lines.append("    deploy ffi include -> \(bindgen.ffiIncludeDirectory)")
      lines.append("    ensure dummy.c -> \(bindgen.dummyCPath)")
    }

    return lines.joined(separator: "\n")
  }

  /// Deploys generated `.swift`, `.h`, and `.modulemap` files from a staging directory
  /// into the Swift and C FFI target directories, sanitizing standalone `use` lines
  /// and ensuring `dummy.c` exists. Overwrites only the named output files.
  @discardableResult
  public static func deployGeneratedBindings(
    from stagingDirectory: URL,
    swiftOutputDirectory: URL,
    ffiOutputDirectory: URL,
    fileManager: FileManager = .default
  ) throws -> [URL] {
    guard fileManager.fileExists(atPath: stagingDirectory.path) else {
      throw UniFFIError.missingArtifact(stagingDirectory.path)
    }

    let entries = try fileManager.contentsOfDirectory(
      at: stagingDirectory,
      includingPropertiesForKeys: [.isRegularFileKey],
      options: [.skipsHiddenFiles]
    ).sorted { $0.lastPathComponent < $1.lastPathComponent }

    let swiftFiles = entries.filter { $0.pathExtension == "swift" }
    let headerFiles = entries.filter { $0.pathExtension == "h" }
    let moduleMapFiles = entries.filter { $0.pathExtension == "modulemap" }

    guard !swiftFiles.isEmpty else {
      throw UniFFIError.missingArtifact(stagingDirectory.appendingPathComponent("*.swift").path)
    }
    guard !headerFiles.isEmpty else {
      throw UniFFIError.missingArtifact(stagingDirectory.appendingPathComponent("*.h").path)
    }
    guard let moduleMapFile = moduleMapFiles.first else {
      throw UniFFIError.missingArtifact(stagingDirectory.appendingPathComponent("*.modulemap").path)
    }

    let ffiIncludeDir = ffiOutputDirectory.appendingPathComponent("include").standardizedFileURL
    try fileManager.createDirectory(at: swiftOutputDirectory, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: ffiIncludeDir, withIntermediateDirectories: true)

    var written: [URL] = []

    for swiftFile in swiftFiles {
      let raw = try String(contentsOf: swiftFile, encoding: .utf8)
      let sanitized = UniFFIArtifactSanitizer.sanitizeGeneratedSource(raw, isHeader: false)
      let dest = swiftOutputDirectory.appendingPathComponent(swiftFile.lastPathComponent)
      try writeAtomically(Data(sanitized.utf8), to: dest, fileManager: fileManager)
      written.append(dest)
    }

    for headerFile in headerFiles {
      let raw = try String(contentsOf: headerFile, encoding: .utf8)
      let sanitized = UniFFIArtifactSanitizer.sanitizeGeneratedSource(raw, isHeader: true)
      let dest = ffiIncludeDir.appendingPathComponent(headerFile.lastPathComponent)
      try writeAtomically(Data(sanitized.utf8), to: dest, fileManager: fileManager)
      written.append(dest)
    }

    let rawModuleMap = try String(contentsOf: moduleMapFile, encoding: .utf8)
    let sanitizedModuleMap = UniFFIArtifactSanitizer.sanitizeModuleMap(rawModuleMap)
    let moduleMapDest = ffiIncludeDir.appendingPathComponent("module.modulemap")
    try writeAtomically(Data(sanitizedModuleMap.utf8), to: moduleMapDest, fileManager: fileManager)
    written.append(moduleMapDest)

    let dummyC = ffiOutputDirectory.appendingPathComponent("dummy.c")
    if !fileManager.fileExists(atPath: dummyC.path) {
      try writeAtomically(
        Data(UniFFIArtifactSanitizer.defaultDummyCContents.utf8),
        to: dummyC,
        fileManager: fileManager
      )
      written.append(dummyC)
    }

    return written
  }

  public static func execute(
    options: UniFFIOptions,
    hostOS: UniFFIHostOS? = UniFFIHostOS.current,
    hostArch: UniFFIHostArch = UniFFIHostArch.current,
    fileManager: FileManager = .default
  ) throws -> UniFFIExecutionPlan {
    let plan = try makePlan(options: options, hostOS: hostOS, hostArch: hostArch)

    if options.dryRun || options.jsonOutput {
      let output = try formatPlan(plan, json: options.jsonOutput)
      if !options.quiet {
        ProcessRunner.writeStdoutLine(output)
      }
      return plan
    }

    guard fileManager.fileExists(atPath: plan.manifestPath) else {
      throw UniFFIError.missingArtifact(plan.manifestPath)
    }

    for build in plan.targetBuilds {
      for cmd in build.sliceCommands {
        try runCommandSpec(cmd, quiet: options.quiet)
      }
      for slicePath in build.sliceArtifactPaths {
        guard fileManager.fileExists(atPath: slicePath) else {
          throw UniFFIError.missingArtifact(slicePath)
        }
      }

      func runPostProcessing() throws {
        if let strip = build.stripCommand {
          try runCommandSpec(strip, quiet: options.quiet)
        }
        if let installName = build.installNameCommand {
          try runCommandSpec(installName, quiet: options.quiet)
        }
        if let codesign = build.codesignCommand {
          try runCommandSpec(codesign, quiet: options.quiet)
        }
      }

      if let lipo = build.lipoCommand, let stagedPath = build.stagedOutputPath {
        let stagedURL = URL(fileURLWithPath: stagedPath)
        try fileManager.createDirectory(
          at: stagedURL.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        try runCommandSpec(lipo, quiet: options.quiet)
      } else if let stagedPath = build.stagedOutputPath, let firstSlice = build.sliceArtifactPaths.first {
        let stagedURL = URL(fileURLWithPath: stagedPath)
        try copyAtomically(
          from: URL(fileURLWithPath: firstSlice),
          to: stagedURL,
          fileManager: fileManager
        )
      }

      if build.stagedOutputPath != nil {
        try runPostProcessing()
      }

      if let embeddedPath = build.embeddedOutputPath {
        let sourcePath = build.stagedOutputPath ?? build.sliceArtifactPaths[0]
        guard fileManager.fileExists(atPath: sourcePath) else {
          throw UniFFIError.missingArtifact(sourcePath)
        }
        try copyAtomically(
          from: URL(fileURLWithPath: sourcePath),
          to: URL(fileURLWithPath: embeddedPath),
          fileManager: fileManager
        )
      }

      if build.stagedOutputPath == nil {
        try runPostProcessing()
      }
    }

    if let bindgen = plan.bindgen {
      if let hostCmd = bindgen.hostBuildCommand {
        try runCommandSpec(hostCmd, quiet: options.quiet)
      }
      guard fileManager.fileExists(atPath: bindgen.hostLibraryPath) else {
        throw UniFFIError.missingArtifact(bindgen.hostLibraryPath)
      }

      let stagingDir = fileManager.temporaryDirectory
        .appendingPathComponent("crossxcodebuild-uniffi-\(UUID().uuidString)")
      try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
      defer { try? fileManager.removeItem(at: stagingDir) }

      let concreteBindgenArgs = bindgen.bindgenCommand.arguments.map {
        $0 == "<staging-dir>" ? stagingDir.path : $0
      }
      let concreteBindgen = UniFFICommandSpec(
        executable: bindgen.bindgenCommand.executable,
        arguments: concreteBindgenArgs,
        workingDirectory: bindgen.bindgenCommand.workingDirectory
      )
      try runCommandSpec(concreteBindgen, quiet: options.quiet)

      _ = try deployGeneratedBindings(
        from: stagingDir,
        swiftOutputDirectory: URL(fileURLWithPath: bindgen.swiftOutputDirectory),
        ffiOutputDirectory: URL(fileURLWithPath: bindgen.ffiOutputDirectory),
        fileManager: fileManager
      )
    }

    return plan
  }

  private static func resolveHostTarget(
    hostOS: UniFFIHostOS?,
    hostArch: UniFFIHostArch
  ) throws -> UniFFITarget {
    switch (hostOS, hostArch) {
    case (.macos, .arm64): return .macosArm64
    case (.macos, .x86_64): return .macosX86_64
    case (.linux, .arm64): return .linuxArm64
    case (.linux, .x86_64): return .linuxX86_64
    case (.windows, .arm64): return .windowsArm64
    case (.windows, .x86_64): return .windowsX86_64
    case (nil, _): throw UniFFIError.unsupportedHostOS
    }
  }

  private static func cargoProfileDirectoryName(for profile: String) -> String {
    let lower = profile.lowercased()
    if lower == "dev" || lower == "debug" {
      return "debug"
    }
    return profile
  }

  private static func cargoProfileFlags(for profile: String) -> [String] {
    let lower = profile.lowercased()
    if lower == "dev" || lower == "debug" {
      return []
    }
    if lower == "release" {
      return ["--release"]
    }
    return ["--profile", profile]
  }

  private static func validatePlanPaths(
    manifestPath: URL,
    targetBuilds: [UniFFITargetBuildPlan],
    bindgen: UniFFIBindgenPlan?,
    bindgenExecutable: URL?
  ) throws {
    func normalize(_ path: String) -> String {
      URL(fileURLWithPath: path).standardizedFileURL.path
    }

    var inputPaths: [String: String] = [
      normalize(manifestPath.path): "manifest (--manifest-path)"
    ]
    for build in targetBuilds {
      for slicePath in build.sliceArtifactPaths {
        inputPaths[normalize(slicePath)] = "cargo build artifact for target '\(build.target.rawValue)'"
      }
    }
    if let bindgen {
      inputPaths[normalize(bindgen.hostLibraryPath)] = "bindgen host library"
    }
    if let bindgenExecutable {
      inputPaths[normalize(bindgenExecutable.path)] = "bindgen executable (--bindgen-bin)"
    }

    var plannedOutputs: [String: String] = [:]
    func registerOutput(_ path: String, producer: String) throws {
      let normalized = normalize(path)
      if let inputDesc = inputPaths[normalized] {
        throw UniFFIError.outputCollision(
          path: normalized,
          detail: "\(producer) would overwrite input \(inputDesc)"
        )
      }
      if let existingProducer = plannedOutputs[normalized] {
        throw UniFFIError.outputCollision(
          path: normalized,
          detail: "multiple outputs target the same destination (\(existingProducer) and \(producer))"
        )
      }
      plannedOutputs[normalized] = producer
    }

    for build in targetBuilds {
      if let staged = build.stagedOutputPath {
        try registerOutput(staged, producer: "staged output for target '\(build.target.rawValue)'")
      }
      if let embedded = build.embeddedOutputPath {
        try registerOutput(embedded, producer: "embedded output for target '\(build.target.rawValue)'")
      }
    }
    if let bindgen {
      try registerOutput(bindgen.dummyCPath, producer: "bindgen dummy.c")
    }
  }

  private static func validateIdentifier(_ value: String, label: String) throws {
    guard !value.isEmpty, !value.hasPrefix("-") else {
      throw UniFFIError.unsafeIdentifier(label: label, value: value)
    }
    let valid = value.unicodeScalars.allSatisfy { scalar in
      (scalar >= "a" && scalar <= "z")
        || (scalar >= "A" && scalar <= "Z")
        || (scalar >= "0" && scalar <= "9")
        || scalar == "_"
        || scalar == "-"
    }
    guard valid else {
      throw UniFFIError.unsafeIdentifier(label: label, value: value)
    }
  }

  private static func formatCommand(_ spec: UniFFICommandSpec) -> String {
    ([spec.executable] + spec.arguments).joined(separator: " ")
  }

  internal static func resolveExecutableURL(
    for executable: String,
    hostOS: UniFFIHostOS? = UniFFIHostOS.current,
    pathEnvironment: String? = nil,
    fileManager: FileManager = .default
  ) throws -> URL {
    let isExplicitPath = executable.contains("/") || executable.contains("\\")

    if hostOS == .windows {
      if isExplicitPath {
        let url = URL(fileURLWithPath: executable)
        guard url.pathExtension.lowercased() == "exe" else {
          throw UniFFIError.invalidArguments(
            "On Windows, UniFFI builder only allows native .exe executables, not '\(executable)'."
          )
        }
        return url
      }

      let lower = executable.lowercased()
      let fileName: String
      if let dotIndex = lower.lastIndex(of: ".") {
        let ext = String(lower[lower.index(after: dotIndex)...])
        guard ext == "exe" else {
          throw UniFFIError.invalidArguments(
            "On Windows, UniFFI builder only allows native .exe executables, not '\(executable)'."
          )
        }
        fileName = executable
      } else {
        fileName = executable + ".exe"
      }

      let pathEnv = pathEnvironment ?? ProcessRunner.environmentValue("PATH") ?? ""
      let searchDirs = pathEnv.split(separator: ";").compactMap { segment -> URL? in
        let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(fileURLWithPath: trimmed)
      }
      for dir in searchDirs {
        let candidate = dir.appendingPathComponent(fileName)
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
           !isDirectory.boolValue
        {
          return candidate
        }
      }
      throw ProcessRunnerError.executableNotFound(executable)
    }

    if isExplicitPath {
      return URL(fileURLWithPath: executable)
    }
    guard let resolved = ProcessRunner.findExecutable(named: [executable]) else {
      throw ProcessRunnerError.executableNotFound(executable)
    }
    return resolved
  }

  private static func runCommandSpec(_ spec: UniFFICommandSpec, quiet: Bool) throws {
    let executableURL = try resolveExecutableURL(for: spec.executable)
    let workingDir = spec.workingDirectory.map { URL(fileURLWithPath: $0) }
    try ProcessRunner.runChecked(
      executable: executableURL,
      arguments: spec.arguments,
      workingDirectory: workingDir,
      echoOutput: !quiet
    )
  }

  private static func writeAtomically(
    _ data: Data,
    to destination: URL,
    fileManager: FileManager
  ) throws {
    let parent = destination.deletingLastPathComponent()
    try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
    let tmp = parent.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
    do {
      try data.write(to: tmp, options: .atomic)
      if fileManager.fileExists(atPath: destination.path) {
        _ = try fileManager.replaceItemAt(destination, withItemAt: tmp)
      } else {
        try fileManager.moveItem(at: tmp, to: destination)
      }
    } catch {
      try? fileManager.removeItem(at: tmp)
      throw error
    }
  }

  private static func copyAtomically(
    from source: URL,
    to destination: URL,
    fileManager: FileManager
  ) throws {
    let parent = destination.deletingLastPathComponent()
    try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
    let tmp = parent.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
    do {
      try fileManager.copyItem(at: source, to: tmp)
      if fileManager.fileExists(atPath: destination.path) {
        _ = try fileManager.replaceItemAt(destination, withItemAt: tmp)
      } else {
        try fileManager.moveItem(at: tmp, to: destination)
      }
    } catch {
      try? fileManager.removeItem(at: tmp)
      throw error
    }
  }
}
