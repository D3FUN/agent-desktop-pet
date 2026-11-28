import AppKit
import ApplicationServices

/// Ищет, по чему пет может ходить в режиме взаимодействия:
/// - верхние края окон (по списку окон системы, видимые и не закрытые другими окнами);
/// - строки списков в активном приложении — например, чаты в Telegram.
///   Строки ищутся через Accessibility: стандартные AXRow и «стопки» одинаковых
///   элементов друг под другом. Читаются только рамки элементов, текст не читается.
///
/// Сканирование идёт в фоновой очереди, чтобы не тормозить анимацию.
final class LedgeScanner {
    private let queue = DispatchQueue(label: "claudepet.ledges", qos: .utility)
    private var busy = false

    func scan(completion: @escaping ([Ledge], [ScreenWindow]) -> Void) {
        guard !busy else { return }
        busy = true
        let screens = NSScreen.screens.map(\.frame)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let front = NSWorkspace.shared.frontmostApplication
        let frontPID = front?.processIdentifier
        let ownPID = ProcessInfo.processInfo.processIdentifier
        queue.async {
            var ledges = Self.windowTops(screens: screens, primaryHeight: primaryHeight, ownPID: ownPID)
            if let pid = frontPID, pid != ownPID, AXIsProcessTrusted() {
                ledges += Self.rows(pid: pid, primaryHeight: primaryHeight, ownPID: ownPID)
            }
            let windows = Self.visibleWindows(primaryHeight: primaryHeight, ownPID: ownPID)
                .map { ScreenWindow(frame: $0.frame, number: $0.number, pid: $0.pid) }
            DispatchQueue.main.async {
                self.busy = false
                completion(ledges, windows)
            }
        }
    }

    // MARK: Окна

    /// Быстро: рамка одного окна по номеру (для езды на перетаскиваемом окне).
    static func frame(ofWindow number: Int) -> CGRect? {
        guard let list = CGWindowListCreateDescriptionFromArray([number as NSNumber] as CFArray) as? [[String: Any]],
              let b = list.first?[kCGWindowBounds as String] as? [String: Any],
              let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private struct WindowInfo {
        let frame: CGRect  // AppKit
        let pid: pid_t
        let number: Int
    }

    /// Обычные окна на экране, от переднего к заднему.
    private static func visibleWindows(primaryHeight: CGFloat, ownPID: pid_t) -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let number = w[kCGWindowNumber as String] as? Int,
                  ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: b as CFDictionary),
                  rect.width >= 160, rect.height >= 100 else { return nil }
            return WindowInfo(frame: CGRect(x: rect.minX, y: primaryHeight - rect.maxY,
                                            width: rect.width, height: rect.height), pid: pid, number: number)
        }
    }

    private static func windowTops(screens: [CGRect], primaryHeight: CGFloat, ownPID: pid_t) -> [Ledge] {
        let windows = visibleWindows(primaryHeight: primaryHeight, ownPID: ownPID)
        var result: [Ledge] = []
        for (i, w) in windows.enumerated() {
            let y = w.frame.maxY
            // Окно на весь экран упирается в menu bar — по его верху не походишь.
            guard let screen = screens.first(where: { $0.contains(CGPoint(x: w.frame.midX, y: y - 1)) }),
                  y < screen.maxY - 40 else { continue }
            let front = windows[..<i].map(\.frame)
            result += visibleSegments(minX: w.frame.minX + 4, maxX: w.frame.maxX - 4, y: y, occluders: front)
                .map { Ledge(kind: .windowTop, minX: $0.0, maxX: $0.1, y: y, windowID: w.number) }
        }
        return result
    }

    /// Части отрезка, над которыми есть место для пета (нет окон спереди).
    private static func visibleSegments(minX: CGFloat, maxX: CGFloat, y: CGFloat,
                                        occluders: [CGRect]) -> [(CGFloat, CGFloat)] {
        var segments = [(minX, maxX)]
        for o in occluders where o.minY <= y + 40 && o.maxY >= y - 2 {
            segments = segments.flatMap { seg -> [(CGFloat, CGFloat)] in
                if o.maxX <= seg.0 || o.minX >= seg.1 { return [seg] }
                var parts: [(CGFloat, CGFloat)] = []
                if o.minX > seg.0 { parts.append((seg.0, o.minX)) }
                if o.maxX < seg.1 { parts.append((o.maxX, seg.1)) }
                return parts
            }
        }
        return segments.filter { $0.1 - $0.0 >= 50 }
    }

    // MARK: Строки списков (Accessibility)

    private static func rows(pid: pid_t, primaryHeight: CGFloat, ownPID: pid_t) -> [Ledge] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let window = element(app, "AXFocusedWindow") ?? element(app, "AXMainWindow"),
              let axWindowFrame = frame(window) else { return [] }
        let windowFrame = toAppKit(axWindowFrame, primaryHeight)

        var found: [CGRect] = []
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0
        while !queue.isEmpty && visited < 700 && found.count < 80 {
            let (el, depth) = queue.removeFirst()
            visited += 1
            let role = string(el, "AXRole")
            if role == "AXRow" {
                if let f = frame(el) { found.append(f) }
                continue
            }
            if role == "AXTable" || role == "AXOutline",
               let visible = attribute(el, "AXVisibleRows") as? [AXUIElement] {
                found += visible.prefix(60).compactMap { frame($0) }
                continue
            }
            let kids = children(el)
            // Нестандартные списки: несколько одинаковых по ширине элементов друг под другом.
            if depth >= 2, kids.count >= 3 {
                let frames = kids.prefix(80).compactMap { frame($0) }
                if let stack = stackedRows(frames) {
                    found += stack
                    continue
                }
            }
            if depth < 14 {
                queue += kids.prefix(60).map { ($0, depth + 1) }
            }
        }

        // Окна других приложений перед активным окном закрывают его строки.
        let windows = visibleWindows(primaryHeight: primaryHeight, ownPID: ownPID)
        let firstOwn = windows.firstIndex { $0.pid == pid } ?? 0
        let occluders = windows[..<firstOwn].map(\.frame)

        var seen = Set<String>()
        var ledges: [Ledge] = []
        for axRow in found {
            let r = toAppKit(axRow, primaryHeight)
            let y = r.maxY
            // Только строки, которые видны внутри окна, и не у самой шапки окна.
            guard y > windowFrame.minY + 20, y < windowFrame.maxY - 30 else { continue }
            let minX = max(r.minX, windowFrame.minX) + 4
            let maxX = min(r.maxX, windowFrame.maxX) - 4
            let key = "\(Int(y))-\(Int(minX))"
            guard maxX - minX >= 80, !seen.contains(key) else { continue }
            seen.insert(key)
            ledges += visibleSegments(minX: minX, maxX: maxX, y: y, occluders: occluders)
                .map { Ledge(kind: .row, minX: $0.0, maxX: $0.1, y: y) }
        }
        return ledges
    }

    /// Похоже ли на список: ≥3 элемента одной ширины и с одним левым краем, стоящие стопкой.
    private static func stackedRows(_ frames: [CGRect]) -> [CGRect]? {
        let candidates = frames.filter { $0.width >= 120 && $0.height >= 20 && $0.height <= 200 }
        guard candidates.count >= 3 else { return nil }
        let xs = candidates.map(\.minX).sorted()
        let ws = candidates.map(\.width).sorted()
        let medianX = xs[xs.count / 2]
        let medianW = ws[ws.count / 2]
        let aligned = candidates
            .filter { abs($0.minX - medianX) <= 3 && abs($0.width - medianW) <= 6 }
            .sorted { $0.minY < $1.minY }
        guard aligned.count >= 3 else { return nil }
        var stacked = 0
        for (a, b) in zip(aligned, aligned.dropFirst()) where abs(b.minY - a.maxY) < 12 {
            stacked += 1
        }
        return stacked >= 2 ? aligned : nil
    }

    // MARK: AX-утилиты

    private static func toAppKit(_ r: CGRect, _ primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private static func attribute(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ el: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attribute(el, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(v, to: AXUIElement.self)
    }

    private static func children(_ el: AXUIElement) -> [AXUIElement] {
        (attribute(el, "AXChildren") as? [AXUIElement]) ?? []
    }

    private static func string(_ el: AXUIElement, _ name: String) -> String? {
        attribute(el, name) as? String
    }

    private static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = attribute(el, "AXPosition"), let s = attribute(el, "AXSize"),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(p, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(s, to: AXValue.self), .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }
}
