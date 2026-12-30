import XCTest
import SwiftData
@testable import Command

final class PlanningTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testRankingRespectsEffortImportanceAndGoalAlignment() {
        let area = LifeArea("Business", "star", 1, position: 0)
        let first = TaskItem("First", area: area)
        let second = TaskItem("Second", area: area)
        second.minutes = 90
        XCTAssertGreaterThan(Ranking.score(first, now: now), Ranking.score(second, now: now))
        second.goal = Goal("Launch", area: area)
        XCTAssertGreaterThan(Ranking.score(second, now: now), Ranking.score(first, now: now))
        first.priority = .critical
        XCTAssertGreaterThan(Ranking.score(first, now: now), Ranking.score(second, now: now))
        second.due = now.addingTimeInterval(-1)
        XCTAssertEqual(Ranking.ordered([first, second], now: now).first?.id, second.id)
        second.completed = now
        XCTAssertEqual(Ranking.ordered([first, second], now: now).map(\.id), [first.id])
    }

    func testParkedAndArchivedWorkIsNotRanked() {
        let area = LifeArea("Health", "heart", 1, position: 0)
        let task = TaskItem("Run", area: area, due: now)
        let project = Project("Marathon", area: area)
        task.project = project
        project.parked = true
        XCTAssertTrue(Ranking.ordered([task], now: now).isEmpty)
        project.parked = false
        area.archived = true
        XCTAssertTrue(Ranking.ordered([task], now: now).isEmpty)
    }

    func testRecurrenceSkipsMissedWeeksAndResetsSubtasks() throws {
        let task = TaskItem("Review", due: now.days(-16))
        task.cadence = .weekly
        task.steps = [StepItem(title: "Read", done: true)]
        task.notify = true
        let next = try XCTUnwrap(Recurrence.next(task, after: now))
        XCTAssertEqual(next.due, now.days(5))
        XCTAssertEqual(next.predecessor, task.id)
        XCTAssertNil(next.completed)
        XCTAssertFalse(try XCTUnwrap(next.steps.first).done)
        XCTAssertTrue(next.notify)
        XCTAssertTrue(task.steps[0].done)
        task.cadence = .never
        XCTAssertNil(Recurrence.next(task, after: now))
    }

    func testMonthlyRecurrenceAtMonthEnd() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let due = calendar.date(from: DateComponents(year: 2028, month: 1, day: 31, hour: 9))!
        let task = TaskItem("Close books", due: due)
        task.cadence = .monthly
        XCTAssertEqual(Recurrence.next(task, after: due, calendar: calendar)?.due,
                       calendar.date(from: DateComponents(year: 2028, month: 2, day: 29, hour: 9)))
    }

    func testProgressAndSessionClipping() {
        XCTAssertEqual(Metrics.fraction(2, 4), 0.5)
        XCTAssertEqual(Metrics.fraction(1, 0), 0)
        XCTAssertEqual(Metrics.fraction(12, 10), 1)
        XCTAssertEqual(Metrics.fraction(-1, 10), 0)
        let session = FocusSession(start: now.addingTimeInterval(-120), end: now.addingTimeInterval(300))
        let interval = DateInterval(start: now.addingTimeInterval(-60), duration: 600)
        XCTAssertEqual(Metrics.focusSeconds([session], in: interval, now: now), 60)
    }

    func testSchedulingConflictsUseHalfOpenIntervals() {
        let end = now.addingTimeInterval(600)
        let meeting = Commitment(id: "1", title: "Briefing", start: now, end: end)
        XCTAssertFalse(meeting.conflicts(start: end, end: end.addingTimeInterval(30)))
        XCTAssertFalse(meeting.conflicts(start: now.addingTimeInterval(-30), end: now))
        XCTAssertTrue(meeting.conflicts(start: now.addingTimeInterval(10), end: end))
        XCTAssertTrue(meeting.conflicts(start: now.addingTimeInterval(-60), end: end.addingTimeInterval(60)))
        XCTAssertFalse(meeting.conflicts(start: end, end: now))
    }

    func testBriefingAndReviewShareCommitmentsWithoutDoubleCounting() {
        let area = LifeArea("Career", "briefcase", 1, position: 0)
        area.created = now.days(-10)
        let date = now.week.start.days(2).at(12)
        let overdue = TaskItem("Reply", area: area, due: date.days(-1))
        let upcoming = TaskItem("Report", area: area, due: date.addingTimeInterval(1800))
        upcoming.notify = true
        let done = TaskItem("Read")
        done.completed = date
        let data = Records(areas: [area], tasks: [overdue, upcoming, done, TaskItem("Draft"), TaskItem("Outline")], now: date)
        let brief = Briefing(data)
        XCTAssertEqual(brief.priorities.count, 3)
        XCTAssertEqual(brief.overdue.map(\.id), [overdue.id])
        XCTAssertEqual(brief.upcoming.map(\.id), [upcoming.id])
        XCTAssertEqual(brief.planned.map(\.id), [upcoming.id])
        XCTAssertEqual(brief.suggestions.count, 3)
        XCTAssertFalse(brief.suggestions.contains { $0.id == upcoming.id || $0.id == done.id })
        XCTAssertEqual(brief.total, 2)
        XCTAssertEqual(brief.done.count, 1)
        XCTAssertEqual(data.alerts.map(\.id), [upcoming.id.uuidString])
        let report = WeeklyReport(data, week: date.week)
        XCTAssertEqual(report.counts.reduce(0, +), 1)
        XCTAssertEqual(report.unfinished.map(\.id), [upcoming.id])
        XCTAssertEqual(report.overdue.map(\.id), [overdue.id])
        XCTAssertEqual(Set(report.unfinished.map(\.id)).intersection(report.overdue.map(\.id)).count, 0)
        XCTAssertEqual(brief.total, data.committed(on: date).count)
        XCTAssertEqual(report.neglected.map(\.id), [area.id])
        done.area = area
        XCTAssertTrue(WeeklyReport(data, week: date.week).neglected.isEmpty)
    }

    @MainActor func testFirstStepsOnlyCountSavedActions() throws {
        let schema = Schema([LifeArea.self, TaskItem.self, Project.self, Goal.self, ScheduleBlock.self, InboxItem.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let workspace = Workspace(context)
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FirstStep.key)
        defer { defaults.set(previous, forKey: FirstStep.key) }
        defaults.set(0, forKey: FirstStep.key)
        context.insert(Project("Canceled"))
        context.rollback()
        let sample = TaskItem("Sample")
        sample.sample = true
        context.insert(sample)
        XCTAssertTrue(workspace.save())
        XCTAssertEqual(defaults.integer(forKey: FirstStep.key), 0)
        let task = TaskItem("First")
        context.insert(task)
        XCTAssertTrue(workspace.save())
        XCTAssertEqual(defaults.integer(forKey: FirstStep.key), FirstStep.task.rawValue)
        XCTAssertTrue(workspace.capture(InboxItem("Idea"), due: nil))
        context.insert(Project("Launch"))
        context.insert(ScheduleBlock("Planning", start: now, end: now.addingTimeInterval(3600)))
        XCTAssertTrue(workspace.save())
        XCTAssertEqual(defaults.integer(forKey: FirstStep.key).nonzeroBitCount, 4)
        workspace.toggle(task, in: Records())
        XCTAssertEqual(defaults.integer(forKey: FirstStep.key), FirstStep.all)
        workspace.toggle(task, in: Records())
        XCTAssertEqual(defaults.integer(forKey: FirstStep.key), FirstStep.all)
    }

    @MainActor func testStoreSeedingRecurrenceAndSampleRemoval() throws {
        let schema = Schema([LifeArea.self, TaskItem.self, Project.self, Goal.self, FocusSession.self, ScheduleBlock.self, InboxItem.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        try FirstRun.prepare(context, examples: true, now: now)
        try FirstRun.prepare(context, examples: true, now: now)
        let areas = try context.fetch(FetchDescriptor<LifeArea>())
        XCTAssertEqual(areas.count, 8)
        let workspace = Workspace(context)
        let personal = TaskItem("My habit", area: areas.first, due: .now)
        personal.cadence = .daily
        personal.project = try context.fetch(FetchDescriptor<Project>()).first
        context.insert(personal)
        try context.save()
        let data = try Records(areas: areas, projects: context.fetch(FetchDescriptor<Project>()),
                               tasks: context.fetch(FetchDescriptor<TaskItem>()), goals: context.fetch(FetchDescriptor<Goal>()),
                               blocks: context.fetch(FetchDescriptor<ScheduleBlock>()), sessions: context.fetch(FetchDescriptor<FocusSession>()),
                               inbox: context.fetch(FetchDescriptor<InboxItem>()))
        workspace.removeExamples(data)
        XCTAssertNil(personal.project)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 1)
        workspace.toggle(personal, in: Records(tasks: [personal]))
        let tasks = try context.fetch(FetchDescriptor<TaskItem>())
        XCTAssertEqual(tasks.count, 2)
        workspace.toggle(personal, in: Records(tasks: tasks))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 1)
        XCTAssertNil(personal.completed)
    }

    func testCapacitySubtractsProtectedTimeAndDetectsOverload() {
        let day = now.day
        let meeting = Commitment(id: "m", title: "Client", start: day.at(9), end: day.at(10))
        let quiet = Commitment(id: "q", title: "Family", start: day.at(17), end: day.at(18), protected: true)
        let load = Capacity.load(on: day, workStart: 8, workEnd: 18, protectStart: 12, protectEnd: 13,
                                 commitments: [meeting, quiet], estimated: 500)
        XCTAssertEqual(load.workable, 8 * 60)
        XCTAssertEqual(load.scheduled, 60)
        XCTAssertEqual(load.available, 7 * 60)
        XCTAssertTrue(load.overloaded)
        XCTAssertEqual(load.conflicts, 0)
        let overlap = Commitment(id: "o", title: "Board", start: day.at(9, 30), end: day.at(10, 30))
        XCTAssertEqual(Capacity.overlapCount([meeting, overlap]), 1)
        XCTAssertEqual(Capacity.overlapCount([meeting, Commitment(id: "n", title: "Next", start: day.at(10), end: day.at(11))]), 0)
    }

    func testProjectStatusKeepsLegacyParkedProjectsOutOfToday() {
        let project = Project("Launch")
        project.status = .paused
        XCTAssertEqual(project.status, .paused)
        XCTAssertFalse(project.parked)
        project.status = .parked
        XCTAssertTrue(project.parked)
        project.statusRaw = ProjectStatus.active.rawValue
        XCTAssertEqual(project.status, .parked)
        let task = TaskItem("Draft")
        task.project = project
        XCTAssertTrue(Ranking.ordered([task], now: now).isEmpty)
        project.status = .completed
        XCTAssertTrue(Ranking.ordered([task], now: now).isEmpty)
        project.status = .active
        XCTAssertEqual(Ranking.ordered([task], now: now).map(\.id), [task.id])
    }

    func testGoalProgressAndStrategicNeglectUseStoredValues() {
        let area = LifeArea("Ministry", "book", 0, position: 0)
        area.role = .strategic
        area.created = now.days(-3)
        let goal = Goal("Serve", area: area, current: 2, target: 8, unit: "visits")
        goal.pinned = true
        XCTAssertEqual(goal.progress, 0.25)
        let data = Records(areas: [area], goals: [goal], now: now)
        let report = WeeklyReport(data, week: now.week)
        XCTAssertEqual(report.neglectedGoals.map(\.id), [goal.id])
        XCTAssertEqual(report.planned, 0)
        XCTAssertEqual(report.actual, 0)
        let block = ScheduleBlock("Visit", start: now.week.start.at(10), end: now.week.start.at(11), area: area)
        let done = TaskItem("Call", area: area, due: now.week.start.at(9))
        done.completed = now.week.start.at(9)
        done.minutes = 20
        done.goal = goal
        let measured = Records(areas: [area], tasks: [done], goals: [goal], blocks: [block], now: now.week.start.at(12))
        let filled = WeeklyReport(measured, week: now.week)
        XCTAssertEqual(filled.planned, 20)
        XCTAssertEqual(filled.scheduled, 60)
        XCTAssertEqual(filled.actual, 0)
        XCTAssertEqual(filled.estimatedDone, 20)
        XCTAssertEqual(filled.allocation.first?.minutes, 60)
        XCTAssertTrue(filled.neglectedGoals.isEmpty)
    }

    @MainActor func testInboxConversionAndStatusMigration() throws {
        let schema = Schema([LifeArea.self, TaskItem.self, Project.self, Goal.self, FocusSession.self, ScheduleBlock.self, InboxItem.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let area = LifeArea("Career", "briefcase", 1, position: 0)
        context.insert(area)
        let idea = InboxItem("Write the brief", kind: .idea)
        idea.area = area
        context.insert(idea)
        let task = InboxRouting.task(from: idea, area: nil, due: now, notify: true)
        context.insert(task)
        context.delete(idea)
        let note = InboxItem("Reference the case study", kind: .note)
        context.insert(note)
        InboxRouting.appendNote(from: note, to: area)
        context.delete(note)
        let parked = Project("Old idea", area: area)
        parked.parked = true
        context.insert(parked)
        try context.save()
        try FirstRun.reconcile(context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<TaskItem>()).first?.notify, true)
        XCTAssertEqual(area.notes, "Reference the case study")
        XCTAssertEqual(try context.fetch(FetchDescriptor<Project>()).first?.status, .parked)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<InboxItem>()), 0)
    }

    func testStrategicClassificationCannotOutrankADeadline() {
        let area = LifeArea("Business", "chart.line.uptrend.xyaxis", 2, position: 0)
        area.role = .strategic
        let strategic = TaskItem("Explore", area: area)
        let overdue = TaskItem("File taxes", due: now.days(-1))
        XCTAssertEqual(Ranking.ordered([strategic, overdue], now: now).map(\.id), [overdue.id, strategic.id])
        let critical = TaskItem("Payroll")
        critical.priority = .critical
        XCTAssertEqual(Ranking.ordered([strategic, critical], now: now).first?.id, critical.id)
        XCTAssertTrue(Ranking.reason(overdue, now: now).contains("Overdue"))
    }

    func testRemainingAvailabilityFollowsTheClockAndOutsideEvents() {
        let day = now.day
        let dinner = Commitment(id: "dinner", title: "Dinner", start: day.at(19), end: day.at(20))
        let load = Capacity.load(on: day, workStart: 8, workEnd: 18, protectStart: 21, protectEnd: 22,
                                 commitments: [dinner], estimated: 90, asOf: day.at(16))
        XCTAssertEqual(load.available, 2 * 60)
        XCTAssertEqual(load.workable, 2 * 60)
        XCTAssertEqual(load.scheduled, 0)
        XCTAssertEqual(load.scheduledOutside, 60)
        XCTAssertFalse(load.overloaded)
        let closed = Capacity.load(on: day, workStart: 8, workEnd: 18, protectStart: 21, protectEnd: 22,
                                   commitments: [dinner], estimated: 30, asOf: day.at(20))
        XCTAssertEqual(closed.available, 0)
        XCTAssertEqual(closed.workable, 0)
        XCTAssertEqual(closed.scheduledOutside, 60)
        XCTAssertTrue(closed.windows.isEmpty)
        let morning = Capacity.load(on: day, workStart: 8, workEnd: 18, protectStart: 12, protectEnd: 13,
                                    commitments: [Commitment(id: "m", title: "Client", start: day.at(9), end: day.at(10))],
                                    estimated: 0)
        XCTAssertEqual(morning.windows.first?.minutes, 60)
        XCTAssertGreaterThanOrEqual(morning.windows.count, 3)
    }

    func testCalendarDayBoundariesAndDaylightSaving() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let instant = utc.date(from: DateComponents(timeZone: utc.timeZone, year: 2026, month: 1, day: 15, hour: 7, minute: 30))!
        let fifteenth = utc.date(from: DateComponents(timeZone: utc.timeZone, year: 2026, month: 1, day: 15))!
        let losAngelesFifteenth = losAngeles.date(from: DateComponents(timeZone: losAngeles.timeZone, year: 2026, month: 1, day: 15))!
        XCTAssertTrue(Ledger.on(instant, fifteenth, calendar: utc))
        XCTAssertFalse(Ledger.on(instant, losAngelesFifteenth, calendar: losAngeles))
        let spring = losAngeles.date(from: DateComponents(timeZone: losAngeles.timeZone, year: 2026, month: 3, day: 8))!
        let next = losAngeles.date(byAdding: .day, value: 1, to: spring)!
        XCTAssertEqual(losAngeles.dateComponents([.minute], from: spring, to: next).minute, 23 * 60)
        let load = Capacity.load(on: spring, workStart: 8, workEnd: 18, protectStart: 21, protectEnd: 22,
                                 commitments: [], estimated: 0, calendar: losAngeles)
        XCTAssertEqual(load.workable, 10 * 60)
        XCTAssertEqual(load.available, 10 * 60)
    }

    func testRecurringCopyKeepsTheEstimateAndDropsTheOldPlan() {
        let task = TaskItem("Standup", due: now.at(9))
        task.cadence = .daily
        task.minutes = 15
        task.planned = now.at(9)
        task.shelved = true
        let next = Recurrence.next(task, after: now.at(10))
        XCTAssertEqual(next?.minutes, 15)
        XCTAssertEqual(next?.cadence, .daily)
        XCTAssertNil(next?.planned)
        XCTAssertEqual(next?.shelved, false)
        XCTAssertGreaterThan(next?.due ?? .distantPast, now.at(10))
    }

    @MainActor func testRoutineCompletionDoesNotChangeGoalProgress() throws {
        let schema = Schema([LifeArea.self, Goal.self, Routine.self, RoutineLog.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let area = LifeArea("Health", "heart", 5, position: 0)
        let goal = Goal("Train", area: area, current: 2, target: 8, unit: "sessions")
        let routine = Routine("Morning planning", area: area)
        routine.cadence = .daily
        routine.steps = [StepItem(title: "Review the day"), StepItem(title: "Choose three priorities")]
        context.insert(area)
        context.insert(goal)
        context.insert(routine)
        let workspace = Workspace(context)
        workspace.toggleRoutineStep(routine, step: routine.steps[0].id, on: now, logs: [])
        XCTAssertEqual(goal.current, 2)
        XCTAssertFalse(Routines.isComplete(routine, on: now, logs: try context.fetch(FetchDescriptor<RoutineLog>())))
        workspace.toggleRoutineStep(routine, step: routine.steps[1].id, on: now, logs: try context.fetch(FetchDescriptor<RoutineLog>()))
        XCTAssertEqual(goal.current, 2)
        XCTAssertTrue(Routines.isComplete(routine, on: now, logs: try context.fetch(FetchDescriptor<RoutineLog>())))
        routine.cadence = .weekly
        routine.weekdays = 1
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let monday = calendar.nextDate(after: now, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
        XCTAssertTrue(Routines.occurs(routine, on: monday, calendar: calendar))
        XCTAssertFalse(Routines.occurs(routine, on: calendar.date(byAdding: .day, value: 1, to: monday)!, calendar: calendar))
    }

    func testFocusTimeIsNotAddedToTheTaskEstimate() {
        let day = now.day
        let task = TaskItem("Write", due: day.at(11))
        task.minutes = 40
        task.planned = day.at(9)
        let session = FocusSession(start: day.at(9), end: day.at(9, 25), subject: "Write")
        session.taskID = task.id
        let moment = day.at(10)
        XCTAssertEqual(Ledger.remainingEstimate(task, sessions: [session], on: day, now: moment), 15)
        let data = Records(tasks: [task], sessions: [session], now: moment)
        XCTAssertEqual(data.estimatedMinutes(on: day), 15)
        task.completed = moment
        let report = WeeklyReport(Records(tasks: [task], sessions: [session], now: moment), week: day.week)
        XCTAssertEqual(report.actual, 25)
        XCTAssertEqual(report.estimatedDone, 40)
        XCTAssertNotEqual(report.actual + report.estimatedDone, report.actual)
        XCTAssertEqual(report.actual, 25)
    }

    func testSavedPlanIsTheSharedCommitmentCount() {
        let day = now.day
        let chosen = TaskItem("Ship notes", due: day.at(15))
        let other = TaskItem("Later", due: day.at(16))
        let plan = DailyPlan(day: day)
        plan.taskIDs = [chosen.id]
        let tasks = Ledger.committed(tasks: [chosen, other], plans: [plan], on: day)
        XCTAssertEqual(tasks.map(\.id), [chosen.id])
        let data = Records(tasks: [chosen, other], plans: [plan], now: day.at(12))
        XCTAssertEqual(Briefing(data).total, 1)
        XCTAssertEqual(data.estimatedMinutes(on: day), chosen.minutes)
    }

    func testWeeklyReviewSeparatesMeasuredTimeFromEstimates() {
        let area = LifeArea("Career", "briefcase", 1, position: 0)
        let done = TaskItem("Report", area: area, due: now.week.start.at(9))
        done.minutes = 45
        done.completed = now.week.start.at(10)
        let session = FocusSession(start: now.week.start.at(9), end: now.week.start.at(9, 30), subject: "Report", area: area)
        session.taskID = done.id
        let report = WeeklyReport(Records(areas: [area], tasks: [done], sessions: [session], now: now.week.start.at(12)), week: now.week)
        XCTAssertEqual(report.estimatedDone, 45)
        XCTAssertEqual(report.actual, 30)
        XCTAssertEqual(report.planned, 45)
        XCTAssertEqual(report.counts.reduce(0, +), 1)
    }

    func testMultipleWindowsAreCountedOnceAndProtectedTimeIsRemoved() {
        let calendar = Self.utc
        let monday = Self.monday
        var plan = AvailabilityPlan()
        plan.windows = [
            AvailabilityWindow(weekday: 0, start: 8 * 60, end: 12 * 60),
            AvailabilityWindow(weekday: 0, start: 10 * 60, end: 14 * 60),
            AvailabilityWindow(weekday: 0, start: 12 * 60, end: 13 * 60, kind: .protected)
        ]
        let load = Capacity.load(on: monday, plan: plan, commitments: [], estimated: 0, calendar: calendar)
        XCTAssertEqual(load.total, 5 * 60)
        XCTAssertEqual(load.available, 5 * 60)
        let afternoon = Capacity.load(on: monday, plan: plan, commitments: [], estimated: 90,
                                      asOf: calendar.date(bySettingHour: 13, minute: 0, second: 0, of: monday), calendar: calendar)
        XCTAssertEqual(afternoon.total, 5 * 60)
        XCTAssertEqual(afternoon.available, 60)
        XCTAssertTrue(afternoon.overloaded)
        XCTAssertTrue(afternoon.reason.contains("exceeds"))
    }

    func testOverlappingEventsCountOnceInsideAvailability() {
        let day = now.day
        let first = Commitment(id: "a", title: "A", start: day.at(9), end: day.at(10))
        let second = Commitment(id: "b", title: "B", start: day.at(9, 30), end: day.at(10, 30))
        let load = Capacity.load(on: day, workStart: 8, workEnd: 18, protectStart: 21, protectEnd: 22,
                                 commitments: [first, second], estimated: 0)
        XCTAssertEqual(load.scheduled, 90)
        XCTAssertEqual(load.conflicts, 1)
        XCTAssertEqual(load.total, 10 * 60)
        XCTAssertEqual(load.available, 10 * 60 - 90)
    }

    func testOvernightWindowsRestDaysAndOverrides() {
        let calendar = Self.utc
        let monday = Self.monday
        let tuesday = calendar.date(byAdding: .day, value: 1, to: monday)!
        var plan = AvailabilityPlan(windows: [AvailabilityWindow(weekday: 0, start: 22 * 60, end: 2 * 60)])
        XCTAssertEqual(Capacity.load(on: monday, plan: plan, commitments: [], estimated: 0, calendar: calendar).total, 2 * 60)
        XCTAssertEqual(Capacity.load(on: tuesday, plan: plan, commitments: [], estimated: 0, calendar: calendar).total, 2 * 60)
        plan.restDays = 1 << 1
        let resting = Capacity.load(on: tuesday, plan: plan, commitments: [], estimated: 40, calendar: calendar)
        XCTAssertEqual(resting.total, 0)
        XCTAssertEqual(resting.available, 0)
        XCTAssertTrue(resting.reason.contains("No availability"))
        plan.restDays = 0
        plan.overrides = [DayOverride(day: monday, closed: true)]
        XCTAssertEqual(Capacity.load(on: monday, plan: plan, commitments: [], estimated: 15, calendar: calendar).total, 0)
    }

    @MainActor func testExportAndImportCopiesRecordsWithNewIdentifiers() throws {
        let area = LifeArea("Career", "briefcase.fill", 1, position: 0)
        let project = Project("Launch", area: area)
        let goal = Goal("Ship", area: area, current: 1, target: 4, unit: "releases")
        let task = TaskItem("File taxes", area: area, due: now)
        task.minutes = 25
        task.project = project
        task.goal = goal
        let block = ScheduleBlock("Review", start: now, end: now.addingTimeInterval(1800), area: area)
        let snapshot = CommandSnapshot(Records(areas: [area], projects: [project], tasks: [task], goals: [goal], blocks: [block]))
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(CommandSnapshot.self, from: data)
        let schema = Schema([LifeArea.self, Project.self, TaskItem.self, Goal.self, ScheduleBlock.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        decoded.insert(into: store.mainContext)
        try store.mainContext.save()
        let tasks = try store.mainContext.fetch(FetchDescriptor<TaskItem>())
        XCTAssertEqual(tasks.count, 1)
        XCTAssertEqual(tasks.first?.title, "File taxes")
        XCTAssertEqual(tasks.first?.minutes, 25)
        XCTAssertNotEqual(tasks.first?.id, task.id)
        XCTAssertEqual(tasks.first?.area?.name, "Career")
        XCTAssertEqual(tasks.first?.project?.title, "Launch")
        XCTAssertEqual(tasks.first?.goal?.title, "Ship")
        XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<ScheduleBlock>()), 1)
        XCTAssertEqual(tasks.first?.project?.inheritsRole, true)
        XCTAssertEqual(tasks.first?.classification, .ongoing)
    }

    func testProjectProgressNextActionClassificationAndFocus() {
        let area = LifeArea("Career", "briefcase", 1, position: 0)
        area.role = .strategic
        let project = Project("Launch", area: area)
        XCTAssertTrue(project.inheritsRole)
        XCTAssertEqual(project.effectiveRole, .strategic)
        XCTAssertEqual(ProjectBoard.lane(project), .strategic)
        XCTAssertTrue(ProjectBoard.recommends(project))
        let write = TaskItem("Write", area: area)
        write.project = project
        write.created = now
        let polish = TaskItem("Polish", area: area)
        polish.project = project
        polish.priority = .low
        polish.created = now.addingTimeInterval(30)
        XCTAssertEqual(write.project?.id, project.id)
        XCTAssertEqual(write.classification, .strategic)
        let measure = ProjectBoard.measure(tasks: [write, polish], milestones: [
            StepItem(title: "Draft", done: true), StepItem(title: "Ship")
        ])
        XCTAssertEqual(measure.doneTasks, 0)
        XCTAssertEqual(measure.taskCount, 2)
        XCTAssertEqual(measure.taskProgress, 0)
        XCTAssertEqual(measure.doneMilestones, 1)
        XCTAssertEqual(measure.milestoneProgress, 0.5)
        XCTAssertEqual(ProjectBoard.nextAction([write, polish], now: now)?.id, write.id)
        let empty = ProjectBoard.measure(tasks: [], milestones: [])
        XCTAssertNil(empty.taskProgress)
        XCTAssertNil(empty.milestoneProgress)
        write.completed = now
        let done = ProjectBoard.measure(tasks: [write, polish], milestones: project.milestones)
        XCTAssertEqual(done.doneTasks, 1)
        XCTAssertEqual(done.taskProgress, 0.5)
        project.inheritsRole = false
        project.role = .hobby
        XCTAssertEqual(write.classification, .hobby)
        XCTAssertEqual(ProjectBoard.lane(project), .active)
        XCTAssertTrue(ProjectBoard.included(project, lane: .active, query: "launch"))
        XCTAssertTrue(ProjectBoard.included(project, lane: nil, query: area.name))
        XCTAssertFalse(ProjectBoard.included(project, lane: .paused, query: ""))
        project.status = .paused
        XCTAssertEqual(ProjectBoard.lane(project), .paused)
        XCTAssertFalse(ProjectBoard.recommends(project))
        XCTAssertTrue(Ranking.ordered([polish], now: now).isEmpty)
        project.status = .parked
        XCTAssertEqual(ProjectBoard.lane(project), .someday)
        XCTAssertFalse(ProjectBoard.recommends(project))
        XCTAssertTrue(Ranking.ordered([polish], now: now).isEmpty)
        project.status = .completed
        XCTAssertEqual(ProjectBoard.lane(project), .completed)
        project.status = .active
        project.inheritsRole = true
        area.archived = true
        XCTAssertFalse(ProjectBoard.recommends(project))
        let legacy = Project("Legacy", area: area)
        legacy.inheritsRole = false
        legacy.role = .ongoing
        let kept = TaskItem("Keep", area: area)
        kept.project = legacy
        XCTAssertEqual(kept.classification, .ongoing)
        legacy.inheritsRole = true
        XCTAssertEqual(kept.classification, .strategic)
        let session = FocusSession(start: now.addingTimeInterval(-600), end: now, subject: "Write", area: area)
        session.taskID = write.id
        let other = FocusSession(start: now.addingTimeInterval(-600), end: now, subject: "Elsewhere")
        XCTAssertEqual(ProjectBoard.focusMinutes(taskIDs: [write.id], sessions: [session, other], now: now), 10)
        XCTAssertEqual(ProjectBoard.focusMinutes(taskIDs: [write.id], sessions: [other], now: now), 0)
    }

    func testWeeklyAllocationKeepsAreasThatShareAName() {
        let first = LifeArea("Studio", "paintbrush.fill", 0, position: 0)
        let second = LifeArea("Studio", "paintbrush.fill", 3, position: 1)
        let week = now.week
        let sketch = ScheduleBlock("Sketch", start: week.start.at(9), end: week.start.at(10), area: first)
        let paint = ScheduleBlock("Paint", start: week.start.at(11), end: week.start.at(12), area: second)
        let report = WeeklyReport(Records(areas: [first, second], blocks: [sketch, paint], now: week.start.at(15)), week: week)
        XCTAssertEqual(report.allocation.count, 2)
        XCTAssertEqual(Set(report.allocation.map(\.color)), [0, 3])
        XCTAssertEqual(report.allocation.map(\.minutes), [60, 60])
    }

    func testStoredFocusSessionRemainsRunningUntilItsEnd() {
        let start = now
        let session = FocusSession(start: start, end: start.addingTimeInterval(25 * 60), subject: "Draft")
        let during = Records(sessions: [session], now: start.addingTimeInterval(60))
        XCTAssertEqual(during.running?.id, session.id)
        let later = Records(sessions: [session], now: start.addingTimeInterval(26 * 60))
        XCTAssertNil(later.running)
        XCTAssertEqual(Metrics.focusSeconds([session], in: start.interval(.current), now: start.addingTimeInterval(26 * 60)) / 60, 25)
    }

    @MainActor func testRescheduleJoinsAnExistingPlanWithoutChangingTheDeadline() throws {
        let schema = Schema([TaskItem.self, DailyPlan.self, LifeArea.self, Project.self, Goal.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let today = Date.now.day
        let due = today.at(17)
        let task = TaskItem("Draft", due: due)
        context.insert(task)
        let todayPlan = DailyPlan(day: today)
        todayPlan.taskIDs = [task.id]
        let tomorrowPlan = DailyPlan(day: today.days(1))
        context.insert(todayPlan)
        context.insert(tomorrowPlan)
        let workspace = Workspace(context)
        let order = [UUID(), task.id, UUID()]
        todayPlan.taskIDs = order
        workspace.reschedule(task, to: today.days(1).at(9), plans: [todayPlan, tomorrowPlan])
        XCTAssertEqual(task.due, due)
        XCTAssertEqual(task.planned, today.days(1).at(9))
        XCTAssertFalse(todayPlan.taskIDs.contains(task.id))
        XCTAssertEqual(tomorrowPlan.taskIDs, [task.id])
        let committed = Ledger.committed(tasks: [task], plans: [todayPlan, tomorrowPlan], on: today.days(1))
        XCTAssertEqual(committed.map(\.id), [task.id])
        let groups = TaskGroups(data: Records(tasks: [task], plans: [todayPlan, tomorrowPlan]))
        XCTAssertTrue(groups.today.isEmpty)
        XCTAssertEqual(groups.tomorrow.map(\.id), [task.id])
        workspace.undoTask()
        XCTAssertNil(task.planned)
        XCTAssertEqual(task.due, due)
        XCTAssertEqual(todayPlan.taskIDs, order)
        XCTAssertTrue(tomorrowPlan.taskIDs.isEmpty)
    }

    @MainActor func testMoveAndQuickEditUndoRestoreTaskLinksAndFields() throws {
        let schema = Schema([TaskItem.self, DailyPlan.self, LifeArea.self, Project.self, Goal.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let work = LifeArea("Studio", "pencil", 1, position: 0)
        let task = TaskItem("Draft", area: work, due: now)
        let project = Project("Launch", area: work)
        let goal = Goal("Publish", area: work)
        task.project = project
        task.goal = goal
        context.insert(task)
        let workspace = Workspace(context)
        workspace.changeTask(task, message: "Moved", plans: []) {
            task.area = nil
            task.project = nil
            task.goal = nil
        }
        workspace.undoTask()
        XCTAssertEqual(task.area, work)
        XCTAssertEqual(task.project, project)
        XCTAssertEqual(task.goal, goal)
        workspace.changeTask(task, message: "Updated", plans: []) {
            task.title = "Edited"
            task.priority = .critical
            task.minutes = 60
            task.due = nil
        }
        workspace.undoTask()
        XCTAssertEqual(task.title, "Draft")
        XCTAssertEqual(task.priority, .normal)
        XCTAssertEqual(task.minutes, 30)
        XCTAssertEqual(task.due, now)
        XCTAssertNil(workspace.taskUndo)
    }

    @MainActor func testCompletionUndoRemovesOnlyGeneratedOccurrence() throws {
        let schema = Schema([TaskItem.self, DailyPlan.self, LifeArea.self, Project.self, Goal.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let task = TaskItem("Weekly", due: now)
        task.cadence = .weekly
        context.insert(task)
        let workspace = Workspace(context)
        workspace.toggle(task, in: Records(tasks: [task]))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 2)
        workspace.undoTask()
        XCTAssertNil(task.completed)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 1)
        workspace.shelve(task)
        XCTAssertTrue(task.shelved)
        workspace.undoTask()
        XCTAssertTrue(task.open)
    }

    @MainActor func testDatedCaptureFilesTheOriginalTaskEvenAfterRelaunch() throws {
        let store = try ModelContainer(for: InboxItem.self, TaskItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let source = Workspace(store.mainContext)
        let first = InboxItem("Call Alex", kind: .reminder)
        let second = InboxItem("Call Alex", kind: .task)
        XCTAssertTrue(source.capture(first, due: now))
        XCTAssertTrue(source.capture(second, due: now))
        let original = try XCTUnwrap(first.capturedTask)
        let other = try XCTUnwrap(second.capturedTask)
        XCTAssertNotEqual(original.id, other.id)
        let data = Records(tasks: [original, other], inbox: [first, second])
        XCTAssertEqual(LifeSearch.find("Alex", in: data).filter { $0.group == "Tasks" }.count, 2)
        original.title = "Call Alex about invoices"
        original.notes = "Keep these notes"
        original.priority = .critical
        try store.mainContext.save()

        let context = ModelContext(store)
        let workspace = Workspace(context)
        let captures = try context.fetch(FetchDescriptor<InboxItem>())
        let restored = try XCTUnwrap(captures.first { $0.id == first.id })
        XCTAssertEqual(restored.capturedTask?.id, original.id)
        workspace.fileTask(restored, area: nil, due: now, notify: false)
        workspace.fileTask(restored, area: nil, due: nil, notify: false)
        let tasks = try context.fetch(FetchDescriptor<TaskItem>())
        XCTAssertEqual(tasks.count, 2)
        let filed = try XCTUnwrap(tasks.first { $0.id == original.id })
        XCTAssertEqual(filed.title, "Call Alex about invoices")
        XCTAssertEqual(filed.notes, "Keep these notes")
        XCTAssertEqual(filed.priority, .critical)
        XCTAssertEqual(filed.due, now)
        XCTAssertTrue(filed.notify)
        XCTAssertEqual(try context.fetch(FetchDescriptor<InboxItem>()).map(\.id), [second.id])
        let remaining = try XCTUnwrap(captures.first { $0.id == second.id })
        workspace.fileTask(remaining, area: nil, due: now.days(1), notify: true)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 2)
        XCTAssertEqual(tasks.first { $0.id == other.id }?.due, now.days(1))
        XCTAssertEqual(tasks.first { $0.id == other.id }?.notify, true)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<InboxItem>()), 0)
    }

    @MainActor func testDeletedCaptureTaskCanBeFiledAgain() throws {
        let store = try ModelContainer(for: InboxItem.self, TaskItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = store.mainContext
        let workspace = Workspace(context)
        let item = InboxItem("Keep the draft", kind: .task)
        XCTAssertTrue(workspace.capture(item, due: now))
        workspace.remove(try XCTUnwrap(item.capturedTask))
        XCTAssertNil(item.capturedTask)
        workspace.fileTask(item, area: nil, due: now, notify: false)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<InboxItem>()), 0)
    }

    @MainActor func testImportedCaptureEditsTheImportedTaskOnly() throws {
        let store = try ModelContainer(for: InboxItem.self, TaskItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = store.mainContext
        let workspace = Workspace(context)
        let item = InboxItem("Follow up", kind: .task)
        XCTAssertTrue(workspace.capture(item, due: now))
        let task = try XCTUnwrap(item.capturedTask)
        let file = try workspace.exportData(Records(tasks: [task], inbox: [item]))
        try workspace.importData(file)
        let copy = try XCTUnwrap(context.fetch(FetchDescriptor<InboxItem>()).first { $0.id != item.id })
        let linked = try XCTUnwrap(copy.capturedTask)
        XCTAssertNotEqual(linked.id, task.id)
        workspace.fileTask(copy) { $0.title = "Edited copy" }
        XCTAssertEqual(linked.title, "Edited copy")
        XCTAssertEqual(task.title, "Follow up")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<InboxItem>()), 1)
    }

    @MainActor func testInboxConversionDoesNotInsertASecondTask() throws {
        let schema = Schema([InboxItem.self, TaskItem.self, Project.self, LifeArea.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let item = InboxItem("Call the printer")
        context.insert(item)
        let workspace = Workspace(context)
        workspace.fileTask(item, area: nil, due: nil, notify: false)
        workspace.fileTask(item, area: nil, due: nil, notify: false)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<InboxItem>()), 0)
        XCTAssertEqual(try context.fetch(FetchDescriptor<TaskItem>()).first?.title, "Call the printer")
    }

    func testLegacyProjectImportKeepsExplicitRole() throws {
        let json = """
        {"areas":[],"projects":[{"source":"11111111-1111-1111-1111-111111111111","title":"Old","notes":"","status":"active","role":"strategic","milestones":[]}],"goals":[],"tasks":[],"blocks":[]}
        """
        let decoded = try JSONDecoder().decode(CommandSnapshot.self, from: Data(json.utf8))
        let project = try XCTUnwrap(decoded.projects.first)
        XCTAssertFalse(project.inheritsRole)
        XCTAssertEqual(project.resources, "")
        XCTAssertEqual(project.role, "strategic")
        XCTAssertEqual(project.title, "Old")
        XCTAssertTrue(decoded.routines.isEmpty)
        XCTAssertTrue(decoded.inbox.isEmpty)
        XCTAssertTrue(decoded.sessions.isEmpty)
        XCTAssertTrue(decoded.plans.isEmpty)
        XCTAssertTrue(decoded.programs.isEmpty)
        XCTAssertTrue(decoded.sermons.isEmpty)
        XCTAssertTrue(decoded.hubs.isEmpty)
        XCTAssertTrue(decoded.entries.isEmpty)
        XCTAssertTrue(decoded.moments.isEmpty)
        XCTAssertTrue(decoded.shares.isEmpty)
    }

    @MainActor func testCustomWorkspaceFieldsStayAttachedAfterImport() throws {
        let field = CustomField(name: "Scripture")
        let hub = CustomWorkspace("Messages", fields: [field])
        let entry = CustomEntry(workspaceID: hub.id, title: "Sunday", values: [CustomValue(field: field.id, text: "Romans 8")])
        let decoded = try JSONDecoder().decode(CommandSnapshot.self, from: JSONEncoder().encode(CommandSnapshot(Records(hubs: [hub], entries: [entry]))))
        let schema = Schema([CustomWorkspace.self, CustomEntry.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        decoded.insert(into: store.mainContext)
        try store.mainContext.save()
        let hubs = try store.mainContext.fetch(FetchDescriptor<CustomWorkspace>())
        let entries = try store.mainContext.fetch(FetchDescriptor<CustomEntry>())
        let restored = try XCTUnwrap(hubs.first)
        XCTAssertEqual(restored.fields.map(\.name), ["Scripture"])
        XCTAssertEqual(entries.first?.title, "Sunday")
        XCTAssertEqual(entries.first?.workspaceID, restored.id)
        XCTAssertEqual(entries.first?.values.first?.text, "Romans 8")
        XCTAssertEqual(entries.first?.values.first?.field, restored.fields.first?.id)
    }

    func testModuleLayoutHidesUnfinishedModulesAndPersistsOrder() {
        let defaults = UserDefaults(suiteName: "CommandModules-\(UUID().uuidString)")!
        let standard = ModuleLayout.standard
        XCTAssertEqual(standard.listed.map(\.id), [.projects, .training, .goals, .routines, .notes])
        XCTAssertEqual(standard.items.first { $0.id == .sermon }?.enabled, false)
        XCTAssertTrue(standard.pinned.isEmpty)
        let added = standard.setting(.sermon, enabled: true, pinned: true)
        XCTAssertEqual(added.items.first { $0.id == .sermon }?.enabled, false)
        XCTAssertTrue(added.pinned.isEmpty)
        let moved = standard.movingAvailable(from: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(moved.items.filter { $0.id.available }.map(\.id), [.training, .goals, .projects, .routines, .notes])
        let quiet = moved.setting(.goals, enabled: false, pinned: false)
        XCTAssertEqual(quiet.listed.map(\.id), [.training, .projects, .routines, .notes])
        ModuleStore.save(quiet, defaults)
        XCTAssertEqual(ModuleStore.load(defaults).listed.map(\.id), [.training, .projects, .routines, .notes])
        XCTAssertEqual(ModuleStore.load(defaults).items.first { $0.id == .sermon }?.enabled, false)
        let legacy = ModuleLayout(items: ModuleID.allCases.map {
            ModuleLayout.Item(id: $0, enabled: $0 == .projects || $0 == .goals || $0 == .routines, pinned: false)
        }, catalog: 0)
        let opened = legacy.normalized()
        XCTAssertEqual(opened.catalog, 3)
        XCTAssertEqual(opened.items.first { $0.id == .training }?.enabled, true)
        XCTAssertEqual(opened.items.first { $0.id == .sermon }?.enabled, false)
        XCTAssertEqual(opened.items.first { $0.id == .notes }?.enabled, true)
        XCTAssertEqual(opened.items.first { $0.id == .projects }?.enabled, true)
        XCTAssertEqual(opened.setting(.training, enabled: false, pinned: false).items.first { $0.id == .training }?.enabled, false)
    }

    func testModuleSignalsDoNotDuplicateASharedTask() {
        let area = LifeArea("Career", "briefcase.fill", 1, position: 0)
        let project = Project("Launch", area: area)
        let goal = Goal("Ship", area: area)
        let shared = TaskItem("Write", area: area)
        shared.project = project
        shared.goal = goal
        let block = UUID()
        let data = Records(areas: [area], projects: [project], tasks: [shared], goals: [goal])
        let signals = ModuleBridge.signals(data)
        let ids = signals.flatMap(\.taskIDs)
        XCTAssertEqual(ids.filter { $0 == shared.id }.count, 2)
        XCTAssertEqual(ModuleBridge.merged(ids).filter { $0 == shared.id }.count, 1)
        XCTAssertEqual(signals.first { $0.module == .routines }?.blockIDs, [])
        XCTAssertEqual(ModuleBridge.merged([block, block]).count, 1)
        XCTAssertTrue(signals.allSatisfy { $0.module.available })
    }

    @MainActor func testBackupRestoresRoutinesInboxFocusAndPlans() throws {
        let area = LifeArea("Health", "heart.fill", 5, position: 0)
        let task = TaskItem("Run", area: area, due: now)
        let step = StepItem(title: "Stretch")
        let routine = Routine("Morning", area: area)
        routine.steps = [step]
        let log = RoutineLog(routineID: routine.id, day: now.day)
        log.doneIDs = [step.id]
        let note = InboxItem("Trail idea", kind: .idea)
        note.area = area
        let session = FocusSession(start: now.addingTimeInterval(-600), end: now, subject: "Run", area: area)
        session.taskID = task.id
        let plan = DailyPlan(day: now.day)
        plan.taskIDs = [task.id]
        let snapshot = CommandSnapshot(Records(areas: [area], tasks: [task], sessions: [session], inbox: [note], plans: [plan], routines: [routine], logs: [log]))
        var decoded = try JSONDecoder().decode(CommandSnapshot.self, from: JSONEncoder().encode(snapshot))
        decoded.plans.append(CommandSnapshot.PlanRecord(source: UUID(), day: now.day.days(1), taskIDs: [UUID()]))
        let schema = Schema([LifeArea.self, Project.self, TaskItem.self, Goal.self, ScheduleBlock.self, Routine.self, RoutineLog.self, InboxItem.self, FocusSession.self, DailyPlan.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        decoded.insert(into: store.mainContext)
        try store.mainContext.save()
        let tasks = try store.mainContext.fetch(FetchDescriptor<TaskItem>())
        let routines = try store.mainContext.fetch(FetchDescriptor<Routine>())
        let logs = try store.mainContext.fetch(FetchDescriptor<RoutineLog>())
        let inbox = try store.mainContext.fetch(FetchDescriptor<InboxItem>())
        let sessions = try store.mainContext.fetch(FetchDescriptor<FocusSession>())
        let plans = try store.mainContext.fetch(FetchDescriptor<DailyPlan>())
        let restored = try XCTUnwrap(tasks.first)
        XCTAssertNotEqual(restored.id, task.id)
        XCTAssertEqual(routines.count, 1)
        XCTAssertNotEqual(routines.first?.id, routine.id)
        XCTAssertEqual(routines.first?.steps.map(\.id), [step.id])
        XCTAssertEqual(logs.first?.routineID, routines.first?.id)
        XCTAssertEqual(logs.first?.doneIDs, [step.id])
        XCTAssertEqual(inbox.first?.area?.name, "Health")
        XCTAssertNotEqual(inbox.first?.id, note.id)
        XCTAssertEqual(sessions.first?.taskID, restored.id)
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans.first?.taskIDs, [restored.id])
    }

    @MainActor func testWorkoutAndSermonStayOnDeviceAndRemap() throws {
        let area = LifeArea("Health", "heart.fill", 5, position: 0)
        let exercise = Exercise("Row", unit: .pounds)
        let program = TrainingProgram("Back", area: area)
        program.weekdays = 1
        program.slots = [ExerciseSlot(exerciseID: exercise.id, sets: 2, reps: 8)]
        let sermon = Sermon("Case Closed", area: area)
        let schema = Schema([LifeArea.self, TaskItem.self, ScheduleBlock.self, Exercise.self, TrainingProgram.self,
                             WorkoutSession.self, WorkoutSet.self, PersonalRecord.self, Sermon.self,
                             ScriptureReference.self, OutlineSection.self, ResearchNote.self, SermonDelivery.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        context.insert(area)
        context.insert(exercise)
        context.insert(program)
        context.insert(sermon)
        let workspace = Workspace(context)
        let session = workspace.logWorkout(program)
        let performed = try context.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(performed.count, 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ScheduleBlock>()), 1)
        performed[0].weight = 100
        performed[0].completed = true
        TrainingPlan.noteRecord(performed[0], among: [], in: context)
        let mark = try XCTUnwrap(try context.fetch(FetchDescriptor<PersonalRecord>()).first)
        XCTAssertEqual(mark.value, 100)
        performed[0].weight = 80
        TrainingPlan.noteRecord(performed[0], among: [mark], in: context)
        XCTAssertEqual(mark.value, 100)
        workspace.addPreparationTask(to: sermon)
        context.insert(ScriptureReference(sermonID: sermon.id, reference: "John 3"))
        let task = try XCTUnwrap(try context.fetch(FetchDescriptor<TaskItem>()).first)
        XCTAssertEqual(sermon.taskIDs, [task.id])
        let when = try XCTUnwrap(TrainingPlan.nextStart(program, after: now.day))
        XCTAssertGreaterThan(when, now.day)
        let data = Records(areas: [area], tasks: [task], programs: [program], exercises: [exercise], workouts: [session],
                           sets: performed, marks: [mark], sermons: [sermon],
                           scriptures: try context.fetch(FetchDescriptor<ScriptureReference>()))
        let decoded = try JSONDecoder().decode(CommandSnapshot.self, from: JSONEncoder().encode(CommandSnapshot(data)))
        let copy = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        decoded.insert(into: copy.mainContext)
        try copy.mainContext.save()
        let copiedProgram = try XCTUnwrap(try copy.mainContext.fetch(FetchDescriptor<TrainingProgram>()).first)
        let copiedExercise = try XCTUnwrap(try copy.mainContext.fetch(FetchDescriptor<Exercise>()).first)
        XCTAssertNotEqual(copiedProgram.id, program.id)
        XCTAssertEqual(copiedProgram.slots.first?.exerciseID, copiedExercise.id)
        let copiedSession = try XCTUnwrap(try copy.mainContext.fetch(FetchDescriptor<WorkoutSession>()).first)
        XCTAssertEqual(copiedSession.programID, copiedProgram.id)
        XCTAssertNil(copiedSession.taskID)
        let copiedSets = try copy.mainContext.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(copiedSets.count, 2)
        XCTAssertTrue(copiedSets.allSatisfy { $0.exerciseID == copiedExercise.id && $0.sessionID == copiedSession.id })
        let copiedSermon = try XCTUnwrap(try copy.mainContext.fetch(FetchDescriptor<Sermon>()).first)
        let copiedTask = try XCTUnwrap(try copy.mainContext.fetch(FetchDescriptor<TaskItem>()).first)
        XCTAssertEqual(copiedSermon.taskIDs, [copiedTask.id])
        XCTAssertEqual(try copy.mainContext.fetch(FetchDescriptor<ScriptureReference>()).first?.sermonID, copiedSermon.id)
        XCTAssertNotEqual(copiedSermon.id, sermon.id)
    }

    func testLifeEngineSkipsRowsTodayAlreadyShows() {
        let only = TaskItem("Solo", due: now.addingTimeInterval(-60))
        XCTAssertTrue(LifeEngine.items(Records(tasks: [only], now: now), moments: [], shared: []).isEmpty)

        let tasks = (0..<12).map { TaskItem("Late \($0)", due: now.addingTimeInterval(Double(-3600 * ($0 + 1)))) }
        let crowded = Records(tasks: tasks, now: now)
        let feed = LifeEngine.items(crowded, moments: [], shared: [])
        let shown = Briefing(crowded).priorities
        XCTAssertEqual(shown.count, 3)
        XCTAssertEqual(feed.count, LifeEngine.limit)
        XCTAssertTrue(feed.allSatisfy { $0.role == .overdue && $0.id.hasPrefix("task-") })
        XCTAssertTrue(feed.allSatisfy { item in
            if case .task(let id) = item.target { return !shown.map(\.id).contains(id) }
            return false
        })
        XCTAssertTrue(Set(feed.map(\.title)).isDisjoint(with: Set(shown.map(\.title))))
    }

    func testFoldersAndTrainingContributeWithoutDuplicating() {
        let rent = TaskItem("Rent", due: now.addingTimeInterval(-10_000))
        let lateA = TaskItem("Late A", due: now.addingTimeInterval(-3000))
        let lateB = TaskItem("Late B", due: now.addingTimeInterval(-2000))
        let lateC = TaskItem("Late C", due: now.addingTimeInterval(-1000))
        let pack = TaskItem("Pack")
        pack.planned = now.day.at(15)
        let bills = CustomWorkspace("Bills")
        let quiet = CustomWorkspace("Quiet")
        let water = CustomEntry(workspaceID: bills.id, title: "Water")
        let invoice = CustomEntry(workspaceID: bills.id, title: "Invoice")
        let passport = CustomEntry(workspaceID: bills.id, title: "Passport")
        let taxes = CustomEntry(workspaceID: bills.id, title: "Taxes")
        let rented = CustomEntry(workspaceID: bills.id, title: "Rent")
        let secret = CustomEntry(workspaceID: quiet.id, title: "Secret")
        let waterMoment = EntryMomentRecord(entryID: water.id)
        waterMoment.due = now.days(1)
        waterMoment.notify = true
        let invoiceMoment = EntryMomentRecord(entryID: invoice.id)
        invoiceMoment.due = now.addingTimeInterval(-3600)
        let passportMoment = EntryMomentRecord(entryID: passport.id)
        passportMoment.due = now.days(10)
        passportMoment.pinned = true
        let taxesMoment = EntryMomentRecord(entryID: taxes.id)
        taxesMoment.due = now.days(10)
        let rentMoment = EntryMomentRecord(entryID: rented.id)
        rentMoment.due = now.days(1)
        let secretMoment = EntryMomentRecord(entryID: secret.id)
        secretMoment.due = now.days(1)
        secretMoment.notify = true
        secretMoment.pinned = true
        let data = Records(tasks: [rent, lateA, lateB, lateC, pack], hubs: [bills, quiet],
                           entries: [water, invoice, passport, taxes, rented, secret],
                           moments: [waterMoment, invoiceMoment, passportMoment, taxesMoment, rentMoment, secretMoment],
                           shares: [FolderShare(workspaceID: bills.id, showsOnToday: true)], now: now)
        let feed = LifeEngine.items(data, moments: data.entryMoments, shared: data.sharedFolders)
        XCTAssertTrue(feed.contains { $0.title == "Late C" && $0.role == .overdue && $0.id.hasPrefix("task-") })
        XCTAssertTrue(feed.contains { $0.title == "Pack" && $0.role == .scheduled })
        XCTAssertTrue(feed.contains { $0.title == "Invoice" && $0.role == .overdue && $0.id.hasPrefix("entry-") })
        XCTAssertTrue(feed.contains { $0.title == "Water" && $0.role == .reminder && $0.detail.contains("Bills") })
        XCTAssertTrue(feed.contains { $0.title == "Passport" && $0.role == .action })
        XCTAssertFalse(feed.contains { $0.title == "Taxes" || $0.title == "Secret" || $0.title == "Rent" || $0.title == "Late A" })
        let alerts = data.alerts.map(\.id)
        XCTAssertTrue(alerts.contains("entry.\(water.id.uuidString)"))
        XCTAssertTrue(alerts.contains("entry.\(secret.id.uuidString)"))
        XCTAssertFalse(alerts.contains("entry.\(invoice.id.uuidString)"))

        let soon = now.addingTimeInterval(3600)
        let parts = Calendar.current.dateComponents([.hour, .minute], from: soon)
        let program = TrainingProgram("Squat")
        program.weekdays = 127
        program.startMinutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let open = LifeEngine.items(Records(programs: [program], now: now), moments: [], shared: [])
        XCTAssertEqual(open.map(\.title), ["Squat"])
        XCTAssertTrue(open[0].id.hasPrefix("training-"))
        let block = ScheduleBlock("Squat", start: now, end: now.addingTimeInterval(3600))
        let busy = LifeEngine.items(Records(blocks: [block], programs: [program], now: now), moments: [], shared: [])
        XCTAssertFalse(busy.contains { $0.title == "Squat" })

        let session = WorkoutSession("Squat", start: now, end: now)
        let set = WorkoutSet(sessionID: session.id, exerciseID: UUID(), reps: 5)
        set.weight = 10
        set.completed = true
        let logged = LifeEngine.items(Records(workouts: [session], sets: [set], now: now), moments: [], shared: [])
        XCTAssertTrue(logged.contains { $0.id == "progress-training" && $0.role == .progress && $0.detail == "50 lifted" })
    }

    func testSearchGroupsRecordsAndUsesStableIdentifiers() {
        let area = LifeArea("Work", "star", 0, position: 0)
        let task = TaskItem("Spare key", area: area)
        task.notes = "On the hook"
        let project = Project("Kitchen", area: area)
        let goal = Goal("Launch", area: area)
        let note = InboxItem("Packing list", kind: .note)
        let idea = InboxItem("Paint the door", kind: .idea)
        let reminder = InboxItem("Take the bins", kind: .reminder)
        let routine = Routine("Evening close")
        let program = TrainingProgram("Squat day")
        let exercise = Exercise("Row")
        let sermon = Sermon("Case Closed")
        sermon.scripture = "John 3"
        let field = CustomField(name: "Scripture")
        let hub = CustomWorkspace("Messages", fields: [field])
        let entry = CustomEntry(workspaceID: hub.id, title: "Sunday", values: [CustomValue(field: field.id, text: "Romans 8")])
        let block = ScheduleBlock("Dentist", start: now, end: now.addingTimeInterval(1800))
        let event = Commitment(id: "cal-dentist", title: "Dentist", start: block.start, end: block.end, block: nil)
        let data = Records(areas: [area], projects: [project], tasks: [task], goals: [goal], blocks: [block],
                           inbox: [note, idea, reminder], routines: [routine], programs: [program], exercises: [exercise],
                           sermons: [sermon], hubs: [hub], entries: [entry], events: [event], now: now)
        XCTAssertTrue(LifeSearch.find("", in: data).isEmpty)
        XCTAssertTrue(LifeSearch.find("   ", in: data).isEmpty)
        let spare = LifeSearch.find("spare", in: data)
        XCTAssertEqual(spare.map(\.group), ["Tasks"])
        XCTAssertTrue(spare[0].id.hasPrefix("task-"))
        XCTAssertEqual(spare[0].target, .task(task.id))
        XCTAssertEqual(LifeSearch.find("kitchen", in: data).map(\.id), ["project-\(project.id.uuidString)"])
        XCTAssertEqual(LifeSearch.find("launch", in: data).map(\.group), ["Goals"])
        XCTAssertTrue(LifeSearch.find("packing", in: data)[0].id.hasPrefix("note-"))
        XCTAssertTrue(LifeSearch.find("paint", in: data)[0].id.hasPrefix("idea-"))
        XCTAssertEqual(LifeSearch.find("bins", in: data).map(\.group), ["Reminders"])
        XCTAssertTrue(LifeSearch.find("evening", in: data)[0].id.hasPrefix("routine-"))
        XCTAssertTrue(LifeSearch.find("squat", in: data)[0].id.hasPrefix("program-"))
        XCTAssertEqual(LifeSearch.find("row", in: data).map(\.group), ["Training"])
        XCTAssertTrue(LifeSearch.find("case", in: data)[0].id.hasPrefix("sermon-"))
        XCTAssertEqual(LifeSearch.find("scripture", in: data).map(\.group), ["Workspaces"])
        XCTAssertTrue(LifeSearch.find("romans", in: data)[0].id.hasPrefix("entry-"))
        let schedule = LifeSearch.find("dentist", in: data)
        XCTAssertEqual(schedule.count, 1)
        XCTAssertTrue(schedule[0].id.hasPrefix("block-"))
        XCTAssertEqual(schedule[0].target, .block(block.id))
    }

    @MainActor func testBackupKeepsFolderPlansAndReadsOlderFiles() throws {
        let hub = CustomWorkspace("Bills")
        let entry = CustomEntry(workspaceID: hub.id, title: "Rent")
        let moment = EntryMomentRecord(entryID: entry.id)
        moment.due = now
        moment.notify = true
        moment.pinned = true
        let share = FolderShare(workspaceID: hub.id, showsOnToday: true)
        let decoded = try JSONDecoder().decode(CommandSnapshot.self, from: JSONEncoder().encode(CommandSnapshot(
            Records(hubs: [hub], entries: [entry], moments: [moment], shares: [share]))))
        XCTAssertEqual(Set(CommandSnapshot.CodingKeys.allCases.map(\.rawValue)), Set(CommandSnapshot.covered))
        XCTAssertTrue(CommandSnapshot.excluded.contains { $0.contains("Calendar") })
        XCTAssertTrue(CommandSnapshot.excluded.contains { $0.contains("UserDefaults") })
        XCTAssertTrue(CommandSnapshot.excluded.contains { $0.contains("block") })
        let schema = Schema([CustomWorkspace.self, CustomEntry.self, EntryMomentRecord.self, FolderShare.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        decoded.insert(into: store.mainContext)
        try store.mainContext.save()
        let restoredHub = try XCTUnwrap(try store.mainContext.fetch(FetchDescriptor<CustomWorkspace>()).first)
        let restoredEntry = try XCTUnwrap(try store.mainContext.fetch(FetchDescriptor<CustomEntry>()).first)
        let restoredMoment = try XCTUnwrap(try store.mainContext.fetch(FetchDescriptor<EntryMomentRecord>()).first)
        let restoredShare = try XCTUnwrap(try store.mainContext.fetch(FetchDescriptor<FolderShare>()).first)
        XCTAssertNotEqual(restoredHub.id, hub.id)
        XCTAssertNotEqual(restoredEntry.id, entry.id)
        XCTAssertEqual(restoredEntry.workspaceID, restoredHub.id)
        XCTAssertEqual(restoredEntry.title, "Rent")
        XCTAssertEqual(restoredMoment.entryID, restoredEntry.id)
        XCTAssertEqual(restoredMoment.notify, true)
        XCTAssertEqual(restoredMoment.pinned, true)
        XCTAssertEqual(restoredMoment.due?.timeIntervalSince1970 ?? 0, now.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(restoredShare.workspaceID, restoredHub.id)
        XCTAssertTrue(restoredShare.showsOnToday)
        let old = Data(#"{"entries":[{"workspace":"22222222-2222-2222-2222-222222222222","title":"Hello","values":[]}]}"#.utf8)
        let legacy = try JSONDecoder().decode(CommandSnapshot.self, from: old)
        XCTAssertEqual(legacy.entries.first?.title, "Hello")
        XCTAssertTrue(legacy.moments.isEmpty)
        XCTAssertTrue(legacy.shares.isEmpty)
    }

    func testModuleContractsNameFutureModulesWithoutScreens() {
        XCTAssertEqual(ModuleContract.all.map(\.id), ["training", "sermon", "people", "money", "health"])
        XCTAssertEqual(ModuleContract.all.filter(\.screen).map(\.id), ["training"])
        XCTAssertTrue(ModuleContract.all.allSatisfy { $0.shares.localizedStandardContains("backup") })
        XCTAssertTrue(ModuleContract.all.first { $0.id == "people" }?.owns.contains("No records yet") == true)
        XCTAssertTrue(ModuleContract.all.first { $0.id == "money" }?.owns.contains("No records yet") == true)
        XCTAssertTrue(ModuleContract.all.first { $0.id == "health" }?.owns.contains("No records yet") == true)
    }

    func testCalendarMappingKeepsRecurringOccurrencesAndDropsCanceledDuplicates() {
        let start = now
        var first = sampleEvent("series-1", title: "Standup", start: start, calendar: "work")
        first.seriesID = "series"
        var second = sampleEvent("series-2", title: "Standup", start: start.addingTimeInterval(86400), calendar: "work")
        second.seriesID = "series"
        let rows = CalendarBridge.visible(events: [
            first, second, first,
            sampleEvent("holiday", title: "Holiday", start: start, calendar: "home", allDay: true, writable: false),
            sampleEvent("gone", title: "Canceled", start: start, calendar: "work", canceled: true)
        ], blocks: [], busyCalendarIDs: [], exportedIDs: [])
        XCTAssertEqual(rows.map(\.id), ["holiday", "series-1", "series-2"])
        XCTAssertEqual(rows.first { $0.allDay }?.title, "Holiday")
        XCTAssertFalse(rows.contains { $0.title == "Canceled" })
    }

    func testCalendarDropsExportedEventsAndMatchingBlocks() {
        let start = now
        let exported = sampleEvent("exported", title: "Dentist", start: start, calendar: "work")
        let named = sampleEvent("named", title: "Dentist", start: start.addingTimeInterval(30), calendar: "work")
        let other = sampleEvent("other", title: "Lunch", start: start.addingTimeInterval(7200), calendar: "exchange")
        let rows = CalendarBridge.visible(
            events: [exported, named, other],
            blocks: [LocalBlockStamp(title: "Dentist", start: start)],
            busyCalendarIDs: [],
            exportedIDs: [exported.occurrenceID]
        )
        XCTAssertEqual(rows.map(\.id), ["other"])
        let block = ScheduleBlock("Dentist", start: start, end: start.addingTimeInterval(3600))
        let data = Records(blocks: [block], events: [Commitment(id: "cal", title: "Dentist", start: start, end: start.addingTimeInterval(3600))], now: start)
        XCTAssertEqual(data.schedule.count, 1)
        XCTAssertNotNil(data.schedule[0].block)
    }

    func testBusyModeHidesTheTitleAndStillCountsAConflict() {
        let start = now.day.at(10)
        let rows = CalendarBridge.visible(events: [
            sampleEvent("secret", title: "Private review", start: start, calendar: "personal")
        ], blocks: [], busyCalendarIDs: ["personal"], exportedIDs: [])
        XCTAssertEqual(rows.map(\.title), ["Busy"])
        XCTAssertTrue(rows[0].busy)
        XCTAssertFalse(rows[0].writable)
        XCTAssertEqual(rows[0].colorHex, "#112233")
        XCTAssertEqual(rows[0].start, start)
        XCTAssertEqual(rows[0].end, start.addingTimeInterval(3600))
        let other = Commitment(id: "deep", title: "Deep work", start: start, end: start.addingTimeInterval(3600), calendarID: "icloud")
        XCTAssertEqual(Capacity.overlapCount(rows + [other]), 1)
        let holiday = sampleEvent("holiday", title: "Holiday", start: start, calendar: "google", allDay: true)
        let allDay = CalendarBridge.visible(events: [holiday], blocks: [], busyCalendarIDs: [], exportedIDs: [])
        XCTAssertEqual(Capacity.overlapCount(rows + allDay), 0)
    }

    func testDisconnectedCalendarProducesNoCommitments() {
        let event = sampleEvent("one", title: "One", start: now, calendar: "work")
        XCTAssertTrue(CalendarBridge.commitments(readable: false, events: [event], blocks: [], busyCalendarIDs: [], exportedIDs: []).isEmpty)
        XCTAssertEqual(CalendarBridge.commitments(readable: true, events: [event], blocks: [], busyCalendarIDs: [], exportedIDs: []).count, 1)
        XCTAssertFalse(CalendarWrite.allowed(connected: true, denied: false, confirmed: false, writable: true))
        XCTAssertFalse(CalendarWrite.allowed(connected: false, denied: false, confirmed: true, writable: true))
        XCTAssertFalse(CalendarWrite.allowed(connected: true, denied: true, confirmed: true, writable: true))
        XCTAssertFalse(CalendarWrite.allowed(connected: true, denied: false, confirmed: true, writable: false))
        XCTAssertTrue(CalendarWrite.allowed(connected: true, denied: false, confirmed: true, writable: true))
    }

    func testSleepOverlapMergesAndMissingTotalsStayNil() {
        let start = now
        let merged = HealthMath.sleepMinutes([
            HealthInterval(start: start, end: start.addingTimeInterval(3600)),
            HealthInterval(start: start.addingTimeInterval(1800), end: start.addingTimeInterval(7200)),
            HealthInterval(start: start.addingTimeInterval(8000), end: start.addingTimeInterval(9800))
        ])
        XCTAssertEqual(merged ?? -1, 150, accuracy: 0.01)
        XCTAssertNil(HealthMath.sleepMinutes([]))
        XCTAssertNil(HealthMath.sleepMinutes([HealthInterval(start: start, end: start)]))
        XCTAssertFalse(HealthMath.counts(.inBed))
        XCTAssertFalse(HealthMath.counts(.awake))
        XCTAssertTrue(HealthMath.counts(.asleep))
        XCTAssertTrue(HealthMath.counts(.core))
        XCTAssertTrue(HealthMath.counts(.deep))
        XCTAssertTrue(HealthMath.counts(.rem))
        XCTAssertNil(HealthMath.total([]))
        XCTAssertEqual(HealthMath.total([0]), 0)
        XCTAssertTrue(HealthReading().lines.isEmpty)
        var reading = HealthReading()
        reading.steps = 0
        XCTAssertEqual(reading.lines.map(\.id), ["steps"])
        XCTAssertFalse(reading.lines.contains { $0.name == "Sleep" })
    }

    func testWorkoutMatchingAndDuplicatesDoNotInventSets() {
        let id = UUID()
        let other = UUID()
        let workout = ImportedWorkout(id: "hk-1", title: "Squat day", source: "Apple Watch", start: now, end: now.addingTimeInterval(3600))
        let copy = ImportedWorkout(id: "hk-2", title: "Squat day", source: "iPhone", start: now.addingTimeInterval(20), end: now.addingTimeInterval(3600))
        XCTAssertEqual(HealthMath.deduped([workout, workout, copy]).map(\.id), ["hk-1"])
        let planned = PlannedSession(id: id, name: "Squat day", start: now.addingTimeInterval(600))
        let same = PlannedSession(id: other, name: "Squat day", start: now.addingTimeInterval(1200))
        XCTAssertEqual(WorkoutMatch.decide(workout, planned: [planned], confirmed: [:], separate: [], known: []), .planned(id))
        XCTAssertEqual(WorkoutMatch.decide(workout, planned: [planned, same], confirmed: [:], separate: [], known: []), .choose([id, other].sorted { $0.uuidString < $1.uuidString }))
        XCTAssertEqual(WorkoutMatch.decide(workout, planned: [planned], confirmed: [workout.id: id], separate: [], known: []), .linked(id))
        XCTAssertEqual(WorkoutMatch.decide(workout, planned: [planned], confirmed: [:], separate: [], known: [workout.id]), .duplicate)
        XCTAssertEqual(WorkoutMatch.decide(workout, planned: [planned], confirmed: [:], separate: [workout.id], known: []), .separate)
        XCTAssertEqual(WorkoutMatch.decide(workout, planned: [PlannedSession(id: other, name: "Run", start: now)], confirmed: [:], separate: [], known: []), .separate)
    }

    func testWeeklyActivityAndDashboardOmitMissingData() {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: now)
        let bit = weekday == 1 ? 6 : weekday - 2
        let workout = ImportedWorkout(id: "hk", title: "Running", source: "Watch", start: now, end: now.addingTimeInterval(1800))
        let summary = ActivityMath.summarize(programs: [1 << bit], logged: [now], imported: [workout, workout], interval: now.week, calendar: calendar)
        XCTAssertEqual(summary.planned, 1)
        XCTAssertEqual(summary.logged, 1)
        XCTAssertEqual(summary.imported, 1)
        XCTAssertEqual(summary.importedMinutes, 30)
        XCTAssertTrue(summary.line.contains("from Apple Health"))
        let empty = ActivityMath.summarize(programs: [], logged: [], imported: [], interval: now.week)
        XCTAssertNil(empty.importedMinutes)
        XCTAssertTrue(empty.line.isEmpty)
        let shown = LifeEngine.items(Records(now: now), moments: [], shared: [], activity: [workout])
        XCTAssertEqual(shown.map(\.id), ["health-hk"])
        XCTAssertEqual(shown[0].target, .training)
        let event = Commitment(id: "e", title: "Running", start: now, end: now.addingTimeInterval(1800))
        let hidden = LifeEngine.items(Records(events: [event], now: now), moments: [], shared: [], activity: [workout])
        XCTAssertFalse(hidden.contains { $0.id.hasPrefix("health-") })
        let yesterday = ImportedWorkout(id: "old", title: "Walk", source: "Watch", start: now.days(-1), end: now.days(-1).addingTimeInterval(600))
        XCTAssertFalse(LifeEngine.items(Records(now: now), moments: [], shared: [], activity: [yesterday]).contains { $0.id.hasPrefix("health-") })
        XCTAssertFalse(LifeEngine.items(Records(now: now), moments: [], shared: []).contains { $0.id.hasPrefix("health-") })
    }

    func testHealthAccessAndIntegrationPreferences() {
        for access in [HealthAccess.unsupported, .notAsked, .asked] {
            XCTAssertFalse(access.detail.localizedLowercase.contains("granted"))
        }
        XCTAssertFalse(HealthAccess.backgroundDeliveryEnabled)
        XCTAssertEqual(HealthAccess.backgroundNote, "Limiqo refreshes data from Apple Health when you open the app.")
        XCTAssertFalse(HealthAccess.backgroundNote.localizedLowercase.contains("sdk"))
        XCTAssertNil(HealthReading().todayLine)
        XCTAssertNil(HealthReading(heartRate: 72, workouts: [ImportedWorkout(id: "hk", title: "Running", source: "Watch", start: now, end: now.addingTimeInterval(600))]).todayLine)
        let line = HealthReading(steps: 1234, exerciseMinutes: 22).todayLine
        XCTAssertTrue(line?.contains("steps") == true)
        XCTAssertTrue(line?.contains("exercise") == true)
        XCTAssertFalse(line?.contains("bpm") == true)
        let suite = "command-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        IntegrationPrefs.setBusy(["b", "a"], defaults: defaults, store: suite)
        XCTAssertEqual(IntegrationPrefs.busyIDs(defaults: defaults, store: suite), ["a", "b"])
        let block = UUID()
        let program = UUID()
        IntegrationPrefs.rememberExport(block: block, occurrence: "occ", eventID: "evt", defaults: defaults, store: suite)
        XCTAssertTrue(IntegrationPrefs.exportedIDs(defaults: defaults, store: suite).isSuperset(of: ["occ", "evt"]))
        XCTAssertEqual(IntegrationPrefs.eventID(for: block, defaults: defaults, store: suite), "evt")
        IntegrationPrefs.confirm(workout: "hk", program: program, defaults: defaults, store: suite)
        XCTAssertEqual(IntegrationPrefs.confirmed(defaults: defaults, store: suite)["hk"], program)
        IntegrationPrefs.keepSeparate(workout: "hk", defaults: defaults, store: suite)
        XCTAssertNil(IntegrationPrefs.confirmed(defaults: defaults, store: suite)["hk"])
        XCTAssertTrue(IntegrationPrefs.separate(defaults: defaults, store: suite).contains("hk"))
        defaults.removePersistentDomain(forName: suite)
    }

    func testCalendarSelectionDistinguishesAllFromNoneAndReadsLegacyPreferences() throws {
        let suite = "command-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = "personal"
        func selection() -> Set<String>? {
            IntegrationPrefs.calendarSelection(defaults: defaults, store: store)
        }
        XCTAssertNil(selection())
        defaults.set([String](), forKey: "calendarIDs.\(store)")
        XCTAssertNil(selection())
        defaults.set(["home"], forKey: "calendarIDs.\(store)")
        XCTAssertEqual(selection(), ["home"])

        IntegrationPrefs.setCalendarSelection([], defaults: defaults, store: store)
        XCTAssertEqual(selection(), [])
        XCTAssertNil(IntegrationPrefs.calendarSelection(defaults: defaults, store: "other"))
        IntegrationPrefs.setCalendarSelection(["work"], defaults: defaults, store: store)
        XCTAssertEqual(selection(), ["work"])
        IntegrationPrefs.setCalendarSelection(nil, defaults: defaults, store: store)
        XCTAssertNil(selection())
    }

    func testBackupLeavesHealthAndCalendarPrivacyOut() throws {
        XCTAssertFalse(CommandSnapshot.covered.contains { $0.localizedStandardContains("health") })
        XCTAssertTrue(CommandSnapshot.excluded.contains { $0.contains("Health") })
        XCTAssertTrue(CommandSnapshot.excluded.contains { $0.contains("Calendar") })
        XCTAssertTrue(CommandSnapshot.excluded.contains { $0.contains("UserDefaults") })
    }

    private func sampleEvent(_ id: String, title: String, start: Date, calendar: String, allDay: Bool = false, canceled: Bool = false, writable: Bool = true) -> CalendarEventInput {
        CalendarEventInput(occurrenceID: id, seriesID: id, eventID: "event-\(id)", calendarID: calendar, title: title, start: start, end: start.addingTimeInterval(allDay ? 86400 : 3600), allDay: allDay, canceled: canceled, writable: writable, colorHex: "#112233")
    }

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static var monday: Date {
        utc.date(from: DateComponents(timeZone: utc.timeZone, year: 2026, month: 1, day: 12))!
    }
}

extension PlanningTests {
    func testCalendarEditTargetsOnlyOriginalOccurrence() throws {
        let first = sampleEvent("one", title: "Meeting", start: now, calendar: "work")
        var third = sampleEvent("three", title: "Meeting", start: now.days(14), calendar: "work")
        third.seriesID = first.seriesID
        third.eventID = first.eventID
        let original = try XCTUnwrap(CalendarBridge.visible(events: [third], blocks: [], busyCalendarIDs: [], exportedIDs: []).first)
        XCTAssertEqual(try CalendarWrite.index(of: original, in: [first, third]), 1)
        XCTAssertThrowsError(try CalendarWrite.index(of: original, in: [first]))
        XCTAssertThrowsError(try CalendarWrite.index(of: original, in: [third, third]))
        third.start = now.days(15)
        XCTAssertThrowsError(try CalendarWrite.index(of: original, in: [third]))
    }

    func testMovedExportAndLocalDeletion() throws {
        let block = ScheduleBlock("Meeting", start: now, end: now.addingTimeInterval(3600))
        let stamp = LocalBlockStamp(title: block.title, start: now, id: block.id, end: block.end)
        var moved = sampleEvent("moved", title: "Meeting", start: now.days(9), calendar: "work")
        let time = try XCTUnwrap(CalendarBridge.linkedTime(stamp, originalStart: now, originalEnd: block.end,
                                                          originalOccurrence: "old", event: moved))
        let records = Records(blocks: [block], linkedTimes: [block.id: time])
        XCTAssertTrue(records.agenda(now).isEmpty)
        XCTAssertEqual(records.agenda(moved.start).map(\.start), [moved.start])
        XCTAssertEqual(Records(blocks: [block]).schedule.first?.start, now)
        XCTAssertEqual(CalendarBridge.visible(events: [moved], blocks: [], busyCalendarIDs: [], exportedIDs: []).count, 1)
        moved.canceled = true
        XCTAssertNil(CalendarBridge.linkedTime(stamp, originalStart: now, originalEnd: block.end,
                                               originalOccurrence: "old", event: moved))
    }

    @MainActor func testExportValidationAndExplicitRecovery() throws {
        let service = CalendarService()
        let id = UUID()
        for (title, end) in [("  ", now.days(1)), ("Block", now), ("Block", now.days(-1))] {
            XCTAssertThrowsError(try service.export(title: title, start: now, end: end, calendarID: nil, blockID: id, confirmed: true)) {
                XCTAssertEqual($0 as? CalendarWriteError, .invalid)
            }
        }
        XCTAssertThrowsError(try service.export(title: "Block", start: now, end: now.days(1), calendarID: "test", blockID: id, confirmed: false)) {
            XCTAssertEqual($0 as? CalendarWriteError, .unconfirmed)
        }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        IntegrationPrefs.rememberExport(block: id, occurrence: "old", eventID: "missing", defaults: defaults)
        XCTAssertEqual(IntegrationPrefs.eventID(for: id, defaults: defaults), "missing")
        IntegrationPrefs.unlink(id, defaults: defaults)
        XCTAssertNil(IntegrationPrefs.eventID(for: id, defaults: defaults))
    }

    @MainActor func testDisconnectRejectsLateHealthReading() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let source = ControlledHealthSource()
        let service = HealthService(source: source, defaults: defaults)
        await service.connect()
        XCTAssertEqual(service.reading.steps, 1234)
        source.beforeReturn = { [weak service] in service?.disconnect() }
        await service.refresh()
        XCTAssertFalse(service.enabled)
        XCTAssertEqual(service.reading, HealthReading())
        XCTAssertEqual(source.stops, 1)
        XCTAssertNil(source.observer)
    }

    @MainActor func testRestoredHealthSessionObservesOnceAndReconnects() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        await HealthService(source: ControlledHealthSource(), defaults: defaults).connect()
        let source = ControlledHealthSource()
        let restored = HealthService(source: source, defaults: defaults)
        await restored.refresh()
        await restored.refresh()
        XCTAssertEqual(source.starts, 1)
        XCTAssertEqual(source.requests, 0)
        let stale = try XCTUnwrap(source.observer)
        restored.disconnect()
        await restored.refresh()
        XCTAssertEqual(source.starts, 1)
        await restored.connect()
        XCTAssertEqual(source.starts, 2)
        let count = source.reads
        stale()
        source.observer?()
        for _ in 0..<20 where source.reads == count { await Task.yield() }
        XCTAssertEqual(source.reads, count + 1)
    }
}

private final class ControlledHealthSource: HealthReadingSource {
    var response: HealthReading?
    var archive: [ImportedWorkout]? = []
    var requestedWeek: DateInterval?
    func workouts(from start: Date, to end: Date) async -> [ImportedWorkout]? {
        requestedWeek = DateInterval(start: start, end: end)
        await beforeReturn?()
        return archive
    }
    var access: HealthAccess = .notAsked
    var problem: String?
    var observer: (@Sendable () -> Void)?
    var starts = 0, stops = 0, requests = 0, reads = 0
    var beforeReturn: (@MainActor () -> Void)?

    func requestAccess() async -> HealthAccess {
        requests += 1
        return .asked
    }

    func refresh(now: Date) async -> HealthReading {
        reads += 1
        await beforeReturn?()
        return response ?? .sample(now: now)
    }

    func observe(_ onChange: @escaping @Sendable () -> Void) {
        starts += 1
        observer = onChange
    }

    func stopObserving() {
        stops += 1
        observer = nil
    }
}

extension PlanningTests {
    @MainActor func testWorkoutMatchBothSidesOfStartAndDeletedProgram() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = HealthService(source: ControlledHealthSource(), defaults: defaults)
        let program = TrainingProgram("Morning run")
        program.weekdays = 127
        program.startMinutes = 9 * 60
        let nine = now.day.at(9)
        var run = ImportedWorkout(id: "run", title: "Run", source: "Watch", start: nine, end: nine.days(1))
        for minutes in [-181, -180, -5, 0, 5, 180, 181] {
            run.start = nine.addingTimeInterval(Double(minutes * 60))
            XCTAssertEqual(service.decision(run, programs: [program]), abs(minutes) <= 180 ? .planned(program.id) : .separate)
        }
        program.startMinutes = 23 * 60
        run.start = now.day.days(1).at(1)
        XCTAssertEqual(service.decision(run, programs: [program]), .planned(program.id))
        service.confirm(run, program: program.id)
        XCTAssertEqual(service.decision(run, programs: []), .separate)
        XCTAssertEqual(service.decision(run, programs: [program]), .linked(program.id))
        service.keepSeparate(run)
        XCTAssertEqual(service.decision(run, programs: [program]), .separate)
    }

    func testOvernightClipsStagesExcludesNapsAndNextNight() {
        let day = now.day
        let window = HealthMath.overnightWindow(now: day.at(22))
        XCTAssertEqual(window.start, day.days(-1).at(18))
        XCTAssertEqual(window.end, day.at(12))
        let samples = [
            HealthInterval(start: day.days(-1).at(17), end: day.days(-1).at(19)),
            HealthInterval(start: day.days(-1).at(22), end: day.at(3)),
            HealthInterval(start: day.at(1), end: day.at(4)),
            HealthInterval(start: day.at(4, 30), end: day.at(7)),
            HealthInterval(start: day.at(10), end: day.at(11)),
            HealthInterval(start: day.at(21), end: day.days(1).at(6))
        ]
        XCTAssertEqual(HealthMath.sleepMinutes(samples, overnight: window), 510)
        XCTAssertEqual(HealthMath.sleepMinutes(samples, overnight: HealthMath.overnightWindow(now: day.at(2))), 240)
        XCTAssertEqual(HealthMath.sleepMinutes([HealthInterval(start: day.at(10), end: day.at(14))], overnight: window), 120)
        XCTAssertNil(HealthMath.sleepMinutes([HealthInterval(start: day.at(10), end: day.at(9))], overnight: window))
    }

    func testSleepUsesElapsedTimeAcrossDST() throws {
        let iso = ISO8601DateFormatter()
        for (from, to, minutes) in [("2026-03-08T00:00:00-05:00", "2026-03-08T08:00:00-04:00", 420.0),
                                     ("2026-11-01T00:00:00-04:00", "2026-11-01T08:00:00-05:00", 540.0)] {
            let interval = HealthInterval(start: try XCTUnwrap(iso.date(from: from)), end: try XCTUnwrap(iso.date(from: to)))
            XCTAssertEqual(HealthMath.sleepMinutes([interval], overnight: DateInterval(start: interval.start, end: interval.end)), minutes)
        }
    }

    @MainActor func testHistoricalWeekBoundariesFailureAndDisconnect() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let source = ControlledHealthSource()
        let service = HealthService(source: source, defaults: defaults)
        await service.connect()
        let week = now.days(-140).week
        let first = ImportedWorkout(id: "one", title: "Running", source: "Watch", start: week.start, end: week.start.addingTimeInterval(1800))
        var next = first
        next.id = "next"
        next.start = week.end
        next.end = week.end.addingTimeInterval(1800)
        source.archive = [first, next, first]
        let result = await service.history(in: week)
        XCTAssertEqual(source.requestedWeek, week)
        XCTAssertEqual(result, [first])
        XCTAssertEqual(service.reading.workouts.first?.id, "sample-run")
        source.archive = []
        let empty = await service.history(in: week)
        XCTAssertEqual(empty, [])
        source.archive = nil
        let failed = await service.history(in: week)
        XCTAssertNil(failed)
        source.archive = [first]
        source.beforeReturn = { [weak service] in service?.disconnect() }
        let stale = await service.history(in: week)
        XCTAssertNil(stale)
    }
}

extension PlanningTests {
    @MainActor func testHealthStatusDuringRefreshPartialFailureAndRecovery() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let source = ControlledHealthSource()
        let service = HealthService(source: source, defaults: defaults)
        XCTAssertEqual(service.status, "Not connected")
        await service.connect()
        XCTAssertEqual(service.status, "Readings available")
        let date = try XCTUnwrap(service.lastSuccess)
        source.beforeReturn = { [weak service] in XCTAssertEqual(service?.status, "Refreshing…") }
        source.response = HealthReading(steps: 1, incomplete: true, refreshed: date.days(1))
        await service.refresh()
        XCTAssertEqual(service.status, "Refresh incomplete")
        XCTAssertEqual(service.lastSuccess, date)
        XCTAssertEqual(service.reading.steps, 1)
        source.response = HealthReading(refreshed: date.days(2))
        await service.refresh()
        XCTAssertEqual(service.status, "No readings found")
        XCTAssertEqual(service.lastSuccess, date.days(2))
        service.disconnect()
        XCTAssertNil(service.lastSuccess)
        XCTAssertEqual(service.status, "Not connected")
    }
}

extension PlanningTests {
    @MainActor func testDraftUsesFreeIntervalsAndUndoesSplitWithoutDuplicatingTasks() throws {
        let schema = Schema([TaskItem.self, DailyPlan.self, LifeArea.self, Project.self, Goal.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let day = Date.now.day
        let task = TaskItem("Write", due: day.days(2).at(16))
        task.minutes = 30
        context.insert(task)
        let availability = AvailabilityPlan.legacy(workStart: 9, workEnd: 11, protectStart: 10, protectEnd: 11)
        let data = Records(tasks: [task], events: [
            Commitment(id: "meeting", title: "Call", start: day.at(9,15), end: day.at(9,45))
        ], now: day.at(9))
        let first = DayDraft(data, tasks: [task], availability: availability)
        XCTAssertEqual(first.available, 30)
        XCTAssertEqual(first.conflicts.map(\.id), [task.id])
        let split = DayDraft(data, tasks: [task], choices: [task.id: .split], availability: availability)
        XCTAssertEqual(split.slots.map(\.time.start), [day.at(9), day.days(1).at(9)])
        XCTAssertNil(task.planned)
        let workspace = Workspace(context)
        workspace.applyDraft(split, tasks: [task], data: data)
        XCTAssertEqual(task.planned, day.at(9))
        XCTAssertEqual(task.estimate(on: day), 15)
        XCTAssertEqual(task.estimate(on: day.days(1)), 15)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TaskItem>()), 1)
        XCTAssertEqual(task.due, day.days(2).at(16))
        workspace.undoTask()
        XCTAssertNil(task.planned)
        XCTAssertNil(task.continuationStart)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<DailyPlan>()), 0)
    }

    func testDayDraftHonorsPinsAndTomorrowReservations() {
        let day = Date.now.day
        let a = TaskItem("A")
        let b = TaskItem("B")
        let c = TaskItem("C")
        c.planned = day.days(1).at(9)
        let data = Records(tasks: [a,b,c], now: day.at(9))
        let hours = AvailabilityPlan.legacy(workStart: 9, workEnd: 10, protectStart: 0, protectEnd: 0)
        let plan = DayDraft(data, tasks: [a,b], pins: [b.id: day.at(9)], availability: hours)
        XCTAssertEqual(plan.slots.map(\.task.id), [b.id, a.id])
        XCTAssertEqual(plan.spare, 0)
        let moved = DayDraft(data, tasks: [a,b], choices: [b.id: .tomorrow], availability: hours)
        XCTAssertEqual(moved.slots.last?.time.start, day.days(1).at(9,30))
        let keep = DayDraft(data, tasks: [a,b], choices: [b.id: .keep], availability: hours)
        XCTAssertEqual(keep.untimed.map(\.id), [b.id])
        XCTAssertEqual(keep.spare, 30)
    }
}

extension PlanningTests {
    @MainActor func testRemovingPinnedTaskFreesTimeOnlyInDraftUntilSave() throws {
        let schema = Schema([TaskItem.self, DailyPlan.self, LifeArea.self, Project.self, Goal.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let day = Date.now.day
        let original = TaskItem("Original")
        original.planned = day.at(9)
        let replacement = TaskItem("Replacement")
        replacement.minutes = 60
        let daily = DailyPlan(day: day)
        daily.taskIDs = [original.id]
        context.insert(daily)
        context.insert(original)
        context.insert(replacement)
        let data = Records(tasks: [original, replacement], plans: [daily], now: day.at(9))
        let hours = AvailabilityPlan.legacy(workStart: 9, workEnd: 10, protectStart: 0, protectEnd: 0)
        let blocked = DayDraft(data, tasks: [replacement], availability: hours)
        XCTAssertEqual(blocked.conflicts.map(\.id), [replacement.id])
        let plan = DayDraft(data, tasks: [replacement], removed: [original.id], availability: hours)
        XCTAssertEqual(plan.slots.first?.time.start, day.at(9))
        XCTAssertEqual(original.planned, day.at(9))
        let workspace = Workspace(context)
        workspace.applyDraft(plan, tasks: [replacement], data: data)
        XCTAssertNil(original.planned)
        XCTAssertEqual(daily.taskIDs, [replacement.id])
        workspace.undoTask()
        XCTAssertEqual(original.planned, day.at(9))
        XCTAssertNil(replacement.planned)
        XCTAssertEqual(daily.taskIDs, [original.id])
    }
}

extension PlanningTests {
    @MainActor func testTrainingPastSessionAndHealthLink() throws {
        let schema = Schema([LifeArea.self, TaskItem.self, ScheduleBlock.self, Exercise.self, TrainingProgram.self,
                             WorkoutSession.self, WorkoutSet.self, PersonalRecord.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = store.mainContext
        let workspace = Workspace(context)
        var draft = SessionDraft(title: "Evening lift", start: Date().days(-1), minutes: 37, past: true)
        draft.movements = [.init(name: "Bench press", unit: .pounds, rows: [.init(weight: 100, done: true), .init(weight: 120, done: true), .init(weight: 150)])]
        XCTAssertTrue(draft.commit(workspace, Records()))
        let saved = try XCTUnwrap(context.fetch(FetchDescriptor<WorkoutSession>()).first)
        let block = try XCTUnwrap(context.fetch(FetchDescriptor<ScheduleBlock>()).first)
        XCTAssertEqual(saved.blockID, block.id)
        XCTAssertEqual(saved.end.timeIntervalSince(saved.start), 2220)
        XCTAssertEqual(try context.fetch(FetchDescriptor<PersonalRecord>()).map(\.value), [120])
        let sample = ImportedWorkout(id: "watch", title: "Lift", source: "Watch", start: saved.start, end: saved.end)
        let link = try JSONEncoder().encode([sample.id: saved.id])
        XCTAssertTrue(WorkoutLinks.unique([sample], Records(workouts: [saved]), link).isEmpty)
        XCTAssertEqual(WorkoutLinks.unique([sample], Records(), link), [sample])
        draft.start = Date()
        XCTAssertFalse(draft.commit(workspace, Records()))
    }

    func testLiveDraftRestoresPauseAndSets() throws {
        var draft = SessionDraft(start: now)
        draft.paused = now.addingTimeInterval(150)
        draft.breakTime = 30
        draft.movements = [.init(name: "Row", unit: .kilograms)]
        let restored = try JSONDecoder().decode(SessionDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(restored, draft)
        XCTAssertEqual(restored.elapsed(now.addingTimeInterval(600)), 120)
    }
}

extension PlanningTests {
    @MainActor func testScheduledTrainingIsReplacedByLog() throws {
        let routine = TrainingProgram("Lift")
        routine.weekdays = 127
        routine.repeatStart = now.day
        routine.repeatEnd = now.day.days(6)
        routine.durationMinutes = 37
        routine.advanceMinutes = 15
        let start = now.day.at(18)
        var records = Records(programs: [routine], now: now.day.at(10))
        XCTAssertEqual(records.agenda(now).first?.start, start)
        XCTAssertEqual(records.agenda(now).first?.end, start.addingTimeInterval(2220))
        XCTAssertEqual(records.alerts.first?.date, start.addingTimeInterval(-900))
        XCTAssertTrue(records.agenda(now.days(-1)).isEmpty)
        XCTAssertTrue(records.agenda(now.days(7)).isEmpty)
        records.workouts = [WorkoutSession("Lift", start: start, end: start.addingTimeInterval(2220), programID: routine.id)]
        XCTAssertTrue(records.agenda(now).isEmpty)
    }

    @MainActor func testCorrectWorkoutReusesBlockAndRecalculatesBest() throws {
        let schema = Schema([LifeArea.self, TaskItem.self, ScheduleBlock.self, Exercise.self, TrainingProgram.self,
                             WorkoutSession.self, WorkoutSet.self, PersonalRecord.self])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let c = store.mainContext
        let workspace = Workspace(c)
        var draft = SessionDraft(title: "Lift", start: Date().days(-1), minutes: 45, past: true)
        draft.movements = [.init(name: "Squat", unit: .pounds, rows: [.init(weight: 150, done: true)])]
        XCTAssertTrue(draft.commit(workspace, Records()))
        let session = try XCTUnwrap(c.fetch(FetchDescriptor<WorkoutSession>()).first)
        let block = try XCTUnwrap(c.fetch(FetchDescriptor<ScheduleBlock>()).first)
        let records = Records(blocks: [block], exercises: try c.fetch(FetchDescriptor<Exercise>()), workouts: [session], sets: try c.fetch(FetchDescriptor<WorkoutSet>()), marks: try c.fetch(FetchDescriptor<PersonalRecord>()))
        draft.original = session.id
        draft.minutes = 32
        draft.movements[0].rows[0].weight = 135
        XCTAssertTrue(draft.commit(workspace, records))
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<WorkoutSession>()), 1)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<ScheduleBlock>()), 1)
        XCTAssertEqual(try c.fetch(FetchDescriptor<PersonalRecord>()).map(\.value), [135])
        XCTAssertEqual(block.end.timeIntervalSince(block.start), 1920)
    }
}

extension PlanningTests {
    @MainActor func testProjectDependencyBackupPreservesBoardAndRejectsCycles() throws {
        let area = LifeArea("Work", "briefcase", 0, position: 0)
        let project = Project("Studio", area: area)
        let first = TaskItem("Copy", area: area)
        let second = TaskItem("Publish", area: area)
        first.project = project
        second.project = project
        let parent = StepItem(title: "Check links")
        second.steps = [parent, StepItem(title: "Check contact page", parentID: parent.id)]
        var details = ProjectDetails()
        details.pinned = true
        details.dependencies[second.id] = [first.id]
        details.columns[first.id] = .doing
        XCTAssertFalse(details.canLink(first.id, to: second.id))
        XCTAssertFalse(details.canLink(first.id, to: first.id))
        let third = UUID()
        details.dependencies[third] = [second.id]
        XCTAssertFalse(details.canLink(first.id, to: third))
        project.details = details
        let snapshot = CommandSnapshot(Records(areas:[area],projects:[project],tasks:[first,second]))
        let decoded = try JSONDecoder().decode(CommandSnapshot.self,from:JSONEncoder().encode(snapshot))
        let schema = Schema([LifeArea.self,Project.self,TaskItem.self,Goal.self,ScheduleBlock.self])
        let store = try ModelContainer(for:schema,configurations:[ModelConfiguration(isStoredInMemoryOnly:true)])
        decoded.insert(into:store.mainContext)
        try store.mainContext.save()
        let tasks = try store.mainContext.fetch(FetchDescriptor<TaskItem>())
        let copy = try XCTUnwrap(tasks.first { $0.title == "Copy" })
        let publish = try XCTUnwrap(tasks.first { $0.title == "Publish" })
        XCTAssertNotEqual(copy.id, first.id)
        XCTAssertEqual(copy.column, .doing)
        XCTAssertEqual(publish.blockers.map(\.id), [copy.id])
        XCTAssertEqual(publish.steps.last?.parentID, publish.steps.first?.id)
        XCTAssertEqual(publish.project?.details.pinned, true)
        copy.completed = now
        XCTAssertTrue(publish.blockers.isEmpty)
    }
}

extension PlanningTests {
    @MainActor func testProjectPlanExcludesCalendarAndTaskConflictsWithinDates() {
        let prior = AvailabilityStore.current
        defer { AvailabilityStore.save(prior) }
        AvailabilityStore.save(.legacy(workStart: 8, workEnd: 12, protectStart: 0, protectEnd: 0))
        let day = now.day.days(1)
        let project = Project("Launch")
        var details = ProjectDetails()
        details.start = day
        details.deadline = day
        project.details = details
        let task = TaskItem("Copy")
        task.project = project
        let existing = TaskItem("Call")
        existing.planned = day.at(9)
        existing.minutes = 45
        let meeting = ScheduleBlock("Team sync", start: day.at(8), end: day.at(9))
        var data = Records(projects: [project], tasks: [task, existing], blocks: [meeting])
        data.now = now.day.at(7)
        let slots = data.projectSlots(task, project: project)
        XCTAssertEqual(slots.first?.start, day.at(9,45))
        XCTAssertTrue(slots.allSatisfy { $0.end <= day.at(12) && $0.start.day == day })
        task.minutes = 180
        XCTAssertTrue(data.projectSlots(task, project: project).isEmpty)
    }
}

extension PlanningTests {
    @MainActor func testInboxDatePersistsWithoutATaskAndSurvivesBackup() throws {
        let store = try ModelContainer(for: InboxItem.self, TaskItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let workspace = Workspace(store.mainContext)
        let item = InboxItem("Write draft")
        XCTAssertTrue(workspace.capture(item, due: nil))
        XCTAssertTrue(workspace.keepInInbox(item, kind: .idea, area: nil, due: now))
        let reopened = ModelContext(store)
        let saved = try XCTUnwrap(reopened.fetch(FetchDescriptor<InboxItem>()).first)
        XCTAssertEqual(saved.scheduledDate, now)
        XCTAssertEqual(try reopened.fetchCount(FetchDescriptor<TaskItem>()), 0)
        let backup = try workspace.exportData(Records(inbox: [item]))
        try workspace.importData(backup)
        let copy = try XCTUnwrap(store.mainContext.fetch(FetchDescriptor<InboxItem>()).first { $0.id != item.id })
        XCTAssertEqual(copy.scheduledDate, now)
        XCTAssertTrue(workspace.keepInInbox(item, kind: .idea, area: nil, due: nil))
        XCTAssertNil(item.scheduledDate)
        XCTAssertEqual(copy.scheduledDate, now)
    }

    @MainActor func testKeepReminderUpdatesOneTaskAndClearsAlert() throws {
        let store = try ModelContainer(for: InboxItem.self, TaskItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let workspace = Workspace(store.mainContext)
        let item = InboxItem("Pay invoice")
        XCTAssertTrue(workspace.capture(item, due: nil))
        XCTAssertTrue(workspace.keepInInbox(item, kind: .reminder, area: nil, due: now))
        let task = try XCTUnwrap(item.capturedTask)
        task.notes = "Keep this"
        let tomorrow = now.days(1)
        XCTAssertTrue(workspace.keepInInbox(item, kind: .reminder, area: nil, due: tomorrow))
        XCTAssertEqual(item.capturedTask?.id, task.id)
        XCTAssertEqual(task.due, tomorrow)
        XCTAssertEqual(task.notes, "Keep this")
        XCTAssertTrue(task.notify)
        XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<TaskItem>()), 1)
        task.due = now
        XCTAssertEqual(item.scheduledDate, now)
        XCTAssertTrue(workspace.keepInInbox(item, kind: .reminder, area: nil, due: nil))
        XCTAssertNil(task.due)
        XCTAssertFalse(task.notify)
        XCTAssertNil(item.scheduledDate)
        workspace.fileTask(item, area: nil, due: tomorrow, notify: true)
        XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<TaskItem>()), 1)
        XCTAssertTrue(task.notify)
    }

    func testWeeklyRoutineRequiresSelectionAndKeepsLegacyMonday() {
        let routine = Routine("Weekly")
        routine.cadence = .weekly
        XCTAssertFalse(Routines.validSchedule(.weekly, weekdays: 0))
        XCTAssertTrue(Routines.validSchedule(.daily, weekdays: 0))
        XCTAssertEqual(Routines.weeklyMask(routine), 1)
        XCTAssertEqual(Routines.scheduleLabel(routine), "Monday")
        for bit in 0..<7 {
            routine.weekdays = 1 << bit
            XCTAssertTrue(Routines.validSchedule(.weekly, weekdays: routine.weekdays))
            XCTAssertEqual(Routines.scheduleLabel(routine), Routines.weekdays[bit])
            XCTAssertEqual((0..<7).filter { Routines.occurs(routine, on: now.days($0)) }.count, 1)
        }
    }
}
