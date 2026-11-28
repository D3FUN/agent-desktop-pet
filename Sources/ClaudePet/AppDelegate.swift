import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings.shared
    private let usage = UsageStore()
    private lazy var launcher = AppLauncher(settings: settings)
    private let settingsWindow = SettingsWindowController()
    private let diagnosticsWindow = DiagnosticsWindowController()
    private let shopWindow = ShopWindowController()
    private let albumWindow = AlbumWindowController()
    private lazy var weekChart = WeekChartWindowController(usage: usage)
    private lazy var home = HomeItems(pixel: settings.size.pixel)

    private var statusBar: StatusBarController!
    private var pet: PetController?
    private var friend: PetController?
    private var lastSize = Settings.shared.size
    private var lastFriendChat: CFTimeInterval = 0
    private lazy var chooser = ChooserController(interactive: true, refitOn: usageChanges)
    private lazy var tooltip = PanelController(interactive: false, refitOn: usageChanges)

    /// Почему пет сейчас не на рабочем столе, хотя пользователь этого хочет.
    private var fallbackReason: String?
    private var dockFailed = false
    private var petPaused = false
    private var petHidden = false
    private var lastTrusted = DockLocator.isTrusted
    private var trustTimer: Timer?
    private var hoverWork: DispatchWorkItem?
    private var usageSubscription: AnyCancellable?
    private let activity = AgentActivity()
    private let systemWatcher = SystemWatcher()
    private let effects = EffectsLayer()
    private let git = GitWatcher()
    private let waiting = WaitingWatcher()
    private let weather = WeatherService()
    private var lastCity = Settings.shared.weatherCity
    private var weatherWork: DispatchWorkItem?
    private var ball: Ball?
    private var critter: Critter?
    private var critterTimer: Timer?
    private var nextVisitor = Date().addingTimeInterval(.random(in: 300...900))
    private var lastAchievementCheck = Date.distantPast
    // Перерыв: с какого момента ввод идёт без пауз дольше 5 минут.
    private var activeSince = Date()
    private var lastBreakCall: Date?
    private var lastBreakCheck = Date.distantPast
    private var lastErrorReaction: CFTimeInterval = 0
    /// Окна лимитов, о которых уже предупредили (чтобы не повторять).
    private var warnedWindows = Set<String>()
    private var lastLimitEnergy: PetEnergy = .normal
    /// Время коммитов, замеченных с запуска (для итога сессии).
    private var commitTimes: [Date] = []
    /// Остаток самого исчерпанного окна лимитов (для колечка в menu bar).
    private var limitRemaining: Double?
    /// Окна, где лимита оставалось меньше 20% (ждём их сброса).
    private var lowWindows: [String: String] = [:]
    /// Окна, о прогнозе которых уже предупредили.
    private var forecastWarned = Set<String>()

    /// `--pet-without-dock`: показать пета без Accessibility (ходит только по полу). Для отладки.
    private let debugPetWithoutDock = CommandLine.arguments.contains("--pet-without-dock")

    private var usageChanges: AnyPublisher<Void, Never> {
        usage.$snapshot.map { _ in () }.eraseToAnyPublisher()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil) // уже запущен другой экземпляр
            return
        }
        Diagnostics.shared.log("Запуск: \(Bundle.main.bundlePath)")
        _ = PetProgress.shared.birthDate // запомнить дату первой установки
        Diagnostics.shared.stateProvider = { [weak self] in self?.diagnosticState() ?? [] }

        statusBar = StatusBarController()
        statusBar.onLeftClick = { [weak self] anchor in
            self?.toggleChooser(anchor: anchor, preferAbove: false)
        }
        statusBar.onHover = { [weak self] inside, _ in
            self?.hoverChanged(inside, preferAbove: false) { self?.statusBar.anchorRect ?? .zero }
        }
        statusBar.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }

        usage.start()
        // Опыт пета: токены из каждой свежей сводки.
        usageSubscription = usage.$snapshot.compactMap { $0 }.sink { [weak self] snap in
            let streakBefore = PetProgress.shared.streak
            PetProgress.shared.accrue(from: snap)
            let streakNow = PetProgress.shared.streak
            if streakNow > streakBefore, streakNow >= 2, let line = Phrases.streak.randomElement() {
                self?.pet?.say(String(format: line, streakNow), duration: 4)
            }
            self?.evaluateLimits(snap)
        }
        activity.onEvent = { [weak self] event in self?.handleActivity(event) }
        activity.start()
        systemWatcher.onNotification = { [weak self] frame in self?.pet?.noticeNotification(frame) }
        systemWatcher.onTrash = { [weak self] in self?.pet?.noticeTrash() }
        systemWatcher.onDownload = { [weak self] in self?.pet?.noticeDownload() }
        systemWatcher.onVolume = { [weak self] mounted in self?.pet?.noticeVolume(mounted) }
        systemWatcher.onScreenshot = { [weak self] in self?.pet?.noticeScreenshot() }
        systemWatcher.onClipboard = { [weak self] in self?.pet?.noticeClipboard() }
        systemWatcher.onNetwork = { [weak self] up in self?.pet?.noticeNetwork(up) }
        systemWatcher.onWake = { [weak self] in self?.pet?.noticeWake() }
        systemWatcher.onCamera = { [weak self] on in
            // Видеозвонок: петы прячутся, чтобы не мешать, и возвращаются после.
            self?.cameraOn = on
            self?.pet?.setAutoHidden("camera", on)
            self?.friend?.setAutoHidden("camera", on)
            self?.applyWorldVisibility()
            if !on { self?.pet?.noticeCameraOff() }
        }
        systemWatcher.onFullscreen = { [weak self] full in
            // Приложение или окно на весь экран: прячутся петы и все их вещи.
            self?.fullscreenOn = full
            self?.pet?.setAutoHidden("fullscreen", full)
            self?.friend?.setAutoHidden("fullscreen", full)
            self?.applyWorldVisibility()
        }
        systemWatcher.start()
        git.onReminder = { [weak self] status in
            let name = (status.folder as NSString).lastPathComponent
            self?.pet?.say("Не забудь коммит: \(status.changedFiles) изм. в «\(name)»", duration: 6)
        }
        git.onCommit = { [weak self] _ in
            self?.commitTimes.append(Date())
            PetDiary.shared.add(.commits)
            Shop.shared.earn(5, reason: "коммит")
            guard let self, self.settings.gitCelebrations else { return }
            self.pet?.celebrate()
            self.pet?.burst(.confetti, count: 30)
            self.pet?.say(oneOf: Phrases.commit, duration: 3)
        }
        git.start()
        waiting.onChange = { [weak self] waits in self?.pet?.updateWaiting(waits) }
        waiting.onSessionEnded = { [weak self] sid in self?.sessionEnded(sid) }
        waiting.start()
        Shop.shared.onFood = { [weak self] _ in self?.pet?.feed() }
        home.onMove = { [weak self] in self?.updateHome() }
        Shop.shared.onOwnedChange = { [weak self] in self?.syncHome() }
        Pomodoro.shared.onPhaseChange = { [weak self] phase in
            if phase == .rest { Shop.shared.earn(3, reason: "помодоро") }
            self?.pet?.setFocusing(phase == .work)
            switch phase {
            case .work: self?.pet?.say(oneOf: Phrases.pomodoroWork, duration: 3)
            case .rest:
                self?.pet?.celebrate()
                self?.pet?.say(oneOf: Phrases.pomodoroRest, duration: 5)
            case .off: self?.pet?.say(oneOf: Phrases.pomodoroDone, duration: 4)
            }
        }
        weather.onChange = { [weak self] kind in
            self?.pet?.weather = kind
        }
        weather.start()
        NotificationCenter.default.addObserver(forName: .petLevelUp, object: nil, queue: .main) { [weak self] note in
            let level = note.userInfo?["level"] as? Int ?? PetProgress.shared.level
            self?.pet?.celebrate()
            self?.pet?.burst(.confetti, count: 40)
            Sound.shared.play(.level)
            if [10, 15, 20].contains(level) {
                Diagnostics.shared.log("Эволюция: стадия \(Settings.reachedStage(level: level))")
                self?.pet?.say(oneOf: Phrases.evolved, duration: 5)
            } else {
                self?.pet?.say("Новый уровень: \(level)!", duration: 5)
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: .petSettingsChanged, object: nil)
        applyMode()

        // Разрешение выдаётся в Системных настройках: следим и переключаемся сами.
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.checkTrust()
            self.pet?.setAgentWorking(!self.activity.working.isEmpty)
            self.pet?.sessionCount = self.activity.sessions.count
            self.pet?.setModel(self.activity.claudeModel)
            self.pet?.setAgentGear(contextFill: self.activity.contextFill, edits: self.activity.editsThisTurn)
            self.pet?.updateWaiting(self.waiting.waits)
            self.pet?.checkReminders()
            self.updateMenuBarMood()
            self.updateClones()
            self.friendsChat()
            self.friendGames()
            self.git.folder = self.activity.claudeFolder
            self.dailyReportIfEvening()
            self.gameTick()
            self.checkBreak()
            self.checkHealth()
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        trustTimer = t

        if CommandLine.arguments.contains("--open-settings") { openSettings() }
    }

    // MARK: Режимы

    private var petAllowed: Bool { debugPetWithoutDock || DockLocator.isTrusted }

    private func applyMode() {
        if settings.desktopPetEnabled && petAllowed && !dockFailed {
            fallbackReason = nil
            if pet == nil {
                Diagnostics.shared.log("Режим: пет на рабочем столе")
                startPet()
            }
        } else {
            if pet != nil { Diagnostics.shared.log("Режим: menu bar") }
            stopPet()
            if !settings.desktopPetEnabled {
                fallbackReason = nil
            } else if !petAllowed {
                fallbackReason = "Нет доступа к Accessibility, поэтому пет живёт в menu bar"
            } else if fallbackReason == nil {
                fallbackReason = "Dock не определяется, поэтому пет живёт в menu bar"
            }
        }
    }

    private func startPet() {
        let p = PetController(requireDock: !debugPetWithoutDock)
        p.effects = effects
        p.onClick = { [weak self] frame in self?.toggleChooser(anchor: frame, preferAbove: true) }
        p.onSmokeBreak = { [weak self] in
            self?.friendJoins { pet, friend in
                guard friend.smoke() else { return }
                pet.say(oneOf: Phrases.smokeTalk, duration: 3)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { friend.say(oneOf: Phrases.smokeReply, duration: 2.5) }
            }
        }
        p.onDrink = { [weak self] in
            self?.friendJoins { pet, friend in
                guard friend.drink() else { return }
                pet.celebrate()
                friend.celebrate()
                friend.say(oneOf: Phrases.cheers, duration: 2)
            }
        }
        p.onFilePrompt = { [weak self] urls, frame in
            // Пути в кавычках, если в них пробелы; сам файл не читается.
            let paths = urls.map { $0.path.contains(" ") ? "\"\($0.path)\"" : $0.path }.joined(separator: " ")
            PetDiary.shared.add(.filePrompts)
            Diagnostics.shared.log("Файл в промпт: \(urls.count) шт. (⌥ + перетаскивание)")
            self?.toggleChooser(anchor: frame, preferAbove: true, prompt: paths)
        }
        p.onHover = { [weak self] inside, _ in
            self?.hoverChanged(inside, preferAbove: true) { self?.pet?.frame ?? .zero }
        }
        p.onContextMenu = { [weak self] event, view in
            guard let self else { return }
            self.tooltip.hide()
            NSMenu.popUpContextMenu(self.makeMenu(), with: event, for: view)
        }
        p.onStartedMoving = { [weak self] in
            self?.hoverWork?.cancel()
            self?.tooltip.hide()
        }
        p.onFatal = { [weak self] reason in
            // Откладываем: колбэк приходит из тика таймера самого пета.
            DispatchQueue.main.async { self?.petFailed(reason) }
        }
        pet = p
        p.start()
        if let snap = usage.snapshot { evaluateLimits(snap) }
        p.setAgentWorking(!activity.working.isEmpty)
        p.setFocusing(Pomodoro.shared.phase == .work)
        syncHome()
        p.weather = weather.current
        p.ball = ball
        p.onCritterCaught = { [weak self] in self?.removeCritter() }
        if settings.friendEnabled { startFriend() }
        p.setPaused(petPaused)
        if petHidden { p.setHidden(true) }
    }

    private func stopPet() {
        pet?.stop()
        pet = nil
        home.removeAll()
        // В menu bar не остаётся ничего: ни мячика, ни гостя, ни предметов игр.
        removeBall()
        removeCritter()
        gameProps.forEach { $0.remove() }
        gameProps = []
        clones?.remove()
        clones = nil
        stopFriend()
    }

    // MARK: Друг-пет

    private func startFriend() {
        guard friend == nil else { return }
        let f = PetController(requireDock: false, friend: true)
        f.effects = effects
        f.onClick = { [weak self] frame in self?.toggleChooser(anchor: frame, preferAbove: true) }
        f.onContextMenu = { [weak self] event, view in
            guard let self else { return }
            NSMenu.popUpContextMenu(self.makeMenu(), with: event, for: view)
        }
        friend = f
        f.onYawn = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.pet?.catchYawn() }
        }
        pet?.onYawn = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.friend?.catchYawn() }
        }
        f.start()
        f.setPaused(petPaused)
        if petHidden { f.setHidden(true) }
    }

    private func stopFriend() {
        friend?.stop()
        friend = nil
    }

    /// Встретились рядом и оба свободны — перекидываются парой фраз (не чаще раза в 90 с).
    private func friendsChat() {
        guard let p = pet, let f = friend, settings.chatterEnabled, p.isCalm, f.isCalm,
              abs(p.frame.midX - f.frame.midX) < 120, abs(p.frame.minY - f.frame.minY) < 8 else { return }
        let now = CACurrentMediaTime()
        guard now - lastFriendChat > 90 else { return }
        lastFriendChat = now
        let i = Int.random(in: 0..<min(Phrases.friend.count, Phrases.friendReply.count))
        p.say(Phrases.friend[i], duration: 2.5)
        PetDiary.shared.add(.chats)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.friend?.say(Phrases.friendReply[i], duration: 2.5)
        }
    }

    /// Друг подбегает к пету и через пару секунд делает то же самое (перекур, бокал).
    private func friendJoins(_ action: @escaping (PetController, PetController) -> Void) {
        guard let p = pet, let f = friend else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: p.footX, y: p.footY + 1)) }?.frame
        let side: CGFloat = p.footX < (screen?.midX ?? 0) ? 1 : -1
        f.chase(x: p.footX + side * 56)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let p = self?.pet, let f = self?.friend else { return }
            action(p, f)
        }
    }

    // MARK: Здоровье процесса

    private var lastHealthCheck = Date.distantPast

    /// Раз в 10 минут: замер потоков и портов в журнал, у опасной черты — перезапуск.
    private func checkHealth() {
        guard Date().timeIntervalSince(lastHealthCheck) > 600 else { return }
        lastHealthCheck = Date()
        if Health.check() { Health.relaunch() }
    }

    // MARK: Итог сессии

    /// Сессия Claude Code закрылась (отметка от хука SessionEnd): считаем по её логу в фоне
    /// длительность и токены, коммиты — замеченные за это время; пет отдаёт честь.
    private func sessionEnded(_ sid: String) {
        guard settings.sessionSummary else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let s = SessionSummary.compute(sessionID: sid) else { return }
            DispatchQueue.main.async {
                guard let self, s.tokens > 0, s.minutes >= 1 else { return }
                let commits = self.commitTimes.filter { $0 >= s.start && $0 <= s.end.addingTimeInterval(120) }.count
                var parts = [Fmt.duration(TimeInterval(s.minutes * 60)), "\(Fmt.tokens(s.tokens)) токенов"]
                if commits > 0 { parts.append(PetDiary.plural(commits, "коммит", "коммита", "коммитов")) }
                let text = "Сессия закрыта: " + parts.joined(separator: ", ")
                PetDiary.shared.add(.sessions)
                Diagnostics.shared.log(text)
                self.pet?.sessionSummary(text)
            }
        }
    }

    // MARK: Игры с другом

    private var lastFriendGame: CFTimeInterval = 0
    private var gameProps: [Prop] = []

    /// Встретились, оба свободны — раз в 2–4 минуты играют: чехарда, канат или мячик.
    private func friendGames() {
        guard settings.friendGames, let p = pet, let f = friend, p.isCalm, f.isCalm,
              abs(p.footX - f.footX) < 160, abs(p.footY - f.footY) < 8, gameProps.isEmpty else { return }
        let now = CACurrentMediaTime()
        guard now - lastFriendGame > .random(in: 120...240) else { return }
        lastFriendGame = now
        PetDiary.shared.add(.friendGames)
        switch Int.random(in: 0..<3) {
        case 0:
            Diagnostics.shared.log("Игра с другом: чехарда")
            guard p.leap(over: f.footX) else { return }
            p.say(oneOf: Phrases.leapfrog, duration: 2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let self, let p = self.pet, let f = self.friend else { return }
                _ = f.leap(over: p.footX)
            }
        case 1:
            Diagnostics.shared.log("Игра с другом: перетягивание каната")
            guard p.tug(toward: f.footX, duration: 3), f.tug(toward: p.footX, duration: 3) else { return }
            let a = min(p.footX, f.footX), b = max(p.footX, f.footX)
            let px = max(2, settings.size.pixel * 0.5)
            let rope = Prop(image: PropArt.rope(length: b - a, pixel: px), at: CGPoint(x: (a + b) / 2, y: p.footY + p.handHeight))
            gameProps = [rope]
            p.say(oneOf: Phrases.tug, duration: 2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self else { return }
                self.gameProps.forEach { $0.remove() }
                self.gameProps = []
                guard let p = self.pet, let f = self.friend else { return }
                let petWins = Bool.random()
                (petWins ? f : p).stumble()
                (petWins ? p : f).celebrate()
                (petWins ? p : f).say(oneOf: Phrases.tugWin, duration: 2)
            }
        default:
            Diagnostics.shared.log("Игра с другом: мячик")
            p.say(oneOf: Phrases.toss, duration: 1.5)
            tossBall(throws: 4, fromPet: true)
        }
    }

    /// Мячик летит дугой от одного пета к другому; каждый ловит и бросает обратно.
    private func tossBall(throws left: Int, fromPet: Bool) {
        guard left > 0, let p = pet, let f = friend else {
            gameProps.forEach { $0.remove() }
            gameProps = []
            return
        }
        let (from, to) = fromPet ? (p, f) : (f, p)
        let start = CGPoint(x: from.footX, y: from.headY), end = CGPoint(x: to.footX, y: to.headY)
        let ball = gameProps.first ?? Prop(image: PropArt.ball(pixel: max(2, settings.size.pixel * 0.6)), at: start)
        gameProps = [ball]
        let t0 = CACurrentMediaTime(), duration = 0.8
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            let k = min(1, (CACurrentMediaTime() - t0) / duration)
            let x = start.x + (end.x - start.x) * k
            let y = start.y + (end.y - start.y) * k + 90 * 4 * k * (1 - k)
            ball.move(to: CGPoint(x: x, y: y))
            guard k >= 1 else { return }
            t.invalidate()
            to.catchBall()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.tossBall(throws: left - 1, fromPet: !fromPet) }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func petFailed(_ reason: String) {
        guard pet != nil else { return }
        dockFailed = DockLocator.isTrusted // без доступа — ждём разрешения, а не считаем Dock сломанным
        fallbackReason = "\(reason), поэтому пет живёт в menu bar"
        Diagnostics.shared.log("Пет ушёл в menu bar: \(reason)")
        stopPet()
        applyMode()
    }

    // MARK: Claude и Codex: активность и лимиты

    private func handleActivity(_ event: AgentActivity.Event) {
        pet?.setAgentWorking(!activity.working.isEmpty)
        switch event {
        case .started(let agent):
            Diagnostics.shared.log("\(agent.rawValue) начал работу")
            pet?.agentStarted()
        case .finished(let agent):
            Diagnostics.shared.log("\(agent.rawValue) закончил ответ")
            PetDiary.shared.add(.answers)
            pet?.agentFinished(agent.rawValue)
        case .testResult(let passed):
            Diagnostics.shared.log("Claude Code: тесты/сборка — \(passed ? "успех" : "ошибка")")
            PetDiary.shared.add(passed ? .testsGreen : .testsRed)
            if settings.testReactions { pet?.checksFinished(passed: passed) }
        case .danger:
            Diagnostics.shared.log("Claude Code: опасная команда")
            PetDiary.shared.add(.dangers)
            if settings.dangerReaction { pet?.dangerCommand() }
        case .compacted(let agent):
            Diagnostics.shared.log("\(agent.rawValue) сжал контекст")
            PetDiary.shared.add(.compacts)
            if settings.compactReaction { pet?.agentForgot() }
        case .error:
            let now = CACurrentMediaTime()
            guard now - lastErrorReaction > 30 else { return }
            lastErrorReaction = now
            Diagnostics.shared.log("Ошибка инструмента в логе Claude Code")
            PetDiary.shared.add(.errors)
            pet?.agentError()
        }
    }

    /// Остаток лимитов → настроение пета и одно предупреждение на каждое окно при 20%.
    private func evaluateLimits(_ snap: UsageSnapshot) {
        var windows: [(key: String, name: String, remaining: Double)] = []
        if case .ok(let u) = snap.codex {
            for (w, name) in [(u.primary, "5 ч"), (u.secondary, "неделя")] {
                guard let w, !w.isExpired else { continue }
                let key = "codex-\(w.windowMinutes)-\(Int(w.resetsAt?.timeIntervalSince1970 ?? 0))"
                windows.append((key, "Codex · \(name)", max(0, 1 - w.usedPercent / 100)))
            }
        }
        if case .ok(let u) = snap.claude {
            if settings.claudeLimit5h > 0, u.blockActive {
                let key = "claude-5h-\(Int(u.blockStart?.timeIntervalSince1970 ?? 0))"
                windows.append((key, "Claude · 5 ч", max(0, 1 - Double(u.block.main) / Double(settings.claudeLimit5h))))
            }
            if settings.claudeLimitWeek > 0 {
                windows.append(("claude-week", "Claude · неделя", max(0, 1 - Double(u.week.main) / Double(settings.claudeLimitWeek))))
            }
        }
        // Окно снова наполнилось — можно будет предупредить ещё раз.
        for w in windows where w.remaining >= 0.3 { warnedWindows.remove(w.key) }

        // Прогноз: на сколько хватит остатка при расходе за последние 30 минут.
        var forecast: [String: Double] = [:]
        if case .ok(let u) = snap.codex {
            for (w, name) in [(u.primary, "5 ч"), (u.secondary, "неделя")] {
                guard let w, !w.isExpired else { continue }
                let key = "codex-\(w.windowMinutes)-\(Int(w.resetsAt?.timeIntervalSince1970 ?? 0))"
                if let m = LimitForecast.shared.codexMinutesLeft(key: key, used: w.usedPercent) { forecast["Codex · \(name)"] = m }
            }
        }
        if case .ok(let u) = snap.claude {
            if settings.claudeLimit5h > 0, u.blockActive,
               let m = LimitForecast.claudeMinutesLeft(timeline: u.timeline, used: u.block.main, limit: settings.claudeLimit5h) {
                forecast["Claude · 5 ч"] = m
            }
            if settings.claudeLimitWeek > 0,
               let m = LimitForecast.claudeMinutesLeft(timeline: u.timeline, used: u.week.main, limit: settings.claudeLimitWeek) {
                forecast["Claude · неделя"] = m
            }
        }
        LimitForecast.shared.update(forecast)
        if settings.forecastEnabled {
            for (name, m) in forecast where m < 30 && !forecastWarned.contains(name) {
                forecastWarned.insert(name)
                Diagnostics.shared.log("Прогноз: «\(name)» хватит ≈ на \(Int(m)) мин")
                pet?.say("\(name): при таком темпе лимита хватит ≈ на \(Int(m)) мин", duration: 6)
            }
            for name in forecastWarned where (forecast[name] ?? 999) > 60 { forecastWarned.remove(name) }
        }

        // Будильник лимитов: окно, где оставалось < 20%, сбросилось (пропало или снова полное).
        for w in windows where w.remaining < 0.2 { lowWindows[w.key] = w.name }
        for (key, name) in lowWindows {
            let now = windows.first { $0.key == key }
            guard now == nil || (now?.remaining ?? 0) > 0.8 else { continue }
            lowWindows[key] = nil
            Diagnostics.shared.log("Будильник лимитов: сбросилось окно «\(name)»")
            PetDiary.shared.add(.limitResets)
            if settings.limitAlarm {
                pet?.celebrate()
                pet?.say((Phrases.limitsBack.randomElement() ?? "Лимиты вернулись!") + " (\(name))", duration: 5)
            }
        }

        let minRemaining = windows.map(\.remaining).min() ?? 1
        limitRemaining = windows.isEmpty ? nil : minRemaining
        let energy: PetEnergy = minRemaining <= 0.02 ? .exhausted : (minRemaining < 0.2 ? .tired : .normal)
        pet?.limitEnergy = energy
        if energy == .exhausted && lastLimitEnergy != .exhausted {
            pet?.say(oneOf: Phrases.exhausted, duration: 5)
        } else if let w = windows.first(where: { $0.remaining < 0.2 && !warnedWindows.contains($0.key) }) {
            warnedWindows.insert(w.key)
            pet?.say("\(w.name): осталось \(Int((w.remaining * 100).rounded()))%", duration: 6)
        }
        lastLimitEnergy = energy
    }

    /// Настроение для значка: ждёт ответа → стучит, лимиты кончились → спит, голоден → грустит,
    /// агент работает → думает, навеселе → с кружкой, иначе обычный.
    private func updateMenuBarMood() {
        guard settings.menuBarMood else { return }
        let frame: PetFrame
        if !waiting.waits.isEmpty { frame = .knock1 }
        else if lastLimitEnergy == .exhausted { frame = .sleep1 }
        else if [.hungry, .starving].contains(PetProgress.shared.hunger) { frame = .sad }
        else if !activity.working.isEmpty { frame = .think2 }
        else if settings.barNights && Habits.drinksTonight(friend: false) >= 2 { frame = .drink2 }
        else { frame = .idle }
        statusBar.updateMood(frame: frame, remaining: limitRemaining, hat: settings.hat, color: settings.color)
    }

    @objc private func settingsChanged() {
        statusBar.updateIcon(hat: settings.hat, color: settings.color)
        updateMenuBarMood()
        if settings.weatherCity != lastCity {
            lastCity = settings.weatherCity
            // Ждём, пока город допишут, а не шлём запрос на каждую букву.
            weatherWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.weather.refresh() }
            weatherWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
        }
        if !settings.visitorsEnabled { removeCritter() }
        syncHome()
        // Размер окна пета задаётся при создании — пересоздаём петов.
        if settings.size != lastSize {
            lastSize = settings.size
            if pet != nil {
                stopPet()
                applyMode()
            }
        }
        if pet != nil {
            if settings.friendEnabled { startFriend() } else { stopFriend() }
        }
        applyMode()
    }

    private func checkTrust() {
        let trusted = DockLocator.isTrusted
        guard trusted != lastTrusted else { return }
        lastTrusted = trusted
        dockFailed = false
        fallbackReason = nil
        applyMode()
    }

    // MARK: Окно выбора и подсказка

    private func toggleChooser(anchor: NSRect, preferAbove: Bool, prompt: String = "") {
        hoverWork?.cancel()
        tooltip.hide()
        if chooser.isVisible && !prompt.isEmpty { chooser.hide() }
        if chooser.isVisible {
            chooser.hide()
            return
        }
        if chooser.closedJustNow && prompt.isEmpty { return }
        usage.refresh(ifOlderThan: 30)
        let view = ChooserView(launcher: launcher, usage: usage, onPick: { [weak self] target in
            self?.chooser.hide()
            self?.launcher.open(target)
            self?.pet?.say(oneOf: Phrases.launch, duration: 2)
            self?.pet?.celebrate()
        }, onPrompt: { [weak self] target, text in
            self?.chooser.hide()
            self?.pet?.celebrate()
            self?.launcher.sendPrompt(text, to: target) { pasted in
                self?.pet?.say(pasted ? "Вставил — проверь и отправь" : "Текст в буфере — вставь ⌘V", duration: 4)
            }
        }, initialPrompt: prompt)
        chooser.show(view, anchor: anchor, preferAbove: preferAbove)
    }

    private func hoverChanged(_ inside: Bool, preferAbove: Bool, anchor: @escaping () -> NSRect) {
        hoverWork?.cancel()
        guard inside else {
            tooltip.hide()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.chooser.isVisible else { return }
            // Пока пет летит или его тащат, подсказка не нужна.
            if preferAbove, self.pet?.isMoving == true { return }
            if preferAbove, self.pet?.hoverIsFromUser == false { return }
            self.usage.refresh(ifOlderThan: 30)
            self.pet?.hideBubble()
            self.tooltip.show(TooltipView(usage: self.usage, activity: self.activity, waiting: self.waiting), anchor: anchor(), preferAbove: preferAbove)
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    // MARK: Меню (правый клик по пету и по значку)

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        for target in LaunchTarget.allCases {
            let item = NSMenuItem(title: "Открыть \(target.title)", action: #selector(openTarget(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = target.rawValue
            let icon = launcher.icon(for: target)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        menu.addItem(.separator())

        if let reason = fallbackReason {
            let info = NSMenuItem(title: reason, action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
            if !DockLocator.isTrusted {
                menu.addItem(item("Выдать доступ к Accessibility…", #selector(requestAccess)))
            } else if dockFailed {
                menu.addItem(item("Попробовать снова", #selector(retryPet)))
            }
            menu.addItem(.separator())
        }

        let hatMenu = NSMenu()
        for hat in PetHat.allCases {
            let h = NSMenuItem(title: hat.title, action: #selector(selectHat(_:)), keyEquivalent: "")
            h.target = self
            h.representedObject = hat.rawValue
            h.state = settings.hat == hat ? .on : .off
            if !Achievements.shared.isAvailable(hat) {
                h.isEnabled = false
                h.title = "\(hat.title) — за достижение"
            }
            h.image = Sprites.image(.idle, facingRight: true, pixel: 1, hat: hat, color: settings.color)
            hatMenu.addItem(h)
        }
        let hatItem = NSMenuItem(title: "Шляпка", action: nil, keyEquivalent: "")
        hatItem.submenu = hatMenu
        menu.addItem(hatItem)

        if pet != nil {
            let react = item("Режим взаимодействия", #selector(toggleInteractions))
            react.state = settings.interactionsEnabled ? .on : .off
            menu.addItem(react)
            let typing = item("Печатать вместе со мной", #selector(toggleTyping))
            typing.state = settings.typingEnabled ? .on : .off
            menu.addItem(typing)
            let quiet = item("Тихий режим", #selector(toggleQuiet))
            quiet.state = settings.quietMode ? .on : .off
            menu.addItem(quiet)
            let pause = item("Пауза", #selector(togglePause))
            pause.state = petPaused ? .on : .off
            menu.addItem(pause)
            menu.addItem(item(petHidden ? "Показать пета" : "Скрыть пета", #selector(toggleHidden)))
        }

        let petMode = item("Пет на рабочем столе", #selector(selectPetMode))
        petMode.state = settings.desktopPetEnabled ? .on : .off
        let barMode = item("Только menu bar", #selector(selectMenuBarMode))
        barMode.state = settings.desktopPetEnabled ? .off : .on
        menu.addItem(petMode)
        menu.addItem(barMode)
        menu.addItem(.separator())

        if pet != nil {
            let level = PetProgress.shared.level
            let info = NSMenuItem(title: "Уровень \(level) · \(hungerText)", action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
            // Счётчики привычек за сегодня: у пета и у друга.
            let d = PetDiary.shared
            var habits: [String] = []
            if settings.smokeBreaks {
                var line = "🚬 \(Int(d.today(.smokes)))"
                if friend != nil { line += " / Codex \(Int(d.today(.friendSmokes)))" }
                habits.append(line)
            }
            if settings.barNights, d.today(.drinks) + d.today(.friendDrinks) > 0 {
                var line = "🍺 \(Int(d.today(.drinks)))"
                if friend != nil { line += " / Codex \(Int(d.today(.friendDrinks)))" }
                habits.append(line)
            }
            if !habits.isEmpty {
                let h = NSMenuItem(title: "Сегодня: " + habits.joined(separator: " · ") + " (всего 🚬 \(Int(d.total(.smokes))))", action: nil, keyEquivalent: "")
                h.isEnabled = false
                menu.addItem(h)
            }
            menu.addItem(item("Покормить 🍪", #selector(feedPet)))
            if Pomodoro.shared.isActive {
                menu.addItem(item("Остановить помодоро (осталось \(Pomodoro.shared.remainingText))", #selector(togglePomodoro)))
            } else {
                menu.addItem(item("Помодоро \(settings.pomodoroWork)/\(settings.pomodoroRest)", #selector(togglePomodoro)))
            }
            if settings.tricksEnabled {
                let tricks = NSMenu()
                for t in Trick.allCases {
                    let status = t.isMastered ? "освоен" : "чисто \(t.cleanCount) из 3"
                    let i = item("\(t.title) (\(status))", #selector(doTrick(_:)))
                    i.representedObject = t.rawValue
                    tricks.addItem(i)
                }
                let trickItem = NSMenuItem(title: "Трюки", action: nil, keyEquivalent: "")
                trickItem.submenu = tricks
                menu.addItem(trickItem)
            }
            let best = PetController.hideSeekBest.map { String(format: " (рекорд %.0f с)", $0) } ?? ""
            let seek = item("Прятки" + best, #selector(hideAndSeek))
            seek.isEnabled = pet?.isHideAndSeek != true
            menu.addItem(seek)
            let duck = item("Резиновая уточка 🦆", #selector(toggleDuck))
            duck.state = pet?.isDuckMode == true ? .on : .off
            menu.addItem(duck)
            if settings.antigravityEnabled {
                menu.addItem(item("Антигравитация (15 с)", #selector(antigravity)))
            }
            if settings.reminderSign {
                let n = Reminders.shared.all.count
                menu.addItem(item(n > 0 ? "Напоминание… (ждёт: \(n))" : "Напоминание…", #selector(addReminder)))
            }
            if settings.questsEnabled {
                let quests = NSMenu()
                for q in Quest.today {
                    let i = NSMenuItem(title: "\(q.isDone ? "✓" : "○") \(q.title) — \(q.progress)/\(q.goal)", action: nil, keyEquivalent: "")
                    i.isEnabled = false
                    quests.addItem(i)
                }
                let reward = NSMenuItem(title: "Награда: \(Quest.reward) 🪙 за каждый, +\(Quest.bonus) за все три", action: nil, keyEquivalent: "")
                reward.isEnabled = false
                quests.addItem(.separator())
                quests.addItem(reward)
                let done = Quest.today.filter(\.isDone).count
                let qi = NSMenuItem(title: "Квесты дня (\(done)/3)", action: nil, keyEquivalent: "")
                qi.submenu = quests
                menu.addItem(qi)
            }
            menu.addItem(item("Отчёт за сегодня", #selector(showReport)))
            menu.addItem(item("Дневник пета", #selector(showDiary)))
            menu.addItem(item("Достижения…", #selector(showAchievements)))
            if settings.treasuresEnabled { menu.addItem(item("Альбом находок…", #selector(openAlbum))) }
            if settings.dragonEgg && DragonEgg.hasEgg {
                let e = NSMenuItem(title: "🥚 Яйцо: вылупится через \(DragonEgg.daysLeft) раб. дн.", action: nil, keyEquivalent: "")
                e.isEnabled = false
                menu.addItem(e)
            }
            menu.addItem(item("Сохранить карточку…", #selector(saveCard)))
            if cookieGame == nil {
                menu.addItem(item("Лови печеньки (30 с, рекорд \(CookieGame.best))", #selector(startCookieGame)))
            }
            menu.addItem(item("Магазин… (🪙 \(Shop.shared.coins))", #selector(openShop)))
            menu.addItem(item(ball == nil ? "Кинуть мячик ⚽︎" : "Кинуть мячик ещё раз", #selector(throwBall)))
            if ball != nil { menu.addItem(item("Убрать мячик", #selector(removeBall))) }
            menu.addItem(.separator())
        }
        menu.addItem(item("График за неделю…", #selector(openWeekChart)))
        menu.addItem(item("Обновить лимиты", #selector(refreshUsage)))
        menu.addItem(item("Настройки…", #selector(openSettings), key: ","))
        menu.addItem(item("Диагностика…", #selector(openDiagnostics)))
        menu.addItem(.separator())
        menu.addItem(item("Выход", #selector(quit), key: "q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func openTarget(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let target = LaunchTarget(rawValue: raw) else { return }
        launcher.open(target)
    }

    @objc private func requestAccess() {
        DockLocator.requestTrust()
        DockLocator.openAccessibilitySettings()
    }

    @objc private func retryPet() {
        dockFailed = false
        fallbackReason = nil
        applyMode()
    }

    @objc private func selectHat(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let hat = PetHat(rawValue: raw) else { return }
        settings.hat = hat
    }

    @objc private func toggleInteractions() {
        settings.interactionsEnabled.toggle()
    }

    @objc private func toggleTyping() {
        settings.typingEnabled.toggle()
    }

    private var hungerText: String {
        switch PetProgress.shared.hunger {
        case .full: return "сыт"
        case .peckish: return "не против перекусить"
        case .hungry: return "голоден"
        case .starving: return "очень голоден"
        }
    }

    // MARK: Отчёт за день

    private var reportText: String {
        let diary = PetDiary.shared
        var lines = ["\(settings.displayName) докладывает. Сегодня:"]
        if case .ok(let c)? = usage.snapshot?.claude {
            lines.append(String(format: "Claude — %@ токенов (≈ $%.2f по ценам API)", Fmt.tokens(c.today.main), c.costToday))
            if let cups = Fmt.cappuccinos(c.costToday) { lines.append("сегодня сожгли на \(cups)") }
        }
        if case .ok(let x)? = usage.snapshot?.codex {
            lines.append("Codex — \(Fmt.tokens(x.tokensToday)) токенов")
        }
        lines.append("ответов агентов — \(Int(diary.today(.answers))), ошибок — \(Int(diary.today(.errors)))")
        return lines.joined(separator: "\n")
    }

    /// В 21:00 один раз за день пет сам показывает отчёт.
    private func dailyReportIfEvening() {
        let now = Date()
        guard Calendar.current.component(.hour, from: now) >= 21, pet != nil else { return }
        let day = Calendar.current.startOfDay(for: now)
        let key = "lastDailyReport"
        if let last = UserDefaults.standard.object(forKey: key) as? Date, last >= day { return }
        UserDefaults.standard.set(now, forKey: key)
        pet?.say(reportText, duration: 10)
    }

    @objc private func togglePomodoro() {
        if Pomodoro.shared.isActive { Pomodoro.shared.stop() } else { Pomodoro.shared.start() }
    }

    @objc private func showReport() {
        usage.refresh(ifOlderThan: 30)
        pet?.say(reportText, duration: 10)
    }

    // MARK: Домик

    /// Показывает купленные предметы домика (когда пет на рабочем столе).
    private func syncHome() {
        home.sync(owned: Shop.shared.owned, visible: settings.showHome && pet != nil && !worldHidden)
    }

    private func updateHome() {
        pet?.setHome(bedX: home.x(of: .bed), bowlX: home.x(of: .bowl))
    }

    // MARK: Клоны-субагенты

    private var clones: Clones?

    /// Пока работают субагенты Claude Code, рядом с петом бегают маленькие клоны (до 4).
    private func updateClones() {
        let n = settings.showSessions && pet != nil && !worldHidden ? min(4, activity.subagents) : 0
        if n == 0 {
            clones?.remove()
            clones = nil
            return
        }
        if clones == nil { clones = Clones(pixel: max(2, settings.size.pixel / 2), color: settings.color) }
        clones?.setCount(n) { [weak self] in self?.pet?.frame }
    }

    // MARK: Перерыв

    /// Раз в 30 с: сколько секунд не было ввода (системное значение, без разрешений).
    private func checkBreak() {
        let now = Date()
        guard now.timeIntervalSince(lastBreakCheck) >= 30 else { return }
        lastBreakCheck = now
        guard settings.breakMinutes > 0, let any = CGEventType(rawValue: UInt32.max) else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
        if idle >= 300 {
            if lastBreakCall != nil { Diagnostics.shared.log("Перерыв: пауза больше 5 минут, счёт заново") }
            activeSince = now
            lastBreakCall = nil
            return
        }
        let worked = now.timeIntervalSince(activeSince)
        guard worked >= Double(settings.breakMinutes * 60),
              lastBreakCall.map({ now.timeIntervalSince($0) > 20 * 60 }) ?? true else { return }
        lastBreakCall = now
        PetDiary.shared.add(.breaks)
        Diagnostics.shared.log("Перерыв: без паузы \(Int(worked / 60)) мин — пет зовёт размяться")
        pet?.callForBreak()
    }

    // MARK: Игра: достижения, мячик, гости

    private func gameTick() {
        let now = Date()
        if now.timeIntervalSince(lastAchievementCheck) > 30 {
            lastAchievementCheck = now
            for a in Achievements.shared.check() {
                Shop.shared.earn(20, reason: "достижение «\(a.title)»")
                pet?.celebrate()
                pet?.burst(.confetti, count: 40)
                let reward = a.reward.map { " Новая шляпка: «\($0.title)»" } ?? ""
                pet?.say("Достижение «\(a.title)»!\(reward)", duration: 6)
            }
        }
        // Квесты дня: награда за каждый выполненный и бонус за все три.
        if settings.questsEnabled {
            let result = Quest.checkCompleted()
            for q in result.fresh {
                Shop.shared.earn(Quest.reward, reason: "квест «\(q.title)»")
                Diagnostics.shared.log("Квест выполнен: \(q.title)")
                pet?.celebrate()
                pet?.burst(.sparkle, count: 12)
                pet?.say("Квест выполнен: \(q.title)! +\(Quest.reward) 🪙", duration: 5)
            }
            if result.allDone {
                Shop.shared.earn(Quest.bonus, reason: "все квесты дня")
                Diagnostics.shared.log("Все квесты дня выполнены")
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    self?.pet?.burst(.confetti, count: 40)
                    self?.pet?.say("Все квесты дня! Бонус +\(Quest.bonus) 🪙", duration: 5)
                }
            }
        }
        // Гость раз в 5–15 минут.
        if settings.visitorsEnabled, pet != nil, !worldHidden, critter == nil, now > nextVisitor {
            nextVisitor = now.addingTimeInterval(.random(in: 300...900))
            spawnCritter()
        }
        // Забытый мячик убираем через 3 минуты покоя.
        if let b = ball, b.isResting, CACurrentMediaTime() - b.lastMoved > 180 { removeBall() }
    }

    private func spawnCritter() {
        guard let p = pet, let screen = NSScreen.screens.first(where: { $0.frame.intersects(p.frame) })?.frame else { return }
        // Пятница 13-е: гость — чёрная кошка.
        let kind: Critter.Kind = Appearance.easterEgg == .friday13 ? .blackCat : (Bool.random() ? .mouse : .butterfly)
        Diagnostics.shared.log("Гость: \(kind)")
        let c = Critter(kind: kind, screen: screen, pixel: settings.size.pixel * 0.75)
        critter = c
        p.critter = c
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self, let c = self.critter else { return }
            if !c.step(dt: 1.0 / 30.0, fleeFrom: self.pet?.frame.midX) { self.removeCritter() }
        }
        RunLoop.main.add(t, forMode: .common)
        critterTimer = t
    }

    private func removeCritter() {
        critterTimer?.invalidate()
        critterTimer = nil
        critter?.remove()
        critter = nil
        pet?.critter = nil
    }

    @objc private func throwBall() {
        let mouse = NSEvent.mouseLocation
        let v = CGVector(dx: .random(in: -500...500), dy: .random(in: 200...600))
        if let b = ball {
            b.hold(at: mouse)
            b.throwWith(v)
        } else {
            let b = Ball(at: mouse, pixel: settings.size.pixel)
            ball = b
            pet?.ball = b
            b.throwWith(v)
        }
    }

    @objc private func removeBall() {
        ball?.remove()
        ball = nil
        pet?.ball = nil
    }

    private var cookieGame: CookieGame?

    @objc private func startCookieGame() {
        guard let p = pet, cookieGame == nil,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(p.frame) })?.frame else { return }
        let game = CookieGame(screen: screen, pixel: settings.size.pixel)
        game.petFrame = { [weak self] in self?.pet?.frame }
        game.chase = { [weak self] x in self?.pet?.chase(x: x) }
        game.onCatch = { [weak self] n, _ in
            PetDiary.shared.add(.cookies)
            self?.pet?.burst(.crumb, count: 4)
            self?.pet?.say("🍪 \(n)", duration: 1)
        }
        game.onEnd = { [weak self] n, record in
            Shop.shared.earn(n / 5, reason: "мини-игра")
            self?.pet?.celebrate()
            self?.pet?.say(record ? "Новый рекорд: \(n) 🍪!" : "Поймано \(n) 🍪, рекорд \(CookieGame.best)", duration: 5)
            self?.cookieGame = nil
        }
        cookieGame = game
        pet?.say("Лови печеньки! Веди курсор — я побегу за ним", duration: 3)
        game.start()
    }

    @objc private func saveCard() {
        PetCard.save()
    }

    @objc private func openWeekChart() {
        weekChart.show()
    }

    @objc private func openAlbum() {
        albumWindow.show()
    }

    @objc private func openShop() {
        shopWindow.show()
    }

    @objc private func showAchievements() {
        activateApp()
        let alert = NSAlert()
        alert.messageText = "Достижения пета"
        alert.informativeText = Achievements.shared.summary
        alert.runModal()
    }

    @objc private func showDiary() {
        pet?.say(PetDiary.shared.petSummary, duration: 10)
    }

    @objc private func hideAndSeek() {
        pet?.startHideAndSeek()
    }

    @objc private func toggleDuck() {
        pet?.toggleDuck()
    }

    @objc private func antigravity() {
        pet?.startAntigravity()
    }

    @objc private func doTrick(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = Trick(rawValue: raw) else { return }
        pet?.doTrick(t)
    }

    @objc private func addReminder() {
        guard let r = Reminders.ask() else { return }
        Reminders.shared.add(r)
        pet?.say("Запомнил! Напомню в \(r.date.formatted(date: .omitted, time: .shortened))", duration: 3)
    }

    @objc private func feedPet() {
        pet?.feed()
    }

    @objc private func toggleQuiet() {
        settings.quietMode.toggle()
        Diagnostics.shared.log("Тихий режим: \(settings.quietMode ? "включён" : "выключен")")
    }

    @objc private func togglePause() {
        petPaused.toggle()
        pet?.setPaused(petPaused)
        friend?.setPaused(petPaused)
    }

    @objc private func toggleHidden() {
        petHidden.toggle()
        pet?.setHidden(petHidden)
        friend?.setHidden(petHidden)
        applyWorldVisibility()
    }

    // MARK: Видимость вещей вокруг пета

    private var cameraOn = false
    private var fullscreenOn = false
    /// Петы скрыты (полный экран, видеозвонок или «Скрыть пета») — вещи прячутся вместе с ними.
    private var worldHidden: Bool { cameraOn || fullscreenOn || petHidden }

    /// Домик, мячик, гость, клоны и предметы игр с другом — следом за петом.
    private func applyWorldVisibility() {
        syncHome()
        updateClones()
        if worldHidden {
            ball.map { $0.window.orderOut(nil) }
            removeCritter()
            gameProps.forEach { $0.remove() }
            gameProps = []
        } else if let b = ball {
            b.window.orderFrontRegardless()
        }
    }

    @objc private func selectPetMode() {
        dockFailed = false
        fallbackReason = nil
        if settings.desktopPetEnabled { applyMode() } else { settings.desktopPetEnabled = true }
        if !petAllowed { requestAccess() }
    }

    @objc private func selectMenuBarMode() {
        settings.desktopPetEnabled = false
    }

    @objc private func refreshUsage() {
        usage.refresh()
    }

    @objc private func openDiagnostics() {
        diagnosticsWindow.show()
    }

    /// Снимок состояния для окна «Диагностика».
    private func diagnosticState() -> [(String, String)] {
        var rows: [(String, String)] = [
            ("Подпись", Diagnostics.signature),
            ("Где установлено", Diagnostics.installLocation),
            ("Автозапуск", LaunchAtLogin.statusText),
            ("Доступ Accessibility", DockLocator.isTrusted ? "выдан" : "нет"),
            ("Здоровье процесса", "потоков \(Health.threadCount()), портов \(Health.portCount()) (журнал ~/.claude-pet/health.log)"),
            ("Где живёт пет", pet != nil ? "рабочий стол" : "menu bar\(fallbackReason.map { " — \($0)" } ?? "")"),
            ("Режим поведения", settings.interactionsEnabled ? "Взаимодействие" : "Обычный"),
            ("Пауза / скрыт", "\(petPaused ? "пауза" : "нет") / \(petHidden ? "скрыт" : "нет")"),
            ("Агенты сейчас", activity.working.isEmpty ? "не работают" : activity.working.map(\.rawValue).sorted().joined(separator: ", ")),
            ("Папка Claude Code", activity.claudeFolder ?? "—"),
            ("Лимиты обновлены", usage.snapshot.map { Fmt.clock($0.updated) } ?? "ещё нет"),
            ("Погода", weather.status),
        ]
        if let p = pet { rows += p.diagnosticRows }
        return rows
    }

    @objc private func openSettings() {
        settingsWindow.show(launcher: launcher)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
