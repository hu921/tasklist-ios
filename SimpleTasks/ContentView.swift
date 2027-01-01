import SwiftUI
import SwiftData
import CoreData
import Combine

/// The four tabs at the top.
enum AppTab: String, CaseIterable, Identifiable {
    case daily, weekly, monthly, summary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily: L("Daily")
        case .weekly: L("Weekly")
        case .monthly: L("Monthly")
        case .summary: L("Summary")
        }
    }

    var period: Period? {
        switch self {
        case .daily: .daily
        case .weekly: .weekly
        case .monthly: .monthly
        case .summary: nil
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: AppTab = .daily
    /// Pages away from the current day, week, or month. 0 = current.
    @State private var offset = 0
    @State private var now = Date.now
    @State private var showsAbout = false
    @State private var didRefresh = false
    /// A task a friend shared, waiting for "Add" or "Cancel".
    @State private var incoming: SharedTask?
    /// Set when the widget's "+" opened the app: that list's "Add a task" line gets the keyboard.
    @State private var addFocus: Period?
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabSelector(selection: $tab)
                    .padding(.horizontal)
                    .padding(.top, 8)

                if let period = tab.period {
                    let pageStart = period.shift(period.start(of: now), by: offset)
                    pageHeader(period: period, pageStart: pageStart)
                    TaskPage(period: period, start: pageStart, focusRequest: $addFocus)
                        // A new page for each tab and date, so unsent text
                        // in "Add a task" does not follow you to another page.
                        .id("\(period.rawValue)-\(pageStart.timeIntervalSince1970)")
                } else {
                    SummaryView()
                        .padding(.top, 8)
                }
            }
            .navigationTitle("Simple Todo")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Simple Todo").font(.appHeadline)
                }
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        #if os(macOS)
                        // On Mac, Settings opens in its own window you can resize.
                        openWindow(id: SimpleTasksApp.settingsWindowID)
                        #else
                        showsAbout = true
                        #endif
                    } label: {
                        // The user's initials once a name is set, otherwise a gear.
                        if Profile.shared.initials.isEmpty {
                            Image(systemName: "gearshape")
                                .foregroundStyle(.tint)
                        } else {
                            InitialsBadge(initials: Profile.shared.initials)
                        }
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(",", modifiers: .command)
                    .accessibilityLabel(L("Settings"))
                }
            }
            .sheet(isPresented: $showsAbout) {
                AboutView()
            }
        }
        .font(.appBody)
        .preferredColorScheme(AppSettings.shared.theme.colorScheme)
        .onChange(of: tab) { offset = 0 }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
            // Leaving the app: the widget shows the latest lists.
            if phase == .background { WidgetSync.update(from: context) }
        }
        // A change came in from iCloud (another device): refresh the widget.
        .onReceive(
            NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)
                .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
        ) { _ in WidgetSync.update(from: context) }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                .receive(on: DispatchQueue.main)
        ) { _ in refresh() }
        // Travel: the device's time zone changed, so "today" may have changed.
        .onReceive(
            NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
                .receive(on: DispatchQueue.main)
        ) { _ in
            AppLog.log("time zone changed", TimeZone.current.identifier)
            refresh()
        }
        .task { refresh() }
        .onOpenURL { url in
            if let list = widgetLink(url) {
                return showList(list.period, addTask: list.addTask)
            }
            if let shared = SharedTask(url: url) {
                AppLog.log("shared task opened", shared.period.rawValue)
                incoming = shared
            }
        }
        .alert(
            L("Add this task?"),
            isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }),
            presenting: incoming
        ) { shared in
            Button(L("Add to %@", shared.period.title)) { add(shared) }
            Button(L("Cancel"), role: .cancel) { incoming = nil }
        } message: { shared in
            Text("“\(shared.title)”")
        }
    }

    /// Reads a link from the widget: `simpletodo://open?list=daily` or `simpletodo://new?list=daily`.
    private func widgetLink(_ url: URL) -> (period: Period, addTask: Bool)? {
        guard url.scheme?.lowercased() == SharedTask.scheme,
              let host = url.host?.lowercased(), host == "open" || host == "new"
        else { return nil }
        let list = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "list" })?.value ?? ""
        return (Period(rawValue: list) ?? .daily, host == "new")
    }

    /// Shows the current page of a list. With `addTask`, the keyboard opens on "Add a task".
    private func showList(_ period: Period, addTask: Bool) {
        AppLog.log(addTask ? "widget add tapped" : "widget opened", period.rawValue)
        showsAbout = false
        tab = AppTab(rawValue: period.rawValue) ?? .daily
        offset = 0
        if addTask { addFocus = period }
    }

    /// Adds a shared task to the current day, week, or month, and shows that list.
    private func add(_ shared: SharedTask) {
        let start = shared.period.start(of: .now)
        context.insert(TaskItem(title: shared.title, period: shared.period, periodStart: start))
        AppLog.log("shared task added", shared.period.rawValue)
        incoming = nil
        tab = AppTab(rawValue: shared.period.rawValue) ?? .daily
        offset = 0
    }

    private func pageHeader(period: Period, pageStart: Date) -> some View {
        HStack {
            Button {
                offset -= 1
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L("Previous"))

            Spacer()

            VStack(spacing: 2) {
                Text(period.label(for: pageStart))
                    .font(.appHeadline)
                if offset != 0 {
                    Button(period.currentLabel) { offset = 0 }
                        .buttonStyle(.borderless)
                        .font(.appCaption)
                }
            }

            Spacer()

            Button {
                offset += 1
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L("Next"))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    private func refresh() {
        // Launch can ask twice (start + becoming active). Skip a repeat within
        // 2 seconds on the same day, so carry-over runs once.
        if Date.now.timeIntervalSince(now) < 2, Calendar.current.isDateInToday(now), didRefresh { return }
        didRefresh = true
        // Always use the device's current time zone.
        NSTimeZone.resetSystemTimeZone()
        now = .now
        // Checks made on the widget first, so a checked-off task is not carried over.
        WidgetSync.applyWidgetChecks(in: context)
        CarryOver.run(in: context, now: now)
        WidgetSync.update(from: context, now: now)
    }
}

/// Daily / Weekly / Monthly / Summary buttons, drawn in Roboto.
struct TabSelector: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = selection == tab
                Button {
                    selection = tab
                } label: {
                    Text(tab.title)
                        .font(.appTab)
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7).fill(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.15)))
    }
}

/// The tasks on one page (one day, week, or month).
struct TaskPage: View {
    let period: Period
    let start: Date

    @Environment(\.modelContext) private var context
    @Query private var tasks: [TaskItem]
    @Binding var focusRequest: Period?
    @State private var newTitle = ""
    @FocusState private var isAdding: Bool

    private static let addRowID = "add-row"

    init(period: Period, start: Date, focusRequest: Binding<Period?> = .constant(nil)) {
        self.period = period
        self.start = start
        self._focusRequest = focusRequest
        let raw = period.rawValue
        // A little wider than the page, to include tasks saved in another time zone.
        // `sortedTasks` keeps only the ones that belong to this page.
        let from = start.addingTimeInterval(-13 * 3600)
        let to = period.shift(start, by: 1).addingTimeInterval(13 * 3600)
        _tasks = Query(
            filter: #Predicate<TaskItem> {
                $0.periodRaw == raw && $0.periodStart >= from && $0.periodStart < to
            },
            sort: [SortDescriptor(\TaskItem.createdAt)]
        )
    }

    /// Urgent tasks first, then the rest, each in the order they were added or moved here.
    private var pageTasks: [TaskItem] {
        tasks.filter { period.page(of: $0.periodStart) == start }
    }

    private var sortedTasks: [TaskItem] {
        let ordered = pageTasks.sorted { $0.listOrder < $1.listOrder }
        return ordered.filter(\.isUrgent) + ordered.filter { !$0.isUrgent }
    }

    var body: some View {
        let rows = sortedTasks
        ScrollViewReader { proxy in
        List {
            ForEach(rows) { task in
                TaskRow(task: task, showsFlag: period == .daily)
                    .contextMenu {
                        ForEach(Period.allCases.filter { $0 != period }) { target in
                            Button(L("Move to %@", target.title), systemImage: "arrow.right") {
                                task.move(to: target)
                            }
                        }
                        if !task.isBlank {
                            let shared = SharedTask(title: task.title, period: period)
                            ShareLink(item: shared.message) {
                                Label(L("Share…"), systemImage: "square.and.arrow.up")
                            }
                        }
                        Divider()
                        Button(L("Delete"), systemImage: "trash", role: .destructive) {
                            AppLog.log("task deleted", period.rawValue)
                            context.delete(task)
                        }
                    }
            }
            .onDelete { indexes in
                for index in indexes {
                    AppLog.log("task deleted", period.rawValue)
                    context.delete(rows[index])
                }
            }

            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
                TextField(L("Add a task"), text: $newTitle)
                    .focused($isAdding)
                    .submitLabel(.done)
                    .onSubmit(addTask)
            }
            .id(Self.addRowID)

            if !rows.isEmpty {
                let done = rows.filter(\.isDone).count
                Text(L("%lld of %lld done", done, rows.count))
                    .font(.appFootnote)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        // Dragging the list down hides the keyboard.
        .scrollDismissesKeyboard(.immediately)
        .task(id: focusRequest) { await focusAddIfAsked(proxy) }
        }
    }

    /// The widget's "+" was tapped: scroll to "Add a task" and open the keyboard.
    @MainActor
    private func focusAddIfAsked(_ proxy: ScrollViewProxy) async {
        guard focusRequest == period else { return }
        focusRequest = nil
        // Wait for the page to appear before asking for the keyboard.
        try? await Task.sleep(for: .milliseconds(400))
        withAnimation { proxy.scrollTo(Self.addRowID, anchor: .bottom) }
        try? await Task.sleep(for: .milliseconds(200))
        isAdding = true
    }

    private func addTask() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            // Return on an empty line hides the keyboard.
            isAdding = false
            return
        }
        context.insert(TaskItem(title: title, period: period, periodStart: start))
        AppLog.log("task added", period.rawValue)
        newTitle = ""
        isAdding = true
    }
}

/// One line with a check box.
struct TaskRow: View {
    @Bindable var task: TaskItem
    var showsFlag = false
    @Environment(\.modelContext) private var context
    /// The title shows as plain text, so a long-press (right-click on Mac)
    /// opens the task's Move/Delete menu. Tapping it opens the detail box.
    @State private var showsDetail = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: task.isDone ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundStyle(task.isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isDone ? L("Mark not done") : L("Mark done"))

            HStack(spacing: 6) {
                Text(task.title.isEmpty ? " " : task.title)
                    .strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? .secondary : .primary)
                if task.hasNotes {
                    Image(systemName: "note.text")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(L("Has description"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                AppLog.log("detail opened")
                showsDetail = true
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(L("Opens details"))

            if showsFlag {
                Button {
                    task.isUrgent.toggle()
                    AppLog.log("flag", task.isUrgent ? "on" : "off")
                } label: {
                    Image(systemName: task.isUrgent ? "flag.fill" : "flag")
                        .font(.title3)
                        .foregroundStyle(task.isUrgent ? AnyShapeStyle(.red) : AnyShapeStyle(.tertiary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.isUrgent ? L("Remove urgent flag") : L("Mark urgent"))
            }
        }
        .sheet(isPresented: $showsDetail, onDismiss: detailClosed) {
            TaskDetailView(task: task)
        }
    }

    /// Closing the detail box with the name erased removes the task, like before.
    private func detailClosed() {
        if task.isBlank {
            AppLog.log("empty task removed")
            context.delete(task)
        }
    }

    private func toggle() {
        task.isDone.toggle()
        task.completedAt = task.isDone ? .now : nil
        AppLog.log(task.isDone ? "task done" : "task not done")
    }
}

#Preview {
    ContentView()
        .modelContainer(for: TaskItem.self, inMemory: true)
}
