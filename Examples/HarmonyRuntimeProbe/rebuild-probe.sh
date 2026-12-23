#!/usr/bin/env bash
# Rebuild only the probe's Swift module, repack and reinstall the HAP.
#
# `prepare-runtime.sh` recompiles SwiftUIRuntime as well (~40 s every time).
# When only the probe's own Swift sources change, this script reuses the cached
# runtime objects and recompiles just the `Probe` module, then installs.
#
# Requires the Swift 6.4.2 host toolchain (the SDK's standard library modules
# are 6.4.2; an older compiler cannot import them):
#   SWIFT_TOOLCHAIN_BIN=... swift-6.4.2-RELEASE-osx-package.pkg/Payload/usr/bin
set -euo pipefail

cd "$(dirname "$0")"
deveco="${DEVECO_STUDIO_HOME:-/Applications/DevEco-Studio.app/Contents}"
device="${HARMONY_DEVICE:-127.0.0.1:5555}"
hdc=("$deveco/sdk/default/openharmony/toolchains/hdc" -t "$device")
bundle=dev.crossswiftui.runtimeprobe
sdk_name=swift-6.4.2-RELEASE_static-linux-0.1.0
sdk_path="$sdk_name.artifactbundle/$sdk_name/swift-linux-musl/musl-1.2.5.sdk/aarch64"
inputs="$PWD/.build/runtime"
sdk="$PWD/.build/sdk/$sdk_path"
nativeapi="${NATIVEAPI_SWIFT_PATH:-$PWD/../../../nativeapi/bindings/swift}"

if [[ ! -f "$inputs/SwiftUIRuntime.o" || ! -d "$sdk" ]]; then
  echo "Runtime objects or SDK missing; run prepare-runtime.sh once first." >&2
  exit 1
fi
toolchain="${SWIFT_TOOLCHAIN_BIN:?set SWIFT_TOOLCHAIN_BIN to a Swift 6.4.2 toolchain bin directory}"

"$toolchain/swiftc" -target aarch64-swift-linux-musl -sdk "$sdk" \
  -resource-dir "$sdk/usr/lib/swift_static" -static-stdlib -parse-as-library \
  -whole-module-optimization -emit-object -emit-module -O -D CROSS_SWIFTUI_HARMONY \
  -I "$inputs" -package-name CrossSwiftUI -module-name Probe -emit-module-path "$inputs/Probe.swiftmodule" \
  -o "$inputs/Probe.o" \
  entry/src/main/cpp/Probe.swift \
  entry/src/main/cpp/HarmonyBackend.swift \
  entry/src/main/cpp/GalleryHostStub.swift \
  -I "$nativeapi/Sources/CNativeAPI/include"

export DEVECO_SDK_HOME="$deveco/sdk"
export JAVA_HOME="$deveco/jbr/Contents/Home"
export PATH="$deveco/tools/node/bin:$deveco/tools/ohpm/bin:$JAVA_HOME/bin:$PATH"
export NATIVEAPI_SWIFT_PATH="$nativeapi"
export CROSS_PROBE_ONLY=1
export CROSS_PROBE_ENGINE=1

node "$deveco/tools/hvigor/bin/hvigorw.js" --mode module -p product=default assembleHap --no-daemon \
  >/tmp/probe-build.log 2>&1 || { tail -30 /tmp/probe-build.log; exit 1; }
grep -E "BUILD (SUCCESSFUL|FAILED)" /tmp/probe-build.log

hap=entry/build/default/outputs/default/entry-default-unsigned.hap
"${hdc[@]}" shell aa force-stop "$bundle" >/dev/null 2>&1 || true
"${hdc[@]}" install -r "$hap" | tail -1
"${hdc[@]}" shell aa start -b "$bundle" -a EntryAbility --ps gallery true
