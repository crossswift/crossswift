import Foundation

extension AndroidBuilder {
  static func stageGradleWrapper(from crossSwiftRoot: URL, to destinationDir: URL) throws -> URL {
    let fm = FileManager.default
    let templateRoot = crossSwiftRoot.appendingPathComponent("Sources/CrossXcodeBuild/Android/GradleWrapper")
    for rel in ["gradlew", "gradlew.bat", "gradle/wrapper/gradle-wrapper.jar", "gradle/wrapper/gradle-wrapper.properties"] {
      let src = templateRoot.appendingPathComponent(rel)
      let dst = destinationDir.appendingPathComponent(rel)
      if fm.fileExists(atPath: src.path) {
        try IncrementalFileWriter.copyFileIfChanged(from: src, to: dst)
      }
    }
    let gradlewURL = destinationDir.appendingPathComponent("gradlew")
    #if !os(Windows)
      if fm.fileExists(atPath: gradlewURL.path) {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gradlewURL.path)
      }
    #endif
    return gradlewURL
  }

  // Both hosts own the generated Kotlin tree. Drop stale host and activity files
  // when a project changes its application ID or switches UI frameworks.
  static func stageKotlinHost(
    from crossSwiftRoot: URL, to kotlinRoot: URL, appPath: String, usesSwiftCompose: Bool
  ) throws {
    let module = usesSwiftCompose ? "SwiftCompose" : "CrossSwiftUI"
    let hostPath = usesSwiftCompose ? "dev/crossswift/compose" : "dev/crossswift/swiftui"
    let source = crossSwiftRoot.appendingPathComponent("Sources/\(module)/Android/Kotlin/\(hostPath)")
    let files = try FileManager.default.contentsOfDirectory(atPath: source.path).filter { $0.hasSuffix(".kt") }
    let activity = kotlinRoot.appendingPathComponent("\(appPath)/MainActivity.kt")
    var keep: Set<URL> = [activity.standardizedFileURL]
    for file in files {
      let path = "\(hostPath)/\(file)"
      try IncrementalFileWriter.copyFileIfChanged(
        from: source.appendingPathComponent(file), to: kotlinRoot.appendingPathComponent(path)
      )
      keep.insert(kotlinRoot.appendingPathComponent(path).standardizedFileURL)
    }
    // Only remove files emitted by these builders, leaving custom sources alone.
    let generated: Set<String> = [
      "MainActivity.kt", "SwiftUIComposeHost.kt", "SwiftUIRenderers.kt", "GlassBackdrop.kt",
      "ComposeBridge.kt", "GeneratedDispatcher.kt",
    ]
    if let entries = FileManager.default.enumerator(at: kotlinRoot, includingPropertiesForKeys: nil) {
      for case let file as URL in entries where generated.contains(file.lastPathComponent) {
        guard !keep.contains(file.standardizedFileURL),
              let text = try? String(contentsOf: file, encoding: .utf8),
              text.contains(file.lastPathComponent == "MainActivity.kt" ? "import dev.crossswift" : "package dev.crossswift")
        else { continue }
        try FileManager.default.removeItem(at: file)
      }
    }
  }

  public static func stageProject(
    project: ResolvedXcodeProject,
    androidArtifacts: AndroidBuildArtifacts,
    compiledAssets: CompiledAssets,
    crossSwiftRoot: URL,
    destinationDir: URL,
    quiet: Bool = false
  ) throws -> URL? {
    if androidArtifacts.usesSwiftCompose {
      return try SwiftComposeBuilder.stageProject(
        project: project,
        androidArtifacts: androidArtifacts,
        compiledAssets: compiledAssets,
        crossSwiftRoot: crossSwiftRoot,
        destinationDir: destinationDir,
        quiet: quiet
      )
    }
    let fm = FileManager.default
    let target = project.mainTarget
    let displayName = target.infoPlistKeys["CFBundleDisplayName"] ?? target.productName
    let pkg = androidArtifacts.androidPackageName
    let pkgRelPath = pkg.replacingOccurrences(of: ".", with: "/")
    let versionCode = Int(target.buildVersion.prefix(while: { $0.isNumber })) ?? 1

    let appDir = destinationDir.appendingPathComponent("app")
    let mainDir = appDir.appendingPathComponent("src/main")
    let kotlinRoot = mainDir.appendingPathComponent("kotlin")
    let appKotlinDir = kotlinRoot.appendingPathComponent(pkgRelPath)
    let jniLibsDest = mainDir.appendingPathComponent("jniLibs")
    let assetsResourcesDest = mainDir.appendingPathComponent("assets/Resources")
    let resValuesDir = mainDir.appendingPathComponent("res/values")
    let resMipmapDir = mainDir.appendingPathComponent("res/mipmap-xxhdpi")

    for dir in [
      resValuesDir, resMipmapDir, assetsResourcesDest.deletingLastPathComponent(),
    ] {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    // Incrementally sync compiled jniLibs (<abi>/lib<Exec>.so + libc++_shared.so)
    try IncrementalFileWriter.syncDirectory(from: androidArtifacts.jniLibsDirectory, to: jniLibsDest)

    // Incrementally sync compiled app resources into assets/Resources
    try IncrementalFileWriter.syncDirectory(from: compiledAssets.resourcesDirectory, to: assetsResourcesDest)

    try stageKotlinHost(from: crossSwiftRoot, to: kotlinRoot, appPath: pkgRelPath, usesSwiftCompose: false)

    // Copy app icon if compiled
    let iconSource = compiledAssets.resourcesDirectory.appendingPathComponent("AppIcon.png")
    let hasLauncherIcon = fm.fileExists(atPath: iconSource.path)
    if hasLauncherIcon {
      try IncrementalFileWriter.copyFileIfChanged(
        from: iconSource,
        to: resMipmapDir.appendingPathComponent("ic_launcher.png")
      )
    }

    let gradlewURL = try AndroidBuilder.stageGradleWrapper(from: crossSwiftRoot, to: destinationDir)

    // settings.gradle & gradle.properties
    try IncrementalFileWriter.writeIfChanged(
      text: """
      pluginManagement {
          repositories {
              google()
              mavenCentral()
              gradlePluginPortal()
          }
      }

      dependencyResolutionManagement {
          repositories {
              google()
              mavenCentral()
          }
      }

      rootProject.name = '\(escapeGroovy(target.productName))'
      include ':app'
      """,
      to: destinationDir.appendingPathComponent("settings.gradle")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      android.useAndroidX=true
      org.gradle.jvmargs=-Xmx2g -Dfile.encoding=UTF-8
      """,
      to: destinationDir.appendingPathComponent("gradle.properties")
    )

    if let sdkURL = androidArtifacts.androidSDKURL {
      let escapedSDK = sdkURL.path.replacingOccurrences(of: "\\", with: "\\\\")
      try IncrementalFileWriter.writeIfChanged(
        text: "sdk.dir=\(escapedSDK)\n",
        to: destinationDir.appendingPathComponent("local.properties")
      )
    }

    let abiFilterList = androidArtifacts.abis.map { "'\($0)'" }.joined(separator: ", ")
    try IncrementalFileWriter.writeIfChanged(
      text: """
      plugins {
          id 'com.android.application' version '9.0.1'
          id 'org.jetbrains.kotlin.plugin.compose' version '2.2.10'
      }

      android {
          namespace = '\(escapeGroovy(pkg))'
          compileSdk = 36

          defaultConfig {
              applicationId = '\(escapeGroovy(pkg))'
              minSdk = \(androidArtifacts.apiLevel)
              targetSdk = 36
              versionCode = \(versionCode)
              versionName = '\(escapeGroovy(target.marketingVersion))'
              ndk.abiFilters.addAll([\(abiFilterList)])
          }

          buildTypes {
              release {
                  signingConfig = signingConfigs.debug
              }
          }

          compileOptions {
              sourceCompatibility = JavaVersion.VERSION_17
              targetCompatibility = JavaVersion.VERSION_17
          }

          buildFeatures {
              compose = true
          }
      }

      dependencies {
          implementation platform('androidx.compose:compose-bom:2026.03.01')
          implementation 'androidx.compose.material3:material3'
          implementation 'androidx.activity:activity-compose:1.11.0'
          implementation 'androidx.navigation:navigation-compose:2.9.7'
      }
      """,
      to: appDir.appendingPathComponent("build.gradle")
    )

    let iconAttr = hasLauncherIcon ? "\n        android:icon=\"@mipmap/ic_launcher\"" : ""
    try IncrementalFileWriter.writeIfChanged(
      text: """
      <?xml version="1.0" encoding="utf-8"?>
      <manifest xmlns:android="http://schemas.android.com/apk/res/android">
          <application
              android:label="\(escapeXML(displayName))"\(iconAttr)
              android:theme="@style/AppTheme">
              <activity
                  android:name=".MainActivity"
                  android:exported="true"
                  android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|uiMode|keyboard|keyboardHidden|density"
                  android:windowSoftInputMode="adjustResize">
                  <intent-filter>
                      <action android:name="android.intent.action.MAIN" />
                      <category android:name="android.intent.category.LAUNCHER" />
                  </intent-filter>
              </activity>
          </application>
      </manifest>
      """,
      to: mainDir.appendingPathComponent("AndroidManifest.xml")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      <?xml version="1.0" encoding="utf-8"?>
      <resources>
          <style name="AppTheme" parent="android:style/Theme.Material.Light.NoActionBar">
              <item name="android:statusBarColor">@android:color/transparent</item>
              <item name="android:navigationBarColor">@android:color/transparent</item>
              <item name="android:windowLightStatusBar">true</item>
              <item name="android:windowLayoutInDisplayCutoutMode">shortEdges</item>
          </style>
      </resources>
      """,
      to: resValuesDir.appendingPathComponent("styles.xml")
    )

    try IncrementalFileWriter.writeIfChanged(
      text: """
      package \(pkg)

    import android.content.res.AssetManager
    import android.graphics.Color as AndroidColor
    import android.os.Build
    import android.os.Bundle
    import android.system.Os
    import android.view.WindowManager
    import androidx.activity.ComponentActivity
    import androidx.activity.SystemBarStyle
    import androidx.activity.compose.setContent
    import androidx.activity.enableEdgeToEdge
    import androidx.compose.foundation.isSystemInDarkTheme
    import androidx.compose.foundation.layout.WindowInsets
    import androidx.compose.foundation.layout.asPaddingValues
    import androidx.compose.foundation.layout.fillMaxSize
    import androidx.compose.foundation.layout.imePadding
    import androidx.compose.foundation.layout.navigationBars
    import androidx.compose.material3.MaterialTheme
    import androidx.compose.material3.Surface
    import androidx.compose.runtime.LaunchedEffect
    import androidx.compose.ui.Modifier
    import androidx.compose.ui.graphics.Color
    import androidx.compose.ui.graphics.luminance
    import androidx.core.view.WindowCompat
    import dev.crossswift.swiftui.SwiftUIComposeHost
    import java.io.File
    import java.util.Locale

    class MainActivity : ComponentActivity() {
        private lateinit var host: SwiftUIComposeHost

        override fun onCreate(savedInstanceState: Bundle?) {
            enableEdgeToEdge(
                statusBarStyle = SystemBarStyle.auto(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT),
                navigationBarStyle = SystemBarStyle.auto(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT),
            )
            super.onCreate(savedInstanceState)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.attributes = window.attributes.apply {
                    layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                window.attributes = window.attributes.apply {
                    layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                window.isNavigationBarContrastEnforced = false
                window.isStatusBarContrastEnforced = false
            }
            val resourcesDir = File(filesDir, "CrossSwiftResources")
            extractAssetsRecursively(assets, "Resources", resourcesDir)
            Os.setenv("CROSS_SWIFTUI_RESOURCES_DIR", resourcesDir.absolutePath, true)
            Os.setenv("CROSS_SWIFTUI_LANGUAGE", Locale.getDefault().toLanguageTag(), true)
            Os.setenv("TZ", java.util.TimeZone.getDefault().id, true)

            host = SwiftUIComposeHost(nativeCreate())
            setContent {
                val systemDark = isSystemInDarkTheme()
                val colors = host.resolveMaterialColorScheme(systemDark)
                val effectiveDark = host.themeDark ?: systemDark
                val surfaceBg = if (effectiveDark) Color.Black else Color(0xFFF2F2F7)
                val effectiveBg = host.rootBackground ?: surfaceBg
                val useDarkStatusBars = effectiveBg.luminance() < 0.5f
                val useDarkNavBars = effectiveBg.luminance() < 0.5f
                LaunchedEffect(useDarkStatusBars, useDarkNavBars) {
                    val statusStyle = if (useDarkStatusBars) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    }
                    val navStyle = if (useDarkNavBars) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    }
                    enableEdgeToEdge(statusBarStyle = statusStyle, navigationBarStyle = navStyle)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        window.isNavigationBarContrastEnforced = false
                        window.isStatusBarContrastEnforced = false
                    }
                    WindowCompat.getInsetsController(window, window.decorView).apply {
                        isAppearanceLightStatusBars = !useDarkStatusBars
                        isAppearanceLightNavigationBars = !useDarkNavBars
                    }
                }
                val bottomNavInset = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
                MaterialTheme(colorScheme = colors) {
                    Surface(Modifier.fillMaxSize(), color = effectiveBg) {
                        host.Content(
                            modifier = Modifier
                                .fillMaxSize()
                                .imePadding(),
                            bottomSystemBarInset = bottomNavInset,
                        )
                    }
                }
            }
        }

        private fun extractAssetsRecursively(assetManager: AssetManager, assetPath: String, dest: File) {
            val children = assetManager.list(assetPath) ?: return
            if (children.isEmpty()) {
                dest.parentFile?.mkdirs()
                assetManager.open(assetPath).use { input ->
                    dest.outputStream().use { output -> input.copyTo(output) }
                }
            } else {
                dest.mkdirs()
                for (child in children) {
                    extractAssetsRecursively(assetManager, "$assetPath/$child", File(dest, child))
                }
            }
        }

        override fun onDestroy() {
            host.close()
            super.onDestroy()
        }

        private external fun nativeCreate(): Long

        companion object {
            init {
                System.loadLibrary("\(escapeKotlin(androidArtifacts.libraryName))")
            }
        }
    }
    """,
      to: appKotlinDir.appendingPathComponent("MainActivity.kt")
    )

    // Assemble APK automatically when Gradle wrapper, Java, and Android SDK are available
    guard fm.isExecutableFile(atPath: gradlewURL.path),
          androidArtifacts.androidSDKURL != nil,
          ProcessRunner.findExecutable(named: ["java"]) != nil
    else {
      return nil
    }

    let isRelease = androidArtifacts.configuration == .release
    let gradleTask = isRelease ? ":app:assembleRelease" : ":app:assembleDebug"
    let variantDir = isRelease ? "release" : "debug"

    var gradleEnv: [String: String] = [:]
    if let sdkURL = androidArtifacts.androidSDKURL {
      gradleEnv["ANDROID_HOME"] = sdkURL.path
      gradleEnv["ANDROID_SDK_ROOT"] = sdkURL.path
    }
    gradleEnv["ANDROID_NDK_HOME"] = androidArtifacts.androidNDKURL.path

    if !quiet {
      ProcessRunner.writeStdoutLine("Assembling Android APK (\(gradleTask))...")
    }
    let gradleResult = try ProcessRunner.run(
      executable: gradlewURL,
      arguments: [gradleTask, "--no-daemon", "--console=plain"],
      workingDirectory: destinationDir,
      environmentOverrides: gradleEnv,
      echoOutput: !quiet
    )
    if gradleResult.exitCode != 0 {
      throw ProcessRunnerError.commandFailed(
        command: "\(gradlewURL.path) \(gradleTask) --no-daemon",
        exitCode: gradleResult.exitCode,
        output: gradleResult.stdout + "\n" + gradleResult.stderr
      )
    }

    let builtAPK = appDir.appendingPathComponent("build/outputs/apk/\(variantDir)/app-\(variantDir).apk")
    guard fm.fileExists(atPath: builtAPK.path) else {
      return nil
    }
    let stagedAPK = destinationDir.appendingPathComponent("\(target.productName).apk")
    try IncrementalFileWriter.copyFileIfChanged(from: builtAPK, to: stagedAPK)
    return stagedAPK
  }
}
