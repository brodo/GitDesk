#!/bin/sh
# Builds the macOS shell on the core `zig build` wrote, and wraps it as .build/GitDesk.app.
# `zig build shell` and `zig build run` call it once the core is built.
set -e
cd "$(dirname "$0")"
swift build
app=.build/GitDesk.app
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
cp "$(swift build --show-bin-path)/GitDesk" "$app/Contents/MacOS/GitDesk"
