import AppKit

/// Частицы вокруг пета: пыль, сердечки, искры, конфетти, ноты, крошки, следы, вспышка.
/// Рисуются в прозрачных окнах поверх каждого экрана, которые не ловят мышь.
/// Таймер работает, только пока есть живые частицы.
final class EffectsLayer {
    enum Kind {
        case dust, heart, sparkle, confetti, note, crumb, footprint, snow, leaf, smoke
    }

    fileprivate struct Particle {
        var kind: Kind
        var position: CGPoint   // глобальные координаты AppKit
        var velocity: CGVector
        var gravity: CGFloat
        var age: Double = 0
        var life: Double
        var color: NSColor
        var size: CGFloat
    }

    private var overlays: [EffectsView] = []
    private var particles: [Particle] = []
    private var flashUntil: CFTimeInterval = 0
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var screenObserver: NSObjectProtocol?

    init() {
        rebuildOverlays()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.rebuildOverlays() }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        overlays.forEach { $0.window?.orderOut(nil) }
    }

    private func rebuildOverlays() {
        overlays.forEach { $0.window?.orderOut(nil) }
        overlays = NSScreen.screens.map { screen in
            let w = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            // Чуть ниже окна пета, но выше Dock.
            w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            let v = EffectsView(frame: NSRect(origin: .zero, size: screen.frame.size))
            v.owner = self
            w.contentView = v
            return v
        }
    }

    // MARK: Запуск эффектов

    func emit(_ kind: Kind, at p: CGPoint, count: Int = 1, color: NSColor? = nil, pixel: CGFloat = 4) {
        for _ in 0..<count {
            particles.append(make(kind, at: p, color: color, pixel: pixel))
        }
        ensureTimer()
    }

    /// Белая вспышка на весь экран (скриншот).
    func flash() {
        flashUntil = CACurrentMediaTime() + 0.35
        ensureTimer()
    }

    private func make(_ kind: Kind, at p: CGPoint, color: NSColor?, pixel: CGFloat) -> Particle {
        let r = { (a: CGFloat, b: CGFloat) in CGFloat.random(in: a...b) }
        switch kind {
        case .dust:
            return Particle(kind: kind, position: CGPoint(x: p.x + r(-18, 18), y: p.y + r(0, 4)),
                            velocity: CGVector(dx: r(-60, 60), dy: r(10, 50)), gravity: -20, life: 0.6,
                            color: NSColor(white: 0.75, alpha: 1), size: pixel * r(0.8, 1.4))
        case .heart:
            return Particle(kind: kind, position: CGPoint(x: p.x + r(-20, 20), y: p.y),
                            velocity: CGVector(dx: r(-15, 15), dy: r(40, 70)), gravity: 0, life: 1.4,
                            color: NSColor(srgbRed: 0.93, green: 0.25, blue: 0.35, alpha: 1), size: pixel * 0.8)
        case .sparkle:
            return Particle(kind: kind, position: CGPoint(x: p.x + r(-34, 34), y: p.y + r(-10, 40)),
                            velocity: CGVector(dx: r(-30, 30), dy: r(-10, 40)), gravity: 0, life: r(0.5, 1.0),
                            color: NSColor(srgbRed: 1, green: 0.88, blue: 0.35, alpha: 1), size: pixel * 0.9)
        case .confetti:
            let palette: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue, .systemPink, .systemPurple, .systemOrange]
            return Particle(kind: kind, position: p,
                            velocity: CGVector(dx: r(-220, 220), dy: r(250, 520)), gravity: -700, life: r(1.4, 2.2),
                            color: palette.randomElement()!, size: pixel * r(0.7, 1.1))
        case .note:
            return Particle(kind: kind, position: CGPoint(x: p.x + r(-24, 24), y: p.y),
                            velocity: CGVector(dx: r(-20, 20), dy: r(30, 55)), gravity: 0, life: 1.6,
                            color: NSColor(srgbRed: 0.62, green: 0.36, blue: 0.88, alpha: 1), size: pixel * 0.7)
        case .crumb:
            return Particle(kind: kind, position: p,
                            velocity: CGVector(dx: r(-50, 50), dy: r(20, 90)), gravity: -400, life: 0.8,
                            color: NSColor(srgbRed: 0.58, green: 0.38, blue: 0.20, alpha: 1), size: pixel * 0.6)
        case .snow:
            return Particle(kind: kind, position: p, velocity: CGVector(dx: r(-12, 12), dy: r(-50, -30)), gravity: 0,
                            life: r(2.5, 3.5), color: NSColor(white: 0.98, alpha: 1), size: pixel * r(0.6, 0.9))
        case .leaf:
            let palette: [NSColor] = [.systemOrange, .systemRed, .systemYellow, NSColor(srgbRed: 0.58, green: 0.38, blue: 0.20, alpha: 1)]
            return Particle(kind: kind, position: p, velocity: CGVector(dx: r(-30, 30), dy: r(-60, -40)), gravity: 0,
                            life: r(2.2, 3.0), color: palette.randomElement()!, size: pixel * 0.8)
        case .smoke:
            return Particle(kind: kind, position: p, velocity: CGVector(dx: r(-8, 8), dy: r(18, 32)), gravity: 0,
                            life: r(1.4, 2.0), color: NSColor(white: 0.85, alpha: 0.8), size: pixel * r(1.0, 1.5))
        case .footprint:
            return Particle(kind: kind, position: p, velocity: .zero, gravity: 0, life: 4,
                            color: color ?? NSColor(white: 0.3, alpha: 1), size: pixel * 0.75)
        }
    }

    // MARK: Анимация

    private func ensureTimer() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.1)
        lastTick = now
        for i in particles.indices {
            particles[i].age += dt
            particles[i].velocity.dy += particles[i].gravity * CGFloat(dt)
            if particles[i].kind == .leaf {
                // Лист планирует, раскачиваясь из стороны в сторону.
                particles[i].velocity.dx = 40 * CGFloat(sin(particles[i].age * 4))
            }
            particles[i].position.x += particles[i].velocity.dx * CGFloat(dt)
            particles[i].position.y += particles[i].velocity.dy * CGFloat(dt)
        }
        particles.removeAll { $0.age >= $0.life }
        let flashing = now < flashUntil
        for v in overlays {
            guard let w = v.window else { continue }
            let mine = particles.filter { w.frame.insetBy(dx: -20, dy: -20).contains($0.position) }
            v.particles = mine
            v.flashAlpha = flashing ? CGFloat((flashUntil - now) / 0.35) * 0.7 : 0
            let active = !mine.isEmpty || flashing
            if active && !w.isVisible { w.orderFrontRegardless() }
            // Перерисовываем только область вокруг частиц (прошлую и новую), а не весь экран.
            var dirty = v.lastDirty
            for p in mine {
                let local = CGPoint(x: p.position.x - w.frame.minX, y: p.position.y - w.frame.minY)
                let r = CGRect(x: local.x - 30, y: local.y - 30, width: 60, height: 60)
                dirty = dirty.isNull ? r : dirty.union(r)
            }
            // Последний кадр после вспышки тоже целиком — чтобы стереть белый след.
            if flashing || v.wasFlashing { dirty = v.bounds }
            v.wasFlashing = flashing
            if !dirty.isNull { v.setNeedsDisplay(dirty) }
            v.lastDirty = mine.isEmpty ? .null : mine.reduce(CGRect.null) { acc, p in
                let r = CGRect(x: p.position.x - w.frame.minX - 30, y: p.position.y - w.frame.minY - 30, width: 60, height: 60)
                return acc.isNull ? r : acc.union(r)
            }
            if !active && w.isVisible { w.orderOut(nil) }
        }
        if particles.isEmpty && !flashing {
            timer?.invalidate()
            timer = nil
        }
    }
}

private final class EffectsView: NSView {
    weak var owner: EffectsLayer?
    var particles: [EffectsLayer.Particle] = []
    var flashAlpha: CGFloat = 0
    var lastDirty: CGRect = .null
    var wasFlashing = false

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.set()
        dirtyRect.fill()
        if flashAlpha > 0 {
            NSColor.white.withAlphaComponent(flashAlpha).setFill()
            bounds.fill()
        }
        guard let origin = window?.frame.origin else { return }
        for p in particles {
            let alpha = CGFloat(max(0, 1 - p.age / p.life))
            p.color.withAlphaComponent(alpha).setFill()
            let x = (p.position.x - origin.x).rounded()
            let y = (p.position.y - origin.y).rounded()
            let s = p.size
            switch p.kind {
            case .heart:
                // Пиксельное сердечко 5×4.
                for (dx, dy) in [(1, 3), (3, 3), (0, 2), (1, 2), (2, 2), (3, 2), (4, 2), (1, 1), (2, 1), (3, 1), (2, 0)] {
                    NSRect(x: x + CGFloat(dx) * s, y: y + CGFloat(dy) * s, width: s, height: s).fill()
                }
            case .sparkle:
                // Плюсик, мерцающий размером.
                let k = (p.age * 10).truncatingRemainder(dividingBy: 2) < 1 ? 1.0 : 2.0
                NSRect(x: x, y: y - s * k, width: s, height: s * (2 * k + 1)).fill()
                NSRect(x: x - s * k, y: y, width: s * (2 * k + 1), height: s).fill()
            case .note:
                NSRect(x: x + s, y: y, width: s, height: s * 3).fill()
                NSRect(x: x + s, y: y + s * 3, width: s * 2, height: s).fill()
                NSRect(x: x, y: y, width: s * 2, height: s * 2).fill()
            case .footprint:
                NSRect(x: x - s * 1.5, y: y, width: s, height: s).fill()
                NSRect(x: x + s * 0.5, y: y, width: s, height: s).fill()
            default:
                NSRect(x: x, y: y, width: s, height: s).fill()
            }
        }
    }
}
