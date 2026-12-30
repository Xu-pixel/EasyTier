#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP_SOURCE="${1:-$PWD/dist/EasyTier.app}"
[[ "$APP_SOURCE" = /* ]] || APP_SOURCE="$PWD/$APP_SOURCE"
test -d "$APP_SOURCE/Contents"
codesign --verify --deep --strict "$APP_SOURCE"
APP_VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_SOURCE/Contents/Info.plist")
APP_BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_SOURCE/Contents/Info.plist")
DMG_OUTPUT="${2:-$PWD/dist/EasyTier-$APP_VERSION-build$APP_BUILD-arm64.dmg}"
[[ "$DMG_OUTPUT" = /* ]] || DMG_OUTPUT="$PWD/$DMG_OUTPUT"
mkdir -p "$PWD/.build" "$(dirname "$DMG_OUTPUT")"
STAGING=$(mktemp -d "$PWD/.build/dmg.XXXXXX")
MOUNT_POINT="$STAGING/mount"
cleanup() {
    if mount | grep -Fq " on $MOUNT_POINT "; then hdiutil detach "$MOUNT_POINT" -quiet || true; fi
    rm -rf "$STAGING"
}
trap cleanup EXIT
mkdir -p "$STAGING/payload" "$MOUNT_POINT"
ditto "$APP_SOURCE" "$STAGING/payload/EasyTier.app"
ln -s /Applications "$STAGING/payload/Applications"
hdiutil create -quiet -volname "EasyTier build $APP_BUILD" -fs HFS+ -srcfolder "$STAGING/payload" \
    -format UDRW "$STAGING/editable.dmg"
hdiutil attach -quiet -nobrowse -mountpoint "$MOUNT_POINT" "$STAGING/editable.dmg"
cp "$APP_SOURCE/Contents/Resources/AppIcon.icns" "$MOUNT_POINT/.VolumeIcon.icns"
xcrun SetFile -a C "$MOUNT_POINT"
# Store Finder's icon layout in the image. App signatures remain untouched.
if [[ -n "${EASYTIER_DMG_LAYOUT:-}" ]]; then
    cp "$EASYTIER_DMG_LAYOUT" "$MOUNT_POINT/.DS_Store"
else
/usr/bin/osascript - "$MOUNT_POINT" <<'APPLESCRIPT' 
on run argv
    set diskFolder to POSIX file (item 1 of argv) as alias
    tell application "Finder"
        set diskWindow to make new Finder window to diskFolder
        delay 1
        set current view of diskWindow to icon view
        set toolbar visible of diskWindow to false
        set statusbar visible of diskWindow to false
        set bounds of diskWindow to {200, 160, 840, 520}
        set viewOptions to icon view options of diskWindow
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        set text size of viewOptions to 14
        set position of item "EasyTier.app" of diskFolder to {155, 155}
        set position of item "Applications" of diskFolder to {465, 155}
        close diskWindow
        update diskFolder without registering applications
    end tell
end run
APPLESCRIPT
fi
sync
hdiutil detach -quiet "$MOUNT_POINT"
hdiutil convert -quiet "$STAGING/editable.dmg" -format UDZO -imagekey zlib-level=9 -o "$STAGING/final.dmg"
mv "$STAGING/final.dmg" "$DMG_OUTPUT"
hdiutil verify "$DMG_OUTPUT"
printf 'Built disk image: %s\n' "$DMG_OUTPUT"
