#!/usr/bin/env bash
set -euo pipefail

# Builds the standalone SwiftCompose Material 3 Gallery APK for Android (arm64-v8a)
# using Swift 6.4.2 Android SDK (aarch64-unknown-linux-android28) and Gradle in /tmp
# so the repository stays clean of build artifacts and binaries.
#
# Usage:
#   ./build-android-gallery.sh [--install] [--serial <adb-serial>] [--build-dir <dir>]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
BUILD_DIR="${SWIFT_COMPOSE_GALLERY_BUILD_DIR:-/tmp/swift-compose-gallery-android}"
INSTALL_APK=0
ADB_SERIAL="${ANDROID_SERIAL:-}"
SWIFT_ANDROID_SDK="${SWIFT_ANDROID_SDK:-swift-6.4.2-RELEASE_android}"
ANDROID_TRIPLE="${ANDROID_TRIPLE:-aarch64-unknown-linux-android28}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install)
      INSTALL_APK=1
      shift
      ;;
    --serial)
      ADB_SERIAL="$2"
      shift 2
      ;;
    --build-dir)
      BUILD_DIR="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

# Resolve Swift toolchain (prefer Swift 6.4.2 or swiftly swift)
SWIFT_BIN="${SWIFT_BIN:-}"
if [[ -z "$SWIFT_BIN" ]]; then
  if [[ -x "$HOME/Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/usr/bin/swift" ]]; then
    SWIFT_BIN="$HOME/Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/usr/bin/swift"
  elif command -v swift >/dev/null 2>&1; then
    SWIFT_BIN="$(command -v swift)"
  else
    echo "ERROR: swift toolchain not found" >&2
    exit 1
  fi
fi

# Resolve Android SDK & NDK
ANDROID_SDK_DIR="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
if [[ ! -d "$ANDROID_SDK_DIR" ]]; then
  echo "ERROR: Android SDK not found at $ANDROID_SDK_DIR" >&2
  exit 1
fi

NDK_DIR="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [[ -z "$NDK_DIR" ]]; then
  NDK_DIR="$(ls -d "$ANDROID_SDK_DIR"/ndk/* 2>/dev/null | sort -V | tail -n 1 || true)"
fi
if [[ -z "$NDK_DIR" || ! -d "$NDK_DIR" ]]; then
  echo "ERROR: Android NDK not found under $ANDROID_SDK_DIR/ndk" >&2
  exit 1
fi

LLVM_PREBUILT="$(ls -d "$NDK_DIR"/toolchains/llvm/prebuilt/* 2>/dev/null | head -n 1 || true)"
LLVM_STRIP="$LLVM_PREBUILT/bin/llvm-strip"
LIBCXX_SHARED="$LLVM_PREBUILT/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so"
if [[ ! -x "$LLVM_STRIP" || ! -f "$LIBCXX_SHARED" ]]; then
  echo "ERROR: NDK llvm-strip or libc++_shared.so missing under $LLVM_PREBUILT" >&2
  exit 1
fi

# Resolve Java 17+
if [[ -z "${JAVA_HOME:-}" ]]; then
  if [[ -d "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home" ]]; then
    export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
  elif command -v /usr/libexec/java_home >/dev/null 2>&1; then
    export JAVA_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null || /usr/libexec/java_home)"
  fi
fi

SWIFT_PKG_DIR="$BUILD_DIR/swift-pkg"
SWIFT_SCRATCH_DIR="$BUILD_DIR/swift-scratch"
ANDROID_STAGE_DIR="$BUILD_DIR/android-app"
JNI_LIBS_DIR="$ANDROID_STAGE_DIR/app/src/main/jniLibs/arm64-v8a"

echo "==> Staging SwiftPM Android package at $SWIFT_PKG_DIR"
rm -rf "$SWIFT_PKG_DIR/Sources"
mkdir -p \
  "$SWIFT_PKG_DIR/Sources/CrossNativeToolkitCore" \
  "$SWIFT_PKG_DIR/Sources/SwiftCompose/Generated" \
  "$SWIFT_PKG_DIR/Sources/CSwiftComposeAndroid/include" \
  "$SWIFT_PKG_DIR/Sources/SwiftComposeAndroid" \
  "$SWIFT_PKG_DIR/Sources/SwiftComposeGallery"

cp "$REPO_ROOT"/Sources/CrossNativeToolkitCore/*.swift \
  "$SWIFT_PKG_DIR/Sources/CrossNativeToolkitCore/"
cp "$REPO_ROOT/Sources/SwiftCompose/SwiftComposeRuntime.swift" \
  "$SWIFT_PKG_DIR/Sources/SwiftCompose/"
cp "$REPO_ROOT/Sources/SwiftCompose/Generated/ComposeGenerated.swift" \
  "$SWIFT_PKG_DIR/Sources/SwiftCompose/Generated/"
cp "$REPO_ROOT/Sources/SwiftComposeAndroid/CSwiftComposeAndroid/SwiftComposeJNI.c" \
  "$SWIFT_PKG_DIR/Sources/CSwiftComposeAndroid/"
cp "$REPO_ROOT/Sources/SwiftComposeAndroid/CSwiftComposeAndroid/include/CSwiftComposeAndroid.h" \
  "$SWIFT_PKG_DIR/Sources/CSwiftComposeAndroid/include/"
cp "$REPO_ROOT/Sources/SwiftComposeAndroid/SwiftComposeAndroidHost.swift" \
  "$SWIFT_PKG_DIR/Sources/SwiftComposeAndroid/"
cp "$SCRIPT_DIR/MaterialThemes.swift" \
   "$SCRIPT_DIR/PhosphorIcons.swift" \
   "$SCRIPT_DIR/SwiftComposeGalleryApp.swift" \
   "$SCRIPT_DIR/AndroidEntry.swift" \
   "$SWIFT_PKG_DIR/Sources/SwiftComposeGallery/"

cat > "$SWIFT_PKG_DIR/Package.swift" <<'EOF'
// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "SwiftComposeGallery",
  products: [
    .library(name: "SwiftComposeGallery", type: .dynamic, targets: ["SwiftComposeGallery"]),
  ],
  targets: [
    .target(
      name: "CrossNativeToolkitCore",
      swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
    ),
    .target(
      name: "SwiftCompose",
      dependencies: ["CrossNativeToolkitCore"],
      swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
    ),
    .target(
      name: "CSwiftComposeAndroid",
      publicHeadersPath: "include"
    ),
    .target(
      name: "SwiftComposeAndroid",
      dependencies: ["SwiftCompose", "CSwiftComposeAndroid"],
      swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
    ),
    .target(
      name: "SwiftComposeGallery",
      dependencies: ["SwiftCompose", "SwiftComposeAndroid"],
      swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
    ),
  ]
)
EOF

echo "==> Building libSwiftComposeGallery.so ($ANDROID_TRIPLE, $SWIFT_ANDROID_SDK)"
export ANDROID_NDK_HOME="$NDK_DIR"
export ANDROID_NDK_ROOT="$NDK_DIR"

BUILD_ARGS=(
  build
  --package-path "$SWIFT_PKG_DIR"
  --scratch-path "$SWIFT_SCRATCH_DIR"
  --swift-sdk "$SWIFT_ANDROID_SDK"
  --triple "$ANDROID_TRIPLE"
  --static-swift-stdlib
  --configuration release
  --product SwiftComposeGallery
  -Xswiftc -Osize
  -Xswiftc -Xllvm -Xswiftc -function-sections
  -Xswiftc -Xllvm -Xswiftc -data-sections
)

"$SWIFT_BIN" "${BUILD_ARGS[@]}"
BIN_DIR="$("$SWIFT_BIN" "${BUILD_ARGS[@]}" --show-bin-path | tail -n 1)"
BUILT_SO="$BIN_DIR/libSwiftComposeGallery.so"
if [[ ! -f "$BUILT_SO" ]]; then
  echo "ERROR: Expected shared library not found at $BUILT_SO" >&2
  exit 1
fi

echo "==> Staging Android Gradle host at $ANDROID_STAGE_DIR"
mkdir -p "$ANDROID_STAGE_DIR" "$JNI_LIBS_DIR"
rsync -a --delete \
  --exclude '.gradle/' \
  --exclude 'build/' \
  --exclude 'app/build/' \
  --exclude 'app/src/main/jniLibs/' \
  --exclude 'local.properties' \
  "$SCRIPT_DIR/AndroidApp/" "$ANDROID_STAGE_DIR/"

# Sync latest generated Kotlin dispatcher and JNI bridge from Sources/SwiftComposeAndroid
mkdir -p "$ANDROID_STAGE_DIR/app/src/main/kotlin/dev/crossswiftui/compose"
cp "$REPO_ROOT/Sources/SwiftComposeAndroid/Kotlin/dev/crossswiftui/compose/GeneratedComposeDispatcher.kt" \
   "$REPO_ROOT/Sources/SwiftComposeAndroid/Kotlin/dev/crossswiftui/compose/SwiftComposeBridge.kt" \
   "$ANDROID_STAGE_DIR/app/src/main/kotlin/dev/crossswiftui/compose/"

# Copy Gradle wrapper from repo template
mkdir -p "$ANDROID_STAGE_DIR/gradle/wrapper"
cp "$REPO_ROOT/Sources/CrossSwiftUI/Android/GradleWrapper/gradlew" "$ANDROID_STAGE_DIR/"
cp "$REPO_ROOT/Sources/CrossSwiftUI/Android/GradleWrapper/gradlew.bat" "$ANDROID_STAGE_DIR/"
cp "$REPO_ROOT/Sources/CrossSwiftUI/Android/GradleWrapper/gradle/wrapper/gradle-wrapper.jar" \
   "$REPO_ROOT/Sources/CrossSwiftUI/Android/GradleWrapper/gradle/wrapper/gradle-wrapper.properties" \
   "$ANDROID_STAGE_DIR/gradle/wrapper/"
chmod +x "$ANDROID_STAGE_DIR/gradlew"

# Strip and install native libraries
mkdir -p "$JNI_LIBS_DIR"
"$LLVM_STRIP" --strip-unneeded -o "$JNI_LIBS_DIR/libSwiftComposeGallery.so" "$BUILT_SO"
"$LLVM_STRIP" --strip-unneeded -o "$JNI_LIBS_DIR/libc++_shared.so" "$LIBCXX_SHARED"
ls -lh "$JNI_LIBS_DIR/libSwiftComposeGallery.so" "$JNI_LIBS_DIR/libc++_shared.so"

printf 'sdk.dir=%s\n' "$ANDROID_SDK_DIR" > "$ANDROID_STAGE_DIR/local.properties"

echo "==> Building Android Debug APK (allWarningsAsErrors = true)"
(
  cd "$ANDROID_STAGE_DIR"
  ./gradlew :app:assembleDebug --no-daemon
)

APK_OUT="$ANDROID_STAGE_DIR/app/build/outputs/apk/debug/app-debug.apk"
if [[ ! -f "$APK_OUT" ]]; then
  echo "ERROR: Expected APK not found at $APK_OUT" >&2
  exit 1
fi
ls -lh "$APK_OUT"
echo "BUILD_OK: $APK_OUT"

if [[ "$INSTALL_APK" == "1" ]]; then
  ADB_CMD=(adb)
  if [[ -n "$ADB_SERIAL" ]]; then
    ADB_CMD+=(-s "$ADB_SERIAL")
  fi
  echo "==> Installing and launching on Android device"
  "${ADB_CMD[@]}" install -r "$APK_OUT"
  "${ADB_CMD[@]}" shell am start -W -n dev.crossswift.compose.gallery/.MainActivity
fi
