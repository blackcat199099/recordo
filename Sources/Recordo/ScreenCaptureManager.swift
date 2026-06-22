import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreMedia

protocol ScreenCaptureManagerDelegate: AnyObject {
    func screenCaptureDidOutputVideo(_ sampleBuffer: CMSampleBuffer)
    func screenCaptureDidOutputSystemAudio(_ sampleBuffer: CMSampleBuffer)
    func screenCaptureDidStop(with error: Error)
}

/// ScreenCaptureKit으로 화면(+시스템 오디오)을 캡처한다.
final class ScreenCaptureManager: NSObject, SCStreamOutput, SCStreamDelegate {
    weak var delegate: ScreenCaptureManagerDelegate?

    private var stream: SCStream?
    private var streamConfig: SCStreamConfiguration?
    private let videoQueue = DispatchQueue(label: "recordo.capture.video")
    private let audioQueue = DispatchQueue(label: "recordo.capture.audio")

    func start(config: RecordingConfig,
               excludingBundleID: String,
               includeWindowIDs: [CGWindowID]) async throws {

        let content = try await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: false)

        guard let display = content.displays.first(where: { $0.displayID == config.displayID })
                ?? content.displays.first else {
            throw RecorderError.noDisplay
        }

        let filter = makeFilter(display: display,
                                content: content,
                                excludingBundleID: excludingBundleID,
                                includeWindowIDs: includeWindowIDs)

        let cfg = SCStreamConfiguration()
        cfg.width = config.pixelWidth
        cfg.height = config.pixelHeight
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(config.frameRate))
        cfg.queueDepth = 8
        cfg.showsCursor = config.showCursorInRecording
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.colorSpaceName = CGColorSpace.sRGB

        // 영역 모드면 그 영역, 전체화면이면 디스플레이 전체를 sourceRect로 설정
        let base: CGRect
        if config.mode == .region, let region = config.region {
            base = region
        } else {
            base = CGRect(x: 0, y: 0, width: CGFloat(display.width), height: CGFloat(display.height))
        }
        cfg.sourceRect = base   // 영역 모드면 해당 영역만, 전체면 디스플레이 전체

        if config.captureSystemAudio {
            cfg.capturesAudio = true
            cfg.sampleRate = 48_000
            cfg.channelCount = 2
            cfg.excludesCurrentProcessAudio = true   // 자기 앱 소리는 캡처 제외
        }

        let stream = SCStream(filter: filter, configuration: cfg, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        if config.captureSystemAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        }
        try await stream.startCapture()
        self.stream = stream
        self.streamConfig = cfg
    }

    /// 녹화 중 실제 시스템 커서 표시 여부를 실시간 변경 (커서 모양을 기본↔커스텀 전환 시).
    func updateShowsCursor(_ show: Bool) {
        guard let stream, let cfg = streamConfig, cfg.showsCursor != show else { return }
        cfg.showsCursor = show
        stream.updateConfiguration(cfg) { _ in }
    }

    private func makeFilter(display: SCDisplay,
                            content: SCShareableContent,
                            excludingBundleID: String,
                            includeWindowIDs: [CGWindowID]) -> SCContentFilter {
        let ourApps = content.applications.filter { $0.bundleIdentifier == excludingBundleID }
        let idSet = Set(includeWindowIDs)
        let includedWindows = content.windows.filter { idSet.contains($0.windowID) }

        // 우리 앱(제어판 등)은 녹화에서 제외하되, 오버레이·카메라 버블 창은 예외로 포함시켜
        // 커서/클릭 효과와 발표자 모습이 녹화에 찍히도록 한다.
        if !ourApps.isEmpty {
            return SCContentFilter(display: display,
                                   excludingApplications: ourApps,
                                   exceptingWindows: includedWindows)
        }
        return SCContentFilter(display: display, excludingWindows: [])
    }

    func stop() async {
        guard let stream else { return }
        try? await stream.stopCapture()
        self.stream = nil
        self.streamConfig = nil
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream,
                didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        switch type {
        case .screen:
            guard sampleBuffer.isValid else { return }
            // 화면 변화가 없는 idle 프레임은 건너뛴다.
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                  let info = attachments.first,
                  let raw = info[.status] as? Int,
                  let status = SCFrameStatus(rawValue: raw),
                  status == .complete else { return }
            delegate?.screenCaptureDidOutputVideo(sampleBuffer)
        case .audio:
            delegate?.screenCaptureDidOutputSystemAudio(sampleBuffer)
        case .microphone:
            break
        @unknown default:
            break
        }
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        delegate?.screenCaptureDidStop(with: error)
    }
}
