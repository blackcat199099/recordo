#!/bin/bash
# Recordo.app 번들을 빌드한다. (전체 Xcode 불필요, Command Line Tools만으로 동작)
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Recordo"
BUNDLE_ID="com.recordo.app"
# iCloud Drive에서 실행하면 TCC(화면 기록) 권한이 안 붙으므로 로컬 ~/Applications 에 설치한다.
mkdir -p "$HOME/Applications"
APP="$HOME/Applications/$APP_NAME.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RES="$CONTENTS/Resources"

echo "▶︎ 1/4  릴리스 빌드"
swift build -c release

echo "▶︎ 2/4  앱 번들 구성"
rm -rf "$APP"
mkdir -p "$MACOS" "$RES"
cp "$ROOT/.build/release/$APP_NAME" "$MACOS/$APP_NAME"

echo "▶︎ 3/4  아이콘 생성"
ICON_OK=0
(
  cd "$ROOT/Scripts"
  swift make_icon.swift "$ROOT/Scripts/icon_1024.png" \
    && ICONSET="$ROOT/Scripts/Recordo.iconset" \
    && rm -rf "$ICONSET" && mkdir -p "$ICONSET" \
    && for s in 16 32 64 128 256 512; do
         sips -z $s $s "$ROOT/Scripts/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
         d=$((s*2))
         sips -z $d $d "$ROOT/Scripts/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
       done \
    && iconutil -c icns "$ICONSET" -o "$RES/AppIcon.icns"
) && ICON_OK=1 || echo "  (아이콘 생성 건너뜀)"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
    <key>NSMicrophoneUsageDescription</key><string>내 목소리를 녹화 영상에 함께 담기 위해 마이크를 사용합니다.</string>
    <key>NSCameraUsageDescription</key><string>발표자 모습을 녹화 영상에 함께 담기 위해 카메라를 사용합니다.</string>
$( [ "$ICON_OK" = "1" ] && echo '    <key>CFBundleIconFile</key><string>AppIcon</string>' )
</dict>
</plist>
PLIST

echo "▶︎ 4/4  코드 서명 (ad-hoc)"
# iCloud Drive 등에서 붙는 확장 속성은 서명을 막으므로 먼저 제거
xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "  (서명 건너뜀)"

rm -f "$ROOT/Scripts/icon_1024.png"
rm -rf "$ROOT/Scripts/Recordo.iconset"

echo ""
echo "✅ 완료:  $APP"
echo "   실행:   open \"$APP\""
