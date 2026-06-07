#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="PragmataTrainerMenuBar"
BUNDLE_ID="com.oozoofrog.pragmata-trainer-menubar"
MIN_SYSTEM_VERSION="13.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
APP_ICON_NAME="AppIcon"
APP_ICON_SOURCE="$ROOT_DIR/Resources/$APP_ICON_NAME.icns"
INSTALL_DIR="${PRAGMATA_MENUBAR_INSTALL_DIR:-$HOME/Applications}"

usage() {
  echo "usage: $0 [run|--debug|--logs|--telemetry|--verify|--install [INSTALL_DIR] [--verify]]" >&2
}

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

cd "$ROOT_DIR"
swift build
BUILD_BINARY="$(swift build --show-bin-path)/$APP_NAME"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
if [ -d "$ROOT_DIR/TrainerTools" ]; then
  cp -R "$ROOT_DIR/TrainerTools" "$APP_RESOURCES/"
fi
if [ -f "$APP_ICON_SOURCE" ]; then
  cp "$APP_ICON_SOURCE" "$APP_RESOURCES/$APP_ICON_NAME.icns"
fi
chmod +x "$APP_BINARY"

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleIconFile</key>
  <string>$APP_ICON_NAME</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

install_app() {
  local install_dir="$1"
  local installed_app="$install_dir/$APP_NAME.app"

  mkdir -p "$install_dir"
  rm -rf "$installed_app"
  /usr/bin/ditto "$APP_BUNDLE" "$installed_app"
  echo "$APP_NAME installed: $installed_app"
}

verify_installed_app() {
  local installed_app="$1"

  /usr/bin/open -n "$installed_app"
  sleep 1
  pgrep -x "$APP_NAME" >/dev/null
  echo "$APP_NAME launched: $installed_app"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    if /usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$INFO_PLIST" >/dev/null 2>&1; then
      echo "LSUIElement should not be present for the normal app" >&2
      exit 3
    fi
    if [ ! -f "$APP_RESOURCES/$APP_ICON_NAME.icns" ]; then
      echo "App icon is missing from bundle resources" >&2
      exit 4
    fi
    if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$INFO_PLIST")" != "$APP_ICON_NAME" ]; then
      echo "CFBundleIconFile should be $APP_ICON_NAME" >&2
      exit 5
    fi
    echo "$APP_NAME launched: $APP_BUNDLE"
    ;;
  --install|install)
    install_dir="$INSTALL_DIR"
    verify_after_install=0

    case "${2:-}" in
      "")
        ;;
      --verify|verify)
        verify_after_install=1
        ;;
      -*)
        usage
        exit 2
        ;;
      *)
        install_dir="$2"
        case "${3:-}" in
          "")
            ;;
          --verify|verify)
            verify_after_install=1
            ;;
          *)
            usage
            exit 2
            ;;
        esac
        ;;
    esac

    installed_app="$install_dir/$APP_NAME.app"
    install_app "$install_dir"
    if [ "$verify_after_install" -eq 1 ]; then
      verify_installed_app "$installed_app"
    fi
    ;;
  *)
    usage
    exit 2
    ;;
esac
