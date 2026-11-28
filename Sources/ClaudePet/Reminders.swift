import AppKit

/// Напоминания «табличка»: текст и время, хранятся в UserDefaults и переживают перезапуск.
/// Сработавшее напоминание висит, пока по табличке не кликнут.
struct Reminder: Codable, Equatable {
    var id = UUID()
    var text: String
    var date: Date
}

final class Reminders {
    static let shared = Reminders()
    private let key = "reminders"

    var all: [Reminder] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
            return (try? JSONDecoder().decode([Reminder].self, from: data)) ?? []
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key)
        }
    }

    /// Самое раннее наступившее напоминание.
    var due: Reminder? {
        all.filter { $0.date <= Date() }.min { $0.date < $1.date }
    }

    func add(_ r: Reminder) {
        all = all + [r]
        Diagnostics.shared.log("Напоминание добавлено на \(r.date.formatted(date: .abbreviated, time: .shortened))")
    }

    func remove(_ id: UUID) {
        all = all.filter { $0.id != id }
    }

    /// Окно создания напоминания: текст и дата со временем (по умолчанию через 30 минут).
    static func ask() -> Reminder? {
        activateApp()
        let alert = NSAlert()
        alert.messageText = "Табличка-напоминание"
        alert.informativeText = "В нужный момент пет выйдет с табличкой и будет стоять, пока по нему не кликнут."
        let field = NSTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
        field.placeholderString = "Что напомнить?"
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.dateValue = Date().addingTimeInterval(30 * 60)
        picker.minDate = Date()
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 54))
        box.addSubview(field)
        box.addSubview(picker)
        alert.accessoryView = box
        alert.addButton(withTitle: "Напомнить")
        alert.addButton(withTitle: "Отмена")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return Reminder(text: text, date: picker.dateValue)
    }
}
