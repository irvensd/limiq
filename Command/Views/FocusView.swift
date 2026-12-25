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
            if calendar.usingSample {
                Text("Sample calendars for this test. They are not from Apple Calendar.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if calendar.denied && !calendar.usingSample {
                PermissionLink("Calendar access")
            } else {
                CalendarControl()
            }
            if calendar.enabled, let last = calendar.lastRefresh {
                LabeledContent("Last refresh", value: last.formatted(date: .omitted, time: .shortened))
            }
            if calendar.enabled && !calendar.denied {
                if calendar.calendars.isEmpty {
                    Text("No calendars are available.").foregroundStyle(.secondary)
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
        } header: {
            if showsHealth { Text("Apple Calendar") }
        } footer: {
            Text("Limiquo can show calendars on this iPhone, including iCloud, Google, and Exchange. It asks before it adds or changes an event. Busy calendars keep their time and hide the title.")
        }
    }

    private var healthSection: some View {
        let health = workspace.health
        return Section {
            Text(health.usingSample ? "This is sample data for a test. It is not a reading from Apple Health." : health.access.detail)
                .font(.footnote)
                .accessibilityIdentifier("healthStatus")
            if health.access != .unsupported && !health.usingSample {
                if health.enabled {
                    Button("Refresh") { Task { await health.refresh() } }
                    Button("Stop using Apple Health") { health.disconnect() }
                } else {
                    Button("Connect Apple Health") { Task { await health.connect() } }
                        .accessibilityIdentifier("healthConnect")
                }
            }
            if let problem = health.problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
            if let last = health.reading.refreshed {
                LabeledContent("Last refresh", value: last.formatted(date: .omitted, time: .shortened))
            }
            ForEach(health.reading.lines) { line in
                LabeledContent(line.name, value: line.value)
                    .accessibilityIdentifier("health.\(line.id)")
            }
            if health.enabled && !health.usingSample && health.reading.lines.isEmpty && health.reading.workouts.isEmpty {
                Text("No readings yet. Missing data stays blank.").foregroundStyle(.secondary)
            }
        } header: { Text("Apple Health") } footer: {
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

struct CalendarControl: View {
    @Environment(Workspace.self) private var workspace
    var body: some View {
        let calendar = workspace.calendar
        if calendar.denied {
            PermissionLink("Calendar access")
        } else if calendar.enabled {
            Button("Disconnect Apple Calendar", systemImage: "calendar.badge.minus") {
                calendar.enabled = false
                calendar.refresh()
            }
        } else {
            Button("Connect Apple Calendar", systemImage: "calendar.badge.plus") {
                Task { await calendar.connect() }
            }.accessibilityIdentifier("calendarConnect")
        }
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
                NavigationLink("Integrations") { IntegrationsView() }
                    .accessibilityIdentifier("integrations")
            } footer: {
                Text("Calendar and Apple Health stay on this iPhone. Limiquo asks before it changes a calendar.")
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
                Image("LimiquoHorizontal").resizable().scaledToFit()
                    .frame(maxWidth: 154).padding(.vertical, 8)
                    .accessibilityLabel("Limiquo")
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                Text("Limiquo stores your workspace on this iPhone and works offline.")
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
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Limiquo.json")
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
    @State private var selected: Set<String> = Set(FirstRun.defaults.map(\.0))
    @State private var custom = ""
    @State private var added: [String] = []
    @State private var roles: [String: WorkRole] = [:]
    @State private var workStart = 8
    @State private var workEnd = 18
    @State private var protectStart = 21
    @State private var protectEnd = 22
    @State private var evening = false
    @State private var restWeekends = true
    @AppStorage("displayName") private var displayName = ""

    @State private var welcoming = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            Group {
                if welcoming {
                    welcome
                } else {
                    Form {
                        switch step {
                        case 0: areasStep
                        case 1: roleStep
                        case 2: availabilityStep
                        default: permissionStep
                        }
                    }
                    .navigationTitle(titles[step])
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") { finish(names: FirstRun.defaults.map(\.0), examples: false) }
                        .accessibilityIdentifier("onboardingSkip")
                }
                if !welcoming && step < 3 {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Next") { step += 1 }.accessibilityIdentifier("onboardingNext")
                    }
                }
            }
        }
    }

    private var welcome: some View {
        GeometryReader { bounds in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)
                    Image("LimiquoStacked").resizable().scaledToFit()
                        .frame(width: min(204, bounds.size.width * 0.47))
                        .accessibilityLabel("Limiquo")
                    Text("Less noise.\nMore done.")
                        .font(.largeTitle.weight(.regular))
                        .multilineTextAlignment(.center)
                        .padding(.top, 38)
                    Spacer(minLength: 48)
                    Button {
                        welcoming = false
                    } label: {
                        Text("Get started").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                            .background(Color.command, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("onboardingStart")
                    .frame(maxWidth: 410)
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, 26)
                .frame(maxWidth: .infinity, minHeight: bounds.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background((scheme == .dark ? Color(white: 0.045) :
            Color(red: 0.985, green: 0.974, blue: 0.956)).ignoresSafeArea())
    }

    private var titles: [String] { ["Your areas", "What matters", "Your time", "Permissions"] }
    private var names: [String] { FirstRun.defaults.map(\.0) + added }

    private var areasStep: some View {
        Section {
            TextField("Your name", text: $displayName)
            ForEach(names, id: \.self) { name in
                Toggle(name, isOn: Binding(get: { selected.contains(name) }, set: { on in
                    if on { selected.insert(name) } else { selected.remove(name) }
                }))
            }
            HStack {
                TextField("Add an area", text: $custom)
                Button("Add") {
                    let name = custom.trimmed
                    guard !name.isEmpty, !names.contains(name) else { return }
                    added.append(name)
                    selected.insert(name)
                    custom = ""
                }.disabled(custom.trimmed.isEmpty)
            }
        } header: { Text("Step 1 of 4") } footer: {
            Text("Choose the parts of life you want to organize. You can change them later in Settings.")
        }
    }

    private var roleStep: some View {
        Section {
            let chosen = names.filter { selected.contains($0) }
            if chosen.isEmpty { Text("No areas selected. You can still start with an empty workspace.").foregroundStyle(.secondary) }
            ForEach(chosen, id: \.self) { name in
                Picker(name, selection: Binding(get: { roles[name] ?? .ongoing }, set: { roles[name] = $0 })) {
                    ForEach(WorkRole.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
        } header: { Text("Step 2 of 4") } footer: {
            Text("Strategic priority influences suggestions. It does not outrank a critical or overdue commitment.")
        }
    }

    private var availabilityStep: some View {
        Section {
            Stepper("Available from \(workStart):00", value: $workStart, in: 0...23)
            Stepper("Until \(workEnd):00", value: $workEnd, in: 1...23)
            Toggle("Evening window, 7–9 PM", isOn: $evening)
            Stepper("Protected from \(protectStart):00", value: $protectStart, in: 0...23)
            Stepper("Protected until \(protectEnd):00", value: $protectEnd, in: 0...23)
            Toggle("Weekends are rest days", isOn: $restWeekends)
        } header: { Text("Step 3 of 4") } footer: {
            Text("Weekday windows repeat every week. You can add more days, overnight hours, and exceptions in Settings.")
        }
    }

    private var permissionStep: some View {
        Section {
            CalendarControl()
            switch workspace.reminders.status {
            case .notDetermined:
                Button("Enable notifications") { Task { await workspace.reminders.authorize() } }
            case .denied: PermissionLink("Notifications")
            default: Label("Notifications ready", systemImage: "bell.badge")
            }
            Button("Start with an empty workspace") { finish(names: names.filter { selected.contains($0) }, examples: false) }
                .accessibilityIdentifier("onboardingEmpty")
            Button("Start with demonstration data") { finish(names: names.filter { selected.contains($0) }, examples: true) }
                .accessibilityIdentifier("onboardingExamples")
        } header: { Text("Step 4 of 4") } footer: {
            Text("Calendar and notifications are optional. Limiquo works without them. It asks before changing a calendar.")
        }
    }

    private func finish(names: [String], examples: Bool) {
        guard !AppLaunch.onboardingComplete else { return }
        AppLaunch.onboardingComplete = true
        let context = workspace.context
        var areas: [LifeArea] = []
        for (index, name) in names.enumerated() {
            let symbol = FirstRun.symbol(for: name)
            let area = LifeArea(name, symbol.0, symbol.1 % 8, position: index)
            area.role = roles[name] ?? .ongoing
            context.insert(area)
            areas.append(area)
        }
        if examples {
            if areas.isEmpty {
                try? FirstRun.prepare(context, examples: true)
            } else {
                FirstRun.seed(context, areas, .now)
            }
        }
        var windows: [AvailabilityWindow] = []
        let days = restWeekends ? Array(0..<5) : Array(0..<7)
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
        AvailabilityStore.save(AvailabilityPlan(windows: windows, restDays: restWeekends ? (1 << 5) | (1 << 6) : 0))
        workspace.save()
    }
}
