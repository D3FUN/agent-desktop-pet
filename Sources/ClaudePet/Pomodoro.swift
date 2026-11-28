import Foundation

/// Помодоро: работа → отдых → конец. Длительность — из настроек.
final class Pomodoro: ObservableObject {
    static let shared = Pomodoro()

    enum Phase { case off, work, rest }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var remaining: TimeInterval = 0
    /// Смена фазы (для реплик пета): новая фаза.
    var onPhaseChange: ((Phase) -> Void)?

    private var endDate = Date()
    private var timer: Timer?

    var isActive: Bool { phase != .off }

    var remainingText: String {
        let s = max(0, Int(remaining.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    func start() {
        begin(.work, minutes: max(1, Settings.shared.pomodoroWork))
    }

    func stop() {
        Diagnostics.shared.log("Помодоро: остановлено")
        finish()
        onPhaseChange?(.off)
    }

    private func begin(_ p: Phase, minutes: Int) {
        phase = p
        endDate = Date().addingTimeInterval(Double(minutes) * 60)
        remaining = endDate.timeIntervalSinceNow
        Diagnostics.shared.log("Помодоро: \(p == .work ? "работа" : "отдых") \(minutes) мин")
        if timer == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.2
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        onPhaseChange?(p)
    }

    private func tick() {
        remaining = endDate.timeIntervalSinceNow
        guard remaining <= 0 else { return }
        switch phase {
        case .work:
            PetDiary.shared.add(.pomodoros)
            begin(.rest, minutes: max(1, Settings.shared.pomodoroRest))
        case .rest:
            Diagnostics.shared.log("Помодоро: цикл завершён")
            finish()
            onPhaseChange?(.off)
        case .off:
            finish()
        }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        phase = .off
        remaining = 0
    }
}
