import Charts
import SwiftUI

enum WorkColumn: String, Codable, CaseIterable {
  case backlog = "Backlog"
  case todo = "To do"
  case doing = "In progress"
  case done = "Done"
}

struct ProjectDetails: Codable {
  var symbol = "folder.fill"
  var color = "Orange"
  var start: Date?
  var deadline: Date?
  var priority = Priority.normal
  var pinned = false
  var updated = Date()
  var columns: [UUID: WorkColumn] = [:]
  var dependencies: [UUID: [UUID]] = [:]

  var invalid: Bool {
    guard let start, let deadline else { return false }
    return start.day > deadline.day
  }

  func remapped(_ tasks: [UUID: TaskItem]) -> Self {
    var copy = self
    copy.columns = [:]
    copy.dependencies = [:]
    for (source, column) in columns {
      if let task = tasks[source] { copy.columns[task.id] = column }
    }
    for (source, ids) in dependencies {
      if let task = tasks[source] {
        copy.dependencies[task.id] = ids.compactMap { tasks[$0]?.id }
      }
    }
    return copy
  }

  func canLink(_ task: UUID, to requirement: UUID) -> Bool {
    var stack = [requirement]
    var visited = Set<UUID>()
    while let id = stack.popLast() {
      if id == task { return false }
      if visited.insert(id).inserted { stack += dependencies[id] ?? [] }
    }
    return true
  }

  var tint: Color {
    switch color {
    case "Teal": .teal
    case "Indigo": .indigo
    case "Pink": .pink
    case "Green": .green
    default: .command
    }
  }
}

extension Project {
  var details: ProjectDetails {
    get {
      guard let detailsData,
        let value = try? JSONDecoder().decode(ProjectDetails.self, from: detailsData)
      else {
        return ProjectDetails(updated: .distantPast)
      }
      return value
    }
    set {
      if let bytes = try? JSONEncoder().encode(newValue) { detailsData = bytes }
    }
  }

  var lastActivity: Date {
    max(details.updated, tasks.map { $0.completed ?? $0.created }.max() ?? .distantPast)
  }

  var projectCaption: String {
    let info = details
    let due = info.deadline.map { "Due " + $0.formatted(.dateTime.month().day()) }
    return [status.name, info.priority == .normal ? nil : info.priority.name + " priority", due]
      .compactMap { $0 }.joined(separator: " · ")
  }
}

extension TaskItem {
  var blockers: [TaskItem] {
    guard let project, let ids = project.details.dependencies[id] else { return [] }
    return project.tasks.filter { ids.contains($0.id) && $0.completed == nil }
  }
  var column: WorkColumn {
    completed != nil ? .done : project?.details.columns[id] ?? .todo
  }
}

enum ProjectTemplate: String, CaseIterable {
  case launch = "Product launch"
  case business = "Business project"
  case personal = "Personal project"
  case travel = "Travel planning"
  case home = "Home improvement"
  case content = "Content creation"
  case event = "Event planning"
  var tasks: [String] {
    switch self {
    case .launch: ["Approve final copy", "Test booking form", "Publish site", "Send launch email"]
    case .business: ["Define scope", "Draft proposal", "Review deliverables"]
    case .personal: ["Define outcome", "Plan weekly tasks", "Check progress"]
    case .travel: ["Book flights", "Reserve accommodation", "Pack bags"]
    case .home: ["Set budget", "Compare quotes", "Schedule work"]
    case .content: ["Draft", "Edit", "Publish"]
    case .event: ["Confirm venue", "Invite guests", "Finalize agenda"]
    }
  }
  var milestones: [String] {
    switch self {
    case .launch: ["Design approval", "Site live"]
    case .business: ["Proposal approved", "Delivery"]
    case .personal: ["First review", "Goal reached"]
    case .travel: ["Bookings complete", "Departure"]
    case .home: ["Budget approved", "Final inspection"]
    case .content: ["Draft approved", "Publication"]
    case .event: ["RSVP deadline", "Event day"]
    }
  }
}

struct ProjectDate: View {
  let label: String
  @Binding var date: Date?
  var body: some View {
    if let value = date {
      HStack {
        DatePicker(
          label, selection: Binding(get: { date ?? value }, set: { date = $0 }),
          displayedComponents: .date)
        Button("Remove " + label, systemImage: "xmark.circle") { date = nil }
          .labelStyle(.iconOnly).buttonStyle(.borderless)
      }
    } else {
      Button("Set " + label, systemImage: "calendar.badge.plus") { date = Date().day }
    }
  }
}

struct ProjectOptions: View {
  @Binding var details: ProjectDetails
  @Binding var template: ProjectTemplate?
  let creating: Bool
  @Binding var milestones: [StepItem]
  @Binding var templateTasks: [StepItem]
  var body: some View {
    Section("Project details") {
      if creating {
        NavigationLink {
          ProjectTemplates(template: $template)
        } label: {
          LabeledContent("Template", value: template?.rawValue ?? "Blank project")
        }.onChange(of: template) { old, new in
          if milestones.map(\.title) == (old?.milestones ?? [])
            && milestones.allSatisfy({ $0.deadline == nil && !$0.done })
          {
            milestones = (new?.milestones ?? []).map { StepItem(title: $0) }
          }
          templateTasks = (new?.tasks ?? []).map { StepItem(title: $0) }
        }
      }
      Picker("Icon", selection: $details.symbol) {
        ForEach(
          [
            "folder.fill", "paperplane.fill", "airplane", "house.fill", "briefcase.fill",
            "video.fill", "flag.fill", "lamp.desk.fill",
          ], id: \.self
        ) {
          Image(systemName: $0).foregroundStyle(details.tint).tag($0)
        }
      }
      Picker("Color", selection: $details.color) {
        ForEach(["Orange", "Teal", "Indigo", "Pink", "Green"], id: \.self) { Text($0) }
      }
      Picker("Priority", selection: $details.priority) {
        ForEach(Priority.allCases, id: \.self) { Text($0.name) }
      }
      Toggle("Pin in Projects", isOn: $details.pinned)
      ProjectDate(label: "start date", date: $details.start)
      ProjectDate(label: "deadline", date: $details.deadline)
      if details.invalid { Text("Deadline must follow the start date.").foregroundStyle(.red) }
    }
    if !templateTasks.isEmpty {
      Section("Template tasks") {
        ForEach($templateTasks) { $task in TextField("Task", text: $task.title) }
          .onDelete { templateTasks.remove(atOffsets: $0) }
      }
    }
    if !milestones.isEmpty {
      Section("Milestone dates") {
        ForEach($milestones) { $step in ProjectDate(label: step.title, date: $step.deadline) }
      }
    }
  }
}

struct ProjectTemplates: View {
  @Binding var template: ProjectTemplate?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    List {
      ForEach(ProjectTemplate.allCases, id: \.self) { choice in
        Button {
          template = choice
          dismiss()
        } label: {
          HStack(spacing: 14) {
            Image(systemName: choice.icon).foregroundStyle(Color.command).frame(width: 30)
            VStack(alignment: .leading, spacing: 5) {
              Text(choice.rawValue).font(.headline)
              Text(choice.tasks.joined(separator: " · ")).font(.subheadline).foregroundStyle(
                .secondary)
            }
            Spacer()
            if template == choice { Image(systemName: "checkmark").foregroundStyle(Color.command) }
          }.padding(.vertical, 7)
        }.buttonStyle(.plain)
      }
    }.navigationTitle("Templates").toolbar {
      Button("Blank project") {
        template = nil
        dismiss()
      }
    }
  }
}

extension ProjectTemplate {
  var icon: String {
    switch self {
    case .launch: "paperplane"
    case .business: "briefcase"
    case .personal: "person"
    case .travel: "airplane"
    case .home: "house"
    case .content: "video"
    case .event: "calendar"
    }
  }
}

struct ProjectSummary: View {
  let projects: [Project]
  let now: Date
  var body: some View {
    let tasks = projects.flatMap(\.tasks)
    let done = tasks.filter { $0.completed != nil }.count
    let due =
      tasks.filter { $0.completed == nil }.compactMap(\.due)
      + projects.compactMap { $0.details.deadline }
    let progress = Double(done) / Double(max(tasks.count, 1))
    VStack(alignment: .leading, spacing: 12) {
      Text("\(projects.count) active \(projects.count == 1 ? "project" : "projects")").foregroundStyle(.secondary)
      HStack {
        Text("\(done) of \(tasks.count) \(tasks.count == 1 ? "task" : "tasks")").font(.title3.weight(.semibold))
        Spacer()
        Text(progress, format: .percent.precision(.fractionLength(0))).font(.title.bold())
          .foregroundStyle(Color.command)
      }
      ProgressView(value: progress).tint(.command)
      HStack {
        Text("\(due.filter { $0.day < now.day }.count) overdue").foregroundStyle(Color.command)
        Spacer()
        Text("\(due.filter { $0.day >= now.day && $0.day < now.day.days(7) }.count) due in 7 days")
      }.font(.subheadline)
    }.padding(.vertical, 8)
  }
}

struct ProjectKanban: View {
  @Environment(Workspace.self) var workspace
  @Environment(\.records) var data
  @Environment(\.dynamicTypeSize) var size
  let project: Project
  @State private var selected = WorkColumn.todo
  var body: some View {
    GeometryReader { geo in
      let wide = geo.size.width >= 740 && !size.isAccessibilitySize
      VStack {
        if !wide {
          Picker("Column", selection: $selected) {
            ForEach(WorkColumn.allCases, id: \.self) { Text($0 == .doing ? "Doing" : $0.rawValue) }
          }.pickerStyle(.segmented).padding(.horizontal)
        }
        ScrollViewReader { reader in
          ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
              ForEach(WorkColumn.allCases, id: \.self) { column in
                lane(column).frame(
                  width: wide ? (geo.size.width - 68) / 4 : (size.isAccessibilitySize ? geo.size.width - 32 : max(145, (geo.size.width - 44) / 2))
                ).id(column)
              }
            }.padding(.horizontal).scrollTargetLayout()
          }.clipped().scrollTargetBehavior(.viewAligned)
            .onChange(of: selected, initial: true) {
              if !wide { reader.scrollTo(selected, anchor: selected == .done ? .trailing : .leading) }
            }
        }
      }
    }.navigationTitle("Board").background(Color(uiColor: .systemGroupedBackground))
  }

  private func lane(_ column: WorkColumn) -> some View {
    let items = project.tasks.filter { $0.column == column }.sorted { $0.created < $1.created }
    return VStack(alignment: .leading) {
      Text("\(column.rawValue)  \(items.count)").font(.headline).padding(.vertical).minimumScaleFactor(0.9)
      ScrollView {
        VStack(spacing: 12) {
          ForEach(items) { task in
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Image(
                  systemName: task.blockers.isEmpty
                    ? (column == .done ? "checkmark.circle.fill" : "circle") : "lock.fill"
                ).foregroundStyle(Color.command)
                Spacer()
                Menu {
                  Button("Edit task") { workspace.editor = .task(task) }
                  ForEach(WorkColumn.allCases.filter { $0 != column }, id: \.self) { target in
                    Button("Move to " + target.rawValue) { move(task, to: target) }
                  }
                } label: {
                  Image(systemName: "line.3.horizontal").frame(width: 44, height: 44)
                }.accessibilityLabel("Move " + task.title)
              }
              Text(task.title).font(.headline).fixedSize(horizontal: false, vertical: true)
              if let first = task.blockers.first {
                Text("Waiting on " + first.title).font(.caption)
              } else if let date = task.completed ?? task.due {
                Text(date, style: .date).font(.footnote).foregroundStyle(.secondary)
              }
            }.padding(12).background(
              Color(uiColor: .secondarySystemGroupedBackground),
              in: RoundedRectangle(cornerRadius: 16)
            )
            .draggable(task.id.uuidString)
          }
          if column == .todo {
            Button("Add task", systemImage: "plus") {
              workspace.editor = .task(area: project.area, project: project)
            }
          }
        }
      }
    }.frame(maxHeight: .infinity).contentShape(Rectangle())
      .dropDestination(for: String.self) { ids, _ in
        guard let task = project.tasks.first(where: { $0.id.uuidString == ids.first }) else {
          return false
        }
        move(task, to: column)
        return true
      }
  }

  private func move(_ task: TaskItem, to target: WorkColumn) {
    guard task.column != target else { return }
    if target == .doing && !task.blockers.isEmpty {
      workspace.error = "Complete the linked tasks before starting this one."
      return
    }
    if target == .done || task.completed != nil {
      workspace.toggle(task, in: data)
      if task.completed != nil || target == .done { return }
    }
    var info = project.details
    info.columns[task.id] = target
    info.updated = Date()
    project.details = info
    workspace.save()
  }
}

struct ProjectLinks: View {
  @Environment(Workspace.self) var workspace
  let project: Project
  let task: TaskItem
  @State private var draft = ""
  @State private var parent: UUID?
  private var ordered: [(step: StepItem, level: Int)] {
    var rows: [(StepItem, Int)] = []
    var seen = Set<UUID>()
    func append(_ step: StepItem, _ depth: Int) {
      guard seen.insert(step.id).inserted else { return }
      rows.append((step, depth))
      for child in task.steps where child.parentID == step.id { append(child, depth + 1) }
    }
    for step in task.steps where step.parentID == nil { append(step, 0) }
    for step in task.steps { append(step, 0) }
    return rows
  }
  var body: some View {
    List {
      if let blocker = task.blockers.first {
        Label("Waiting on " + blocker.title, systemImage: "lock.fill").foregroundStyle(
          Color.command)
      }
      Section("Subtasks") {
        if !task.steps.isEmpty {
          let count = task.steps.filter(\.done).count
          Text("\(count) of \(task.steps.count) complete")
          ProgressView(value: Double(count), total: Double(task.steps.count)).tint(.command)
        }
        ForEach(ordered, id: \.step.id) { item in
          Button {
            guard let index = task.steps.firstIndex(where: { $0.id == item.step.id }) else {
              return
            }
            task.steps[index].done.toggle()
            workspace.save()
          } label: {
            Label(item.step.title, systemImage: item.step.done ? "checkmark.circle.fill" : "circle")
          }.padding(.leading, CGFloat(min(item.level, 4)) * 14)
        }
        if !task.steps.isEmpty {
          Picker("Under", selection: $parent) {
            Text("Top level").tag(nil as UUID?)
            ForEach(task.steps) { Text($0.title).tag(Optional($0.id)) }
          }
        }
        TextField("New subtask", text: $draft)
        Button("Add subtask", systemImage: "plus") {
          task.steps.append(StepItem(title: draft.trimmed, parentID: parent))
          if workspace.save() { draft = "" }
        }.disabled(draft.trimmed.isEmpty)
      }
      Section("Depends on") {
        if project.tasks.count < 2 {
          Text("Add another task to link it here.").foregroundStyle(.secondary)
        }
        ForEach(project.tasks.filter { $0.id != task.id }) { other in
          let info = project.details
          let linked = info.dependencies[task.id]?.contains(other.id) == true
          let cycle = !info.canLink(task.id, to: other.id)
          Button {
            var changed = project.details
            if linked {
              changed.dependencies[task.id]?.removeAll { $0 == other.id }
            } else {
              changed.dependencies[task.id, default: []].append(other.id)
            }
            changed.updated = Date()
            project.details = changed
            workspace.save()
          } label: {
            Label(
              other.title
                + (cycle ? " · Circular dependency" : other.completed == nil ? "" : " · Done"),
              systemImage: linked ? "checkmark.circle.fill" : "circle")
          }.disabled(!linked && cycle)
        }
      }
    }.navigationTitle(task.title)
  }
}

extension Project {
  var candidates: [TaskItem] {
    tasks.filter { $0.open && $0.blockers.isEmpty && $0.column != .backlog }
  }
}

struct ProjectPlanner: View {
  @Environment(\.records) var data
  @Environment(Workspace.self) var workspace
  let project: Project
  @State private var selection: UUID?
  @State private var chosen: Date?
  @State private var saved = ""
  private var remaining: [TaskItem] {
    Ranking.ordered(
      project.candidates.filter { $0.planned == nil && $0.continuationStart == nil }, now: data.now)
  }
  var body: some View {
    List {
      let active = project.tasks.filter { $0.completed == nil }
      Text(
        "\(active.count) tasks left · " + Metrics.duration(active.reduce(0) { $0 + $1.minutes })
          + " estimated"
      ).foregroundStyle(.secondary)
      if !saved.isEmpty { Label(saved, systemImage: "checkmark.circle.fill") }
      if let task = remaining.first(where: { $0.id == selection }) ?? remaining.first {
        let slots = data.projectSlots(task, project: project)
        Section {
          Label("Suggested next action", systemImage: "arrow.right.circle").foregroundStyle(
            Color.command)
          VStack(alignment: .leading, spacing: 8) {
            Menu {
              ForEach(remaining) { other in
                Button(other.title) {
                  selection = other.id
                  chosen = nil
                }
              }
            } label: {
              Label(task.title, systemImage: "chevron.up.chevron.down").font(
                .title3.weight(.semibold))
            }.foregroundStyle(.primary)
            Text(Metrics.duration(task.minutes)).foregroundStyle(.secondary)
          }.padding(.vertical, 6)
          ForEach(active.filter { $0.blockers.contains(where: { $0.id == task.id }) }) {
            Text("Unblocks " + $0.title)
          }
          if project.lastActivity != .distantPast && project.lastActivity < data.now.days(-5) {
            Label("No project activity in 5 days", systemImage: "clock")
          }
        }
        Section("Available in the next 7 days") {
          if slots.isEmpty { Text("No open slot fits this task within the project dates.") }
          ForEach(slots) { slot in
            Button {
              chosen = slot.start
            } label: {
              Label(
                slot.start.formatted(date: .abbreviated, time: .shortened) + " – "
                  + slot.end.formatted(date: .omitted, time: .shortened),
                systemImage: (chosen ?? slots.first?.start) == slot.start
                  ? "checkmark.circle.fill" : "circle")
            }
          }
        }
        if let start = slots.first(where: { $0.start == chosen })?.start ?? slots.first?.start {
          Button("Add to Plan", systemImage: "calendar.badge.plus") {
            guard data.projectSlots(task, project: project).contains(where: { $0.start == start }),
              start >= Date()
            else {
              workspace.error = "This time is no longer available. Choose another slot."
              return
            }
            workspace.reschedule(task, to: start, plans: data.plans)
            if task.planned == start { saved = task.title + " · " + start.formatted() }
            chosen = nil
            selection = nil
          }.buttonStyle(CommandActionStyle())
        }
      } else {
        Text("No unscheduled tasks are ready. Check dependencies, status and backlog.")
      }
    }.navigationTitle("Plan next steps")
  }
}

extension Records {
  func projectSlots(_ task: TaskItem, project: Project) -> [TimeWindow] {
    var result: [TimeWindow] = []
    let info = project.details
    guard task.minutes > 0 else { return [] }
    for offset in 0..<7 {
      let day = now.day.days(offset)
      if day < (info.start?.day ?? .distantPast) || day > (info.deadline?.day ?? .distantFuture) {
        continue
      }
      let busy = tasks.filter { $0.open && $0.id != task.id }.compactMap { item -> TimeWindow? in
        guard let date = item.start(on: day) else { return nil }
        return TimeWindow(
          start: date, end: date.addingTimeInterval(Double(item.estimate(on: day)) * 60))
      }
      let length = Double(task.minutes) * 60
      for window in load(on: day).windows {
        var start = Date(
          timeIntervalSince1970: ceil(max(window.start, now).timeIntervalSince1970 / 900) * 900)
        while start.addingTimeInterval(length) <= window.end {
          let end = start.addingTimeInterval(length)
          if !busy.contains(where: { $0.start < end && $0.end > start }) {
            result.append(TimeWindow(start: start, end: end))
            if result.count == 3 { return result }
            break
          }
          start = start.addingTimeInterval(900)
        }
      }
    }
    return result
  }
}

struct ProjectTimeline: View {
  let project: Project
  @Environment(Workspace.self) var workspace
  @Environment(\.records) var data
  @State private var offset = 0
  private var start: Date { data.now.day.days(offset * 7) }
  private var conflicts: [TaskItem] {
    project.tasks.filter { task in
      guard task.completed == nil, let time = task.planned, time >= start, time < start.days(7)
      else { return false }
      let end = time.addingTimeInterval(Double(task.estimate(on: time)) * 60)
      return data.agenda(time).contains { $0.start < end && $0.end > time }
    }
  }
  private func shift(_ task: TaskItem, by days: Int) -> Bool {
    guard days != 0, task.completed == nil else { return false }
    let planned = task.planned?.days(days)
    let due = task.due?.days(days)
    let dates = [planned, due].compactMap { $0?.day }
    let details = project.details
    if dates.contains(where: { $0 < (details.start?.day ?? .distantPast) || $0 > (details.deadline?.day ?? .distantFuture) }) {
      workspace.error = "Choose a day within the project dates."
      return false
    }
    if let time = planned {
      let end = time.addingTimeInterval(Double(task.minutes) * 60)
      guard task.continuationStart == nil,
        !data.agenda(time).contains(where: { $0.start < end && $0.end > time }),
        !data.tasks.contains(where: { other in
          guard other.open, other.id != task.id, let date = other.start(on: time.day) else { return false }
          return date < end && date.addingTimeInterval(Double(other.estimate(on: time.day)) * 60) > time
        })
      else {
        workspace.error = "This move overlaps another item or changes a split task. Tap the task to choose a new time."
        return false
      }
    }
    workspace.changeTask(task, message: "Task dates moved", plans: data.plans) {
      task.planned = planned
      task.due = due
    }
    return true
  }

  private func cell(_ task: TaskItem, index: Int) -> some View {
    let begin = task.planned?.day ?? task.due?.day ?? .distantPast
    let end = max(begin, task.due?.day ?? begin)
    let active = (begin...end).contains(start.days(index))
    let bar = Capsule().fill(active ? project.details.tint : Color.secondary.opacity(0.09))
      .frame(height: 13).frame(minHeight: 32).contentShape(Rectangle())
    return Group {
      if active && task.completed == nil {
        bar.draggable(task.id.uuidString + "/" + String(index))
      } else {
        bar
      }
    }.dropDestination(for: String.self) { items, _ in
      guard let parts = items.first?.split(separator: "/"), parts.count == 2,
        String(parts[0]) == task.id.uuidString, let origin = Int(parts[1]), (0..<7).contains(origin)
      else { return false }
      return shift(task, by: index - origin)
    }
  }

  var body: some View {
    List {
      HStack {
        Button("Previous week", systemImage: "chevron.left") { offset -= 1 }.labelStyle(.iconOnly)
        Spacer()
        Text(
          start.formatted(.dateTime.month().day()) + " – "
            + start.days(6).formatted(.dateTime.month().day().year())
        ).font(.headline)
        Spacer()
        Button("Next week", systemImage: "chevron.right") { offset += 1 }.labelStyle(.iconOnly)
      }.buttonStyle(.borderless)
      Section {
        Grid(horizontalSpacing: 4, verticalSpacing: 18) {
          GridRow {
            Text("Work").foregroundStyle(.secondary)
            ForEach(0..<7, id: \.self) { i in
              Text(start.days(i), format: .dateTime.day()).frame(maxWidth: .infinity)
            }
          }
          ForEach(
            project.tasks.filter { item in
              let first = item.planned ?? item.due ?? .distantFuture
              return first < start.days(7) && max(first, item.due ?? first) >= start
            }
          ) { task in
            GridRow {
              Text(task.title).fixedSize(horizontal: false, vertical: true).frame(
                width: 108, alignment: .leading)
              ForEach(0..<7, id: \.self) { i in
                cell(task, index: i)
              }
            }.contentShape(Rectangle()).onTapGesture { workspace.editor = .task(task) }
          }
          ForEach(
            project.milestones.filter {
              ($0.deadline ?? .distantPast) >= start
                && ($0.deadline ?? .distantFuture) < start.days(7)
            }
          ) { step in
            GridRow {
              Text(step.title).fixedSize(horizontal: false, vertical: true).frame(
                width: 108, alignment: .leading)
              ForEach(0..<7, id: \.self) { i in
                Image(systemName: "diamond.fill").foregroundStyle(Color.command).opacity(
                  step.deadline?.day == start.days(i) ? 1 : 0)
              }
            }
          }
        }.font(.caption).padding(.vertical, 10)
        if let date = project.details.deadline {
          LabeledContent(
            "Project deadline", value: date.formatted(date: .abbreviated, time: .omitted))
        }
        Button("Adjust project & milestone dates", systemImage: "calendar") {
          workspace.editor = .project(project)
        }
      } footer: {
        Text(
          "Drag a bar along its row to move the task, or tap to edit dates. Diamonds mark milestones."
        )
      }
      Section("Calendar conflicts") {
        if conflicts.isEmpty { Text("No overlaps this week").foregroundStyle(.secondary) }
        ForEach(conflicts) { task in
          Button {
            workspace.editor = .task(task)
          } label: {
            Label(task.title + " · Reschedule", systemImage: "exclamationmark.triangle")
          }
        }
      }
      Section("Tasks") {
        ForEach(project.tasks) { task in
          Button(task.title) { workspace.editor = .task(task) }
        }
      }
    }.navigationTitle("Timeline")
  }
}

struct ProjectReport: View {
  @Environment(Workspace.self) private var workspace
  var fromReview = false
  @Environment(\.records) var data
  let project: Project
  var body: some View {
    let tasks = project.tasks
    let done = tasks.filter { $0.completed != nil }.sorted {
      ($0.completed ?? .distantPast) > ($1.completed ?? .distantPast)
    }
    let days = (-6...0).map { data.now.day.days($0) }
    let minutes = ProjectBoard.focusMinutes(
      taskIDs: Set(tasks.map(\.id)), sessions: data.sessions, now: data.now)
    List {
      Section("Last 7 days") {
        Text(project.title).font(.title2.weight(.semibold))
        Chart(days, id: \.self) { day in
          let count = done.filter { $0.completed?.day == day }.count
          BarMark(x: .value("Day", day, unit: .day), y: .value("Completed", count))
            .foregroundStyle(Color.command).cornerRadius(5)
            .annotation(position: .top) { if count > 0 { Text("\(count)").font(.caption) } }
        }.frame(height: 170).padding(.vertical)
      }
      Section("Project time") {
        LabeledContent("Estimated", value: Metrics.duration(tasks.reduce(0) { $0 + $1.minutes }))
        LabeledContent("Logged focus", value: Metrics.duration(minutes))
      }
      if !fromReview {
        Button("Open in Review", systemImage: "chart.bar") {
          workspace.reviewProjectID = project.id
        }
      }
      Section("Completion history") {
        if done.isEmpty { Text("No completed tasks yet.") }
        ForEach(done) { item in
          LabeledContent(item.title, value: item.completed?.formatted() ?? "")
        }
      }
    }.navigationTitle("Project report")
  }
}

struct ProjectRoutes: View {
  let project: Project
  var body: some View {
    Section {
      NavigationLink {
        ProjectKanban(project: project)
      } label: {
        Label("Board", systemImage: "rectangle.split.3x1")
      }
      NavigationLink {
        ProjectTimeline(project: project)
      } label: {
        Label("Timeline", systemImage: "calendar")
      }
      NavigationLink {
        ProjectPlanner(project: project)
      } label: {
        Label("Plan next steps", systemImage: "calendar.badge.plus")
      }
      NavigationLink {
        ProjectReport(project: project)
      } label: {
        Label("Project report", systemImage: "chart.bar")
      }
    }
  }
}
