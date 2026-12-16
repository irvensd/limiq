import Foundation
import SwiftData

extension Date {
    func days(_ count: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: count, to: self) ?? self
    }
    var day: Date { Calendar.current.startOfDay(for: self) }
    var week: DateInterval {
        Calendar.current.dateInterval(of: .weekOfYear, for: self)
            ?? DateInterval(start: day, end: day.days(7))
    }
    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: self) ?? self
    }
}

extension DateInterval {
    func includes(_ date: Date?) -> Bool {
        guard let date else { return false }
        return start <= date && date < end
    }

    func overlaps(_ from: Date, _ to: Date) -> Bool {
        from < to && from < end && start < to
    }
}

enum Ranking {
    static func score(_ task: TaskItem, now: Date) -> Int {
        var value = task.priority.rawValue * 20
        if task.classification == .strategic { value += 6 }
        if let goal = task.goal, goal.progress < 1 { value += goal.pinned ? 32 : 18 }
        value += min(12, 180 / max(1, task.minutes))
        if let deadline = task.due {
            let hours = deadline.timeIntervalSince(now) / 3600
            if hours < 0 { value += 110 + min(20, Int(-hours / 24)) }
            else if hours <= 24 { value += 80 - Int(hours) }
            else if hours <= 168 { value += 40 - Int(hours / 6) }
        }
        return value
    }

    static func reason(_ task: TaskItem, now: Date) -> String {
        var parts: [String] = []
        if let due = task.due, due < now { parts.append("Overdue") }
        else if let due = task.due, due.timeIntervalSince(now) <= 24 * 3600 { parts.append("Due within a day") }
        if task.priority == .critical { parts.append("Critical priority") }
        else if task.priority == .high { parts.append("High priority") }
        if task.classification == .strategic { parts.append("Strategic priority") }
        if task.goal?.pinned == true { parts.append("Pinned objective") }
        if task.minutes <= 30 { parts.append("Short enough for an open window") }
        return parts.isEmpty ? "Open commitment" : parts.joined(separator: " · ")
    }

    static func ordered(_ tasks: [TaskItem], now: Date) -> [TaskItem] {
        tasks.filter(\.open).map { ($0, score($0, now: now)) }.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            if $0.0.due != $1.0.due { return ($0.0.due ?? .distantFuture) < ($1.0.due ?? .distantFuture) }
            return $0.0.created < $1.0.created
        }.map(\.0)
    }
}

enum Recurrence {
    static func next(_ task: TaskItem, after completion: Date, calendar: Calendar = .current) -> TaskItem? {
        guard let due = task.due else { return nil }
        let component: Calendar.Component
        switch task.cadence {
        case .never: return nil
        case .daily: component = .day
        case .weekly: component = .weekOfYear
        case .monthly: component = .month
        case .yearly: component = .year
        }
        // Offset from the original deadline, not the completion time.
        var count = max(1, calendar.dateComponents([component], from: due, to: completion).value(for: component) ?? 1)
        while let date = calendar.date(byAdding: component, value: count, to: due) {
            if date > completion {
                let copy = TaskItem(task.title, area: task.area, due: date)
                copy.priority = task.priority
                copy.cadence = task.cadence
                copy.notify = task.notify
                copy.minutes = task.minutes
                copy.project = task.project
                copy.goal = task.goal
                copy.notes = task.notes
                copy.steps = task.steps.map { StepItem(title: $0.title) }
                copy.sample = task.sample
                copy.predecessor = task.id
                return copy
            }
            count += 1
        }
        return nil
    }
}

enum Metrics {
    static func fraction(_ value: Double, _ target: Double) -> Double {
        target > 0 ? min(1, max(0, value / target)) : 0
    }

    static func focusSeconds(_ sessions: [FocusSession], in interval: DateInterval, now: Date) -> Int {
        Int(sessions.reduce(0.0) { sum, session in
            let start = max(interval.start, session.start)
            return sum + max(0, min(now, interval.end, session.end).timeIntervalSince(start))
        })
    }

    static func duration(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes)m" }
        return "\(minutes / 60)h" + (minutes % 60 == 0 ? "" : " \(minutes % 60)m")
    }
}

struct Commitment: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    var block: ScheduleBlock?
    var allDay = false
    var protected = false

    static func local(_ block: ScheduleBlock) -> Self {
        Self(id: block.id.uuidString, title: block.title, start: block.start, end: block.end,
             block: block, protected: block.protected)
    }

    func conflicts(start from: Date, end to: Date) -> Bool {
        !allDay && end > start && DateInterval(start: start, end: end).overlaps(from, to)
    }
}

enum ScheduleSettings {
    static var workStart: Int { value("workStart", 8) }
    static var workEnd: Int { value("workEnd", 18) }
    static var protectStart: Int { value("protectStart", 21) }
    static var protectEnd: Int { value("protectEnd", 22) }
    private static func value(_ key: String, _ fallback: Int) -> Int {
        UserDefaults.standard.object(forKey: key) as? Int ?? fallback
    }
}

enum AvailabilityKind: String, Codable, CaseIterable {
    case professional, personal, strategic, protected
    var name: String { ["Professional", "Personal", "Strategic", "Protected"][Self.allCases.firstIndex(of: self) ?? 0] }
    var opensTime: Bool { self != .protected }
}

struct AvailabilityWindow: Codable, Equatable, Identifiable {
    var id = UUID()
    var weekday: Int
    var start: Int
    var end: Int
    var kind = AvailabilityKind.professional
}

struct DayOverride: Codable, Equatable, Identifiable {
    var id = UUID()
    var day: Date
    var closed = false
    var windows: [AvailabilityWindow] = []
}

struct AvailabilityPlan: Codable, Equatable {
    var windows: [AvailabilityWindow] = []
    var overrides: [DayOverride] = []
    var restDays = 0

    static func legacy(workStart: Int, workEnd: Int, protectStart: Int, protectEnd: Int) -> Self {
        var windows: [AvailabilityWindow] = []
        for weekday in 0..<7 {
            windows.append(AvailabilityWindow(weekday: weekday, start: workStart * 60, end: workEnd * 60, kind: .professional))
            if protectEnd > protectStart {
                windows.append(AvailabilityWindow(weekday: weekday, start: protectStart * 60, end: protectEnd * 60, kind: .protected))
            }
        }
        return AvailabilityPlan(windows: windows)
    }

    func resolved(on day: Date, calendar: Calendar) -> (closed: Bool, windows: [AvailabilityWindow]) {
        let start = calendar.startOfDay(for: day)
        if let override = overrides.first(where: { calendar.isDate($0.day, inSameDayAs: start) }) {
            return (override.closed, override.closed ? [] : override.windows)
        }
        let bit = Self.weekdayIndex(start, calendar)
        if restDays & (1 << bit) != 0 { return (true, []) }
        return (false, windows.filter { $0.weekday == bit })
    }

    static func weekdayIndex(_ day: Date, _ calendar: Calendar) -> Int {
        let weekday = calendar.component(.weekday, from: day)
        return weekday == 1 ? 6 : weekday - 2
    }
}

enum AvailabilityStore {
    static var current: AvailabilityPlan {
        guard let data = UserDefaults.standard.data(forKey: key),
              let plan = try? JSONDecoder().decode(AvailabilityPlan.self, from: data) else {
            return .legacy(workStart: ScheduleSettings.workStart, workEnd: ScheduleSettings.workEnd,
                           protectStart: ScheduleSettings.protectStart, protectEnd: ScheduleSettings.protectEnd)
        }
        return plan
    }

    static func save(_ plan: AvailabilityPlan) {
        if let data = try? JSONEncoder().encode(plan) { UserDefaults.standard.set(data, forKey: key) }
    }

    private static var key: String { "availabilityPlan.\(AppLaunch.storeName)" }
}

struct DayLoad: Equatable {
    var workable: Int
    var available: Int
    var scheduled: Int
    var scheduledOutside: Int
    var allDay: Int
    var estimated: Int
    var conflicts: Int
    var windows: [TimeWindow]
    var total: Int = 0
    var overloaded: Bool { estimated > available }
    var reason: String {
        if total == 0 { return "No availability is set for this day." }
        if overloaded {
            let booked = scheduled > 0 ? " \(Metrics.duration(scheduled)) is already scheduled." : ""
            return "\(Metrics.duration(estimated)) of unscheduled work exceeds the \(Metrics.duration(available)) still open.\(booked) Today’s availability is \(Metrics.duration(total))."
        }
        return "\(Metrics.duration(available)) still open of \(Metrics.duration(total)). \(Metrics.duration(scheduled)) is scheduled and \(Metrics.duration(estimated)) is unscheduled."
    }
}

struct TimeWindow: Equatable, Identifiable {
    var start: Date
    var end: Date
    var id: Date { start }
    var minutes: Int { max(0, Int(end.timeIntervalSince(start) / 60)) }
}

enum Capacity {
    static func load(on day: Date, workStart: Int, workEnd: Int, protectStart: Int, protectEnd: Int,
                     commitments: [Commitment], estimated: Int, asOf: Date? = nil, calendar: Calendar = .current) -> DayLoad {
        guard workEnd > workStart, workStart >= 0, workEnd <= 24 else {
            return DayLoad(workable: 0, available: 0, scheduled: 0, scheduledOutside: 0, allDay: commitments.filter(\.allDay).count,
                           estimated: max(0, estimated), conflicts: overlapCount(commitments), windows: [])
        }
        let plan = AvailabilityPlan.legacy(workStart: workStart, workEnd: workEnd, protectStart: protectStart, protectEnd: protectEnd)
        return load(on: day, plan: plan, commitments: commitments, estimated: estimated, asOf: asOf, calendar: calendar)
    }

    static func load(on day: Date, plan: AvailabilityPlan, commitments: [Commitment], estimated: Int,
                     asOf: Date? = nil, calendar: Calendar = .current) -> DayLoad {
        let conflicts = overlapCount(commitments)
        let origin = calendar.startOfDay(for: day)
        let empty = DayLoad(workable: 0, available: 0, scheduled: 0, scheduledOutside: 0, allDay: commitments.filter(\.allDay).count,
                            estimated: max(0, estimated), conflicts: conflicts, windows: [])
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: origin) else { return empty }
        let span = max(1, calendar.dateComponents([.minute], from: origin, to: nextDay).minute ?? 1440)
        func floorIndex(_ date: Date) -> Int { calendar.dateComponents([.minute], from: origin, to: date).minute ?? 0 }
        func ceilIndex(_ date: Date) -> Int {
            let whole = floorIndex(date)
            let mark = calendar.date(byAdding: .minute, value: whole, to: origin) ?? date
            return date > mark ? whole + 1 : whole
        }
        func paint(_ start: Date, _ end: Date, into mask: inout [Bool]) {
            let first = max(0, min(span, floorIndex(start)))
            let last = max(0, min(span, ceilIndex(end)))
            guard last > first else { return }
            for minute in first..<last { mask[minute] = true }
        }
        func clock(_ minutes: Int) -> Date? {
            guard (0..<(24 * 60)).contains(minutes) else { return nil }
            var parts = calendar.dateComponents([.year, .month, .day], from: origin)
            parts.hour = minutes / 60
            parts.minute = minutes % 60
            parts.second = 0
            return calendar.date(from: parts)
        }
        var open = [Bool](repeating: false, count: span)
        var personal = [Bool](repeating: false, count: span)
        func paintKind(_ start: Date, _ end: Date, _ kind: AvailabilityKind) {
            var scratch = [Bool](repeating: false, count: span)
            paint(start, end, into: &scratch)
            for minute in 0..<span where scratch[minute] {
                if kind.opensTime { open[minute] = true } else { personal[minute] = true }
            }
        }
        let today = plan.resolved(on: origin, calendar: calendar)
        if !today.closed {
            for window in today.windows {
                if window.end > window.start, let start = clock(window.start), let end = clock(window.end) {
                    paintKind(start, end, window.kind)
                } else if window.end < window.start, let start = clock(window.start) {
                    paintKind(start, nextDay, window.kind)
                }
            }
            if let previous = calendar.date(byAdding: .day, value: -1, to: origin) {
                let prior = plan.resolved(on: previous, calendar: calendar)
                if !prior.closed {
                    for window in prior.windows where window.end < window.start {
                        if let end = clock(window.end) { paintKind(origin, end, window.kind) }
                    }
                }
            }
        }
        var busy = [Bool](repeating: false, count: span)
        for item in commitments where !item.allDay && item.end > item.start {
            if item.protected { paint(item.start, item.end, into: &personal) }
            else { paint(item.start, item.end, into: &busy) }
        }
        let cursor = max(0, min(span, floorIndex(asOf ?? origin)))
        var total = 0, workable = 0, available = 0, scheduled = 0, outside = 0
        for minute in 0..<span {
            let usable = open[minute] && !personal[minute]
            if usable { total += 1 }
            if minute >= cursor && usable { workable += 1 }
            if busy[minute] && !personal[minute] {
                if usable { scheduled += 1 } else { outside += 1 }
            }
        }
        var windows: [TimeWindow] = []
        var windowStart: Date?
        guard cursor < span else {
            return DayLoad(workable: workable, available: 0, scheduled: scheduled, scheduledOutside: outside,
                           allDay: commitments.filter(\.allDay).count, estimated: max(0, estimated), conflicts: conflicts, windows: [], total: total)
        }
        for minute in cursor..<span {
            let free = open[minute] && !personal[minute] && !busy[minute]
            if free { available += 1 }
            let moment = calendar.date(byAdding: .minute, value: minute, to: origin) ?? origin
            if free && windowStart == nil { windowStart = moment }
            if !free, let start = windowStart {
                if let end = calendar.date(byAdding: .minute, value: minute, to: origin), end.timeIntervalSince(start) >= 15 * 60 {
                    windows.append(TimeWindow(start: start, end: end))
                }
                windowStart = nil
            }
        }
        if let start = windowStart, let end = calendar.date(byAdding: .minute, value: span, to: origin),
           end.timeIntervalSince(start) >= 15 * 60 {
            windows.append(TimeWindow(start: start, end: end))
        }
        return DayLoad(workable: workable, available: available, scheduled: scheduled, scheduledOutside: outside,
                       allDay: commitments.filter(\.allDay).count, estimated: max(0, estimated), conflicts: conflicts, windows: windows, total: total)
    }

    static func overlapCount(_ items: [Commitment]) -> Int {
        let timed = items.filter { !$0.allDay && $0.end > $0.start }
        var count = 0
        for index in timed.indices {
            for other in timed.indices.dropFirst(index + 1) where timed[index].conflicts(start: timed[other].start, end: timed[other].end) {
                count += 1
            }
        }
        return count
    }
}

enum InboxRouting {
    static func task(from item: InboxItem, area: LifeArea?, due: Date?, notify: Bool) -> TaskItem {
        let task = TaskItem(item.text, area: area ?? item.area, due: due)
        task.notify = notify && due != nil
        return task
    }

    static func project(from item: InboxItem, area: LifeArea?, status: ProjectStatus) -> Project {
        let project = Project(item.text, area: area ?? item.area)
        project.status = status
        return project
    }

    static func appendNote(from item: InboxItem, to area: LifeArea) {
        let line = item.text.trimmed
        guard !line.isEmpty else { return }
        area.notes = area.notes.trimmed.isEmpty ? line : "\(area.notes)\n\(line)"
    }
}

enum Ledger {
    static func on(_ date: Date?, _ day: Date, calendar: Calendar = .current) -> Bool {
        guard let date else { return false }
        return calendar.isDate(date, inSameDayAs: day)
    }

    static func committed(tasks: [TaskItem], plans: [DailyPlan], on day: Date, calendar: Calendar = .current) -> [TaskItem] {
        let start = calendar.startOfDay(for: day)
        let saved = plans.first { calendar.isDate($0.day, inSameDayAs: start) }
        let automatic = tasks.filter { task in
            task.active && !task.waiting && (
                on(task.completed, start, calendar: calendar) ||
                (task.completed == nil && (on(task.planned, start, calendar: calendar) || on(task.due, start, calendar: calendar)))
            )
        }
        let selected = saved.map { plan in
            tasks.filter { plan.taskIDs.contains($0.id) && $0.active && !$0.waiting }
        } ?? automatic.filter { $0.completed == nil }
        let finished = tasks.filter { on($0.completed, start, calendar: calendar) && $0.active }
        let order = saved?.taskIDs ?? []
        var seen = Set<UUID>()
        return (selected + finished).filter { seen.insert($0.id).inserted }.sorted { lhs, rhs in
            let left = order.firstIndex(of: lhs.id) ?? Int.max
            let right = order.firstIndex(of: rhs.id) ?? Int.max
            if left != right { return left < right }
            return lhs.planOrder == rhs.planOrder ? lhs.created < rhs.created : lhs.planOrder < rhs.planOrder
        }
    }

    static func remainingEstimate(_ task: TaskItem, sessions: [FocusSession], on day: Date, now: Date, calendar: Calendar = .current) -> Int {
        let measured = Metrics.focusSeconds(sessions.filter { $0.taskID == task.id }, in: day.interval(calendar), now: now) / 60
        return max(0, task.minutes - measured)
    }
}

extension Date {
    func interval(_ calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: self)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }
}

enum Strategy {
    static func inactiveGoals(_ goals: [Goal], tasks: [TaskItem], sessions: [FocusSession], within week: DateInterval, now: Date) -> [Goal] {
        goals.filter { goal in
            guard goal.progress < 1, goal.area?.archived != true, goal.pinned || goal.area?.role == .strategic else { return false }
            let moved = tasks.contains { $0.goal?.id == goal.id && week.includes($0.completed) }
            let focused = sessions.contains { $0.area?.id == goal.area?.id && week.overlaps($0.start, min(now, $0.end)) }
            return !moved && !focused
        }
    }
}

enum ProjectLane: String, CaseIterable, Hashable {
    case strategic, active, paused, someday, completed
    var name: String { ["Strategic", "Active", "Paused", "Someday", "Completed"][Self.allCases.firstIndex(of: self) ?? 0] }
}

struct ProjectMeasure: Equatable {
    var doneTasks: Int
    var taskCount: Int
    var doneMilestones: Int
    var milestoneCount: Int
    var taskProgress: Double? { taskCount > 0 ? Metrics.fraction(Double(doneTasks), Double(taskCount)) : nil }
    var milestoneProgress: Double? { milestoneCount > 0 ? Metrics.fraction(Double(doneMilestones), Double(milestoneCount)) : nil }
}

enum ProjectBoard {
    static func lane(_ project: Project) -> ProjectLane {
        switch project.status {
        case .paused: return .paused
        case .parked: return .someday
        case .completed: return .completed
        case .active: return project.effectiveRole == .strategic ? .strategic : .active
        }
    }

    static func measure(tasks: [TaskItem], milestones: [StepItem]) -> ProjectMeasure {
        ProjectMeasure(
            doneTasks: tasks.filter { $0.completed != nil }.count,
            taskCount: tasks.count,
            doneMilestones: milestones.filter(\.done).count,
            milestoneCount: milestones.count
        )
    }

    static func nextAction(_ tasks: [TaskItem], now: Date) -> TaskItem? {
        Ranking.ordered(tasks, now: now).first
    }

    static func focusMinutes(taskIDs: Set<UUID>, sessions: [FocusSession], now: Date) -> Int {
        sessions.reduce(0) { sum, session in
            guard let id = session.taskID, taskIDs.contains(id), session.end > session.start, session.start < now else { return sum }
            return sum + max(0, Int(min(now, session.end).timeIntervalSince(session.start) / 60))
        }
    }

    static func included(_ project: Project, tasks: [TaskItem] = [], lane: ProjectLane?, query: String) -> Bool {
        if let lane, self.lane(project) != lane { return false }
        let text = query.trimmed
        guard !text.isEmpty else { return true }
        if project.title.localizedCaseInsensitiveContains(text) { return true }
        if project.area?.name.localizedCaseInsensitiveContains(text) == true { return true }
        let linked = tasks.filter { $0.project?.id == project.id }
        let pool = linked.isEmpty ? project.tasks : linked
        return pool.contains { $0.title.localizedCaseInsensitiveContains(text) }
    }

    static func recommends(_ project: Project) -> Bool {
        project.status == .active && project.area?.archived != true
    }
}

enum Routines {
    static func occurs(_ routine: Routine, on day: Date, calendar: Calendar = .current) -> Bool {
        switch routine.cadence {
        case .never: return false
        case .daily: return true
        case .weekly:
            let weekday = calendar.component(.weekday, from: day)
            let bit = weekday == 1 ? 6 : weekday - 2
            let mask = routine.weekdays == 0 ? 1 : routine.weekdays
            return mask & (1 << bit) != 0
        case .monthly: return calendar.component(.day, from: day) == 1
        case .yearly: return calendar.component(.month, from: day) == 1 && calendar.component(.day, from: day) == 1
        }
    }

    static func log(for routine: Routine, on day: Date, in logs: [RoutineLog]) -> RoutineLog? {
        logs.first { $0.routineID == routine.id && Calendar.current.isDate($0.day, inSameDayAs: day) }
    }

    static func isComplete(_ routine: Routine, on day: Date, logs: [RoutineLog]) -> Bool {
        guard let entry = log(for: routine, on: day, in: logs), routine.steps.isEmpty == false else { return false }
        return Set(entry.doneIDs).isSuperset(of: routine.steps.map(\.id))
    }
}

enum TrainingPlan {
    static func nextStart(_ program: TrainingProgram, after now: Date, calendar: Calendar = .current) -> Date? {
        guard program.weekdays != 0 else { return nil }
        for offset in 0..<14 {
            let day = now.day.days(offset)
            let weekday = calendar.component(.weekday, from: day)
            let bit = weekday == 1 ? 6 : weekday - 2
            guard program.weekdays & (1 << bit) != 0 else { continue }
            let moment = day.at(program.startMinutes / 60, program.startMinutes % 60)
            if moment > now { return moment }
        }
        return nil
    }

    static func upcoming(_ data: Records) -> (title: String, when: Date)? {
        if let open = data.workouts.filter({ $0.end > data.now }).min(by: { $0.start < $1.start }) {
            return (open.title, open.start)
        }
        return data.programs.compactMap { program -> (title: String, when: Date)? in
            guard let when = nextStart(program, after: data.now) else { return nil }
            return (program.name, when)
        }.min(by: { $0.when < $1.when })
    }

    static func volume(_ sets: [WorkoutSet]) -> Double {
        sets.filter(\.completed).reduce(0) { $0 + $1.weight * Double(max($1.reps, 0)) }
    }

    static func noteRecord(_ set: WorkoutSet, among marks: [PersonalRecord], in context: ModelContext) {
        let best = set.weight > 0 ? set.weight : Double(set.reps)
        guard set.completed, best > 0 else { return }
        if let existing = marks.first(where: { $0.exerciseID == set.exerciseID }) {
            guard best > existing.value else { return }
            existing.value = best
            existing.sessionID = set.sessionID
        } else {
            context.insert(PersonalRecord(exerciseID: set.exerciseID, value: best, sessionID: set.sessionID))
        }
    }
}

enum ModuleID: String, Codable, CaseIterable, Identifiable {
    case projects, training, sermon, goals, routines, notes
    var id: String { rawValue }
    var title: String {
        switch self {
        case .projects: "Projects"
        case .training: "Training"
        case .sermon: "Sermon Studio"
        case .goals: "Goals"
        case .routines: "Routines"
        case .notes: "Notes & Ideas"
        }
    }
    var symbol: String {
        switch self {
        case .projects: "folder.fill"
        case .training: "dumbbell.fill"
        case .sermon: "book.closed.fill"
        case .goals: "scope"
        case .routines: "arrow.triangle.2.circlepath"
        case .notes: "lightbulb.fill"
        }
    }
    var summary: String {
        switch self {
        case .projects: "Tasks, milestones, and notes for one outcome."
        case .training: "Programs, sessions, and personal records."
        case .sermon: "Ideas, outlines, and delivery."
        case .goals: "A number you measure over time."
        case .routines: "A checklist that repeats."
        case .notes: "Notes and ideas held until you file them."
        }
    }
    var homeDetail: String {
        switch self {
        case .projects: "Plan and move forward on bigger outcomes."
        case .training: "Workouts, programs, and fitness goals."
        case .sermon: "Capture, develop, and prepare sermon ideas."
        case .goals: "Define what matters and track progress."
        case .routines: "Build consistent habits and systems."
        case .notes: "Capture thoughts, ideas, and next steps."
        }
    }
    var available: Bool { true }
}

struct ModuleLayout: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: ModuleID
        var enabled: Bool
        var pinned: Bool
    }

    var items: [Item]
    /// 3 is the starter set. Earlier catalogs turned Sermon Studio on for everyone and left Notes off.
    var catalog: Int

    static let starter: Set<ModuleID> = [.projects, .training, .goals, .routines, .notes]

    init(items: [Item], catalog: Int = 3) {
        self.items = items
        self.catalog = catalog
    }

    static var standard: Self {
        Self(items: ModuleID.allCases.map { Item(id: $0, enabled: starter.contains($0), pinned: false) }, catalog: 3)
    }

    var pinned: [Item] { items.filter { $0.pinned && $0.enabled && $0.id.available } }
    var listed: [Item] { items.filter { $0.enabled && $0.id.available && !$0.pinned } }

    func normalized() -> Self {
        var seen = Set<ModuleID>()
        var kept: [Item] = []
        for item in items where seen.insert(item.id).inserted {
            var copy = item
            if !item.id.available {
                copy.enabled = false
                copy.pinned = false
            } else if !copy.enabled {
                copy.pinned = false
            }
            kept.append(copy)
        }
        for id in ModuleID.allCases where !seen.contains(id) {
            kept.append(Item(id: id, enabled: Self.starter.contains(id), pinned: false))
        }
        var layout = Self(items: kept, catalog: catalog)
        if layout.catalog < 2 {
            for index in layout.items.indices where layout.items[index].id == .training {
                layout.items[index].enabled = true
            }
        }
        if layout.catalog < 3 {
            for index in layout.items.indices {
                if layout.items[index].id == .notes { layout.items[index].enabled = true }
                if layout.items[index].id == .sermon {
                    layout.items[index].enabled = false
                    layout.items[index].pinned = false
                }
            }
            layout.catalog = 3
        }
        return layout
    }

    func setting(_ id: ModuleID, enabled: Bool, pinned: Bool) -> Self {
        var copy = self
        guard let index = copy.items.firstIndex(where: { $0.id == id }) else { return normalized() }
        copy.items[index].enabled = enabled
        copy.items[index].pinned = pinned && enabled
        return copy.normalized()
    }

    func movingAvailable(from offsets: IndexSet, toOffset offset: Int) -> Self {
        var available = items.filter { $0.id.available }
        let hidden = items.filter { !$0.id.available }
        available.move(fromOffsets: offsets, toOffset: offset)
        return Self(items: available + hidden, catalog: catalog).normalized()
    }
}

extension ModuleLayout {
    enum CodingKeys: String, CodingKey { case items, catalog }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        items = try box.decode([Item].self, forKey: .items)
        catalog = try box.decodeIfPresent(Int.self, forKey: .catalog) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(items, forKey: .items)
        try box.encode(catalog, forKey: .catalog)
    }
}

enum ModuleStore {
    static func load(_ defaults: UserDefaults = .standard) -> ModuleLayout {
        guard let data = defaults.data(forKey: key),
              let layout = try? JSONDecoder().decode(ModuleLayout.self, from: data) else { return .standard }
        return layout.normalized()
    }

    static func save(_ layout: ModuleLayout, _ defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(layout.normalized()) else { return }
        defaults.set(data, forKey: key)
    }

    private static var key: String { "moduleLayout.\(AppLaunch.storeName)" }
}

struct ModuleCard: Identifiable, Equatable {
    var id: ModuleID
    var title: String
    var symbol: String
    var status: String
}

struct ModuleSignal: Equatable {
    var module: ModuleID
    var taskIDs: [UUID]
    var blockIDs: [UUID]
}

enum ModuleBridge {
    static func cards(_ data: Records, pinnedOnly: Bool, layout: ModuleLayout = ModuleStore.load()) -> [ModuleCard] {
        let rows = pinnedOnly ? layout.pinned : layout.pinned + layout.listed
        return rows.map { ModuleCard(id: $0.id, title: $0.id.title, symbol: $0.id.symbol, status: status($0.id, data)) }
    }

    static func signals(_ data: Records, layout: ModuleLayout = .standard) -> [ModuleSignal] {
        (layout.pinned + layout.listed).map { item in
            switch item.id {
            case .projects:
                ModuleSignal(module: .projects, taskIDs: data.tasks.filter { $0.project != nil && $0.open }.map(\.id), blockIDs: [])
            case .goals:
                ModuleSignal(module: .goals, taskIDs: data.tasks.filter { $0.goal != nil && $0.open }.map(\.id), blockIDs: [])
            case .training:
                ModuleSignal(module: .training, taskIDs: data.workouts.compactMap(\.taskID), blockIDs: data.workouts.compactMap(\.blockID))
            case .sermon:
                ModuleSignal(module: .sermon, taskIDs: data.sermons.flatMap(\.taskIDs), blockIDs: data.deliveries.compactMap(\.blockID))
            case .routines, .notes:
                ModuleSignal(module: item.id, taskIDs: [], blockIDs: [])
            }
        }
    }

    static func merged<T: Hashable>(_ values: [T]) -> [T] {
        var seen = Set<T>()
        return values.filter { seen.insert($0).inserted }
    }

    private static func status(_ id: ModuleID, _ data: Records) -> String {
        switch id {
        case .projects:
            let count = data.projects.filter { $0.status == .active }.count
            return count == 0 ? "No active projects" : "\(count) active"
        case .goals:
            let count = data.activeGoals.count
            return count == 0 ? "No goals yet" : "\(count) active"
        case .routines:
            let count = data.routines.filter { Routines.occurs($0, on: data.now) }.count
            return count == 0 ? "None scheduled today" : "\(count) today"
        case .training:
            if let next = TrainingPlan.upcoming(data) {
                return "\(next.title) · \(next.when.formatted(date: .omitted, time: .shortened))"
            }
            return data.programs.isEmpty ? "No programs yet" : "No session scheduled"
        case .sermon:
            let count = data.sermons.filter { $0.stage != .delivered }.count
            return count == 0 ? "No sermons in progress" : "\(count) in progress"
        case .notes:
            let count = data.inbox.filter { !$0.archived && ($0.kind == .note || $0.kind == .idea) }.count
            return count == 0 ? "Nothing saved" : "\(count) saved"
        }
    }
}
