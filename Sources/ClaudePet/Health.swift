import AppKit

/// Здоровье процесса: число потоков и mach-портов. 20.11.2026 пет упал через 4 дня работы:
/// кончились порты (в отчёте — 64 зависших системных потока NSAnimation). Причину воспроизвести
/// не удалось, поэтому раз в 10 минут пишем замер в ~/.claude-pet/health.log, а у опасной черты
/// пет сам перезапускается, не доводя до падения.
enum Health {
    static let threadLimit = 48
    static let portLimit = 20_000
    static let logPath = (WaitingWatcher.folder as NSString).appendingPathComponent("health.log")

    static func threadCount() -> Int {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return 0 }
        for i in 0..<Int(count) { mach_port_deallocate(mach_task_self_, list[i]) }
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)),
                      vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        return Int(count)
    }

    static func portCount() -> Int {
        var names: mach_port_name_array_t?
        var nameCount: mach_msg_type_number_t = 0
        var types: mach_port_type_array_t?
        var typeCount: mach_msg_type_number_t = 0
        guard mach_port_names(mach_task_self_, &names, &nameCount, &types, &typeCount) == KERN_SUCCESS else { return 0 }
        if let names {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: names)),
                          vm_size_t(Int(nameCount) * MemoryLayout<mach_port_name_t>.stride))
        }
        if let types {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: types)),
                          vm_size_t(Int(typeCount) * MemoryLayout<mach_port_type_t>.stride))
        }
        return Int(nameCount)
    }

    /// Замер в журнал (последние 500 строк). Возвращает true, если пора перезапуститься.
    static func check() -> Bool {
        let threads = threadCount(), ports = portCount()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        let line = "\(f.string(from: Date())) потоков \(threads), портов \(ports)"
        var lines = ((try? String(contentsOfFile: logPath, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        lines.append(line)
        try? (lines.suffix(500).joined(separator: "\n") + "\n").write(toFile: logPath, atomically: true, encoding: .utf8)
        let danger = threads > threadLimit || ports > portLimit
        if danger { Diagnostics.shared.log("Здоровье: \(line) — перезапуск") }
        return danger
    }

    /// Перезапуск: новая копия стартует через секунду, когда эта уже завершится.
    static func relaunch() {
        let path = Bundle.main.bundlePath.replacingOccurrences(of: "'", with: "")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open '\(path)'"]
        try? p.run()
        NSApp.terminate(nil)
    }
}
