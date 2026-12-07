#!/bin/bash
# Installs or updates Spacemark from the latest GitHub release.
#
#   curl -fsSL https://raw.githubusercontent.com/philipsjordan/spacemark/main/install.sh | bash
#
# Puts Spacemark.app where it already is, else in /Applications (or ~/Applications when that isn't writable),
# then registers it so the Space preview works. Set SPACEMARK_DIR to choose the folder.
# Uninstall: the same command with `-s -- --uninstall` after `bash`.
set -euo pipefail

REPO="philipsjordan/spacemark"
APP="Spacemark.app"

say() { printf '%s\n' "$*"; }
fail() { printf 'spacemark: %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || fail "Spacemark is a macOS app."
major=$(sw_vers -productVersion | cut -d. -f1)
(( major >= 14 )) || fail "Spacemark needs macOS 14 Sonoma or later."

# Where it goes: an existing install wins, so updates replace it in place
if [[ -n "${SPACEMARK_DIR:-}" ]]; then
  dir="$SPACEMARK_DIR"
elif [[ -d "/Applications/$APP" ]]; then
  dir="/Applications"
elif [[ -d "$HOME/Applications/$APP" ]]; then
  dir="$HOME/Applications"
elif [[ -w "/Applications" ]]; then
  dir="/Applications"
else
  dir="$HOME/Applications"
fi

if pgrep -xq Spacemark; then
  fail "Spacemark is open. Quit it first (unsaved edits stay safe), then run this again."
fi

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$dir/$APP"
  say "Removed $dir/$APP. Settings stay in ~/Library/Containers/app.spacemark (delete that folder to remove them too)."
  exit 0
fi

say "Finding the latest release…"
url=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
  | grep -o '"browser_download_url": *"[^"]*\.zip"' | head -1 | cut -d'"' -f4)
[[ -n "$url" ]] || fail "couldn't find a release to download."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
say "Downloading $(basename "$url")…"
curl -fL --progress-bar -o "$tmp/spacemark.zip" "$url"
ditto -x -k "$tmp/spacemark.zip" "$tmp"
[[ -d "$tmp/$APP" ]] || fail "the download doesn't contain $APP."

mkdir -p "$dir"
rm -rf "${dir:?}/$APP"
ditto "$tmp/$APP" "$dir/$APP"
# Not notarised yet: without this, macOS would ask before the first open
xattr -dr com.apple.quarantine "$dir/$APP" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$dir/$APP"
pluginkit -a "$dir/$APP/Contents/PlugIns/SpacemarkPreview.appex" 2>/dev/null || true

version=$(defaults read "$dir/$APP/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "")
say "Installed Spacemark $version in $dir."
say "Select a .md file in Finder and press Space, or open Spacemark to make it your Markdown app."
