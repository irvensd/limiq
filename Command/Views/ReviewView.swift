import SwiftUI
import Charts

struct ReviewView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Binding var tab: Int
    @State private var offset = 0

    var body: some View {
        let week = data.now.days(offset * 7).week
        let report = WeeklyReport(data, week: week)
        List {
            Section {
                HStack {
                    Button("Previous week", systemImage: "chevron.left") { offset -= 1 }
                    Spacer()
                    Text(week.start..<week.end.addingTimeInterval(-1), format: .interval.month(.abbreviated).day())
                        .font(.headline).foregroundStyle(.primary)
                    Spacer()
                    Button("Next week", systemImage: "chevron.right") { offset += 1 }.disabled(offset == 0)
                }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(.vertical, 6)
            }
            Section {
                if report.completed.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(offset == 0 ? "No completed tasks yet" : "No tasks completed that week",
                              systemImage: "checkmark.circle").font(.headline)
                        if offset == 0 {
                            Button {
                                workspace.calendar.selectedDay = data.now.day
                                tab = 3
                            } label: {
                                Label("Open Plan", systemImage: "calendar")
                                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Color.command.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.borderless).accessibilityIdentifier("reviewPlan")
                        }
                    }.padding(.vertical, 6)
                } else {
                    completionSummary(report, week: week)
                }
            } header: { Text("What did I accomplish?") }
            let hasTime = report.planned > 0 || report.scheduled > 0 || report.actual > 0
            let weekWorkouts = data.workouts.filter { week.includes($0.start) }
            let activity = ActivityMath.summarize(programs: data.programs.map(\.weekdays), logged: data.workouts.map(\.start), imported: workspace.health.reading.workouts, interval: week)
            let delivered = data.deliveries.filter { week.includes($0.date) }
            if hasTime || !report.allocation.isEmpty || activity.planned > 0 || !weekWorkouts.isEmpty || activity.imported > 0 || !delivered.isEmpty {
                Section {
                    if !report.allocation.isEmpty {

                        Chart(Array(report.allocation.enumerated()), id: \.offset) { item in
                            let entry = item.element
                            BarMark(x: .value("Minutes", entry.minutes), y: .value("Area", entry.name))
                                .foregroundStyle(Color.palette[entry.color % Color.palette.count])
                        }
                        .chartXAxisLabel("Minutes")
                        .frame(height: CGFloat(report.allocation.count) * 32 + 24)
                    }
                    if hasTime {
                        LabeledContent("Estimated work", value: Metrics.duration(report.planned))
                        LabeledContent("Scheduled time", value: Metrics.duration(report.scheduled))
                        LabeledContent("Measured focus", value: Metrics.duration(report.actual))
                    }
                    if activity.planned > 0 {
                        LabeledContent("Planned workouts", value: "\(activity.planned)")
                    }
                    if !weekWorkouts.isEmpty {
                        LabeledContent("Logged workouts", value: "\(weekWorkouts.count)")
                        LabeledContent("Training volume", value: TrainingPlan.volume(data.sets.filter { set in weekWorkouts.contains { $0.id == set.sessionID } }).formatted(.number.precision(.fractionLength(0))))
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
                } header: { Text("Where did my time go?") }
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
                } header: { Text("What needs attention next?") }
            }
            let pins = ModuleBridge.cards(data, pinnedOnly: true)
            if !pins.isEmpty {
                Section("Workspace") {
                    ForEach(pins) { card in
                        Label("\(card.title) · \(card.status)", systemImage: card.symbol)
                    }
                }
            }
            Section {
                NavigationLink("More detail") { ReviewDetail(report: report, week: week) }
                    .accessibilityIdentifier("moreDetail")
            }
        }
        .commandScreen()
        .navigationTitle("Review")
        .toolbar {
            if offset != 0 { Button("This week") { offset = 0 } }
        }
    }

    @ViewBuilder private func completionSummary(_ report: WeeklyReport, week: DateInterval) -> some View {
        HStack(spacing: 18) {
            let open = report.unfinished.count + report.overdue.count
            let rate = Metrics.fraction(Double(report.completed.count), Double(report.completed.count + open))
            ZStack {
                Ring(value: rate, color: .command, width: 8)
                Text(rate, format: .percent.precision(.fractionLength(0))).font(.subheadline.bold())
            }
            .frame(width: 72, height: 72)
            .accessibilityLabel("\(report.completed.count) of \(report.completed.count + open) finished")
            VStack(alignment: .leading, spacing: 6) {
                Text("\(report.completed.count) completed").font(.subheadline.weight(.medium))
                ForEach(report.completed.prefix(3)) { Text($0.title).font(.subheadline) }
            }
        }
        Chart(Array(0..<7), id: \.self) { index in
            BarMark(
                x: .value("Day", index),
                y: .value("Tasks", report.counts[index])
            )
            .foregroundStyle(Color.command)
        }
        .chartYAxisLabel("Tasks")
        .chartXAxis {
            AxisMarks(values: Array(0..<7)) { value in
                AxisValueLabel {
                    if let index = value.as(Int.self) {
                        Text(week.start.days(index), format: .dateTime.weekday(.narrow))
                    }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .frame(height: 150)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accomplished(report, week: week))
    }

    private func accomplished(_ report: WeeklyReport, week: DateInterval) -> String {
        let days = (0..<7).map { index in
            let day = week.start.days(index).formatted(.dateTime.weekday(.wide))
            return "\(day) \(report.counts[index])"
        }.joined(separator: ", ")
        return "\(report.completed.count) completed. \(days)"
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
