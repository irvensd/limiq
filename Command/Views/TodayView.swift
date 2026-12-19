import SwiftUI

struct TodayView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Environment(\.dynamicTypeSize) private var size
    @Binding var tab: Int
    @State private var priorities = true
    @State private var suggestionsOpen = true
    @State private var schedule = true
    @State private var goals = true
    @State private var routinesOpen = true
    @State private var showLibrary = false
    @State private var showBriefing = false
    @State private var showCapacity = false
    @State private var showSearch = false
    @State private var attention = true
    @State private var route: LifeTarget?
    @AppStorage("focusTarget") private var target = 120

    var body: some View {
        let brief = Briefing(data)
        let routines = data.routines.filter { Routines.occurs($0, on: data.now) }
        let feed = LifeEngine.items(data, moments: data.entryMoments, shared: data.sharedFolders,
                                    announced: ModuleBridge.cards(data, pinnedOnly: true).map(\.status),
                                    activity: workspace.health.reading.workouts)
        List {
            Button { showBriefing = true } label: { hero(brief) }
                .buttonStyle(.pressed)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 8, trailing: 20))
                .listRowSeparator(.hidden)
            if brief.load.conflicts > 0 || brief.load.overloaded {
                Button { showCapacity = true } label: {
                    Label(pressure(brief.load), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.pressed)
                .listRowSeparator(.hidden)
            }

            if let running = data.running {
                Button { workspace.editor = .focus() } label: {
                    Label("Focusing on \(running.subject)", systemImage: "timer")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.teal)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.pressed)
                .listRowSeparator(.hidden)
                .accessibilityHint("Opens the focus timer")
            }

            shortcutRow(brief)

            if !workspace.health.usingSample, let line = workspace.health.reading.todayLine {
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("healthToday")
                    .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
                    .listRowSeparator(.hidden)
            }

            let pins = ModuleBridge.cards(data, pinnedOnly: true)
            if !pins.isEmpty {
                Section {
                    ForEach(pins) { card in
                        NavigationLink { ModuleScreen(id: card.id) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.title).font(.subheadline.weight(.semibold))
                                    Text(card.status).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: card.symbol).foregroundStyle(Color.command)
                            }
                        }
                        .accessibilityIdentifier("pinnedModule \(card.id.rawValue)")
                    }
                }
            }

            if !feed.isEmpty {
                DashboardHeader("Also today", expanded: $attention) { }
                if attention {
                    ForEach(feed) { item in
                        Button {
                            RecordRouter(data: data, workspace: workspace, route: $route, selectTab: { tab = $0 }).open(item.target)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.subheadline.weight(.semibold))
                                    Text(item.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: item.symbol).foregroundStyle(Color.command)
                            }
                        }
                        .buttonStyle(.pressed)
                        .accessibilityIdentifier("lifeItem \(item.id)")
                    }
                }
            }

            if !brief.planned.isEmpty {
                DashboardHeader("Planned today", expanded: $priorities) {
                    Button("View all") { showLibrary = true }
                        .accessibilityIdentifier("viewAllTasks")
                }
                if priorities {
                    ForEach(brief.planned.prefix(3)) { task in TaskRow(task: task) }
                }
            }
            if !brief.suggestions.isEmpty || brief.planned.isEmpty {
                DashboardHeader(brief.suggestions.isEmpty ? "Tasks" : "Suggested", expanded: $suggestionsOpen) {
                    if brief.planned.isEmpty {
                        Button("View all") { showLibrary = true }
                            .accessibilityIdentifier("viewAllTasks")
                    }
                }
                if suggestionsOpen {
                    if brief.suggestions.isEmpty {
                        Button { workspace.editor = .task() } label: {
                            Label(data.tasks.isEmpty ? "Add your first task" : "Add a task", systemImage: "plus.circle.fill")
                                .font(.headline).foregroundStyle(Color.command)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(Color.command.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.pressed)
                        .accessibilityIdentifier("addFirstTask")
                        .listRowSeparator(.hidden)
                    }
                    ForEach(brief.suggestions) { task in TaskRow(task: task) }
                }
            }
            if !brief.next.isEmpty {
            DashboardHeader("Today’s agenda", expanded: $schedule) {
                Button("See plan") {
                    workspace.calendar.selectedDay = data.now.day
                    tab = 3
                }
            }
            if schedule {
                ForEach(brief.next.prefix(3)) { event in
                    TimelineRow(event: event)
                        .padding(.horizontal, 10)
                        .background(event.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                        .listRowSeparator(.hidden)
                }
            }
            }
            if !routines.isEmpty {
                DashboardHeader("Routines", expanded: $routinesOpen) { }
                if routinesOpen {
                    ForEach(routines) { routine in
                        NavigationLink { RoutineRun(routine: routine) } label: {
                            HStack {
                                Text(routine.title)
                                Spacer()
                                if Routines.isComplete(routine, on: data.now, logs: data.logs) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.command)
                                }
                            }
                        }
                    }
                }
            }
            if !brief.pinned.isEmpty {
            DashboardHeader("Pinned objectives", expanded: $goals) {
                Button("Review") { tab = 4 }
            }
            if goals {
                ForEach(brief.pinned) { goal in GoalRow(goal: goal) }
            }
            }
            weekStrip()
        }
        .listStyle(.plain)
        .commandScreen()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(data.now.formatted(.dateTime.weekday(.wide)))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Text(data.now.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text(greeting).font(.title3.bold()).lineLimit(2).minimumScaleFactor(0.8)
                    if !brief.overdue.isEmpty {
                        Text("\(brief.overdue.count) overdue").font(.subheadline).foregroundStyle(.red)
                    }
                }
                Spacer(minLength: 8)
                Button { showSearch = true } label: {
                    Label("Search", systemImage: "magnifyingglass").font(.title3.bold()).foregroundStyle(.primary)
                        .frame(width: 44, height: 44).background(Color(.secondarySystemBackground), in: Circle())
                        .contentShape(Circle())
                }.accessibilityIdentifier("search")
                Button { workspace.editor = .settings } label: {
                    Label("Settings", systemImage: "ellipsis").font(.title3.bold()).foregroundStyle(.primary)
                        .frame(width: 44, height: 44).background(Color(.secondarySystemBackground), in: Circle())
                        .contentShape(Circle())
                }.accessibilityIdentifier("settings")
                Button { workspace.editor = .task() } label: {
                    Label("New task", systemImage: "plus").font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(Color.command, in: Circle()).contentShape(Circle())
                }.accessibilityIdentifier("newTask")
            }
            .labelStyle(.iconOnly)
            .padding(.horizontal, 20).padding(.bottom, 8)
            .background(.background)
        }
        .navigationDestination(isPresented: $showLibrary) { TaskLibrary() }
        .navigationDestination(isPresented: $showBriefing) { DailyBriefingView() }
        .navigationDestination(isPresented: $showCapacity) { DayCapacityView() }
        .navigationDestination(isPresented: $showSearch) { SearchHome(selectTab: { tab = $0 }) }
        .navigationDestination(item: $route) { RecordPage(target: $0) }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: data.now)
        let hello = hour < 12 ? "Good morning" : hour < 17 ? "Good afternoon" : "Good evening"
        let name = UserDefaults.standard.string(forKey: "displayName")?.trimmed ?? ""
        return name.isEmpty ? hello : "\(hello), \(name)."
    }

    private func pressure(_ load: DayLoad) -> String {
        if load.overloaded && load.conflicts > 0 { return "Overloaded · commitments overlap" }
        return load.overloaded ? "Overloaded" : "Commitments overlap"
    }

    private func hero(_ brief: Briefing) -> some View {
        let rate = Metrics.fraction(Double(brief.done.count), Double(brief.total))
        let headline: String
        if let task = brief.planned.first {
            headline = "Next up: \(task.title)"
        } else if brief.total > 0 {
            headline = "Today’s tasks are done"
        } else if let event = brief.next.first {
            headline = event.allDay ? event.title : "\(event.start.formatted(date: .omitted, time: .shortened)) · \(event.title)"
        } else {
            headline = brief.suggestions.isEmpty ? "Your day is open" : "Choose today’s tasks"
        }
        return HStack(spacing: 14) {
            if brief.total > 0 && !size.isAccessibilitySize {
                ZStack {
                    Ring(value: rate, color: .command, width: 6)
                    VStack(spacing: 0) {
                        Text("\(brief.done.count)/\(brief.total)").font(.subheadline.bold())
                            .lineLimit(1).minimumScaleFactor(0.65)
                        Text("done").font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(width: 48)
                }
                .frame(width: 64, height: 64)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Text("Daily briefing")
                    Image(systemName: "chevron.right").font(.caption2.bold())
                }.font(.subheadline.bold()).foregroundStyle(Color.command)
                Text(headline).font(.title3.bold()).foregroundStyle(.primary)
                    .lineLimit(size.isAccessibilitySize ? nil : 2).multilineTextAlignment(.leading)
                if brief.total > 0 && size.isAccessibilitySize {
                    Text("\(brief.done.count) of \(brief.total) planned tasks done")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.trailing, size.isAccessibilitySize ? 0 : 52)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .background {
            BriefingArt().opacity(size.isAccessibilitySize ? 0.28 : 1)
            LinearGradient(colors: [Color(.systemBackground).opacity(0.94), Color(.systemBackground).opacity(0.72), Color(.systemBackground).opacity(0.04)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Daily briefing. \(headline). \(brief.done.count) of \(brief.total) planned tasks done. \(Metrics.duration(brief.focus)) focus. \(Metrics.duration(brief.load.available)) available.")
        .accessibilityIdentifier("dailyBriefing")
        .accessibilityHint("Opens the daily briefing")
    }

    private func shortcutRow(_ brief: Briefing) -> some View {
        let taskRate = Metrics.fraction(Double(brief.done.count), Double(brief.total))
        let focusRate = Metrics.fraction(Double(brief.focus), Double(max(target, 1)))
        let openRate = Metrics.fraction(Double(brief.load.available), Double(max(brief.load.workable, 1)))
        let columns = size.isAccessibilitySize ? 1 : 3
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            Button { workspace.editor = .dayPlan } label: {
                TodayCard(title: "Plan my day", detail: "\(brief.total) planned",
                          symbol: "list.bullet.clipboard", tint: .command, progress: taskRate)
            }
            .accessibilityIdentifier("planMyDay")
            .accessibilityLabel("Plan my day, \(brief.total) planned")
            Button { workspace.editor = .focus() } label: {
                TodayCard(title: data.running == nil ? "Focus" : "Focusing", detail: Metrics.duration(brief.focus),
                          symbol: "timer", tint: .teal, progress: focusRate)
            }
            .accessibilityHint("Opens the focus timer")
            Button { showCapacity = true } label: {
                TodayCard(title: "Open time", detail: Metrics.duration(brief.load.available),
                          symbol: "clock", tint: .orange, progress: openRate)
            }
            .accessibilityIdentifier("openTime")
            .accessibilityHint("Shows how open time is calculated")
        }
        .buttonStyle(.pressed)
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
        .listRowSeparator(.hidden)
    }

    private func weekStrip() -> some View {
        let report = WeeklyReport(data, week: data.now.week)
        let open = report.unfinished.count + report.overdue.count
        let rate = Metrics.fraction(Double(report.completed.count), Double(report.completed.count + open))
        let span = data.now.week
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("This week").font(.subheadline.bold())
                Text(span.start..<span.end.addingTimeInterval(-1), format: .interval.month(.abbreviated).day())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            ZStack {
                Ring(value: rate, color: .command, width: 4)
                Text(rate, format: .percent.precision(.fractionLength(0))).font(.caption2.bold())
            }
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)
            Label("\(report.completed.count)/\(report.completed.count + open)", systemImage: "checkmark")
                .font(.caption.weight(.medium))
                .labelStyle(.titleAndIcon)
            Label(Metrics.duration(report.actual), systemImage: "timer")
                .font(.caption.weight(.medium))
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 8, trailing: 20))
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("This week. \(report.completed.count) of \(report.completed.count + open) tasks finished. \(Metrics.duration(report.actual)) focus.")
    }
}

private struct TodayCard: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let progress: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(tint)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
            }
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            ProgressView(value: progress).tint(tint)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct DashboardHeader<Action: View>: View {
    let title: String
    @Binding var expanded: Bool
    let action: Action
    init(_ title: String, expanded: Binding<Bool>, @ViewBuilder action: () -> Action) {
        self.title = title
        _expanded = expanded
        self.action = action()
    }
    var body: some View {
        HStack {
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(title).font(.title3.bold()).foregroundStyle(.primary)
                    Image(systemName: "chevron.right").font(.caption.bold()).rotationEffect(.degrees(expanded ? 90 : 0))
                        .foregroundStyle(.secondary)
                }.frame(minHeight: 44)
            }
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(.isHeader)
            Spacer()
            action.font(.subheadline.weight(.medium)).foregroundStyle(Color.command)
        }
        .buttonStyle(.pressed)
        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 0, trailing: 20))
        .listRowSeparator(.hidden)
    }
}

struct DailyBriefingView: View {
    @Environment(\.records) private var data
    var body: some View {
        let brief = Briefing(data)
        List {
            if !brief.overdue.isEmpty {
                Section("Overdue · \(brief.overdue.count)") {
                    ForEach(brief.overdue) { TaskRow(task: $0) }
                }
            }
            Section {
                if brief.priorities.isEmpty { Text("No active tasks.").foregroundStyle(.secondary) }
                ForEach(brief.priorities) { TaskRow(task: $0) }
            } header: { Text("Top priorities") } footer: {
                Text("Ranked by deadline, importance, effort and alignment with open goals. Estimated focus: \(Metrics.duration(brief.priorities.map(\.minutes).reduce(0, +))).")
            }
            Section("Deadlines · Today and next two days") {
                if brief.upcoming.isEmpty { Text("No upcoming deadlines.").foregroundStyle(.secondary) }
                ForEach(brief.upcoming) { TaskRow(task: $0) }
            }
            Section("Remaining today") {
                if brief.next.isEmpty { Text("Your calendar is clear.").foregroundStyle(.secondary) }
                ForEach(brief.next) { TimelineRow(event: $0) }
            }
            Section("Capacity") {
                LabeledContent("Total availability", value: Metrics.duration(brief.load.total))
                LabeledContent("Still open", value: Metrics.duration(brief.load.available))
                LabeledContent("Scheduled", value: Metrics.duration(brief.load.scheduled))
                LabeledContent("Unscheduled estimates", value: Metrics.duration(brief.load.estimated))
                Text(brief.load.reason).font(.footnote).foregroundStyle(.secondary)
                if brief.load.conflicts > 0 {
                    LabeledContent("Overlaps", value: "\(brief.load.conflicts)")
                }
                if brief.load.scheduledOutside > 0 {
                    LabeledContent("Outside working hours", value: Metrics.duration(brief.load.scheduledOutside))
                }
                if brief.load.allDay > 0 { LabeledContent("All-day events", value: "\(brief.load.allDay)") }
                if brief.load.overloaded { Text("Task estimates exceed the time still open.").foregroundStyle(.orange) }
            }
            if !brief.pinned.isEmpty {
                Section("Pinned objectives") { ForEach(brief.pinned) { GoalRow(goal: $0) } }
            }
        }.navigationTitle("Daily briefing")
    }
}

struct DayCapacityView: View {
    @Environment(\.records) private var data
    var day: Date?
    var body: some View {
        let moment = day ?? data.now
        let load = data.load(on: moment)
        List {
            Section {
                CapacityStrip(load: load)
                LabeledContent("Total availability", value: Metrics.duration(load.total))
                LabeledContent("Still open", value: Metrics.duration(load.available))
                LabeledContent("Scheduled", value: Metrics.duration(load.scheduled))
                LabeledContent("Unscheduled estimates", value: Metrics.duration(load.estimated))
                if load.scheduledOutside > 0 {
                    LabeledContent("Outside availability", value: Metrics.duration(load.scheduledOutside))
                }
                if load.conflicts > 0 { LabeledContent("Overlaps", value: "\(load.conflicts)") }
                Text(load.reason).font(.footnote).foregroundStyle(load.overloaded ? .orange : .secondary)
            } footer: {
                Text("Open time is what remains in the day’s windows after the current time, scheduled commitments, and protected time. Overlapping minutes are counted once. Adjust the windows below.")
            }
            if !load.windows.isEmpty {
                Section("Open windows") {
                    ForEach(load.windows) { window in
                        LabeledContent(window.start.formatted(date: .omitted, time: .shortened), value: Metrics.duration(window.minutes))
                    }
                }
            }
            Section {
                NavigationLink("Edit availability") { AvailabilityEditor() }
                    .accessibilityIdentifier("editAvailability")
            }
        }
        .navigationTitle("Open time")
        .commandScreen()
    }
}

struct TaskLibrary: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var search = ""
    @State private var filter = 0
    var body: some View {
        let done = data.tasks.filter { $0.completed != nil }.sorted { $0.completed! > $1.completed! }
        let tasks = (filter == 0 ? data.ordered : done).filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
        List {
            Picker("Show", selection: $filter) {
                Text("Open").tag(0)
                Text("Completed").tag(1)
            }.pickerStyle(.segmented).listRowSeparator(.hidden)
            if tasks.isEmpty { ContentUnavailableView("No tasks", systemImage: "checklist") }
            ForEach(tasks) { TaskRow(task: $0) }
        }
        .listStyle(.plain).searchable(text: $search).commandScreen()
        .navigationTitle("All tasks")
        .toolbar { Button("New task", systemImage: "plus") { workspace.editor = .task() } }
    }
}

struct DayPlannerView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var chosen: [UUID] = []
    @State private var ready = false
    @State private var moving: TaskItem?
    @State private var when = Date()
    @State private var person = ""
    @State private var delegating: TaskItem?

    var body: some View {
        let suggestions = Briefing(data).suggestions
        let selected = chosen.compactMap { id in data.tasks.first { $0.id == id && $0.open } }
        let estimate = selected.reduce(0) { $0 + Ledger.remainingEstimate($1, sessions: data.sessions, on: data.now, now: data.now) }
        let load = Capacity.load(on: data.now, plan: AvailabilityStore.current, commitments: data.agenda(data.now),
                                 estimated: estimate, asOf: data.now)
        let overdue = data.deadlines.filter { $0.due! < data.now.day }
        let upcoming = data.deadlines.filter { $0.due! >= data.now && $0.due! < data.now.day.days(2) }
        List {
            Section {
                if suggestions.isEmpty { Text("No open tasks to suggest.").foregroundStyle(.secondary) }
                ForEach(suggestions) { task in
                    Button { toggle(task) } label: {
                        HStack(alignment: .top) {
                            Image(systemName: chosen.contains(task.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(Color.command)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(task.title).foregroundStyle(.primary)
                                Text(Ranking.reason(task, now: data.now)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("suggest \(task.title)")
                }
            } header: { Text("Suggested priorities") } footer: {
                Text("Suggestions follow deadline, priority, effort, and strategic classification. A critical or overdue task stays ahead of a strategic one.")
            }
            Section {
                if selected.isEmpty { Text("Choose the commitments for today.").foregroundStyle(.secondary) }
                ForEach(chosen, id: \.self) { id in
                    if let task = selected.first(where: { $0.id == id }) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(task.title)
                            Text(timing(task)).font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Remove") { toggle(task) }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Remove \(task.title) from today’s plan")
                                Button("Tomorrow") {
                                    workspace.reschedule(task, to: data.now.day.days(1).at(9), plans: data.plans)
                                    chosen.removeAll { $0 == task.id }
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("reschedule \(task.title)")
                                if !load.windows.isEmpty {
                                    Menu("Place") {
                                        ForEach(load.windows) { window in
                                            Button(window.start.formatted(date: .omitted, time: .shortened)) {
                                                workspace.place(task, at: window.start)
                                            }
                                        }
                                    }
                                    .accessibilityIdentifier("place \(task.title)")
                                }
                            }.font(.subheadline.weight(.medium))
                        }
                    }
                }
                .onMove { chosen.move(fromOffsets: $0, toOffset: $1) }
            } header: { Text("Today’s commitments") } footer: {
                Text("Tomorrow and Place change when you will do the work. Deadlines stay where you set them. \(Metrics.duration(estimate)) estimated · \(Metrics.duration(load.available)) still open.")
            }
            Section("Available time") {
                LabeledContent("Total availability", value: Metrics.duration(load.total))
                LabeledContent("Still open", value: Metrics.duration(load.available))
                LabeledContent("Scheduled", value: Metrics.duration(load.scheduled))
                LabeledContent("Unscheduled estimates", value: Metrics.duration(estimate))
                Text(load.reason).font(.footnote).foregroundStyle(load.overloaded ? .orange : .secondary)
                if load.scheduledOutside > 0 {
                    LabeledContent("Outside working hours", value: Metrics.duration(load.scheduledOutside))
                }
                if load.windows.isEmpty {
                    Text("No open window of 15 minutes or more.").foregroundStyle(.secondary)
                }
                ForEach(load.windows) { window in
                    LabeledContent(window.start.formatted(date: .omitted, time: .shortened),
                                   value: Metrics.duration(window.minutes))
                }
            }
            if !overdue.isEmpty {
                Section("Overdue") { ForEach(overdue) { task in disposition(task) } }
            }
            if !upcoming.isEmpty {
                Section("Upcoming") { ForEach(upcoming) { task in disposition(task) } }
            }
        }
        .commandScreen()
        .navigationTitle("Plan my day")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditButton()
            Button("Save") { workspace.savePlan(selected, on: data.now, plans: data.plans) }
                .accessibilityIdentifier("savePlan")
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            let existing = data.plans.first { $0.day == data.now.day }?.taskIDs
            chosen = existing ?? data.committed(on: data.now).filter { $0.open }.map(\.id)
            when = data.now.day.days(1).at(9)
        }
        .sheet(item: $moving) { task in
            NavigationStack {
                Form {
                    DatePicker("Planned time", selection: $when)
                    Text("The deadline does not change.").font(.footnote).foregroundStyle(.secondary)
                    Button("Move planned time") {
                        workspace.reschedule(task, to: when, plans: data.plans)
                        chosen.removeAll { $0 == task.id }
                        moving = nil
                    }
                }
                .navigationTitle(task.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Cancel") { moving = nil } }
            }
            .presentationDetents([.medium])
        }
        .alert("Delegate", isPresented: Binding(get: { delegating != nil }, set: { if !$0 { delegating = nil } })) {
            TextField("Person", text: $person)
            Button("Delegate") {
                if let delegating { workspace.delegate(delegating, to: person) }
                if let id = delegating?.id { chosen.removeAll { $0 == id } }
                person = ""
                delegating = nil
            }
            Button("Cancel", role: .cancel) { delegating = nil }
        } message: { Text("This stays on the device and removes the task from today’s active list.") }
    }

    private func timing(_ task: TaskItem) -> String {
        var parts: [String] = []
        if let due = task.due { parts.append("Due \(due.formatted(date: .abbreviated, time: .shortened))") }
        if let planned = task.planned { parts.append("Planned \(planned.formatted(date: .abbreviated, time: .shortened))") }
        return parts.isEmpty ? "No deadline" : parts.joined(separator: " · ")
    }

    private func toggle(_ task: TaskItem) {
        if let index = chosen.firstIndex(of: task.id) { chosen.remove(at: index) }
        else { chosen.append(task.id) }
    }

    @ViewBuilder private func disposition(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(task.title)
            HStack {
                Button("Include") { if !chosen.contains(task.id) { chosen.append(task.id) } }
                Button("Tomorrow") {
                    workspace.reschedule(task, to: data.now.day.days(1).at(9), plans: data.plans)
                    chosen.removeAll { $0 == task.id }
                }.accessibilityIdentifier("reschedule \(task.title)")
                Button("Pick time") { when = task.due ?? data.now.day.days(1).at(9); moving = task }
            }.font(.subheadline.weight(.medium)).buttonStyle(.borderless)
        }
    }
}

struct SearchHome: View {
    var selectTab: ((Int) -> Void)? = nil
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var query = ""
    @State private var route: LifeTarget?

    var body: some View {
        let hits = LifeSearch.find(query, in: data)
        VStack(spacing: 0) {
            TextField("Search", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("searchField")
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            List {
                if query.trimmed.isEmpty {
                    ContentUnavailableView("Search", systemImage: "magnifyingglass",
                                           description: Text("Tasks, projects, goals, notes, ideas, routines, folders, and the schedule."))
                } else if hits.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ForEach(LifeSearch.groups, id: \.self) { group in
                        let rows = hits.filter { $0.group == group }
                        if !rows.isEmpty {
                            Section(group) {
                                ForEach(rows) { hit in
                                    searchRow(hit)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .commandScreen()
        .navigationDestination(item: $route) { RecordPage(target: $0) }
    }

    @ViewBuilder private func searchRow(_ hit: SearchHit) -> some View {
        switch hit.target {
        case .project, .routine, .folder, .entry, .training, .sermon:
            NavigationLink { RecordPage(target: hit.target) } label: { searchLabel(hit) }
                .accessibilityIdentifier("searchHit \(hit.id)")
        default:
            Button {
                RecordRouter(data: data, workspace: workspace, route: $route, selectTab: selectTab).open(hit.target)
            } label: { searchLabel(hit) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("searchHit \(hit.id)")
        }
    }

    private func searchLabel(_ hit: SearchHit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(hit.title)
            if !hit.detail.trimmed.isEmpty {
                Text(hit.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RecordPage: View {
    @Environment(\.records) private var data
    let target: LifeTarget

    var body: some View {
        switch target {
        case .project(let id):
            if let project = data.projects.first(where: { $0.id == id }) { ProjectDetailView(project: project) }
        case .routine(let id):
            if let routine = data.routines.first(where: { $0.id == id }) { RoutineRun(routine: routine) }
        case .folder(let id):
            if let hub = data.hubs.first(where: { $0.id == id }) { CustomWorkspaceHome(hub: hub) }
        case .entry(let id):
            if let entry = data.entries.first(where: { $0.id == id }),
               let hub = data.hubs.first(where: { $0.id == entry.workspaceID }) {
                CustomEntryEditor(hub: hub, entry: entry)
            }
        case .training:
            ModuleScreen(id: .training)
        case .sermon(let id):
            if let sermon = data.sermons.first(where: { $0.id == id }) { SermonDetail(sermon: sermon) }
        case .task, .inbox, .goal, .block, .event:
            EmptyView()
        }
    }
}

struct RecordRouter {
    var data: Records
    var workspace: Workspace
    var route: Binding<LifeTarget?>
    var selectTab: ((Int) -> Void)?

    @MainActor func open(_ target: LifeTarget) {
        switch target {
        case .task(let id):
            guard let task = data.tasks.first(where: { $0.id == id }) else { return }
            workspace.editor = .task(task)
        case .inbox(let id):
            guard let item = data.inbox.first(where: { $0.id == id }) else { return }
            workspace.editor = .inbox(item)
        case .goal(let id):
            guard let goal = data.goals.first(where: { $0.id == id }), let area = goal.area else { return }
            workspace.editor = .goal(goal, area: area)
        case .block(let id):
            guard let block = data.blocks.first(where: { $0.id == id }) else { return }
            workspace.editor = .block(block, day: block.start)
        case .event(let id):
            guard let event = data.events.first(where: { $0.id == id }) else { return }
            workspace.calendar.selectedDay = event.start
            selectTab?(3)
        case .project, .routine, .folder, .entry, .training, .sermon:
            route.wrappedValue = target
        }
    }
}
