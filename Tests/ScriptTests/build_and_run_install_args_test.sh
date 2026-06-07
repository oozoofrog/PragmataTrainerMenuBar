#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TEMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEMP_ROOT"' EXIT

INSTALL_DIR="$TEMP_ROOT/Applications"
APP_NAME="PragmataTrainerMenuBar"
APP_BUNDLE="$INSTALL_DIR/$APP_NAME.app"

"$ROOT_DIR/script/build_and_run.sh" --install "$INSTALL_DIR"

test -d "$APP_BUNDLE"
test -x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
test -f "$APP_BUNDLE/Contents/Info.plist"
test -d "$APP_BUNDLE/Contents/Resources/TrainerTools/win_mem_probe"
test -f "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$APP_BUNDLE/Contents/Info.plist")" = "AppIcon"
