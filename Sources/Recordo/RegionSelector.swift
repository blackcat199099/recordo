import AppKit

struct RegionSelection {
    var rect: CGRect                 // 디스플레이 기준 top-left 포인트 (sourceRect용)
    var displayID: CGDirectDisplayID
}

/// 화면을 어둡게 덮고 드래그로 녹화 영역을 고르게 한다. ESC = 취소.
@MainActor
final class RegionSelector {
    private static var current: RegionSelector?

    private var window: SelectorWindow?
    private var continuation: CheckedContinuation<RegionSelection?, Never>?

    static func present() async -> RegionSelection? {
        let selector = RegionSelector()
        current = selector
        let result = await withCheckedContinuation { (c: CheckedContinuation<RegionSelection?, Never>) in
            selector.continuation = c
            selector.show()
        }
        current = nil
        return result
    }

    private func show() {
        guard let screen = NSScreen.main else { finish(nil); return }

        let view = SelectorView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onComplete = { [weak self] viewRect in
            self?.handle(viewRect: viewRect, screen: screen)
        }
        view.onCancel = { [weak self] in
            self?.finish(nil)
        }

        let window = SelectorWindow(contentRect: screen.frame,
                                    styleMask: .borderless,
                                    backing: .buffered,
                                    defer: false)
        window.isOpaque = false
        window.backgroundColor = NSColor.black.withAlphaComponent(0.0001)
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    private func handle(viewRect: NSRect, screen: NSScreen) {
        guard viewRect.width >= 16, viewRect.height >= 16 else {
            finish(nil)
            return
        }
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value ?? CGMainDisplayID()

        // 뷰 좌표(좌하단) → 디스플레이 기준 top-left 포인트
        let localX = viewRect.minX
        let localYTop = screen.frame.height - viewRect.maxY
        let rect = CGRect(x: localX, y: localYTop, width: viewRect.width, height: viewRect.height)

        finish(RegionSelection(rect: rect, displayID: displayID))
    }

    private func finish(_ result: RegionSelection?) {
        window?.orderOut(nil)
        window = nil
        if let c = continuation {
            continuation = nil
            c.resume(returning: result)
        }
    }
}

private final class SelectorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class SelectorView: NSView {
    var onComplete: ((NSRect) -> Void)?
    var onCancel: (() -> Void)?

    private var startPoint: NSPoint?
    private var currentRect: NSRect = .zero

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentRect = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let p = convert(event.locationInWindow, from: nil)
        currentRect = NSRect(x: min(start.x, p.x),
                             y: min(start.y, p.y),
                             width: abs(p.x - start.x),
                             height: abs(p.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let rect = currentRect
        startPoint = nil
        onComplete?(rect)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // ESC
            onCancel?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 전체 어둡게
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.fill(bounds)

        guard currentRect.width > 0, currentRect.height > 0 else {
            drawHint(ctx)
            return
        }

        // 선택 영역은 다시 투명하게 뚫기
        ctx.clear(currentRect)

        // 테두리
        let accent = Palette.blue.nsColor
        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(2)
        ctx.stroke(currentRect)

        // 크기 라벨
        let label = "\(Int(currentRect.width)) × \(Int(currentRect.height))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (label as NSString).size(withAttributes: attrs)
        let pad: CGFloat = 8
        var labelY = currentRect.minY - size.height - 14
        if labelY < 8 { labelY = currentRect.maxY + 8 }
        let bgRect = NSRect(x: currentRect.minX, y: labelY,
                            width: size.width + pad * 2, height: size.height + pad)
        let path = NSBezierPath(roundedRect: bgRect, xRadius: 6, yRadius: 6)
        accent.setFill()
        path.fill()
        (label as NSString).draw(at: NSPoint(x: bgRect.minX + pad, y: bgRect.minY + pad / 2), withAttributes: attrs)
    }

    private func drawHint(_ ctx: CGContext) {
        let text = "녹화할 영역을 드래그하세요   ·   ESC 취소"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.95)
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let point = NSPoint(x: (bounds.width - size.width) / 2, y: bounds.height * 0.62)
        let bg = NSRect(x: point.x - 16, y: point.y - 10, width: size.width + 32, height: size.height + 20)
        let path = NSBezierPath(roundedRect: bg, xRadius: 12, yRadius: 12)
        NSColor.black.withAlphaComponent(0.55).setFill()
        path.fill()
        (text as NSString).draw(at: point, withAttributes: attrs)
    }
}
