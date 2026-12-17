#!/bin/zsh
# Builds GlassLab.app next to this script. Standalone: nothing from Wicher.
set -euo pipefail
cd "$(dirname "$0")"
APP=GlassLab.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -parse-as-library -target arm64-apple-macos26 GlassLab.swift -o "$APP/Contents/MacOS/GlassLab"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.wicher.glasslab</string>
  <key>CFBundleName</key><string>GlassLab</string>
  <key>CFBundleExecutable</key><string>GlassLab</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "✓ Built $(pwd)/$APP"
