import EventKit
import UserNotifications
import Observation

@MainActor @Observable final class CalendarService {
    private let store = EKEventStore()
    private(set) var events: [Commitment] = []
    private(set) var denied = false
    var selectedDay = Date.now.day
    private(set) var calendars: [(id: String, title: String)] = []
    var enabled = UserDefaults.standard.bool(forKey: "calendarEnabled.\(AppLaunch.storeName)") {
        didSet { UserDefaults.standard.set(enabled, forKey: "calendarEnabled.\(AppLaunch.storeName)") }
    }
    var selectedIDs: [String] {
        get { UserDefaults.standard.stringArray(forKey: "calendarIDs.\(AppLaunch.storeName)") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "calendarIDs.\(AppLaunch.storeName)"); refresh() }
    }

    init() {
        let scoped = "calendarEnabled.\(AppLaunch.storeName)"
        if UserDefaults.standard.object(forKey: scoped) == nil, UserDefaults.standard.bool(forKey: "calendarEnabled") {
            enabled = true
        }
    }

    func connect() async {
        do { enabled = try await store.requestFullAccessToEvents() }
        catch { enabled = false }
        refresh()
        if !enabled { denied = true }
    }

    func refresh() {
        let status = EKEventStore.authorizationStatus(for: .event)
        denied = status == .denied || status == .restricted || status == .writeOnly
        guard enabled, status == .fullAccess else {
            events = []
            calendars = []
            return
        }
        let available = store.calendars(for: .event)
        calendars = available.map { (id: $0.calendarIdentifier, title: $0.title) }.sorted { $0.title < $1.title }
        let chosen = selectedIDs.isEmpty ? nil : available.filter { selectedIDs.contains($0.calendarIdentifier) }
        let weeks = Set([Date.now.week.start, selectedDay.week.start])
        var seen = Set<String>()
        events = weeks.flatMap { start in
            let predicate = store.predicateForEvents(withStart: start, end: start.days(7), calendars: chosen)
            return store.events(matching: predicate).compactMap { event -> Commitment? in
                let id = "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)"
                guard !seen.contains(id), event.status != .canceled else { return nil }
                seen.insert(id)
                return Commitment(id: id, title: event.title ?? "Busy", start: event.startDate,
                                  end: event.endDate, allDay: event.isAllDay)
            }
        }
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
