#!/usr/bin/env bash
# Compare real Swift Foundation and the isolated desktop facade without loading
# Foundation into the lightweight process through XCTest.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
export LANGUAGE=fr_FR:es
export XDG_CONFIG_HOME="$work/config"
mkdir -p Resources "$XDG_CONFIG_HOME"
cat >Resources/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>dev.crossswift.tests.essentialsprobe</string></dict></plist>
PLIST
source_file="$root/Tests/DesktopEssentials/main.swift"
swiftc "$source_file" -o full
swiftc -D CROSS_SWIFTUI_ESSENTIALS -emit-library -emit-module -module-name CrossSwiftUIRuntime \
  "$root"/Sources/CrossSwiftUIRuntime/{FoundationCompat,DesktopPreferences,PortableLocale,StringsFileParser}.swift
swiftc -D CROSS_SWIFTUI_ESSENTIALS -I . -L . -lCrossSwiftUIRuntime -emit-library -emit-module -module-name CrossFoundation \
  "$root"/Sources/CrossFoundationEssentials/*.swift
swiftc -D CROSS_SWIFTUI_ESSENTIALS -I . -L . -lCrossSwiftUIRuntime -lCrossFoundation \
  "$source_file" -o slim
export LD_LIBRARY_PATH="$work${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
if ldd ./slim | grep -E 'lib(Foundation|FoundationInternationalization|_FoundationICU)\.so'; then
  exit 1
fi
for zone in UTC Asia/Shanghai America/Los_Angeles; do
  export TZ="$zone"
  ./full write >reference
  ./slim update >actual
  diff -u reference actual
  ./full verify >/dev/null
  ./slim write >/dev/null
  ./full update >/dev/null
  (cd "$XDG_CONFIG_HOME" && PATH="$work:$PATH" slim verify >/dev/null)
  echo "Dates and preferences match in $zone"
done

for file in "$XDG_CONFIG_HOME"/dev.crossswift.tests.{essentials,defaults}probe.plist; do
  test "$(stat -c '%a' "$file")" = 600
  printf '%s' 'unreadable' >"$file"
done
./slim corrupt >/dev/null
for file in "$XDG_CONFIG_HOME"/dev.crossswift.tests.{essentials,defaults}probe.plist; do
  test "$(cat "$file")" = unreadable
done
echo "Private domains and corrupt file preservation verified"
