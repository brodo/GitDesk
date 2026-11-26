#!/bin/sh
# Compiles the app's icon from GitDesk.icon, the layers Icon Composer reads: Assets.car, the layers
# themselves, which macOS draws as glass and tints, and GitDesk.icns, flat images of them for what
# reads no layers. Needs Xcode, for actool; run it after changing the layers.
set -eu
cd "$(dirname "$0")"

compiled=.build/icon
rm -rf "$compiled"
mkdir -p "$compiled"
xcrun actool GitDesk.icon --compile "$compiled" --app-icon GitDesk --platform macosx \
    --minimum-deployment-target 26.0 --output-partial-info-plist "$compiled/partial.plist" >/dev/null
cp "$compiled/Assets.car" Assets.car
cp "$compiled/GitDesk.icns" GitDesk.icns
