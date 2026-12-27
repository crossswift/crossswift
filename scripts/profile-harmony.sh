#!/bin/sh
# Run after swift test -c release with the macOS Swift Build layout.
set -eu
cd "$(dirname "$0")/.."
out=.build/perf/harmony
mkdir -p "$out"
swiftc -O -package-name crossswift -I .build/release .build/release/CrossUICore.o .build/release/CrossSwiftUIRuntime.o \
  Sources/CrossSwiftUI/Harmony/*.swift Tests/HarmonyBridge/main.swift -o "$out/bench"
"$out/bench"
