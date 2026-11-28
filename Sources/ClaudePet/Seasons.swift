import AppKit

/// Снег (декабрь–февраль) и листья (сентябрь–ноябрь) на верхних краях окон.
/// На каждый край — одно прозрачное окно-полоска без мыши; частиц мало и есть жёсткие лимиты.
/// Окно сдвинули — всё осыпается. Работает только в режиме взаимодействия (нужны края окон).
final class SeasonDrifts {
    enum Season { case snow, leaves }

    static var season: Season? {
        switch Calendar.current.component(.month, from: Date()) {
        case 12, 1, 2: return .snow
        case 9, 10, 11: return .leaves
        default: return nil
        }
    }

    private struct Drift {
        var ledge: Ledge
        var amount = 0              // снег: глубина 1…3; листья: штук 0…8
        var decor: CGFloat?         // снеговик или куча листьев: смещение от левого края
        var prop: Prop?
        var drawnKey = ""
    }

    static let maxWindows = 6
    static let maxLeaves = 8
    static let maxSnow = 3

    private var drifts: [Int: Drift] = [:]
    private let cell: CGFloat
    private var nextFall = CACurrentMediaTime() + .random(in: 10...25)
    /// Частицы: при осыпании и падающие снежинки/листья.
    var emit: ((EffectsLayer.Kind, CGPoint, Int) -> Void)?

    init(pixel: CGFloat) {
        cell = max(2, pixel * 0.5)
    }

    /// Раз в секунду: сверяет края окон, осыпает сдвинутые, иногда роняет новую снежинку или лист.
    func update(platforms: [Ledge]) {
        guard let season = Self.season else { clear(); return }
        let tops = platforms.filter { $0.kind == .windowTop && $0.windowID > 0 && $0.width > 60 }
        let byID = Dictionary(tops.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, d) in drifts {
            guard let l = byID[id] else {
                d.prop?.remove()
                drifts[id] = nil
                continue
            }
            if abs(l.minX - d.ledge.minX) > 3 || abs(l.y - d.ledge.y) > 3 {
                shake(id, season: season)       // окно тащат — всё осыпается
                drifts[id] = Drift(ledge: l)
            } else {
                drifts[id]?.ledge = l
            }
        }
        let now = CACurrentMediaTime()
        if now > nextFall {
            nextFall = now + (season == .snow ? .random(in: 20...40) : .random(in: 12...30))
            let candidates = tops.filter { drifts[$0.windowID] != nil || drifts.count < Self.maxWindows }
            if let l = candidates.randomElement() {
                if drifts[l.windowID] == nil { drifts[l.windowID] = Drift(ledge: l) }
                let x = CGFloat.random(in: (l.minX + 10)...(l.maxX - 10))
                emit?(season == .snow ? .snow : .leaf, CGPoint(x: x, y: l.y + 140), 1)
                let limit = season == .snow ? Self.maxSnow : Self.maxLeaves
                // Снег копится медленно: слой растёт раз в несколько снежинок.
                if season == .leaves || Int.random(in: 0..<3) == 0 {
                    let current = drifts[l.windowID]?.amount ?? 0
                    drifts[l.windowID]?.amount = min(limit, current + 1)
                }
            }
        }
        for id in drifts.keys { redraw(id, season: season) }
    }

    /// Сколько накопилось на окне под петом и можно ли там лепить/сгребать.
    func canDecorate(windowID: Int) -> Bool {
        guard let s = Self.season, let d = drifts[windowID], d.decor == nil else { return false }
        return d.amount >= (s == .snow ? 2 : 5)
    }

    /// Пет лепит снеговика или сгребает кучу на месте x.
    func decorate(windowID: Int, atX x: CGFloat) {
        guard var d = drifts[windowID] else { return }
        d.decor = min(max(x - d.ledge.minX, 10), d.ledge.width - 20)
        if Self.season == .leaves { d.amount = 0 }
        drifts[windowID] = d
    }

    func setVisible(_ visible: Bool) {
        for d in drifts.values { visible ? d.prop?.show() : d.prop?.remove() }
    }

    func clear() {
        drifts.values.forEach { $0.prop?.remove() }
        drifts = [:]
    }

    private func shake(_ id: Int, season: Season) {
        guard let d = drifts[id] else { return }
        guard d.amount > 0 || d.decor != nil else { d.prop?.remove(); return }
        let n = min(16, (season == .snow ? d.amount * 5 : d.amount) + (d.decor != nil ? 6 : 0))
        for i in 0..<n {
            let x = d.ledge.minX + d.ledge.width * CGFloat(i + 1) / CGFloat(n + 1)
            emit?(season == .snow ? .snow : .leaf, CGPoint(x: x, y: d.ledge.y + 4), 1)
        }
        Diagnostics.shared.log("Сезон: окно сдвинули — \(season == .snow ? "снег" : "листья") осыпались")
        d.prop?.remove()
    }

    private func redraw(_ id: Int, season: Season) {
        guard var d = drifts[id] else { return }
        let width = min(d.ledge.width, 700)
        let cols = max(4, Int(width / cell))
        let key = "\(cols)-\(d.amount)-\(d.decor.map { Int($0 / cell) } ?? -1)"
        let anchor = CGPoint(x: d.ledge.minX + width / 2, y: d.ledge.y)
        if key != d.drawnKey {
            d.drawnKey = key
            let rows = Self.art(cols: cols, amount: d.amount, decor: d.decor.map { Int($0 / cell) }, season: season, seed: id)
            if rows.isEmpty {
                d.prop?.remove()
                d.prop = nil
            } else if let p = d.prop {
                p.setImage(PropArt.image(rows, pixel: cell))
            } else {
                d.prop = Prop(image: PropArt.image(rows, pixel: cell), at: anchor)
            }
        }
        if let p = d.prop, p.anchor != anchor { p.move(to: anchor) }
        drifts[id] = d
    }

    /// Полоска над краем окна: слой снега или разбросанные листья, плюс снеговик или куча.
    private static func art(cols: Int, amount: Int, decor: Int?, season: Season, seed: Int) -> [String] {
        let height = decor != nil ? 9 : max(1, season == .snow ? amount + 1 : 2)
        var grid = Array(repeating: Array(repeating: Character("."), count: cols), count: height)
        func put(_ x: Int, _ yFromBottom: Int, _ c: Character) {
            let y = height - 1 - yFromBottom
            if x >= 0 && x < cols && y >= 0 && y < height { grid[y][x] = c }
        }
        var rng = SplitMix(seed: UInt64(truncatingIfNeeded: seed))
        switch season {
        case .snow:
            for x in 0..<cols where amount > 0 {
                let h = amount - (rng.next() % 3 == 0 ? 1 : 0) + (rng.next() % 5 == 0 ? 1 : 0)
                for y in 0..<max(1, h) { put(x, y, "W") }
            }
            if let dx = decor {
                for (y, row) in ["..WW..", ".WKWW.", "..WW..", ".WWWW.", "WWWWWW", "WWWWWW", ".WWWW."].reversed().enumerated() {
                    for (i, ch) in row.enumerated() where ch != "." { put(dx + i, y + 1, ch) }
                }
                put(dx + 3, 6, "O") // нос-морковка
            }
        case .leaves:
            let colors: [Character] = ["O", "R", "Y", "N"]
            for _ in 0..<amount {
                let x = Int(rng.next() % UInt64(max(1, cols - 2)))
                let c = colors[Int(rng.next() % 4)]
                put(x, 0, c); put(x + 1, 0, c)
                if rng.next() % 2 == 0 { put(x + 1, 1, c) }
            }
            if let dx = decor {
                for (y, row) in ["...OR...", "..RYON..", ".ONRYOR.", "ORYNORYO"].reversed().enumerated() {
                    for (i, ch) in row.enumerated() where ch != "." { put(dx + i, y, ch) }
                }
            }
        }
        if grid.allSatisfy({ $0.allSatisfy { $0 == "." } }) { return [] }
        return grid.map { String($0) }
    }
}

/// Простой детерминированный генератор: у каждого окна свой узор.
private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
