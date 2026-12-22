import SwiftUI

struct ReviewView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Binding var tab: Int
    @State private var offset = 0
    @State private var selectedDay: Int?

    var body: some View {
        let week = data.now.days(offset * 7).week
        let report = WeeklyReport(data, week: week)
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
            let activity = ActivityMath.summarize(programs: data.programs.map(\.weekdays), logged: data.workouts.map(\.start), imported: workspace.health.reading.workouts, interval: week)
            let delivered = data.deliveries.filter { week.includes($0.date) }
            if hasTime || !report.allocation.isEmpty || activity.planned > 0 || !weekWorkouts.isEmpty || activity.imported > 0 || !delivered.isEmpty {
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
        .onChange(of: offset) { selectedDay = nil }
        .commandScreen()
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            CommandDate(title: (week.start..<week.end.addingTimeInterval(-1)).formatted(.interval.month(.abbreviated).day()))
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Previous week", systemImage: "chevron.left") { offset -= 1 }
                if offset != 0 { Button("This week") { offset = 0 } }
                Button("Next week", systemImage: "chevron.right") { offset += 1 }.disabled(offset == 0)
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
                let tint = Color.command.opacity(selection == nil || selection == index ? 1 : 0.3)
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
                                    RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.12))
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
