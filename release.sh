#!/bin/bash
# Without --publish this is a local rehearsal and does not change git or GitHub.
set -euo pipefail
cd "$(dirname "$0")"
exec /usr/bin/python3 -B Tools/release.py "$@"
