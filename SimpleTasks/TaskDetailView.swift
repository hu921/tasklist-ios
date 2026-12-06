import SwiftUI

/// The detail box: opens when a task is tapped (clicked on Mac).
/// Shows the task name and a box for a longer description. No sub-tasks.
/// Changes save as you type and sync through iCloud like the rest of the task.
struct TaskDetailView: View {
    @Bindable var task: TaskItem
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?

    private enum Field { case title, notes }

    static let maxNotesLength = 5000

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("Task"), text: $task.title, axis: .vertical)
                        .focused($focus, equals: .title)
                        .submitLabel(.next)
                        .onChange(of: task.title) { _, title in
                            // Return moves to the description instead of starting a new line.
                            guard title.contains("\n") else { return }
                            task.title = title.replacingOccurrences(of: "\n", with: "")
                            focus = .notes
                        }
                }
                Section {
                    TextEditor(text: $task.notes)
                        .frame(minHeight: 180)
                        .focused($focus, equals: .notes)
                        .scrollContentBackground(.hidden)
                        .onChange(of: task.notes) { _, notes in
                            if notes.count > Self.maxNotesLength {
                                task.notes = String(notes.prefix(Self.maxNotesLength))
                            }
                        }
                } header: {
                    Text(L("Description"))
                }
            }
            .font(.appBody)
            .navigationTitle(L("Details"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
            .onAppear {
                // Start typing in the description right away when it is empty.
                if task.notes.isEmpty { focus = .notes }
            }
        }
        .preferredColorScheme(AppSettings.shared.theme.colorScheme)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }
}
