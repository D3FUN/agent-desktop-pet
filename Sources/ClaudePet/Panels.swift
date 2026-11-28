import AppKit
import Combine
import SwiftUI

/// В SDK macOS 27 атрибут `@State` разворачивается макросом SwiftUIMacros, плагина которого
/// нет в Command Line Tools (он есть только в Xcode). Обёртка `State` та же самая, поэтому
/// используем её через псевдоним — поведение не меняется, сборка работает и без Xcode.
typealias ViewState = SwiftUI.State

/// Плавающая панель без рамки, которая не активирует приложение.
final class FloatingPanel: NSPanel {
    private let allowsKey: Bool

    init(allowsKey: Bool) {
        self.allowsKey = allowsKey
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

/// Показывает SwiftUI-вид в панели рядом с якорем (пет или значок в menu bar)
/// и подгоняет размер, когда меняются данные.
class PanelController {
    let panel: FloatingPanel
    private var anchor: NSRect = .zero
    private var preferAbove = true
    private var host: NSHostingController<AnyView>?
    private var refitSubscription: AnyCancellable?

    init(interactive: Bool, refitOn publisher: AnyPublisher<Void, Never>) {
        panel = FloatingPanel(allowsKey: interactive)
        panel.ignoresMouseEvents = !interactive
        refitSubscription = publisher.sink { [weak self] in
            // Подписка срабатывает до перерисовки SwiftUI, поэтому ждём следующий цикл.
            DispatchQueue.main.async { self?.refit() }
        }
    }

    var isVisible: Bool { panel.isVisible }

    func show<V: View>(_ view: V, anchor: NSRect, preferAbove: Bool) {
        self.anchor = anchor
        self.preferAbove = preferAbove
        let rounded = AnyView(view.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
        let host = NSHostingController(rootView: rounded)
        self.host = host
        panel.contentViewController = host
        refit()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func refit() {
        guard let host, panel.contentViewController === host else { return }
        let size = host.view.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gap: CGFloat = 6
        var x = anchor.midX - size.width / 2
        var y = preferAbove ? anchor.maxY + gap : anchor.minY - gap - size.height
        if preferAbove && y + size.height > visible.maxY { y = anchor.minY - gap - size.height }
        if !preferAbove && y < visible.minY { y = anchor.maxY + gap }
        x = min(max(x, visible.minX + 4), visible.maxX - size.width - 4)
        y = min(max(y, visible.minY + 4), visible.maxY - size.height - 4)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }
}

/// Окно выбора приложения: закрывается по клику мимо и по Esc.
final class ChooserController: PanelController {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var closedAt: CFTimeInterval = 0

    /// Клик по пету или значку сначала закрывает окно через монитор,
    /// а затем приходит как «открыть». Этот флаг не даёт открыть его снова.
    var closedJustNow: Bool { CACurrentMediaTime() - closedAt < 0.3 }

    override func show<V: View>(_ view: V, anchor: NSRect, preferAbove: Bool) {
        super.show(view, anchor: anchor, preferAbove: preferAbove)
        panel.makeKey()
        installMonitors()
    }

    override func hide() {
        guard panel.isVisible else { return }
        super.hide()
        closedAt = CACurrentMediaTime()
        removeMonitors()
    }

    private func installMonitors() {
        removeMonitors()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hide()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.hide(); return nil } // Esc
                return event
            }
            if event.window !== self.panel { self.hide() }
            return event
        }
    }

    private func removeMonitors() {
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        globalMonitor = nil
        localMonitor = nil
    }
}
