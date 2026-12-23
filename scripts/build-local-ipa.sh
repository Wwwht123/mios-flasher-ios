#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

SKIP_TESTS=0
OPEN_FINDER=1
for arg in "$@"; do
  case "$arg" in
    --skip-tests) SKIP_TESTS=1 ;;
    --no-open) OPEN_FINDER=0 ;;
    *)
      echo "用法: $0 [--skip-tests] [--no-open]"
      exit 1
      ;;
  esac
done

echo "==> 检查本地构建工具"
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "[ERR] 未找到 xcodebuild，请先安装 Xcode 并执行："
  echo "      sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  exit 1
fi
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "[ERR] 未找到 xcodegen，请先执行：brew install xcodegen"
  exit 1
fi
xcodebuild -version

APK_URL="https://github.com/ampm801031-ux/ninebot-tft-miui-firmware/releases/download/v1.6.5/miosflasher_v1.6.5.apk"
APK_SHA256="10e08fc8f4f8fbbc03d38a00b12a06fab513d309c761308e2a23b044a8d14b6a"
ASSET_SUMS="$(cat <<'SUMS'
7a0cba320f928dc5d0cdc5b36ca7c8ef03cbc5890dc847d625c4c6dfd9bfa3ed  App/Resources/mios-tft.bin
5e1ad2ce64c94f03183f2679c8ab5abc6c83dca2040d34332291b1be55db0a6a  App/Resources/Stock_TFT_2.5.15_FullAB_Rollback.bin
e80ea5e6d96458d6ef809e499b2cd52168902905ed93574c370896fc480f5860  App/Resources/eva_system01.ntm
ba476951b4cdb0fc5dbadf4d528b89354e91f66129dd672a3a47207de6c5fc71  App/Resources/bmw_id8.ntm
422d723a6f079c358e5a325cbe1919559d1780c13b4090e8a6d898f03e87c565  App/Resources/ktm_track_big.ntm
73e8eac8f5a917b805d7e597a60b93c493f5386ce80bf4c7a3b2daa2106a2111  App/Resources/xiaomi_os.ntm
SUMS
)"

mkdir -p App/Resources
if printf '%s\n' "$ASSET_SUMS" | shasum -a 256 -c - >/dev/null 2>&1; then
  echo "==> 本地 v1.6.5 固件与主题资源校验通过，跳过下载"
else
  echo "==> 下载上游 v1.6.5 APK 并提取内置资源..."
  TMP_APK="/tmp/miosflasher_v1.6.5.apk"
  curl -fL --retry 3 -o "$TMP_APK" "$APK_URL"
  echo "${APK_SHA256}  ${TMP_APK}" | shasum -a 256 -c -
  unzip -j -o "$TMP_APK" 'assets/*' -d App/Resources >/dev/null
  printf '%s\n' "$ASSET_SUMS" | shasum -a 256 -c -
fi

cp -f App/Resources/mios-tft.bin App/Resources/*.ntm Packages/MiOSFlasherCore/Tests/MiOSFlasherCoreTests/Fixtures/

if [ "$SKIP_TESTS" -eq 0 ]; then
  echo "==> 运行 MiOSFlasherCore 单元测试"
  (cd Packages/MiOSFlasherCore && swift test --parallel)
fi

echo "==> 生成 Xcode 工程并编译 Release (arm64)"
xcodegen generate
xcodebuild \
  -project MiOSFlasher.xcodeproj \
  -scheme MiOSFlasher \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  DEVELOPMENT_TEAM="" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  build

APP_PATH="$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name '*.app' -type d | head -n1)"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP_PATH/Info.plist")"
BUILD="$(plutil -extract CFBundleVersion raw "$APP_PATH/Info.plist")"
SHORT_SHA="$(git rev-parse --short=7 HEAD)"
BUILD_DATE="$(TZ=Asia/Shanghai date +%Y%m%d)"
IPA_TAG="${VERSION}-b${BUILD}-${BUILD_DATE}-local-${SHORT_SHA}"

echo "==> 打包 IPA (${IPA_TAG})"
rm -rf out adhoc adhoc-hotspot
mkdir -p out/Payload adhoc/Payload adhoc-hotspot/Payload

cp -R "$APP_PATH" out/Payload/
(cd out && zip -X -qry "MiOSFlasher-${IPA_TAG}-unsigned.ipa" Payload)

cp -R "out/Payload/MiOSFlasher.app" adhoc/Payload/
codesign --force --sign - --deep --timestamp=none "adhoc/Payload/MiOSFlasher.app"
(cd adhoc && zip -X -qry "MiOSFlasher-${IPA_TAG}-adhoc.ipa" Payload)

cp -R "out/Payload/MiOSFlasher.app" adhoc-hotspot/Payload/
codesign --force --sign - --deep --timestamp=none \
  --entitlements Support/MiOSFlasher.entitlements "adhoc-hotspot/Payload/MiOSFlasher.app"
(cd adhoc-hotspot && zip -X -qry "MiOSFlasher-${IPA_TAG}-adhoc-hotspot.ipa" Payload)

for IPA in \
  "out/MiOSFlasher-${IPA_TAG}-unsigned.ipa" \
  "adhoc/MiOSFlasher-${IPA_TAG}-adhoc.ipa" \
  "adhoc-hotspot/MiOSFlasher-${IPA_TAG}-adhoc-hotspot.ipa"; do
  if unzip -l "$IPA" | grep -q '__MACOSX'; then
    echo "[ERR] $IPA 包含 __MACOSX"; exit 1
  fi
done

echo ""
echo "==> 打包完成！"
ls -lh out/*.ipa adhoc/*.ipa adhoc-hotspot/*.ipa

if [ "$OPEN_FINDER" -eq 1 ] && command -v open >/dev/null 2>&1; then
  open adhoc
fi
