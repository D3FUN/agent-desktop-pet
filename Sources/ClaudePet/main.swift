import AppKit

// `ClaudePet --print-usage` печатает сводку лимитов в терминал и завершается.
if CommandLine.arguments.contains("--print-usage") {
    print(UsageStore.loadOnce().textSummary)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // агент: без Dock и главного окна
app.run()
