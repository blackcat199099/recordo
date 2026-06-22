import Foundation
import AVFoundation
import CoreMedia

/// 시스템 소리 + 마이크를 실시간으로 하나의 스테레오 48kHz Float32 트랙으로 믹싱한다.
///
/// 전략: 둘 중 하나를 "기준(primary)" 소스로 삼아 그 버퍼가 도착할 때마다 출력을 만든다.
/// 나머지(secondary)는 FIFO에 모았다가 기준 버퍼 길이만큼 꺼내 더한다(없으면 무음).
/// 이렇게 하면 별도 타이머 없이 실제 장치 클럭에 맞춰 정확한 페이싱이 나온다.
final class AudioMixer {
    enum Source { case system, mic }

    var onMixed: ((CMSampleBuffer) -> Void)?
    var paused = false

    private let canonical = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 48_000,
        channels: 2,
        interleaved: true)!

    private var primary: Source = .system
    private var hasSecondary = false
    private var secondarySource: Source = .mic

    private let fifoLock = NSLock()
    private var secondaryFIFO: [Float] = []   // 인터리브 스테레오 (L,R,L,R,...)
    private let maxFIFOFrames = 48_000         // 1초 분량까지만 버퍼링

    private var systemConverter: AVAudioConverter?
    private var systemInputFormat: AVAudioFormat?
    private var micConverter: AVAudioConverter?
    private var micInputFormat: AVAudioFormat?

    func configure(captureSystem: Bool, captureMic: Bool) {
        if captureSystem && captureMic {
            primary = .system
            secondarySource = .mic
            hasSecondary = true
        } else if captureSystem {
            primary = .system
            hasSecondary = false
        } else if captureMic {
            primary = .mic
            hasSecondary = false
        }
        secondaryFIFO.removeAll(keepingCapacity: true)
    }

    func clearSecondaryBuffer() {
        fifoLock.lock(); defer { fifoLock.unlock() }
        secondaryFIFO.removeAll(keepingCapacity: true)
    }

    func ingest(_ source: Source, _ sampleBuffer: CMSampleBuffer) {
        guard !paused else { return }
        guard let floats = convert(sampleBuffer, source: source) else { return }

        if source == primary {
            var mixed = floats
            if hasSecondary {
                let needed = mixed.count
                let take = popSecondary(count: needed)
                let n = min(take.count, mixed.count)
                var i = 0
                while i < n {
                    mixed[i] += take[i]
                    i += 1
                }
            }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            emit(floats: mixed, pts: pts)
        } else if hasSecondary {
            pushSecondary(floats)
        }
    }

    // MARK: secondary FIFO

    private func pushSecondary(_ floats: [Float]) {
        fifoLock.lock(); defer { fifoLock.unlock() }
        secondaryFIFO.append(contentsOf: floats)
        let maxCount = maxFIFOFrames * 2
        if secondaryFIFO.count > maxCount {
            secondaryFIFO.removeFirst(secondaryFIFO.count - maxCount)
        }
    }

    private func popSecondary(count: Int) -> [Float] {
        fifoLock.lock(); defer { fifoLock.unlock() }
        if secondaryFIFO.isEmpty { return [] }
        let n = min(count, secondaryFIFO.count)
        let out = Array(secondaryFIFO[0..<n])
        secondaryFIFO.removeFirst(n)
        return out
    }

    // MARK: 변환 (임의 입력 포맷 → canonical)

    private func convert(_ sampleBuffer: CMSampleBuffer, source: Source) -> [Float]? {
        guard let fmtDesc = CMSampleBufferGetFormatDescription(sampleBuffer) else { return nil }
        let inFormat = AVAudioFormat(cmAudioFormatDescription: fmtDesc)
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0 else { return nil }

        guard let inBuffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        inBuffer.frameLength = AVAudioFrameCount(frames)
        let copyStatus = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer, at: 0, frameCount: Int32(frames), into: inBuffer.mutableAudioBufferList)
        guard copyStatus == noErr else { return nil }

        let converter = converterFor(inFormat, source: source)
        guard let converter else { return nil }

        let ratio = canonical.sampleRate / inFormat.sampleRate
        let outCap = AVAudioFrameCount(Double(frames) * ratio + 2048)
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: canonical, frameCapacity: outCap) else { return nil }

        var fed = false
        var convError: NSError?
        let status = converter.convert(to: outBuffer, error: &convError) { _, inputStatus in
            if fed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            fed = true
            inputStatus.pointee = .haveData
            return inBuffer
        }
        if status == .error || convError != nil { return nil }

        let outFrames = Int(outBuffer.frameLength)
        guard outFrames > 0,
              let data = outBuffer.audioBufferList.pointee.mBuffers.mData else { return nil }
        let ptr = data.assumingMemoryBound(to: Float.self)
        return Array(UnsafeBufferPointer(start: ptr, count: outFrames * 2))
    }

    private func converterFor(_ inFormat: AVAudioFormat, source: Source) -> AVAudioConverter? {
        switch source {
        case .system:
            if systemConverter == nil || systemInputFormat != inFormat {
                systemConverter = AVAudioConverter(from: inFormat, to: canonical)
                systemInputFormat = inFormat
            }
            return systemConverter
        case .mic:
            if micConverter == nil || micInputFormat != inFormat {
                micConverter = AVAudioConverter(from: inFormat, to: canonical)
                micInputFormat = inFormat
            }
            return micConverter
        }
    }

    // MARK: 출력 CMSampleBuffer 생성

    private func emit(floats: [Float], pts: CMTime) {
        let frames = floats.count / 2
        guard frames > 0 else { return }

        var asbd = canonical.streamDescription.pointee
        var formatDesc: CMAudioFormatDescription?
        let fdStatus = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc)
        guard fdStatus == noErr, let fmt = formatDesc else { return }

        let dataSize = frames * Int(asbd.mBytesPerFrame)
        var blockBuffer: CMBlockBuffer?
        let bbStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: dataSize,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: dataSize,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer)
        guard bbStatus == kCMBlockBufferNoErr, let bb = blockBuffer else { return }

        let copyStatus: OSStatus = floats.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: base, blockBuffer: bb,
                offsetIntoDestination: 0, dataLength: dataSize)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return }

        var sampleBuffer: CMSampleBuffer?
        let sbStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: bb,
            formatDescription: fmt,
            sampleCount: frames,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer)
        guard sbStatus == noErr, let sb = sampleBuffer else { return }

        onMixed?(sb)
    }
}
