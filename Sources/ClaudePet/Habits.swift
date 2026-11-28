import Foundation

/// Вредные привычки петов: перекуры и бар по пятницам и субботам.
/// Счётчики — в дневнике (PetDiary), выпитое за вечер — по ключу вечера.
enum Habits {
    /// Больше стольких перекуров за день пет не делает — «бросает до завтра».
    static let maxSmokesPerDay = 8
    /// За вечер не больше стольких бокалов, дальше — вода.
    static let maxDrinks = 5

    /// Вечер считается до 4 утра: ночь с пятницы на субботу — всё ещё пятница.
    private static func eveningDate(_ d: Date = Date()) -> Date { d.addingTimeInterval(-4 * 3600) }

    private static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Пятница или суббота, с 18:00 до 4:00.
    static var isBarTime: Bool {
        let now = Date()
        let weekday = Calendar.current.component(.weekday, from: eveningDate(now)) // 1 — воскресенье
        let hour = Calendar.current.component(.hour, from: now)
        return (weekday == 6 || weekday == 7) && (hour >= 18 || hour < 4)
    }

    static var isFriday: Bool { Calendar.current.component(.weekday, from: eveningDate()) == 6 }

    private static func key(friend: Bool, evening: Date) -> String {
        "drinks-\(friend ? "friend" : "pet")-\(dayKey(evening))"
    }

    /// Выпито за текущий вечер (0, если сейчас не бар).
    static func drinksTonight(friend: Bool) -> Int {
        isBarTime ? UserDefaults.standard.integer(forKey: key(friend: friend, evening: eveningDate())) : 0
    }

    static func addDrink(friend: Bool) {
        let k = key(friend: friend, evening: eveningDate())
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: k) + 1, forKey: k)
    }

    /// Утро субботы или воскресенья (6–13 ч) после вечера, где выпито 4 и больше, — похмелье.
    static func hungover(friend: Bool) -> Bool {
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        guard hour >= 6 && hour < 13,
              let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) else { return false }
        let weekday = Calendar.current.component(.weekday, from: yesterday)
        guard weekday == 6 || weekday == 7 else { return false }
        return UserDefaults.standard.integer(forKey: key(friend: friend, evening: yesterday)) >= 4
    }

    static var todayKey: String { dayKey(Date()) }
}
