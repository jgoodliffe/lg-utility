#!/bin/bash
# Runs the unit tests for the core package (protocol framing and brightness curve).
set -euo pipefail
cd "$(dirname "$0")/../Packages/LGUtilityCore"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"
swift test "$@"
