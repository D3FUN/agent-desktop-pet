import Foundation

extension Notification.Name {
    /// Новый уровень: в userInfo["level"] — номер уровня.
    static let petLevelUp = Notification.Name("ClaudePetLevelUp")
}

/// Прогресс пета, сохраняется в UserDefaults:
/// - опыт = токены Claude Code и Codex, потраченные с момента установки
///   (плюс неделя истории при первом запуске);
/// - уровень растёт с опытом и открывает новые цвета;
/// - сытость: пет проголодается через несколько часов после кормёжки.
final class PetProgress {
    static let shared = PetProgress()

    private let defaults = UserDefaults.standard
    private enum Key {
        static let xp = "progressXP"
        static let claudeMark = "progressClaudeCountedUntil"
        static let codexMark = "progressCodexCountedUntil"
        static let lastFed = "progressLastFed"
        static let feedCount = "progressFeedCount"
        static let activeDays = "progressActiveDays"
    }

    private(set) var xp: Int
    private(set) var lastFed: Date
    private(set) var feedCount: Int

    private init() {
        xp = defaults.integer(forKey: Key.xp)
        lastFed = (defaults.object(forKey: Key.lastFed) as? Date) ?? Date()
        feedCount = defaults.integer(forKey: Key.feedCount)
        if defaults.object(forKey: Key.lastFed) == nil { defaults.set(lastFed, forKey: Key.lastFed) }
    }

    // MARK: Уровни

    /// Сколько опыта нужно для уровня n: 2 млн × (n − 1)².
    static func xpRequired(forLevel n: Int) -> Int { 2_000_000 * (n - 1) * (n - 1) }

    var level: Int {
        var n = 1
        while xp >= Self.xpRequired(forLevel: n + 1) { n += 1 }
        return n
    }

    /// Доля пути до следующего уровня, 0…1.
    var progressToNext: Double {
        let lo = Self.xpRequired(forLevel: level)
        let hi = Self.xpRequired(forLevel: level + 1)
        return Double(xp - lo) / Double(max(hi - lo, 1))
    }

    func isUnlocked(_ color: PetColor) -> Bool { level >= color.requiredLevel }

    // MARK: День рождения пета

    /// Дата первой установки (сохраняется один раз).
    var birthDate: Date {
        if let d = defaults.object(forKey: "petBirthDate") as? Date { return d }
        let now = Date()
        defaults.set(now, forKey: "petBirthDate")
        return now
    }

    var ageDays: Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: birthDate),
                                        to: Calendar.current.startOfDay(for: Date())).day ?? 0
    }

    /// Сегодня годовщина установки (N > 0 лет) — один раз в год.
    func birthdayToCelebrate() -> Int? {
        let cal = Calendar.current
        let b = cal.dateComponents([.year, .month, .day], from: birthDate)
        let t = cal.dateComponents([.year, .month, .day], from: Date())
        guard b.month == t.month, b.day == t.day, let by = b.year, let ty = t.year, ty > by else { return nil }
        let key = "petBirthdayCelebrated-\(ty)"
        guard !defaults.bool(forKey: key) else { return nil }
        defaults.set(true, forKey: key)
        return ty - by
    }

    // MARK: Серия дней

    private static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Дни с активностью Claude или Codex (по логам), хранятся 60 дней.
    private var activeDays: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.activeDays) ?? []) }
        // Array(...): ArraySlice не сохраняется в UserDefaults (падение при записи).
        set { defaults.set(Array(Array(newValue).sorted().suffix(60)), forKey: Key.activeDays) }
    }

    /// Дней подряд с активностью: до сегодня, а если сегодня ещё не было — до вчера.
    var streak: Int {
        let days = activeDays
        let cal = Calendar.current
        var date = Date()
        if !days.contains(Self.dayKey(date)) { date = cal.date(byAdding: .day, value: -1, to: date) ?? date }
        var n = 0
        while days.contains(Self.dayKey(date)) {
            n += 1
            date = cal.date(byAdding: .day, value: -1, to: date) ?? date
        }
        return n
    }

    /// Добавляет токены, потраченные после последнего учёта. Даты учёта хранятся
    /// отдельно для Claude и Codex, поэтому ничего не считается дважды.
    func accrue(from snapshot: UsageSnapshot) {
        var days = activeDays
        let daysBefore = days.count
        if case .ok(let u) = snapshot.claude { u.timeline.forEach { days.insert(Self.dayKey($0.date)) } }
        if case .ok(let u) = snapshot.codex { u.timeline.forEach { days.insert(Self.dayKey($0.date)) } }
        if days.count != daysBefore {
            activeDays = days
            Diagnostics.shared.log("Серия дней: \(streak)")
        }
        let before = level
        if case .ok(let u) = snapshot.claude { add(u.timeline, markKey: Key.claudeMark) }
        if case .ok(let u) = snapshot.codex { add(u.timeline, markKey: Key.codexMark) }
        defaults.set(xp, forKey: Key.xp)
        let after = level
        if after > before {
            NotificationCenter.default.post(name: .petLevelUp, object: nil, userInfo: ["level": after])
        }
    }

    private func add(_ timeline: [(date: Date, tokens: Int)], markKey: String) {
        let mark = (defaults.object(forKey: markKey) as? Date) ?? .distantPast
        var newest = mark
        var added = 0
        for item in timeline where item.date > mark {
            xp += item.tokens
            added += item.tokens
            newest = max(newest, item.date)
        }
        defaults.set(newest, forKey: markKey)
        // Монеты: 1 за каждые 100 тыс. токенов, остаток копится.
        let pool = defaults.integer(forKey: "coinTokenPool") + added
        Shop.shared.earn(pool / 100_000, reason: "токены")
        defaults.set(pool % 100_000, forKey: "coinTokenPool")
    }

    // MARK: Сытость

    enum Hunger { case full, peckish, hungry, starving }

    var hunger: Hunger {
        let hours = Date().timeIntervalSince(lastFed) / 3600
        switch hours {
        case ..<3: return .full
        case ..<5: return .peckish
        case ..<9: return .hungry
        default: return .starving
        }
    }

    func feed() {
        lastFed = Date()
        feedCount += 1
        defaults.set(lastFed, forKey: Key.lastFed)
        defaults.set(feedCount, forKey: Key.feedCount)
    }
}
