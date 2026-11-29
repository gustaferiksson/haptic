#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ -f .env ]]; then
  set -a
  source ./.env
  set +a
fi

if [[ ! -d Bridge/dist || -n "$(find Bridge/src -newer Bridge/dist -print -quit)" ]]; then
  Bridge/build.sh
fi

SIGN_ID="${CODE_SIGN_IDENTITY:--}"
SIGN_ARGS=( "CODE_SIGN_IDENTITY=${SIGN_ID}" )
if [[ "$SIGN_ID" != "-" ]]; then
  SIGN_ARGS+=( "DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:?set DEVELOPMENT_TEAM in .env}" "OTHER_CODE_SIGN_FLAGS=--timestamp" "CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO" )
fi

MARKETING_VERSION="${MARKETING_VERSION:-$(git describe --tags --always --dirty 2>/dev/null || echo dev)-local}"
SIGN_ARGS+=( "MARKETING_VERSION=${MARKETING_VERSION}" )
CURRENT_PROJECT_VERSION="${CURRENT_PROJECT_VERSION:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
SIGN_ARGS+=( "CURRENT_PROJECT_VERSION=${CURRENT_PROJECT_VERSION}" )

xcodegen generate
xcodebuild \
  -project Haptic.xcodeproj \
  -scheme Haptic \
  -configuration Release \
  -derivedDataPath .build \
  "${SIGN_ARGS[@]}" \
  build

mkdir -p dist
rm -rf dist/Haptic.app
cp -R .build/Build/Products/Release/Haptic.app dist/Haptic.app
echo "Built dist/Haptic.app"
