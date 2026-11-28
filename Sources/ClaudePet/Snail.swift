import AppKit

/// Свой питомец пета с 6-го уровня: крошечная улитка ползёт за ним по полу,
/// отстаёт, догоняет и засыпает рядом, когда пет спит. Двигается в тике пета.
final class Snail {
    private let window: SpriteWindow
    private var images: [String: NSImage] = [:]
    private(set) var x: CGFloat
    private var y: CGFloat
    private var facingRight = true
    private var anim: Double = 0
    private(set) var asleep = false

    init(x: CGFloat, floorY: CGFloat, pixel: CGFloat) {
        self.x = x
        y = floorY
        for (name, rows) in Snail.frames {
            images[name + "R"] = PropArt.image(rows, pixel: pixel)
            images[name + "L"] = PropArt.image(rows.map { String($0.reversed()) }, pixel: pixel)
        }
        let first = images["crawl1R"]!
        window = SpriteWindow(size: first.size, image: first, interactive: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        place()
        window.orderFrontRegardless()
    }

    private static let frames: [String: [String]] = [
        "crawl1": ["...NN...", "..NnnN..", ".NnNNnN.", ".NnnnN.G", "VVVVVVVV"],
        "crawl2": ["...NN...", "..NnnN..", ".NnNNnN.", ".NnnnNG.", ".VVVVVVV"],
        "sleep": ["...NN...", "..NnnN..", ".NnNNnN.", ".NnnnN..", ".VVVVVV."],
    ]

    /// Шаг: ползёт к месту чуть позади пета; далеко отстала — ползёт быстрее.
    func step(dt: Double, petX: CGFloat, petFacingRight: Bool, floorY: CGFloat, petSleeping: Bool) {
        anim += dt
        y = floorY
        let target = petX - (petFacingRight ? 1 : -1) * 34
        let dx = target - x
        if abs(dx) > 6 {
            asleep = false
            let speed: CGFloat = abs(dx) > 250 ? 34 : 14
            facingRight = dx > 0
            x += (dx > 0 ? 1 : -1) * min(abs(dx), speed * CGFloat(dt))
        } else {
            asleep = petSleeping
        }
        let name = asleep ? "sleep" : (Int(anim * 3) % 2 == 0 ? "crawl1" : "crawl2")
        let img = images[name + (facingRight ? "R" : "L")]
        if window.imageView.image !== img { window.imageView.image = img }
        place()
    }

    func setVisible(_ visible: Bool) {
        if visible { window.orderFrontRegardless() } else { window.orderOut(nil) }
    }

    func remove() { window.orderOut(nil) }

    private func place() {
        let s = window.frame.size
        let origin = NSPoint(x: (x - s.width / 2).rounded(), y: y.rounded())
        if window.frame.origin != origin { window.setFrameOrigin(origin) }
    }
}
