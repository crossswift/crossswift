#!/usr/bin/env bash
set -euo pipefail

# Builds the standalone HarmonyOS ArkUI Gallery HAP (`dev.crossswift.arkui.gallery`)
# completely out-of-tree in /tmp/swift-arkui-gallery-build so the repository stays clean.
#
# Requirements (e.g. on macOS with DevEco Studio):
# - Swift 6.4.2 toolchain + ARM64 Static Linux SDK (aarch64-swift-linux-musl)
# - DevEco Studio (ohpm + hvigorw + HarmonyOS API 26 SDK / NDK)
#
# Usage:
#   ./build-harmony-gallery.sh [workspace-root] [build-dir]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="${1:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
BUILD_DIR="${2:-/tmp/swift-arkui-gallery-build}"
HAP_DIR="$BUILD_DIR/hap"
RUNTIME_DIR="$HAP_DIR/runtime"

SWIFTC="${SWIFTC:-$HOME/Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/usr/bin/swiftc}"
LLVM_AR="${LLVM_AR:-$HOME/Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/usr/bin/llvm-ar}"
if [[ ! -x "$SWIFTC" ]]; then
  SWIFTC="$(command -v swiftc)"
fi
if [[ ! -x "$LLVM_AR" ]]; then
  LLVM_AR="$HOME/.swiftly/bin/llvm-ar"
fi

SDK_DIR="${SWIFT_STATIC_LINUX_SDK:-$HOME/Library/org.swift.swiftpm/swift-sdks/swift-6.4.2-RELEASE_static-linux-0.1.0.artifactbundle/swift-6.4.2-RELEASE_static-linux-0.1.0/swift-linux-musl/musl-1.2.5.sdk/aarch64}"
RESOURCES_DIR="$SDK_DIR/usr/lib/swift_static"
LIBRARIES_DIR="$RESOURCES_DIR/linux-static"

DEVECO_HOME="${DEVECO_STUDIO_HOME:-/Applications/DevEco-Studio.app/Contents}"
NODE_BIN="$DEVECO_HOME/tools/node/bin/node"
OHPM_BIN="$DEVECO_HOME/tools/ohpm/bin/ohpm"
HVIGOR_JS="$DEVECO_HOME/tools/hvigor/bin/hvigorw.js"
JAVA_HOME_DIR="$DEVECO_HOME/jbr/Contents/Home"

if [[ ! -d "$LIBRARIES_DIR" ]]; then
  echo "ERROR: Swift Static Linux SDK not found at $SDK_DIR" >&2
  exit 1
fi

if [[ ! -e "$RESOURCES_DIR/<clang-system-vfs-overlay>" ]]; then
  printf '%s\n' '{"version":0,"roots":[]}' > "$RESOURCES_DIR/<clang-system-vfs-overlay>"
fi

echo "==> Staging HarmonyOS Stage HAP at $HAP_DIR"
mkdir -p "$HAP_DIR" "$RUNTIME_DIR"
cp -R "$ROOT/Examples/Galleries/SwiftArkUI/HarmonyApp/"* "$HAP_DIR/"

# Generate 1x1 PNG app icons if absent
mkdir -p "$HAP_DIR/AppScope/resources/base/media" "$HAP_DIR/entry/src/main/resources/base/media"
ICON_B64="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
echo "$ICON_B64" | base64 -d > "$HAP_DIR/AppScope/resources/base/media/icon.png"
echo "$ICON_B64" | base64 -d > "$HAP_DIR/entry/src/main/resources/base/media/icon.png"

# Pull generated ArkTS dispatcher and N-API shim from Sources/SwiftArkUIHarmony/
cp "$ROOT/Sources/SwiftArkUIHarmony/ArkTS/GeneratedArkUIDispatcher.ets" \
   "$HAP_DIR/entry/src/main/ets/pages/GeneratedArkUIDispatcher.ets"
cp "$ROOT/Sources/SwiftArkUIHarmony/SwiftArkUINapiShim.cpp" \
   "$HAP_DIR/entry/src/main/cpp/SwiftArkUINapiShim.cpp"

compile_module() {
  local mod_name="$1"
  shift
  echo "==> Compiling Swift module $mod_name (aarch64-swift-linux-musl)"
  "$SWIFTC" \
    -target aarch64-swift-linux-musl \
    -sdk "$SDK_DIR" \
    -resource-dir "$RESOURCES_DIR" \
    -static-stdlib \
    -swift-version 5 \
    -parse-as-library \
    -whole-module-optimization \
    -Osize \
    -Xllvm -function-sections \
    -Xllvm -data-sections \
    -I "$RUNTIME_DIR" \
    -emit-object \
    -emit-module \
    -module-name "$mod_name" \
    -emit-module-path "$RUNTIME_DIR/${mod_name}.swiftmodule" \
    -o "$RUNTIME_DIR/${mod_name}.o" \
    "$@"
}

compile_module CrossNativeToolkitCore "$ROOT"/Sources/CrossNativeToolkitCore/*.swift
compile_module SwiftArkUI \
  "$ROOT/Sources/SwiftArkUI/SwiftArkUIRuntime.swift" \
  "$ROOT/Sources/SwiftArkUI/Generated/ArkUIGenerated.swift"
compile_module SwiftArkUIHarmony \
  "$ROOT/Sources/SwiftArkUIHarmony/SwiftArkUIHarmonyHost.swift"
compile_module SwiftArkUIGalleryApp \
  "$ROOT/Examples/Galleries/SwiftArkUI/PhosphorIcons.swift" \
  "$ROOT/Examples/Galleries/SwiftArkUI/ArkUIThemes.swift" \
  "$ROOT/Examples/Galleries/SwiftArkUI/SwiftArkUIGalleryApp.swift"

echo "==> Staging Swift Static Linux runtime archives (stripping local-exec TLS object)"
for name in swiftCore swift_Concurrency swift_StringProcessing swift_RegexParser \
  swiftMusl swiftSynchronization swiftDispatch dispatch BlocksRuntime; do
  cp -f "$LIBRARIES_DIR/lib${name}.a" "$RUNTIME_DIR/"
done
cp -f "$LIBRARIES_DIR/aarch64/swiftrt.o" \
  "$SDK_DIR/usr/lib/libc++.a" \
  "$SDK_DIR/usr/lib/libc++abi.a" \
  "$RUNTIME_DIR/"
"$LLVM_AR" d "$RUNTIME_DIR/libc++abi.a" cxa_exception_storage.cpp.o

export DEVECO_SDK_HOME="$DEVECO_HOME/sdk"
export JAVA_HOME="$JAVA_HOME_DIR"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/ohpm/bin:$JAVA_HOME_DIR/bin:$PATH"

cd "$HAP_DIR"
echo "==> Running ohpm install --all"
"$OHPM_BIN" install --all

echo "==> Running hvigorw assembleHap"
"$NODE_BIN" "$HVIGOR_JS" --mode module -p product=default assembleHap --no-daemon

HAP_OUT="$HAP_DIR/entry/build/default/outputs/default/entry-default-unsigned.hap"
if [[ ! -f "$HAP_OUT" ]]; then
  echo "ERROR: Expected HAP not found at $HAP_OUT" >&2
  exit 1
fi
ls -lh "$HAP_OUT"
echo "BUILD_OK: $HAP_OUT"
