import Combine
import Foundation

/// Следит, работает ли сейчас Claude Code или Codex, по их локальным логам:
/// - Claude: последняя запись — ответ модели с `stop_reason: end_turn` значит «закончил»,
///   ответ с вызовом инструмента или запрос пользователя — «работает»;
///   `"is_error":true` в результате инструмента — ошибка.
/// - Codex: события `task_started` и `task_complete`.
/// Читаются только новые строки свежих файлов, в фоне раз в 2 секунды.
final class AgentActivity: ObservableObject {
    enum Agent: String { case claude = "Claude", codex = "Codex" }
    enum Event {
        case started(Agent)
        case finished(Agent)
        case error(Agent)
        /// Claude Code сжал контекст разговора (compact).
        case compacted(Agent)
        /// Команда с test/build завершилась: успешно или с ошибкой.
        case testResult(passed: Bool)
        /// Claude собирается выполнить опасную команду (rm -rf, push --force, reset --hard).
        case danger
    }

    /// Заполнение контекста самой свежей сессии Claude Code (0…1), nil — нет активной.
    @Published private(set) var contextFill: Double?
    /// Сколько правок файлов (Edit/Write) Claude сделал в текущем ответе.
    @Published private(set) var editsThisTurn = 0

    var onEvent: ((Event) -> Void)?
    private(set) var working: Set<Agent> = []
    /// Активные сессии (работают или менялись за 5 минут): агент и имя проекта.
    @Published private(set) var sessions: [(agent: Agent, project: String)] = []
    /// Сколько субагентов Claude Code работает прямо сейчас.
    @Published private(set) var subagents = 0
    /// Модель самой свежей активной сессии Claude Code (например, claude-opus-5-5).
    @Published private(set) var claudeModel: String?
    /// Папка, в которой последний раз работал Claude Code (поле `cwd` в логе).
    private(set) var claudeFolder: String?
    private var latestCwd: String?

    private struct FileState {
        var offset: UInt64
        var working: Bool
        var mtime: Date
        var cwd: String?
        var model: String?
        /// Вызовы Bash с test/build, ждущие результата (только id вызова, без текста команды).
        var pendingChecks = Set<String>()
        var edits = 0
        var context = 0
    }

    /// Окно контекста: 200 тыс., а если контекст уже больше — значит, модель с окном 1 млн.
    static func contextWindow(for tokens: Int) -> Int { tokens > 200_000 ? 1_000_000 : 200_000 }

    /// Классифицирует команду по ключевым словам; сама команда нигде не сохраняется.
    static func isCheck(_ cmd: String) -> Bool {
        cmd.range(of: #"(^|[\s/;&|])(test|tests|build|pytest|xcodebuild|gradlew|mvn|cargo|ctest|jest|vitest)([\s;&|]|$)"#,
                  options: .regularExpression) != nil || cmd.contains("run.sh")
    }

    static func isDangerous(_ cmd: String) -> Bool {
        // rm с флагами r и f в любом виде: -rf, -Rf, -fr, -r -f.
        if let m = cmd.range(of: #"\brm((\s+-[a-zA-Z]+)+)"#, options: .regularExpression) {
            let flags = cmd[m].dropFirst(2).lowercased()
            if flags.contains("r") && flags.contains("f") { return true }
        }
        return cmd.range(of: #"git\s+push\b.*(--force|\s-f\b)"#, options: .regularExpression) != nil
            || cmd.range(of: #"git\s+reset\s+--hard"#, options: .regularExpression) != nil
    }

    /// Логи субагентов лежат в <сессия>/subagents/agent-*.jsonl.
    private static func isSubagent(_ path: String) -> Bool { path.contains("/subagents/") }

    private let queue = DispatchQueue(label: "claudepet.activity", qos: .utility)
    private var timer: Timer?
    private var files: [String: (agent: Agent, state: FileState)] = [:]
    private var lastListing = Date.distantPast
    /// Если инструмент работает дольше, а в лог ничего не пишется, считаем, что сессия брошена.
    private let staleAfter: TimeInterval = 10 * 60

    func start() {
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        queue.async { [weak self] in
            guard let self else { return }
            let events = self.scan()
            let main = self.files.filter { !Self.isSubagent($0.key) }
            let working = Set(main.values.filter { $0.state.working }.map(\.agent))
            let cwd = self.latestCwd
            let now = Date()
            let sessions = main.filter { $0.value.state.working || now.timeIntervalSince($0.value.state.mtime) < 300 }
                .map { (path, entry) -> (agent: Agent, project: String) in
                    let folder = entry.state.cwd ?? (path as NSString).deletingLastPathComponent
                    return (entry.agent, (folder as NSString).lastPathComponent)
                }
                .sorted { $0.project < $1.project }
            let model = main.filter { $0.value.agent == .claude && $0.value.state.model != nil
                                      && now.timeIntervalSince($0.value.state.mtime) < 300 }
                .max { $0.value.state.mtime < $1.value.state.mtime }?.value.state.model
            let recent = main.filter { $0.value.agent == .claude && now.timeIntervalSince($0.value.state.mtime) < 300 }
                .max { $0.value.state.mtime < $1.value.state.mtime }?.value.state
            let fill = recent.flatMap { $0.context > 0 ? Double($0.context) / Double(Self.contextWindow(for: $0.context)) : nil }
            let edits = recent.map { $0.working ? $0.edits : 0 } ?? 0
            let subagents = self.files.filter {
                Self.isSubagent($0.key) && $0.value.state.working && now.timeIntervalSince($0.value.state.mtime) < 120
            }.count
            DispatchQueue.main.async {
                self.working = working
                if let cwd { self.claudeFolder = cwd }
                if self.sessions.count != sessions.count || self.subagents != subagents {
                    Diagnostics.shared.log("Сессий активно: \(sessions.count), субагентов работает: \(subagents)")
                }
                self.sessions = sessions
                self.subagents = subagents
                if self.contextFill != fill { self.contextFill = fill }
                if self.editsThisTurn != edits { self.editsThisTurn = edits }
                if self.claudeModel != model {
                    if let model { Diagnostics.shared.log("Модель сессии: \(model)") }
                    self.claudeModel = model
                }
                events.forEach { self.onEvent?($0) }
            }
        }
    }

    // MARK: Фоновая часть

    private func scan() -> [Event] {
        let now = Date()
        if now.timeIntervalSince(lastListing) > 20 { relist(now: now) }

        let before = Set(files.filter { !Self.isSubagent($0.key) }.values.filter { $0.state.working }.map(\.agent))
        var events: [Event] = []
        for (path, entry) in files {
            var state = entry.state
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
            let mtime = (attrs?[.modificationDate] as? Date) ?? .distantPast
            if size < state.offset { state.offset = 0 }
            if size > state.offset {
                let initial = state.offset == 0 && entry.state.mtime == .distantPast
                // Первый раз читаем только хвост: нужна последняя запись, а не вся история.
                if initial { state.offset = size > 65_536 ? size - 65_536 : 0 }
                let finishedNow = read(path: path, agent: entry.agent, state: &state,
                                       reportErrors: !initial, events: &events)
                if finishedNow && !initial && !Self.isSubagent(path) { events.append(.finished(entry.agent)) }
            }
            state.mtime = mtime
            if state.working && now.timeIntervalSince(mtime) > staleAfter { state.working = false }
            files[path] = (entry.agent, state)
        }
        let after = Set(files.filter { !Self.isSubagent($0.key) }.values.filter { $0.state.working }.map(\.agent))
        for agent in after.subtracting(before) { events.insert(.started(agent), at: 0) }
        return events
    }

    private func relist(now: Date) {
        lastListing = now
        let since = now.addingTimeInterval(-staleAfter)
        var fresh: [String: Agent] = [:]
        for root in ClaudeUsageProvider.roots {
            for p in recentJSONLFiles(in: root, modifiedSince: since) { fresh[p] = .claude }
        }
        for p in recentJSONLFiles(in: CodexUsageProvider.root, modifiedSince: since) { fresh[p] = .codex }
        var next: [String: (agent: Agent, state: FileState)] = [:]
        for (path, agent) in fresh {
            next[path] = files[path] ?? (agent, FileState(offset: 0, working: false, mtime: .distantPast))
        }
        files = next
    }

    /// Дочитывает новые строки. Возвращает true, если в них агент закончил работу.
    private func read(path: String, agent: Agent, state: inout FileState,
                      reportErrors: Bool, events: inout [Event]) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: state.offset)) != nil,
              let data = try? handle.readToEnd(),
              let lastNewline = data.lastIndex(of: 0x0A) else { return false }
        let complete = data[data.startIndex...lastNewline]
        state.offset += UInt64(complete.count)

        var finished = false
        for line in complete.split(separator: 0x0A) {
            switch agent {
            case .claude:
                // Сжатие контекста: граница compact или итоговое сообщение после него.
                if reportErrors, !Self.isSubagent(path),
                   line.range(of: Data("compact_boundary".utf8)) != nil
                    || line.range(of: Data("\"isCompactSummary\":true".utf8)) != nil {
                    events.append(.compacted(.claude))
                    continue
                }
                guard line.range(of: Data("\"message\"".utf8)) != nil,
                      let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
                if let cwd = obj["cwd"] as? String {
                    state.cwd = cwd
                    if !Self.isSubagent(path) { latestCwd = cwd }
                }
                switch obj["type"] as? String {
                case "assistant":
                    let msg = obj["message"] as? [String: Any]
                    if let m = msg?["model"] as? String, m != "<synthetic>" { state.model = m }
                    // Размер контекста — ввод вместе с кэшем у последнего ответа.
                    if let u = msg?["usage"] as? [String: Any] {
                        let ctx = ((u["input_tokens"] as? Int) ?? 0) + ((u["cache_creation_input_tokens"] as? Int) ?? 0)
                            + ((u["cache_read_input_tokens"] as? Int) ?? 0)
                        if ctx > 0 && !Self.isSubagent(path) { state.context = ctx }
                    }
                    // Вызовы инструментов: правки файлов считаем, команды Bash только классифицируем.
                    for item in (msg?["content"] as? [[String: Any]]) ?? [] where item["type"] as? String == "tool_use" {
                        let name = item["name"] as? String ?? ""
                        if ["Edit", "Write", "MultiEdit", "NotebookEdit"].contains(name) { state.edits += 1 }
                        guard name == "Bash", let cmd = (item["input"] as? [String: Any])?["command"] as? String else { continue }
                        if Self.isCheck(cmd), let id = item["id"] as? String { state.pendingChecks.insert(id) }
                        if reportErrors, !Self.isSubagent(path), Self.isDangerous(cmd) { events.append(.danger) }
                    }
                    let stop = msg?["stop_reason"] as? String
                    if stop == "end_turn" {
                        if state.working { finished = true }
                        state.working = false
                        state.edits = 0
                    } else {
                        state.working = true
                    }
                case "user":
                    state.working = true
                    let content = (obj["message"] as? [String: Any])?["content"]
                    // Новый запрос пользователя (текст, а не результат инструмента) — новый ответ.
                    if content is String { state.edits = 0 }
                    var checked = false
                    for item in (content as? [[String: Any]]) ?? [] where item["type"] as? String == "tool_result" {
                        guard let id = item["tool_use_id"] as? String, state.pendingChecks.remove(id) != nil else { continue }
                        checked = true
                        if reportErrors, !Self.isSubagent(path) {
                            events.append(.testResult(passed: (item["is_error"] as? Bool) != true))
                        }
                    }
                    if !checked, reportErrors, !Self.isSubagent(path), line.range(of: Data("\"is_error\":true".utf8)) != nil {
                        events.append(.error(.claude))
                    }
                default:
                    break
                }
            case .codex:
                // Папка сессии Codex — поле cwd в session_meta / turn_context.
                if line.range(of: Data("\"cwd\"".utf8)) != nil,
                   let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                   let cwd = ((obj["payload"] as? [String: Any])?["cwd"] as? String) ?? (obj["cwd"] as? String) {
                    state.cwd = cwd
                }
                if line.range(of: Data("\"task_started\"".utf8)) != nil {
                    state.working = true
                } else if line.range(of: Data("\"task_complete\"".utf8)) != nil {
                    if state.working { finished = true }
                    state.working = false
                }
            }
        }
        return finished
    }
}
