import SwiftUI
import AppKit
import Combine

@MainActor
final class AppState: ObservableObject {
    // MARK: 설정 (UserDefaults에 저장)
    @Published var captureMode: CaptureMode { didSet { save("captureMode", captureMode.rawValue) } }
    @Published var captureMicrophone: Bool { didSet { save("mic", captureMicrophone) } }
    @Published var captureSystemAudio: Bool { didSet { save("sysAudio", captureSystemAudio) } }
    @Published var frameRate: Int { didSet { save("fps", frameRate) } }

    @Published var cursorShape: CursorShape {
        didSet { save("cursorShape", cursorShape.rawValue); liveUpdateCursorVisibility(); liveUpdateOverlay() }
    }
    @Published var cursorColor: Palette { didSet { save("cursorColor", cursorColor.rawValue); liveUpdateOverlay() } }
    @Published var cursorSize: Double { didSet { save("cursorSize", cursorSize); liveUpdateOverlay() } }
    @Published var cursorHalo: Bool { didSet { save("cursorHalo", cursorHalo); liveUpdateOverlay() } }
    @Published var clickHighlight: Bool { didSet { save("click", clickHighlight); liveUpdateOverlay() } }
    @Published var clickColor: Palette { didSet { save("clickColor", clickColor.rawValue); liveUpdateOverlay() } }

    // 카메라(발표자 모습)
    @Published var captureCamera: Bool {
        didSet { save("camera", captureCamera); Task { await syncCamera() } }
    }
    @Published var cameraShape: CameraShape {
        didSet { save("cameraShape", cameraShape.rawValue); applyCameraAppearance() }
    }
    @Published var cameraSize: CameraSize {
        didSet { save("cameraSize", cameraSize.rawValue); applyCameraAppearance() }
    }
    @Published var cameraCorner: CameraCorner {
        didSet { save("cameraCorner", cameraCorner.rawValue); applyCameraAppearance() }
    }
    @Published var cameraDeviceID: String? {
        didSet { save("cameraDevice", cameraDeviceID ?? ""); cameraController.changeDevice(id: cameraDeviceID) }
    }
    @Published var cameraDevices: [CameraDeviceInfo] = []

    // 저장 위치
    @Published var saveFolderPath: String { didSet { save("saveFolder", saveFolderPath) } }

    // MARK: 런타임 상태
    @Published var status: RecordingStatus = .idle
    @Published var elapsed: TimeInterval = 0
    @Published var lastError: String?
    @Published var lastOutputURL: URL?
    @Published var isPreparing = false

    private let recorder = RecorderController()
    private let cameraController = CameraController()
    private var timer: Timer?
    private let defaults = UserDefaults.standard
    private var activeScopedURL: URL?   // 샌드박스: 녹화 동안 접근 권한을 유지할 폴더

    init() {
        let d = UserDefaults.standard
        captureMode = CaptureMode(rawValue: d.string(forKey: "captureMode") ?? "") ?? .fullScreen
        captureMicrophone = d.object(forKey: "mic") as? Bool ?? true
        captureSystemAudio = d.object(forKey: "sysAudio") as? Bool ?? true
        frameRate = d.object(forKey: "fps") as? Int ?? 60
        cursorShape = CursorShape(rawValue: d.string(forKey: "cursorShape") ?? "") ?? .system
        cursorColor = Palette(rawValue: d.string(forKey: "cursorColor") ?? "") ?? .yellow
        cursorSize = d.object(forKey: "cursorSize") as? Double ?? 1.0
        cursorHalo = d.object(forKey: "cursorHalo") as? Bool ?? false
        clickHighlight = d.object(forKey: "click") as? Bool ?? true
        clickColor = Palette(rawValue: d.string(forKey: "clickColor") ?? "") ?? .blue

        captureCamera = d.object(forKey: "camera") as? Bool ?? false
        cameraShape = CameraShape(rawValue: d.string(forKey: "cameraShape") ?? "") ?? .circle
        cameraSize = CameraSize(rawValue: d.string(forKey: "cameraSize") ?? "") ?? .medium
        cameraCorner = CameraCorner(rawValue: d.string(forKey: "cameraCorner") ?? "") ?? .bottomRight
        let savedDevice = d.string(forKey: "cameraDevice") ?? ""
        cameraDeviceID = savedDevice.isEmpty ? nil : savedDevice

        let savedFolder = d.string(forKey: "saveFolder") ?? ""
        saveFolderPath = savedFolder.isEmpty ? AppState.defaultFolder().path : savedFolder

        recorder.onError = { [weak self] error in
            Task { @MainActor in self?.handleError(error) }
        }
        recorder.onFinish = { [weak self] url in
            Task { @MainActor in self?.handleFinish(url) }
        }

        cameraDevices = CameraController.deviceInfos()
    }

    private func save(_ key: String, _ value: Any) {
        defaults.set(value, forKey: key)
    }

    // MARK: 카메라 버블

    func refreshCameraDevices() {
        cameraDevices = CameraController.deviceInfos()
    }

    private func applyCameraAppearance() {
        cameraController.updateAppearance(shape: cameraShape, size: cameraSize, corner: cameraCorner)
    }

    private func syncCamera() async {
        if captureCamera {
            refreshCameraDevices()
            if !cameraController.isVisible {
                if await Permissions.ensureCamera() {
                    cameraController.show(shape: cameraShape, size: cameraSize,
                                          corner: cameraCorner, deviceID: cameraDeviceID)
                } else {
                    captureCamera = false
                    lastError = "카메라 권한이 없어 카메라를 켤 수 없습니다. (시스템 설정 → 개인정보 보호 및 보안 → 카메라)"
                }
            }
        } else {
            cameraController.hide()
        }
    }

    // MARK: 표시용

    var elapsedString: String {
        let total = Int(elapsed)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    var isRecording: Bool { status == .recording || status == .paused }

    // MARK: 오버레이 설정 (마우스 커서·클릭)

    func currentOverlayConfig() -> OverlayConfig {
        OverlayConfig(
            enabled: true,
            cursorShape: cursorShape,
            cursorColor: cursorColor.nsColor,
            cursorSize: CGFloat(cursorSize),
            cursorHalo: cursorHalo,
            cursorHaloColor: cursorColor.nsColor,
            clickHighlight: clickHighlight,
            clickColor: clickColor.nsColor)
    }

    /// 녹화 중이면 오버레이에 즉시 반영
    private func liveUpdateOverlay() {
        guard isRecording else { return }
        recorder.updateOverlay(currentOverlayConfig())
    }

    private func liveUpdateCursorVisibility() {
        guard isRecording else { return }
        recorder.updateShowsCursor(cursorShape == .system)
    }

    var saveFolderDisplay: String {
        (saveFolderPath as NSString).abbreviatingWithTildeInPath
    }

    // MARK: 액션

    func startTapped() {
        guard status == .idle, !isPreparing else { return }
        lastError = nil
        lastOutputURL = nil
        isPreparing = true

        Task { @MainActor in
            defer { isPreparing = false }

            guard Permissions.ensureScreenRecording() else {
                lastError = RecorderError.screenPermissionDenied.errorDescription
                return
            }

            var micOn = captureMicrophone
            if micOn {
                let granted = await Permissions.ensureMicrophone()
                if !granted {
                    micOn = false
                    lastError = "마이크 권한이 없어 마이크 없이 녹화합니다. (시스템 설정 → 개인정보 보호 및 보안 → 마이크)"
                }
            }

            var region: CGRect? = nil
            var displayID = CGMainDisplayID()
            if captureMode == .region {
                guard let selection = await RegionSelector.present() else {
                    return // 사용자가 취소
                }
                region = selection.rect
                displayID = selection.displayID
            }

            // 카메라 버블 준비
            if captureCamera && !cameraController.isVisible {
                if await Permissions.ensureCamera() {
                    cameraController.show(shape: cameraShape, size: cameraSize,
                                          corner: cameraCorner, deviceID: cameraDeviceID)
                } else {
                    captureCamera = false
                    lastError = "카메라 권한이 없어 카메라 없이 녹화합니다. (시스템 설정 → 개인정보 보호 및 보안 → 카메라)"
                }
            }
            let cameraWindowID = cameraController.isVisible ? cameraController.currentWindowID : nil

            let (pw, ph) = DisplayUtil.pixelSize(displayID: displayID, region: region)
            let overlayConfig = currentOverlayConfig()

            let config = RecordingConfig(
                mode: captureMode,
                displayID: displayID,
                region: region,
                pixelWidth: pw,
                pixelHeight: ph,
                frameRate: frameRate,
                captureMic: micOn,
                captureSystemAudio: captureSystemAudio,
                showCursorInRecording: cursorShape == .system,
                outputURL: prepareOutputURL(),
                overlay: overlayConfig,
                cameraWindowID: cameraWindowID)

            do {
                try await recorder.start(config: config)
                status = .recording
                elapsed = 0
                startTimer()
            } catch {
                handleError(error)
            }
        }
    }

    func pauseTapped() {
        guard status == .recording else { return }
        recorder.pause()
        status = .paused
    }

    func resumeTapped() {
        guard status == .paused else { return }
        recorder.resume()
        status = .recording
    }

    func stopTapped() {
        guard isRecording else { return }
        stopTimer()
        status = .idle
        recorder.stop()
    }

    func revealLastOutput() {
        guard let url = lastOutputURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openLastOutput() {
        guard let url = lastOutputURL else { return }
        NSWorkspace.shared.open(url)
    }

    func openOutputFolder() {
        let folder = outputFolder()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    /// 저장 폴더를 사용자가 직접 선택
    func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "이 폴더에 저장"
        panel.message = "녹화 영상을 저장할 폴더를 선택하세요."
        panel.directoryURL = outputFolder()
        if panel.runModal() == .OK, let url = panel.url {
            saveFolderPath = url.path
            // 샌드박스에서 다음 실행에도 이 폴더를 쓸 수 있도록 보안 스코프 북마크 저장
            if let bookmark = try? url.bookmarkData(options: .withSecurityScope,
                                                    includingResourceValuesForKeys: nil, relativeTo: nil) {
                defaults.set(bookmark, forKey: "saveFolderBookmark")
            } else {
                defaults.removeObject(forKey: "saveFolderBookmark")
            }
        }
    }

    /// 녹화에 쓸 출력 파일 URL 준비 (샌드박스에서 보안 스코프 접근 시작 포함)
    private func prepareOutputURL() -> URL {
        let folder = resolveSaveFolder()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return folder.appendingPathComponent("Recordo-\(formatter.string(from: Date())).mp4")
    }

    private func resolveSaveFolder() -> URL {
        if let bookmark = defaults.data(forKey: "saveFolderBookmark") {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
                                  relativeTo: nil, bookmarkDataIsStale: &stale),
               url.startAccessingSecurityScopedResource() {
                activeScopedURL = url
                return url
            }
        }
        // 기본 위치(~/Movies/Recordo)는 movies 엔타이틀먼트로 접근 가능
        return URL(fileURLWithPath: saveFolderPath, isDirectory: true)
    }

    private func releaseScopedFolder() {
        if let url = activeScopedURL {
            url.stopAccessingSecurityScopedResource()
            activeScopedURL = nil
        }
    }

    // MARK: 내부

    private func handleFinish(_ url: URL?) {
        status = .idle
        stopTimer()
        releaseScopedFolder()
        if let url {
            lastOutputURL = url
        } else {
            lastError = "녹화 저장에 실패했습니다."
        }
    }

    private func handleError(_ error: Error) {
        status = .idle
        stopTimer()
        releaseScopedFolder()
        isPreparing = false
        lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.status == .recording else { return }
                self.elapsed += 0.1
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: 출력 경로

    static func defaultFolder() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        return movies.appendingPathComponent("Recordo", isDirectory: true)
    }

    func outputFolder() -> URL {
        URL(fileURLWithPath: saveFolderPath, isDirectory: true)
    }

    func makeOutputURL() -> URL {
        let folder = outputFolder()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "Recordo-\(formatter.string(from: Date())).mp4"
        return folder.appendingPathComponent(name)
    }
}
