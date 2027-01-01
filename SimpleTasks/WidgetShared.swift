import Foundation

/// Shared by the app and the Home Screen / Lock Screen widget.
///
/// The app writes a small copy of the current lists (a "snapshot") into the
/// App Group folder that both can read. The widget only reads it. When a task
/// is checked off on the widget, the widget saves that check here, and the app
/// applies it to the real list the next time it opens. Only the app talks to
/// iCloud.
struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        /// The task's ID in the app's database, as text.
        let id: String
        let title: String
        /// "daily", "weekly", or "monthly".
        let list: String
        /// Start of the day, week, or month the task is on.
        let pageStart: Date
        let isDone: Bool
        let isUrgent: Bool
        /// The order in the app's list.
        let order: Date
    }

    /// The app's words in the language chosen in Settings.
    struct Words: Codable, Equatable {
        /// "Today", "This Week", "This Month", by list.
        var headings: [String: String]
        /// "%lld of %lld done"
        var doneFormat: String
        /// "%lld to do"
        var toDoFormat: String
        /// "%lld more"
        var moreFormat: String
        var noTasks: String
        var allDone: String
    }

    /// PostScript names of the font chosen in Settings. Nil for the system font.
    struct Fonts: Codable, Equatable {
        var regular: String
        var medium: String
        var bold: String
    }

    var items: [Item]
    var words: Words
    var fonts: Fonts?
    var localeID: String
}

/// A check or un-check made on the widget, waiting for the app.
struct WidgetCheck: Codable, Equatable {
    var isDone: Bool
    var at: Date
}

enum WidgetShared {
    static let appGroup = "group.com.hu921.simpletasks"
    static let lists = ["daily", "weekly", "monthly"]

    private static let snapshotKey = "widgetSnapshot"
    private static let checksKey = "widgetChecks"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    // MARK: Snapshot

    static func loadSnapshot() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Saves the snapshot. Returns true when it changed.
    @discardableResult
    static func save(_ snapshot: WidgetSnapshot) -> Bool {
        guard let defaults, let data = try? JSONEncoder().encode(snapshot) else { return false }
        if defaults.data(forKey: snapshotKey) == data { return false }
        defaults.set(data, forKey: snapshotKey)
        return true
    }

    // MARK: Checks made on the widget

    static func checks() -> [String: WidgetCheck] {
        guard let data = defaults?.data(forKey: checksKey),
              let checks = try? JSONDecoder().decode([String: WidgetCheck].self, from: data)
        else { return [:] }
        return checks
    }

    static func setCheck(id: String, isDone: Bool, at date: Date = .now) {
        var all = checks()
        all[id] = WidgetCheck(isDone: isDone, at: date)
        write(all)
    }

    /// Removes the checks the app has applied. A newer check on the same task stays.
    static func clear(_ applied: [String: WidgetCheck]) {
        var all = checks()
        for (id, check) in applied where all[id] == check {
            all[id] = nil
        }
        write(all)
    }

    private static func write(_ checks: [String: WidgetCheck]) {
        guard let defaults else { return }
        if checks.isEmpty {
            defaults.removeObject(forKey: checksKey)
        } else if let data = try? JSONEncoder().encode(checks) {
            defaults.set(data, forKey: checksKey)
        }
    }

    // MARK: Dates

    /// Start of the current day, week, or month. Same rule as the app's `Period`.
    static func currentStart(of list: String, now: Date, calendar: Calendar = .current) -> Date {
        switch list {
        case "weekly":
            return calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        case "monthly":
            return calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        default:
            return calendar.startOfDay(for: now)
        }
    }

    /// Start of the next day, week, or month.
    static func nextStart(of list: String, now: Date, calendar: Calendar = .current) -> Date {
        let component: Calendar.Component = switch list {
        case "weekly": .weekOfYear
        case "monthly": .month
        default: .day
        }
        let current = currentStart(of: list, now: now, calendar: calendar)
        let next = calendar.date(byAdding: component, value: 1, to: current) ?? current.addingTimeInterval(86_400)
        return currentStart(of: list, now: next, calendar: calendar)
    }

    // MARK: Links into the app

    /// Opens the app on this list with the "Add a task" line ready for typing.
    static func newTaskURL(list: String) -> URL {
        URL(string: "simpletodo://new?list=\(list)")!
    }

    /// Opens the app on this list.
    static func openURL(list: String) -> URL {
        URL(string: "simpletodo://open?list=\(list)")!
    }
}
