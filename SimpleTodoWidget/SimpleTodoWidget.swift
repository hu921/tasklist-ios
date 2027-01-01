import WidgetKit
import SwiftUI
import UIKit
import AppIntents

// MARK: - The widgets

/// Three widgets, one per list. Each comes in small, medium, and large for the
/// Home Screen, and in three Lock Screen shapes.
@main
struct SimpleTodoWidgets: WidgetBundle {
    var body: some Widget {
        DailyTasksWidget()
        WeeklyTasksWidget()
        MonthlyTasksWidget()
    }
}

struct DailyTasksWidget: Widget {
    var body: some WidgetConfiguration {
        taskListConfiguration(
            list: "daily", kind: "DailyTasks",
            name: "Daily", description: "Today's tasks. Check them off, or tap + to add one."
        )
    }
}

struct WeeklyTasksWidget: Widget {
    var body: some WidgetConfiguration {
        taskListConfiguration(
            list: "weekly", kind: "WeeklyTasks",
            name: "Weekly", description: "This week's tasks. Check them off, or tap + to add one."
        )
    }
}

struct MonthlyTasksWidget: Widget {
    var body: some WidgetConfiguration {
        taskListConfiguration(
            list: "monthly", kind: "MonthlyTasks",
            name: "Monthly", description: "This month's tasks. Check them off, or tap + to add one."
        )
    }
}

private func taskListConfiguration(
    list: String, kind: String, name: LocalizedStringKey, description: LocalizedStringKey
) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: TaskListProvider(list: list)) { entry in
        TaskListWidgetView(entry: entry)
    }
    .configurationDisplayName(name)
    .description(description)
    .supportedFamilies([
        .systemSmall, .systemMedium, .systemLarge,
        .accessoryCircular, .accessoryRectangular, .accessoryInline,
    ])
}

// MARK: - Timeline

struct TaskListEntry: TimelineEntry {
    let date: Date
    let list: String
    /// Nil until the app has been opened once after installing the widget.
    let snapshot: WidgetSnapshot?
    let checks: [String: WidgetCheck]
}

struct TaskListProvider: TimelineProvider {
    let list: String

    func placeholder(in context: Context) -> TaskListEntry {
        TaskListEntry(date: .now, list: list, snapshot: .sample(list: list), checks: [:])
    }

    func getSnapshot(in context: Context, completion: @escaping (TaskListEntry) -> Void) {
        let saved = WidgetShared.loadSnapshot()
        // The widget gallery shows sample tasks until the app has written real ones.
        let snapshot = saved ?? (context.isPreview ? .sample(list: list) : nil)
        completion(TaskListEntry(date: .now, list: list, snapshot: snapshot, checks: WidgetShared.checks()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TaskListEntry>) -> Void) {
        let now = Date.now
        let snapshot = WidgetShared.loadSnapshot()
        let checks = WidgetShared.checks()
        // A new page at midnight (or a new week or month): unfinished tasks carry over.
        let next = WidgetShared.nextStart(of: list, now: now)
        let entries = [
            TaskListEntry(date: now, list: list, snapshot: snapshot, checks: checks),
            TaskListEntry(date: next, list: list, snapshot: snapshot, checks: checks),
        ]
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

/// One line on the widget.
struct TaskRowData: Identifiable {
    let id: String
    let title: String
    let isDone: Bool
    let isUrgent: Bool
}

extension TaskListEntry {
    /// Tasks on the current page, plus unfinished ones that carry over to it.
    /// Unfinished first (urgent at the top), then finished.
    var rows: [TaskRowData] {
        guard let snapshot else { return [] }
        let current = WidgetShared.currentStart(of: list, now: date)
        let mine = snapshot.items.filter { item in
            guard item.list == list else { return false }
            // Within an hour counts as the same page (time zone rounding).
            let samePage = abs(item.pageStart.timeIntervalSince(current)) < 3600
            let earlier = item.pageStart < current.addingTimeInterval(-3600)
            return samePage || (!item.isDone && earlier)
        }
        let rows = mine.sorted { $0.order < $1.order }.map { item in
            TaskRowData(
                id: item.id,
                title: item.title,
                isDone: checks[item.id]?.isDone ?? item.isDone,
                isUrgent: item.isUrgent
            )
        }
        let unfinished = rows.filter { !$0.isDone }
        return unfinished.filter(\.isUrgent) + unfinished.filter { !$0.isUrgent } + rows.filter(\.isDone)
    }

    var heading: String {
        snapshot?.words.headings[list] ?? WidgetWords.heading(list)
    }

    var words: WidgetSnapshot.Words {
        snapshot?.words ?? WidgetWords.fallback(list: list)
    }

    var locale: Locale {
        snapshot.map { Locale(identifier: $0.localeID) } ?? .current
    }

    func format(_ format: String, _ values: Int...) -> String {
        String(format: format, locale: locale, arguments: values.map { $0 as CVarArg })
    }
}

// MARK: - Words and samples

/// Words from the widget's own strings, used before the app has written its words
/// and in the widget gallery. They follow the iPhone's language.
enum WidgetWords {
    static func heading(_ list: String) -> String {
        switch list {
        case "weekly": String(localized: "This Week")
        case "monthly": String(localized: "This Month")
        default: String(localized: "Today")
        }
    }

    static func fallback(list: String) -> WidgetSnapshot.Words {
        var headings: [String: String] = [:]
        for list in WidgetShared.lists { headings[list] = heading(list) }
        return WidgetSnapshot.Words(
            headings: headings,
            doneFormat: String(localized: "%lld of %lld done"),
            toDoFormat: String(localized: "%lld to do"),
            moreFormat: String(localized: "%lld more"),
            noTasks: String(localized: "No tasks yet"),
            allDone: String(localized: "All done")
        )
    }

    static var openAppHint: String { String(localized: "Open Simple Todo to show your tasks here.") }
}

extension WidgetSnapshot {
    /// Sample tasks for the widget gallery.
    static func sample(list: String) -> WidgetSnapshot {
        let now = Date.now
        let start = WidgetShared.currentStart(of: list, now: now)
        let titles = [
            String(localized: "Buy milk"),
            String(localized: "Call Mom"),
            String(localized: "Pay the phone bill"),
            String(localized: "Go for a walk"),
        ]
        let items = titles.enumerated().map { index, title in
            Item(
                id: "sample-\(index)", title: title, list: list, pageStart: start,
                isDone: index == 3, isUrgent: list == "daily" && index == 0,
                order: now.addingTimeInterval(Double(index))
            )
        }
        return WidgetSnapshot(
            items: items, words: WidgetWords.fallback(list: list),
            fonts: Fonts(regular: "Roboto-Regular", medium: "Roboto-Medium", bold: "Roboto-Bold"),
            localeID: Locale.current.identifier
        )
    }
}

// MARK: - Looks

private let accent = Color(red: 0xE8 / 255, green: 0x7A / 255, blue: 0x4A / 255)

private enum Weight { case regular, medium, bold }

/// The font chosen in the app's Settings, at a widget-sized point size.
private func widgetFont(_ entry: TaskListEntry, _ weight: Weight, size: CGFloat, style: Font.TextStyle) -> Font {
    guard let fonts = entry.snapshot?.fonts else {
        let w: Font.Weight = switch weight {
        case .regular: .regular
        case .medium: .medium
        case .bold: .bold
        }
        return .system(size: size, weight: w)
    }
    let name = switch weight {
    case .regular: fonts.regular
    case .medium: fonts.medium
    case .bold: fonts.bold
    }
    return .custom(name, size: size, relativeTo: style)
}

struct TaskListWidgetView: View {
    let entry: TaskListEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) {
                if isLockScreen {
                    Color.clear
                } else {
                    Color(uiColor: .systemBackground)
                }
            }
            // The small widget is too small for a separate "+" button:
            // tapping it (outside a check box) opens "Add a task".
            .widgetURL(family == .systemSmall
                ? WidgetShared.newTaskURL(list: entry.list)
                : WidgetShared.openURL(list: entry.list))
    }

    private var isLockScreen: Bool {
        family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            InlineView(entry: entry)
        case .accessoryCircular:
            CircularView(entry: entry)
        case .accessoryRectangular:
            RectangularView(entry: entry)
        default:
            HomeView(entry: entry, family: family)
        }
    }
}

// MARK: Home Screen

private struct HomeView: View {
    let entry: TaskListEntry
    let family: WidgetFamily

    private var maxRows: Int {
        switch family {
        case .systemLarge: 10
        default: 4
        }
    }

    private var isSmall: Bool { family == .systemSmall }

    var body: some View {
        let rows = entry.rows
        VStack(alignment: .leading, spacing: isSmall ? 5 : 6) {
            header(rows: rows)
            if entry.snapshot == nil {
                Spacer(minLength: 0)
                Text(WidgetWords.openAppHint)
                    .font(widgetFont(entry, .regular, size: 13, style: .footnote))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if rows.isEmpty {
                Spacer(minLength: 0)
                Text(entry.words.noTasks)
                    .font(widgetFont(entry, .regular, size: 13, style: .footnote))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(rows.prefix(maxRows)) { row in
                    rowView(row)
                }
                if rows.count > maxRows {
                    Text(entry.format(entry.words.moreFormat, rows.count - maxRows))
                        .font(widgetFont(entry, .regular, size: 12, style: .caption))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func header(rows: [TaskRowData]) -> some View {
        HStack(spacing: 6) {
            Text(entry.heading)
                .font(widgetFont(entry, .bold, size: isSmall ? 15 : 16, style: .headline))
                .foregroundStyle(accent)
                .lineLimit(1)
            Spacer(minLength: 0)
            if !isSmall, !rows.isEmpty {
                Text(entry.format(entry.words.doneFormat, rows.filter(\.isDone).count, rows.count))
                    .font(widgetFont(entry, .regular, size: 12, style: .caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if isSmall {
                plusIcon
            } else {
                Link(destination: WidgetShared.newTaskURL(list: entry.list)) { plusIcon }
            }
        }
    }

    private var plusIcon: some View {
        Image(systemName: "plus.circle.fill")
            .font(.system(size: isSmall ? 20 : 22))
            .foregroundStyle(accent)
            .accessibilityLabel(Text("Add a task"))
    }

    private func rowView(_ row: TaskRowData) -> some View {
        HStack(spacing: 8) {
            Button(intent: CheckTaskIntent(taskID: row.id, isDone: !row.isDone)) {
                Image(systemName: row.isDone ? "checkmark.square.fill" : "square")
                    .font(.system(size: isSmall ? 17 : 18))
                    .foregroundStyle(row.isDone ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.isDone ? Text("Mark not done") : Text("Mark done"))

            Text(row.title)
                .font(widgetFont(entry, .regular, size: isSmall ? 13 : 14, style: .subheadline))
                .strikethrough(row.isDone)
                .foregroundStyle(row.isDone ? .secondary : .primary)
                .lineLimit(1)

            Spacer(minLength: 0)

            if row.isUrgent {
                Image(systemName: "flag.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
    }
}

// MARK: Lock Screen

/// One line above the clock, e.g. "Today · 3 to do".
private struct InlineView: View {
    let entry: TaskListEntry

    var body: some View {
        Text("\(entry.heading) · \(status)")
    }

    private var status: String {
        let rows = entry.rows
        let left = rows.filter { !$0.isDone }.count
        if rows.isEmpty { return entry.words.noTasks }
        if left == 0 { return entry.words.allDone }
        return entry.format(entry.words.toDoFormat, left)
    }
}

/// A ring that fills as tasks are done, with the number left in the middle.
private struct CircularView: View {
    let entry: TaskListEntry

    var body: some View {
        let rows = entry.rows
        let done = rows.filter(\.isDone).count
        let left = rows.count - done
        if rows.isEmpty {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "checklist")
                    .font(.system(size: 20))
            }
        } else {
            Gauge(value: Double(done), in: 0...Double(rows.count)) {
                Image(systemName: "checkmark")
            } currentValueLabel: {
                if left == 0 {
                    Image(systemName: "checkmark")
                } else {
                    Text("\(left)")
                }
            }
            .gaugeStyle(.accessoryCircularCapacity)
        }
    }
}

/// The list name and the next two unfinished tasks, with check boxes.
private struct RectangularView: View {
    let entry: TaskListEntry

    var body: some View {
        let rows = entry.rows
        let unfinished = rows.filter { !$0.isDone }
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(entry.heading)
                    .font(widgetFont(entry, .bold, size: 15, style: .headline))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if !rows.isEmpty {
                    Text("\(rows.count - unfinished.count)/\(rows.count)")
                        .font(widgetFont(entry, .regular, size: 12, style: .caption))
                }
            }
            if entry.snapshot == nil {
                Text(WidgetWords.openAppHint)
                    .font(widgetFont(entry, .regular, size: 13, style: .footnote))
                    .lineLimit(2)
            } else if unfinished.isEmpty {
                Text(rows.isEmpty ? entry.words.noTasks : entry.words.allDone)
                    .font(widgetFont(entry, .regular, size: 13, style: .footnote))
            } else {
                ForEach(unfinished.prefix(2)) { row in
                    Button(intent: CheckTaskIntent(taskID: row.id, isDone: true)) {
                        HStack(spacing: 4) {
                            Image(systemName: "square")
                                .font(.system(size: 12))
                            Text(row.title)
                                .font(widgetFont(entry, .regular, size: 13, style: .footnote))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
