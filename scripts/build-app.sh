#!/bin/sh
# Build carryMEok.app into ./build. Usage: scripts/build-app.sh [debug|release]
set -eu
CONFIG="${1:-release}"
cd "$(dirname "$0")/.."
swift build -c "$CONFIG" --product CarryMEok
BIN="$(swift build -c "$CONFIG" --show-bin-path)/CarryMEok"
APP="build/carryMEok.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# -X skips extended attributes; dot_clean removes AppleDouble "._" files that non-Mac
# formatted drives create, which would otherwise break code signing.
cp -X "$BIN" "$APP/Contents/MacOS/CarryMEok"
cp -X Resources/Info.plist "$APP/Contents/Info.plist"
cp -X docs/logo-text.png "$APP/Contents/Resources/logo-text.png"
# The tutorials, shown offline in the Help window.
mkdir -p "$APP/Contents/Resources/Help/img"
cp -X docs/tutorials/*.md "$APP/Contents/Resources/Help/"
cp -X docs/tutorials/img/*.png "$APP/Contents/Resources/Help/img/"
# The songbook example the SUNO essay links to; HelpPage looks for it here inside the app.
mkdir -p "$APP/Contents/Resources/Help/examples"
cp -X "examples/playing with problems.md" "$APP/Contents/Resources/Help/examples/"
# The brand accent color (the logo's "ok" purple), compiled from the asset catalog when Xcode's
# actool is available. Without it the app falls back to the system accent.
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool Resources/Assets.xcassets --compile "$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target 26.0 --output-partial-info-plist "$(mktemp -t carrymeok)" >/dev/null
fi
dot_clean -m "$APP" 2>/dev/null || true
find "$APP" -name '._*' -delete
# Ad-hoc sign so macOS will run it locally.
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
