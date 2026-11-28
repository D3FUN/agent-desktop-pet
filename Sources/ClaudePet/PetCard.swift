import AppKit

/// Карточка пета: PNG с петом в текущем наряде, именем, уровнем, серией и статистикой.
enum PetCard {
    static let size = NSSize(width: 640, height: 360)

    static func render() -> NSImage {
        let s = Settings.shared
        let progress = PetProgress.shared
        let diary = PetDiary.shared
        let look = Appearance.resolve(hat: s.hat, accessory: s.accessory, festive: s.festive,
                                      birthday: s.birthday, weather: nil, isNight: false)
        var extras = SpriteExtras()
        extras.flame = progress.streak >= 2
        extras.evolution = s.effectiveEvolution
        let pet = Sprites.image(.idle, facingRight: true, pixel: 12, hat: look.hat, color: s.color,
                                accessory: look.accessory, extras: extras)

        return NSImage(size: size, flipped: false) { rect in
            // Фон: тёплый градиент со скруглёнными углами.
            let bg = NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 24, yRadius: 24)
            NSGradient(starting: NSColor(srgbRed: 1.0, green: 0.95, blue: 0.90, alpha: 1),
                       ending: NSColor(srgbRed: 0.98, green: 0.84, blue: 0.74, alpha: 1))?.draw(in: bg, angle: -90)
            NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1).setStroke()
            bg.lineWidth = 3
            bg.stroke()

            NSGraphicsContext.current?.imageInterpolation = .none
            // Сверху в спрайте место под шляпку, поэтому центрируем чуть выше.
            pet.draw(in: NSRect(x: 36, y: (rect.height - pet.size.height) / 2 + 14, width: pet.size.width, height: pet.size.height))

            func text(_ str: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular,
                      color: NSColor = NSColor(white: 0.15, alpha: 1)) {
                (str as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
                    .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
                ])
            }

            let left: CGFloat = 270
            text(s.displayName, left, 280, size: 34, weight: .bold)
            text("Уровень \(progress.level)", left, 246, size: 18, weight: .semibold,
                 color: NSColor(srgbRed: 0.75, green: 0.36, blue: 0.22, alpha: 1))

            // Полоска до следующего уровня.
            let bar = NSRect(x: left, y: 232, width: 300, height: 8)
            NSColor(white: 0, alpha: 0.12).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 4, yRadius: 4).fill()
            NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: bar.minX, y: bar.minY, width: bar.width * progress.progressToNext, height: bar.height),
                         xRadius: 4, yRadius: 4).fill()

            let unlocked = Achievements.shared.unlocked.count
            let lines = [
                "🔥 Серия: \(progress.streak) дн. подряд",
                "⚡️ Опыт: \(Fmt.tokens(progress.xp)) токенов",
                "🌱 Коммитов: \(Int(diary.total(.commits)))",
                "🏆 Достижений: \(unlocked) из \(Achievement.allCases.count)",
                "🍪 Рекорд в «Лови печеньки»: \(CookieGame.best)",
                "🪙 Монет: \(Shop.shared.coins)   💛 Погладили: \(Int(diary.total(.pets)))",
            ]
            for (i, line) in lines.enumerated() {
                text(line, left, 196 - CGFloat(i) * 26, size: 15)
            }
            let df = DateFormatter()
            df.locale = Locale(identifier: "ru_RU")
            df.dateFormat = "d MMMM yyyy"
            let date = df.string(from: Date())
            text("Claude Pet · \(date)", left, 22, size: 11, color: NSColor(white: 0.4, alpha: 1))
            return true
        }
    }

    /// Спрашивает, куда сохранить, и пишет PNG.
    static func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(Settings.shared.displayName)-карточка.png"
        panel.allowedContentTypes = [.png]
        activateApp()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let data = pngData() {
            do {
                try data.write(to: url)
                Diagnostics.shared.log("Карточка сохранена: \(url.path)")
            } catch {
                Diagnostics.shared.log("Карточка: не удалось сохранить — \(error.localizedDescription)")
            }
        }
    }

    static func pngData() -> Data? {
        let image = render()
        // 2× для чёткости на Retina.
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
