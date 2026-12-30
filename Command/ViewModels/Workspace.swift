import SwiftUI
import SwiftData

struct Records {
    var areas: [LifeArea] = []
    var projects: [Project] = []
    var tasks: [TaskItem] = []
    var goals: [Goal] = []
    var blocks: [ScheduleBlock] = []
    var sessions: [FocusSession] = []
    var inbox: [InboxItem] = []
    var plans: [DailyPlan] = []
    var routines: [Routine] = []
    var logs: [RoutineLog] = []
    var programs: [TrainingProgram] = []
    var exercises: [Exercise] = []
    var workouts: [WorkoutSession] = []
    var sets: [WorkoutSet] = []
    var marks: [PersonalRecord] = []
    var sermons: [Sermon] = []
    var scriptures: [ScriptureReference] = []
    var outlines: [OutlineSection] = []
    var research: [ResearchNote] = []
    var deliveries: [SermonDelivery] = []
    var hubs: [CustomWorkspace] = []
    var entries: [CustomEntry] = []
    var moments: [EntryMomentRecord] = []
    var shares: [FolderShare] = []
    var events: [Commitment] = []
    var linkedTimes: [UUID: TimeWindow] = [:]
    var now = Date()

    var activeAreas: [LifeArea] { areas.filter { !$0.archived } }
    var activeGoals: [Goal] { goals.filter { $0.area?.archived != true } }
    var ordered: [TaskItem] { Ranking.ordered(tasks, now: now) }
    var deadlines: [TaskItem] { tasks.filter { $0.open && $0.due != nil }.sorted { $0.due! < $1.due! } }
    var running: FocusSession? { sessions.first { $0.start <= now && $0.end > now } }
    var schedule: [Commitment] {
        let local = blocks.filter { $0.area?.archived != true }.map { Commitment.local($0, time: linkedTimes[$0.id]) }
        let stamps = local.map { LocalBlockStamp(title: $0.title, start: $0.start, end: $0.end) }
        return (local + CalendarBridge.withoutMatchingBlocks(events, stamps: stamps)).sorted { $0.start < $1.start }
    }
    func agenda(_ day: Date) -> [Commitment] {
        let interval = DateInterval(start: day.day, end: day.day.days(1))
        let planned = programs.compactMap { occurrence($0, on: day) }
        return (schedule.filter { interval.overlaps($0.start, $0.end) } + planned).sorted { $0.start < $1.start }
    }
    func occurrence(_ program: TrainingProgram, on day: Date) -> Commitment? {
        guard program.weekdays != 0, program.area?.archived != true,
              !workouts.contains(where: { $0.start.day == day.day && $0.programID == program.id }),
              let start = TrainingPlan.nextStart(program, after: day.day.addingTimeInterval(-1)), start.day == day.day else { return nil }
        return Commitment(id: "training-\(program.id)-\(start)", title: program.name, start: start, end: start.addingTimeInterval(Double(program.durationMinutes * 60)))
    }
    var alerts: [AlertRequest] {
        var requests = deadlines.compactMap { task -> AlertRequest? in
            guard task.notify, let due = task.due, due > now else { return nil }
            return AlertRequest(id: task.id.uuidString, title: task.title, date: due)
        }
        if let running {
            requests.insert(AlertRequest(id: "focus", title: "Focus complete · \(running.subject)", date: running.end), at: 0)
        }
        for program in programs {
            guard program.advanceMinutes >= 0, let start = TrainingPlan.nextStart(program, after: now.addingTimeInterval(Double(program.advanceMinutes * 60))) else { continue }
            let when = start.addingTimeInterval(Double(-program.advanceMinutes * 60))
            requests.append(AlertRequest(id: "training.\(program.id.uuidString)", title: program.name, date: when))
        }
        for moment in moments {
            guard moment.notify else { continue }
            let dates = [moment.planned, moment.due].compactMap { $0 }.filter { $0 > now }
            guard let when = dates.min() else { continue }
            let title = entries.first { $0.id == moment.entryID }?.title ?? "Reminder"
            requests.append(AlertRequest(id: "entry.\(moment.entryID.uuidString)", title: title, date: when))
        }
        return requests
    }
    var entryMoments: [EntryMoment] {
        moments.compactMap { record in
            guard let entry = entries.first(where: { $0.id == record.entryID }) else { return nil }
            let hub = hubs.first { $0.id == entry.workspaceID }
            return EntryMoment(entryID: entry.id, workspaceID: entry.workspaceID, title: entry.title,
                               due: record.due, planned: record.planned, notify: record.notify, pinned: record.pinned,
                               symbol: hub?.symbol ?? "square.grid.2x2.fill", folder: hub?.name ?? "")
        }
    }
    var sharedFolders: Set<UUID> { Set(shares.filter(\.showsOnToday).map(\.workspaceID)) }
    var hasSamples: Bool {
        tasks.contains(where: \.sample) || projects.contains(where: \.sample) || goals.contains(where: \.sample)
            || blocks.contains(where: \.sample) || sessions.contains(where: \.sample) || inbox.contains(where: \.sample)
    }
    var openInbox: [InboxItem] { inbox.filter { !$0.archived } }
    var pinnedGoals: [Goal] { activeGoals.filter(\.pinned) }

    func committed(on day: Date) -> [TaskItem] {
        Ledger.committed(tasks: tasks, plans: plans, on: day)
    }

    func estimatedMinutes(on day: Date) -> Int {
        committed(on: day).filter { $0.completed == nil }.reduce(0) {
            $0 + Ledger.remainingEstimate($1, sessions: sessions, on: day, now: now)
        }
    }

    func load(on day: Date) -> DayLoad {
        Capacity.load(on: day, plan: AvailabilityStore.current, commitments: agenda(day),
                      estimated: estimatedMinutes(on: day), asOf: day.day == now.day ? now : nil)
    }
}

extension EnvironmentValues {
    @Entry var records = Records()
}

struct Briefing {
    let priorities: [TaskItem]
    let planned: [TaskItem]
    let suggestions: [TaskItem]
    let overdue: [TaskItem]
    let upcoming: [TaskItem]
    let done: [TaskItem]
    let total: Int
    let focus: Int
    let strategy: Double
    let next: [Commitment]
    let load: DayLoad
    let pinned: [Goal]

    init(_ data: Records) {
        let day = DateInterval(start: data.now.day, end: data.now.day.days(1))
        let ranked = data.ordered
        priorities = Array(ranked.prefix(3))
        let due = data.deadlines
        overdue = due.filter { $0.due! < data.now }
        upcoming = due.filter { $0.due! >= data.now && $0.due! < day.end.days(2) }
        let committed = data.committed(on: data.now)
        planned = committed.filter { $0.completed == nil }
        let committedIDs = Set(committed.map(\.id))
        suggestions = Array(ranked.lazy.filter { !committedIDs.contains($0.id) }.prefix(3))
        done = committed.filter { $0.completed != nil }
        total = committed.count
        focus = Metrics.focusSeconds(data.sessions, in: day, now: data.now) / 60
        let goals = data.activeGoals
        strategy = Metrics.fraction(goals.map(\.progress).reduce(0, +), Double(goals.count))
        next = data.agenda(data.now).filter { $0.end > data.now && !$0.id.hasPrefix("training-") }
        load = data.load(on: data.now)
        pinned = data.pinnedGoals
    }
}

struct WeeklyReport {
    let completed: [TaskItem]
    let unfinished: [TaskItem]
    let focus: Int
    let neglected: [LifeArea]
    let counts: [Int]
    let allocation: [(name: String, minutes: Int, color: Int)]
    let planned: Int
    let actual: Int
    let estimatedDone: Int
    let scheduled: Int
    let neglectedGoals: [Goal]
    let overdue: [TaskItem]

    init(_ data: Records, week: DateInterval) {
        let done = data.tasks.filter { week.includes($0.completed) }
        completed = done.sorted { $0.completed! > $1.completed! }
        let late = data.deadlines.filter { $0.due! < min(data.now, week.end) }
        overdue = late
        let lateIDs = Set(late.map(\.id))
        unfinished = data.deadlines.filter { week.includes($0.due) && !lateIDs.contains($0.id) }
        focus = Metrics.focusSeconds(data.sessions, in: week, now: data.now) / 60
        neglected = data.activeAreas.filter { area in
            let hasWork = data.tasks.contains { $0.area == area && $0.open && ($0.due ?? .distantPast) < week.end }
                || data.activeGoals.contains { $0.area == area && $0.progress < 1 }
                || data.projects.contains { $0.area == area && ($0.status == .active || $0.status == .paused) }
            return area.created < week.end && hasWork && !done.contains { $0.area == area }
                && !data.sessions.contains { $0.area == area && week.overlaps($0.start, min(data.now, $0.end)) }
        }
        counts = (0..<7).map { offset in
            let day = week.start.days(offset)
            return done.filter { Calendar.current.isDate($0.completed!, inSameDayAs: day) }.count
        }
        allocation = data.activeAreas.map { area in
            let blocked = data.blocks.filter { $0.area == area }.reduce(0) { sum, block in
                sum + Self.clipped(block.start, block.end, to: week)
            }
            return (name: area.name, minutes: blocked, color: area.colorIndex)
        }.filter { $0.minutes > 0 }.sorted { $0.minutes > $1.minutes }
        let due = data.tasks.filter { week.includes($0.due) }
        scheduled = data.blocks.reduce(0) { $0 + Self.clipped($1.start, $1.end, to: week) }
        planned = due.reduce(0) { $0 + $1.minutes }
        actual = focus
        estimatedDone = done.reduce(0) { $0 + $1.minutes }
        neglectedGoals = Strategy.inactiveGoals(data.activeGoals, tasks: done, sessions: data.sessions, within: week, now: data.now)
    }

    private static func clipped(_ start: Date, _ end: Date, to week: DateInterval) -> Int {
        let lower = max(start, week.start)
        let upper = min(end, week.end)
        return max(0, Int(upper.timeIntervalSince(lower) / 60))
    }
}

enum Editor: Identifiable {
    case task(TaskItem? = nil, area: LifeArea? = nil, project: Project? = nil, inbox: InboxItem? = nil, date: Date? = nil)
    case quick(TaskItem, TaskAction)
    case area(LifeArea? = nil)
    case project(Project? = nil, area: LifeArea? = nil, inbox: InboxItem? = nil, status: ProjectStatus = .active, suggestion: String = "")
    case goal(Goal? = nil, area: LifeArea)
    case block(ScheduleBlock? = nil, day: Date, title: String = "", protected: Bool = false, slot: TimeWindow? = nil)
    case create(CaptureKind)
    case inbox(InboxItem)
    case focus(TaskItem? = nil), settings, dayPlan
    case routine(Routine? = nil, area: LifeArea? = nil)
    var id: String {
        switch self {
        case .task: "task"
        case .quick: "quick"
        case .area: "area"
        case .project: "project"
        case .goal: "goal"
        case .block: "block"
        case .create(let kind): "create-" + kind.rawValue
        case .inbox: "inbox"
        case .focus: "focus"
        case .settings: "settings"
        case .dayPlan: "dayPlan"
        case .routine: "routine"
        }
    }
}

@Observable @MainActor final class Workspace {
    let context: ModelContext
    let calendar = CalendarService()
    let health = HealthService()
    let reminders = ReminderService()
    var reviewProjectID: UUID?
    var editor: Editor?
    var error: String?
    var now = Date()
    var feedback = 0

    struct TaskUndo {
        let id = UUID()
        let message: String
        let restore: (ModelContext) -> Void
    }
    var taskUndo: TaskUndo?

    func undoTask() {
        guard let action = taskUndo else { return }
        action.restore(context)
        if save() { feedback += 1 }
    }

    private func commitTask(_ message: String, restore: @escaping (ModelContext) -> Void) {
        guard save() else { return }
        feedback += 1
        taskUndo = TaskUndo(message: message, restore: restore)
    }
    private var converted = Set<UUID>()

    init(_ context: ModelContext) { self.context = context }

    // Keep presentation history local. Store only IDs and save dates, never item content.
    private var recentKey: String { "workspaceEdits.\(AppLaunch.storeName)" }
    var editDates: [String: Date] {
        UserDefaults.standard.dictionary(forKey: recentKey) as? [String: Date] ?? [:]
    }

    private func changedIDs() -> [UUID] {
        (context.insertedModelsArray + context.changedModelsArray).compactMap { model in
            switch model {
            case let item as Project: item.id
            case let item as TaskItem: item.id
            case let item as Goal: item.id
            case let item as Routine: item.id
            case let item as InboxItem: item.id
            case let item as CustomEntry: item.id
            default: nil
            }
        }
    }

    @discardableResult func save(close: Bool = false) -> Bool {
        do {
            let edits = changedIDs()
            let progress = FirstStep.pendingProgress(context)
            try context.save()
            taskUndo = nil
            if let progress { UserDefaults.standard.set(progress, forKey: FirstStep.key) }
            now = .now
            if !edits.isEmpty {
                var dates = editDates
                for id in edits { dates[id.uuidString] = now }
                let newest = dates.sorted { $0.value > $1.value }.prefix(40)
                UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) }), forKey: recentKey)
            }
            if close { editor = nil }
            return true
        } catch {
            context.rollback()
            self.error = error.localizedDescription
            return false
        }
    }

    func remove(_ item: any PersistentModel, close: Bool = false) {
        let blockID = (item as? ScheduleBlock)?.id
        context.delete(item)
        if save(close: close), let blockID {
            IntegrationPrefs.unlink(blockID)
        }
    }

    func discard(_ entry: CustomEntry, moments: [EntryMomentRecord]) {
        for moment in moments where moment.entryID == entry.id { context.delete(moment) }
        context.delete(entry)
        save(close: true)
    }

    func discard(_ hub: CustomWorkspace, entries: [CustomEntry], moments: [EntryMomentRecord], shares: [FolderShare]) {
        let ids = Set(entries.filter { $0.workspaceID == hub.id }.map(\.id))
        for moment in moments where ids.contains(moment.entryID) { context.delete(moment) }
        for entry in entries where entry.workspaceID == hub.id { context.delete(entry) }
        for share in shares where share.workspaceID == hub.id { context.delete(share) }
        context.delete(hub)
        save()
    }

    func toggle(_ task: TaskItem, in data: Records) {
        if task.completed == nil {
            if let blocker = task.blockers.first {
                error = "Complete “\(blocker.title)” first."
                return
            }
            let date = Date()
            task.completed = date
            let next = Recurrence.next(task, after: date)
            if let next { context.insert(next) }
            commitTask("Task completed") { context in
                task.completed = nil
                if let next { context.delete(next) }
            }
            return
        } else {
            if let next = data.tasks.first(where: { $0.predecessor == task.id }) {
                guard next.completed == nil else {
                    error = "Reopen the latest completion in this series first."
                    return
                }
                context.delete(next)
            }
            task.completed = nil
        }
        if save() { feedback += 1 }
    }

    func removeExamples(_ data: Records) {
        data.tasks.filter(\.sample).forEach { context.delete($0) }
        data.projects.filter(\.sample).forEach { context.delete($0) }
        data.goals.filter(\.sample).forEach { context.delete($0) }
        data.blocks.filter(\.sample).forEach { context.delete($0) }
        data.sessions.filter(\.sample).forEach { context.delete($0) }
        data.inbox.filter(\.sample).forEach { context.delete($0) }
        save()
    }

    func capture(_ item: InboxItem, due: Date?) -> Bool {
        context.insert(item)
        switch item.kind {
        case .task, .reminder:
            if let due {
                let task = InboxRouting.task(from: item, area: item.area, due: due, notify: item.kind == .reminder)
                context.insert(task)
                item.capturedTask = task
            }
        case .workout:
            let start = Date()
            context.insert(WorkoutSession(item.text, start: start, end: start.addingTimeInterval(3600)))
        case .sermon:
            context.insert(Sermon(item.text, area: item.area))
        case .note, .idea:
            break
        }
        return save()
    }

    @discardableResult
    func keepInInbox(_ item: InboxItem, kind: CaptureKind, area: LifeArea?, due: Date?) -> Bool {
        guard item.modelContext != nil else { return false }
        let wasReminder = item.kind == .reminder
        item.kind = kind
        item.area = area
        if let task = item.capturedTask {
            if task.area?.id != area?.id {
                task.area = area
                task.project = nil
                task.goal = nil
            }
            task.due = due
            if due == nil { task.cadence = .never }
            task.notify = due != nil && (kind == .reminder || (!wasReminder && task.notify))
        } else if kind == .reminder, let due {
            let task = InboxRouting.task(from: item, area: area, due: due, notify: true)
            context.insert(task)
            item.capturedTask = task
        }
        item.inboxDate = item.capturedTask == nil ? due : nil
        return save(close: true)
    }

    func fileTask(_ item: InboxItem, area: LifeArea?, due: Date?, notify: Bool) {
        fileTask(item) { task in
            if task.area?.id != area?.id {
                task.area = area
                task.project = nil
                task.goal = nil
            }
            task.due = due
            task.notify = due != nil && (notify || task.notify)
            if due == nil { task.cadence = .never }
        }
    }

    func fileTask(_ item: InboxItem, update: (TaskItem) -> Void) {
        guard claim(item) else { return }
        let task = item.capturedTask ?? TaskItem(item.text, area: item.area)
        if item.capturedTask == nil { context.insert(task) }
        update(task)
        context.delete(item)
        if !save(close: true) { converted.remove(item.id) }
    }

    func file(_ item: InboxItem, as project: Project) {
        guard claim(item) else { return }
        context.insert(project)
        context.delete(item)
        if !save(close: true) { converted.remove(item.id) }
    }

    private func claim(_ item: InboxItem) -> Bool {
        guard item.modelContext != nil, converted.insert(item.id).inserted else { return false }
        return true
    }

    func applyDraft(_ draft: DayDraft, tasks: [TaskItem], data: Records) {
        guard draft.conflicts.isEmpty, draft.day == data.now.day else { return }
        let before = data.plans.map { ($0, $0.taskIDs) }
        let selected = Set(tasks.map(\.id))
        let removed = data.tasks.filter { $0.open && draft.removed.contains($0.id) && !selected.contains($0.id) }
        let affected = tasks + removed
        let estimates = affected.map { ($0, $0.minutes) }
        let original = affected.map { ($0, $0.planned, $0.planOrder, $0.continuationStart, $0.continuationMinutes) }
        var created = [DailyPlan]()
        for (index, item) in affected.enumerated() {
            let slots = draft.slots.filter { $0.task.id == item.id }
            if item.continuationStart?.day == draft.day, let remaining = item.continuationMinutes {
                item.minutes = remaining
            }
            item.planned = slots.first?.time.start
            item.planOrder = index
            item.continuationStart = slots.dropFirst().first?.time.start
            item.continuationMinutes = slots.dropFirst().first?.time.minutes
        }
        for plan in data.plans where plan.day >= draft.day {
            plan.taskIDs.removeAll { id in affected.contains { $0.id == id } }
        }
        for day in [draft.day, draft.day.days(1)] {
            let items = tasks.filter { item in
                item.start(on: day) != nil || (day == draft.day && draft.untimed.contains { $0.id == item.id })
            }
            if day != draft.day && items.isEmpty { continue }
            let existing = data.plans.first { $0.day == day }
            if day != draft.day && existing == nil { continue } // Automatic plans read task start dates.
            let plan = existing ?? DailyPlan(day: day)
            if existing == nil { context.insert(plan); created.append(plan) }
            if day == draft.day { plan.taskIDs = items.map(\.id) }
            else { plan.taskIDs.append(contentsOf: items.map(\.id)) }
        }
        commitTask("Plan saved") { context in
            for (task, estimate) in estimates { task.minutes = estimate }
            for (task, start, order, second, minutes) in original {
                task.planned = start
                task.planOrder = order
                task.continuationStart = second
                task.continuationMinutes = minutes
            }
            for (plan, ids) in before { plan.taskIDs = ids }
            for plan in created { context.delete(plan) }
        }
        if taskUndo != nil { editor = nil }
    }

    func savePlan(_ tasks: [TaskItem], on day: Date, plans: [DailyPlan]) {
        let start = day.day
        let plan = plans.first { $0.day == start } ?? DailyPlan(day: start)
        if plan.modelContext == nil { context.insert(plan) }
        plan.taskIDs = tasks.map(\.id)
        for (index, task) in tasks.enumerated() { task.planOrder = index }
        save(close: true)
    }

    func place(_ task: TaskItem, at date: Date) {
        task.planned = date
        save()
    }

    func reschedule(_ task: TaskItem, to date: Date, plans: [DailyPlan]) {
        changeTask(task, message: "Task scheduled", plans: plans) {
            task.planned = date
            task.shelved = false
        }
    }

    func changeTask(_ task: TaskItem, message: String, plans: [DailyPlan], apply: () -> Void) {
        let old = (task.title, task.minutes, task.priority, task.due, task.planned, task.shelved)
        let links = (task.area, task.project, task.goal, task.continuationStart, task.continuationMinutes)
        let previous = plans.map { ($0, $0.taskIDs) }
        apply()
        if old.4 != task.planned || old.5 != task.shelved || (old.1 != task.minutes && task.continuationStart != nil) {
            task.continuationStart = nil
            task.continuationMinutes = nil
            for plan in plans {
                if plan.day == task.planned?.day && !task.shelved {
                    if !plan.taskIDs.contains(task.id) { plan.taskIDs.append(task.id) }
                } else if plan.taskIDs.contains(task.id) {
                    plan.taskIDs.removeAll { $0 == task.id }
                }
            }
        }
        commitTask(message) { _ in
            (task.title, task.minutes, task.priority, task.due, task.planned, task.shelved) = old
            (task.area, task.project, task.goal, task.continuationStart, task.continuationMinutes) = links
            for (plan, ids) in previous where plan.taskIDs != ids { plan.taskIDs = ids }
        }
    }

    func delegate(_ task: TaskItem, to person: String) {
        task.delegatedTo = person.trimmed
        save()
    }

    func shelve(_ task: TaskItem) {
        let previous = task.shelved
        task.shelved = true
        commitTask("Task archived") { _ in task.shelved = previous }
    }

    func toggleRoutineStep(_ routine: Routine, step: UUID, on day: Date, logs: [RoutineLog]) {
        let entry = logs.first { $0.routineID == routine.id && $0.day == day.day } ?? RoutineLog(routineID: routine.id, day: day.day)
        if entry.modelContext == nil { context.insert(entry) }
        if let index = entry.doneIDs.firstIndex(of: step) { entry.doneIDs.remove(at: index) }
        else { entry.doneIDs.append(step) }
        entry.finished = Set(entry.doneIDs).isSuperset(of: routine.steps.map(\.id)) && !routine.steps.isEmpty ? Date() : nil
        save()
    }

    func fileNote(_ item: InboxItem, in area: LifeArea) {
        guard claim(item) else { return }
        InboxRouting.appendNote(from: item, to: area)
        context.delete(item)
        if !save(close: true) { converted.remove(item.id) }
    }

    func fileResearch(_ item: InboxItem, sermon: Sermon) {
        guard claim(item) else { return }
        context.insert(ResearchNote(sermonID: sermon.id, text: item.text))
        context.delete(item)
        if !save(close: true) { converted.remove(item.id) }
    }

    @discardableResult func logWorkout(_ program: TrainingProgram) -> WorkoutSession {
        let start = Date()
        let end = start.addingTimeInterval(3600)
        let session = WorkoutSession(program.name, start: start, end: end, programID: program.id)
        context.insert(session)
        for slot in program.slots {
            for _ in 0..<max(1, slot.sets) {
                context.insert(WorkoutSet(sessionID: session.id, exerciseID: slot.exerciseID, reps: slot.reps))
            }
        }
        let block = ScheduleBlock(program.name, start: start, end: end, area: program.area)
        context.insert(block)
        session.blockID = block.id
        save()
        return session
    }

    func addPreparationTask(to sermon: Sermon) {
        let task = TaskItem("Prepare \(sermon.title)", area: sermon.area)
        context.insert(task)
        sermon.taskIDs.append(task.id)
        save()
    }

    func placeOnPlan(_ sermon: Sermon, delivery: SermonDelivery) {
        let start = delivery.date
        let block = ScheduleBlock(sermon.title, start: start, end: start.addingTimeInterval(45 * 60), area: sermon.area)
        context.insert(block)
        delivery.blockID = block.id
        if sermon.stage != .delivered { sermon.stage = .ready }
        save()
    }

    func deleteSermon(_ sermon: Sermon, in data: Records) {
        for item in data.scriptures where item.sermonID == sermon.id { context.delete(item) }
        for item in data.outlines where item.sermonID == sermon.id { context.delete(item) }
        for item in data.research where item.sermonID == sermon.id { context.delete(item) }
        for item in data.deliveries where item.sermonID == sermon.id { context.delete(item) }
        remove(sermon)
    }

    func exportData(_ data: Records) throws -> Data {
        try JSONEncoder().encode(CommandSnapshot(data))
    }

    func importData(_ data: Data) throws {
        let snapshot = try JSONDecoder().decode(CommandSnapshot.self, from: data)
        snapshot.insert(into: context)
        if !save() { throw CocoaError(.fileWriteUnknown) }
    }
}

struct CommandSnapshot: Codable {
    struct Area: Codable {
        var source: UUID; var name: String; var symbol: String; var colorIndex: Int; var position: Int
        var archived: Bool; var notes: String; var resources: String; var role: String; var pinned: Bool
    }
    struct ProjectItem: Codable {
        var source: UUID
        var title: String
        var notes: String
        var status: String
        var role: String
        var area: UUID?
        var milestones: [StepItem]
        var resources: String
        var inheritsRole: Bool
        var details: ProjectDetails?

        enum CodingKeys: String, CodingKey {
            case source, title, notes, status, role, area, milestones, resources, inheritsRole, details
        }

        init(source: UUID, title: String, notes: String, status: String, role: String, area: UUID?, milestones: [StepItem], resources: String, inheritsRole: Bool, details: ProjectDetails? = nil) {
            self.details = details
            self.source = source
            self.title = title
            self.notes = notes
            self.status = status
            self.role = role
            self.area = area
            self.milestones = milestones
            self.resources = resources
            self.inheritsRole = inheritsRole
        }

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            source = try box.decode(UUID.self, forKey: .source)
            title = try box.decode(String.self, forKey: .title)
            notes = try box.decodeIfPresent(String.self, forKey: .notes) ?? ""
            status = try box.decodeIfPresent(String.self, forKey: .status) ?? ProjectStatus.active.rawValue
            role = try box.decodeIfPresent(String.self, forKey: .role) ?? WorkRole.ongoing.rawValue
            area = try box.decodeIfPresent(UUID.self, forKey: .area)
            milestones = try box.decodeIfPresent([StepItem].self, forKey: .milestones) ?? []
            resources = try box.decodeIfPresent(String.self, forKey: .resources) ?? ""
            details = try box.decodeIfPresent(ProjectDetails.self, forKey: .details)
            inheritsRole = try box.decodeIfPresent(Bool.self, forKey: .inheritsRole) ?? false
        }

        func encode(to encoder: Encoder) throws {
            var box = encoder.container(keyedBy: CodingKeys.self)
            try box.encode(source, forKey: .source)
            try box.encode(title, forKey: .title)
            try box.encode(notes, forKey: .notes)
            try box.encode(status, forKey: .status)
            try box.encode(role, forKey: .role)
            try box.encodeIfPresent(area, forKey: .area)
            try box.encode(milestones, forKey: .milestones)
            try box.encode(resources, forKey: .resources)
            try box.encodeIfPresent(details, forKey: .details)
            try box.encode(inheritsRole, forKey: .inheritsRole)
        }
    }
    struct GoalItem: Codable {
        var source: UUID; var title: String; var current: Double; var target: Double; var unit: String
        var pinned: Bool; var area: UUID?
    }
    struct TaskRecord: Codable {
        var source: UUID; var title: String; var notes: String; var minutes: Int; var priority: Int
        var continuationStart: Date?
        var continuationMinutes: Int?
        var due: Date?; var planned: Date?; var cadence: String; var notify: Bool; var steps: [StepItem]
        var area: UUID?; var project: UUID?; var goal: UUID?; var completed: Date?
        var shelved: Bool; var delegatedTo: String
    }
    struct BlockItem: Codable {
        var title: String; var start: Date; var end: Date; var protected: Bool; var area: UUID?
    }
    struct RoutineItem: Codable {
        var source: UUID; var title: String; var area: UUID?; var cadence: String; var weekdays: Int; var steps: [StepItem]
    }
    struct RoutineLogItem: Codable {
        var routine: UUID; var day: Date; var doneIDs: [UUID]; var finished: Date?
    }
    struct InboxRecord: Codable {
        var source: UUID; var text: String; var created: Date; var kind: String; var archived: Bool; var area: UUID?
        var task: UUID?
        var inboxDate: Date?
    }
    struct FocusRecord: Codable {
        var source: UUID; var start: Date; var end: Date; var subject: String; var task: UUID?; var area: UUID?
    }
    struct PlanRecord: Codable {
        var source: UUID; var day: Date; var taskIDs: [UUID]
    }
    struct ExerciseRecord: Codable {
        var source: UUID; var name: String; var notes: String; var unit: String
    }
    struct ProgramRecord: Codable {
        var source: UUID; var name: String; var goal: String; var weekdays: Int; var startMinutes: Int
        var area: UUID?; var slots: [ExerciseSlot]
        var duration: Int?; var advance: Int?; var from: Date?; var until: Date?
    }
    struct WorkoutRecord: Codable {
        var source: UUID; var title: String; var start: Date; var end: Date
        var program: UUID?; var task: UUID?
    }
    struct SetRecord: Codable {
        var session: UUID; var exercise: UUID; var weight: Double; var reps: Int; var completed: Bool
    }
    struct MarkRecord: Codable {
        var exercise: UUID; var value: Double; var session: UUID
    }
    struct SermonRecord: Codable {
        var source: UUID; var title: String; var scripture: String; var stage: String
        var area: UUID?; var taskIDs: [UUID]; var manuscript: String
    }
    struct ScriptureRecord: Codable {
        var sermon: UUID; var reference: String; var note: String
    }
    struct OutlineRecord: Codable {
        var sermon: UUID; var order: Int; var heading: String; var body: String
    }
    struct ResearchRecord: Codable {
        var sermon: UUID; var text: String
    }
    struct DeliveryRecord: Codable {
        var sermon: UUID; var date: Date; var place: String; var recording: String
    }
    struct HubRecord: Codable {
        var source: UUID; var name: String; var symbol: String; var colorIndex: Int; var fields: [CustomField]
    }
    struct EntryRecord: Codable {
        var source: UUID
        var workspace: UUID
        var title: String
        var values: [CustomValue]

        enum CodingKeys: String, CodingKey { case source, workspace, title, values }

        init(source: UUID, workspace: UUID, title: String, values: [CustomValue]) {
            self.source = source
            self.workspace = workspace
            self.title = title
            self.values = values
        }

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            source = try box.decodeIfPresent(UUID.self, forKey: .source) ?? UUID()
            workspace = try box.decode(UUID.self, forKey: .workspace)
            title = try box.decode(String.self, forKey: .title)
            values = try box.decodeIfPresent([CustomValue].self, forKey: .values) ?? []
        }

        func encode(to encoder: Encoder) throws {
            var box = encoder.container(keyedBy: CodingKeys.self)
            try box.encode(source, forKey: .source)
            try box.encode(workspace, forKey: .workspace)
            try box.encode(title, forKey: .title)
            try box.encode(values, forKey: .values)
        }
    }
    struct MomentRecord: Codable {
        var entry: UUID
        var due: Date?
        var planned: Date?
        var notify: Bool
        var pinned: Bool
    }
    struct ShareRecord: Codable {
        var workspace: UUID
        var showsOnToday: Bool
    }
    var areas: [Area]; var projects: [ProjectItem]; var goals: [GoalItem]; var tasks: [TaskRecord]; var blocks: [BlockItem]
    var routines: [RoutineItem]; var routineLogs: [RoutineLogItem]; var inbox: [InboxRecord]
    var sessions: [FocusRecord]; var plans: [PlanRecord]
    var exercises: [ExerciseRecord]; var programs: [ProgramRecord]; var workouts: [WorkoutRecord]
    var workoutSets: [SetRecord]; var marks: [MarkRecord]
    var sermons: [SermonRecord]; var scriptures: [ScriptureRecord]; var outlines: [OutlineRecord]
    var research: [ResearchRecord]; var deliveries: [DeliveryRecord]
    var hubs: [HubRecord]; var entries: [EntryRecord]
    var moments: [MomentRecord]; var shares: [ShareRecord]

    /// Add a stored family here when backup should carry it. `excluded` names what backup leaves out on purpose.
    static let covered = [
        "areas", "projects", "goals", "tasks", "blocks", "routines", "routineLogs", "inbox", "sessions", "plans",
        "exercises", "programs", "workouts", "workoutSets", "marks", "sermons", "scriptures", "outlines", "research", "deliveries",
        "hubs", "entries", "moments", "shares"
    ]
    static let excluded = [
        "Apple Calendar events stay on the device and are not copied.",
        "Module layout, availability, the display name, calendar privacy, and workout matches stay in UserDefaults.",
        "Apple Health readings and imported workouts stay in memory and are not copied.",
        "A workout block id and a sermon delivery block id have no source id, so import leaves them unset."
    ]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case areas, projects, goals, tasks, blocks, routines, routineLogs, inbox, sessions, plans
        case exercises, programs, workouts, workoutSets, marks, sermons, scriptures, outlines, research, deliveries
        case hubs, entries, moments, shares
    }

    init(_ data: Records) {
        areas = data.areas.map {
            Area(source: $0.id, name: $0.name, symbol: $0.symbol, colorIndex: $0.colorIndex, position: $0.position,
                 archived: $0.archived, notes: $0.notes, resources: $0.resources, role: $0.role.rawValue, pinned: $0.pinned)
        }
        projects = data.projects.map {
            ProjectItem(source: $0.id, title: $0.title, notes: $0.notes, status: $0.status.rawValue, role: $0.role.rawValue,
                        area: $0.area?.id, milestones: $0.milestones, resources: $0.resources, inheritsRole: $0.inheritsRole, details: $0.details)
        }
        goals = data.goals.map {
            GoalItem(source: $0.id, title: $0.title, current: $0.current, target: $0.target, unit: $0.unit, pinned: $0.pinned, area: $0.area?.id)
        }
        tasks = data.tasks.map {
            TaskRecord(source: $0.id, title: $0.title, notes: $0.notes, minutes: $0.minutes, priority: $0.priority.rawValue,
                       continuationStart: $0.continuationStart, continuationMinutes: $0.continuationMinutes,
                       due: $0.due, planned: $0.planned, cadence: $0.cadence.rawValue, notify: $0.notify, steps: $0.steps,
                       area: $0.area?.id, project: $0.project?.id, goal: $0.goal?.id, completed: $0.completed,
                       shelved: $0.shelved, delegatedTo: $0.delegatedTo)
        }
        blocks = data.blocks.map { BlockItem(title: $0.title, start: $0.start, end: $0.end, protected: $0.protected, area: $0.area?.id) }
        routines = data.routines.map {
            RoutineItem(source: $0.id, title: $0.title, area: $0.area?.id, cadence: $0.cadence.rawValue, weekdays: $0.weekdays, steps: $0.steps)
        }
        routineLogs = data.logs.map { RoutineLogItem(routine: $0.routineID, day: $0.day, doneIDs: $0.doneIDs, finished: $0.finished) }
        inbox = data.inbox.map {
            InboxRecord(source: $0.id, text: $0.text, created: $0.created, kind: $0.kind.rawValue,
                        archived: $0.archived, area: $0.area?.id, task: $0.capturedTask?.id, inboxDate: $0.inboxDate)
        }
        sessions = data.sessions.map {
            FocusRecord(source: $0.id, start: $0.start, end: $0.end, subject: $0.subject, task: $0.taskID, area: $0.area?.id)
        }
        plans = data.plans.map { PlanRecord(source: $0.id, day: $0.day, taskIDs: $0.taskIDs) }
        exercises = data.exercises.map { ExerciseRecord(source: $0.id, name: $0.name, notes: $0.notes, unit: $0.unit.rawValue) }
        programs = data.programs.map {
            ProgramRecord(source: $0.id, name: $0.name, goal: $0.goal, weekdays: $0.weekdays, startMinutes: $0.startMinutes,
                          area: $0.area?.id, slots: $0.slots, duration: $0.durationMinutes, advance: $0.advanceMinutes, from: $0.repeatStart, until: $0.repeatEnd)
        }
        workouts = data.workouts.map {
            WorkoutRecord(source: $0.id, title: $0.title, start: $0.start, end: $0.end, program: $0.programID, task: $0.taskID)
        }
        workoutSets = data.sets.map {
            SetRecord(session: $0.sessionID, exercise: $0.exerciseID, weight: $0.weight, reps: $0.reps, completed: $0.completed)
        }
        marks = data.marks.map { MarkRecord(exercise: $0.exerciseID, value: $0.value, session: $0.sessionID) }
        sermons = data.sermons.map {
            SermonRecord(source: $0.id, title: $0.title, scripture: $0.scripture, stage: $0.stage.rawValue,
                         area: $0.area?.id, taskIDs: $0.taskIDs, manuscript: $0.manuscript)
        }
        scriptures = data.scriptures.map { ScriptureRecord(sermon: $0.sermonID, reference: $0.reference, note: $0.note) }
        outlines = data.outlines.map { OutlineRecord(sermon: $0.sermonID, order: $0.order, heading: $0.heading, body: $0.body) }
        research = data.research.map { ResearchRecord(sermon: $0.sermonID, text: $0.text) }
        deliveries = data.deliveries.map { DeliveryRecord(sermon: $0.sermonID, date: $0.date, place: $0.place, recording: $0.recording) }
        hubs = data.hubs.map { HubRecord(source: $0.id, name: $0.name, symbol: $0.symbol, colorIndex: $0.colorIndex, fields: $0.fields) }
        entries = data.entries.map { EntryRecord(source: $0.id, workspace: $0.workspaceID, title: $0.title, values: $0.values) }
        let entryIDs = Set(data.entries.map(\.id))
        moments = data.moments.compactMap { record in
            guard entryIDs.contains(record.entryID) else { return nil }
            return MomentRecord(entry: record.entryID, due: record.due, planned: record.planned, notify: record.notify, pinned: record.pinned)
        }
        shares = data.shares.map { ShareRecord(workspace: $0.workspaceID, showsOnToday: $0.showsOnToday) }
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        areas = try box.decodeIfPresent([Area].self, forKey: .areas) ?? []
        projects = try box.decodeIfPresent([ProjectItem].self, forKey: .projects) ?? []
        goals = try box.decodeIfPresent([GoalItem].self, forKey: .goals) ?? []
        tasks = try box.decodeIfPresent([TaskRecord].self, forKey: .tasks) ?? []
        blocks = try box.decodeIfPresent([BlockItem].self, forKey: .blocks) ?? []
        routines = try box.decodeIfPresent([RoutineItem].self, forKey: .routines) ?? []
        routineLogs = try box.decodeIfPresent([RoutineLogItem].self, forKey: .routineLogs) ?? []
        inbox = try box.decodeIfPresent([InboxRecord].self, forKey: .inbox) ?? []
        sessions = try box.decodeIfPresent([FocusRecord].self, forKey: .sessions) ?? []
        plans = try box.decodeIfPresent([PlanRecord].self, forKey: .plans) ?? []
        exercises = try box.decodeIfPresent([ExerciseRecord].self, forKey: .exercises) ?? []
        programs = try box.decodeIfPresent([ProgramRecord].self, forKey: .programs) ?? []
        workouts = try box.decodeIfPresent([WorkoutRecord].self, forKey: .workouts) ?? []
        workoutSets = try box.decodeIfPresent([SetRecord].self, forKey: .workoutSets) ?? []
        marks = try box.decodeIfPresent([MarkRecord].self, forKey: .marks) ?? []
        sermons = try box.decodeIfPresent([SermonRecord].self, forKey: .sermons) ?? []
        scriptures = try box.decodeIfPresent([ScriptureRecord].self, forKey: .scriptures) ?? []
        outlines = try box.decodeIfPresent([OutlineRecord].self, forKey: .outlines) ?? []
        research = try box.decodeIfPresent([ResearchRecord].self, forKey: .research) ?? []
        deliveries = try box.decodeIfPresent([DeliveryRecord].self, forKey: .deliveries) ?? []
        hubs = try box.decodeIfPresent([HubRecord].self, forKey: .hubs) ?? []
        entries = try box.decodeIfPresent([EntryRecord].self, forKey: .entries) ?? []
        moments = try box.decodeIfPresent([MomentRecord].self, forKey: .moments) ?? []
        shares = try box.decodeIfPresent([ShareRecord].self, forKey: .shares) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(areas, forKey: .areas)
        try box.encode(projects, forKey: .projects)
        try box.encode(goals, forKey: .goals)
        try box.encode(tasks, forKey: .tasks)
        try box.encode(blocks, forKey: .blocks)
        try box.encode(routines, forKey: .routines)
        try box.encode(routineLogs, forKey: .routineLogs)
        try box.encode(inbox, forKey: .inbox)
        try box.encode(sessions, forKey: .sessions)
        try box.encode(plans, forKey: .plans)
        try box.encode(exercises, forKey: .exercises)
        try box.encode(programs, forKey: .programs)
        try box.encode(workouts, forKey: .workouts)
        try box.encode(workoutSets, forKey: .workoutSets)
        try box.encode(marks, forKey: .marks)
        try box.encode(sermons, forKey: .sermons)
        try box.encode(scriptures, forKey: .scriptures)
        try box.encode(outlines, forKey: .outlines)
        try box.encode(research, forKey: .research)
        try box.encode(deliveries, forKey: .deliveries)
        try box.encode(hubs, forKey: .hubs)
        try box.encode(entries, forKey: .entries)
        try box.encode(moments, forKey: .moments)
        try box.encode(shares, forKey: .shares)
    }

    func insert(into context: ModelContext) {
        var areasBySource: [UUID: LifeArea] = [:]
        var projectsBySource: [UUID: Project] = [:]
        var goalsBySource: [UUID: Goal] = [:]
        var tasksBySource: [UUID: TaskItem] = [:]
        var routinesBySource: [UUID: Routine] = [:]
        for item in areas {
            let area = LifeArea(item.name, item.symbol, item.colorIndex, position: item.position)
            area.archived = item.archived
            area.notes = item.notes
            area.resources = item.resources
            area.role = WorkRole(rawValue: item.role) ?? .ongoing
            area.pinned = item.pinned
            context.insert(area)
            areasBySource[item.source] = area
        }
        for item in projects {
            let project = Project(item.title, area: item.area.flatMap { areasBySource[$0] })
            project.notes = item.notes
            project.resources = item.resources
            project.status = ProjectStatus(rawValue: item.status) ?? .active
            project.role = WorkRole(rawValue: item.role) ?? .ongoing
            project.inheritsRole = item.inheritsRole
            project.milestones = item.milestones
            context.insert(project)
            projectsBySource[item.source] = project
        }
        for item in goals {
            guard let area = item.area.flatMap({ areasBySource[$0] }) else { continue }
            let goal = Goal(item.title, area: area, current: item.current, target: item.target, unit: item.unit)
            goal.pinned = item.pinned
            context.insert(goal)
            goalsBySource[item.source] = goal
        }
        for item in tasks {
            let task = TaskItem(item.title, area: item.area.flatMap { areasBySource[$0] }, due: item.due)
            task.notes = item.notes
            task.minutes = item.minutes
            task.priority = Priority(rawValue: item.priority) ?? .normal
            task.planned = item.planned
            task.continuationStart = item.continuationStart
            task.continuationMinutes = item.continuationMinutes
            task.cadence = Cadence(rawValue: item.cadence) ?? .never
            task.notify = item.notify
            task.steps = item.steps.copiedSteps()
            task.project = item.project.flatMap { projectsBySource[$0] }
            task.goal = item.goal.flatMap { goalsBySource[$0] }
            task.completed = item.completed
            task.shelved = item.shelved
            task.delegatedTo = item.delegatedTo
            context.insert(task)
            tasksBySource[item.source] = task
        }
        for item in projects {
            if let details = item.details {
                projectsBySource[item.source]?.details = details.remapped(tasksBySource)
            }
        }
        for item in blocks {
            let block = ScheduleBlock(item.title, start: item.start, end: item.end, area: item.area.flatMap { areasBySource[$0] })
            block.protected = item.protected
            context.insert(block)
        }
        for item in routines {
            let routine = Routine(item.title, area: item.area.flatMap { areasBySource[$0] })
            routine.cadence = Cadence(rawValue: item.cadence) ?? .daily
            routine.weekdays = item.weekdays
            routine.steps = item.steps
            context.insert(routine)
            routinesBySource[item.source] = routine
        }
        for item in routineLogs {
            guard let routine = routinesBySource[item.routine] else { continue }
            let log = RoutineLog(routineID: routine.id, day: item.day)
            log.doneIDs = item.doneIDs
            log.finished = item.finished
            context.insert(log)
        }
        for item in inbox {
            let entry = InboxItem(item.text, kind: CaptureKind(rawValue: item.kind) ?? .idea)
            entry.created = item.created
            entry.archived = item.archived
            entry.area = item.area.flatMap { areasBySource[$0] }
            entry.capturedTask = item.task.flatMap { tasksBySource[$0] }
            entry.inboxDate = item.inboxDate
            context.insert(entry)
        }
        for item in sessions {
            let session = FocusSession(start: item.start, end: item.end, subject: item.subject, area: item.area.flatMap { areasBySource[$0] })
            session.taskID = item.task.flatMap { tasksBySource[$0]?.id }
            context.insert(session)
        }
        for item in plans {
            let ids = item.taskIDs.compactMap { tasksBySource[$0]?.id }
            if !item.taskIDs.isEmpty && ids.isEmpty { continue }
            let plan = DailyPlan(day: item.day)
            plan.taskIDs = ids
            context.insert(plan)
        }
        var exercisesBySource: [UUID: Exercise] = [:]
        var programsBySource: [UUID: TrainingProgram] = [:]
        var workoutsBySource: [UUID: WorkoutSession] = [:]
        var sermonsBySource: [UUID: Sermon] = [:]
        for item in exercises {
            let exercise = Exercise(item.name, unit: LoadUnit(rawValue: item.unit) ?? .pounds)
            exercise.notes = item.notes
            context.insert(exercise)
            exercisesBySource[item.source] = exercise
        }
        for item in programs {
            let program = TrainingProgram(item.name, area: item.area.flatMap { areasBySource[$0] })
            program.goal = item.goal
            program.weekdays = item.weekdays
            program.durationMinutes = min(360, max(5, item.duration ?? 45))
            program.advanceMinutes = min(60, max(-1, item.advance ?? 0))
            program.repeatStart = item.from
            program.repeatEnd = item.until
            program.startMinutes = item.startMinutes
            program.slots = item.slots.compactMap { slot in
                guard let exercise = exercisesBySource[slot.exerciseID] else { return nil }
                return ExerciseSlot(id: slot.id, exerciseID: exercise.id, sets: slot.sets, reps: slot.reps)
            }
            context.insert(program)
            programsBySource[item.source] = program
        }
        for item in workouts {
            let session = WorkoutSession(item.title, start: item.start, end: item.end, programID: item.program.flatMap { programsBySource[$0]?.id })
            session.taskID = item.task.flatMap { tasksBySource[$0]?.id }
            context.insert(session)
            workoutsBySource[item.source] = session
        }
        for item in workoutSets {
            guard let session = workoutsBySource[item.session], let exercise = exercisesBySource[item.exercise] else { continue }
            let set = WorkoutSet(sessionID: session.id, exerciseID: exercise.id, reps: item.reps)
            set.weight = item.weight
            set.completed = item.completed
            context.insert(set)
        }
        for item in marks {
            guard let exercise = exercisesBySource[item.exercise], let session = workoutsBySource[item.session] else { continue }
            context.insert(PersonalRecord(exerciseID: exercise.id, value: item.value, sessionID: session.id))
        }
        for item in sermons {
            let sermon = Sermon(item.title, area: item.area.flatMap { areasBySource[$0] })
            sermon.scripture = item.scripture
            sermon.stage = SermonStage(rawValue: item.stage) ?? .idea
            sermon.manuscript = item.manuscript
            sermon.taskIDs = item.taskIDs.compactMap { tasksBySource[$0]?.id }
            context.insert(sermon)
            sermonsBySource[item.source] = sermon
        }
        for item in scriptures {
            guard let sermon = sermonsBySource[item.sermon] else { continue }
            context.insert(ScriptureReference(sermonID: sermon.id, reference: item.reference, note: item.note))
        }
        for item in outlines {
            guard let sermon = sermonsBySource[item.sermon] else { continue }
            context.insert(OutlineSection(sermonID: sermon.id, order: item.order, heading: item.heading, body: item.body))
        }
        for item in research {
            guard let sermon = sermonsBySource[item.sermon] else { continue }
            context.insert(ResearchNote(sermonID: sermon.id, text: item.text))
        }
        for item in deliveries {
            guard let sermon = sermonsBySource[item.sermon] else { continue }
            let delivery = SermonDelivery(sermonID: sermon.id, date: item.date)
            delivery.place = item.place
            delivery.recording = item.recording
            context.insert(delivery)
        }
        var hubsBySource: [UUID: CustomWorkspace] = [:]
        for item in hubs {
            let hub = CustomWorkspace(item.name, symbol: item.symbol, colorIndex: item.colorIndex, fields: item.fields)
            context.insert(hub)
            hubsBySource[item.source] = hub
        }
        var entriesBySource: [UUID: CustomEntry] = [:]
        for item in entries {
            guard let hub = hubsBySource[item.workspace] else { continue }
            let entry = CustomEntry(workspaceID: hub.id, title: item.title, values: item.values)
            context.insert(entry)
            entriesBySource[item.source] = entry
        }
        for item in moments {
            guard let entry = entriesBySource[item.entry] else { continue }
            let moment = EntryMomentRecord(entryID: entry.id)
            moment.due = item.due
            moment.planned = item.planned
            moment.notify = item.notify
            moment.pinned = item.pinned
            context.insert(moment)
        }
        for item in shares {
            guard let hub = hubsBySource[item.workspace] else { continue }
            context.insert(FolderShare(workspaceID: hub.id, showsOnToday: item.showsOnToday))
        }
    }
}

/// Only new, blank workspaces enroll. A missing key preserves the legacy dashboard.
enum FirstStep: Int, CaseIterable {
    case task = 1, capture = 2, project = 4, block = 8, complete = 16

    static var key: String { "firstSteps.\(AppLaunch.storeName)" }
    static var all: Int { allCases.reduce(0) { $0 | $1.rawValue } }
    static let dismissed = 32

    static func pendingProgress(_ context: ModelContext) -> Int? {
        guard let current = UserDefaults.standard.object(forKey: key) as? Int,
              current < all else { return nil }
        var result = current
        for model in context.insertedModelsArray {
            switch model {
            case let item as TaskItem where !item.sample: result |= task.rawValue
            case let item as InboxItem where !item.sample: result |= capture.rawValue
            case let item as Project where !item.sample: result |= project.rawValue
            case let item as ScheduleBlock where !item.sample: result |= block.rawValue
            default: break
            }
        }
        for case let item as TaskItem in context.changedModelsArray + context.insertedModelsArray
            where !item.sample && item.completed != nil {
            result |= complete.rawValue
        }
        return result == current ? nil : result
    }
}
