import AppKit

/// Фото дня: раз в день пет сам сохраняет кадр смешного момента (падение, сальто,
/// лопнувшая жвачка…) — только свой спрайт, не экран. Хранятся последние 30 снимков
/// в ~/Library/Application Support/ClaudePet/Photos.
enum PhotoOfDay {
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("ClaudePet/Photos", isDirectory: true)
    }

    /// Смешные кадры и подписи к ним.
    static let funny: [PetFrame: String] = [
        .dizzy1: "голова кругом", .dizzy2: "голова кругом", .dead: "притворился мёртвым",
        .roll2: "сальто", .gumSplat: "жвачка лопнула", .sneeze: "апчхи!", .forgot: "всё забыл",
        .facepalm: "ошибка в логах", .earsCovered: "слишком громко",
    ]

    static var takenToday: Bool { FileManager.default.fileExists(atPath: file(for: Habits.todayKey).path) }

    private static func file(for day: String) -> URL { folder.appendingPathComponent("\(day).png") }

    /// Снимки от новых к старым.
    static var all: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Полароид: спрайт на светлом фоне и подпись снизу. Возвращает false, если не удалось сохранить.
    @discardableResult
    static func save(sprite: NSImage, caption: String) -> Bool {
        let w: CGFloat = 160, h: CGFloat = 190
        let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
            NSColor(white: 0.97, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: w, height: h).fill()
            NSColor(srgbRed: 0.78, green: 0.88, blue: 0.98, alpha: 1).setFill()
            NSRect(x: 10, y: 40, width: w - 20, height: h - 50).fill()
            NSGraphicsContext.current?.imageInterpolation = .none
            let s = sprite.size, k = min((w - 40) / s.width, (h - 70) / s.height)
            sprite.draw(in: NSRect(x: (w - s.width * k) / 2, y: 46, width: s.width * k, height: s.height * k))
            let text = "\(caption) · \(Habits.todayKey)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium),
                                                        .foregroundColor: NSColor.darkGray]
            let size = text.size(withAttributes: attrs)
            text.draw(at: NSPoint(x: (w - size.width) / 2, y: 14), withAttributes: attrs)
            return true
        }
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: file(for: Habits.todayKey))
        } catch {
            Diagnostics.shared.log("Фото дня: не удалось сохранить (\(error.localizedDescription))")
            return false
        }
        // Храним последние 30.
        for old in all.dropFirst(30) { try? FileManager.default.removeItem(at: old) }
        return true
    }
}
