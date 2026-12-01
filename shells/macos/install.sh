#!/bin/sh
# Puts the app build.sh wrapped, .build/GitDesk.app, in the user's ~/Applications, which it
# makes where it is missing. `zig build install-app` calls it once the app is built as it ships.
# A GitDesk.app there is removed whole first, so that no file of an older bundle stays, and the
# executables go in as new files, which the system has kept no signature of, each signed as the
# linker signed it: the bundle is not signed as a whole. The bundle holds
# all it loads: the core is linked into the app's executable, and the askpass helper and the
# resources are inside it.
set -eu
cd "$(dirname "$0")"
applications="$HOME/Applications"
app="$applications/GitDesk.app"
mkdir -p "$applications"
rm -rf "$app"
ditto .build/GitDesk.app "$app"
echo "installed $app"
