import AppKit
import QuartzCore

/// Прозрачное окно без рамки: поверх Dock, на всех Spaces, не забирает фокус.
final class PetWindow: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar // выше Dock (у него свой, более низкий уровень)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Рисует спрайт и разбирает мышь: клик, перетаскивание с броском, правый клик, наведение.
final class PetView: NSView {
    var image: NSImage? {
        didSet {
            needsDisplay = true
            bitmap = nil
        }
    }
    private var bitmap: NSBitmapImageRep?
    /// Поля вокруг спрайта на время «желе» (окно временно больше), и растяжение в точках.
    var inset: CGFloat = 0 { didSet { needsDisplay = true } }
    var stretch = CGVector.zero { didSet { needsDisplay = true } }
    private var spriteRect: NSRect { bounds.insetBy(dx: inset, dy: inset) }

    /// Есть ли в этой точке непрозрачный пиксель спрайта (а не пустое место окна).
    func isOpaquePixel(at p: NSPoint) -> Bool {
        let r = spriteRect
        guard let image, r.contains(p) else { return false }
        let p = NSPoint(x: p.x - r.minX, y: p.y - r.minY)
        let bounds = NSRect(origin: .zero, size: r.size)
        if bitmap == nil, let tiff = image.tiffRepresentation { bitmap = NSBitmapImageRep(data: tiff) }
        guard let rep = bitmap, rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return false }
        let x = min(max(Int(p.x / bounds.width * CGFloat(rep.pixelsWide)), 0), rep.pixelsWide - 1)
        let y = min(max(Int((1 - p.y / bounds.height) * CGFloat(rep.pixelsHigh)), 0), rep.pixelsHigh - 1)
        return (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1
    }
    /// На пета бросили файл — это «печенька». Сам файл никак не трогается.
    /// Брошенные файлы (берутся только их пути — для расширения).
    var onFileDropped: (([URL]) -> Void)?
    /// Файл бросили с зажатой ⌥ — путь в быстрый промпт вместо «печеньки».
    var onOptionDrop: (([URL]) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) не используется")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                           options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if NSEvent.modifierFlags.contains(.option), let onOptionDrop, !urls.isEmpty {
            onOptionDrop(urls)
        } else {
            onFileDropped?(urls)
        }
        return true
    }

    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onHover: ((Bool) -> Void)?
    var onMouseDown: (() -> Void)?
    var onDragBegan: (() -> Void)?
    var onDragMoved: ((NSPoint) -> Void)?
    var onDragEnded: ((CGVector, Bool) -> Void)?
    /// Схватили у края спрайта (по точке в координатах вида) — «желе» вместо перетаскивания.
    var jellyCheck: ((NSPoint) -> Bool)?
    var onJellyBegan: (() -> Void)?
    var onJellyMoved: ((CGVector) -> Void)?
    var onJellyEnded: (() -> Void)?
    private var jelly = false

    private var tracking: NSTrackingArea?
    private var downMouse = NSPoint.zero
    private var downOrigin = NSPoint.zero
    private var dragging = false
    private var samples: [(time: TimeInterval, point: NSPoint)] = []
    /// Тряска: развороты направления движения мыши за последнюю секунду.
    private var reversals: [TimeInterval] = []
    private var lastDragDX: CGFloat = 0
    private var lastDragPoint = NSPoint.zero

    /// 1 апреля пет ходит вверх ногами (отражается только картинка, физика та же).
    var upsideDown = false { didSet { if upsideDown != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .none
        if upsideDown {
            let t = NSAffineTransform()
            t.translateX(by: 0, yBy: bounds.height)
            t.scaleX(by: 1, yBy: -1)
            t.concat()
        }
        // «Желе»: тянется край, за который схватили; поперёк чуть сплющивается.
        var r = spriteRect
        let s = stretch
        if s.dx != 0 || s.dy != 0 {
            r.size.width += abs(s.dx); if s.dx < 0 { r.origin.x += s.dx }
            r.size.height += abs(s.dy); if s.dy < 0 { r.origin.y += s.dy }
            let squeezeX = abs(s.dy) * 0.2, squeezeY = abs(s.dx) * 0.2
            r = r.insetBy(dx: squeezeX / 2, dy: 0)
            r.size.height -= squeezeY
            if s.dy < 0 { r.origin.y += squeezeY }
        }
        image?.draw(in: r)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    // Наведение считает контроллер по пикселям спрайта (см. updatePointer),
    // потому что окно то ловит мышь, то пропускает её насквозь.
    override func mouseEntered(with event: NSEvent) {}
    override func mouseExited(with event: NSEvent) {}

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(event)
            return
        }
        downMouse = NSEvent.mouseLocation
        downOrigin = window?.frame.origin ?? .zero
        lastDragPoint = downMouse
        lastDragDX = 0
        reversals = []
        onMouseDown?()
        jelly = jellyCheck?(convert(event.locationInWindow, from: nil)) ?? false
        dragging = false
        samples = [(event.timestamp, downMouse)]
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - downMouse.x
        let dy = p.y - downMouse.y
        if !dragging && hypot(dx, dy) > 3 {
            dragging = true
            onHover?(false)
            if jelly { onJellyBegan?() } else { onDragBegan?() }
        }
        guard dragging else { return }
        if jelly {
            onJellyMoved?(CGVector(dx: dx, dy: dy))
            return
        }
        let step = p.x - lastDragPoint.x
        if abs(step) > 6 {
            if step * lastDragDX < 0 { reversals.append(event.timestamp) }
            lastDragDX = step
            lastDragPoint = p
        }
        reversals.removeAll { event.timestamp - $0 > 1 }
        onDragMoved?(NSPoint(x: downOrigin.x + dx, y: downOrigin.y + dy))
        samples.append((event.timestamp, p))
        samples.removeAll { event.timestamp - $0.time > 0.1 }
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragging = false }
        guard dragging else {
            if !event.modifierFlags.contains(.control) { onClick?() }
            return
        }
        if jelly {
            jelly = false
            onJellyEnded?()
            return
        }
        // Скорость броска — по движению мыши за последние ~0.1 с.
        // Если перед отпусканием мышь стояла, бросок нулевой.
        var velocity = CGVector.zero
        if let first = samples.first, let last = samples.last,
           last.time > first.time, event.timestamp - last.time < 0.08 {
            let dt = CGFloat(last.time - first.time)
            velocity = CGVector(dx: (last.point.x - first.point.x) / dt, dy: (last.point.y - first.point.y) / dt)
        }
        // Четыре и больше разворота за секунду — пета потрясли.
        onDragEnded?(velocity, reversals.count >= 4)
        reversals = []
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
}

/// Связывает окно, физику и Dock: таймер, перечитывание геометрии, мышь.
final class PetController {
    private let pixel: CGFloat
    private var sprites: SpriteCache
    private let window: PetWindow
    private let view: PetView
    private let engine = PhysicsEngine()
    private let dockLocator = DockLocator()
    private var world = PetWorld()

    private var timer: Timer?
    private var timerIsFast = false
    private var lastTick: CFTimeInterval = 0
    private var lastDockRead: CFTimeInterval = 0
    private var dockFailures = 0
    private var lastFrameKey = ""
    private var screenObserver: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?
    private var appObserver: NSObjectProtocol?
    private var lastAppTrip: CFTimeInterval = 0
    private var wasMoving = false
    private var lastMouse = NSPoint.zero
    private var lastMouseMove: CFTimeInterval = 0
    private let ledgeScanner = LedgeScanner()
    private var lastLedgeScan: CFTimeInterval = 0
    private var keyMonitor: Any?
    private var keyTimes: [CFTimeInterval] = []
    private var typingUntil: CFTimeInterval = 0
    /// Куда пет в последний раз поставил курсор, пока нёс его.
    private var lastWarp: NSPoint?
    private let bubble = SpeechBubble()
    /// Общий слой частиц (один на приложение, выставляет AppDelegate).
    var effects: EffectsLayer?
    private var prevMotion: PetMotion = .air
    // Игры
    var ball: Ball?
    var critter: Critter?
    var onCritterCaught: (() -> Void)?
    private enum Fetch { case idle, chasing(since: CFTimeInterval), carrying(target: CGFloat, since: CFTimeInterval) }
    private var fetch = Fetch.idle
    private var lastChaseOrder: CFTimeInterval = 0
    private var lastFetchDrop: CFTimeInterval = 0
    private var prevAction: PetAction?
    private var prevX: CGFloat = 0
    private var lastFootX: CGFloat = 0
    private var lastEffect: CFTimeInterval = 0
    private var lastHolidayConfetti: CFTimeInterval = 0
    /// Второй пет-друг: свой цвет и имя, без лишних реакций.
    let isFriend: Bool
    private var lastHungryBubble: CFTimeInterval = 0
    private var lastRomance: CFTimeInterval = 0
    // Нагрузка: с какого момента процессор загружен > 80%, и было ли уже «жарко» в этом эпизоде.
    private var hotSince: CFTimeInterval?
    private var hotReacted = false
    private var hiddenBehind: Int?
    private var pushAccum: CGFloat = 0
    private var lastPushApply: CFTimeInterval = 0
    private var pushedElement: (number: Int, element: AXUIElement)?
    private let surroundings = Surroundings()
    private var lastSurroundingsCheck: CFTimeInterval = 0
    private var lastBattery: Surroundings.Battery?
    private var lastDayPart: Surroundings.DayPart?
    /// Запас сил по лимитам Claude/Codex (выставляет AppDelegate).
    var limitEnergy: PetEnergy = .normal { didSet { updateSurroundings(force: true) } }
    private var nextChatter = CACurrentMediaTime() + .random(in: 60...180)

    /// Для отладки без Accessibility: пет ходит только по полу.
    let requireDock: Bool
    private(set) var isPaused = false
    private(set) var isHidden = false
    private(set) var dockInfo: DockInfo?

    var onFatal: ((String) -> Void)?
    var onClick: ((NSRect) -> Void)?
    var onFilePrompt: (([URL], NSRect) -> Void)?
    var onHover: ((Bool, NSRect) -> Void)?
    var onContextMenu: ((NSEvent, NSView) -> Void)?
    /// Пет начал перемещаться (полёт или перетаскивание) — подсказку надо спрятать.
    var onStartedMoving: (() -> Void)?

    var isMoving: Bool { engine.motion == .air || engine.motion == .dragged || engine.isCarryingCursor }
    /// Курсор над петом оказался потому, что его навёл пользователь, а не потому,
    /// что пет сам подбежал под неподвижную мышь.
    var hoverIsFromUser: Bool {
        noteMouse()
        return CACurrentMediaTime() - lastMouseMove < 1.0
    }

    private func noteMouse() {
        let m = NSEvent.mouseLocation
        if m != lastMouse {
            lastMouse = m
            lastMouseMove = CACurrentMediaTime()
        }
    }

    var frame: NSRect { window.frame }

    init(requireDock: Bool, friend: Bool = false) {
        self.requireDock = requireDock
        self.isFriend = friend
        pixel = Settings.shared.size.pixel
        sprites = SpriteCache(pixel: Settings.shared.size.pixel, hat: Self.hat(friend: friend),
                              color: Self.color(friend: friend))
        let size = Sprites.size(pixel: pixel)
        window = PetWindow(size: size)
        view = PetView(frame: NSRect(origin: .zero, size: size))
        window.contentView = view
        engine.halfWidth = size.width / 2
        engine.height = size.height
        wireView()
    }

    private func wireView() {
        view.onClick = { [weak self] in
            guard let self else { return }
            if self.seekStart != nil { self.foundInHideAndSeek(); return }
            if self.activeReminder != nil { self.dismissReminder(); return }
            if NSEvent.modifierFlags.contains(.shift), Settings.shared.jokesEnabled { self.tellJoke(); return }
            self.onClick?(self.window.frame)
        }
        view.onRightClick = { [weak self] event in
            guard let self else { return }
            self.onContextMenu?(event, self.view)
        }
        view.onHover = { [weak self] inside in
            guard let self else { return }
            self.engine.pointerX = NSEvent.mouseLocation.x
            self.engine.hovered = inside
            self.ensureTimer()
            self.onHover?(inside, self.window.frame)
        }
        view.onFileDropped = { [weak self] urls in self?.feed(files: urls) }
        view.onOptionDrop = { [weak self] urls in
            guard let self else { return }
            guard Settings.shared.filePrompt, let cb = self.onFilePrompt else { self.feed(files: urls); return }
            self.engine.hovered = false
            cb(urls, self.window.frame)
        }
        view.onMouseDown = { [weak self] in
            self?.onStartedMoving?()
        }
        view.onDragBegan = { [weak self] in
            self?.engine.hovered = false
            self?.onStartedMoving?()
            self?.engine.beginDrag()
            self?.ensureTimer()
        }
        view.onDragMoved = { [weak self] origin in
            guard let self else { return }
            self.window.setFrameOrigin(origin)
            self.engine.drag(toX: origin.x + self.window.frame.width / 2, y: origin.y)
            self.render()
        }
        view.jellyCheck = { [weak self] p in
            guard let self, Settings.shared.jellyEnabled, self.jellyTimer == nil else { return false }
            // Края спрайта: крайние три столбца с каждой стороны (лапки и бока).
            let col = (p.x - self.view.inset) / self.pixel
            return col < 3 || col >= CGFloat(Sprites.cols - 3)
        }
        view.onJellyBegan = { [weak self] in self?.beginJelly() }
        view.onJellyMoved = { [weak self] v in self?.moveJelly(v) }
        view.onJellyEnded = { [weak self] in self?.endJelly() }
        view.onDragEnded = { [weak self] v, shaken in
            self?.engine.endDrag(vx: v.dx, vy: v.dy, shaken: shaken)
            self?.ensureTimer()
            if shaken { self?.say("Голова кружится…", duration: 2) }
        }
    }

    // MARK: Жизненный цикл

    func start() {
        refreshScreens()
        refreshDock()
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // Появляется сверху и падает на пол.
        engine.place(x: visible.midX + .random(in: -200...200), y: visible.midY)
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.screensChanged()
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .petSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            self?.settingsChanged()
        }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.appActivated(app)
            }
        }
        applySettings()
        installPointerMonitors()
        darkMode = Self.systemDark
        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in self?.themeChanged() }
        surroundings.onMusicChange = { [weak self] playing in
            guard let self else { return }
            self.engine.musicPlaying = playing
            if playing, Settings.shared.chatterEnabled { self.say(oneOf: Phrases.music) }
        }
        updateSurroundings(force: true)
        render()
        window.orderFrontRegardless()
        lastTick = CACurrentMediaTime()
        ensureTimer(force: true)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        bubble.hide()
        removeAllProps()
        window.orderOut(nil)
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        if let appObserver { NSWorkspace.shared.notificationCenter.removeObserver(appObserver) }
        if let themeObserver { DistributedNotificationCenter.default().removeObserver(themeObserver) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        pointerMonitors.forEach { NSEvent.removeMonitor($0) }
        if let m = duckMonitor { NSEvent.removeMonitor(m); duckMonitor = nil }
        pointerMonitors = []
        keyMonitor = nil
        screenObserver = nil
        settingsObserver = nil
        appObserver = nil
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        engine.paused = paused
    }

    /// Пет радостно подпрыгивает (например, когда из его окна запустили приложение).
    /// Показывает фразу в облачке над петом.
    func say(_ text: String, duration: TimeInterval = 3.5, force: Bool = false) {
        guard !isHidden else { return }
        // %name% в репликах — имя пета из настроек.
        var line = text.replacingOccurrences(of: "%name%", with: isFriend ? "Codex" : Settings.shared.displayName)
        // Caps Lock виден по флагам модификаторов — клавиши не читаются.
        if Settings.shared.capsShout, NSEvent.modifierFlags.contains(.capsLock) { line = line.uppercased() }
        // В тихом режиме облачков нет — только запись в журнал.
        Diagnostics.shared.log("\(isFriend ? "Друг" : "Пет")\(Settings.shared.quietMode ? " (тихо)" : "") говорит: \(line)")
        guard !Settings.shared.quietMode || force else { return }
        // В прятках облачко выдало бы, где пет.
        guard seekStart == nil else { return }
        bubble.show(line, above: window.frame, duration: duration)
    }

    func say(oneOf phrases: [String], duration: TimeInterval = 3.5) {
        if let p = phrases.randomElement() { say(p, duration: duration) }
    }

    // MARK: Прозрачность для кликов и наведение

    private var pointerMonitors: [Any] = []
    private var hoverFromPixels = false
    // Поглаживание: развороты курсора над петом без нажатия.
    private var strokeLastX: CGFloat?
    private var strokeDir: CGFloat = 0
    private var strokeReversals: [CFTimeInterval] = []
    private var lastPetted: CFTimeInterval = 0

    /// Окно пета ловит мышь только над непрозрачными пикселями спрайта: клик по пустому
    /// месту рядом уходит в окно под петом. С зажатой ⌥ клики проходят насквозь целиком —
    /// так можно нажать на то, что пет загородил.
    private func updatePointer() {
        let mouse = NSEvent.mouseLocation
        let frame = window.frame
        let dragging = engine.motion == .dragged
        let option = NSEvent.modifierFlags.contains(.option)
        let local = NSPoint(x: mouse.x - frame.minX, y: mouse.y - frame.minY)
        let overPet = !isHidden && frame.contains(mouse) && view.isOpaquePixel(at: local)
        // Пока кнопка зажата над петом, не отпускаем мышь — иначе сорвётся перетаскивание.
        let holding = NSEvent.pressedMouseButtons != 0 && !window.ignoresMouseEvents
        // С ⌥ клики проходят насквозь, но файл, который тащат над петом, он принимает (⌥ + файл → промпт).
        let fileOver = option && overPet && NSEvent.pressedMouseButtons & 1 != 0
            && (NSPasteboard(name: .drag).types?.contains(.fileURL) ?? false)
        let ignore = !dragging && !holding && !fileOver && (option || !overPet)
        if window.ignoresMouseEvents != ignore { window.ignoresMouseEvents = ignore }
        let hover = overPet && !option && !dragging && NSEvent.pressedMouseButtons == 0
        if hover != hoverFromPixels {
            hoverFromPixels = hover
            view.onHover?(hover)
        }
        if hover && Settings.shared.pettingEnabled {
            trackStroke(x: mouse.x)
        } else {
            strokeLastX = nil
            strokeReversals = []
        }
    }

    /// Три смены направления за 1,5 с над петом — погладили. В отличие от «потрясти»,
    /// кнопка мыши не нажата и пет не перетаскивается.
    private func trackStroke(x: CGFloat) {
        let now = CACurrentMediaTime()
        guard let last = strokeLastX else {
            strokeLastX = x
            return
        }
        let dx = x - last
        guard abs(dx) > 4 else { return }
        let dir: CGFloat = dx > 0 ? 1 : -1
        if strokeDir != 0 && dir != strokeDir { strokeReversals.append(now) }
        strokeDir = dir
        strokeLastX = x
        strokeReversals.removeAll { now - $0 > 1.5 }
        guard strokeReversals.count >= 3, now - lastPetted > 3 else { return }
        lastPetted = now
        strokeReversals = []
        engine.petted()
        burst(.heart, count: 5)
        ensureTimer()
        if !isFriend { PetDiary.shared.add(.pets) }
        Diagnostics.shared.log("Пета погладили")
        if Settings.shared.chatterEnabled, Bool.random() { say(oneOf: Phrases.petted, duration: 1.5) }
    }

    private func installPointerMonitors() {
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.updatePointer() }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .flagsChanged], handler: handler) {
            pointerMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .flagsChanged], handler: { e in handler(e); return e }) {
            pointerMonitors.append(l)
        }
    }

    /// Строки для окна «Диагностика».
    var diagnosticRows: [(String, String)] {
        let support: String
        switch engine.ledge?.kind {
        case .dock?: support = "Dock"
        case .windowTop?: support = "верх окна"
        case .row?: support = "строка списка"
        case nil: support = "пол"
        }
        var rows = [("Пет сейчас", "\(engine.motion)\(engine.action.map { " · \($0)" } ?? ""), стоит на: \(support), x \(Int(engine.x)) y \(Int(engine.y))")]
        if let d = dockInfo {
            rows.append(("Dock", "\(d.orientation.rawValue), \(d.isOnScreen ? "виден" : "спрятан"), иконок: \(d.icons.count)"))
        } else {
            rows.append(("Dock", "не найден"))
        }
        let tops = world.platforms.filter { $0.kind == .windowTop }.count
        let rowsCount = world.platforms.filter { $0.kind == .row }.count
        rows.append(("Окна и строки", "окон: \(world.windows.count), верхних краёв: \(tops), строк списков: \(rowsCount)"))
        rows.append(("Клики по пету", window.ignoresMouseEvents ? "проходят насквозь" : "ловит пет"))
        return rows
    }

    // MARK: Все предметы пета

    /// Прячет или снова показывает всё, что пет разложил вокруг: башню, записку, находку,
    /// каракули, луну, яйцо, цветок, листья, улитку, дракончика. Пока пет скрыт, таймер
    /// стоит, поэтому их нельзя оставлять на «обновление в тике».
    private func setPropsVisible(_ visible: Bool) {
        var props: [Prop] = [tower, morningNote, treasure?.prop, moon, egg].compactMap { $0 }
        props += doodles.map(\.prop)
        for p in props { visible ? p.show() : p.remove() }
        snail?.setVisible(visible)
        dragon?.setVisible(visible)
        flower?.setVisible(visible)
        seasons?.setVisible(visible)
        if !visible {
            // Указку и костёр не прячем, а гасим: они зависят от того, что вы делаете сейчас.
            laserDot?.remove()
            laserDot = nil
            if campfire != nil { putOutCampfire(welcome: false) }
        }
    }

    /// Убирает все предметы насовсем (пет уходит в menu bar или пересоздаётся).
    private func removeAllProps() {
        setPropsVisible(false)
        doodleTimer?.invalidate()
        doodleTimer = nil
        doodles = []
        tankBlinkTimer?.invalidate()
        tankBlinkTimer = nil
        seasons?.clear()
        seasons = nil
        tower = nil
        morningNote = nil
        treasure = nil
        moon = nil
        egg = nil
        snail = nil
        dragon = nil
        flower = nil
    }

    // MARK: Окна и экран

    private var dragPasteboardCount = NSPasteboard(name: .drag).changeCount
    private var fileDragActive = false
    private var lastScreenIndex: Int?

    /// Стоит на верхнем крае окна — каждый кадр уточняем рамку этого окна по номеру,
    /// чтобы пет плавно ехал, пока окно тащат (полное сканирование — раз в 0,5 с).
    private func trackRiddenWindow() {
        guard let l = engine.ledge, l.kind == .windowTop, l.windowID != 0,
              let f = LedgeScanner.frame(ofWindow: l.windowID) else { return }
        let updated = Ledge(kind: .windowTop, minX: f.minX + 4, maxX: f.maxX - 4, y: f.maxY, windowID: l.windowID)
        if let i = world.platforms.firstIndex(where: { $0.kind == .windowTop && $0.windowID == l.windowID }) {
            world.platforms[i] = updated
        } else {
            world.platforms.append(updated)
        }
    }

    /// Пользователь тащит файл — пет бежит за курсором.
    /// Видно только, что идёт перетаскивание файла, а не какого.
    private func chaseDraggedFile(now: CFTimeInterval) {
        guard engine.interactive, canChase else { return }
        let pb = NSPasteboard(name: .drag)
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        if pb.changeCount != dragPasteboardCount {
            dragPasteboardCount = pb.changeCount
            fileDragActive = pressed && (pb.types?.contains(.fileURL) ?? false)
        }
        if !pressed { fileDragActive = false }
        guard fileDragActive, now - lastChaseOrder > 0.5 else { return }
        lastChaseOrder = now
        if engine.runTo(x: NSEvent.mouseLocation.x, world: world) { ensureTimer() }
    }

    /// Перешёл на другой монитор — иногда комментирует.
    private func noticeScreenChange() {
        let index = world.screens.firstIndex { engine.x >= $0.minX && engine.x < $0.maxX }
        defer { lastScreenIndex = index }
        guard world.screens.count > 1, let index, let prev = lastScreenIndex, prev != index,
              engine.motion != .dragged, Settings.shared.chatterEnabled else { return }
        say(["Тут тоже неплохо!", "Новый экран!", "Переехал!"].randomElement()!, duration: 2)
    }

    // MARK: Игры: мячик и гости

    private var head: CGPoint { CGPoint(x: engine.x, y: engine.y + CGFloat(Sprites.rows - 4) * pixel) }
    private var canChase: Bool {
        !isHidden && !isPaused && engine.motion != .air && engine.motion != .dragged && !engine.hovered
            && engine.action != .typing && engine.action != .carry && engine.action != .hang
    }

    /// Апорт: бежит к брошенному мячику, берёт в лапки, несёт к курсору и отпускает.
    private func updateFetch(now: CFTimeInterval) {
        guard let b = ball else { fetch = .idle; return }
        switch fetch {
        case .idle:
            if !b.isHeld, b.lastUserThrow > lastFetchDrop, now - b.lastUserThrow < 20, canChase {
                fetch = .chasing(since: now)
            }
        case .chasing(let since):
            if now - since > 20 { fetch = .idle; lastFetchDrop = now; return }
            let dx = b.position.x - engine.x
            if abs(dx) < 22 && b.position.y - engine.y < 30 && b.isResting && canChase {
                let target = NSEvent.mouseLocation.x
                fetch = .carrying(target: target, since: now)
                b.hold(at: head)
                engine.runTo(x: target, world: world)
                ensureTimer()
            } else if canChase, now - lastChaseOrder > 0.5 {
                lastChaseOrder = now
                if engine.runTo(x: b.position.x, world: world) { ensureTimer() }
            }
        case .carrying(let target, let since):
            b.hold(at: CGPoint(x: engine.x, y: head.y))
            let arrived = engine.motion != .walking && abs(engine.x - target) < 40
            if arrived || now - since > 10 || engine.motion == .dragged {
                b.throwWith(CGVector(dx: (engine.facingRight ? 1 : -1) * 120, dy: 300), byUser: false)
                lastFetchDrop = now
                fetch = .idle
                PetDiary.shared.add(.balls)
                engine.celebrate()
                ensureTimer()
            }
        }
    }

    /// Гонится за гостем; догнал — гость исчезает с искрами.
    private func updateCritterChase(now: CFTimeInterval) {
        guard let c = critter, canChase || engine.motion == .air else { return }
        let dx = c.position.x - engine.x
        let caught: Bool
        switch c.kind {
        case .mouse, .blackCat: caught = abs(dx) < 26 && abs(c.position.y - engine.y) < 30
        case .butterfly: caught = abs(dx) < 30 && abs(c.position.y - head.y) < 34
        }
        if caught {
            burst(.sparkle, count: 10)
            PetDiary.shared.add(.critters)
            if Settings.shared.chatterEnabled {
                say(c.kind == .mouse ? "Поймал мышку!" : (c.kind == .blackCat ? "Чёрная кошка? Не боюсь!" : "Поймал бабочку!"), duration: 2)
            }
            onCritterCaught?()
            return
        }
        guard canChase, now - lastChaseOrder > 0.6 else { return }
        lastChaseOrder = now
        // Под бабочкой — подпрыгивает за ней.
        if c.kind == .butterfly, abs(dx) < 36, engine.motion != .air {
            engine.celebrate()
        } else {
            engine.runTo(x: c.position.x, world: world)
        }
        ensureTimer()
    }

    // MARK: Эффекты

    /// Частицы вокруг пета (пыль, конфетти…), если эффекты включены.
    func burst(_ kind: EffectsLayer.Kind, count: Int) {
        guard Settings.shared.effectsEnabled, !isHidden else { return }
        let head = CGPoint(x: engine.x, y: engine.y + CGFloat(Sprites.rows - 4) * pixel)
        effects?.emit(kind, at: kind == .dust ? CGPoint(x: engine.x, y: engine.y) : head, count: count, pixel: pixel)
    }

    func flashScreen() {
        guard Settings.shared.effectsEnabled else { return }
        effects?.flash()
    }

    /// Счётчики дневника: прыжки, пройденный путь, сон, обнимашки.
    private func recordDiary(dt: Double) {
        guard !isFriend else { return }
        let diary = PetDiary.shared
        if prevMotion == .air && engine.motion == .landing { diary.add(.jumps) }
        if engine.motion == .walking { diary.add(.walked, Double(abs(engine.x - prevX))) }
        if engine.motion == .action && engine.action == .sleep { diary.add(.sleepSeconds, dt) }
        if engine.action == .hug && prevAction != .hug { diary.add(.hugs) }
        prevX = engine.x
        prevAction = engine.action
    }

    private func emitEffects(now: CFTimeInterval) {
        defer { prevMotion = engine.motion }
        guard let fx = effects, !isHidden else { return }
        let s = Settings.shared
        let feet = CGPoint(x: engine.x, y: engine.y)
        let head = CGPoint(x: engine.x, y: engine.y + CGFloat(Sprites.rows - 4) * pixel)

        // Звук прыжка: оттолкнулся от опоры вверх.
        if !isFriend, prevMotion != .air, prevMotion != .dragged, engine.motion == .air, engine.vy > 0 {
            Sound.shared.play(.jump)
        }
        if s.effectsEnabled {
            if prevMotion == .air && engine.motion == .landing {
                fx.emit(.dust, at: feet, count: 6, pixel: pixel)
            }
            if engine.motion == .air && prevMotion != .air && engine.frame == .cheer {
                fx.emit(.sparkle, at: head, count: 8, pixel: pixel)
            }
            // Дым от сигареты — от кончика у рта (кадр затяжки) или у опущенной лапки.
            if engine.motion == .action, engine.action == .smoke, now - lastSmokePuff > 0.7 {
                lastSmokePuff = now
                let dir: CGFloat = engine.facingRight ? 1 : -1
                let up: CGFloat = engine.frame == .smoke1 ? 5.5 : 2.5
                fx.emit(.smoke, at: CGPoint(x: engine.x + dir * 7.5 * pixel, y: engine.y + up * pixel), pixel: pixel)
            }
            if engine.motion == .action, let a = engine.action {
                let every: Double? = a == .hug ? 0.6 : (a == .dance ? 0.5 : (a == .eat ? 0.25 : nil))
                if let every, now - lastEffect > every {
                    lastEffect = now
                    switch a {
                    case .hug: fx.emit(.heart, at: head, pixel: pixel)
                    case .dance: fx.emit(.note, at: head, pixel: pixel)
                    default:
                        let mouth = CGPoint(x: engine.x + (engine.facingRight ? 1 : -1) * 6 * pixel, y: engine.y + 6 * pixel)
                        fx.emit(.crumb, at: mouth, count: 2, pixel: pixel)
                    }
                }
            }
        }
        // Пиксельные следы на ходу.
        if s.trailsEnabled, engine.motion == .walking, abs(engine.x - lastFootX) > 4 * pixel {
            lastFootX = engine.x
            let dark = (NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)).withAlphaComponent(0.35)
            fx.emit(.footprint, at: CGPoint(x: engine.x, y: engine.y + 1), color: dark, pixel: pixel)
        }
        // В праздник время от времени — конфетти.
        if s.effectsEnabled, s.festive, Appearance.isFestive(Appearance.holiday(birthday: s.birthday)),
           now - lastHolidayConfetti > 180, engine.motion == .idle {
            lastHolidayConfetti = now
            fx.emit(.confetti, at: head, count: 30, pixel: pixel)
        }
    }

    /// Погода для наряда «Авто» (выставляет AppDelegate).
    var weather: WeatherKind? { didSet { refreshLook() } }

    /// Пересобирает спрайты, если изменились шляпка, цвет или аксессуар
    /// (настройки, праздник, сезон, погода).
    private func refreshLook() {
        let s = Settings.shared
        var look = Appearance.resolve(hat: Self.hat(friend: isFriend), accessory: isFriend ? .none : s.accessory,
                                      festive: s.festive, birthday: s.birthday, weather: weather,
                                      isNight: engine.isNight)
        // Модель сессии: на Opus — очки умника, если аксессуар не выбран пользователем.
        if modelFamily == "opus", !isFriend, s.modelStyle, s.accessory == .none || s.accessory == .auto,
           look.accessory == .none { look.accessory = .glasses }
        // В наушниках — свои наушники, если пользователь не выбрал другую шляпку.
        if headphonesOn && look.hat == .none && !isFriend { look.hat = .headphones }
        wearingScarf = look.accessory == .scarf
        let color = Self.color(friend: isFriend)
        let extras = currentExtras()
        guard look.hat != sprites.hat || color != sprites.color || look.accessory != sprites.accessory
                || extras != sprites.extras else { return }
        sprites = SpriteCache(pixel: pixel, hat: look.hat, color: color, accessory: look.accessory, extras: extras)
        lastFrameKey = ""
        render()
    }

    /// Дополнения спрайта по текущему состоянию.
    private func currentExtras() -> SpriteExtras {
        var e = SpriteExtras()
        e.flame = !isFriend && Settings.shared.streakFlame && PetProgress.shared.streak >= 2
        e.badge = !isFriend && Settings.shared.showSessions ? sessionCount : 0
        e.dream = currentDream
        e.evolution = isFriend ? 0 : Settings.shared.effectiveEvolution
        e.pajama = darkMode && Settings.shared.darkPajamas
        if !isFriend, Settings.shared.contextTank, let fill = contextFill {
            e.tank = max(0, min(4, Int((fill * 4).rounded())))
            e.tankBlink = fill >= 0.85 && tankBlinkOn
        }
        if !isFriend, Settings.shared.paperStack, editsThisTurn >= 3 { e.papers = min(9, editsThisTurn / 2 + 1) }
        return e
    }

    /// Сейчас снится (nil — обычная «z»).
    private var currentDream: DreamIcon?
    private var lastDreamChange: CFTimeInterval = 0

    /// Во сне раз в 6 с: с вероятностью 50% показываем иконку дня вместо «z».
    private func updateDream(now: CFTimeInterval) {
        let sleeping = engine.motion == .action && engine.action == .sleep
        var next = currentDream
        if !sleeping || !Settings.shared.dreams || isFriend {
            next = nil
        } else if now - lastDreamChange > 6 {
            lastDreamChange = now
            next = Bool.random() ? PetDiary.shared.dreamIcon : nil
            if let d = next, d != currentDream { Diagnostics.shared.log("Пету снится: \(d.rawValue)") }
        }
        if next != currentDream {
            currentDream = next
            refreshLook()
        }
    }

    /// Активных сессий Claude/Codex (выставляет AppDelegate).
    var sessionCount = 0 {
        didSet { if sessionCount != oldValue { refreshLook() } }
    }

    /// Друг носит тёмный «кодексовский» цвет и без шляпки.
    private static func color(friend: Bool) -> PetColor {
        guard friend else { return Settings.shared.color }
        return Settings.shared.color == .midnight ? .gray : .midnight
    }

    private static func hat(friend: Bool) -> PetHat {
        friend ? .none : Settings.shared.hat
    }

    /// Покормить: печенька из меню или брошенный на пета файл.
    func feed() {
        if !isFriend {
            PetProgress.shared.feed()
            PetDiary.shared.add(.meals)
        }
        engine.eat()
        ensureTimer()
        say(oneOf: Phrases.fed, duration: 2)
        updateSurroundings(force: true)
    }

    /// Вкусы в еде: реакция зависит только от расширения файла.
    private static let lovedFood: Set<String> = ["swift", "md", "markdown", "txt", "json", "py", "c", "h"]
    private static let dryFood: Set<String> = ["pdf", "docx", "doc", "xlsx", "pptx", "pages", "numbers", "key"]
    private static let heavyFood: Set<String> = ["zip", "dmg", "iso", "pkg", "tar", "gz", "rar", "7z", "xip"]

    func feed(files: [URL]) {
        let ext = files.first?.pathExtension.lowercased() ?? ""
        guard Settings.shared.foodTastes, !ext.isEmpty else { feed(); return }
        if !isFriend {
            PetProgress.shared.feed()
            PetDiary.shared.add(.meals)
        }
        Diagnostics.shared.log("Еда: файл .\(ext)")
        engine.hovered = false // курсор с файлом над петом — иначе он «обнимает» вместо реакции
        if Self.lovedFood.contains(ext) {
            engine.eat()
            burst(.heart, count: 5)
            say(oneOf: Phrases.lovedFood, duration: 2.5)
        } else if Self.dryFood.contains(ext) {
            engine.perform(.sulk, duration: 1.5)
            say(oneOf: Phrases.dryFood, duration: 2.5)
        } else if Self.heavyFood.contains(ext) {
            engine.perform(.dizzy, duration: 2)
            say(oneOf: Phrases.heavyFood, duration: 2.5)
        } else {
            engine.eat()
            say(oneOf: Phrases.fed, duration: 2)
        }
        ensureTimer()
        updateSurroundings(force: true)
    }

    var isCalm: Bool { !isMoving && !isHidden && engine.motion != .walking }

    // MARK: Реакции на систему

    private var lastClipboardReaction: CFTimeInterval = 0

    /// Скриншот: позирует, искры только вокруг пета (вспышка на весь экран испортила бы снимок).
    private var lastScreenshotReaction: CFTimeInterval = 0

    func noticeScreenshot() {
        let now = CACurrentMediaTime()
        guard !isHidden, now - lastScreenshotReaction > 5 else { return }
        lastScreenshotReaction = now
        engine.celebrate()
        burst(.sparkle, count: 10)
        ensureTimer()
        PetDiary.shared.add(.screenshots)
        if Settings.shared.chatterEnabled { say(oneOf: Phrases.screenshot, duration: 2) }
    }

    func noticeClipboard() {
        let now = CACurrentMediaTime()
        guard !isHidden, now - lastClipboardReaction > 10 else { return }
        lastClipboardReaction = now
        engine.perform(.hold, duration: 1.2)
        ensureTimer()
        if Settings.shared.chatterEnabled, Bool.random() { say(oneOf: Phrases.clipboard, duration: 1.5) }
    }

    func noticeNetwork(_ up: Bool) {
        guard !isHidden else { return }
        if up {
            engine.celebrate()
            burst(.sparkle, count: 6)
        } else {
            engine.perform(.sulk, duration: 3)
        }
        ensureTimer()
        say(oneOf: up ? Phrases.online : Phrases.offline, duration: 3)
    }

    func noticeWake() {
        guard !isHidden else { return }
        engine.perform(.stretch, duration: 1.4)
        ensureTimer()
        say(oneOf: Phrases.wake, duration: 3)
    }

    /// Долго работаете без перерыва — зевает, потягивается и зовёт размяться.
    // MARK: «Claude ждёт тебя»

    private var lastWaitBubble: CFTimeInterval = 0
    private var inputWaitStarted: CFTimeInterval?

    /// Ожидания из хуков: на запрос разрешения пет стучит, пока его не снимут;
    /// на ожидание ответа — стучит 15 с, потом раз в 5 минут напоминает облачком.
    func updateWaiting(_ waits: [WaitingWatcher.Wait]) {
        let now = CACurrentMediaTime()
        let permission = waits.first { $0.kind == .permission }
        let input = waits.first { $0.kind == .input }
        if input != nil { if inputWaitStarted == nil { inputWaitStarted = now } } else { inputWaitStarted = nil }
        let knockForInput = inputWaitStarted.map { now - $0 < 15 } ?? false
        engine.waitingAlert = Settings.shared.waitingAlerts && (permission != nil || knockForInput)
        ensureTimer()
        guard Settings.shared.waitingAlerts, let w = permission ?? input else { return }
        let every: CFTimeInterval = w.kind == .permission ? 20 : 300
        guard now - lastWaitBubble > every || waits.count != lastWaitCount else { return }
        lastWaitBubble = now
        lastWaitCount = waits.count
        let pool = w.kind == .permission ? Phrases.waitingPermission : Phrases.waitingInput
        if let line = pool.randomElement() {
            say(line.replacingOccurrences(of: "%agent%", with: w.agent).replacingOccurrences(of: "%project%", with: w.project), duration: 4)
        }
    }

    private var lastWaitCount = 0

    /// Мини-игра: бежать к точке x по своей опоре.
    func chase(x: CGFloat) {
        if engine.runTo(x: x, world: world) { ensureTimer() }
    }

    /// Где стоят кроватка и миска домика.
    func setHome(bedX: CGFloat?, bowlX: CGFloat?) {
        engine.bedX = bedX
        engine.bowlX = bowlX
    }

    func setFocusing(_ on: Bool) {
        engine.focusing = on
        ensureTimer()
    }

    func callForBreak() {
        guard !isHidden else { return }
        // Перерыв — повод для перекура (если они включены и лимит на день не выбран).
        if Settings.shared.smokeBreaks, PetDiary.shared.today(.smokes) < Double(Habits.maxSmokesPerDay), smoke() {
            onSmokeBreak?()
            ensureTimer()
            say(oneOf: Phrases.breakTime, duration: 5)
            return
        }
        engine.perform(.stretch, duration: 1.6)
        ensureTimer()
        say(oneOf: Phrases.breakTime, duration: 5)
    }

    func noticeCameraOff() {
        guard !isHidden else { return }
        say(oneOf: Phrases.cameraOff, duration: 2.5)
    }

    /// Появилось уведомление: бежит в его сторону и смотрит.
    func noticeNotification(_ banner: CGRect) {
        guard engine.interactive, !isPaused, !isHidden else { return }
        if engine.noticeAbove(x: banner.midX) { ensureTimer() }
        if Settings.shared.chatterEnabled { say(oneOf: Phrases.notification, duration: 2.5) }
    }

    /// Что-то удалили в Корзину: бежит к ней в Dock и запрыгивает.
    /// Новый файл в «Загрузках»: пет тащит коробку через экран.
    func noticeDownload() {
        guard engine.interactive, Settings.shared.downloadsReaction, !isPaused, !isHidden else { return }
        engine.perform(.box, duration: 4)
        ensureTimer()
        if !isFriend { PetDiary.shared.add(.downloads) }
        if Settings.shared.chatterEnabled { say(oneOf: Phrases.download, duration: 2.5) }
    }

    /// Подключили флешку или диск — приезжает верхом на ней от края экрана; извлекли — машет вслед.
    func noticeVolume(_ mounted: Bool) {
        guard Settings.shared.volumesReaction, !isPaused, !isHidden, !isFriend,
              let screen = world.screens.first(where: { engine.x >= $0.minX && engine.x < $0.maxX }) else { return }
        let drive = Prop(image: PropArt.flashDrive(pixel: max(2, pixel * 0.6)), at: CGPoint(x: engine.x, y: engine.y))
        if mounted {
            let fromLeft = engine.x > screen.midX
            let from = fromLeft ? screen.minX + engine.halfWidth : screen.maxX - engine.halfWidth
            let to = min(max(engine.x, screen.minX + 80), screen.maxX - 80)
            guard engine.driveIn(fromX: from, toX: to, duration: 2.5) else { drive.remove(); return }
            PetDiary.shared.add(.volumes)
            // Флешка едет под лапками, пока длится въезд.
            let t0 = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] t in
                guard let self, CACurrentMediaTime() - t0 < 2.6, self.engine.action == .driveIn else {
                    t.invalidate()
                    drive.remove()
                    return
                }
                drive.move(to: CGPoint(x: self.engine.x, y: self.engine.y))
            }
            RunLoop.main.add(timer, forMode: .common)
            say(oneOf: Phrases.volumeIn, duration: 3)
        } else {
            // Флешка уезжает к ближнему краю, пет машет вслед.
            let toRight = engine.x > screen.midX
            let target = toRight ? screen.maxX + 40 : screen.minX - 40
            let start = engine.x + (toRight ? 30 : -30)
            let t0 = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { t in
                let k = min(1, (CACurrentMediaTime() - t0) / 2)
                drive.move(to: CGPoint(x: start + (target - start) * CGFloat(k), y: screen.minY))
                if k >= 1 { t.invalidate(); drive.remove() }
            }
            RunLoop.main.add(timer, forMode: .common)
            engine.perform(.waveBye, duration: 2.5)
            say(oneOf: Phrases.volumeOut, duration: 3)
        }
        ensureTimer()
    }

    func noticeTrash() {
        guard engine.interactive, !isPaused, !isHidden else { return }
        refreshDock()
        if let trash = dockInfo?.icons.first(where: \.isTrash), dockInfo?.isOnScreen == true,
           engine.goToDockIcon(x: trash.frame.midX, world: world) {
            ensureTimer()
        }
        if Settings.shared.chatterEnabled { say(oneOf: Phrases.trash, duration: 2.5) }
    }

    func setAgentWorking(_ working: Bool) {
        engine.agentWorking = working
        if working {
            if workingSince == nil { workingSince = CACurrentMediaTime() }
        } else {
            workingSince = nil
            collapseTower()
        }
        updateTower()
    }

    // MARK: Башня из кубиков

    /// С какого момента агент работает без перерыва.
    private var workingSince: CFTimeInterval?
    private var tower: Prop?
    private var towerBlocks = 0

    /// Агент работает дольше 10 минут — по кубику в минуту, не выше 12.
    private func updateTower() {
        guard !isFriend, Settings.shared.towerEnabled, !isHidden, let since = workingSince else {
            if tower != nil && !Settings.shared.towerEnabled { collapseTower() }
            return
        }
        let minutes = Int((CACurrentMediaTime() - since) / 60)
        guard minutes >= 10 else { return }
        let blocks = min(12, minutes - 9)
        guard blocks != towerBlocks else { return }
        let img = PropArt.tower(blocks, pixel: pixel * 0.75)
        if let t = tower {
            t.setImage(img)
        } else {
            let side: CGFloat = engine.facingRight ? 1 : -1
            var x = engine.x + side * (engine.halfWidth + 14)
            if let s = world.screens.first(where: { $0.contains(CGPoint(x: engine.x, y: engine.y + 1)) }) {
                x = min(max(x, s.minX + 20), s.maxX - 20)
            }
            tower = Prop(image: img, at: CGPoint(x: x, y: engine.y))
            Diagnostics.shared.log("Башня: агент работает \(minutes) мин")
            say(oneOf: Phrases.towerStart, duration: 3)
        }
        towerBlocks = blocks
        engine.perform(.raise, duration: 1)
        ensureTimer()
    }

    /// Ответ готов (или работа прервалась) — башня рассыпается в конфетти.
    private func collapseTower() {
        guard let t = tower else { return }
        let top = CGPoint(x: t.frame.midX, y: t.frame.maxY)
        if Settings.shared.effectsEnabled { effects?.emit(.confetti, at: top, count: 20 + towerBlocks * 4, pixel: pixel) }
        Diagnostics.shared.log("Башня рассыпалась: \(towerBlocks) куб.")
        if !isFriend { PetDiary.shared.add(.towers) }
        t.remove()
        tower = nil
        towerBlocks = 0
        say(oneOf: Phrases.towerFall, duration: 3)
    }

    func agentStarted() {
        engine.startThinking()
        ensureTimer()
    }

    func agentFinished(_ name: String) {
        Sound.shared.play(.done)
        engine.celebrate()
        ensureTimer()
        say(Phrases.done.randomElement().map { name == "Claude" ? $0 : "\(name): готово!" } ?? "Готово!")
    }

    /// Claude сжал контекст — пет «всё забыл».
    func agentForgot() {
        engine.perform(.forgot, duration: 3)
        ensureTimer()
        say(oneOf: Phrases.forgot, duration: 3)
    }

    func agentError() {
        Sound.shared.play(.error)
        engine.facepalm()
        ensureTimer()
        say(oneOf: Phrases.error, duration: 2.5)
    }

    func hideBubble() {
        bubble.hide()
    }

    func celebrate() {
        engine.celebrate()
        ensureTimer()
    }

    /// Временное скрытие по системным причинам (видеозвонок, полный экран), отдельно от «Скрыть пета».
    private var autoHideReasons = Set<String>()
    private var userHidden = false

    func setAutoHidden(_ reason: String, _ hide: Bool) {
        if hide { autoHideReasons.insert(reason) } else { autoHideReasons.remove(reason) }
        applyVisibility()
    }

    func setHidden(_ hidden: Bool) {
        userHidden = hidden
        applyVisibility()
    }

    private func applyVisibility() {
        let hidden = userHidden || !autoHideReasons.isEmpty
        guard hidden != isHidden else { return }
        isHidden = hidden
        if hidden {
            setPropsVisible(false)
            timer?.invalidate()
            timer = nil
            bubble.hide()
            window.orderOut(nil)
        } else {
            window.orderFrontRegardless()
            setPropsVisible(true)
            lastTick = CACurrentMediaTime()
            ensureTimer(force: true)
        }
    }

    // MARK: Таймер: 60 fps в движении, 8 fps в покое (моргание и решения)

    private func ensureTimer(force: Bool = false) {
        guard !isHidden else { return }
        let fast = engine.wantsHighFrameRate || laserDot != nil
        if !force, timer != nil, fast == timerIsFast { return }
        timer?.invalidate()
        let t = Timer(timeInterval: fast ? 1.0 / 60.0 : 1.0 / 8.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        t.tolerance = fast ? 0.002 : 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
        timerIsFast = fast
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.05)
        lastTick = now

        // Dock перечитываем чаще, когда пет на нём или собирается прыгнуть.
        let interval: CFTimeInterval = engine.isHeadingToShelf ? 1.0 : 4.0
        if now - lastDockRead > interval { refreshDock() }

        // Окна и строки приложений — только в режиме взаимодействия; когда пет
        // стоит на них, чаще, чтобы успевать за прокруткой и перемещением окон.
        if engine.interactive {
            let scanInterval: CFTimeInterval = engine.onPlatform ? 0.5 : 2.0
            if now - lastLedgeScan > scanInterval {
                lastLedgeScan = now
                ledgeScanner.scan { [weak self] ledges, windows in
                    guard let self, self.engine.interactive else { return }
                    self.world.platforms = ledges + (self.caretLedge.map { [$0] } ?? [])
                    self.world.windows = windows
                }
            }
        }

        noteMouse()
        let mouse = NSEvent.mouseLocation
        if engine.hovered { engine.pointerX = mouse.x }
        engine.cursor = engine.interactive ? mouse : nil
        engine.typingActive = Settings.shared.typingEnabled && now < typingUntil
        engine.step(dt: dt, world: world)
        updateCarriedCursor()
        updatePointer()
        updateWindowTricks(now: now)
        trackRiddenWindow()
        chaseDraggedFile(now: now)
        noticeScreenChange()
        updateLaser(now: now)
        updateTreasure(now: now)
        updateSnail(dt: dt)
        updateDragon(dt: dt)
        noticeYawn()
        checkPhotoOfDay()
        // Пузырь жвачки лопнул — частицы и счётчик.
        if engine.action == .gum, engine.frame == .gumSplat, prevFrameForGum != .gumSplat {
            burst(.crumb, count: 3)
            if !isFriend { PetDiary.shared.add(.gum) }
            Diagnostics.shared.log("Пузырь жвачки лопнул")
        }
        prevFrameForGum = engine.frame
        if engine.takeWrap() {
            burst(.sparkle, count: 6)
            if !isFriend { PetDiary.shared.add(.wraps) }
            Diagnostics.shared.log("Пакман: вышел с другой стороны экрана")
        }
        updateCaret(now: now)
        updateSeasons(now: now)
        updateMoon(now: now)
        if engine.takeFishResult() { fishCaught() }
        // Только что сел на краю Dock — может, порыбачить?
        let sittingOnDock = engine.motion == .sitting && engine.onShelf
        if sittingOnDock && !wasSittingOnDock && !isFriend { checkFishing() }
        wasSittingOnDock = sittingOnDock
        updateFetch(now: now)
        updateCritterChase(now: now)
        recordDiary(dt: dt)
        updateDream(now: now)
        emitEffects(now: now)
        render()
        ensureTimer()
        if bubble.isVisible { bubble.reposition(above: window.frame) }

        if now - lastSurroundingsCheck > 5 { updateSurroundings(force: false) }

        // Изредка болтает сам с собой, когда ничем не занят.
        if now > nextChatter {
            nextChatter = now + .random(in: 120...300)
            if Settings.shared.chatterEnabled, engine.motion == .idle, !engine.hovered, !bubble.isVisible {
                // Половина реплик — от характера дня.
                // Свои фразы из настроек — в трети случаев, дальше характер дня и обычные.
                let custom = Settings.shared.customPhraseList
                if !custom.isEmpty, Int.random(in: 0..<3) == 0 {
                    say(oneOf: custom)
                } else if let p = engine.personality, Bool.random() {
                    say(oneOf: p.phrases)
                } else {
                    say(oneOf: Phrases.idle)
                }
            }
        }
        // Романтик изредка пускает сердечки.
        if engine.personality == .romantic, engine.motion == .idle, now - lastRomance > 30 {
            lastRomance = now
            burst(.heart, count: 3)
        }

        let moving = isMoving
        if moving && !wasMoving { onStartedMoving?() }
        wasMoving = moving
    }

    private func settingsChanged() {
        applySettings()
        refreshLook()
    }

    private func applySettings() {
        let s = Settings.shared
        engine.interactive = s.interactionsEnabled
        engine.allowCarry = s.carryCursor
        engine.quiet = s.quietMode
        if s.quietMode { bubble.hide() }
        engine.allowPush = s.pushWindows
        engine.pacman = s.pacmanWrap
        engine.allowGum = s.gumBubble
        if !s.interactionsEnabled {
            engine.cursor = nil
            world.platforms = []
            world.windows = []
        }
        // Глобальный монитор клавиатуры работает при доступе Accessibility.
        // Пет узнаёт только факт нажатия, сами клавиши не читаются и не сохраняются;
        // в полях паролей macOS вообще не присылает такие события.
        if s.typingEnabled && keyMonitor == nil {
            keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if !event.isARepeat { self?.keyPressed() }
            }
        } else if !s.typingEnabled, let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
            typingUntil = 0
        }
    }

    /// Три нажатия за 2 секунды — «печатает»; через 2,5 с тишины перестаёт.
    private func keyPressed() {
        let now = CACurrentMediaTime()
        keyTimes.append(now)
        keyTimes.removeAll { now - $0 > 2 }
        engine.keyPulse &+= 1
        if keyTimes.count >= 3 { typingUntil = now + 2.5 }
    }

    /// Время суток, батарея и лимиты → настроение пета; реплики при переменах.
    private func updateSurroundings(force: Bool) {
        lastSurroundingsCheck = CACurrentMediaTime()
        let chatter = Settings.shared.chatterEnabled && !force
        let part = surroundings.dayPart
        engine.isNight = part == .night
        engine.isMorning = part == .morning
        if let prev = lastDayPart, prev != part, chatter {
            if part == .night { say(oneOf: Phrases.night) }
            if part == .morning { say(oneOf: Phrases.morning) }
        }
        lastDayPart = part
        refreshLook()
        aprilFools = Appearance.easterEgg == .aprilFools

        var batteryEnergy = PetEnergy.normal
        if let b = surroundings.battery {
            if b.percent < 15 && !b.charging { batteryEnergy = .tired }
            if let prev = lastBattery {
                if b.charging && !prev.charging {
                    engine.celebrate()
                    if Settings.shared.chatterEnabled { say(oneOf: Phrases.charging) }
                } else if !b.charging && b.percent < 15 && (prev.percent >= 15 || prev.charging), Settings.shared.chatterEnabled {
                    say(oneOf: Phrases.lowBattery)
                }
            }
            lastBattery = b
        }
        if !isFriend && Settings.shared.loadReactions { checkLoad() }
        if !isFriend { checkUptime() }
        if !isFriend { checkMorningNote() }
        if !isFriend { checkDoodle() }
        checkHabits()
        checkMonday()
        checkCold()
        checkCampfire()
        updateFlower()
        updateEgg()
        checkAudio()
        // День рождения пета: годовщина установки — торт и конфетти, раз в год.
        if !isFriend, Settings.shared.festive, let years = PetProgress.shared.birthdayToCelebrate() {
            Diagnostics.shared.log("День рождения пета: \(years)")
            engine.celebrate()
            burst(.confetti, count: 50)
            if let line = Phrases.petBirthday.randomElement() { say(String(format: line, years), duration: 6) }
        }
        // Характер дня: при смене дня — новый, и утреннее облачко.
        if !isFriend {
            let today = Personality.today()
            if engine.personality != today?.personality {
                engine.personality = today?.personality
                if let t = today, t.fresh { say(t.personality.announcement, duration: 5) }
            }
        }

        // Голод: грустит, а совсем голодный — устаёт. Изредка просит есть.
        let hunger = PetProgress.shared.hunger
        engine.hungry = hunger == .hungry || hunger == .starving
        let hungerEnergy: PetEnergy = hunger == .starving ? .tired : .normal
        let now = CACurrentMediaTime()
        if engine.hungry, !isFriend, chatter, now - lastHungryBubble > .random(in: 480...900) {
            lastHungryBubble = now
            say(oneOf: Phrases.hungry)
        }

        // Берём худшее: батарея, лимиты, голод.
        let rank: (PetEnergy) -> Int = { $0 == .normal ? 0 : ($0 == .tired ? 1 : 2) }
        engine.energy = [limitEnergy, batteryEnergy, hungerEnergy].max { rank($0) < rank($1) } ?? .normal
        engine.musicPlaying = surroundings.musicPlaying
    }

    /// Прятки и толкание окон: уровень окна пета и сдвиг чужого окна.
    private func updateWindowTricks(now: CFTimeInterval) {
        if let w = engine.hidingBehind {
            if hiddenBehind != w.number {
                // Обычный уровень и место прямо под выбранным окном — оно закрывает пета.
                window.level = .normal
                window.order(.below, relativeTo: w.number)
                hiddenBehind = w.number
            }
        } else if hiddenBehind != nil {
            window.level = .statusBar
            window.orderFrontRegardless()
            hiddenBehind = nil
        }

        if let push = engine.takePushDelta() {
            pushAccum += push.dx
            if now - lastPushApply > 0.08 {
                lastPushApply = now
                moveWindow(push.window, by: pushAccum)
                pushAccum = 0
            }
        }
    }

    /// Сдвигает чужое окно по горизонтали через Accessibility.
    private func moveWindow(_ w: ScreenWindow, by dx: CGFloat) {
        guard AXIsProcessTrusted(), dx != 0 else { return }
        let element: AXUIElement
        if let cached = pushedElement, cached.number == w.number {
            element = cached.element
        } else {
            guard let found = axWindow(for: w) else { return }
            element = found
            pushedElement = (w.number, found)
        }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXPosition" as CFString, &value) == .success,
              let v = value, CFGetTypeID(v) == AXValueGetTypeID() else { return }
        var point = CGPoint.zero
        guard AXValueGetValue(unsafeBitCast(v, to: AXValue.self), .cgPoint, &point) else { return }
        point.x += dx
        if let newValue = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(element, "AXPosition" as CFString, newValue)
        }
    }

    /// Находит AX-окно приложения по рамке из списка окон системы.
    private func axWindow(for w: ScreenWindow) -> AXUIElement? {
        let app = AXUIElementCreateApplication(w.pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXWindows" as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let target = CGPoint(x: w.frame.minX, y: primaryHeight - w.frame.maxY) // в координатах AX
        for el in windows {
            var pos: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, "AXPosition" as CFString, &pos) == .success,
                  let p = pos, CFGetTypeID(p) == AXValueGetTypeID() else { continue }
            var point = CGPoint.zero
            AXValueGetValue(unsafeBitCast(p, to: AXValue.self), .cgPoint, &point)
            if abs(point.x - target.x) < 6 && abs(point.y - target.y) < 6 { return el }
        }
        return nil
    }

    // MARK: Игры с другом и заразная зевота

    /// Зевнул (потянулся) сам, а не «заразился» — второй пет зевнёт следом.
    var onYawn: (() -> Void)?
    private var yawnSeen = false
    private var yawnCaught = false

    private func noticeYawn() {
        let yawning = engine.motion == .action && engine.action == .stretch
        if yawning && !yawnSeen {
            if yawnCaught { yawnCaught = false } else { onYawn?() }
        }
        yawnSeen = yawning
    }

    /// Зевота заразна: зевает следом за другом.
    func catchYawn() {
        guard !isHidden, Settings.shared.friendGames else { return }
        yawnCaught = true
        engine.perform(.stretch, duration: 1.4)
        guard engine.action == .stretch else { yawnCaught = false; return }
        Diagnostics.shared.log("\(isFriend ? "Друг" : "Пет") заразился зевотой")
        ensureTimer()
        if Settings.shared.chatterEnabled, Bool.random() { say(oneOf: Phrases.yawn, duration: 1.5) }
    }

    var footX: CGFloat { engine.x }
    var footY: CGFloat { engine.y }
    /// Высота лапок над опорой (для каната и мячика).
    var handHeight: CGFloat { pixel * 6 }
    var headY: CGFloat { head.y }

    func leap(over x: CGFloat) -> Bool {
        let dir: CGFloat = x > engine.x ? 1 : -1
        let ok = engine.leap(toX: x + dir * engine.halfWidth * 1.6)
        if ok { ensureTimer() }
        return ok
    }

    func tug(toward x: CGFloat, duration: Double) -> Bool {
        let ok = engine.tug(facingRight: x > engine.x, duration: duration)
        if ok { ensureTimer() }
        return ok
    }

    func catchBall() {
        engine.perform(.raise, duration: 0.7)
        ensureTimer()
    }

    func stumble() {
        engine.perform(.dizzy, duration: 1.6)
        ensureTimer()
    }

    // MARK: Каретка

    /// Опора справа от каретки; номер окна -1 — чтобы пет «ехал» за ней, как на окне.
    private var caretLedge: Ledge?
    private var lastCaretCheck: CFTimeInterval = 0
    private var caretUntil: CFTimeInterval = 0

    private static let caretID = -1

    /// Раз в 10 с (иногда) запрыгивает к каретке; пока сидит — проверяет её раз в 2 с и едет следом.
    private func updateCaret(now: CFTimeInterval) {
        // У каретки сидит на месте (может печатать вместе с вами, но не уходит гулять).
        engine.paused = isPaused || seekStart != nil || (caretLedge != nil && engine.ledge?.windowID == Self.caretID)
        let allowed = !isFriend && engine.interactive && Settings.shared.caretSitting && !isHidden && !isPaused
        let riding = caretLedge != nil
        guard allowed else { if riding { leaveCaret() }; return }
        guard now - lastCaretCheck > (riding ? 2 : 10) else { return }
        lastCaretCheck = now
        if !riding {
            guard Double.random(in: 0..<1) < 0.15, [.idle, .walking].contains(engine.motion) else { return }
        }
        guard let caret = CaretLocator.caretRect() else { if riding { leaveCaret() }; return }
        let width = engine.halfWidth * 2 + 8
        var minX = caret.maxX + 4
        if let s = world.screens.first(where: { $0.contains(CGPoint(x: caret.midX, y: caret.midY)) }), minX + width > s.maxX {
            minX = caret.minX - 4 - width // у правого края экрана — садится слева от каретки
        }
        let ledge = Ledge(kind: .windowTop, minX: minX, maxX: minX + width, y: caret.minY, windowID: Self.caretID)
        world.platforms.removeAll { $0.windowID == Self.caretID }
        world.platforms.append(ledge)
        caretLedge = ledge
        if riding {
            if now > caretUntil || engine.ledge?.windowID != Self.caretID && engine.motion != .air { leaveCaret() }
            return
        }
        // Не слишком далеко и высоко — иначе не прыгает.
        guard abs(ledge.y - engine.y) < 600, abs((minX + width / 2) - engine.x) < 900, engine.hopOnto(ledge) else {
            caretLedge = nil
            world.platforms.removeAll { $0.windowID == Self.caretID }
            return
        }
        caretUntil = now + .random(in: 30...90)
        PetDiary.shared.add(.caretRides)
        Diagnostics.shared.log("Каретка: пет сел рядом с полем ввода")
        if Settings.shared.chatterEnabled { say(oneOf: Phrases.caret, duration: 2.5) }
        ensureTimer()
    }

    private func leaveCaret() {
        caretLedge = nil
        world.platforms.removeAll { $0.windowID == Self.caretID }
        Diagnostics.shared.log("Каретка: пет ушёл")
    }

    // MARK: Снег и листья

    private var seasons: SeasonDrifts?
    private var lastSeasonUpdate: CFTimeInterval = 0
    private var lastDecorTry: CFTimeInterval = 0

    private func updateSeasons(now: CFTimeInterval) {
        guard now - lastSeasonUpdate > 1 else { return }
        lastSeasonUpdate = now
        let on = !isFriend && !isHidden && engine.interactive && Settings.shared.seasonalDrifts && SeasonDrifts.season != nil
        guard on else {
            seasons?.clear()
            seasons = nil
            return
        }
        if seasons == nil {
            let s = SeasonDrifts(pixel: pixel)
            s.emit = { [weak self] kind, p, n in
                guard let self, Settings.shared.effectsEnabled else { return }
                self.effects?.emit(kind, at: p, count: n, pixel: self.pixel)
            }
            seasons = s
        }
        seasons?.update(platforms: world.platforms)
        // Стоит на окне с сугробом или листьями — иногда лепит снеговика или сгребает кучу.
        guard let l = engine.ledge, l.kind == .windowTop, engine.motion == .idle, now - lastDecorTry > 20,
              seasons?.canDecorate(windowID: l.windowID) == true else { return }
        lastDecorTry = now
        guard Double.random(in: 0..<1) < 0.3 else { return }
        engine.perform(.draw, duration: 2.5)
        guard engine.action == .draw else { return }
        ensureTimer()
        let x = engine.x + (engine.facingRight ? 1 : -1) * (engine.halfWidth + 6)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, let s = self.seasons else { return }
            s.decorate(windowID: l.windowID, atX: x)
            PetDiary.shared.add(.snowmen)
            let snow = SeasonDrifts.season == .snow
            Diagnostics.shared.log(snow ? "Сезон: слепил снеговика" : "Сезон: сгрёб кучу листьев")
            self.say(oneOf: snow ? Phrases.snowman : Phrases.leafPile, duration: 2.5)
        }
    }

    // MARK: Луна и звёзды

    private var moon: Prop?
    private var moonTwinkle = false
    private var lastTwinkle: CFTimeInterval = 0
    private var nextHowl = CACurrentMediaTime() + .random(in: 60...240)

    /// Ночью над петом луна в текущей фазе и звёзды (едут за ним); в полнолуние воет раз в 8–15 минут.
    private func updateMoon(now: CFTimeInterval) {
        let show = !isFriend && !isHidden && Settings.shared.moonNight && engine.isNight
        guard show else {
            moon?.remove()
            moon = nil
            return
        }
        let phase = PropArt.moonPhase()
        let anchor = CGPoint(x: engine.x + engine.halfWidth + 30, y: engine.y + engine.height + 4)
        if moon == nil || now - lastTwinkle > 1.5 {
            lastTwinkle = now
            moonTwinkle.toggle()
            let img = PropArt.moonAndStars(phase: phase, twinkle: moonTwinkle, pixel: max(2, pixel * 0.5))
            if let m = moon { m.setImage(img) } else {
                moon = Prop(image: img, at: anchor)
                Diagnostics.shared.log(String(format: "Ночь: луна, фаза %.2f", phase))
            }
        }
        if let m = moon, m.anchor != anchor { m.move(to: anchor) }
        // Полнолуние — ±1 день от середины цикла.
        guard abs(phase - 0.5) < 0.034, now > nextHowl, engine.motion == .idle else { return }
        nextHowl = now + .random(in: 480...900)
        engine.perform(.howl, duration: 2.5)
        guard engine.action == .howl else { return }
        PetDiary.shared.add(.howls)
        Diagnostics.shared.log("Полнолуние: пет воет")
        ensureTimer()
        say(oneOf: Phrases.howl, duration: 2.5)
    }

    // MARK: Тёмная тема

    private var darkMode = false
    private var themeObserver: NSObjectProtocol?

    /// Системная тема (по настройке AppleInterfaceStyle; содержимое экрана не читается).
    private static var systemDark: Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
    }

    private func themeChanged() {
        // Значение обновляется чуть позже уведомления.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            let dark = Self.systemDark
            guard dark != self.darkMode else { return }
            self.darkMode = dark
            Diagnostics.shared.log("Тема macOS: \(dark ? "тёмная" : "светлая")")
            self.refreshLook()
            guard Settings.shared.darkPajamas, !self.isFriend else { return }
            self.engine.perform(.stretch, duration: 1.2)
            self.ensureTimer()
            self.say(oneOf: dark ? Phrases.darkOn : Phrases.darkOff, duration: 2.5)
        }
    }

    // MARK: Цветок в горшке

    private var flower: FlowerPot?

    /// Раз в 5 с: показать или убрать горшок, обновить стадию; завял — раз в день просит полить.
    private func updateFlower() {
        guard !isFriend else { return }
        guard Settings.shared.flowerPot, !isHidden else {
            flower?.remove()
            flower = nil
            return
        }
        if flower == nil {
            let f = FlowerPot(pixel: max(2, pixel * 0.75))
            f.onWatered = { [weak self, weak f] in
                guard let self, let f else { return }
                PetDiary.shared.add(.waterings)
                if Settings.shared.effectsEnabled {
                    let top = CGPoint(x: f.frame.midX, y: f.frame.maxY)
                    self.effects?.emit(.snow, at: top, count: 6, color: nil, pixel: self.pixel)
                }
                self.say(oneOf: Phrases.watered, duration: 2.5)
            }
            flower = f
        }
        flower?.refresh()
        let key = "flowerThirsty-\(Habits.todayKey)"
        if FlowerPot.isWilted, !UserDefaults.standard.bool(forKey: key), engine.motion == .idle {
            UserDefaults.standard.set(true, forKey: key)
            say(oneOf: Phrases.flowerThirsty, duration: 4)
        }
    }

    // MARK: Костёр

    private var campfire: Prop?
    private var campfireTimer: Timer?

    /// Секунд без ввода (мышь, клавиатура) — системный счётчик простоя, без чтения событий.
    private static var secondsIdle: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Нет вас больше 10 минут — пет на полу разводит костёр и греется; вернулись — тушит.
    private func checkCampfire() {
        guard !isFriend else { return }
        let idle = Self.secondsIdle
        if campfire != nil {
            // Проверка раз в 5 с: любое движение за последние 6 с значит «вернулся».
            if idle < 6 || !Settings.shared.campfireAway || isHidden { putOutCampfire(welcome: idle < 6) }
            return
        }
        guard Settings.shared.campfireAway, idle > 600, !isHidden, !isPaused, engine.ledge == nil,
              engine.motion == .idle, !engine.holdingSign else { return }
        let side: CGFloat = engine.facingRight ? 1 : -1
        let spot = CGPoint(x: engine.x + side * (engine.halfWidth + 14), y: engine.y)
        var frame = 0
        let fire = Prop(image: PropArt.campfire(0, pixel: max(2, pixel * 0.6)), at: spot)
        campfire = fire
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self else { return }
            frame += 1
            fire.setImage(PropArt.campfire(frame, pixel: max(2, self.pixel * 0.6)))
            if frame % 4 == 0, Settings.shared.effectsEnabled {
                self.effects?.emit(.smoke, at: CGPoint(x: spot.x, y: spot.y + self.pixel * 5), pixel: self.pixel)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        campfireTimer = t
        engine.warming = true
        PetDiary.shared.add(.campfires)
        Diagnostics.shared.log("Костёр: пользователя нет \(Int(idle / 60)) мин")
        say(oneOf: Phrases.campfireStart, duration: 3)
        ensureTimer()
    }

    private func putOutCampfire(welcome: Bool) {
        campfireTimer?.invalidate()
        campfireTimer = nil
        if let f = campfire, Settings.shared.effectsEnabled {
            effects?.emit(.smoke, at: CGPoint(x: f.frame.midX, y: f.frame.minY + pixel * 2), count: 6, pixel: pixel)
        }
        campfire?.remove()
        campfire = nil
        engine.warming = false
        Diagnostics.shared.log("Костёр потушен")
        if welcome { say(oneOf: Phrases.campfireOut, duration: 3) }
        ensureTimer()
    }

    // MARK: Простуда

    private var wearingScarf = false
    private var prevFrameForGum: PetFrame = .idle
    private var nextSneeze = CACurrentMediaTime() + .random(in: 120...300)

    /// С декабря по февраль без шарфа (ни своего, ни погодного) — чихает раз в 4–8 минут.
    private func checkCold() {
        let month = Calendar.current.component(.month, from: Date())
        let now = CACurrentMediaTime()
        guard !isFriend, Settings.shared.coldSneeze, [12, 1, 2].contains(month), !wearingScarf, !isHidden,
              now > nextSneeze, [.idle, .walking].contains(engine.motion) else { return }
        nextSneeze = now + .random(in: 240...480)
        engine.perform(.sneeze, duration: 1.2)
        guard engine.action == .sneeze else { return }
        PetDiary.shared.add(.sneezes)
        Diagnostics.shared.log("Пет чихнул: зима, а шарфа нет")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.burst(.dust, count: 4) }
        ensureTimer()
        say(oneOf: Phrases.sneeze, duration: 2)
    }

    // MARK: Понедельник

    /// Понедельник с 6 до 12: медленнее, иногда грустит; раз за утро ворчит вслух.
    private func checkMonday() {
        let c = Calendar.current
        let now = Date()
        let on = Settings.shared.mondayBlues && c.component(.weekday, from: now) == 2
            && (6..<12).contains(c.component(.hour, from: now))
        guard on != engine.monday else { return }
        engine.monday = on
        guard on else { return }
        let key = "mondayGrumble-\(isFriend ? "friend" : "pet")-\(Habits.todayKey)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        Diagnostics.shared.log("\(isFriend ? "Друг" : "Пет"): утро понедельника")
        say(oneOf: Phrases.monday, duration: 3)
    }

    // MARK: Перекуры и бар

    /// Пет пошёл на перекур или выпить — AppDelegate зовёт друга за компанию.
    var onSmokeBreak: (() -> Void)?
    var onDrink: (() -> Void)?
    private var nextSmoke = CACurrentMediaTime() + .random(in: 1800...3600)
    private var nextDrink: CFTimeInterval = 0
    private var nextHiccup: CFTimeInterval = 0
    private var lastSmokePuff: CFTimeInterval = 0

    /// Закуривает (сигарета, дым), счётчик в дневнике — отдельно у пета и у друга.
    @discardableResult
    func smoke(duration: Double = 20) -> Bool {
        guard !isHidden, Settings.shared.smokeBreaks else { return false }
        engine.perform(.smoke, duration: duration)
        guard engine.action == .smoke else { return false }
        PetDiary.shared.add(isFriend ? .friendSmokes : .smokes)
        let n = Int(PetDiary.shared.today(isFriend ? .friendSmokes : .smokes))
        Diagnostics.shared.log("\(isFriend ? "Друг" : "Пет") на перекуре (сегодня \(n))")
        ensureTimer()
        // Много курит — к концу перекура кашляет.
        if n >= 5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
                self?.say(oneOf: Phrases.cough, duration: 2)
            }
        }
        return true
    }

    /// Отпивает из кружки; выпитое считается за вечер.
    @discardableResult
    func drink() -> Bool {
        guard !isHidden, Settings.shared.barNights, Habits.isBarTime,
              Habits.drinksTonight(friend: isFriend) < Habits.maxDrinks else { return false }
        engine.perform(.drink, duration: 6)
        guard engine.action == .drink else { return false }
        Habits.addDrink(friend: isFriend)
        PetDiary.shared.add(isFriend ? .friendDrinks : .drinks)
        engine.tipsy = Habits.drinksTonight(friend: isFriend)
        Diagnostics.shared.log("\(isFriend ? "Друг" : "Пет") выпил (за вечер \(engine.tipsy))")
        ensureTimer()
        return true
    }

    /// Раз в 5 с: навеселе ли, похмелье, икота, время выпить или покурить.
    private func checkHabits() {
        let s = Settings.shared
        let now = CACurrentMediaTime()
        engine.tipsy = s.barNights ? Habits.drinksTonight(friend: isFriend) : 0
        let hung = s.barNights && Habits.hungover(friend: isFriend)
        if hung != engine.hangover {
            engine.hangover = hung
            let key = "hangoverShown-\(isFriend ? "friend" : "pet")-\(Habits.todayKey)"
            if hung, !UserDefaults.standard.bool(forKey: key) {
                UserDefaults.standard.set(true, forKey: key)
                Diagnostics.shared.log("\(isFriend ? "Друг" : "Пет"): похмелье")
                engine.perform(.sulk, duration: 4)
                say(oneOf: Phrases.hangover, duration: 4)
            }
        }
        if engine.tipsy >= 2, now > nextHiccup {
            nextHiccup = now + .random(in: 180...360)
            if engine.motion == .idle || engine.motion == .walking { say(oneOf: Phrases.hiccup, duration: 1.2) }
        }
        // Дальше решает только главный пет; друг присоединяется через AppDelegate.
        guard !isFriend, !isHidden, !isPaused, engine.motion == .idle, !engine.hovered else { return }
        if s.barNights, Habits.isBarTime, now > nextDrink {
            let n = Habits.drinksTonight(friend: false)
            if n >= Habits.maxDrinks {
                nextDrink = now + 3600
                let key = "barEnough-\(Habits.todayKey)"
                if !UserDefaults.standard.bool(forKey: key) {
                    UserDefaults.standard.set(true, forKey: key)
                    say(oneOf: Phrases.enough, duration: 3)
                }
            } else {
                nextDrink = now + .random(in: 1200...2400)
                if drink() {
                    say(oneOf: n == 0 ? (Habits.isFriday ? Phrases.barFriday : Phrases.barSaturday) : Phrases.drinkMore, duration: 3)
                    onDrink?()
                }
            }
            return
        }
        if s.smokeBreaks, now > nextSmoke {
            nextSmoke = now + .random(in: 2700...5400)
            if PetDiary.shared.today(.smokes) >= Double(Habits.maxSmokesPerDay) {
                engine.perform(.stretch, duration: 1.6)
                say(oneOf: Phrases.quitSmoking, duration: 3)
            } else if smoke() {
                say(oneOf: Phrases.smokeStart, duration: 2.5)
                onSmokeBreak?()
            }
        }
    }

    // MARK: Рыбалка

    private var lastFishing: CFTimeInterval = 0
    private var wasSittingOnDock = false

    /// Сел на краю Dock — иногда (не чаще раза в 3 минуты) достаёт удочку на 10–30 с.
    private func checkFishing() {
        let now = CACurrentMediaTime()
        guard Settings.shared.fishingEnabled, now - lastFishing > 180, Double.random(in: 0..<1) < 0.35,
              engine.startFishing(duration: .random(in: 10...30)) else { return }
        lastFishing = now
        Diagnostics.shared.log("Рыбалка: закинул удочку")
        if Settings.shared.chatterEnabled { say(oneOf: Phrases.fishStart, duration: 2) }
        ensureTimer()
    }

    /// Дождался: рыбка (съедает, голод уменьшается) или старый ботинок.
    private func fishCaught() {
        let fish = Double.random(in: 0..<1) < 0.7
        let catchProp = Prop(image: fish ? PropArt.fish(pixel: pixel * 0.6) : PropArt.boot(pixel: pixel * 0.6),
                             at: CGPoint(x: engine.x, y: head.y + pixel * 2))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { catchProp.remove() }
        Diagnostics.shared.log("Рыбалка: \(fish ? "рыбка" : "ботинок")")
        if fish {
            PetDiary.shared.add(.fish)
            PetProgress.shared.feed()
            engine.perform(.eat, duration: 2.4)
            say(oneOf: Phrases.fishCaught, duration: 2.5)
            updateSurroundings(force: true)
        } else {
            engine.perform(.sulk, duration: 1.5)
            say(oneOf: Phrases.bootCaught, duration: 2.5)
        }
        ensureTimer()
    }

    // MARK: Каракули

    private var doodles: [(prop: Prop, born: CFTimeInterval)] = []
    private var nextDoodle = CACurrentMediaTime() + .random(in: 600...1500)
    private var doodleTimer: Timer?

    /// Раз в 10–25 минут, стоя без дела на полу, рисует рядом каракулю; она тает за минуту.
    private func checkDoodle() {
        let now = CACurrentMediaTime()
        guard Settings.shared.doodlesEnabled, now > nextDoodle, engine.motion == .idle, engine.ledge == nil,
              !engine.hovered, !isPaused, !isHidden, doodles.count < 3 else { return }
        nextDoodle = now + .random(in: 600...1500)
        engine.perform(.draw, duration: 2)
        guard engine.action == .draw else { return }
        ensureTimer()
        let side: CGFloat = engine.facingRight ? 1 : -1
        let spot = CGPoint(x: engine.x + side * (engine.halfWidth + 18), y: engine.y)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, !self.isHidden else { return }
            let prop = Prop(image: PropArt.doodle(pixel: max(2, self.pixel * 0.6)), at: spot)
            self.doodles.append((prop, CACurrentMediaTime()))
            PetDiary.shared.add(.doodles)
            Diagnostics.shared.log("Каракуля нарисована")
            if Settings.shared.chatterEnabled, Bool.random() { self.say(oneOf: Phrases.doodle, duration: 2) }
            self.startDoodleTimer()
        }
    }

    /// Тает: последние 15 секунд из 60 становится прозрачнее (2 раза в секунду).
    private func startDoodleTimer() {
        guard doodleTimer == nil else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = CACurrentMediaTime()
            for d in self.doodles {
                let age = now - d.born
                d.prop.alpha = CGFloat(max(0, min(1, (60 - age) / 15)))
                if age >= 60 { d.prop.remove() }
            }
            self.doodles.removeAll { now - $0.born >= 60 }
            if self.doodles.isEmpty {
                self.doodleTimer?.invalidate()
                self.doodleTimer = nil
            }
        }
        RunLoop.main.add(t, forMode: .common)
        doodleTimer = t
    }

    // MARK: Прятки

    private var seekStart: CFTimeInterval?
    private var seekGiveUp: DispatchWorkItem?
    var isHideAndSeek: Bool { seekStart != nil }
    static var hideSeekBest: Double? {
        let v = UserDefaults.standard.double(forKey: "hideSeekBest")
        return v > 0 ? v : nil
    }

    /// Пет прячется под Dock (торчат ушки) или за окном у нижнего края экрана;
    /// его надо найти и кликнуть. Через 2 минуты выходит сам.
    func startHideAndSeek() {
        guard seekStart == nil, !isHidden,
              let screen = world.screens.first(where: { engine.x >= $0.minX && engine.x < $0.maxX }) else { return }
        var spots: [(x: CGFloat, behind: Int?)] = []
        if let info = dockInfo, info.isOnScreen, info.orientation == .bottom {
            for icon in info.icons where !icon.isTrash && screen.contains(CGPoint(x: icon.frame.midX, y: screen.minY + 1)) {
                spots.append((icon.frame.midX, nil))
            }
        }
        if engine.interactive {
            for w in world.windows where w.frame.minY <= screen.minY + 4 && w.frame.width > engine.halfWidth * 2 + 40
                && w.frame.height > engine.height + 20 && screen.intersects(w.frame) {
                let x = CGFloat.random(in: (w.frame.minX + engine.halfWidth + 10)...(w.frame.maxX - engine.halfWidth - 10))
                spots.append((x, w.number))
            }
        }
        guard let spot = spots.randomElement() else {
            say("Негде прятаться: нужен Dock внизу или окно у нижнего края", duration: 3)
            return
        }
        say(oneOf: Phrases.seekStart, duration: 2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, !self.isHidden else { return }
            self.burst(.dust, count: 10)
            self.bubble.hide()
            self.seekStart = CACurrentMediaTime()
            self.engine.paused = true
            self.engine.teleport(x: spot.x, y: screen.minY)
            if let n = spot.behind {
                self.window.level = .normal
                self.window.order(.below, relativeTo: n)
            } else {
                // Чуть ниже Dock — его иконки закрывают пета.
                self.window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
            }
            self.render()
            PetDiary.shared.add(.hideSeek)
            Diagnostics.shared.log("Прятки: пет спрятался \(spot.behind == nil ? "под Dock" : "за окном")")
            let work = DispatchWorkItem { [weak self] in self?.endHideAndSeek(found: false) }
            self.seekGiveUp = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: work)
        }
    }

    private func foundInHideAndSeek() { endHideAndSeek(found: true) }

    private func endHideAndSeek(found: Bool) {
        guard let start = seekStart else { return }
        seekGiveUp?.cancel()
        seekGiveUp = nil
        seekStart = nil
        engine.paused = isPaused
        window.level = .statusBar
        window.orderFrontRegardless()
        engine.celebrate()
        ensureTimer()
        if found {
            let t = CACurrentMediaTime() - start
            let best = Self.hideSeekBest
            if best == nil || t < best! { UserDefaults.standard.set(t, forKey: "hideSeekBest") }
            Diagnostics.shared.log(String(format: "Прятки: нашли за %.1f с", t))
            let record = best == nil || t < best! ? " Новый рекорд!" : String(format: " Рекорд: %.0f с", best!)
            say(String(format: "Нашёл за %.0f с!", t) + record, duration: 4)
        } else {
            Diagnostics.shared.log("Прятки: не нашли, пет вышел сам")
            say(oneOf: Phrases.seekGiveUp, duration: 3)
        }
    }

    // MARK: Фото дня

    private var lastPhotoCheck: CFTimeInterval = 0

    /// Первый смешной кадр за день сохраняется в альбом (спрайт пета, не экран).
    private func checkPhotoOfDay() {
        guard !isFriend, Settings.shared.photoOfDay, !isHidden,
              let caption = PhotoOfDay.funny[engine.frame] else { return }
        let now = CACurrentMediaTime()
        guard now - lastPhotoCheck > 10 else { return }
        lastPhotoCheck = now
        guard !PhotoOfDay.takenToday,
              PhotoOfDay.save(sprite: sprites.image(engine.frame, facingRight: true), caption: caption) else { return }
        PetDiary.shared.add(.photos)
        Diagnostics.shared.log("Фото дня: «\(caption)»")
        // Вспышка только вокруг пета, реплика — когда момент закончится.
        burst(.sparkle, count: 8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.say(oneOf: Phrases.photo, duration: 2.5) }
    }

    // MARK: Яйцо и дракончик

    private var egg: Prop?
    private var dragon: Dragon?

    /// Раз в 5 с: яйцо лежит на полу у домика и покачивается; отмечаем рабочие дни, вылупление.
    private func updateEgg() {
        guard !isFriend else { return }
        let show = Settings.shared.dragonEgg && DragonEgg.hasEgg && !isHidden
        guard show else {
            egg?.remove()
            egg = nil
            return
        }
        if egg == nil, let floor = NSScreen.screens.first?.frame {
            let x = (flower?.frame.minX).map { $0 - 24 } ?? floor.midX + 100
            egg = Prop(image: PropArt.image(DragonEgg.pattern, pixel: max(2, pixel * 0.6)), at: CGPoint(x: x, y: floor.minY))
        }
        // Последний день — яйцо подрагивает.
        if DragonEgg.daysLeft <= 1, let e = egg {
            let base = e.anchor
            e.move(to: CGPoint(x: base.x + 2, y: base.y))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { e.move(to: base) }
        }
        if DragonEgg.noteWorkDay() {
            if let e = egg, Settings.shared.effectsEnabled {
                effects?.emit(.confetti, at: CGPoint(x: e.frame.midX, y: e.frame.maxY), count: 30, pixel: pixel)
            }
            egg?.remove()
            egg = nil
            engine.celebrate()
            ensureTimer()
            say(oneOf: Phrases.dragonHatched, duration: 5)
        }
    }

    private func updateDragon(dt: Double) {
        // В прятках дракончик не выдаёт, где пет.
        let want = !isFriend && !isHidden && Settings.shared.dragonEgg && DragonEgg.hatched && seekStart == nil
        guard want else {
            dragon?.remove()
            dragon = nil
            return
        }
        if dragon == nil {
            dragon = Dragon(x: engine.x - 50, y: head.y + 20, pixel: max(2, pixel * 0.6))
            Diagnostics.shared.log("Дракончик летает за петом")
        }
        dragon?.step(dt: dt, petX: engine.x, headY: head.y, petFacingRight: engine.facingRight)
    }

    // MARK: Улитка

    private var snail: Snail?

    private func updateSnail(dt: Double) {
        let want = !isFriend && !isHidden && Settings.shared.snailEnabled && PetProgress.shared.level >= 6 && seekStart == nil
        guard want, let screen = world.screens.first(where: { engine.x >= $0.minX && engine.x < $0.maxX }) else {
            snail?.remove()
            snail = nil
            return
        }
        if snail == nil {
            snail = Snail(x: min(max(engine.x - 60, screen.minX + 20), screen.maxX - 20), floorY: screen.minY, pixel: max(2, pixel * 0.5))
            Diagnostics.shared.log("Улитка появилась")
            if !UserDefaults.standard.bool(forKey: "snailIntroduced") {
                UserDefaults.standard.set(true, forKey: "snailIntroduced")
                say(oneOf: Phrases.snailHello, duration: 3)
            }
        }
        let sleeping = engine.motion == .action && engine.action == .sleep
        snail?.step(dt: dt, petX: engine.x, petFacingRight: engine.facingRight, floorY: screen.minY, petSleeping: sleeping)
    }

    // MARK: Находки

    private var treasure: (kind: Treasure, prop: Prop)?
    private var lastTreasureOrder: CFTimeInterval = 0

    /// Пора — кладёт находку на пол экрана пета; пет бежит и подбирает её.
    private func updateTreasure(now: CFTimeInterval) {
        guard !isFriend, Settings.shared.treasuresEnabled else {
            treasure?.prop.remove()
            treasure = nil
            return
        }
        let album = TreasureAlbum.shared
        if treasure == nil {
            guard !isHidden, Date() >= album.nextDate,
                  let screen = world.screens.first(where: { $0.contains(CGPoint(x: engine.x, y: engine.y + 1)) }) else { return }
            album.scheduleNext()
            let kind = Treasure.random()
            var x = engine.x + CGFloat.random(in: 120...400) * (Bool.random() ? 1 : -1)
            x = min(max(x, screen.minX + engine.halfWidth + 10), screen.maxX - engine.halfWidth - 10)
            treasure = (kind, Prop(image: kind.image(pixel: pixel * 0.6), at: CGPoint(x: x, y: screen.minY)))
            Diagnostics.shared.log("Находка появилась: \(kind.title) (\(kind.rarityTitle))")
            if Settings.shared.chatterEnabled { say(oneOf: Phrases.treasureSpotted, duration: 2) }
            return
        }
        guard let t = treasure else { return }
        let spot = CGPoint(x: t.prop.frame.midX, y: t.prop.frame.minY)
        if abs(engine.x - spot.x) < 18 && abs(engine.y - spot.y) < 6 && engine.motion != .dragged {
            t.prop.remove()
            treasure = nil
            album.add(t.kind)
            PetDiary.shared.add(.treasures)
            if t.kind == .coin { Shop.shared.earn(1, reason: "монетка") }
            if t.kind == .egg {
                DragonEgg.found()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.say(oneOf: Phrases.eggFound, duration: 4) }
            }
            Diagnostics.shared.log("Находка подобрана: \(t.kind.title)")
            engine.perform(.raise, duration: 1.5)
            burst(.sparkle, count: t.kind.rarity.rawValue >= Treasure.Rarity.rare.rawValue ? 16 : 8)
            say("Нашёл: \(t.kind.title)! (\(t.kind.rarityTitle))", duration: 3)
            ensureTimer()
            return
        }
        // Бежит к находке, только когда стоит на полу (на окнах и Dock — подождёт).
        guard engine.ledge == nil, canChase, now - lastTreasureOrder > 1 else { return }
        lastTreasureOrder = now
        if engine.runTo(x: spot.x, world: world) { ensureTimer() }
    }

    // MARK: Лазерная указка

    private var laserDot: Prop?
    private var lastLaserOrder: CFTimeInterval = 0
    /// Когда зажали клавишу указки и сколько других клавиш нажали, пока её держат.
    private var laserHeldSince: CFTimeInterval?
    private var laserKeyMonitor: Any?
    private var keysWhileHeld = 0

    /// Зажата только выбранная клавиша-модификатор (без других — чтобы не мешать сочетаниям).
    private var laserKeyHeld: Bool {
        let flags = NSEvent.modifierFlags.intersection([.control, .option, .shift, .command])
        let key: NSEvent.ModifierFlags
        switch Settings.shared.laserKey {
        case "option": key = .option
        case "shift": key = .shift
        case "command": key = .command
        default: key = .control
        }
        return flags == key && NSEvent.pressedMouseButtons == 0
    }

    /// Красная точка рядом с курсором (системный курсор не меняется) и погоня за ней.
    private func updateLaser(now: CFTimeInterval) {
        let held = !isFriend && Settings.shared.laserEnabled && !isHidden && !isPaused && laserKeyHeld
        // Сочетания вроде ⌃C — не указка: точка появляется, только если клавишу держат
        // дольше 0,4 с и за это время не нажали ни одной другой клавиши.
        if held {
            if laserHeldSince == nil {
                laserHeldSince = now
                keysWhileHeld = 0
                if laserKeyMonitor == nil {
                    // Только факт нажатия, без кодов клавиш (как у «печатать вместе»).
                    laserKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
                        self?.keysWhileHeld += 1
                    }
                }
            }
        } else {
            laserHeldSince = nil
            if let m = laserKeyMonitor { NSEvent.removeMonitor(m); laserKeyMonitor = nil }
        }
        let on = held && keysWhileHeld == 0 && (laserDot != nil || now - (laserHeldSince ?? now) > 0.4)
        guard on else {
            if let d = laserDot {
                d.remove()
                laserDot = nil
                Diagnostics.shared.log("Лазерная указка выключена")
            }
            return
        }
        let mouse = NSEvent.mouseLocation
        let spot = CGPoint(x: mouse.x + 14, y: mouse.y - 18)
        if let d = laserDot {
            d.move(to: spot)
        } else {
            laserDot = Prop(image: PropArt.laser(pixel: max(2, pixel * 0.6)), at: spot)
            laserDot?.window.level = .statusBar + 1
            PetDiary.shared.add(.lasers)
            Diagnostics.shared.log("Лазерная указка включена")
        }
        guard canChase, now - lastLaserOrder > 0.35 else { return }
        lastLaserOrder = now
        let dx = spot.x - engine.x
        let above = spot.y - head.y
        // Точка прямо над петом — прыгает за ней, как кот; иначе бежит.
        if abs(dx) < 30 && above > 10 && above < 220 {
            engine.celebrate()
        } else if abs(dx) > 8 {
            engine.runTo(x: spot.x, world: world)
        }
        ensureTimer()
    }

    // MARK: Антигравитация

    private var aprilFools = false
    private var antigravityWork: DispatchWorkItem?

    func startAntigravity() {
        guard !isHidden, !isPaused,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: engine.x, y: engine.y + 1)) }) ?? NSScreen.main
        else { return }
        // visibleFrame.maxY — нижняя кромка menu bar.
        guard engine.startAntigravity(ceiling: screen.visibleFrame.maxY, minX: screen.frame.minX, maxX: screen.frame.maxX) else { return }
        PetDiary.shared.add(.antigravity)
        Diagnostics.shared.log("Антигравитация: 15 с")
        say(oneOf: Phrases.antigravityStart, duration: 2.5)
        ensureTimer()
        antigravityWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.engine.antigravity else { return }
            self.engine.stopAntigravity()
            self.ensureTimer()
            self.say(oneOf: Phrases.antigravityEnd, duration: 2.5)
        }
        antigravityWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    // MARK: Желе

    private var jellyTimer: Timer?
    private var jellyLimit: CGFloat { pixel * 10 }

    private func beginJelly() {
        engine.hovered = false
        onStartedMoving?()
        engine.beginDrag()
        // Окно на время растяжения шире на запас со всех сторон; спрайт остаётся на месте.
        let base = Sprites.size(pixel: pixel)
        let m = jellyLimit
        view.inset = m
        window.setContentSize(NSSize(width: base.width + 2 * m, height: base.height + 2 * m))
        view.frame = NSRect(origin: .zero, size: window.frame.size)
        render()
    }

    private func moveJelly(_ v: CGVector) {
        let k: CGFloat = 0.6 // тянется слабее курсора — как резинка
        let lim = jellyLimit
        view.stretch = CGVector(dx: max(-lim, min(lim, v.dx * k)), dy: max(-lim, min(lim, v.dy * k)))
    }

    /// Отпустили — затухающие колебания 0,8 с, потом окно возвращается к обычному размеру.
    private func endJelly() {
        let start = view.stretch
        let t0 = CACurrentMediaTime()
        PetDiary.shared.add(.jellies)
        Diagnostics.shared.log(String(format: "Желе: растянули на %.0f pt", hypot(start.dx, start.dy)))
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let e = CACurrentMediaTime() - t0
            if e >= 0.8 {
                self.finishJelly()
                return
            }
            let f = CGFloat(exp(-5 * e) * cos(20 * e))
            self.view.stretch = CGVector(dx: start.dx * f, dy: start.dy * f)
        }
        RunLoop.main.add(t, forMode: .common)
        jellyTimer = t
    }

    private func finishJelly() {
        jellyTimer?.invalidate()
        jellyTimer = nil
        view.stretch = .zero
        view.inset = 0
        let base = Sprites.size(pixel: pixel)
        window.setContentSize(base)
        view.frame = NSRect(origin: .zero, size: base)
        engine.endDrag(vx: 0, vy: 0)
        render()
        ensureTimer()
        if Settings.shared.chatterEnabled, Bool.random() { say(oneOf: Phrases.jelly, duration: 1.5) }
    }

    // MARK: Трюки

    func doTrick(_ t: Trick) {
        guard !isHidden else { return }
        let clean = t.rollClean()
        guard engine.trick(t, clean: clean) else { say("Сейчас не могу — занят", duration: 2); return }
        let wasMastered = t.isMastered
        t.record(clean: clean)
        PetDiary.shared.add(.tricks)
        Diagnostics.shared.log("Трюк «\(t.title)»: \(clean ? "чисто" : "сбился") (попытка \(t.attempts), чистых \(t.cleanCount))")
        ensureTimer()
        // Реплика — после трюка, чтобы облачко не мешало смотреть.
        let delay: Double = t == .playDead ? (clean ? 4 : 2.2) : 1.4
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            if clean && !wasMastered && t.isMastered {
                self.burst(.sparkle, count: 12)
                self.say("«\(t.title)»: \(Phrases.trickMastered.randomElement()!)", duration: 3)
            } else {
                self.say(oneOf: clean ? Phrases.trickClean : Phrases.trickFail, duration: 2)
            }
        }
    }

    // MARK: Claude Code: бачок контекста и стопка бумаг

    private var contextFill: Double?
    private var editsThisTurn = 0
    private var tankBlinkOn = false
    private var tankBlinkTimer: Timer?
    private var contextWarned = false

    /// Раз в 3 с из AppDelegate: заполнение контекста и число правок в текущем ответе.
    func setAgentGear(contextFill fill: Double?, edits: Int) {
        guard !isFriend else { return }
        let changed = fill.map { Int($0 * 4 + 0.5) } != contextFill.map { Int($0 * 4 + 0.5) } || edits / 2 != editsThisTurn / 2
            || (fill ?? 0 >= 0.85) != (contextFill ?? 0 >= 0.85)
        contextFill = fill
        if edits >= 3 && edits != editsThisTurn { Diagnostics.shared.log("Стопка бумаг: правок в ответе \(edits)") }
        editsThisTurn = edits
        // Контекст у края — мигает (2 раза в секунду) и один раз предупреждает.
        let nearFull = Settings.shared.contextTank && (fill ?? 0) >= 0.85
        if nearFull && tankBlinkTimer == nil {
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.tankBlinkOn.toggle()
                self?.refreshLook()
            }
            RunLoop.main.add(t, forMode: .common)
            tankBlinkTimer = t
        } else if !nearFull, let t = tankBlinkTimer {
            t.invalidate()
            tankBlinkTimer = nil
            tankBlinkOn = false
        }
        if nearFull && !contextWarned {
            contextWarned = true
            PetDiary.shared.add(.contextAlerts)
            Diagnostics.shared.log(String(format: "Бачок контекста: %.0f%%", (fill ?? 0) * 100))
            say(oneOf: Phrases.contextFull, duration: 3)
        } else if (fill ?? 0) < 0.6 {
            contextWarned = false
        }
        if changed { refreshLook() }
    }

    /// Итог закрытой сессии: отдаёт честь и показывает цифры.
    func sessionSummary(_ text: String) {
        guard !isHidden else { return }
        engine.perform(.salute, duration: 3)
        ensureTimer()
        say(text, duration: 7)
    }

    // MARK: Claude Code: тесты и опасные команды

    func checksFinished(passed: Bool) {
        guard !isHidden else { return }
        if passed {
            engine.celebrate()
            burst(.sparkle, count: 10)
        } else {
            engine.facepalm()
        }
        ensureTimer()
        say(oneOf: passed ? Phrases.testsGreen : Phrases.testsRed, duration: 2.5)
    }

    func dangerCommand() {
        guard !isHidden else { return }
        engine.perform(.coverEyes, duration: 3)
        ensureTimer()
        say(oneOf: Phrases.danger, duration: 3)
    }

    // MARK: Резиновая уточка

    private var duckMonitor: Any?
    var isDuckMode: Bool { engine.duckMode }

    /// Пункт меню: пет держит уточку и кивает на каждое нажатие клавиши
    /// (виден только факт нажатия, сами клавиши не читаются).
    func toggleDuck() {
        if engine.duckMode {
            engine.duckMode = false
            if let m = duckMonitor { NSEvent.removeMonitor(m); duckMonitor = nil }
            Diagnostics.shared.log("Резиновая уточка: выключена (кивков \(engine.duckPulse))")
            say(oneOf: Phrases.duckEnd, duration: 3)
        } else {
            engine.duckMode = true
            engine.duckPulse = 0
            duckMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self, !e.isARepeat else { return }
                self.engine.duckPulse &+= 1
                self.render()
            }
            PetDiary.shared.add(.ducks)
            Diagnostics.shared.log("Резиновая уточка: включена")
            say(oneOf: Phrases.duckStart, duration: 3)
        }
        ensureTimer()
    }

    // MARK: Анекдоты

    private var lastJokes: [String] = []

    /// ⇧-клик — анекдот (без повторов среди пяти последних).
    func tellJoke() {
        let pool = Phrases.jokes.filter { !lastJokes.contains($0) }
        guard let joke = pool.randomElement() ?? Phrases.jokes.randomElement() else { return }
        lastJokes = Array((lastJokes + [joke]).suffix(5))
        PetDiary.shared.add(.jokes)
        Diagnostics.shared.log("Анекдот по ⇧-клику")
        engine.perform(.dance, duration: 2)
        ensureTimer()
        say(joke, duration: 8, force: true)
    }

    // MARK: Табличка-напоминание

    private var activeReminder: Reminder?
    private var lastReminderBubble: CFTimeInterval = 0

    /// Проверка раз в 3 с (из AppDelegate): наступило напоминание — выходит с табличкой.
    func checkReminders() {
        guard !isFriend else { return }
        guard Settings.shared.reminderSign, let due = Reminders.shared.due else {
            if activeReminder != nil { activeReminder = nil; engine.holdingSign = false }
            return
        }
        let now = CACurrentMediaTime()
        if activeReminder?.id != due.id {
            activeReminder = due
            engine.holdingSign = true
            lastReminderBubble = 0
            Diagnostics.shared.log("Напоминание сработало")
            Sound.shared.play(.done)
            ensureTimer()
        }
        // Текст таблички — в облачке, раз в 20 с (и в тихом режиме: это просьба пользователя).
        if now - lastReminderBubble > 20 {
            lastReminderBubble = now
            say("📋 \(due.text)", duration: 8, force: true)
        }
    }

    private func dismissReminder() {
        guard let r = activeReminder else { return }
        Reminders.shared.remove(r.id)
        PetDiary.shared.add(.reminders)
        Diagnostics.shared.log("Напоминание снято кликом")
        activeReminder = nil
        engine.holdingSign = false
        bubble.hide()
        ensureTimer()
        say(oneOf: Phrases.reminderDone, duration: 2)
        checkReminders()
    }

    // MARK: Утренняя записка

    private var morningNote: Prop?

    /// Первое появление пользователя после ночи (утро или день, мышь только что двигалась):
    /// раз в день пет кладёт на пол листок; клик — текст по дневнику за вчера.
    private func checkMorningNote() {
        guard Settings.shared.morningNote, morningNote == nil, surroundings.dayPart != .night,
              CACurrentMediaTime() - lastMouseMove < 10 else { return }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        let today = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        let key = "morningNoteDay"
        guard UserDefaults.standard.string(forKey: key) != today else { return }
        UserDefaults.standard.set(today, forKey: key)
        guard let text = PetDiary.shared.yesterdayNote,
              let screen = world.screens.first(where: { $0.contains(CGPoint(x: engine.x, y: engine.y + 1)) }) else { return }
        // Рядом с петом на его опоре (не поверх Dock на нижнем краю экрана).
        let side: CGFloat = engine.x < screen.midX ? 1 : -1
        var x = engine.x + side * (engine.halfWidth + 20)
        if let l = engine.ledge { x = min(max(x, l.minX + 10), l.maxX - 10) }
        x = min(max(x, screen.minX + 20), screen.maxX - 20)
        let note = Prop(image: PropArt.note(pixel: pixel * 0.75), at: CGPoint(x: x, y: engine.y))
        note.onClick = { [weak self, weak note] in
            guard let self, let note else { return }
            Diagnostics.shared.log("Записка прочитана")
            self.say(text, duration: 10, force: true)
            note.remove()
            self.morningNote = nil
        }
        morningNote = note
        // Непрочитанная записка сама исчезает через 15 минут.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15 * 60) { [weak self, weak note] in
            guard let self, let note, self.morningNote === note else { return }
            Diagnostics.shared.log("Записка исчезла непрочитанной")
            note.remove()
            self.morningNote = nil
        }
        PetDiary.shared.add(.notes)
        Diagnostics.shared.log("Утренняя записка оставлена")
        engine.perform(.hold, duration: 1.5)
        ensureTimer()
        say(oneOf: Phrases.noteLeft, duration: 3)
    }

    private var lastUptimeCheck: CFTimeInterval = 0
    private var headphonesOn = false

    /// Семейство модели активной сессии Claude (opus / sonnet / haiku / fable).
    private var modelFamily: String?

    func setModel(_ model: String?) {
        let m = model?.lowercased() ?? ""
        let family = ["opus", "haiku", "sonnet", "fable", "mythos"].first { m.contains($0) }
        guard family != modelFamily else { return }
        modelFamily = family
        // Opus ходит степенно, Haiku — быстрее.
        let style = Settings.shared.modelStyle
        engine.speedFactor = !style ? 1 : (family == "opus" ? 0.8 : (family == "haiku" ? 1.3 : 1))
        refreshLook()
    }

    /// Наушники и громкость (раз в 5 с вместе с остальной обстановкой).
    private func checkAudio() {
        guard Settings.shared.audioReactions else {
            if headphonesOn { headphonesOn = false; refreshLook() }
            engine.loud = false
            return
        }
        let a = surroundings.audioState()
        if a.headphones != headphonesOn {
            headphonesOn = a.headphones
            Diagnostics.shared.log(a.headphones ? "Звук: наушники подключены" : "Звук: наушники отключены")
            if a.headphones && Settings.shared.chatterEnabled { say(oneOf: Phrases.headphones, duration: 2.5) }
            refreshLook()
        }
        let loud = (a.volume ?? 0) >= 0.99 && !a.muted
        if loud != engine.loud {
            engine.loud = loud
            if loud { Diagnostics.shared.log("Звук: громкость на максимуме") }
        }
    }

    /// Mac не перезагружался больше 10 дней — реплика не чаще раза в три дня (проверка раз в час).
    private func checkUptime() {
        let now = CACurrentMediaTime()
        guard Settings.shared.uptimeReminder, now - lastUptimeCheck > 3600 || lastUptimeCheck == 0 else { return }
        lastUptimeCheck = now
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else { return }
        let days = Int(Date().timeIntervalSince1970 - Double(boot.tv_sec)) / 86400
        let key = "lastUptimeBubble"
        guard days > 10,
              (UserDefaults.standard.object(forKey: key) as? Date).map({ Date().timeIntervalSince($0) > 3 * 86400 }) ?? true else { return }
        UserDefaults.standard.set(Date(), forKey: key)
        Diagnostics.shared.log("Аптайм: \(days) дн. без перезагрузки")
        if let line = Phrases.uptime.randomElement() { say(String(format: line, days), duration: 5) }
    }

    /// Процессор > 80% дольше минуты — потеет (раз за эпизод); диск < 10% — реплика раз в день.
    private func checkLoad() {
        let now = CACurrentMediaTime()
        if let cpu = surroundings.cpuUsage() {
            if cpu > 0.8 {
                if hotSince == nil { hotSince = now }
                if let since = hotSince, now - since > 60, !hotReacted {
                    hotReacted = true
                    PetDiary.shared.add(.sweats)
                    Diagnostics.shared.log(String(format: "Нагрузка: процессор %.0f%% дольше минуты", cpu * 100))
                    engine.perform(.sweat, duration: 6)
                    ensureTimer()
                    say(oneOf: Phrases.hot, duration: 3)
                }
            } else if cpu < 0.6 {
                hotSince = nil
                hotReacted = false
            }
        }
        let dayKey = "lastDiskWarningDay"
        let today = Calendar.current.startOfDay(for: Date())
        if let free = surroundings.diskFreeFraction(), free < 0.1,
           (UserDefaults.standard.object(forKey: dayKey) as? Date).map({ $0 < today }) ?? true {
            UserDefaults.standard.set(Date(), forKey: dayKey)
            Diagnostics.shared.log(String(format: "Диск: свободно %.0f%%", free * 100))
            say(oneOf: Phrases.diskFull, duration: 5)
        }
    }

    /// Пока пет несёт курсор, курсор едет у него в лапках. Если пользователь сам
    /// сдвинул мышь (курсор не там, где его оставил пет), пет сразу отпускает.
    private func updateCarriedCursor() {
        guard engine.isCarryingCursor else {
            lastWarp = nil
            return
        }
        let mouse = NSEvent.mouseLocation
        if let w = lastWarp, hypot(mouse.x - w.x, mouse.y - w.y) > 4 {
            engine.dropCursor()
            lastWarp = nil
            return
        }
        // Лапки — верх кадра без места под шляпку (4 ряда сверху).
        let hand = NSPoint(x: engine.x.rounded(), y: (engine.y + CGFloat(Sprites.rows - 4) * pixel - 2).rounded())
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: hand.x, y: primaryHeight - hand.y))
        // После перемещения курсор иначе на мгновение «залипает».
        CGAssociateMouseAndMouseCursorPosition(1)
        lastWarp = hand
    }

    /// Пользователь переключился на приложение: пет бежит к его иконке в Dock.
    /// К Claude и Codex — всегда, к остальным — иногда, чтобы не мельтешить.
    private func appActivated(_ app: NSRunningApplication) {
        guard Settings.shared.interactionsEnabled, !isHidden, !isPaused,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let id = app.bundleIdentifier ?? ""
        let favorite = LaunchTarget.allCases.contains { $0.bundleIDs.contains(id) }
        let now = CACurrentMediaTime()
        guard now - lastAppTrip > (favorite ? 4 : 30) else { return }
        guard favorite || Double.random(in: 0..<1) < 0.35 else { return }
        refreshDock()
        guard let info = dockInfo, info.isOnScreen else { return }
        let appPath = app.bundleURL?.standardizedFileURL.path
        guard let icon = info.icons.first(where: { icon in
            if let p = icon.url?.standardizedFileURL.path, let appPath, p == appPath { return true }
            return icon.title != nil && icon.title == app.localizedName
        }) else { return }
        if engine.goToDockIcon(x: icon.frame.midX, world: world) {
            lastAppTrip = now
            ensureTimer()
        }
    }

    private func render() {
        // Вниз головой: на потолке (антигравитация), а 1 апреля — наоборот, на полу.
        view.upsideDown = aprilFools != engine.walkingOnCeiling
        let f = engine.frame
        let key = "\(f.rawValue)-\(engine.facingRight)"
        if key != lastFrameKey {
            view.image = sprites.image(f, facingRight: engine.facingRight)
            lastFrameKey = key
        }
        let size = window.frame.size
        let origin = NSPoint(x: (engine.x - size.width / 2).rounded(),
                             y: (engine.y - CGFloat(Sprites.contactOffsetRows(f)) * pixel - view.inset).rounded())
        if window.frame.origin != origin { window.setFrameOrigin(origin) }
    }

    // MARK: Мир: экраны и Dock

    private func refreshScreens() {
        world.screens = NSScreen.screens.map(\.frame)
    }

    private func screensChanged() {
        refreshScreens()
        refreshDock()
        engine.rescueIfNeeded(world: world)
        ensureTimer()
    }

    private func refreshDock() {
        lastDockRead = CACurrentMediaTime()
        refreshScreens()
        switch dockLocator.locate() {
        case .success(let info):
            dockFailures = 0
            dockInfo = info
            world.shelf = info.isOnScreen ? info.frame : nil
            world.iconCenters = info.iconFrames.map(\.midX)
        case .failure(let error):
            dockInfo = nil
            world.shelf = nil
            world.iconCenters = []
            guard requireDock else { return }
            if error == .notTrusted {
                onFatal?(error.message)
                return
            }
            dockFailures += 1
            if dockFailures >= 3 { onFatal?(error.message) }
        }
    }
}
