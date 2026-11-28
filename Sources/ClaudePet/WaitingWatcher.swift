import Foundation

/// «Claude ждёт тебя»: хуки Claude Code и Codex вызывают ~/.claude-pet/hook.sh,
/// который кладёт файл-отметку, пока сессия ждёт пользователя (разрешения или ответа),
/// и удаляет её, когда ожидание снято. Пет смотрит на отметки раз в 2 секунды.
final class WaitingWatcher: ObservableObject {
    struct Wait: Equatable {
        enum Kind: String { case permission, input }
        let agent: String      // Claude / Codex
        let project: String
        let kind: Kind
        let since: Date
    }

    @Published private(set) var waits: [Wait] = []
    var onChange: (([Wait]) -> Void)?
    /// Закрылась сессия Claude Code: номер сессии (из имени отметки).
    var onSessionEnded: ((String) -> Void)?
    static let endedFolder = (folder as NSString).appendingPathComponent("ended")

    static let folder = (NSHomeDirectory() as NSString).appendingPathComponent(".claude-pet")
    static let waitingFolder = (folder as NSString).appendingPathComponent("waiting")
    static let hookPath = (folder as NSString).appendingPathComponent("hook.sh")

    private var timer: Timer?
    /// Отметки старше 3 часов считаем забытыми (сессию закрыли без хука).
    private let staleAfter: TimeInterval = 3 * 3600

    /// Скрипт для хуков. Читает JSON события со stdin, ничего не выводит и всегда
    /// завершается успешно — чтобы никогда не мешать Claude Code или Codex.
    static let hookScript = """
    #!/bin/sh
    # Claude Pet: отмечает, что сессия Claude Code или Codex ждёт пользователя.
    # Вызов из хуков: hook.sh wait|clear claude|codex  (JSON события — на stdin).
    dir="$HOME/.claude-pet/waiting"
    mkdir -p "$dir" 2>/dev/null
    input=$(cat)
    sid=$(printf '%s' "$input" | tr -d '\\n' | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p' | tr -cd 'A-Za-z0-9_-')
    [ -n "$sid" ] || sid=default
    f="$dir/${2:-claude}-$sid.json"
    case "$1" in
      wait) printf '%s' "$input" > "$f" ;;
      clear) rm -f "$f" ;;
    esac
    # Сессия закрылась: пустая отметка с номером сессии (для «итога сессии»).
    ev=$(printf '%s' "$input" | tr -d '\\n' | sed -n 's/.*"hook_event_name"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p')
    if [ "$ev" = "SessionEnd" ]; then
      mkdir -p "$HOME/.claude-pet/ended" 2>/dev/null
      : > "$HOME/.claude-pet/ended/${2:-claude}-$sid"
    fi
    exit 0

    """

    /// Кладёт скрипт хука на место (если его нет или он устарел).
    static func installHookScript() {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: waitingFolder, withIntermediateDirectories: true)
        if (try? String(contentsOfFile: hookPath, encoding: .utf8)) != hookScript {
            do {
                try hookScript.write(toFile: hookPath, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hookPath)
                Diagnostics.shared.log("Хук: скрипт установлен в \(hookPath)")
            } catch {
                Diagnostics.shared.log("Хук: не удалось записать скрипт — \(error.localizedDescription)")
            }
        }
    }

    func start() {
        Self.installHookScript()
        poll()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: Self.endedFolder)) ?? [] where name.hasPrefix("claude-") {
            try? fm.removeItem(atPath: (Self.endedFolder as NSString).appendingPathComponent(name))
            onSessionEnded?(String(name.dropFirst("claude-".count)))
        }
        let names = (try? fm.contentsOfDirectory(atPath: Self.waitingFolder)) ?? []
        var next: [Wait] = []
        for name in names where name.hasSuffix(".json") {
            let path = (Self.waitingFolder as NSString).appendingPathComponent(name)
            let mtime = ((try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date) ?? Date()
            if Date().timeIntervalSince(mtime) > staleAfter {
                try? fm.removeItem(atPath: path)
                continue
            }
            let agent = name.hasPrefix("codex-") ? "Codex" : "Claude"
            let obj = (try? Data(contentsOf: URL(fileURLWithPath: path)))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            let cwd = obj["cwd"] as? String ?? ""
            // Claude: Notification с message «…needs your permission…» или «…waiting for your input».
            // Codex: событие PermissionRequest.
            let message = (obj["message"] as? String ?? "").lowercased()
            let event = obj["hook_event_name"] as? String ?? ""
            let kind: Wait.Kind = (message.contains("permission") || event == "PermissionRequest") ? .permission : .input
            next.append(Wait(agent: agent, project: cwd.isEmpty ? "—" : (cwd as NSString).lastPathComponent,
                             kind: kind, since: mtime))
        }
        next.sort { $0.since < $1.since }
        guard next != waits else { return }
        for w in next where !waits.contains(w) {
            Diagnostics.shared.log("\(w.agent) ждёт \(w.kind == .permission ? "разрешения" : "ответа") (\(w.project))")
            PetDiary.shared.add(.waits)
        }
        if next.isEmpty && !waits.isEmpty { Diagnostics.shared.log("Ожидание снято") }
        waits = next
        onChange?(next)
    }
}
