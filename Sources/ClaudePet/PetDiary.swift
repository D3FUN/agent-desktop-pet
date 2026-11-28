import Foundation

/// Дневник пета: счётчики за каждый день (хранится 14 дней в UserDefaults).
/// Служит и для «Отчёта за день», и для достижений.
final class PetDiary {
    static let shared = PetDiary()

    enum Counter: String, CaseIterable {
        case jumps, walked, sleepSeconds, meals, answers, errors, screenshots, chats, hugs, balls, critters, pets, commits, breaks, pomodoros, sweats, compacts, purchases, cookies, waits, limitResets, downloads, towers, notes, reminders, tricks, jellies, antigravity, lasers, treasures, friendGames, doodles, fish, snowmen, caretRides, filePrompts, smokes, friendSmokes, drinks, friendDrinks, jokes, sneezes, howls, wraps, gum, volumes, campfires, ducks, waterings, photos, hideSeek, testsGreen, testsRed, dangers, contextAlerts, sessions
    }

    private let defaults = UserDefaults.standard

    private static func key(for date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "diary-%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func add(_ counter: Counter, _ amount: Double = 1) {
        let k = Self.key(for: Date())
        var day = (defaults.dictionary(forKey: k) as? [String: Double]) ?? [:]
        day[counter.rawValue, default: 0] += amount
        defaults.set(day, forKey: k)
        // Итоги за всё время — для достижений.
        var total = (defaults.dictionary(forKey: "diary-total") as? [String: Double]) ?? [:]
        total[counter.rawValue, default: 0] += amount
        defaults.set(total, forKey: "diary-total")
        prune()
    }

    func today(_ counter: Counter) -> Double {
        ((defaults.dictionary(forKey: Self.key(for: Date())) as? [String: Double]) ?? [:])[counter.rawValue] ?? 0
    }

    /// Значение счётчика за день `daysAgo` дней назад (0 — сегодня).
    func value(_ counter: Counter, daysAgo: Int) -> Double {
        guard let d = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) else { return 0 }
        return ((defaults.dictionary(forKey: Self.key(for: d)) as? [String: Double]) ?? [:])[counter.rawValue] ?? 0
    }

    /// Русское окончание: 1 мышку, 2 мышки, 5 мышек.
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let m10 = n % 10, m100 = n % 100
        if m10 == 1 && m100 != 11 { return "\(n) \(one)" }
        if (2...4).contains(m10) && !(12...14).contains(m100) { return "\(n) \(few)" }
        return "\(n) \(many)"
    }

    /// Текст утренней записки по вчерашним счётчикам; nil — вчера ничего не было.
    var yesterdayNote: String? {
        let v = { (c: Counter) in Int(self.value(c, daysAgo: 1)) }
        var parts: [String] = []
        if v(.critters) > 0 { parts.append("поймал " + Self.plural(v(.critters), "гостя", "гостей", "гостей")) }
        if v(.meals) > 0 { parts.append("съел " + Self.plural(v(.meals), "печеньку", "печеньки", "печенек")) }
        let sleep = v(.sleepSeconds) / 60
        if sleep > 0 { parts.append("поспал " + Self.plural(sleep, "минуту", "минуты", "минут")) }
        if v(.jumps) > 0 { parts.append("прыгнул " + Self.plural(v(.jumps), "раз", "раза", "раз")) }
        if v(.answers) > 0 { parts.append("дождался " + Self.plural(v(.answers), "ответа", "ответов", "ответов") + " агентов") }
        if v(.commits) > 0 { parts.append("отпраздновал " + Self.plural(v(.commits), "коммит", "коммита", "коммитов")) }
        if v(.balls) > 0 { parts.append("принёс мячик " + Self.plural(v(.balls), "раз", "раза", "раз")) }
        if v(.hugs) + v(.pets) > 0 { parts.append("получил " + Self.plural(v(.hugs) + v(.pets), "обнимашку", "обнимашки", "обнимашек")) }
        if v(.towers) > 0 { parts.append("построил " + Self.plural(v(.towers), "башню", "башни", "башен")) }
        guard !parts.isEmpty else { return nil }
        var text = "Вчера я " + parts.prefix(5).joined(separator: ", ") + "."
        if let p = Personality.on(daysAgo: 1) { text += " Был \(p.title)." }
        return text + " — \(Settings.shared.displayName)"
    }

    func total(_ counter: Counter) -> Double {
        ((defaults.dictionary(forKey: "diary-total") as? [String: Double]) ?? [:])[counter.rawValue] ?? 0
    }

    private var lastPrune = Date.distantPast

    private func prune() {
        guard Date().timeIntervalSince(lastPrune) > 3600 else { return }
        lastPrune = Date()
        let keep = Set((0..<14).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }.map(Self.key))
        for k in defaults.dictionaryRepresentation().keys where k.hasPrefix("diary-2") && !keep.contains(k) {
            defaults.removeObject(forKey: k)
        }
    }

    /// Самый заметный счётчик дня для снов. Масштабы разные (пиксели пути против
    /// штук), поэтому каждый делится на «обычное» дневное значение.
    var dreamIcon: DreamIcon? {
        let candidates: [(DreamIcon, Double)] = [
            (.jump, today(.jumps) / 20), (.walk, today(.walked) / 3000), (.meal, today(.meals)),
            (.answer, today(.answers) / 5), (.commit, today(.commits)), (.heart, today(.pets) + today(.hugs)),
            (.ball, today(.balls)), (.critter, today(.critters)), (.camera, today(.screenshots)),
        ]
        guard let best = candidates.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return best.0
    }

    /// Что пет «делал» сегодня.
    var petSummary: String {
        let km = today(.walked) / 1000
        let walked = km >= 1 ? String(format: "%.1f км", km) : "\(Int(today(.walked))) pt"
        let sleepMin = Int(today(.sleepSeconds) / 60)
        return """
        Дневник: \(Settings.shared.displayName), \(PetProgress.shared.ageDays) дн. от роду, сегодня\(Personality.on(daysAgo: 0).map { " (\($0.title))" } ?? "")
        прыжков — \(Int(today(.jumps))), прошёл \(walked),
        спал \(sleepMin) мин, ел \(Int(today(.meals))) раз,
        обнимашек — \(Int(today(.hugs))), погладили — \(Int(today(.pets))), мячиков — \(Int(today(.balls)))
        """ + (today(.smokes) + today(.drinks) > 0
            ? "\nперекуров — \(Int(today(.smokes))), выпито — \(Int(today(.drinks))) 🍺" : "")
    }
}
