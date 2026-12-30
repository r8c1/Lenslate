#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/cache
cp Resources/MenuBarIcon.svg .build/
sparkle="$(./Tools/sparkle.sh)"
framework=(-F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker "$sparkle")
if [[ "${1:-}" == "--screens" ]]; then
    shift
    flags=(-parse-as-library -swift-version 5)
    if [[ "${1:-}" == "--latency" ]]; then flags+=(-O -whole-module-optimization); fi
    swiftc "${flags[@]}" -target "$(uname -m)-apple-macosx15.0" \
      -module-cache-path "$PWD/.build/cache" "${framework[@]}" -D CHECKS Sources/*.swift \
      Tests/ScreenFixtures.swift Tests/ScreenChecks.swift Tests/CaptureChecks.swift -o .build/ScreenChecks
    exec .build/ScreenChecks "$@"
fi
if [[ "${1:-}" == "--selection-apps" ]]; then
    shift
    swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
      -module-cache-path "$PWD/.build/cache" "${framework[@]}" -D CHECKS Sources/*.swift Tests/SelectionApps.swift -o .build/SelectionApps
    exec .build/SelectionApps "$@"
fi
if [[ "${1:-}" == "--performance" ]]; then
    swiftc -parse-as-library -swift-version 5 -O -whole-module-optimization \
      -target "$(uname -m)-apple-macosx15.0" -module-cache-path "$PWD/.build/cache" \
      "${framework[@]}" -D CHECKS Sources/*.swift Tests/Performance.swift -o .build/Performance
    exec .build/Performance
fi
swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
   -module-cache-path "$PWD/.build/cache" "${framework[@]}" -D CHECKS Sources/*.swift Tests/Checks.swift Tests/EnginePreferenceChecks.swift Tests/InputChecks.swift Tests/LanguageChecks.swift Tests/Reliability.swift Tests/SelectionChecks.swift -o .build/Checks
.build/Checks
