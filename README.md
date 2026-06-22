# Recordo 🎬

**간단하고 직관적인 macOS 화면 녹화 앱.** 무료 · 오픈소스(MIT).

복잡한 설정 없이 강의·발표·튜토리얼 영상을 깔끔하게 녹화하세요. 모든 처리는 내 맥 안에서만 이루어지고, 아무 데이터도 수집·전송하지 않습니다.

> A simple, minimal screen recorder for macOS. Free & open source. Everything runs locally — no data collected.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black) ![Swift](https://img.shields.io/badge/Swift-6-orange) ![License](https://img.shields.io/badge/License-MIT-blue)

---

## ✨ 주요 기능

- 🖥 **전체 화면** 또는 **영역 선택** 녹화 (드래그로 범위 지정)
- 🎙 **내 목소리(마이크) + 시스템 소리**를 함께 녹음
- 👤 **발표자 카메라 버블** — 내 얼굴을 화면 위에 함께 녹화. 항상 최상단, **클릭하면 접기/펼치기**, 드래그로 이동
- 🖱 **마우스 강조** — 커서 모양/크기/색상, 클릭 물결 효과
- ⏯ **시작 / 일시정지 / 이어서 / 정지** — 일시정지 구간은 영상에서 자동으로 잘립니다
- 🎞 **MP4(H.264 + AAC)** 저장, **저장 폴더 직접 선택**
- 🎛 **메뉴 막대 아이콘**에서 녹화 중에도 설정 변경
- 📹 **Zoom 등 화상회의 중에도** 녹화 가능

## 📥 설치 — 그냥 쓰고 싶다면 (비개발자용)

1. 오른쪽 [**Releases**](../../releases) 에서 `Recordo.zip` 다운로드 → 압축 해제 → `Recordo.app`을 **응용 프로그램** 폴더로 옮기기.
2. ⚠️ 처음 열 때 *"확인되지 않은 개발자"* 또는 *"손상되어 열 수 없습니다"* 경고가 뜹니다.
   무료 배포라 애플 유료 공증(notarization)이 없어서 그렇습니다. 아래 한 번만 하면 됩니다:
   - **방법 A (가장 확실)** — 터미널에 붙여넣고 실행:
     ```bash
     xattr -dr com.apple.quarantine /Applications/Recordo.app
     ```
   - **방법 B** — Finder에서 `Recordo.app` **우클릭 → 열기 → 열기**
3. 첫 녹화 시 **화면 기록 권한**을 요청합니다 →
   *시스템 설정 → 개인정보 보호 및 보안 → 화면 기록* 에서 **Recordo** 허용 후 앱 재실행.
   (마이크/카메라를 켜면 각 권한도 한 번씩 요청합니다.)

> 저장 위치 기본값: `~/Movies/Recordo/` (앱에서 변경 가능)

## 🔒 권한과 개인정보

Recordo는 **데이터를 전혀 수집하거나 전송하지 않습니다.** 화면·마이크·카메라 권한은 오직 녹화를 위해 쓰이고, 결과 영상은 사용자가 지정한 폴더에만 저장됩니다. 계정·로그인·분석·서버가 없습니다.

## 🛠 소스에서 빌드하기 (개발자용)

전체 Xcode 없이 **Command Line Tools**만으로 빌드됩니다.

```bash
git clone https://github.com/<your-id>/recordo.git
cd recordo
./Scripts/build_app.sh        # ~/Applications/Recordo.app 생성
open ~/Applications/Recordo.app
```

개발 중 빠른 실행:

```bash
swift run                     # 디버그 실행
swift run Recordo --selftest  # 인코딩/캡처 엔진 자가 검증
```

**요구사항**: macOS 14+ (Apple Silicon/Intel), Swift 6 (Xcode 또는 Command Line Tools).

## ⚙️ 기술 스택

- **ScreenCaptureKit** — 화면 + 시스템 오디오 캡처, 영역 크롭
- **AVFoundation** — MP4(H.264/AAC) 인코딩, 일시정지 타임라인 보정
- **AVCaptureSession** — 마이크 / 발표자 카메라
- **SwiftUI + AppKit** — 깔끔한 UI, 메뉴 막대 패널, 오버레이 창

| 파일 | 역할 |
|---|---|
| `Sources/Recordo/ScreenCaptureManager.swift` | 화면+시스템오디오 캡처, 영역 크롭 |
| `Sources/Recordo/MovieWriter.swift` | MP4 인코딩 + 일시정지 보정 |
| `Sources/Recordo/AudioMixer.swift` | 마이크+시스템 실시간 믹싱 |
| `Sources/Recordo/CameraController.swift` | 발표자 카메라 버블 |
| `Sources/Recordo/Overlay.swift` | 커서/클릭 효과 |
| `Sources/Recordo/ContentView.swift`, `MenuPanelView.swift` | UI |

## 🤝 기여 (Contributing)

이슈와 PR 환영합니다. 한국어로 적으셔도 됩니다 🙂
버그 제보 시 macOS 버전과 재현 방법을 적어주세요.

## 📝 라이선스

[MIT](LICENSE) — 자유롭게 사용·수정·배포하세요.

---

<sub>스크린샷은 곧 추가 예정입니다. · Made for the Korean Mac community.</sub>
