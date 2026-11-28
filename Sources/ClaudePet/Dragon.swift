import AppKit

/// Яйцо из находок: лежит на полу и через 3 рабочих дня (дни, когда отвечали Claude
/// или Codex) вылупляется дракончик-компаньон, который летает за петом.
enum DragonEgg {
    private static let foundKey = "eggFound"
    private static let daysKey = "eggWorkDays"
    private static let hatchedKey = "dragonHatched"
    static let daysToHatch = 3

    static var hasEgg: Bool { UserDefaults.standard.bool(forKey: foundKey) && !hatched }
    static var hatched: Bool { UserDefaults.standard.bool(forKey: hatchedKey) }
    /// Яйцо ещё может выпасть в находках.
    static var canDrop: Bool { !UserDefaults.standard.bool(forKey: foundKey) }

    static var workDays: Int { (UserDefaults.standard.stringArray(forKey: daysKey) ?? []).count }
    static var daysLeft: Int { max(0, daysToHatch - workDays) }

    static func found() {
        UserDefaults.standard.set(true, forKey: foundKey)
        UserDefaults.standard.set([String](), forKey: daysKey)
        Diagnostics.shared.log("Найдено яйцо дракончика")
    }

    /// Отмечает сегодняшний рабочий день; true — пора вылупляться.
    static func noteWorkDay() -> Bool {
        guard hasEgg, PetDiary.shared.today(.answers) > 0 else { return false }
        var days = Set(UserDefaults.standard.stringArray(forKey: daysKey) ?? [])
        if days.insert(Habits.todayKey).inserted {
            UserDefaults.standard.set(Array(days), forKey: daysKey)
            Diagnostics.shared.log("Яйцо: рабочих дней \(days.count) из \(daysToHatch)")
        }
        guard days.count >= daysToHatch else { return false }
        UserDefaults.standard.set(true, forKey: hatchedKey)
        Diagnostics.shared.log("Из яйца вылупился дракончик")
        return true
    }

    static let pattern = ["..WW..", ".WVWW.", "WWWWVW", "WVWWWW", ".WWWW.", "..WW.."]
}

/// Дракончик: парит за петом на уровне головы, машет крыльями и чуть покачивается.
final class Dragon {
    private let window: SpriteWindow
    private var images: [String: NSImage] = [:]
    private var x: CGFloat
    private var y: CGFloat
    private var facingRight = true
    private var anim: Double = 0

    private static let frames: [String: [String]] = [
        "up": ["..v...v.....", ".vVv.vVv....", "..VVVVV..VV.", "...VVVVVVKVY", "..VVVVVVVVV.", ".V..V..V....", "............"],
        "down": ["............", "............", "..VVVVV..VV.", ".vVVVVVVVKVY", "vVvVVVVVVVV.", ".V..V..V....", "............"],
    ]

    init(x: CGFloat, y: CGFloat, pixel: CGFloat) {
        self.x = x
        self.y = y
        for (name, rows) in Self.frames {
            images[name + "R"] = PropArt.image(rows, pixel: pixel)
            images[name + "L"] = PropArt.image(rows.map { String($0.reversed()) }, pixel: pixel)
        }
        let first = images["upR"]!
        window = SpriteWindow(size: first.size, image: first, interactive: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        place()
        window.orderFrontRegardless()
    }

    /// Летит к точке позади и чуть выше головы пета; машет крыльями 4 раза в секунду.
    func step(dt: Double, petX: CGFloat, headY: CGFloat, petFacingRight: Bool) {
        anim += dt
        let tx = petX - (petFacingRight ? 1 : -1) * 46
        let ty = headY + 18 + CGFloat(sin(anim * 2.5)) * 5
        let k = CGFloat(min(1, dt * 2.5))
        if abs(tx - x) > 2 { facingRight = tx > x }
        x += (tx - x) * k
        y += (ty - y) * k
        let name = Int(anim * 4) % 2 == 0 ? "up" : "down"
        let img = images[name + (facingRight ? "R" : "L")]
        if window.imageView.image !== img { window.imageView.image = img }
        place()
    }

    func remove() { window.orderOut(nil) }

    func setVisible(_ visible: Bool) {
        if visible { window.orderFrontRegardless() } else { window.orderOut(nil) }
    }

    private func place() {
        let s = window.frame.size
        let origin = NSPoint(x: (x - s.width / 2).rounded(), y: y.rounded())
        if window.frame.origin != origin { window.setFrameOrigin(origin) }
    }
}
