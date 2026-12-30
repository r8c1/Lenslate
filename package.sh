#!/bin/bash
# Package an already signed build without changing its identity.
set -euo pipefail
cd "$(dirname "$0")"
kind="${1:-all}"
case "$kind" in all|pkg|dmg) ;; *) echo "用法: ./package.sh [all|dmg|pkg]" >&2; exit 2;; esac
distribution() { /usr/bin/python3 -B Tools/distribution.py "$@"; }
distribution preflight "$kind"
profile="${LENSLATE_DISTRIBUTION:-local}"
app="${LENSLATE_BUILD_DIR:-$PWD/dist}/译镜.app"
info="$app/Contents/Info.plist"
[[ -f "$info" ]] || { echo "请先执行 ./build.sh 生成译镜。" >&2; exit 1; }
distribution app "$app"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
minimum="$(plutil -extract LSMinimumSystemVersion raw "$info")"
bundle="$(plutil -extract CFBundleIdentifier raw "$info")"
executable="$(plutil -extract CFBundleExecutable raw "$info")"
arch="$(lipo -archs "$app/Contents/MacOS/$executable")"
[[ "$bundle" == "local.zero.InPlaceTranslate" && "$version" =~ ^[0-9.]+$ && "$minimum" =~ ^[0-9.]+$ ]]
case "$arch" in arm64|x86_64) ;; *) echo "不支持此架构组合 $arch" >&2; exit 1;; esac

mkdir -p .build/cache dist
work="$(mktemp -d "$PWD/.build/installer.XXXXXXXX")"
mounted=false
cleanup() {
    if [[ "$mounted" == true ]]; then
        hdiutil detach -quiet "$work/volume" || return
    fi
    # This unique staging directory contains only temporary packaging files.
    if [[ "$work" == "$PWD"/.build/installer.???????? ]]; then
        rm -rf -- "$work"
    fi
}
trap cleanup EXIT
name="译镜-$version-$arch"
dest="$PWD/dist"
verify_copy() {
    test -x "$1/Contents/MacOS/$executable"
    # Compare links as links. Sparkle.framework includes aliases to Versions/B.
    /usr/bin/python3 - "$app" "$1" <<'PY'
from pathlib import Path
import hashlib, os, sys
def contents(path):
    root = Path(path)
    result = {}
    for entry in root.rglob('*'):
        name = entry.relative_to(root)
        if entry.is_symlink():
            result[name] = ('link', os.readlink(entry))
        elif entry.is_dir():
            result[name] = ('directory',)
        else:
            result[name] = ('file', entry.stat().st_mode & 0o111, hashlib.sha256(entry.read_bytes()).digest())
    return result
if contents(sys.argv[1]) != contents(sys.argv[2]):
    raise SystemExit("安装包内的应用与签名构建不一致")
PY
    codesign --verify --deep --strict "$1"
}

if [[ "$kind" != dmg ]]; then
    mkdir -p "$work/root" "$work/pages"
    ditto "$app" "$work/root/译镜.app"
    plist="$work/components.plist"
    pkgbuild --analyze --root "$work/root" "$plist"
    plutil -replace 0.BundleIsRelocatable -bool false "$plist"
    plutil -replace 0.BundleHasStrictIdentifier -bool true "$plist"
    plutil -replace 0.BundleIsVersionChecked -bool true "$plist"
    plutil -replace 0.BundleOverwriteAction -string upgrade "$plist"
    pkgbuild --root "$work/root" --component-plist "$plist" --install-location /Applications \
        --identifier "$bundle.pkg" --ownership recommended --version "$version" "$work/Lenslate.pkg"
    cat > "$work/Distribution.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<installer-gui-script minSpecVersion="2">
  <title>译镜 $version</title>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="finish.html" mime-type="text/html"/>
  <options customize="never" hostArchitectures="$arch" require-scripts="false"/>
  <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
  <volume-check><allowed-os-versions><os-version min="$minimum"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="lenslate"/></choices-outline>
  <choice id="lenslate" visible="false" title="译镜"><pkg-ref id="$bundle.pkg"/></choice>
  <pkg-ref id="$bundle.pkg" version="$version" onConclusion="none">Lenslate.pkg</pkg-ref>
  <pkg-ref id="$bundle.pkg"><must-close><app id="$bundle"/></must-close></pkg-ref>
</installer-gui-script>
XML
    cat > "$work/pages/welcome.html" <<HTML
<!DOCTYPE html><html lang="zh-CN"><head><meta charset="UTF-8">
<style>body{font:14px -apple-system,sans-serif;line-height:1.6}h2{font-size:21px}</style></head>
<body><h2>欢迎安装译镜</h2>
<p>输入文字并复制译文，也可以选中文字或框选屏幕，在原处阅读双语。</p>
<p>安装器会将译镜 $version 安装到「应用程序」文件夹。请先从菜单栏退出正在运行的旧版译镜。</p>
<p>输入翻译和框选练习无需授权。跨应用划词需允许辅助功能，框选需允许录屏。</p>
<p>适用于 macOS $minimum 及以上版本 · $arch</p></body></html>
HTML
    cat > "$work/pages/finish.html" <<'HTML'
<!DOCTYPE html><html lang="zh-CN"><head><meta charset="UTF-8">
<style>body{font:14px -apple-system,sans-serif;line-height:1.6}h2{font-size:21px}</style></head>
<body><h2>译镜已安装</h2>
<p>从「应用程序」打开译镜，选好翻译方向。输入停顿后自动翻译，也可按 <b>Command + 回车</b> 立即翻译。</p>
<p>译镜运行时，按 <b>Option + Shift + I</b> 唤起输入框。选中文字后按 <b>Option + D</b> 划词翻译。</p>
<p>按 <b>Option + Shift + T</b> 框选屏幕。按 Tab 切换双语，按住空格查看原文，按 Esc 退出。</p>
<p>点击首页底部的快捷键即可改键。关闭主窗口后，译镜仍在菜单栏运行。</p></body></html>
HTML
    product=(productbuild)
    if [[ "$profile" == developer-id ]]; then
        product+=(--sign "$INSTALLER_IDENTITY" --timestamp)
    fi
    "${product[@]}" --distribution "$work/Distribution.xml" --package-path "$work" --resources "$work/pages" \
        "$work/$name.pkg"
    pkgutil --expand-full "$work/$name.pkg" "$work/unpacked"
    verify_copy "$work/unpacked/Lenslate.pkg/Payload/译镜.app"
    grep -q 'install-location="/Applications"' "$work/unpacked/Lenslate.pkg/PackageInfo"
    test ! -e "$work/unpacked/Lenslate.pkg/Scripts"
fi

if [[ "$kind" != pkg ]]; then
    export PYTHONPATH="$PWD/.build/dmg-tools"
    if ! /usr/bin/python3 -c 'import dmgbuild' 2>/dev/null; then
        /usr/bin/python3 -m pip install --disable-pip-version-check --no-cache-dir --only-binary=:all: \
            --target "$PYTHONPATH" dmgbuild==1.6.5 mac_alias==2.2.2 ds_store==1.3.1
    fi
    swift -module-cache-path .build/cache Tools/Installer/Backdrop.swift "$work"
    /usr/bin/python3 -m dmgbuild -s Tools/Installer/dmg.py \
        -D "app=$app" -D "backdrop=$work/install.png" "译镜" "$work/$name.dmg"
    if [[ "$profile" == developer-id ]]; then
        codesign --force --timestamp --sign "$SIGNING_IDENTITY" --identifier "$bundle.dmg" "$work/$name.dmg"
    fi
    hdiutil verify -quiet "$work/$name.dmg"
    mkdir "$work/volume"
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$work/volume" "$work/$name.dmg"
    mounted=true
    [[ "$(readlink "$work/volume/Applications")" == /Applications ]]
    test -s "$work/volume/.background.tiff"
    test -s "$work/volume/.VolumeIcon.icns"
    /usr/bin/python3 - "$work/volume" <<'PY'
from ds_store import DSStore
import os, sys
with DSStore.open(os.path.join(sys.argv[1], ".DS_Store"), "r") as store:
    assert store["译镜.app"]["Iloc"] == (160,199)
    assert store["Applications"]["Iloc"] == (500,199)
    assert store["."]["icvp"]["backgroundType"] == 2
PY
    ditto "$work/volume/译镜.app" "$work/copied/译镜.app"
    verify_copy "$work/copied/译镜.app"
    hdiutil detach -quiet "$work/volume"
    mounted=false
fi

# Validate both payloads first. Only publish final stapled bytes to dist.
if [[ "$profile" == developer-id ]]; then
    for ext in dmg pkg; do
        if [[ -f "$work/$name.$ext" ]]; then
            distribution finalize "$work/$name.$ext"
        fi
    done
fi

for ext in dmg pkg; do
    if [[ -f "$work/$name.$ext" ]]; then
        mv "$work/$name.$ext" "$dest/$name.$ext"
        echo "$dest/$name.$ext"
    fi
done
