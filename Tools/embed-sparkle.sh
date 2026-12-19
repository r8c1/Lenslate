#!/bin/bash
set -euo pipefail
source_dir="$1"
app="$2"
signer="$3"
framework="$app/Contents/Frameworks/Sparkle.framework"
ditto "$source_dir/Sparkle.framework" "$framework"
cp "$source_dir/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
# The pinned archive ships signed helpers. Keep them intact for local builds.
# For Developer ID distribution sign all nested code with the same team.
if [[ "$signer" == "Developer ID Application:"* ]]; then
    components="$framework/Versions/B"
    for component in Autoupdate Updater.app XPCServices/Installer.xpc XPCServices/Downloader.xpc; do
        codesign --force --timestamp --options runtime --sign "$signer" "$components/$component"
    done
    codesign --force --timestamp --options runtime --sign "$signer" "$framework"
fi
codesign --verify --deep --strict "$framework"
