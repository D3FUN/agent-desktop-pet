import AppKit

// MARK: - Достижения

/// Достижения за дневник и прогресс; некоторые открывают новые шляпки.
enum Achievement: String, CaseIterable {
    case walker, jumper, worker, millionaire, gourmet, friends, fetcher, hunter, model
    case streak3, streak7, streak30, commits5, catcher
    case trickster, treasureRare, treasureLegend, collector

    var title: String {
        switch self {
        case .walker: return "Путешественник"
        case .jumper: return "Попрыгунчик"
        case .worker: return "Трудяга"
        case .millionaire: return "Миллионер"
        case .gourmet: return "Сладкоежка"
        case .friends: return "Друзья навек"
        case .fetcher: return "Апорт!"
        case .hunter: return "Охотник"
        case .model: return "Фотомодель"
        case .streak3: return "Три дня подряд"
        case .streak7: return "Неделя подряд"
        case .streak30: return "Месяц подряд"
        case .commits5: return "Коммитер"
        case .catcher: return "Ловкач"
        case .trickster: return "Акробат"
        case .treasureRare: return "Кладоискатель"
        case .treasureLegend: return "Легенда"
        case .collector: return "Коллекционер"
        }
    }

    var condition: String {
        switch self {
        case .walker: return "пройти 20 000 pt"
        case .jumper: return "300 прыжков"
        case .worker: return "100 ответов агентов"
        case .millionaire: return "10 млн токенов опыта"
        case .gourmet: return "съесть 20 печенек"
        case .friends: return "10 разговоров с другом"
        case .fetcher: return "принести мячик 10 раз"
        case .hunter: return "поймать 5 гостей"
        case .model: return "5 раз позировать на скриншоте"
        case .streak3: return "3 дня подряд с Claude или Codex"
        case .streak7: return "7 дней подряд с Claude или Codex"
        case .streak30: return "30 дней подряд с Claude или Codex"
        case .commits5: return "5 коммитов за день"
        case .catcher: return "поймать 20 печенек за одну игру"
        case .trickster: return "освоить все три трюка"
        case .treasureRare: return "найти редкую находку"
        case .treasureLegend: return "найти золотую печеньку"
        case .collector: return "собрать все находки в альбом"
        }
    }

    var reward: PetHat? {
        switch self {
        case .walker: return .flower
        case .jumper: return .propeller
        case .worker: return .headphones
        case .millionaire: return .wizard
        case .gourmet: return .pirate
        default: return nil
        }
    }

    var isReached: Bool {
        let d = PetDiary.shared
        switch self {
        case .walker: return d.total(.walked) >= 20_000
        case .jumper: return d.total(.jumps) >= 300
        case .worker: return d.total(.answers) >= 100
        case .millionaire: return PetProgress.shared.xp >= 10_000_000
        case .gourmet: return d.total(.meals) >= 20
        case .friends: return d.total(.chats) >= 10
        case .fetcher: return d.total(.balls) >= 10
        case .hunter: return d.total(.critters) >= 5
        case .model: return d.total(.screenshots) >= 5
        case .streak3: return PetProgress.shared.streak >= 3
        case .streak7: return PetProgress.shared.streak >= 7
        case .streak30: return PetProgress.shared.streak >= 30
        case .commits5: return d.today(.commits) >= 5
        case .catcher: return CookieGame.best >= 20
        case .trickster: return Trick.allCases.allSatisfy(\.isMastered)
        case .treasureRare: return TreasureAlbum.shared.hasRare
        case .treasureLegend: return TreasureAlbum.shared.hasLegendary
        case .collector: return TreasureAlbum.shared.isComplete
        }
    }
}

final class Achievements {
    static let shared = Achievements()
    private let key = "achievementsUnlocked"

    var unlocked: Set<Achievement> {
        Set((UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(Achievement.init(rawValue:)))
    }

    /// Шляпка доступна, если она обычная или её достижение получено.
    /// Шляпка доступна: обычная, или получено её достижение, или куплена в магазине.
    func isAvailable(_ hat: PetHat) -> Bool {
        guard Shop.shared.isOwned(hat) else { return false }
        guard let a = Achievement.allCases.first(where: { $0.reward == hat }) else { return true }
        return unlocked.contains(a)
    }

    /// Проверяет условия; возвращает только что полученные достижения.
    func check() -> [Achievement] {
        var have = unlocked
        let fresh = Achievement.allCases.filter { !have.contains($0) && $0.isReached }
        guard !fresh.isEmpty else { return [] }
        fresh.forEach { have.insert($0) }
        UserDefaults.standard.set(have.map(\.rawValue), forKey: key)
        return fresh
    }

    var summary: String {
        let got = unlocked
        return Achievement.allCases.map { a in
            (got.contains(a) ? "✓ " : "○ ") + a.title + " — " + a.condition + (a.reward.map { " (шляпка «\($0.title)»)" } ?? "")
        }.joined(separator: "\n")
    }
}

// MARK: - Летающий объект: мячик и гости

/// Маленькое прозрачное окно со спрайтом поверх всего (мячик, мышка, бабочка).
final class SpriteWindow: NSPanel {
    let imageView = NSImageView()

    init(size: NSSize, image: NSImage, interactive: Bool) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        ignoresMouseEvents = !interactive
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.frame = NSRect(origin: .zero, size: size)
        contentView = imageView
    }

    override var canBecomeKey: Bool { false }
}

func pixelImage(_ rows: [String], colors: [Character: NSColor], pixel: CGFloat) -> NSImage {
    let h = rows.count, w = rows.first?.count ?? 0
    return NSImage(size: NSSize(width: CGFloat(w) * pixel, height: CGFloat(h) * pixel), flipped: true) { _ in
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() {
                guard let c = colors[ch] else { continue }
                c.setFill()
                NSRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel).fill()
            }
        }
        return true
    }
}

// MARK: - Мячик

/// Мячик: можно схватить мышью и бросить. Пет бегает за ним и приносит обратно.
final class Ball: NSObject {
    let window: SpriteWindow
    private(set) var position: CGPoint   // центр нижнего края, AppKit
    private var velocity = CGVector.zero
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private(set) var isHeld = false       // в лапках у пета
    private(set) var lastMoved = CACurrentMediaTime()
    /// Когда мячик последний раз бросил пользователь (за мячиком, брошенным петом, он не бегает).
    private(set) var lastUserThrow = CACurrentMediaTime()
    private var dragOffset: CGPoint?
    private var dragSamples: [(t: TimeInterval, p: CGPoint)] = []
    private var monitors: [Any] = []
    let size: CGFloat

    var isResting: Bool { velocity == .zero && !isHeld && dragOffset == nil }

    init(at point: CGPoint, pixel: CGFloat) {
        let img = pixelImage([".RRR.", "RWRRR", "RRRRR", "RRRRr", ".rrr."],
                             colors: ["R": .systemRed, "r": NSColor(srgbRed: 0.6, green: 0.1, blue: 0.1, alpha: 1), "W": .white],
                             pixel: pixel)
        size = 5 * pixel
        window = SpriteWindow(size: NSSize(width: size, height: size), image: img, interactive: true)
        position = point
        super.init()
        let click = NSClickGestureRecognizer(target: self, action: #selector(noop))
        window.imageView.addGestureRecognizer(click)
        let pan = NSPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        window.imageView.addGestureRecognizer(pan)
        place()
        window.orderFrontRegardless()
    }

    @objc private func noop() {}

    /// Перетаскивание мышью и бросок со скоростью движения мыши.
    @objc private func pan(_ g: NSPanGestureRecognizer) {
        let mouse = NSEvent.mouseLocation
        switch g.state {
        case .began:
            isHeld = false
            velocity = .zero
            dragOffset = CGPoint(x: position.x - mouse.x, y: position.y - mouse.y)
            dragSamples = []
        case .changed:
            guard let o = dragOffset else { return }
            position = CGPoint(x: mouse.x + o.x, y: mouse.y + o.y)
            dragSamples.append((CACurrentMediaTime(), mouse))
            dragSamples.removeAll { CACurrentMediaTime() - $0.t > 0.1 }
            place()
        default:
            dragOffset = nil
            if let a = dragSamples.first, let b = dragSamples.last, b.t > a.t {
                let dt = CGFloat(b.t - a.t)
                throwWith(CGVector(dx: (b.p.x - a.p.x) / dt, dy: (b.p.y - a.p.y) / dt))
            } else {
                throwWith(.zero)
            }
        }
    }

    func throwWith(_ v: CGVector, byUser: Bool = true) {
        if byUser { lastUserThrow = CACurrentMediaTime() }
        isHeld = false
        velocity = CGVector(dx: max(-1600, min(1600, v.dx)), dy: max(-1600, min(1600, v.dy)))
        if velocity == .zero { velocity = CGVector(dx: 0, dy: -1) }
        lastMoved = CACurrentMediaTime()
        window.orderFrontRegardless()
        startTimer()
    }

    /// Пет взял мячик в лапки: мячик едет над его головой.
    func hold(at p: CGPoint) {
        isHeld = true
        velocity = .zero
        position = p
        place()
    }

    func remove() {
        timer?.invalidate()
        window.orderOut(nil)
    }

    private func place() {
        window.setFrameOrigin(NSPoint(x: (position.x - size / 2).rounded(), y: position.y.rounded()))
    }

    private func startTimer() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastTick, 0.05))
        lastTick = now
        guard !isHeld, dragOffset == nil else { return }
        let screens = NSScreen.screens.map(\.frame)
        guard let screen = screens.first(where: { $0.contains(CGPoint(x: position.x, y: max(position.y, $0.minY) + 1)) })
                ?? screens.first else { return }
        velocity.dy -= 2200 * dt
        position.x += velocity.dx * dt
        position.y += velocity.dy * dt
        // Отскоки от краёв экрана, пола и потолка.
        if position.x < screen.minX + size / 2 { position.x = screen.minX + size / 2; velocity.dx = abs(velocity.dx) * 0.6 }
        if position.x > screen.maxX - size / 2 { position.x = screen.maxX - size / 2; velocity.dx = -abs(velocity.dx) * 0.6 }
        if position.y + size > screen.maxY { position.y = screen.maxY - size; velocity.dy = -abs(velocity.dy) * 0.5 }
        if position.y <= screen.minY {
            position.y = screen.minY
            velocity.dy = abs(velocity.dy) > 120 ? abs(velocity.dy) * 0.55 : 0
            velocity.dx *= 0.92 // трение о пол
            if abs(velocity.dx) < 8 { velocity.dx = 0 }
        }
        place()
        if velocity == .zero {
            timer?.invalidate()
            timer = nil
        } else {
            lastMoved = now
        }
    }
}

// MARK: - Гости: мышка и бабочка

/// Пробегающий гость. Пет бежит за ним; поймал — гость исчезает с искрами.
final class Critter {
    enum Kind { case mouse, butterfly, blackCat }

    let kind: Kind
    let window: SpriteWindow
    private(set) var position: CGPoint
    private let speed: CGFloat
    private let dir: CGFloat
    private let baseY: CGFloat
    private var age: Double = 0
    private var frames: [NSImage]
    private let screen: CGRect

    init(kind: Kind, screen: CGRect, pixel: CGFloat) {
        self.kind = kind
        self.screen = screen
        dir = Bool.random() ? 1 : -1
        let gray = NSColor(white: 0.55, alpha: 1), pink = NSColor(srgbRed: 0.95, green: 0.6, blue: 0.7, alpha: 1)
        switch kind {
        case .mouse:
            frames = [
                pixelImage(["..GG...", ".GGGGK.", "GGGGGGP", ".G..G.."], colors: ["G": gray, "K": .black, "P": pink], pixel: pixel),
                pixelImage(["..GG...", ".GGGGK.", "GGGGGGP", "..GG..."], colors: ["G": gray, "K": .black, "P": pink], pixel: pixel),
            ]
            speed = 130
            baseY = screen.minY
        case .blackCat:
            let k = NSColor(white: 0.08, alpha: 1), y = NSColor.systemYellow
            frames = [
                pixelImage(["K...K.....", "KKKKK....K", "KYKYK...K.", "KKKKKKKKK.", ".K.K..K.K."], colors: ["K": k, "Y": y], pixel: pixel),
                pixelImage(["K...K.....", "KKKKK...K.", "KYKYK....K", "KKKKKKKKK.", "K...K.K..K"], colors: ["K": k, "Y": y], pixel: pixel),
            ]
            speed = 110
            baseY = screen.minY
        case .butterfly:
            let y = NSColor.systemYellow, o = NSColor.systemOrange
            frames = [
                pixelImage(["Y.K.Y", "YOKOY", ".OKO."], colors: ["Y": y, "O": o, "K": .black], pixel: pixel),
                pixelImage([".....", "YOKOY", "YOKOY"], colors: ["Y": y, "O": o, "K": .black], pixel: pixel),
            ]
            speed = 70
            baseY = screen.minY + .random(in: 90...170)
        }
        // Кадры нарисованы «лицом вправо»; для движения влево — зеркальные копии.
        if dir < 0 { frames = frames.map(Self.mirrored) }
        let size = frames[0].size
        window = SpriteWindow(size: size, image: frames[0], interactive: false)
        position = CGPoint(x: dir > 0 ? screen.minX - size.width : screen.maxX + size.width, y: baseY)
        place()
        window.orderFrontRegardless()
    }

    /// Двигает гостя; false — ушёл за край экрана.
    func step(dt: Double, fleeFrom petX: CGFloat?) -> Bool {
        age += dt
        var v = speed
        if let px = petX, abs(px - position.x) < 120 { v *= 1.8 } // убегает от пета
        position.x += dir * v * CGFloat(dt)
        if kind == .butterfly { position.y = baseY + CGFloat(sin(age * 3)) * 18 }
        window.imageView.image = frames[Int(age * 8) % frames.count]
        place()
        return position.x > screen.minX - 40 && position.x < screen.maxX + 40
    }

    func remove() {
        window.orderOut(nil)
    }

    private static func mirrored(_ img: NSImage) -> NSImage {
        NSImage(size: img.size, flipped: false) { rect in
            let t = NSAffineTransform()
            t.translateX(by: rect.width, yBy: 0)
            t.scaleX(by: -1, yBy: 1)
            t.concat()
            NSGraphicsContext.current?.imageInterpolation = .none
            img.draw(in: rect)
            return true
        }
    }

    private func place() {
        let w = window.frame.width
        window.setFrameOrigin(NSPoint(x: (position.x - w / 2).rounded(), y: position.y.rounded()))
    }
}

// MARK: - Погода

/// Погода раз в час через бесплатный Open-Meteo. Отправляется только название
/// города, которое пользователь сам вписал в настройках; без города запросов нет.
final class WeatherService {
    private(set) var current: WeatherKind?
    private(set) var temperature: Double?
    private(set) var status = "Погода выключена"
    var onChange: ((WeatherKind?) -> Void)?
    private var timer: Timer?
    private var coordinates: (city: String, lat: Double, lon: Double)?

    func start() {
        refresh()
        let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 120
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let city = Settings.shared.weatherCity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty else {
            current = nil
            status = "Погода выключена"
            onChange?(nil)
            return
        }
        if let c = coordinates, c.city == city {
            fetchForecast(lat: c.lat, lon: c.lon)
            return
        }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1"),
                            URLQueryItem(name: "language", value: "ru")]
        URLSession.shared.dataTask(with: comps.url!) { [weak self] data, _, _ in
            guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (obj["results"] as? [[String: Any]])?.first,
                  let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double else {
                DispatchQueue.main.async { self?.status = "Город «\(city)» не найден" }
                return
            }
            DispatchQueue.main.async {
                self?.coordinates = (city, lat, lon)
                self?.fetchForecast(lat: lat, lon: lon)
            }
        }.resume()
    }

    private func fetchForecast(lat: Double, lon: Double) {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [URLQueryItem(name: "latitude", value: String(lat)), URLQueryItem(name: "longitude", value: String(lon)),
                            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day")]
        URLSession.shared.dataTask(with: comps.url!) { [weak self] data, _, _ in
            guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cur = obj["current"] as? [String: Any],
                  let code = (cur["weather_code"] as? NSNumber)?.intValue,
                  let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue else {
                DispatchQueue.main.async { self?.status = "Не удалось получить погоду" }
                return
            }
            let isDay = ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1
            let kind: WeatherKind
            switch code {
            case 51...67, 80...82, 95...99: kind = .rain
            case 71...77, 85, 86: kind = .snow
            default:
                if temp < 5 { kind = .cold } else if code <= 1 && isDay && temp > 18 { kind = .sunny } else { kind = code <= 3 ? .clear : .cloudy }
            }
            DispatchQueue.main.async {
                self?.current = kind == .snow ? .cold : kind
                self?.temperature = temp
                self?.status = String(format: "Сейчас %.0f °C, %@", temp, Self.name(kind))
                self?.onChange?(self?.current)
            }
        }.resume()
    }

    private static func name(_ k: WeatherKind) -> String {
        switch k {
        case .clear: return "ясно"
        case .sunny: return "солнечно"
        case .cloudy: return "облачно"
        case .rain: return "дождь — пет с зонтиком"
        case .snow: return "снег — пет в шарфе"
        case .cold: return "холодно — пет в шарфе"
        }
    }
}


// MARK: - Клоны-субагенты

/// Маленькие копии пета, которые бегают рядом, пока работают субагенты Claude Code.
/// Таймер 20 fps работает только пока клоны есть.
final class Clones {
    private struct Clone {
        let window: SpriteWindow
        var offset: CGFloat
        var dir: CGFloat
    }

    private let pixel: CGFloat
    private var clones: [Clone] = []
    private var timer: Timer?
    private var anchor: (() -> NSRect?)?
    private var age: Double = 0
    private let images: [Bool: [NSImage]]

    init(pixel: CGFloat, color: PetColor) {
        self.pixel = pixel
        var imgs: [Bool: [NSImage]] = [:]
        for right in [true, false] {
            imgs[right] = [PetFrame.walk1, .walk2].map { Sprites.image($0, facingRight: right, pixel: pixel, color: color) }
        }
        images = imgs
    }

    func setCount(_ n: Int, anchor: @escaping () -> NSRect?) {
        self.anchor = anchor
        while clones.count < n {
            let w = SpriteWindow(size: Sprites.size(pixel: pixel), image: images[true]![0], interactive: false)
            w.orderFrontRegardless()
            let side: CGFloat = clones.count % 2 == 0 ? -1 : 1
            clones.append(Clone(window: w, offset: side * CGFloat(50 + 30 * (clones.count / 2)), dir: side))
        }
        while clones.count > n { clones.removeLast().window.orderOut(nil) }
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    private func tick() {
        age += 1.0 / 20.0
        guard let pet = anchor?() else { return }
        for i in clones.indices {
            // Бегают туда-сюда в 40–130 pt от пета.
            clones[i].offset += clones[i].dir * 2
            let a = abs(clones[i].offset)
            if a > 130 || a < 40 { clones[i].dir *= -1 }
            let frame = images[clones[i].dir > 0]![Int(age * 8 + Double(i)) % 2]
            clones[i].window.imageView.image = frame
            let x = pet.midX + clones[i].offset - frame.size.width / 2
            clones[i].window.setFrameOrigin(NSPoint(x: x.rounded(), y: pet.minY))
        }
    }

    func remove() {
        timer?.invalidate()
        timer = nil
        clones.forEach { $0.window.orderOut(nil) }
        clones = []
    }
}

// MARK: - Домик: кроватка, миска, коврик

/// Предметы домика из магазина. Стоят на полу главного экрана, их можно перетащить
/// мышью вдоль пола; положение запоминается.
final class HomeItems: NSObject {
    private var windows: [ShopItem: SpriteWindow] = [:]
    private let pixel: CGFloat
    /// Предметы переставили — пету нужны новые координаты.
    var onMove: (() -> Void)?
    private var dragOffset: CGFloat = 0

    init(pixel: CGFloat) {
        self.pixel = pixel
        super.init()
    }

    private static let homeItems: [ShopItem] = [.rug, .bed, .bowl]

    private var floor: CGRect { NSScreen.screens.first?.frame ?? .zero }

    /// Центр предмета по горизонтали (для пета).
    func x(of item: ShopItem) -> CGFloat? {
        windows[item].map { $0.frame.midX }
    }

    /// Показывает купленные предметы, убирает остальные.
    func sync(owned: Set<ShopItem>, visible: Bool) {
        for item in Self.homeItems {
            let want = visible && owned.contains(item)
            if want, windows[item] == nil {
                let img = Self.image(item, pixel: pixel)
                let w = SpriteWindow(size: img.size, image: img, interactive: true)
                // Чуть ниже окна пета, чтобы он стоял перед кроваткой и миской.
                w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
                let saved = UserDefaults.standard.object(forKey: "homeX-\(item.rawValue)") as? Double
                let defaultX = floor.midX + (item == .bed ? -260 : (item == .bowl ? 200 : -40))
                let cx = CGFloat(saved ?? Double(defaultX))
                w.setFrameOrigin(NSPoint(x: cx - img.size.width / 2, y: floor.minY))
                let pan = NSPanGestureRecognizer(target: self, action: #selector(drag(_:)))
                w.imageView.addGestureRecognizer(pan)
                w.imageView.identifier = NSUserInterfaceItemIdentifier(item.rawValue)
                w.orderFrontRegardless()
                windows[item] = w
                Diagnostics.shared.log("Домик: поставлен «\(item.title)»")
            } else if !want, let w = windows[item] {
                w.orderOut(nil)
                windows[item] = nil
            }
        }
        onMove?()
    }

    /// Перетаскивание вдоль пола (по горизонтали).
    @objc private func drag(_ g: NSPanGestureRecognizer) {
        guard let raw = g.view?.identifier?.rawValue, let item = ShopItem(rawValue: raw), let w = windows[item] else { return }
        let mouse = NSEvent.mouseLocation.x
        switch g.state {
        case .began:
            dragOffset = w.frame.midX - mouse
        case .changed:
            let cx = min(max(mouse + dragOffset, floor.minX + w.frame.width / 2), floor.maxX - w.frame.width / 2)
            w.setFrameOrigin(NSPoint(x: (cx - w.frame.width / 2).rounded(), y: floor.minY))
        default:
            UserDefaults.standard.set(Double(w.frame.midX), forKey: "homeX-\(item.rawValue)")
            onMove?()
        }
    }

    func removeAll() {
        windows.values.forEach { $0.orderOut(nil) }
        windows = [:]
    }

    private static func image(_ item: ShopItem, pixel: CGFloat) -> NSImage {
        let colors: [Character: NSColor] = [
            "N": NSColor(srgbRed: 0.58, green: 0.38, blue: 0.20, alpha: 1), "n": NSColor(srgbRed: 0.38, green: 0.24, blue: 0.12, alpha: 1),
            "B": NSColor(srgbRed: 0.24, green: 0.45, blue: 0.86, alpha: 1), "b": NSColor(srgbRed: 0.15, green: 0.30, blue: 0.62, alpha: 1),
            "W": NSColor(white: 0.97, alpha: 1), "G": NSColor(white: 0.45, alpha: 1), "g": NSColor(white: 0.75, alpha: 1),
            "R": NSColor(srgbRed: 0.75, green: 0.25, blue: 0.25, alpha: 1), "Y": NSColor(srgbRed: 0.98, green: 0.78, blue: 0.20, alpha: 1),
        ]
        switch item {
        case .bed:
            return pixelImage([
                "N...................",
                "N...................",
                "NWWW................",
                "NWWWBBBBBBBBBBBBBBBN",
                "NBBBBBBBBBBBBBBBBBBN",
                "NbbbbbbbbbbbbbbbbbbN",
                "NnnnnnnnnnnnnnnnnnnN",
                "n..................n",
            ], colors: colors, pixel: pixel)
        case .bowl:
            return pixelImage([
                ".NNNNNN.",
                "GggggggG",
                ".GggggG.",
                "..GGGG..",
            ], colors: colors, pixel: pixel)
        case .rug:
            return pixelImage([
                "RRRRRRRRRRRRRRRRRRRRRR",
                "RYRYRYRYRYRYRYRYRYRYRR",
                "RRRRRRRRRRRRRRRRRRRRRR",
            ], colors: colors, pixel: pixel)
        default:
            return NSImage()
        }
    }
}

// MARK: - Мини-игра «Лови печеньки»

/// 30 секунд сверху падают печеньки; пет бегает за курсором и ловит их.
final class CookieGame {
    private struct Cookie {
        let window: SpriteWindow
        var position: CGPoint
        let speed: CGFloat
    }

    static var best: Int { UserDefaults.standard.integer(forKey: "cookieBest") }

    private let screen: CGRect
    private let pixel: CGFloat
    private var cookies: [Cookie] = []
    private var timer: Timer?
    private var elapsed: Double = 0
    private var lastSpawn: Double = 0
    private(set) var caught = 0
    /// Рамка пета (для поимки), команда «беги к x», событие поимки и конец игры.
    var petFrame: (() -> NSRect?)?
    var chase: ((CGFloat) -> Void)?
    var onCatch: ((Int, CGPoint) -> Void)?
    var onEnd: ((Int, Bool) -> Void)?
    private let image: NSImage

    init(screen: CGRect, pixel: CGFloat) {
        self.screen = screen
        self.pixel = pixel
        image = pixelImage([".NNN.", "NnNNN", "NNNnN", "NnNNN", ".NNN."],
                           colors: ["N": NSColor(srgbRed: 0.58, green: 0.38, blue: 0.20, alpha: 1),
                                    "n": NSColor(srgbRed: 0.30, green: 0.18, blue: 0.08, alpha: 1)], pixel: pixel)
    }

    var isRunning: Bool { timer != nil }

    func start() {
        Diagnostics.shared.log("Мини-игра «Лови печеньки»: старт")
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let dt = 1.0 / 30.0
        elapsed += dt
        // Новая печенька каждые 0,6 с в первые 28 секунд.
        if elapsed - lastSpawn > 0.6, elapsed < 28 {
            lastSpawn = elapsed
            let x = CGFloat.random(in: (screen.minX + 40)...(screen.maxX - 40))
            let w = SpriteWindow(size: image.size, image: image, interactive: false)
            w.orderFrontRegardless()
            cookies.append(Cookie(window: w, position: CGPoint(x: x, y: screen.maxY - 40), speed: .random(in: 200...320)))
        }
        // Пет бежит за курсором (каждые 0,3 с).
        if Int(elapsed / 0.3) != Int((elapsed - dt) / 0.3) { chase?(NSEvent.mouseLocation.x) }

        let pet = petFrame?()?.insetBy(dx: 6, dy: 4)
        var i = 0
        while i < cookies.count {
            cookies[i].position.y -= cookies[i].speed * CGFloat(dt)
            let p = cookies[i].position
            cookies[i].window.setFrameOrigin(NSPoint(x: p.x - image.size.width / 2, y: p.y))
            if let pet, pet.contains(CGPoint(x: p.x, y: p.y + image.size.height / 2)) {
                caught += 1
                onCatch?(caught, p)
                cookies[i].window.orderOut(nil)
                cookies.remove(at: i)
                continue
            }
            if p.y < screen.minY - 20 {
                cookies[i].window.orderOut(nil)
                cookies.remove(at: i)
                continue
            }
            i += 1
        }
        if elapsed >= 30 { finish() }
    }

    func finish() {
        timer?.invalidate()
        timer = nil
        cookies.forEach { $0.window.orderOut(nil) }
        cookies = []
        let record = caught > Self.best
        if record { UserDefaults.standard.set(caught, forKey: "cookieBest") }
        Diagnostics.shared.log("Мини-игра: поймано \(caught)\(record ? " — новый рекорд" : "")")
        onEnd?(caught, record)
    }
}
