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

            Button { workspace.editor = .task(task) } label: {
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
                        if !task.steps.isEmpty && (task.due == nil || !showArea) {
                            Text("\(task.steps.filter(\.done).count)/\(task.steps.count)").monospacedDigit()
                        }
                        if let planned = task.planned, !done {
                            Text("Planned \(planned.formatted(date: .omitted, time: .shortened))")
                        }
                        if !done && task.due != nil {
                            if !size.isAccessibilitySize { Spacer(minLength: 0) }
                            Text(dueText).foregroundStyle(task.due! < data.now ? Color.red : .commandSecondary)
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
        }
        .buttonStyle(.pressed)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { confirm = true }
            Button("Edit", systemImage: "pencil") { workspace.editor = .task(task) }.tint(.command)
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
