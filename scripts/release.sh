#!/bin/bash
# Builds a universal (Apple silicon + Intel) Release of Spacemark and packages it for GitHub Releases:
#   dist/Spacemark-<version>.zip   for the install script, npx and Homebrew
#   dist/Spacemark-<version>.dmg   for people who download it by hand
# The app is signed ad hoc for now (no Developer ID yet), so macOS asks once before the first open.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)
DD=build/release
APP="$DD/Build/Products/Release/Spacemark.app"
OUT=dist

echo "Building Spacemark $VERSION (universal)…"
(cd Editor && npm run --silent build)
xcodegen generate --quiet
xcodebuild -project Spacemark.xcodeproj -scheme Spacemark -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$DD" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build -quiet

for binary in "$APP/Contents/MacOS/Spacemark" "$APP/Contents/PlugIns/SpacemarkPreview.appex/Contents/MacOS/SpacemarkPreview"; do
  archs=$(lipo -archs "$binary")
  [[ "$archs" == *x86_64* && "$archs" == *arm64* ]] || { echo "Not universal: $binary ($archs)"; exit 1; }
done
codesign --verify --deep --strict "$APP"

rm -rf "$OUT" && mkdir -p "$OUT"
ditto -c -k --keepParent "$APP" "$OUT/Spacemark-$VERSION.zip"

STAGE=$(mktemp -d)
ditto "$APP" "$STAGE/Spacemark.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Spacemark $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$OUT/Spacemark-$VERSION.dmg"
rm -rf "$STAGE"

echo
ls -lh "$OUT"
(cd "$OUT" && shasum -a 256 *)
