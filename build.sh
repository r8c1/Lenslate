#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
/usr/bin/python3 -B Tools/distribution.py preflight app
SPARKLE="$(./Tools/sparkle.sh)"
APP="${LENSLATE_BUILD_DIR:-$PWD/dist}/译镜.app"
# The renamed app retains the old bundle ID and must pass the same upgrade
# checks even when the only installed copy has the original filename.
PREVIOUS="$APP"
if [[ ! -e "$APP" && -z "${LENSLATE_BUILD_DIR:-}" && -d "$PWD/dist/原译.app" ]]; then
    PREVIOUS="$PWD/dist/原译.app"
fi
SIGNER="${SIGNING_IDENTITY:-InPlaceTranslate Local Signing (local.zero.InPlaceTranslate)}"
if [[ "$SIGNER" == "-" ]]; then
    echo "更新包需要固定的代码签名身份。首次本地构建可执行 ./Tools/local-signing.sh。" >&2
    exit 1
fi
mkdir -p .build/cache "$(dirname "$APP")"
STAGE="$(mktemp -d "$PWD/.build/package.XXXXXX")/译镜.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
icon="$(plutil -extract CFBundleIconFile raw Resources/Info.plist)"
cp "Resources/$icon.icns" Resources/MenuBarIcon.svg "$STAGE/Contents/Resources/"
./Tools/embed-sparkle.sh "$SPARKLE" "$STAGE" "$SIGNER"
swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
    -F "$SPARKLE" -framework Sparkle -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
    -module-cache-path "$PWD/.build/cache" -O -whole-module-optimization \
    Sources/*.swift -o "$STAGE/Contents/MacOS/InPlace"
sign_options=(--timestamp=none)
if [[ "${LENSLATE_DISTRIBUTION:-local}" == developer-id ]]; then
    sign_options=(--options runtime --timestamp)
fi
codesign --force "${sign_options[@]}" --sign "$SIGNER" --identifier local.zero.InPlaceTranslate "$STAGE"
/usr/bin/python3 -B Tools/distribution.py app "$STAGE"
requirement() {
    codesign --display -r- "$1" 2>&1 | sed -nE 's/^(# )?designated => //p'
}
next="$(requirement "$STAGE")"
[[ -n "$next" && "$next" != cdhash* ]] || { echo "无法验证固定签名。" >&2; exit 1; }
# Preserve the previous executable for an already-running copy of the app.
if [[ -d "$PREVIOUS" ]]; then
    old="$(requirement "$PREVIOUS")"
    # Only the original ad-hoc builds need a one-time identity transition.
    if [[ "$old" != cdhash* ]]; then
        [[ -n "$old" ]] || { echo "无法读取已安装版本的签名要求。" >&2; exit 1; }
        codesign --verify --strict -R="$old" "$STAGE"
        codesign --verify --strict -R="$next" "$PREVIOUS"
    fi
    mv "$PREVIOUS" "${STAGE%/*}/previous-build"
fi
mv "$STAGE" "$APP"
codesign --verify --deep --strict "$APP"
printf '%s\n' "$APP"
