#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DATA="/tmp/DealRadarMacBuild"

if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi

xcodebuild \
  -project "${REPO_ROOT}/DealRadar.xcodeproj" \
  -scheme DealRadar \
  -sdk macosx \
  -destination 'platform=macOS' \
  -derivedDataPath "${DERIVED_DATA}" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  build

APP_PATH="${DERIVED_DATA}/Build/Products/Debug/DealRadar.app"
open "${APP_PATH}"
echo "Launched ${APP_PATH}"
