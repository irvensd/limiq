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
        let task = inbox?.capturedTask ?? task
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
            if let task, inbox == nil {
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
    @AppStorage("starter.capture.\(AppLaunch.storeName)") private var dismissedStarter = false
    @AppStorage(FirstStep.key) private var firstSteps = -1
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
    @State private var capturedWorkout: SessionDraft?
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

    private var showsStarter: Bool {
        firstSteps >= 0 && !dismissedStarter && data.inbox.isEmpty && templateData.isEmpty && !data.activeAreas.isEmpty
    }

    private var lanes: [CaptureKind] {
        var kinds: [CaptureKind] = showsStarter ? [.idea, .task, .note, .reminder, .workout] : duo ? [.task, .idea, .note, .reminder, .workout] : [.task, .note, .workout, .reminder]
        if sermonCapture { kinds.insert(.sermon, at: 3) }
        return kinds
    }

    @State private var selectedCapture: UUID?
    @Environment(\.usesVerticalToolbar) private var duo

    private var duoBody: some View {
        let items = data.inbox.filter { $0.archived == showArchived }
        let current = items.first { $0.id == selectedCapture } ?? items.first
        return GeometryReader { proxy in
            let split = proxy.size.width >= 760 && !size.isAccessibilitySize
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Capture").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                        composer
                        if let saved = items.first(where: { $0.id == savedID }) { confirmation(saved) }
                        HStack {
                            Text("Inbox").font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
                            Spacer()
                            if !items.isEmpty {
                                Button(selectItems ? "Cancel" : "Select") {
                                    if selectItems { clearSelection() } else { selectItems = true }
                                }.font(.subheadline).frame(minHeight: 44).accessibilityIdentifier("selectInbox")
                            }
                        }
                        Picker("Inbox filter", selection: $showArchived) {
                            Text("Unsorted (\(data.openInbox.count))").tag(false)
                            Text("Archived (\(data.inbox.count - data.openInbox.count))").tag(true)
                        }.pickerStyle(.segmented)
                        if selectItems {
                            Button(showArchived ? "Restore selected" : "Archive selected") {
                                for item in items where selectedIDs.contains(item.id) { item.archived.toggle() }
                                if workspace.save() { clearSelection() }
                            }.disabled(selectedIDs.isEmpty)
                        }
                        if items.isEmpty {
                            let layout = split ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
                            layout {
                                Image(systemName: "tray").font(split ? .largeTitle : .title2).foregroundStyle(.secondary)
                                VStack(alignment: split ? .center : .leading, spacing: 5) {
                                    Text(showArchived ? "Archive empty" : "Inbox clear").font(split ? .title2 : .headline)
                                    Text(showArchived ? "Archived captures appear here." : "New captures will appear here.")
                                        .font(.subheadline).foregroundStyle(Color.commandSecondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: split ? .center : .leading)
                                .padding(.vertical, split ? 54 : 10)
                        } else {
                            LazyVStack(spacing: 2) {
                                ForEach(items) { item in
                                    duoRow(item, split: split, selected: current?.id == item.id)
                                }
                            }
                        }
                        if !split { Divider(); duoStarts(false) }
                    }.padding(.horizontal, 22).padding(.vertical, 18)
                }
                .scrollPosition($position).scrollDismissesKeyboard(.interactively)
                .frame(width: split ? proxy.size.width * 0.49 : nil)
                if split {
                    Divider().padding(.vertical, 18)
                    ScrollView {
                        if let current, !selectItems {
                            InboxOrganizer(item: current, inline: true).id(current.id).padding(26)
                        } else {
                            duoStarts(true).padding(26)
                        }
                    }.frame(maxWidth: .infinity)
                }
            }
        }
        .onChange(of: showArchived) { clearSelection(); selectedCapture = nil }
        .onChange(of: items.map(\.id)) { old, new in
            if let id = selectedCapture, !new.contains(id) {
                let index = old.firstIndex(of: id) ?? 0
                selectedCapture = new.isEmpty ? nil : new[min(index, new.count - 1)]
            }
            if new.isEmpty { clearSelection() }
        }
    }

    private func duoRow(_ item: InboxItem, split: Bool, selected: Bool) -> some View {
        let highlighted = split && selected && !selectItems
        return Button {
            focused = false
            if selectItems {
                if !selectedIDs.insert(item.id).inserted { selectedIDs.remove(item.id) }
            } else {
                selectedCapture = item.id
                if !split { workspace.editor = .inbox(item) }
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: item.kind.symbol).font(.title3).frame(width: 26)
                    .foregroundStyle(highlighted ? Color.command : Color.commandSecondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.text).font(.body.weight(.medium)).lineLimit(2)
                    Text("\(item.kind.name) · \(Self.ago(item.created))").font(.subheadline).foregroundStyle(Color.commandSecondary)
                }
                Spacer(minLength: 0)
                if selectItems {
                    Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                } else if !split { Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary) }
            }.padding(.horizontal, 8).frame(minHeight: 68).contentShape(Rectangle())
                .background(highlighted ? Color.command.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .bottom) { if !highlighted { Divider().padding(.leading, 47) } }
        }.buttonStyle(.plain).multilineTextAlignment(.leading)
            .accessibilityIdentifier("captureRow \(item.text)")
            .accessibilityAddTraits(highlighted || selectedIDs.contains(item.id) ? .isSelected : [])
            .contextMenu {
                Button(item.archived ? "Restore" : "Archive") { item.archived.toggle(); workspace.save() }
                Button("Delete", role: .destructive) { workspace.remove(item) }
            }
    }

    private func duoStarts(_ wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Quick starts").font(wide ? .title2.weight(.medium) : CommandDesign.sectionTitle)
                Spacer()
                Button("Edit") { editingStarts = true }.font(.subheadline).frame(minHeight: 44)
            }
            ForEach([CaptureKind.task, .reminder, .note, .idea, .workout] + (sermonCapture ? [.sermon] : []), id: \.self) { lane in
                let template = starts.first { $0.kind == lane }
                if template?.enabled != false {
                    Button {
                        if lane == .workout && text.trimmed.isEmpty {
                            capturedWorkout = SessionDraft(title: "Workout", start: Date().addingTimeInterval(-3600), past: true)
                            return
                        }
                        kind = lane
                        if let template {
                            if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
                            text += template.draft
                        }
                        if lane == .reminder && due == nil { due = Date().days(1).at(9) }
                        position.scrollTo(edge: .top)
                        focused = true
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: lane.symbol).foregroundStyle(Color.command).frame(width: 26)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(template?.title ?? lane.name).font(.body.weight(.medium))
                                if wide {
                                    Text(template?.detail ?? (lane == .task ? "Add something to do" : "Save a thought for later"))
                                        .font(.subheadline).foregroundStyle(Color.commandSecondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                        }.frame(minHeight: wide ? 82 : 54).contentShape(Rectangle())
                    }.buttonStyle(.plain).multilineTextAlignment(.leading)
                    Divider().padding(.leading, 42)
                }
            }
        }
    }

    @ViewBuilder private var standard: some View {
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
        .scrollPosition($position)
    }

    var body: some View {
        Group {
            if showsStarter {
                StarterPage(title: "Capture", heading: "Quick starts", hint: "Tap a prompt to start a draft.",
                            dismissed: $dismissedStarter) {
                    Label("Inbox clear", systemImage: "tray").foregroundStyle(Color.command)
                    Text("What’s on your mind?").font(.title2.bold())
                    composer
                    if !duo {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(lanes, id: \.self) { lane in
                                    Button { kind = lane } label: {
                                        Label(lane.name, systemImage: lane.symbol).font(.subheadline).fixedSize()
                                    }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                                        .tint(kind == lane ? Color.command : .secondary)
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                    Text("Save it now. Choose a project later.").font(.subheadline).foregroundStyle(Color.commandSecondary)
                } options: {
                    ForEach(data.activeAreas.prefix(3)) { item in
                        let lane: CaptureKind = item.name == "Health" ? .reminder : item.name == "Personal" ? .note : .idea
                        let title = item.name == "Career" ? "An idea for work" : item.name == "Health" ? "Remember to stretch" : item.name == "Personal" ? "Weekend packing list" : "An idea for \(item.name)"
                        StarterAction(title: title, icon: lane.symbol, detail: "\(item.name) · \(lane.name)") {
                            guard text.trimmed.isEmpty else { return }
                            area = item
                            kind = lane
                            text = title
                            focused = true
                        }.disabled(!text.trimmed.isEmpty)
                        Divider()
                    }
                }
            } else if duo { duoBody } else { standard }
        }
        .background(Color(.systemBackground))
        .commandScreen()
        .scrollDismissesKeyboard(.immediately)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { captureHeader } }
        .fullScreenCover(item: $capturedWorkout) { draft in
            SessionComposer(draft: draft, fromCapture: true, area: area) {
                text = ""
                due = nil
                workspace.feedback += 1
            }
        }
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
            if showsStarter && text.isEmpty && area == nil && due == nil { kind = .idea }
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
                if duo {
                    Menu {
                        ForEach(lanes, id: \.self) { lane in
                            Button(lane.name, systemImage: lane.symbol) { kind = lane }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: kind.symbol)
                            if !size.isAccessibilitySize { Text(kind.name).font(.subheadline) }
                            Image(systemName: "chevron.down").font(.caption2)
                        }.foregroundStyle(Color.command)
                    }.accessibilityLabel(kind.name)
                }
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
        .background(Color(duo ? .secondarySystemBackground : .systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
                    if start.kind == .workout && text.trimmed.isEmpty {
                        capturedWorkout = SessionDraft(title: "Workout", start: Date().addingTimeInterval(-3600), past: true)
                        return
                    }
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

    private var prompt: String { showsStarter ? "Write a quick thought…" : "What's on your mind?" }

    private func capture(as lane: CaptureKind? = nil) {
        let chosen = lane ?? kind
        let title = text.trimmed
        guard !title.isEmpty else { return }
        if chosen == .workout {
            focused = false
            capturedWorkout = SessionDraft(title: title, start: Date().addingTimeInterval(-3600), past: true)
            return
        }
        let item = InboxItem(title, kind: chosen)
        item.area = area
        if workspace.capture(item, due: due) {
            text = ""
            self.due = nil
            clearSelection()
            showArchived = false
            if duo { selectedCapture = item.id }
            else if kind == .idea { kind = .task }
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

    let inline: Bool
    init(item: InboxItem, inline: Bool = false) {
        self.inline = inline
        self.item = item
        let task = item.capturedTask
        _kind = State(initialValue: item.kind)
        _area = State(initialValue: task == nil ? item.area : task?.area)
        _scheduled = State(initialValue: task == nil ? item.kind == .reminder : task?.due != nil)
        _date = State(initialValue: task?.due ?? Date.now.addingTimeInterval(3600))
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
                    workspace.fileTask(item, area: area, due: scheduled ? date : nil, notify: kind == .reminder)
                } label: { Text("Make task").frame(maxWidth: .infinity) }.buttonStyle(CommandActionStyle())
                Button("Keep in inbox", action: keep).frame(maxWidth: .infinity)
            }
            Button("More options") { workspace.editor = .inbox(item) }.frame(maxWidth: .infinity)
        }.pickerStyle(.menu)
    }

    var body: some View {
        if inline { detail } else { form }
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
            if scheduled { DatePicker("When", selection: $date) }
            Section {
                Button("Keep in inbox", action: keep)
                Button("Convert to task") { workspace.fileTask(item, area: area, due: scheduled ? date : nil, notify: false) }
                Button("Convert to reminder") { workspace.fileTask(item, area: area, due: date, notify: true) }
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
                Button(item.archived ? "Restore" : "Archive") { item.archived.toggle(); keep() }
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
