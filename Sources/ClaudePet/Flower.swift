import AppKit

/// Цветок в горшке у домика: растёт от серии дней с Claude/Codex и вянет,
/// если два дня его не поливать (клик по горшку). Горшок можно двигать по полу.
final class FlowerPot {
    private let window: SpriteWindow
    private let pixel: CGFloat
    private var key = ""
    /// Полили — контроллер показывает брызги и реплику.
    var onWatered: (() -> Void)?

    private static let wateredKey = "flowerWatered"
    private static let xKey = "flowerX"

    static var lastWatered: Date {
        get { UserDefaults.standard.object(forKey: wateredKey) as? Date ?? Date() }
        set { UserDefaults.standard.set(newValue, forKey: wateredKey) }
    }

    /// Не поливали больше двух суток.
    static var isWilted: Bool { Date().timeIntervalSince(lastWatered) > 2 * 86400 }

    /// Стадия роста 0…4 по серии дней: росток, листики, стебель, бутон, цветок.
    static var stage: Int {
        let s = PetProgress.shared.streak
        return s >= 14 ? 4 : (s >= 7 ? 3 : (s >= 4 ? 2 : (s >= 2 ? 1 : 0)))
    }

    init(pixel: CGFloat) {
        self.pixel = pixel
        if UserDefaults.standard.object(forKey: Self.wateredKey) == nil { Self.lastWatered = Date() }
        let img = Self.art(stage: Self.stage, wilted: Self.isWilted, pixel: pixel)
        window = SpriteWindow(size: img.size, image: img, interactive: true)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        let catcher = PotView(frame: NSRect(origin: .zero, size: img.size))
        catcher.autoresizingMask = [.width, .height]
        catcher.owner = self
        window.imageView.addSubview(catcher)
        let floor = NSScreen.screens.first?.frame ?? .zero
        let saved = UserDefaults.standard.object(forKey: Self.xKey) as? Double
        let x = CGFloat(saved ?? Double(floor.midX + 140))
        window.setFrameOrigin(NSPoint(x: (x - img.size.width / 2).rounded(), y: floor.minY))
        window.orderFrontRegardless()
        Diagnostics.shared.log("Цветок: стадия \(Self.stage)\(Self.isWilted ? ", завял" : "")")
    }

    var frame: NSRect { window.frame }

    /// Обновляет рисунок (раз в несколько секунд из контроллера).
    func refresh() {
        let k = "\(Self.stage)-\(Self.isWilted)"
        guard k != key else { return }
        key = k
        let img = Self.art(stage: Self.stage, wilted: Self.isWilted, pixel: pixel)
        let bottomCenter = NSPoint(x: window.frame.midX, y: window.frame.minY)
        window.imageView.image = img
        window.setContentSize(img.size)
        window.imageView.frame = NSRect(origin: .zero, size: img.size)
        window.setFrameOrigin(NSPoint(x: (bottomCenter.x - img.size.width / 2).rounded(), y: bottomCenter.y))
    }

    func remove() { window.orderOut(nil) }

    func setVisible(_ visible: Bool) {
        if visible { window.orderFrontRegardless() } else { window.orderOut(nil) }
    }

    fileprivate func water() {
        Self.lastWatered = Date()
        Diagnostics.shared.log("Цветок полит")
        refresh()
        onWatered?()
    }

    fileprivate func drag(by dx: CGFloat) {
        let floor = NSScreen.screens.first?.frame ?? .zero
        var x = window.frame.minX + dx
        x = min(max(x, floor.minX), floor.maxX - window.frame.width)
        window.setFrameOrigin(NSPoint(x: x.rounded(), y: window.frame.minY))
    }

    fileprivate func dragEnded() {
        UserDefaults.standard.set(Double(window.frame.midX), forKey: Self.xKey)
    }

    /// Горшок 8×4 и растение по стадии; завядшее — бурое и поникшее.
    static func art(stage: Int, wilted: Bool, pixel: CGFloat) -> NSImage {
        let leaf: Character = wilted ? "n" : "V"
        let petal: Character = wilted ? "N" : "R"
        var plant: [String]
        switch stage {
        case 0: plant = ["...LL...", "...L...."]
        case 1: plant = ["..L..L..", "...LL...", "...L...."]
        case 2: plant = ["....L...", "..LLL...", "...LLL..", "...L....", "...L...."]
        case 3: plant = ["...PP...", "...PP...", "..LLL...", "...LLL..", "...L....", "...L...."]
        default: plant = ["..P.P...", ".PPYPP..", "..PPP...", "..LLL...", "...LLL..", "...L....", "...L...."]
        }
        if wilted {
            // Поник: верхушка заваливается набок.
            plant = plant.enumerated().map { i, row in i < plant.count / 2 ? String(row.dropFirst()) + "." : row }
        }
        let pot = ["NNNNNNNN", ".nNNNNn.", ".nNNNNn.", "..nnnn.."]
        let rows = (plant + pot).map { $0.replacingOccurrences(of: "L", with: String(leaf)).replacingOccurrences(of: "P", with: String(petal)) }
        return PropArt.image(rows, pixel: pixel)
    }
}

/// Клик — полить, перетаскивание — подвинуть горшок по полу.
private final class PotView: NSView {
    weak var owner: FlowerPot?
    private var downX: CGFloat = 0
    private var lastX: CGFloat = 0
    private var moved = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downX = NSEvent.mouseLocation.x
        lastX = downX
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        let x = NSEvent.mouseLocation.x
        if abs(x - downX) > 3 { moved = true }
        guard moved else { return }
        owner?.drag(by: x - lastX)
        lastX = x
    }

    override func mouseUp(with event: NSEvent) {
        if moved { owner?.dragEnded() } else { owner?.water() }
    }
}
