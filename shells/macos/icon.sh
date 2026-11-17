#!/bin/sh
# Draws GitDesk.icns from Icon.svg. Needs rsvg-convert (librsvg); run it after changing the SVG.
set -eu
cd "$(dirname "$0")"

set=.build/GitDesk.iconset
rm -rf "$set"
mkdir -p "$set"
for size in 16 32 128 256 512; do
    rsvg-convert -w "$size" -h "$size" Icon.svg -o "$set/icon_${size}x${size}.png"
    rsvg-convert -w "$((size * 2))" -h "$((size * 2))" Icon.svg -o "$set/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$set" -o GitDesk.icns
