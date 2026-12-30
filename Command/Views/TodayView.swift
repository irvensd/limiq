import SwiftUI

extension EnvironmentValues {
    var usesVerticalToolbar: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) { return toolbarVerticalEdge != nil }
        #endif
        return false
    }
}

struct TodayView: View {
    @Environment(\.usesVerticalToolbar) private var verticalBars
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Binding var tab: Int
    @AppStorage(FirstStep.key) private var progress = -1
    @State private var expandedSteps: Bool?
    @State private var showAllSteps = false
    private var personalized: Bool { progress >= 0 }
    private var guiding: Bool { personalized && progress < FirstStep.all }
    @State private var priorities = true
    @State private var suggestionsOpen = true
    @State private var goals = true
    @State private var routinesOpen = true
    #if DEBUG
    @State private var showLibrary = AppLaunch.storeName.hasPrefix("UITest-") && ProcessInfo.processInfo.environment["COMMAND_TASKS"] == "1"
    #else
    @State private var showLibrary = false
    #endif
    @State private var showBriefing = false
    @State private var showCapacity = false
    @State private var showTraining = false
    @State private var showSearch = false
    @State private var attention = true
    @State private var route: LifeTarget?

    var body: some View {
        let brief = Briefing(data)
        GeometryReader { bounds in
            let split = verticalBars && bounds.size.width >= 760 && !textSize.isAccessibilitySize
            HStack(spacing: 0) {
                dashboard(brief, split: split)
                    .padding(.trailing, split ? 14 : 0)
                if split {
                    Divider().padding(.vertical, 12)
                    List {
                        if guiding { guide(split: true) }
                        if !guiding || !data.agenda(data.now).isEmpty { agendaRows(split: true) }
                    }
                        .padding(.leading, 24)
                        .padding(.trailing, 10)
                        .environment(\.defaultMinListRowHeight, 24)
                        .listStyle(.plain)
                        .commandScreen()
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !verticalBars {
                CommandDate(title: data.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if personalized {
                    Button("New task", systemImage: "plus") { workspace.editor = .task() }
                }
                Button("Search", systemImage: "magnifyingglass") { showSearch = true }
                    .accessibilityIdentifier("search")
                Menu {
                    Button("Add a task", systemImage: "plus") { workspace.editor = .task() }
                    Button("Plan my day", systemImage: "calendar") { workspace.editor = .dayPlan }
                    Button("All tasks", systemImage: "checklist") { showLibrary = true }
                    Button("Daily briefing", systemImage: "list.bullet.rectangle") { showBriefing = true }
                        .accessibilityIdentifier("dailyBriefing")
                    Button("Training", systemImage: "dumbbell") { showTraining = true }
                    Button("Available time", systemImage: "clock") { showCapacity = true }
                        .accessibilityIdentifier("openTime")
                    Divider()
                    Button("Settings", systemImage: "gearshape") { workspace.editor = .settings }
                        .accessibilityIdentifier("settings")
                } label: {
                    Label("More", systemImage: "ellipsis")
                }.accessibilityIdentifier("todayMore")
            }
        }
        .navigationDestination(isPresented: $showLibrary) { TaskLibrary() }
        .navigationDestination(isPresented: $showBriefing) { DailyBriefingView() }
        .navigationDestination(isPresented: $showTraining) { TrainingHome() }
        .navigationDestination(isPresented: $showCapacity) { DayCapacityView() }
        .navigationDestination(isPresented: $showSearch) { SearchHome(selectTab: { tab = $0 }) }
        .navigationDestination(item: $route) { RecordPage(target: $0) }
    }

    private func dashboard(_ brief: Briefing, split: Bool) -> some View {
        let routines = data.routines.filter { Routines.occurs($0, on: data.now) }
        let feed = LifeEngine.items(data, moments: data.entryMoments, shared: data.sharedFolders,
                                    announced: ModuleBridge.cards(data, pinnedOnly: true).map(\.status),
                                    activity: workspace.health.reading.workouts).filter { item in
            !data.programs.contains { item.id == "training-\($0.id)" && data.occurrence($0, on: data.now) != nil }
        }
        let featured = brief.planned.isEmpty ? brief.next.first(where: { !$0.allDay }) : nil
        let agenda = personalized ? brief.next : brief.next.filter { $0.id != featured?.id }
        let empty = brief.planned.isEmpty && brief.next.isEmpty
        let quickStart = verticalBars && brief.total == 0 && data.agenda(data.now).isEmpty &&
            brief.suggestions.isEmpty && data.running == nil
        return List {
            if verticalBars {
                Text(data.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.command)
                    .listRowSeparator(.hidden)
            }
            Text("Today").font(CommandDesign.pageTitle)
                .accessibilityAddTraits(.isHeader).listRowSeparator(.hidden)
            TodayWorkout()
            if personalized {
                PersonalBrief(brief: brief, compact: verticalBars && !split)
                    .listRowInsets(EdgeInsets(top: 4, leading: 18, bottom: 6, trailing: 18))
                    .listRowSeparator(.hidden)
                if guiding && !split { guide(split: false) }
            } else {
                hero(brief, event: featured, quickStart: quickStart)
                    .listRowInsets(EdgeInsets(top: 4, leading: CommandDesign.gutter, bottom: 4, trailing: CommandDesign.gutter))
                    .listRowSeparator(.visible, edges: .bottom)
            }
            if !personalized && !verticalBars && empty && brief.suggestions.isEmpty {
                heading("Quick start")
                shortcut("Add a task", "plus", "newTask") { workspace.editor = .task() }
                shortcut("Schedule time", "calendar", "scheduleTime") { workspace.editor = .block(day: data.now) }
                if data.running == nil {
                    shortcut("Start a focus timer", "timer", "todayFocus") { workspace.editor = .focus() }
                }
            }
            if let running = data.running {
                Button { workspace.editor = .focus() } label: {
                    Label("Focusing on \(running.subject)", systemImage: "timer")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.teal)
                }.buttonStyle(.pressed).listRowSeparator(.hidden)
            }
            if !brief.overdue.isEmpty {
                Button { showBriefing = true } label: {
                    Label("\(brief.overdue.count) overdue", systemImage: "clock.badge.exclamationmark")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.red)
                }.buttonStyle(.pressed).listRowSeparator(.hidden)
            }
            if brief.load.conflicts > 0 || brief.load.overloaded {
                Button { showCapacity = true } label: {
                    Label(pressure(brief.load), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.pressed)
                .listRowSeparator(.hidden)
            }

            if !workspace.health.usingSample, let line = workspace.health.reading.todayLine {
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Color.commandSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("healthToday")
                    .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
                    .listRowSeparator(.hidden)
            }

            if verticalBars {
                if !split && (!personalized || !data.agenda(data.now).isEmpty) { agendaRows(split: false) }
                if quickStart && !personalized {
                    heading("Shortcuts")
                    shortcut("Start a focus timer", "timer", "todayFocus") { workspace.editor = .focus() }
                    shortcut("Capture an idea", "square.and.pencil", "todayCapture") { workspace.editor = .create(.idea) }
                }
            } else if !agenda.isEmpty {
                HStack {
                    heading("Agenda")
                    Spacer()
                    Button("See plan") { openPlan(data.now) }.font(.subheadline).foregroundStyle(Color.command).buttonStyle(.plain)
                }.listRowSeparator(.hidden)
                ForEach(agenda) { event in
                    TimelineRow(event: event, compact: true)
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                }
            }
            let remaining = brief.planned.dropFirst(personalized ? 0 : 1)
            if split && brief.total > 0 {
                DashboardHeader("Priorities", expanded: $priorities) {
                    Text("\(brief.done.count) of \(brief.total) done").foregroundStyle(Color.commandSecondary)
                }
                if priorities {
                    ForEach(brief.planned + brief.done) { task in TaskRow(task: task, showArea: false) }
                }
            } else if !remaining.isEmpty {
                DashboardHeader("Planned today", expanded: $priorities) { }
                if priorities {
                    ForEach(remaining.prefix(3)) { task in TaskRow(task: task) }
                }
            }
            if !brief.suggestions.isEmpty {
                DashboardHeader("Suggested", expanded: $suggestionsOpen) {
                    Button("View all") { showLibrary = true }.accessibilityIdentifier("viewAllTasks")
                }
                if suggestionsOpen {
                    ForEach(brief.suggestions) { task in
                        HStack(spacing: 4) {
                            TaskRow(task: task)
                            Button {
                                workspace.savePlan(brief.planned + [task], on: data.now, plans: data.plans)
                            } label: {
                                Image(systemName: "plus").font(CommandDesign.sectionTitle)
                                    .foregroundStyle(Color.command).frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.pressed)
                            .accessibilityLabel("Add \(task.title) to today")
                            .accessibilityIdentifier("addToToday \(task.title)")
                        }
                    }
                }
            }
            if !personalized && (!brief.suggestions.isEmpty || !brief.planned.isEmpty || (verticalBars && empty && !quickStart)) {
                shortcut("Add a task", "plus", "newTask") { workspace.editor = .task() }
            }
            if brief.suggestions.isEmpty && !data.tasks.isEmpty {
                shortcut("View all tasks", "checklist", "viewAllTasks") { showLibrary = true }
            }
            if !brief.planned.isEmpty || data.running != nil {
                shortcut("Plan my day", "calendar", "planMyDay") { workspace.editor = .dayPlan }
                    .accessibilityLabel("Plan my day, \(brief.total) planned")
            }
            let pins = ModuleBridge.cards(data, pinnedOnly: true)
            if !pins.isEmpty {
                Section {
                    ForEach(pins) { card in
                        NavigationLink { ModuleScreen(id: card.id) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.title).font(.subheadline.weight(.semibold))
                                    Text(card.status).font(.caption).foregroundStyle(Color.commandSecondary)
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
                                    Text(item.detail).font(.caption).foregroundStyle(Color.commandSecondary)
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
            let report = WeeklyReport(data, week: data.now.week)
            if !report.completed.isEmpty || !report.unfinished.isEmpty || !report.overdue.isEmpty || report.actual > 0 {
                weekStrip(report)
            }
        }
        .listStyle(.plain)
        .commandScreen()
    }

    private func openPlan(_ day: Date) {
        workspace.calendar.selectedDay = day.day
        tab = 3
    }

    @ViewBuilder private func agendaRows(split: Bool) -> some View {
        let events = data.agenda(data.now)
        let inset: CGFloat = split ? 0 : CommandDesign.gutter
        let previous = events.filter { !$0.allDay && $0.end <= data.now }.max { $0.end < $1.end }
        let upcoming = events.filter { $0.allDay || $0.end > data.now }
        HStack {
            Text("Agenda").font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("See plan") { openPlan(data.now) }
                .font(.subheadline).foregroundStyle(Color.command).buttonStyle(.plain)
                .frame(minHeight: 44)
        }.listRowSeparator(.hidden)
        if split || events.isEmpty {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = data.now.week.start.days(offset)
                    let today = day == data.now.day
                    Button { openPlan(day) } label: {
                        VStack(spacing: 6) {
                            Text(day.formatted(.dateTime.weekday(.narrow)))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(today ? Color.command : Color.commandSecondary)
                            Text(day.formatted(.dateTime.day()))
                                .font(.body.weight(.medium))
                                .frame(width: 34, height: 34)
                                .foregroundStyle(today ? Color(uiColor: .systemBackground) : .primary)
                                .background(today ? Color.command : Color.clear, in: Circle())
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressed)
                    .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                    .accessibilityAddTraits(today ? .isSelected : [])
                }
            }.dynamicTypeSize(...DynamicTypeSize.xLarge).padding(.bottom, 8)
        }
        if let previous {
            TimelineRow(event: previous, agenda: true).foregroundStyle(Color.commandSecondary)
                .listRowInsets(EdgeInsets(top: 6, leading: inset, bottom: 6, trailing: inset))
                .listRowSeparator(.hidden)
        }
        if events.contains(where: { !$0.allDay }) {
            HStack(spacing: 8) {
                Text(data.now, style: .time).font(.footnote.monospacedDigit().weight(.medium))
                    .frame(minWidth: 76, alignment: .leading).fixedSize()
                Rectangle().frame(height: 1).overlay(alignment: .leading) { Circle().frame(width: 7, height: 7) }
            }
            .foregroundStyle(Color.command)
            .accessibilityLabel("Current time, \(data.now.formatted(date: .omitted, time: .shortened))")
            .listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset))
        }
        ForEach(upcoming) { event in
            TimelineRow(event: event, agenda: true).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 9, leading: inset, bottom: 9, trailing: inset))
        }
        if upcoming.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(events.isEmpty ? "No events today" : "No more events today").font(CommandDesign.sectionTitle)
                Text("Pick a time for a focus block.").foregroundStyle(Color.commandSecondary)
                Button { workspace.editor = .block(day: data.now) } label: {
                    Label("Schedule time", systemImage: "calendar.badge.plus").frame(minHeight: 44)
                }.buttonStyle(.plain).foregroundStyle(Color.command).accessibilityIdentifier("scheduleTime")
            }.padding(.top, 16).listRowSeparator(.hidden)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
            .padding(.top, 10).listRowSeparator(.hidden)
    }

    private func shortcut(_ title: String, _ symbol: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).frame(width: 24)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.commandSecondary)
            }.frame(minHeight: 50).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    private func pressure(_ load: DayLoad) -> String {
        if load.overloaded && load.conflicts > 0 { return "Overloaded · commitments overlap" }
        return load.overloaded ? "Overloaded" : "Commitments overlap"
    }

    private func hero(_ brief: Briefing, event: Commitment?, quickStart: Bool) -> some View {
        let task = brief.planned.first
        let hasNext = task != nil || event != nil
        return VStack(alignment: .leading, spacing: 7) {
            if quickStart {
                Text("Quick start").font(.subheadline.weight(.medium)).foregroundStyle(Color.command)
            } else if hasNext {
                Text(event.map { $0.start <= data.now } == true ? "Now" : "Up next")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.command)
            }
            if quickStart {
                Text("Plan your day").font(.title)
                Text("Choose what to focus on first.").foregroundStyle(Color.commandSecondary)
            } else if let task {
                Button { workspace.editor = .task(task) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(task.title).font(.title)
                        Text([Metrics.duration(task.minutes), task.area?.name].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(Color.commandSecondary)
                    }.multilineTextAlignment(.leading)
                }.accessibilityIdentifier("openTask \(task.title)")
            } else if let event {
                TimelineRow(event: event, featured: true)
            } else {
                Text(brief.total > 0 ? "Today’s tasks are done" : !brief.next.isEmpty ? "All-day agenda" :
                     brief.suggestions.isEmpty ? "A clear day." : "Plan your day").font(.title)
                Text(brief.next.isEmpty ? (data.agenda(data.now).isEmpty ? "Nothing on your calendar." : "No more events today.") : "No timed events left.")
                    .foregroundStyle(Color.commandSecondary)
            }
            HStack {
                if quickStart {
                    Button { workspace.editor = .task() } label: {
                        Label("Add a task", systemImage: "plus")
                    }.accessibilityIdentifier("newTask")
                } else if hasNext || data.running != nil {
                    Button {
                        if data.running == nil {
                            let timer = FocusViewModel()
                            timer.selection = task
                            if let task { timer.minutes = min(180, max(5, task.minutes)) }
                            timer.start(workspace, subject: event?.title)
                        }
                        workspace.editor = .focus(task)
                    } label: {
                        Label(data.running == nil ? "Start focus" : "View timer", systemImage: data.running == nil ? "play.fill" : "timer")
                    }.accessibilityIdentifier("todayFocus")
                } else {
                    Button { workspace.editor = .dayPlan } label: {
                        HStack { Text("Plan my day"); Image(systemName: "arrow.right") }
                    }.accessibilityIdentifier("planMyDay")
                        .accessibilityLabel("Plan my day, \(brief.total) planned")
                }
                if let task {
                    Button { workspace.toggle(task, in: data) } label: {
                        Image(systemName: "checkmark.circle").font(.title2).frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Complete \(task.title)")
                }
            }.buttonStyle(CommandActionStyle()).padding(.top, 12)
        }
        .buttonStyle(.plain)
        .padding(.top, hasNext || quickStart ? 12 : 36).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func weekStrip(_ report: WeeklyReport) -> some View {
        let open = report.unfinished.count + report.overdue.count
        let rate = Metrics.fraction(Double(report.completed.count), Double(report.completed.count + open))
        let span = data.now.week
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("This week").font(.subheadline.bold())
                Text(span.start..<span.end.addingTimeInterval(-1), format: .interval.month(.abbreviated).day())
                    .font(.caption).foregroundStyle(Color.commandSecondary)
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
                    Text(title).font(CommandDesign.sectionTitle).foregroundStyle(.primary)
                    Image(systemName: "chevron.right").font(.caption.bold()).rotationEffect(.degrees(expanded ? 90 : 0))
                        .foregroundStyle(Color.commandSecondary)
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
    @Environment(\.usesVerticalToolbar) private var verticalBars
    @Environment(\.dynamicTypeSize) private var size
    @State private var search = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @State private var selected: UUID?
    @State private var editing: UUID?
    @State private var expanded = false

    private func matches(_ task: TaskItem) -> Bool {
        search.isEmpty || task.title.localizedCaseInsensitiveContains(search)
    }

    var body: some View {
        GeometryReader { bounds in
            let wide = verticalBars && bounds.size.width >= 760 && !size.isAccessibilitySize
            let groups = TaskGroups(data: data)
            let current = groups.all.first { $0.id == selected && matches($0) } ?? groups.all.first(where: matches)
            HStack(spacing: 0) {
                List {
                    if search.isEmpty {
                        progress(groups)
                            .listRowSeparator(.hidden)
                    }
                    if !groups.all.contains(where: matches) {
                        ContentUnavailableView(search.isEmpty ? "No tasks yet" : "No matching tasks", systemImage: "checklist")
                    }
                    section("Today", tasks: groups.today, selection: wide ? current?.id : nil)
                    Button("Add task", systemImage: "plus") { workspace.editor = .task() }
                        .frame(minHeight: 44).foregroundStyle(Color.command)
                    section("Tomorrow", tasks: groups.tomorrow, selection: wide ? current?.id : nil)
                    section("Other tasks", tasks: groups.other, selection: wide ? current?.id : nil)
                    let done = groups.done.filter(matches)
                    if !done.isEmpty {
                        DisclosureGroup(isExpanded: $expanded) {
                            rows(done, selection: wide ? current?.id : nil)
                        } label: {
                            LabeledContent("Completed", value: done.count.formatted())
                        }.accessibilityIdentifier("completedTasks")
                    }
                }
                .listStyle(.plain)
                .safeAreaInset(edge: .top) {
                    if searching {
                        TextField("Search tasks", text: $search)
                            .textFieldStyle(.roundedBorder)
                            .padding(.horizontal)
                            .focused($searchFocused)
                            .onAppear { searchFocused = true }
                    }
                }
                .onChange(of: search) { if !search.isEmpty { expanded = true } }
                .padding(.trailing, wide ? 18 : 0)
                if wide {
                    Divider()
                    if let current {
                        if editing == current.id {
                            QuickTaskEditor(task: current, action: .edit, inline: true) { editing = nil }.id(current.id)
                        } else { details(current).padding(.leading, 22) }
                    } else {
                        ContentUnavailableView("Select a task", systemImage: "checklist")
                    }
                }
            }
        }
        .commandScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(searching ? "Close search" : "Search tasks", systemImage: searching ? "xmark" : "magnifyingglass") {
                searching.toggle()
                if !searching { search = "" }
            }
            Button("New task", systemImage: "plus") { workspace.editor = .task() }
        }
    }

    private func progress(_ groups: TaskGroups) -> some View {
        let count = groups.finished + groups.today.count
        return VStack(spacing: 14) {
            LabeledContent {
                if count > 0 { Text("\(groups.finished) of \(count) done").font(.subheadline) }
            } label: { Text("My tasks").font(.largeTitle.bold()) }
            if count > 0 {
                if count <= 20 {
                    HStack(spacing: 4) {
                        ForEach(0..<count, id: \.self) { index in
                            Capsule().fill(index < groups.finished ? Color.command : Color(.systemGray5))
                        }
                    }.frame(height: 4).accessibilityHidden(true)
                } else { ProgressView(value: Double(groups.finished), total: Double(count)).tint(.command) }
            }
        }.padding(.vertical, 8)
    }

    @ViewBuilder private func section(_ name: String, tasks: [TaskItem], selection: UUID?) -> some View {
        let visible = tasks.filter(matches)
        if !visible.isEmpty {
            LabeledContent {
                let minutes = visible.reduce(0) {
                    $0 + Ledger.remainingEstimate($1, sessions: data.sessions, on: name == "Tomorrow" ? data.now.day.days(1) : data.now, now: data.now)
                }
                Text("\(Metrics.duration(minutes)) left").font(.subheadline)
            } label: { Text(name).font(.title3.bold()) }
            .listRowSeparator(.hidden)
            rows(visible, selection: selection)
        }
    }

    private func rows(_ tasks: [TaskItem], selection: UUID?) -> some View {
        ForEach(tasks) { task in
            TaskRow(task: task, select: selection == nil ? nil : { item in
                selected = item.id
                editing = nil
            })
            .listRowBackground(selection == task.id ? Color.command.opacity(0.09) : Color.clear)
        }
    }

    private func details(_ task: TaskItem) -> some View {
        List {
            Text("Task details").font(.subheadline).foregroundStyle(.secondary)
            Button { workspace.editor = .task(task) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(task.title).font(.title.bold())
                    Text([task.area?.name, task.project?.title].compactMap { $0 }.joined(separator: " / "))
                        .foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain)
            LabeledContent("Planned", value: task.planned?.formatted() ?? "Unscheduled")
            LabeledContent("Deadline", value: task.due?.formatted() ?? "None")
            LabeledContent("Duration", value: Metrics.duration(task.minutes))
            LabeledContent("Priority", value: task.priority.name)
            if !task.notes.isEmpty {
                Text("Notes").font(.headline)
                Text(task.notes).foregroundStyle(.secondary)
            }
            Button("Quick edit", systemImage: "pencil") { selected = task.id; editing = task.id }
            if task.open {
                Button("Start focus", systemImage: "timer") { workspace.editor = .focus(task) }
                    .buttonStyle(.borderedProminent).tint(.command)
            } else if task.completed != nil {
                Button("Reopen task") { workspace.toggle(task, in: data) }
            }
        }.listStyle(.plain)
    }
}

struct TaskGroups {
    let today, tomorrow, other, done: [TaskItem]
    let finished: Int
    var all: [TaskItem] { today + tomorrow + other + done }

    init(data: Records) {
        let start = data.now.day
        let next = start.days(1)
        let open = data.ordered
        let committed = data.committed(on: start)
        let ids = Set(committed.map(\.id))
        let nextIDs = Set(data.committed(on: next).map(\.id))
        func day(_ task: TaskItem) -> Date? {
            if task.start(on: start) != nil { return start }
            if let planned = task.planned { return planned.day }
            if ids.contains(task.id) { return start }
            if nextIDs.contains(task.id) { return next }
            return task.due?.day
        }
        let first = committed.filter { $0.open && day($0) == start }
        today = first + open.filter { !ids.contains($0.id) && day($0) == start }
        tomorrow = open.filter { day($0) == next }
        other = open.filter { day($0) != start && day($0) != next }
        done = data.tasks.filter { $0.completed != nil }.sorted { $0.completed! > $1.completed! }
        finished = done.filter { $0.completed?.day == start }.count
    }
}

struct PlannerSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        var size = PagePresentationSizing.page.proposedSize(for: root, context: context)
        // Let the sheet clamp to compact screens and use both panes on wide displays.
        size.width = 840
        return size
    }
}

struct DayPlannerView: View {
    @Environment(\.records) private var data
    @Environment(\.colorScheme) private var scheme
    @Environment(Workspace.self) private var workspace
    @Environment(\.dynamicTypeSize) private var type
    @State private var chosen = [UUID]()
    @State private var choices = [UUID: DayDraft.Choice]()
    @State private var pins = [UUID: Date]()
    @State private var removed = Set<UUID>()
    @State private var preview = false
    @State private var ready = false
    @State private var inspecting: TaskItem?
    @State private var selectedID: UUID?
    @State private var showAll = false
    @State private var delegating: TaskItem?
    @State private var person = ""

    private var selected: [TaskItem] {
        chosen.compactMap { id in data.tasks.first { $0.id == id && $0.open } }
    }

    private func draft(_ change: (UUID, DayDraft.Choice)? = nil) -> DayDraft {
        var options = choices
        if let change { options[change.0] = change.1 }
        return DayDraft(data, tasks: selected, choices: options, pins: pins, removed: removed)
    }

    var body: some View {
        let plan = draft()
        let issue = preview ? plan.conflicts.first : nil
        GeometryReader { bounds in
            let wide = bounds.size.width >= 650 && !type.isAccessibilitySize
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    List {
                        summary(plan, issue: issue)
                        if let issue { adjustment(issue) }
                        else if preview { timeline(plan, wide: wide) }
                        else { priorities(plan) }
                    }
                    .listStyle(.plain)
                    .environment(\.defaultMinListRowHeight, 44)
                    if issue == nil {
                        Button {
                            if preview { workspace.applyDraft(plan, tasks: selected, data: data) }
                            else { preview = true }
                        } label: {
                            Text(preview ? "Save today’s plan" : "Preview time blocks")
                                .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.command)
                        .accessibilityIdentifier(preview ? "savePlan" : "previewPlan")
                        .disabled(chosen.isEmpty && data.committed(on: data.now).isEmpty)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                    }
                }
                .padding(.trailing, wide ? 16 : 0)
                if wide {
                    Divider()
                    List {
                        if let issue { impact(issue) }
                        else if preview, let item = selected.first(where: { $0.id == selectedID }) ?? selected.first {
                            details(item, plan)
                        } else {
                            Text("Schedule preview").font(.title2.bold()).listRowSeparator(.hidden)
                            timeline(plan, wide: true)
                        }
                    }.listStyle(.plain).padding(.leading, 20)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(preview ? "Back" : "Cancel") {
                    if preview { preview = false } else { workspace.editor = nil }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Text(data.now.formatted(.dateTime.weekday().month().day())).foregroundStyle(.secondary)
            }
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            let committed = data.committed(on: data.now).filter(\.open)
            chosen = committed.map(\.id)
            for task in data.ordered where task.start(on: data.now) != nil {
                if !chosen.contains(task.id) { chosen.append(task.id) }
                if let start = task.start(on: data.now), start >= data.now { pins[task.id] = start }
                if task.continuationStart?.day == data.now.day.days(1) { choices[task.id] = .split }
            }
            #if DEBUG
            if AppLaunch.storeName.hasPrefix("UITest-"), let mode = ProcessInfo.processInfo.environment["COMMAND_PLANNER"] {
                preview = mode != "choose"
            }
            #endif
        }
        .sheet(item: $inspecting) { item in
            NavigationStack {
                List { details(item, draft()) }.listStyle(.plain)
                    .toolbar { Button("Done") { inspecting = nil } }
            }.presentationDetents([.medium, .large])
        }
        .alert("Delegate", isPresented: Binding(get: { delegating != nil }, set: { if !$0 { delegating = nil } })) {
            TextField("Person", text: $person)
            Button("Delegate now") {
                if let task = delegating {
                    workspace.delegate(task, to: person)
                    chosen.removeAll { $0 == task.id }
                }
                delegating = nil
            }.disabled(person.trimmed.isEmpty)
            Button("Cancel", role: .cancel) { delegating = nil }
        } message: { Text("Delegation takes effect immediately, even if you cancel this draft.") }
    }

    private func summary(_ plan: DayDraft, issue: TaskItem?) -> some View {
        let excess = plan.estimate - plan.available
        return VStack(alignment: .leading, spacing: 13) {
            Text(issue != nil ? "Adjust my plan" : preview ? "Time blocks" : "Plan my day").font(.largeTitle.bold())
            LabeledContent {
                Text("\(Metrics.duration(plan.available)) available").font(.subheadline)
            } label: {
                Text(excess > 0 ? "\(Metrics.duration(excess)) over capacity" : "\(Metrics.duration(plan.estimate)) selected")
                    .font(.headline)
            }
            ProgressView(value: Double(min(plan.available, plan.estimate)), total: Double(max(1, plan.available)))
                .tint(.command)
            Text(issue.map { "No matching opening for \($0.title)." } ?? (
                    !plan.conflicts.isEmpty ? "Review \(plan.conflicts.count) scheduling conflicts before saving." :
                    "\(Metrics.duration(plan.spare)) free after scheduled work."))
                .font(.subheadline).foregroundStyle(.secondary)
        }.padding(.bottom, 8).listRowSeparator(.hidden)
    }

    @ViewBuilder private func priorities(_ plan: DayDraft) -> some View {
        let rest = data.ordered.filter { !chosen.contains($0.id) }
        let candidates = rest.filter { ($0.planned?.day ?? data.now.day) <= data.now.day }
        let fitting = candidates.filter { item in plan.free.contains { $0.minutes >= item.minutes } }
        let urgent = candidates.filter { $0.priority == .critical || ($0.due ?? .distantFuture) < data.now }
        let others = candidates.filter { !urgent.contains($0) }
        let suggested = Array((urgent + others.filter { fitting.contains($0) } + others.filter { !fitting.contains($0) }).prefix(4))
        LabeledContent {
            Text("\(chosen.count) selected").font(.subheadline)
        } label: { Text("Suggested priorities").font(.title3.bold()) }.listRowSeparator(.hidden)
        ForEach(selected) { item in priority(item, plan) }
            .onMove { chosen.move(fromOffsets: $0, toOffset: $1) }
        ForEach(showAll ? rest : suggested) { item in priority(item, plan) }
        if rest.count > suggested.count {
            Button(showAll ? "Show suggestions" : "Choose another task", systemImage: "list.bullet") { showAll.toggle() }
        }
        Button("Add a task", systemImage: "plus") { workspace.editor = .task() }
        NavigationLink("Edit availability") { AvailabilityEditor() }
    }

    private func priority(_ item: TaskItem, _ plan: DayDraft) -> some View {
        let picked = chosen.contains(item.id)
        let minutes = Ledger.remainingEstimate(item, sessions: data.sessions, on: data.now, now: data.now)
        let short = plan.free.contains { $0.minutes >= minutes } ? "Fits an open window" : "Short task"
        let reason = Ranking.reason(item, now: data.now).replacingOccurrences(of: "Short enough for an open window", with: short)
        return HStack {
            Button {
                if picked {
                    chosen.removeAll { $0 == item.id }
                    if item.start(on: data.now) != nil { removed.insert(item.id) }
                    choices[item.id] = nil
                    pins[item.id] = nil
                } else {
                    removed.remove(item.id)
                    chosen.append(item.id)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(picked ? Color.command : Color.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.body.weight(.medium))
                        Text(item.due.map { "Due " + $0.formatted(date: .abbreviated, time: .shortened) } ??
                             (reason == "Short enough for an open window" ? "Short task" : reason))
                            .font(.caption).foregroundStyle(.secondary)
                        if choices[item.id] == .tomorrow { Text("Moving to tomorrow").font(.caption).foregroundStyle(Color.command) }
                        else if let date = item.planned, date.day != data.now.day {
                            Text("Planned \(date.formatted())").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(Metrics.duration(minutes)).font(.subheadline).foregroundStyle(.secondary)
                }.frame(minHeight: 50).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("suggest \(item.title)")
                .accessibilityValue(picked ? "Selected" : "Not selected")
            Menu {
                if picked {
                    Button("Move to top") { chosen.removeAll { $0 == item.id }; chosen.insert(item.id, at: 0) }
                    Button("Choose time") { inspecting = item }
                    Button("Tomorrow") { choices[item.id] = .tomorrow; pins[item.id] = nil }
                }
                Button("Delegate") { person = ""; delegating = item }
            } label: { Image(systemName: "ellipsis").frame(width: 36, height: 44) }
            .accessibilityLabel("Options for \(item.title)")
        }
    }

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let task: TaskItem?
        var free = false
        var protected = false
    }

    @ViewBuilder private func timeline(_ plan: DayDraft, wide: Bool) -> some View {
        let events = plan.events.map { Entry(id: $0.id, title: $0.title, start: $0.start, end: $0.end, task: nil, protected: $0.protected) }
        let rows = plan.slots.map { Entry(id: $0.id, title: $0.task.title, start: $0.time.start, end: $0.time.end, task: $0.task) }
        let gaps = plan.free.map { Entry(id: "gap-\($0.start)", title: "Free", start: $0.start, end: $0.end, task: nil, free: true) }
        ForEach((events + rows + gaps).sorted { $0.start < $1.start }) { entry in
            if entry.free {
                LabeledContent(entry.start.formatted(date: .omitted, time: .shortened),
                               value: "\(Metrics.duration(Int(entry.end.timeIntervalSince(entry.start)/60))) free")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                let tomorrow = entry.start.day > plan.day
                let late = entry.task?.due.map { $0 < entry.end } ?? false
                Button {
                    if let task = entry.task {
                        selectedID = task.id
                        if !wide { inspecting = task }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text(entry.start.formatted(date: .omitted, time: .shortened)).font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary).frame(minWidth: 69, alignment: .trailing)
                        Capsule().fill(entry.task == nil ? Color.teal : Color.command).frame(width: 4, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).font(.body.weight(.medium))
                            Text((tomorrow ? "Tomorrow · " : "") + Metrics.duration(Int(entry.end.timeIntervalSince(entry.start)/60)) +
                                 (entry.protected ? " · Protected" : entry.task == nil ? " · Calendar" : " · Task")).font(.caption).foregroundStyle(.secondary)
                            if late { Text("After deadline").font(.caption).foregroundStyle(.red) }
                        }
                        Spacer()
                        Image(systemName: entry.task == nil ? "lock" : "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.frame(minHeight: 48).contentShape(Rectangle())
                }.buttonStyle(.plain).allowsHitTesting(entry.task != nil)
            }
        }
        ForEach(data.tasks.filter { removed.contains($0.id) }) { item in
            LabeledContent(item.title, value: "Remove planned time")
        }
        ForEach(plan.untimed) { item in
            LabeledContent(item.title, value: "No time reserved")
        }
    }

    @ViewBuilder private func details(_ item: TaskItem, _ plan: DayDraft) -> some View {
        Text("Block details").foregroundStyle(.secondary)
        Text(item.title).font(.title2.bold())
        ForEach(plan.slots.filter { $0.task.id == item.id }) { slot in
            LabeledContent(slot.time.start.day == plan.day ? "Today" : "Tomorrow",
                           value: slot.time.start.formatted(date: .omitted, time: .shortened))
            LabeledContent("Duration", value: Metrics.duration(slot.time.minutes))
        }
        LabeledContent("Deadline", value: item.due?.formatted() ?? "None")
        Section("Change time") {
            DatePicker("Start", selection: Binding(get: {
                max(data.now, pins[item.id] ?? plan.slots.first { $0.task.id == item.id && $0.time.start.day == plan.day }?.time.start ?? data.now)
            }, set: { date in
                pins[item.id] = date
                choices[item.id] = nil
            }), in: data.now...data.now.day.days(1).addingTimeInterval(-0.001))
            Button("Find an opening today") { pins[item.id] = nil; choices[item.id] = nil }
            Button("Move to tomorrow") { choices[item.id] = .tomorrow; pins[item.id] = nil; inspecting = nil }
                .accessibilityIdentifier("reschedule \(item.title)")
            Text("Your deadline stays the same.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func adjustment(_ item: TaskItem) -> some View {
        Text(item.title).font(.title3.bold())
        Text(Metrics.duration(item.minutes) + (item.due.map { " · Due " + $0.formatted() } ?? " · No deadline"))
            .foregroundStyle(.secondary)
        if pins[item.id] != nil || choices[item.id] != nil {
            Button("Find another time today") { pins[item.id] = nil; choices[item.id] = nil }
        }
        option(item, .tomorrow, "Move to tomorrow", "calendar")
        option(item, .split, "Split across two days", "square.split.2x1")
        option(item, .keep, "Keep on today’s list", "checklist")
        Text("Choose an option to preview it. Deadlines stay unchanged until you edit them separately.")
            .font(.footnote).foregroundStyle(.secondary)
    }

    private func option(_ item: TaskItem, _ choice: DayDraft.Choice, _ title: String, _ icon: String) -> some View {
        let result = draft((item.id, choice))
        let slots = result.slots.filter { $0.task.id == item.id }
        let disabled = result.conflicts.contains { $0.id == item.id }
        return Button {
            choices[item.id] = choice
            pins[item.id] = nil
            selectedID = item.id
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(Color.command).frame(width: 24)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    if disabled { Text("No matching opening").foregroundStyle(.secondary) }
                    if choice == .keep { Text("No time reserved").foregroundStyle(.secondary) }
                    ForEach(slots) { slot in
                        Text("\(slot.time.start.formatted(date: .abbreviated, time: .shortened)) · \(Metrics.duration(slot.time.minutes))")
                            .foregroundStyle(.secondary)
                        if let due = item.due, slot.time.end > due { Text("After deadline").foregroundStyle(.red) }
                    }
                }.font(.subheadline)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 7).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled)
    }

    @ViewBuilder private func impact(_ item: TaskItem) -> some View {
        let result = draft((item.id, .tomorrow))
        Text("If moved to tomorrow").font(.title2.bold())
        if let slot = result.slots.first(where: { $0.task.id == item.id }) {
            Text(item.title).font(.headline)
            LabeledContent("Start", value: slot.time.start.formatted())
            LabeledContent("Today", value: "\(Metrics.duration(result.spare)) free")
            LabeledContent("Tomorrow", value: "\(Metrics.duration(result.later.reduce(0) { $0 + $1.minutes })) free")
        } else { Text("No opening tomorrow for this task.") }
        LabeledContent("Deadline", value: item.due?.formatted() ?? "None")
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

private extension TodayView {
    func guide(split: Bool) -> some View {
        let expanded = expandedSteps ?? (split || progress == 0)
        let preview = verticalBars && !split && !showAllSteps && progress == 0
        let steps = FirstStep.allCases.prefix(preview ? 3 : FirstStep.allCases.count)
        return VStack(spacing: 0) {
            HStack {
                Button {
                    expandedSteps = !expanded
                } label: {
                    HStack {
                        Text("First steps").font(CommandDesign.sectionTitle)
                        Text("\(progress.nonzeroBitCount) of \(FirstStep.allCases.count)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("firstSteps")
                Menu {
                    Button("Dismiss first steps", systemImage: "xmark", role: .destructive) {
                        progress = FirstStep.dismissed
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }.accessibilityLabel("First steps options")
            }
            HStack(spacing: 5) {
                ForEach(0..<FirstStep.allCases.count, id: \.self) { index in
                    Capsule().fill(index < progress.nonzeroBitCount ? Color.command : Color.secondary.opacity(0.2))
                        .frame(height: 4)
                }
            }.padding(.bottom, 8).accessibilityHidden(true)
            if expanded {
                ForEach(steps, id: \.rawValue) { step in
                    let done = progress & step.rawValue != 0
                    if step != .task { Divider() }
                    Button { take(step) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done ? Color.command : Color.secondary)
                            Text(step.title).multilineTextAlignment(.leading)
                            Spacer()
                            if !done { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
                        }.frame(minHeight: 46).contentShape(Rectangle())
                    }
                    .disabled(done)
                    .accessibilityValue(done ? "Done" : "Pending")
                }
                if preview {
                    Button {
                        showAllSteps = true
                    } label: {
                        Label("Show 2 more", systemImage: "chevron.down")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Color.command)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 17).padding(.vertical, 7)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.secondary.opacity(0.18)))
        .listRowInsets(EdgeInsets(top: 7, leading: split ? 1 : 18, bottom: 8, trailing: split ? 1 : 18))
        .listRowSeparator(.hidden)
    }

    func take(_ step: FirstStep) {
        switch step {
        case .task: workspace.editor = .task()
        case .capture: workspace.editor = .create(.idea)
        case .project: workspace.editor = .project()
        case .block: workspace.editor = .block(day: data.now)
        case .complete:
            if data.ordered.isEmpty { workspace.editor = .task() }
            else { showLibrary = true }
        }
    }
}

private extension FirstStep {
    var title: String {
        switch self {
        case .task: "Create a task"
        case .capture: "Capture an idea"
        case .project: "Create a project"
        case .block: "Schedule a time block"
        case .complete: "Complete a task"
        }
    }
}

private struct PersonalBrief: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @AppStorage("displayName") private var name = ""
    let brief: Briefing
    let compact: Bool

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: data.now)
        let salutation = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
        return name.trimmed.isEmpty ? salutation : "\(salutation), \(name.trimmed)"
    }

    var body: some View {
        let task = brief.planned.first ?? brief.suggestions.first
        let slot = brief.load.windows.first
        let free = slot.flatMap { $0.start <= data.now ? Int($0.end.timeIntervalSince(data.now) / 60) : nil } ?? 0
        let duration = min(25, free, max(5, task?.minutes ?? 25))
        let running = data.running
        let next = brief.next.first { !$0.allDay }
        let areas = data.activeAreas.prefix(3).map(\.name).formatted(.list(type: .or))
        return VStack(alignment: .leading, spacing: 9) {
            Label(greeting, systemImage: Calendar.current.component(.hour, from: data.now) < 18 ? "sunrise" : "moon.stars")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.command)
            Group {
                if let running {
                    Text(running.subject).font(.title2.bold())
                    Text("Focus session in progress")
                } else if let task {
                    if duration >= 5, let next, next.start == slot?.end {
                        Text("\(free) min before \(next.title)").font(.title2.bold())
                        Text("Time for “\(task.title)” before \(next.start.formatted(date: .omitted, time: .shortened)).")
                    } else {
                        Text(task.title).font(.title2.bold())
                        if duration >= 5 { Text("\(Metrics.duration(free)) open now") }
                        else if let slot { Text("Next opening at \(slot.start.formatted(date: .omitted, time: .shortened))") }
                        else { Text("No more openings in today’s working hours.") }
                    }
                } else {
                    Text(brief.done.isEmpty ? "What matters today?" : "Today’s tasks are done").font(.title2.bold())
                    Text(areas.isEmpty ? "Choose one priority for today." : "Start with one priority for \(areas).")
                }
            }.font(.subheadline).fixedSize(horizontal: false, vertical: true)
            DayRibbon(now: data.now, events: data.agenda(data.now))
            Group {
                if running != nil {
                    Button("View timer") { workspace.editor = .focus() }
                } else if let task, duration >= 5 {
                    Button {
                        let timer = FocusViewModel()
                        timer.selection = task
                        timer.minutes = duration
                        timer.start(workspace)
                        workspace.editor = .focus(task)
                    } label: {
                        Label("Start \(duration) min focus", systemImage: "timer")
                    }.accessibilityIdentifier("todayFocus")
                } else if task != nil {
                    Button("Plan my day") { workspace.editor = .dayPlan }.accessibilityIdentifier("planMyDay")
                } else {
                    Button { workspace.editor = .task() } label: {
                        Label(data.tasks.isEmpty ? "Add your first task" : "Add a task", systemImage: "plus")
                    }.accessibilityIdentifier("newTask")
                }
            }.buttonStyle(BriefAction())
        }
        .padding(.horizontal, 19).padding(.vertical, compact ? 13 : 19)
        .background(LinearGradient(colors: [Color.orange.opacity(0.18), Color.orange.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

private struct BriefAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 47)
            .foregroundStyle(Color(uiColor: .systemBackground))
            .background(Color.command, in: Capsule()).opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct DayRibbon: View {
    let now: Date
    let events: [Commitment]

    var body: some View {
        let plan = AvailabilityStore.current
        let day = Capacity.load(on: now, plan: plan, commitments: [], estimated: 0)
        if let start = day.windows.first?.start, let end = day.windows.last?.end {
            let span = end.timeIntervalSince(start)
            VStack(spacing: 6) {
                GeometryReader { bounds in
                    let scale = bounds.size.width / span
                    ForEach(day.windows) { slot in
                        Capsule().fill(.secondary.opacity(0.18))
                            .frame(width: slot.end.timeIntervalSince(slot.start) * scale)
                            .offset(x: slot.start.timeIntervalSince(start) * scale)
                    }
                    ForEach(events) { event in
                        if !event.allDay && event.start < end && event.end > start {
                            let left = max(start, event.start)
                            Capsule().fill(event.block == nil ? Color.teal : event.tint)
                                .frame(width: max(1, min(event.end, end).timeIntervalSince(left) * scale))
                                .offset(x: left.timeIntervalSince(start) * scale)
                        }
                    }
                    if now >= start && now <= end {
                        Capsule().fill(Color.command).frame(width: 3, height: 17)
                            .offset(x: now.timeIntervalSince(start) * scale, y: -5)
                    }
                }.frame(height: 7)
                HStack {
                    Text(start, style: .time)
                    Spacer()
                    Text(end, style: .time)
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 7)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Working hours, \(start.formatted(date: .omitted, time: .shortened)) to \(end.formatted(date: .omitted, time: .shortened))")
        }
    }
}
