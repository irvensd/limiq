import SwiftData
import Foundation

enum FirstRun {
    static let defaults = [
        ("Ministry", "book.closed.fill", 0), ("Career", "briefcase.fill", 1),
        ("Business", "building.2.fill", 2), ("Public Speaking", "mic.fill", 3),
        ("Finances", "chart.line.uptrend.xyaxis", 4), ("Health", "heart.fill", 5),
        ("Creative Lab", "paintbrush.fill", 6), ("Personal", "person.fill", 7)
    ]

    static func prepare(_ context: ModelContext, examples: Bool, now: Date = .now) throws {
        guard try context.fetchCount(FetchDescriptor<LifeArea>()) == 0 else { return }
        let areas = defaults.enumerated().map { index, info in
            LifeArea(info.0, info.1, info.2, position: index)
        }
        areas.forEach { context.insert($0) }
        if examples { seed(context, areas, now) }
        try context.save()
    }

    /// Keeps stores created before project status existed. Parked projects remain parked.
    static func reconcile(_ context: ModelContext) throws {
        let projects = try context.fetch(FetchDescriptor<Project>())
        var changed = false
        for project in projects where project.parked && project.statusRaw == ProjectStatus.active.rawValue {
            project.statusRaw = ProjectStatus.parked.rawValue
            changed = true
        }
        if changed { try context.save() }
        try foldExistingSermons(context)
    }

    /// A sermon hub is not offered to everyone. Sermons already on this phone become an ordinary folder once.
    private static func foldExistingSermons(_ context: ModelContext) throws {
        let key = "sermonFolderFolded.\(AppLaunch.storeName)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let sermons = try context.fetch(FetchDescriptor<Sermon>())
        let folders = try context.fetch(FetchDescriptor<CustomWorkspace>())
        guard !sermons.isEmpty, !folders.contains(where: { $0.name == "Sermon Studio" }) else { return }
        let scripture = CustomField(name: "Scripture")
        let stage = CustomField(name: "Stage")
        var fields = [scripture, stage]
        let manuscript = CustomField(name: "Manuscript", kind: .note)
        if sermons.contains(where: { !$0.manuscript.trimmed.isEmpty }) { fields.append(manuscript) }
        let hub = CustomWorkspace("Sermon Studio", symbol: "book.closed.fill", colorIndex: 0, fields: fields)
        context.insert(hub)
        for sermon in sermons {
            var values = [CustomValue(field: scripture.id, text: sermon.scripture), CustomValue(field: stage.id, text: sermon.stage.name)]
            if fields.contains(where: { $0.id == manuscript.id }) {
                values.append(CustomValue(field: manuscript.id, text: sermon.manuscript))
            }
            context.insert(CustomEntry(workspaceID: hub.id, title: sermon.title, values: values.filter { !$0.text.trimmed.isEmpty }))
        }
        try context.save()
    }

    static func loadExamples(_ context: ModelContext, now: Date = .now) throws {
        if try context.fetch(FetchDescriptor<TaskItem>()).contains(where: \.sample) { return }
        var areas = try context.fetch(FetchDescriptor<LifeArea>(sortBy: [SortDescriptor(\.position)]))
        if areas.isEmpty {
            try prepare(context, examples: true, now: now)
            return
        }
        seed(context, areas, now)
        try context.save()
    }

    static func symbol(for name: String) -> (String, Int) {
        if let match = defaults.first(where: { $0.0 == name }) { return (match.1, match.2) }
        return ("circle.grid.2x2.fill", defaults.count)
    }

    static func seed(_ context: ModelContext, _ areas: [LifeArea], _ now: Date) {
        guard !areas.isEmpty else { return }
        func take(_ index: Int) -> LifeArea { areas[min(index, areas.count - 1)] }
        func goal(_ title: String, _ index: Int, _ current: Double, _ target: Double, _ unit: String) -> Goal {
            let goal = Goal(title, area: take(index), current: current, target: target, unit: unit)
            goal.sample = true
            context.insert(goal)
            return goal
        }
        if take(0).name == "Ministry", take(0).role == .ongoing { take(0).role = .strategic }
        let speaking = goal("Speak at 10 events", 3, 6, 10, "talks")
        speaking.pinned = true
        let business = goal("Sign five new clients", 2, 3, 5, "clients")
        _ = goal("Run 100 km this quarter", 5, 72, 100, "km")
        let project = Project("Leadership summit", area: take(3))
        project.sample = true
        project.milestones = [StepItem(title: "Confirm theme", done: true), StepItem(title: "Finish slides"),
                              StepItem(title: "Rehearse on stage")]
        context.insert(project)
        let parked = Project("Conversations on purpose · podcast", area: take(6))
        parked.sample = true
        parked.status = .parked
        context.insert(parked)

        @discardableResult func task(_ title: String, _ index: Int, _ minutes: Int, _ date: Date?,
                                     _ priority: Priority = .normal) -> TaskItem {
            let task = TaskItem(title, area: take(index), due: date)
            task.sample = true
            task.priority = priority
            task.minutes = minutes
            context.insert(task)
            return task
        }
        let proposal = task("Send the client proposal", 2, 30, now.days(-1).at(17), .high)
        proposal.goal = business
        proposal.steps = [StepItem(title: "Confirm scope", done: true), StepItem(title: "Attach pricing")]
        let keynote = task("Refine keynote outline", 3, 45, now.at(20), .high)
        keynote.project = project
        keynote.goal = speaking
        task("Prepare Sunday’s message", 0, 60, now.at(22), .high)
        task("Review monthly budget", 4, 20, now.at(23, 30)).cadence = .monthly
        task("Call the dentist", 7, 10, now.days(1).at(11))
        task("Map the next product launch", 1, 45, now.days(2).at(12))
        task("Pick a trail for Saturday", 7, 15, nil, .low)
        for (title, area, offset) in [("Morning run", 5, 0), ("Check team updates", 1, 0),
                                      ("Read the weekly report", 2, -1), ("Edit the newsletter", 6, -2),
                                      ("Review team goals", 1, -3), ("Visit the outreach team", 0, -5)] {
            let date = now.days(offset)
            task(title, area, 20, date).completed = date
        }
        let focus = FocusSession(start: now.addingTimeInterval(-4500), end: now, subject: "Deep work", area: take(1))
        focus.sample = true
        context.insert(focus)
        let hour = Calendar.current.component(.hour, from: now)
        let first = min(23, max(9, hour + 1))
        for (title, area, start, length) in [
            ("Team check-in", 1, now.at(first), 30), ("Summit rehearsal", 3, now.at(first).addingTimeInterval(3600), 45),
            ("Strength training", 5, now.at(first).addingTimeInterval(9000), 60),
            ("Budget planning", 4, now.days(1).at(10), 30), ("Volunteer huddle", 0, now.days(2).at(18), 60)
        ] {
            let block = ScheduleBlock(title, start: start, end: start.addingTimeInterval(Double(length * 60)), area: take(area))
            block.sample = true
            context.insert(block)
        }
        let note = InboxItem("Explore a mentoring breakfast for new leaders")
        note.sample = true
        context.insert(note)
    }
}
