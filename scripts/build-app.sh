#!/usr/bin/env bash
# Builds "Claude Usage.app" into ./build. Pass --install to copy it to /Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Claude Usage"
PRODUCT="ClaudeUsageWidget"   # SwiftPM product
EXECUTABLE="$APP_NAME"        # name inside the bundle, shown in Activity Monitor and prompts
VERSION="${VERSION:-1.0.0}"
APP="build/$APP_NAME.app"

echo "→ Compiling (release)…"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

[[ -f Resources/AppIcon.icns ]] || swift scripts/make-icon.swift Resources/AppIcon.icns

echo "→ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$PRODUCT" "$APP/Contents/MacOS/$EXECUTABLE"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"

echo "→ Signing (ad-hoc)"
codesign --force --sign - --timestamp=none "$APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "→ Installing to /Applications"
  pkill -x "$EXECUTABLE" 2>/dev/null || true
  pkill -x "$PRODUCT" 2>/dev/null || true   # builds from before the rename
  sleep 1
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" /Applications/
  open "/Applications/$APP_NAME.app"
fi

echo "✓ Done: $APP"
