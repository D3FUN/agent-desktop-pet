import Foundation

/// Квесты дня: три маленьких задания по счётчикам дневника, за каждое — монеты.
/// Набор на день выбирается по дате, так что он одинаков после перезапуска.
enum Quest: String, CaseIterable {
    case balls, commits, meals, pets, answers, tricks, jokes, critters, pomodoros, jumps

    var counter: PetDiary.Counter {
        switch self {
        case .balls: return .balls
        case .commits: return .commits
        case .meals: return .meals
        case .pets: return .pets
        case .answers: return .answers
        case .tricks: return .tricks
        case .jokes: return .jokes
        case .critters: return .critters
        case .pomodoros: return .pomodoros
        case .jumps: return .jumps
        }
    }

    var goal: Int {
        switch self {
        case .balls, .pets: return 3
        case .commits, .meals, .tricks: return 2
        case .answers: return 5
        case .jokes, .critters, .pomodoros: return 1
        case .jumps: return 30
        }
    }

    var title: String {
        switch self {
        case .balls: return "Кинь мячик 3 раза (пет должен принести)"
        case .commits: return "Закоммить дважды"
        case .meals: return "Покорми пета 2 раза"
        case .pets: return "Погладь пета 3 раза"
        case .answers: return "Дождись 5 ответов Claude или Codex"
        case .tricks: return "Попроси 2 трюка"
        case .jokes: return "Послушай анекдот (⇧-клик)"
        case .critters: return "Помоги поймать гостя"
        case .pomodoros: return "Отработай один помодоро"
        case .jumps: return "Пусть пет напрыгает 30 раз"
        }
    }

    var progress: Int { min(goal, Int(PetDiary.shared.today(counter))) }
    var isDone: Bool { progress >= goal }

    static let reward = 10
    static let bonus = 10

    /// Три квеста на сегодня.
    static var today: [Quest] {
        let c = Calendar.current.dateComponents([.year, .day], from: Date())
        var seed = UInt64((c.year ?? 0) * 1000 + (c.day ?? 0)) &* 2654435761
        var pool = allCases
        var picked: [Quest] = []
        while picked.count < 3 && !pool.isEmpty {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            picked.append(pool.remove(at: Int(seed >> 33) % pool.count))
        }
        return picked
    }

    /// Новые выполненные квесты (каждый засчитывается один раз в день) и бонус за все три.
    static func checkCompleted() -> (fresh: [Quest], allDone: Bool) {
        let key = "questsDone-\(Habits.todayKey)"
        var done = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let quests = today
        let fresh = quests.filter { $0.isDone && !done.contains($0.rawValue) }
        guard !fresh.isEmpty else { return ([], false) }
        fresh.forEach { done.insert($0.rawValue) }
        UserDefaults.standard.set(Array(done), forKey: key)
        return (fresh, quests.allSatisfy { done.contains($0.rawValue) })
    }
}
