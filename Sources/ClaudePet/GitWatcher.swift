import Foundation

/// Проверяет git-статус папки, в которой сейчас работает Claude Code
/// (берётся из поля `cwd` в его логе). Раз в 2 минуты, локально, только чтение:
/// `git status --porcelain` и время последнего коммита.
final class GitWatcher {
    struct Status {
        let folder: String
        let changedFiles: Int
        let lastCommit: Date?
    }

    var onReminder: ((Status) -> Void)?
    /// Новый коммит в папке активной сессии (сменился HEAD). Текст коммита не читается.
    var onCommit: ((String) -> Void)?
    private var headTimer: Timer?
    private var lastHead: (folder: String, head: String)?
    /// Папка активной сессии (выставляет AgentActivity через AppDelegate).
    var folder: String?

    private let queue = DispatchQueue(label: "claudepet.git", qos: .utility)
    private var timer: Timer?
    private var lastReminder = Date.distantPast

    func start() {
        let t = Timer(timeInterval: 120, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let h = Timer(timeInterval: 15, repeats: true) { [weak self] _ in self?.checkHead() }
        h.tolerance = 3
        RunLoop.main.add(h, forMode: .common)
        headTimer = h
    }

    /// Смена HEAD в той же папке = новый коммит (или переключение ветки — тоже повод).
    private func checkHead() {
        guard let folder else { return }
        queue.async { [weak self] in
            guard let head = Self.run(["-C", folder, "rev-parse", "HEAD"])?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !head.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                if let last = self.lastHead, last.folder == folder, last.head != head {
                    Diagnostics.shared.log("Git: новый коммит в «\((folder as NSString).lastPathComponent)»")
                    self.onCommit?(folder)
                }
                self.lastHead = (folder, head)
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        headTimer?.invalidate()
        headTimer = nil
    }

    func check() {
        guard let folder, Date().timeIntervalSince(lastReminder) > 30 * 60 else { return }
        queue.async { [weak self] in
            guard let status = Self.status(of: folder) else { return }
            // Напоминаем, если есть изменения, а коммита не было больше часа.
            let stale = status.lastCommit.map { Date().timeIntervalSince($0) > 3600 } ?? true
            guard status.changedFiles > 0, stale else { return }
            DispatchQueue.main.async {
                self?.lastReminder = Date()
                self?.onReminder?(status)
            }
        }
    }

    static func status(of folder: String) -> Status? {
        guard FileManager.default.fileExists(atPath: folder),
              let porcelain = run(["-C", folder, "status", "--porcelain"]) else { return nil }
        let changed = porcelain.split(separator: "\n").count
        let last = run(["-C", folder, "log", "-1", "--format=%ct"])
            .flatMap { TimeInterval($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .map { Date(timeIntervalSince1970: $0) }
        return Status(folder: folder, changedFiles: changed, lastCommit: last)
    }

    /// Запускает git; nil — не репозиторий или ошибка. Вывод читается до конца,
    /// а потом ждём завершения — так процесс не застрянет на переполненном канале.
    private static func run(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
