import AppKit
import SwiftUI

/// Находки на полу: раз в 2–4 часа появляется пиксельный предмет, пет подбирает его.
/// Всё найденное — в окне «Альбом»; за редкие — достижения.
enum Treasure: String, CaseIterable, Identifiable {
    case mushroom, coin, shell, acorn, feather, gem, key, star, goldenCookie, egg

    var id: String { rawValue }

    enum Rarity: Int { case common, uncommon, rare, legendary }

    var rarity: Rarity {
        switch self {
        case .mushroom, .coin, .shell: return .common
        case .acorn, .feather: return .uncommon
        case .gem, .key, .star: return .rare
        case .goldenCookie, .egg: return .legendary
        }
    }

    var title: String {
        switch self {
        case .mushroom: return "Грибок"
        case .coin: return "Монетка"
        case .shell: return "Ракушка"
        case .acorn: return "Жёлудь"
        case .feather: return "Пёрышко"
        case .gem: return "Кристалл"
        case .key: return "Старый ключ"
        case .star: return "Упавшая звезда"
        case .goldenCookie: return "Золотая печенька"
        case .egg: return "Яйцо дракончика"
        }
    }

    var rarityTitle: String {
        switch rarity {
        case .common: return "обычная"
        case .uncommon: return "необычная"
        case .rare: return "редкая"
        case .legendary: return "легендарная"
        }
    }

    /// Рисунок 6×6 (цвета из PropArt).
    var pattern: [String] {
        switch self {
        case .mushroom: return [".RRRR.", "RWRRWR", "RRRRRR", "..WW..", "..WW..", ".WWWW."]
        case .coin: return [".YYYY.", "YyYYyY", "YYyyYY", "YYyyYY", "YyYYyY", ".YYYY."]
        case .shell: return ["..PP..", ".PWPP.", "PPWPWP", "PWPWPP", "PPPPPP", ".P..P."]
        case .acorn: return ["..n...", ".nnnn.", "nnnnnn", ".NNNN.", ".NNNN.", "..NN.."]
        case .feather: return ["....W.", "...WC.", "..WCW.", ".WCW..", "WCW...", "G....."]
        case .gem: return [".CCCC.", "CWCCCC", "CCWCCC", ".CCCC.", "..CC..", "......"]
        case .key: return [".YY...", "Y..Y..", ".YY...", "..YYYY", "...Y.Y", "......"]
        case .star: return ["..Y...", "..Y...", "YYYYY.", ".YYY..", ".Y.Y..", "......"]
        case .goldenCookie: return [".YYYY.", "YyYYYY", "YYYyYY", "YyYYyY", "YYYYYY", ".YYYY."]
        case .egg: return DragonEgg.pattern
        }
    }

    func image(pixel: CGFloat) -> NSImage { PropArt.image(pattern, pixel: pixel) }

    /// Случайная находка: 60% обычная, 28% необычная, 11% редкая, 1% легендарная.
    static func random() -> Treasure {
        let r = Double.random(in: 0..<1)
        // Яйцо дракончика — один раз, с шансом 4%.
        if Settings.shared.dragonEgg, DragonEgg.canDrop, Double.random(in: 0..<1) < 0.04 { return .egg }
        let rarity: Rarity = r < 0.6 ? .common : (r < 0.88 ? .uncommon : (r < 0.99 ? .rare : .legendary))
        return allCases.filter { $0.rarity == rarity && $0 != .egg }.randomElement() ?? .coin
    }
}

/// Альбом найденного (счётчики в UserDefaults).
final class TreasureAlbum: ObservableObject {
    static let shared = TreasureAlbum()
    private let key = "treasureAlbum"
    @Published private(set) var counts: [String: Int]

    init() {
        counts = (UserDefaults.standard.dictionary(forKey: key) as? [String: Int]) ?? [:]
    }

    func count(_ t: Treasure) -> Int { counts[t.rawValue] ?? 0 }

    func add(_ t: Treasure) {
        counts[t.rawValue, default: 0] += 1
        UserDefaults.standard.set(counts, forKey: key)
    }

    var hasRare: Bool { Treasure.allCases.contains { $0.rarity.rawValue >= Treasure.Rarity.rare.rawValue && count($0) > 0 } }
    var hasLegendary: Bool { count(.goldenCookie) > 0 }
    var isComplete: Bool { Treasure.allCases.allSatisfy { count($0) > 0 } }

    /// Когда появится следующая находка (переживает перезапуск).
    var nextDate: Date {
        get { UserDefaults.standard.object(forKey: "nextTreasure") as? Date ?? Date().addingTimeInterval(20 * 60) }
        set { UserDefaults.standard.set(newValue, forKey: "nextTreasure") }
    }

    func scheduleNext() {
        nextDate = Date().addingTimeInterval(.random(in: 2 * 3600...4 * 3600))
    }
}

final class AlbumWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: AlbumView()))
            w.title = "Альбом находок"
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

struct AlbumView: View {
    @ObservedObject private var album = TreasureAlbum.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Найдено \(Treasure.allCases.filter { album.count($0) > 0 }.count) из \(Treasure.allCases.count)")
                .font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(110)), count: 3), spacing: 12) {
                ForEach(Treasure.allCases) { t in
                    let n = album.count(t)
                    VStack(spacing: 4) {
                        Image(nsImage: t.image(pixel: 6))
                            .interpolation(.none)
                            .opacity(n > 0 ? 1 : 0.15)
                        Text(n > 0 ? t.title : "???").font(.caption.bold())
                        Text(n > 0 ? "\(t.rarityTitle) · ×\(n)" : t.rarityTitle)
                            .font(.caption2).foregroundColor(.secondary)
                    }
                    .frame(width: 110, height: 86)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                }
            }
            Text("Находки появляются на полу раз в 2–4 часа, пет подбирает их сам.")
                .font(.caption).foregroundColor(.secondary)
            let photos = PhotoOfDay.all
            if Settings.shared.photoOfDay {
                Divider()
                Text("Фото дня (\(photos.count))").font(.headline)
                if photos.isEmpty {
                    Text("Пет сам снимет первый смешной момент дня.").foregroundColor(.secondary)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(photos, id: \.self) { url in
                                if let img = NSImage(contentsOf: url) {
                                    Image(nsImage: img).resizable()
                                        .frame(width: 96, height: 114)
                                        .onTapGesture { NSWorkspace.shared.open(url) }
                                }
                            }
                        }
                    }
                    .frame(width: 354, height: 122)
                    Button("Открыть папку со снимками") { NSWorkspace.shared.open(PhotoOfDay.folder) }
                        .controlSize(.small)
                }
            }
        }
        .padding(16)
    }
}
