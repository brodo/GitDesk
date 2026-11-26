#!/bin/sh
# Draws GitDesk.icns from GitDesk.icon, the layers Icon Composer reads: each size as the system
# draws the layers. Needs Xcode, for Icon Composer's ictool; run it after changing the layers.
set -eu
cd "$(dirname "$0")"

ictool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
set=.build/GitDesk.iconset
rm -rf "$set"
mkdir -p "$set"
for size in 16 32 128 256 512; do
    "$ictool" GitDesk.icon --export-image --output-file "$set/icon_${size}x${size}.png" \
        --platform macOS --rendition Default --width "$size" --height "$size" --scale 1 >/dev/null
    "$ictool" GitDesk.icon --export-image --output-file "$set/icon_${size}x${size}@2x.png" \
        --platform macOS --rendition Default --width "$size" --height "$size" --scale 2 >/dev/null
done
iconutil -c icns "$set" -o GitDesk.icns
