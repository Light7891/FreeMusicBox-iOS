#!/bin/bash
# macOS 本地一键打包脚本（需已安装 Xcode 15+）
#
# 用法：
#   ./scripts/build_ipa.sh unsigned       # 只出未签名 ipa，不需要 Apple 账号
#   ./scripts/build_ipa.sh development    # 用本机已登录的 Apple ID 开发证书签名（7 天）
#   ./scripts/build_ipa.sh ad-hoc         # 付费账号 + 已注册设备（1 年）
#   ./scripts/build_ipa.sh app-store      # 上架 / TestFlight
#
# 产物：dist/ 目录
set -euo pipefail

MODE="${1:-unsigned}"
PROJECT="FreeMusicBox.xcodeproj"
SCHEME="FreeMusicBox"
BUILD_DIR="build"
DIST="dist"
BUNDLE_ID="${BUNDLE_ID:-com.haoyu.freemusic.ios}"
TEAM_ID="${TEAM_ID:-}"

cd "$(dirname "$0")/.."
mkdir -p "$DIST"

echo "==> xcodebuild 版本"
xcodebuild -version

if [ "$MODE" = "unsigned" ]; then
  echo "==> 未签名构建（不需要 Apple 账号）"
  xcodebuild build \
    -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath "$BUILD_DIR" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""

  APP=$(find "$BUILD_DIR/Build/Products/Release-iphoneos" -maxdepth 1 -name "*.app" | head -1)
  [ -n "$APP" ] || { echo "没找到 .app"; exit 1; }

  rm -rf "$DIST/Payload"
  mkdir -p "$DIST/Payload"
  cp -R "$APP" "$DIST/Payload/"
  (cd "$DIST" && zip -qry "FreeMusicBox-unsigned.ipa" Payload && rm -rf Payload)
  echo "==> 完成：$DIST/FreeMusicBox-unsigned.ipa"
  echo "    这个包未签名，用爱思助手 / Sideloadly / AltStore / SideStore 自签后安装"
  exit 0
fi

# ---------- 签名流程（使用 Xcode 里已登录的账号，自动管理描述文件） ----------
echo "==> 归档（$MODE）"
xcodebuild archive \
  -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$BUILD_DIR/FreeMusicBox.xcarchive" \
  -allowProvisioningUpdates \
  ${TEAM_ID:+DEVELOPMENT_TEAM="$TEAM_ID"} \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID"

EXPORT_PLIST="$BUILD_DIR/ExportOptions.plist"
cat > "$EXPORT_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>${MODE}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>stripSwiftSymbols</key><true/>
  <key>compileBitcode</key><false/>
  <key>destination</key><string>export</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive \
  -archivePath "$BUILD_DIR/FreeMusicBox.xcarchive" \
  -exportPath "$DIST" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  -allowProvisioningUpdates

echo "==> 完成，产物："
ls -lh "$DIST"/*.ipa
