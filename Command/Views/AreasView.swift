import SwiftUI

struct AreasView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var showArchived = false
    var body: some View {
        List {
            if data.activeAreas.isEmpty {
                Section {
                    ContentUnavailableView("No active areas", systemImage: "square.grid.2x2",
                                           description: Text("Create an area or restore one below."))
                }
            }
            ForEach(WorkRole.allCases, id: \.self) { role in
                let rows = data.activeAreas.filter { $0.role == role }.sorted { $0.position < $1.position }
                if !rows.isEmpty {
                    Section(role.name) {
                        ForEach(rows) { area in
                            NavigationLink { AreaDetail(area: area) } label: {
                                HStack(spacing: 14) {
                                    AreaIcon(area: area)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(area.name).fontWeight(.medium)
                                        if area.pinned {
                                            Label("Pinned", systemImage: "pin.fill").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Text("\(data.tasks.filter { $0.area == area && $0.open }.count)").foregroundStyle(.secondary)
                                }.padding(.vertical, 5)
                            }
                            .swipeActions(allowsFullSwipe: false) {
                                Button(area.pinned ? "Unpin" : "Pin", systemImage: "pin") {
                                    area.pinned.toggle()
                                    workspace.save()
                                }.tint(.indigo)
                                Button("Archive", systemImage: "archivebox") {
                                    area.archived = true
                                    workspace.save()
                                }.tint(.orange)
                                Button("Edit", systemImage: "pencil") { workspace.editor = .area(area) }.tint(.command)
                            }
                        }
                        .onMove { source, destination in
                            var ordered = rows
                            ordered.move(fromOffsets: source, toOffset: destination)
                            let rest = data.areas.filter { $0.role != role || $0.archived }
                            for (index, area) in (ordered + rest).enumerated() { area.position = index }
                            workspace.save()
                        }
                    }
                }
            }
            Section("Routines") {
                if data.routines.isEmpty {
                    Text("A routine is a reusable checklist. Completing it does not change goal progress.").foregroundStyle(.secondary)
                }
                ForEach(data.routines) { routine in
                    NavigationLink { RoutineRun(routine: routine) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(routine.title).fontWeight(.medium)
                            Text(routine.cadence.rawValue.capitalized).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Edit") { workspace.editor = .routine(routine) }.tint(.command)
                        Button("Delete", role: .destructive) { workspace.remove(routine) }
                    }
                }
                Button("New routine", systemImage: "plus") { workspace.editor = .routine() }
            }
            Section {
                NavigationLink {
                    ParkingLot()
                } label: {
                    Label("Project parking lot", systemImage: "parkingsign.circle")
                    Spacer()
                    Text("\(data.projects.filter { $0.status == .parked }.count)").foregroundStyle(.secondary)
                }
                NavigationLink { TaskLibrary() } label: { Label("All tasks", systemImage: "checklist") }
            }
            let archived = data.areas.filter(\.archived)
            if !archived.isEmpty {
                DisclosureGroup("Archived · \(archived.count)", isExpanded: $showArchived) {
                    ForEach(archived) { area in
                        HStack {
                            Text(area.name)
                            Spacer()
                            Button("Restore") {
                                area.archived = false
                                workspace.save()
                            }
                        }
                    }
                }
            }
        }
        .commandScreen()
        .navigationTitle("Areas")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItem(placement: .primaryAction) {
                Button("New area", systemImage: "plus") { workspace.editor = .area() }
            }
        }
    }
}

struct AreaDetail: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    let area: LifeArea
    var body: some View {
        let projects = data.projects.filter { $0.area == area && $0.status == .active }
        let paused = data.projects.filter { $0.area == area && $0.status == .paused }
        let finished = data.projects.filter { $0.area == area && $0.status == .completed }
        let goals = data.goals.filter { $0.area == area }
        let tasks = data.ordered.filter { $0.area == area }
        let done = data.tasks.filter { $0.area == area && $0.completed != nil }
        let upcoming = data.schedule.filter { $0.block?.area == area && $0.end > data.now }.prefix(4)
        let milestoneTotal = projects.flatMap(\.milestones)
        let milestoneDone = milestoneTotal.filter(\.done).count
        List {
            Section {
                LabeledContent("Role", value: area.role.name)
                if !goals.isEmpty {
                    let average = goals.map(\.progress).reduce(0, +) / Double(goals.count)
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Goal progress", value: average.formatted(.percent.precision(.fractionLength(0))))
                        ProgressView(value: average).tint(area.tint)
                    }
                }
                if !milestoneTotal.isEmpty {
                    LabeledContent("Milestones", value: "\(milestoneDone)/\(milestoneTotal.count)")
                    ProgressView(value: Metrics.fraction(Double(milestoneDone), Double(milestoneTotal.count))).tint(area.tint)
                }
            }
            Section("Tasks") {
                if tasks.isEmpty { Text("No open tasks.").foregroundStyle(.secondary) }
                ForEach(tasks) { TaskRow(task: $0, showArea: false) }
                Button("Add task", systemImage: "plus") { workspace.editor = .task(area: area) }
            }
            Section("Active projects") {
                if projects.isEmpty { Text("No active projects.").foregroundStyle(.secondary) }
                ForEach(projects) { project in
                    ProjectRow(project: project).swipeActions(allowsFullSwipe: false) { projectActions(project, area: area) }
                }
                Button("Add project", systemImage: "plus") { workspace.editor = .project(area: area) }
            }
            if !paused.isEmpty {
                Section("Paused") {
                    ForEach(paused) { project in
                        ProjectRow(project: project).swipeActions(allowsFullSwipe: false) { projectActions(project, area: area) }
                    }
                }
            }
            Section("Goals") {
                if goals.isEmpty { Text("No goals yet.").foregroundStyle(.secondary) }
                ForEach(goals) { GoalRow(goal: $0) }
                Button("Add goal", systemImage: "plus") { workspace.editor = .goal(area: area) }
            }
            Section("Upcoming") {
                if upcoming.isEmpty { Text("No upcoming commitments.").foregroundStyle(.secondary) }
                ForEach(Array(upcoming)) { TimelineRow(event: $0) }
            }
            Section("Notes and resources") {
                Button { workspace.editor = .area(area) } label: {
                    Text(area.notes.isEmpty ? "Add notes" : area.notes)
                        .foregroundStyle(area.notes.isEmpty ? Color.command : .primary).multilineTextAlignment(.leading)
                }
                if !area.resources.isEmpty { Text(area.resources).foregroundStyle(.secondary) }
            }
            if !finished.isEmpty {
                DisclosureGroup("Completed projects · \(finished.count)") {
                    ForEach(finished) { ProjectRow(project: $0) }
                }
            }
            if !done.isEmpty {
                DisclosureGroup("Completed tasks · \(done.count)") {
                    ForEach(done) { TaskRow(task: $0, showArea: false) }
                }
            }
        }.navigationTitle(area.name)
            .commandScreen()
            .toolbar { Button("Edit") { workspace.editor = .area(area) } }
    }

    @ViewBuilder private func projectActions(_ project: Project, area: LifeArea) -> some View {
        Button("Park", systemImage: "parkingsign.circle") { project.status = .parked; workspace.save() }.tint(.indigo)
        Button("Pause", systemImage: "pause.circle") { project.status = .paused; workspace.save() }.tint(.orange)
        Button("Complete", systemImage: "checkmark.circle") { project.status = .completed; workspace.save() }.tint(.green)
        if project.status != .active {
            Button("Activate", systemImage: "play.circle") { project.status = .active; workspace.save() }.tint(.command)
        }
        Button("New task", systemImage: "plus") { workspace.editor = .task(area: area, project: project) }.tint(.command)
    }
}

struct ProjectRow: View {
    let project: Project
    @Environment(Workspace.self) private var workspace
    var body: some View {
        Button { workspace.editor = .project(project) } label: {
            HStack {
                Image(systemName: "folder.fill").foregroundStyle(project.area?.tint ?? .command)
                VStack(alignment: .leading, spacing: 5) {
                    Text(project.title).fontWeight(.medium)
                    if project.status != .active {
                        Text("\(project.status.name) · \(project.area?.name ?? "Unassigned")").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("\(project.milestones.filter(\.done).count)/\(project.milestones.count) milestones · \(project.tasks.filter(\.open).count) open tasks")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }.padding(.vertical, 5).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct ParkingLot: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    var body: some View {
        let parked = data.projects.filter { $0.status == .parked }
        List {
            Section {
                ForEach(parked) { ProjectRow(project: $0) }
                Button("Park an idea", systemImage: "plus") { workspace.editor = .project(status: .parked) }
            } footer: {
                Text("Parked projects and their tasks stay out of Today. Open a project and set its status to Active when it becomes a commitment.")
            }
        }.navigationTitle("Parking lot")
    }
}

struct RoutineList: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    var body: some View {
        List {
            if data.routines.isEmpty {
                ContentUnavailableView("No routines", systemImage: "repeat", description: Text("Add a morning plan, evening review, or weekly checklist."))
            }
            ForEach(data.routines.filter { Routines.occurs($0, on: data.now) }) { routine in
                NavigationLink(routine.title) { RoutineRun(routine: routine) }
            }
            Button("New routine", systemImage: "plus") { workspace.editor = .routine() }
        }
        .navigationTitle("Routines")
        .commandScreen()
    }
}

struct RoutineRun: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    let routine: Routine
    var body: some View {
        let entry = Routines.log(for: routine, on: data.now, in: data.logs)
        let done = Set(entry?.doneIDs ?? [])
        List {
            Section {
                if routine.steps.isEmpty { Text("Add steps from Edit.").foregroundStyle(.secondary) }
                ForEach(routine.steps) { step in
                    Button {
                        workspace.toggleRoutineStep(routine, step: step.id, on: data.now, logs: data.logs)
                    } label: {
                        Label(step.title, systemImage: done.contains(step.id) ? "checkmark.circle.fill" : "circle")
                    }
                }
            } footer: {
                Text(Routines.isComplete(routine, on: data.now, logs: data.logs)
                     ? "Completed for today. This is separate from strategic goal progress."
                     : "Routine completion is tracked separately from strategic goal progress.")
            }
            Button("Edit routine") { workspace.editor = .routine(routine) }
        }
        .navigationTitle(routine.title)
        .commandScreen()
    }
}

struct RoutineEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let routine: Routine?
    @State private var title: String
    @State private var area: LifeArea?
    @State private var cadence: Cadence
    @State private var weekdays: Int
    @State private var steps: [StepItem]
    @State private var draft = ""

    init(routine: Routine?, area: LifeArea?) {
        self.routine = routine
        _title = State(initialValue: routine?.title ?? "")
        _area = State(initialValue: routine?.area ?? area)
        _cadence = State(initialValue: routine?.cadence ?? .daily)
        _weekdays = State(initialValue: routine?.weekdays ?? 0)
        _steps = State(initialValue: routine?.steps ?? [])
    }

    var body: some View {
        Form {
            TextField("Routine name", text: $title).font(.headline)
            Picker("Repeats", selection: $cadence) {
                Text("Daily").tag(Cadence.daily)
                Text("Weekly").tag(Cadence.weekly)
                Text("Monthly").tag(Cadence.monthly)
            }
            if cadence == .weekly {
                ForEach(0..<7, id: \.self) { bit in
                    Toggle(weekday(bit), isOn: Binding(get: { weekdays & (1 << bit) != 0 }, set: { on in
                        if on { weekdays |= 1 << bit } else { weekdays &= ~(1 << bit) }
                    }))
                }
            }
            Picker("Area", selection: $area) {
                Text("None").tag(nil as LifeArea?)
                ForEach(data.activeAreas) { item in Text(item.name).tag(Optional(item)) }
            }
            ChecklistEditor(title: "Step", items: $steps, draft: $draft)
            if let routine {
                Section { DeleteAction(title: "Delete routine") { workspace.remove(routine, close: true) } }
            }
        }
        .navigationTitle(routine == nil ? "New routine" : "Edit routine")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditActions(disabled: title.trimmed.isEmpty, save: save) }
    }

    private func weekday(_ bit: Int) -> String {
        ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][bit]
    }

    private func save() {
        let item = routine ?? Routine(title.trimmed)
        if routine == nil { workspace.context.insert(item) }
        item.title = title.trimmed
        item.area = area
        item.cadence = cadence
        item.weekdays = cadence == .weekly ? weekdays : 0
        item.steps = steps.appendingDraft(draft)
        workspace.save(close: true)
    }
}
