import AppKit
import Charts
import SwiftUI

/// Окно «График за неделю»: токены Claude и Codex по дням и разбивка по проектам Claude Code.
/// Данные — те же логи, что и для лимитов (только счётчики токенов, не содержимое).
final class WeekChartWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let usage: UsageStore

    init(usage: UsageStore) {
        self.usage = usage
    }

    func show() {
        usage.refresh(ifOlderThan: 30)
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: WeekChartView(usage: usage)))
            w.title = "График за неделю"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        Diagnostics.shared.log("Открыт график за неделю")
        window?.level = .floating
        activateApp()
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if NSApp.isActive { window?.level = .normal }
    }
}

struct WeekChartView: View {
    @ObservedObject var usage: UsageStore

    private struct DayValue: Identifiable {
        let day: Date
        let agent: String
        let tokens: Int
        var id: String { "\(agent)-\(day.timeIntervalSince1970)" }
    }

    private struct ProjectValue: Identifiable {
        let name: String
        let tokens: Int
        var id: String { name }
    }

    /// Последние 7 календарных дней (сегодня — последний).
    private var days: [Date] {
        let today = Calendar.current.startOfDay(for: Date())
        return (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
    }

    private func bucket(_ timeline: [(date: Date, tokens: Int)], agent: String) -> [DayValue] {
        var sums: [Date: Int] = [:]
        for e in timeline { sums[Calendar.current.startOfDay(for: e.date), default: 0] += e.tokens }
        return days.map { DayValue(day: $0, agent: agent, tokens: sums[$0] ?? 0) }
    }

    private var dayValues: [DayValue] {
        var out: [DayValue] = []
        if case .ok(let c)? = usage.snapshot?.claude { out += bucket(c.timeline, agent: "Claude") }
        if case .ok(let x)? = usage.snapshot?.codex { out += bucket(x.timeline, agent: "Codex") }
        return out
    }

    private var projects: [ProjectValue] {
        guard case .ok(let c)? = usage.snapshot?.claude else { return [] }
        let sorted = c.projectsWeek.sorted { $0.value > $1.value }
        var top = sorted.prefix(7).map { ProjectValue(name: $0.key, tokens: $0.value) }
        let rest = sorted.dropFirst(7).reduce(0) { $0 + $1.value }
        if rest > 0 { top.append(ProjectValue(name: "остальные", tokens: rest)) }
        return top.filter { $0.tokens > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Токены по дням").font(.headline)
            if dayValues.allSatisfy({ $0.tokens == 0 }) {
                Text("За неделю в логах Claude Code и Codex нет токенов.").foregroundColor(.secondary)
            } else {
                Chart(dayValues) { v in
                    BarMark(x: .value("День", v.day, unit: .day), y: .value("Токены", v.tokens))
                        .foregroundStyle(by: .value("Агент", v.agent))
                        .position(by: .value("Агент", v.agent))
                }
                .chartForegroundStyleScale(["Claude": Color(red: 0.85, green: 0.47, blue: 0.34), "Codex": Color(red: 0.25, green: 0.30, blue: 0.45)])
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks { v in
                        AxisGridLine()
                        AxisValueLabel { if let n = v.as(Int.self) { Text(Fmt.tokens(n)) } }
                    }
                }
                .frame(height: 200)
            }
            Divider()
            Text("Проекты Claude Code за неделю").font(.headline)
            if projects.isEmpty {
                Text("Нет данных по проектам.").foregroundColor(.secondary)
            } else {
                Chart(projects) { p in
                    BarMark(x: .value("Токены", p.tokens), y: .value("Проект", p.name))
                        .foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.34))
                        .annotation(position: .trailing) {
                            Text(Fmt.tokens(p.tokens)).font(.caption2).foregroundColor(.secondary)
                        }
                }
                .chartXAxis(.hidden)
                .frame(height: CGFloat(projects.count) * 28 + 10)
            }
            Text("Считаются ввод, вывод и запись в кэш; чтение кэша не входит.")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(16)
        .frame(width: 460)
        .environment(\.locale, Locale(identifier: "ru_RU")) // дни недели по-русски
    }
}
