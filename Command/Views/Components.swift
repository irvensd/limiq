import SwiftUI

enum CommandDesign {
    static let gutter: CGFloat = 20
    static let cardRadius: CGFloat = 24
    static let pageTitle = Font.largeTitle.weight(.medium)
    static let sectionTitle = Font.title3.weight(.medium)
    static let headline = Font.title
}

struct AdaptiveHeader<Title: View, Action: View>: View {
    @ViewBuilder var title: Title
    @ViewBuilder var action: Action

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                title
                Spacer(minLength: 8)
                action
            }
            VStack(alignment: .leading, spacing: 4) {
                title
                action
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CommandDate: ToolbarContent {
    let title: String

    private var label: some View {
        Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Color.command)
            .fixedSize().dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarLeading) { label }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { label }
        }
    }
}

struct CommandActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium)).padding(.horizontal, 18)
            .frame(minHeight: 44).foregroundStyle(Color(uiColor: .systemBackground))
            .background(.primary, in: Capsule()).opacity(configuration.isPressed ? 0.65 : 1)
    }
}

extension Color {
    init?(hex: String) {
        var text = hex.trimmed
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = Int(text, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    static let command = Color("AccentColor")
    static let commandSecondary = Color(uiColor: UIColor { traits in
        let highContrast = traits.accessibilityContrast == .high
        if traits.userInterfaceStyle == .dark {
            return UIColor(white: highContrast ? 0.93 : 0.78, alpha: 1)
        }
        return UIColor.black.withAlphaComponent(highContrast ? 0.82 : 0.68)
    })

    // Stored area colors use stable indices independent of the app accent.
    static let palette: [Color] = [.purple, .blue, .indigo, .orange, .green, .pink, .teal, .cyan]
}

extension LifeArea {
    var tint: Color { Color.palette[colorIndex % Color.palette.count] }
}

extension Commitment {
    /// Calendar color when the event has one. Protected time stays indigo. A block uses its area.
    var tint: Color {
        if protected { return .indigo }
        if let hex = colorHex, let color = Color(hex: hex) { return color }
        return block?.area?.tint ?? .command
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension View {
    func commandScreen() -> some View {
        contentMargins(.top, 8, for: .scrollContent)
            .contentMargins(.bottom, 56, for: .scrollContent)
    }
}

struct MetricReadout: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(Color.commandSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct CapacityStrip: View {
    let load: DayLoad
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            MetricReadout(title: "Available", value: Metrics.duration(load.total))
            MetricReadout(title: "Open", value: Metrics.duration(load.available))
            MetricReadout(title: "Scheduled", value: Metrics.duration(load.scheduled))
            MetricReadout(title: "Unscheduled", value: Metrics.duration(load.estimated))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Available \(Metrics.duration(load.total)), open \(Metrics.duration(load.available)), scheduled \(Metrics.duration(load.scheduled)), unscheduled \(Metrics.duration(load.estimated))")
    }
}

struct EmptyNote: View {
    let title: String
    let symbol: String
    var body: some View {
        Label(title, systemImage: symbol)
            .font(.subheadline)
            .foregroundStyle(Color.commandSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Ring: View {
    let value: Double
    let color: Color
    var width: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: width)
            Circle().trim(from: 0, to: value)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .smooth, value: value)
        }
        .accessibilityHidden(true)
    }
}

/// Shrinks a control the instant it is pressed, without recoloring the label.
struct PressedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressedLabel(configuration: configuration)
    }

    private struct PressedLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .opacity(configuration.isPressed ? 0.72 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PressedButtonStyle {
    static var pressed: PressedButtonStyle { PressedButtonStyle() }
}

struct AreaIcon: View {
    let area: LifeArea
    var body: some View {
        Image(systemName: area.symbol)
            .font(.body.weight(.medium)).foregroundStyle(area.tint)
            .frame(width: 38, height: 38)
            .background(area.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
            .accessibilityHidden(true)
    }
}

struct TaskRow: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dynamicTypeSize) private var size
    let task: TaskItem
    var showArea = true
    var select: ((TaskItem) -> Void)?
    @State private var confirm = false

    private var dueText: String {
        guard let date = task.due else { return "" }
        if date < data.now { return "Overdue" }
        if date.day == data.now.day { return date.formatted(date: .omitted, time: .shortened) }
        if date.day == data.now.day.days(1) { return "Tomorrow" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    var body: some View {
        let done = task.completed != nil
        HStack(alignment: .top, spacing: 4) {
            Button {
                withAnimation(.snappy) { workspace.toggle(task, in: data) }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23, weight: .regular))
                    .foregroundStyle(done ? Color.command : Color(uiColor: .systemGray3))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("\(done ? "Reopen" : "Complete") \(task.title)")
            .padding(.leading, -10)

            Button {
                if let select { select(task) } else { workspace.editor = .task(task) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(task.title).font(.body.weight(.medium)).strikethrough(done)
                            .foregroundStyle(done ? .secondary : .primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if task.priority.rawValue >= 2 && !done {
                            Image(systemName: "flag.fill").font(.caption)
                                .foregroundStyle(task.priority == .critical ? .red : .orange)
                                .accessibilityLabel(task.priority.name)
                        }
                    }
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        if showArea, let area = task.area {
                            HStack(spacing: 4) {
                                Image(systemName: area.symbol).font(.caption2)
                                Text(area.name)
                            }.foregroundStyle(area.tint)
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "clock").font(.caption2)
                            Text(Metrics.duration(task.minutes))
                        }
                        if task.cadence != .never { Image(systemName: "repeat").accessibilityLabel("Repeats") }
                        if !task.steps.isEmpty {
                            Text("\(task.steps.filter(\.done).count)/\(task.steps.count)").monospacedDigit()
                        }
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(Color.commandSecondary)
                    layout {
                        if let planned = task.planned, !done {
                            Text("Planned \(planned.formatted(date: planned.day == data.now.day ? .omitted : .abbreviated, time: .shortened))")
                        }
                        if !done && task.due != nil {
                            if task.planned != nil && !size.isAccessibilitySize { Spacer(minLength: 0) }
                            Text(dueText == "Overdue" ? dueText : "Due \(dueText)").foregroundStyle(task.due! < data.now ? Color.red : .commandSecondary)
                        }
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(Color.commandSecondary)
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityIdentifier("openTask \(task.title)")
            .accessibilityLabel(task.title)
            .accessibilityValue([task.area?.name, done ? "Completed" : dueText, task.priority.name,
                                 Metrics.duration(task.minutes)].compactMap { $0 }.joined(separator: ", "))
            Menu { actions } label: {
                Image(systemName: "ellipsis").foregroundStyle(.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(task.title)")
            .padding(.trailing, -10)
        }
        .buttonStyle(.pressed)
        .contextMenu { actions }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            move
            if !done { schedule }
        }
        .swipeActions(edge: .leading) {
            Button(done ? "Reopen" : "Done", systemImage: done ? "arrow.uturn.left" : "checkmark") {
                workspace.toggle(task, in: data)
            }.tint(.green)
        }
        .confirmationDialog("Delete this task?", isPresented: $confirm) {
            Button("Delete task", role: .destructive) { workspace.remove(task) }
        }
    }

    private var move: some View {
        Button("Move", systemImage: "folder") { workspace.editor = .quick(task, .move) }.tint(.gray)
    }

    private var schedule: some View {
        Button("Schedule", systemImage: "calendar") { workspace.editor = .quick(task, .schedule) }.tint(.command)
    }

    @ViewBuilder private var actions: some View {
        Button("Quick edit", systemImage: "pencil") { workspace.editor = .quick(task, .edit) }
        if task.completed == nil { schedule }
        move
        if task.open {
            Button("Start focus", systemImage: "timer") { workspace.editor = .focus(task) }
        }
        Button(task.completed == nil ? "Complete" : "Reopen", systemImage: "checkmark.circle") {
            workspace.toggle(task, in: data)
        }
        if task.open { Button("Archive", systemImage: "archivebox") { workspace.shelve(task) } }
        Button("Delete…", systemImage: "trash", role: .destructive) { confirm = true }
    }
}

struct GoalRow: View {
    @Environment(Workspace.self) private var workspace
    let goal: Goal
    var body: some View {
        Button {
            if let area = goal.area { workspace.editor = .goal(goal, area: area) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(goal.title).fontWeight(.medium)
                    Spacer()
                    Text(goal.progress, format: .percent.precision(.fractionLength(0))).foregroundStyle(Color.commandSecondary)
                }
                ProgressView(value: goal.progress).tint(goal.area?.tint ?? .command)
                Text("\(goal.current.formatted()) of \(goal.target.formatted()) \(goal.unit)")
                    .font(.caption).foregroundStyle(Color.commandSecondary)
            }.padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(.pressed)
    }
}

struct EditActions: ToolbarContent {
    @Environment(\.dismiss) private var dismiss
    var disabled: Bool
    var save: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save).disabled(disabled).accessibilityIdentifier("save")
        }
    }
}

struct DeleteAction: View {
    let title: String
    var detail = "This can’t be undone."
    let action: () -> Void
    @State private var confirm = false
    var body: some View {
        Button(title, role: .destructive) { confirm = true }
            .confirmationDialog(title + "?", isPresented: $confirm, titleVisibility: .visible) {
                Button(title, role: .destructive, action: action)
            } message: { Text(detail) }
    }
}

struct ChecklistEditor: View {
    let title: String
    @Binding var items: [StepItem]
    @Binding var draft: String
    var body: some View {
        Section(title + "s") {
            ForEach($items) { $item in
                HStack {
                    Button { item.done.toggle() } label: {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    }.buttonStyle(.borderless).accessibilityLabel(item.done ? "Reopen" : "Complete")
                    TextField(title, text: $item.title).strikethrough(item.done)
                }
            }.onDelete { items.remove(atOffsets: $0) }
            HStack {
                TextField("New \(title.lowercased())", text: $draft).onSubmit(add)
                Button("Add", systemImage: "plus.circle.fill", action: add)
                    .labelStyle(.iconOnly).disabled(draft.trimmed.isEmpty).buttonStyle(.borderless)
            }
        }
    }
    private func add() {
        items = items.appendingDraft(draft)
        draft = ""
    }
}

extension Array where Element == StepItem {
    func appendingDraft(_ draft: String) -> Self {
        filter { !$0.title.trimmed.isEmpty } + (draft.trimmed.isEmpty ? [] : [StepItem(title: draft.trimmed)])
    }
}

/// First-use pages share the same content order on compact and open Duo displays.
struct StarterPage<Lead: View, Options: View>: View {
    @Environment(\.usesVerticalToolbar) private var rail
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    let heading: String
    let hint: String
    @Binding var dismissed: Bool
    @ViewBuilder var lead: () -> Lead
    @ViewBuilder var options: () -> Options

    var body: some View {
        GeometryReader { proxy in
            let wide = rail && proxy.size.width >= 760 && !size.isAccessibilitySize
            let compact = rail && !wide
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                              : AnyLayout(VStackLayout(spacing: compact ? 12 : 18))
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 10 : 18) {
                    Text(title).font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
                    layout {
                        VStack(alignment: .leading, spacing: compact ? 9 : 14) {
                            lead()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(compact ? 15 : 21)
                        .background(LinearGradient(colors: [.orange.opacity(0.18), .orange.opacity(0.03)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius: 23))
                        VStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack {
                                    Text(heading).font(CommandDesign.sectionTitle)
                                    Spacer()
                                    Menu {
                                        Button("Dismiss suggestions") { dismissed = true }
                                    } label: {
                                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                                    }.accessibilityLabel("Suggestion options")
                                }
                                options()
                            }
                            .padding(.horizontal, 17).padding(.vertical, 7)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
                            .overlay(RoundedRectangle(cornerRadius: 22).stroke(.secondary.opacity(0.18)))
                            Text(hint).font(.footnote).foregroundStyle(Color.commandSecondary)
                        }.frame(maxWidth: .infinity)
                    }
                }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 32)
            }
        }
    }
}

struct StarterAction: View {
    let title: String
    let icon: String
    var detail = ""
    var primary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if primary {
                Label(title, systemImage: icon).font(.body.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .background(Color.command, in: Capsule())
            } else {
                HStack(spacing: 12) {
                    Image(systemName: icon).foregroundStyle(Color.command)
                        .frame(width: 36, height: 36).background(.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.body.weight(.medium))
                        if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Color.commandSecondary) }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 8).frame(minHeight: 60).contentShape(Rectangle())
            }
        }.multilineTextAlignment(.leading).buttonStyle(.plain)
    }
}

extension LifeArea {
    var starterProject: String {
        switch name {
        case "Career": "Prepare a portfolio"
        case "Health": "Build a walking routine"
        case "Personal": "Plan a weekend away"
        case "Ministry": "Organize a gathering"
        case "Business": "Plan a product launch"
        case "Public Speaking": "Prepare a talk"
        case "Finances": "Review monthly spending"
        case "Creative Lab": "Sketch a new concept"
        default: "My first \(name) project"
        }
    }
}

private struct TaskUndoBanner: ViewModifier {
    @Environment(Workspace.self) private var workspace

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom) {
            if let action = workspace.taskUndo {
                HStack {
                    Image(systemName: "checkmark.circle")
                    Text(action.message)
                    Spacer()
                    Button("Undo") { workspace.undoTask() }.bold().frame(minHeight: 44)
                }
                .font(.subheadline).padding(.horizontal).padding(.vertical, 4)
                .foregroundStyle(Color(.systemBackground))
                .background(Color.primary, in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal).padding(.bottom, 4)
                .task(id: action.id) {
                    do { try await Task.sleep(for: .seconds(8)) } catch { return }
                    if workspace.taskUndo?.id == action.id { workspace.taskUndo = nil }
                }
            }
        }
    }
}

extension View {
    func taskUndoBanner() -> some View { modifier(TaskUndoBanner()) }
}

enum TaskAction: String {
    case edit = "Quick edit", schedule = "Schedule", move = "Move"
}

struct QuickTaskEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let task: TaskItem
    let action: TaskAction
    var inline = false
    var finish: (() -> Void)?
    @State private var title: String
    @State private var minutes: Int
    @State private var priority: Priority
    @State private var planned: Date?
    @State private var deadline: Date?
    @State private var area: LifeArea?
    @State private var project: Project?

    init(task: TaskItem, action: TaskAction, inline: Bool = false, finish: (() -> Void)? = nil) {
        self.task = task
        self.action = action
        self.inline = inline
        self.finish = finish
        _title = State(initialValue: task.title)
        _minutes = State(initialValue: task.minutes)
        _priority = State(initialValue: task.priority)
        _planned = State(initialValue: task.planned ?? (action == .schedule ? Date.now.addingTimeInterval(3600) : nil))
        _deadline = State(initialValue: task.due)
        _area = State(initialValue: task.area)
        _project = State(initialValue: task.project)
    }

    private func close() {
        if let finish { finish() } else { workspace.editor = nil }
    }

    private func save() {
        let message = action == .move ? "Task moved" : action == .schedule ? "Task scheduled" : "Task updated"
        workspace.changeTask(task, message: message, plans: data.plans) {
            if action == .move {
                if task.area != area { task.goal = nil }
                task.area = area
                task.project = project
            } else {
                if planned != task.planned { task.shelved = false }
                task.planned = planned
                if action == .edit {
                    task.title = title.trimmed
                    task.minutes = minutes
                    task.priority = priority
                    task.due = deadline
                }
            }
        }
        if workspace.error == nil { close() }
    }

    @ViewBuilder private func dateRow(_ label: String, _ value: Binding<Date?>, removable: Bool = true) -> some View {
        if let current = value.wrappedValue {
            DatePicker(label, selection: Binding(get: { value.wrappedValue ?? current }, set: { value.wrappedValue = $0 }))
            if removable {
                Button("Remove \(label.lowercased())") { value.wrappedValue = nil }.font(.footnote)
            }
        } else {
            Button("Set \(label.lowercased())", systemImage: "calendar.badge.plus") {
                value.wrappedValue = data.now.addingTimeInterval(3600)
            }
        }
    }

    var body: some View {
        Form {
            if inline {
                HStack {
                    Button("Cancel") { close() }
                    Spacer()
                    Button("Save") { save() }.bold().disabled(title.trimmed.isEmpty)
                }.buttonStyle(.borderless)
            }
            Section {
                if action == .edit {
                    TextField("Task title", text: $title, axis: .vertical).font(.title3.bold())
                } else { Text(task.title).font(.headline) }
                if let name = task.area?.name {
                    Text([name, task.project?.title].compactMap { $0 }.joined(separator: " / ")).foregroundStyle(.secondary)
                }
            }
            if action == .move {
                Picker("Area", selection: $area) {
                    Text("No area").tag(nil as LifeArea?)
                    ForEach(data.activeAreas) { Text($0.name).tag(Optional($0)) }
                }.onChange(of: area) { project = nil }
                Picker("Project", selection: $project) {
                    Text("No project").tag(nil as Project?)
                    ForEach(data.projects.filter { $0.area == area && $0.status.schedulesWork }) {
                        Text($0.title).tag(Optional($0))
                    }
                }
                if task.goal != nil && area != task.area { Text("Moving areas removes the linked goal.") }
            } else {
                Section {
                    dateRow("Planned time", $planned)
                    if action == .edit {
                        dateRow("Deadline", $deadline, removable: !task.notify && task.cadence == .never)
                        Stepper("Duration · \(Metrics.duration(minutes))", value: $minutes, in: 5...720, step: 5)
                        Picker("Priority", selection: $priority) {
                            ForEach(Priority.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                    } else if let deadline { LabeledContent("Deadline", value: deadline.formatted()) }
                } footer: { Text("Changing the plan keeps your deadline.") }
                Button("Open full task") { finish?(); workspace.editor = .task(task) }
            }
        }
        .navigationTitle(inline ? "" : action.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !inline {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { close() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(title.trimmed.isEmpty) }
            }
        }
    }
}
