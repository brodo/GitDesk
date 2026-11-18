#!/bin/sh
# Builds the macOS shell on the core `zig build` wrote, and wraps it as .build/GitDesk.app with
# its icon and THIRD_PARTY_NOTICES.md of the repository among its resources.
# `zig build shell` and `zig build run` call it once the core is built, with the version
# build.zig.zon states, which Info.plist takes. The app needs the system it is built on, as the
# package's deployment target says (ADR 0087).
set -e
version="${1:?usage: build.sh <version>}"
cd "$(dirname "$0")"
swift build
app=.build/GitDesk.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp GitDesk.icns "$app/Contents/Resources/GitDesk.icns"
# The notices that the licenses of the software the core links ask for.
cp ../../THIRD_PARTY_NOTICES.md "$app/Contents/Resources/THIRD_PARTY_NOTICES.md"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace LSMinimumSystemVersion -string "$(sw_vers -productVersion | cut -d. -f1).0" "$app/Contents/Info.plist"
# The binary goes in as a new file, never written over the one there: the system keeps the
# signature of a file it ran, and kills at once a process of that file whose code differs from it.
rm -f "$app/Contents/MacOS/GitDesk"
cp "$(swift build --show-bin-path)/GitDesk" "$app/Contents/MacOS/GitDesk"
