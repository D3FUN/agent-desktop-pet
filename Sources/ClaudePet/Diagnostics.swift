import AppKit
import Combine
import Security
import ServiceManagement
import SwiftUI

/// Журнал событий и снимок состояния для окна «Диагностика»:
/// что пет видит прямо сейчас и на что реагировал. Хранится только в памяти.
final class Diagnostics: ObservableObject {
    static let shared = Diagnostics()

    struct Entry: Identifiable {
        let id = UUID()
        let time: Date
        let text: String
    }

    @Published private(set) var entries: [Entry] = []
    /// Снимок состояния (выставляет AppDelegate).
    var stateProvider: (() -> [(String, String)])?

    func log(_ text: String) {
        let entry = Entry(time: Date(), text: text)
        DispatchQueue.main.async {
            self.entries.append(entry)
            if self.entries.count > 300 { self.entries.removeFirst(self.entries.count - 300) }
        }
    }

    func clear() { entries.removeAll() }

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func time(_ d: Date) -> String { timeFormat.string(from: d) }

    /// Текстовый отчёт: состояние + журнал. Для «Скопировать» и «Сохранить».
    func report() -> String {
        var lines = ["Claude Pet — диагностика, \(Date())", "", "Состояние:"]
        for (k, v) in stateProvider?() ?? [] { lines.append("  \(k): \(v)") }
        lines.append("")
        lines.append("Журнал (последние события):")
        for e in entries { lines.append("  \(Self.time(e.time))  \(e.text)") }
        return lines.joined(separator: "\n")
    }

    // MARK: Сведения о самом приложении

    /// Как подписано приложение: от этого зависит, сохранится ли доступ Accessibility.
    static var signature: String {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess, let code else {
            return "не удалось прочитать"
        }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return "не удалось прочитать" }
        if let certs = dict[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certs.first {
            let name = SecCertificateCopySubjectSummary(leaf) as String? ?? "сертификат"
            return "\(name) — доступ сохраняется после пересборки"
        }
        return "ad-hoc — доступ слетает после каждой пересборки"
    }

    static var installLocation: String {
        let path = Bundle.main.bundlePath
        if path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/") {
            return path
        }
        return "\(path) (не установлено — ./run.sh install)"
    }
}

// MARK: - Автозапуск при входе

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static var statusText: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "включён"
        case .requiresApproval: return "ждёт подтверждения в «Объекты входа»"
        case .notRegistered: return "выключен"
        case .notFound: return "недоступен (приложение не найдено)"
        @unknown default: return "неизвестно"
        }
    }

    /// Возвращает текст ошибки или nil.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            Diagnostics.shared.log("Автозапуск: \(statusText)")
            return nil
        } catch {
            Diagnostics.shared.log("Автозапуск: ошибка — \(error.localizedDescription)")
            return error.localizedDescription
        }
    }
}

// MARK: - Окно

final class DiagnosticsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: DiagnosticsView()))
            w.title = "Claude Pet — диагностика"
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setContentSize(NSSize(width: 620, height: 560))
            w.center()
            window = w
        }
        window?.level = .floating
        activateApp()
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if NSApp.isActive { window?.level = .normal }
    }
}

struct DiagnosticsView: View {
    @ObservedObject private var diag = Diagnostics.shared
    @ViewState private var state: [(String, String)] = []
    @ViewState private var copied = false
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Что пет видит сейчас").font(.headline)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(state.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top) {
                        Text(row.0).foregroundColor(.secondary).frame(width: 190, alignment: .leading)
                        Text(row.1).textSelection(.enabled)
                    }
                    .font(.system(size: 12))
                }
            }
            Divider()
            HStack {
                Text("Журнал событий").font(.headline)
                Spacer()
                Button(copied ? "Скопировано" : "Скопировать отчёт") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(diag.report(), forType: .string)
                    copied = true
                }
                Button("Сохранить…") { save() }
                Button("Очистить") { diag.clear() }
            }
            ScrollViewReader { proxy in
                List(diag.entries) { e in
                    HStack(alignment: .top, spacing: 8) {
                        Text(Diagnostics.time(e.time)).monospacedDigit().foregroundColor(.secondary)
                        Text(e.text).textSelection(.enabled)
                    }
                    .font(.system(size: 12))
                    .id(e.id)
                }
                .onChange(of: diag.entries.count) { _ in
                    if let last = diag.entries.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .padding(14)
        .frame(minWidth: 560, minHeight: 480)
        .onAppear { refresh() }
        .onReceive(tick) { _ in refresh() }
    }

    private func refresh() {
        state = diag.stateProvider?() ?? []
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "claude-pet-diagnostics.txt"
        activateApp()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? diag.report().write(to: url, atomically: true, encoding: .utf8)
    }
}
