import SwiftUI
import UIKit

// Keep the editor open until the user has decided what to do about a missing alert.
private enum ReminderAction: Equatable {
    case save, keep, archive, convert, task
}

private struct ReminderConfirmation: ViewModifier {
    @Environment(Workspace.self) private var workspace
    @Environment(\.openURL) private var openURL
    @Binding var pending: ReminderAction?
    let perform: (ReminderAction) -> Void
    @State private var warn = false

    func body(content: Content) -> some View {
        content
            .disabled(pending != nil && !warn)
            .interactiveDismissDisabled(pending != nil)
            .task(id: pending) {
                guard let action = pending else { return }
                let enabled = await workspace.reminders.requestIfNeeded()
                guard !Task.isCancelled else { return }
                if enabled {
                    pending = nil
                    perform(action)
                } else {
                    warn = true
                }
            }
            .alert("Notifications are off", isPresented: $warn) {
                Button("Open Settings") {
                    pending = nil
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Save anyway") {
                    guard let action = pending else { return }
                    pending = nil
                    perform(action)
                }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: {
                Text("You can save this in Limiqo, but you won’t get an alert unless you enable notifications before it’s due.")
            }
    }
}

struct TaskEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let task: TaskItem?
    let inbox: InboxItem?
    @State private var pending: ReminderAction?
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
        let task = inbox?.capturedTask ?? task
        let date = inbox?.scheduledDate ?? date
        self.task = task
        self.inbox = inbox
        _title = State(initialValue: task?.title ?? inbox?.text ?? "")
        _notes = State(initialValue: task?.notes ?? "")
        _area = State(initialValue: task == nil ? area : task?.area)
        _project = State(initialValue: task?.project ?? project)
        _goal = State(initialValue: task?.goal)
        _priority = State(initialValue: task?.priority ?? .normal)
        _minutes = State(initialValue: task?.minutes ?? 30)
        _scheduled = State(initialValue: task?.due != nil || date != nil)
        _date = State(initialValue: task?.due ?? date ?? Date.now.addingTimeInterval(3600))
        _cadence = State(initialValue: task?.cadence ?? .never)
        _notify = State(initialValue: task?.notify ?? (inbox?.kind == .reminder && date != nil))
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
            if let task, inbox == nil {
                Section {
                    DeleteAction(title: "Delete task") { workspace.remove(task, close: true) }
                }
            }
        }
        .navigationTitle(task == nil ? "New task" : "Edit task")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditActions(disabled: title.trimmed.isEmpty) {
                if scheduled && notify && date > Date() { pending = .save } else { save() }
            }
        }
        .modifier(ReminderConfirmation(pending: $pending) { _ in save() })
        .onAppear { typing = task == nil && title.isEmpty }
    }

    private var classification: String {
        if let project {
            return project.inheritsRole ? "\(project.effectiveRole.name) · area" : project.effectiveRole.name
        }
        return area?.role.name ?? "Set by its area or project"
    }

    private func save() {
        if let inbox {
            workspace.fileTask(inbox, update: apply)
            return
        }
        let item = task ?? TaskItem(title.trimmed)
        if task == nil { workspace.context.insert(item) }
        apply(item)
        workspace.save(close: true)
    }

    private func apply(_ item: TaskItem) {
        item.title = title.trimmed
        item.notes = notes
        item.area = area
        item.project = project
        item.goal = goal
        item.priority = priority
        if item.minutes != minutes || item.planned != (hasPlan ? planned : nil) {
            item.continuationStart = nil
            item.continuationMinutes = nil
        }
        item.minutes = minutes
        item.due = scheduled ? date : nil
        item.planned = hasPlan ? planned : nil
        item.cadence = scheduled ? cadence : .never
        item.notify = scheduled && notify
        item.steps = steps.appendingDraft(draft)
    }
}

private struct QuickStart: Codable, Identifiable {
    let kind: CaptureKind
    var id: CaptureKind { kind }
    var title: String
    var draft: String
    var enabled = true

    static let defaults = [
        QuickStart(kind: .note, title: "Meeting notes", draft: "Meeting: \nDecisions: \nNext steps: "),
        QuickStart(kind: .reminder, title: "Follow up", draft: "Follow up with "),
        QuickStart(kind: .workout, title: "Workout log", draft: "Exercise: \nSets: \nReps: \nWeight: ")
    ]
}

private struct QuickStartEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var starts: [QuickStart]
    let save: ([QuickStart]) -> Void

    var body: some View {
        NavigationStack {
            Form {
                ForEach($starts) { $start in
                    if start.kind != .workout {
                        Section(start.kind.name) {
                            Toggle("Show in editor", isOn: $start.enabled)
                            TextField("Template name", text: $start.title)
                            TextField("Starting text", text: $start.draft, axis: .vertical)
                                .lineLimit(2...6)
                        }
                    }
                }
                Button("Restore defaults") { starts = QuickStart.defaults }
            }
            .navigationTitle("Quick starts").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(starts); dismiss() }
                        .disabled(starts.contains { $0.title.trimmed.isEmpty || $0.draft.trimmed.isEmpty })
                }
            }
        }
    }
}

struct CreateMenu: View {
    let choose: (Editor) -> Void
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    Text("Create").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.body.weight(.medium))
                            .frame(width: 34, height: 34).background(.quaternary, in: Circle())
                            .frame(width: 44, height: 44)
                    }.foregroundStyle(.primary).accessibilityLabel("Close")
                }.padding(.bottom, 8)
                action("Task", "checkmark.circle", .task())
                action("Reminder", "bell", .create(.reminder))
                action("Note", "note.text", .create(.note))
                action("Idea", "lightbulb", .create(.idea))
                action("Project", "folder", .project())
                action("Workout", "dumbbell", .create(.workout), last: true)
            }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 10)
        }.scrollBounceBehavior(.basedOnSize)
    }

    private func action(_ name: String, _ symbol: String, _ editor: Editor, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            Button {
                choose(editor)
            } label: {
                HStack(spacing: 18) {
                    Image(systemName: symbol).font(.title3).foregroundStyle(Color.command).frame(width: 28)
                    Text(name).font(.body.weight(.medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }.frame(minHeight: 56).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("create" + name)
            if !last { Divider().padding(.leading, 46) }
        }
    }
}

struct InboxDraft: View {
    let kind: CaptureKind
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var date = Date().addingTimeInterval(3600)
    @State private var area: LifeArea?
    @FocusState private var focused: Bool
    @State private var pending: ReminderAction?
    @AppStorage("quickStarts.\(AppLaunch.storeName)") private var templates = Data()

    var body: some View {
        Form {
            Section {
                TextField(kind == .reminder ? "Remind me to…" : kind.name, text: $text, axis: .vertical)
                    .lineLimit(3...12).focused($focused).accessibilityIdentifier("captureText")
                if let template = ((try? JSONDecoder().decode([QuickStart].self, from: templates)) ?? QuickStart.defaults)
                    .first(where: { $0.kind == kind && $0.enabled }), text.isEmpty {
                    Button(template.title) { text = template.draft; focused = true }
                }
            }
            Section {
                if kind == .reminder {
                    DatePicker("When", selection: $date, in: Date()...)
                    if workspace.reminders.status == .denied { PermissionLink("Notifications") }
                }
                Picker("Area", selection: $area) {
                    Text("None").tag(nil as LifeArea?)
                    ForEach(data.activeAreas) { Text($0.name).tag(Optional($0)) }
                }
            } footer: {
                Text(kind == .reminder ? "Creates a scheduled task linked to your Workspace inbox." : "Saved in Workspace → Inbox.")
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("New " + kind.name.lowercased()).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if kind == .reminder { pending = .save } else { save() }
                }.disabled(text.trimmed.isEmpty || (kind == .reminder && date <= Date()))
                    .accessibilityIdentifier("captureSend")
            }
        }
        .onAppear { focused = true }
        .modifier(ReminderConfirmation(pending: $pending) { _ in save() })
    }

    private func save() {
        guard kind != .reminder || date > Date() else { return }
        let item = InboxItem(text.trimmed, kind: kind)
        item.area = area
        if workspace.capture(item, due: kind == .reminder ? date : nil) {
            workspace.feedback += 1
            dismiss()
        }
    }
}

struct WorkspaceInbox: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dynamicTypeSize) private var size
    @State private var expandedID: UUID?
    @State private var showArchived = false
    @State private var selectItems = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var editing = false
    @AppStorage("quickStarts.\(AppLaunch.storeName)") private var templates = Data()

    var body: some View {
        let archived = data.inbox.filter(\.archived)
        let items = showArchived ? archived : data.openInbox
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AdaptiveHeader {
                    Text("Inbox").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                } action: {
                    HStack {
                        if selectItems {
                            Button("Cancel") { clearSelection() }
                        } else {
                            if !items.isEmpty {
                                Button("Select") { selectItems = true; expandedID = nil }
                            }
                            Menu {
                                Button("Edit quick starts") { editing = true }
                                if ModuleStore.load().items.contains(where: { $0.id == .sermon && $0.enabled }) {
                                    Button("Sermon idea") { workspace.editor = .create(.sermon) }
                                }
                            } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                            .accessibilityLabel("Inbox options")
                        }
                    }
                }
                Picker("Inbox filter", selection: $showArchived) {
                    Text("Unsorted (\(data.openInbox.count))").tag(false)
                    Text("Archived (\(archived.count))").tag(true)
                }.pickerStyle(.segmented).onChange(of: showArchived) { clearSelection() }
                if items.isEmpty {
                    ContentUnavailableView(showArchived ? "No archived items" : "Inbox clear", systemImage: "tray",
                        description: Text(showArchived ? "Items you archive will appear here." : "Use + to save notes, ideas and reminders."))
                        .padding(.top, 50)
                } else {
                    if selectItems {
                        Button(showArchived ? "Restore selected" : "Archive selected") {
                            for item in items where selectedIDs.contains(item.id) { item.archived = !showArchived }
                            if workspace.save() { clearSelection() }
                        }.disabled(selectedIDs.isDisjoint(with: items.map(\.id))).frame(minHeight: 44)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            captureRow(item)
                            if item.id != items.last?.id { Divider().padding(.leading, 48) }
                        }
                    }.padding(.horizontal, 16)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                }
            }.padding(18)
        }.background(Color(uiColor: .systemGroupedBackground))
        .sheet(isPresented: $editing) {
            QuickStartEditor(starts: (try? JSONDecoder().decode([QuickStart].self, from: templates)) ?? QuickStart.defaults) {
                templates = (try? JSONEncoder().encode($0)) ?? templates
            }
        }
    }

    private func clearSelection() {
        selectItems = false
        selectedIDs.removeAll()
        expandedID = nil
    }

    private func captureRow(_ item: InboxItem) -> some View {
        let expanded = expandedID == item.id
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if selectItems {
                    if !selectedIDs.insert(item.id).inserted { selectedIDs.remove(item.id) }
                } else {
                    expandedID = expanded ? nil : item.id
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: item.kind.symbol).font(.body.weight(.medium))
                        .foregroundStyle(item.kind.tint).frame(width: 36, height: 36)
                        .background(item.kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.text).font(.body.weight(.medium)).lineLimit(expanded ? nil : 2)
                        Text("\(item.kind.name) · \(Self.ago(item.created))")
                            .font(.caption).foregroundStyle(Color.commandSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: selectItems ? (selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle") :
                            (expanded ? "chevron.down" : "chevron.right"))
                        .font(.subheadline).foregroundStyle(Color.commandSecondary)
                }.padding(.vertical, 10).contentShape(Rectangle())
            }
            .foregroundStyle(.primary).buttonStyle(.pressed).multilineTextAlignment(.leading)
            .accessibilityIdentifier("captureRow \(item.text)")
            .accessibilityAddTraits(selectedIDs.contains(item.id) ? .isSelected : [])
            .contextMenu { Button("Delete", role: .destructive) { workspace.remove(item) } }
            if expanded {
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 18))
                layout {
                    if !item.archived {
                        Button("Make task") { workspace.editor = .task(area: item.area, inbox: item) }
                            .frame(minHeight: 44)
                        Button("Move") { workspace.editor = .inbox(item) }.frame(minHeight: 44)
                    }
                    Button(item.archived ? "Restore" : "Archive") {
                        item.archived.toggle()
                        if workspace.save() { expandedID = nil }
                    }.frame(minHeight: 44)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.leading, size.isAccessibilitySize ? 0 : 48)
            }
        }
    }

    private static func ago(_ date: Date) -> String {
        let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
        if minutes < 1 { return "Just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        return "\(hours / 24)d ago"
    }
}

private extension CaptureKind {
    var tint: Color {
        switch self {
        case .task: .command
        case .note, .idea: .orange
        case .workout: .pink
        case .sermon: .purple
        case .reminder: .teal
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
    @State private var pending: ReminderAction?

    let inline: Bool
    init(item: InboxItem, inline: Bool = false) {
        self.inline = inline
        self.item = item
        let task = item.capturedTask
        _kind = State(initialValue: item.kind)
        _area = State(initialValue: task == nil ? item.area : task?.area)
        _scheduled = State(initialValue: item.scheduledDate != nil)
        _date = State(initialValue: item.scheduledDate ?? Date.now.addingTimeInterval(3600))
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Organize").font(.title2.weight(.medium))
                Spacer()
                Button(item.archived ? "Restore" : "Archive", systemImage: item.archived ? "tray.and.arrow.up" : "archivebox") {
                    item.archived.toggle()
                    workspace.save()
                }.labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            Text(item.text).font(.title).fixedSize(horizontal: false, vertical: true)
            Text("Captured \(item.created, style: .relative) ago").font(.subheadline).foregroundStyle(Color.commandSecondary)
            Divider()
            LabeledContent("Type") {
                Picker("Type", selection: $kind) {
                    ForEach(organizeKinds, id: \.self) { Text($0.name) }
                }.labelsHidden()
            }
            Divider()
            LabeledContent("Area") {
                Picker("Area", selection: $area) {
                    Text("None").tag(nil as LifeArea?)
                    ForEach(data.activeAreas) { Text($0.name).tag(Optional($0)) }
                }.labelsHidden()
            }
            Divider()
            Toggle("Schedule", isOn: $scheduled)
            if scheduled { DatePicker("When", selection: $date).labelsHidden() }
            Divider()
            if !item.archived {
                Button {
                    request(.task)
                } label: { Text("Make task").frame(maxWidth: .infinity) }.buttonStyle(CommandActionStyle())
                Button("Keep in inbox", action: keep).frame(maxWidth: .infinity)
            }
            Button("More options") { workspace.editor = .inbox(item) }.frame(maxWidth: .infinity)
        }.pickerStyle(.menu)
    }

    var body: some View {
        Group {
            if inline { detail } else { form }
        }
        .modifier(ReminderConfirmation(pending: $pending, perform: perform))
        .onChange(of: kind) { _, newKind in
            if newKind == .reminder { scheduled = true }
        }
    }

    private var form: some View {
        Form {
            Section { Text(item.text).font(.body) }
            Picker("Type", selection: $kind) {
                ForEach(organizeKinds, id: \.self) { Text($0.name) }
            }
            Picker("Area", selection: $area) {
                Text("None").tag(nil as LifeArea?)
                ForEach(data.activeAreas) { Text($0.name).tag(Optional($0)) }
            }
            Toggle("Schedule", isOn: $scheduled)
            if scheduled {
                DatePicker("When", selection: $date)
                if date <= Date() {
                    Text("Choose a future time for an alert.").font(.footnote).foregroundStyle(.secondary)
                } else if (kind == .reminder || item.capturedTask?.notify == true) && workspace.reminders.status == .denied {
                    PermissionLink("Notifications")
                }
            }
            Section {
                Button("Keep in inbox", action: keep)
                Button("Convert to task") { request(.task) }
                Button(scheduled ? "Convert to reminder" : "Convert to reminder…") {
                    if scheduled { request(.convert) } else { scheduled = true; kind = .reminder }
                }.disabled(scheduled && date <= Date())
                Button("Add to area notes") {
                    guard let area else { workspace.error = "Choose an area for this note."; return }
                    workspace.fileNote(item, in: area)
                }.disabled(area == nil)
                Button("Create active project") { workspace.file(item, as: InboxRouting.project(from: item, area: area, status: .active)) }
                    .disabled(area == nil)
                Button("Move to parking lot") { workspace.file(item, as: InboxRouting.project(from: item, area: area, status: .parked)) }
                if sermonCapture, !data.sermons.isEmpty {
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
                Button(item.archived ? "Restore" : "Archive") { request(.archive) }
            }
            Section { Button("Delete", role: .destructive) { workspace.remove(item, close: true) } }
        }
        .navigationTitle("Organize").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Close") { dismiss() } }
    }

    private var sermonCapture: Bool {
        ModuleStore.load().items.contains { $0.id == .sermon && $0.enabled }
    }

    private var organizeKinds: [CaptureKind] {
        CaptureKind.allCases.filter { $0 != .sermon || sermonCapture || kind == .sermon }
    }

    private func keep() {
        request(.keep)
    }

    private func request(_ action: ReminderAction) {
        let linkedAlert = item.capturedTask?.notify == true
        let needsAlert: Bool
        switch action {
        case .convert: needsAlert = true
        case .task: needsAlert = linkedAlert || (inline && kind == .reminder)
        case .keep, .archive: needsAlert = kind == .reminder || (item.kind != .reminder && linkedAlert)
        case .save: return
        }
        if scheduled && needsAlert && date > Date() { pending = action } else { perform(action) }
    }

    private func perform(_ action: ReminderAction) {
        let due = scheduled ? date : nil
        if action == .keep || action == .archive {
            if action == .archive { item.archived.toggle() }
            workspace.keepInInbox(item, kind: kind, area: area, due: due)
        } else {
            workspace.fileTask(item, area: area, due: due, notify: action == .convert || (inline && kind == .reminder))
        }
    }
}
