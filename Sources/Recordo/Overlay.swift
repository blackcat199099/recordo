import AppKit
import QuartzCore

/// 화면 위에 떠 있는 투명·클릭통과 창. 커스텀 커서·클릭 강조를 그린다.
/// 녹화 중에도 update(config:)로 실시간 반영. (모든 메서드는 메인 스레드에서만 호출된다)
final class OverlayController {
    private var window: NSWindow?
    private var view: OverlayView?
    private var timer: Timer?
    private var overlayConfig: OverlayConfig?
    private var lastPressedMask = 0

    @discardableResult
    func show(config: RecordingConfig) -> CGWindowID? {
        hide()

        guard let screen = DisplayUtil.screen(for: config.displayID) ?? NSScreen.main else {
            return nil
        }

        let view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.config = config.overlay
        self.overlayConfig = config.overlay

        // .nonactivatingPanel 패널이라야 Recordo를 활성화하지 않고도 다른 앱의
        // 네이티브 전체화면 위에 떠 있을 수 있다(일반 NSWindow는 전체화면 위로
        // 합성되지 않아 커서·클릭 효과가 사라졌다).
        let window = NSPanel(contentRect: screen.frame,
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered,
                             defer: false)
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        // 커서·클릭 효과 오버레이도 다른 앱의 네이티브 전체화면 위에 떠 있어야 한다.
        // CGShieldingWindowLevel()은 전체화면 Space 위로 합성되지 않아 가려지므로
        // .screenSaver(1000)를 쓴다(.canJoinAllSpaces와 함께 전체화면 위에도 표시).
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = view
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()

        self.window = window
        self.view = view
        self.lastPressedMask = 0

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        self.timer = t
        return CGWindowID(window.windowNumber)
    }

    func update(config: OverlayConfig) {
        overlayConfig = config
        view?.config = config
        view?.needsDisplay = true
    }

    private func tick() {
        guard let window, let view else { return }
        let global = NSEvent.mouseLocation
        let local = window.convertPoint(fromScreen: global)
        view.updateCursor(point: local)

        let pressed = NSEvent.pressedMouseButtons
        let newLeftPress = (pressed & 1) != 0 && (lastPressedMask & 1) == 0
        lastPressedMask = pressed

        // 클릭 물결
        view.handlePress(newLeftPress: newLeftPress, at: local)
        view.advance()
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        overlayConfig = nil
        window?.orderOut(nil)
        window = nil
        view = nil
    }
}

/// 실제 그리기 담당 뷰.
final class OverlayView: NSView {
    var config: OverlayConfig?

    private var cursorPoint: CGPoint = .zero
    private var hasCursor = false
    private var ripples: [Pulse] = []

    private struct Pulse {
        var point: CGPoint
        var birth: CFTimeInterval
    }
    private let rippleDuration: CFTimeInterval = 0.55
    private let rippleMaxRadius: CGFloat = 46

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil } // 클릭 통과

    func updateCursor(point: CGPoint) {
        cursorPoint = point
        hasCursor = NSPointInRect(point, bounds)
    }

    func handlePress(newLeftPress: Bool, at point: CGPoint) {
        guard let config, config.clickHighlight, newLeftPress, NSPointInRect(point, bounds) else { return }
        ripples.append(Pulse(point: point, birth: CACurrentMediaTime()))
    }

    func advance() {
        let now = CACurrentMediaTime()
        ripples.removeAll { now - $0.birth > rippleDuration }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let config else { return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let now = CACurrentMediaTime()

        // 클릭 물결
        if config.clickHighlight {
            for r in ripples {
                let t = CGFloat((now - r.birth) / rippleDuration)
                let radius = rippleMaxRadius * easeOut(t)
                let alpha = (1 - t) * 0.55
                ctx.setStrokeColor(config.clickColor.withAlphaComponent(alpha).cgColor)
                ctx.setLineWidth(3)
                ctx.strokeEllipse(in: CGRect(x: r.point.x - radius, y: r.point.y - radius,
                                             width: radius * 2, height: radius * 2))
                let inner = radius * 0.55
                ctx.setFillColor(config.clickColor.withAlphaComponent(alpha * 0.35).cgColor)
                ctx.fillEllipse(in: CGRect(x: r.point.x - inner, y: r.point.y - inner,
                                           width: inner * 2, height: inner * 2))
            }
        }

        guard hasCursor else { return }
        let p = cursorPoint

        if config.cursorHalo {
            let haloR = 22 * config.cursorSize
            ctx.setFillColor(config.cursorHaloColor.withAlphaComponent(0.30).cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - haloR, y: p.y - haloR, width: haloR * 2, height: haloR * 2))
        }

        switch config.cursorShape {
        case .system:
            break
        case .dot:
            let r = 8 * config.cursorSize
            ctx.setFillColor(config.cursorColor.cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(2)
            ctx.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        case .ring:
            let r = 11 * config.cursorSize
            ctx.setStrokeColor(config.cursorColor.cgColor)
            ctx.setLineWidth(3.5)
            ctx.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            let dotR: CGFloat = 2.0 * config.cursorSize
            ctx.setFillColor(config.cursorColor.cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - dotR, y: p.y - dotR, width: dotR * 2, height: dotR * 2))
        }
    }

    private func easeOut(_ t: CGFloat) -> CGFloat {
        let c = max(0, min(1, t))
        return 1 - pow(1 - c, 3)
    }
}
