#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

CONFIG="${NOTEFLOW_CONFIGURATION:-release}"
export CLANG_MODULE_CACHE_PATH="$REPO_ROOT/.build/clang-cache"

echo "==> Building ZiNote ($CONFIG)..."
swift build \
  --configuration "$CONFIG" \
  --disable-sandbox \
  --cache-path "$REPO_ROOT/.build/package-cache"

APP="$REPO_ROOT/dist/ZiNote.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp Resources/NoteFlow.icns \
   Resources/NoteFlow-cobalt.png \
   Resources/NoteFlow-original.png \
   Resources/NoteFlow-coral.png \
   "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp ".build/$CONFIG/NoteFlow" "$APP/Contents/MacOS/ZiNote"
strip -S "$APP/Contents/MacOS/ZiNote"
chmod +x "$APP/Contents/MacOS/ZiNote"

codesign --force --sign - --entitlements Resources/NoteFlow.entitlements "$APP"
codesign --verify --strict "$APP"

echo "==> Built successfully: $APP"
