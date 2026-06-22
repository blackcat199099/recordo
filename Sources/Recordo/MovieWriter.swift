import Foundation
import AVFoundation
import CoreMedia

/// AVAssetWriter 래퍼.
/// 모든 들어오는 샘플의 PTS를 "녹화 시작 시점 기준 + 일시정지 구간 제거" 타임라인으로 다시 찍어
/// 일시정지/재개 시에도 영상·오디오가 끊김 없이 이어지게 만든다.
final class MovieWriter {
    let url: URL

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput?

    private let lock = NSLock()
    private let hostClock = CMClockGetHostTimeClock()

    private var sessionStarted = false
    private var sessionStart = CMTime.zero
    private var pausedAccum = CMTime.zero
    private var pauseStart = CMTime.zero
    private var paused = false
    private var finished = false

    private var lastVideoPTS = CMTime.invalid
    private var lastAudioPTS = CMTime.invalid

    init(config: RecordingConfig) throws {
        self.url = config.outputURL
        try? FileManager.default.removeItem(at: config.outputURL)

        guard let writer = try? AVAssetWriter(outputURL: config.outputURL, fileType: .mp4) else {
            throw RecorderError.writerSetupFailed
        }
        self.writer = writer

        let bitrate = MovieWriter.bitrate(width: config.pixelWidth,
                                          height: config.pixelHeight,
                                          fps: config.frameRate)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: config.pixelWidth,
            AVVideoHeightKey: config.pixelHeight,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoMaxKeyFrameIntervalKey: config.frameRate * 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoAllowFrameReorderingKey: false
            ]
        ]
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true
        if writer.canAdd(videoInput) { writer.add(videoInput) }

        if config.hasAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000
            ]
            let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            ai.expectsMediaDataInRealTime = true
            if writer.canAdd(ai) { writer.add(ai) }
            audioInput = ai
        } else {
            audioInput = nil
        }
    }

    private static func bitrate(width: Int, height: Int, fps: Int) -> Int {
        let bpp = 0.11
        let raw = Double(width * height) * Double(fps) * bpp
        return min(40_000_000, max(2_000_000, Int(raw)))
    }

    func start() {
        lock.lock(); defer { lock.unlock() }
        writer.startWriting()
    }

    // MARK: 타임라인 보정

    private func ensureSession(_ pts: CMTime) {
        if !sessionStarted {
            sessionStart = pts
            writer.startSession(atSourceTime: .zero)
            sessionStarted = true
        }
    }

    private func adjusted(_ pts: CMTime) -> CMTime {
        CMTimeSubtract(CMTimeSubtract(pts, sessionStart), pausedAccum)
    }

    // MARK: 일시정지 / 재개

    func pause() {
        lock.lock(); defer { lock.unlock() }
        guard !paused else { return }
        paused = true
        pauseStart = CMClockGetTime(hostClock)
    }

    func resume() {
        lock.lock(); defer { lock.unlock() }
        guard paused else { return }
        let now = CMClockGetTime(hostClock)
        pausedAccum = CMTimeAdd(pausedAccum, CMTimeSubtract(now, pauseStart))
        paused = false
    }

    // MARK: 샘플 추가

    func appendVideo(_ sampleBuffer: CMSampleBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !finished, !paused, writer.status == .writing else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard pts.isValid else { return }
        ensureSession(pts)
        guard videoInput.isReadyForMoreMediaData else { return }
        let newPTS = adjusted(pts)
        guard newPTS >= .zero else { return }
        if lastVideoPTS.isValid && newPTS <= lastVideoPTS { return }
        if let retimed = Self.retime(sampleBuffer, to: newPTS) {
            videoInput.append(retimed)
            lastVideoPTS = newPTS
        }
    }

    func appendAudio(_ sampleBuffer: CMSampleBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !finished, !paused, let audioInput, writer.status == .writing else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard pts.isValid else { return }
        ensureSession(pts)
        guard audioInput.isReadyForMoreMediaData else { return }
        let newPTS = adjusted(pts)
        guard newPTS >= .zero else { return }
        if lastAudioPTS.isValid && newPTS < lastAudioPTS { return }
        if let retimed = Self.retime(sampleBuffer, to: newPTS) {
            audioInput.append(retimed)
            lastAudioPTS = newPTS
        }
    }

    /// 샘플버퍼의 PTS만 새 값으로 교체 (per-sample duration은 보존)
    private static func retime(_ sb: CMSampleBuffer, to pts: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: max(count, 1))
        if count > 0 {
            CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count)
        }
        for i in 0..<timings.count {
            timings[i].presentationTimeStamp = pts
            timings[i].decodeTimeStamp = .invalid
        }
        var out: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sb,
            sampleTimingEntryCount: timings.count,
            sampleTimingArray: &timings,
            sampleBufferOut: &out)
        return status == noErr ? out : nil
    }

    // MARK: 종료

    func finish(completion: @escaping (URL?) -> Void) {
        lock.lock()
        if finished {
            lock.unlock()
            DispatchQueue.main.async { completion(nil) }
            return
        }
        finished = true
        let canFinish = sessionStarted && writer.status == .writing
        videoInput.markAsFinished()
        audioInput?.markAsFinished()
        lock.unlock()

        if canFinish {
            // ⚠️ self를 '강하게' 캡처해야 finishWriting 완료 전에 해제되지 않는다.
            //    (이전 버전에서 weak self로 인해 조기 해제 → 파일 마무리 실패가 발생했음)
            writer.finishWriting {
                let ok = self.writer.status == .completed
                if !ok {
                    NSLog("Recordo finish 실패: \(String(describing: self.writer.error))")
                }
                let result: URL? = ok ? self.url : nil
                DispatchQueue.main.async { completion(result) }
            }
        } else {
            writer.cancelWriting()
            DispatchQueue.main.async { completion(nil) }
        }
    }
}
