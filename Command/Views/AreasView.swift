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

private enum WorkspacePin {
    static var key: String { "workspaceProject.\(AppLaunch.storeName)" }
}

struct WorkspaceHome: View {
    @AppStorage(WorkspacePin.key) private var pinnedID = ""
    @AppStorage("starter.workspace.\(AppLaunch.storeName)") private var dismissedStarter = false
    @AppStorage(FirstStep.key) private var firstSteps = -1
    @State private var browsing = false
    @State private var choosingProject = false
    @State private var recentEntry: CustomEntry?

    private var activeProjects: [Project] {
        data.projects.filter { $0.status == .active && $0.area?.archived != true }
    }

    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dynamicTypeSize) private var size
    @State private var showModuleSettings = false
    @State private var creatingWorkspace = false
    @State private var showSearch = false

    var body: some View {
        let _ = workspace.now
        let modules = ModuleStore.load().items.compactMap { $0.enabled && $0.id.available ? $0.id : nil }
        let folders = data.hubs.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let pinned = modules.contains(.projects) ? activeProjects.first { $0.id.uuidString == pinnedID } : nil
        let showStarter = firstSteps >= 0 && !dismissedStarter && !browsing && folders.isEmpty &&
                data.projects.isEmpty && data.goals.isEmpty && data.routines.isEmpty &&
                data.programs.isEmpty && data.workouts.isEmpty && data.sermons.isEmpty &&
                data.research.isEmpty && ModuleStore.load() == .standard && !data.activeAreas.isEmpty
        Group {
            if showStarter {
                StarterPage(title: "Workspace", heading: "Ideas for your areas",
                            hint: "Choose an idea to edit it before saving.", dismissed: $dismissedStarter) {
                    Image(systemName: "folder.fill").font(.largeTitle).foregroundStyle(.orange.gradient)
                    Text("Start your first project").font(.title2.bold())
                    Text("Keep related tasks together. Choose an idea or name your own project.")
                        .font(.subheadline).foregroundStyle(Color.commandSecondary)
                    StarterAction(title: "Create a project", icon: "plus", primary: true) { workspace.editor = .project() }
                    Button("Browse all modules") { browsing = true }.frame(maxWidth: .infinity, minHeight: 44)
                } options: {
                    ForEach(data.activeAreas.prefix(3)) { area in
                        StarterAction(title: area.starterProject, icon: area.symbol, detail: area.name) {
                            workspace.editor = .project(area: area, suggestion: area.starterProject)
                        }
                        Divider()
                    }
                }
            } else if verticalBars { duo(modules, folders, pinned) } else { standard(modules, folders, pinned) }
        }
        .sheet(item: $recentEntry) { entry in
            if let hub = data.hubs.first(where: { $0.id == entry.workspaceID }) {
                NavigationStack { CustomEntryEditor(hub: hub, entry: entry) }
            }
        }
        .sheet(isPresented: $choosingProject) {
            NavigationStack {
                List(activeProjects) { project in
                    Button {
                        pinnedID = project.id.uuidString
                        choosingProject = false
                    } label: {
                        VStack(alignment: .leading) {
                            Text(project.title).foregroundStyle(.primary)
                            if let area = project.area { Text(area.name).font(.caption).foregroundStyle(Color.commandSecondary) }
                        }
                    }
                    .accessibilityIdentifier("pinChoice \(project.title)")
                }
                .navigationTitle("Pin a project")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Cancel") { choosingProject = false } }
            }.presentationDetents([.medium, .large])
        }
        .commandScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !verticalBars || showStarter {
                    header
                }
            }
        }
        .navigationDestination(isPresented: $showModuleSettings) { ModuleSettings() }
        .navigationDestination(isPresented: $showSearch) { SearchHome() }
        .sheet(isPresented: $creatingWorkspace) {
            NavigationStack { CustomWorkspaceEditor(hub: nil, initialName: starter) }
        }
    }

    private enum Selection: Hashable {
        case project(UUID), module(ModuleID), folder(UUID)
    }

    @Environment(\.usesVerticalToolbar) private var verticalBars
    #if DEBUG
    @State private var selection: Selection? = AppLaunch.storeName.hasPrefix("UITest-") &&
        ProcessInfo.processInfo.environment["COMMAND_PROJECTS_PANE"] == "1" ? .module(.projects) : nil
    #else
    @State private var selection: Selection?
    #endif
    @State private var starter = ""

    private func duo(_ modules: [ModuleID], _ folders: [CustomWorkspace], _ pin: Project?) -> some View {
        let empty = modules.isEmpty && folders.isEmpty
        let choices = [pin.map { Selection.project($0.id) }].compactMap { $0 } +
            modules.map(Selection.module) + folders.map { Selection.folder($0.id) }
        let current = selection.flatMap { choices.contains($0) ? $0 : nil } ?? choices.first
        return GeometryReader { bounds in
            let split = bounds.size.width >= 760 && !size.isAccessibilitySize
            Group {
                if !split && selection == .module(.projects) {
                    ProjectsHome(close: { selection = nil })
                } else {
                    HStack(spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                AdaptiveHeader {
                                    Text("Workspace").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                                } action: {
                                    HStack(spacing: 8) {
                                        searchButton
                                        addMenu(projects: modules.contains(.projects))
                                    }
                                }.padding(.bottom, 18)
                                if empty {
                                    settingsMenu(duo: true)
                                    welcome(split)
                                } else {
                                    if let pin {
                                        pinSummary(pin, split, current)
                                    }
                                    HStack {
                                        Text("My workspace").font(CommandDesign.sectionTitle)
                                        Spacer()
                                        if pin == nil && modules.contains(.projects) && !activeProjects.isEmpty {
                                            Button("Pin project") { choosingProject = true }.font(.subheadline)
                                        }
                                        settingsMenu(duo: true)
                                    }
                                    ForEach(modules) { id in
                                        Button { selection = .module(id) } label: {
                                            duoRow(id.title, id.symbol, id.tint, status(id), split && current == .module(id))
                                        }.buttonStyle(.pressed)
                                    }
                                    ForEach(folders) { hub in
                                        Button { selection = .folder(hub.id) } label: {
                                            duoRow(hub.name, hub.symbol, .command, "", split && current == .folder(hub.id))
                                        }.buttonStyle(.pressed)
                                    }
                                    Button("New workspace", systemImage: "folder.badge.plus") {
                                        starter = ""
                                        creatingWorkspace = true
                                    }.frame(minHeight: 60)
                                    recentSection(modules: modules, pinned: pin)
                                }
                            }.padding(.horizontal, 24).padding(.vertical, 18)
                        }
                        .frame(width: split ? bounds.size.width * 0.41 : nil)
                        if split {
                            Divider().padding(.vertical, 16)
                            if let current {
                                destination(current, split: true)
                                    .id(current).frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ScrollView { catalog.padding(28) }.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
            .navigationDestination(item: Binding(get: {
                split || selection == .module(.projects) ? nil : selection
            }, set: {
                if !split && selection != .module(.projects) { selection = $0 }
            })) { value in destination(value, split: false) }
        }
        .onChange(of: choices) { if let selection, !choices.contains(selection) { self.selection = nil } }
        .onChange(of: pinnedID) { selection = nil }
    }

    private func status(_ id: ModuleID) -> String {
        switch id {
        case .projects: return "\(activeProjects.count) active"
        case .goals: return "\(data.activeGoals.count) active"
        default:
            let detail = summary(id).0
            return detail == id.homeDetail ? "" : detail
        }
    }

    private func duoRow(_ title: String, _ symbol: String, _ tint: Color, _ detail: String, _ selected: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 24)
            AdaptiveHeader { Text(title).foregroundStyle(.primary) } action: {
                Text(detail).font(.subheadline).foregroundStyle(Color.commandSecondary)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }.foregroundStyle(.primary).frame(minHeight: 55).contentShape(Rectangle())
            .background(selected ? Color.command.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .bottom) { Divider().padding(.leading, 38) }
    }

    private func pinSummary(_ project: Project, _ split: Bool, _ current: Selection?) -> some View {
        let steps = project.milestones
        let tasks = project.tasks.filter { $0.active && !$0.waiting }
        let done = steps.isEmpty ? tasks.filter { $0.completed != nil }.count : steps.filter(\.done).count
        let total = steps.isEmpty ? tasks.count : steps.count
        let next = steps.first { !$0.done }?.title ?? Ranking.ordered(tasks, now: data.now).first?.title
        return VStack(spacing: 8) {
            HStack {
                Label("Pinned project", systemImage: "pin.fill").foregroundStyle(Color.command)
                Spacer()
                Button("Change") { choosingProject = true }
            }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            Button {
                selection = split && current == .project(project.id) ? nil : .project(project.id)
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(project.title).font(split ? .title3.weight(.medium) : .title)
                        Spacer()
                        if !split { Image(systemName: "chevron.right").font(.footnote) }
                    }
                    AdaptiveHeader {
                        Text(project.area?.name ?? "Unassigned")
                    } action: {
                        Text("\(done) of \(total) \(steps.isEmpty ? "tasks" : "milestones")")
                    }.font(.subheadline).foregroundStyle(Color.commandSecondary)
                    if total > 0 { ProgressView(value: Double(done), total: Double(total)).tint(.command) }
                    if !split, let next {
                        HStack { Text("Next").foregroundStyle(.secondary); Text(next) }
                    }
                }.multilineTextAlignment(.leading).padding(split ? 14 : 0)
                    .background(split && current == .project(project.id) ? Color.command.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 18))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("featuredProject")
        }.padding(.bottom, 22)
    }

    @ViewBuilder private func destination(_ value: Selection, split: Bool) -> some View {
        switch value {
        case .module(.projects): ProjectsHome(embedded: split)
        case .module(let id): ModuleScreen(id: id)
        case .folder(let id):
            if let hub = data.hubs.first(where: { $0.id == id }) { CustomWorkspaceHome(hub: hub) }
        case .project(let id):
            if let project = activeProjects.first(where: { $0.id == id }) {
                if split { projectPane(project) } else { ProjectDetailView(project: project) }
            }
        }
    }

    private func projectPane(_ project: Project) -> some View {
        let steps = project.milestones
        let tasks = project.tasks.sorted { $0.created < $1.created }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(project.area?.name ?? "Unassigned").font(.subheadline).foregroundStyle(Color.command)
                HStack {
                    NavigationLink { ProjectDetailView(project: project) } label: {
                        Text(project.title).font(.title.weight(.medium)).multilineTextAlignment(.leading)
                    }.buttonStyle(.plain)
                    Spacer()
                    Button("Edit project", systemImage: "square.and.pencil") {
                        workspace.editor = .project(project)
                    }.labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.padding(.top, 10).padding(.bottom, 24)
                HStack {
                    Text("Milestones").font(CommandDesign.sectionTitle)
                    Spacer()
                    Text("\(steps.filter(\.done).count) of \(steps.count) done").font(.subheadline).foregroundStyle(Color.commandSecondary)
                }.padding(.bottom, 8)
                ForEach(steps) { step in
                    Button {
                        guard let index = project.milestones.firstIndex(where: { $0.id == step.id }) else { return }
                        project.milestones[index].done.toggle()
                        if workspace.save() { workspace.feedback += 1 }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: step.done ? "checkmark.circle" : "circle").font(.title2)
                                .foregroundStyle(step.done ? Color.command : Color.commandSecondary)
                            Text(step.title).foregroundStyle(step.done ? Color.commandSecondary : .primary)
                            Spacer()
                            if steps.first(where: { !$0.done })?.id == step.id {
                                Text("Next").font(.subheadline).foregroundStyle(Color.command)
                            }
                        }.frame(minHeight: 55).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityValue(step.done ? "Completed" : "Open")
                    Divider().padding(.leading, 38)
                }
                HStack {
                    Text("Tasks").font(CommandDesign.sectionTitle)
                    Spacer()
                    Button("New task", systemImage: "plus") {
                        workspace.editor = .task(area: project.area, project: project)
                    }.labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.padding(.top, 24)
                ForEach(tasks) { task in TaskRow(task: task, showArea: false) }
                NavigationLink("Project details") { ProjectDetailView(project: project) }.padding(.vertical, 16)
            }.padding(30)
        }
    }

    private func welcome(_ split: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Get started").font(.subheadline.weight(.medium)).foregroundStyle(Color.command)
            Text("What’s on your list?").font(.title)
            Text("Add a module to organize your work or create a space of your own.").foregroundStyle(Color.commandSecondary)
            Button {
                starter = ""
                creatingWorkspace = true
            } label: { Label("New workspace", systemImage: "plus") }
                .buttonStyle(CommandActionStyle()).padding(.vertical, 12)
            Divider().padding(.vertical, 12)
            if !split { catalog }
            Text("Ideas for custom spaces").font(CommandDesign.sectionTitle)
            ForEach(["Speaking engagements", "Travel plans", "Reading list", "Sermon Studio"], id: \.self) { title in
                Button { starter = title; creatingWorkspace = true } label: {
                    HStack {
                        Text(title).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "plus").foregroundStyle(Color.command)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }

    private var catalog: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add a module").font(CommandDesign.sectionTitle)
            ForEach([ModuleID.projects, .goals, .routines, .notes, .training]) { id in
                Button {
                    ModuleStore.save(ModuleStore.load().setting(id, enabled: true, pinned: false))
                    workspace.now = .now
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: id.symbol).foregroundStyle(id.tint).frame(width: 25)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(id.title).font(.body.weight(.medium))
                            Text(id.homeDetail).font(.subheadline).foregroundStyle(Color.commandSecondary)
                        }
                        Spacer()
                        Image(systemName: "plus.circle").foregroundStyle(Color.command).font(.title2)
                    }.multilineTextAlignment(.leading).frame(minHeight: 58).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider().padding(.leading, 39)
            }
        }
    }

    private func standard(_ modules: [ModuleID], _ folders: [CustomWorkspace], _ pinned: Project?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Workspace").font(CommandDesign.pageTitle)
                    .accessibilityAddTraits(.isHeader).padding(.vertical, 12)
                if let pinned {
                    AdaptiveHeader {
                        Text("Pinned project").font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
                    } action: {
                        Button("Change") { choosingProject = true }
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                    featured(pinned).padding(.bottom, 10)
                }
                if !modules.isEmpty || !folders.isEmpty {
                    AdaptiveHeader {
                        Text("My workspace").font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
                    } action: {
                        if pinned == nil && modules.contains(.projects) && !activeProjects.isEmpty {
                            Button("Pin project") { choosingProject = true }
                                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                                .accessibilityIdentifier("pinProject")
                        }
                    }.frame(minHeight: 44)
                } else if pinned == nil {
                    ContentUnavailableView {
                        Label("Workspace is empty", systemImage: "square.grid.2x2")
                    } actions: {
                        Button("Choose modules") { showModuleSettings = true }.buttonStyle(CommandActionStyle())
                    }
                }
                ForEach(modules) { id in
                    let (detail, progress) = summary(id)
                    NavigationLink { ModuleScreen(id: id) } label: {
                        if pinned != nil && !size.isAccessibilitySize {
                            compactRow(id, detail: detail, progress: progress)
                        } else {
                            workspaceRow(id.title, detail: detail, symbol: id.symbol, tint: .primary, progress: progress)
                        }
                    }
                    .accessibilityIdentifier("openModule \(id.rawValue)")
                    .buttonStyle(.pressed)
                }
                ForEach(folders) { hub in
                    let count = data.entries.filter { $0.workspaceID == hub.id }.count
                    NavigationLink { CustomWorkspaceHome(hub: hub) } label: {
                        workspaceRow(hub.name, detail: count == 1 ? "1 entry" : "\(count) entries",
                                     symbol: hub.symbol, tint: Color.palette[hub.colorIndex % Color.palette.count])
                    }
                    .accessibilityIdentifier("openWorkspace \(hub.name)")
                    .buttonStyle(.pressed)
                }
                recentSection(modules: modules, pinned: pinned)
            }
            .padding(.horizontal, CommandDesign.gutter)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder private var header: some View {
        searchButton
        settingsMenu(duo: false)
        addMenu(projects: false)
    }

    private var searchButton: some View {
        Button { showSearch = true } label: {
            Image(systemName: "magnifyingglass")
        }
        .accessibilityIdentifier("workspaceSearch")
        .accessibilityLabel("Search")
        .frame(minWidth: 44, minHeight: 44)
    }

    private func settingsMenu(duo: Bool) -> some View {
        Menu {
            if activeProjects.contains(where: { $0.id.uuidString == pinnedID }) &&
                ModuleStore.load().items.contains(where: { $0.id == .projects && $0.enabled }) {
                Button("Change pinned project", systemImage: "pin") { choosingProject = true }
                Button("Unpin project", systemImage: "pin.slash") { pinnedID = "" }
                    .accessibilityIdentifier("unpinProject")
            }
            Button("Settings", systemImage: "gearshape") { workspace.editor = .settings }
            Button("Workspace settings", systemImage: "slider.horizontal.3") { showModuleSettings = true }
                .accessibilityIdentifier("workspaceSettings")
        } label: {
            Image(systemName: duo ? "slider.horizontal.3" : "ellipsis")
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityIdentifier("workspaceMenu")
        .accessibilityLabel(duo ? "Workspace options" : "More")
    }

    private func addMenu(projects: Bool) -> some View {
        Menu {
            if projects {
                Button("New project", systemImage: "folder.badge.plus") { workspace.editor = .project() }
                    .accessibilityIdentifier("newProject")
            }
            Button("New workspace", systemImage: "square.grid.2x2") { starter = ""; creatingWorkspace = true }
                .accessibilityIdentifier("newWorkspace")
            Button("New task", systemImage: "checkmark.circle") { workspace.editor = .task() }
        } label: {
            Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Add")
    }

    private func featured(_ project: Project) -> some View {
        let steps = project.milestones
        let tasks = project.tasks.filter { $0.active && !$0.waiting }
        let total = steps.isEmpty ? tasks.count : steps.count
        let done = steps.isEmpty ? tasks.filter { $0.completed != nil }.count : steps.filter(\.done).count
        let milestone = steps.first { !$0.done }
        let task = Ranking.ordered(tasks, now: data.now).first
        let next = milestone?.title ?? task?.title
        let progress = Metrics.fraction(Double(done), Double(total))
        return VStack(spacing: 12) {
            NavigationLink { ProjectDetailView(project: project) } label: {
                HStack(spacing: 12) {
                    if !size.isAccessibilitySize {
                        Image(systemName: "folder.fill").font(.title2).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.title).font(.headline)
                        Text(total == 0 ? "Add a milestone or task" : "\(done) of \(total) \(steps.isEmpty ? "tasks" : "milestones")")
                            .font(.subheadline).foregroundStyle(Color.commandSecondary)
                    }
                    Spacer(minLength: 0)
                    if total > 0 && !size.isAccessibilitySize {
                        Ring(value: progress, color: .command, width: 5)
                            .frame(width: 50, height: 50)
                            .overlay { Text(progress, format: .percent.precision(.fractionLength(0))).font(.caption.bold()) }
                            .accessibilityHidden(true)
                    }
                }.contentShape(Rectangle())
            }
            .accessibilityLabel([project.title, "\(done) of \(total)", next].compactMap { $0 }.joined(separator: ", "))
            .accessibilityIdentifier("featuredProject")
            .contextMenu {
                Button("Change project", systemImage: "arrow.triangle.2.circlepath") { choosingProject = true }
                Button("Unpin", systemImage: "pin.slash") { pinnedID = "" }
            }
            if let next {
                Divider()
                Button {
                    if let milestone, let index = project.milestones.firstIndex(where: { $0.id == milestone.id }) {
                        project.milestones[index].done = true
                        if workspace.save() { workspace.feedback += 1 }
                    } else if let task {
                        workspace.toggle(task, in: data)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "circle").foregroundStyle(Color.commandSecondary)
                        Text(next).font(.body)
                        Spacer(minLength: 0)
                        if milestone == nil, let due = task?.due {
                            Text(due, format: .dateTime.month().day()).font(.caption).foregroundStyle(Color.command)
                        }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Complete \(next)")
                .accessibilityIdentifier("completeFeatured")
            }
        }
        .buttonStyle(.pressed)
        .foregroundStyle(.primary)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, next == nil ? 16 : 8)
        .background(Color.command.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
    }

    private struct Recent: Identifiable {
        let id: UUID
        let title: String
        let symbol: String
        let date: Date
        let open: () -> Void
    }

    private func recentItems(modules: [ModuleID], pinned: Project?) -> [Recent] {
        let edits = workspace.editDates
        var items: [Recent] = []
        func add(_ id: UUID, _ title: String, _ symbol: String, created: Date? = nil, open: @escaping () -> Void) {
            guard let date = edits[id.uuidString] ?? created else { return }
            items.append(Recent(id: id, title: title, symbol: symbol, date: date, open: open))
        }
        if modules.contains(.projects) {
            for project in activeProjects where project.id != pinned?.id {
                add(project.id, project.title, "folder") { workspace.editor = .project(project) }
            }
            for task in data.tasks where task.open {
                add(task.id, task.title, "checkmark.circle", created: task.created) { workspace.editor = .task(task) }
            }
        }
        if modules.contains(.notes) {
            for item in data.openInbox where item.kind == .note || item.kind == .idea {
                add(item.id, item.text, item.kind.symbol, created: item.created) { workspace.editor = .inbox(item) }
            }
        }
        if modules.contains(.goals) {
            for goal in data.activeGoals {
                if let area = goal.area {
                    add(goal.id, goal.title, "target") { workspace.editor = .goal(goal, area: area) }
                }
            }
        }
        if modules.contains(.routines) {
            for routine in data.routines where routine.area?.archived != true {
                add(routine.id, routine.title, "repeat") { workspace.editor = .routine(routine) }
            }
        }
        for entry in data.entries {
            if data.hubs.contains(where: { $0.id == entry.workspaceID }) {
                add(entry.id, entry.title, "doc.text", created: entry.created) { recentEntry = entry }
            }
        }
        return Array(items.sorted { $0.date > $1.date }.prefix(3))
    }

    @ViewBuilder private func recentSection(modules: [ModuleID], pinned: Project?) -> some View {
        let items = recentItems(modules: modules, pinned: pinned)
        if !items.isEmpty {
            Text("Recently edited").font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
                .padding(.top, 22).padding(.bottom, 6)
            ForEach(items) { item in
                Button(action: item.open) {
                    HStack(spacing: 12) {
                        Image(systemName: item.symbol).frame(width: 24).accessibilityHidden(true)
                        Text(item.title).lineLimit(size.isAccessibilitySize ? nil : 2)
                        Spacer(minLength: 0)
                        Group {
                            if Date.now.timeIntervalSince(item.date) < 60 {
                                Text("Just now")
                            } else {
                                Text(item.date, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                            }
                        }
                        .font(.caption).foregroundStyle(Color.commandSecondary)
                    }
                    .frame(minHeight: 48).contentShape(Rectangle())
                }
                .multilineTextAlignment(.leading).foregroundStyle(.primary).buttonStyle(.pressed)
            }
        }
    }

    private func compactRow(_ id: ModuleID, detail: String, progress: Double?) -> some View {
        let status: String
        switch id {
        case .projects: status = "\(activeProjects.count) active"
        case .goals: status = progress?.formatted(.percent.precision(.fractionLength(0))) ?? ""
        case .routines where data.routines.isEmpty: status = "None today"
        default: status = detail == id.homeDetail ? "" : detail
        }
        return HStack(spacing: 12) {
            Image(systemName: id.symbol).font(.body.weight(.medium))
                .frame(width: 36, height: 36)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            AdaptiveHeader {
                Text(id.title).font(.body.weight(.medium))
            } action: {
                if !status.isEmpty {
                    Text(status).font(.subheadline).foregroundStyle(Color.commandSecondary)
                }
            }
            Image(systemName: "chevron.right").font(.caption.bold())
                .foregroundStyle(Color.commandSecondary).accessibilityHidden(true)
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5).padding(.leading, 48)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(id.title + ", " + detail)
    }

    private func workspaceRow(_ title: String, detail: String, symbol: String, tint: Color, progress: Double? = nil) -> some View {
        HStack(spacing: 14) {
            if !size.isAccessibilitySize {
                Image(systemName: symbol).font(.title3.weight(.medium)).foregroundStyle(tint)
                    .frame(width: 46, height: 46)
                    .background(tint.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                Text(detail).font(.subheadline).foregroundStyle(Color.commandSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let progress, !size.isAccessibilitySize {
                Ring(value: progress, color: .command, width: 4).frame(width: 28, height: 28).accessibilityHidden(true)
            }
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.commandSecondary).accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5).padding(.leading, size.isAccessibilitySize ? 0 : 60) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func summary(_ id: ModuleID) -> (String, Double?) {
        switch id {
        case .projects:
            let projects = data.projects.filter { $0.status == .active && $0.area?.archived != true }
            let steps = projects.flatMap(\.milestones)
            let done = steps.filter(\.done).count
            let overdue = data.deadlines.filter { $0.project != nil && $0.due! < data.now }.count
            if overdue > 0 { return ("\(overdue) overdue · \(projects.count) active", nil) }
            if !steps.isEmpty {
                return ("\(done) of \(steps.count) milestones", Double(done) / Double(steps.count))
            }
            if !projects.isEmpty { return ("\(projects.count) active", nil) }
        case .goals:
            let goals = data.activeGoals
            if let goal = goals.first(where: \.pinned) ?? goals.first {
                return ("\(goal.title) · \(goal.progress.formatted(.percent.precision(.fractionLength(0))))", goal.progress)
            }
        case .training:
            if let next = TrainingPlan.upcoming(data) {
                return ("\(next.title) · \(next.when.formatted(.dateTime.weekday().hour().minute()))", nil)
            }
            if !data.workouts.isEmpty { return ("\(data.workouts.count) workouts logged", nil) }
        case .routines:
            let today = data.routines.filter { Routines.occurs($0, on: data.now) }
            if !today.isEmpty {
                let done = today.filter { Routines.isComplete($0, on: data.now, logs: data.logs) }.count
                return ("\(done) of \(today.count) today", Double(done) / Double(today.count))
            }
            if !data.routines.isEmpty { return ("None scheduled today", nil) }
        case .notes:
            let notes = data.openInbox.filter { $0.kind == .note || $0.kind == .idea }
            if !notes.isEmpty { return ("\(notes.count) saved", nil) }
        case .sermon:
            let count = data.sermons.filter { $0.stage != .delivered }.count
            if count > 0 { return ("\(count) in progress", nil) }
        }
        return (id.homeDetail, nil)
    }

}

struct ModuleScreen: View {
    let id: ModuleID
    var body: some View {
        switch id {
        case .projects: ProjectsHome()
        case .goals: GoalLibrary()
        case .routines: RoutineList()
        case .training: TrainingHome()
        case .sermon: SermonStudio()
        case .notes: NotesHome()
        }
    }
}

struct ModuleSettings: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @State private var layout = ModuleStore.load()
    @State private var showCreator = false

    var body: some View {
        let available = layout.items.filter { $0.id.available }
        List {
            Section {
                ForEach(available) { item in
                    moduleRow(item)
                }
                .onMove { offsets, destination in
                    layout = layout.movingAvailable(from: offsets, toOffset: destination)
                    store()
                }
            } header: { Text("Modules") } footer: {
                Text("Pinned modules also appear on Today and Review. Hiding a module keeps its data.")
            }
            Section {
                Button("New workspace", systemImage: "plus") { showCreator = true }
                    .accessibilityIdentifier("newWorkspaceFromSettings")
                if data.hubs.isEmpty {
                    Text("A workspace you create uses the fields you choose.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(data.hubs) { hub in
                    NavigationLink(hub.name) { CustomWorkspaceEditor(hub: hub) }
                }
                .onDelete { offsets in
                    for index in offsets { deleteFolder(data.hubs[index]) }
                }
            } header: { Text("Your folders") }
        }
        .sheet(isPresented: $showCreator) {
            NavigationStack { CustomWorkspaceEditor(hub: nil) }
        }
        .commandScreen()
        .navigationTitle("Workspace settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private enum Placement: String, CaseIterable {
        case visible = "Visible"
        case pinned = "Pinned"
        case hidden = "Hidden"

        var symbol: String {
            switch self {
            case .visible: "eye"
            case .pinned: "pin.fill"
            case .hidden: "eye.slash"
            }
        }
    }

    private func moduleRow(_ item: ModuleLayout.Item) -> some View {
        let placement: Placement = !item.enabled ? .hidden : item.pinned ? .pinned : .visible
        let status = HStack(spacing: 5) {
            if placement == .pinned { Image(systemName: placement.symbol).font(.caption) }
            Text(placement.rawValue)
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(placement == .pinned ? Color.command : Color.secondary)
        .fixedSize(horizontal: true, vertical: false)

        return Menu {
            Picker(item.id.title, selection: Binding(get: { placement }, set: { value in
                layout = layout.setting(item.id, enabled: value != .hidden, pinned: value == .pinned)
                store()
            })) {
                ForEach(Placement.allCases, id: \.self) { value in
                    Label(value.rawValue, systemImage: value.symbol).tag(value)
                }
            }.pickerStyle(.inline)
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: item.id.symbol)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(placement == .hidden ? Color.secondary : item.id.tint)
                    .frame(width: 26, height: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            Text(item.id.title).font(.headline).fixedSize()
                            Spacer(minLength: 0)
                            status
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.id.title).font(.headline)
                            status
                        }
                    }
                    Text(item.id.summary).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.id.title)
        .accessibilityValue(placement.rawValue)
        .accessibilityHint("Change visibility or pin this module")
        .accessibilityIdentifier("modulePlacement \(item.id.rawValue)")
    }

    private func store() {
        ModuleStore.save(layout)
        workspace.now = .now
    }

    private func deleteFolder(_ hub: CustomWorkspace) {
        workspace.discard(hub, entries: data.entries, moments: data.moments, shares: data.shares)
    }
}

struct ProjectsHome: View {
    var embedded = false
    var close: (() -> Void)?
    @Environment(\.usesVerticalToolbar) private var duo
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var search = ""
    @State private var lane: ProjectLane?

    var body: some View {
        if embedded {
            content.padding(.horizontal, 20)
        } else {
            content
                .navigationTitle(duo ? "" : "Projects")
                .searchable(text: $search, prompt: "Projects")
                .toolbar {
                    if let close {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Back to Workspace", systemImage: "chevron.backward", action: close)
                        }
                    } else if !duo {
                        ToolbarItem(placement: .topBarLeading) { filterMenu }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("New project", systemImage: "plus") { workspace.editor = .project() }
                            .accessibilityIdentifier("newProject")
                    }
                }
        }
    }

    private var content: some View {
        let visible = ProjectLane.allCases.filter { lane == nil || lane == $0 }
        return List {
            if embedded || duo {
                AdaptiveHeader {
                    Text("Projects").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                } action: { filterMenu }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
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
                                ProjectCard(project: project, spacious: embedded || duo)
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
    }

    private var filterMenu: some View {
        Menu {
            Button("All projects") { lane = nil }.accessibilityIdentifier("filterAll")
            Button("Strategic") { lane = .strategic }.accessibilityIdentifier("filterStrategic")
            Button("Active") { lane = .active }.accessibilityIdentifier("filterActive")
            Button("Paused") { lane = .paused }.accessibilityIdentifier("filterPaused")
            Button("Someday") { lane = .someday }.accessibilityIdentifier("filterSomeday")
            Button("Completed") { lane = .completed }.accessibilityIdentifier("filterCompleted")
        } label: {
            if embedded || duo {
                Label(lane?.name ?? "All", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            } else {
                Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
            }
        }
        .accessibilityIdentifier("projectFilter")
    }
}

struct ProjectCard: View {
    @Environment(\.records) private var data
    let project: Project
    var spacious = false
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
            if spacious {
                VStack(alignment: .leading, spacing: 9) {
                    Text(project.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(project.status == .active ? (project.area?.name ?? "Unassigned") : project.status.name)
                        .font(.subheadline).foregroundStyle(.secondary)
                    if measure.taskCount > 0 {
                        ProgressView(value: measure.taskProgress ?? 0).tint(project.area?.tint ?? .command)
                            .padding(.top, 4)
                    }
                    Text([measure.taskCount == 0 ? "No tasks yet" : "\(measure.doneTasks) of \(measure.taskCount) \(measure.taskCount == 1 ? "task" : "tasks")",
                          measure.milestoneCount > 0 ? "\(measure.doneMilestones) of \(measure.milestoneCount) milestones" : nil]
                        .compactMap { $0 }.joined(separator: "   ·   "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let next {
                        Label(next.title, systemImage: "arrow.right.circle")
                            .labelStyle(.titleAndIcon).font(.subheadline)
                            .accessibilityLabel("Next, \(next.title)")
                    }
                }
                .padding(.vertical, 8)
            } else {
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
    @AppStorage(WorkspacePin.key) private var pinnedID = ""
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
            if project.status == .active && project.area?.archived != true {
                let pinned = pinnedID == project.id.uuidString
                Button(pinned ? "Unpin from Workspace" : "Pin to Workspace", systemImage: pinned ? "pin.slash" : "pin") {
                    pinnedID = pinned ? "" : project.id.uuidString
                }
            }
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
                                }.tint(.secondary)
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
        Button("Park", systemImage: "parkingsign.circle") { project.status = .parked; workspace.save() }.tint(.secondary)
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

private struct SlotDraft: Identifiable {
    var id = UUID()
    var name: String
    var sets: Int
    var reps: Int
    var unit: LoadUnit
    var exerciseID: UUID?
}

struct TrainingHome: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var creating = false
    @State private var matching: ImportedWorkout?

    var body: some View {
        let imported = HealthMath.deduped(workspace.health.reading.workouts)
        let week = ActivityMath.summarize(programs: data.programs.map(\.weekdays), logged: data.workouts.map(\.start), imported: imported, interval: data.now.week)
        let _ = workspace.health.revision
        List {
            if data.programs.isEmpty && data.workouts.isEmpty && imported.isEmpty {
                ContentUnavailableView("No programs", systemImage: "dumbbell",
                                       description: Text("Add a workout you repeat. Logging it puts that hour on the plan."))
            }
            if !week.line.isEmpty {
                Section { Text(week.line).font(.footnote).foregroundStyle(.secondary) }
            }
            if !data.programs.isEmpty {
                Section("Programs") {
                    ForEach(data.programs) { program in
                        NavigationLink(program.name) { ProgramDetail(program: program) }
                    }
                }
            }
            if !data.workouts.isEmpty {
                Section("Sessions") {
                    ForEach(data.workouts.prefix(8)) { session in
                        NavigationLink(session.title) { SessionLog(session: session) }
                    }
                }
            }
            if !imported.isEmpty {
                Section("Apple Health") {
                    ForEach(imported) { workout in
                        healthRow(workout)
                    }
                }
            }
            if !data.marks.isEmpty {
                Section("Personal records") {
                    ForEach(data.marks) { mark in
                        let exercise = data.exercises.first { $0.id == mark.exerciseID }
                        LabeledContent(exercise?.name ?? "Exercise", value: "\(mark.value.formatted()) \(exercise?.unit.name ?? "")")
                    }
                }
            }
        }
        .navigationTitle("Training")
        .commandScreen()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New program", systemImage: "plus") { creating = true }
                    .accessibilityIdentifier("newProgram")
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { ProgramEditor(program: nil) }
        }
        .confirmationDialog("Match this workout?", isPresented: Binding(get: { matching != nil }, set: { if !$0 { matching = nil } }), titleVisibility: .visible) {
            if let matching {
                ForEach(candidates(matching)) { program in
                    Button("Match to \(program.name)") { workspace.health.confirm(matching, program: program.id) }
                }
                Button("Keep separate") { workspace.health.keepSeparate(matching) }
            }
        } message: {
            Text("Matching records the choice only. Sets, reps, and weight stay on workouts you log yourself.")
        }
    }

    private func healthRow(_ workout: ImportedWorkout) -> some View {
        let link = workspace.health.decision(workout, programs: data.programs)
        return VStack(alignment: .leading, spacing: 4) {
            Text(workout.title)
            Text("\(workout.start.formatted(.dateTime.month().day().hour().minute())) · \(workout.source) · \(Metrics.duration(max(1, Int(workout.end.timeIntervalSince(workout.start) / 60))))")
                .font(.footnote).foregroundStyle(.secondary)
            switch link {
            case .linked(let id):
                Text("Matched to \(data.programs.first { $0.id == id }?.name ?? "a program")").font(.footnote)
            case .planned, .choose:
                Button("Match") { matching = workout }.accessibilityIdentifier("match \(workout.id)")
            case .duplicate, .separate:
                EmptyView()
            }
        }
    }

    private func candidates(_ workout: ImportedWorkout) -> [TrainingProgram] {
        switch workspace.health.decision(workout, programs: data.programs) {
        case .planned(let id): data.programs.filter { $0.id == id }
        case .choose(let ids): data.programs.filter { ids.contains($0.id) }
        default: []
        }
    }
}

struct ProgramDetail: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    let program: TrainingProgram
    @State private var editing = false
    @State private var logged: WorkoutSession?

    var body: some View {
        List {
            if !program.goal.isEmpty {
                Text(program.goal).foregroundStyle(.secondary)
            }
            Section("Exercises") {
                if program.slots.isEmpty {
                    Text("Add exercises from Edit.").foregroundStyle(.secondary)
                }
                ForEach(program.slots) { slot in
                    let exercise = data.exercises.first { $0.id == slot.exerciseID }
                    LabeledContent(exercise?.name ?? "Exercise", value: "\(slot.sets) × \(slot.reps)")
                }
            }
            Section {
                Button("Log this workout") { logged = workspace.logWorkout(program) }
                    .accessibilityIdentifier("logWorkout")
            } footer: {
                Text("A one-hour block is added to the plan. The sets stay with this session.")
            }
        }
        .navigationTitle(program.name)
        .commandScreen()
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) { NavigationStack { ProgramEditor(program: program) } }
        .navigationDestination(isPresented: Binding(get: { logged != nil }, set: { if !$0 { logged = nil } })) {
            if let logged { SessionLog(session: logged) }
        }
    }
}

struct ProgramEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    let program: TrainingProgram?
    @State private var name: String
    @State private var goal: String
    @State private var weekdays: Int
    @State private var startMinutes: Int
    @State private var area: LifeArea?
    @State private var slots: [SlotDraft]
    @State private var loaded = false
    @State private var exerciseName = ""
    @State private var exerciseSets = 3
    @State private var exerciseReps = 8
    @State private var exerciseUnit = LoadUnit.pounds

    init(program: TrainingProgram?) {
        self.program = program
        _name = State(initialValue: program?.name ?? "")
        _goal = State(initialValue: program?.goal ?? "")
        _weekdays = State(initialValue: program?.weekdays ?? 0)
        _startMinutes = State(initialValue: program?.startMinutes ?? 18 * 60)
        _area = State(initialValue: program?.area)
        _slots = State(initialValue: [])
    }

    var body: some View {
        Form {
            TextField("Program name", text: $name).accessibilityIdentifier("programTitle")
            TextField("Goal", text: $goal)
            DatePicker("Starts", selection: Binding(get: {
                Date().day.at(startMinutes / 60, startMinutes % 60)
            }, set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                startMinutes = (parts.hour ?? 18) * 60 + (parts.minute ?? 0)
            }), displayedComponents: .hourAndMinute)
            Section("Days") {
                ForEach(0..<7, id: \.self) { bit in
                    Toggle(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][bit], isOn: Binding(get: {
                        weekdays & (1 << bit) != 0
                    }, set: { on in
                        if on { weekdays |= 1 << bit } else { weekdays &= ~(1 << bit) }
                    }))
                }
            }
            Picker("Area", selection: $area) {
                Text("None").tag(nil as LifeArea?)
                ForEach(data.activeAreas) { item in Text(item.name).tag(Optional(item)) }
            }
            Section("Exercises") {
                ForEach(slots) { slot in
                    Text("\(slot.name) · \(slot.sets) × \(slot.reps) \(slot.unit.name)")
                }
                .onDelete { slots.remove(atOffsets: $0) }
                TextField("Exercise", text: $exerciseName)
                Stepper("Sets \(exerciseSets)", value: $exerciseSets, in: 1...20)
                Stepper("Reps \(exerciseReps)", value: $exerciseReps, in: 0...200)
                Picker("Unit", selection: $exerciseUnit) {
                    ForEach(LoadUnit.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Button("Add exercise") {
                    let trimmed = exerciseName.trimmed
                    guard !trimmed.isEmpty else { return }
                    slots.append(SlotDraft(name: trimmed, sets: exerciseSets, reps: exerciseReps, unit: exerciseUnit))
                    exerciseName = ""
                }
            }
            if let program {
                Section { DeleteAction(title: "Delete program") { workspace.remove(program, close: false); dismiss() } }
            }
        }
        .navigationTitle(program == nil ? "New program" : "Edit program")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditActions(disabled: name.trimmed.isEmpty, save: save) }
        .onAppear {
            guard !loaded, let program else { return }
            loaded = true
            slots = program.slots.map { slot in
                let exercise = data.exercises.first { $0.id == slot.exerciseID }
                return SlotDraft(name: exercise?.name ?? "Exercise", sets: slot.sets, reps: slot.reps, unit: exercise?.unit ?? .pounds, exerciseID: slot.exerciseID)
            }
        }
    }

    private func save() {
        let item = program ?? TrainingProgram(name.trimmed)
        if program == nil { workspace.context.insert(item) }
        item.name = name.trimmed
        item.goal = goal.trimmed
        item.weekdays = weekdays
        item.startMinutes = startMinutes
        item.area = area
        item.slots = slots.compactMap { draft in
            let trimmed = draft.name.trimmed
            guard !trimmed.isEmpty else { return nil }
            let exercise: Exercise
            if let existing = draft.exerciseID.flatMap({ id in data.exercises.first { $0.id == id } }) {
                existing.name = trimmed
                existing.unit = draft.unit
                exercise = existing
            } else if let match = data.exercises.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                exercise = match
            } else {
                exercise = Exercise(trimmed, unit: draft.unit)
                workspace.context.insert(exercise)
            }
            return ExerciseSlot(exerciseID: exercise.id, sets: max(1, draft.sets), reps: max(0, draft.reps))
        }
        workspace.save()
        dismiss()
    }
}

struct SessionLog: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    let session: WorkoutSession
    @State private var exerciseName = ""

    var body: some View {
        let rows = data.sets.filter { $0.sessionID == session.id }
        List {
            Section {
                Text(session.start.formatted(date: .abbreviated, time: .shortened))
                    .foregroundStyle(.secondary)
                ForEach(rows) { set in
                    SetEditor(set: set, name: data.exercises.first { $0.id == set.exerciseID }?.name ?? "Exercise",
                              unit: data.exercises.first { $0.id == set.exerciseID }?.unit.name ?? "lb")
                }
            }
            Section {
                TextField("Exercise", text: $exerciseName)
                Button("Add set") {
                    let trimmed = exerciseName.trimmed
                    guard !trimmed.isEmpty else { return }
                    let exercise = data.exercises.first { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame } ?? Exercise(trimmed)
                    if exercise.modelContext == nil { workspace.context.insert(exercise) }
                    workspace.context.insert(WorkoutSet(sessionID: session.id, exerciseID: exercise.id, reps: 8))
                    exerciseName = ""
                    workspace.save()
                }
                Button("Finish") {
                    session.end = .now
                    workspace.save()
                    dismiss()
                }
            }
        }
        .navigationTitle(session.title)
        .commandScreen()
    }
}

private struct SetEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Bindable var set: WorkoutSet
    let name: String
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.subheadline.weight(.semibold))
            HStack {
                TextField(unit, value: $set.weight, format: .number)
                    .keyboardType(.decimalPad)
                    .frame(maxWidth: 72)
                Stepper("\(set.reps)", value: $set.reps, in: 0...300)
                Toggle("Done", isOn: $set.completed).labelsHidden()
                    .accessibilityLabel("Done \(name)")
            }
            .font(.subheadline)
        }
        .onChange(of: set.completed) {
            TrainingPlan.noteRecord(set, among: data.marks, in: workspace.context)
            workspace.save()
        }
    }
}

struct SermonStudio: View {
    @Environment(\.records) private var data
    @State private var creating = false

    var body: some View {
        List {
            if data.sermons.isEmpty {
                ContentUnavailableView("No sermons", systemImage: "book.closed",
                                       description: Text("Start with an idea. Scripture, outline, and the manuscript stay on this phone."))
            }
            ForEach(SermonStage.allCases, id: \.self) { stage in
                let rows = data.sermons.filter { $0.stage == stage }
                if !rows.isEmpty {
                    Section(stage.name) {
                        ForEach(rows) { sermon in
                            NavigationLink(sermon.title) { SermonDetail(sermon: sermon) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Sermon Studio")
        .commandScreen()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New sermon", systemImage: "plus") { creating = true }
                    .accessibilityIdentifier("newSermon")
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { SermonDraft() }
        }
    }
}

private struct SermonDraft: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var scripture = ""
    @State private var area: LifeArea?

    var body: some View {
        Form {
            TextField("Title", text: $title).accessibilityIdentifier("sermonTitle")
            TextField("Scripture", text: $scripture)
            Picker("Area", selection: $area) {
                Text("None").tag(nil as LifeArea?)
                ForEach(data.activeAreas) { item in Text(item.name).tag(Optional(item)) }
            }
        }
        .navigationTitle("New sermon")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditActions(disabled: title.trimmed.isEmpty, save: save) }
    }

    private func save() {
        let sermon = Sermon(title.trimmed, area: area)
        sermon.scripture = scripture.trimmed
        workspace.context.insert(sermon)
        workspace.save()
        dismiss()
    }
}

struct SermonDetail: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    let sermon: Sermon
    @State private var reference = ""
    @State private var scriptureNote = ""
    @State private var heading = ""
    @State private var sectionBody = ""
    @State private var researchText = ""

    var body: some View {
        let scriptures = data.scriptures.filter { $0.sermonID == sermon.id }
        let sections = data.outlines.filter { $0.sermonID == sermon.id }.sorted { $0.order < $1.order }
        let notes = data.research.filter { $0.sermonID == sermon.id }
        let tasks = data.tasks.filter { sermon.taskIDs.contains($0.id) }
        List {
            Section {
                TextField("Title", text: Binding(get: { sermon.title }, set: { sermon.title = $0 }))
                TextField("Scripture", text: Binding(get: { sermon.scripture }, set: { sermon.scripture = $0 }))
                Picker("Stage", selection: Binding(get: { sermon.stage }, set: { sermon.stage = $0 })) {
                    ForEach(SermonStage.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Area", selection: Binding(get: { sermon.area }, set: { sermon.area = $0 })) {
                    Text("None").tag(nil as LifeArea?)
                    ForEach(data.activeAreas) { item in Text(item.name).tag(Optional(item)) }
                }
            }
            Section("Scripture") {
                ForEach(scriptures) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.reference)
                        if !item.note.isEmpty { Text(item.note).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .onDelete { offsets in
                    offsets.map { scriptures[$0] }.forEach(workspace.context.delete)
                    workspace.save()
                }
                TextField("Reference", text: $reference)
                TextField("Note", text: $scriptureNote)
                Button("Add scripture") {
                    let text = reference.trimmed
                    guard !text.isEmpty else { return }
                    workspace.context.insert(ScriptureReference(sermonID: sermon.id, reference: text, note: scriptureNote.trimmed))
                    reference = ""
                    scriptureNote = ""
                    workspace.save()
                }
                .disabled(reference.trimmed.isEmpty)
            }
            Section("Outline") {
                ForEach(sections) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.heading).font(.subheadline.weight(.semibold))
                        if !item.body.isEmpty { Text(item.body).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                TextField("Heading", text: $heading)
                TextField("Notes", text: $sectionBody, axis: .vertical)
                Button("Add section") {
                    let text = heading.trimmed
                    guard !text.isEmpty else { return }
                    workspace.context.insert(OutlineSection(sermonID: sermon.id, order: sections.count, heading: text, body: sectionBody.trimmed))
                    heading = ""
                    sectionBody = ""
                    workspace.save()
                }
                .disabled(heading.trimmed.isEmpty)
            }
            Section("Research") {
                ForEach(notes) { item in Text(item.text) }
                TextField("Note", text: $researchText, axis: .vertical)
                Button("Add note") {
                    let text = researchText.trimmed
                    guard !text.isEmpty else { return }
                    workspace.context.insert(ResearchNote(sermonID: sermon.id, text: text))
                    researchText = ""
                    workspace.save()
                }
                .disabled(researchText.trimmed.isEmpty)
            }
            Section("Manuscript") {
                TextField("Manuscript", text: Binding(get: { sermon.manuscript }, set: { sermon.manuscript = $0 }), axis: .vertical)
                    .lineLimit(6...16)
            }
            Section("Preparation") {
                ForEach(tasks) { task in TaskRow(task: task) }
                Button("Add preparation task") { workspace.addPreparationTask(to: sermon) }
            }
            SermonDeliveryEditor(sermon: sermon)
            Section { DeleteAction(title: "Delete sermon") { workspace.deleteSermon(sermon, in: data); dismiss() } }
        }
        .navigationTitle(sermon.title)
        .commandScreen()
        .onDisappear { workspace.save() }
    }
}

private struct SermonDeliveryEditor: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    let sermon: Sermon

    var body: some View {
        let deliveries = data.deliveries.filter { $0.sermonID == sermon.id }
        Section {
            if deliveries.isEmpty {
                Button("Schedule a delivery") {
                    workspace.context.insert(SermonDelivery(sermonID: sermon.id, date: Date().day.days(1).at(10, 0)))
                    workspace.save()
                }
            }
            ForEach(deliveries) { delivery in
                DeliveryFields(delivery: delivery, sermon: sermon)
            }
        } header: {
            Text("Delivery")
        } footer: {
            Text("The recording stays a name or a link on this phone. Limiqo does not upload it.")
        }
    }
}

private struct DeliveryFields: View {
    @Environment(Workspace.self) private var workspace
    let delivery: SermonDelivery
    let sermon: Sermon

    var body: some View {
        DatePicker("When", selection: Binding(get: { delivery.date }, set: { delivery.date = $0 }))
        TextField("Place", text: Binding(get: { delivery.place }, set: { delivery.place = $0 }))
        TextField("Recording link or file name", text: Binding(get: { delivery.recording }, set: { delivery.recording = $0 }))
        Button(delivery.blockID == nil ? "Place on the plan" : "On the plan") {
            guard delivery.blockID == nil else { return }
            workspace.placeOnPlan(sermon, delivery: delivery)
        }
        .disabled(delivery.blockID != nil)
    }
}

struct NotesHome: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var search = ""
    @State private var creating = false

    var body: some View {
        let notes = data.inbox.filter { item in
            !item.archived && (item.kind == .note || item.kind == .idea)
                && (search.isEmpty || item.text.localizedCaseInsensitiveContains(search))
        }
        List {
            if notes.isEmpty {
                ContentUnavailableView("No notes yet", systemImage: "lightbulb",
                                       description: Text("Notes and ideas you capture show up here. File one when you know what it should become."))
            }
            ForEach(notes) { item in
                Button { workspace.editor = .inbox(item) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.text).font(.body.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                        Text(item.kind.name).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Organize")
                .swipeActions {
                    Button("Delete", role: .destructive) { workspace.remove(item) }
                }
            }
        }
        .commandScreen()
        .navigationTitle("Notes & Ideas")
        .searchable(text: $search, prompt: "Notes and ideas")
        .toolbar {
            Button("New note", systemImage: "plus") { creating = true }
                .accessibilityIdentifier("newNote")
        }
        .sheet(isPresented: $creating) {
            NavigationStack { NoteDraft() }
        }
    }
}

private struct NoteDraft: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        Form {
            TextField("What's on your mind?", text: $text, axis: .vertical)
                .lineLimit(2...8)
                .accessibilityIdentifier("noteText")
        }
        .navigationTitle("New note")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditActions(disabled: text.trimmed.isEmpty, save: save) }
    }

    private func save() {
        workspace.context.insert(InboxItem(text.trimmed, kind: .note))
        workspace.save()
        dismiss()
    }
}

struct CustomWorkspaceHome: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    let hub: CustomWorkspace
    @State private var editing = false
    @State private var creating = false

    var body: some View {
        let rows = data.entries.filter { $0.workspaceID == hub.id }
        List {
            if rows.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: hub.symbol,
                                       description: Text(fieldLine))
            }
            ForEach(rows) { entry in
                NavigationLink {
                    CustomEntryEditor(hub: hub, entry: entry)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title).font(.body.weight(.medium))
                        if let detail = preview(entry) {
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                .accessibilityIdentifier("openEntry \(entry.title)")
            }
            .onDelete { offsets in
                for index in offsets { workspace.discard(rows[index], moments: data.moments) }
            }
        }
        .commandScreen()
        .navigationTitle(hub.name)
        .toolbar {
            Button("Edit folder", systemImage: "slider.horizontal.3") { editing = true }
                .accessibilityIdentifier("editWorkspace")
            Button("New entry", systemImage: "plus") { creating = true }
                .accessibilityIdentifier("newEntry")
        }
        .sheet(isPresented: $editing) {
            NavigationStack { CustomWorkspaceEditor(hub: hub) }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { CustomEntryEditor(hub: hub, entry: nil) }
        }
    }

    private var fieldLine: String {
        let names = (["Title"] + hub.fields.map(\.name)).joined(separator: ", ")
        return "Each entry uses \(names)."
    }

    private func preview(_ entry: CustomEntry) -> String? {
        let parts = hub.fields.compactMap { field -> String? in
            let text = entry.values.first { $0.field == field.id }?.text.trimmed ?? ""
            return text.isEmpty ? nil : text
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct CustomWorkspaceEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    let hub: CustomWorkspace?
    var initialName = ""
    @State private var name = ""
    @State private var symbol = "square.grid.2x2.fill"
    @State private var colorIndex = 1
    @State private var fields: [CustomField] = []
    @State private var showsOnToday = false
    @State private var loaded = false
    private let symbols = ["square.grid.2x2.fill", "folder.fill", "book.closed.fill", "lightbulb.fill", "heart.fill", "star.fill", "pencil", "house.fill", "music.note", "figure.run"]

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name).accessibilityIdentifier("workspaceName")
                Toggle("Show on Today", isOn: $showsOnToday).accessibilityIdentifier("showOnToday")
            } footer: {
                Text("Every entry has a title. Add the other fields you want, such as Scripture. Today includes this folder only when Show on Today is on.")
            }
            Section("Icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(symbols, id: \.self) { item in
                        Button { symbol = item } label: {
                            Image(systemName: item)
                                .font(.body.weight(.semibold))
                                .frame(width: 40, height: 40)
                                .foregroundStyle(symbol == item ? Color.white : Color.palette[colorIndex % Color.palette.count])
                                .background(symbol == item ? Color.palette[colorIndex % Color.palette.count] : Color.palette[colorIndex % Color.palette.count].opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Color") {
                HStack(spacing: 10) {
                    ForEach(Color.palette.indices, id: \.self) { index in
                        Button { colorIndex = index } label: {
                            Circle().fill(Color.palette[index]).frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(Color.primary, lineWidth: colorIndex == index ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Color \(index + 1)")
                    }
                }
            }
            Section {
                ForEach($fields) { $field in
                    HStack {
                        TextField("Field name", text: $field.name)
                            .accessibilityIdentifier("fieldName \(fields.firstIndex(where: { $0.id == field.id }) ?? 0)")
                        Picker("Kind", selection: $field.kind) {
                            ForEach(CustomFieldKind.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                    }
                }
                .onDelete { fields.remove(atOffsets: $0) }
                Button("Add field", systemImage: "plus") { fields.append(CustomField(name: "")) }
                    .accessibilityIdentifier("addWorkspaceField")
            } header: { Text("Fields") }
            if hub != nil {
                Section {
                    DeleteAction(title: "Delete workspace") {
                        if let hub { delete(hub) }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(hub == nil ? "New workspace" : "Edit workspace")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditActions(disabled: name.trimmed.isEmpty, save: save) }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let hub else { name = initialName; return }
            name = hub.name
            symbol = hub.symbol
            colorIndex = hub.colorIndex
            fields = hub.fields
            showsOnToday = data.shares.contains { $0.workspaceID == hub.id && $0.showsOnToday }
        }
    }

    private func save() {
        let kept = fields.filter { !$0.name.trimmed.isEmpty }
        let saved: CustomWorkspace
        if let hub {
            hub.name = name.trimmed
            hub.symbol = symbol
            hub.colorIndex = colorIndex
            hub.fields = kept
            saved = hub
        } else {
            saved = CustomWorkspace(name.trimmed, symbol: symbol, colorIndex: colorIndex, fields: kept)
            workspace.context.insert(saved)
        }
        let rows = data.shares.filter { $0.workspaceID == saved.id }
        if rows.isEmpty {
            if showsOnToday { workspace.context.insert(FolderShare(workspaceID: saved.id, showsOnToday: true)) }
        } else {
            for row in rows { row.showsOnToday = showsOnToday }
        }
        workspace.save()
        dismiss()
    }

    private func delete(_ hub: CustomWorkspace) {
        workspace.discard(hub, entries: data.entries, moments: data.moments, shares: data.shares)
    }
}

struct CustomEntryEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    let hub: CustomWorkspace
    let entry: CustomEntry?
    @State private var title = ""
    @State private var values: [CustomValue] = []
    @State private var hasDue = false
    @State private var dueDate = Date()
    @State private var hasPlanned = false
    @State private var plannedDate = Date()
    @State private var notify = false
    @State private var pinned = false
    @State private var loaded = false

    var body: some View {
        Form {
            TextField("Title", text: $title).accessibilityIdentifier("entryTitle")
            Section {
                Toggle("Due date", isOn: $hasDue).accessibilityIdentifier("entryDue")
                if hasDue { DatePicker("Due", selection: $dueDate).accessibilityIdentifier("entryDueWhen") }
                Toggle("Scheduled time", isOn: $hasPlanned).accessibilityIdentifier("entryPlanned")
                if hasPlanned { DatePicker("Scheduled", selection: $plannedDate).accessibilityIdentifier("entryPlannedWhen") }
                Toggle("Remind me", isOn: $notify)
                    .disabled(!hasDue && !hasPlanned)
                    .accessibilityIdentifier("entryReminder")
                Toggle("Pin", isOn: $pinned).accessibilityIdentifier("entryPin")
            } footer: {
                Text("The entry stays in this folder. Today shows it when this folder is included and the entry is due, scheduled, or pinned.")
            }
            ForEach(hub.fields) { field in
                fieldControl(field)
            }
            if entry != nil {
                Section {
                    Button("Delete", role: .destructive) {
                        if let entry { workspace.discard(entry, moments: data.moments) }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(entry == nil ? "New entry" : "Edit entry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditActions(disabled: title.trimmed.isEmpty, save: save) }
        .onChange(of: hasDue) { _, _ in if !hasDue && !hasPlanned { notify = false } }
        .onChange(of: hasPlanned) { _, _ in if !hasPlanned && !hasDue { notify = false } }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let entry else { return }
            title = entry.title
            values = entry.values
            if let moment = data.moments.first(where: { $0.entryID == entry.id }) {
                if let due = moment.due { hasDue = true; dueDate = due }
                if let planned = moment.planned { hasPlanned = true; plannedDate = planned }
                notify = moment.notify
                pinned = moment.pinned
            }
        }
    }

    @ViewBuilder private func fieldControl(_ field: CustomField) -> some View {
        switch field.kind {
        case .text:
            TextField(field.name, text: text(for: field)).accessibilityIdentifier("entryField \(field.name)")
        case .note:
            TextField(field.name, text: text(for: field), axis: .vertical).lineLimit(2...6)
                .accessibilityIdentifier("entryField \(field.name)")
        case .number:
            TextField(field.name, text: text(for: field)).keyboardType(.decimalPad)
                .accessibilityIdentifier("entryField \(field.name)")
        case .date:
            DatePicker(field.name, selection: date(for: field), displayedComponents: .date)
                .accessibilityIdentifier("entryField \(field.name)")
        }
    }

    private func text(for field: CustomField) -> Binding<String> {
        Binding {
            values.first { $0.field == field.id }?.text ?? ""
        } set: { new in
            if let index = values.firstIndex(where: { $0.field == field.id }) { values[index].text = new }
            else { values.append(CustomValue(field: field.id, text: new)) }
        }
    }

    private func date(for field: CustomField) -> Binding<Date> {
        Binding {
            let raw = values.first { $0.field == field.id }?.text ?? ""
            return ISO8601DateFormatter().date(from: raw) ?? Date()
        } set: { new in
            let text = ISO8601DateFormatter().string(from: new)
            if let index = values.firstIndex(where: { $0.field == field.id }) { values[index].text = text }
            else { values.append(CustomValue(field: field.id, text: text)) }
        }
    }

    private func save() {
        let saved: CustomEntry
        if let entry {
            entry.title = title.trimmed
            entry.values = values
            saved = entry
        } else {
            saved = CustomEntry(workspaceID: hub.id, title: title.trimmed, values: values)
            workspace.context.insert(saved)
        }
        let existing = data.moments.filter { $0.entryID == saved.id }
        let keep = hasDue || hasPlanned || pinned
        if !keep {
            existing.forEach { workspace.context.delete($0) }
        } else {
            let moment = existing.first ?? EntryMomentRecord(entryID: saved.id)
            if existing.isEmpty { workspace.context.insert(moment) }
            for extra in existing.dropFirst() { workspace.context.delete(extra) }
            moment.due = hasDue ? dueDate : nil
            moment.planned = hasPlanned ? plannedDate : nil
            moment.notify = notify && (hasDue || hasPlanned)
            moment.pinned = pinned
        }
        workspace.save()
        dismiss()
    }
}
