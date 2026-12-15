import SwiftUI

struct TodayView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Environment(\.dynamicTypeSize) private var size
    @Binding var tab: Int
    @State private var priorities = true
    @State private var schedule = true
    @State private var goals = true
    @State private var routinesOpen = true
    @State private var showLibrary = false
    @State private var showBriefing = false
    @State private var showCapacity = false
    @AppStorage("focusTarget") private var target = 120

    var body: some View {
        let brief = Briefing(data)
        let routines = data.routines.filter { Routines.occurs($0, on: data.now) }
        List {
            VStack(alignment: .leading, spacing: 10) {
                Button { showBriefing = true } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").foregroundStyle(Color.command)
                            Text("Daily briefing").font(.headline)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        Text(summary(brief)).font(.subheadline).foregroundStyle(.primary.opacity(0.74))
                            .multilineTextAlignment(.leading).lineLimit(2)
                    }
                    .padding(.leading, 14).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                    .background { BriefingArt().opacity(size.isAccessibilitySize ? 0.22 : 1) }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                HStack(spacing: 14) {
                    Button { workspace.editor = .dayPlan } label: {
                        Label("Plan my day", systemImage: "list.bullet.clipboard")
                    }
                    .accessibilityIdentifier("planMyDay")
                    if brief.load.conflicts > 0 || brief.load.overloaded {
                        Button { showCapacity = true } label: {
                            Label(pressure(brief.load), systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)

            if let running = data.running {
                Button { workspace.editor = .focus() } label: {
                    Label("Focusing on \(running.subject)", systemImage: "timer")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.teal)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .listRowSeparator(.hidden)
                .accessibilityHint("Opens the focus timer")
            }

            DashboardHeader("Top priorities", expanded: $priorities) {
                Button("View all") { showLibrary = true }
                    .accessibilityIdentifier("viewAllTasks")
            }
            if priorities {
                if brief.priorities.isEmpty {
                    Label("All clear. Add a task with +.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary).listRowSeparator(.hidden)
                }
                ForEach(brief.priorities) { task in TaskRow(task: task) }
            }
            todayStats(brief)
            if !brief.next.isEmpty {
            DashboardHeader("Up next", expanded: $schedule) {
                Button("See plan") {
                    workspace.calendar.selectedDay = data.now.day
                    tab = 3
                }
            }
            if schedule {
                ForEach(brief.next.prefix(3)) { event in TimelineRow(event: event) }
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
        }
        .listStyle(.plain)
        .commandScreen()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Today").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text(todayLine)
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                Spacer()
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
    }

    private var todayLine: String {
        let date = data.now.formatted(.dateTime.weekday(.wide).month(.wide).day())
        let name = UserDefaults.standard.string(forKey: "displayName")?.trimmed ?? ""
        return name.isEmpty ? date : "\(name) · \(date)"
    }

    private func summary(_ brief: Briefing) -> String {
        let overdue = brief.overdue.count
        let open = Metrics.duration(brief.load.available)
        let first = overdue > 0 ? "\(overdue) overdue" : "\(open) open"
        let second = brief.load.overloaded ? "Day is overloaded" : "\(Metrics.duration(brief.load.scheduled)) scheduled"
        return "\(first)  ·  \(second)"
    }

    private func pressure(_ load: DayLoad) -> String {
        if load.overloaded && load.conflicts > 0 { return "Overloaded · commitments overlap" }
        return load.overloaded ? "Overloaded" : "Commitments overlap"
    }

    private func todayStats(_ brief: Briefing) -> some View {
        let columns = size.isAccessibilitySize ? 1 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 12) {
            Button { showLibrary = true } label: {
                Stat(title: "Tasks", value: "\(brief.done.count)/\(brief.total)", symbol: "checkmark",
                     progress: Metrics.fraction(Double(brief.done.count), Double(brief.total)), color: .command)
            }
            .accessibilityHint("Opens the task list")
            Button { showCapacity = true } label: {
                Stat(title: "Open time", value: Metrics.duration(brief.load.available), symbol: "clock",
                     progress: Metrics.fraction(Double(brief.load.available), Double(max(1, brief.load.workable))), color: .orange)
            }
            .accessibilityIdentifier("openTime")
            .accessibilityHint("Shows how open time is calculated")
            Button { workspace.editor = .focus() } label: {
                Stat(title: data.running == nil ? "Focus" : "Focusing", value: Metrics.duration(brief.focus),
                     symbol: "timer", progress: Metrics.fraction(Double(brief.focus), Double(target)), color: .teal)
            }
            .accessibilityHint("Opens the focus timer")
            Button { tab = 4 } label: {
                Stat(title: "Goals", value: brief.strategy.formatted(.percent.precision(.fractionLength(0))),
                     symbol: "scope", progress: brief.strategy, color: .purple)
            }
            .accessibilityHint("Opens the weekly review")
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
        .listRowSeparator(.hidden)
    }
}

private struct Stat: View {
    let title: String
    let value: String
    let symbol: String
    let progress: Double
    let color: Color
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Ring(value: progress, color: color, width: 3.5)
                Image(systemName: symbol).font(.footnote.bold()).foregroundStyle(color)
            }.frame(width: 33, height: 33).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.subheadline.bold()).monospacedDigit().minimumScaleFactor(0.75)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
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
        .buttonStyle(.plain)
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
        let suggestions = Array(data.ordered.prefix(3))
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
