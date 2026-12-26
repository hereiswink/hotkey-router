#!/bin/sh
# Local development only. Keep the distribution feed out of this bundle.
set -eu
cd "$(dirname "$0")/.."
ROUTER_SIGN_ID=${ROUTER_SIGN_ID:--}
product=HotkeyRouterMonitor
swift build -c release --product "$product"
bin=$(swift build -c release --show-bin-path)
stage=$(mktemp -d "$PWD/.build/dev.XXXXXXXX")
app="$stage/热键路由.app"
mkdir -p "$app/Contents/MacOS"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
plist="$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string "$product" "$plist"
plutil -replace CFBundleIdentifier -string local.hotkeyrouter.development "$plist"
plutil -insert LSUIElement -bool true "$plist"
plutil -insert NSInputMonitoringUsageDescription -string "核对前台快捷键冲突，启用路由后按你的选择执行，不保存输入正文。" "$plist"
install -m 755 "$bin/$product" "$app/Contents/MacOS/$product"
mkdir -p "$app/Contents/Resources"
install -m 644 Resources/Checkup.svg "$app/Contents/Resources/Checkup.svg"
install -m 644 Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
install -m 644 ThirdParty/Sparkle-LICENSE.txt "$app/Contents/Resources/Sparkle-LICENSE.txt"
executable="$app/Contents/MacOS/$product"
strip -S "$executable"
install_name_tool -rpath @loader_path @loader_path/../Frameworks "$executable"

framework="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$framework"
rsync -a --delete --exclude Headers --exclude PrivateHeaders --exclude Modules \
    "$bin/Sparkle.framework/" "$framework/"
sign_component() {
    codesign --force --timestamp=none --sign "$ROUTER_SIGN_ID" "$@"
}
nested="$framework/Versions/Current"
sign_component --preserve-metadata=entitlements "$nested/XPCServices/Downloader.xpc"
sign_component "$nested/XPCServices/Installer.xpc"
sign_component "$nested/Autoupdate"
sign_component "$nested/Updater.app"
sign_component "$framework"
sign_component "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$app"
