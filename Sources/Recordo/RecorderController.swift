import Foundation
import CoreMedia
import AppKit

/// 캡처 → 믹싱 → 인코딩 → 오버레이를 묶어서 녹화 라이프사이클을 관리한다.
final class RecorderController: NSObject, ScreenCaptureManagerDelegate {
    var onError: ((Error) -> Void)?
    var onFinish: ((URL?) -> Void)?

    private let screen = ScreenCaptureManager()
    private var mic: MicrophoneCapture?
    private let mixer = AudioMixer()
    private var writer: MovieWriter?
    private let overlay = OverlayController()

    private var isStopping = false

    func start(config: RecordingConfig) async throws {
        isStopping = false

        // 1) 오버레이 먼저 띄워 windowID 확보 (제어판은 녹화 제외, 오버레이는 예외 포함)
        let overlayID = await MainActor.run { () -> CGWindowID? in
            overlay.show(config: config)
        }
        // 오버레이 창이 시스템 창 목록에 반영될 시간을 약간 준다.
        try? await Task.sleep(nanoseconds: 60_000_000)

        // 2) 인코더
        let writer = try MovieWriter(config: config)
        self.writer = writer

        // 3) 오디오 믹서
        mixer.paused = false
        mixer.configure(captureSystem: config.captureSystemAudio, captureMic: config.captureMic)
        mixer.onMixed = { [weak writer] sb in writer?.appendAudio(sb) }

        // 4) 마이크
        if config.captureMic {
            let m = MicrophoneCapture()
            m.onSample = { [weak self] sb in self?.mixer.ingest(.mic, sb) }
            self.mic = m
        }

        screen.delegate = self
        writer.start()

        do {
            try mic?.start()
        } catch {
            // 마이크 실패해도 화면 녹화는 진행
            mic = nil
        }

        // 5) 화면 캡처 시작 (오버레이 + 카메라 버블 창은 녹화에 포함)
        let includeIDs = [overlayID, config.cameraWindowID].compactMap { $0 }
        try await screen.start(config: config,
                               excludingBundleID: Bundle.main.bundleIdentifier ?? "com.recordo.app",
                               includeWindowIDs: includeIDs)
    }

    /// 녹화 중 마우스·커서 오버레이 설정 실시간 변경
    func updateOverlay(_ config: OverlayConfig) {
        Task { @MainActor in overlay.update(config: config) }
    }

    /// 녹화 중 실제 시스템 커서 표시 여부 실시간 변경
    func updateShowsCursor(_ show: Bool) {
        screen.updateShowsCursor(show)
    }

    func pause() {
        writer?.pause()
        mixer.paused = true
    }

    func resume() {
        mixer.clearSecondaryBuffer()
        mixer.paused = false
        writer?.resume()
    }

    func stop() {
        guard !isStopping else { return }
        isStopping = true
        Task { [weak self] in
            guard let self else { return }
            await self.screen.stop()
            self.mic?.stop()
            self.mic = nil
            self.mixer.onMixed = nil
            await MainActor.run { self.overlay.hide() }
            let writer = self.writer
            self.writer = nil
            if let writer {
                writer.finish { url in
                    self.onFinish?(url)
                }
            } else {
                await MainActor.run { self.onFinish?(nil) }
            }
        }
    }

    // MARK: ScreenCaptureManagerDelegate

    func screenCaptureDidOutputVideo(_ sampleBuffer: CMSampleBuffer) {
        writer?.appendVideo(sampleBuffer)
    }

    func screenCaptureDidOutputSystemAudio(_ sampleBuffer: CMSampleBuffer) {
        mixer.ingest(.system, sampleBuffer)
    }

    func screenCaptureDidStop(with error: Error) {
        // 사용자가 stop을 눌러 정상 종료된 경우는 무시
        guard !isStopping else { return }
        onError?(error)
    }
}
