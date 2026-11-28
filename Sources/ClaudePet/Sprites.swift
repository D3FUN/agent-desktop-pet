import AppKit

/// Кадры пета. Все рисуются кодом в сетке 16×14 «пикселей», смотрят вправо;
/// для движения влево кадр отражается.
enum PetFrame: String {
    case idle, blink, walk1, walk2, jump, fall, land, sit, sitBlink
    case look            // смотрит в сторону (вместе с разворотом — «оглядывается»)
    case sleep1, sleep2  // спит, над головой плывёт «z»
    case stretch         // потягивается
    case wave1, wave2    // машет лапкой, когда наводят курсор
    case dizzy1, dizzy2  // кружится голова после жёсткого приземления
    case cheer           // радостный прыжок при запуске приложения
    case hug1, hug2      // обнимает курсор (режим взаимодействия)
    case carry1, carry2  // несёт курсор в поднятых лапках
    case type1, type2    // печатает на ноутбуке, пока печатаете вы
    case dance1, dance2  // танцует под музыку
    case coffee1, coffee2 // утренний кофе
    case think1, think2, think3 // думает, пока работает Claude или Codex
    case facepalm        // ошибка в логах — хватается за голову
    case eat1, eat2      // ест печеньку
    case sad             // голодный
    case hang1, hang2    // висит на краю окна, держась лапками
    case push1, push2    // толкает окно
    case present         // показывает скопированное: листочек в поднятых лапках
    case raised          // пустые лапки вверх (ловит мячик, поднимает находку)
    case sneeze          // чих: зажмурился, рот открыт, корпус сжался
    case gum1, gum2, gum3, gumSplat // надувает пузырь жвачки; лопнул — залепил морду
    case warm1, warm2    // сидит и греет лапки у костра
    case duck1, duck2    // держит резиновую уточку; на втором кадре кивает
    case coverEyes       // закрыл глаза лапками
    case salute          // отдаёт честь: правая лапка у лба
    case smoke1, smoke2  // перекур: затяжка и сигарета в опущенной лапке
    case drink1, drink2  // кружка пива: держит и отпивает
    case lookUp          // смотрит вверх, прикрыв глаза лапкой (уведомление)
    case petted          // жмурится от удовольствия, когда гладят
    case hourglass1, hourglass2 // помодоро: сидит с песочными часами
    case sweat1, sweat2  // процессор под нагрузкой — потеет и обмахивается
    case forgot          // сжатие контекста: «всё забыл», знак вопроса над головой
    case knock1, knock2  // «Claude ждёт тебя»: машет и стучит по экрану
    case earsCovered     // громкость на максимуме — затыкает уши
    case box1, box2      // тащит коробку из «Загрузок»
    case sign1, sign2    // держит табличку-напоминание над головой
    case roll1, roll2, roll3, roll4 // кувырок и сальто: свернулся клубком, глаза бегают по кругу
    case dead            // притворился мёртвым: на спине, лапки кверху
    case draw1, draw2    // рисует мелком у ног
    case fish1, fish2    // сидит на краю Dock с удочкой, поплавок качается
}

/// Шляпки для кастомизации пета.
enum PetHat: String, CaseIterable, Identifiable {
    case none, cap, topHat, party, crown, beanie, cowboy, halo
    // Открываются достижениями (см. Achievements).
    case flower, propeller, headphones, wizard, pirate
    /// Пасхалка Хэллоуина.
    case pumpkin
    // Из магазина.
    case chef, bow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Без шляпки"
        case .cap: return "Кепка"
        case .topHat: return "Цилиндр"
        case .party: return "Праздничный колпак"
        case .crown: return "Корона"
        case .beanie: return "Шапка с помпоном"
        case .cowboy: return "Ковбойская шляпа"
        case .halo: return "Нимб"
        case .flower: return "Цветочек"
        case .propeller: return "Кепка с пропеллером"
        case .headphones: return "Наушники"
        case .wizard: return "Шляпа волшебника"
        case .pirate: return "Пиратская шляпа"
        case .pumpkin: return "Тыква"
        case .chef: return "Поварской колпак"
        case .bow: return "Бантик"
        }
    }
}

/// Цвет пета: основной тон, блик сверху и тень снизу.
enum PetColor: String, CaseIterable, Identifiable {
    case orange, blue, green, pink, purple, gray
    // Открываются уровнями (см. PetProgress).
    case gold, mint, midnight
    /// Свой цвет из палитры (Settings.customColor).
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .orange: return "Оранжевый (Claude)"
        case .blue: return "Синий"
        case .green: return "Зелёный"
        case .pink: return "Розовый"
        case .purple: return "Фиолетовый"
        case .gray: return "Серый"
        case .gold: return "Золотой"
        case .mint: return "Мятный"
        case .midnight: return "Полночный"
        case .custom: return "Свой цвет"
        }
    }

    /// С какого уровня доступен цвет.
    var requiredLevel: Int {
        switch self {
        case .gold: return 3
        case .mint: return 5
        case .midnight: return 8
        default: return 1
        }
    }

    /// Основа для «Своего цвета»; выставляет Settings.
    static var customBase = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)

    /// Тёмное тело — глаза рисуются светлыми.
    var isDark: Bool {
        let c = tones.main.usingColorSpace(.sRGB) ?? .black
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent < 0.35
    }

    fileprivate var tones: (main: NSColor, light: NSColor, dark: NSColor) {
        func c(_ r: Double, _ g: Double, _ b: Double) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        switch self {
        case .orange: return (c(0.851, 0.467, 0.341), c(0.925, 0.592, 0.467), c(0.690, 0.357, 0.247))
        case .blue: return (c(0.33, 0.55, 0.90), c(0.50, 0.68, 0.96), c(0.22, 0.40, 0.72))
        case .green: return (c(0.40, 0.72, 0.42), c(0.55, 0.83, 0.56), c(0.28, 0.55, 0.30))
        case .pink: return (c(0.93, 0.52, 0.68), c(0.97, 0.66, 0.79), c(0.78, 0.38, 0.54))
        case .purple: return (c(0.60, 0.44, 0.86), c(0.72, 0.59, 0.94), c(0.46, 0.32, 0.70))
        case .gray: return (c(0.58, 0.60, 0.64), c(0.72, 0.74, 0.77), c(0.44, 0.46, 0.50))
        case .gold: return (c(0.90, 0.72, 0.25), c(0.98, 0.84, 0.42), c(0.74, 0.56, 0.14))
        case .mint: return (c(0.45, 0.82, 0.74), c(0.62, 0.91, 0.84), c(0.30, 0.65, 0.58))
        case .midnight: return (c(0.20, 0.22, 0.36), c(0.32, 0.35, 0.52), c(0.12, 0.13, 0.24))
        case .custom:
            let base = PetColor.customBase.usingColorSpace(.sRGB) ?? .orange
            return (base, base.blended(withFraction: 0.25, of: .white) ?? base,
                    base.blended(withFraction: 0.22, of: .black) ?? base)
        }
    }
}

/// Дополнения к спрайту поверх наряда: огонёк серии и т. п.
struct SpriteExtras: Hashable {
    /// Огонёк над головой — серия дней активности.
    var flame = false
    /// Число активных сессий в плашке справа над головой (0–1 — не показывать).
    var badge = 0
    /// Сон: иконка вместо «z».
    var dream: DreamIcon?
    /// Эволюция: 0 — исходный вид, 1 — ушки, 2 — + хвост, 3 — + прыгучая походка.
    var evolution = 0
    /// Тёмная тема: полоски пижамы и ночной колпак (если нет шляпки).
    var pajama = false
    /// Бачок контекста на спине: nil — не показывать, 0…4 — уровень; мигает у края.
    var tank: Int?
    var tankBlink = false
    /// Стопка бумаг в лапке: число листов (правки файлов Claude).
    var papers = 0
}

/// Что снится пету — по самому заметному счётчику дня.
enum DreamIcon: String {
    case jump, walk, meal, answer, commit, heart, ball, critter, camera

    /// Рисунок 5×5 и цвета.
    fileprivate var pattern: [String] {
        switch self {
        case .jump: return ["..Y..", ".YYY.", "YYYYY", "..Y..", "..Y.."]
        case .walk: return ["DD...", "DD...", "...DD", "...DD", "....."]
        case .meal: return [".NNN.", "NnNNN", "NNNnN", "NnNNN", ".NNN."]
        case .answer: return ["WWWWW", "WKWKW", "WWWWW", ".W...", "W...."]
        case .commit: return ["..V..", ".VVV.", "VV.VV", ".VVV.", "..V.."]
        case .heart: return [".R.R.", "RRRRR", "RRRRR", ".RRR.", "..R.."]
        case .ball: return [".RRR.", "RWRRR", "RRRRR", "RRRRR", ".RRR."]
        case .critter: return ["..G..", ".GGGK", "GGGGG", ".G.G.", "....."]
        case .camera: return [".GG..", "GGGGG", "GWWGG", "GWWGG", "GGGGG"]
        }
    }
}

enum Sprites {
    static let cols = 16
    /// 14 рядов на самого пета и 4 сверху под шляпку.
    static let rows = 18
    private static let hatRows = 4

    private static let palette: [Character: NSColor] = [
        "O": NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1), // фирменный оранжевый
        "L": NSColor(srgbRed: 0.925, green: 0.592, blue: 0.467, alpha: 1), // блик сверху
        "D": NSColor(srgbRed: 0.690, green: 0.357, blue: 0.247, alpha: 1), // тень снизу
        "K": NSColor(srgbRed: 0.102, green: 0.090, blue: 0.086, alpha: 1), // глаза
        "Z": NSColor(srgbRed: 0.97, green: 0.97, blue: 1.0, alpha: 0.95),  // буква «z» во сне
        // Шляпки
        "B": NSColor(srgbRed: 0.24, green: 0.45, blue: 0.86, alpha: 1),
        "b": NSColor(srgbRed: 0.15, green: 0.30, blue: 0.62, alpha: 1),
        "G": NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1),
        "R": NSColor(srgbRed: 0.86, green: 0.22, blue: 0.24, alpha: 1),
        "r": NSColor(srgbRed: 0.62, green: 0.13, blue: 0.16, alpha: 1),
        "Y": NSColor(srgbRed: 0.98, green: 0.78, blue: 0.20, alpha: 1),
        "W": NSColor(srgbRed: 0.97, green: 0.97, blue: 0.97, alpha: 1),
        "P": NSColor(srgbRed: 0.62, green: 0.36, blue: 0.88, alpha: 1),
        "M": NSColor(srgbRed: 0.98, green: 0.55, blue: 0.75, alpha: 1), // жвачка
        "m": NSColor(srgbRed: 1.0, green: 0.78, blue: 0.88, alpha: 1),  // блик жвачки
        "N": NSColor(srgbRed: 0.58, green: 0.38, blue: 0.20, alpha: 1),
        "n": NSColor(srgbRed: 0.38, green: 0.24, blue: 0.12, alpha: 1),
        "V": NSColor(srgbRed: 0.32, green: 0.68, blue: 0.32, alpha: 1), // зелень
        "U": NSColor(srgbRed: 0.96, green: 0.55, blue: 0.10, alpha: 1), // тыква
        // Ноутбук
        "C": NSColor(srgbRed: 0.55, green: 0.86, blue: 1.0, alpha: 1),  // свечение экрана
        "g": NSColor(srgbRed: 0.78, green: 0.78, blue: 0.80, alpha: 1), // клавиши
    ]

    static func size(pixel: CGFloat) -> NSSize {
        NSSize(width: CGFloat(cols) * pixel, height: CGFloat(rows) * pixel)
    }

    /// Сколько рядов свисает ниже линии опоры. Сидя на краю Dock, пет
    /// опирается корпусом, а ножки висят ниже кромки.
    static func contactOffsetRows(_ frame: PetFrame) -> Int {
        switch frame {
        case .sit, .sitBlink, .fish1, .fish2: return 2
        // Висит: опора — лапки у верхнего края кадра, всё тело ниже кромки окна.
        case .hang1, .hang2: return 14
        default: return 0
        }
    }

    private struct Canvas {
        var cells = Array(repeating: Array(repeating: Character("."), count: Sprites.cols), count: Sprites.rows)
        /// Верх и ширина корпуса текущего кадра — от них рисуется шляпка.
        var bodyTop: Int?
        var bodyX = 0
        var bodyW = 0
        var bodyH = 0

        /// Координаты кадров заданы для сетки 14 рядов; сверху добавлено место под шляпку.
        mutating func fill(_ x: Int, _ y0: Int, _ w: Int, _ h: Int, _ c: Character = "O") {
            guard w > 0, h > 0 else { return }
            let y = y0 + Sprites.hatRows
            for yy in y..<(y + h) where yy >= 0 && yy < Sprites.rows {
                for xx in x..<(x + w) where xx >= 0 && xx < Sprites.cols {
                    cells[yy][xx] = c
                }
            }
        }

        mutating func body(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            bodyTop = y
            bodyX = x
            bodyW = w
            bodyH = h
            fill(x, y, w, h, "O")
            fill(x, y, w, 1, "L")
            fill(x, y + h - 1, w, 1, "D")
        }

        /// Перекрашивает в ряду только клетки цвета `from` (глаза и контуры не трогает).
        mutating func recolor(_ x: Int, _ y0: Int, _ w: Int, from: Character, to: Character) {
            let y = y0 + Sprites.hatRows
            guard y >= 0 && y < Sprites.rows else { return }
            for xx in x..<(x + w) where xx >= 0 && xx < Sprites.cols && cells[y][xx] == from { cells[y][xx] = to }
        }

        mutating func legs(_ xs: [Int], y: Int, h: Int) {
            for x in xs { fill(x, y, 1, h, "O") }
        }

        mutating func eyes(_ xs: [Int], y: Int, h: Int) {
            for x in xs { fill(x, y, 1, h, "K") }
        }

        /// Довольные глаза «^ ^»: xs — левый столбец каждого глаза шириной 3.
        mutating func happyEyes(_ xs: [Int], y: Int) {
            for x in xs {
                fill(x + 1, y, 1, 1, "K")
                fill(x, y + 1, 1, 1, "K")
                fill(x + 2, y + 1, 1, 1, "K")
            }
        }

        /// Глаза «×» или «+» 3×3 — для головокружения.
        mutating func spinEyes(_ xs: [Int], y: Int, cross: Bool) {
            for x in xs {
                if cross {
                    fill(x, y, 1, 1, "K"); fill(x + 2, y, 1, 1, "K")
                    fill(x + 1, y + 1, 1, 1, "K")
                    fill(x, y + 2, 1, 1, "K"); fill(x + 2, y + 2, 1, 1, "K")
                } else {
                    fill(x + 1, y, 1, 3, "K")
                    fill(x, y + 1, 3, 1, "K")
                }
            }
        }

        /// Буква «z» 5×5.
        mutating func z(_ x: Int, _ y: Int) {
            fill(x, y, 5, 1, "Z")
            fill(x + 3, y + 1, 1, 1, "Z")
            fill(x + 2, y + 2, 1, 1, "Z")
            fill(x + 1, y + 3, 1, 1, "Z")
            fill(x, y + 4, 5, 1, "Z")
        }

        /// Аксессуары рисуются от корпуса: глаза почти во всех кадрах на 2 ряда ниже его верха.
        mutating func accessory(_ a: PetAccessory) {
            guard let t = bodyTop else { return }
            let c = bodyX + bodyW / 2
            let lens1 = bodyX + 2, lens2 = bodyX + bodyW - 6
            switch a {
            case .none, .auto:
                break
            case .glasses:
                for lx in [lens1, lens2] {
                    fill(lx, t + 1, 4, 1, "G")
                    fill(lx, t + 2, 1, 2, "G"); fill(lx + 3, t + 2, 1, 2, "G")
                }
            case .sunglasses:
                fill(lens1, t + 2, 4, 2, "G"); fill(lens2, t + 2, 4, 2, "G")
                fill(lens1 + 4, t + 2, lens2 - lens1 - 4, 1, "G")
            case .scarf:
                fill(bodyX, t + 4, bodyW, 1, "R")
                fill(bodyX - 1, t + 4, 1, 3, "R")
                fill(bodyX, t + 5, 1, 2, "r")
            case .bowtie:
                fill(c - 2, t + 4, 2, 2, "R"); fill(c + 1, t + 4, 2, 2, "R")
                fill(c, t + 4, 1, 1, "r"); fill(c, t + 5, 1, 1, "r")
            case .backpack:
                fill(bodyX - 2, t + 2, 2, max(bodyH - 3, 2), "N")
                fill(bodyX - 2, t + 2, 2, 1, "n")
                fill(bodyX, t + 2, 1, 3, "n")
            case .umbrella:
                fill(c - 3, t - 7, 6, 1, "B")
                fill(c - 5, t - 6, 10, 1, "B")
                fill(c - 6, t - 5, 12, 1, "b")
                fill(c + 4, t - 4, 1, 7, "G") // ручка к правой лапке
            }
        }

        mutating func hat(_ hat: PetHat) {
            guard let t = bodyTop else { return }
            let c = bodyX + bodyW / 2
            switch hat {
            case .none:
                break
            case .cap:
                fill(c - 1, t - 4, 2, 1, "b")
                fill(c - 3, t - 3, 6, 1, "B")
                fill(c - 4, t - 2, 8, 2, "B")
                fill(c + 4, t - 1, 3, 1, "b") // козырёк вперёд
            case .topHat:
                fill(c - 3, t - 6, 6, 4, "G")
                fill(c - 3, t - 2, 6, 1, "R")
                fill(c - 5, t - 1, 10, 1, "G")
            case .party:
                fill(c - 1, t - 7, 2, 1, "W")
                fill(c - 1, t - 6, 2, 1, "P")
                fill(c - 1, t - 5, 2, 1, "Y")
                fill(c - 2, t - 4, 4, 1, "P")
                fill(c - 2, t - 3, 4, 1, "Y")
                fill(c - 3, t - 2, 6, 1, "P")
                fill(c - 3, t - 1, 6, 1, "Y")
            case .crown:
                for x in [c - 4, c - 1, c, c + 3] { fill(x, t - 4, 1, 2, "Y") }
                fill(c - 4, t - 2, 8, 2, "Y")
                fill(c - 1, t - 2, 2, 1, "R")
            case .beanie:
                fill(c - 1, t - 5, 2, 1, "W")
                fill(c - 3, t - 4, 6, 1, "R")
                fill(c - 4, t - 3, 8, 1, "R")
                fill(c - 5, t - 2, 10, 1, "R")
                fill(c - 5, t - 1, 10, 1, "r")
            case .cowboy:
                fill(c - 3, t - 4, 2, 1, "N")
                fill(c + 1, t - 4, 2, 1, "N")
                fill(c - 3, t - 3, 6, 1, "N")
                fill(c - 3, t - 2, 6, 1, "n")
                fill(c - 7, t - 2, 1, 1, "N")
                fill(c + 6, t - 2, 1, 1, "N")
                fill(c - 7, t - 1, 14, 1, "N")
            case .flower:
                fill(c, t - 2, 1, 2, "V"); fill(c + 1, t - 2, 1, 1, "V")
                fill(c, t - 4, 1, 1, "Y")
                fill(c - 1, t - 4, 1, 1, "R"); fill(c + 1, t - 4, 1, 1, "R")
                fill(c, t - 5, 1, 1, "R"); fill(c, t - 3, 1, 1, "R")
            case .propeller:
                fill(c - 3, t - 2, 6, 2, "B")
                fill(c + 3, t - 1, 2, 1, "b")
                fill(c, t - 3, 1, 1, "G")
                fill(c - 3, t - 4, 3, 1, "R"); fill(c + 1, t - 4, 3, 1, "Y")
            case .headphones:
                fill(c - 5, t - 2, 10, 1, "G")
                fill(c - 6, t - 1, 1, 3, "G"); fill(c + 5, t - 1, 1, 3, "G")
                fill(c - 7, t + 1, 2, 3, "R"); fill(c + 5, t + 1, 2, 3, "R")
            case .wizard:
                fill(c, t - 7, 1, 1, "P")
                fill(c - 1, t - 6, 2, 1, "P")
                fill(c - 1, t - 5, 3, 1, "P")
                fill(c - 2, t - 4, 4, 1, "P")
                fill(c - 2, t - 3, 5, 1, "P")
                fill(c - 3, t - 2, 6, 1, "P")
                fill(c - 5, t - 1, 10, 1, "P")
                fill(c, t - 3, 1, 1, "Y"); fill(c - 1, t - 5, 1, 1, "Y")
            case .pirate:
                fill(c - 4, t - 3, 8, 2, "G")
                fill(c - 6, t - 1, 12, 1, "G")
                fill(c - 7, t - 2, 1, 1, "G"); fill(c + 5, t - 2, 1, 1, "G")
                fill(c - 1, t - 3, 2, 1, "W")
            case .chef:
                fill(c - 3, t - 6, 6, 3, "W")
                fill(c - 4, t - 5, 8, 2, "W")
                fill(c - 3, t - 3, 6, 2, "W")
                fill(c - 3, t - 1, 6, 1, "g")
            case .bow:
                fill(c + 1, t - 2, 2, 2, "R"); fill(c + 4, t - 2, 2, 2, "R")
                fill(c + 3, t - 2, 1, 2, "r")
            case .pumpkin:
                fill(c - 4, t - 3, 8, 3, "U")
                fill(c - 3, t - 4, 6, 1, "U")
                fill(c - 2, t - 3, 1, 3, "D"); fill(c + 1, t - 3, 1, 3, "D") // бороздки
                fill(c - 1, t - 5, 1, 1, "V")                                // хвостик
            case .halo:
                fill(c - 2, t - 5, 4, 1, "Y")
                fill(c - 3, t - 4, 1, 1, "Y")
                fill(c + 2, t - 4, 1, 1, "Y")
                fill(c - 2, t - 3, 4, 1, "Y")
            }
        }

        /// Сердечко 5×4.
        mutating func heart(_ x: Int, _ y: Int) {
            fill(x + 1, y, 1, 1, "R"); fill(x + 3, y, 1, 1, "R")
            fill(x, y + 1, 5, 1, "R")
            fill(x + 1, y + 2, 3, 1, "R")
            fill(x + 2, y + 3, 1, 1, "R")
        }

        /// Нота ♪.
        mutating func note(_ x: Int, _ y: Int) {
            fill(x + 1, y, 2, 1, "P")
            fill(x + 1, y, 1, 3, "P")
            fill(x, y + 2, 2, 2, "P")
        }

        /// Поднятые вверх лапки, в которых пет держит курсор.
        mutating func raisedArms() {
            fill(4, 0, 2, 5)
            fill(10, 0, 2, 5)
        }

        /// Обычная стойка без глаз: корпус, лапки по бокам, ножки.
        mutating func standingBody(leftArm: Bool = true, rightArm: Bool = true) {
            body(2, 5, 12, 7)
            if leftArm { fill(0, 8, 2, 2) }
            if rightArm { fill(14, 8, 2, 2) }
            legs([3, 5, 10, 12], y: 12, h: 2)
        }
    }

    static func grid(_ frame: PetFrame, hat: PetHat = .none, accessory: PetAccessory = .none,
                     extras: SpriteExtras = SpriteExtras()) -> [[Character]] {
        var c = Canvas()
        switch frame {
        case .idle, .blink:
            c.body(2, 5, 12, 7)
            c.fill(0, 8, 2, 2); c.fill(14, 8, 2, 2)
            c.legs([3, 5, 10, 12], y: 12, h: 2)
            if frame == .idle { c.eyes([5, 10], y: 7, h: 2) } else { c.eyes([5, 10], y: 8, h: 1) }
        case .walk1, .walk2:
            c.body(2, 5, 12, 7)
            c.fill(0, 8, 2, 2); c.fill(14, 8, 2, 2)
            c.eyes([6, 11], y: 7, h: 2)
            c.legs([3, 5, 10, 12], y: 12, h: 1)
            c.legs(frame == .walk1 ? [4, 6, 11, 13] : [2, 4, 9, 11], y: 13, h: 1)
        case .jump:
            c.body(3, 3, 10, 8)
            c.fill(1, 4, 2, 2); c.fill(13, 4, 2, 2)
            c.eyes([6, 10], y: 5, h: 2)
            c.legs([4, 6, 9, 11], y: 11, h: 1)
        case .fall:
            c.body(2, 4, 12, 7)
            c.fill(0, 2, 2, 3); c.fill(14, 2, 2, 3)
            c.eyes([5, 10], y: 6, h: 2)
            c.legs([2, 4, 11, 13], y: 11, h: 2)
        case .land:
            c.body(1, 7, 14, 6)
            c.fill(0, 10, 1, 2); c.fill(15, 10, 1, 2)
            c.eyes([5, 10], y: 9, h: 2)
            c.legs([3, 5, 10, 12], y: 13, h: 1)
        case .sit, .sitBlink:
            c.body(2, 5, 12, 7)
            c.fill(0, 8, 2, 2); c.fill(14, 8, 2, 2)
            if frame == .sit { c.eyes([6, 11], y: 7, h: 2) } else { c.eyes([6, 11], y: 8, h: 1) }
            c.legs([8, 10, 12], y: 12, h: 1)
            c.legs([9, 11, 13], y: 13, h: 1)
        case .look:
            c.standingBody()
            c.eyes([7, 12], y: 7, h: 2)
        case .sleep1, .sleep2:
            // Присел: корпус ниже, ножки поджаты, глаза закрыты.
            c.body(2, 6, 12, 7)
            c.fill(0, 10, 2, 2); c.fill(14, 10, 2, 2)
            c.legs([3, 5, 10, 12], y: 13, h: 1)
            c.fill(4, 9, 2, 1, "K"); c.fill(10, 9, 2, 1, "K")
        case .stretch:
            c.body(3, 3, 10, 9)
            c.fill(1, 0, 2, 4); c.fill(13, 0, 2, 4)
            c.fill(5, 6, 2, 1, "K"); c.fill(9, 6, 2, 1, "K")
            c.fill(7, 8, 2, 2, "K") // зевает
            c.legs([4, 6, 9, 11], y: 12, h: 2)
        case .wave1, .wave2:
            c.standingBody(rightArm: false)
            if frame == .wave1 {
                c.fill(14, 3, 2, 5)
            } else {
                c.fill(14, 5, 2, 3)
                c.fill(15, 3, 1, 2)
            }
            c.happyEyes([4, 9], y: 7)
        case .dizzy1, .dizzy2:
            c.standingBody()
            c.spinEyes([4, 9], y: 6, cross: frame == .dizzy1)
        case .cheer:
            c.body(3, 3, 10, 8)
            c.fill(1, 0, 2, 4); c.fill(13, 0, 2, 4)
            c.happyEyes([4, 9], y: 5)
            c.legs([4, 6, 9, 11], y: 11, h: 1)
        case .hug1, .hug2:
            // Курсор над петом — лапки обхватывают его спереди.
            c.standingBody(leftArm: false, rightArm: false)
            c.fill(0, 8, 2, 2)
            c.fill(14, 8, 2, 2)
            c.fill(2, 9, frame == .hug1 ? 5 : 4, 1, "D")
            c.fill(frame == .hug1 ? 9 : 10, 9, frame == .hug1 ? 5 : 4, 1, "D")
            c.happyEyes([4, 9], y: 6)
        case .earsCovered:
            c.standingBody(leftArm: false, rightArm: false)
            c.fill(0, 4, 2, 4); c.fill(14, 4, 2, 4)   // лапки к ушам
            c.fill(4, 8, 2, 1, "K"); c.fill(10, 8, 2, 1, "K") // зажмурился
            c.fill(7, 10, 2, 1, "K")
        case .knock1, .knock2:
            c.standingBody(leftArm: false, rightArm: false)
            c.eyes([5, 10], y: 6, h: 2); c.eyes([6, 11], y: 6, h: 2) // широко открытые глаза
            if frame == .knock1 {
                c.fill(0, 3, 2, 5)                       // левая лапка машет вверху
                c.fill(11, 7, 3, 3, "L")                 // правая лапка занесена
            } else {
                c.fill(0, 6, 2, 3)
                c.fill(10, 8, 4, 3, "L")                 // тук — лапка у «стекла»
                c.fill(15, 7, 1, 1, "Y"); c.fill(15, 11, 1, 1, "Y"); c.fill(9, 7, 1, 1, "Y")
            }
        case .forgot:
            c.standingBody()
            c.fill(5, 8, 1, 1, "K"); c.fill(10, 8, 1, 1, "K") // пустой взгляд
            c.fill(7, 10, 2, 1, "K")                          // рот «о»
            // Знак вопроса над головой.
            c.fill(7, -1, 2, 1, "G"); c.fill(9, 0, 1, 1, "G")
            c.fill(8, 1, 1, 1, "G"); c.fill(8, 3, 1, 1, "G")
        case .sweat1, .sweat2:
            c.standingBody(rightArm: false)
            c.fill(4, 8, 2, 1, "K"); c.fill(10, 8, 2, 1, "K")       // устало прищурился
            c.fill(2, frame == .sweat1 ? 6 : 7, 1, 2, "C")          // капли пота
            c.fill(13, frame == .sweat1 ? 4 : 5, 1, 1, "C")
            if frame == .sweat1 { c.fill(14, 4, 2, 4) } else { c.fill(14, 7, 2, 2); c.fill(15, 5, 1, 2) } // машет лапкой
        case .hourglass1, .hourglass2:
            // Сидит, справа песочные часы; песок пересыпается.
            c.body(1, 6, 10, 7)
            c.fill(0, 9, 1, 2)
            c.legs([2, 4], y: 13, h: 1)
            c.eyes([6, 9], y: 8, h: 2)
            c.fill(11, 10, 1, 1)                         // лапка к часам
            c.fill(12, 6, 4, 1, "N"); c.fill(12, 13, 4, 1, "N") // рамка
            c.fill(12, 7, 1, 6, "N"); c.fill(15, 7, 1, 6, "N")
            let top = frame == .hourglass1 ? 2 : 1
            c.fill(13, 7 + (2 - top), 2, top, "Y")       // верхняя колба
            c.fill(13, 10, 1, 1, "Y")                    // струйка
            c.fill(13, 12 - (3 - top) + 1, 2, 3 - top, "Y") // нижняя колба
        case .petted:
            c.standingBody()
            c.fill(4, 8, 2, 1, "K"); c.fill(10, 8, 2, 1, "K") // зажмурился
            c.fill(3, 9, 1, 1, "R"); c.fill(12, 9, 1, 1, "R") // румянец
        case .lookUp:
            c.standingBody(rightArm: false)
            c.eyes([6, 11], y: 6, h: 1)          // взгляд вверх
            c.fill(14, 5, 2, 3)                  // плечо
            c.fill(9, 4, 6, 1)                   // лапка козырьком над глазами
        case .carry1, .carry2, .hang1, .hang2, .present, .box1, .box2:
            c.body(2, 5, 12, 7)
            c.eyes([5, 10], y: 6, h: 2)
            c.legs([3, 5, 10, 12], y: 12, h: 1)
            c.legs(frame == .carry1 || frame == .hang1 || frame == .box1 ? [4, 6, 11, 13] : [2, 4, 9, 11], y: 13, h: 1)
        case .roll1, .roll2, .roll3, .roll4:
            // Клубок без шляпки (на кувырке она бы слетела).
            c.fill(5, 4, 6, 1, "L"); c.fill(4, 5, 8, 1); c.fill(3, 6, 10, 6)
            c.fill(4, 12, 8, 1, "D"); c.fill(5, 13, 6, 1, "D")
            switch frame {
            case .roll1: c.fill(6, 6, 1, 1, "K"); c.fill(9, 6, 1, 1, "K")
            case .roll2: c.fill(11, 7, 1, 1, "K"); c.fill(11, 10, 1, 1, "K")
            case .roll3: c.fill(6, 11, 1, 1, "K"); c.fill(9, 11, 1, 1, "K")
            default: c.fill(4, 7, 1, 1, "K"); c.fill(4, 10, 1, 1, "K")
            }
        case .dead:
            c.body(1, 9, 14, 5)
            c.legs([3, 5, 10, 12], y: 7, h: 2)          // лапки кверху
            c.fill(4, 10, 1, 1, "K"); c.fill(6, 10, 1, 1, "K"); c.fill(5, 11, 1, 1, "K")  // глаза «×»
            c.fill(4, 12, 1, 1, "K"); c.fill(6, 12, 1, 1, "K")
            c.fill(9, 10, 1, 1, "K"); c.fill(11, 10, 1, 1, "K"); c.fill(10, 11, 1, 1, "K")
            c.fill(9, 12, 1, 1, "K"); c.fill(11, 12, 1, 1, "K")
            c.fill(7, 12, 1, 1, "R")                      // язычок
        case .fish1, .fish2:
            c.body(2, 5, 12, 7)
            c.fill(0, 8, 2, 2)
            c.eyes([7, 12], y: 8, h: 2)                    // смотрит на поплавок
            c.legs([8, 10, 12], y: 12, h: 1)
            c.legs([9, 11, 13], y: 13, h: 1)
            c.fill(12, 9, 2, 1)                             // лапка держит удочку
            for i in 0..<4 { c.fill(13 + i / 2 + (i % 2), 8 - i * 2, 1, 2, "N") } // удилище вверх-вперёд
            c.fill(15, 1, 1, 12 + (frame == .fish1 ? 0 : 1), "g") // леска
            c.fill(15, frame == .fish1 ? 12 : 13, 1, 1, "R")      // поплавок
        case .draw1, .draw2:
            c.standingBody(rightArm: false)
            c.eyes([7, 12], y: 8, h: 2)                       // смотрит вниз, на рисунок
            c.fill(14, frame == .draw1 ? 10 : 11, 2, 1)       // лапка водит мелком
            c.fill(15, frame == .draw1 ? 11 : 12, 1, 2, "R")  // мелок
        case .smoke1:
            c.standingBody(rightArm: false)
            c.fill(5, 8, 2, 1, "K"); c.fill(10, 8, 2, 1, "K")   // прищурился
            c.fill(12, 9, 2, 1)                                   // лапка у рта
            c.fill(13, 8, 2, 1, "W"); c.fill(15, 8, 1, 1, "U")    // сигарета с огоньком
        case .smoke2:
            c.standingBody(rightArm: false)
            c.eyes([5, 10], y: 7, h: 2)
            c.fill(14, 9, 2, 2)                                   // лапка опущена
            c.fill(14, 11, 1, 1, "W"); c.fill(15, 11, 1, 1, "U")
        case .drink1:
            c.standingBody(rightArm: false)
            c.eyes([5, 10], y: 7, h: 2)
            c.fill(11, 10, 1, 1)                                  // лапка держит кружку
            c.fill(12, 7, 3, 1, "W"); c.fill(12, 8, 3, 3, "Y")   // пена и пиво
            c.fill(15, 8, 1, 2, "N")                              // ручка
        case .drink2:
            c.standingBody(rightArm: false)
            c.happyEyes([4, 9], y: 6)
            c.fill(3, 9, 1, 1, "R"); c.fill(12, 9, 1, 1, "R")    // румянец
            c.fill(11, 8, 1, 1)
            c.fill(12, 4, 3, 1, "W"); c.fill(12, 5, 3, 3, "Y")
            c.fill(15, 5, 1, 2, "N")
        case .gum1, .gum2, .gum3:
            c.standingBody()
            c.eyes([5, 9], y: 7, h: 2)                               // косит на пузырь
            let size = frame == .gum1 ? 2 : (frame == .gum2 ? 3 : 5)
            let top = 10 - size / 2
            c.fill(11, top, size, size, "M")
            if size >= 5 {
                // Скруглить углы большого пузыря (за ними — тело, а не пустота).
                for (dx, dy) in [(0, 0), (size - 1, 0), (0, size - 1), (size - 1, size - 1)] {
                    c.fill(11 + dx, top + dy, 1, 1, 11 + dx >= 14 ? "." : "O")
                }
                c.fill(12, top + 1, 1, 1, "m")
            }
        case .gumSplat:
            c.standingBody()
            c.fill(4, 6, 9, 3, "M"); c.fill(3, 8, 2, 2, "M"); c.fill(12, 9, 3, 2, "M") // жвачка на морде
            c.fill(6, 7, 1, 1, "K"); c.fill(10, 7, 1, 1, "K")                         // глаза сквозь жвачку
            c.fill(8, 6, 2, 1, "m")
        case .salute:
            c.standingBody(rightArm: false)
            c.eyes([5, 10], y: 7, h: 2)
            c.fill(14, 6, 2, 3)                                  // плечо поднято
            c.fill(11, 5, 4, 1, "L")                             // лапка у лба
            c.fill(7, 10, 2, 1, "K")
        case .coverEyes:
            c.standingBody(leftArm: false, rightArm: false)
            c.fill(0, 8, 2, 2); c.fill(14, 8, 2, 2)              // плечи
            c.fill(3, 6, 4, 3, "L"); c.fill(9, 6, 4, 3, "L")     // лапки на глазах
            c.fill(7, 10, 2, 1, "K")                             // рот
        case .duck1, .duck2:
            let nod = frame == .duck2 ? 1 : 0
            c.body(2, 5 + nod, 12, 7 - nod)
            c.legs([3, 5, 10, 12], y: 12, h: 2)
            c.eyes([5, 9], y: 7 + nod, h: 2)
            // Жёлтая уточка в лапках справа: голова, клюв, глаз.
            c.fill(12, 8, 3, 3, "Y"); c.fill(13, 6, 2, 2, "Y"); c.fill(15, 7, 1, 1, "U"); c.fill(13, 6, 1, 1, "K")
            c.fill(11, 9, 1, 2)                                  // лапка держит
        case .warm1, .warm2:
            c.body(1, 6, 12, 7)
            c.legs([2, 4, 9, 11], y: 13, h: 1)
            if frame == .warm1 { c.eyes([6, 10], y: 8, h: 2) } else { c.fill(5, 9, 2, 1, "K"); c.fill(9, 9, 2, 1, "K") }
            c.fill(13, 9, 3, 1); c.fill(13, 11, 3, 1)          // лапки к огню
        case .sneeze:
            c.body(2, 6, 12, 6)
            c.fill(0, 9, 2, 2); c.fill(14, 8, 2, 2)
            c.legs([3, 5, 10, 12], y: 12, h: 2)
            c.fill(4, 8, 3, 1, "K"); c.fill(9, 8, 3, 1, "K")    // крепко зажмурился
            c.fill(7, 10, 2, 1, "K")                             // рот
            c.fill(14, 7, 1, 1, "C"); c.fill(15, 9, 1, 1, "C")   // брызги
        case .raised:
            c.body(2, 5, 12, 7)
            c.happyEyes([4, 9], y: 6)
            c.legs([3, 5, 10, 12], y: 12, h: 2)
        case .sign1, .sign2:
            c.body(2, 5, 12, 7)
            c.eyes([5, 10], y: frame == .sign1 ? 6 : 7, h: 2)
            c.legs([3, 5, 10, 12], y: 12, h: 2)
        case .push1, .push2:
            c.standingBody(leftArm: false, rightArm: false)
            c.fill(14, 7, 2, 1); c.fill(14, 9, 2, 1) // обе лапки упираются вперёд
            c.fill(6, 8, 2, 1, "K"); c.fill(10, 8, 2, 1, "K")
            c.fill(0, 12, 16, 2, ".")
            c.legs([3, 5, 10, 12], y: 12, h: 1)
            c.legs(frame == .push1 ? [2, 4, 9, 11] : [3, 5, 10, 12], y: 13, h: 1)
        case .dance1:
            c.body(2, 5, 12, 7)
            c.fill(0, 3, 2, 4); c.fill(14, 9, 2, 2)
            c.happyEyes([4, 9], y: 7)
            c.legs([3, 5, 10, 12], y: 12, h: 2)
        case .dance2:
            c.body(2, 6, 12, 7)
            c.fill(0, 10, 2, 2); c.fill(14, 4, 2, 4)
            c.happyEyes([4, 9], y: 8)
            c.legs([2, 5, 10, 13], y: 13, h: 1)
        case .coffee1, .coffee2:
            c.standingBody(rightArm: false)
            if frame == .coffee1 { c.eyes([5, 10], y: 7, h: 2) } else { c.fill(4, 8, 2, 1, "K"); c.fill(9, 8, 2, 1, "K") }
            c.fill(13, 8, 3, 3, "W")   // чашка
            c.fill(12, 9, 1, 1, "O")   // лапка держит чашку
            c.fill(14, frame == .coffee1 ? 6 : 5, 1, 1, "Z") // пар
            c.fill(frame == .coffee1 ? 13 : 15, frame == .coffee1 ? 5 : 6, 1, 1, "Z")
        case .think1, .think2, .think3:
            c.standingBody(rightArm: false)
            c.fill(12, 10, 2, 1); c.fill(14, 9, 1, 1) // лапка у подбородка
            c.eyes([6, 11], y: 6, h: 2)
        case .facepalm:
            c.standingBody(leftArm: false, rightArm: false)
            c.fill(0, 5, 2, 4); c.fill(14, 5, 2, 4)
            c.fill(2, 4, 3, 1); c.fill(11, 4, 3, 1)   // лапки на голове
            c.fill(4, 7, 1, 1, "K"); c.fill(5, 8, 1, 1, "K"); c.fill(4, 9, 1, 1, "K")
            c.fill(11, 7, 1, 1, "K"); c.fill(10, 8, 1, 1, "K"); c.fill(11, 9, 1, 1, "K")
        case .eat1, .eat2:
            c.standingBody(rightArm: false)
            c.happyEyes([4, 9], y: 6)
            // Печенька у рта; на втором кадре откушена.
            c.fill(12, 8, 4, 3, "N")
            c.fill(13, 9, 1, 1, "n"); c.fill(14, 8, 1, 1, "n")
            if frame == .eat2 { c.fill(12, 8, 1, 1, "."); c.fill(12, 10, 1, 1, ".") }
            c.fill(8, 10, 2, 1, "K") // жующий рот
        case .sad:
            c.body(2, 6, 12, 7)
            c.fill(0, 10, 2, 2); c.fill(14, 10, 2, 2)
            c.legs([3, 5, 10, 12], y: 13, h: 1)
            c.eyes([5, 10], y: 9, h: 2)
            c.fill(6, 11, 1, 1, "C") // слезинка
        case .type1, .type2:
            // Сидит, справа открытый ноутбук, лапка стучит по клавишам.
            c.body(1, 6, 10, 7)
            c.fill(0, 9, 1, 2)
            c.legs([2, 4], y: 13, h: 1)
            c.eyes([6, 9], y: 8, h: 2)
            c.fill(9, 13, 7, 1, "G")
            c.fill(10, 12, 4, 1, "g")
            c.fill(15, 7, 1, 6, "G")
            c.fill(14, 7, 1, 1, "G")
            c.fill(14, 8, 1, 4, "C")
            c.fill(11, frame == .type1 ? 10 : 11, 2, 1)
        }
        if extras.evolution >= 1, let t = c.bodyTop {
            // Ушки на верхних углах корпуса.
            c.fill(c.bodyX, t - 1, 2, 1); c.fill(c.bodyX, t - 2, 1, 1)
            c.fill(c.bodyX + c.bodyW - 2, t - 1, 2, 1); c.fill(c.bodyX + c.bodyW - 1, t - 2, 1, 1)
        }
        if extras.evolution >= 2, let t = c.bodyTop {
            // Хвостик сзади (кадры смотрят вправо, значит, слева).
            c.fill(c.bodyX - 2, t + 5, 2, 1); c.fill(c.bodyX - 2, t + 6, 1, 1, "D")
        }
        if extras.evolution >= 3, frame == .walk2 {
            // Прыгучая походка: на втором шаге ножки поджаты.
            c.fill(0, 13, 16, 1, ".")
        }
        c.hat(hat)
        if extras.pajama, let t = c.bodyTop {
            // Полоски пижамы — только по «телу», глаза и рот остаются видны.
            for dy in stride(from: 3, to: c.bodyH - 1, by: 2) { c.recolor(c.bodyX, t + dy, c.bodyW, from: "O", to: "C") }
            if hat == .none {
                // Ночной колпак свисает набок, на кончике помпон.
                let cx = c.bodyX + c.bodyW / 2
                c.fill(cx - 4, t - 1, 8, 1, "B")
                c.fill(cx - 3, t - 2, 6, 1, "B")
                c.fill(cx - 1, t - 3, 4, 1, "B")
                c.fill(cx + 3, t - 3, 2, 1, "B")
                c.fill(cx + 5, t - 2, 1, 2, "W")
            }
        }
        c.accessory(accessory)
        if let level = extras.tank, let t = c.bodyTop {
            // Бачок 3×6 на спине (сзади — слева, кадры смотрят вправо).
            let x = max(0, c.bodyX - 2), y = t + 1
            c.fill(x, y, 3, 6, "G")
            c.fill(x + 1, y + 1, 1, 4, ".")
            let fillColor: Character = extras.tankBlink ? "R" : "C"
            c.fill(x + 1, y + 5 - level, 1, level, fillColor)
        }
        if extras.papers > 0 {
            // Стопка листов в правой лапке, растёт вверх.
            for i in 0..<min(extras.papers, 9) { c.fill(12, 11 - i, 4, 1, i % 2 == 0 ? "W" : "g") }
        }
        if extras.badge >= 2 {
            // Плашка 5×7 с цифрой 3×5 справа над головой.
            let digits: [Int: [String]] = [
                2: ["KKK", "..K", "KKK", "K..", "KKK"], 3: ["KKK", "..K", ".KK", "..K", "KKK"],
                4: ["K.K", "K.K", "KKK", "..K", "..K"], 5: ["KKK", "K..", "KKK", "..K", "KKK"],
                6: ["KKK", "K..", "KKK", "K.K", "KKK"], 7: ["KKK", "..K", ".K.", ".K.", ".K."],
                8: ["KKK", "K.K", "KKK", "K.K", "KKK"], 9: ["KKK", "K.K", "KKK", "..K", "KKK"],
            ]
            c.fill(11, -1, 5, 7, "W")
            for (dy, row) in (digits[min(extras.badge, 9)] ?? []).enumerated() {
                for (dx, ch) in row.enumerated() where ch == "K" { c.fill(12 + dx, dy, 1, 1, "K") }
            }
        }
        if extras.flame {
            // Огонёк слева над головой.
            c.fill(1, 1, 1, 1, "Y")
            c.fill(0, 2, 3, 1, "U")
            c.fill(0, 3, 3, 1, "U"); c.fill(1, 3, 1, 1, "Y")
            c.fill(1, 4, 1, 1, "R")
        }
        // Лапки с курсором поверх шляпки, сердечко — сбоку над ней.
        if [.carry1, .carry2, .hang1, .hang2, .present, .box1, .box2, .raised].contains(frame) { c.raisedArms() }
        if frame == .box1 || frame == .box2 {
            // Картонная коробка над головой.
            let top = hat == .none ? -3 : -4
            c.fill(3, top, 10, 4, "N"); c.fill(3, top, 10, 1, "n"); c.fill(7, top, 2, 4, "n")
        }
        if frame == .sign1 || frame == .sign2 {
            // Табличка на палке: белая доска с «строчками» над головой, слегка покачивается.
            let top = (hat == .none ? -3 : -4) + (frame == .sign1 ? 0 : 1)
            c.fill(7, top + 4, 2, 5 - (frame == .sign1 ? 0 : 1), "N")   // палка
            c.fill(1, top - 1, 14, 6, "n")
            c.fill(2, top, 12, 4, "W")
            c.fill(3, top + 1, 9, 1, "R"); c.fill(3, top + 3, 6, 1, "g")
            c.fill(5, top + 6, 2, 2); c.fill(9, top + 6, 2, 2)            // лапки держат палку
        }
        if frame == .present {
            // Листочек между лапками: белый с серыми строчками, поверх шляпки.
            let top = hat == .none ? -2 : -4
            c.fill(5, top, 6, 6, "W")
            c.fill(6, top + 1, 4, 1, "g"); c.fill(6, top + 3, 3, 1, "g")
            c.fill(4, top + 2, 1, 2); c.fill(11, top + 2, 1, 2) // лапки держат края
        }
        if frame == .hug1 { c.heart(11, hat == .none ? 0 : -4) }
        if frame == .dance1 { c.note(12, hat == .none ? 0 : -4) }
        // Точки «…» над головой: одна, две, три по очереди.
        let dots = frame == .think1 ? 1 : (frame == .think2 ? 2 : (frame == .think3 ? 3 : 0))
        for i in 0..<dots { c.fill(6 + i * 2, hat == .none ? 2 : -2, 1, 1, "G") }
        if frame == .dance2 { c.note(1, hat == .none ? 0 : -4) }
        // «z» рисуется после шляпки и выше неё, чтобы не перекрываться.
        if frame == .sleep1 || frame == .sleep2 {
            let lift = hat == .none ? 0 : 4
            if let dream = extras.dream {
                // Сон: иконка покачивается вверх-вниз вместо «z».
                let y = (frame == .sleep1 ? 1 : 0) - lift
                for (dy, row) in dream.pattern.enumerated() {
                    for (dx, ch) in row.enumerated() where ch != "." { c.fill(10 + dx, y + dy, 1, 1, ch) }
                }
            } else if frame == .sleep1 { c.z(10, 1 - lift) } else { c.z(11, 0 - lift) }
        }
        return c.cells
    }

    static func image(_ frame: PetFrame, facingRight: Bool, pixel: CGFloat,
                      hat: PetHat = .none, color petColor: PetColor = .orange,
                      accessory: PetAccessory = .none, extras: SpriteExtras = SpriteExtras()) -> NSImage {
        let cells = grid(frame, hat: hat, accessory: accessory, extras: extras)
        let darkBody = petColor.isDark
        let tones = petColor.tones
        return NSImage(size: size(pixel: pixel), flipped: true) { _ in
            for y in 0..<rows {
                for x in 0..<cols {
                    let cell = cells[y][x]
                    let color: NSColor
                    switch cell {
                    case "O": color = tones.main
                    case "L": color = tones.light
                    case "D": color = tones.dark
                    case "K" where darkBody:
                        // На тёмном теле чёрные глаза не видны.
                        color = NSColor(srgbRed: 0.95, green: 0.93, blue: 0.80, alpha: 1)
                    default:
                        guard let c = palette[cell] else { continue }
                        color = c
                    }
                    let dx = facingRight ? x : cols - 1 - x
                    color.setFill()
                    NSRect(x: CGFloat(dx) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel).fill()
                }
            }
            return true
        }
    }
}

final class SpriteCache {
    let pixel: CGFloat
    let hat: PetHat
    let color: PetColor
    let accessory: PetAccessory
    let extras: SpriteExtras
    private var cache: [String: NSImage] = [:]

    init(pixel: CGFloat, hat: PetHat, color: PetColor, accessory: PetAccessory = .none, extras: SpriteExtras = SpriteExtras()) {
        self.extras = extras
        self.pixel = pixel
        self.hat = hat
        self.color = color
        self.accessory = accessory
    }

    func image(_ frame: PetFrame, facingRight: Bool) -> NSImage {
        let key = "\(frame.rawValue)-\(facingRight)"
        if let img = cache[key] { return img }
        let img = Sprites.image(frame, facingRight: facingRight, pixel: pixel, hat: hat, color: color,
                                accessory: accessory, extras: extras)
        cache[key] = img
        return img
    }
}
