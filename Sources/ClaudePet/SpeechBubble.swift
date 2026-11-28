import AppKit
import SwiftUI

/// Облачко с короткой фразой над петом. Не ловит мышь и не забирает фокус.
final class SpeechBubble {
    private let panel: NSPanel
    private let host: NSHostingView<BubbleView>
    private var hideWork: DispatchWorkItem?
    private(set) var text: String?

    init() {
        host = NSHostingView(rootView: BubbleView(text: ""))
        // Иначе NSHostingView сам подгоняет окно под минимальную ширину (узкое и высокое облачко).
        host.sizingOptions = []
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = host
    }

    var isVisible: Bool { panel.isVisible }

    func show(_ text: String, above anchor: NSRect, duration: TimeInterval) {
        self.text = text
        host.rootView = BubbleView(text: text)
        // fittingSize даёт минимальную ширину, и текст переносится чуть ли не по слову.
        // Ширину считаем по длине строки (не больше 230 pt), высоту — под эту ширину.
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let longest = text.split(separator: "\n").map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let width = min(224, max(60, ceil(longest) + 28))
        // Высота: текст при этой ширине + отступы (6+6) + хвостик (7) + поля (2+2).
        let textHeight = (text as NSString).boundingRect(
            with: NSSize(width: width - 28, height: 2000),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]).height
        let height = ceil(textHeight) + 12 + 7 + 4 + 2
        panel.setContentSize(NSSize(width: width, height: height))
        reposition(above: anchor)
        panel.orderFrontRegardless()
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    /// Облачко едет над петом, пока тот двигается.
    func reposition(above anchor: NSRect) {
        guard text != nil else { return }
        let size = panel.frame.size
        var origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.maxY - 6)
        if let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) {
            let f = screen.visibleFrame
            origin.x = min(max(origin.x, f.minX + 4), f.maxX - size.width - 4)
            origin.y = min(origin.y, f.maxY - size.height)
        }
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    func hide() {
        hideWork?.cancel()
        text = nil
        panel.orderOut(nil)
    }
}

struct BubbleView: View {
    let text: String

    var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.black)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.25), lineWidth: 1))
                )
            // Хвостик облачка вниз, к пету.
            BubbleTail()
                .fill(Color.white)
                .overlay(BubbleTail().stroke(Color.black.opacity(0.25), lineWidth: 1))
                .frame(width: 12, height: 7)
                .offset(y: -1)
        }
        .frame(maxWidth: 220)
        .padding(2)
    }
}

private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}

/// Фразы пета по ситуациям.
enum Phrases {
    static let idle = ["Чем займёмся?", "Хорошо сидим", "Я тут, если что", "Пойду прогуляюсь", "%name% на посту!",
                       "Меня зовут %name%, если что",
                       "Интересно, что в том окне…", "Мур… то есть бип", "Люблю этот Dock"]
    static let launch = ["Поехали!", "Открываю!", "Уже бегу!"]
    static let night = ["Уже поздно…", "Пора спать", "Зеваю…"]
    static let morning = ["Доброе утро!", "Кофе?", "Новый день!"]
    static let lowBattery = ["Батарейка садится…", "Подзарядиться бы", "Сил мало…"]
    static let charging = ["Ура, зарядка!", "Вкусное электричество"]
    static let music = ["Обожаю эту песню!", "Танцуем!", "♪ ♫ ♪"]
    static let thinking = ["Думаю…", "Claude работает…", "Секунду…"]
    static let done = ["Готово!", "Ответ готов!", "Claude закончил!"]
    static let error = ["Ой, ошибка…", "Что-то сломалось", "Не получилось…"]
    static let tired = ["Лимиты почти всё…", "Устал…", "Надо беречь токены"]
    static let exhausted = ["Лимит закончился, сплю", "Разбудите после сброса"]
    static let hungry = ["Есть хочу!", "Покорми меня 🍪", "Где печеньки?"]
    static let fed = ["Ням!", "Вкусно!", "Спасибо!", "%name% наелся!"]
    static let notification = ["Что там пришло?", "Уведомление!", "Ой, письмо?"]
    static let trash = ["Прощай, файл!", "В корзину!", "Уборка!"]
    static let friend = ["Привет, Codex!", "Как дела?", "Пойдём гулять?", "Видел новый коммит?"]
    static let friendReply = ["Привет!", "Нормально!", "Погнали!", "Видел, огонь!"]
    static let screenshot = ["Чииз!", "Я фотогеничный!", "Снимаю позу!"]
    static let clipboard = ["Подержу!", "Скопировано!", "Держу крепко"]
    static let offline = ["Интернет пропал…", "Нет сети…"]
    static let online = ["Интернет вернулся!", "Сеть есть!"]
    static let cameraOff = ["Звонок закончился?", "Я вернулся!"]
    static let waitingPermission = ["%agent% ждёт разрешения · %project%", "Тук-тук! %agent% просит подтвердить (%project%)"]
    static let waitingInput = ["%agent% ждёт твоего ответа · %project%", "%agent% закончил и ждёт тебя (%project%)"]
    static let download = ["Посылка пришла!", "Несу загрузку 📦", "Тяжёленькая!"]
    static let headphones = ["Наушники! Я тоже свои надену", "Музыку слушаем? 🎧"]
    static let uptime = ["Мы не выключались %d дн., я устал", "%d дн. без перезагрузки… может, отдохнём?"]
    static let lovedFood = ["Вкуснятина! Мой любимый формат", "Ммм, текст! 💕", "Ещё такого!"]
    static let dryFood = ["Суховато…", "Бумажное какое-то", "Можно водички?"]
    static let heavyFood = ["Объелся…", "Ох, тяжёлый архив", "Больше не влезет"]
    static let limitsBack = ["Лимиты вернулись!", "Ура, лимиты снова полные!", "Подъём! Лимиты вернулись"]
    static let petBirthday = ["Мне сегодня %d! 🎂", "С днём рождения меня! %d 🎂"]
    static let evolved = ["Я эволюционировал!", "Смотри, что у меня выросло!", "%name% стал взрослее"]
    static let forgot = ["Всё забыл…", "О чём мы говорили?", "Контекст сжат, память чиста", "Кто я? Ах да, %name%"]
    static let hot = ["Жарко… процессор кипит!", "Уф, нагрузка!", "Кто-то гоняет процессор"]
    static let diskFull = ["Диск почти полный — меньше 10% места", "Место на диске заканчивается"]
    static let pomodoroWork = ["Фокус! Я засекаю время", "Работаем, %name% следит за часами"]
    static let pomodoroRest = ["Перерыв! Отдохни пару минут", "Готово, можно передохнуть"]
    static let pomodoroDone = ["Помодоро закончен — за работу!", "Отдохнули? Поехали дальше!"]
    static let breakTime = ["Пора размяться!", "Встань, потянись — я с тобой", "Перерыв! Глазам тоже нужен отдых",
                            "%name% зевает… может, отдохнём?"]
    static let commit = ["Коммит! 🎉", "Ещё один коммит!", "Сохранили — молодцы!", "%name% гордится коммитом"]
    static let streak = ["Серия: %d дн. подряд!", "Уже %d дн. подряд вместе!", "%d дн. подряд — огонь!"]
    static let petted = ["Мурр…", "Ещё!", "Приятно!", "%name% доволен"]
    static let wake = ["С возвращением!", "Я скучал!", "Доброе… снова!", "%name% снова с тобой!"]
    static let contextFull = ["Бачок почти полный — скоро сжатие", "Контекст на исходе!", "Ещё чуть-чуть, и всё забуду"]
    static let danger = ["Ой-ой… я не смотрю 🙈", "Опасная команда! Ты уверен?", "Закрываю глаза…"]
    static let testsGreen = ["Тесты зелёные! ✅", "Собралось!", "Всё прошло — красота"]
    static let testsRed = ["Красные… 🔴", "Не собралось", "Тесты упали, держись"]
    static let seekStart = ["Считаю до трёх… Раз, два, три — ищи!", "Прячусь! Найди меня 🙈", "Чур, не подглядывать!"]
    static let seekGiveUp = ["Не нашёл? Я был здесь!", "Сдаёшься? Вот он я!"]
    static let photo = ["Щёлк! Это фото дня 📸", "Отличный кадр — в альбом!", "Запечатлел для истории 📸"]
    static let eggFound = ["Яйцо! Что же из него вылупится?", "Ого, настоящее яйцо! Буду высиживать"]
    static let dragonHatched = ["Вылупился дракончик! 🐉", "Смотри — у меня дракончик!"]
    static let watered = ["Спасибо, цветок доволен! 💧", "Полили — растём!", "Буль-буль 💧"]
    static let flowerThirsty = ["Цветок завял — полей его кликом", "Цветочек просит пить 💧"]
    static let duckStart = ["Рассказывай, я слушаю 🦆", "Уточка готова. Что сломалось?", "Объясняй по шагам 🦆"]
    static let duckEnd = ["Ну что, нашёл баг?", "Уточка всегда помогает!", "Кря. Обращайся 🦆"]
    static let campfireStart = ["Пока тебя нет — разведу костёр 🔥", "Погреюсь, пока жду"]
    static let campfireOut = ["С возвращением! Тушу костёр", "Ты вернулся! Костёр больше не нужен"]
    static let volumeIn = ["Флешка приехала! 💾", "Новый диск — я его привёз!", "Би-бип, доставка диска"]
    static let volumeOut = ["Пока, флешка!", "Диск уехал — счастливого пути!", "Возвращайся!"]
    static let howl = ["Аууу! 🌕", "Ау-у-у-у!", "Полнолуние… аууу!"]
    static let darkOn = ["Темно! Надену пижаму", "Ночной режим — пижамная вечеринка", "Уже ночь? Пижама!"]
    static let darkOff = ["Светло! Переодеваюсь", "Доброе утро, пижаму снимаю"]
    static let sneeze = ["Апчхи!", "Апчхи! Где мой шарф?", "Апч… апчхи!"]
    static let monday = ["Понедельник… опять", "Кто придумал понедельники?", "Ещё бы денёк выходных"]
    static let jokes = [
        "Программист ставит на тумбочку два стакана: с водой — если захочет пить, пустой — если не захочет.",
        "— Как дела? — 200 OK.",
        "Работает — не трогай. Не работает — тоже лучше не трогай, пока не выпьешь кофе.",
        "Есть 10 типов людей: те, кто понимает двоичную систему, и те, кто нет.",
        "Сначала было слово. Потом пришёл линтер и сказал, что слово слишком длинное.",
        "— Почему ты всё время в наушниках? — Чтобы не слышать, как падает прод.",
        "Оптимист: стакан наполовину полон. Пессимист: наполовину пуст. Программист: стакан в два раза больше, чем нужно.",
        "Мой код не глючит. Он просто проявляет фичи, о которых я не просил.",
        "Сложнее всего в программировании — придумывать имена переменным и инвалидировать кэш. И ошибки на единицу.",
        "Тестировщик заходит в бар и заказывает 0 пив, 999999 пив, −1 пиво и ящерицу.",
        "Ушёл в отпуск без ноутбука. Теперь у меня есть ноутбук, который ушёл в отпуск без меня.",
        "Ничто так не постоянно, как временный костыль.",
        "Git blame показал на меня. Зря я его спрашивал.",
        "Пятница. Деплой. Выходные кончились, не начавшись.",
        "Claude, напиши код без багов. — Хорошо, вот пустой файл.",
    ]
    static let smokeStart = ["Пойду на перекур", "Перекур! Пять минут", "Покурим, подумаем"]
    static let smokeTalk = ["Опять этот рефакторинг…", "Говорят, лимиты урежут", "Кто вообще пишет такие тесты?", "Вот выйдем на пенсию…"]
    static let smokeReply = ["Не говори…", "Ага, слышал", "Я бы всё переписал", "Мечты…"]
    static let quitSmoking = ["Восемь перекуров за день — хватит. Лучше разомнусь", "Всё, бросаю! Ну, до завтра"]
    static let cough = ["Кхе-кхе…", "Кхе… надо бы бросать"]
    static let barFriday = ["Пятница! По пиву? 🍺", "Неделя позади — чин-чин!"]
    static let barSaturday = ["Суббота! Отдыхаем 🍺", "Выходной — можно и по одной"]
    static let drinkMore = ["Ещё по одной?", "Хорошо сидим…", "Ну, за код без багов!"]
    static let cheers = ["Чин-чин!", "За нас!", "Будем!"]
    static let enough = ["Мне хватит. Дальше только вода 💧", "Всё, я на воде"]
    static let hiccup = ["Ик!", "Ик… простите", "Ик! Хе-хе"]
    static let hangover = ["Голова раскалывается… 💧", "Больше не пью. До пятницы", "Где моя водичка?"]
    static let caret = ["Посижу тут, посмотрю, как пишешь", "Я рядом с курсором!", "Пиши-пиши, я тут"]
    static let snowman = ["Слепил снеговика! ☃️", "Смотри, снеговик!"]
    static let leafPile = ["Сгрёб кучу листьев!", "Шурх-шурх — куча готова!"]
    static let fishStart = ["Порыбачу-ка…", "Тихо, клюёт!", "Ловись, рыбка!"]
    static let fishCaught = ["Рыбка! Ням 🐟", "Поймал! На обед!", "Какая большая!"]
    static let bootCaught = ["Старый ботинок…", "Опять ботинок?!", "Ну хоть не носок"]
    static let doodle = ["Смотри, что нарисовал!", "Шедевр!", "Я художник 🖍"]
    static let leapfrog = ["Чехарда!", "Оп — через тебя!", "Прыг-скок!"]
    static let tug = ["Тянем-потянем!", "Канат! Кто сильнее?", "Не отдам!"]
    static let tugWin = ["Победа!", "Я сильнее!"]
    static let toss = ["Лови!", "Пас!", "Держи мячик!"]
    static let yawn = ["*зевает*", "Ааа-уу… заразно", "Ой, и я зеваю"]
    static let snailHello = ["У меня теперь есть улитка!", "Знакомься: моя улитка 🐌"]
    static let treasureSpotted = ["Ой, что там блестит?", "Находка!", "Чур моё!"]
    static let antigravityStart = ["Гравитация отключена!", "Я лечу-у-у!", "Хожу по потолку!"]
    static let antigravityEnd = ["Ой-ой, гравитация вернулась!", "Голова кружится…"]
    static let jelly = ["Боинг!", "Я резиновый!", "Пружинка!", "Ой, щекотно!"]
    static let trickClean = ["Та-да!", "Чисто!", "Аплодисменты!", "%name% — акробат!"]
    static let trickFail = ["Ой… не вышло", "Ещё потренируюсь", "Почти получилось!", "Голова кругом…"]
    static let trickMastered = ["Трюк освоен!", "Теперь умею это идеально!"]
    static let reminderDone = ["Понял, убираю табличку", "Хорошо, напоминание снято"]
    static let noteLeft = ["Я оставил тебе записку 📝 — кликни по ней", "Доброе утро! Кликни по записке", "Почитай записку — кликни!"]
    static let towerStart = ["Долго думает… построю башню", "Пока ждём — строю!", "Кубик за кубиком"]
    static let towerFall = ["Башня рухнула — ответ готов!", "Бабах! Готово!", "Конфетти в честь ответа!"]
}
