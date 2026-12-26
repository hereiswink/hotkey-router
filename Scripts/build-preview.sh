#!/bin/sh
# Local preview only. No installation, launch, login item or privacy permission changes.
set -eu
cd "$(dirname "$0")/.."
product="HotkeyRouterPreview"
swift build -c release --product "$product"
bin=$(swift build -c release --show-bin-path)
app="$PWD/.build/preview/热键路由.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
plutil -lint Resources/Info.plist
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
install -m 755 "$bin/$product" "$app/Contents/MacOS/$product"
install -m 644 Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
