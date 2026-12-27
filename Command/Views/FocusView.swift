import SwiftUI
import UIKit
import UniformTypeIdentifiers

@Observable @MainActor final class FocusViewModel {
    var minutes = 25
    var selection: TaskItem?
    var finished = false

    func start(_ workspace: Workspace, subject: String? = nil) {
        let now = Date()
        let session = FocusSession(start: now, end: now.addingTimeInterval(Double(minutes * 60)),
                                   subject: selection?.title ?? subject ?? "Focus", area: selection?.area)
        session.taskID = selection?.id
        workspace.context.insert(session)
        if workspace.save() { finished = false }
    }

    func stop(_ session: FocusSession, in workspace: Workspace) {
        session.end = min(Date(), session.end)
        if workspace.save() { finished = true }
    }
}

struct FocusView: View {
    var preferred: TaskItem?
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    @State private var timer = FocusViewModel()
    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                if let running = data.running {
                    Text(running.subject).font(.title2.bold()).multilineTextAlignment(.center)
                    TimelineView(.periodic(from: .now, by: 1)) { clock in
                        let remaining = max(0, running.end.timeIntervalSince(clock.date))
                        let seconds = Int(ceil(remaining))
                        ZStack {
                            Ring(value: Metrics.fraction(remaining, running.end.timeIntervalSince(running.start)), color: .teal, width: 10)
                            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                                .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                        }.frame(width: 230, height: 230)
                            .onChange(of: seconds, initial: true) {
                                if seconds == 0 { timer.stop(running, in: workspace) }
                            }
                    }
                    Text("Ends at \(running.end, style: .time)").foregroundStyle(.secondary)
                    Button("End session", role: .destructive) { timer.stop(running, in: workspace) }
                        .buttonStyle(.bordered).controlSize(.large)
                } else {
                    if timer.finished {
                        Label("Session recorded", systemImage: "checkmark.circle.fill").foregroundStyle(.teal)
                    }
                    Image(systemName: "timer").font(.system(size: 54, weight: .light)).foregroundStyle(.teal)
                    Picker("Focus on", selection: $timer.selection) {
                        Text("Open focus").tag(nil as TaskItem?)
                        ForEach(data.ordered) { Text($0.title).tag(Optional($0)) }
                    }.pickerStyle(.menu)
                    Stepper("\(timer.minutes) minutes", value: $timer.minutes, in: 5...180, step: 5)
                        .font(.title3.bold()).padding(.horizontal, 18)
                    Button("Start focus", systemImage: "play.fill") {
                        timer.start(workspace)
                        if workspace.reminders.status == .notDetermined {
                            Task { await workspace.reminders.authorize() }
                        }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }
                if workspace.reminders.status == .denied { PermissionLink("Notifications") }
                Text("Focus time is saved automatically, even when you leave the app.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding(30)
        }
        .navigationTitle("Focus timer").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
        .onAppear {
            guard data.running == nil, timer.selection == nil, let preferred else { return }
            timer.selection = data.ordered.first { $0.id == preferred.id } ?? preferred
            timer.minutes = min(180, max(5, preferred.minutes))
        }
    }
}

struct PermissionLink: View {
    let permission: String
    init(_ permission: String) { self.permission = permission }
    var body: some View {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            Link("\(permission) unavailable. Open Settings", destination: url).font(.footnote)
        }
    }
}

struct IntegrationsView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    var showsDone = false
    /// Plan asks only for calendars. Apple Health stays in Settings.
    var showsHealth = true
    @State private var confirmHealth = false
    @State private var confirmCalendar = false
    @State private var calendarChecked: Date?
    @State private var healthChecked: Date?

    private func statusRow(_ title: String, icon: String, status: String, id: String,
                           sample: Bool, busy: Bool, last: Date?, checked: Date?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(Color.command).frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(status).font(.subheadline).accessibilityIdentifier(id)
                if sample { Text("Sample data").font(.caption.weight(.medium)).foregroundStyle(Color.command) }
                if let last {
                    let time = last.formatted(date: Calendar.current.isDateInToday(last) ? .omitted : .abbreviated, time: .shortened)
                    Text(checked == last ? "Refreshed at \(time)" : "Last checked \(time)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if busy { ProgressView() }
        }.padding(.vertical, 4)
    }

    var body: some View {
        Form {
            calendarSection
            if showsHealth { healthSection }
        }
        .navigationTitle(showsHealth ? "Integrations" : "Apple Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if showsDone { Button("Done") { dismiss() } } }
    }

    private var calendarSection: some View {
        let calendar = workspace.calendar
        return Section {
            statusRow("Apple Calendar", icon: "calendar", status: calendar.status, id: "calendarStatus",
                      sample: calendar.usingSample, busy: calendar.connecting, last: calendar.lastRefresh, checked: calendarChecked)
            if calendar.denied {
                PermissionLink("Calendar access")
            } else if !calendar.enabled {
                if let issue = calendar.problem { Text(issue).font(.footnote) }
                Button("Connect Apple Calendar", systemImage: "calendar.badge.plus") {
                    Task { await calendar.connect() }
                }.disabled(calendar.connecting).accessibilityIdentifier("calendarConnect")
            } else {
                Button("Refresh calendars", systemImage: "arrow.clockwise") {
                    calendar.refresh()
                    calendarChecked = calendar.lastRefresh
                }.accessibilityIdentifier("calendarRefresh")
                if calendar.visibleCount == 0 && !calendar.calendars.isEmpty {
                    Text("Turn on a calendar below to see its events in Today and Plan.").font(.footnote)
                }
                ForEach(calendar.calendars) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: included(item.id)) {
                            HStack(spacing: 8) {
                                Circle().fill(Color(hex: item.colorHex) ?? .command).frame(width: 10, height: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                    Text(item.writable ? item.source : "\(item.source) · read only")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("calendar.\(item.id)")
                        if calendar.isIncluded(item.id) {
                            Toggle("Show titles as Busy", isOn: busy(item.id))
                                .accessibilityIdentifier("busy.\(item.id)")
                        }
                    }
                }
            }
            if calendar.enabled {
                Button("Disconnect Apple Calendar", role: .destructive) { confirmCalendar = true }
                    .accessibilityIdentifier("calendarDisconnect")
                    .confirmationDialog("Disconnect Apple Calendar?", isPresented: $confirmCalendar, titleVisibility: .visible) {
                        Button("Disconnect", role: .destructive) { calendar.disconnect(); calendarChecked = nil }
                    } message: { Text("Events will disappear from Limiqo. Your calendars and local blocks stay intact.") }
            }
        } footer: {
            Text("Busy hides event titles and keeps time reserved. Limiqo asks before changing a calendar.")
        }
    }

    private var healthSection: some View {
        let health = workspace.health
        return Section {
            statusRow("Apple Health", icon: "heart.fill", status: health.status, id: "healthStatus",
                      sample: health.usingSample, busy: health.connecting || health.refreshing,
                      last: health.lastSuccess, checked: healthChecked)
            if let issue = health.problem { Text(issue).font(.footnote) }
            if health.enabled {
                if health.reading.incomplete || health.reading.workoutReadFailed {
                    Text("Some readings could not load. Unlock your iPhone and try again.").font(.footnote)
                } else if health.reading.lines.isEmpty && health.reading.workouts.isEmpty && !health.refreshing {
                    Text("Check shared categories in the Health app. Missing readings stay blank.").font(.footnote)
                }
                Button("Refresh Health", systemImage: "arrow.clockwise") {
                    Task {
                        await health.refresh()
                        healthChecked = health.reading.refreshed
                    }
                }.disabled(health.refreshing || health.connecting).accessibilityIdentifier("healthRefresh")
                Button("Stop using Apple Health", role: .destructive) { confirmHealth = true }
                    .accessibilityIdentifier("healthDisconnect")
                    .confirmationDialog("Stop using Apple Health?", isPresented: $confirmHealth, titleVisibility: .visible) {
                        Button("Disconnect", role: .destructive) { health.disconnect(); healthChecked = nil }
                    } message: { Text("This clears imported readings from Limiqo. Manage sharing separately in Apple Health.") }
            } else if health.access != .unsupported {
                Button("Connect Apple Health", systemImage: "heart") { Task { await health.connect() } }
                    .disabled(health.connecting).accessibilityIdentifier("healthConnect")
            }
            ForEach(health.reading.lines) { line in
                LabeledContent(line.name, value: line.value)
                    .accessibilityIdentifier("health.\(line.id)")
            }
        } footer: {
            Text("Read only. Choose what to share in Apple Health.")
            Text(HealthAccess.backgroundNote)
        }
    }

    private func included(_ id: String) -> Binding<Bool> {
        Binding(get: { workspace.calendar.isIncluded(id) },
                set: { workspace.calendar.setIncluded(id, $0) })
    }

    private func busy(_ id: String) -> Binding<Bool> {
        Binding(get: { IntegrationPrefs.busyIDs().contains(id) }, set: { workspace.calendar.setBusy(id, $0) })
    }
}

struct SettingsView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    @AppStorage("focusTarget") private var target = 120
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("appearance") private var appearance = 0
    @State private var confirmExamples = false
    @State private var importing = false
    @State private var pendingImport: URL?
    @State private var confirmImport = false
    @State private var exportFile: ExportFile?
    var body: some View {
        Form {
            Section("Profile") {
                TextField("Display name", text: $displayName)
            }
            Section("Daily focus goal") {
                Stepper(Metrics.duration(target), value: $target, in: 15...720, step: 15)
            }
            Section {
                NavigationLink("Availability") { AvailabilityEditor() }
            } footer: {
                Text("Open time comes from your windows, rest days, protected time, and what is already scheduled.")
            }
            Section {
                NavigationLink("Life areas") { LifeAreasView() }
                    .accessibilityIdentifier("lifeAreas")
            } footer: {
                Text("Areas organize projects. Open a project to change its status, tasks, and notes.")
            }
            Section {
                NavigationLink { IntegrationsView() } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Integrations")
                        Text("Calendar · \(workspace.calendar.status)\nHealth · \(workspace.health.status)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                    .accessibilityIdentifier("integrations")
            } footer: {
                Text("Calendar and Apple Health stay on this iPhone. Limiqo asks before it changes a calendar.")
            }
            Section("Notifications") {
                switch workspace.reminders.status {
                case .notDetermined:
                    Button("Enable notifications") { Task { await workspace.reminders.authorize() } }
                case .denied, .ephemeral:
                    PermissionLink("Notifications")
                default: Label(workspace.reminders.status == .authorized || workspace.reminders.status == .provisional ? "Notifications enabled" : "Notifications unavailable", systemImage: "bell.badge")
                }
                if let error = workspace.reminders.problem { Text(error).foregroundStyle(.secondary) }
                if data.alerts.count > 64 { Text("Only the next 64 alerts can be scheduled at once.").font(.footnote) }
            }
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    Text("System").tag(0)
                    Text("Light").tag(1)
                    Text("Dark").tag(2)
                }
            }
            Section {
                Button("Load demonstration data") { confirmExamples = true }
                    .accessibilityIdentifier("loadExamples")
                    .disabled(data.hasSamples)
                if data.hasSamples {
                    DeleteAction(title: "Remove demonstration data", detail: "Removes example tasks, projects, goals, and blocks. Your own records and areas stay.") {
                        workspace.removeExamples(data)
                    }
                }
            } footer: {
                Text("Demonstration records are marked separately from anything you create.")
            }
            Section {
                Button("Export") { export() }.accessibilityIdentifier("exportData")
                Button("Import") { importing = true }.accessibilityIdentifier("importData")
            } header: { Text("On this device") } footer: {
                Text("Import adds a copy after you confirm. It does not delete what is already here.")
            }
            Section("About") {
                Image("LimiqoHorizontal").resizable().scaledToFit()
                    .frame(maxWidth: 154).padding(.vertical, 8)
                    .accessibilityLabel("Limiqo")
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                Text("Limiqo stores your workspace on this iPhone and works offline.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
        .alert("Load demonstration data?", isPresented: $confirmExamples) {
            Button("Load") {
                do {
                    try FirstRun.loadExamples(workspace.context)
                    workspace.save()
                } catch { workspace.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Example tasks and projects are added. Your areas and your own records stay.") }
        .alert("Add imported records?", isPresented: $confirmImport) {
            Button("Add") { applyImport() }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: { Text("This adds a copy of the file. Nothing already on this iPhone is deleted.") }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case let .success(url):
                pendingImport = url
                confirmImport = true
            case let .failure(error):
                workspace.error = error.localizedDescription
            }
        }
        .sheet(item: $exportFile) { file in ShareSheet(url: file.url) }
    }

    private func export() {
        do {
            let file = try workspace.exportData(data)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Limiqo.json")
            try file.write(to: url, options: .atomic)
            exportFile = ExportFile(url: url)
        } catch {
            workspace.error = error.localizedDescription
        }
    }

    private func applyImport() {
        guard let url = pendingImport else { return }
        defer { pendingImport = nil }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { workspace.error = "Couldn’t read that file."; return }
        do { try workspace.importData(data) } catch { workspace.error = error.localizedDescription }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct ExportFile: Identifiable {
    let id = UUID()
    let url: URL
}

private final class AvailabilityBox {
    var plan: AvailabilityPlan
    init(_ plan: AvailabilityPlan) { self.plan = plan }
}

struct AvailabilityEditor: View {
    @Environment(Workspace.self) private var workspace
    @State private var plan = AvailabilityStore.current
    @State private var box = AvailabilityBox(AvailabilityStore.current)
    @State private var overrideDay = Date.now.day
    private let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    var body: some View {
        Form {
            Section("Rest days") {
                ForEach(0..<7, id: \.self) { bit in
                    Toggle(names[bit], isOn: Binding(get: { plan.restDays & (1 << bit) != 0 }, set: { on in
                        var updated = plan
                        if on { updated.restDays |= 1 << bit } else { updated.restDays &= ~(1 << bit) }
                        plan = updated
                    }))
                    .accessibilityIdentifier("rest\(names[bit])")
                }
            }
            Section {
                ForEach($plan.windows) { $window in
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Day", selection: $window.weekday) {
                            ForEach(0..<7, id: \.self) { Text(names[$0]).tag($0) }
                        }
                        Picker("Kind", selection: $window.kind) {
                            ForEach(AvailabilityKind.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        Stepper("Starts \(Self.clock(window.start))", value: $window.start, in: 0...(23 * 60), step: 30)
                        Stepper("Ends \(Self.clock(window.end))", value: $window.end, in: 0...(23 * 60 + 30), step: 30)
                    }
                }
                .onDelete { plan.windows.remove(atOffsets: $0) }
                Button("Add window") {
                    plan.windows.append(AvailabilityWindow(weekday: 0, start: 8 * 60, end: 12 * 60, kind: .professional))
                }
            } header: { Text("Weekly windows") } footer: {
                Text("An end time before the start continues past midnight. Overlapping windows are counted once. Protected windows are not available.")
            }
            Section {
                DatePicker("Day", selection: $overrideDay, displayedComponents: .date)
                Button("Mark this day as rest") {
                    plan.overrides.removeAll { Calendar.current.isDate($0.day, inSameDayAs: overrideDay) }
                    plan.overrides.append(DayOverride(day: overrideDay.day, closed: true))
                }
                Button("Use the weekly schedule") {
                    plan.overrides.removeAll { Calendar.current.isDate($0.day, inSameDayAs: overrideDay) }
                }
                ForEach(plan.overrides) { item in
                    Text(item.closed ? "\(item.day.formatted(date: .abbreviated, time: .omitted)) · Rest" : item.day.formatted(date: .abbreviated, time: .omitted))
                }
                .onDelete { plan.overrides.remove(atOffsets: $0) }
            } header: { Text("Date overrides") }
        }
        .navigationTitle("Availability")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: plan) { box.plan = plan }
        .toolbar {
            Button("Save") {
                AvailabilityStore.save(box.plan)
                workspace.now = .now
            }.accessibilityIdentifier("saveAvailability")
        }
    }

    private static func clock(_ minutes: Int) -> String {
        String(format: "%d:%02d", (minutes / 60) % 24, minutes % 60)
    }
}

struct OnboardingView: View {
    @Environment(Workspace.self) private var workspace
    @State private var step = 0
    @State private var selected: Set<String> = ["Career", "Health", "Personal"]
    @State private var custom = ""
    @State private var added: [String] = []
    @State private var roles: [String: WorkRole] = ["Career": .strategic, "Personal": .hobby]
    @State private var workStart = 8
    @State private var workEnd = 18
    @State private var protectStart = 21
    @State private var protectEnd = 22
    @State private var evening = false
    @Environment(\.usesVerticalToolbar) private var duo
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    @State private var displayName = ""
    @State private var days = Set(0..<5)
    @State private var expanded = false
    @State private var adding = false
    @FocusState private var typing: Bool

    private let featured = ["Career", "Health", "Personal", "Business"]
    private let weekdays = ["Mon","Tue","Wed","Thu","Fri","Sat","Sun"]
    private var names: [String] { featured + FirstRun.defaults.map(\.0).filter { !featured.contains($0) } + added }
    private var chosen: [String] { names.filter(selected.contains) }
    private var count: String { "\(chosen.count) \(chosen.count == 1 ? "area" : "areas")" }
    private var valid: Bool { !days.isEmpty && workStart < workEnd && protectStart < protectEnd }
    private var schedule: String {
        let when = days == Set(0..<5) ? "Weekdays" : days.sorted().map { weekdays[$0] }.joined(separator: ", ")
        return valid ? "\(when), \(clock(workStart)) – \(clock(workEnd))" : "Check your hours"
    }
    private var connections: String {
        var list: [String] = []
        if workspace.calendar.enabled && !workspace.calendar.denied { list.append("Calendar") }
        if workspace.health.enabled { list.append("Health requested") }
        if workspace.reminders.status == .authorized { list.append("Notifications") }
        return list.isEmpty ? "No connections enabled" : list.joined(separator: ", ")
    }
    private var action: String {
        switch step {
        case 0: "Get started"
        case 2: "Continue with \(count)"
        case 4 where connections == "No connections enabled": "Continue without connecting"
        case 5: "Open Limiqo"
        default: "Continue"
        }
    }

    var body: some View {
        GeometryReader { geo in
            let split = duo && geo.size.width >= 760 && !size.isAccessibilitySize
            VStack(spacing: 0) {
                navigation
                HStack(spacing: 0) {
                    if split {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 50) {
                                intro
                                if step == 2 { summary("Your workspace", chosen.joined(separator: " · ")) }
                                if step == 3 { summary("Your week", schedule) }
                                if step == 4 { summary("Your privacy", connections) }
                            }.padding(26).frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - 80), alignment: .leading)
                        }
                        Divider().padding(.vertical, 24)
                    }
                    VStack(spacing: 0) {
                        GeometryReader { space in
                            ScrollView {
                                VStack(alignment: .leading, spacing: 24) {
                                    if !split { intro }
                                    controls(split)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 16)
                                .frame(minHeight: space.size.height, alignment: split || step == 0 ? .center : .top)
                            }.scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize)
                        }
                        if !typing || geo.size.height > 330 { actions }
                    }.padding(.horizontal, 24).frame(maxWidth: 475)
                }.id(step)
            }.frame(maxWidth: .infinity)
        }
        .background((scheme == .dark ? Color(white: 0.055) : Color(red: 0.988, green: 0.98, blue: 0.969)).ignoresSafeArea())
        .alert("Custom area", isPresented: $adding) {
            TextField("Area name", text: $custom)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                added.append(custom.trimmed)
                selected.insert(custom.trimmed)
                expanded = true
            }.disabled(custom.trimmed.isEmpty || names.contains { $0.localizedCaseInsensitiveCompare(custom.trimmed) == .orderedSame })
        }
    }

    private var navigation: some View {
        HStack {
            if step > 0 {
                Button { typing = false; step -= 1 } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }.foregroundStyle(.primary).accessibilityLabel("Back")
            }
            Spacer()
            if step < 5 {
                Button("Skip") { finish(names: FirstRun.defaults.map(\.0), examples: false, skipping: true) }
                    .frame(minHeight: 44).accessibilityIdentifier("onboardingSkip")
            }
        }.padding(.leading, 10).padding(.trailing, 24)
        .overlay {
            if (1...4).contains(step) && !size.isAccessibilitySize {
                HStack(spacing: 6) {
                    ForEach(1...4, id: \.self) { i in
                        Capsule().fill(i <= step ? Color.command : Color.secondary.opacity(0.22))
                            .frame(width: 23, height: 5)
                    }
                }.accessibilityElement().accessibilityLabel("Step \(step) of 4")
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 6) {
            if step == 5 {
                Button("Try with sample data") { finish(names: chosen, examples: true) }
                    .frame(minHeight: 44).accessibilityIdentifier("onboardingExamples")
            }
            Button {
                typing = false
                if step == 5 { finish(names: chosen, examples: false) }
                else { step += 1 }
            } label: {
                Text(action).font(.headline).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    .background(Color.command, in: Capsule())
            }.buttonStyle(.plain).disabled(step == 3 && !valid)
                .opacity(step == 3 && !valid ? 0.45 : 1)
                .accessibilityIdentifier(step == 0 ? "onboardingStart" : step == 5 ? "onboardingEmpty" : "onboardingNext")
        }.padding(.top, 8).padding(.bottom, typing ? 6 : 20)
    }

    @ViewBuilder private var intro: some View {
        if step == 0 {
            VStack(spacing: 38) {
                Image("LimiqoStacked").resizable().scaledToFit().frame(maxWidth: 190).accessibilityLabel("Limiqo")
                Text("Less noise.\nMore done.").font(.largeTitle).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity)
        } else if step == 5 {
            VStack(spacing: 16) {
                Image(systemName: "checkmark").font(.largeTitle).foregroundStyle(Color.command)
                    .frame(width: 72, height: 72).background(Color.command.opacity(0.1), in: Circle())
                Text(displayName.trimmed.isEmpty ? "All set." : "All set, \(displayName.trimmed).")
                    .font(.largeTitle.weight(.medium)).accessibilityAddTraits(.isHeader)
                Text("Your workspace is ready.").foregroundStyle(.secondary)
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 14)
        } else {
            let labels = ["Personalize", "Workspace", "Availability", "Connections"]
            let headings = ["What should we\ncall you?", "Your areas", "Your usual hours", "Connect your apps"]
            let descriptions = ["Your first name is enough.", "Pick an area, then set its priority.", "When should Limiqo suggest time for your tasks?", "Choose what to share. You can change this later in Settings."]
            VStack(alignment: .leading, spacing: 12) {
                Text("0\(step)   /   \(labels[step - 1].uppercased())")
                    .font(.caption.bold()).tracking(1.2).foregroundStyle(Color.command)
                Text(headings[step - 1]).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(descriptions[step - 1]).foregroundStyle(Color.commandSecondary)
            }.padding(.top, duo ? 0 : 16)
        }
    }

    @ViewBuilder private func controls(_ split: Bool) -> some View {
        switch step {
        case 0:
            if split {
                info("plus", "Capture an idea", "Save it for later in your inbox.")
                info("calendar", "Make time for it", "Find a place in your schedule.")
                info("checkmark", "Review your week", "See what you finished.")
            }
        case 1:
            VStack(alignment: .leading, spacing: 10) {
                Text("First name · Optional").font(.subheadline).foregroundStyle(.secondary)
                TextField("Your name", text: $displayName).textContentType(.givenName)
                    .focused($typing).submitLabel(.done).onSubmit { typing = false }
                    .padding().background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.command.opacity(typing ? 1 : 0.3)))
                    .accessibilityIdentifier("onboardingName")
            }
            summary("Today", displayName.trimmed.isEmpty ? "Good morning" : "Good morning, \(displayName.trimmed)")
        case 2: areaList
        case 3: hours
        case 4: permissions
        default:
            Label("\(count) selected", systemImage: "briefcase")
            Divider()
            Label(schedule, systemImage: "calendar")
            Divider()
            Label(connections, systemImage: "lock")
        }
    }

    private func summary(_ label: String, _ heading: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label.uppercased()).font(.caption.bold()).tracking(1).foregroundStyle(Color.command)
            Text(heading).font(.title2.weight(.medium))
            if step == 1 { Text("What would you like to focus on?").font(.subheadline).foregroundStyle(.secondary) }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
    }

    private func tile(_ symbol: String) -> some View {
        Image(systemName: symbol).foregroundStyle(Color.command)
            .frame(width: 42, height: 42).background(Color.command.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
    }

    private func info(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            tile(symbol)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var areaList: some View {
        VStack(spacing: 6) {
            ForEach(expanded ? names : featured, id: \.self) { area in
                let picked = selected.contains(area)
                HStack {
                    Button { toggle(area) } label: {
                        tile(FirstRun.symbol(for: area).0)
                    }.accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Button(area) { toggle(area) }.font(.headline).foregroundStyle(.primary)
                        if picked {
                            Menu {
                                ForEach(WorkRole.allCases, id: \.self) { role in
                                    Button(role.name) { roles[area] = role }
                                }
                            } label: {
                                Label((roles[area] ?? .ongoing).name, systemImage: "chevron.down")
                                    .font(.subheadline).foregroundStyle(Color.commandSecondary)
                            }.accessibilityHint("Change priority for \(area)")
                        }
                    }
                    Spacer()
                    Button { toggle(area) } label: {
                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(picked ? Color.command : Color.secondary)
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(area).accessibilityValue(picked ? "Selected" : "Not selected")
                }.frame(minHeight: 54)
                Divider()
            }
            AdaptiveHeader {
                Button(expanded ? "Show fewer" : "View all areas") { expanded.toggle() }
            } action: {
                Button("+ Custom area") { custom = ""; adding = true }
            }.frame(minHeight: 44)
        }
    }

    private func toggle(_ area: String) {
        if !selected.insert(area).inserted { selected.remove(area) }
    }

    private func clock(_ hour: Int) -> String {
        if hour == 24 { return "Midnight" }
        return Date.now.at(hour).formatted(.dateTime.hour().minute())
    }

    private func hourPicker(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        Menu {
            Picker(title, selection: value) {
                ForEach(range, id: \.self) { Text(clock($0)).tag($0) }
            }
        } label: {
            Text(clock(value.wrappedValue)).monospacedDigit().fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 8)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
        }.accessibilityLabel(title).accessibilityValue(clock(value.wrappedValue))
    }

    private var hours: some View {
        VStack(spacing: 12) {
            let columns = size.isAccessibilitySize ? 3 : 7
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: columns)) {
                ForEach(0..<7, id: \.self) { day in
                    let picked = days.contains(day)
                    Button {
                        if !days.insert(day).inserted { days.remove(day) }
                    } label: {
                        Text(String(weekdays[day].prefix(1))).font(.body.weight(.medium))
                            .frame(minWidth: 38, minHeight: 38)
                            .foregroundStyle(picked ? (scheme == .dark ? Color.black : Color.white) : Color.primary)
                            .background(picked ? Color.command : Color.secondary.opacity(0.1), in: Circle())
                            .frame(minHeight: 44)
                    }.accessibilityLabel(weekdays[day]).accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            LabeledContent("Start") { hourPicker("Start", $workStart, 0...23) }
            Divider()
            LabeledContent("Finish") { hourPicker("Finish", $workEnd, 1...24) }
            Divider()
            AdaptiveHeader { Text("Protected time") } action: {
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 4))
                layout {
                    hourPicker("Protected from", $protectStart, 0...23)
                    Text("–")
                    hourPicker("Protected until", $protectEnd, 1...24)
                }
            }
            Divider()
            Toggle("Evening hours, 7–9 PM", isOn: $evening)
            if !valid {
                Text(days.isEmpty ? "Choose at least one day." : "Finish times must follow start times.")
                    .foregroundStyle(Color.command).font(.subheadline)
            }
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 20) {
            AdaptiveHeader {
                info("calendar", "Calendar", "See busy times")
            } action: {
                if workspace.calendar.denied { PermissionLink("Calendar") }
                else if workspace.calendar.connecting { ProgressView() }
                else if workspace.calendar.enabled { Text("Connected") }
                else { Button("Connect") { Task { await workspace.calendar.connect() } }.accessibilityLabel("Connect Calendar") }
            }
            Divider()
            AdaptiveHeader {
                info("heart", "Apple Health", "Read workouts")
            } action: {
                if workspace.health.access == .unsupported { Text("Unavailable").font(.subheadline) }
                else if workspace.health.connecting { ProgressView() }
                else if workspace.health.enabled { Text(workspace.health.status).font(.subheadline) }
                else { Button("Connect") { Task { await workspace.health.connect() } }.accessibilityLabel("Connect Health") }
            }
            Divider()
            AdaptiveHeader {
                info("bell", "Notifications", "Get reminders")
            } action: {
                switch workspace.reminders.status {
                case .notDetermined:
                    Button("Connect") { Task { await workspace.reminders.authorize() } }.accessibilityLabel("Connect notifications")
                case .denied: PermissionLink("Notifications")
                default: Text("Enabled")
                }
            }
            Text("All connections are optional.").font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.top)
        }.buttonStyle(.bordered).buttonBorderShape(.capsule)
    }

    private func finish(names: [String], examples: Bool, skipping: Bool = false) {
        guard !AppLaunch.onboardingComplete else { return }
        let context = workspace.context
        var areas: [LifeArea] = []
        for (index, name) in names.enumerated() {
            let symbol = FirstRun.symbol(for: name)
            let area = LifeArea(name, symbol.0, symbol.1 % 8, position: index)
            area.role = skipping ? .ongoing : roles[name] ?? .ongoing
            context.insert(area)
            areas.append(area)
        }
        if examples {
            if areas.isEmpty {
                do { try FirstRun.prepare(context, examples: true) }
                catch { context.rollback(); workspace.error = error.localizedDescription; return }
            } else {
                FirstRun.seed(context, areas, .now)
            }
        }
        var windows: [AvailabilityWindow] = []
        guard workspace.save() else { return }
        if !skipping && !examples { UserDefaults.standard.set(0, forKey: FirstStep.key) }
        AppLaunch.onboardingComplete = true
        workspace.now = .now
        guard !skipping else { return }
        UserDefaults.standard.set(displayName.trimmed, forKey: "displayName")
        if workEnd > workStart {
            for day in days {
                windows.append(AvailabilityWindow(weekday: day, start: workStart * 60, end: workEnd * 60))
                if protectEnd > protectStart {
                    windows.append(AvailabilityWindow(weekday: day, start: protectStart * 60, end: protectEnd * 60, kind: .protected))
                }
                if evening {
                    windows.append(AvailabilityWindow(weekday: day, start: 19 * 60, end: 21 * 60, kind: .personal))
                }
            }
        }
        let rest = (0..<7).filter { !days.contains($0) }.reduce(0) { $0 | (1 << $1) }
        AvailabilityStore.save(AvailabilityPlan(windows: windows, restDays: rest))
    }
}
