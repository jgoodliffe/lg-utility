#!/bin/bash
# Builds the Release app with Xcode and copies it to "build/LG Utility.app".
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"

xcodebuild -project "LG Utility.xcodeproj" -scheme "LG Utility" -configuration Release \
    -derivedDataPath build/DerivedData -quiet build
rm -rf "build/LG Utility.app"
ditto "build/DerivedData/Build/Products/Release/LG Utility.app" "build/LG Utility.app"
echo "Built build/LG Utility.app"
