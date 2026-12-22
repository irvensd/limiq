import SwiftUI
import UIKit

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

    var detail: String {
        if let original = Self.defaults.first(where: { $0.kind == kind }), draft != original.draft, kind != .reminder {
            return String(draft.prefix(60)).replacingOccurrences(of: "\n", with: " ")
        }
        return switch kind {
        case .note: "Decisions and next steps"
        case .reminder: "Reminder for tomorrow"
        default: "Sets, reps and weight"
        }
    }
}

private struct QuickStartEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var starts: [QuickStart]
    let save: ([QuickStart]) -> Void

    var body: some View {
        NavigationStack {
            Form {
                ForEach($starts) { $start in
                    Section(start.kind.name) {
                        Toggle("Show in Capture", isOn: $start.enabled)
                        TextField("Template name", text: $start.title)
                        TextField("Starting text", text: $start.draft, axis: .vertical)
                            .lineLimit(2...6)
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

struct CaptureView: View {
    @AppStorage("quickStarts.\(AppLaunch.storeName)") private var templateData = Data()
    @State private var editingStarts = false
    @State private var expandedID: UUID?
    @State private var showArchived = false
    @State private var selectItems = false
    @State private var selectedIDs: Set<UUID> = []

    private var starts: [QuickStart] {
        (try? JSONDecoder().decode([QuickStart].self, from: templateData)) ?? QuickStart.defaults
    }

    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dynamicTypeSize) private var size
    @State private var text = ""
    @State private var kind = CaptureKind.task
    @State private var savedID: UUID?
    @State private var position = ScrollPosition(edge: .top)
    @State private var area: LifeArea?
    @State private var due: Date?
    @State private var showDate = false
    @FocusState private var focused: Bool

    private var sermonCapture: Bool {
        ModuleStore.load().items.contains { $0.id == .sermon && $0.enabled }
    }

    private var lanes: [CaptureKind] {
        var kinds: [CaptureKind] = [.task, .note, .workout, .reminder]
        if sermonCapture { kinds.insert(.sermon, at: 3) }
        return kinds
    }

    var body: some View {
        let inbox = data.openInbox
        let saved = focused ? inbox.first { $0.id == savedID } : nil
        let visibleStarts = starts.filter(\.enabled)
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text("Capture").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                composer
                if let saved { confirmation(saved) }
                chips
                if !visibleStarts.isEmpty { quickStarts(visibleStarts) }
                inboxSection(inbox, saved: saved)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .background(Color(.systemBackground))
        .commandScreen()
        .scrollDismissesKeyboard(.immediately)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { captureHeader } }
        .scrollPosition($position)
        .onChange(of: expandedID) { _, id in
            if let id { position.scrollTo(id: id, anchor: .center) }
        }
        .onChange(of: text) { _, value in
            if !value.isEmpty { savedID = nil }
        }
        .onChange(of: focused) { _, editing in
            if !editing { savedID = nil }
        }
        .onDisappear { savedID = nil }
        .background {
            TapOutsideToDismiss {
                guard focused else { return }
                focused = false
                position.scrollTo(edge: .top)
            }
        }
        .onAppear {
            if !sermonCapture, kind == .sermon { kind = .task }
        }
        .onChange(of: sermonCapture) { _, on in
            if !on, kind == .sermon { kind = .task }
        }
        .sheet(isPresented: $showDate) { dateSheet }
        .sheet(isPresented: $editingStarts) {
            QuickStartEditor(starts: starts) { updated in
                if let encoded = try? JSONEncoder().encode(updated) { templateData = encoded }
            }
        }
    }

    @ViewBuilder private var captureHeader: some View {
        Button { workspace.editor = .settings } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Settings")
        Menu {
            ForEach(lanes, id: \.self) { lane in
                Button(lane.name, systemImage: lane.symbol) {
                    kind = lane
                    if text.trimmed.isEmpty { focused = true } else { capture(as: lane) }
                }
            }
            Divider()
            Button("Edit quick starts", systemImage: "slider.horizontal.3") { editingStarts = true }
            Button("Detailed task", systemImage: "checklist") { workspace.editor = .task() }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("Add")
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("", text: $text, axis: .vertical)
                .lineLimit(2...6)
                .focused($focused)
                .accessibilityIdentifier("captureText")
                .accessibilityLabel(prompt)
                .accessibilityHint("Type or dictate. Nothing else is required.")
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(prompt)
                            .font(.body)
                            .foregroundStyle(Color.commandSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
            if area != nil || due != nil {
                HStack(spacing: 8) {
                    if let area { Text(area.name) }
                    if let due { Text(due.formatted(date: .abbreviated, time: .shortened)) }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.commandSecondary)
            }
            HStack(spacing: 16) {
                Button { showDate = true } label: {
                    Image(systemName: due == nil ? "calendar" : "calendar.badge.clock")
                }
                .accessibilityLabel("Date")
                Menu {
                    Button("No area") { area = nil }
                    ForEach(data.activeAreas) { item in Button(item.name) { area = item } }
                } label: {
                    Image(systemName: area == nil ? "tag" : "tag.fill")
                }
                .accessibilityLabel("Area")
                Spacer()
                Button(action: { capture() }) {
                    Image(systemName: "arrow.up")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(width: 44, height: 44)
                        .background(text.trimmed.isEmpty ? Color(.systemGray3) : Color.command, in: Circle())
                }
                .disabled(text.trimmed.isEmpty)
                .accessibilityIdentifier("captureSend")
                .accessibilityLabel("Capture")
            }
            .font(.body.weight(.medium))
            .foregroundStyle(Color.commandSecondary)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.16)))
    }

    private func confirmation(_ item: InboxItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(size.isAccessibilitySize ? "Saved" : "Saved to inbox")
                    .font(.subheadline.weight(.medium))
                    .accessibilityLabel("Saved to inbox")
                if !size.isAccessibilitySize {
                    Text(item.text).font(.footnote).foregroundStyle(Color.commandSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Button("Open") {
                focused = false
                workspace.editor = .inbox(item)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Open saved capture")
            .accessibilityHint(item.text)
            .accessibilityIdentifier("openSavedCapture")
        }
        .padding(.horizontal, 8)
    }

    private var chips: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: size.isAccessibilitySize ? 2 : lanes.count)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(lanes, id: \.self) { lane in
                Button { kind = lane } label: {
                    CaptureChip(kind: lane, selected: kind == lane)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(lane.name)
                .accessibilityAddTraits(kind == lane ? .isSelected : [])
            }
        }
    }

    private func quickStarts(_ templates: [QuickStart]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AdaptiveHeader {
                Text("Quick starts").font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
            } action: {
                Button("Edit") { editingStarts = true }
                    .font(.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Edit quick starts")
            }
            ForEach(templates) { start in
                Button {
                    kind = start.kind
                    if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
                    text += start.draft
                    if kind == .reminder && due == nil { due = Date().days(1).at(9) }
                    position.scrollTo(edge: .top)
                    focused = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: start.kind.symbol).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(start.title).font(.body.weight(.medium))
                            Text(start.detail).font(.subheadline).foregroundStyle(Color.commandSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "plus").foregroundStyle(Color.command)
                    }
                    .padding(.vertical, 6).contentShape(Rectangle())
                }
                .accessibilityIdentifier("quickStart \(start.kind.rawValue)")
                .foregroundStyle(.primary).buttonStyle(.pressed).multilineTextAlignment(.leading)
                if start.id != templates.last?.id { Divider().padding(.leading, 42) }
            }
        }
    }

    private func inboxSection(_ inbox: [InboxItem], saved: InboxItem?) -> some View {
        let archived = data.inbox.filter(\.archived)
        let items = showArchived ? archived : inbox.filter { $0.id != saved?.id }
        return VStack(alignment: .leading, spacing: 6) {
            AdaptiveHeader {
                Text("Inbox").font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
            } action: {
                NavigationLink { CaptureList() } label: {
                    HStack(spacing: 4) {
                        Text("View all")
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
            }
            Picker("Inbox filter", selection: $showArchived) {
                Text("Unsorted (\(inbox.count))").tag(false)
                Text("Archived (\(archived.count))").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: showArchived) { clearSelection() }
            if items.isEmpty {
                Text(showArchived ? "No archived captures." : saved == nil ? "Inbox clear. Add a thought above." : "Saved to inbox.")
                    .font(.subheadline).foregroundStyle(Color.commandSecondary).padding(.vertical, 10)
            } else {
                ForEach(items.prefix(selectItems ? items.count : 3)) { item in
                    captureRow(item).id(item.id)
                }
                if selectItems {
                    HStack {
                        Button("Cancel") { clearSelection() }
                        Spacer()
                        Button(showArchived ? "Restore selected" : "Archive selected") {
                            for item in items where selectedIDs.contains(item.id) { item.archived = !showArchived }
                            if workspace.save() { clearSelection() }
                        }.disabled(selectedIDs.isDisjoint(with: items.map(\.id)))
                    }.frame(minHeight: 44)
                } else if items.count > 1 {
                    Button("Select items") { selectItems = true; expandedID = nil }
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
            }
        }
        .scrollTargetLayout()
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

    private var dateSheet: some View {
        NavigationStack {
            DatePicker("When", selection: Binding(get: { due ?? Date().addingTimeInterval(3600) }, set: { due = $0 }), displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button("Clear") { due = nil; showDate = false }
                    Button("Done") {
                        if due == nil { due = Date().addingTimeInterval(3600) }
                        showDate = false
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    private var prompt: String { "What's on your mind?" }

    private func capture(as lane: CaptureKind? = nil) {
        let chosen = lane ?? kind
        let title = text.trimmed
        guard !title.isEmpty else { return }
        let item = InboxItem(title, kind: chosen)
        item.area = area
        workspace.context.insert(item)
        if chosen == .workout {
            let start = Date()
            workspace.context.insert(WorkoutSession(title, start: start, end: start.addingTimeInterval(3600)))
        }
        if chosen == .sermon {
            workspace.context.insert(Sermon(title, area: area))
        }
        if let due, chosen == .task || chosen == .reminder {
            let task = TaskItem(title, area: area, due: due)
            task.notify = chosen == .reminder
            workspace.context.insert(task)
        }
        if workspace.save() {
            text = ""
            self.due = nil
            clearSelection()
            showArchived = false
            savedID = item.id
            position.scrollTo(edge: .top)
            workspace.feedback += 1
            focused = true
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

private struct CaptureChip: View {
    let kind: CaptureKind
    let selected: Bool
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: kind.symbol).font(.body.weight(.medium)).foregroundStyle(selected ? Color.command : Color.primary)
            Text(kind.name).font(.caption2.weight(.medium)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, minHeight: 48)
        .padding(.vertical, 4)
        .padding(.horizontal, 2)
        .background(selected ? Color.command.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? Color.command.opacity(0.5) : .clear, lineWidth: 1.5))
    }
}

private struct CaptureList: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    var body: some View {
        let archived = data.inbox.filter(\.archived)
        List {
            if data.openInbox.isEmpty {
                ContentUnavailableView("Inbox clear", systemImage: "tray", description: Text("Captures you save show up here."))
            }
            ForEach(data.openInbox) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.text)
                        Text(item.kind.name).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Organize") { workspace.editor = .inbox(item) }
                }
            }
            .onDelete { indices in
                for index in indices { workspace.context.delete(data.openInbox[index]) }
                workspace.save()
            }
            if !archived.isEmpty {
                Section("Archived") {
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
        .navigationTitle("Captures")
        .commandScreen()
    }
}

private struct TapOutsideToDismiss: UIViewRepresentable {
    var dismiss: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.dismiss = dismiss
        DispatchQueue.main.async {
            guard let window = uiView.window, context.coordinator.tap == nil else { return }
            let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.endTap))
            tap.cancelsTouchesInView = false
            tap.delegate = context.coordinator
            window.addGestureRecognizer(tap)
            context.coordinator.tap = tap
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        if let tap = coordinator.tap { tap.view?.removeGestureRecognizer(tap) }
        coordinator.tap = nil
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var dismiss: () -> Void
        var tap: UITapGestureRecognizer?
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }

        @objc func endTap() { dismiss() }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view: UIView? = touch.view
            while let current = view {
                if current is UITextField || current is UITextView { return false }
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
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
            Picker("Type", selection: $kind) {
                ForEach(organizeKinds, id: \.self) { Text($0.name) }
            }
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
                Button("Archive") { item.archived = true; keep() }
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
        item.kind = kind
        item.area = area
        workspace.save(close: true)
    }
}
