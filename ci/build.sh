#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=en_US.UTF-8
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
tmp="$(mktemp -d "${RUNNER_TEMP:-/tmp}/godot.XXXXXX")"
mkdir -p export out
# The prebuilt Metal renderer references symbols introduced in the iOS 26 SDK.
if [[ -d /Applications/Xcode_26.3.app ]]; then export DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer; fi
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
base=https://github.com/godotengine/godot-builds/releases/download/4.7.1-stable
fetch() {
    curl --fail --location --retry 4 --retry-delay 5 --output "$tmp/$1" "$base/$1"
    printf '%s  %s\n' "$2" "$tmp/$1" | shasum -a 256 -c -
}
fetch Godot_v4.7.1-stable_macos.universal.zip 897cb7f9799796c717ae75f31446aed883dc92b1d6c3b33d893cc7843fff2fa9
fetch Godot_v4.7.1-stable_export_templates.tpz 86409db6200b6f8fd3230989c2d2002851f3dd18acf11d7bdbafddf5a0dd0f72
ditto -x -k "$tmp/Godot_v4.7.1-stable_macos.universal.zip" "$tmp/editor"
godot="$tmp/editor/Godot.app/Contents/MacOS/Godot"
test -x "$godot"
"$godot" --headless --version | grep '^4\.7\.1\.stable'
templates="$HOME/Library/Application Support/Godot/export_templates/4.7.1.stable"
mkdir -p "$templates"
unzip -p "$tmp/Godot_v4.7.1-stable_export_templates.tpz" templates/ios.zip > "$templates/ios.zip"
unzip -tq "$templates/ios.zip"
lib=libgodot.ios.release.xcframework/ios-arm64/libgodot.a
mkdir -p "$tmp/replacement/$(dirname "$lib")"
cp "$RUNNER_TEMP/metal-device.a" "$tmp/replacement/$lib"
(cd "$tmp/replacement" && zip -q "$templates/ios.zip" "$lib")
unzip -p "$templates/ios.zip" "$lib" | cmp - "$RUNNER_TEMP/metal-device.a"
"$godot" --headless --path "$root/launcher" --import
"$godot" --headless --path "$root/launcher" --export-release iOS "$root/export/GameShell.ipa"
python3 ci/patch_export.py
plutil -lint export/GameShell/GameShell-Info.plist
xcodebuild build -project export/GameShell.xcodeproj -scheme GameShell -configuration Release \
    -destination 'generic/platform=iOS' -sdk iphoneos -derivedDataPath "$tmp/DerivedData" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
    CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" COMPILER_INDEX_STORE_ENABLE=NO
app="$tmp/DerivedData/Build/Products/Release-iphoneos/GameShell.app"
test -f "$app/GameShell.pck"
test -x "$app/GameShell"
test -z "$(find "$app" -name 'embedded.mobileprovision' -print -quit)"
xcrun lipo "$app/GameShell" -verify_arch arm64
test "$(plutil -extract PackImportVersion raw -o - -- "$app/Info.plist")" = 1
xcrun nm "$app/GameShell" > "$tmp/symbols"
grep shader_rd_ios_pool_start "$tmp/symbols"
grep shader_rd_ios_pool_stop "$tmp/symbols"
mkdir -p "$tmp/package/Payload"
ditto "$app" "$tmp/package/Payload/GameShell.app"
(cd "$tmp/package" && /usr/bin/zip -q -yr "$root/out/GameShell-iOS-shell.ipa" Payload)
(cd out && unzip -tq GameShell-iOS-shell.ipa && shasum -a 256 GameShell-iOS-shell.ipa > GameShell-iOS-shell.ipa.sha256)
