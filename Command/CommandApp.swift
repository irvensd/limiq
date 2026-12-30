import SwiftUI
import SwiftData
import EventKit

enum AppLaunch {
    static var storeName: String {
        if let id = ProcessInfo.processInfo.environment["COMMAND_UI_STORE"], UUID(uuidString: id) != nil {
            return "UITest-\(id)"
        }
        return "Command"
    }
    static var onboardingKey: String { "onboardingComplete.\(storeName)" }
    static var onboardingComplete: Bool {
        get { UserDefaults.standard.bool(forKey: onboardingKey) }
        set { UserDefaults.standard.set(newValue, forKey: onboardingKey) }
    }
    static var showsOnboarding: Bool { ProcessInfo.processInfo.environment["COMMAND_ONBOARDING"] == "1" }
}

@main
struct CommandApp: App {
    @State private var workspace: Workspace?
    private let container: ModelContainer?
    private let failure: String?

    init() {
        do {
            let testID = ProcessInfo.processInfo.environment["COMMAND_UI_STORE"].flatMap(UUID.init(uuidString:))
            let schema = Schema([LifeArea.self, Project.self, TaskItem.self, Goal.self, ScheduleBlock.self,
                                 FocusSession.self, InboxItem.self, DailyPlan.self, Routine.self, RoutineLog.self,
                                 Exercise.self, TrainingProgram.self, WorkoutSession.self, WorkoutSet.self, PersonalRecord.self,
                                 Sermon.self, ScriptureReference.self, OutlineSection.self, ResearchNote.self, SermonDelivery.self,
                                 CustomWorkspace.self, CustomEntry.self, EntryMomentRecord.self, FolderShare.self])
            let name = testID.map { "UITest-\($0.uuidString)" } ?? "Command"
            let config = ModelConfiguration(name, schema: schema, cloudKitDatabase: .none)
            let store = try ModelContainer(for: schema, configurations: [config])
            let areaCount = try store.mainContext.fetchCount(FetchDescriptor<LifeArea>())
            if testID != nil && AppLaunch.showsOnboarding && areaCount == 0 {
                // A UI test is exercising first launch. Leave the store empty.
            } else if areaCount > 0 {
                AppLaunch.onboardingComplete = true
                try FirstRun.prepare(store.mainContext, examples: false)
            } else if testID != nil {
                try FirstRun.prepare(store.mainContext, examples: false)
                AppLaunch.onboardingComplete = true
            }
            #if DEBUG
            if testID != nil, areaCount == 0, ProcessInfo.processInfo.environment["COMMAND_PROJECTS"] != nil {
                let context = store.mainContext
                let area = try context.fetch(FetchDescriptor<LifeArea>()).first
                for (index,title) in ["Studio launch","Lisbon trip","Home office","Leadership summit"].enumerated() {
                    let project = Project(title,area:area)
                    context.insert(project)
                    var info = ProjectDetails()
                    info.symbol = ["paperplane.fill","airplane","lamp.desk.fill","briefcase.fill"][index]
                    info.color = ["Orange","Teal","Indigo","Pink"][index]
                    info.start = Date().days(-10)
                    info.deadline = Date().days([6,24,8,15][index])
                    info.pinned = index < 2
                    info.priority = index == 0 ? .high : .normal
                    info.updated = Date().days(-index)
                    let names = [
                        ["Approve final copy","Test booking form","Publish site","Launch email","Design review","Photo selects","Wireframes","Site map","Logo","Domain","Fonts","Sketches","Color palette","Layout","Hosting","Site brief"],
                        ["Reserve hotel","Book flights","Pack bags","Buy tickets","Update passport"],
                        ["Order desk","Measure wall","Choose shelving"],
                        ["Confirm venue","Invite speakers","Draft agenda"]
                    ][index]
                    let tasks = names.map { TaskItem($0,area:area) }
                    for (i,task) in tasks.enumerated() {
                        context.insert(task)
                        task.project = project
                        task.created = Date().days(-10).addingTimeInterval(Double(i))
                        if i >= [4,3,2,3][index] {task.completed = Date().days(-(i % 7))}
                    }
                    if index == 0 {
                        tasks[0].due = Date().days(-1)
                        tasks[0].priority = .high
                        tasks[0].minutes = 20
                        tasks[1].planned = Date().days(1).at(10)
                        tasks[1].due = Date().days(3)
                        tasks[2].minutes = 35
                        tasks[2].due = Date().days(5)
                        tasks[2].steps = [StepItem(title:"Connect domain",done:true),StepItem(title:"Check redirects"),StepItem(title:"Publish changes")]
                        tasks[3].minutes = 15
                        info.columns = [tasks[0].id:.doing,tasks[1].id:.doing,tasks[3].id:.backlog]
                        info.dependencies = [tasks[2].id:[tasks[0].id]]
                        project.milestones = [StepItem(title:"Design approval",done:true),StepItem(title:"Site live",deadline:info.deadline)]
                        context.insert(ScheduleBlock("Team sync",start:Date().days(1).at(10),end:Date().days(1).at(11)))
                    }
                    project.details = info
                }
                try context.save()
            }
            if testID != nil, areaCount == 0, ProcessInfo.processInfo.environment["COMMAND_PLANNER"] != nil {
                let context = store.mainContext
                let day = Date.now.day
                AvailabilityStore.save(.legacy(workStart: 10, workEnd: 14, protectStart: 0, protectEnd: 0))
                let plan = DailyPlan(day: day)
                context.insert(plan)
                for (i, name) in ["Send client proposal", "Review launch copy", "Plan Friday workshop", "Book a dentist visit"].enumerated() {
                    let task = TaskItem(name)
                    task.minutes = [45,30,30,10][i]
                    if i == 0 { task.due = day.at(16) }
                    if i == 1 { task.priority = .high }
                    if i == 2 { task.due = day.days(2).at(16) }
                    context.insert(task)
                    if i < 3 { plan.taskIDs.append(task.id) }
                }
                try context.save()
            }
            if testID != nil, areaCount == 0, ProcessInfo.processInfo.environment["COMMAND_TASKS"] == "1" {
                let studio = LifeArea("Studio", "pencil", 1, position: 10)
                let project = Project("Northline", area: studio)
                let context = store.mainContext
                context.insert(studio)
                context.insert(project)
                let plan = DailyPlan(day: Date.now.day)
                context.insert(plan)
                for (index, name) in ["Send client proposal", "Review launch copy", "Book a dentist visit",
                                      "Plan Friday workshop", "Send invoice", "Update brief"].enumerated() {
                    let task = TaskItem(name, area: index == 2 ? nil : studio)
                    task.minutes = [45, 30, 10, 40, 15, 20][index]
                    if index == 0 {
                        task.project = project
                        task.priority = .high
                        task.notes = "Include the revised timeline and the final estimate for design work."
                        task.due = Date.now.day.days(3).at(16)
                    }
                    if index == 1 { task.steps = ["Draft", "Edit", "Review"].map { StepItem(title: $0, done: $0 != "Review") } }
                    if index >= 4 { task.completed = .now }
                    context.insert(task)
                    plan.taskIDs.append(task.id)
                }
                try context.save()
            }
            if testID != nil, areaCount == 0, ProcessInfo.processInfo.environment["COMMAND_LATE_RUN"] == "1" {
                let run = TrainingProgram("Running")
                run.weekdays = 127
                run.startMinutes = 17 * 60 + 55
                store.mainContext.insert(run)
                try store.mainContext.save()
            }
            if testID != nil, areaCount == 0, let mode = ProcessInfo.processInfo.environment["COMMAND_FIRST_DAY"] {
                let context = store.mainContext
                let areas = try context.fetch(FetchDescriptor<LifeArea>())
                let career = areas.first { $0.name == "Career" }
                for area in areas where !["Career", "Health", "Personal"].contains(area.name) { context.delete(area) }
                try context.save()
                AvailabilityStore.save(.legacy(workStart: 9, workEnd: 18, protectStart: 0, protectEnd: 0))
                UserDefaults.standard.set(0, forKey: FirstStep.key)
                if mode == "busy" {
                    let day = Date.now.day
                    let project = Project("Product launch", area: career)
                    context.insert(project)
                    let task = TaskItem("Draft launch notes", area: career)
                    task.project = project
                    task.planned = day.at(9)
                    context.insert(task)
                    context.insert(InboxItem("Ideas for the launch"))
                    context.insert(ScheduleBlock("Launch planning", start: day.at(15), end: day.at(16), area: career))
                    let progress = FirstStep.pendingProgress(context)
                    try context.save()
                    if let progress { UserDefaults.standard.set(progress, forKey: FirstStep.key) }
                }
            }
            if testID != nil, areaCount == 0, let mode = ProcessInfo.processInfo.environment["COMMAND_REVIEW"] {
                let context = store.mainContext
                let areas = try context.fetch(FetchDescriptor<LifeArea>())
                let start = Date.now.week.start
                let titles = ["Refine keynote outline", "Confirm room booking", "Send revised speaker notes",
                              "Approve final slides", "Call the print shop", "Draft invitation", "Update project brief",
                              "Send agenda", "Prepare handouts", "Review rehearsal notes", "Check venue access",
                              "Book travel", "Confirm catering", "Share schedule", "Order supplies", "Review feedback",
                              "Write introduction", "Email the team"]
                func seed(_ week: Date, counts: [Int], hours: [Int], minutes: Int) {
                    var index = 5
                    for (day, count) in counts.enumerated() {
                        for n in 0..<count {
                            let featured = day == 3 && count == 5
                            let task = TaskItem(titles[featured ? n : index % titles.count])
                            if !featured { index += 1 }
                            task.completed = week.days(day).at(8, 50 - n * 10)
                            context.insert(task)
                        }
                    }
                    for (i, name) in ["Public Speaking", "Business", "Health"].enumerated() {
                        let day = week.days(i + 1)
                        context.insert(ScheduleBlock(name, start: day.at(9), end: day.at(9 + hours[i]),
                                                     area: areas.first { $0.name == name }))
                    }
                    for i in 1...5 {
                        let time = week.days(i).at(10)
                        context.insert(FocusSession(start: time, end: time.addingTimeInterval(Double(minutes * 12))))
                    }
                }
                if mode != "fresh" { seed(start.days(-7), counts: [0,3,2,4,1,3,1], hours: [5,3,2], minutes: 285) }
                if mode == "active" {
                    seed(start, counts: [1,3,2,5,4,2,1], hours: [6,4,2], minutes: 380)
                    context.insert(TaskItem("Send client proposal", due: start.days(5).at(16)))
                    context.insert(TaskItem("Review budget", due: start.days(6).at(17)))
                }
                try context.save()
            }
            if testID != nil, areaCount == 0, let mode = ProcessInfo.processInfo.environment["COMMAND_PLAN"] {
                AvailabilityStore.save(.legacy(workStart: 9, workEnd: 18, protectStart: 21, protectEnd: 22))
                if mode == "full" {
                    let context = store.mainContext
                    let day = Date.now.day
                    context.insert(TaskItem("Send revised speaker notes", due: day.at(13, 30)))
                    context.insert(TaskItem("Approve final slides", due: day.at(17)))
                    for (name, h, m, length) in [
                        ("Team check-in", 9, 0, 30), ("Summit rehearsal", 11, 0, 60),
                        ("Lunch with Maya", 12, 30, 45), ("Quarterly planning review", 14, 0, 90),
                        ("Leadership debrief", 16, 0, 30), ("Strength training", 17, 0, 60)
                    ] {
                        let start = day.at(h, m)
                        context.insert(ScheduleBlock(name, start: start, end: start.addingTimeInterval(Double(length * 60))))
                    }
                    try context.save()
                }
            }
            if testID != nil, areaCount == 0, ProcessInfo.processInfo.environment["COMMAND_CAPTURE"] == "populated" {
                let context = store.mainContext
                let speaking = try context.fetch(FetchDescriptor<LifeArea>()).first { $0.name == "Public Speaking" }
                for (title, kind, minutes) in [("Open the keynote with a story", CaptureKind.idea, 2),
                    ("Call the print shop", .reminder, 18), ("Summit venue details", .note, 60),
                    ("Send slides to Maya", .task, 180), ("Book room", .task, 240), ("Agenda", .note, 300)] {
                    let item = InboxItem(title, kind: kind)
                    item.created = Date().addingTimeInterval(-Double(minutes * 60))
                    item.archived = minutes >= 240
                    item.area = speaking
                    context.insert(item)
                }
                try context.save()
            }
            if testID != nil, areaCount == 0, ProcessInfo.processInfo.environment["COMMAND_TRAINING"] != nil {
                let context = store.mainContext
                let bench = Exercise("Bench press")
                context.insert(bench)
                for (name, names) in [("Upper body", ["Bench press", "Dumbbell row", "Shoulder press", "Lat pulldown", "Hammer curl"]), ("Lower body", ["Squat", "Deadlift", "Lunge", "Calf raise"])] {
                    let routine = TrainingProgram(name)
                    routine.weekdays = name == "Upper body" ? 9 : 18
                    for label in names {
                        let exercise = label == bench.name ? bench : Exercise(label)
                        if exercise !== bench { context.insert(exercise) }
                        routine.slots.append(ExerciseSlot(exerciseID: exercise.id, sets: exercise === bench ? 4 : 3, reps: 8))
                    }
                    context.insert(routine)
                }
                for n in 0..<6 {
                    let start = Date().days(-7 * n).addingTimeInterval(-5400)
                    let session = WorkoutSession("Upper body", start: start, end: start.addingTimeInterval(2700))
                    context.insert(session)
                    let set = WorkoutSet(sessionID: session.id, exerciseID: bench.id, reps: 8)
                    set.weight = Double(135 - n * 5)
                    set.completed = true
                    context.insert(set)
                    if n == 0 { context.insert(PersonalRecord(exerciseID: bench.id, value: set.weight, sessionID: session.id)) }
                }
                try context.save()
            }
            if testID != nil, let state = ProcessInfo.processInfo.environment["COMMAND_WORKSPACE"] {
                let ids: [ModuleID] = [.projects, .goals, .routines, .notes]
                ModuleStore.save(ModuleLayout(items: (ids + [.training]).map {
                    .init(id: $0, enabled: state == "populated" && ids.contains($0), pinned: false)
                }))
                if state == "populated" && areaCount == 0 {
                    let context = store.mainContext
                    try FirstRun.loadExamples(context, now: Date().at(8))
                    if let project = try context.fetch(FetchDescriptor<Project>()).first(where: { $0.title == "Leadership summit" }) {
                        UserDefaults.standard.set(project.id.uuidString, forKey: "workspaceProject."+AppLaunch.storeName)
                        for title in ["Send revised speaker notes", "Confirm room booking"] {
                            let task = TaskItem(title, area: project.area)
                            task.project = project
                            if title == "Confirm room booking" { task.completed = .now }
                            context.insert(task)
                        }
                        try context.save()
                    }
                }
            }
            if testID != nil, areaCount == 0, ProcessInfo.processInfo.environment["COMMAND_AGENDA"] == "full" {
                let context = store.mainContext
                let area = try context.fetch(FetchDescriptor<LifeArea>()).first { $0.name == "Public Speaking" }
                let day = Date.now.day
                for (index, title) in ["Refine keynote outline", "Send revised speaker notes", "Confirm room booking"].enumerated() {
                    let task = TaskItem(title, area: area)
                    task.planned = [day.at(9, 45), day.at(13, 30), day.at(8, 45)][index]
                    task.planOrder = index
                    task.minutes = index == 0 ? 45 : 15
                    if index == 2 { task.completed = day.at(9) }
                    context.insert(task)
                }
                for (title, hour, minute, length) in [
                    ("Team check-in", 9, 0, 30), ("Summit rehearsal", 11, 0, 60),
                    ("Lunch with Maya", 12, 30, 45), ("Quarterly planning review", 14, 0, 90),
                    ("Leadership team debrief", 16, 0, 30), ("Strength training", 17, 30, 60)
                ] {
                    let start = day.at(hour, minute)
                    context.insert(ScheduleBlock(title, start: start, end: start.addingTimeInterval(Double(length * 60))))
                }
                try context.save()
            }
            if testID != nil, ProcessInfo.processInfo.environment["COMMAND_VISUAL"] == "1" {
                try FirstRun.loadExamples(store.mainContext, now: Date().at(8))
            }
            #endif
            try FirstRun.reconcile(store.mainContext)
            container = store
            failure = nil
            _workspace = State(initialValue: Workspace(store.mainContext))
        } catch {
            container = nil
            failure = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container, let workspace {
                CommandTabs()
                    .scrollIndicators(.hidden, axes: .vertical)
                    .environment(workspace)
                    .modelContainer(container)
                    .tint(.command)
            } else {
                ContentUnavailableView("Couldn’t open Limiqo", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(failure ?? "Try reopening the app."))
            }
        }
    }
}

// SwiftUI's selection binding runs after UIKit has started its tab transition.
// Veto Create before that transition and forward normal navigation to SwiftUI.
private struct CreateTabGate: UIViewControllerRepresentable {
    let open: () -> Void

    func makeUIViewController(context: Context) -> Gate {
        let gate = Gate()
        gate.open = open
        return gate
    }

    func updateUIViewController(_ gate: Gate, context: Context) {
        gate.open = open
        gate.vertical = context.environment.usesVerticalToolbar
        gate.install()
    }

    final class Gate: UIViewController, UITabBarControllerDelegate {
        var open: (() -> Void)?
        var vertical = false
        private weak var original: UITabBarControllerDelegate?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            install()
        }

        // The glass selection lens starts tracking on touch-down, before
        // shouldSelect. Route center taps above the bar while leaving its
        // native accessibility action, keyboard navigation and layout intact.
        private final class CreateButton: UIControl {
            weak var bar: UITabBar?
            var vertical = false

            override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
                // Duo places the five buttons in a bottom-aligned side rail.
                // Match the middle item and the Create popover anchor.
                if vertical {
                    return CGRect(x: bounds.maxX - 68, y: bounds.maxY - 174, width: 44, height: 44).contains(point)
                }
                guard let bar, bar.window != nil, !bar.isHidden, bar.alpha > 0.01,
                      bar.isUserInteractionEnabled, bar.items?.count == 5 else { return false }
                let rect = bar.convert(bar.bounds, to: self)
                guard rect.width > rect.height, rect.height > 0, rect.maxY >= bounds.maxY - 40 else { return false }
                let width = min(64, rect.width / 6)
                let height = min(62, rect.height)
                return CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: height).contains(point)
            }
        }

        private func attachButton(to tabs: UITabBarController) {
            guard #available(iOS 26, *) else { return }
            if let existing = tabs.view.subviews.first(where: { $0 is CreateButton }) as? CreateButton {
                existing.vertical = vertical
                return
            }
            let button = CreateButton(frame: tabs.view.bounds)
            button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            button.bar = tabs.tabBar
            button.vertical = vertical
            button.accessibilityElementsHidden = true
            button.addAction(UIAction { [weak tabs] _ in
                (tabs?.delegate as? Gate)?.open?()
            }, for: .touchUpInside)
            tabs.view.addSubview(button)
        }

        func install() {
            guard let tabs = tabBarController else { return }
            if let existing = tabs.delegate as? Gate {
                if existing !== self { original = existing.original }
            } else {
                original = tabs.delegate
            }
            if tabs.delegate !== self { tabs.delegate = self }
            attachButton(to: tabs)
        }

        func tabBarController(_ tabs: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
            if tabs.tabs.firstIndex(where: { $0 === tab }) == 2 {
                open?()
                return false
            }
            return original?.tabBarController?(tabs, shouldSelectTab: tab) ?? true
        }

        func tabBarController(_ tabs: UITabBarController, shouldSelect controller: UIViewController) -> Bool {
            if tabs.viewControllers?.firstIndex(of: controller) == 2 {
                open?()
                return false
            }
            return original?.tabBarController?(tabs, shouldSelect: controller) ?? true
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }
    }
}

struct CommandTabs: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.scenePhase) private var phase
    @Query(sort: \LifeArea.position) private var areas: [LifeArea]
    @Query(sort: \Project.title) private var projects: [Project]
    @Query(sort: \TaskItem.created, order: .reverse) private var tasks: [TaskItem]
    @Query(sort: \Goal.title) private var goals: [Goal]
    @Query(sort: \ScheduleBlock.start) private var blocks: [ScheduleBlock]
    @Query(sort: \FocusSession.start, order: .reverse) private var sessions: [FocusSession]
    @Query(sort: \InboxItem.created, order: .reverse) private var inbox: [InboxItem]
    @Query(sort: \DailyPlan.day) private var plans: [DailyPlan]
    @Query(sort: \Routine.title) private var routines: [Routine]
    @Query(sort: \RoutineLog.day) private var logs: [RoutineLog]
    @Query(sort: \TrainingProgram.name) private var programs: [TrainingProgram]
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query(sort: \WorkoutSession.start, order: .reverse) private var workouts: [WorkoutSession]
    @Query(sort: \WorkoutSet.reps) private var sets: [WorkoutSet]
    @Query(sort: \PersonalRecord.value, order: .reverse) private var marks: [PersonalRecord]
    @Query(sort: \Sermon.title) private var sermons: [Sermon]
    @Query(sort: \ScriptureReference.reference) private var scriptures: [ScriptureReference]
    @Query(sort: \OutlineSection.order) private var outlines: [OutlineSection]
    @Query(sort: \ResearchNote.text) private var research: [ResearchNote]
    @Query(sort: \SermonDelivery.date) private var deliveries: [SermonDelivery]
    @Query(sort: \CustomWorkspace.name) private var hubs: [CustomWorkspace]
    @Query(sort: \CustomEntry.created, order: .reverse) private var entries: [CustomEntry]
    @Query(sort: \EntryMomentRecord.entryID) private var moments: [EntryMomentRecord]
    @Query(sort: \FolderShare.workspaceID) private var shares: [FolderShare]
    #if DEBUG
    @State private var tab: Int = {
        guard AppLaunch.storeName.hasPrefix("UITest-") else { return 0 }
        if let raw = ProcessInfo.processInfo.environment["COMMAND_STARTER_TAB"],
           let index = Int(raw), (0...4).contains(index) { return index == 2 ? 1 : index }
        if ProcessInfo.processInfo.environment["COMMAND_REVIEW"] != nil { return 4 }
        if ProcessInfo.processInfo.environment["COMMAND_PLAN"] != nil { return 3 }
        if ProcessInfo.processInfo.environment["COMMAND_CAPTURE"] != nil { return 1 }
        return ProcessInfo.processInfo.environment["COMMAND_WORKSPACE"] != nil ? 1 : 0
    }()
    #else
    @State private var tab = 0
    #endif
    @AppStorage("appearance") private var appearance = 0

    @State private var creating = false
    @State private var pending: Editor?
    @State private var workout: SessionDraft?
    @Environment(\.usesVerticalToolbar) private var vertical
    @Environment(\.dynamicTypeSize) private var textSize

    private var creationMenu: some View {
        CreateMenu { editor in
            pending = editor
            creating = false
        } close: {
            creating = false
        }.onDisappear {
            guard let choice = pending else { return }
            pending = nil
            if case .create(.workout) = choice {
                workout = SessionDraft(title: "Workout", start: Date().addingTimeInterval(-3600), past: true)
            } else {
                workspace.editor = choice
            }
        }
    }

    private func dashboardRecords(_ records: Records) -> Records {
        var data = records
        #if DEBUG
        if AppLaunch.storeName.hasPrefix("UITest-"), let mode = ProcessInfo.processInfo.environment["COMMAND_PLANNER"] {
            let d = data.now.day
            data.now = d.at(9,41)
            data.events = [
                Commitment(id: "team", title: "Team sync", start: d.at(10,45), end: d.at(11,15)),
                Commitment(id: "lunch", title: "Lunch with Maya", start: d.at(12), end: d.at(13)),
                Commitment(id: "personal", title: "Protected time", start: d.at(13,30), end: d.at(14), protected: true)
            ]
            if mode == "conflict" { data.events.append(Commitment(id: "call", title: "Client call", start: d.at(13), end: d.at(13,30))) }
        }
        if AppLaunch.storeName.hasPrefix("UITest-"), let mode = ProcessInfo.processInfo.environment["COMMAND_FIRST_DAY"] {
            let day = data.now.day
            data.now = day.at(9, 15)
            data.events = mode == "busy" ? [
                Commitment(id: "call", title: "Team call", start: day.at(10), end: day.at(10, 30)),
                Commitment(id: "design", title: "Design review", start: day.at(11), end: day.at(12)),
                Commitment(id: "lunch", title: "Lunch with Maya", start: day.at(13), end: day.at(14))
            ] : []
        }
        if AppLaunch.storeName.hasPrefix("UITest-"), ProcessInfo.processInfo.environment["COMMAND_REVIEW"] != nil {
            data.now = data.now.week.start.days(6).at(9, 41)
        }
        if AppLaunch.storeName.hasPrefix("UITest-"), ProcessInfo.processInfo.environment["COMMAND_PLAN"] != nil { data.now = data.now.at(9, 41) }
        if AppLaunch.storeName.hasPrefix("UITest-"), ProcessInfo.processInfo.environment["COMMAND_AGENDA"] == "full" {
            data.now = data.now.at(9, 41)
        }
        if AppLaunch.storeName.hasPrefix("UITest-"), ProcessInfo.processInfo.environment["COMMAND_AGENDA"] == "1" {
            data.now = data.now.at(8)
            let morning = data.now
            data.events = [
                ("Summit rehearsal", 9, 0), ("Team sync", 10, 30), ("Strength training", 11, 30),
                ("Client call", 13, 0), ("Finish slides", 14, 30), ("Budget review", 16, 0)
            ].map { title, hour, minute in
                let start = morning.at(hour, minute)
                return Commitment(id: title, title: title, start: start, end: start.addingTimeInterval(3600))
            }
        }
        if AppLaunch.storeName.hasPrefix("UITest-"), ProcessInfo.processInfo.environment["COMMAND_VISUAL"] == "1" {
            data.now = data.now.at(8)
            let start = data.now.at(8, 15)
            data.events = [Commitment(id: "long", title: "Review the quarterly leadership summit agenda with the regional planning team",
                                      start: start, end: data.now.at(9))]
        }
        #endif
        return data
    }

    var body: some View {
        @Bindable var workspace = workspace
        let data = dashboardRecords(Records(areas: areas, projects: projects, tasks: tasks, goals: goals, blocks: blocks,
                           sessions: sessions, inbox: inbox, plans: plans, routines: routines, logs: logs,
                           programs: programs, exercises: exercises, workouts: workouts, sets: sets, marks: marks,
                           sermons: sermons, scriptures: scriptures, outlines: outlines, research: research, deliveries: deliveries,
                           hubs: hubs, entries: entries, moments: moments, shares: shares,
                           events: workspace.calendar.events, linkedTimes: workspace.calendar.linkedTimes, now: workspace.now))
        let alerts = data.alerts
        Group {
        if areas.isEmpty && !AppLaunch.onboardingComplete {
            OnboardingView()
        } else {
        TabView(selection: Binding(get: { tab }, set: { value in
            if value == 2 {
                // Defensive fallback for hosts without a UIKit tab controller.
                assert(!AppLaunch.storeName.hasPrefix("UITest-"), "Create bypassed the tab delegate")
                creating = true
            } else { tab = value }
        })) {
            Tab("Today", systemImage: "calendar", value: 0) {
                NavigationStack { TodayView(tab: $tab) }.taskUndoBanner().background(CreateTabGate { creating = true })
            }
            Tab("Workspace", systemImage: "square.grid.2x2.fill", value: 1) {
                NavigationStack { WorkspaceHome() }.taskUndoBanner().background(CreateTabGate { creating = true })
            }
            Tab("Create", systemImage: "plus.circle.fill", value: 2) {
                Color.clear
                    #if DEBUG
                    .onAppear {
                        assert(!AppLaunch.storeName.hasPrefix("UITest-"), "Create must never display a page")
                    }
                    #endif
            }
            Tab("Plan", systemImage: "calendar.badge.clock", value: 3) {
                NavigationStack { PlanView() }.taskUndoBanner().background(CreateTabGate { creating = true })
            }
            Tab("Review", systemImage: "chart.bar.fill", value: 4) {
                NavigationStack {
                    ReviewView(tab: $tab)
                        .navigationDestination(item: $workspace.reviewProjectID) { id in
                            if let project = projects.first(where: { $0.id == id }) {
                                ProjectReport(fromReview: true, project: project)
                            }
                        }
                }.taskUndoBanner().background(CreateTabGate { creating = true })
            }
        }
        }
        }
        .overlay {
            if vertical && !textSize.isAccessibilitySize {
                GeometryReader { geo in
                    Color.clear.frame(width: 1, height: 1)
                        .popover(isPresented: $creating, arrowEdge: .trailing) {
                            creationMenu.frame(width: 305, height: 430).presentationCompactAdaptation(.popover)
                        }
                        .position(x: geo.size.width - 74, y: geo.size.height - 152)
                }.ignoresSafeArea().allowsHitTesting(false)
            } else {
                Color.clear.frame(width: 1, height: 1)
                    .sheet(isPresented: $creating) {
                        creationMenu.presentationDetents([.height(450), .large]).presentationDragIndicator(.visible)
                    }
            }
        }
        .fullScreenCover(item: $workout) { draft in
            SessionComposer(draft: draft, fromCapture: true)
        }
        .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
        .onChange(of: workspace.reviewProjectID) { _, id in
            if id != nil { tab = 4 }
        }
        .sheet(item: $workspace.editor) { editor in
            NavigationStack {
                switch editor {
                case let .quick(task, action):
                    QuickTaskEditor(task: task, action: action)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                case let .task(task, area, project, inbox, date):
                    TaskEditor(task: task, area: area, project: project, inbox: inbox, date: date)
                case let .area(area): AreaEditor(area: area)
                case let .project(project, area, inbox, status, suggestion):
                    ProjectEditor(project: project, area: area, inbox: inbox, status: status, suggestion: suggestion)
                case let .goal(goal, area): GoalEditor(goal: goal, area: area)
                case let .block(block, day, title, protected, slot):
                    BlockEditor(block: block, day: day, suggested: title, protected: protected, slot: slot,
                                linkedTime: block.flatMap { workspace.calendar.linkedTimes[$0.id] })
                case let .create(kind): InboxDraft(kind: kind)
                case let .inbox(item): InboxOrganizer(item: item)
                case let .focus(task): FocusView(preferred: task)
                case .settings: SettingsView()
                case .dayPlan: DayPlannerView().presentationSizing(PlannerSizing())
                case let .routine(routine, area): RoutineEditor(routine: routine, area: area)
                }
            }
            .taskUndoBanner()
            .modifier(SaveAlert(presentedInSheet: true))
        }
        .modifier(SaveAlert(presentedInSheet: false))
        .environment(\.records, data)
        .sensoryFeedback(.success, trigger: workspace.feedback)
        #if DEBUG
        .onAppear {
            if AppLaunch.storeName.hasPrefix("UITest-"), ProcessInfo.processInfo.environment["COMMAND_MENU"] == "1" {
                creating = true
            }
            if AppLaunch.storeName.hasPrefix("UITest-"), ProcessInfo.processInfo.environment["COMMAND_PLANNER"] != nil {
                workspace.editor = .dayPlan
            }
        }
        #endif
        .task(id: phase) {
            guard phase == .active else { return }
            workspace.calendar.refresh(blocks: blockStamps)
            await workspace.health.refresh()
            await workspace.reminders.updateStatus()
            while !Task.isCancelled {
                workspace.now = .now
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task(id: data.running?.end) {
            guard let end = data.running?.end else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
                workspace.now = .now
            } catch { return }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            if workspace.calendar.enabled { workspace.calendar.refresh(blocks: blockStamps) }
        }
        .onChange(of: workspace.calendar.selectedDay) { workspace.calendar.refresh(blocks: blockStamps) }
        .onChange(of: workspace.now.day) {
            workspace.calendar.refresh(blocks: blockStamps)
            Task { await workspace.health.refresh() }
        }
        .onChange(of: blockStamps) { workspace.calendar.refresh(blocks: blockStamps) }
        .task(id: workspace.reminders.status == .authorized ? alerts : []) {
            await workspace.reminders.sync(alerts)
        }
    }

    private var blockStamps: [LocalBlockStamp] {
        blocks.filter { $0.area?.archived != true }.map { LocalBlockStamp(title: $0.title, start: $0.start, id: $0.id, end: $0.end) }
    }
}

private struct SaveAlert: ViewModifier {
    @Environment(Workspace.self) var workspace
    let presentedInSheet: Bool
    func body(content: Content) -> some View {
        content.alert("Couldn’t save changes", isPresented: Binding(get: {
            workspace.error != nil && (workspace.editor != nil) == presentedInSheet
        }, set: { if !$0 { workspace.error = nil } })) {
            Button("OK") { workspace.error = nil }
        } message: { Text(workspace.error ?? "") }
    }
}
