import CoreGraphics
import Foundation
import QuartzCore

/// Горизонтальная опора, на которой можно стоять: Dock, верх окна или строка
/// списка в приложении (например, чат в Telegram).
struct Ledge: Equatable {
    enum Kind { case dock, windowTop, row }
    var kind: Kind
    var minX: CGFloat
    var maxX: CGFloat
    var y: CGFloat
    /// Номер окна для верхнего края окна (чтобы ехать вместе с ним), иначе 0.
    var windowID = 0

    var width: CGFloat { maxX - minX }
}

/// Окно другого приложения на экране (от переднего к заднему в списке).
struct ScreenWindow: Equatable {
    var frame: CGRect
    var number: Int
    var pid: pid_t
}

/// Всё, обо что пет может опереться. Координаты AppKit, глобальные.
struct PetWorld {
    /// Окна других приложений (только в режиме взаимодействия).
    var windows: [ScreenWindow] = []
    var screens: [CGRect] = []
    /// Рамка Dock, если он сейчас виден. Верхняя кромка — «полка».
    var shelf: CGRect?
    var iconCenters: [CGFloat] = []
    /// Верхние края окон и строки списков (только в режиме взаимодействия).
    var platforms: [Ledge] = []

    var ledges: [Ledge] {
        var all = platforms
        if let s = shelf { all.append(Ledge(kind: .dock, minX: s.minX, maxX: s.maxX, y: s.maxY)) }
        return all
    }
}

enum PetMotion: Equatable {
    case idle, walking, air, landing, sitting, dragged, action
}

/// Сценки, во время которых пет стоит на месте (кроме переноски курсора).
enum PetAction: Equatable {
    case lookAround, sleep, stretch, dizzy, wave, hug, carry, typing, dance, coffee, think, facepalm, eat, sulk
    case hang, push, peek
    case hold   // показывает «скопированное» в поднятых лапках
    case raise  // поднял пустые лапки: ловит мячик, держит кубик или находку
    case smoke  // перекур
    case drink  // пьёт из кружки (бар по пятницам и субботам)
    case sneeze // чихает (зимой без шарфа)
    case howl   // воет на полную луну
    case gum    // надувает пузырь жвачки
    case driveIn // приезжает верхом на флешке
    case waveBye // машет вслед (без курсора над петом)
    case warm    // греет лапки у костра
    case duck    // держит резиновую уточку и кивает
    case coverEyes // опасная команда — закрыл глаза лапками
    case salute    // отдаёт честь (итог сессии)
    case ride   // окно под петом тащат — балансирует
    case lookUp // смотрит на уведомление
    case petted // гладят — жмурится
    case hourglass // помодоро: сидит с песочными часами
    case sweat     // процессор под нагрузкой
    case forgot    // сжатие контекста — «всё забыл»
    case knock     // «Claude ждёт тебя» — машет и стучит по экрану
    case earsCovered // громко — затыкает уши
    case box         // тащит коробку из «Загрузок»
    case sign        // стоит с табличкой-напоминанием
    case roll        // трюк «кувырок»
    case playDead    // трюк «притворись мёртвым»
    case tug         // перетягивает канат с другом
    case draw        // рисует мелком на полу
    case fish        // рыбачит, сидя на краю Dock
}

/// Трюки из меню. Первые разы пет сбивается; после трёх чистых исполнений трюк освоен.
enum Trick: String, CaseIterable {
    case roll, flip, playDead

    var title: String {
        switch self {
        case .roll: return "Кувырок"
        case .flip: return "Сальто"
        case .playDead: return "Притворись мёртвым"
        }
    }

    var attempts: Int { UserDefaults.standard.integer(forKey: "trick-\(rawValue)") }
    var cleanCount: Int { UserDefaults.standard.integer(forKey: "trickClean-\(rawValue)") }
    var isMastered: Bool { cleanCount >= 3 }

    /// Шанс чистого исполнения растёт с каждой попыткой: 0, 25, 50, 75%, дальше всегда чисто.
    func rollClean() -> Bool {
        attempts >= 4 || Double.random(in: 0..<1) < Double(attempts) * 0.25
    }

    func record(clean: Bool) {
        UserDefaults.standard.set(attempts + 1, forKey: "trick-\(rawValue)")
        if clean { UserDefaults.standard.set(cleanCount + 1, forKey: "trickClean-\(rawValue)") }
    }
}

/// Запас сил пета: от батареи и остатка лимитов.
enum PetEnergy {
    case normal, tired, exhausted
}

/// Простая физика и поведение пета. (x, y) — точка опоры: середина нижнего края.
final class PhysicsEngine {
    private(set) var x: CGFloat = 0
    private(set) var y: CGFloat = 0
    private(set) var vx: CGFloat = 0
    private(set) var vy: CGFloat = 0
    private(set) var motion: PetMotion = .air
    /// На чём стоит пет; nil — на полу (нижний край монитора).
    private(set) var ledge: Ledge?
    private(set) var facingRight = true
    private(set) var action: PetAction?

    /// Пауза: пет не ходит и не прыгает, но может оглядываться, спать и печатать.
    var paused = false
    /// Курсор над петом: машет лапкой (обычный режим) или обнимает курсор (взаимодействие).
    var hovered = false {
        didSet { if hovered != oldValue { hoverChanged() } }
    }
    /// Где курсор по горизонтали — чтобы поворачиваться к нему.
    var pointerX: CGFloat?
    /// Режим взаимодействия: реакции на курсор, Dock-иконки, окна, обнимашки.
    var interactive = false
    /// Можно ли брать курсор в руки (только в режиме взаимодействия).
    var allowCarry = true
    /// Пользователь сейчас печатает — пет садится за ноутбук.
    var typingActive = false
    /// Счётчик нажатий: каждое нажатие двигает лапку над клавиатурой.
    var keyPulse = 0
    /// Обстановка: время суток, музыка, запас сил.
    var isNight = false
    var isMorning = false
    var musicPlaying = false
    var energy: PetEnergy = .normal
    /// Claude Code или Codex сейчас работает — пет «думает» вместе с ним.
    var agentWorking = false
    /// Сессия Claude/Codex ждёт пользователя — стучит по экрану.
    var waitingAlert = false
    /// Сработало напоминание — стоит с табличкой, пока не кликнут.
    var holdingSign = false
    /// Пользователя долго нет — сидит у костра.
    var warming = false
    /// Режим «резиновой уточки» и счётчик кивков (каждое нажатие клавиши — кивок).
    var duckMode = false
    var duckPulse = 0
    /// Системная громкость на максимуме — иногда затыкает уши.
    var loud = false
    /// Выпито за вечер (от 2 — медленнее, от 3 — шатается и спотыкается) и похмелье наутро.
    var tipsy = 0
    var hangover = false
    /// Утро понедельника — ворчит и ходит медленнее.
    var monday = false
    /// Можно надувать жвачку, пока агент думает.
    var allowGum = true
    /// Пакман: иногда доходит до края экрана и выходит с противоположного.
    var pacman = false
    private var pacmanTrip = false
    private var wrapped = false

    /// true один раз — пет только что «прошёл сквозь» край экрана.
    func takeWrap() -> Bool {
        defer { wrapped = false }
        return wrapped
    }
    /// Характер дня и множитель скорости (модель сессии и т. п.).
    var personality: Personality?
    var speedFactor: CGFloat = 1
    /// Тихий режим — ходит медленнее.
    var quiet = false
    /// Идёт рабочая фаза помодоро — сидит с песочными часами.
    var focusing = false
    /// Голоден — иногда грустит.
    var hungry = false
    /// Можно толкать окна (отдельный переключатель, по умолчанию выключен).
    var allowPush = false
    /// Положение курсора в координатах AppKit (nil — не отслеживаем).
    var cursor: CGPoint? {
        didSet { trackCursorSpeed() }
    }

    var halfWidth: CGFloat = 32
    var height: CGFloat = 56

    let gravity: CGFloat = 2200
    let walkSpeed: CGFloat = 60
    let maxThrowSpeed: CGFloat = 1800

    private var timer: Double = 0
    private var animTime: Double = 0
    private var walkTarget: CGFloat?
    private var jumpTargetX: CGFloat?
    private var actionTime: Double = 0
    private var actionDuration: Double = 0
    private var celebrating = false
    private var hardLanding = false
    /// Бежит к иконке в Dock: быстрее идёт, а на месте радуется.
    private var cheerOnArrival = false
    /// Прибежав, оглядывается (например, смотрит на уведомление).
    private var lookOnArrival = false
    private var running = false
    /// Курсор рядом: в покое пет смотрит на него.
    private var watchingCursor = false
    private var lastCursor: CGPoint?
    private var lastCursorTime: CFTimeInterval = 0
    private var cursorSpeed: CGFloat = 0
    private var lastStartle: CFTimeInterval = 0
    /// Спрыгивая со строки вниз, пет пролетает сквозь опоры не ниже этой высоты.
    private var passBelowY: CGFloat?
    private var carryRolled = false
    private var lastCarry: CFTimeInterval = -100
    private var lookStartFacing = true
    /// Пета потрясли мышью — после приземления закружится голова.
    private var shaken = false
    /// После прыжка к уведомлению — смотреть на него.
    private var lookUpOnLanding = false
    private var lookUpTargetX: CGFloat = 0
    // Трюки с окнами
    private var lastWindowTrick: CFTimeInterval = -100
    private var trickWindow: ScreenWindow?
    private var trickDir: CGFloat = 1
    private var pendingPush: CGFloat = 0
    private var hangEdgeX: CGFloat = 0

    private var holdStill: Bool { paused || hovered }

    /// Стоит на Dock.
    var onShelf: Bool { ledge?.kind == .dock }
    /// Стоит на окне или строке приложения.
    var onPlatform: Bool { ledge != nil && ledge?.kind != .dock }
    var isCarryingCursor: Bool { motion == .action && action == .carry }

    /// Сценки покадровые и медленные, им хватает 8 fps; переноска курсора — движение.
    var wantsHighFrameRate: Bool {
        if antigravity { return true }
        switch motion {
        case .idle, .sitting: return false
        case .action: return action == .driveIn || action == .roll || action == .carry || action == .push || action == .peek || action == .ride || action == .box
        default: return true
        }
    }
    var isHeadingToShelf: Bool { jumpTargetX != nil || onShelf }

    // MARK: Внешнее управление

    func place(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
        vx = 0
        vy = 0
        ledge = nil
        motion = .air
    }

    func beginDrag() {
        antigravity = false
        clinging = false
        resetPlans()
        action = nil
        celebrating = false
        motion = .dragged
        ledge = nil
        vx = 0
        vy = 0
    }

    func drag(toX x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    func endDrag(vx: CGFloat, vy: CGFloat, shaken: Bool = false) {
        self.shaken = shaken
        self.vx = max(-maxThrowSpeed, min(maxThrowSpeed, vx))
        self.vy = max(-maxThrowSpeed, min(maxThrowSpeed, vy))
        if abs(self.vx) > 20 { facingRight = self.vx > 0 }
        motion = .air
    }

    /// Пользователь сам повёл мышь — пет отпускает курсор.
    func dropCursor() {
        if isCarryingCursor { setIdle(1) }
    }

    /// Гладят: жмурится пару секунд (можно и при наведении курсора).
    func petted() {
        guard motion != .air, motion != .dragged, action != .carry, action != .hang else { return }
        startAction(.petted, duration: 1.8)
    }

    /// Уведомление: подпрыгивает в его сторону, приземляется и смотрит на него.
    @discardableResult
    func noticeAbove(x tx: CGFloat) -> Bool {
        guard [.idle, .walking, .action, .sitting].contains(motion), !hovered,
              ![.typing, .carry, .hang, .push, .peek, .eat].contains(action) else { return false }
        action = nil
        resetPlans()
        facingRight = tx > x
        lookUpTargetX = tx
        lookUpOnLanding = true
        vx = max(-160, min(160, (tx - x) / 3))
        vy = 560
        ledge = nil
        motion = .air
        return true
    }

    /// Бежит по своей опоре к точке x и там оглядывается.
    @discardableResult
    func runTo(x tx: CGFloat, world: PetWorld) -> Bool {
        guard [.idle, .walking, .action, .sitting].contains(motion), !hovered,
              action != .typing, action != .carry, action != .hang else { return false }
        let target: CGFloat
        if let l = ledge {
            target = min(max(tx, l.minX + 16), l.maxX - 16)
        } else if let screen = currentScreen(world) {
            target = clampX(tx, in: screen)
        } else {
            return false
        }
        action = nil
        walk(to: target)
        running = true
        lookOnArrival = true
        return true
    }

    /// Ест печеньку (покормили из меню или бросили на пета файл).
    func eat() {
        guard motion != .dragged, motion != .air else { return }
        hovered = false
        // Есть миска домика и пет на полу — сначала идёт к ней.
        if let bx = bowlX, ledge == nil, abs(bx - x) > 12 {
            walk(to: bx)
            eatOnArrival = true
            return
        }
        startAction(.eat, duration: 2.4)
    }

    /// Где стоят кроватка и миска домика (на полу), nil — нет.
    var bedX: CGFloat?
    var bowlX: CGFloat?
    private var sleepOnArrival: Double?
    private var eatOnArrival = false

    /// Засыпает; если есть кроватка и пет на полу — сначала идёт к ней.
    private func startSleep(duration: Double) {
        if let bx = bedX, ledge == nil, !paused, abs(bx - x) > 12 {
            walk(to: bx)
            sleepOnArrival = duration
            return
        }
        startAction(.sleep, duration: duration)
    }

    /// Короткая сценка на месте, если пет свободен (не в полёте, не несёт и не печатает).
    func perform(_ a: PetAction, duration: Double) {
        guard [.idle, .walking, .action].contains(motion), !hovered,
              ![.carry, .typing, .hang, .push, .peek, .eat].contains(action) else { return }
        startAction(a, duration: duration)
    }

    /// Хватается за голову (ошибка у Claude).
    func facepalm() {
        guard [.idle, .walking, .action].contains(motion), action != .carry, action != .typing, !hovered else { return }
        startAction(.facepalm, duration: 1.8)
    }

    /// Начинает думать сразу (агент только что взялся за работу).
    func startThinking() {
        guard [.idle, .walking].contains(motion), !hovered else { return }
        startAction(.think, duration: .random(in: 4...8))
    }

    /// Радостный подпрыгивающий прыжок на месте (например, при запуске приложения).
    func celebrate() {
        guard motion == .idle || motion == .walking || motion == .action else { return }
        // Ворчун радуется через раз.
        if personality == .grumpy && Bool.random() { return }
        hopForJoy()
    }

    /// Прыгает на опору (например, рядом с кареткой).
    @discardableResult
    func hopOnto(_ l: Ledge) -> Bool {
        guard [.idle, .walking, .sitting].contains(motion), !hovered, !antigravity,
              ![.carry, .typing, .hang, .push, .peek, .sign].contains(action) else { return false }
        resetPlans()
        action = nil
        jump(toX: (l.minX + l.maxX) / 2, topY: l.y)
        return true
    }

    // MARK: Прятки

    /// Мгновенно переносит стоящего пета в точку на полу (прятки).
    func teleport(x nx: CGFloat, y ny: CGFloat) {
        resetPlans()
        action = nil
        x = nx
        y = ny
        vx = 0
        vy = 0
        ledge = nil
        motion = .idle
        timer = 2
    }

    // MARK: Флешка

    private var driveFrom: CGFloat = 0
    private var driveTo: CGFloat = 0

    /// Въезжает по полу от края экрана к точке toX (флешку рисует контроллер).
    @discardableResult
    func driveIn(fromX: CGFloat, toX: CGFloat, duration: Double) -> Bool {
        guard ledge == nil, [.idle, .walking, .action, .sitting].contains(motion), !hovered, !antigravity,
              ![.carry, .typing, .hang, .push, .peek, .sign].contains(action) else { return false }
        driveFrom = fromX
        driveTo = toX
        x = fromX
        facingRight = toX > fromX
        startAction(.driveIn, duration: duration)
        return true
    }

    // MARK: Рыбалка

    private var fishDone = false

    /// Сидит на краю Dock — закидывает удочку на `duration` секунд.
    @discardableResult
    func startFishing(duration: Double) -> Bool {
        guard motion == .sitting, onShelf, !hovered else { return false }
        startAction(.fish, duration: duration)
        return true
    }

    /// true один раз — когда рыбалка дошла до конца (а не была прервана).
    func takeFishResult() -> Bool {
        defer { fishDone = false }
        return fishDone
    }

    // MARK: Игры с другом

    private var isFreeForGame: Bool {
        [.idle, .walking, .action, .sitting].contains(motion) && !hovered && !antigravity
            && ![.carry, .typing, .hang, .push, .peek, .sign, .eat, .knock].contains(action)
    }

    /// Чехарда: высокий прыжок через друга в точку tx на той же высоте.
    @discardableResult
    func leap(toX tx: CGFloat) -> Bool {
        guard isFreeForGame else { return false }
        resetPlans()
        action = nil
        vy = 640
        vx = (tx - x) / (2 * vy / gravity)
        facingRight = vx > 0
        celebrating = true
        ledge = nil
        motion = .air
        return true
    }

    /// Перетягивание каната: упирается лицом к другу.
    @discardableResult
    func tug(facingRight r: Bool, duration: Double) -> Bool {
        guard isFreeForGame else { return false }
        facingRight = r
        startAction(.tug, duration: duration)
        return true
    }

    // MARK: Антигравитация

    /// Пет «падает» вверх и ходит вниз головой по нижней кромке menu bar.
    private(set) var antigravity = false
    private var clinging = false
    private var ceilingY: CGFloat = 0
    private var ceilingMinX: CGFloat = 0
    private var ceilingMaxX: CGFloat = 0
    /// Сейчас идёт по потолку вниз головой (картинку переворачивает контроллер).
    var walkingOnCeiling: Bool { antigravity && clinging }

    @discardableResult
    func startAntigravity(ceiling: CGFloat, minX: CGFloat, maxX: CGFloat) -> Bool {
        guard motion != .dragged, !antigravity else { return false }
        resetPlans()
        action = nil
        celebrating = false
        flipping = false
        antigravity = true
        clinging = false
        ceilingY = ceiling
        ceilingMinX = minX + halfWidth
        ceilingMaxX = maxX - halfWidth
        vx = 0
        vy = 150
        ledge = nil
        motion = .air
        return true
    }

    /// Гравитация вернулась — падает и, приземлившись, кружится голова.
    func stopAntigravity() {
        guard antigravity else { return }
        antigravity = false
        clinging = false
        vx = 0
        vy = 0
        shaken = true
        motion = .air
    }

    private func antigravityStep(dt: CGFloat) {
        if !clinging {
            vy += gravity * 0.6 * dt
            y += vy * dt
            if y + height >= ceilingY {
                y = ceilingY - height
                vy = 0
                clinging = true
                facingRight = Bool.random()
            }
            return
        }
        let dir: CGFloat = facingRight ? 1 : -1
        let nx = x + dir * walkSpeed * 1.2 * dt
        if nx <= ceilingMinX || nx >= ceilingMaxX || Double.random(in: 0..<1) < 0.004 {
            facingRight.toggle()
        } else {
            x = nx
        }
    }

    // MARK: Трюки

    private var flipping = false
    private var trickClean = true

    /// Начинает трюк; false — пет сейчас занят.
    @discardableResult
    func trick(_ t: Trick, clean: Bool) -> Bool {
        guard [.idle, .walking, .action, .sitting].contains(motion), !hovered,
              ![.carry, .typing, .hang, .push, .peek, .sign, .eat].contains(action) else { return false }
        trickClean = clean
        switch t {
        case .roll:
            startAction(.roll, duration: 1.2)
        case .playDead:
            startAction(.playDead, duration: clean ? 4 : 2.2)
        case .flip:
            resetPlans()
            action = nil
            celebrating = false
            flipping = true
            vx = 0
            vy = 760
            ledge = nil
            motion = .air
        }
        return true
    }

    /// Кувырок вперёд по своей опоре; неудачный — в конце кружится голова.
    private func rollStep(dt: CGFloat, world: PetWorld) {
        let dir: CGFloat = facingRight ? 1 : -1
        let nx = x + dir * 70 * dt
        var canMove = true
        if let l = ledge {
            canMove = nx > l.minX + 6 && nx < l.maxX - 6
        } else if let g = ground(atX: nx + dir * halfWidth * 0.6, fromY: y, world: world, includeLedges: false) {
            canMove = abs(g.y - y) < 1
        } else {
            canMove = false
        }
        if canMove { x = nx }
        guard actionTime >= actionDuration else { return }
        if trickClean { setIdle(1.5) } else { startAction(.dizzy, duration: 1.6) }
    }

    // MARK: Кадр анимации

    var frame: PetFrame {
        if antigravity { return clinging ? (Int(animTime * 8) % 2 == 0 ? .walk1 : .walk2) : .jump }
        let blinking = animTime.truncatingRemainder(dividingBy: 3.3) < 0.18
        switch motion {
        case .idle: return watchingCursor && !blinking ? .look : (blinking ? .blink : .idle)
        case .walking: return Int(animTime * 8) % 2 == 0 ? .walk1 : .walk2
        case .air:
            if flipping { return [.roll1, .roll2, .roll3, .roll4][Int(animTime * 14) % 4] }
            return celebrating ? .cheer : (vy > 0 ? .jump : .fall)
        case .dragged: return .fall
        case .landing: return .land
        case .sitting: return blinking ? .sitBlink : .sit
        case .action:
            switch action {
            case .lookAround: return .look
            case .sleep: return Int(actionTime / 0.9) % 2 == 0 ? .sleep1 : .sleep2
            case .stretch: return actionTime > 0.25 && actionTime < actionDuration - 0.25 ? .stretch : .idle
            case .dizzy: return Int(actionTime * 5) % 2 == 0 ? .dizzy1 : .dizzy2
            case .wave: return Int(actionTime * 4) % 2 == 0 ? .wave1 : .wave2
            case .hug: return Int(actionTime * 1.5) % 2 == 0 ? .hug1 : .hug2
            case .carry: return Int(animTime * 8) % 2 == 0 ? .carry1 : .carry2
            case .typing: return keyPulse % 2 == 0 ? .type1 : .type2
            case .dance: return Int(actionTime * 2.5) % 2 == 0 ? .dance1 : .dance2
            case .coffee: return Int(actionTime / 1.2) % 2 == 0 ? .coffee1 : .coffee2
            case .think: return [.think1, .think2, .think3][Int(actionTime * 2.5) % 3]
            case .facepalm: return .facepalm
            case .eat: return Int(actionTime * 4) % 2 == 0 ? .eat1 : .eat2
            case .sulk: return .sad
            case .hang: return Int(actionTime * 2) % 2 == 0 ? .hang1 : .hang2
            case .hold: return .present
            case .raise: return .raised
            case .driveIn: return .raised
            case .coverEyes: return .coverEyes
            case .salute: return .salute
            case .duck: return duckPulse % 2 == 0 ? .duck1 : .duck2
            case .warm: return Int(actionTime / 1.5) % 2 == 0 ? .warm1 : .warm2
            case .waveBye: return Int(actionTime * 4) % 2 == 0 ? .wave1 : .wave2
            case .gum:
                if actionTime < 0.9 { return .gum1 }
                if actionTime < 1.8 { return .gum2 }
                if actionTime < 2.8 { return .gum3 }
                return .gumSplat
            case .howl: return Int(actionTime * 2) % 2 == 0 ? .lookUp : .cheer
            case .sneeze: return actionTime < 0.5 ? .petted : .sneeze
            case .smoke: return Int(actionTime / 1.6) % 2 == 0 ? .smoke1 : .smoke2
            case .drink: return Int(actionTime / 1.2) % 2 == 0 ? .drink1 : .drink2
            case .ride: return .fall
            case .lookUp: return .lookUp
            case .petted: return .petted
            case .hourglass: return Int(actionTime / 2) % 2 == 0 ? .hourglass1 : .hourglass2
            case .sweat: return Int(actionTime * 3) % 2 == 0 ? .sweat1 : .sweat2
            case .forgot: return .forgot
            case .knock: return Int(actionTime * 3) % 2 == 0 ? .knock1 : .knock2
            case .earsCovered: return .earsCovered
            case .box: return Int(animTime * 8) % 2 == 0 ? .box1 : .box2
            case .sign: return Int(actionTime * 1.2) % 2 == 0 ? .sign1 : .sign2
            case .roll: return [.roll1, .roll2, .roll3, .roll4][Int(actionTime * 10) % 4]
            case .fish: return Int(actionTime / 0.8) % 2 == 0 ? .fish1 : .fish2
            case .draw: return Int(actionTime * 4) % 2 == 0 ? .draw1 : .draw2
            case .tug: return Int(actionTime * 3) % 2 == 0 ? .push1 : .push2
            case .playDead: return !trickClean && actionTime > 1.4 ? .petted : .dead
            case .push: return Int(actionTime * 6) % 2 == 0 ? .push1 : .push2
            case .peek:
                if actionTime > 0.8 && actionTime < 2.8 { return .look }
                return Int(animTime * 8) % 2 == 0 ? .walk1 : .walk2
            case nil: return .idle
            }
        }
    }

    // MARK: Шаг симуляции

    func step(dt: Double, world: PetWorld) {
        animTime += dt
        let t = CGFloat(dt)
        if antigravity {
            antigravityStep(dt: t)
            return
        }

        switch motion {
        case .dragged:
            return

        case .idle:
            guard checkSupport(world) else { return }
            if holdingSign { startAction(.sign, duration: .infinity); return }
            if duckMode { startAction(.duck, duration: .infinity); return }
            if hovered { startHoverAction(); return }
            if warming { startAction(.warm, duration: .infinity); return }
            if waitingAlert { startAction(.knock, duration: .infinity); return }
            if wantsToType { startAction(.typing, duration: .infinity); return }
            if focusing { startAction(.hourglass, duration: .infinity); return }
            if !paused && reactToCursor(world) { return }
            timer -= dt
            if timer <= 0 { paused ? decideStill() : decide(world) }

        case .walking:
            guard checkSupport(world) else { return }
            if holdingSign { startAction(.sign, duration: .infinity); return }
            if hovered { startHoverAction(); return }
            if wantsToType { startAction(.typing, duration: .infinity); return }
            if paused { setIdle(0.5); return }
            walk(dt: t, world: world)

        case .action:
            guard checkSupport(world) else { return }
            actionTime += dt
            switch action {
            case .wave, .hug:
                if let px = pointerX, abs(px - x) > 4 { facingRight = px > x }
                if !hovered { setIdle(1); return }
                // Подержав курсор в объятиях, иногда берёт его в лапки и несёт.
                if action == .hug, !carryRolled, actionTime > 2.5 {
                    carryRolled = true
                    let now = CACurrentMediaTime()
                    if allowCarry, interactive, now - lastCarry > 20, Bool.random() {
                        lastCarry = now
                        facingRight = Bool.random()
                        startAction(.carry, duration: .random(in: 1.4...2.2))
                    }
                }
                return
            case .carry, .box:
                carryStep(dt: t, world: world)
                return
            case .hang:
                if actionTime >= actionDuration { finishHang() }
                return
            case .push:
                pushStep(dt: t, world: world)
                return
            case .peek:
                peekStep(dt: t)
                return
            case .sign:
                if !holdingSign { setIdle(1) }
                return
            case .warm:
                if !warming || hovered || holdingSign || duckMode { setIdle(1) }
                return
            case .duck:
                if !duckMode { setIdle(1) }
                return
            case .roll:
                rollStep(dt: t, world: world)
                return
            case .driveIn:
                let k = CGFloat(min(1, actionTime / actionDuration))
                x = driveFrom + (driveTo - driveFrom) * k
                if actionTime >= actionDuration { setIdle(1.5) }
                return
            case .fish:
                if hovered { startHoverAction(); return }
                if actionTime >= actionDuration {
                    fishDone = true
                    setIdle(1)
                }
                return
            case .knock:
                if hovered { startHoverAction(); return }
                if !waitingAlert { setIdle(1) }
                return
            case .typing:
                if hovered { startHoverAction(); return }
                if waitingAlert { startAction(.knock, duration: .infinity); return }
                if !typingActive { setIdle(.random(in: 1...2.5)) }
                return
            case .hourglass:
                if hovered { startHoverAction(); return }
                if waitingAlert { startAction(.knock, duration: .infinity); return }
                if wantsToType { startAction(.typing, duration: .infinity); return }
                if !focusing { setIdle(1) }
                return
            case .lookAround:
                // Оглядывается: разворачивается туда-сюда.
                let turn = Int(actionTime / 0.7) % 2 == 1
                facingRight = turn != lookStartFacing
            default:
                break
            }
            if wantsToType && action != .dizzy { startAction(.typing, duration: .infinity); return }
            if actionTime >= actionDuration { setIdle(.random(in: 0.8...2.5)) }

        case .air:
            fly(dt: t, world: world)

        case .landing:
            timer -= dt
            if timer <= 0 {
                if (hardLanding || shaken) && !hovered {
                    hardLanding = false
                    shaken = false
                    cheerOnArrival = false
                    startAction(.dizzy, duration: 1.8)
                } else if lookUpOnLanding {
                    lookUpOnLanding = false
                    facingRight = lookUpTargetX > x
                    startAction(.lookUp, duration: 2.8)
                } else if cheerOnArrival && onShelf {
                    cheerOnArrival = false
                    hopForJoy()
                } else if let l = ledge, !holdStill && !wantsToType {
                    strollOn(l)
                } else {
                    setIdle(.random(in: 0.8...3))
                }
            }

        case .sitting:
            guard checkSupport(world) else { return }
            if holdStill { return }
            if wantsToType { startAction(.typing, duration: .infinity); return }
            timer -= dt
            if timer <= 0 {
                if onPlatform, Bool.random(), let l = ledge {
                    facingRight.toggle()
                    strollOn(l)
                } else {
                    hopOff()
                }
            }
        }
    }

    private var wantsToType: Bool { typingActive && !hovered }

    /// Возвращает пета на экран, если он оказался за пределами всех мониторов
    /// (например, после отключения монитора или смены разрешения).
    func rescueIfNeeded(world: PetWorld) {
        guard !world.screens.isEmpty else { return }
        if world.screens.contains(where: { $0.insetBy(dx: -1, dy: -1).contains(CGPoint(x: x, y: y + 1)) }) { return }
        let nearest = world.screens.min { distance(from: $0) < distance(from: $1) }!
        x = min(max(x, nearest.minX + halfWidth), nearest.maxX - halfWidth)
        y = min(max(y, nearest.minY), nearest.maxY - height)
        ledge = nil
        resetPlans()
        motion = .air
    }

    // MARK: Ходьба и полёт

    private func walk(dt: CGFloat, world: PetWorld) {
        let dir: CGFloat = facingRight ? 1 : -1
        let mood: CGFloat = personality == .lazy ? 0.8 : (personality == .fidget ? 1.3 : 1)
        let base = running ? walkSpeed * 2.4 : (energy == .normal && !quiet ? walkSpeed : walkSpeed * 0.55)
        let booze: CGFloat = (tipsy >= 2 ? 0.8 : 1) * (hangover ? 0.7 : 1) * (monday ? 0.8 : 1)
        let speed = base * mood * speedFactor * booze
        // Навеселе иногда сбивается с курса.
        if tipsy >= 3 && !running && Double.random(in: 0..<1) < 0.006 {
            // Пара шагов в другую сторону — и остановится, как обычно у цели.
            facingRight.toggle()
            walkTarget = x + (facingRight ? 1 : -1) * .random(in: 30...90)
            return
        }
        let nx = x + dir * speed * dt

        if let l = ledge {
            let left = l.minX + 6
            let right = l.maxX - 6
            if nx <= left || nx >= right {
                x = min(max(nx, left), right)
                // На краю Dock всегда садится; на краю окна или строки — по настроению.
                let r = Double.random(in: 0..<1)
                if l.kind == .dock || r < 0.3 {
                    motion = .sitting
                    timer = .random(in: 2...5)
                } else if l.kind == .windowTop && r < 0.5 {
                    startHang(edgeX: dir > 0 ? l.maxX : l.minX, dir: dir)
                } else if r < 0.75 {
                    facingRight.toggle()
                    walkTarget = nil
                } else {
                    hopOff()
                }
                return
            }
            x = nx
        } else {
            if tryWindowTrick(nx: nx, dir: dir, world: world) { return }
            // Соседний монитор выше — запрыгивает на его нижний край.
            let ahead = nx + dir * halfWidth * 0.6
            if ground(atX: ahead, fromY: y, world: world, includeLedges: false) == nil,
               let next = world.screens.first(where: { ahead >= $0.minX && ahead < $0.maxX && $0.minY > y + 2 && $0.minY - y < 450 }) {
                jump(toX: min(max(nx + dir * 90, next.minX + halfWidth), next.maxX - halfWidth), topY: next.minY)
                return
            }
            // Впереди нет пола (край монитора) — разворачиваемся.
            guard ground(atX: nx + dir * halfWidth * 0.6, fromY: y, world: world, includeLedges: false) != nil else {
                facingRight.toggle()
                walkTarget = nil
                jumpTargetX = nil
                return
            }
            x = nx
            // Соседний монитор ниже: шагнули в пустоту и падаем.
            if let g = ground(atX: x, fromY: y, world: world, includeLedges: false), g.y < y - 1 {
                startFalling()
                return
            }
        }

        if let target = walkTarget, dir > 0 ? x >= target : x <= target {
            x = target
            walkTarget = nil
            // Пакман: дошёл до края — появляется у противоположного и идёт дальше в ту же сторону.
            if pacmanTrip, ledge == nil, let screen = currentScreen(world) {
                pacmanTrip = false
                x = dir > 0 ? screen.minX + halfWidth : screen.maxX - halfWidth
                wrapped = true
                walk(to: clampX(x + dir * .random(in: 80...240), in: screen))
                return
            }
            if let jx = jumpTargetX, let shelf = world.shelf, ledge == nil {
                jumpTargetX = nil
                jump(toX: jx, topY: shelf.maxY)
            } else if cheerOnArrival {
                cheerOnArrival = false
                running = false
                hopForJoy()
            } else if lookOnArrival {
                lookOnArrival = false
                startLookAround()
            } else if let d = sleepOnArrival {
                sleepOnArrival = nil
                startAction(.sleep, duration: d)
            } else if eatOnArrival {
                eatOnArrival = false
                startAction(.eat, duration: 2.4)
            } else {
                setIdle(.random(in: 1...4))
            }
        }
    }

    private func fly(dt: CGFloat, world: PetWorld) {
        vy -= gravity * dt
        var nx = x + vx * dt
        var ny = y + vy * dt

        // Боковые стенки — края мониторов.
        let leftInside = world.screens.contains { nx - halfWidth * 0.5 >= $0.minX && nx - halfWidth * 0.5 < $0.maxX }
        let rightInside = world.screens.contains { nx + halfWidth * 0.5 > $0.minX && nx + halfWidth * 0.5 <= $0.maxX }
        if !(leftInside && rightInside) {
            vx = -vx * 0.5
            nx = x
        }
        // Потолок — верх монитора.
        if let top = world.screens.filter({ nx >= $0.minX && nx < $0.maxX }).map(\.maxY).max(),
           ny + height > top, vy > 0 {
            ny = top - height
            vy = 0
        }

        if vy <= 0, let g = ground(atX: nx, fromY: y, world: world, includeLedges: true), ny <= g.y {
            // Падение с большой скоростью (бросок, прыжок с высоты) — кружится голова.
            hardLanding = vy < -1300 || (tipsy >= 3 && Double.random(in: 0..<1) < 0.25)
            if flipping {
                // Сальто: неудачное заканчивается головокружением.
                flipping = false
                if !trickClean { hardLanding = true }
            }
            celebrating = false
            passBelowY = nil
            x = nx
            y = g.y
            vx = 0
            vy = 0
            ledge = g.ledge
            motion = .landing
            timer = 0.18
            return
        }
        x = nx
        y = ny

        // Под петом нет ни одного экрана — подстраховка от вечного падения.
        if let lowest = world.screens.map(\.minY).min(), y < lowest - 400 {
            rescueIfNeeded(world: world)
        }
    }

    // MARK: Решения

    /// Решения, которые зависят от настроения и обстановки, — общие для любой опоры.
    private func decideByMood() -> Bool {
        let r = Double.random(in: 0..<1)
        if monday && r < 0.15 {
            startAction(.sulk, duration: .random(in: 2...4))
            return true
        }
        if hangover && r < 0.3 {
            startAction(.sulk, duration: .random(in: 3...5))
            return true
        }
        if tipsy >= 4 && r < 0.3 {
            startSleep(duration: .random(in: 10...20))
            return true
        }
        if loud && r < 0.35 {
            startAction(.earsCovered, duration: 3)
            return true
        }
        // Характер дня: лентяй чаще спит, непоседа чаще подпрыгивает.
        if personality == .lazy && r < 0.3 {
            startSleep(duration: .random(in: 8...20))
            return true
        }
        if personality == .fidget && r < 0.25 {
            hopForJoy()
            return true
        }
        if energy == .exhausted {
            startSleep(duration: .random(in: 20...40))
            return true
        }
        if hungry && r < 0.2 {
            startAction(.sulk, duration: .random(in: 3...5))
            return true
        }
        if agentWorking && allowGum && r < 0.12 {
            startAction(.gum, duration: 4.4)
            return true
        }
        if agentWorking && r < 0.6 {
            startAction(.think, duration: .random(in: 4...8))
            return true
        }
        if musicPlaying && r < 0.45 {
            startAction(.dance, duration: .random(in: 4...8))
            return true
        }
        if isMorning && r < 0.1 {
            startAction(.coffee, duration: .random(in: 4...6))
            return true
        }
        if (isNight || energy == .tired) && r < 0.25 {
            startSleep(duration: .random(in: 8...18))
            return true
        }
        return false
    }

    private func decide(_ world: PetWorld) {
        if decideByMood() { return }
        if let l = ledge {
            l.kind == .dock ? decideOnDock() : decideOnPlatform(world)
            return
        }

        let roll = Double.random(in: 0..<1)
        let screen = currentScreen(world)

        if interactive, let c = cursor, let screen, screen.contains(c) {
            let dx = c.x - x
            let dy = c.y - y
            // Курсор прямо над головой — пытается допрыгнуть.
            if abs(dx) < 50 && dy > height + 10 && dy < 320 && Double.random(in: 0..<1) < 0.7 {
                reachFor(c)
                return
            }
            // Курсор внизу экрана поодаль — бежит к нему.
            if abs(dx) > 70 && abs(dx) < 700 && dy < 320 && Double.random(in: 0..<1) < 0.6 {
                walk(to: clampX(c.x - (dx > 0 ? 36 : -36), in: screen))
                return
            }
        }

        // Режим взаимодействия: запрыгивает на окно или строку приложения поблизости.
        if interactive, Double.random(in: 0..<1) < 0.3, let target = reachablePlatform(world) {
            let tx = min(max(x + .random(in: -60...60), target.minX + 20), target.maxX - 20)
            jump(toX: tx, topY: target.y)
            return
        }

        // Пакман: на одиночном краю (без соседнего монитора) идёт к краю, чтобы выйти с другой стороны.
        if pacman, roll > 0.975, let screen {
            let right = Bool.random()
            let neighbour = world.screens.contains { right ? abs($0.minX - screen.maxX) < 2 : abs($0.maxX - screen.minX) < 2 }
            if !neighbour {
                pacmanTrip = true
                walk(to: right ? screen.maxX - halfWidth : screen.minX + halfWidth)
                return
            }
        }
        if roll < 0.3, let shelf = world.shelf, let screen,
           screen.intersects(shelf), shelf.maxY > y + 10, shelf.width > halfWidth {
            let icons = world.iconCenters.filter { $0 > shelf.minX + 12 && $0 < shelf.maxX - 12 }
            let target = icons.randomElement() ?? CGFloat.random(in: (shelf.minX + 12)...(shelf.maxX - 12))
            // Разбег: точка в 30–120 pt от цели с той стороны, где стоит пет.
            let side: CGFloat = x < target ? -1 : 1
            let start = clampX(target + side * .random(in: 30...120), in: screen)
            jumpTargetX = target
            if abs(start - x) < 4 {
                jumpTargetX = nil
                jump(toX: target, topY: shelf.maxY)
            } else {
                walk(to: start)
            }
            return
        }

        // Иногда идёт на соседний монитор (стык по горизонтали).
        if roll < 0.65, let screen, Double.random(in: 0..<1) < 0.3,
           let next = world.screens.first(where: { abs($0.minX - screen.maxX) < 2 || abs($0.maxX - screen.minX) < 2 }) {
            let target = next.minX >= screen.maxX - 2 ? next.minX + .random(in: 80...300) : next.maxX - .random(in: 80...300)
            walk(to: clampX(target, in: next))
            return
        }
        if roll < 0.65, let screen {
            let distance = CGFloat.random(in: 80...360) * (Bool.random() ? 1 : -1)
            walk(to: clampX(x + distance, in: screen))
        } else if roll < 0.75 {
            startLookAround()
        } else if roll < 0.82 {
            startAction(.stretch, duration: 1.4)
        } else if roll < 0.88 {
            startSleep(duration: .random(in: 6...14))
        } else {
            setIdle(.random(in: 2...6))
        }
    }

    private func decideOnDock() {
        let r = Double.random(in: 0..<1)
        if r < 0.55 {
            facingRight = Bool.random()
            walkTarget = nil
            motion = .walking
        } else if r < 0.7 {
            startLookAround()
        } else if r < 0.8 {
            startAction(.stretch, duration: 1.4)
        } else {
            setIdle(.random(in: 1.5...4))
        }
    }

    /// Прогулка по опоре: обычно до случайной точки (потом остановится подумать),
    /// иногда до самого края.
    private func strollOn(_ l: Ledge) {
        let left = l.minX + 16
        let right = l.maxX - 16
        if l.kind != .dock, right - left > 40, Double.random(in: 0..<1) < 0.7 {
            let target = min(max(x + .random(in: 60...250) * (Bool.random() ? 1 : -1), left), right)
            walk(to: target)
        } else {
            facingRight = Bool.random()
            walkTarget = nil
            motion = .walking
        }
    }

    /// На окне или строке: гуляет вдоль, спрыгивает на строку ниже, запрыгивает выше.
    private func decideOnPlatform(_ world: PetWorld) {
        let r = Double.random(in: 0..<1)
        if r < 0.35, let l = ledge {
            strollOn(l)
        } else if r < 0.55 {
            dropThrough()
        } else if r < 0.7, let up = platformAbove(world) {
            jump(toX: min(max(x, up.minX + 20), up.maxX - 20), topY: up.y)
        } else if r < 0.82 {
            startLookAround()
        } else if r < 0.88 {
            startAction(.sleep, duration: .random(in: 6...14))
        } else {
            setIdle(.random(in: 1.5...4))
        }
    }

    /// На паузе пет не уходит с места, но не замирает совсем.
    private func decideStill() {
        let r = Double.random(in: 0..<1)
        if r < 0.3 {
            startLookAround()
        } else if r < 0.5 {
            startAction(.sleep, duration: .random(in: 8...20))
        } else {
            setIdle(.random(in: 2...5))
        }
    }

    private func reachablePlatform(_ world: PetWorld) -> Ledge? {
        guard let screen = currentScreen(world) else { return nil }
        let options = world.platforms.filter { p in
            let rise = p.y - y
            let gap = max(p.minX - x, 0, x - p.maxX)
            return rise > 30 && rise < 480 && p.width > 80 && gap < 350
                && screen.contains(CGPoint(x: (p.minX + p.maxX) / 2, y: p.y))
        }
        return options.randomElement()
    }

    private func platformAbove(_ world: PetWorld) -> Ledge? {
        world.platforms
            .filter { $0.y > y + 25 && $0.y < y + 220 && x > $0.minX + 10 && x < $0.maxX - 10 }
            .min { $0.y < $1.y }
    }

    /// Спрыгивает вниз сквозь текущую строку — на следующую или на пол.
    private func dropThrough() {
        passBelowY = y
        vx = 0
        vy = 160
        ledge = nil
        motion = .air
    }

    // MARK: Курсор и приложения

    private func trackCursorSpeed() {
        let now = CACurrentMediaTime()
        if let c = cursor, let last = lastCursor, now > lastCursorTime {
            let speed = hypot(c.x - last.x, c.y - last.y) / CGFloat(now - lastCursorTime)
            // Сглаживание, чтобы один рывок не считался испугом.
            cursorSpeed = cursorSpeed * 0.4 + speed * 0.6
        }
        lastCursor = cursor
        lastCursorTime = now
    }

    /// Реакция на курсор в покое. Возвращает true, если пет что-то сделал.
    private func reactToCursor(_ world: PetWorld) -> Bool {
        watchingCursor = false
        guard interactive, let c = cursor else { return false }
        let dx = c.x - x
        let dy = c.y - (y + height / 2)
        // Резкое движение мыши совсем рядом — пугается и отскакивает.
        let now = CACurrentMediaTime()
        if cursorSpeed > 3500 && hypot(dx, dy) < 110 && now - lastStartle > 8 {
            lastStartle = now
            // Через раз не пугается — иначе к нему трудно подвести мышь, чтобы нажать.
            guard Bool.random() else { return false }
            facingRight = dx > 0
            vx = dx > 0 ? -140 : 140
            vy = 480
            ledge = nil
            motion = .air
            return true
        }
        // Курсор неподалёку — следит за ним глазами и решает быстрее.
        if abs(dx) < 450 && dy > -60 && dy < 420 {
            watchingCursor = true
            if abs(dx) > 6 { facingRight = dx > 0 }
            if timer > 1.2 { timer = 1.2 }
        }
        return false
    }

    /// Подпрыгивает с поднятыми лапками, пытаясь достать курсор.
    private func reachFor(_ c: CGPoint) {
        let rise = min(max(c.y - y - height + 10, 30), 300)
        vy = sqrt(2 * gravity * rise)
        vx = 0
        celebrating = true
        ledge = nil
        motion = .air
    }

    /// Несёт курсор в лапках несколько шагов, не сходя со своей опоры.
    private func carryStep(dt: CGFloat, world: PetWorld) {
        let dir: CGFloat = facingRight ? 1 : -1
        let nx = x + dir * 45 * dt
        if let l = ledge {
            guard nx > l.minX + 6 && nx < l.maxX - 6 else { setIdle(1); return }
        } else {
            guard let g = ground(atX: nx + dir * halfWidth * 0.6, fromY: y, world: world, includeLedges: false),
                  abs(g.y - y) < 1 else { setIdle(1); return }
        }
        x = nx
        if actionTime >= actionDuration { setIdle(1.5) }
    }

    /// Бежит к иконке приложения в Dock и запрыгивает на неё.
    /// Возвращает false, если сейчас это невозможно (в полёте, Dock не виден, другой экран).
    @discardableResult
    func goToDockIcon(x tx: CGFloat, world: PetWorld) -> Bool {
        guard let shelf = world.shelf, shelf.width > 30, !onPlatform,
              [.idle, .walking, .action, .sitting].contains(motion), !hovered, action != .typing else { return false }
        let target = min(max(tx, shelf.minX + 12), shelf.maxX - 12)
        if onShelf {
            walk(to: target)
        } else {
            guard let screen = currentScreen(world), screen.intersects(shelf), shelf.maxY > y + 10 else { return false }
            let side: CGFloat = x < target ? -1 : 1
            let start = clampX(target + side * 60, in: screen)
            if abs(start - x) < 4 {
                jump(toX: target, topY: shelf.maxY)
            } else {
                walk(to: start)
                jumpTargetX = target
            }
        }
        action = nil
        watchingCursor = false
        cheerOnArrival = true
        running = true
        return true
    }

    // MARK: Трюки с окнами

    /// Окно, которое толкают сейчас, и на сколько его сдвинуть (забирает контроллер).
    func takePushDelta() -> (window: ScreenWindow, dx: CGFloat)? {
        guard motion == .action, action == .push, let w = trickWindow, pendingPush != 0 else { return nil }
        defer { pendingPush = 0 }
        return (w, pendingPush)
    }

    /// Окно, за которым пет сейчас прячется.
    var hidingBehind: ScreenWindow? {
        motion == .action && action == .peek ? trickWindow : nil
    }

    private func startHang(edgeX: CGFloat, dir: CGFloat) {
        hangEdgeX = edgeX
        trickDir = dir
        x = edgeX + dir * halfWidth * 0.55
        facingRight = dir < 0 // лицом к окну
        startAction(.hang, duration: .random(in: 2...4))
    }

    /// Повисел — подтягивается обратно на окно или спрыгивает вниз.
    private func finishHang() {
        if Bool.random(), let l = ledge {
            x = hangEdgeX - trickDir * 14
            facingRight = trickDir < 0
            action = nil
            walk(to: min(max(x - trickDir * .random(in: 60...200), l.minX + 16), l.maxX - 16))
        } else {
            action = nil
            ledge = nil
            vx = 0
            vy = 0
            motion = .air
        }
    }

    /// Дошёл до боковой стороны окна: толкает его или прячется за ним.
    private func tryWindowTrick(nx: CGFloat, dir: CGFloat, world: PetWorld) -> Bool {
        guard interactive, CACurrentMediaTime() - lastWindowTrick > 25 else { return false }
        let front = x + dir * halfWidth * 0.5
        let next = nx + dir * halfWidth * 0.5
        guard let w = world.windows.first(where: { w in
            let overlap = w.frame.minY < y + height - 10 && w.frame.maxY > y + 10
            let crossing = dir > 0 ? (front < w.frame.minX && next >= w.frame.minX)
                                   : (front > w.frame.maxX && next <= w.frame.maxX)
            return overlap && crossing
        }) else { return false }
        lastWindowTrick = CACurrentMediaTime()
        let r = Double.random(in: 0..<1)
        trickWindow = w
        trickDir = dir
        if allowPush && r < 0.5 {
            startAction(.push, duration: 1.6)
            return true
        }
        if r < 0.8 {
            startAction(.peek, duration: 3.6)
            return true
        }
        trickWindow = nil
        return false
    }

    private func pushStep(dt: CGFloat, world: PetWorld) {
        let dx = trickDir * 28 * dt
        guard let g = ground(atX: x + dx + trickDir * halfWidth * 0.6, fromY: y, world: world, includeLedges: false),
              abs(g.y - y) < 1 || ledge != nil else { setIdle(1); return }
        x += dx
        pendingPush += dx
        if actionTime >= actionDuration { setIdle(.random(in: 1...2)) }
    }

    /// Заходит за окно, ждёт, выглядывает и выходит обратно.
    private func peekStep(dt: CGFloat) {
        if actionTime < 0.8 {
            facingRight = trickDir > 0
            x += trickDir * 45 * dt
        } else if actionTime < 2.8 {
            facingRight = trickDir < 0
        } else {
            facingRight = trickDir < 0
            x -= trickDir * 45 * dt
        }
        if actionTime >= actionDuration { setIdle(.random(in: 1...3)) }
    }

    // MARK: Вспомогательное

    private func startLookAround() {
        lookStartFacing = facingRight
        startAction(.lookAround, duration: 2.8)
    }

    private func startHoverAction() {
        carryRolled = false
        // Романтик обнимается и в обычном режиме.
        startAction(interactive || personality == .romantic ? .hug : .wave, duration: .infinity)
    }

    private func startAction(_ a: PetAction, duration: Double) {
        resetPlans()
        action = a
        actionTime = 0
        actionDuration = duration
        motion = .action
    }

    private func hoverChanged() {
        if hovered {
            // Просыпается или отвлекается, чтобы помахать. Головокружение и переноска доигрываются.
            let busy = motion == .action && (action == .sign || action == .dizzy || action == .carry || action == .eat || action == .petted)
            if motion == .idle || motion == .walking || (motion == .action && !busy) {
                startHoverAction()
            }
        } else if motion == .action && (action == .wave || action == .hug) {
            setIdle(1)
        }
    }

    private func hopForJoy() {
        running = false
        action = nil
        walkTarget = nil
        jumpTargetX = nil
        celebrating = true
        vx = 0
        vy = 620
        ledge = nil
        motion = .air
    }

    /// Баллистический прыжок: вершина дуги на 45 pt выше цели.
    private func jump(toX tx: CGFloat, topY: CGFloat) {
        let rise = max(topY - y, 0)
        vy = sqrt(2 * gravity * (rise + 45))
        let disc = max(vy * vy - 2 * gravity * rise, 0)
        let flight = (vy + sqrt(disc)) / gravity
        vx = (tx - x) / max(flight, 0.1)
        if abs(vx) > 1 { facingRight = vx > 0 }
        ledge = nil
        motion = .air
    }

    private func hopOff() {
        vx = (facingRight ? 1 : -1) * 150
        vy = 360
        ledge = nil
        motion = .air
    }

    private func walk(to target: CGFloat) {
        walkTarget = target
        facingRight = target > x
        motion = .walking
    }

    private func resetPlans() {
        pacmanTrip = false
        cheerOnArrival = false
        lookOnArrival = false
        sleepOnArrival = nil
        eatOnArrival = false
        running = false
        walkTarget = nil
        jumpTargetX = nil
    }

    private func setIdle(_ seconds: Double) {
        resetPlans()
        action = nil
        motion = .idle
        timer = seconds
    }

    private func startFalling() {
        resetPlans()
        action = nil
        motion = .air
        vy = min(vy, 0)
        ledge = nil
    }

    /// Проверяет, что опора под петом всё ещё на месте. Окна двигаются, а списки
    /// прокручиваются, поэтому пет «едет» вместе с опорой, если она сместилась
    /// не больше чем на 24 pt; иначе падает.
    private func checkSupport(_ world: PetWorld) -> Bool {
        if let l = ledge, l.kind == .windowTop, l.windowID != 0,
           let same = world.platforms.first(where: { $0.kind == .windowTop && $0.windowID == l.windowID && $0.y > l.y - 200 && $0.y < l.y + 200 }) {
            let dx = same.minX - l.minX
            let dy = same.y - l.y
            x += dx
            y = same.y
            ledge = same
            if abs(dx) + abs(dy) > 1.5, motion != .dragged, motion != .air {
                // Окно тащат — пет едет на нём и балансирует.
                if !(motion == .action && action == .ride) { startAction(.ride, duration: 0.6) } else { actionTime = 0 }
            }
            if x >= same.minX - 2 && x <= same.maxX + 2 { return true }
        }
        if let l = ledge {
            let tolerance: CGFloat = l.kind == .dock ? 3 : 24
            // Вися на краю, пет телом снаружи окна — допускаем это.
            let slack: CGFloat = motion == .action && action == .hang ? halfWidth : 2
            let match = world.ledges
                .filter { $0.kind == l.kind && x >= $0.minX - slack && x <= $0.maxX + slack && abs($0.y - y) <= tolerance }
                .min { abs($0.y - y) < abs($1.y - y) }
            if let match {
                ledge = match
                y = match.y
                return true
            }
            startFalling()
            return false
        }
        guard let g = ground(atX: x, fromY: y + 2, world: world, includeLedges: false) else {
            rescueIfNeeded(world: world)
            return false
        }
        if abs(g.y - y) > 1 {
            startFalling()
            return false
        }
        return true
    }

    private func ground(atX x: CGFloat, fromY: CGFloat, world: PetWorld, includeLedges: Bool) -> (y: CGFloat, ledge: Ledge?)? {
        var best: (y: CGFloat, ledge: Ledge?)?
        for s in world.screens where x >= s.minX && x < s.maxX && s.minY <= fromY + 2 {
            if best == nil || s.minY > best!.y { best = (s.minY, nil) }
        }
        guard includeLedges else { return best }
        for l in world.ledges where x >= l.minX + 4 && x <= l.maxX - 4 && l.y <= fromY + 2 {
            if let pass = passBelowY, l.y >= pass - 1 { continue }
            if best == nil || l.y > best!.y { best = (l.y, l) }
        }
        return best
    }

    private func currentScreen(_ world: PetWorld) -> CGRect? {
        world.screens.first { x >= $0.minX && x < $0.maxX && y >= $0.minY - 2 && y < $0.maxY }
    }

    private func clampX(_ value: CGFloat, in screen: CGRect) -> CGFloat {
        min(max(value, screen.minX + halfWidth), screen.maxX - halfWidth)
    }

    private func distance(from r: CGRect) -> CGFloat {
        let dx = max(r.minX - x, 0, x - r.maxX)
        let dy = max(r.minY - y, 0, y - r.maxY)
        return hypot(dx, dy)
    }
}
