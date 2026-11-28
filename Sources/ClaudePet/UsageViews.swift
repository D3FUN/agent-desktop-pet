import AppKit
import SwiftUI

// MARK: - Компактные шкалы остатка лимитов

/// Только шкалы «сколько осталось» — для подсказки и окна выбора.
struct LimitBarsView: View {
    @ObservedObject var usage: UsageStore
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let snap = usage.snapshot {
                claudeRows(snap.claude)
                codexRows(snap.codex)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Загрузка…").foregroundColor(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func claudeRows(_ result: ProviderResult<ClaudeUsage>) -> some View {
        switch result {
        case .unavailable:
            NoDataRow(title: "Claude")
        case .ok(let u):
            let blockUsed = u.blockActive ? u.block.main : 0
            LimitBar(title: "Claude · 5 ч",
                     remaining: remaining(used: blockUsed, limit: settings.claudeLimit5h),
                     fallbackValue: Fmt.tokens(blockUsed),
                     reset: u.blockActive ? u.blockEnd : nil)
            LimitBar(title: "Claude · неделя",
                     remaining: remaining(used: u.week.main, limit: settings.claudeLimitWeek),
                     fallbackValue: Fmt.tokens(u.week.main),
                     reset: nil)
            Text(String(format: "≈ $%.2f за 5 ч · $%.2f сегодня · по ценам API", u.costBlock, u.costToday))
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private func codexRows(_ result: ProviderResult<CodexUsage>) -> some View {
        switch result {
        case .unavailable:
            NoDataRow(title: "Codex")
        case .ok(let u):
            if u.primary == nil && u.secondary == nil {
                NoDataRow(title: "Codex")
            }
            if let w = u.primary { codexBar(w, title: "Codex · 5 ч") }
            if let w = u.secondary { codexBar(w, title: "Codex · неделя") }
            // Лимиты Codex приходят только вместе с его ответами — показываем, насколько они старые.
            if let at = u.observedAt, Date().timeIntervalSince(at) > 3600 {
                Text("данные Codex от \(Fmt.clock(at)) — обновятся после следующего ответа")
                    .font(.caption2).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func codexBar(_ w: RateWindow, title: String) -> LimitBar {
        // Если окно уже сбросилось после последней записи Codex, лимит снова полный.
        let left = w.isExpired ? 1 : max(0, 1 - w.usedPercent / 100)
        return LimitBar(title: title, remaining: left, fallbackValue: "",
                        reset: w.isExpired ? nil : w.resetsAt)
    }

    /// Остаток для Claude можно посчитать, только если задан свой лимит в настройках.
    private func remaining(used: Int, limit: Int) -> Double? {
        guard limit > 0 else { return nil }
        return max(0, 1 - Double(used) / Double(limit))
    }
}

private struct LimitBar: View {
    @ObservedObject private var forecast = LimitForecast.shared
    let title: String
    /// Доля оставшегося лимита 0…1; nil — лимит неизвестен, показываем расход.
    let remaining: Double?
    let fallbackValue: String
    let reset: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.callout)
                Spacer()
                Text(valueText).font(.callout).monospacedDigit().bold()
            }
            if let remaining {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(color(remaining))
                            .frame(width: max(geo.size.width * remaining, remaining > 0 ? 4 : 0))
                    }
                }
                .frame(height: 6)
            }
            if let reset {
                Text("сброс через \(Fmt.duration(reset.timeIntervalSinceNow))")
                    .font(.caption2).foregroundColor(.secondary)
            }
            // Прогноз — только если остатка не хватит до сброса.
            if Settings.shared.forecastEnabled, let m = forecast.minutesLeft[title],
               reset.map({ m * 60 < $0.timeIntervalSinceNow }) ?? true {
                Text("при нынешнем темпе хватит ≈ на \(Fmt.duration(m * 60))")
                    .font(.caption2).foregroundColor(m < 30 ? .red : .orange)
            }
        }
    }

    private var valueText: String {
        guard let remaining else { return fallbackValue }
        return "осталось \(Int((remaining * 100).rounded()))%"
    }

    private func color(_ left: Double) -> Color {
        left < 0.15 ? .red : (left < 0.4 ? .orange : .green)
    }
}

private struct NoDataRow: View {
    let title: String

    var body: some View {
        HStack {
            Text(title).font(.callout)
            Spacer()
            Text("нет данных").font(.callout).foregroundColor(.secondary)
        }
    }
}

// MARK: - Окно выбора приложения

struct ChooserView: View {
    let launcher: AppLauncher
    @ObservedObject var usage: UsageStore
    @ObservedObject private var settings = Settings.shared
    let onPick: (LaunchTarget) -> Void
    /// Быстрый промпт: текст и куда его отправить.
    let onPrompt: (LaunchTarget, String) -> Void
    /// Текст, с которым окно открывается (например, путь к брошенному с ⌥ файлу).
    var initialPrompt = ""
    @ViewState private var prompt = ""
    @FocusState private var promptFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(LaunchTarget.allCases) { target in
                    AppTile(target: target, installed: launcher.resolve(target) != nil,
                            icon: launcher.icon(for: target)) { onPick(target) }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                TextField("Спросить… (Enter — в Claude)", text: $prompt, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .focused($promptFocused)
                    .onSubmit { send(.claude) }
                HStack(spacing: 6) {
                    ForEach(LaunchTarget.allCases) { target in
                        Button("В \(target.title)") { send(target) }
                            .controlSize(.small)
                            .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            Divider()
            LimitBarsView(usage: usage)
        }
        .padding(12)
        .frame(width: 250)
        .background(VisualEffectBackground())
        .onAppear {
            if prompt.isEmpty && !initialPrompt.isEmpty { prompt = initialPrompt + " " }
            promptFocused = true
        }
    }

    private func send(_ target: LaunchTarget) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        prompt = ""
        onPrompt(target, text)
    }
}

private struct AppTile: View {
    let target: LaunchTarget
    let installed: Bool
    let icon: NSImage
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 36, height: 36)
                    .opacity(installed ? 1 : 0.5)
                Text(target.title).font(.subheadline.weight(.medium)).lineLimit(1)
                if !installed {
                    Text("не установлено").font(.caption2).foregroundColor(.orange)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(TileButtonStyle())
    }
}

private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.18 : 0.07))
            )
    }
}

struct TooltipView: View {
    @ObservedObject var usage: UsageStore
    @ObservedObject var activity: AgentActivity
    @ObservedObject var waiting: WaitingWatcher
    @ObservedObject private var pomodoro = Pomodoro.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p = Personality.current {
                Text("Характер дня: \(p.title)").font(.caption).foregroundColor(.secondary)
            }
            if pomodoro.isActive {
                HStack {
                    Text(pomodoro.phase == .work ? "⏳ Помодоро: работа" : "☕️ Помодоро: отдых").font(.callout)
                    Spacer()
                    Text(pomodoro.remainingText).font(.callout).monospacedDigit().bold()
                }
                Divider()
            }
            if !waiting.waits.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(waiting.waits.enumerated()), id: \.offset) { _, w in
                        Text("🔔 \(w.agent) ждёт \(w.kind == .permission ? "разрешения" : "ответа") · \(w.project)")
                            .font(.callout)
                    }
                }
                Divider()
            }
            if !activity.sessions.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Сессии: \(activity.sessions.count)\(activity.subagents > 0 ? ", субагентов: \(activity.subagents)" : "")")
                        .font(.callout)
                    ForEach(Array(activity.sessions.enumerated()), id: \.offset) { _, s in
                        Text("· \(s.project) — \(s.agent.rawValue)").font(.caption).foregroundColor(.secondary)
                    }
                }
                Divider()
            }
            LimitBarsView(usage: usage)
        }
            .padding(12)
            .frame(width: 250)
            .background(VisualEffectBackground())
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
