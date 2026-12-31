import AppKit

/// The small capsule at the bottom of the screen. It never takes focus from the app you dictate into.
final class Pill {
    /// `opening`: the microphone starts, do not speak yet. `listening` and `locked`: sound arrives. `working`: transcribes.
    enum Phase { case opening, listening, locked, working }

    private let view = PillView(frame: NSRect(x: 0, y: 0, width: 96, height: 30))
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.ignoresMouseEvents = true
        p.contentView = view
        return p
    }()

    /// Hands-free mode began before the first sound arrived.
    private var lockWaits = false

    func show(_ phase: Phase) {
        lockWaits = phase == .locked && view.phase == .opening
        if lockWaits { return }
        if phase == .opening { view.levels = view.levels.map { _ in 0 } }
        view.phase = phase
        guard !panel.isVisible else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: area.midX - view.frame.width / 2, y: area.minY + 24))
        panel.orderFrontRegardless()
    }

    func level(_ rms: Float) {
        // The first sound is the proof that the microphone is on.
        if view.phase == .opening { view.phase = lockWaits ? .locked : .listening }
        // Speech is about -50 to -15 dBFS.
        let db = 20 * log10(max(rms, 1e-6))
        view.levels.removeFirst()
        view.levels.append(CGFloat(min(max((db + 50) / 35, 0), 1)))
    }

    func hide() {
        panel.orderOut(nil)
        view.stop()
    }
}

private final class PillView: NSView {
    var phase = Pill.Phase.opening { didSet { if phase != oldValue || timer == nil { animate() } } }
    var levels = [CGFloat](repeating: 0, count: 12) { didSet { needsDisplay = true } }
    var time: CGFloat = 0 { didSet { needsDisplay = true } }
    private var timer: Timer?

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func animate() {
        stop()
        time = 0
        guard phase == .opening || phase == .working else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.time += 1 / 30 }
    }

    override func draw(_ dirtyRect: NSRect) {
        // The small capsule grows when it is time to speak.
        let capsule = phase == .opening ? NSRect(x: bounds.midX - 15, y: 0, width: 30, height: bounds.height) : bounds
        let shape = NSBezierPath(roundedRect: capsule.insetBy(dx: 0.5, dy: 0.5), xRadius: 14.5, yRadius: 14.5)
        NSColor(white: 0.08, alpha: 0.96).setFill()
        shape.fill()
        NSColor(white: 1, alpha: 0.16).setStroke()
        shape.stroke()
        phase == .opening ? drawSpinner() : drawBars()
    }

    private func drawSpinner() {
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let angle = -time * 400
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: 6.5, startAngle: angle, endAngle: angle + 260)
        arc.lineWidth = 2
        arc.lineCapStyle = .round
        NSColor(white: 1, alpha: 0.6).setStroke()
        arc.stroke()
    }

    private func drawBars() {
        let step: CGFloat = 6, width: CGFloat = 3
        var x = bounds.midX - (CGFloat(levels.count) * step - (step - width)) / 2
        for (i, level) in levels.enumerated() {
            var height = 6 + level * 13
            switch phase {
            case .working:
                // A light runs along the dots.
                height = width
                let distance = abs(CGFloat(i) - (time * 14).truncatingRemainder(dividingBy: CGFloat(levels.count + 4)) + 2)
                NSColor(white: 1, alpha: max(0.25, 1 - distance * 0.3)).setFill()
            // Orange: the microphone stays on without the key.
            case .locked: NSColor.systemOrange.setFill()
            default: NSColor.white.setFill()
            }
            NSBezierPath(roundedRect: NSRect(x: x, y: bounds.midY - height / 2, width: width, height: height), xRadius: 1.5, yRadius: 1.5).fill()
            x += step
        }
    }
}
