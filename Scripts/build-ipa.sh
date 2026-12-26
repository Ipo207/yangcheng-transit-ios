#!/usr/bin/env bash
# 构建未签名 iOS IPA（需在 macOS + Xcode 环境运行；GitHub Actions 的 macos runner 自带）
set -euo pipefail
cd "$(dirname "$0")/.."

# 优先使用带 iOS 26 SDK 的最新 Xcode，以便启用原生 Liquid Glass（glassEffect）API 与 iOS 26 模拟器
if ls -d /Applications/Xcode*.app >/dev/null 2>&1; then
  XC=$(ls -d /Applications/Xcode*.app | sort -V | tail -n 1)
  echo "==> select Xcode: $XC"
  sudo xcode-select -s "$XC/Contents/Developer" || true
fi

APP_NAME="YangchengTransit"
VERSION="1.11.1"
OUT_DIR="dist"
IPA_PATH="${OUT_DIR}/${APP_NAME}-${VERSION}-unsigned.ipa"

mkdir -p Support

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "==> installing xcodegen"
  brew install xcodegen
fi

echo "==> xcode version"
xcodebuild -version

echo "==> generate xcodeproj"
xcodegen generate

echo "==> build (unsigned, Release, iphoneos)"
rm -rf build Payload "$OUT_DIR"
set +e
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -jobs 1 \
  -scheme "${APP_NAME}" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build > build.log 2>&1
STATUS=$?
set -e
if [ "$STATUS" -ne 0 ]; then
  echo "===== xcodebuild failed, last 160 lines ====="
  tail -n 160 build.log
  echo "===== errors ====="
  grep -n "error:" build.log | head -n 80 || true
  exit "$STATUS"
fi
tail -n 12 build.log

APP_PATH="build/Build/Products/Release-iphoneos/${APP_NAME}.app"
if [ ! -d "$APP_PATH" ]; then
  echo "app not found at ${APP_PATH}"
  find build/Build/Products -maxdepth 3 2>/dev/null | head -n 60 || true
  exit 1
fi

mkdir -p "$OUT_DIR" Payload
cp -R "$APP_PATH" Payload/
zip -qr -y "$IPA_PATH" Payload
rm -rf Payload
ls -lh "$IPA_PATH"
unzip -l "$IPA_PATH" | head -n 28