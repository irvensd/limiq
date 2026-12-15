import SwiftUI

extension ModuleID {
    var tint: Color {
        switch self {
        case .projects, .routines: .command
        case .training: .pink
        case .sermon: .purple
        case .goals: .teal
        case .notes: .orange
        }
    }
}

struct WorkspaceHome: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dynamicTypeSize) private var size
    @State private var showModuleSettings = false
    @State private var pending: ModuleID?

    var body: some View {
        let _ = workspace.now
        let hubs = ModuleStore.load().items.compactMap { item -> ModuleID? in
            item.id.available ? (item.enabled ? item.id : nil) : item.id
        }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: size.isAccessibilitySize ? 1 : 2)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Workspace").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("Your hubs for long-term work, growth, and ideas.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(hubs) { id in hubLink(id) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .background(Color(.systemGroupedBackground))
        .commandScreen()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .navigationDestination(isPresented: $showModuleSettings) { ModuleSettings() }
        .alert("Not in this version", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(pending.map { "\($0.title) is not part of Command yet." } ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "mountain.2.fill")
                    .font(.footnote.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.command, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("Command").font(.title3.bold())
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Menu {
                Button("Settings", systemImage: "gearshape") { workspace.editor = .settings }
                Button("Workspace settings", systemImage: "slider.horizontal.3") { showModuleSettings = true }
                    .accessibilityIdentifier("workspaceSettings")
            } label: {
                Label("More", systemImage: "ellipsis").font(.title3.bold()).foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .background(Color(.secondarySystemBackground), in: Circle())
            }
            .accessibilityIdentifier("workspaceMenu")
            Button { workspace.editor = .task() } label: {
                Label("New task", systemImage: "plus").font(.title3.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.command, in: Circle())
            }
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .background(Color(.systemGroupedBackground))
    }

    @ViewBuilder private func hubLink(_ id: ModuleID) -> some View {
        if id.available {
            NavigationLink { ModuleScreen(id: id) } label: { hubCard(id) }
                .accessibilityIdentifier("openModule \(id.rawValue)")
                .buttonStyle(.plain)
        } else {
            Button { pending = id } label: { hubCard(id) }
                .buttonStyle(.plain)
                .accessibilityHint("Not in this version")
        }
    }

    private func hubCard(_ id: ModuleID) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: id.symbol)
                    .font(.body.weight(.semibold)).foregroundStyle(id.tint)
                    .frame(width: 40, height: 40)
                    .background(id.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            Text(id.title).font(.headline).foregroundStyle(.primary)
            Text(id.homeDetail).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
        .accessibilityElement(children: .combine)
    }
}

struct ModuleScreen: View {
    let id: ModuleID
    var body: some View {
        switch id {
        case .projects: ProjectsHome()
        case .goals: GoalLibrary()
        case .routines: RoutineList()
        case .training, .sermon, .notes: EmptyView()
        }
    }
}

struct ModuleSettings: View {
    @Environment(Workspace.self) private var workspace
    @State private var layout = ModuleStore.load()

    var body: some View {
        let available = layout.items.filter { $0.id.available }
        List {
            Section {
                ForEach(available) { item in
                    let enabled = layout.items.first { $0.id == item.id }?.enabled ?? false
                    let pinned = layout.items.first { $0.id == item.id }?.pinned ?? false
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.id.title).fontWeight(.medium)
                        Text(item.id.summary).font(.caption).foregroundStyle(.secondary)
                        Toggle("Show in Workspace", isOn: Binding(get: { enabled }, set: { on in
                            let current = ModuleStore.load()
                            let keep = current.items.first { $0.id == item.id }?.pinned ?? false
                            layout = current.setting(item.id, enabled: on, pinned: on && keep)
                            store()
                        }))
                        .accessibilityIdentifier("moduleEnabled \(item.id.rawValue)")
                        Toggle("Pin", isOn: Binding(get: { pinned }, set: { on in
                            layout = ModuleStore.load().setting(item.id, enabled: true, pinned: on)
                            store()
                        }))
                        .disabled(!enabled)
                        .accessibilityIdentifier("modulePinned \(item.id.rawValue)")
                    }
                    .padding(.vertical, 4)
                }
                .onMove { offsets, destination in
                    layout = layout.movingAvailable(from: offsets, toOffset: destination)
                    store()
                }
            } header: { Text("Modules") } footer: {
                Text("Pins also appear on Today and Review. Reorder the modules with Edit.")
            }
            Section {
                ForEach(ModuleID.allCases.filter { !$0.available }) { id in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(id.title)
                        Text("Not in this version").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(id.title), not in this version")
                }
            } footer: {
                Text("Training, Sermon Studio, and Notes & Ideas stay off until they are part of Command.")
            }
        }
        .commandScreen()
        .navigationTitle("Workspace settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private func store() {
        ModuleStore.save(layout)
        workspace.now = .now
    }
}

struct ProjectsHome: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var search = ""
    @State private var lane: ProjectLane?

    var body: some View {
        let visible = ProjectLane.allCases.filter { lane == nil || lane == $0 }
        List {
            if data.projects.isEmpty {
                ContentUnavailableView("No projects", systemImage: "folder",
                                       description: Text("A project holds the tasks, milestones, and notes for one outcome."))
            }
            ForEach(visible, id: \.self) { item in
                let rows = data.projects
                    .filter { ProjectBoard.included($0, tasks: data.tasks, lane: item, query: search) }
                    .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                if !rows.isEmpty {
                    Section(item.name) {
                        ForEach(rows) { project in
                            NavigationLink { ProjectDetailView(project: project) } label: {
                                ProjectCard(project: project)
                            }
                            .accessibilityIdentifier("openProject \(project.title)")
                        }
                    }
                }
            }
            if lane != nil && !data.projects.contains(where: { ProjectBoard.included($0, tasks: data.tasks, lane: lane, query: search) }) {
                ContentUnavailableView("Nothing in \(lane?.name ?? "this view")", systemImage: "line.3.horizontal.decrease.circle")
            }
            Section {
                NavigationLink { TaskLibrary() } label: { Label("All tasks", systemImage: "checklist") }
            }
        }
        .commandScreen()
        .navigationTitle("Projects")
        .searchable(text: $search, prompt: "Projects")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("All projects") { lane = nil }.accessibilityIdentifier("filterAll")
                    Button("Strategic") { lane = .strategic }.accessibilityIdentifier("filterStrategic")
                    Button("Active") { lane = .active }.accessibilityIdentifier("filterActive")
                    Button("Paused") { lane = .paused }.accessibilityIdentifier("filterPaused")
                    Button("Someday") { lane = .someday }.accessibilityIdentifier("filterSomeday")
                    Button("Completed") { lane = .completed }.accessibilityIdentifier("filterCompleted")
                } label: {
                    Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                }
                .accessibilityIdentifier("projectFilter")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("New project", systemImage: "plus") { workspace.editor = .project() }
                    .accessibilityIdentifier("newProject")
            }
        }
    }
}

struct ProjectCard: View {
    @Environment(\.records) private var data
    let project: Project
    var body: some View {
        let tasks = data.tasks.filter { $0.project?.id == project.id }
        let measure = ProjectBoard.measure(tasks: tasks, milestones: project.milestones)
        let next = ProjectBoard.nextAction(tasks, now: data.now)
        HStack(alignment: .top, spacing: 12) {
            if let area = project.area {
                AreaIcon(area: area)
            } else {
                Image(systemName: "folder")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 38, height: 38)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title).fontWeight(.medium)
                    .foregroundStyle(project.status == .active ? Color.primary : Color.secondary)
                Label(project.status == .active ? (project.area?.name ?? "Unassigned") : project.status.name,
                      systemImage: statusSymbol(project))
                    .font(.caption).foregroundStyle(.secondary)
                if measure.taskCount > 0 {
                    Text("\(measure.doneTasks) of \(measure.taskCount) tasks").font(.caption).foregroundStyle(.secondary)
                    ProgressView(value: measure.taskProgress ?? 0).tint(project.area?.tint ?? .command)
                }
                if measure.milestoneCount > 0 {
                    Text("\(measure.doneMilestones) of \(measure.milestoneCount) milestones").font(.caption).foregroundStyle(.secondary)
                }
                if let next {
                    Text("Next · \(next.title)").font(.caption)
                } else if measure.taskCount == 0 {
                    Text("No tasks yet").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func statusSymbol(_ project: Project) -> String {
        switch project.status {
        case .active: project.area?.symbol ?? "folder"
        case .paused: "pause.circle"
        case .parked: "parkingsign"
        case .completed: "checkmark.circle"
        }
    }
}

struct ProjectDetailView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Bindable var project: Project
    @State private var pane = 0
    @State private var notes = ""
    @State private var resources = ""
    @State private var loaded = false
    @State private var milestoneDraft = ""

    var body: some View {
        let tasks = data.tasks.filter { $0.project?.id == project.id }.sorted { $0.created < $1.created }
        let open = Ranking.ordered(tasks, now: data.now)
        let done = tasks.filter { $0.completed != nil }.sorted { ($0.completed ?? .distantPast) > ($1.completed ?? .distantPast) }
        let measure = ProjectBoard.measure(tasks: tasks, milestones: project.milestones)
        let next = open.first
        let focus = ProjectBoard.focusMinutes(taskIDs: Set(tasks.map(\.id)), sessions: data.sessions, now: data.now)
        let goals = data.goals.filter { goal in tasks.contains { $0.goal?.id == goal.id } }
        List {
            Section {
                if !project.notes.isEmpty {
                    Text(project.notes).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                }
                LabeledContent("Status", value: project.status.name)
                LabeledContent("Area", value: project.area?.name ?? "Unassigned")
                LabeledContent("Classification", value: project.inheritsRole ? "\(project.effectiveRole.name) · area" : project.effectiveRole.name)
                if let next {
                    LabeledContent("Next", value: next.title)
                } else {
                    Text("No open task.").foregroundStyle(.secondary)
                }
                if measure.taskCount > 0 {
                    Text("\(measure.doneTasks) of \(measure.taskCount) tasks")
                        .accessibilityIdentifier("projectTaskProgress")
                    ProgressView(value: measure.taskProgress ?? 0).tint(project.area?.tint ?? .command)
                } else {
                    Text("No tasks yet.").foregroundStyle(.secondary)
                }
                if measure.milestoneCount > 0 {
                    LabeledContent("Milestones", value: "\(measure.doneMilestones) of \(measure.milestoneCount) milestones")
                    ProgressView(value: measure.milestoneProgress ?? 0).tint(project.area?.tint ?? .command)
                }
                if focus > 0 {
                    LabeledContent("Recorded focus", value: Metrics.duration(focus))
                }
                if !goals.isEmpty {
                    ForEach(goals) { GoalRow(goal: $0) }
                }
                Button("Start focus", systemImage: "play.fill") {
                    workspace.editor = .focus(next)
                }
                .accessibilityIdentifier("startProjectFocus")
            }
            Picker("Project", selection: $pane) {
                Text("Tasks").tag(0)
                Text("Milestones").tag(1)
                Text("Notes").tag(2)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            if pane == 0 {
                Section {
                    if open.isEmpty { EmptyNote(title: "No open tasks yet. Add the first one for this project.", symbol: "checklist") }
                    ForEach(open) { TaskRow(task: $0, showArea: false) }
                    Button("Add task", systemImage: "plus") {
                        workspace.editor = .task(area: project.area, project: project)
                    }
                }
                if !done.isEmpty {
                    Section("Completed") {
                        ForEach(done) { TaskRow(task: $0, showArea: false) }
                    }
                }
            } else if pane == 1 {
                Section {
                    if project.milestones.isEmpty {
                        Text("No milestones yet.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(project.milestones.enumerated()), id: \.element.id) { index, step in
                        Button {
                            var steps = project.milestones
                            steps[index].done.toggle()
                            project.milestones = steps
                            workspace.save()
                        } label: {
                            Label(step.title, systemImage: step.done ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    TextField("New milestone", text: $milestoneDraft)
                    Button("Add milestone") {
                        let title = milestoneDraft.trimmed
                        guard !title.isEmpty else { return }
                        project.milestones.append(StepItem(title: title))
                        milestoneDraft = ""
                        workspace.save()
                    }
                    .disabled(milestoneDraft.trimmed.isEmpty)
                } footer: {
                    Text("Milestones describe the project. They do not change task completion.")
                }
            } else {
                Section("Notes") {
                    TextField("What this project is for", text: $notes, axis: .vertical).lineLimit(3...10)
                }
                Section("Resources") {
                    TextField("Links, references, materials", text: $resources, axis: .vertical).lineLimit(2...8)
                }
            }
        }
        .commandScreen()
        .navigationTitle(project.title)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { projectMenu }
            ToolbarItem(placement: .primaryAction) {
                Button("Add task", systemImage: "plus") {
                    workspace.editor = .task(area: project.area, project: project)
                }
                .accessibilityIdentifier("addProjectTask")
            }
        }
        .onAppear {
            guard !loaded else { return }
            notes = project.notes
            resources = project.resources
            loaded = true
        }
        .onDisappear {
            guard loaded else { return }
            let changed = project.notes != notes || project.resources != resources
            project.notes = notes
            project.resources = resources
            if changed { workspace.save() }
        }
    }

    private var projectMenu: some View {
        Menu {
            Button("Edit project", systemImage: "pencil") { workspace.editor = .project(project) }
                .accessibilityIdentifier("editProject")
            if project.status != .active {
                Button("Make active", systemImage: "play.circle") { project.status = .active; workspace.save() }
            }
            if project.status != .paused {
                Button("Pause", systemImage: "pause.circle") { project.status = .paused; workspace.save() }
                    .accessibilityIdentifier("pauseProject")
            }
            if project.status != .parked {
                Button("Park", systemImage: "parkingsign.circle") { project.status = .parked; workspace.save() }
                    .accessibilityIdentifier("parkProject")
            }
            if project.status != .completed {
                Button("Complete project", systemImage: "checkmark.circle") { project.status = .completed; workspace.save() }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityIdentifier("projectMenu")
        .accessibilityLabel("Project actions")
    }
}

struct GoalLibrary: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    var body: some View {
        List {
            if data.activeGoals.isEmpty {
                ContentUnavailableView("No goals", systemImage: "scope",
                                       description: Text("A goal tracks a number you choose. It stays separate from routine checklists."))
            }
            ForEach(data.activeGoals) { GoalRow(goal: $0) }
        }
        .navigationTitle("Goals")
        .commandScreen()
        .toolbar {
            Menu("New goal", systemImage: "plus") {
                ForEach(data.activeAreas) { area in
                    Button(area.name) { workspace.editor = .goal(area: area) }
                }
            }
            .disabled(data.activeAreas.isEmpty)
        }
    }
}

struct LifeAreasView: View {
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
        .navigationTitle("Life areas")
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
    var body: some View {
        NavigationLink { ProjectDetailView(project: project) } label: {
            ProjectCard(project: project)
        }
        .accessibilityIdentifier("openProject \(project.title)")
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
