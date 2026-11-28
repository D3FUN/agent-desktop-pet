import AppKit

/// Предмет рядом с петом: прозрачное окно со спрайтом чуть ниже уровня пета
/// (башня из кубиков, записка, находка, каракули…). Мышь ловит, только если
/// задан `onClick`; иначе клики проходят насквозь.
final class Prop: NSObject {
    let window: SpriteWindow
    /// Середина нижнего края в глобальных координатах AppKit.
    private(set) var anchor: CGPoint
    var onClick: (() -> Void)? {
        didSet { window.ignoresMouseEvents = onClick == nil }
    }

    init(image: NSImage, at anchor: CGPoint) {
        self.anchor = anchor
        window = SpriteWindow(size: image.size, image: image, interactive: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        super.init()
        // Свой слой для клика: принимает первый же клик, даже если приложение не активно.
        let catcher = ClickCatcher(frame: window.imageView.bounds)
        catcher.autoresizingMask = [.width, .height]
        catcher.onClick = { [weak self] in self?.onClick?() }
        window.imageView.addSubview(catcher)
        place()
        window.orderFrontRegardless()
    }

    var frame: NSRect { window.frame }

    func setImage(_ image: NSImage) {
        window.imageView.image = image
        window.setContentSize(image.size)
        window.imageView.frame = NSRect(origin: .zero, size: image.size)
        place()
    }

    func move(to p: CGPoint) {
        anchor = p
        place()
    }

    var alpha: CGFloat {
        get { window.alphaValue }
        set { window.alphaValue = newValue }
    }

    func remove() {
        window.orderOut(nil)
    }

    /// Снова показать спрятанный предмет (после полного экрана или «Скрыть пета»).
    func show() {
        window.orderFrontRegardless()
    }

    private func place() {
        let s = window.frame.size
        window.setFrameOrigin(NSPoint(x: (anchor.x - s.width / 2).rounded(), y: anchor.y.rounded()))
    }

}

private final class ClickCatcher: NSView {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onClick?() }
}

/// Пиксельные рисунки для предметов.
enum PropArt {
    static let colors: [Character: NSColor] = [
        "R": NSColor(srgbRed: 0.86, green: 0.25, blue: 0.27, alpha: 1), "r": NSColor(srgbRed: 0.62, green: 0.15, blue: 0.17, alpha: 1),
        "Y": NSColor(srgbRed: 0.98, green: 0.78, blue: 0.20, alpha: 1), "y": NSColor(srgbRed: 0.80, green: 0.58, blue: 0.10, alpha: 1),
        "B": NSColor(srgbRed: 0.27, green: 0.50, blue: 0.90, alpha: 1), "b": NSColor(srgbRed: 0.16, green: 0.32, blue: 0.64, alpha: 1),
        "V": NSColor(srgbRed: 0.35, green: 0.72, blue: 0.35, alpha: 1), "v": NSColor(srgbRed: 0.20, green: 0.50, blue: 0.22, alpha: 1),
        "W": NSColor(white: 0.98, alpha: 1), "g": NSColor(white: 0.72, alpha: 1), "G": NSColor(white: 0.40, alpha: 1),
        "K": NSColor(white: 0.10, alpha: 1), "N": NSColor(srgbRed: 0.58, green: 0.38, blue: 0.20, alpha: 1),
        "n": NSColor(srgbRed: 0.38, green: 0.24, blue: 0.12, alpha: 1), "P": NSColor(srgbRed: 0.95, green: 0.65, blue: 0.78, alpha: 1),
        "C": NSColor(srgbRed: 0.55, green: 0.86, blue: 1.0, alpha: 1), "O": NSColor(srgbRed: 0.96, green: 0.55, blue: 0.10, alpha: 1),
    ]

    static func image(_ rows: [String], pixel: CGFloat) -> NSImage {
        pixelImage(rows, colors: colors, pixel: pixel)
    }

    /// Башня из `n` кубиков 4×4 разных цветов, каждый чуть сдвинут.
    static func tower(_ n: Int, pixel: CGFloat) -> NSImage {
        let palette: [(Character, Character)] = [("R", "r"), ("Y", "y"), ("B", "b"), ("V", "v")]
        var rows: [String] = []
        for i in (0..<n).reversed() {
            let (c, d) = palette[i % palette.count]
            let shift = [1, 0, 2, 1][i % 4]
            let pad = String(repeating: ".", count: shift)
            let tail = String(repeating: ".", count: 2 - shift)
            rows.append(pad + String(repeating: c, count: 4) + tail)
            rows.append(pad + String(c) + "W" + String(c) + String(d) + tail)
            rows.append(pad + String(c) + String(c) + String(c) + String(d) + tail)
            rows.append(pad + String(repeating: d, count: 4) + tail)
        }
        return image(rows, pixel: pixel)
    }

    /// Каракуля мелком: рожица, сердечко, звёздочка или солнышко случайного цвета.
    static func doodle(pixel: CGFloat) -> NSImage {
        let shapes: [[String]] = [
            [".XXXXX.", "X.....X", "X.X.X.X", "X.....X", "X.X.X.X", "X..X..X", ".XXXXX."],
            [".XX.XX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."],
            ["...X...", "...X...", "XXXXXXX", ".XXXXX.", "..X.X..", ".X...X."],
            ["X..X..X", ".X.X.X.", "..XXX..", "XXXXXXX", "..XXX..", ".X.X.X.", "X..X..X"],
        ]
        let color = ["R", "B", "V", "P", "O"].randomElement()!
        let rows = shapes.randomElement()!.map { $0.replacingOccurrences(of: "X", with: color) }
        return image(rows, pixel: pixel)
    }

    static func fish(pixel: CGFloat) -> NSImage {
        image(["..BB...B", ".BBBB.BB", "BWBBBBB.", ".BBBB.BB", "..BB...B"], pixel: pixel)
    }

    static func boot(pixel: CGFloat) -> NSImage {
        image(["nnn...", "nNn...", "nNn...", "nNNNn.", "nNNNNn", "nnnnnn"], pixel: pixel)
    }

    /// Фаза Луны: 0 — новолуние, 0,5 — полнолуние (синодический месяц от новолуния 6.01.2000).
    static func moonPhase(_ date: Date = Date()) -> Double {
        let reference = Date(timeIntervalSince1970: 947_182_440)
        let days = date.timeIntervalSince(reference) / 86400
        let p = days / 29.530588853
        return p - floor(p)
    }

    /// Луна 9×9 в нужной фазе и несколько звёзд вокруг (на втором кадре звёзды мерцают).
    static func moonAndStars(phase: Double, twinkle: Bool, pixel: CGFloat) -> NSImage {
        let w = 22, h = 12
        var grid = Array(repeating: Array(repeating: Character("."), count: w), count: h)
        let r = 4.0, cx = 13.0, cy = 5.5
        let k = cos(2 * Double.pi * phase)
        for y in 0..<h {
            for x in 0..<w {
                let nx = (Double(x) + 0.5 - cx) / r, ny = (Double(y) + 0.5 - cy) / r
                guard nx * nx + ny * ny <= 1 else { continue }
                let edge = k * (1 - ny * ny).squareRoot()
                // Растущая Луна освещена справа, убывающая — слева.
                let lit = phase < 0.5 ? nx > edge : -nx > edge
                grid[y][x] = lit ? "Y" : "G"
            }
        }
        let stars = twinkle ? [(1, 1), (5, 4), (2, 9), (20, 2), (19, 10)] : [(3, 2), (6, 8), (0, 6), (21, 6), (18, 0)]
        for (x, y) in stars where grid[y][x] == "." { grid[y][x] = "W" }
        return image(grid.map { String($0) }, pixel: pixel)
    }

    /// Флешка: корпус, металлический разъём, огонёк.
    static func flashDrive(pixel: CGFloat) -> NSImage {
        image([
            "..BBBBBBBBBBgggg",
            ".BBBBBBBBBBBgGgG",
            ".BBYBBBBBBBBgggg",
            "..BBBBBBBBBB....",
        ], pixel: pixel)
    }

    /// Костёр из двух поленьев; пламя на двух кадрах.
    static func campfire(_ frame: Int, pixel: CGFloat) -> NSImage {
        let flames = frame % 2 == 0
            ? ["...R....", "..RO.R..", "..ROOR..", ".RYOYOR.", ".ROYYOR."]
            : ["....R...", ".R.OR...", "..ROOR..", ".ROYOYR.", ".RYYOOR."]
        return image(flames + ["nNNnnNNn", "NnnNNnnN"], pixel: pixel)
    }

    /// Мячик для перекидывания.
    static func ball(pixel: CGFloat) -> NSImage {
        image([".RR.", "RWRR", "RRRR", ".RR."], pixel: pixel)
    }

    /// Канат длиной `length` точек.
    static func rope(length: CGFloat, pixel: CGFloat) -> NSImage {
        let n = max(2, Int(length / pixel))
        return image([String(repeating: "N", count: n), String(repeating: "n", count: n)], pixel: pixel)
    }

    /// Светящаяся точка лазерной указки.
    static func laser(pixel: CGFloat) -> NSImage {
        image([".rRr.", "rRWRr", "RWWWR", "rRWRr", ".rRr."], pixel: pixel)
    }

    /// Сложенный листок с записками.
    static func note(pixel: CGFloat) -> NSImage {
        image([
            "WWWWWWg.",
            "WggggWWg",
            "WWWWWWWW",
            "WgggWWWW",
            "WWWWWWWW",
            "WggggggW",
            "WWWWWWWW",
        ], pixel: pixel)
    }
}
