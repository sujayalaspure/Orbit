#!/usr/bin/env bash
# Builds Orbit in release mode and wraps it in a minimal .app bundle.
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
APP="build/Orbit.app"

swift build -c "$CONFIG" --arch arm64
BIN="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)/Orbit"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Orbit"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [[ "$CONFIG" == "release" ]]; then
  strip -x "$APP/Contents/MacOS/Orbit"
fi

# Ad-hoc signature so macOS will launch it locally. Release builds get a Developer ID later.
# The designated requirement is pinned to the bundle ID so the Input Monitoring
# permission survives rebuilds (by default an ad-hoc signature changes every build).
codesign --force --sign - -r='designated => identifier "app.orbit.Orbit"' "$APP" >/dev/null
echo "Built $APP"
