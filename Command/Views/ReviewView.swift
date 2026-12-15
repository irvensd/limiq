import SwiftUI

struct ReviewView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var offset = 0

    var body: some View {
        let week = data.now.days(offset * 7).week
        let report = WeeklyReport(data, week: week)
        let total = report.completed.count + report.unfinished.count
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
                HStack(spacing: 24) {
                    let rate = Metrics.fraction(Double(report.completed.count), Double(total))
                    ZStack {
                        Ring(value: rate, color: .command, width: 8)
                        Text(rate, format: .percent.precision(.fractionLength(0))).font(.title3.bold())
                    }.frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 9) {
                        Label("\(report.completed.count) completed", systemImage: "checkmark.circle")
                        Label("\(report.unfinished.count) unfinished", systemImage: "circle.dashed")
                        Label("\(Metrics.duration(report.focus)) focus", systemImage: "timer")
                    }.font(.subheadline.weight(.medium))
                }.padding(.vertical, 14)
            } footer: {
                Text("Completion compares work finished this week with open tasks due in the same week.")
            }
            Section("Consistency · \(report.counts.filter { $0 > 0 }.count) active days") {
                HStack(alignment: .bottom) {
                    ForEach(0..<7, id: \.self) { index in
                        let day = week.start.days(index)
                        let count = report.counts[index]
                        let portion = Metrics.fraction(Double(count), Double(report.counts.max() ?? 0))
                        VStack(spacing: 8) {
                            Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Capsule().fill(count > 0 ? Color.command : Color.secondary.opacity(0.2))
                                .frame(width: 15, height: 5 + portion * 55)
                            Text(day, format: .dateTime.weekday(.narrow)).font(.caption.bold())
                        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                            .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide))), \(count) completed")
                    }
                }.padding(.vertical, 10)
            }
            Section {
                DisclosureGroup("Unfinished · \(report.unfinished.count)") {
                    ForEach(report.unfinished) { TaskRow(task: $0) }
                }
                DisclosureGroup("Completed · \(report.completed.count)") {
                    ForEach(report.completed) { TaskRow(task: $0) }
                }
                DisclosureGroup("Focus · \(Metrics.duration(report.focus))") {
                    ForEach(data.sessions.filter { week.overlaps($0.start, min(data.now, $0.end)) }) { session in
                        LabeledContent(session.subject, value: Metrics.duration(Metrics.focusSeconds([session], in: week, now: data.now) / 60))
                    }
                    if offset == 0 { Button("Focus timer") { workspace.editor = .focus } }
                }
            }
            Section {
                if report.neglected.isEmpty { Text("No neglected areas.").foregroundStyle(.secondary) }
                ForEach(report.neglected) { area in
                    NavigationLink { AreaDetail(area: area) } label: {
                        Label(area.name, systemImage: area.symbol)
                    }
                }
            } header: { Text("Needs attention") } footer: {
                Text("Areas with outstanding work but no task completion or focus time during this week.")
            }
            Section("Scheduled time by area") {
                if report.allocation.isEmpty { Text("No time blocks were recorded this week.").foregroundStyle(.secondary) }
                ForEach(Array(report.allocation.enumerated()), id: \.offset) { _, entry in
                    LabeledContent(entry.name, value: Metrics.duration(entry.minutes))
                }
            }
            Section {
                LabeledContent("Estimated on tasks", value: Metrics.duration(report.planned))
                LabeledContent("Estimated on completed tasks", value: Metrics.duration(report.estimatedDone))
                LabeledContent("Measured focus", value: Metrics.duration(report.actual))
                LabeledContent("Scheduled blocks", value: Metrics.duration(report.scheduled))
            } header: { Text("Estimates and measured time") } footer: {
                Text("Measured focus is recorded time. Estimates stay separate, so a focused task is not counted twice.")
            }
            Section("Neglected strategic objectives") {
                if report.neglectedGoals.isEmpty { Text("No neglected strategic goals.").foregroundStyle(.secondary) }
                ForEach(report.neglectedGoals) { GoalRow(goal: $0) }
            }
            Section("Overdue") {
                if report.overdue.isEmpty { Text("No overdue commitments.").foregroundStyle(.secondary) }
                ForEach(report.overdue) { TaskRow(task: $0) }
            }
            Section {
                NavigationLink("Plan the unfinished work") { WeeklyPlanView(report: report) }
            }
            Section("Current goal progress") {
                if data.activeGoals.isEmpty { Text("Create a goal in Areas to track progress.").foregroundStyle(.secondary) }
                ForEach(data.activeGoals) { GoalRow(goal: $0) }
            }
        }
        .commandScreen()
        .navigationTitle("Review")
        .toolbar {
            if offset != 0 { Button("This week") { offset = 0 } }
        }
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
