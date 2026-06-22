import AppKit
import AVFoundation
import QuartzCore

// MARK: - 카메라 버블 설정 값

enum CameraShape: String, CaseIterable, Identifiable {
    case circle, rounded
    var id: String { rawValue }
    var title: String { self == .circle ? "원형" : "둥근 사각형" }
}

enum CameraSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: return "작게"
        case .medium: return "보통"
        case .large: return "크게"
        }
    }
    var height: CGFloat {
        switch self {
        case .small: return 120
        case .medium: return 170
        case .large: return 220
        }
    }
}

struct CameraDeviceInfo: Identifiable, Hashable {
    let id: String
    let name: String
}

enum CameraCorner: String, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .topLeft: return "↖"
        case .topRight: return "↗"
        case .bottomLeft: return "↙"
        case .bottomRight: return "↘"
        }
    }
}

/// 화면 위에 떠 있는 라이브 카메라 버블. 항상 최상단을 유지하고, 클릭하면 작게 접힌다.
/// ScreenCaptureKit이 이 창을 합성해 녹화에 담는다. (메인 스레드에서만 호출)
final class CameraController: NSObject {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "recordo.camera.session")
    private var window: CameraWindow?
    private var hostView: CameraDragView?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var iconView: NSImageView?
    private var activationObserver: NSObjectProtocol?

    private(set) var shape: CameraShape = .circle
    private(set) var size: CameraSize = .medium
    private(set) var corner: CameraCorner = .bottomRight
    private var deviceID: String?
    private var collapsed = false

    var isVisible: Bool { window != nil }
    var currentWindowID: CGWindowID? { window.map { CGWindowID($0.windowNumber) } }

    static func availableCameras() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external]
        types.append(.continuityCamera)
        types.append(.deskViewCamera)
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: types, mediaType: .video, position: .unspecified)
        return discovery.devices
    }

    static func deviceInfos() -> [CameraDeviceInfo] {
        availableCameras().map { CameraDeviceInfo(id: $0.uniqueID, name: $0.localizedName) }
    }

    // MARK: 표시 / 숨김

    func show(shape: CameraShape, size: CameraSize, corner: CameraCorner, deviceID: String?) {
        self.shape = shape
        self.size = size
        self.corner = corner
        self.deviceID = deviceID
        self.collapsed = false

        buildWindowIfNeeded()
        configureSession(deviceID: deviceID)
        applyLayout(reposition: true)

        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async { self.applyMirror() }
        }
        window?.orderFrontRegardless()
    }

    func hide() {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
        }
        window?.orderOut(nil)
        window = nil
        hostView = nil
        previewLayer = nil
        iconView = nil
    }

    func updateAppearance(shape: CameraShape, size: CameraSize, corner: CameraCorner) {
        self.shape = shape
        self.size = size
        self.corner = corner
        guard isVisible else { return }
        applyLayout(reposition: true)
    }

    func changeDevice(id: String?) {
        self.deviceID = id
        guard isVisible else { return }
        configureSession(deviceID: id)
        applyLayout(reposition: false)
        sessionQueue.async { [weak self] in
            DispatchQueue.main.async { self?.applyMirror() }
        }
    }

    private func toggleCollapsed() {
        collapsed.toggle()
        applyLayout(reposition: false)
        window?.orderFrontRegardless()
    }

    // MARK: 내부

    private func buildWindowIfNeeded() {
        guard window == nil else { return }

        let view = CameraDragView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        view.wantsLayer = true
        view.onClick = { [weak self] in self?.toggleCollapsed() }
        let container = view.layer!
        container.masksToBounds = true
        container.backgroundColor = NSColor.black.cgColor
        container.borderWidth = 3
        container.borderColor = NSColor.white.withAlphaComponent(0.92).cgColor

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        container.addSublayer(preview)
        self.previewLayer = preview

        let icon = NSImageView()
        icon.imageScaling = .scaleProportionallyUpOrDown
        let symbol = NSImage(systemSymbolName: "video.fill", accessibilityDescription: "카메라 보이기")?
            .withSymbolConfiguration(.init(pointSize: 20, weight: .semibold))
        icon.image = symbol
        icon.contentTintColor = .white
        icon.isHidden = true
        view.addSubview(icon)
        self.iconView = icon

        self.hostView = view

        // .nonactivatingPanel 패널이라야 Recordo를 활성화(=다른 앱 전체화면에서
        // 빠져나오게)하지 않고도 다른 앱의 네이티브 전체화면 위에 떠 있을 수 있다.
        let win = CameraWindow(contentRect: view.frame,
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered,
                               defer: false)
        win.isFloatingPanel = true
        win.hidesOnDeactivate = false   // 다른 앱이 활성화돼도 숨지 않게(녹화 중엔 늘 백그라운드)
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        // 다른 앱(크롬 등)의 네이티브 전체화면 Space 위에도 떠 있어야 한다.
        // CGShieldingWindowLevel()은 너무 높고 특수해서 전체화면 위로 합성되지 않아
        // 전체화면 앱에 가려진다(얼굴 버블이 사라지는 원인). .screenSaver(1000)는
        // 충분히 높으면서 .canJoinAllSpaces와 함께 전체화면 위로도 합성된다.
        win.level = .screenSaver
        win.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        win.isMovableByWindowBackground = false   // 드래그/클릭은 뷰에서 직접 처리
        win.contentView = view
        self.window = win

        // 다른 앱(크롬 등)이 활성화돼도 항상 위로 다시 올린다.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.window?.orderFrontRegardless()
        }
    }

    private func configureSession(deviceID: String?) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .high
            for input in self.session.inputs { self.session.removeInput(input) }
            if let device = self.chooseDevice(deviceID),
               let input = try? AVCaptureDeviceInput(device: device),
               self.session.canAddInput(input) {
                self.session.addInput(input)
            }
            self.session.commitConfiguration()
        }
    }

    private func chooseDevice(_ id: String?) -> AVCaptureDevice? {
        if let id, let match = Self.availableCameras().first(where: { $0.uniqueID == id }) {
            return match
        }
        return AVCaptureDevice.default(for: .video) ?? Self.availableCameras().first
    }

    private func applyLayout(reposition: Bool) {
        guard let window, let hostView, let previewLayer, let iconView else { return }

        let targetSize: NSSize
        if collapsed {
            targetSize = NSSize(width: 52, height: 52)
        } else {
            let h = size.height
            let w = shape == .circle ? h : h * 1.45
            targetSize = NSSize(width: w, height: h)
        }

        if reposition, let screen = NSScreen.main {
            window.setFrame(cornerFrame(width: targetSize.width, height: targetSize.height, screen: screen), display: true)
        } else {
            resizeKeepingCenter(to: targetSize)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = hostView.bounds
        previewLayer.isHidden = collapsed
        iconView.frame = hostView.bounds
        iconView.isHidden = !collapsed
        let w = hostView.bounds.width, h = hostView.bounds.height
        hostView.layer?.cornerRadius = collapsed ? min(w, h) / 2 : (shape == .circle ? min(w, h) / 2 : 22)
        hostView.layer?.backgroundColor = (collapsed ? NSColor.black.withAlphaComponent(0.78) : NSColor.black).cgColor
        CATransaction.commit()
    }

    private func resizeKeepingCenter(to size: NSSize) {
        guard let window else { return }
        let f = window.frame
        let center = CGPoint(x: f.midX, y: f.midY)
        var newFrame = NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                              width: size.width, height: size.height)
        if let screen = window.screen ?? NSScreen.main {
            let area = screen.visibleFrame
            newFrame.origin.x = min(max(newFrame.minX, area.minX), area.maxX - size.width)
            newFrame.origin.y = min(max(newFrame.minY, area.minY), area.maxY - size.height)
        }
        window.setFrame(newFrame, display: true)
    }

    private func cornerFrame(width w: CGFloat, height h: CGFloat, screen: NSScreen) -> NSRect {
        let area = screen.visibleFrame
        let margin: CGFloat = 28
        let left = area.minX + margin
        let right = area.maxX - w - margin
        let bottom = area.minY + margin
        let top = area.maxY - h - margin
        switch corner {
        case .topLeft:     return NSRect(x: left,  y: top,    width: w, height: h)
        case .topRight:    return NSRect(x: right, y: top,    width: w, height: h)
        case .bottomLeft:  return NSRect(x: left,  y: bottom, width: w, height: h)
        case .bottomRight: return NSRect(x: right, y: bottom, width: w, height: h)
        }
    }

    private func applyMirror() {
        guard let connection = previewLayer?.connection else { return }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }
}

private final class CameraWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// 드래그로 이동, (드래그 없는) 클릭으로 접기/펼치기.
private final class CameraDragView: NSView {
    var onClick: (() -> Void)?
    private var downLocation: NSPoint = .zero
    private var windowOriginAtDown: NSPoint = .zero
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downLocation = NSEvent.mouseLocation
        windowOriginAtDown = window?.frame.origin ?? .zero
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        let dx = now.x - downLocation.x
        let dy = now.y - downLocation.y
        if abs(dx) > 3 || abs(dy) > 3 { dragged = true }
        window?.setFrameOrigin(NSPoint(x: windowOriginAtDown.x + dx, y: windowOriginAtDown.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if !dragged { onClick?() }
    }
}
