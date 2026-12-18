#!/bin/bash
# Build Buffer.app.  Usage: ./build.sh [install]
#   install -> also copy to /Applications and (re)launch
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Buffer.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos14" \
  Sources/*.swift -o "$APP/Contents/MacOS/Buffer"

cp Info.plist "$APP/Contents/"
codesign --force -s - --identifier com.local.buffer "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x Buffer 2>/dev/null || true
  rm -rf /Applications/Buffer.app
  cp -R "$APP" /Applications/
  open /Applications/Buffer.app
  echo "Installed to /Applications and launched"
fi
