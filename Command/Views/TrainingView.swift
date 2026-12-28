import SwiftUI
import Charts

struct SessionDraft: Codable, Identifiable, Equatable {
    struct Row: Codable, Identifiable, Equatable {
        var id = UUID()
        var weight = 0.0
        var reps = 8
        var done = false
    }
    struct Movement: Codable, Identifiable, Equatable {
        var id = UUID()
        var name: String
        var unit: LoadUnit
        var rows = [Row()]
    }
    static var key: String { "liveSession." + AppLaunch.storeName }
    var id = UUID()
    var title = "Freestyle"
    var program: UUID?
    var start = Date()
    var minutes = 45
    var past = false
    var movements: [Movement] = []
    var rest: Date?
    var paused: Date?
    var breakTime: TimeInterval = 0

    func elapsed(_ date: Date) -> TimeInterval {
        max(0, (paused ?? date).timeIntervalSince(start) - breakTime)
    }

    @MainActor func commit(_ workspace: Workspace, _ data: Records, capture: InboxItem? = nil) -> Bool {
        let end = past ? start.addingTimeInterval(Double(minutes * 60)) : start.addingTimeInterval(max(1, elapsed(.now)))
        guard !title.trimmed.isEmpty, (1...1440).contains(minutes), end > start, !past || end <= Date() else { return false }
        let session = WorkoutSession(title.trimmed, start: start, end: end, programID: program)
        let context = workspace.context
        if let capture { context.insert(capture) }
        let area = data.programs.first { $0.id == program }?.area ?? capture?.area
        let block = ScheduleBlock(session.title, start: start, end: end, area: area)
        session.blockID = block.id
        context.insert(session)
        context.insert(block)
        var exercises = data.exercises
        var best: [UUID: WorkoutSet] = [:]
        for movement in movements {
            let exercise = exercises.first { $0.unit == movement.unit && $0.name.localizedCaseInsensitiveCompare(movement.name) == .orderedSame } ?? Exercise(movement.name, unit: movement.unit)
            if exercise.modelContext == nil { context.insert(exercise); exercises.append(exercise) }
            for row in movement.rows {
                let set = WorkoutSet(sessionID: session.id, exerciseID: exercise.id, reps: max(0, row.reps))
                set.weight = max(0, row.weight)
                set.completed = row.done
                context.insert(set)
                guard row.done else { continue }
                let previous = best[exercise.id]
                if let previous, (previous.weight, previous.reps) >= (set.weight, set.reps) { continue }
                best[exercise.id] = set
            }
        }
        for set in best.values {
            if set.weight > 0 || exercises.first(where: { $0.id == set.exerciseID })?.unit == .bodyweight {
                TrainingPlan.noteRecord(set, among: data.marks, in: context)
            }
        }
        return workspace.save()
    }
}

struct SessionComposer: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SessionDraft.key) private var saved = Data()
    @State var draft: SessionDraft
    var fromCapture = false
    var area: LifeArea?
    var finished: () -> Void = {}
    @State private var adding = false
    @State private var name = ""
    @State private var unit = LoadUnit.pounds
    @State private var discard = false
    @State private var selected: UUID?
    @Environment(\.dynamicTypeSize) private var type
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let split = geo.size.width >= 760 && !type.isAccessibilitySize && !draft.movements.isEmpty
                HStack(spacing: 0) {
                    if split {
                        List {
                            Section("Workout") {
                                ForEach(draft.movements) { move in
                                    Button {
                                        selected = move.id
                                    } label: {
                                        VStack(alignment: .leading) {
                                            Text(move.name).font(.headline)
                                            Text("\(move.rows.filter(\.done).count) of \(move.rows.count) sets").font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    }.tint((selected ?? draft.movements.first?.id) == move.id ? Color.command : Color.primary)
                                }
                            }
                        }.padding(.trailing, 16).frame(width: max(0, geo.size.width * 0.35))
                        Divider()
                    }
                    Form {
                        if draft.past { pastFields } else { clock }
                        ForEach($draft.movements) { $move in
                            if !split || move.id == (selected ?? draft.movements.first?.id) {
                                movement($move)
                            }
                        }
                        Button("Add exercise", systemImage: "plus") { adding = true }.accessibilityIdentifier("addExercise")
                        if !draft.past { Button("Discard workout", role: .destructive) { discard = true } }
                    }.padding(.leading, split ? 18 : 0).scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle(draft.past ? "Log past workout" : draft.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if let end = draft.rest {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        if end > tick.date {
                            HStack(spacing: 20) {
                                Image(systemName: "timer").foregroundStyle(Color.command)
                                Text("Rest \(duration(end.timeIntervalSince(tick.date)))").monospacedDigit().font(.headline)
                                Spacer()
                                Button("+15s") { draft.rest = end.addingTimeInterval(15) }
                                Button("Skip") { draft.rest = nil }
                            }.padding().background(.regularMaterial)
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(draft.past ? "Cancel" : "Minimize") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.past ? "Save" : "Finish") {
                        let capture = fromCapture ? InboxItem(draft.title.trimmed, kind: .workout) : nil
                        capture?.area = area
                        if draft.commit(workspace, data, capture: capture) {
                            if !draft.past { saved = Data() }
                            finished()
                            dismiss()
                        }
                    }.disabled(draft.title.trimmed.isEmpty || future || !(1...1440).contains(draft.minutes)).accessibilityIdentifier("finishSession")
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { editing = false } }
            }
            .confirmationDialog("Discard this workout?", isPresented: $discard) {
                Button("Discard", role: .destructive) { saved = Data(); dismiss() }
            }
            .sheet(isPresented: $adding) { exercisePicker }
        }
        .onChange(of: draft, initial: true) {
            if !draft.past, let encoded = try? JSONEncoder().encode(draft) { saved = encoded }
        }
    }

    private var future: Bool { draft.past && draft.start.addingTimeInterval(Double(draft.minutes * 60)) > Date() }

    private var pastFields: some View {
        Section {
            TextField("Workout name", text: $draft.title).focused($editing)
            DatePicker("Start", selection: $draft.start, in: ...Date())
            Stepper(value: $draft.minutes, in: 1...1440) {
                HStack {
                    Text("Duration")
                    TextField("Minutes", value: $draft.minutes, format: .number)
                        .multilineTextAlignment(.trailing).keyboardType(.numberPad).focused($editing)
                    Text("min")
                }
            }
        } footer: {
            Text(future ? "Choose an end time in the past." : "Ends at \(draft.start.addingTimeInterval(Double(draft.minutes * 60)).formatted(date: .omitted, time: .shortened)). Saves to Training and Plan.")
        }
    }

    private func duration(_ t: Double) -> String { String(format: "%02d:%02d", Int(t)/60, Int(t)%60) }

    private var clock: some View {
        Section {
            HStack {
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    Text(duration(draft.elapsed(tick.date))).font(.largeTitle.weight(.medium)).monospacedDigit()
                }
                Spacer()
                Button(draft.paused == nil ? "Pause" : "Resume", systemImage: draft.paused == nil ? "pause.circle" : "play.circle") {
                    if let paused = draft.paused { draft.breakTime += Date().timeIntervalSince(paused); draft.paused = nil }
                    else { draft.paused = .now }
                }.buttonStyle(.borderless)
            }
            TextField("Workout name", text: $draft.title).focused($editing)
        }
    }

    private var exercisePicker: some View {
        NavigationStack {
            Form {
                TextField("Exercise name", text: $name).accessibilityIdentifier("exerciseName")
                Picker("Unit", selection: $unit) {
                    ForEach(LoadUnit.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Button("Add exercise") { add(name.trimmed, unit) }.disabled(name.trimmed.isEmpty).accessibilityIdentifier("confirmExercise")
                Section("Library") {
                    ForEach(data.exercises) { exercise in
                        Button("\(exercise.name) · \(exercise.unit.name)") { add(exercise.name, exercise.unit) }
                    }
                }
            }.navigationTitle("Add exercise")
            .toolbar { Button("Cancel") { adding = false } }
        }
    }

    private func add(_ name: String, _ unit: LoadUnit) {
        let move = SessionDraft.Movement(name: name, unit: unit, rows: [.init(done: draft.past)])
        draft.movements.append(move)
        selected = move.id
        self.name = ""
        adding = false
    }

    private func movement(_ binding: Binding<SessionDraft.Movement>) -> some View {
        let move = binding.wrappedValue
        let exercise = data.exercises.first { $0.name == move.name && $0.unit == move.unit }
        let prior = data.sets.filter { $0.exerciseID == exercise?.id && $0.completed }
        let last = data.workouts.lazy.compactMap { session in prior.first { $0.sessionID == session.id } }.first
        return Section {
            HStack {
                Text("Set").frame(width: 38)
                if move.unit != .bodyweight { Text(move.unit.name).frame(maxWidth: .infinity) }
                Text("Reps").frame(maxWidth: .infinity)
                Text("Done").frame(width: 50)
            }.font(.subheadline).foregroundStyle(.secondary)
            ForEach(binding.rows) { $row in
                let n = (move.rows.firstIndex { $0.id == row.id } ?? 0) + 1
                HStack {
                    Text("\(n)").frame(width: 38)
                    if move.unit != .bodyweight {
                        TextField(move.unit.name, value: $row.weight, format: .number).keyboardType(.decimalPad).focused($editing).accessibilityLabel("Set \(n) \(move.unit.name)")
                    }
                    TextField("Reps", value: $row.reps, format: .number).keyboardType(.numberPad).focused($editing).accessibilityLabel("Set \(n) reps")
                    Button {
                        editing = false
                        row.done.toggle()
                        if !draft.past { draft.rest = row.done ? Date().addingTimeInterval(90) : nil }
                    } label: {
                        Image(systemName: row.done ? "checkmark.circle.fill" : "circle").font(.title2)
                            .foregroundStyle(row.done ? Color.command : .secondary).frame(width: 50, height: 44)
                    }.buttonStyle(.borderless).accessibilityLabel("Set \(n) done").accessibilityValue(row.done ? "Yes":"No")
                }.multilineTextAlignment(.center).textFieldStyle(.roundedBorder)
            }.onDelete { binding.wrappedValue.rows.remove(atOffsets: $0) }
            Button("Add set", systemImage: "plus") {
                let previous = move.rows.last
                binding.wrappedValue.rows.append(.init(weight: previous?.weight ?? 0, reps: previous?.reps ?? 8, done: draft.past))
            }
        } header: {
            VStack(alignment: .leading) {
                Text(move.name).font(.title3.bold()).foregroundStyle(.primary)
                if let last { Text("Last time · \(last.weight.formatted()) \(move.unit.name) × \(last.reps)") }
            }.textCase(nil)
        }
    }
}

struct TrainingHome: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    @AppStorage(SessionDraft.key) private var saved = Data()
    @AppStorage(WorkoutLinks.key) private var links = Data()
    @State private var session: SessionDraft?
    @State private var page = "Training"
    @State private var editing: TrainingProgram?
    @State private var creating = false
    @State private var template = ""
    @State private var templates = false
    @State private var exerciseID: UUID?
    @State private var period = 8
    private let routines = ["Upper body": ["Bench press","Dumbbell row","Shoulder press","Lat pulldown","Hammer curl"], "Lower body": ["Squat","Deadlift","Lunge","Calf raise"], "Full body": ["Goblet squat","Push-up","Dumbbell row","Plank"]]
    private var active: SessionDraft? { try? JSONDecoder().decode(SessionDraft.self, from: saved) }
    private var imports: [ImportedWorkout] {
        WorkoutLinks.unique(workspace.health.reading.workouts, data, links)
    }

    var body: some View {
        GeometryReader { geometry in
            content(wide: geometry.size.width >= 760)
        }
        .navigationTitle("Training")
        .navigationBarTitleDisplayMode(.inline)
        .commandScreen()
        .sheet(isPresented: $creating) {
            NavigationStack { ProgramEditor(program: nil, template: template, movements: routines[template] ?? []) }
        }
        .sheet(item: $editing) { program in NavigationStack { ProgramEditor(program: program) } }
        .fullScreenCover(item: $session) { draft in SessionComposer(draft: draft) }
        .confirmationDialog("Choose a template", isPresented: $templates) {
            ForEach(routines.keys.sorted(), id: \.self) { key in
                Button(key) { template = key; creating = true }
            }
        }
        #if DEBUG
        .onAppear {
            guard AppLaunch.storeName.hasPrefix("UITest-"), let mode = ProcessInfo.processInfo.environment["COMMAND_TRAINING"] else { return }
            if mode == "Live", session == nil, let program = data.programs.first(where: { $0.name == "Upper body" }) {
                start(program)
                session?.start = Date().addingTimeInterval(-1122)
                session?.rest = Date().addingTimeInterval(90)
                if let first = session?.movements.first, first.rows.count >= 3 {
                    for n in first.rows.indices {
                        session?.movements[0].rows[n].weight = 145
                        session?.movements[0].rows[n].done = n < 2
                    }
                }
            } else if mode != "Live" { page = mode }
        }
        #endif
    }

    private func content(wide: Bool) -> some View {
        HStack(spacing: 0) {
            if wide {
                List {
                    Text("Your workouts").font(.title2.bold())
                    forPages
                }.padding(.trailing, 18).frame(width: 300)
                Divider()
            }
            List {
                VStack(alignment: .leading, spacing: 12) {
                    if page != "Training" {
                        Button("Overview", systemImage: "chevron.left") { page = "Training" }
                    }
                    HStack {
                        Text(page == "Training" ? "This week" : page).font(.title.bold())
                        Spacer()
                        if !wide && page == "Training" {
                            Button("Progress", systemImage: "chart.xyaxis.line") { page = "Progress" }.accessibilityIdentifier("trainingProgress")
                            Button("Apple Health", systemImage: "heart") { page = "Apple Health" }.accessibilityIdentifier("trainingHealth")
                        }
                    }.labelStyle(.iconOnly)
                }.buttonStyle(.borderless).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                switch page {
                case "Progress": progress
                case "Apple Health": health
                case "Start workout":
                    Section {
                        Text("Freestyle").font(.title2.bold())
                        Text("Add exercises as you go.").foregroundStyle(.secondary)
                        primary("Start without a routine") { start(nil) }
                    }
                    routineList
                    pastButton
                case "Routines": routineList
                default:
                    overview
                    routineList
                    history(limit: 2)
                    if !wide { Section { forPages } }
                }
            }.listSectionSpacing(18).padding(.horizontal, wide ? 24 : 0)
        }
    }

    private var forPages: some View {
        ForEach(["Training","Routines","Progress","Apple Health"], id: \.self) { name in
            Button {
                page = name
            } label: {
                Label(name == "Training" ? "Overview" : name, systemImage: ["Training":"house","Routines":"square.stack","Progress":"chart.xyaxis.line"][name] ?? "heart")
                    .foregroundStyle(page == name ? Color.command : Color.primary).frame(minHeight: 36)
            }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    }

    private var pastButton: some View {
        Button("Log past workout") {
            session = SessionDraft(title: "Workout", start: Date().addingTimeInterval(-3600), past: true)
        }.frame(maxWidth: .infinity, minHeight: 44).buttonStyle(.borderless)
    }

    private var overview: some View {
        let week = data.now.week
        let local = data.workouts.filter { week.includes($0.start) }
        let external = imports.filter { week.includes($0.start) }
        let dates = local.map(\.start) + external.map(\.start)
        let seconds = (local.map { $0.end.timeIntervalSince($0.start) } + external.map { $0.end.timeIntervalSince($0.start) }).reduce(0,+)
        let planned = ActivityMath.summarize(programs: data.programs.map(\.weekdays), logged: [], imported: [], interval: week).planned
        return VStack(spacing: 12) {
            HStack {
                Text("\(dates.count)").font(.largeTitle.bold())
                Text(planned == 0 ? "workouts" : "of \(planned) workouts").foregroundStyle(.secondary)
                Spacer()
                Text(Metrics.duration(Int(seconds / 60)))
            }
            HStack {
                ForEach(0..<7, id: \.self) { n in
                    let day = week.start.days(n)
                    let done = dates.contains { $0.day == day.day }
                    VStack {
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption)
                        ZStack {
                            Circle().fill(done ? Color.command : Color(uiColor: .secondarySystemGroupedBackground))
                            if done { Image(systemName: "checkmark").foregroundStyle(Color(uiColor: .systemBackground)) }
                            else { Text(day.formatted(.dateTime.day())).font(.subheadline) }
                        }.frame(height: 34)
                    }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore)
                        .accessibilityLabel(day.formatted(date: .abbreviated, time: .omitted) + (done ? ", trained" : ""))
                }
            }
            primary(active == nil ? "Start workout" : "Resume workout") {
                if let active { session = active } else { page = "Start workout" }
            }.accessibilityIdentifier("startWorkout")
            pastButton
        }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
    }

    private func start(_ program: TrainingProgram?) {
        if let active { session = active; return }
        var draft = SessionDraft(title: program?.name ?? "Freestyle", program: program?.id)
        for slot in program?.slots ?? [] {
            guard let exercise = data.exercises.first(where: { $0.id == slot.exerciseID }) else { continue }
            draft.movements.append(.init(name: exercise.name, unit: exercise.unit, rows: (0..<max(1,slot.sets)).map { _ in .init(reps: slot.reps) }))
        }
        page = "Training"
        session = draft
    }

    private var routineList: some View {
        Section {
            ForEach(Array(data.programs.prefix(page == "Training" ? 2 : data.programs.count))) { program in
                HStack(spacing: 14) {
                    Image(systemName: "dumbbell").foregroundStyle(Color.command)
                    Button { editing = program } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(program.name).font(.headline).foregroundStyle(.primary)
                            Text("\(program.slots.count) exercises · Edit").font(.subheadline).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.tint(.primary)
                    Button("Start") { start(program) }.disabled(active != nil).frame(minHeight: 44)
                        .accessibilityLabel("Start \(program.name)")
                }.buttonStyle(.borderless)
            }
            if page != "Training" || data.programs.isEmpty {
                Button("New routine", systemImage: "plus") { template = ""; creating = true }.accessibilityIdentifier("newProgram")
                Button("Browse templates", systemImage: "square.stack") { templates = true }
            }
        } header: {
            HStack {
                Text("Routines").font(.headline).foregroundStyle(.primary)
                Spacer()
                if page == "Training" { Button("View all") { page = "Routines" } }
            }.textCase(nil)
        }
    }

    private func history(limit: Int) -> some View {
        Section {
            ForEach(Array(data.workouts.prefix(limit))) { session in
                NavigationLink {
                    List {
                        Text(session.start.formatted())
                        Text(Metrics.duration(Int(session.end.timeIntervalSince(session.start)/60)))
                        ForEach(data.sets.filter { $0.sessionID == session.id }) { row in
                            let exercise = data.exercises.first { $0.id == row.exerciseID }
                            Label("\(exercise?.name ?? "Exercise") · \(row.weight.formatted()) \(exercise?.unit.name ?? "") × \(row.reps)", systemImage: row.completed ? "checkmark.circle.fill":"circle")
                        }
                    }.navigationTitle(session.title)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.title).font(.headline)
                        Text(session.start.formatted() + " · " + Metrics.duration(Int(session.end.timeIntervalSince(session.start)/60))).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(Array(imports.prefix(limit))) { item in
                Label(item.title + " · " + item.start.formatted(), systemImage: "heart")
            }
        } header: {
            HStack {
                Text("History")
                Spacer()
                if page != "Progress" { Button("View progress") { page = "Progress" } }
            }.textCase(nil)
        }
    }

    private var progress: some View {
        let exercises = data.exercises.filter { exercise in data.sets.contains { $0.exerciseID == exercise.id && $0.completed } }
        let exercise = exercises.first { $0.id == exerciseID } ?? exercises.first
        let points = data.workouts.compactMap { session -> LiftPoint? in
            guard let exercise, session.start >= data.now.days(-period * 7) else { return nil }
            let rows = data.sets.filter { $0.sessionID == session.id && $0.completed && $0.exerciseID == exercise.id }
            guard let value = rows.map({ exercise.unit == .bodyweight ? Double($0.reps) : $0.weight }).max() else { return nil }
            return LiftPoint(date: session.start, value: value)
        }
        return Group {
            if let exercise {
                Section {
                    Picker("Exercise", selection: Binding(get: { exercise.id }, set: { exerciseID = $0 })) {
                        ForEach(exercises) { Text($0.name).tag($0.id) }
                    }
                    Picker("Weeks", selection: $period) {
                        ForEach([4,8,12], id: \.self) { Text("\($0) weeks").tag($0) }
                    }.pickerStyle(.segmented)
                    if points.isEmpty { Text("No sets in this period.") }
                    else {
                        Chart(points, id: \.date) { point in
                            LineMark(x: .value("Date", point.date), y: .value("Best set", point.value)).symbol(.circle)
                        }.foregroundStyle(Color.command).frame(height: 145)
                    }
                }
            }
            Section("Personal records") {
                if data.marks.isEmpty { Text("Complete a set to record your first best.") }
                ForEach(data.marks) { mark in
                    let item = data.exercises.first { $0.id == mark.exerciseID }
                    LabeledContent(item?.name ?? "Exercise", value: "\(mark.value.formatted()) \(item?.unit == .bodyweight ? "reps" : item?.unit.name ?? "")")
                }
            }
            history(limit: Int.max)
        }
    }
    private struct LiftPoint { let date: Date; let value: Double }

    private var health: some View {
        let service = workspace.health
        let _ = service.revision
        return Group {
            Section {
                LabeledContent(service.usingSample ? "Sample" : "Status", value: service.status)
                if let last = service.lastSuccess { Text("Last sync \(last.formatted())") }
                if let issue = service.problem { Text(issue) }
                if service.enabled {
                    Button("Sync now") { Task { await service.refresh() } }.disabled(service.refreshing)
                }
                NavigationLink("Manage connection") { IntegrationsView() }
            }
            Section("Imported workouts") {
                ForEach(HealthMath.deduped(service.reading.workouts)) { item in healthRow(item) }
            }
        }
    }

    private func healthRow(_ item: ImportedWorkout) -> some View {
        let mapped = WorkoutLinks.read(links)
        let options = data.workouts.filter { abs($0.start.timeIntervalSince(item.start)) <= 1800 && !mapped.values.contains($0.id) }
        let match = workspace.health.decision(item, programs: data.programs)
        return VStack(alignment: .leading, spacing: 8) {
            Text(item.title).font(.headline)
            Text(item.source + " · " + item.start.formatted() + " · " + Metrics.duration(Int(item.end.timeIntervalSince(item.start)/60))).font(.subheadline)
            if let linked = data.workouts.first(where: { $0.id == mapped[item.id] }) {
                Text("Counted once with \(linked.title)")
                Button("Unlink") { link(item, nil) }
            } else {
                ForEach(options) { session in
                    Button("Link to \(session.title) · \(session.start.formatted(date: .omitted, time: .shortened))") { link(item, session.id) }
                }
                switch match {
                case .linked(let id): Text("Matched to \(data.programs.first { $0.id == id }?.name ?? "program")")
                case .planned, .choose:
                    Menu("Match") {
                        ForEach(data.programs) { program in
                            Button("Match to \(program.name)") { workspace.health.confirm(item, program: program.id) }
                        }
                        Button("Keep separate") { workspace.health.keepSeparate(item) }
                    }.accessibilityIdentifier("match \(item.id)")
                default: EmptyView()
                }
            }
        }.buttonStyle(.borderless)
    }

    private func link(_ item: ImportedWorkout, _ id: UUID?) {
        var map = WorkoutLinks.read(links)
        map[item.id] = id
        if let encoded = try? JSONEncoder().encode(map) { links = encoded }
    }
}

enum WorkoutLinks {
    static var key: String { "linkedSessions." + AppLaunch.storeName }
    static func read(_ bytes: Data) -> [String: UUID] { (try? JSONDecoder().decode([String: UUID].self, from: bytes)) ?? [:] }
    static func unique(_ source: [ImportedWorkout], _ data: Records, _ bytes: Data) -> [ImportedWorkout] {
        let ids = read(bytes)
        return HealthMath.deduped(source).filter { item in !data.workouts.contains { $0.id == ids[item.id] } }
    }
}
