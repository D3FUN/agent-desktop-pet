import AppKit

/// Значок маскота в menu bar. Левый клик — окно выбора, правый — меню, наведение — лимиты.
final class StatusBarController: NSResponder {
    private let item: NSStatusItem
    var onLeftClick: ((NSRect) -> Void)?
    var onHover: ((Bool, NSRect) -> Void)?
    var menuProvider: (() -> NSMenu)?

    override init() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        guard let button = item.button else { return }
        button.image = Sprites.image(.idle, facingRight: true, pixel: 1,
                                     hat: Settings.shared.hat, color: Settings.shared.color)
        button.imageScaling = .scaleNone
        button.target = self
        button.action = #selector(clicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityLabel("Claude Pet")
        button.addTrackingArea(NSTrackingArea(rect: .zero,
                                              options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                              owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) не используется")
    }

    func updateIcon(hat: PetHat, color: PetColor) {
        item.button?.image = Sprites.image(.idle, facingRight: true, pixel: 1, hat: hat, color: color)
        lastKey = ""
    }

    private var lastKey = ""

    /// Значок с настроением (кадр пета) и колечком остатка самого исчерпанного лимита
    /// (nil — лимиты неизвестны, колечка нет). Перерисовывается только при изменениях.
    func updateMood(frame: PetFrame, remaining: Double?, hat: PetHat, color: PetColor) {
        let ring = remaining.map { Int(($0 * 20).rounded()) } ?? -1
        let key = "\(frame.rawValue)-\(ring)-\(hat.rawValue)-\(color.rawValue)"
        guard key != lastKey else { return }
        lastKey = key
        let sprite = Sprites.image(frame, facingRight: true, pixel: 1, hat: hat, color: color)
        let size = NSSize(width: 22, height: 22)
        item.button?.image = NSImage(size: size, flipped: false) { rect in
            if let r = remaining {
                let center = NSPoint(x: rect.midX, y: rect.midY)
                let track = NSBezierPath()
                track.appendArc(withCenter: center, radius: 10, startAngle: 0, endAngle: 360)
                track.lineWidth = 1.5
                NSColor.secondaryLabelColor.withAlphaComponent(0.35).setStroke()
                track.stroke()
                // Дуга остатка по часовой от верха: зелёная, жёлтая ниже 50%, красная ниже 20%.
                let value = max(0, min(1, r))
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: 10, startAngle: 90, endAngle: 90 - 360 * value, clockwise: true)
                arc.lineWidth = 1.5
                (value < 0.2 ? NSColor.systemRed : (value < 0.5 ? NSColor.systemYellow : NSColor.systemGreen)).setStroke()
                arc.stroke()
            }
            sprite.draw(in: NSRect(x: (rect.width - sprite.size.width) / 2, y: (rect.height - sprite.size.height) / 2 + 1,
                                   width: sprite.size.width, height: sprite.size.height))
            return true
        }
    }

    var anchorRect: NSRect { item.button?.window?.frame ?? .zero }

    @objc private func clicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            onLeftClick?(anchorRect)
        }
    }

    func showMenu() {
        guard let menu = menuProvider?(), let button = item.button else { return }
        onHover?(false, anchorRect)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true, anchorRect) }
    override func mouseExited(with event: NSEvent) { onHover?(false, anchorRect) }
}
