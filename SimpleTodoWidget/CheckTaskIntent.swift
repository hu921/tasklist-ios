import AppIntents
import WidgetKit

/// Tapping a check box on the widget.
/// The check is saved for the app, which applies it to the real list when it
/// opens. The widget shows it right away.
struct CheckTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Check off a task"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Task")
    var taskID: String

    @Parameter(title: "Done")
    var isDone: Bool

    init() {}

    init(taskID: String, isDone: Bool) {
        self.taskID = taskID
        self.isDone = isDone
    }

    func perform() async throws -> some IntentResult {
        WidgetShared.setCheck(id: taskID, isDone: isDone)
        return .result()
    }
}
