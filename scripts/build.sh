#!/bin/bash
# Builds TapDeck.app into ./build. Usage: ./scripts/build.sh [--run]
#   TAPDECK_VERSION=1.2.3  version written into the app (default: the one in Resources/Info.plist)
#   TAPDECK_UNIVERSAL=1    build for Apple Silicon and Intel (needs full Xcode)
set -euo pipefail
cd "$(dirname "$0")/.."

FLAGS=(-c release)
if [[ "${TAPDECK_UNIVERSAL:-}" == "1" ]]; then
    FLAGS+=(--arch arm64 --arch x86_64)
fi

swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/TapDeck"

APP="build/TapDeck.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TapDeck"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -n "${TAPDECK_VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $TAPDECK_VERSION" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${TAPDECK_BUILD:-$TAPDECK_VERSION}" "$APP/Contents/Info.plist"
fi
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Fertig: $APP"
if [[ "${1:-}" == "--run" ]]; then
    open "$APP"
fi
