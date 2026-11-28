import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    static let petSettingsChanged = Notification.Name("ClaudePetSettingsChanged")
}

/// Настройки в UserDefaults. Любое изменение рассылает `.petSettingsChanged`.
final class Settings: ObservableObject {
    static let shared = Settings()

    private let defaults = UserDefaults.standard
    private enum Key {
        static let desktopPet = "desktopPetEnabled"
        static let claudePath = "claudeAppPath"
        static let codexPath = "codexAppPath"
        static let limit5h = "claudeTokenLimit5h"
        static let limitWeek = "claudeTokenLimitWeek"
        static let interactions = "interactionsEnabled"
        static let hat = "hat"
        static let carryCursor = "carryCursor"
        static let typing = "typingEnabled"
        static let color = "petColor"
        static let chatter = "chatterEnabled"
        static let friend = "friendEnabled"
        static let pushWindows = "pushWindows"
        static let size = "petSize"
        static let customColor = "customColorHex"
        static let accessory = "accessory"
        static let festive = "festiveOutfits"
        static let birthdayMonth = "birthdayMonth"
        static let birthdayDay = "birthdayDay"
        static let effects = "effectsEnabled"
        static let trails = "trailsEnabled"
        static let weatherCity = "weatherCity"
        static let visitors = "visitorsEnabled"
        static let petName = "petName"
        static let customPhrases = "customPhrases"
        static let petting = "pettingEnabled"
        static let easterEggs = "easterEggs"
        static let streakFlame = "streakFlame"
        static let gitParty = "gitCelebrations"
        static let breakMinutes = "breakMinutes"
        static let pomodoroWork = "pomodoroWork"
        static let pomodoroRest = "pomodoroRest"
        static let loadReactions = "loadReactions"
        static let showSessions = "showSessions"
        static let compactReaction = "compactReaction"
        static let dreams = "dreams"
        static let sounds = "soundsEnabled"
        static let soundVolume = "soundVolume"
        static let showHome = "showHome"
        static let evolution = "evolutionStage"
        static let quiet = "quietMode"
        static let waitingAlerts = "waitingAlerts"
        static let personality = "personalityEnabled"
        static let personalityPinned = "personalityPinned"
        static let laserKey = "laserKey"
        static let limitAlarm = "limitAlarm"
        static let forecast = "forecastEnabled"
        static let foodTastes = "foodTastes"
        static let uptime = "uptimeReminder"
        static let audio = "audioReactions"
        static let downloads = "downloadsReaction"
        static let modelStyle = "modelStyle"
        static let towerEnabled = "towerEnabled"
        static let morningNote = "morningNote"
        static let reminderSign = "reminderSign"
        static let tricksEnabled = "tricksEnabled"
        static let jellyEnabled = "jellyEnabled"
        static let antigravityEnabled = "antigravityEnabled"
        static let laserEnabled = "laserEnabled"
        static let treasuresEnabled = "treasuresEnabled"
        static let snailEnabled = "snailEnabled"
        static let friendGames = "friendGames"
        static let doodlesEnabled = "doodlesEnabled"
        static let fishingEnabled = "fishingEnabled"
        static let seasonalDrifts = "seasonalDrifts"
        static let caretSitting = "caretSitting"
        static let filePrompt = "filePrompt"
        static let barNights = "barNights"
        static let smokeBreaks = "smokeBreaks"
        static let capsShout = "capsShout"
        static let jokesEnabled = "jokesEnabled"
        static let mondayBlues = "mondayBlues"
        static let coldSneeze = "coldSneeze"
        static let darkPajamas = "darkPajamas"
        static let moonNight = "moonNight"
        static let pacmanWrap = "pacmanWrap"
        static let gumBubble = "gumBubble"
        static let volumesReaction = "volumesReaction"
        static let campfireAway = "campfireAway"
        static let menuBarMood = "menuBarMood"
        static let questsEnabled = "questsEnabled"
        static let flowerPot = "flowerPot"
        static let dragonEgg = "dragonEgg"
        static let photoOfDay = "photoOfDay"
        static let testReactions = "testReactions"
        static let dangerReaction = "dangerReaction"
        static let contextTank = "contextTank"
        static let paperStack = "paperStack"
        static let sessionSummary = "sessionSummary"
    }

    /// true — пет на рабочем столе (если есть доступ Accessibility), false — только menu bar.
    @Published var desktopPetEnabled: Bool { didSet { save(desktopPetEnabled, Key.desktopPet) } }
    @Published var claudeAppPath: String { didSet { save(claudeAppPath, Key.claudePath) } }
    @Published var codexAppPath: String { didSet { save(codexAppPath, Key.codexPath) } }
    /// Пользовательский лимит токенов Claude (0 — не задан). Нужен только для процентов.
    @Published var claudeLimit5h: Int { didSet { save(claudeLimit5h, Key.limit5h) } }
    @Published var claudeLimitWeek: Int { didSet { save(claudeLimitWeek, Key.limitWeek) } }
    /// Режим взаимодействия: пет реагирует на курсор, бегает к иконкам в Dock,
    /// ходит по окнам и строкам приложений, обнимает курсор. false — обычный режим.
    @Published var interactionsEnabled: Bool { didSet { save(interactionsEnabled, Key.interactions) } }
    /// В режиме взаимодействия пет может ненадолго взять курсор в лапки и унести.
    @Published var carryCursor: Bool { didSet { save(carryCursor, Key.carryCursor) } }
    /// Пет садится за ноутбук, пока пользователь печатает.
    @Published var typingEnabled: Bool { didSet { save(typingEnabled, Key.typing) } }
    @Published var hat: PetHat { didSet { save(hat.rawValue, Key.hat) } }
    @Published var color: PetColor { didSet { save(color.rawValue, Key.color) } }
    /// Пет иногда говорит короткие фразы в облачке.
    @Published var chatterEnabled: Bool { didSet { save(chatterEnabled, Key.chatter) } }
    /// Второй пет-друг в цвете Codex.
    @Published var friendEnabled: Bool { didSet { save(friendEnabled, Key.friend) } }
    /// В режиме взаимодействия пет может слегка сдвигать окна. По умолчанию выключено.
    @Published var pushWindows: Bool { didSet { save(pushWindows, Key.pushWindows) } }
    @Published var size: PetSize { didSet { save(size.rawValue, Key.size) } }
    /// Свой цвет пета (используется, когда выбран «Свой цвет»).
    @Published var customColor: Color {
        didSet {
            PetColor.customBase = NSColor(customColor)
            save(Self.hex(NSColor(customColor)), Key.customColor)
        }
    }
    @Published var accessory: PetAccessory { didSet { save(accessory.rawValue, Key.accessory) } }
    /// В праздники и в день рождения пет сам надевает праздничный колпак.
    @Published var festive: Bool { didSet { save(festive, Key.festive) } }
    /// День рождения пользователя: месяц и день (0 — не задан).
    @Published var birthdayMonth: Int { didSet { save(birthdayMonth, Key.birthdayMonth) } }
    @Published var birthdayDay: Int { didSet { save(birthdayDay, Key.birthdayDay) } }
    /// Частицы: пыль, сердечки, искры, конфетти, ноты.
    @Published var effectsEnabled: Bool { didSet { save(effectsEnabled, Key.effects) } }
    /// Пиксельные следы за петом.
    @Published var trailsEnabled: Bool { didSet { save(trailsEnabled, Key.trails) } }
    /// Город для погоды. Пусто — погода выключена, запросов в сеть нет.
    @Published var weatherCity: String { didSet { save(weatherCity, Key.weatherCity) } }
    /// Иногда пробегают гости: мышка или бабочка.
    @Published var visitorsEnabled: Bool { didSet { save(visitorsEnabled, Key.visitors) } }
    /// Имя пета (пусто — «Пет»).
    @Published var petName: String { didSet { save(petName, Key.petName) } }
    /// Свои реплики пета, по одной на строку.
    @Published var customPhrases: String { didSet { save(customPhrases, Key.customPhrases) } }
    var customPhraseList: [String] {
        customPhrases.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// Погладить: курсор туда-сюда над петом без нажатия.
    @Published var pettingEnabled: Bool { didSet { save(pettingEnabled, Key.petting) } }
    /// Пасхалки по датам: Хэллоуин, 1 апреля, пятница 13-е.
    @Published var easterEggs: Bool { didSet { save(easterEggs, Key.easterEggs) } }
    /// Огонёк над головой при серии от 2 дней.
    @Published var streakFlame: Bool { didSet { save(streakFlame, Key.streakFlame) } }
    /// Конфетти при новом коммите в проекте активной сессии.
    @Published var gitCelebrations: Bool { didSet { save(gitCelebrations, Key.gitParty) } }
    /// Через сколько минут непрерывной работы звать на перерыв (0 — не звать).
    @Published var breakMinutes: Int { didSet { save(breakMinutes, Key.breakMinutes) } }
    /// Помодоро: минуты работы и отдыха.
    @Published var pomodoroWork: Int { didSet { save(pomodoroWork, Key.pomodoroWork) } }
    @Published var pomodoroRest: Int { didSet { save(pomodoroRest, Key.pomodoroRest) } }
    /// Реакции на нагрузку процессора и заполненный диск.
    @Published var loadReactions: Bool { didSet { save(loadReactions, Key.loadReactions) } }
    /// Цифра активных сессий над головой и клоны-субагенты.
    @Published var showSessions: Bool { didSet { save(showSessions, Key.showSessions) } }
    /// Анимация «всё забыл», когда Claude Code сжимает контекст.
    @Published var compactReaction: Bool { didSet { save(compactReaction, Key.compactReaction) } }
    /// Сны: иконка дня вместо «z».
    @Published var dreams: Bool { didSet { save(dreams, Key.dreams) } }
    /// 8-битные звуки (по умолчанию выключены) и громкость 0…1.
    @Published var soundsEnabled: Bool { didSet { save(soundsEnabled, Key.sounds) } }
    @Published var soundVolume: Double { didSet { save(soundVolume, Key.soundVolume) } }
    /// Показывать купленные предметы домика на полу.
    @Published var showHome: Bool { didSet { save(showHome, Key.showHome) } }
    /// Вид пета: -1 — по уровню, 0…3 — выбранная стадия (не выше достигнутой).
    @Published var evolutionStage: Int { didSet { save(evolutionStage, Key.evolution) } }

    /// Стадия, достигнутая по уровню: 10 — ушки, 15 — хвост, 20 — походка.
    static func reachedStage(level: Int) -> Int { level >= 20 ? 3 : (level >= 15 ? 2 : (level >= 10 ? 1 : 0)) }

    var effectiveEvolution: Int {
        let reached = Self.reachedStage(level: PetProgress.shared.level)
        return evolutionStage < 0 ? reached : min(evolutionStage, reached)
    }
    /// Тихий режим (ручной переключатель вместо системного «Не беспокоить»):
    /// без облачков и звуков, пет ходит медленнее.
    @Published var quietMode: Bool { didSet { save(quietMode, Key.quiet) } }
    /// «Claude ждёт тебя»: стучать по экрану, пока Claude/Codex ждёт разрешения или ответа.
    @Published var waitingAlerts: Bool { didSet { save(waitingAlerts, Key.waitingAlerts) } }
    /// Характер дня и закреплённый характер ("" — новый каждый день).
    @Published var personalityEnabled: Bool { didSet { save(personalityEnabled, Key.personality) } }
    @Published var personalityPinned: String { didSet { save(personalityPinned, Key.personalityPinned) } }
    /// Клавиша лазерной указки: control, option, shift или command.
    @Published var laserKey: String { didSet { save(laserKey, Key.laserKey) } }
    /// Будильник: объявить, когда почти пустое окно лимитов сбросилось.
    @Published var limitAlarm: Bool { didSet { save(limitAlarm, Key.limitAlarm) } }
    /// Прогноз: на сколько хватит лимита при нынешнем темпе.
    @Published var forecastEnabled: Bool { didSet { save(forecastEnabled, Key.forecast) } }
    /// Вкусы в еде: реакция на файл по его расширению.
    @Published var foodTastes: Bool { didSet { save(foodTastes, Key.foodTastes) } }
    /// Напоминать, если Mac долго не перезагружался.
    @Published var uptimeReminder: Bool { didSet { save(uptimeReminder, Key.uptime) } }
    /// Наушники и громкость: надевает свои наушники, на максимуме затыкает уши.
    @Published var audioReactions: Bool { didSet { save(audioReactions, Key.audio) } }
    /// Новый файл в «Загрузках» — пет тащит коробку (режим взаимодействия).
    @Published var downloadsReaction: Bool { didSet { save(downloadsReaction, Key.downloads) } }
    /// Модель сессии: Opus — очки и степенная походка, Haiku — быстрее.
    @Published var modelStyle: Bool { didSet { save(modelStyle, Key.modelStyle) } }
    /// Итог сессии Claude Code при её закрытии.
    @Published var sessionSummary: Bool { didSet { save(sessionSummary, Key.sessionSummary) } }
    /// Стопка бумаг, когда Claude правит много файлов.
    @Published var paperStack: Bool { didSet { save(paperStack, Key.paperStack) } }
    /// Бачок контекста на спине.
    @Published var contextTank: Bool { didSet { save(contextTank, Key.contextTank) } }
    /// Опасная команда — закрывает глаза лапками.
    @Published var dangerReaction: Bool { didSet { save(dangerReaction, Key.dangerReaction) } }
    /// Тесты и сборка Claude Code: радуется или хватается за голову.
    @Published var testReactions: Bool { didSet { save(testReactions, Key.testReactions) } }
    /// Фото дня: снимок смешного момента в альбом.
    @Published var photoOfDay: Bool { didSet { save(photoOfDay, Key.photoOfDay) } }
    /// Яйцо и дракончик-компаньон.
    @Published var dragonEgg: Bool { didSet { save(dragonEgg, Key.dragonEgg) } }
    /// Цветок в горшке у домика.
    @Published var flowerPot: Bool { didSet { save(flowerPot, Key.flowerPot) } }
    /// Квесты дня с наградой монетами.
    @Published var questsEnabled: Bool { didSet { save(questsEnabled, Key.questsEnabled) } }
    /// Значок в menu bar: настроение и колечко остатка лимита.
    @Published var menuBarMood: Bool { didSet { save(menuBarMood, Key.menuBarMood) } }
    /// Костёр, пока пользователя нет за компьютером.
    @Published var campfireAway: Bool { didSet { save(campfireAway, Key.campfireAway) } }
    /// Флешка или диск: приезжает верхом, машет вслед.
    @Published var volumesReaction: Bool { didSet { save(volumesReaction, Key.volumesReaction) } }
    /// Пузырь жвачки, пока ждёт ответа агента.
    @Published var gumBubble: Bool { didSet { save(gumBubble, Key.gumBubble) } }
    /// Пакман: уходит за край экрана и выходит с другой стороны.
    @Published var pacmanWrap: Bool { didSet { save(pacmanWrap, Key.pacmanWrap) } }
    /// Ночью над петом луна в нужной фазе и звёзды.
    @Published var moonNight: Bool { didSet { save(moonNight, Key.moonNight) } }
    /// Тёмная тема — пижама и ночной колпак.
    @Published var darkPajamas: Bool { didSet { save(darkPajamas, Key.darkPajamas) } }
    /// Простуда: зимой без шарфа чихает.
    @Published var coldSneeze: Bool { didSet { save(coldSneeze, Key.coldSneeze) } }
    /// Понедельник: утром ворчит и ходит медленнее.
    @Published var mondayBlues: Bool { didSet { save(mondayBlues, Key.mondayBlues) } }
    /// Анекдоты по ⇧-клику.
    @Published var jokesEnabled: Bool { didSet { save(jokesEnabled, Key.jokesEnabled) } }
    /// Caps Lock — говорит капсом.
    @Published var capsShout: Bool { didSet { save(capsShout, Key.capsShout) } }
    /// Перекуры со счётчиком.
    @Published var smokeBreaks: Bool { didSet { save(smokeBreaks, Key.smokeBreaks) } }
    /// Бар по пятницам и субботам вечером.
    @Published var barNights: Bool { didSet { save(barNights, Key.barNights) } }
    /// ⌥ + перетаскивание файла на пета — путь в быстрый промпт.
    @Published var filePrompt: Bool { didSet { save(filePrompt, Key.filePrompt) } }
    /// Сидит рядом с текстовой кареткой (режим взаимодействия).
    @Published var caretSitting: Bool { didSet { save(caretSitting, Key.caretSitting) } }
    /// Снег и листья на верхних краях окон.
    @Published var seasonalDrifts: Bool { didSet { save(seasonalDrifts, Key.seasonalDrifts) } }
    /// Рыбалка на краю Dock.
    @Published var fishingEnabled: Bool { didSet { save(fishingEnabled, Key.fishingEnabled) } }
    /// Каракули мелком рядом с петом, тают через минуту.
    @Published var doodlesEnabled: Bool { didSet { save(doodlesEnabled, Key.doodlesEnabled) } }
    /// Игры с другом-петом и заразная зевота.
    @Published var friendGames: Bool { didSet { save(friendGames, Key.friendGames) } }
    /// Улитка-питомец с 6-го уровня.
    @Published var snailEnabled: Bool { didSet { save(snailEnabled, Key.snailEnabled) } }
    /// Находки на полу раз в 2–4 часа.
    @Published var treasuresEnabled: Bool { didSet { save(treasuresEnabled, Key.treasuresEnabled) } }
    /// Лазерная указка: пока зажата клавиша-модификатор.
    @Published var laserEnabled: Bool { didSet { save(laserEnabled, Key.laserEnabled) } }
    /// Антигравитация из меню: 15 с вниз головой под menu bar.
    @Published var antigravityEnabled: Bool { didSet { save(antigravityEnabled, Key.antigravityEnabled) } }
    /// Желе: схватить за край — растягивается и пружинит.
    @Published var jellyEnabled: Bool { didSet { save(jellyEnabled, Key.jellyEnabled) } }
    /// Трюки в меню: кувырок, сальто, притворись мёртвым.
    @Published var tricksEnabled: Bool { didSet { save(tricksEnabled, Key.tricksEnabled) } }
    /// Табличка-напоминание.
    @Published var reminderSign: Bool { didSet { save(reminderSign, Key.reminderSign) } }
    /// Утренняя записка с итогами вчерашнего дня.
    @Published var morningNote: Bool { didSet { save(morningNote, Key.morningNote) } }
    /// Долгая задача: башня из кубиков, по кубику в минуту после 10 минут.
    @Published var towerEnabled: Bool { didSet { save(towerEnabled, Key.towerEnabled) } }
    var displayName: String {
        let n = petName.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Пет" : n
    }

    var birthday: DateComponents? {
        guard (1...12).contains(birthdayMonth), (1...31).contains(birthdayDay) else { return nil }
        return DateComponents(month: birthdayMonth, day: birthdayDay)
    }

    static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? .orange
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }

    static func color(hex: String) -> NSColor? {
        guard hex.count == 6, let v = Int(hex, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    private init() {
        defaults.register(defaults: [Key.desktopPet: true, Key.interactions: true,
                                     Key.carryCursor: true, Key.typing: true, Key.chatter: true,
                                     Key.festive: true, Key.effects: true, Key.trails: true, Key.visitors: true,
                                     Key.petting: true, Key.easterEggs: true, Key.streakFlame: true,
                                     Key.gitParty: true, Key.breakMinutes: 90,
                                     Key.pomodoroWork: 25, Key.pomodoroRest: 5, Key.loadReactions: true,
                                     Key.showSessions: true, Key.compactReaction: true,
                                     Key.dreams: true, Key.soundVolume: 0.4, Key.showHome: true,
                                     Key.evolution: -1, Key.waitingAlerts: true, Key.personality: true,
                                     Key.limitAlarm: true, Key.forecast: true, Key.foodTastes: true,
                                     Key.uptime: true, Key.audio: true, Key.downloads: true,
                                     Key.modelStyle: true, Key.sessionSummary: true, Key.paperStack: true, Key.contextTank: true, Key.dangerReaction: true, Key.testReactions: true, Key.photoOfDay: true, Key.dragonEgg: true, Key.flowerPot: true, Key.questsEnabled: true, Key.menuBarMood: true, Key.campfireAway: true, Key.volumesReaction: true, Key.gumBubble: true, Key.pacmanWrap: true, Key.moonNight: true, Key.darkPajamas: true, Key.coldSneeze: true, Key.mondayBlues: true, Key.jokesEnabled: true, Key.capsShout: true, Key.smokeBreaks: true, Key.barNights: true, Key.filePrompt: true, Key.caretSitting: true, Key.seasonalDrifts: true, Key.fishingEnabled: true, Key.doodlesEnabled: true, Key.friendGames: true, Key.snailEnabled: true, Key.treasuresEnabled: true, Key.laserEnabled: true, Key.antigravityEnabled: true, Key.jellyEnabled: true, Key.tricksEnabled: true, Key.reminderSign: true, Key.morningNote: true, Key.towerEnabled: true])
        desktopPetEnabled = defaults.bool(forKey: Key.desktopPet)
        claudeAppPath = defaults.string(forKey: Key.claudePath) ?? ""
        codexAppPath = defaults.string(forKey: Key.codexPath) ?? ""
        claudeLimit5h = defaults.integer(forKey: Key.limit5h)
        claudeLimitWeek = defaults.integer(forKey: Key.limitWeek)
        interactionsEnabled = defaults.bool(forKey: Key.interactions)
        hat = PetHat(rawValue: defaults.string(forKey: Key.hat) ?? "") ?? .none
        carryCursor = defaults.bool(forKey: Key.carryCursor)
        typingEnabled = defaults.bool(forKey: Key.typing)
        color = PetColor(rawValue: defaults.string(forKey: Key.color) ?? "") ?? .orange
        chatterEnabled = defaults.bool(forKey: Key.chatter)
        friendEnabled = defaults.bool(forKey: Key.friend)
        pushWindows = defaults.bool(forKey: Key.pushWindows)
        size = PetSize(rawValue: defaults.string(forKey: Key.size) ?? "") ?? .normal
        let custom = Self.color(hex: defaults.string(forKey: Key.customColor) ?? "") ?? PetColor.customBase
        PetColor.customBase = custom
        customColor = Color(custom)
        accessory = PetAccessory(rawValue: defaults.string(forKey: Key.accessory) ?? "") ?? .none
        festive = defaults.bool(forKey: Key.festive)
        birthdayMonth = defaults.integer(forKey: Key.birthdayMonth)
        birthdayDay = defaults.integer(forKey: Key.birthdayDay)
        effectsEnabled = defaults.bool(forKey: Key.effects)
        trailsEnabled = defaults.bool(forKey: Key.trails)
        weatherCity = defaults.string(forKey: Key.weatherCity) ?? ""
        visitorsEnabled = defaults.bool(forKey: Key.visitors)
        petName = defaults.string(forKey: Key.petName) ?? ""
        customPhrases = defaults.string(forKey: Key.customPhrases) ?? ""
        pettingEnabled = defaults.bool(forKey: Key.petting)
        easterEggs = defaults.bool(forKey: Key.easterEggs)
        streakFlame = defaults.bool(forKey: Key.streakFlame)
        gitCelebrations = defaults.bool(forKey: Key.gitParty)
        breakMinutes = defaults.integer(forKey: Key.breakMinutes)
        pomodoroWork = defaults.integer(forKey: Key.pomodoroWork)
        pomodoroRest = defaults.integer(forKey: Key.pomodoroRest)
        loadReactions = defaults.bool(forKey: Key.loadReactions)
        showSessions = defaults.bool(forKey: Key.showSessions)
        compactReaction = defaults.bool(forKey: Key.compactReaction)
        dreams = defaults.bool(forKey: Key.dreams)
        soundsEnabled = defaults.bool(forKey: Key.sounds)
        soundVolume = defaults.double(forKey: Key.soundVolume)
        showHome = defaults.bool(forKey: Key.showHome)
        evolutionStage = defaults.integer(forKey: Key.evolution)
        quietMode = defaults.bool(forKey: Key.quiet)
        waitingAlerts = defaults.bool(forKey: Key.waitingAlerts)
        personalityEnabled = defaults.bool(forKey: Key.personality)
        personalityPinned = defaults.string(forKey: Key.personalityPinned) ?? ""
        laserKey = defaults.string(forKey: Key.laserKey) ?? "control"
        limitAlarm = defaults.bool(forKey: Key.limitAlarm)
        forecastEnabled = defaults.bool(forKey: Key.forecast)
        foodTastes = defaults.bool(forKey: Key.foodTastes)
        uptimeReminder = defaults.bool(forKey: Key.uptime)
        audioReactions = defaults.bool(forKey: Key.audio)
        downloadsReaction = defaults.bool(forKey: Key.downloads)
        modelStyle = defaults.bool(forKey: Key.modelStyle)
        sessionSummary = defaults.bool(forKey: Key.sessionSummary)
        paperStack = defaults.bool(forKey: Key.paperStack)
        contextTank = defaults.bool(forKey: Key.contextTank)
        dangerReaction = defaults.bool(forKey: Key.dangerReaction)
        testReactions = defaults.bool(forKey: Key.testReactions)
        photoOfDay = defaults.bool(forKey: Key.photoOfDay)
        dragonEgg = defaults.bool(forKey: Key.dragonEgg)
        flowerPot = defaults.bool(forKey: Key.flowerPot)
        questsEnabled = defaults.bool(forKey: Key.questsEnabled)
        menuBarMood = defaults.bool(forKey: Key.menuBarMood)
        campfireAway = defaults.bool(forKey: Key.campfireAway)
        volumesReaction = defaults.bool(forKey: Key.volumesReaction)
        gumBubble = defaults.bool(forKey: Key.gumBubble)
        pacmanWrap = defaults.bool(forKey: Key.pacmanWrap)
        moonNight = defaults.bool(forKey: Key.moonNight)
        darkPajamas = defaults.bool(forKey: Key.darkPajamas)
        coldSneeze = defaults.bool(forKey: Key.coldSneeze)
        mondayBlues = defaults.bool(forKey: Key.mondayBlues)
        jokesEnabled = defaults.bool(forKey: Key.jokesEnabled)
        capsShout = defaults.bool(forKey: Key.capsShout)
        smokeBreaks = defaults.bool(forKey: Key.smokeBreaks)
        barNights = defaults.bool(forKey: Key.barNights)
        filePrompt = defaults.bool(forKey: Key.filePrompt)
        caretSitting = defaults.bool(forKey: Key.caretSitting)
        seasonalDrifts = defaults.bool(forKey: Key.seasonalDrifts)
        fishingEnabled = defaults.bool(forKey: Key.fishingEnabled)
        doodlesEnabled = defaults.bool(forKey: Key.doodlesEnabled)
        friendGames = defaults.bool(forKey: Key.friendGames)
        snailEnabled = defaults.bool(forKey: Key.snailEnabled)
        treasuresEnabled = defaults.bool(forKey: Key.treasuresEnabled)
        laserEnabled = defaults.bool(forKey: Key.laserEnabled)
        antigravityEnabled = defaults.bool(forKey: Key.antigravityEnabled)
        jellyEnabled = defaults.bool(forKey: Key.jellyEnabled)
        tricksEnabled = defaults.bool(forKey: Key.tricksEnabled)
        reminderSign = defaults.bool(forKey: Key.reminderSign)
        morningNote = defaults.bool(forKey: Key.morningNote)
        towerEnabled = defaults.bool(forKey: Key.towerEnabled)
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: .petSettingsChanged, object: nil)
    }

    func appPath(for target: LaunchTarget) -> String {
        target == .claude ? claudeAppPath : codexAppPath
    }

    func setAppPath(_ path: String, for target: LaunchTarget) {
        if target == .claude { claudeAppPath = path } else { codexAppPath = path }
    }
}

// MARK: - Окно настроек

final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show(launcher: AppLauncher) {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(launcher: launcher))
            let w = NSWindow(contentViewController: host)
            w.title = "Claude Pet — настройки"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        // Агент не всегда может активировать себя сам (macOS 14+), и окно оказывается
        // позади активного приложения. Поэтому оно временно плавает над всеми,
        // а после первого клика (приложение активно) возвращается на обычный уровень.
        window?.level = .floating
        activateApp()
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if NSApp.isActive { window?.level = .normal }
    }
}

func activateApp() {
    if #available(macOS 14, *) {
        NSApp.activate()
    } else {
        NSApp.activate(ignoringOtherApps: true)
    }
}

func chooseApplication(title: String) -> String? {
    let panel = NSOpenPanel()
    panel.title = title
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    activateApp()
    return panel.runModal() == .OK ? panel.url?.path : nil
}

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    let launcher: AppLauncher
    @ViewState private var trusted = DockLocator.isTrusted
    @ViewState private var launchAtLogin = LaunchAtLogin.isEnabled
    @ViewState private var loginError: String?
    private let poll = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("Режим") {
                Picker("Где живёт пет", selection: $settings.desktopPetEnabled) {
                    Text("Пет на рабочем столе").tag(true)
                    Text("Menu bar").tag(false)
                }
                .pickerStyle(.radioGroup)

                Toggle("Запускать при входе в систему", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        loginError = LaunchAtLogin.set(on)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }))
                Text("Автозапуск: \(LaunchAtLogin.statusText). Установлено: \(Diagnostics.installLocation)\(loginError.map { "\nОшибка: \($0)" } ?? "")")
                    .font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    Image(systemName: trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(trusted ? .green : .orange)
                    Text(trusted
                         ? "Доступ к Accessibility выдан"
                         : "Нет доступа к Accessibility, поэтому пет живёт в menu bar")
                }
                if !trusted {
                    HStack {
                        Button("Запросить доступ…") { DockLocator.requestTrust() }
                        Button("Открыть настройки Универсального доступа") { DockLocator.openAccessibilitySettings() }
                    }
                }
            }

            Section("Пет") {
                LabeledContent("Имя пета") {
                    TextField("Пет", text: $settings.petName).frame(width: 180)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Свои фразы — по одной на строку, %name% — имя пета")
                    TextEditor(text: $settings.customPhrases)
                        .font(.body)
                        .frame(height: 64)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                }
                HStack(alignment: .center, spacing: 14) {
                    let look = Appearance.resolve(hat: settings.hat, accessory: settings.accessory,
                                                  festive: settings.festive, birthday: settings.birthday,
                                                  weather: nil, isNight: false)
                    Image(nsImage: Sprites.image(.idle, facingRight: true, pixel: 3, hat: look.hat,
                                                 color: settings.color, accessory: look.accessory))
                        .interpolation(.none)
                    VStack(alignment: .leading) {
                        Picker("Шляпка", selection: $settings.hat) {
                            ForEach(PetHat.allCases) { h in
                                Text(Achievements.shared.isAvailable(h) ? h.title : "\(h.title) — за достижение")
                                    .tag(h)
                                    .disabled(!Achievements.shared.isAvailable(h))
                            }
                        }
                        Picker("Аксессуар", selection: $settings.accessory) {
                            ForEach(PetAccessory.selectable) { Text($0.title).tag($0) }
                        }
                        Picker("Вид", selection: $settings.evolutionStage) {
                            Text("Авто (по уровню)").tag(-1)
                            let reached = Settings.reachedStage(level: PetProgress.shared.level)
                            ForEach(0...3, id: \.self) { st in
                                let names = ["Исходный", "Ушки (ур. 10)", "Хвост (ур. 15)", "Походка (ур. 20)"]
                                Text(st <= reached ? names[st] : "\(names[st]) — ещё не открыто").tag(st).disabled(st > reached)
                            }
                        }
                        Picker("Размер", selection: $settings.size) {
                            ForEach(PetSize.allCases) { Text($0.title).tag($0) }
                        }
                        Picker("Цвет", selection: $settings.color) {
                            ForEach(PetColor.allCases) { c in
                                Text(PetProgress.shared.isUnlocked(c) ? c.title : "\(c.title) — с \(c.requiredLevel) уровня")
                                    .tag(c)
                                    .disabled(!PetProgress.shared.isUnlocked(c))
                            }
                        }
                    }
                }
                if settings.color == .custom {
                    ColorPicker("Свой цвет", selection: $settings.customColor, supportsOpacity: false)
                }
                Toggle("Праздничные наряды (Новый год, день рождения)", isOn: $settings.festive)
                Toggle("Пасхалки: Хэллоуин, 1 апреля, пятница 13-е", isOn: $settings.easterEggs)
                Toggle("Огонёк серии дней над головой", isOn: $settings.streakFlame)
                Toggle("Праздновать коммиты в проекте Claude Code", isOn: $settings.gitCelebrations)
                Toggle("Реагировать на нагрузку процессора и полный диск", isOn: $settings.loadReactions)
                Toggle("Напоминать, если Mac не перезагружался больше 10 дней", isOn: $settings.uptimeReminder)
                Toggle("Наушники и громкость: надевает наушники, на максимуме затыкает уши", isOn: $settings.audioReactions)
                Toggle("Сессии: цифра над головой и клоны-субагенты", isOn: $settings.showSessions)
                Toggle("«Всё забыл», когда Claude сжимает контекст", isOn: $settings.compactReaction)
                Toggle("Модель сессии: на Opus — очки умника, на Haiku — быстрее", isOn: $settings.modelStyle)
                Toggle("Итог сессии: при закрытии Claude Code пет отдаёт честь и показывает цифры", isOn: $settings.sessionSummary)
                Toggle("Стопка бумаг в лапке: чем больше правок файлов у Claude, тем выше", isOn: $settings.paperStack)
                Toggle("Бачок на спине: насколько заполнен контекст сессии Claude Code", isOn: $settings.contextTank)
                Toggle("Опасная команда Claude (rm -rf, push --force, reset --hard) — пет закрывает глаза", isOn: $settings.dangerReaction)
                Toggle("Тесты и сборка у Claude Code: зелёные — радуется, красные — хватается за голову", isOn: $settings.testReactions)
                Toggle("Фото дня: пет сам снимает смешной момент (только свой спрайт) в альбом", isOn: $settings.photoOfDay)
                Toggle("Яйцо дракончика: редкая находка, вылупляется через 3 рабочих дня", isOn: $settings.dragonEgg)
                Toggle("Цветок в горшке: растёт от серии дней, поливается кликом", isOn: $settings.flowerPot)
                Toggle("Квесты дня: три задания с наградой монетами", isOn: $settings.questsEnabled)
                Toggle("Значок в menu bar показывает настроение пета и колечко остатка лимита", isOn: $settings.menuBarMood)
                Toggle("Костёр: вас нет больше 10 минут — пет греется у костра", isOn: $settings.campfireAway)
                Toggle("Флешка или диск: подключили — приезжает верхом, извлекли — машет вслед", isOn: $settings.volumesReaction)
                Toggle("Жвачка: пока Claude или Codex думает, надувает пузырь", isOn: $settings.gumBubble)
                Toggle("Пакман: иногда уходит за край экрана и выходит с другой стороны", isOn: $settings.pacmanWrap)
                Toggle("Ночью над петом звёзды и луна в текущей фазе; в полнолуние воет", isOn: $settings.moonNight)
                Toggle("Тёмная тема macOS — пет в пижаме и ночном колпаке", isOn: $settings.darkPajamas)
                Toggle("Простуда: зимой без шарфа пет чихает", isOn: $settings.coldSneeze)
                Toggle("Понедельник: до полудня ворчит и ходит медленнее", isOn: $settings.mondayBlues)
                Toggle("Анекдоты про программистов по ⇧-клику на пете", isOn: $settings.jokesEnabled)
                Toggle("Caps Lock включён — пет говорит КАПСОМ", isOn: $settings.capsShout)
                Toggle("Перекуры: раз в 45–90 минут (не больше 8 в день), друг приходит за компанию", isOn: $settings.smokeBreaks)
                Toggle("Бар: по пятницам и субботам вечером пет (и друг) выпивают, наутро похмелье", isOn: $settings.barNights)
                Toggle("⌥ + файл на пета — открыть окно выбора с путём в промпте", isOn: $settings.filePrompt)
                Toggle("Иногда сидит рядом с кареткой в поле ввода и едет за ней", isOn: $settings.caretSitting)
                Toggle("Снег (дек–фев) и листья (сен–ноя) копятся на верхних краях окон", isOn: $settings.seasonalDrifts)
                Toggle("Рыбалка: сидя на краю Dock, иногда достаёт удочку", isOn: $settings.fishingEnabled)
                Toggle("Каракули: иногда рисует мелком рожицу или сердечко (тает за минуту)", isOn: $settings.doodlesEnabled)
                Toggle("Игры с другом: чехарда, канат, мячик; заразная зевота", isOn: $settings.friendGames)
                Toggle("Улитка-питомец (с 6-го уровня) ползает за петом", isOn: $settings.snailEnabled)
                Toggle("Находки: раз в 2–4 часа на полу сокровище, пет подбирает", isOn: $settings.treasuresEnabled)
                Toggle("Лазерная указка: зажми клавишу — у курсора красная точка, пет гоняется", isOn: $settings.laserEnabled)
                if settings.laserEnabled {
                    Picker("Клавиша указки", selection: $settings.laserKey) {
                        Text("⌃ Control").tag("control")
                        Text("⌥ Option (клики тоже проходят сквозь пета)").tag("option")
                        Text("⇧ Shift").tag("shift")
                        Text("⌘ Command").tag("command")
                    }
                }
                Toggle("Антигравитация в меню: 15 с вниз головой под menu bar", isOn: $settings.antigravityEnabled)
                Toggle("Желе: потянуть пета за бок — растянется и спружинит", isOn: $settings.jellyEnabled)
                Toggle("Трюки в меню: кувырок, сальто, «притворись мёртвым»", isOn: $settings.tricksEnabled)
                Toggle("Напоминания: пет выходит с табличкой", isOn: $settings.reminderSign)
                Toggle("Утром — записка на полу с итогами вчерашнего дня", isOn: $settings.morningNote)
                Toggle("Долгая задача агента — пет строит башню из кубиков", isOn: $settings.towerEnabled)
                Toggle("Стучать по экрану, когда Claude или Codex ждёт тебя (нужны хуки, см. README)", isOn: $settings.waitingAlerts)
                LabeledContent("Звать на перерыв через, мин (0 — нет)") {
                    TextField("90", value: $settings.breakMinutes, format: .number).frame(width: 70)
                }
                LabeledContent("Помодоро: работа / отдых, мин") {
                    HStack {
                        TextField("25", value: $settings.pomodoroWork, format: .number).frame(width: 50)
                        TextField("5", value: $settings.pomodoroRest, format: .number).frame(width: 50)
                    }
                }
                HStack {
                    Text("День рождения")
                    Picker("", selection: $settings.birthdayDay) {
                        Text("—").tag(0)
                        ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                    }.frame(width: 70)
                    Picker("", selection: $settings.birthdayMonth) {
                        Text("—").tag(0)
                        ForEach(1...12, id: \.self) { m in Text(Calendar.current.standaloneMonthSymbols[m - 1]).tag(m) }
                    }.frame(width: 130)
                }
                Toggle("Эффекты: пыль, сердечки, искры, конфетти", isOn: $settings.effectsEnabled)
                Toggle("Пиксельные следы за петом", isOn: $settings.trailsEnabled)
                Toggle("Сны: во сне иконка самого заметного события дня", isOn: $settings.dreams)
                Toggle("Гости: иногда пробегает мышка или пролетает бабочка", isOn: $settings.visitorsEnabled)
                Toggle("Домик: кроватка, миска и коврик из магазина", isOn: $settings.showHome)
                LabeledContent("Город для погоды") {
                    TextField("например, Москва", text: $settings.weatherCity).frame(width: 180)
                }
                Text("Погода нужна для наряда «Авто»: зонтик в дождь, шарф в холод, очки в солнце. Название города отправляется в бесплатный сервис Open-Meteo раз в час. Пусто — погода выключена, запросов нет.")
                    .font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Погладить: провести курсором туда-сюда над петом", isOn: $settings.pettingEnabled)
                Toggle("Вкусы в еде: любит .swift и .md, не любит .pdf, объедается .zip", isOn: $settings.foodTastes)
                Toggle("Звуки: прыжок, «Готово!», уровень, ошибка", isOn: $settings.soundsEnabled)
                if settings.soundsEnabled {
                    LabeledContent("Громкость") {
                        Slider(value: $settings.soundVolume, in: 0...1).frame(width: 180)
                    }
                }
                Toggle("Тихий режим: без облачков и звуков, пет ходит медленнее", isOn: $settings.quietMode)
                Toggle("Характер дня: лентяй, непоседа, ворчун или романтик", isOn: $settings.personalityEnabled)
                if settings.personalityEnabled {
                    Picker("Характер", selection: $settings.personalityPinned) {
                        Text("Новый каждый день").tag("")
                        ForEach(Personality.allCases) { Text($0.title.capitalized).tag($0.rawValue) }
                    }
                }
                Toggle("Иногда говорить фразы в облачке", isOn: $settings.chatterEnabled)
                Toggle("Друг-пет в цвете Codex", isOn: $settings.friendEnabled)
                Text("Покормить пета можно из меню или бросив на него любой файл — это «печенька», сам файл никак не меняется. Без еды через несколько часов пет начинает грустить.")
                    .font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                let progress = PetProgress.shared
                VStack(alignment: .leading, spacing: 4) {
                    Text("Уровень \(progress.level) · опыт \(Fmt.tokens(progress.xp)) токенов")
                    ProgressView(value: progress.progressToNext)
                    Text("Опыт — токены Claude Code и Codex. До уровня \(progress.level + 1): \(Fmt.tokens(max(PetProgress.xpRequired(forLevel: progress.level + 1) - progress.xp, 0))). Уровни открывают новые цвета.")
                        .font(.caption).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Печатать на ноутбуке, когда печатаю я", isOn: $settings.typingEnabled)
            }

            Section("Поведение") {
                Picker("Режим", selection: $settings.interactionsEnabled) {
                    Text("Обычный").tag(false)
                    Text("Взаимодействие").tag(true)
                }
                .pickerStyle(.segmented)
                Text(settings.interactionsEnabled
                     ? "Пет ходит по окнам и строкам списков в активном приложении (например, по чатам в Telegram), обнимает курсор, следит за ним, бежит к нему и пытается допрыгнуть, а при переключении приложений запрыгивает на их иконку в Dock."
                     : "Пет гуляет внизу экрана и по Dock, на курсор и приложения не реагирует.")
                    .font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if settings.interactionsEnabled {
                    Toggle("Может брать курсор в лапки и уносить", isOn: $settings.carryCursor)
                    Toggle("Может толкать окна", isOn: $settings.pushWindows)
                    Toggle("Тащит коробку, когда что-то скачалось", isOn: $settings.downloadsReaction)
                    Text("Если подержать курсор на пете пару секунд, он иногда уносит его на несколько шагов. Любое движение мышью сразу его отпускает.")
                        .font(.caption).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Приложения") {
                ForEach(LaunchTarget.allCases) { target in
                    AppPathRow(target: target, launcher: launcher, settings: settings)
                }
            }

            Section {
                Toggle("Будильник: сказать, когда почти пустой лимит сбросился", isOn: $settings.limitAlarm)
                Toggle("Прогноз: на сколько хватит лимита при нынешнем темпе", isOn: $settings.forecastEnabled)
                LabeledContent("Токенов за 5 часов") {
                    TextField("0", value: $settings.claudeLimit5h, format: .number).frame(width: 140)
                }
                LabeledContent("Токенов за 7 дней") {
                    TextField("0", value: $settings.claudeLimitWeek, format: .number).frame(width: 140)
                }
                Text("Anthropic не хранит лимиты подписки на диске. Если задать свой ориентир (0 — не задан), пет покажет процент от него. Считаются токены ввода, вывода и записи в кэш.")
                    .font(.caption).foregroundColor(.secondary)
            } header: {
                Text("Свой лимит для Claude (необязательно)")
            }
        }
        .formStyle(.grouped)
        // Grouped Form прокручивается сам и не сообщает высоту: без явного размера
        // окно схлопывается до заголовка.
        .frame(width: 540, height: 800)
        .onReceive(poll) { _ in trusted = DockLocator.isTrusted }
    }
}

private struct AppPathRow: View {
    let target: LaunchTarget
    let launcher: AppLauncher
    @ObservedObject var settings: Settings

    var body: some View {
        let resolved = launcher.resolve(target)
        let override = settings.appPath(for: target)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(target.title).bold()
                Spacer()
                Button("Выбрать…") {
                    if let path = chooseApplication(title: "Где находится \(target.title)?") {
                        settings.setAppPath(path, for: target)
                    }
                }
                if !override.isEmpty {
                    Button("Сбросить") { settings.setAppPath("", for: target) }
                }
            }
            if let r = resolved {
                Text("\(r.url.path) (\(r.source.rawValue))").font(.caption).foregroundColor(.secondary)
            } else {
                Text("Не найдено. Укажите путь вручную.").font(.caption).foregroundColor(.orange)
            }
            if launcher.overrideIsBroken(target) {
                Text("Путь из настроек не существует: \(override)").font(.caption).foregroundColor(.red)
            }
        }
    }
}
