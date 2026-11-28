import Foundation

/// Характер дня: выпадает раз в сутки, не повторяет вчерашний и держится до полуночи
/// (в том числе после перезапуска). Можно выключить или закрепить в настройках.
enum Personality: String, CaseIterable, Identifiable {
    case lazy, fidget, grumpy, romantic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lazy: return "лентяй"
        case .fidget: return "непоседа"
        case .grumpy: return "ворчун"
        case .romantic: return "романтик"
        }
    }

    var announcement: String {
        switch self {
        case .lazy: return "Сегодня я лентяй. Разбуди, если что…"
        case .fidget: return "Сегодня я непоседа! Побежали!"
        case .grumpy: return "Сегодня я ворчун. Не трогай. Ну ладно, трогай."
        case .romantic: return "Сегодня я романтик 💕"
        }
    }

    /// Реплики характера (в дополнение к обычным).
    var phrases: [String] {
        switch self {
        case .lazy: return ["Зачем ходить, если можно лежать?", "Ещё пять минуточек…", "Я экономлю энергию"]
        case .fidget: return ["Куда бежим?!", "Не могу усидеть!", "Давай что-нибудь сделаем!"]
        case .grumpy: return ["Хм.", "Опять работа…", "Раньше было лучше", "Ну и чего?"]
        case .romantic: return ["Ты сегодня прекрасен", "Обнимемся?", "Как хорошо вместе 💕"]
        }
    }

    // MARK: Выбор на день

    private static func dayKey(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Характер на сегодня (nil — выключено). Если день сменился, выбирает новый.
    /// Возвращает также, был ли он выбран прямо сейчас (для утреннего облачка).
    static func today() -> (personality: Personality, fresh: Bool)? {
        let s = Settings.shared
        guard s.personalityEnabled else { return nil }
        if let pinned = Personality(rawValue: s.personalityPinned) { return (pinned, false) }
        let d = UserDefaults.standard
        let key = dayKey()
        if d.string(forKey: "personalityDay") == key, let p = Personality(rawValue: d.string(forKey: "personalityValue") ?? "") {
            return (p, false)
        }
        let yesterday = Personality(rawValue: d.string(forKey: "personalityValue") ?? "")
        let p = allCases.filter { $0 != yesterday }.randomElement() ?? .fidget
        d.set(key, forKey: "personalityDay")
        d.set(p.rawValue, forKey: "personalityValue")
        d.set(p.rawValue, forKey: "personality-\(key)") // для дневника
        Diagnostics.shared.log("Характер дня: \(p.title)")
        return (p, true)
    }

    /// Характер на сегодня без выбора нового (для подсказки).
    static var current: Personality? {
        let s = Settings.shared
        guard s.personalityEnabled else { return nil }
        if let pinned = Personality(rawValue: s.personalityPinned) { return pinned }
        return on(daysAgo: 0)
    }

    /// Характер, который был в указанный день (для дневника и записки).
    static func on(daysAgo: Int) -> Personality? {
        guard let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) else { return nil }
        return Personality(rawValue: UserDefaults.standard.string(forKey: "personality-\(dayKey(date))") ?? "")
    }
}
