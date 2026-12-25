import CoreGraphics
import EventKit
import HealthKit
import Observation
import UserNotifications

struct DeviceCalendar: Identifiable, Equatable {
    var id: String
    var title: String
    var colorHex: String
    var writable: Bool
    var source: String
}

struct CalendarEventInput: Equatable {
    var occurrenceID: String
    var seriesID: String
    var eventID: String
    var calendarID: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var canceled: Bool
    var writable: Bool
    var colorHex: String
}

struct LocalBlockStamp: Equatable {
    var title: String
    var start: Date
}

enum CalendarWrite {
    static func allowed(connected: Bool, denied: Bool, confirmed: Bool, writable: Bool) -> Bool {
        connected && !denied && confirmed && writable
    }
}

enum CalendarWriteError: LocalizedError {
    case unavailable, readOnly, missing, unconfirmed
    var errorDescription: String? {
        switch self {
        case .unavailable: "Calendar is not connected."
        case .readOnly: "That calendar cannot be changed."
        case .missing: "That event is no longer on the calendar."
        case .unconfirmed: "Limiquo changes a calendar only after you confirm."
        }
    }
}

enum CalendarBridge {
    static func commitments(readable: Bool, events: [CalendarEventInput], blocks: [LocalBlockStamp], busyCalendarIDs: Set<String>, exportedIDs: Set<String>) -> [Commitment] {
        guard readable else { return [] }
        return visible(events: events, blocks: blocks, busyCalendarIDs: busyCalendarIDs, exportedIDs: exportedIDs)
    }

    static func visible(events: [CalendarEventInput], blocks: [LocalBlockStamp], busyCalendarIDs: Set<String>, exportedIDs: Set<String>) -> [Commitment] {
        var seen = Set<String>()
        var rows: [Commitment] = []
        for event in events where !event.canceled {
            guard seen.insert(event.occurrenceID).inserted else { continue }
            if exportedIDs.contains(event.occurrenceID) || (!event.eventID.isEmpty && exportedIDs.contains(event.eventID)) {
                continue
            }
            if matches(blocks, event) { continue }
            let busy = busyCalendarIDs.contains(event.calendarID)
            let name = event.title.trimmed
            rows.append(Commitment(
                id: event.occurrenceID,
                title: busy || name.isEmpty ? "Busy" : name,
                start: event.start,
                end: event.end,
                allDay: event.allDay,
                calendarID: event.calendarID,
                colorHex: event.colorHex,
                externalID: event.eventID,
                writable: event.writable && !busy,
                busy: busy
            ))
        }
        return rows.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.id < $1.id
        }
    }

    static func withoutMatchingBlocks(_ events: [Commitment], stamps: [LocalBlockStamp]) -> [Commitment] {
        events.filter { event in
            guard event.block == nil, !event.busy else { return event.block == nil }
            let title = event.title.trimmed
            guard !title.isEmpty else { return true }
            return !stamps.contains {
                !$0.title.trimmed.isEmpty &&
                abs($0.start.timeIntervalSince(event.start)) < 60 &&
                $0.title.trimmed.lowercased() == title.lowercased()
            }
        }
    }

    private static func matches(_ blocks: [LocalBlockStamp], _ event: CalendarEventInput) -> Bool {
        let title = event.title.trimmed
        guard !title.isEmpty else { return false }
        return blocks.contains {
            !$0.title.trimmed.isEmpty &&
            abs($0.start.timeIntervalSince(event.start)) < 60 &&
            $0.title.trimmed.lowercased() == title.lowercased()
        }
    }

    static func hex(_ color: CGColor?) -> String {
        guard let color, let converted = color.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil),
              let parts = converted.components, parts.count >= 3 else { return "#3B82F6" }
        let red = Int((min(1, max(0, parts[0])) * 255).rounded())
        let green = Int((min(1, max(0, parts[1])) * 255).rounded())
        let blue = Int((min(1, max(0, parts[2])) * 255).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

struct ImportedWorkout: Identifiable, Equatable {
    var id: String
    var title: String
    var source: String
    var start: Date
    var end: Date
}

struct HealthInterval: Equatable {
    var start: Date
    var end: Date
}

enum SleepKind: Equatable {
    case inBed, awake, asleep, core, deep, rem
}

struct HealthLine: Identifiable, Equatable {
    var id: String
    var name: String
    var value: String
}

struct HealthReading: Equatable {
    var steps: Double?
    var distance: Double?
    var energy: Double?
    var exerciseMinutes: Double?
    var sleepMinutes: Double?
    var heartRate: Double?
    var restingHeartRate: Double?
    var heartRateVariability: Double?
    var weight: Double?
    var workouts: [ImportedWorkout] = []
    var refreshed: Date?

    static func sample(now: Date = .now) -> HealthReading {
        let start = now.day.at(18)
        return HealthReading(
            steps: 1234,
            distance: 2400,
            energy: 180,
            exerciseMinutes: 22,
            sleepMinutes: nil,
            heartRate: 72,
            restingHeartRate: nil,
            heartRateVariability: nil,
            weight: nil,
            workouts: [ImportedWorkout(id: "sample-run", title: "Running", source: "Sample", start: start, end: start.addingTimeInterval(3600))],
            refreshed: now
        )
    }

    var lines: [HealthLine] {
        var rows: [HealthLine] = []
        func add(_ id: String, _ name: String, _ value: String) { rows.append(HealthLine(id: id, name: name, value: value)) }
        if let steps { add("steps", "Steps", Int(steps.rounded()).formatted()) }
        if let distance {
            let text = distance >= 1000
                ? "\((distance / 1000).formatted(.number.precision(.fractionLength(1)))) km"
                : "\(Int(distance.rounded())) m"
            add("distance", "Walking and running", text)
        }
        if let energy { add("energy", "Active energy", "\(Int(energy.rounded())) kcal") }
        if let exerciseMinutes { add("exercise", "Exercise", Metrics.duration(Int(exerciseMinutes.rounded()))) }
        if let sleepMinutes { add("sleep", "Sleep", Metrics.duration(Int(sleepMinutes.rounded()))) }
        if let heartRate { add("heart", "Heart rate", "\(Int(heartRate.rounded())) bpm") }
        if let restingHeartRate { add("resting", "Resting heart rate", "\(Int(restingHeartRate.rounded())) bpm") }
        if let heartRateVariability { add("hrv", "Heart rate variability", "\(Int(heartRateVariability.rounded())) ms") }
        if let weight { add("weight", "Weight", "\(weight.formatted(.number.precision(.fractionLength(1)))) kg") }
        return rows
    }

    /// Steps and exercise for Today. Nil when neither was recorded, so the line stays off the screen.
    var todayLine: String? {
        var parts: [String] = []
        if let steps { parts.append("\(Int(steps.rounded()).formatted()) steps") }
        if let exerciseMinutes { parts.append("\(Metrics.duration(Int(exerciseMinutes.rounded()))) exercise") }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
}

enum HealthAccess: Equatable {
    case unsupported, notAsked, asked

    /// HealthKit background delivery is not exposed to iPhone apps in this SDK. The phone copy does not mention that.
    static let backgroundDeliveryAvailable = false
    static let backgroundNote = "Limiquo refreshes data from Apple Health when you open the app."

    var detail: String {
        switch self {
        case .unsupported: "Apple Health is not available on this device."
        case .notAsked: "Limiquo has not asked for Apple Health."
        case .asked: "Limiquo asked for Apple Health. Apple does not tell the app whether reading was allowed."
        }
    }
}

enum HealthMath {
    static func total(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +)
    }

    static func counts(_ kind: SleepKind) -> Bool {
        switch kind {
        case .inBed, .awake: false
        case .asleep, .core, .deep, .rem: true
        }
    }

    static func sleepMinutes(_ samples: [HealthInterval]) -> Double? {
        let pieces = samples
            .map { DateInterval(start: $0.start, end: $0.end) }
            .filter { $0.duration > 0 }
            .sorted { $0.start < $1.start }
        guard var current = pieces.first else { return nil }
        var total: TimeInterval = 0
        for piece in pieces.dropFirst() {
            if piece.start <= current.end {
                if piece.end > current.end { current.end = piece.end }
            } else {
                total += current.duration
                current = piece
            }
        }
        total += current.duration
        return total / 60
    }

    static func deduped(_ workouts: [ImportedWorkout]) -> [ImportedWorkout] {
        var kept: [ImportedWorkout] = []
        for workout in workouts {
            let copy = kept.contains { existing in
                existing.id == workout.id || (
                    existing.title.trimmed.lowercased() == workout.title.trimmed.lowercased() &&
                    abs(existing.start.timeIntervalSince(workout.start)) < 60 &&
                    abs(existing.end.timeIntervalSince(workout.end)) < 60
                )
            }
            if !copy { kept.append(workout) }
        }
        return kept
    }
}

struct PlannedSession: Equatable {
    var id: UUID
    var name: String
    var start: Date
}

enum WorkoutLink: Equatable {
    case duplicate
    case linked(UUID)
    case planned(UUID)
    case choose([UUID])
    case separate
}

enum WorkoutMatch {
    static func decide(_ workout: ImportedWorkout, planned: [PlannedSession], confirmed: [String: UUID], separate: Set<String>, known: Set<String>) -> WorkoutLink {
        if known.contains(workout.id) { return .duplicate }
        if let program = confirmed[workout.id] { return .linked(program) }
        if separate.contains(workout.id) { return .separate }
        let window: TimeInterval = 3 * 3600
        let candidates = planned.filter {
            namesMatch($0.name, workout.title) && abs($0.start.timeIntervalSince(workout.start)) <= window
        }
        let ids = Array(Set(candidates.map(\.id))).sorted { $0.uuidString < $1.uuidString }
        if ids.count == 1, let id = ids.first { return .planned(id) }
        if ids.count > 1 { return .choose(ids) }
        return .separate
    }

    static func namesMatch(_ lhs: String, _ rhs: String) -> Bool {
        let left = lhs.trimmed.lowercased()
        let right = rhs.trimmed.lowercased()
        guard !left.isEmpty, !right.isEmpty else { return false }
        if left == right { return true }
        let shorter = left.count < right.count ? left : right
        guard shorter.count >= 3 else { return false }
        return left.contains(right) || right.contains(left)
    }
}

struct ActivityWeek: Equatable {
    var planned: Int
    var logged: Int
    var imported: Int
    var importedMinutes: Int?

    var line: String {
        guard planned + logged + imported > 0 else { return "" }
        var text = "This week · \(planned) planned · \(logged) logged"
        if imported > 0 {
            text += " · \(imported) from Apple Health"
            if let importedMinutes { text += " · \(Metrics.duration(importedMinutes))" }
        }
        return text
    }
}

enum ActivityMath {
    static func summarize(programs: [Int], logged: [Date], imported: [ImportedWorkout], interval: DateInterval, calendar: Calendar = .current) -> ActivityWeek {
        var planned = 0
        var day = interval.start
        while day < interval.end {
            let weekday = calendar.component(.weekday, from: day)
            let bit = weekday == 1 ? 6 : weekday - 2
            planned += programs.filter { $0 & (1 << bit) != 0 }.count
            day = day.days(1)
        }
        let loggedCount = logged.filter { interval.includes($0) }.count
        let unique = HealthMath.deduped(imported.filter { interval.includes($0.start) })
        let minutes: Int? = unique.isEmpty ? nil : unique.reduce(0) { sum, workout in
            sum + max(0, Int(workout.end.timeIntervalSince(workout.start) / 60))
        }
        return ActivityWeek(planned: planned, logged: loggedCount, imported: unique.count, importedMinutes: minutes)
    }
}

private struct ExportRecord: Codable, Equatable {
    var block: String
    var occurrence: String
    var event: String
}

private struct MatchRecord: Codable, Equatable {
    var confirmed: [String: String] = [:]
    var separate: [String] = []
}

enum IntegrationPrefs {
    private static func key(_ name: String, _ store: String) -> String { "\(name).\(store)" }

    // nil follows all calendars. An explicit empty set hides every calendar.
    static func calendarSelection(defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) -> Set<String>? {
        if let ids = defaults.stringArray(forKey: key("calendarSelection", store)) {
            return Set(ids)
        }
        // Earlier versions stored an empty array for "all".
        guard let legacy = defaults.stringArray(forKey: key("calendarIDs", store)), !legacy.isEmpty else { return nil }
        return Set(legacy)
    }

    static func setCalendarSelection(_ ids: Set<String>?, defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) {
        defaults.set(ids?.sorted(), forKey: key("calendarSelection", store))
        defaults.removeObject(forKey: key("calendarIDs", store))
    }

    static func busyIDs(defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) -> Set<String> {
        Set(defaults.stringArray(forKey: key("calendarBusy", store)) ?? [])
    }

    static func setBusy(_ ids: Set<String>, defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) {
        defaults.set(Array(ids).sorted(), forKey: key("calendarBusy", store))
    }

    fileprivate static func exports(defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) -> [ExportRecord] {
        guard let data = defaults.data(forKey: key("calendarExports", store)) else { return [] }
        return (try? JSONDecoder().decode([ExportRecord].self, from: data)) ?? []
    }

    static func rememberExport(block: UUID, occurrence: String, eventID: String, defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) {
        var records = exports(defaults: defaults, store: store).filter { $0.block != block.uuidString }
        records.append(ExportRecord(block: block.uuidString, occurrence: occurrence, event: eventID))
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: key("calendarExports", store))
        }
    }

    static func exportedIDs(defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) -> Set<String> {
        Set(exports(defaults: defaults, store: store).flatMap { [$0.occurrence, $0.event] }.filter { !$0.isEmpty })
    }

    static func eventID(for block: UUID, defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) -> String? {
        exports(defaults: defaults, store: store).last { $0.block == block.uuidString }?.event
    }

    private static func matches(defaults: UserDefaults, store: String) -> MatchRecord {
        guard let data = defaults.data(forKey: key("workoutMatches", store)) else { return MatchRecord() }
        return (try? JSONDecoder().decode(MatchRecord.self, from: data)) ?? MatchRecord()
    }

    private static func save(_ record: MatchRecord, defaults: UserDefaults, store: String) {
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: key("workoutMatches", store))
        }
    }

    static func confirmed(defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) -> [String: UUID] {
        var result: [String: UUID] = [:]
        for (key, value) in matches(defaults: defaults, store: store).confirmed {
            if let id = UUID(uuidString: value) { result[key] = id }
        }
        return result
    }

    static func separate(defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) -> Set<String> {
        Set(matches(defaults: defaults, store: store).separate)
    }

    static func confirm(workout: String, program: UUID, defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) {
        var record = matches(defaults: defaults, store: store)
        record.confirmed[workout] = program.uuidString
        record.separate.removeAll { $0 == workout }
        save(record, defaults: defaults, store: store)
    }

    static func keepSeparate(workout: String, defaults: UserDefaults = .standard, store: String = AppLaunch.storeName) {
        var record = matches(defaults: defaults, store: store)
        record.confirmed[workout] = nil
        if !record.separate.contains(workout) { record.separate.append(workout) }
        save(record, defaults: defaults, store: store)
    }
}

@MainActor @Observable final class CalendarService {
    private let store = EKEventStore()
    private var blockStamps: [LocalBlockStamp] = []
    private(set) var events: [Commitment] = []
    private(set) var denied = false
    private(set) var calendars: [DeviceCalendar] = []
    private(set) var lastRefresh: Date?
    private(set) var usingSample = false
    var selectedDay = Date.now.day
    var enabled = UserDefaults.standard.bool(forKey: "calendarEnabled.\(AppLaunch.storeName)") {
        didSet { UserDefaults.standard.set(enabled, forKey: "calendarEnabled.\(AppLaunch.storeName)") }
    }
    private var selectedIDs = IntegrationPrefs.calendarSelection()

    init() {
        let scoped = "calendarEnabled.\(AppLaunch.storeName)"
        if UserDefaults.standard.object(forKey: scoped) == nil, UserDefaults.standard.bool(forKey: "calendarEnabled") {
            enabled = true
        }
        if ProcessInfo.processInfo.environment["COMMAND_CALENDAR_SAMPLE"] == "1" { applyPreview() }
    }

    func connect() async {
        do { enabled = try await store.requestFullAccessToEvents() }
        catch { enabled = false }
        refresh()
        if !enabled { denied = true }
    }

    func isIncluded(_ id: String) -> Bool {
        selectedIDs?.contains(id) ?? true
    }

    func setIncluded(_ id: String, _ on: Bool) {
        let available = Set(calendars.map(\.id))
        guard available.contains(id), isIncluded(id) != on else { return }
        var ids = selectedIDs ?? available
        if on { ids.insert(id) } else { ids.remove(id) }
        selectedIDs = ids == available ? nil : ids
        IntegrationPrefs.setCalendarSelection(selectedIDs)
        refresh()
    }

    func setBusy(_ id: String, _ on: Bool) {
        var ids = IntegrationPrefs.busyIDs()
        if on { ids.insert(id) } else { ids.remove(id) }
        IntegrationPrefs.setBusy(ids)
        refresh()
    }

    func isExported(_ block: UUID) -> Bool { IntegrationPrefs.eventID(for: block) != nil }

    func refresh(blocks: [LocalBlockStamp]? = nil) {
        if let blocks { blockStamps = blocks }
        lastRefresh = Date()
        let status = EKEventStore.authorizationStatus(for: .event)
        denied = status == .denied || status == .restricted || status == .writeOnly
        guard enabled, status == .fullAccess else {
            events = []
            calendars = []
            applyPreview()
            return
        }
        let available = store.calendars(for: .event)
        calendars = available.map {
            DeviceCalendar(id: $0.calendarIdentifier, title: $0.title, colorHex: CalendarBridge.hex($0.cgColor),
                           writable: $0.allowsContentModifications, source: $0.source.title)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        usingSample = false
        let chosen = available.filter { isIncluded($0.calendarIdentifier) }
        // Keep the switches available, but never query EventKit with an empty filter.
        guard !chosen.isEmpty else {
            events = []
            applyPreview()
            return
        }
        let weeks = Set([Date.now.week.start, selectedDay.week.start])
        let inputs = weeks.flatMap { start -> [CalendarEventInput] in
            let predicate = store.predicateForEvents(withStart: start, end: start.days(7), calendars: chosen)
            return store.events(matching: predicate).map { event in
                CalendarEventInput(
                    occurrenceID: "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)",
                    seriesID: event.calendarItemIdentifier,
                    eventID: event.eventIdentifier ?? "",
                    calendarID: event.calendar.calendarIdentifier,
                    title: event.title ?? "",
                    start: event.startDate,
                    end: event.endDate,
                    allDay: event.isAllDay,
                    canceled: event.status == .canceled,
                    writable: event.calendar.allowsContentModifications,
                    colorHex: CalendarBridge.hex(event.calendar.cgColor)
                )
            }
        }
        events = CalendarBridge.visible(events: inputs, blocks: blockStamps, busyCalendarIDs: IntegrationPrefs.busyIDs(), exportedIDs: IntegrationPrefs.exportedIDs())
        applyPreview()
    }

    func export(title: String, start: Date, end: Date, calendarID: String, blockID: UUID, confirmed: Bool) throws {
        guard CalendarWrite.allowed(connected: enabled && !usingSample, denied: denied, confirmed: confirmed, writable: true) else {
            throw confirmed ? CalendarWriteError.unavailable : CalendarWriteError.unconfirmed
        }
        if let existing = IntegrationPrefs.eventID(for: blockID), !existing.isEmpty {
            do {
                try update(identifier: existing, title: title, start: start, end: end, blockID: blockID, confirmed: true)
                return
            } catch CalendarWriteError.missing { }
        }
        guard let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else {
            throw CalendarWriteError.readOnly
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.startDate = start
        event.endDate = end
        try store.save(event, span: .thisEvent, commit: true)
        remember(blockID, event)
        refresh()
    }

    func update(identifier: String, title: String, start: Date, end: Date, blockID: UUID? = nil, confirmed: Bool) throws {
        guard CalendarWrite.allowed(connected: enabled && !usingSample, denied: denied, confirmed: confirmed, writable: true) else {
            throw confirmed ? CalendarWriteError.unavailable : CalendarWriteError.unconfirmed
        }
        guard let event = store.event(withIdentifier: identifier) else { throw CalendarWriteError.missing }
        guard event.calendar.allowsContentModifications else { throw CalendarWriteError.readOnly }
        event.title = title
        event.startDate = start
        event.endDate = end
        try store.save(event, span: .thisEvent, commit: true)
        if let blockID { remember(blockID, event) }
        refresh()
    }

    private func remember(_ blockID: UUID, _ event: EKEvent) {
        let occurrence = "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)"
        IntegrationPrefs.rememberExport(block: blockID, occurrence: occurrence, eventID: event.eventIdentifier ?? "")
    }

    private func applyPreview() {
        guard ProcessInfo.processInfo.environment["COMMAND_CALENDAR_SAMPLE"] == "1" else {
            if !enabled { usingSample = false }
            return
        }
        usingSample = true
        enabled = true
        denied = false
        let all = [
            DeviceCalendar(id: "preview-work", title: "Work", colorHex: "#3366CC", writable: true, source: "iCloud"),
            DeviceCalendar(id: "preview-home", title: "Home", colorHex: "#33AA55", writable: false, source: "Google")
        ]
        calendars = all
        let meeting = Date.now.day.at(10)
        let dinner = Date.now.day.at(19)
        var inputs: [CalendarEventInput] = []
        if isIncluded("preview-work") {
            inputs.append(CalendarEventInput(occurrenceID: "preview-meeting", seriesID: "preview-meeting-series", eventID: "preview-meeting-event", calendarID: "preview-work", title: "Preview meeting", start: meeting, end: meeting.addingTimeInterval(3600), allDay: false, canceled: false, writable: true, colorHex: "#3366CC"))
        }
        if isIncluded("preview-home") {
            inputs.append(CalendarEventInput(occurrenceID: "preview-dinner", seriesID: "preview-dinner-series", eventID: "preview-dinner-event", calendarID: "preview-home", title: "Home dinner", start: dinner, end: dinner.addingTimeInterval(3600), allDay: false, canceled: false, writable: false, colorHex: "#33AA55"))
        }
        events = CalendarBridge.visible(events: inputs, blocks: blockStamps, busyCalendarIDs: IntegrationPrefs.busyIDs(), exportedIDs: IntegrationPrefs.exportedIDs())
        lastRefresh = Date()
    }
}

protocol HealthReadingSource: AnyObject {
    var access: HealthAccess { get }
    var problem: String? { get }
    func requestAccess() async -> HealthAccess
    func refresh(now: Date) async -> HealthReading
    func observe(_ onChange: @escaping @Sendable () -> Void)
}

extension HealthReadingSource {
    func observe(_ onChange: @escaping @Sendable () -> Void) {}
}

final class HealthKitSource: HealthReadingSource {
    private let store = HKHealthStore()
    private var observers: [HKObserverQuery] = []
    private(set) var problem: String?

    var access: HealthAccess { HKHealthStore.isHealthDataAvailable() ? .notAsked : .unsupported }

    func requestAccess() async -> HealthAccess {
        guard HKHealthStore.isHealthDataAvailable() else { return .unsupported }
        do {
            try await store.requestAuthorization(toShare: [], read: Self.readTypes)
            problem = nil
            return .asked
        } catch {
            problem = error.localizedDescription
            return .notAsked
        }
    }

    func refresh(now: Date) async -> HealthReading {
        guard HKHealthStore.isHealthDataAvailable() else { return HealthReading() }
        let day = now.day
        let tomorrow = day.days(1)
        let week = day.days(-7)
        async let steps = cumulative(.stepCount, .count(), from: day, to: tomorrow)
        async let distance = cumulative(.distanceWalkingRunning, .meter(), from: day, to: tomorrow)
        async let energy = cumulative(.activeEnergyBurned, .kilocalorie(), from: day, to: tomorrow)
        async let exercise = cumulative(.appleExerciseTime, .minute(), from: day, to: tomorrow)
        async let heart = average(.heartRate, HKUnit.count().unitDivided(by: .minute()), from: day, to: tomorrow)
        async let resting = latest(.restingHeartRate, HKUnit.count().unitDivided(by: .minute()), from: week, to: tomorrow)
        async let variability = latest(.heartRateVariabilitySDNN, .secondUnit(with: .milli), from: week, to: tomorrow)
        async let weight = latest(.bodyMass, .gramUnit(with: .kilo), from: week, to: tomorrow)
        async let sleep = sleepMinutes(from: day.days(-1).at(18), to: tomorrow)
        async let workouts = workouts(from: day.days(-14), to: tomorrow)
        return await HealthReading(
            steps: steps, distance: distance, energy: energy, exerciseMinutes: exercise,
            sleepMinutes: sleep, heartRate: heart, restingHeartRate: resting,
            heartRateVariability: variability, weight: weight,
            workouts: HealthMath.deduped(workouts), refreshed: Date()
        )
    }

    func observe(_ onChange: @escaping @Sendable () -> Void) {
        guard observers.isEmpty, HKHealthStore.isHealthDataAvailable() else { return }
        for type in Self.observerTypes {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                if error == nil { onChange() }
                completion()
            }
            store.execute(query)
            observers.append(query)
        }
    }

    private static var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        for identifier in quantityIDs {
            if let type = HKQuantityType.quantityType(forIdentifier: identifier) { types.insert(type) }
        }
        if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(sleep) }
        types.insert(HKObjectType.workoutType())
        return types
    }

    private static var observerTypes: [HKSampleType] {
        var types: [HKSampleType] = []
        if let steps = HKQuantityType.quantityType(forIdentifier: .stepCount) { types.append(steps) }
        if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) { types.append(sleep) }
        types.append(HKWorkoutType.workoutType())
        return types
    }

    private static let quantityIDs: [HKQuantityTypeIdentifier] = [
        .stepCount, .distanceWalkingRunning, .activeEnergyBurned, .appleExerciseTime,
        .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .bodyMass
    ]

    private func cumulative(_ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(type: type, predicate: Self.range(start, end)),
            options: .cumulativeSum
        )
        return try? await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func average(_ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(type: type, predicate: Self.range(start, end)),
            options: .discreteAverage
        )
        return try? await descriptor.result(for: store)?.averageQuantity()?.doubleValue(for: unit)
    }

    private func latest(_ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [HKSamplePredicate.quantitySample(type: type, predicate: Self.range(start, end))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        return try? await descriptor.result(for: store).first?.quantity.doubleValue(for: unit)
    }

    private func sleepMinutes(from start: Date, to end: Date) async -> Double? {
        guard let type = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [HKSamplePredicate.categorySample(type: type, predicate: Self.range(start, end))],
            sortDescriptors: [SortDescriptor(\.startDate)],
            limit: nil
        )
        guard let samples = try? await descriptor.result(for: store) else { return nil }
        let asleep = samples.compactMap { sample -> HealthInterval? in
            guard let kind = Self.sleepKind(sample.value), HealthMath.counts(kind) else { return nil }
            return HealthInterval(start: sample.startDate, end: sample.endDate)
        }
        return HealthMath.sleepMinutes(asleep)
    }

    private func workouts(from start: Date, to end: Date) async -> [ImportedWorkout] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [HKSamplePredicate.workout(Self.range(start, end, strictStart: true))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: nil
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.map {
            ImportedWorkout(id: $0.uuid.uuidString, title: Self.activityName($0.workoutActivityType),
                            source: $0.sourceRevision.source.name, start: $0.startDate, end: $0.endDate)
        }
    }

    private static func range(_ start: Date, _ end: Date, strictStart: Bool = false) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: start, end: end, options: strictStart ? .strictStartDate : [])
    }

    private static func sleepKind(_ value: Int) -> SleepKind? {
        switch value {
        case HKCategoryValueSleepAnalysis.inBed.rawValue: .inBed
        case HKCategoryValueSleepAnalysis.awake.rawValue: .awake
        case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue: .asleep
        case HKCategoryValueSleepAnalysis.asleepCore.rawValue: .core
        case HKCategoryValueSleepAnalysis.asleepDeep.rawValue: .deep
        case HKCategoryValueSleepAnalysis.asleepREM.rawValue: .rem
        default: nil
        }
    }

    private static func activityName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: "Running"
        case .walking: "Walking"
        case .cycling: "Cycling"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength"
        case .swimming: "Swimming"
        case .yoga: "Yoga"
        case .hiking: "Hiking"
        default: "Workout"
        }
    }
}

@MainActor @Observable final class HealthService {
    private let source: any HealthReadingSource
    private(set) var access: HealthAccess
    private(set) var reading = HealthReading()
    private(set) var problem: String?
    private(set) var usingSample = false
    private(set) var revision = 0
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "healthEnabled.\(AppLaunch.storeName)") }
    }

    init(source: (any HealthReadingSource)? = nil) {
        let resolved = source ?? HealthKitSource()
        self.source = resolved
        let hardware = resolved.access
        if hardware == .unsupported {
            access = .unsupported
        } else if UserDefaults.standard.bool(forKey: "healthAsked.\(AppLaunch.storeName)") {
            access = .asked
        } else {
            access = .notAsked
        }
        enabled = UserDefaults.standard.bool(forKey: "healthEnabled.\(AppLaunch.storeName)")
        if ProcessInfo.processInfo.environment["COMMAND_HEALTH_SAMPLE"] == "1" { applySample() }
    }

    func connect() async {
        if ProcessInfo.processInfo.environment["COMMAND_HEALTH_SAMPLE"] == "1" {
            applySample()
            return
        }
        access = await source.requestAccess()
        problem = source.problem
        if access == .asked {
            enabled = true
            UserDefaults.standard.set(true, forKey: "healthAsked.\(AppLaunch.storeName)")
            source.observe { [weak self] in
                Task { @MainActor in await self?.refresh() }
            }
        }
        await refresh()
    }

    func refresh() async {
        if ProcessInfo.processInfo.environment["COMMAND_HEALTH_SAMPLE"] == "1" {
            applySample()
            return
        }
        usingSample = false
        guard enabled, access != .unsupported else {
            reading = HealthReading()
            return
        }
        var next = await source.refresh(now: .now)
        next.workouts = HealthMath.deduped(next.workouts)
        reading = next
    }

    func disconnect() {
        enabled = false
        reading = HealthReading()
        revision += 1
    }

    func decision(_ workout: ImportedWorkout, programs: [TrainingProgram]) -> WorkoutLink {
        let planned = programs.compactMap { program -> PlannedSession? in
            guard let start = TrainingPlan.nextStart(program, after: workout.start.addingTimeInterval(-1)) else { return nil }
            return PlannedSession(id: program.id, name: program.name, start: start)
        }
        return WorkoutMatch.decide(workout, planned: planned, confirmed: IntegrationPrefs.confirmed(), separate: IntegrationPrefs.separate(), known: [])
    }

    func confirm(_ workout: ImportedWorkout, program: UUID) {
        IntegrationPrefs.confirm(workout: workout.id, program: program)
        revision += 1
    }

    func keepSeparate(_ workout: ImportedWorkout) {
        IntegrationPrefs.keepSeparate(workout: workout.id)
        revision += 1
    }

    private func applySample() {
        usingSample = true
        enabled = true
        reading = HealthReading.sample()
        revision += 1
    }
}

struct AlertRequest: Equatable {
    let id: String
    let title: String
    let date: Date
}

private final class ForegroundAlerts: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

@MainActor @Observable final class ReminderService {
    private let center = UNUserNotificationCenter.current()
    private let presenter = ForegroundAlerts()
    private(set) var status = UNAuthorizationStatus.notDetermined
    private(set) var problem: String?

    init() { center.delegate = presenter }

    func authorize() async {
        do { _ = try await center.requestAuthorization(options: [.alert, .sound]) }
        catch { problem = error.localizedDescription }
        await updateStatus()
    }

    func updateStatus() async { status = await center.notificationSettings().authorizationStatus }

    // This app owns its notification queue. Rebuild changed entries only, reserving
    // space for the focus timer and respecting the system pending-request limit.
    func sync(_ requests: [AlertRequest]) async {
        guard status == .authorized || status == .provisional else { return }
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return }
        let wanted = requests.prefix(64)
        let ids = Set(wanted.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !ids.contains($0) })
        problem = nil
        for request in wanted {
            guard !Task.isCancelled else { return }
            let seconds = request.date.timeIntervalSinceNow
            guard seconds > 0 else { continue }
            if pending.contains(where: {
                $0.identifier == request.id && $0.content.title == request.title &&
                ($0.content.userInfo["date"] as? Double) == request.date.timeIntervalSince1970
            }) { continue }
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.sound = .default
            content.userInfo = ["date": request.date.timeIntervalSince1970]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
            do { try await center.add(UNNotificationRequest(identifier: request.id, content: content, trigger: trigger)) }
            catch { problem = error.localizedDescription }
        }
    }
}
