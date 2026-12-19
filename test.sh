#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/cache
if [[ "${1:-}" == "--performance" ]]; then
    swiftc -parse-as-library -swift-version 5 -O -whole-module-optimization \
      -target "$(uname -m)-apple-macosx15.0" -module-cache-path "$PWD/.build/cache" \
      -D CHECKS Sources/*.swift Tests/Performance.swift -o .build/Performance
    exec .build/Performance
fi
swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
   -module-cache-path "$PWD/.build/cache" -D CHECKS Sources/*.swift Tests/Checks.swift -o .build/Checks
.build/Checks
