import SwiftUI

struct TaskEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let task: TaskItem?
    let inbox: InboxItem?
    @State private var title: String
    @State private var notes: String
    @State private var area: LifeArea?
    @State private var project: Project?
    @State private var goal: Goal?
    @State private var priority: Priority
    @State private var minutes: Int
    @State private var scheduled: Bool
    @State private var date: Date
    @State private var cadence: Cadence
    @State private var notify: Bool
    @State private var steps: [StepItem]
    @State private var draft = ""
    @State private var hasPlan: Bool
    @State private var planned: Date
    @State private var showSchedule: Bool
    @State private var showDetails: Bool
    @FocusState private var typing: Bool

    init(task: TaskItem?, area: LifeArea?, project: Project?, inbox: InboxItem?, date: Date?) {
        self.task = task
        self.inbox = inbox
        _title = State(initialValue: task?.title ?? inbox?.text ?? "")
        _notes = State(initialValue: task?.notes ?? "")
        _area = State(initialValue: task?.area ?? area)
        _project = State(initialValue: task?.project ?? project)
        _goal = State(initialValue: task?.goal)
        _priority = State(initialValue: task?.priority ?? .normal)
        _minutes = State(initialValue: task?.minutes ?? 30)
        _scheduled = State(initialValue: task?.due != nil || date != nil)
        _date = State(initialValue: task?.due ?? date ?? Date.now.addingTimeInterval(3600))
        _cadence = State(initialValue: task?.cadence ?? .never)
        _notify = State(initialValue: task?.notify ?? (inbox != nil && date != nil))
        _steps = State(initialValue: task?.steps ?? [])
        _hasPlan = State(initialValue: task?.planned != nil)
        _planned = State(initialValue: task?.planned ?? date ?? Date.now.day.at(9))
        _showSchedule = State(initialValue: task?.due != nil || task?.planned != nil || date != nil)
        _showDetails = State(initialValue: !(task?.notes ?? "").isEmpty || task?.project != nil || !(task?.steps ?? []).isEmpty)
    }

    var body: some View {
        Form {
            Section {
                TextField("Task title", text: $title, axis: .vertical)
                    .accessibilityIdentifier("taskTitle").font(.headline).focused($typing)
            } footer: { Text("Only the title is required. A deadline is when it must be finished. A planned start is when you intend to do it.") }
            DisclosureGroup("Schedule", isExpanded: $showSchedule) {
                Toggle("Planned start", isOn: $hasPlan)
                if hasPlan { DatePicker("Starts", selection: $planned) }
                Toggle("Deadline", isOn: $scheduled)
                if scheduled {
                    DatePicker("Due", selection: $date)
                    Picker("Repeat", selection: $cadence) {
                        ForEach(Cadence.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                    }
                    Toggle("Remind at deadline", isOn: $notify)
                        .onChange(of: notify, initial: true) {
                            if notify && workspace.reminders.status == .notDetermined {
                                Task { await workspace.reminders.authorize() }
                            }
                        }
                    if notify && workspace.reminders.status == .denied { PermissionLink("Notifications") }
                    if date < data.now { Text("This deadline has passed.").font(.footnote).foregroundStyle(.orange) }
                }
                Stepper("Estimate · \(Metrics.duration(minutes))", value: $minutes, in: 5...720, step: 5)
                Picker("Priority", selection: $priority) {
                    ForEach(Priority.allCases, id: \.self) { Text($0.name) }
                }
            }
            DisclosureGroup("Details", isExpanded: $showDetails) {
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...8)
                Picker("Area", selection: $area) {
                    Text("None").tag(nil as LifeArea?)
                    ForEach(data.areas.filter { !$0.archived || $0 == area }) { item in
                        Label(item.name, systemImage: item.symbol).tag(Optional(item))
                    }
                }.onChange(of: area?.id) { previous, next in
                    guard let previous, previous != next else { return }
                    project = nil
                    goal = nil
                }
                let projects = data.projects.filter { $0.area == area && (!$0.parked || $0 == project) }
                Picker("Project", selection: $project) {
                    Text("None").tag(nil as Project?)
                    ForEach(projects) { Text($0.title).tag(Optional($0)) }
                }
                let goals = data.goals.filter { $0.area == area }
                if !goals.isEmpty {
                    Picker("Strategic goal", selection: $goal) {
                        Text("None").tag(nil as Goal?)
                        ForEach(goals) { Text($0.title).tag(Optional($0)) }
                    }
                }
                LabeledContent("Classification", value: classification)
                ChecklistEditor(title: "Subtask", items: $steps, draft: $draft)
            }
            if let task {
                Section {
                    DeleteAction(title: "Delete task") { workspace.remove(task, close: true) }
                }
            }
        }
        .navigationTitle(task == nil ? "New task" : "Edit task")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditActions(disabled: title.trimmed.isEmpty, save: save) }
        .onAppear { typing = task == nil && title.isEmpty }
    }

    private var classification: String {
        if let project {
            return project.inheritsRole ? "\(project.effectiveRole.name) · area" : project.effectiveRole.name
        }
        return area?.role.name ?? "Set by its area or project"
    }

    private func save() {
        let item = task ?? TaskItem(title.trimmed)
        if task == nil { workspace.context.insert(item) }
        item.title = title.trimmed
        item.notes = notes
        item.area = area
        item.project = project
        item.goal = goal
        item.priority = priority
        item.minutes = minutes
        item.due = scheduled ? date : nil
        item.planned = hasPlan ? planned : nil
        item.cadence = scheduled ? cadence : .never
        item.notify = scheduled && notify
        item.steps = steps.appendingDraft(draft)
        if let inbox { workspace.context.delete(inbox) }
        workspace.save(close: true)
    }
}

struct CaptureView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @State private var text = ""
    @State private var kind = CaptureKind.idea
    @State private var showArchived = false
    @FocusState private var focused: Bool
    var body: some View {
        let archived = data.inbox.filter(\.archived)
        List {
            Section {
                TextField(prompt, text: $text, axis: .vertical)
                    .lineLimit(1...6).focused($focused)
                    .accessibilityIdentifier("captureText")
                    .accessibilityHint("Type or dictate. Nothing else is required.")
                HStack {
                    Menu(kind.name) {
                        ForEach(CaptureKind.allCases, id: \.self) { item in
                            Button(item.name) { kind = item }
                        }
                    }
                    Spacer()
                    Button("Capture", systemImage: "arrow.up.circle.fill", action: capture)
                        .labelStyle(.titleAndIcon).buttonStyle(.borderless).disabled(text.trimmed.isEmpty)
                        .accessibilityIdentifier("captureSend")
                }
            } footer: {
                Text("Save now. Area, project, and deadline can be chosen when you organize the inbox.")
            }
            Section {
                if data.openInbox.isEmpty {
                    ContentUnavailableView("Inbox clear", systemImage: "tray", description: Text("Capture a task, idea, note, or reminder. Decide what to do with it later."))
                }
                ForEach(data.openInbox) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(item.text, systemImage: item.kind.symbol)
                            Text([item.kind.name, item.area?.name].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Organize", systemImage: "ellipsis.circle") { workspace.editor = .inbox(item) }
                            .labelStyle(.iconOnly).font(.title3).buttonStyle(.borderless)
                    }.padding(.vertical, 5)
                }.onDelete { indices in
                    for index in indices { workspace.context.delete(data.openInbox[index]) }
                    workspace.save()
                }
            } header: { Text("Inbox · \(data.openInbox.count)") }
            if !archived.isEmpty {
                DisclosureGroup("Archived · \(archived.count)", isExpanded: $showArchived) {
                    ForEach(archived) { item in
                        HStack {
                            Text(item.text).foregroundStyle(.secondary)
                            Spacer()
                            Button("Restore") { item.archived = false; workspace.save() }
                        }
                    }
                }
            }
        }
        .commandScreen()
        .navigationTitle("Capture")
        .toolbar { Button("New task", systemImage: "plus") { workspace.editor = .task() } }
        .onAppear { focused = true }
    }

    private var prompt: String {
        switch kind {
        case .task: "Task to do"
        case .idea: "Idea to hold"
        case .note: "Note to keep"
        case .reminder: "Reminder"
        }
    }

    private func capture() {
        let item = InboxItem(text.trimmed, kind: kind)
        workspace.context.insert(item)
        if workspace.save() {
            text = ""
            workspace.feedback += 1
            focused = true
        }
    }
}

struct InboxOrganizer: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    let item: InboxItem
    @State private var kind: CaptureKind
    @State private var area: LifeArea?
    @State private var scheduled: Bool
    @State private var date: Date
    @State private var sermon: Sermon?

    init(item: InboxItem) {
        self.item = item
        _kind = State(initialValue: item.kind)
        _area = State(initialValue: item.area)
        _scheduled = State(initialValue: item.kind == .reminder)
        _date = State(initialValue: Date.now.addingTimeInterval(3600))
    }

    var body: some View {
        Form {
            Section { Text(item.text).font(.body) }
            Picker("Type", selection: $kind) { ForEach(CaptureKind.allCases, id: \.self) { Text($0.name) } }
            Picker("Area", selection: $area) {
                Text("None").tag(nil as LifeArea?)
                ForEach(data.activeAreas) { Text($0.name).tag(Optional($0)) }
            }
            Toggle("Schedule", isOn: $scheduled)
            if scheduled { DatePicker("When", selection: $date) }
            Section {
                Button("Keep in inbox", action: keep)
                Button("Convert to task") { workspace.file(item, as: InboxRouting.task(from: item, area: area, due: scheduled ? date : nil, notify: false)) }
                Button("Convert to reminder") { workspace.file(item, as: InboxRouting.task(from: item, area: area, due: date, notify: true)) }
                Button("Add to area notes") {
                    guard let area else { workspace.error = "Choose an area for this note."; return }
                    workspace.fileNote(item, in: area)
                }.disabled(area == nil)
                Button("Create active project") { workspace.file(item, as: InboxRouting.project(from: item, area: area, status: .active)) }
                    .disabled(area == nil)
                Button("Move to parking lot") { workspace.file(item, as: InboxRouting.project(from: item, area: area, status: .parked)) }
                if !data.sermons.isEmpty {
                    Picker("Sermon", selection: $sermon) {
                        Text("None").tag(nil as Sermon?)
                        ForEach(data.sermons) { Text($0.title).tag(Optional($0)) }
                    }
                    Button("Add as sermon research") {
                        guard let sermon else { return }
                        workspace.fileResearch(item, sermon: sermon)
                    }
                    .disabled(sermon == nil)
                }
                Button("Archive") { item.archived = true; keep() }
            }
            Section { Button("Delete", role: .destructive) { workspace.remove(item, close: true) } }
        }
        .navigationTitle("Organize").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Close") { dismiss() } }
    }

    private func keep() {
        item.kind = kind
        item.area = area
        workspace.save(close: true)
    }
}
