#!/usr/bin/env bash
set -euo pipefail
if [[ -d /Applications/Xcode_26.3.app ]]; then export DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer; fi
xcodebuild -version
root=$PWD
cd "$RUNNER_TEMP"
python3 -m venv tools
tools/bin/python -m pip install 'scons>=4.8,<5'
curl -fLsS --retry 4 https://codeload.github.com/godotengine/godot/tar.gz/refs/tags/4.7.1-stable -o engine.tar.gz
tar xzf engine.tar.gz
cd godot-4.7.1-stable
git apply --check "$root/ci/ios-shader-pool.patch"
git apply "$root/ci/ios-shader-pool.patch"
git apply "$root/ci/metal-diagnostics.patch"
git apply "$root/ci/parser-memory.patch"
../tools/bin/scons platform=ios arch=arm64 target=template_release vulkan=no metal=yes lto=none optimize=speed production=no -j4
ls -lh bin/
cp bin/libgodot.ios.template_release.arm64.a "$RUNNER_TEMP/metal-device.a"
xcrun lipo "$RUNNER_TEMP/metal-device.a" -verify_arch arm64
