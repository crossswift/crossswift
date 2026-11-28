#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${1:-$REPO_ROOT/build/gtk4-host}"
OUT_DIR="${2:-}"

echo "Configuring CrossSwiftUIGTK4 in $BUILD_DIR..."
cmake -S "$REPO_ROOT/Sources/GTK4Host" -B "$BUILD_DIR" -DCMAKE_BUILD_TYPE=Release

echo "Building libCrossSwiftUIGTK4.so and CrossSwiftUIGTK4Host..."
cmake --build "$BUILD_DIR" --parallel

if [[ -n "$OUT_DIR" ]]; then
  mkdir -p "$OUT_DIR"
  cp -f "$BUILD_DIR/libCrossSwiftUIGTK4.so" "$OUT_DIR/"
  cp -f "$BUILD_DIR/CrossSwiftUIGTK4Host" "$OUT_DIR/"
  chmod 0755 "$OUT_DIR/CrossSwiftUIGTK4Host"
  echo "Copied GTK 4 host artifacts to $OUT_DIR"
fi

echo "Built:"
echo "  $BUILD_DIR/libCrossSwiftUIGTK4.so"
echo "  $BUILD_DIR/CrossSwiftUIGTK4Host"
