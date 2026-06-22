import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import ScreenCaptureKit

/// 권한/GUI 없이 인코딩·일시정지·오디오 믹싱·실제 캡처·영역 크롭을 검증하는 자가 테스트.
/// 실행: `swift run Recordo --selftest`
enum SelfTest {
    static func run() {
        print("=== Recordo 자가 검증 시작 ===")
        DispatchQueue.global().async {
            runEncodeTest()
            if CGPreflightScreenCaptureAccess() {
                doCapture(label: "capture_fullscreen", region: nil, mic: false, sysAudio: false, seconds: 2.0)
                doCapture(label: "capture_region", region: CGRect(x: 200, y: 200, width: 400, height: 300),
                          mic: false, sysAudio: false, seconds: 1.5)
                doCapture(label: "capture_audio", region: nil,
                          mic: micAuthorized(), sysAudio: true, seconds: 2.0, playSound: true)
            } else {
                print("⏭️  [capture] 이 테스트 바이너리에 화면 기록 권한 없음 — 실제 캡처 검증 건너뜀")
            }
            print("=== 자가 검증 종료 ===")
            exit(0)
        }
        CFRunLoopRun()
    }

    private static let dummyOverlay = OverlayConfig(
        enabled: false, cursorShape: .system, cursorColor: .white, cursorSize: 1,
        cursorHalo: false, cursorHaloColor: .white, clickHighlight: false, clickColor: .white)

    private static func micAuthorized() -> Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    // MARK: 1) 합성 인코딩 + 일시정지 + 오디오 믹싱

    private static func runEncodeTest() {
        let w = 640, h = 360, fps: Int32 = 30
        let url = outputFolder().appendingPathComponent("selftest_encode.mp4")
        let config = RecordingConfig(mode: .fullScreen, displayID: CGMainDisplayID(), region: nil,
                                     pixelWidth: w, pixelHeight: h, frameRate: Int(fps),
                                     captureMic: true, captureSystemAudio: true,
                                     showCursorInRecording: true, outputURL: url,
                                     overlay: dummyOverlay, cameraWindowID: nil)
        guard let writer = try? MovieWriter(config: config) else {
            print("❌ [encode] MovieWriter 생성 실패"); return
        }
        writer.start()

        let mixer = AudioMixer()
        mixer.configure(captureSystem: true, captureMic: true)
        mixer.onMixed = { writer.appendAudio($0) }

        let clock = CMClockGetHostTimeClock()
        func now() -> CMTime { CMClockGetTime(clock) }

        func feed(seconds: Double, vIndexStart: Int) -> Int {
            var vIndex = vIndexStart
            let start = Date()
            while Date().timeIntervalSince(start) < seconds {
                let t = now()
                if let pb = makePixelBuffer(width: w, height: h, frameIndex: vIndex),
                   let sb = makeVideoSample(pixelBuffer: pb, pts: t, fps: fps) {
                    writer.appendVideo(sb)
                }
                if let sys = makeAudioSample(frames: 960, pts: t, freq: 440) { mixer.ingest(.system, sys) }
                if let mic = makeAudioSample(frames: 960, pts: t, freq: 880) { mixer.ingest(.mic, mic) }
                vIndex += 1
                Thread.sleep(forTimeInterval: 0.02)
            }
            return vIndex
        }

        let i1 = feed(seconds: 1.0, vIndexStart: 0)
        writer.pause(); mixer.paused = true
        Thread.sleep(forTimeInterval: 0.6)
        mixer.clearSecondaryBuffer(); mixer.paused = false
        writer.resume()
        _ = feed(seconds: 1.0, vIndexStart: i1)

        let sem = DispatchSemaphore(value: 0)
        var saved: URL?
        writer.finish { u in saved = u; sem.signal() }
        _ = sem.wait(timeout: .now() + 15)

        if let saved, FileManager.default.fileExists(atPath: saved.path) {
            print("✅ [encode] 저장됨 (\(fileSize(saved)) bytes) — 활성 2.0초 + 일시정지 0.6초, 결과는 ~2.0초여야 함")
        } else {
            print("❌ [encode] 저장 실패")
        }
    }

    // MARK: 2) 실제 화면 캡처 (전체 / 영역 / 오디오)

    private static func doCapture(label: String, region: CGRect?, mic: Bool, sysAudio: Bool,
                                  seconds: Double, playSound: Bool = false) {
        let displayID = CGMainDisplayID()
        let (pw, ph) = DisplayUtil.pixelSize(displayID: displayID, region: region)
        let url = outputFolder().appendingPathComponent("selftest_\(label).mp4")
        let config = RecordingConfig(mode: region == nil ? .fullScreen : .region,
                                     displayID: displayID, region: region,
                                     pixelWidth: pw, pixelHeight: ph, frameRate: 30,
                                     captureMic: mic, captureSystemAudio: sysAudio,
                                     showCursorInRecording: true, outputURL: url,
                                     overlay: dummyOverlay, cameraWindowID: nil)

        guard let writer = try? MovieWriter(config: config) else { print("❌ [\(label)] writer 실패"); return }
        writer.start()

        let mixer = AudioMixer()
        if mic || sysAudio {
            mixer.configure(captureSystem: sysAudio, captureMic: mic)
            mixer.onMixed = { writer.appendAudio($0) }
        }
        let sink = CaptureSink(writer: writer, mixer: sysAudio ? mixer : nil)
        let manager = ScreenCaptureManager()
        manager.delegate = sink

        var micCap: MicrophoneCapture?
        if mic {
            let m = MicrophoneCapture()
            m.onSample = { mixer.ingest(.mic, $0) }
            try? m.start()
            micCap = m
        }

        let s1 = DispatchSemaphore(value: 0)
        Task {
            do { try await manager.start(config: config, excludingBundleID: "", includeWindowIDs: []) }
            catch { print("❌ [\(label)] 시작 실패: \(error.localizedDescription)") }
            s1.signal()
        }
        _ = s1.wait(timeout: .now() + 10)

        if playSound { startBeeps() }
        Thread.sleep(forTimeInterval: seconds)
        micCap?.stop()

        let s2 = DispatchSemaphore(value: 0)
        Task {
            await manager.stop()
            writer.finish { u in
                if let u, FileManager.default.fileExists(atPath: u.path) {
                    let extra = sysAudio || mic ? ", 오디오 \(sink.audioCount)버퍼" : ""
                    print("✅ [\(label)] 저장됨 (\(fileSize(u)) bytes, 영상 \(sink.frameCount)프레임\(extra)) 목표 \(pw)x\(ph)")
                } else {
                    print("❌ [\(label)] 저장 실패")
                }
                s2.signal()
            }
        }
        _ = s2.wait(timeout: .now() + 15)
    }

    private static func startBeeps() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", "for i in 1 2 3 4; do afplay /System/Library/Sounds/Ping.aiff; done"]
        try? p.run()
    }

    // MARK: 헬퍼

    private static func outputFolder() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        let folder = movies.appendingPathComponent("Recordo", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func fileSize(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
    }

    private static func makePixelBuffer(width: Int, height: Int, frameIndex: Int) -> CVPixelBuffer? {
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        var pb: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                  kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb) == kCVReturnSuccess,
              let buffer = pb else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            let bpr = CVPixelBufferGetBytesPerRow(buffer)
            let ptr = base.assumingMemoryBound(to: UInt8.self)
            let v = UInt8((frameIndex * 7) % 256)
            for row in 0..<height {
                let rowPtr = ptr + row * bpr
                for col in 0..<width {
                    let p = rowPtr + col * 4
                    p[0] = v; p[1] = UInt8(col % 256); p[2] = UInt8(row % 256); p[3] = 255
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }

    private static func makeVideoSample(pixelBuffer: CVPixelBuffer, pts: CMTime, fps: Int32) -> CMSampleBuffer? {
        var fmt: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                                                           imageBuffer: pixelBuffer,
                                                           formatDescriptionOut: &fmt) == noErr,
              let format = fmt else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: fps),
                                        presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer,
                                           dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                                           formatDescription: format, sampleTiming: &timing,
                                           sampleBufferOut: &sb)
        return sb
    }

    private static let canonical = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                                 sampleRate: 48_000, channels: 2, interleaved: true)!

    private static func makeAudioSample(frames: Int, pts: CMTime, freq: Double) -> CMSampleBuffer? {
        var samples = [Float](repeating: 0, count: frames * 2)
        let sr = 48_000.0
        for i in 0..<frames {
            let v = Float(sin(2.0 * Double.pi * freq * Double(i) / sr)) * 0.2
            samples[i * 2] = v; samples[i * 2 + 1] = v
        }
        var asbd = canonical.streamDescription.pointee
        var fmt: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd,
                                             layoutSize: 0, layout: nil, magicCookieSize: 0,
                                             magicCookie: nil, extensions: nil,
                                             formatDescriptionOut: &fmt) == noErr,
              let format = fmt else { return nil }
        let dataSize = frames * Int(asbd.mBytesPerFrame)
        var bb: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
                                                 blockLength: dataSize, blockAllocator: kCFAllocatorDefault,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: dataSize,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &bb) == kCMBlockBufferNoErr,
              let block = bb else { return nil }
        _ = samples.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block,
                                          offsetIntoDestination: 0, dataLength: dataSize)
        }
        var sb: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block,
                                                            formatDescription: format, sampleCount: frames,
                                                            presentationTimeStamp: pts, packetDescriptions: nil,
                                                            sampleBufferOut: &sb)
        return sb
    }
}

private final class CaptureSink: ScreenCaptureManagerDelegate {
    let writer: MovieWriter
    let mixer: AudioMixer?
    var frameCount = 0
    var audioCount = 0
    init(writer: MovieWriter, mixer: AudioMixer?) { self.writer = writer; self.mixer = mixer }
    func screenCaptureDidOutputVideo(_ sampleBuffer: CMSampleBuffer) {
        frameCount += 1
        writer.appendVideo(sampleBuffer)
    }
    func screenCaptureDidOutputSystemAudio(_ sampleBuffer: CMSampleBuffer) {
        audioCount += 1
        mixer?.ingest(.system, sampleBuffer)
    }
    func screenCaptureDidStop(with error: Error) {}
}
