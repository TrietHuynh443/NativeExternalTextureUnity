#!/bin/sh
# Builds and runs the Capture() test.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

clang++ -std=c++17 -fobjc-arc -Wall -I "$root/src" \
    "$root/test/capture_test.mm" "$root/src/capture.mm" \
    -framework AppKit -framework QuartzCore -framework CoreVideo \
    -framework CoreMedia -framework ScreenCaptureKit \
    -o "$out/capture_test"

"$out/capture_test"
