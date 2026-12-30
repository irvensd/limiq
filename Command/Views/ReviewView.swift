import SwiftUI

struct ReviewView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Binding var tab: Int
    @AppStorage("starter.review.\(AppLaunch.storeName)") private var dismissedStarter = false
    @AppStorage(FirstStep.key) private var firstSteps = -1
    @State private var offset = 0
    @State private var selectedDay: Int?

    private struct HistoryKey: Equatable {
        let week: DateInterval
        let enabled: Bool
        let refreshed: Date?
        let revision: Int
        let retry: Int
    }
    @State private var loaded: HistoryKey?
    @State private var history: [ImportedWorkout]?
    @State private var retry = 0

    private var key: HistoryKey {
        let health = workspace.health
        return HistoryKey(week: data.now.days(offset * 7).week, enabled: health.enabled,
                          refreshed: health.reading.refreshed, revision: health.revision, retry: retry)
    }

    @AppStorage(WorkoutLinks.key) private var links = Data()
    private var imported: [ImportedWorkout] {
        guard key.enabled else { return [] }
        let source = offset == 0 ? workspace.health.reading.workouts : (loaded == key ? history ?? [] : [])
        return WorkoutLinks.unique(source, data, links)
    }

    private var loading: Bool { key.enabled && offset < 0 && loaded != key }
    private var failed: Bool {
        key.enabled && (offset == 0 ? workspace.health.reading.workoutReadFailed : loaded == key && history == nil)
    }

    private func hasActivity(_ report: WeeklyReport, _ week: DateInterval) -> Bool {
        report.hasReviewActivity || imported.contains { week.includes($0.start) } ||
            data.workouts.contains { week.includes($0.start) } || loading || failed
    }

    var body: some View {
        let week = data.now.days(offset * 7).week
        let report = WeeklyReport(data, week: week)
        Group {
            if firstSteps >= 0 && !dismissedStarter && offset == 0 && !hasActivity(report, week) &&
                report.unfinished.isEmpty && report.overdue.isEmpty && report.neglectedGoals.isEmpty &&
                data.programs.isEmpty && !data.workouts.contains(where: { week.includes($0.start) }) &&
                !data.deliveries.contains(where: { week.includes($0.date) }) &&
                ModuleStore.load().pinned.isEmpty && data.running == nil {
                StarterPage(title: "Review", heading: "What you’ll see", hint: "Your weekly summary updates as you go.",
                            dismissed: $dismissedStarter) {
                    Label("This week", systemImage: "chart.bar").foregroundStyle(Color.command)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { index in
                            let day = week.start.days(index)
                            VStack {
                                Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption)
                                Text(day.formatted(.dateTime.day())).font(.body.weight(.medium))
                                    .frame(minWidth: 32, minHeight: 32)
                                    .foregroundStyle(day == data.now.day ? Color(uiColor: .systemBackground) : Color.primary)
                                    .background(day == data.now.day ? Color.command : Color.clear, in: Circle())
                            }.frame(maxWidth: .infinity)
                        }
                    }.dynamicTypeSize(...DynamicTypeSize.xLarge)
                    Text(data.tasks.isEmpty && data.sessions.isEmpty && data.blocks.isEmpty ? "Your first week" : "A fresh week")
                        .font(.title2.bold())
                    Text("Finish a task, run a focus timer or schedule a block to see your week take shape.")
                        .font(.subheadline).foregroundStyle(Color.commandSecondary)
                    StarterAction(title: "Start a focus timer", icon: "timer", primary: true) { workspace.editor = .focus() }
                } options: {
                    StarterAction(title: "Tasks completed", icon: "checkmark.circle", detail: "Open Today") { tab = 0 }
                    Divider()
                    StarterAction(title: "Time spent focusing", icon: "clock", detail: "Start a timed session") { workspace.editor = .focus() }
                    Divider()
                    StarterAction(title: "Time scheduled", icon: "calendar", detail: "Add a block in Plan") {
                        workspace.calendar.selectedDay = data.now.day
                        tab = 3
                    }.accessibilityIdentifier("reviewPlan")
                }
            } else if duo {
                duoReview(report, week: week)
            } else {
                standard(report, week: week)
            }
        }
        .task(id: key) { [key] in
            history = nil
            loaded = nil
            guard key.enabled, offset < 0 else { return }
            let result = await workspace.health.history(in: key.week)
            guard !Task.isCancelled, key == self.key else { return }
            history = result
            loaded = key
        }
        .onChange(of: offset) { selectedDay = nil }
        .commandScreen()
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !duo { CommandDate(title: (week.start..<week.end.addingTimeInterval(-1)).formatted(.interval.month(.abbreviated).day())) }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Previous week", systemImage: "chevron.left") { offset -= 1 }
                if offset != 0 { Button("This week") { offset = 0 } }
                Button("Next week", systemImage: "chevron.right") { offset += 1 }.disabled(offset == 0)
            }
        }
    }


    private func standard(_ report: WeeklyReport, week: DateInterval) -> some View {
        List {
            Text("Review").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                .listRowSeparator(.hidden)
            Section {
                if report.completed.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(offset == 0 ? "No completed tasks yet" : "No tasks completed that week",
                              systemImage: "checkmark.circle").font(.title2)
                        if offset == 0 {
                            Button {
                                workspace.calendar.selectedDay = data.now.day
                                tab = 3
                            } label: {
                                Label("Open Plan", systemImage: "calendar")
                            }
                            .buttonStyle(CommandActionStyle()).accessibilityIdentifier("reviewPlan")
                        }
                    }.padding(.vertical, 6)
                } else {
                    completionSummary(report, week: week)
                }
            } header: { Text("What did I accomplish?").font(CommandDesign.sectionTitle).foregroundStyle(Color(uiColor: .label)) }
            let hasTime = report.planned > 0 || report.scheduled > 0 || report.actual > 0
            let weekWorkouts = data.workouts.filter { week.includes($0.start) }
            let activity = ActivityMath.summarize(programs: offset == 0 ? data.programs.map(\.weekdays) : [], logged: data.workouts.map(\.start), imported: imported, interval: week)
            let delivered = data.deliveries.filter { week.includes($0.date) }
            if loading || failed || hasTime || !report.allocation.isEmpty || activity.planned > 0 || !weekWorkouts.isEmpty || activity.imported > 0 || !delivered.isEmpty {
                Section {
                    if !report.allocation.isEmpty {

                        VStack(alignment: .leading, spacing: 16) {
                            Text("Scheduled by area").font(.subheadline).foregroundStyle(Color.commandSecondary)
                            ForEach(Array(report.allocation.enumerated()), id: \.offset) { _, area in
                                VStack(spacing: 6) {
                                    AdaptiveHeader {
                                        HStack {
                                            Circle().fill(Color.palette[area.color % Color.palette.count])
                                                .frame(width: 8, height: 8)
                                            Text(area.name)
                                        }
                                    } action: {
                                        Text(Metrics.duration(area.minutes)).monospacedDigit()
                                    }.font(.subheadline)
                                    ProgressView(value: Double(area.minutes), total: Double(report.allocation.first?.minutes ?? 1))
                                        .tint(.command).accessibilityHidden(true)
                                }.accessibilityElement(children: .combine)
                            }
                        }.padding(.vertical, 10)
                    }
                    if hasTime {
                        LabeledContent("Estimated work", value: Metrics.duration(report.planned))
                        LabeledContent("Scheduled time", value: Metrics.duration(report.scheduled))
                        LabeledContent("Measured focus", value: Metrics.duration(report.actual))
                    }
                    activityRows(week)
                } header: { Text("Where did my time go?").font(CommandDesign.sectionTitle).foregroundStyle(Color(uiColor: .label)) }
            }
            if !report.overdue.isEmpty || !report.unfinished.isEmpty || !report.neglectedGoals.isEmpty {
                Section {
                    if !report.overdue.isEmpty {
                        Text("\(report.overdue.count) overdue").font(.subheadline.bold())
                        ForEach(report.overdue.prefix(3)) { TaskRow(task: $0) }
                    }
                    if !report.unfinished.isEmpty {
                        Text("\(report.unfinished.count) still due this week").font(.subheadline.bold())
                        ForEach(report.unfinished.prefix(3)) { TaskRow(task: $0) }
                    }
                    if !report.neglectedGoals.isEmpty {
                        ForEach(report.neglectedGoals.prefix(3)) { GoalRow(goal: $0) }
                    }
                    if !report.overdue.isEmpty || !report.unfinished.isEmpty {
                        NavigationLink("Plan the unfinished work") { WeeklyPlanView(report: report) }
                    }
                } header: { Text("What needs attention next?").font(CommandDesign.sectionTitle).foregroundStyle(Color(uiColor: .label)) }
            }
            pinnedCards
            Section {
                NavigationLink("More detail") { ReviewDetail(report: report, week: week) }
                    .accessibilityIdentifier("moreDetail")
            }
        }
    }

    @ViewBuilder private func activityRows(_ week: DateInterval) -> some View {
        let weekWorkouts = data.workouts.filter { week.includes($0.start) }
        let activity = ActivityMath.summarize(programs: offset == 0 ? data.programs.map(\.weekdays) : [], logged: data.workouts.map(\.start), imported: imported, interval: week)
        let delivered = data.deliveries.filter { week.includes($0.date) }
        if activity.planned > 0 {
            LabeledContent("Planned workouts", value: "\(activity.planned)")
        }
        if !weekWorkouts.isEmpty {
            LabeledContent("Logged workouts", value: "\(weekWorkouts.count)")
            LabeledContent("Training volume", value: TrainingPlan.volume(data.sets.filter { set in weekWorkouts.contains { $0.id == set.sessionID } }).formatted(.number.precision(.fractionLength(0))))
        }
        if loading {
            ProgressView("Loading Apple Health workouts…")
        } else if failed {
            Button("Retry Apple Health workouts") {
                if offset == 0 { Task { await workspace.health.refresh() } }
                else { retry += 1 }
            }
        }
        if activity.imported > 0 {
            LabeledContent("Apple Health workouts", value: "\(activity.imported)")
            if let minutes = activity.importedMinutes {
                LabeledContent("Apple Health duration", value: Metrics.duration(minutes))
            }
        }
        if !delivered.isEmpty {
            LabeledContent("Sermons delivered", value: "\(delivered.count)")
        }
    }

    @ViewBuilder private var pinnedCards: some View {
        if !data.projects.isEmpty {
            Section {
                NavigationLink("Project reports") {
                    List(data.projects) { project in
                        NavigationLink(project.title) {ProjectReport(fromReview:true,project:project)}
                    }.navigationTitle("Project reports")
                }
            }
        }
        let pins = ModuleBridge.cards(data, pinnedOnly: true)
        if !pins.isEmpty {
            Section("Workspace") {
                ForEach(pins) { card in
                    Label("\(card.title) · \(card.status)", systemImage: card.symbol)
                }
            }
        }
    }

    @Environment(\.usesVerticalToolbar) private var duo
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showAll = false

    private func duoReview(_ report: WeeklyReport, week: DateInterval) -> some View {
        let priorWeek = week.start.days(-7).week
        let prior = WeeklyReport(data, week: priorWeek)
        let empty = !hasActivity(report, week)
        return GeometryReader { proxy in
            let split = proxy.size.width >= 760 && !textSize.isAccessibilitySize
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        AdaptiveHeader {
                            Text("Review").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                        } action: {
                            Text(range(week)).foregroundStyle(Color.command).font(.subheadline.weight(.medium))
                        }
                        if empty {
                            emptySummary
                            if split && prior.hasReviewActivity {
                                shortcuts
                            } else if !split && !prior.hasReviewActivity {
                                shortcuts
                            }
                        } else if !report.hasReviewActivity && imported.contains(where: { week.includes($0.start) }) {
                            Text("Training").font(.title2.weight(.medium))
                            ForEach(imported.filter { week.includes($0.start) }) { workout in
                                LabeledContent(workout.title, value: workout.start.formatted(.dateTime.weekday().hour().minute()))
                            }
                        } else {
                            metrics(report, week: week, comparison: prior.completed.count, expanded: split)
                        }
                        if !split {
                            Divider()
                            details(report, week: week, prior: prior, split: false)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 18)
                }.frame(width: split ? proxy.size.width * 0.48 : proxy.size.width)
                if split {
                    Divider().padding(.vertical, 16)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            details(report, week: week, prior: prior, split: true)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 18)
                    }
                }
            }.id(offset)
        }
        .onChange(of: selectedDay) { showAll = false }
        .onChange(of: offset) { showAll = false }
    }

    private func range(_ week: DateInterval) -> String {
        (week.start..<week.end.addingTimeInterval(-1)).formatted(.interval.month(.abbreviated).day())
    }

    private var emptySummary: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(offset == 0 ? "This week" : "Selected week").foregroundStyle(Color.command)
            Text(offset == 0 ? "No activity yet" : "No activity recorded").font(.title.weight(.medium))
            Text("Completed tasks, focus time and scheduled blocks will appear here.")
                .foregroundStyle(Color.commandSecondary)
            Button {
                workspace.calendar.selectedDay = data.now.day
                tab = 3
            } label: { Label("Open Plan", systemImage: "calendar") }
                .buttonStyle(CommandActionStyle()).accessibilityIdentifier("reviewPlan").padding(.top, 8)
        }.padding(.vertical, 14)
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("Get started").font(.title3.weight(.medium))
            Button { workspace.editor = .task() } label: { Label("Add a task", systemImage: "plus.circle").frame(minHeight: 44) }
            Button { workspace.editor = .focus() } label: { Label("Start a focus timer", systemImage: "timer").frame(minHeight: 44) }
        }
    }

    @ViewBuilder private func metrics(_ report: WeeklyReport, week: DateInterval, comparison: Int?, expanded: Bool) -> some View {
        let count = report.completed.count
        VStack(alignment: .leading, spacing: 5) {
            Text("\(count) \(count == 1 ? "task" : "tasks") completed").font(.title2.weight(.medium))
            if let comparison, count + comparison > 0 {
                let diff = count - comparison
                Text(diff == 0 ? "Same as last week" : "\(abs(diff)) \(diff > 0 ? "more" : "fewer") than last week")
                    .font(.subheadline).foregroundStyle(Color.reviewTeal)
            }
        }
        if count > 0 && (comparison != nil || expanded) {
            if comparison != nil {
                CompletionChart(counts: report.counts, start: week.start, selection: $selectedDay, duo: true)
            } else {
                CompletionChart(counts: report.counts, start: week.start, selection: .constant(nil), duo: true)
                    .allowsHitTesting(false).accessibilityElement(children: .combine).accessibilityRemoveTraits(.isButton)
            }
        }
        Divider()
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            stat("Focus time", report.focus)
            Divider()
            stat("Scheduled", report.scheduled)
        }.fixedSize(horizontal: false, vertical: true)
        if expanded { allocation(report) }
    }

    private func stat(_ title: String, _ minutes: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(Color.commandSecondary)
            Text(Metrics.duration(minutes)).font(.title2.weight(.medium))
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    @ViewBuilder private func allocation(_ report: WeeklyReport) -> some View {
        if !report.allocation.isEmpty {
            Divider()
            Text("Scheduled by area").font(.headline)
            ForEach(Array(report.allocation.enumerated()), id: \.offset) { _, area in
                VStack(spacing: 5) {
                    LabeledContent(area.name, value: Metrics.duration(area.minutes))
                    ProgressView(value: Double(area.minutes), total: Double(report.scheduled))
                        .tint(Color.reviewTeal).accessibilityHidden(true)
                }.font(.subheadline)
            }
        }
    }

    @ViewBuilder private func details(_ report: WeeklyReport, week: DateInterval, prior: WeeklyReport, split: Bool) -> some View {
        if split && !hasActivity(report, week) && !prior.hasReviewActivity {
            shortcuts
        }
        if !hasActivity(report, week) && prior.hasReviewActivity {
            let previous = week.start.days(-7).week
            LabeledContent(offset == 0 ? "Last week" : "Previous week", value: range(previous)).font(.headline)
            metrics(prior, week: previous, comparison: nil, expanded: split)
            Button { offset -= 1 } label: {
                HStack { Text(offset == 0 ? "Review last week" : "Review previous week"); Image(systemName: "arrow.right") }
                    .frame(minHeight: 44)
            }
            Divider()
        } else if !report.completed.isEmpty {
            completedList(report, week: week, split: split)
        }
        let pending = report.overdue + report.unfinished
        if !pending.isEmpty || !report.neglectedGoals.isEmpty {
            Text("Needs attention").font(.title3.weight(.medium))
            ForEach(pending.prefix(4)) { task in
                Button { workspace.editor = .task(task) } label: {
                    HStack {
                        Image(systemName: "circle").foregroundStyle(.secondary)
                        Text(task.title).multilineTextAlignment(.leading)
                        Spacer()
                        if let due = task.due {
                            if due < min(data.now, week.end) {
                                Text("Overdue").foregroundStyle(Color.command).font(.subheadline)
                            } else {
                                Text(due, format: due.day == data.now.day ? .dateTime.hour().minute() : .dateTime.month().day())
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            ForEach(report.neglectedGoals.prefix(3)) { GoalRow(goal: $0) }
            if !pending.isEmpty {
                NavigationLink { WeeklyPlanView(report: report) } label: {
                    Text("Plan unfinished work").frame(maxWidth: .infinity)
                }.buttonStyle(CommandActionStyle())
            }
        }
        if !split { allocation(report) }
        if report.planned > 0 { LabeledContent("Estimated work", value: Metrics.duration(report.planned)) }
        activityRows(week)
        pinnedCards
        NavigationLink("More detail") { ReviewDetail(report: report, week: week) }
            .frame(minHeight: 44).accessibilityIdentifier("moreDetail")
    }

    private func completedList(_ report: WeeklyReport, week: DateInterval, split: Bool) -> some View {
        let day = selectedDay.map { week.start.days($0) }
        let tasks = report.completed.filter { day == nil || $0.completed?.day == day?.day }
        let limit = split ? 5 : 2
        return VStack(alignment: .leading, spacing: 6) {
            AdaptiveHeader {
                Text(day?.formatted(.dateTime.weekday(.wide).month().day()) ?? "All week")
                    .font(.title3.weight(.medium)).accessibilityIdentifier("reviewDay")
            } action: {
                if day != nil { Button("All week") { selectedDay = nil }.frame(minHeight: 44) }
            }
            Text("\(tasks.count) completed").font(.subheadline).foregroundStyle(Color.commandSecondary)
            ForEach(tasks.prefix(showAll ? tasks.count : limit)) { task in
                Label(task.title, systemImage: "checkmark").tint(Color.reviewTeal)
                    .frame(minHeight: 37)
                Divider().padding(.leading, 32)
            }
            if tasks.count > limit {
                Button(showAll ? "Show less" : "Show \(tasks.count - limit) more") { showAll.toggle() }.frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder private func completionSummary(_ report: WeeklyReport, week: DateInterval) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            AdaptiveHeader {
                Text("\(report.completed.count) completed").font(CommandDesign.headline)
            } action: {
                if selectedDay != nil {
                    Button("All week") { selectedDay = nil }
                        .font(.subheadline).buttonStyle(.plain).foregroundStyle(Color.command)
                        .frame(minHeight: 44)
                }
            }.frame(minHeight: 44)
            CompletionChart(counts: report.counts, start: week.start, selection: $selectedDay)
            if let selectedDay {
                let day = week.start.days(selectedDay)
                Text(day.formatted(.dateTime.weekday(.wide).month().day()))
                    .font(.subheadline.weight(.medium)).accessibilityIdentifier("reviewDay")
                if report.counts[selectedDay] == 0 {
                    Text("No tasks completed").foregroundStyle(Color.commandSecondary)
                }
                ForEach(report.completed.filter { $0.completed?.day == day.day }) { task in
                    Label(task.title, systemImage: "checkmark").font(.subheadline)
                }
            } else {
                ForEach(report.completed.prefix(3)) { task in
                    Label(task.title, systemImage: "checkmark").font(.subheadline)
                }
            }
        }.padding(.vertical, 8)
    }
}

private struct CompletionChart: View {
    let counts: [Int]
    let start: Date
    @Binding var selection: Int?
    var duo = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .subheadline) private var dayWidth = 44

    var body: some View {
        let peak = max(1, counts.max() ?? 1)
        let rows = size > .xLarge || peak >= 100
        let layout = rows ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(0..<7, id: \.self) { index in
                let day = start.days(index)
                let ratio = CGFloat(counts[index]) / CGFloat(peak)
                let tint = duo && selection != index ? Color.reviewTeal.opacity(0.32) : Color.command.opacity(selection == nil || selection == index ? 1 : 0.3)
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        selection = selection == index ? nil : index
                    }
                } label: {
                    Group {
                        if rows {
                            HStack(spacing: 12) {
                                Text(day, format: .dateTime.weekday(.abbreviated))
                                    .frame(minWidth: dayWidth, alignment: .leading)
                                GeometryReader { bounds in
                                    Capsule().fill(Color.secondary.opacity(0.14))
                                        .overlay(alignment: .leading) {
                                            if ratio > 0 {
                                                Capsule().fill(tint).frame(width: max(2, bounds.size.width * ratio))
                                            }
                                        }
                                }.frame(height: 12)
                                Text(counts[index], format: .number)
                                    .monospacedDigit().fixedSize()
                            }
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                        } else {
                            VStack {
                                Text(counts[index], format: .number).font(.subheadline.weight(.medium))
                                GeometryReader { bounds in
                                    RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(duo ? 0 : 0.12))
                                        .overlay(alignment: .bottom) {
                                            if ratio > 0 {
                                                RoundedRectangle(cornerRadius: 7).fill(tint)
                                                    .frame(height: max(2, bounds.size.height * ratio))
                                            }
                                        }
                                        .frame(width: bounds.size.width * 0.58, height: bounds.size.height)
                                        .frame(maxWidth: .infinity)
                                }
                                Text(day, format: .dateTime.weekday(.abbreviated)).font(.caption)
                            }.frame(height: 148)
                        }
                    }
                    .foregroundStyle(selection == index ? Color.command : Color.primary)
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("reviewDay \(index)")
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                .accessibilityValue("\(counts[index]) completed")
                .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
    }
}

struct ReviewDetail: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    let report: WeeklyReport
    let week: DateInterval

    var body: some View {
        let sessions = data.sessions.filter { week.overlaps($0.start, min(data.now, $0.end)) }
        List {
            Section("Completed") {
                LabeledContent("Estimated on completed tasks", value: Metrics.duration(report.estimatedDone))
                if report.completed.isEmpty { EmptyNote(title: "Nothing completed.", symbol: "checkmark.circle") }
                ForEach(report.completed) { TaskRow(task: $0) }
            }
            if !report.neglected.isEmpty {
                Section {
                    ForEach(report.neglected) { area in
                        NavigationLink { AreaDetail(area: area) } label: {
                            Label(area.name, systemImage: area.symbol)
                        }
                    }
                } header: { Text("Areas without activity") } footer: {
                    Text("These areas had work and no completion or focus during the week.")
                }
            }
            Section("Measured focus") {
                if sessions.isEmpty { EmptyNote(title: "No focus was recorded.", symbol: "timer") }
                ForEach(sessions) { session in
                    LabeledContent(session.subject, value: Metrics.duration(Metrics.focusSeconds([session], in: week, now: data.now) / 60))
                }
                Button("Focus timer") { workspace.editor = .focus() }
            }
            if !data.activeGoals.isEmpty {
                Section("Goals") { ForEach(data.activeGoals) { GoalRow(goal: $0) } }
            }
        }
        .navigationTitle("More detail")
        .commandScreen()
    }
}

struct WeeklyPlanView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let report: WeeklyReport
    @State private var person = ""
    @State private var delegating: TaskItem?
    @State private var nextWeek: [UUID] = []
    var body: some View {
        let open = report.overdue + report.unfinished.filter { task in !report.overdue.contains { $0.id == task.id } }
        List {
            Section("Completed") {
                if report.completed.isEmpty { Text("Nothing completed in this week.").foregroundStyle(.secondary) }
                ForEach(report.completed) { Text($0.title) }
            }
            Section {
                if open.isEmpty {
                    ContentUnavailableView("Week is clear", systemImage: "checkmark.circle", description: Text("Nothing unfinished is waiting for a plan."))
                }
                ForEach(open) { task in
                    VStack(alignment: .leading, spacing: 8) {
                        TaskRow(task: task)
                        HStack {
                            Button("Reschedule") { workspace.reschedule(task, to: data.now.day.days(1).at(9), plans: data.plans) }
                            Button("Delegate") { person = task.delegatedTo; delegating = task }
                            Button("Archive") { workspace.shelve(task) }
                            Button("Delete", role: .destructive) { workspace.remove(task) }
                        }.font(.subheadline.weight(.medium)).buttonStyle(.borderless)
                        Button(nextWeek.contains(task.id) ? "Chosen for next week" : "Next week") {
                            if let index = nextWeek.firstIndex(of: task.id) { nextWeek.remove(at: index) }
                            else { nextWeek.append(task.id) }
                        }.font(.subheadline.weight(.medium))
                    }
                }
            } header: { Text("Unfinished and overdue") } footer: {
                Text("Reschedule changes the planned time and leaves the deadline alone. Archive keeps the task off Today. Delegate records a person on this device.")
            }
            let held = data.tasks.filter { $0.waiting && $0.completed == nil }
            if !held.isEmpty {
                Section("Archived and delegated") {
                    ForEach(held) { task in
                        LabeledContent(task.title, value: task.delegatedTo.isEmpty ? "Archived" : task.delegatedTo)
                        Button("Restore") {
                            task.shelved = false
                            task.delegatedTo = ""
                            workspace.save()
                        }
                    }
                }
            }
            Section("Neglected strategic objectives") {
                if report.neglectedGoals.isEmpty { Text("None this week.").foregroundStyle(.secondary) }
                ForEach(report.neglectedGoals) { GoalRow(goal: $0) }
            }
        }
        .navigationTitle("Weekly plan")
        .commandScreen()
        .toolbar {
            Button("Save next week") {
                let start = data.now.week.end
                let tasks = nextWeek.compactMap { id in data.tasks.first { $0.id == id } }
                workspace.savePlan(tasks, on: start, plans: data.plans)
            }.disabled(nextWeek.isEmpty)
        }
        .alert("Delegate", isPresented: Binding(get: { delegating != nil }, set: { if !$0 { delegating = nil } })) {
            TextField("Person", text: $person)
            Button("Delegate") {
                if let delegating { workspace.delegate(delegating, to: person) }
                person = ""
                delegating = nil
            }
            Button("Cancel", role: .cancel) { delegating = nil }
        }
    }
}

private extension WeeklyReport {
    var hasReviewActivity: Bool { !completed.isEmpty || focus > 0 || scheduled > 0 }
}

private extension Color {
    static let reviewTeal = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemMint : UIColor(red: 0, green: 0.43, blue: 0.40, alpha: 1)
    })
}
