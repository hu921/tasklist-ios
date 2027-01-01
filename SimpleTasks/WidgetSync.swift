import Foundation
import SwiftData
#if os(iOS)
import WidgetKit
#endif

/// Keeps the iPhone / iPad widget in step with the app. Does nothing on Mac.
enum WidgetSync {
    /// Applies checks made on the widget to the real list. Call before carry-over.
    @MainActor
    static func applyWidgetChecks(in context: ModelContext) {
        #if os(iOS)
        let checks = WidgetShared.checks()
        guard !checks.isEmpty else { return }
        var applied = 0
        for task in relevantTasks(in: context, now: .now) {
            guard let check = checks[id(of: task)] else { continue }
            task.isDone = check.isDone
            task.completedAt = check.isDone ? check.at : nil
            if check.isDone {
                // A task carried over and checked off on the widget belongs
                // to the day (week, month) it was checked off.
                let checkedPage = task.period.start(of: check.at)
                if task.period.page(of: task.periodStart) < checkedPage {
                    task.periodStart = checkedPage
                }
            }
            applied += 1
        }
        try? context.save()
        WidgetShared.clear(checks)
        AppLog.log("widget checks applied", "\(applied) of \(checks.count)")
        #endif
    }

    /// Writes the current lists for the widget and refreshes it when they changed.
    @MainActor
    static func update(from context: ModelContext, now: Date = .now) {
        #if os(iOS)
        // New tasks get their lasting ID when saved.
        try? context.save()
        var items: [WidgetSnapshot.Item] = []
        for task in relevantTasks(in: context, now: now) where !task.isBlank {
            let period = task.period
            let current = period.start(of: now)
            let next = period.shift(current, by: 1)
            let page = period.page(of: task.periodStart)
            // This page, the next page, and unfinished tasks that will carry over.
            guard page == current || page == next || (!task.isDone && page < current) else { continue }
            items.append(.init(
                id: id(of: task),
                title: task.title,
                list: period.rawValue,
                pageStart: page,
                isDone: task.isDone,
                isUrgent: period == .daily && task.isUrgent,
                order: task.listOrder
            ))
        }

        var headings: [String: String] = [:]
        for period in Period.allCases { headings[period.rawValue] = period.currentLabel }
        let words = WidgetSnapshot.Words(
            headings: headings,
            doneFormat: L("%lld of %lld done"),
            toDoFormat: L("%lld to do"),
            moreFormat: L("%lld more"),
            noTasks: L("No tasks yet"),
            allDone: L("All done")
        )
        let fonts = AppSettings.shared.fontFamily.faces.map {
            WidgetSnapshot.Fonts(regular: $0.regular, medium: $0.medium, bold: $0.bold)
        }
        let snapshot = WidgetSnapshot(
            items: items,
            words: words,
            fonts: fonts,
            localeID: AppSettings.shared.locale.identifier
        )
        if WidgetShared.save(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }

    #if os(iOS)
    /// Unfinished tasks, plus finished ones from this week and month on.
    @MainActor
    private static func relevantTasks(in context: ModelContext, now: Date) -> [TaskItem] {
        // The earliest current page (a week can start in last month), a little
        // earlier still, to include tasks saved in another time zone.
        let earliest = Period.allCases.map { $0.start(of: now) }.min() ?? now
        let from = earliest.addingTimeInterval(-13 * 3600)
        let descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { $0.isDone == false || $0.periodStart >= from }
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// The task's lasting ID as text, so the widget can name it.
    private static func id(of task: TaskItem) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(task.persistentModelID) else { return "" }
        return data.base64EncodedString()
    }
    #endif
}
