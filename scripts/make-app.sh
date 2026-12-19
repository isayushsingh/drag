#!/bin/bash
# Builds dist/Drag.app. Pass --run to open it afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
# universal: Apple silicon and Intel
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Drag"
APP=dist/Drag.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Drag"
cp -R web "$APP/Contents/Resources/web"
cp scripts/claude-statusline.sh "$APP/Contents/Resources/" # installed by Connect in the setup window
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Drag</string>
  <key>CFBundleExecutable</key><string>Drag</string>
  <key>CFBundleIdentifier</key><string>app.drag.pack</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" # local signature only; a public download needs Developer ID and notarization
rm -f dist/Drag.zip && ditto -c -k --keepParent "$APP" dist/Drag.zip # what the website's download button serves, via GitHub Releases
echo "Built $APP and dist/Drag.zip"
if [ "${1:-}" = "--run" ]; then pkill -x Drag && while pgrep -x Drag >/dev/null; do sleep 0.1; done; sleep 1; open "$APP"; fi
