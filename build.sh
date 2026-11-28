#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

./scripts/fetch-sparkle.sh
SPARKLE_DIR=".dependencies/Sparkle"

APP_NAME="WeReadDrawer"
OUTPUT_DIR="build/${APP_NAME}.app"

echo "==> Building ${APP_NAME}..."
rm -rf "${OUTPUT_DIR}"
mkdir -p "${OUTPUT_DIR}/Contents/MacOS"
mkdir -p "${OUTPUT_DIR}/Contents/Resources"
mkdir -p "${OUTPUT_DIR}/Contents/Frameworks"

# 编译 Sources/ 下全部 Swift 文件（排序保证可重复构建）。
SOURCES=()
while IFS= read -r file; do
    SOURCES+=("$file")
done < <(find Sources -name '*.swift' | sort)

for ARCH in arm64 x86_64; do
    swiftc -O "${SOURCES[@]}" \
        -target "${ARCH}-apple-macos14.0" \
        -o "build/${APP_NAME}-${ARCH}" \
        -framework Cocoa -framework WebKit -framework Carbon -framework SwiftUI -framework Charts \
        -F "${SPARKLE_DIR}" -framework Sparkle \
        -Xlinker -rpath -Xlinker @executable_path/../Frameworks
done
lipo -create "build/${APP_NAME}-arm64" "build/${APP_NAME}-x86_64" \
    -output "${OUTPUT_DIR}/Contents/MacOS/${APP_NAME}"
ditto "${SPARKLE_DIR}/Sparkle.framework" "${OUTPUT_DIR}/Contents/Frameworks/Sparkle.framework"
FRAMEWORK="${OUTPUT_DIR}/Contents/Frameworks/Sparkle.framework"
UPDATER="${FRAMEWORK}/Versions/B/Updater.app"
# 安装进度由独立进程显示，需要与主应用使用相同的语言。
plutil -replace CFBundleDevelopmentRegion -string zh_CN "${UPDATER}/Contents/Info.plist"
plutil -replace CFBundleLocalizations -json '["zh_CN"]' "${UPDATER}/Contents/Info.plist"
codesign --force --sign - --preserve-metadata=entitlements "${UPDATER}"
codesign --force --sign - "${FRAMEWORK}"
cp "${SPARKLE_DIR}/LICENSE" "${OUTPUT_DIR}/Contents/Resources/Sparkle-LICENSE.txt"

cp Resources/Info.plist "${OUTPUT_DIR}/Contents/Info.plist"
cp Resources/AppIcon.icns "${OUTPUT_DIR}/Contents/Resources/AppIcon.icns"
cp Resources/MenuBar-template.pdf "${OUTPUT_DIR}/Contents/Resources/MenuBar-template.pdf"
ditto Resources/WebScripts "${OUTPUT_DIR}/Contents/Resources/WebScripts"
codesign --force --sign - "${OUTPUT_DIR}"
codesign --verify --deep --strict "${OUTPUT_DIR}"

echo "==> Build complete: ${OUTPUT_DIR}"
