#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=2.10.0
SHA256=c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c
SOURCE_REV=eef1a539a373c1f1a320624b1130fc5de7b2e100
SOURCE_SHA256=fd2a5de329be3619111f9a73a1adeac9725a92292f0431c93679e5e2b0d48a04
PATCH_FILE="$PWD/scripts/sparkle-installer-launcher.patch"
CACHE_VERSION="$VERSION-$(shasum -a 256 "$PATCH_FILE" | cut -d ' ' -f 1)"
DEST=".dependencies/Sparkle"
if [[ -f "$DEST/.version" && "$(cat "$DEST/.version")" == "$CACHE_VERSION" ]]; then
    exit 0
fi

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT
curl --fail --location --retry 3 \
    "https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz" \
    -o "$TEMP_DIR/Sparkle.tar.xz"
printf '%s  %s\n' "$SHA256" "$TEMP_DIR/Sparkle.tar.xz" | shasum -a 256 -c -
tar -xf "$TEMP_DIR/Sparkle.tar.xz" -C "$TEMP_DIR"

curl --fail --location --retry 3 \
    "https://codeload.github.com/sparkle-project/Sparkle/tar.gz/$SOURCE_REV" \
    -o "$TEMP_DIR/Sparkle-source.tar.gz"
printf '%s  %s\n' "$SOURCE_SHA256" "$TEMP_DIR/Sparkle-source.tar.gz" | shasum -a 256 -c -
mkdir "$TEMP_DIR/source"
tar -xzf "$TEMP_DIR/Sparkle-source.tar.gz" --strip-components=1 -C "$TEMP_DIR/source"
patch -d "$TEMP_DIR/source" -p1 < "$PATCH_FILE"
xcodebuild -quiet -project "$TEMP_DIR/source/Sparkle.xcodeproj" -scheme Sparkle \
    -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$TEMP_DIR/build" \
    CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build

# 只替换应用加载的框架可执行文件，继续使用官方分发包的更新助手和签名工具。
FRAMEWORK="$TEMP_DIR/Sparkle.framework"
cp "$TEMP_DIR/build/Build/Products/Release/Sparkle.framework/Versions/B/Sparkle" "$FRAMEWORK/Versions/B/Sparkle"
codesign --force --sign - "$FRAMEWORK"
codesign --verify --deep --strict "$FRAMEWORK"
mkdir -p .dependencies
rm -rf "$DEST"
mkdir -p "$DEST"
ditto "$TEMP_DIR/Sparkle.framework" "$DEST/Sparkle.framework"
ditto "$TEMP_DIR/bin" "$DEST/bin"
cp "$TEMP_DIR/LICENSE" "$DEST/LICENSE"
printf '%s\n' "$CACHE_VERSION" > "$DEST/.version"
