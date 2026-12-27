import Foundation

/// Stages the Android library separately from the adapter compiled in the app.
enum AndroidLiquidGlassModule {
  static let minimumAPI = 31
  static let compileSDK = "compileSdk { version = release(37) { minorApiLevel = 1 } }"
  static let androidPlugin = "9.5.3"
  static let composePlugin = "2.4.21"
  static let plugins = """
        plugins {
            id 'com.android.library' version '\(androidPlugin)'
            id 'org.jetbrains.kotlin.plugin.compose' version '\(composePlugin)'
        }
    """
  static let setup = "host.glassRenderer = { dev.crossswift.swiftui.rememberAndroidGlassRenderer() }"

  static func enabled(_ settings: [String: String]) -> Bool {
    settings["ANDROID_LIQUID_GLASS"]?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "YES"
  }

  static func stage(from root: URL, to destination: URL, enabled: Bool) throws {
    let library = root.appendingPathComponent("Sources/AndroidLiquidGlass")
    let module = destination.appendingPathComponent("AndroidLiquidGlass")
    let fm = FileManager.default
    guard enabled || fm.fileExists(atPath: module.path) else { return }
    var inputs: [String: URL] = [:]
    if enabled {
      inputs["build.gradle"] = library.appendingPathComponent("build.gradle")
      let sources = library.appendingPathComponent("src/main")
      for path in try fm.subpathsOfDirectory(atPath: sources.path) {
        let url = sources.appendingPathComponent(path)
        if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
          inputs["src/main/" + path] = url
        }
      }
    }
    try AndroidBuilder.stageTemplates(inputs, in: module)
  }
}
