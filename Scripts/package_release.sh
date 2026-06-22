#!/bin/bash
# GitHub Releases에 올릴 Recordo.zip 만들기.
# build_app.sh로 .app을 만든 뒤 dist/Recordo.zip 으로 압축한다.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "▶︎ 앱 빌드"
"$ROOT/Scripts/build_app.sh"

SRC="$HOME/Applications/Recordo.app"
DIST="$ROOT/dist"
rm -rf "$DIST"
mkdir -p "$DIST"
cp -R "$SRC" "$DIST/Recordo.app"

echo "▶︎ 압축 (ditto로 번들/서명 보존, 애플 권장 방식)"
# ditto는 .app 번들과 코드서명을 보존하는 macOS 표준 압축 방식
ditto -c -k --keepParent "$DIST/Recordo.app" "$DIST/Recordo.zip"
rm -rf "$DIST/Recordo.app"

echo ""
echo "✅ 완료: $DIST/Recordo.zip"
echo "   → GitHub에서 Release를 만들고 이 파일을 첨부하세요."
echo "   (받는 사람은 압축 해제 후, 처음 한 번 Gatekeeper 우회가 필요합니다 — README 참고)"
