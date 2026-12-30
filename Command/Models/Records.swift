import Foundation
import SwiftData

enum Priority: Int, Codable, CaseIterable {
    case low, normal, high, critical
    var name: String { ["Low", "Normal", "High", "Critical"][rawValue] }
}

enum Cadence: String, Codable, CaseIterable {
    case never, daily, weekly, monthly, yearly
}

enum ProjectStatus: String, Codable, CaseIterable {
    case active, paused, completed, parked
    var name: String { ["Active", "Paused", "Completed", "Parked"][index] }
    var schedulesWork: Bool { self == .active }
    private var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

enum WorkRole: String, Codable, CaseIterable {
    case strategic, ongoing, hobby
    var name: String { ["Strategic priority", "Ongoing responsibility", "Hobby or exploration"][index] }
    private var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

enum CaptureKind: String, Codable, CaseIterable {
    case task, idea, note, reminder, workout, sermon
    var name: String {
        switch self {
        case .task: "Task"
        case .idea: "Idea"
        case .note: "Note"
        case .reminder: "Reminder"
        case .workout: "Workout"
        case .sermon: "Sermon idea"
        }
    }
    var symbol: String {
        switch self {
        case .task: "checkmark.circle"
        case .idea: "lightbulb"
        case .note: "note.text"
        case .reminder: "bell"
        case .workout: "dumbbell.fill"
        case .sermon: "book.closed.fill"
        }
    }
}

struct StepItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var done = false
    var deadline: Date?
    var parentID: UUID?
}

extension Array where Element == StepItem {
    func copiedSteps(resetCompletion: Bool = false) -> [StepItem] {
        let ids = reduce(into: [UUID: UUID]()) { $0[$1.id] = UUID() }
        return map { step in
            StepItem(id: ids[step.id] ?? UUID(), title: step.title,
                     done: resetCompletion ? false : step.done, deadline: step.deadline,
                     parentID: step.parentID.flatMap { ids[$0] })
        }
    }
}

@Model final class LifeArea {
    var id = UUID()
    var name: String
    var symbol: String
    var colorIndex: Int
    var position: Int
    var archived = false
    var notes = ""
    var resources = ""
    var roleRaw = WorkRole.ongoing.rawValue
    var pinned = false
    var created = Date()
    var role: WorkRole {
        get { WorkRole(rawValue: roleRaw) ?? .ongoing }
        set { roleRaw = newValue.rawValue }
    }

    init(_ name: String, _ symbol: String, _ colorIndex: Int, position: Int) {
        self.name = name
        self.symbol = symbol
        self.colorIndex = colorIndex
        self.position = position
    }
}

@Model final class Project {
    var id = UUID()
    var title: String
    var area: LifeArea?
    var notes = ""
    var resources = ""
    var parked = false
    var statusRaw = ProjectStatus.active.rawValue
    var roleRaw = WorkRole.ongoing.rawValue
    /// New projects follow their area. Existing projects keep the designation already stored.
    var inheritsRole = false
    var milestones: [StepItem] = []
    var detailsData: Data?
    var status: ProjectStatus {
        get {
            if parked && statusRaw == ProjectStatus.active.rawValue { return .parked }
            return ProjectStatus(rawValue: statusRaw) ?? .active
        }
        set {
            statusRaw = newValue.rawValue
            parked = newValue == .parked
        }
    }
    var role: WorkRole {
        get { WorkRole(rawValue: roleRaw) ?? .ongoing }
        set { roleRaw = newValue.rawValue }
    }
    var effectiveRole: WorkRole { inheritsRole ? (area?.role ?? role) : role }
    var sample = false
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.project) var tasks: [TaskItem] = []

    init(_ title: String, area: LifeArea? = nil) {
        self.title = title
        self.area = area
        inheritsRole = true
    }
}

@Model final class Goal {
    var id = UUID()
    var title: String
    var area: LifeArea?
    var current: Double
    var target: Double
    var unit: String
    var pinned = false
    var sample = false
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.goal) var tasks: [TaskItem] = []

    init(_ title: String, area: LifeArea, current: Double = 0, target: Double = 100, unit: String = "%") {
        self.title = title
        self.area = area
        self.current = current
        self.target = target
        self.unit = unit
    }
    var progress: Double { Metrics.fraction(current, target) }
}

@Model final class TaskItem {
    var id = UUID()
    var title: String
    var notes = ""
    var created = Date()
    var due: Date?
    var completed: Date?
    var priority: Priority = Priority.normal
    var minutes = 30
    var cadence: Cadence = Cadence.never
    var notify = false
    var steps: [StepItem] = []
    var area: LifeArea?
    var project: Project?
    var goal: Goal?
    @Relationship(deleteRule: .nullify, inverse: \InboxItem.capturedTask) var sourceCapture: InboxItem?
    var predecessor: UUID?
    var planned: Date?
    var continuationStart: Date?
    var continuationMinutes: Int?
    var planOrder = 0
    var delegatedTo = ""
    var shelved = false
    var sample = false

    init(_ title: String, area: LifeArea? = nil, due: Date? = nil) {
        self.title = title
        self.area = area
        self.due = due
    }

    var active: Bool { area?.archived != true && (project?.status.schedulesWork ?? true) }
    var waiting: Bool { shelved || !delegatedTo.trimmed.isEmpty }
    var open: Bool { active && completed == nil && !waiting }
    var classification: WorkRole { project?.effectiveRole ?? area?.role ?? .ongoing }
}

@Model final class ScheduleBlock {
    var id = UUID()
    var title: String
    var start: Date
    var end: Date
    var area: LifeArea?
    var protected = false
    var sample = false

    init(_ title: String, start: Date, end: Date, area: LifeArea? = nil) {
        self.title = title
        self.start = start
        self.end = end
        self.area = area
    }
}

@Model final class FocusSession {
    var id = UUID()
    var start: Date
    var end: Date
    var subject: String
    var taskID: UUID?
    var area: LifeArea?
    var sample = false

    init(start: Date, end: Date, subject: String = "Focus", area: LifeArea? = nil) {
        self.start = start
        self.end = end
        self.subject = subject
        self.area = area
    }
}

@Model final class InboxItem {
    var id = UUID()
    var text: String
    var created = Date()
    var kindRaw = CaptureKind.idea.rawValue
    var archived = false
    var area: LifeArea?
    // A dated capture is actionable before the inbox item is filed.
    var capturedTask: TaskItem?
    // Unfiled items can hold a date without creating a task. Linked tasks own their deadline.
    var inboxDate: Date?
    var scheduledDate: Date? {
        if let capturedTask { return capturedTask.due }
        return inboxDate
    }
    var sample = false
    var kind: CaptureKind {
        get { CaptureKind(rawValue: kindRaw) ?? .idea }
        set { kindRaw = newValue.rawValue }
    }

    init(_ text: String, kind: CaptureKind = .idea) {
        self.text = text
        self.kind = kind
    }
}

@Model final class DailyPlan {
    var id = UUID()
    var day: Date
    var taskIDs: [UUID] = []

    init(day: Date) { self.day = day }
}

@Model final class Routine {
    var id = UUID()
    var title: String
    var area: LifeArea?
    var cadence: Cadence = Cadence.daily
    var weekdays = 0
    var steps: [StepItem] = []
    var sample = false

    init(_ title: String, area: LifeArea? = nil) {
        self.title = title
        self.area = area
    }
}

@Model final class RoutineLog {
    var id = UUID()
    var routineID: UUID
    var day: Date
    var doneIDs: [UUID] = []
    var finished: Date?

    init(routineID: UUID, day: Date) {
        self.routineID = routineID
        self.day = day
    }
}

enum LoadUnit: String, Codable, CaseIterable {
    case pounds, kilograms, seconds, bodyweight
    var name: String {
        switch self {
        case .pounds: "lb"
        case .kilograms: "kg"
        case .seconds: "sec"
        case .bodyweight: "bodyweight"
        }
    }
}

struct ExerciseSlot: Codable, Identifiable, Equatable {
    var id = UUID()
    var exerciseID: UUID
    var sets: Int
    var reps: Int
}

@Model final class Exercise {
    var id = UUID()
    var name: String
    var notes = ""
    var unitRaw = LoadUnit.pounds.rawValue
    var unit: LoadUnit {
        get { LoadUnit(rawValue: unitRaw) ?? .pounds }
        set { unitRaw = newValue.rawValue }
    }

    init(_ name: String, unit: LoadUnit = .pounds) {
        self.name = name
        self.unit = unit
    }
}

@Model final class TrainingProgram {
    var id = UUID()
    var name: String
    var goal = ""
    var weekdays = 0
    var durationMinutes = 45
    var advanceMinutes = 0
    var repeatStart: Date?
    var repeatEnd: Date?
    var startMinutes = 18 * 60
    var area: LifeArea?
    var slots: [ExerciseSlot] = []

    init(_ name: String, area: LifeArea? = nil) {
        self.name = name
        self.area = area
    }
}

@Model final class WorkoutSession {
    var id = UUID()
    var title: String
    var start: Date
    var end: Date
    var programID: UUID?
    var taskID: UUID?
    var blockID: UUID?

    init(_ title: String, start: Date, end: Date, programID: UUID? = nil) {
        self.title = title
        self.start = start
        self.end = end
        self.programID = programID
    }
}

@Model final class WorkoutSet {
    var id = UUID()
    var sessionID: UUID
    var exerciseID: UUID
    var weight: Double = 0
    var reps: Int = 0
    var completed = false

    init(sessionID: UUID, exerciseID: UUID, reps: Int = 0) {
        self.sessionID = sessionID
        self.exerciseID = exerciseID
        self.reps = reps
    }
}

@Model final class PersonalRecord {
    var id = UUID()
    var exerciseID: UUID
    var value: Double
    var sessionID: UUID

    init(exerciseID: UUID, value: Double, sessionID: UUID) {
        self.exerciseID = exerciseID
        self.value = value
        self.sessionID = sessionID
    }
}

enum SermonStage: String, Codable, CaseIterable {
    case idea, research, outline, manuscript, ready, delivered
    var name: String { ["Idea", "Research", "Outline", "Manuscript", "Ready", "Delivered"][index] }
    private var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

@Model final class Sermon {
    var id = UUID()
    var title: String
    var scripture = ""
    var stageRaw = SermonStage.idea.rawValue
    var area: LifeArea?
    var taskIDs: [UUID] = []
    var manuscript = ""
    var stage: SermonStage {
        get { SermonStage(rawValue: stageRaw) ?? .idea }
        set { stageRaw = newValue.rawValue }
    }

    init(_ title: String, area: LifeArea? = nil) {
        self.title = title
        self.area = area
    }
}

@Model final class ScriptureReference {
    var id = UUID()
    var sermonID: UUID
    var reference: String
    var note = ""

    init(sermonID: UUID, reference: String, note: String = "") {
        self.sermonID = sermonID
        self.reference = reference
        self.note = note
    }
}

@Model final class OutlineSection {
    var id = UUID()
    var sermonID: UUID
    var order: Int
    var heading: String
    var body = ""

    init(sermonID: UUID, order: Int, heading: String, body: String = "") {
        self.sermonID = sermonID
        self.order = order
        self.heading = heading
        self.body = body
    }
}

@Model final class ResearchNote {
    var id = UUID()
    var sermonID: UUID
    var text: String

    init(sermonID: UUID, text: String) {
        self.sermonID = sermonID
        self.text = text
    }
}

@Model final class SermonDelivery {
    var id = UUID()
    var sermonID: UUID
    var date: Date
    var place = ""
    var blockID: UUID?
    var recording = ""

    init(sermonID: UUID, date: Date) {
        self.sermonID = sermonID
        self.date = date
    }
}

enum CustomFieldKind: String, Codable, CaseIterable {
    case text, note, number, date
    var name: String {
        switch self {
        case .text: "Text"
        case .note: "Long text"
        case .number: "Number"
        case .date: "Date"
        }
    }
}

struct CustomField: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind = CustomFieldKind.text

    init(id: UUID = UUID(), name: String, kind: CustomFieldKind = .text) {
        self.id = id
        self.name = name
        self.kind = kind
    }
}

struct CustomValue: Codable, Equatable {
    var field: UUID
    var text: String
}

@Model final class CustomWorkspace {
    var id = UUID()
    var name: String
    var symbol: String
    var colorIndex: Int
    var fieldsJSON = Data()
    var created = Date()

    var fields: [CustomField] {
        get { (try? JSONDecoder().decode([CustomField].self, from: fieldsJSON)) ?? [] }
        set { fieldsJSON = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    init(_ name: String, symbol: String = "square.grid.2x2.fill", colorIndex: Int = 1, fields: [CustomField] = []) {
        self.name = name
        self.symbol = symbol
        self.colorIndex = colorIndex
        self.fieldsJSON = (try? JSONEncoder().encode(fields)) ?? Data()
    }
}

@Model final class CustomEntry {
    var id = UUID()
    var workspaceID: UUID
    var title: String
    var valuesJSON = Data()
    var created = Date()

    var values: [CustomValue] {
        get { (try? JSONDecoder().decode([CustomValue].self, from: valuesJSON)) ?? [] }
        set { valuesJSON = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    init(workspaceID: UUID, title: String, values: [CustomValue] = []) {
        self.workspaceID = workspaceID
        self.title = title
        self.valuesJSON = (try? JSONEncoder().encode(values)) ?? Data()
    }
}

@Model final class EntryMomentRecord {
    var entryID: UUID
    var due: Date?
    var planned: Date?
    var notify = false
    var pinned = false

    init(entryID: UUID) {
        self.entryID = entryID
    }
}

@Model final class FolderShare {
    var workspaceID: UUID
    var showsOnToday = false

    init(workspaceID: UUID, showsOnToday: Bool = false) {
        self.workspaceID = workspaceID
        self.showsOnToday = showsOnToday
    }
}
