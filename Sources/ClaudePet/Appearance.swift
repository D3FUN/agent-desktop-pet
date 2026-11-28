import AppKit

/// Размер пета: сколько точек экрана в одном «пикселе» спрайта.
enum PetSize: String, CaseIterable, Identifiable {
    case small, normal, large

    var id: String { rawValue }
    var pixel: CGFloat { self == .small ? 3 : (self == .normal ? 4 : 5) }
    var title: String { self == .small ? "Маленький" : (self == .normal ? "Обычный" : "Крупный") }
}

/// Аксессуар поверх шляпки.
enum PetAccessory: String, CaseIterable, Identifiable {
    case none, glasses, sunglasses, scarf, bowtie, backpack
    /// Только от погоды, в списке не показывается.
    case umbrella
    /// «Авто»: сам меняется по сезону и погоде.
    case auto

    var id: String { rawValue }

    static var selectable: [PetAccessory] { [.auto, .none, .glasses, .sunglasses, .scarf, .bowtie, .backpack] }

    var title: String {
        switch self {
        case .none: return "Без аксессуара"
        case .glasses: return "Очки"
        case .sunglasses: return "Солнечные очки"
        case .scarf: return "Шарф"
        case .bowtie: return "Бабочка"
        case .backpack: return "Рюкзак"
        case .umbrella: return "Зонтик"
        case .auto: return "Авто (по сезону и погоде)"
        }
    }
}

/// Итоговый наряд пета с учётом праздников, сезона и погоды.
enum Appearance {
    enum Holiday { case newYear, birthday, halloween, aprilFools, friday13 }

    static func holiday(on date: Date = Date(), birthday: DateComponents?) -> Holiday? {
        let c = Calendar.current.dateComponents([.month, .day, .weekday], from: date)
        if let b = birthday, b.month == c.month, b.day == c.day { return .birthday }
        if (c.month == 12 && c.day == 31) || (c.month == 1 && (c.day ?? 0) <= 2) { return .newYear }
        if c.month == 10 && c.day == 31 { return .halloween }
        if c.month == 4 && c.day == 1 { return .aprilFools }
        if c.day == 13 && c.weekday == 6 { return .friday13 } // 6 — пятница
        return nil
    }

    /// Праздник с колпаком и конфетти (Новый год, день рождения).
    static func isFestive(_ h: Holiday?) -> Bool { h == .newYear || h == .birthday }

    /// Пасхалки включены и сегодня их день.
    static var easterEgg: Holiday? {
        guard Settings.shared.easterEggs else { return nil }
        let h = holiday(birthday: nil)
        return h == .halloween || h == .aprilFools || h == .friday13 ? h : nil
    }

    static func resolve(hat: PetHat, accessory: PetAccessory, festive: Bool,
                        birthday: DateComponents?, weather: WeatherKind?,
                        isNight: Bool, date: Date = Date()) -> (hat: PetHat, accessory: PetAccessory) {
        var outHat = hat
        let h = holiday(on: date, birthday: birthday)
        if festive, isFestive(h) { outHat = .party }
        if h == .halloween, Settings.shared.easterEggs { outHat = .pumpkin }
        guard accessory == .auto else { return (outHat, accessory) }

        // Погода важнее сезона.
        switch weather {
        case .rain?: return (outHat, .umbrella)
        case .cold?: return (outHat, .scarf)
        case .sunny?: return (outHat, isNight ? .none : .sunglasses)
        default: break
        }
        let month = Calendar.current.component(.month, from: date)
        switch month {
        case 12, 1, 2: return (outHat, .scarf)
        case 6, 7, 8: return (outHat, isNight ? .none : .sunglasses)
        default: return (outHat, .none)
        }
    }
}

/// Погода, упрощённая до того, что влияет на наряд пета.
enum WeatherKind: String {
    case clear, sunny, cloudy, rain, snow, cold
}
