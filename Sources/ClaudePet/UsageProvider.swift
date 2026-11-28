import Foundation

// MARK: - Модель

struct TokenCounts {
    var input = 0
    var output = 0
    var cacheCreation = 0
    var cacheRead = 0

    /// Ввод + вывод + запись в кэш. Чтение кэша дешёвое и раздувает цифры в разы,
    /// поэтому показывается отдельно.
    var main: Int { input + output + cacheCreation }
    var total: Int { main + cacheRead }

    static func += (lhs: inout TokenCounts, rhs: TokenCounts) {
        lhs.input += rhs.input
        lhs.output += rhs.output
        lhs.cacheCreation += rhs.cacheCreation
        lhs.cacheRead += rhs.cacheRead
    }
}

struct ClaudeUsage {
    var blockActive = false
    var blockStart: Date?
    var blockEnd: Date?
    var block = TokenCounts()
    var week = TokenCounts()
    var lastActivity: Date?
    var projectedBlockTokens: Int?
    var filesScanned = 0
    /// Все запросы за неделю: время и токены (для опыта пета).
    var timeline: [(date: Date, tokens: Int)] = []
    /// Оценка стоимости по ценам API, долларов.
    var costBlock = 0.0
    var costWeek = 0.0
    var costToday = 0.0
    var today = TokenCounts()
    /// Токены (ввод + вывод + запись в кэш) за неделю по проектам — по имени рабочей папки.
    var projectsWeek: [String: Int] = [:]
}

struct RateWindow {
    var usedPercent: Double
    var windowMinutes: Int
    var resetsAt: Date?

    var isExpired: Bool { (resetsAt ?? .distantFuture) < Date() }
}

struct CodexUsage {
    var primary: RateWindow?
    var secondary: RateWindow?
    var observedAt: Date?
    var plan: String?
    var tokens5h = 0
    var tokens7d = 0
    var filesScanned = 0
    var timeline: [(date: Date, tokens: Int)] = []
    var tokensToday = 0
}

enum ProviderResult<T> {
    case ok(T)
    case unavailable(String)
}

struct UsageSnapshot {
    var claude: ProviderResult<ClaudeUsage>
    var codex: ProviderResult<CodexUsage>
    var updated: Date
}

// MARK: - Хранилище с кэшем и периодическим обновлением

final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot?
    private(set) var isRefreshing = false

    private let queue = DispatchQueue(label: "claudepet.usage", qos: .utility)
    private let claude = ClaudeUsageProvider()
    private let codex = CodexUsageProvider()
    private var timer: Timer?

    func start() {
        refresh()
        let t = Timer(timeInterval: 45, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Обновляет данные в фоне. Повторный вызов во время обновления игнорируется.
    func refresh(ifOlderThan age: TimeInterval = 0) {
        if isRefreshing { return }
        if let s = snapshot, Date().timeIntervalSince(s.updated) < age { return }
        isRefreshing = true
        queue.async { [claude, codex] in
            let snap = UsageSnapshot(claude: claude.load(), codex: codex.load(), updated: Date())
            DispatchQueue.main.async {
                self.snapshot = snap
                self.isRefreshing = false
            }
        }
    }

    /// Синхронная загрузка для `--print-usage`.
    static func loadOnce() -> UsageSnapshot {
        UsageSnapshot(claude: ClaudeUsageProvider().load(), codex: CodexUsageProvider().load(), updated: Date())
    }
}

// MARK: - Инкрементальное чтение JSONL

/// Читает JSONL-файлы и при следующем вызове дочитывает только новые строки.
/// Логи только дописываются, поэтому достаточно помнить смещение.
final class IncrementalJSONL<Entry> {
    private struct FileState {
        var offset: UInt64 = 0
        var entries: [Entry] = []
    }

    private var files: [String: FileState] = [:]
    private let needle: Data
    private let parse: ([String: Any], String) -> Entry?

    init(needle: String, parse: @escaping ([String: Any], String) -> Entry?) {
        self.needle = Data(needle.utf8)
        self.parse = parse
    }

    func update(paths: [String]) -> [Entry] {
        var result: [Entry] = []
        var next: [String: FileState] = [:]
        for path in paths {
            var state = files[path] ?? FileState()
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
            if size < state.offset { state = FileState() } // файл перезаписан
            if size > state.offset {
                read(path: path, into: &state)
            }
            next[path] = state
            result.append(contentsOf: state.entries)
        }
        files = next
        return result
    }

    private func read(path: String, into state: inout FileState) {
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: state.offset)
            guard let data = try handle.readToEnd(), let lastNewline = data.lastIndex(of: 0x0A) else { return }
            // Незаконченную последнюю строку оставляем на следующий раз.
            let complete = data[data.startIndex...lastNewline]
            for line in complete.split(separator: 0x0A) where line.range(of: needle) != nil {
                guard let any = try? JSONSerialization.jsonObject(with: line),
                      let obj = any as? [String: Any],
                      let entry = parse(obj, path) else { continue }
                state.entries.append(entry)
            }
            state.offset += UInt64(complete.count)
        } catch {
            // Файл мог исчезнуть между листингом и чтением: просто пропускаем.
        }
    }
}

final class ISODateParser {
    private let withFraction = ISO8601DateFormatter()
    private let plain = ISO8601DateFormatter()

    init() {
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        plain.formatOptions = [.withInternetDateTime]
    }

    func parse(_ s: String) -> Date? { withFraction.date(from: s) ?? plain.date(from: s) }
}

func recentJSONLFiles(in root: URL, modifiedSince since: Date) -> [String] {
    let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
    guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                  options: [.skipsHiddenFiles]) else { return [] }
    var out: [String] = []
    for case let url as URL in en where url.pathExtension == "jsonl" {
        guard let v = try? url.resourceValues(forKeys: Set(keys)),
              v.isRegularFile == true,
              let mtime = v.contentModificationDate, mtime >= since else { continue }
        out.append(url.path)
    }
    return out
}

private func int(_ any: Any?) -> Int { (any as? NSNumber)?.intValue ?? 0 }

// MARK: - Claude Code (~/.claude/projects/**/*.jsonl)

private struct ClaudeEntry {
    let date: Date
    let key: String?
    let tokens: TokenCounts
    let model: String
    let project: String
}

/// Цены API Claude за миллион токенов (справочник Anthropic, ноябрь 2026).
/// Запись в кэш — 1,25 цены ввода; чтение кэша — по справочнику или 0,1 цены ввода.
/// Это оценка «сколько стоило бы по API»: подписка тарифицируется иначе.
enum ClaudePricing {
    struct Rate { let input: Double, output: Double, cacheRead: Double }

    static func rate(for model: String) -> Rate {
        let m = model.lowercased()
        func r(_ i: Double, _ o: Double, _ cr: Double? = nil) -> Rate { Rate(input: i, output: o, cacheRead: cr ?? i * 0.1) }
        if m.contains("fable-5-2") || m.contains("mythos-5-2") { return r(8, 40, 0.20) }
        if m.contains("fable") || m.contains("mythos") { return r(10, 50) }
        if m.contains("opus-5-5") { return r(4, 20, 0.20) }
        if m.contains("opus") { return r(5, 25) }
        if m.contains("sonnet-5") { return r(2, 10, m.contains("5-5") ? 0.10 : nil) }
        if m.contains("sonnet") { return r(3, 15) }
        if m.contains("haiku-5") { return r(0.10, 0.50) }
        if m.contains("haiku") { return r(1, 5) }
        return r(4, 20, 0.20) // неизвестная модель — как Opus 5.5
    }

    static func cost(_ t: TokenCounts, model: String) -> Double {
        let p = rate(for: model)
        let input = Double(t.input) * p.input + Double(t.cacheCreation) * p.input * 1.25
        return (input + Double(t.output) * p.output + Double(t.cacheRead) * p.cacheRead) / 1_000_000
    }
}

/// Итог одной сессии Claude Code по её логу: длительность и токены (без текста сообщений).
enum SessionSummary {
    static func compute(sessionID: String) -> (minutes: Int, tokens: Int, start: Date, end: Date)? {
        let safe = sessionID.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        guard !safe.isEmpty else { return nil }
        var path: String?
        for root in ClaudeUsageProvider.roots {
            let dirs = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            if let d = dirs.first(where: { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).appendingPathComponent(safe + ".jsonl").path) }) {
                path = root.appendingPathComponent(d).appendingPathComponent(safe + ".jsonl").path
                break
            }
        }
        guard let path, let data = FileManager.default.contents(atPath: path) else { return nil }
        let dates = ISODateParser()
        var first: Date?, last: Date?
        // Активное время: паузы дольше 15 минут (сессию возобновили позже) не считаются.
        var active: TimeInterval = 0
        var seen = Set<String>()
        var tokens = 0
        for line in data.split(separator: 0x0A) {
            guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            if let ts = obj["timestamp"] as? String, let d = dates.parse(ts) {
                if first == nil { first = d }
                if let l = last, d > l { active += min(d.timeIntervalSince(l), 15 * 60) }
                last = d
            }
            guard let msg = obj["message"] as? [String: Any], let u = msg["usage"] as? [String: Any] else { continue }
            let key = ((msg["id"] as? String) ?? UUID().uuidString) + ":" + ((obj["requestId"] as? String) ?? "")
            guard seen.insert(key).inserted else { continue }
            tokens += int(u["input_tokens"]) + int(u["output_tokens"]) + int(u["cache_creation_input_tokens"])
        }
        guard let start = first, let end = last else { return nil }
        return (Int(active / 60), tokens, start, end)
    }
}

final class ClaudeUsageProvider {
    static let blockLength: TimeInterval = 5 * 3600
    private let dates = ISODateParser()
    private lazy var scanner = IncrementalJSONL<ClaudeEntry>(needle: "\"usage\"") { [dates] obj, path in
        guard let message = obj["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let ts = obj["timestamp"] as? String,
              let date = dates.parse(ts) else { return nil }
        let tokens = TokenCounts(input: int(usage["input_tokens"]),
                                 output: int(usage["output_tokens"]),
                                 cacheCreation: int(usage["cache_creation_input_tokens"]),
                                 cacheRead: int(usage["cache_read_input_tokens"]))
        guard tokens.total > 0 else { return nil }
        // Один ответ модели пишется несколькими строками с одинаковым usage:
        // как ccusage, убираем дубли по id сообщения и id запроса.
        var key: String?
        if let id = message["id"] as? String {
            key = id + ":" + ((obj["requestId"] as? String) ?? "")
        }
        let model = (message["model"] as? String) ?? ""
        guard model != "<synthetic>" else { return nil }
        // Проект — последняя часть рабочей папки (поле cwd), иначе имя папки лога.
        let project = (obj["cwd"] as? String).map { ($0 as NSString).lastPathComponent }
            ?? ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return ClaudeEntry(date: date, key: key, tokens: tokens, model: model, project: project)
    }

    static var roots: [URL] {
        var dirs: [String] = []
        if let env = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            dirs += env.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
        }
        dirs += ["~/.claude", "~/.config/claude"]
        return dirs.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).appendingPathComponent("projects") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func load(now: Date = Date()) -> ProviderResult<ClaudeUsage> {
        let roots = Self.roots
        guard !roots.isEmpty else {
            return .unavailable("Логи Claude Code не найдены (~/.claude/projects). Они появятся после первой сессии в Claude Code.")
        }
        let weekAgo = now.addingTimeInterval(-7 * 86400)
        let files = roots.flatMap { recentJSONLFiles(in: $0, modifiedSince: weekAgo.addingTimeInterval(-86400)) }

        var seen = Set<String>()
        var entries: [ClaudeEntry] = []
        for e in scanner.update(paths: files) where e.date >= weekAgo && e.date <= now.addingTimeInterval(300) {
            if let k = e.key {
                if seen.contains(k) { continue }
                seen.insert(k)
            }
            entries.append(e)
        }
        entries.sort { $0.date < $1.date }

        var usage = ClaudeUsage()
        usage.filesScanned = files.count
        for e in entries {
            usage.week += e.tokens
            usage.projectsWeek[e.project, default: 0] += e.tokens.main
        }
        usage.timeline = entries.map { ($0.date, $0.tokens.main) }
        let startOfDay = Calendar.current.startOfDay(for: now)
        for e in entries {
            let c = ClaudePricing.cost(e.tokens, model: e.model)
            usage.costWeek += c
            if e.date >= startOfDay {
                usage.costToday += c
                usage.today += e.tokens
            }
        }
        usage.lastActivity = entries.last?.date

        // Блоки по 5 часов, как в ccusage: начало блока — первый запрос,
        // округлённый вниз до часа; новый блок — когда старый истёк или был перерыв ≥ 5 ч.
        var blockStart: Date?
        var firstInBlock: Date?
        var last: Date?
        var block = TokenCounts()
        var blockCost = 0.0
        for e in entries {
            if let start = blockStart, let l = last,
               e.date < start.addingTimeInterval(Self.blockLength),
               e.date.timeIntervalSince(l) < Self.blockLength {
                block += e.tokens
                blockCost += ClaudePricing.cost(e.tokens, model: e.model)
            } else {
                blockStart = Date(timeIntervalSince1970: floor(e.date.timeIntervalSince1970 / 3600) * 3600)
                firstInBlock = e.date
                block = e.tokens
                blockCost = ClaudePricing.cost(e.tokens, model: e.model)
            }
            last = e.date
        }

        if let start = blockStart, let l = last {
            let end = start.addingTimeInterval(Self.blockLength)
            if end > now && now.timeIntervalSince(l) < Self.blockLength {
                usage.blockActive = true
                usage.blockStart = start
                usage.blockEnd = end
                usage.block = block
                usage.costBlock = blockCost
                // Прогноз по текущему темпу, только если работа идёт прямо сейчас.
                if let first = firstInBlock, now.timeIntervalSince(l) < 30 * 60 {
                    let minutes = max(l.timeIntervalSince(first) / 60, 1)
                    let perMinute = Double(block.main) / minutes
                    usage.projectedBlockTokens = block.main + Int(perMinute * end.timeIntervalSince(now) / 60)
                }
            }
        }
        return .ok(usage)
    }
}

// MARK: - Codex (~/.codex/sessions/**/*.jsonl)

private struct CodexEntry {
    let date: Date
    let key: String
    let tokens: Int
    let hasRates: Bool
    let primary: RateWindow?
    let secondary: RateWindow?
    let plan: String?
}

final class CodexUsageProvider {
    private let dates = ISODateParser()
    private lazy var scanner = IncrementalJSONL<CodexEntry>(needle: "\"token_count\"") { [dates] obj, path in
        guard (obj["type"] as? String) == "event_msg",
              let payload = obj["payload"] as? [String: Any],
              (payload["type"] as? String) == "token_count",
              let ts = obj["timestamp"] as? String,
              let date = dates.parse(ts) else { return nil }

        var tokens = 0
        var cumulative = 0
        if let info = payload["info"] as? [String: Any] {
            tokens = int((info["last_token_usage"] as? [String: Any])?["total_tokens"])
            cumulative = int((info["total_token_usage"] as? [String: Any])?["total_tokens"])
        }
        let rates = payload["rate_limits"] as? [String: Any]
        return CodexEntry(
            date: date,
            // Codex иногда повторяет событие без новых токенов: накопленный итог тот же.
            key: "\(path)#\(cumulative)",
            tokens: tokens,
            hasRates: rates != nil,
            primary: Self.window(rates?["primary"], observed: date),
            secondary: Self.window(rates?["secondary"], observed: date),
            plan: rates?["plan_type"] as? String
        )
    }

    private static func window(_ any: Any?, observed: Date) -> RateWindow? {
        guard let d = any as? [String: Any], let used = (d["used_percent"] as? NSNumber)?.doubleValue else { return nil }
        var reset: Date?
        if let at = (d["resets_at"] as? NSNumber)?.doubleValue {
            reset = Date(timeIntervalSince1970: at)
        } else if let inSeconds = (d["resets_in_seconds"] as? NSNumber)?.doubleValue {
            reset = observed.addingTimeInterval(inSeconds)
        }
        return RateWindow(usedPercent: used, windowMinutes: int(d["window_minutes"]), resetsAt: reset)
    }

    static var root: URL {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? "~/.codex"
        return URL(fileURLWithPath: (home as NSString).expandingTildeInPath).appendingPathComponent("sessions")
    }

    func load(now: Date = Date()) -> ProviderResult<CodexUsage> {
        let root = Self.root
        guard FileManager.default.fileExists(atPath: root.path) else {
            return .unavailable("Логи Codex не найдены (~/.codex/sessions). Они появятся после первой сессии Codex.")
        }
        let weekAgo = now.addingTimeInterval(-7 * 86400)
        let files = recentJSONLFiles(in: root, modifiedSince: weekAgo.addingTimeInterval(-86400))

        var usage = CodexUsage()
        usage.filesScanned = files.count
        var seen = Set<String>()
        var latest: CodexEntry?
        for e in scanner.update(paths: files) {
            if e.hasRates, e.date > (latest?.date ?? .distantPast) { latest = e }
            guard e.date >= weekAgo, !seen.contains(e.key) else { continue }
            seen.insert(e.key)
            usage.tokens7d += e.tokens
            usage.timeline.append((e.date, e.tokens))
            if e.date >= Calendar.current.startOfDay(for: now) { usage.tokensToday += e.tokens }
            if e.date >= now.addingTimeInterval(-5 * 3600) { usage.tokens5h += e.tokens }
        }
        if let l = latest {
            usage.primary = l.primary
            usage.secondary = l.secondary
            usage.plan = l.plan
            usage.observedAt = l.date
        }
        return .ok(usage)
    }
}

// MARK: - Форматирование

enum Fmt {
    /// Цена одного капучино для пересчёта расхода (оценка, долларов).
    static let cappuccinoPrice = 4.5

    /// «4 капучино ☕» по оценочной стоимости; nil — меньше половины чашки.
    static func cappuccinos(_ dollars: Double) -> String? {
        let cups = dollars / cappuccinoPrice
        guard cups >= 0.5 else { return nil }
        let n = cups < 10 ? (cups * 2).rounded() / 2 : cups.rounded()
        let text = n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n).replacingOccurrences(of: ".", with: ",")
        return "\(text) капучино ☕"
    }

    static func tokens(_ n: Int) -> String {
        switch n {
        case 1_000_000...: return String(format: "%.1f млн", Double(n) / 1_000_000)
        case 10_000...: return String(format: "%.0f тыс.", Double(n) / 1_000)
        case 1_000...: return String(format: "%.1f тыс.", Double(n) / 1_000)
        default: return "\(n)"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let m = max(0, Int(seconds / 60))
        let d = m / 1440, h = (m % 1440) / 60, mm = m % 60
        if d > 0 { return "\(d) д \(h) ч" }
        if h > 0 { return "\(h) ч \(mm) мин" }
        return "\(mm) мин"
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EE, d MMM HH:mm"
        return f
    }()

    static func clock(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? timeFormatter.string(from: date) : dayTimeFormatter.string(from: date)
    }

    static func windowName(_ minutes: Int) -> String {
        switch minutes {
        case 300: return "5-часовое окно"
        case 10080: return "Неделя"
        case 0: return "Окно"
        default: return minutes % 1440 == 0 ? "\(minutes / 1440) д" : "\(minutes / 60) ч"
        }
    }
}

// MARK: - Текстовая сводка (для --print-usage)

extension UsageSnapshot {
    var textSummary: String {
        var lines: [String] = []
        let now = Date()
        lines.append("== Claude Code (оценка по локальным логам) ==")
        switch claude {
        case .unavailable(let msg): lines.append(msg)
        case .ok(let u):
            lines.append("Файлов просмотрено: \(u.filesScanned)")
            if u.blockActive, let end = u.blockEnd {
                lines.append("5 ч окно: \(Fmt.tokens(u.block.main)) токенов (+ \(Fmt.tokens(u.block.cacheRead)) чтение кэша), сброс через \(Fmt.duration(end.timeIntervalSince(now))) в \(Fmt.clock(end))")
                if let p = u.projectedBlockTokens { lines.append("Прогноз к концу окна: \(Fmt.tokens(p))") }
            } else {
                lines.append("5 ч окно: нет активного окна")
            }
            lines.append("7 дней: \(Fmt.tokens(u.week.main)) токенов (+ \(Fmt.tokens(u.week.cacheRead)) чтение кэша)")
            lines.append(String(format: "Стоимость по ценам API: $%.2f за 5 ч, $%.2f сегодня, $%.2f за 7 дней", u.costBlock, u.costToday, u.costWeek))
        }
        lines.append("== Codex ==")
        switch codex {
        case .unavailable(let msg): lines.append(msg)
        case .ok(let u):
            lines.append("Файлов просмотрено: \(u.filesScanned), тариф: \(u.plan ?? "—")")
            for w in [u.primary, u.secondary].compactMap({ $0 }) {
                let reset = w.resetsAt.map { "сброс \(Fmt.clock($0))" } ?? ""
                // Окно сбросилось после последней записи Codex — лимит снова полный.
                lines.append(w.isExpired ? "\(Fmt.windowName(w.windowMinutes)): 0% — окно сброшено, лимит снова полный"
                                         : "\(Fmt.windowName(w.windowMinutes)): \(Int(w.usedPercent.rounded()))% \(reset)")
            }
            if let at = u.observedAt {
                lines.append("Данные лимитов от: \(Fmt.clock(at))" + (Date().timeIntervalSince(at) > 3600
                    ? " (Codex пишет лимиты только вместе с ответом; с тех пор он здесь не работал)" : ""))
            }
            lines.append("Токены: \(Fmt.tokens(u.tokens5h)) за 5 ч, \(Fmt.tokens(u.tokens7d)) за 7 дней")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Прогноз лимита

/// На сколько минут хватит остатка при расходе за последние 30 минут.
/// Ключ — название окна, как в шкалах («Codex · 5 ч», «Claude · неделя»…).
final class LimitForecast: ObservableObject {
    static let shared = LimitForecast()
    @Published private(set) var minutesLeft: [String: Double] = [:]
    /// Замеры процентов Codex: окно → (время, % использовано).
    private var samples: [String: [(Date, Double)]] = [:]

    func update(_ values: [String: Double]) {
        minutesLeft = values
    }

    /// Codex: скорость роста процентов по замерам (нужно хотя бы 10 минут данных).
    func codexMinutesLeft(key: String, used: Double, now: Date = Date()) -> Double? {
        var list = samples[key] ?? []
        list.append((now, used))
        list.removeAll { now.timeIntervalSince($0.0) > 40 * 60 }
        samples[key] = list
        guard let first = list.first(where: { now.timeIntervalSince($0.0) <= 30 * 60 }),
              now.timeIntervalSince(first.0) >= 10 * 60 else { return nil }
        let rate = (used - first.1) / (now.timeIntervalSince(first.0) / 60) // % в минуту
        guard rate > 0.001 else { return nil }
        return (100 - used) / rate
    }

    /// Claude: токены за последние 30 минут → минуты до исчерпания остатка.
    static func claudeMinutesLeft(timeline: [(date: Date, tokens: Int)], used: Int, limit: Int, now: Date = Date()) -> Double? {
        guard limit > used else { return limit > 0 ? 0 : nil }
        let recent = timeline.filter { now.timeIntervalSince($0.date) <= 30 * 60 }.reduce(0) { $0 + $1.tokens }
        guard recent > 0 else { return nil }
        return Double(limit - used) / (Double(recent) / 30)
    }
}
