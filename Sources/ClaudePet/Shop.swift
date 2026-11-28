import AppKit
import SwiftUI

/// Товары магазина. Еда тратится сразу, остальное покупается один раз.
enum ShopItem: String, CaseIterable, Identifiable {
    case cookie, cake, chefHat, bowHat, bowl, rug, bed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cookie: return "🍪 Печенька"
        case .cake: return "🎂 Торт"
        case .chefHat: return "👨‍🍳 Поварской колпак"
        case .bowHat: return "🎀 Бантик"
        case .bowl: return "🥣 Миска для домика"
        case .rug: return "🟫 Коврик для домика"
        case .bed: return "🛏 Кроватка для домика"
        }
    }

    var price: Int {
        switch self {
        case .cookie: return 5
        case .cake: return 15
        case .chefHat: return 30
        case .bowHat: return 25
        case .bowl: return 10
        case .rug: return 15
        case .bed: return 20
        }
    }

    var isFood: Bool { self == .cookie || self == .cake }

    /// Шляпка, которую открывает покупка.
    var hat: PetHat? {
        switch self {
        case .chefHat: return .chef
        case .bowHat: return .bow
        default: return nil
        }
    }

    var section: String {
        if isFood { return "Еда" }
        if hat != nil { return "Шляпки" }
        return "Домик"
    }
}

/// Кошелёк и покупки (UserDefaults).
final class Shop: ObservableObject {
    static let shared = Shop()

    private let defaults = UserDefaults.standard
    @Published private(set) var coins: Int
    @Published private(set) var owned: Set<ShopItem>
    /// Покупка еды — накормить пета (выставляет AppDelegate).
    var onFood: ((ShopItem) -> Void)?
    /// Изменилось, что куплено (домик, шляпки).
    var onOwnedChange: (() -> Void)?

    private init() {
        coins = defaults.integer(forKey: "shopCoins")
        owned = Set((defaults.stringArray(forKey: "shopOwned") ?? []).compactMap(ShopItem.init(rawValue:)))
        // Стартовый подарок: первая покупка — в первый же день.
        if !defaults.bool(forKey: "shopStarterBonus") {
            defaults.set(true, forKey: "shopStarterBonus")
            coins += 10
            defaults.set(coins, forKey: "shopCoins")
        }
    }

    func earn(_ n: Int, reason: String) {
        guard n > 0 else { return }
        coins += n
        defaults.set(coins, forKey: "shopCoins")
        Diagnostics.shared.log("Монеты: +\(n) (\(reason)), всего \(coins)")
    }

    func canBuy(_ item: ShopItem) -> Bool { coins >= item.price && (item.isFood || !owned.contains(item)) }

    func buy(_ item: ShopItem) {
        guard canBuy(item) else { return }
        coins -= item.price
        defaults.set(coins, forKey: "shopCoins")
        Diagnostics.shared.log("Магазин: куплено «\(item.title)» за \(item.price)")
        PetDiary.shared.add(.purchases)
        if item.isFood {
            onFood?(item)
        } else {
            owned.insert(item)
            defaults.set(owned.map(\.rawValue), forKey: "shopOwned")
            if let hat = item.hat { Settings.shared.hat = hat }
            onOwnedChange?()
        }
    }

    func isOwned(_ hat: PetHat) -> Bool {
        guard let item = ShopItem.allCases.first(where: { $0.hat == hat }) else { return true }
        return owned.contains(item)
    }
}

// MARK: - Окно магазина

final class ShopWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ShopView()))
            w.title = "Магазин пета"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        window?.level = .floating
        activateApp()
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if NSApp.isActive { window?.level = .normal }
    }
}

struct ShopView: View {
    @ObservedObject private var shop = Shop.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("🪙 \(shop.coins)").font(.title2.bold())
                Spacer()
                Text("Монеты: 1 за 100 тыс. токенов, 5 за коммит, 3 за помодоро, 20 за достижение")
                    .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.trailing)
            }
            ForEach(["Еда", "Шляпки", "Домик"], id: \.self) { section in
                Text(section).font(.headline)
                ForEach(ShopItem.allCases.filter { $0.section == section }) { item in
                    HStack {
                        Text(item.title)
                        Spacer()
                        if !item.isFood && shop.owned.contains(item) {
                            Text("куплено").foregroundColor(.secondary)
                        } else {
                            Button("Купить за \(item.price)") { shop.buy(item) }
                                .disabled(!shop.canBuy(item))
                        }
                    }
                }
            }
            Text("Еда сразу достаётся пету. Предметы домика появляются на полу — их можно перетащить мышью.")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(16)
        .frame(width: 440)
    }
}
