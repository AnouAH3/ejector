#!/usr/bin/env bash
# 打包发布用 DMG。
#
# 默认 ad-hoc 签名（未公证）；如果本机装了 Developer ID Application 证书，
# 可以这样产出可公证的版本：
#
#   EJECTOR_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   EJECTOR_NOTARY_PROFILE="notary-profile" \
#   bash scripts/build-dmg.sh
#
# （EJECTOR_NOTARY_PROFILE 需先用 `xcrun notarytool store-credentials` 建好。）
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.2.0}"
APP_NAME="Ejector"
APP="dist/$APP_NAME.app"
DMG="dist/$APP_NAME-$VERSION.dmg"
IDENTITY="${EJECTOR_SIGN_IDENTITY:--}"
NOTARY_PROFILE="${EJECTOR_NOTARY_PROFILE:-}"

echo "==> 构建 App（${VERSION}）"
bash scripts/build-app.sh

if [[ "$IDENTITY" != "-" ]]; then
  echo "==> 用 Developer ID 重签（含 hardened runtime）"
  codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
else
  echo "==> ad-hoc 签名（未公证；首次打开需右键 → 打开）"
  codesign --force --deep --sign - "$APP"
fi

echo "==> 组装 DMG 内容"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

echo "==> 生成 $DMG"
rm -f "$DMG"
hdiutil create -quiet -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG"

if [[ -n "$NOTARY_PROFILE" ]]; then
  echo "==> 公证（notarytool）"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "==> 装订公证票据"
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG" || true
fi

echo "==> 完成"
ls -lh "$DMG"
shasum -a 256 "$DMG"
