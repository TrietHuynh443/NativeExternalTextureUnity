#!/bin/sh
# Builds and runs the live Capture() demo.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

clang++ -std=c++17 -fobjc-arc -Wall -I "$root/src" \
    "$root/test/capture_demo.mm" "$root/src/capture.mm" "$root/src/video_view.mm" \
    -framework AppKit -framework QuartzCore -framework AVFoundation \
    -framework CoreVideo -framework CoreMedia -framework ScreenCaptureKit \
    -o "$out/capture_demo"

# "build" as the argument only checks that it compiles.
[ "$1" = build ] || "$out/capture_demo"
