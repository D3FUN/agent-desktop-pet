import AppKit

enum LaunchTarget: String, CaseIterable, Identifiable {
    case claude, codex

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }

    /// Порядок важен: сначала отдельное приложение Codex, потом ChatGPT.
    /// На момент написания ChatGPT.app для macOS уже распространяется с id
    /// com.openai.codex, а старые сборки используют com.openai.chat.
    var bundleIDs: [String] {
        switch self {
        case .claude: return ["com.anthropic.claudefordesktop"]
        case .codex: return ["com.openai.codex", "com.openai.chat"]
        }
    }

    var appNames: [String] {
        switch self {
        case .claude: return ["Claude.app"]
        case .codex: return ["Codex.app", "ChatGPT.app"]
        }
    }

    var downloadURL: URL {
        switch self {
        case .claude: return URL(string: "https://claude.ai/download")!
        case .codex: return URL(string: "https://chatgpt.com/download")!
        }
    }
}

struct ResolvedApp {
    enum Source: String {
        case override = "путь из настроек"
        case bundleID = "найдено по bundle id"
        case name = "найдено по имени"
    }

    let url: URL
    let source: Source

    var displayName: String { url.deletingPathExtension().lastPathComponent }
}

final class AppLauncher {
    private let settings: Settings

    init(settings: Settings) {
        self.settings = settings
    }

    func resolve(_ target: LaunchTarget) -> ResolvedApp? {
        let fm = FileManager.default

        let override = expandedOverride(target)
        if let override, fm.fileExists(atPath: override) {
            return ResolvedApp(url: URL(fileURLWithPath: override), source: .override)
        }

        for id in target.bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return ResolvedApp(url: url, source: .bundleID)
            }
        }

        let dirs = ["/Applications", NSHomeDirectory() + "/Applications"]
        for dir in dirs {
            for name in target.appNames {
                let path = (dir as NSString).appendingPathComponent(name)
                if fm.fileExists(atPath: path) {
                    return ResolvedApp(url: URL(fileURLWithPath: path), source: .name)
                }
            }
        }
        return nil
    }

    func overrideIsBroken(_ target: LaunchTarget) -> Bool {
        guard let path = expandedOverride(target) else { return false }
        return !FileManager.default.fileExists(atPath: path)
    }

    private func expandedOverride(_ target: LaunchTarget) -> String? {
        let raw = settings.appPath(for: target).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : (raw as NSString).expandingTildeInPath
    }

    func icon(for target: LaunchTarget) -> NSImage {
        if let app = resolve(target) {
            return NSWorkspace.shared.icon(forFile: app.url.path)
        }
        return NSImage(systemSymbolName: "questionmark.app.dashed", accessibilityDescription: nil) ?? NSImage()
    }

    /// Запускает приложение или выводит уже открытое на передний план.
    /// openApplication с activates=true делает и то и другое, плюс отправляет
    /// событие reopen, так что у свёрнутого приложения появится окно.
    func open(_ target: LaunchTarget) {
        guard let app = resolve(target) else {
            showMissingAlert(target)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: config) { [weak self] _, error in
            guard let error else { return }
            DispatchQueue.main.async { self?.showLaunchError(target, app: app, error: error) }
        }
    }

    /// Быстрый промпт: кладёт текст в буфер обмена, открывает приложение и, если есть
    /// доступ Accessibility, вставляет текст (⌘V) в его поле ввода. Enter не нажимается —
    /// текст можно проверить перед отправкой. Прежний текст буфера потом возвращается.
    /// completion(true) — вставлено автоматически, false — текст оставлен в буфере.
    func sendPrompt(_ text: String, to target: LaunchTarget, completion: @escaping (Bool) -> Void) {
        guard let app = resolve(target) else {
            showMissingAlert(target)
            return
        }
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        open(target)

        guard AXIsProcessTrusted() else {
            completion(false)
            return
        }
        var ids = Set(target.bundleIDs)
        if let id = Bundle(url: app.url)?.bundleIdentifier { ids.insert(id) }
        waitUntilFrontmost(ids, attempts: 25) { [weak self] ready in
            guard ready else {
                completion(false)
                return
            }
            // Даём приложению поставить фокус в поле ввода.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self?.pressPaste()
                completion(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    guard let previous, pasteboard.string(forType: .string) == text else { return }
                    pasteboard.clearContents()
                    pasteboard.setString(previous, forType: .string)
                }
            }
        }
    }

    private func waitUntilFrontmost(_ ids: Set<String>, attempts: Int, done: @escaping (Bool) -> Void) {
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, ids.contains(front) {
            done(true)
            return
        }
        guard attempts > 0 else {
            done(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.waitUntilFrontmost(ids, attempts: attempts - 1, done: done)
        }
    }

    /// ⌘V. Код клавиши 9 — физическая «V», работает и в русской раскладке.
    private func pressPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    private func showMissingAlert(_ target: LaunchTarget) {
        activateApp()
        let alert = NSAlert()
        alert.messageText = "\(target.title) не найден"
        alert.informativeText = "Приложение не установлено или лежит в нестандартной папке. Можно скачать его или указать путь вручную.\n\(target.downloadURL.absoluteString)"
        alert.addButton(withTitle: "Открыть страницу загрузки")
        alert.addButton(withTitle: "Указать путь…")
        alert.addButton(withTitle: "Отмена")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(target.downloadURL)
        case .alertSecondButtonReturn:
            if let path = chooseApplication(title: "Где находится \(target.title)?") {
                settings.setAppPath(path, for: target)
            }
        default:
            break
        }
    }

    private func showLaunchError(_ target: LaunchTarget, app: ResolvedApp, error: Error) {
        activateApp()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Не удалось открыть \(target.title)"
        alert.informativeText = "\(app.url.path)\n\(error.localizedDescription)"
        alert.runModal()
    }
}
