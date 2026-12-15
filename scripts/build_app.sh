#!/bin/zsh
set -euo pipefail

APP_NAME="MacDiskGuard"
APP_VERSION="${APP_VERSION:-1.2.0}"
BUILD_NUMBER="${BUILD_NUMBER:-2}"
BUNDLE_ID="${BUNDLE_ID:-com.tianguo.MacDiskGuard}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"

# 默认编译 Universal Binary（arm64 + x86_64），同时兼容 Apple Silicon 与 Intel Mac
# 如需本地快速单架构编译，可传 BUILD_UNIVERSAL=0
BUILD_UNIVERSAL="${BUILD_UNIVERSAL:-1}"

cd "$ROOT_DIR"

if [[ "$BUILD_UNIVERSAL" == "1" ]]; then
  echo "==> 1. 编译通用架构 Release 版本（Apple Silicon arm64 + Intel x86_64）..."
  echo "    [1/2] 编译 arm64-apple-macosx14.0 ..."
  swift build -c release --triple arm64-apple-macosx14.0
  echo "    [2/2] 编译 x86_64-apple-macosx14.0 ..."
  swift build -c release --triple x86_64-apple-macosx14.0

  ARM64_BIN="$ROOT_DIR/.build/arm64-apple-macosx/release/$APP_NAME"
  X86_64_BIN="$ROOT_DIR/.build/x86_64-apple-macosx/release/$APP_NAME"
  BINARY_PATH="$ROOT_DIR/.build/${APP_NAME}-universal"
  lipo -create "$ARM64_BIN" "$X86_64_BIN" -output "$BINARY_PATH"
else
  echo "==> 1. 编译当前架构 Release 版本..."
  swift build -c release
  BINARY_PATH="$ROOT_DIR/.build/release/$APP_NAME"
fi

if [[ ! -f "$BINARY_PATH" ]]; then
  echo "❌ 未找到编译产物：$BINARY_PATH"
  exit 1
fi

echo "    架构信息：$(lipo -info "$BINARY_PATH")"

echo "==> 2. 组装 ${APP_NAME}.app (v${APP_VERSION})..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BINARY_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
else
  echo "⚠️  未找到 Resources/AppIcon.icns，将使用无图标打包"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>MacDiskGuard</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "==> 3. 代码签名（优先使用本机 Developer ID 证书，启用 Hardened Runtime 与时间戳以支持苹果公证）..."
SIGN_HASH="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Developer ID Application/ {print $2; exit}')}"
if [[ -z "$SIGN_HASH" ]]; then
  SIGN_HASH="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2; exit}')"
fi
SIGN_NAME="$(security find-identity -v -p codesigning 2>/dev/null | awk -v h="$SIGN_HASH" '$2 == h { sub(/^[^"]*"/, ""); sub(/".*$/, ""); print; exit }')"
ENTITLEMENTS="$ROOT_DIR/Resources/MacDiskGuard.entitlements"

if [[ -n "$SIGN_HASH" ]]; then
  echo "    使用证书：${SIGN_NAME:-$SIGN_HASH}"
  if [[ -f "$ENTITLEMENTS" ]]; then
    codesign --force --deep --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_HASH" "$APP_BUNDLE"
  else
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_HASH" "$APP_BUNDLE"
  fi
  codesign --verify --deep --strict "$APP_BUNDLE"
else
  echo "    未检测到开发者证书，降级为本地 Ad-Hoc 签名"
  codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true
fi

echo ""
echo "✅ App 打包完成：$APP_BUNDLE"
echo "   架构：$(lipo -archs "$APP_BUNDLE/Contents/MacOS/$APP_NAME")"
echo "   启动：open \"$APP_BUNDLE\""
