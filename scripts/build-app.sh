#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Dayframe"
APP_VERSION="${APP_VERSION:-1.2.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
UNIVERSAL="${UNIVERSAL:-0}"
BUILD_DMG="${BUILD_DMG:-1}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_SRC="$ROOT_DIR/Assets/AppIcon.png"

cd "$ROOT_DIR"

if [[ "$UNIVERSAL" == "1" ]]; then
  echo "Building $APP_NAME $APP_VERSION ($BUILD_NUMBER) [universal: arm64 + x86_64]..."
  swift build -c release --arch arm64 --arch x86_64
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
  ARCH_LABEL="universal"
else
  ARCH_LABEL="$(uname -m)"
  echo "Building $APP_NAME $APP_VERSION ($BUILD_NUMBER) [$ARCH_LABEL]..."
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -f "$ICON_SRC" ]]; then
  TMP_ICONSET="$(mktemp -d "${TMPDIR:-/tmp}/dayframe-icon.XXXXXX").iconset"
  trap 'rm -rf "$TMP_ICONSET" "${STAGE_DIR:-}"' EXIT
  mkdir -p "$TMP_ICONSET"

  for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -z "$size" "$size" "$ICON_SRC" --out "$TMP_ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z "$double" "$double" "$ICON_SRC" --out "$TMP_ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$TMP_ICONSET" -o "$RESOURCES_DIR/AppIcon.icns"
  rm -rf "$TMP_ICONSET"
else
  echo "Warning: $ICON_SRC not found; skipping AppIcon.icns generation." >&2
  trap 'rm -rf "${STAGE_DIR:-}"' EXIT
fi

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>io.github.ibreez3.dayframe</string>
    <key>CFBundleName</key>
    <string>Dayframe</string>
    <key>CFBundleDisplayName</key>
    <string>Dayframe</string>
    <key>CFBundleExecutable</key>
    <string>Dayframe</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 ibreez3</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign "$CODESIGN_IDENTITY" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
plutil -lint "$CONTENTS_DIR/Info.plist"

echo "Built app: $APP_DIR"

if [[ "$BUILD_DMG" == "1" ]]; then
  DMG_NAME="${APP_NAME}-${APP_VERSION}-macos-${ARCH_LABEL}.dmg"
  DMG_PATH="$DIST_DIR/$DMG_NAME"
  rm -f "$DMG_PATH" "${DMG_PATH}.sha256"

  STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dayframe-dmg.XXXXXX")"
  cp -R "$APP_DIR" "$STAGE_DIR/${APP_NAME}.app"
  ln -s /Applications "$STAGE_DIR/Applications"

  for attempt in 1 2 3; do
    if hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE_DIR" -fs HFS+ -ov -format UDZO "$DMG_PATH"; then
      break
    fi
    if [[ "$attempt" -eq 3 ]]; then
      echo "Failed to create DMG after 3 attempts." >&2
      exit 1
    fi
    echo "hdiutil busy (attempt $attempt); retrying in 2s..." >&2
    sleep 2
  done

  (
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256"
  )
  rm -rf "$STAGE_DIR"
  STAGE_DIR=""
  echo "Built DMG: $DMG_PATH"
fi
