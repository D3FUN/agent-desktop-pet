import AppKit
import ApplicationServices

enum DockOrientation: String {
    case bottom, left, right
}

struct DockIcon {
    var frame: CGRect
    var title: String?
    /// Файл приложения (у иконок папок и Корзины — свой путь или nil).
    var url: URL?
    var isTrash = false
}

struct DockInfo {
    var orientation: DockOrientation
    var autohide: Bool
    /// Рамка полосы иконок в координатах AppKit (начало — левый нижний угол главного экрана).
    var frame: CGRect
    var icons: [DockIcon]
    var iconFrames: [CGRect] { icons.map(\.frame) }
    /// false, если Dock спрятан (автоскрытие) или уехал за край экрана.
    var isOnScreen: Bool
}

enum DockLocatorError: Error {
    case notTrusted, dockNotRunning, noList, noFrame

    var message: String {
        switch self {
        case .notTrusted: return "Нет доступа к Accessibility"
        case .dockNotRunning: return "Процесс Dock не запущен"
        case .noList: return "Не удалось найти список иконок Dock через Accessibility"
        case .noFrame: return "Dock не сообщает свои размеры"
        }
    }
}

/// Читает геометрию Dock через Accessibility API (AXUIElement процесса Dock).
final class DockLocator {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Показывает системный запрос и добавляет приложение в список Универсального доступа.
    static func requestTrust() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func locate() -> Result<DockInfo, DockLocatorError> {
        guard AXIsProcessTrusted() else { return .failure(.notTrusted) }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return .failure(.dockNotRunning)
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        // Если Dock завис, не блокируем главный поток надолго.
        AXUIElementSetMessagingTimeout(app, 0.3)

        guard let list = children(of: app).first(where: { string(of: $0, "AXRole") == "AXList" }) else {
            return .failure(.noList)
        }
        guard let axFrame = frame(of: list), axFrame.width > 1, axFrame.height > 1 else {
            return .failure(.noFrame)
        }
        let dockFrame = Self.toAppKit(axFrame)
        let icons: [DockIcon] = children(of: list)
            .filter { string(of: $0, "AXSubrole") != "AXSeparatorDockItem" }
            .compactMap { el in
                guard let f = frame(of: el) else { return nil }
                return DockIcon(frame: Self.toAppKit(f), title: string(of: el, "AXTitle"),
                                url: attribute(el, "AXURL") as? URL,
                                isTrash: string(of: el, "AXSubrole") == "AXTrashDockItem")
            }

        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        let autohide = (CFPreferencesCopyAppValue("autohide" as CFString, "com.apple.dock" as CFString) as? Bool) ?? false
        let pref = CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String
        let orientation = pref.flatMap(DockOrientation.init(rawValue:)) ?? Self.inferOrientation(dockFrame)

        // Спрятанный Dock уезжает за край экрана; видимый целиком лежит внутри.
        let onScreen = NSScreen.screens.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(dockFrame) }

        return .success(DockInfo(orientation: orientation, autohide: autohide, frame: dockFrame,
                                 icons: icons, isOnScreen: onScreen))
    }

    /// AX считает от левого верхнего угла главного экрана, AppKit — от левого нижнего.
    static func toAppKit(_ r: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private static func inferOrientation(_ frame: CGRect) -> DockOrientation {
        if frame.width >= frame.height { return .bottom }
        let screen = NSScreen.screens.first { $0.frame.intersects(frame) }
        return frame.midX < (screen?.frame.midX ?? 0) ? .left : .right
    }

    private func attribute(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func children(of el: AXUIElement) -> [AXUIElement] {
        (attribute(el, "AXChildren") as? [AXUIElement]) ?? []
    }

    private func string(of el: AXUIElement, _ name: String) -> String? {
        attribute(el, name) as? String
    }

    private func frame(of el: AXUIElement) -> CGRect? {
        guard let p = attribute(el, "AXPosition"), let s = attribute(el, "AXSize"),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(p, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(s, to: AXValue.self), .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
}
