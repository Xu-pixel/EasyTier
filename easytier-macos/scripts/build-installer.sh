#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP_SOURCE="${1:-$PWD/dist/EasyTier.app}"
[[ "$APP_SOURCE" = /* ]] || APP_SOURCE="$PWD/$APP_SOURCE"
test -d "$APP_SOURCE/Contents"
codesign --verify --deep --strict "$APP_SOURCE"
APP_VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_SOURCE/Contents/Info.plist")
APP_BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_SOURCE/Contents/Info.plist")
PACKAGE_OUTPUT="${2:-$PWD/dist/EasyTier-$APP_VERSION-build$APP_BUILD-arm64.pkg}"
[[ "$PACKAGE_OUTPUT" = /* ]] || PACKAGE_OUTPUT="$PWD/$PACKAGE_OUTPUT"
mkdir -p "$PWD/.build" "$(dirname "$PACKAGE_OUTPUT")"
STAGING=$(mktemp -d "$PWD/.build/installer.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT
mkdir -p "$STAGING/payload/Applications" "$STAGING/resources"
ditto "$APP_SOURCE" "$STAGING/payload/Applications/EasyTier.app"
pkgbuild --analyze --root "$STAGING/payload" "$STAGING/components.plist"
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' "$STAGING/components.plist"
/usr/libexec/PlistBuddy -c 'Set :0:BundleOverwriteAction upgrade' "$STAGING/components.plist"
pkgbuild --root "$STAGING/payload" --component-plist "$STAGING/components.plist" \
    --scripts "$PWD/scripts/installer" --install-location / --ownership recommended \
    --identifier com.easytier.native.pkg --version "$APP_VERSION.$APP_BUILD" "$STAGING/EasyTier-component.pkg"
cat > "$STAGING/resources/welcome.html" <<'HTML'
<html lang="zh-CN"><meta charset="utf-8"><body style="font-family:-apple-system;font-size:14px">
<h2>安装 EasyTier</h2>
<p>将 EasyTier 安装或更新到「应用程序」，保留现有网络配置。</p>
<p>安装前会正常退出正在运行的 EasyTier，并断开当前组网。若断开失败，安装将停止，请处理应用中的提示后重试。</p>
<p>这是本地测试安装包，尚未完成 Developer ID Installer 签名与公证。</p>
</body></html>
HTML
cat > "$STAGING/resources/conclusion.html" <<'HTML'
<html lang="zh-CN"><meta charset="utf-8"><body style="font-family:-apple-system;font-size:14px">
<h2>安装完成</h2><p>从「应用程序」打开 EasyTier，然后开启需要连接的网络。</p>
<p>原有网络配置已保留。</p></body></html>
HTML
cat > "$STAGING/Distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>EasyTier $APP_VERSION · build $APP_BUILD</title>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="conclusion.html" mime-type="text/html"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_localSystem="true" enable_currentUserHome="false" enable_anywhere="false"/>
  <allowed-os-versions><os-version min="14.0"/></allowed-os-versions>
  <choices-outline><line choice="default"/></choices-outline>
  <choice id="default" visible="false"><pkg-ref id="com.easytier.native.pkg"/></choice>
  <pkg-ref id="com.easytier.native.pkg" version="$APP_VERSION.$APP_BUILD" onConclusion="none">EasyTier-component.pkg</pkg-ref>
</installer-gui-script>
XML
productbuild --distribution "$STAGING/Distribution.xml" --resources "$STAGING/resources" \
    --package-path "$STAGING" "$PACKAGE_OUTPUT"
printf 'Built installer: %s\n' "$PACKAGE_OUTPUT"
