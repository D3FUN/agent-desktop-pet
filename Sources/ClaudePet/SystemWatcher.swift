import AppKit
import CoreMediaIO
import Network

/// Замечает системные события без лишних разрешений:
/// - баннер уведомления: новое окно процесса Центра уведомлений у верхнего края
///   (видна только рамка окна, содержимое уведомления не читается);
/// - удаление в Корзину: меняется время изменения папки ~/.Trash
///   (содержимое Корзины не читается — macOS его и не отдаёт);
/// - скриншот: сочетания ⌘⇧3/4/5 (нужен доступ Accessibility, как и для «печати»);
/// - буфер обмена: только счётчик изменений, содержимое не читается;
/// - сеть, включённая камера (видеозвонок), приложение на весь экран, пробуждение Mac.
final class SystemWatcher {
    var onNotification: ((CGRect) -> Void)?
    var onTrash: (() -> Void)?
    var onScreenshot: (() -> Void)?
    var onClipboard: (() -> Void)?
    var onNetwork: ((Bool) -> Void)?
    var onCamera: ((Bool) -> Void)?
    var onFullscreen: ((Bool) -> Void)?
    var onWake: (() -> Void)?

    private var clipboardCount = NSPasteboard.general.changeCount
    private var cameraOn = false
    private var fullscreen = false
    private var networkUp: Bool?
    private let pathMonitor = NWPathMonitor()
    private var keyMonitor: Any?
    private var wakeObserver: NSObjectProtocol?

    private var timer: Timer?
    private var knownBanners = Set<Int>()
    private var trashDate: Date?
    /// Загрузки: только время изменения папки, содержимое не читается.
    var onDownload: (() -> Void)?
    /// Подключили (true) или извлекли (false) съёмный том. Имя тома не передаётся.
    var onVolume: ((Bool) -> Void)?
    private var downloadsDate: Date?
    private let downloadsPath = (NSHomeDirectory() as NSString).appendingPathComponent("Downloads")
    private let trashPath = (NSHomeDirectory() as NSString).appendingPathComponent(".Trash")

    func start() {
        trashDate = modificationDate(trashPath)
        downloadsDate = modificationDate(downloadsPath)
        knownBanners = Set(bannerWindows().map(\.number))
        _ = axBannerAppeared() // запомнить исходное число окон
        knownToasts = Set(toastWindows().map(\.number))
        startScreenshotQuery()
        screenshotFolder = Self.screenshotLocation()
        screenshotFiles = listScreenshotFolder()
        captureWindows = Set(captureUIWindows())
        captureRunning = isCaptureRunning()
        // Съёмные тома: система сама присылает уведомления о подключении и извлечении.
        let ws = NSWorkspace.shared.notificationCenter
        for (name, mounted) in [(NSWorkspace.didMountNotification, true), (NSWorkspace.didUnmountNotification, false)] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                // После извлечения свойства тома уже не прочитать — для него считаем по пути /Volumes.
                let values = try? url.resourceValues(forKeys: [.volumeIsEjectableKey, .volumeIsInternalKey])
                let removable = mounted ? (values?.volumeIsEjectable == true || values?.volumeIsInternal == false)
                                        : url.path.hasPrefix("/Volumes/")
                guard removable else { return }
                Diagnostics.shared.log(mounted ? "Подключён съёмный том" : "Съёмный том извлечён")
                self?.onVolume?(mounted)
            }
        }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t

        pathMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                let up = path.status == .satisfied
                defer { self.networkUp = up }
                if let old = self.networkUp, old != up { Diagnostics.shared.log(up ? "Сеть: появилась" : "Сеть: пропала"); self.onNetwork?(up) }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "claudepet.network"))

        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // Коды клавиш 3, 4, 5 в верхнем ряду.
            if f.contains(.command), f.contains(.shift), [20, 21, 23].contains(e.keyCode) {
                Diagnostics.shared.log("Скриншот: сочетание ⌘⇧3/4/5"); self?.onScreenshot?()
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in Diagnostics.shared.log("Mac проснулся"); self?.onWake?() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pathMonitor.cancel()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    private var axWindowCount = 0
    private var knownToasts = Set<Int>()
    private var screenshotQuery: NSMetadataQuery?
    private var screenshotQueryReady = false
    // Системный скриншот (⌘⇧4): папка сохранения, миниатюра в углу, процесс съёмки.
    private var screenshotFolder: String?
    private var screenshotFiles: Set<String>?
    private var captureWindows = Set<Int>()
    private var captureRunning = false

    private func poll() {
        let banners = bannerWindows()
        let numbers = Set(banners.map(\.number))
        let toasts = toastWindows()
        let toastNumbers = Set(toasts.map(\.number))
        if let fresh = banners.first(where: { !knownBanners.contains($0.number) }) {
            Diagnostics.shared.log("Уведомление: баннер Центра уведомлений"); onNotification?(fresh.frame)
        } else if let fresh = toasts.first(where: { !knownToasts.contains($0.number) }) {
            Diagnostics.shared.log("Уведомление: плашка у верхнего края от «\(fresh.owner)» \(Int(fresh.frame.width))×\(Int(fresh.frame.height))"); onNotification?(fresh.frame)
        } else if let frame = axBannerAppeared() {
            Diagnostics.shared.log("Уведомление: новое окно Центра уведомлений (Accessibility)"); onNotification?(frame)
        }
        knownBanners = numbers
        knownToasts = toastNumbers
        pollSystemScreenshot()

        let date = modificationDate(trashPath)
        if let date, let old = trashDate, date > old { Diagnostics.shared.log("Корзина: что-то удалили"); onTrash?() }
        trashDate = date ?? trashDate

        let dl = modificationDate(downloadsPath)
        if let dl, let old = downloadsDate, dl > old { Diagnostics.shared.log("Загрузки: новый файл"); onDownload?() }
        downloadsDate = dl ?? downloadsDate

        let count = NSPasteboard.general.changeCount
        if count != clipboardCount {
            clipboardCount = count
            // Картинка без текста и без файла — это скриншот в буфер (⌘⌃⇧4 или сторонняя утилита).
            let types = Set(NSPasteboard.general.types ?? [])
            let isImage = types.contains(.png) || types.contains(.tiff)
            if isImage && !types.contains(.string) && !types.contains(.fileURL) {
                Diagnostics.shared.log("Скриншот: картинка в буфере обмена"); onScreenshot?()
            } else {
                Diagnostics.shared.log("Буфер обмена: скопировали текст или файл"); onClipboard?()
            }
        }

        let cam = isCameraRunning()
        if cam != cameraOn {
            cameraOn = cam
            Diagnostics.shared.log(cam ? "Камера включилась" : "Камера выключилась"); onCamera?(cam)
        }

        let full = isFrontmostFullscreen()
        if full != fullscreen {
            fullscreen = full
            Diagnostics.shared.log(full ? "Приложение на весь экран" : "Полный экран закрыт"); onFullscreen?(full)
        }
    }

    /// Работает ли хоть одна камера (в любом приложении). Без доступа к самой камере.
    private func isCameraRunning() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(0))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == 0,
              size > 0 else { return false }
        var devices = [CMIODeviceID](repeating: 0, count: Int(size) / MemoryLayout<CMIODeviceID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &devices) == 0 else { return false }
        for device in devices {
            var running: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            var a = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(0))
            if CMIOObjectGetPropertyData(device, &a, 0, nil, runSize, &runSize, &running) == 0, running != 0 {
                return true
            }
        }
        return false
    }

    /// Окно переднего приложения на весь экран: полноэкранный режим macOS или игра без рамки.
    private func isFrontmostFullscreen() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        // Полноэкранный режим macOS — по признаку AXFullScreen у активного окна (только флаг, без содержимого).
        // По размеру его не узнать: на Mac с вырезом окно на 27-й macOS меньше экрана на полосу у выреза.
        if AXIsProcessTrusted() {
            let app = AXUIElementCreateApplication(front.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.2)
            var window: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
               let w = window, CFGetTypeID(w) == AXUIElementGetTypeID() {
                var value: CFTypeRef?
                if AXUIElementCopyAttributeValue(unsafeBitCast(w, to: AXUIElement.self), "AXFullScreen" as CFString, &value) == .success,
                   (value as? Bool) == true { return true }
            }
        }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let screens = NSScreen.screens.map(\.frame)
        return list.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
            let appKit = CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
            return screens.contains { abs($0.minX - appKit.minX) < 1 && abs($0.minY - appKit.minY) < 1
                && abs($0.width - appKit.width) < 1 && abs($0.height - appKit.height) < 1 }
        }
    }

    private func modificationDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// Всплывающие плашки у верхнего края экрана от любого приложения: системные
    /// баннеры и уведомления сторонних утилит (например, у выреза экрана).
    /// Видна только рамка окна, содержимое не читается.
    private func toastWindows() -> [(number: Int, frame: CGRect, owner: String)] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        let skip: Set<String> = ["Window Server", "Dock", "Control Center", "SystemUIServer",
                                 "TextInputMenuAgent", "Spotlight", "Claude Pet", "screencaptureui",
                                 "screencapture", "Screenshot", "Notification Center"]
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  !skip.contains((w[kCGWindowOwnerName as String] as? String) ?? ""),
                  let layer = w[kCGWindowLayer as String] as? Int, layer >= 3, layer != 101, layer < 1000,
                  let number = w[kCGWindowNumber as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary),
                  r.minY < 140, r.width >= 180, r.width <= 720, r.height >= 36, r.height <= 240 else { return nil }
            return (number, CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height), (w[kCGWindowOwnerName as String] as? String) ?? "?")
        }
    }

    // MARK: Системный скриншот

    /// Папка, куда macOS сохраняет скриншоты (настройка «Снимок экрана» → «Параметры»).
    static func screenshotLocation() -> String {
        let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
            ?? (CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String)
        let path = (raw.map { ($0 as NSString).expandingTildeInPath }) ?? (NSHomeDirectory() + "/Desktop")
        return path
    }

    /// Имена файлов в папке скриншотов. При первом обращении к папке на «Рабочем столе»
    /// macOS один раз спросит разрешение; без него вернётся nil, и этот способ просто не работает.
    private func listScreenshotFolder() -> Set<String>? {
        guard let folder = screenshotFolder,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return nil }
        return Set(names)
    }

    /// Окна системной съёмки. В macOS 26 при ⌘⇧4 появляются окна процессов
    /// «Screenshot» (затемнение экрана) и «screencapture» (рамка выделения);
    /// в старых версиях — «screencaptureui» (миниатюра в углу).
    private static let captureOwners: Set<String> = ["screencaptureui", "screencapture", "Screenshot"]

    private func captureUIWindows() -> [Int] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { w in
            guard Self.captureOwners.contains((w[kCGWindowOwnerName as String] as? String) ?? "") else { return nil }
            return w[kCGWindowNumber as String] as? Int
        }
    }

    private func isCaptureRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.screencaptureui").isEmpty
    }

    private func pollSystemScreenshot() {
        // 1) Новый файл в папке скриншотов.
        if let now = listScreenshotFolder() {
            if let before = screenshotFiles {
                let added = now.subtracting(before).filter { name in
                    let ext = (name as NSString).pathExtension.lowercased()
                    return ["png", "jpg", "jpeg", "heic", "tiff", "mov"].contains(ext) && !name.hasPrefix(".")
                }
                if let name = added.first {
                    Diagnostics.shared.log("Скриншот: новый файл «\(name)»")
                    onScreenshot?()
                }
            }
            screenshotFiles = now
        }
        // 2) Появилось окно системной съёмки (миниатюра снимка).
        let windows = captureUIWindows()
        if windows.contains(where: { !captureWindows.contains($0) }) {
            Diagnostics.shared.log("Скриншот: окно системной съёмки (выделение области)")
            onScreenshot?()
        }
        captureWindows = Set(windows)
        // 3) Запустился процесс съёмки — только в журнал (запуск ещё не значит, что снимок сделан).
        let running = isCaptureRunning()
        if running && !captureRunning { Diagnostics.shared.log("Запущена системная съёмка (screencaptureui)") }
        captureRunning = running
    }

    /// Новые файлы-скриншоты по метаданным Spotlight (где бы их ни сохранили).
    private func startScreenshotQuery() {
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1")
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
            self?.screenshotQueryReady = true
        }
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: q, queue: .main) { [weak self] note in
            guard let self, self.screenshotQueryReady,
                  let added = note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [Any], !added.isEmpty else { return }
            Diagnostics.shared.log("Скриншот: новый файл-снимок (Spotlight)"); self.onScreenshot?()
        }
        q.start()
        screenshotQuery = q
    }

    /// Вторая проверка через Accessibility: у Центра уведомлений появилось новое окно
    /// (в новых macOS баннер не всегда виден в общем списке окон). Читается только
    /// число окон и рамка, содержимое уведомления — нет.
    private func axBannerAppeared() -> CGRect? {
        guard AXIsProcessTrusted(),
              let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return nil }
        let app = AXUIElementCreateApplication(nc.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var value: CFTypeRef?
        let windows = AXUIElementCopyAttributeValue(app, "AXWindows" as CFString, &value) == .success
            ? (value as? [AXUIElement]) ?? [] : []
        defer { axWindowCount = windows.count }
        guard windows.count > axWindowCount else { return nil }
        let main = NSScreen.screens.first?.frame ?? .zero
        // Если рамку не узнать — считаем, что баннер в правом верхнем углу.
        var frame = CGRect(x: main.maxX - 360, y: main.maxY - 120, width: 340, height: 80)
        var pos: CFTypeRef?, size: CFTypeRef?
        if let w = windows.last,
           AXUIElementCopyAttributeValue(w, "AXPosition" as CFString, &pos) == .success,
           AXUIElementCopyAttributeValue(w, "AXSize" as CFString, &size) == .success,
           let p = pos, let s = size, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() {
            var pt = CGPoint.zero, sz = CGSize.zero
            AXValueGetValue(unsafeBitCast(p, to: AXValue.self), .cgPoint, &pt)
            AXValueGetValue(unsafeBitCast(s, to: AXValue.self), .cgSize, &sz)
            if sz.width > 0 { frame = CGRect(x: pt.x, y: main.height - pt.y - sz.height, width: sz.width, height: sz.height) }
        }
        return frame
    }

    /// Окна Центра уведомлений размером с баннер у верхнего края экрана.
    private func bannerWindows() -> [(number: Int, frame: CGRect)] {
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return list.compactMap { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == nc.processIdentifier,
                  let number = w[kCGWindowNumber as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return nil }
            // macOS 26 показывает баннер в окне Центра уведомлений на весь экран (уровень 21):
            // само окно большое, а плашка — в правом верхнем углу.
            if (w[kCGWindowLayer as String] as? Int) == 21, r.width > 700 {
                return (number, CGRect(x: r.maxX - 360, y: primaryHeight - r.minY - 110, width: 340, height: 80))
            }
            guard r.width >= 200, r.width <= 700, r.height >= 40, r.height <= 400,
                  r.minY < 200 else { return nil } // у верхнего края (координаты сверху)
            return (number, CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height))
        }
    }
}
