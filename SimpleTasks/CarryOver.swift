import Foundation
import SwiftData

/// Unfinished tasks from past days, weeks, or months show on the current page
/// (see `TaskItem.shownPage`). Nothing is moved or saved for that, so a device
/// that opens before iCloud brings in a check-off can never undo it.
/// This only removes tasks whose text was erased.
enum CarryOver {
    @MainActor
    static func run(in context: ModelContext, now: Date = .now) {
        let started = Date.now
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.isDone == false })
        guard let openTasks = try? context.fetch(descriptor) else { return }

        var removed = 0
        for task in openTasks where task.isBlank {
            // A task whose text was erased is removed.
            context.delete(task)
            removed += 1
        }
        if removed > 0 { try? context.save() }
        AppLog.log("carry-over", "\(openTasks.count) open, \(removed) empty removed, \(AppLog.ms(since: started))")
    }
}
