#!/bin/sh
# Builds the macOS shell on the core `zig build` wrote, and wraps it as .build/GitDesk.app with
# its icon and THIRD_PARTY_NOTICES.md of the repository among its resources, and the askpass
# helper and the command line tool `zig build` built as Contents/Helpers/gitdesk-askpass and
# Contents/Helpers/gitdesk, where a bundle keeps a helper tool, signed as the linker signed them,
# as the app's executable is; and Git LFS, as Contents/Helpers/lfs/git-lfs, signed by GitHub.
# `zig build shell` and `zig build run` call it once the core is built, with the version
# build.zig.zon states, which Info.plist takes. The app needs macOS 26, as the
# package's deployment target and the core's target say (ADR 0087). The second argument is how
# Swift builds it, `debug` or `release`, as the core was built: the app that ships is a `release`
# on a core built `ReleaseSafe` (`zig build shell -Doptimize=ReleaseSafe`). The other five are
# absolute paths: where `zig build` installed the core, the static library, the folder of the
# header, the askpass helper and the command line tool; and the program of Git LFS `zig build` made
# (docs/adr/0301-git-lfs-is-shipped-with-the-app.md).
set -e
usage="usage: build.sh <version> <debug|release> <libgitdesk.a> <include folder> <gitdesk-askpass> <gitdesk> <git-lfs>"
version="${1:?$usage}"
configuration="${2:?$usage}"
GITDESK_CORE_LIBRARY="${3:?$usage}"
GITDESK_CORE_INCLUDE="${4:?$usage}"
askpass="${5:?$usage}"
tool="${6:?$usage}"
lfs="${7:?$usage}"
# What Package.swift reads.
export GITDESK_CORE_LIBRARY GITDESK_CORE_INCLUDE
cd "$(dirname "$0")"
swift build -c "$configuration"
app=.build/GitDesk.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers/lfs" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
# The icon icon.sh compiled: its layers, and flat images of them.
cp Assets.car "$app/Contents/Resources/Assets.car"
cp GitDesk.icns "$app/Contents/Resources/GitDesk.icns"
# The icons of the sidebar's rows, which the shell draws as template images.
cp Icons/sidebar-*.svg "$app/Contents/Resources/"
# The notices that the licenses of the software the core links ask for.
cp ../../THIRD_PARTY_NOTICES.md "$app/Contents/Resources/THIRD_PARTY_NOTICES.md"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace LSMinimumSystemVersion -string 26.0 "$app/Contents/Info.plist"
# The binary goes in as a new file, never written over the one there: the system keeps the
# signature of a file it ran, and kills at once a process of that file whose code differs from it.
rm -f "$app/Contents/MacOS/GitDesk" "$app/Contents/Helpers/gitdesk-askpass" "$app/Contents/Helpers/gitdesk" \
    "$app/Contents/Helpers/lfs/git-lfs"
cp "$(swift build -c "$configuration" --show-bin-path)/GitDesk" "$app/Contents/MacOS/GitDesk"
# The program git asks the person through (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
cp "$askpass" "$app/Contents/Helpers/gitdesk-askpass"
# The command line tool (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
cp "$tool" "$app/Contents/Helpers/gitdesk"
# Git LFS, in a folder of its own, which the shell puts at the end of git's search path: git finds
# it by its name, `git-lfs`, and no other program of the app's helpers.
cp "$lfs" "$app/Contents/Helpers/lfs/git-lfs"
