import Foundation
import SwiftUI
import AppKit
import CoreGraphics

// MARK: - 녹화 범위

enum CaptureMode: String, CaseIterable, Identifiable {
    case fullScreen
    case region

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fullScreen: return "전체 화면"
        case .region: return "영역 선택"
        }
    }
    var icon: String {
        switch self {
        case .fullScreen: return "macwindow"
        case .region: return "crop"
        }
    }
}

// MARK: - 녹화 상태

enum RecordingStatus {
    case idle
    case recording
    case paused
}

// MARK: - 커서 모양

enum CursorShape: String, CaseIterable, Identifiable {
    case system   // 실제 시스템 커서 그대로
    case dot      // 채워진 원
    case ring     // 링

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "기본"
        case .dot: return "원형"
        case .ring: return "링"
        }
    }
}

// MARK: - 강조 색상 팔레트 (SwiftUI Color / NSColor 동시 제공)

enum Palette: String, CaseIterable, Identifiable {
    case blue, yellow, red, green, mint, white

    var id: String { rawValue }

    private var rgb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .blue:   return (0.192, 0.510, 0.965) // 기본 블루 #3182F6
        case .yellow: return (1.000, 0.800, 0.000)
        case .red:    return (0.953, 0.255, 0.286)
        case .green:  return (0.180, 0.776, 0.435)
        case .mint:   return (0.000, 0.820, 0.800)
        case .white:  return (1.000, 1.000, 1.000)
        }
    }

    var color: Color {
        let c = rgb
        return Color(.sRGB, red: c.0, green: c.1, blue: c.2, opacity: 1)
    }

    var nsColor: NSColor {
        let c = rgb
        return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }
}

// MARK: - 오버레이(커서/클릭) 설정

struct OverlayConfig {
    var enabled: Bool
    var cursorShape: CursorShape
    var cursorColor: NSColor
    var cursorSize: CGFloat        // 0.5 ~ 3.0 배율
    var cursorHalo: Bool
    var cursorHaloColor: NSColor
    var clickHighlight: Bool
    var clickColor: NSColor

    /// 오버레이가 실제로 그릴 게 있는지
    var hasVisibleContent: Bool {
        enabled && (cursorShape != .system || cursorHalo || clickHighlight)
    }
}

// MARK: - 녹화 구성 스냅샷

struct RecordingConfig {
    var mode: CaptureMode
    var displayID: CGDirectDisplayID
    var region: CGRect?            // 디스플레이 기준 top-left, 포인트 단위 (영역 모드)
    var pixelWidth: Int
    var pixelHeight: Int
    var frameRate: Int
    var captureMic: Bool
    var captureSystemAudio: Bool
    var showCursorInRecording: Bool   // SCStream의 실제 커서 표시 여부
    var outputURL: URL
    var overlay: OverlayConfig
    var cameraWindowID: CGWindowID?   // 카메라 버블 창 (녹화에 포함)

    var hasAudio: Bool { captureMic || captureSystemAudio }
}

// MARK: - 오류

enum RecorderError: LocalizedError {
    case noDisplay
    case noMicrophone
    case screenPermissionDenied
    case writerSetupFailed

    var errorDescription: String? {
        switch self {
        case .noDisplay:
            return "녹화할 디스플레이를 찾지 못했습니다."
        case .noMicrophone:
            return "마이크 장치를 찾지 못했습니다."
        case .screenPermissionDenied:
            return "화면 기록 권한이 필요합니다. 시스템 설정 → 개인정보 보호 및 보안 → 화면 기록에서 Recordo를 허용해 주세요."
        case .writerSetupFailed:
            return "녹화 파일을 만들 수 없습니다."
        }
    }
}

// MARK: - 디스플레이 유틸

enum DisplayUtil {
    static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        }
    }

    static func scaleFactor(for displayID: CGDirectDisplayID) -> CGFloat {
        screen(for: displayID)?.backingScaleFactor ?? 2.0
    }

    /// 짝수로 내림 (H.264 인코더는 짝수 해상도를 선호)
    static func even(_ v: Int) -> Int { v - (v % 2) }

    /// 캡처 픽셀 크기 계산
    static func pixelSize(displayID: CGDirectDisplayID, region: CGRect?) -> (Int, Int) {
        let scale = scaleFactor(for: displayID)
        if let region = region {
            let w = even(Int((region.width * scale).rounded()))
            let h = even(Int((region.height * scale).rounded()))
            return (max(2, w), max(2, h))
        }
        if let mode = CGDisplayCopyDisplayMode(displayID) {
            return (even(mode.pixelWidth), even(mode.pixelHeight))
        }
        let bounds = CGDisplayBounds(displayID)
        return (even(Int(bounds.width * scale)), even(Int(bounds.height * scale)))
    }
}
