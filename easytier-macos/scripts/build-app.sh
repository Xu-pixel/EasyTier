#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CORE_DIR="${EASYTIER_BIN_DIR:-}"
if [[ -z "$CORE_DIR" ]]; then
  CORE_DIR="$PWD/../target/release"
  PROTOC_PATH="${PROTOC:-}"
  if [[ -z "$PROTOC_PATH" && -x "$PWD/.build/protoc/bin/protoc" ]]; then PROTOC_PATH="$PWD/.build/protoc/bin/protoc"; fi
  if [[ -n "$PROTOC_PATH" ]]; then
    (cd .. && PROTOC="$PROTOC_PATH" cargo build --release --locked -p easytier --bin easytier-core --bin easytier-cli --bin easytier-native-service)
  else
    (cd .. && cargo build --release --locked -p easytier --bin easytier-core --bin easytier-cli --bin easytier-native-service)
  fi
fi
for binary in easytier-core easytier-cli easytier-native-service; do test -x "$CORE_DIR/$binary"; done
CORE_VERSION="$("$CORE_DIR/easytier-core" --version)"
[[ "$CORE_VERSION" = *"2.7.0"* ]] || { printf 'Expected EasyTier 2.7.0; got %s\n' "$CORE_VERSION" >&2; exit 1; }
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
APP="$PWD/dist/EasyTier.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"
cp "$BIN_DIR/EasyTierMac" "$APP/Contents/MacOS/EasyTierMac"
cp Info.plist "$APP/Contents/Info.plist"
ditto "$BIN_DIR/EasyTierMac_EasyTierMac.bundle" "$APP/Contents/Resources/EasyTierMac_EasyTierMac.bundle"
swift scripts/make-icon.swift "$PWD/.build/AppIcon.iconset"
iconutil -c icns "$PWD/.build/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp ../LICENSE "$APP/Contents/Resources/EasyTier-LICENSE"
printf '%s\n' "$CORE_VERSION" > "$APP/Contents/Resources/CoreVersion.txt"
git rev-parse HEAD > "$APP/Contents/Resources/SourceRevision.txt"
for binary in easytier-core easytier-cli easytier-native-service; do
  cp "$CORE_DIR/$binary" "$APP/Contents/Helpers/$binary"
  codesign --force --sign - "$APP/Contents/Helpers/$binary"
done
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$PWD/dist/EasyTier-macOS-$(uname -m).zip"
printf 'Built: %s\n' "$APP"
