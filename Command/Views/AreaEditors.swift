import SwiftUI

struct AreaEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let area: LifeArea?
    @State private var name: String
    @State private var symbol: String
    @State private var color: Int
    @State private var notes: String
    @State private var resources: String
    @State private var role: WorkRole
    private var tint: Color { Color.palette[color % Color.palette.count] }
    private let symbols = FirstRun.defaults.map(\.1) + ["star.fill", "house.fill", "music.note", "globe",
        "graduationcap.fill", "figure.run", "leaf.fill", "camera.fill", "lightbulb.fill", "hammer.fill",
        "airplane", "cross.fill", "fork.knife", "banknote.fill", "laptopcomputer", "person.2.fill"]

    init(area: LifeArea?) {
        self.area = area
        _name = State(initialValue: area?.name ?? "")
        _symbol = State(initialValue: area?.symbol ?? "star.fill")
        _color = State(initialValue: area?.colorIndex ?? 1)
        _notes = State(initialValue: area?.notes ?? "")
        _resources = State(initialValue: area?.resources ?? "")
        _role = State(initialValue: area?.role ?? .ongoing)
    }

    var body: some View {
        Form {
            HStack {
                Image(systemName: symbol).foregroundStyle(tint)
                TextField("Area name", text: $name).accessibilityIdentifier("areaName")
            }
            Section("Color") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                    ForEach(Color.palette.indices, id: \.self) { index in
                        Button { color = index } label: {
                            Circle().fill(Color.palette[index]).frame(width: 32, height: 32)
                                .overlay { if color == index { Image(systemName: "checkmark").foregroundStyle(.white).bold() } }
                                .frame(width: 44, height: 44)
                        }.buttonStyle(.plain)
                            .accessibilityLabel(["Purple", "Blue", "Indigo", "Orange", "Green", "Pink", "Teal", "Cyan"][index])
                            .accessibilityAddTraits(color == index ? .isSelected : [])
                    }
                }
            }
            Section("Icon") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                    ForEach(symbols, id: \.self) { icon in
                        Button { symbol = icon } label: {
                            Image(systemName: icon).frame(width: 44, height: 44)
                                .background(symbol == icon ? tint.opacity(0.16) : .clear, in: Circle())
                                .foregroundStyle(symbol == icon ? tint : .secondary)
                        }.buttonStyle(.plain).accessibilityAddTraits(symbol == icon ? .isSelected : [])
                    }
                }
            }
            Section("Notes") { TextField("Area notes", text: $notes, axis: .vertical).lineLimit(3...12) }
            Section("Resources") { TextField("Links, references, materials", text: $resources, axis: .vertical).lineLimit(2...8) }
            Section("Designation") {
                Picker("Role", selection: $role) { ForEach(WorkRole.allCases, id: \.self) { Text($0.name) } }
            }
        }
        .navigationTitle(area == nil ? "New area" : "Edit area").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditActions(disabled: name.trimmed.isEmpty) {
                let item = area ?? LifeArea(name.trimmed, symbol, color, position: data.areas.count)
                if area == nil { workspace.context.insert(item) }
                item.name = name.trimmed
                item.colorIndex = color
                item.symbol = symbol
                item.notes = notes
                item.resources = resources
                item.role = role
                workspace.save(close: true)
            }
        }
    }
}

struct ProjectEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let project: Project?
    let inbox: InboxItem?
    @State private var area: LifeArea?
    @State private var title: String
    @State private var notes: String
    @State private var status: ProjectStatus
    @State private var choice: RoleChoice
    @State private var resources: String
    @State private var steps: [StepItem]
    @State private var draft = ""
    @State private var details: ProjectDetails
    @State private var template: ProjectTemplate?
    @State private var templateTasks: [StepItem] = []
    @State private var preparedArea = false

    private enum RoleChoice: Hashable {
        case inherit
        case set(WorkRole)
    }

    init(project: Project?, area: LifeArea?, inbox: InboxItem?, status: ProjectStatus, suggestion: String = "") {
        _details = State(initialValue: project?.details ?? ProjectDetails())
        self.project = project
        self.inbox = inbox
        _area = State(initialValue: project?.area ?? area)
        _title = State(initialValue: project?.title ?? inbox?.text ?? suggestion)
        _notes = State(initialValue: project?.notes ?? "")
        _resources = State(initialValue: project?.resources ?? "")
        _status = State(initialValue: project?.status ?? status)
        _choice = State(initialValue: project?.inheritsRole == false && project != nil ? .set(project?.role ?? .ongoing) : .inherit)
        _steps = State(initialValue: project?.milestones ?? [])
    }

    var body: some View {
        Form {
            Section {
                TextField("Project title", text: $title).accessibilityIdentifier("projectTitle")
                TextField("Notes", text: $notes, axis: .vertical)
                TextField("Resources", text: $resources, axis: .vertical)
                Picker("Area", selection: $area) {
                    Text("Unassigned").tag(nil as LifeArea?)
                    ForEach(data.areas.filter { !$0.archived || $0 == area }) { Text($0.name).tag(Optional($0)) }
                }
                .accessibilityIdentifier("projectArea")
                Picker("Status", selection: $status) { ForEach(ProjectStatus.allCases, id: \.self) { Text($0.name) } }
                Picker("Designation", selection: $choice) {
                    Text("Same as area").tag(RoleChoice.inherit)
                    ForEach(WorkRole.allCases, id: \.self) { Text($0.name).tag(RoleChoice.set($0)) }
                }
            } footer: {
                if status != .active { Text("Only active projects contribute tasks to Today.") }
                else if area == nil || area?.archived == true { Text("Choose an active area for this project.") }
                else if let project, area != project.area { Text("Moving this project moves its tasks and clears their previous goal links.") }
                else if case .inherit = choice { Text("Same as area uses \(area?.role.name ?? "the area designation"). Choose a designation here when this project should differ.") }
            }
            ProjectOptions(details: $details, template: $template, creating: project == nil, milestones: $steps, templateTasks: $templateTasks)
            ChecklistEditor(title: "Milestone", items: $steps, draft: $draft)
            if let project {
                if !project.tasks.isEmpty {
                    Section("Linked tasks") {
                        ForEach(project.tasks) { task in
                            Label(task.title, systemImage: task.completed == nil ? "circle" : "checkmark.circle.fill")
                        }
                    }
                }
                Section {
                    DeleteAction(title: "Delete project", detail: "Tasks are kept and become independent commitments.") {
                        workspace.remove(project, close: true)
                    }
                }
            }
        }.navigationTitle(project == nil ? "New project" : "Edit project")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !preparedArea else { return }
                preparedArea = true
                if project == nil && area == nil && status == .active {
                    area = data.activeAreas.sorted { $0.position < $1.position }.first
                }
            }
            .toolbar {
                EditActions(disabled: details.invalid || title.trimmed.isEmpty || (status == .active && area?.archived != false)) {
                    let item = project ?? Project(title.trimmed)
                    if project == nil { workspace.context.insert(item) }
                    item.title = title.trimmed
                    item.notes = notes
                    item.resources = resources
                    item.area = area
                    item.status = status
                    switch choice {
                    case .inherit: item.inheritsRole = true
                    case let .set(role):
                        item.inheritsRole = false
                        item.role = role
                    }
                    item.milestones = steps.appendingDraft(draft)
                    details.updated = Date()
                    item.details = details
                    if project == nil {
                        for row in templateTasks where !row.title.trimmed.isEmpty {
                            let task = TaskItem(row.title.trimmed, area: area)
                            task.project = item
                            workspace.context.insert(task)
                        }
                    }
                    for task in item.tasks where task.area != area {
                        task.area = area
                        task.goal = nil
                    }
                    if let inbox { workspace.context.delete(inbox) }
                    workspace.save(close: true)
                }
            }
    }
}

struct GoalEditor: View {
    @Environment(Workspace.self) private var workspace
    let area: LifeArea
    let goal: Goal?
    @State private var title: String
    @State private var unit: String
    @State private var current: Double?
    @State private var target: Double?
    @State private var pinned: Bool

    init(goal: Goal?, area: LifeArea) {
        self.goal = goal
        self.area = area
        _title = State(initialValue: goal?.title ?? "")
        _unit = State(initialValue: goal?.unit ?? "%")
        _current = State(initialValue: goal?.current ?? 0)
        _target = State(initialValue: goal?.target ?? 100)
        _pinned = State(initialValue: goal?.pinned ?? false)
    }

    var body: some View {
        Form {
            TextField("Goal title", text: $title)
            Section("Progress") {
                LabeledContent("Current") { TextField("0", value: $current, format: .number).keyboardType(.decimalPad) }
                LabeledContent("Target") { TextField("100", value: $target, format: .number).keyboardType(.decimalPad) }
                LabeledContent("Unit") { TextField("e.g. km", text: $unit) }
                ProgressView(value: Metrics.fraction(current ?? 0, target ?? 0)).tint(area.tint)
                Toggle("Pin to Today", isOn: $pinned)
            }.multilineTextAlignment(.trailing)
            if let goal {
                Section {
                    DeleteAction(title: "Delete goal", detail: "Linked tasks will be kept.") {
                        workspace.remove(goal, close: true)
                    }
                }
            }
        }
        .navigationTitle(goal == nil ? "New goal" : "Update goal").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditActions(disabled: title.trimmed.isEmpty || (current ?? -1) < 0 || (target ?? 0) <= 0) {
                guard let current, let target else { return }
                let item = goal ?? Goal(title.trimmed, area: area)
                if goal == nil { workspace.context.insert(item) }
                item.title = title.trimmed
                item.unit = unit.trimmed
                item.current = current
                item.target = target
                item.pinned = pinned
                workspace.save(close: true)
            }
        }
    }
}
