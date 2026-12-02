#!/bin/sh
# Build CarryMEok.app into ./build. Usage: scripts/build-app.sh [debug|release]
set -eu
CONFIG="${1:-release}"
cd "$(dirname "$0")/.."
swift build -c "$CONFIG" --product CarryMEok
BIN="$(swift build -c "$CONFIG" --show-bin-path)/CarryMEok"
APP="build/CarryMEok.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# -X skips extended attributes; dot_clean removes AppleDouble "._" files that non-Mac
# formatted drives create, which would otherwise break code signing.
cp -X "$BIN" "$APP/Contents/MacOS/CarryMEok"
cp -X Resources/Info.plist "$APP/Contents/Info.plist"
cp -X docs/logo-text.png "$APP/Contents/Resources/logo-text.png"
dot_clean -m "$APP" 2>/dev/null || true
find "$APP" -name '._*' -delete
# Ad-hoc sign so macOS will run it locally.
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
