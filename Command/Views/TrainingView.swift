import ActivityKit
import AudioToolbox
import Charts
import SwiftUI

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
  var original: UUID?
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

  @MainActor func commit(_ workspace: Workspace, _ data: Records, capture: InboxItem? = nil) -> Bool
  {
    let end =
      past
      ? start.addingTimeInterval(Double(minutes * 60))
      : start.addingTimeInterval(max(1, elapsed(.now)))
    guard !title.trimmed.isEmpty, (1...1440).contains(minutes), end > start, !past || end <= Date()
    else { return false }
    let existing = data.workouts.first { $0.id == original }
    guard original == nil || existing != nil else { return false }
    let session =
      existing ?? WorkoutSession(title.trimmed, start: start, end: end, programID: program)
    let context = workspace.context
    if let capture { context.insert(capture) }
    if let existing {
      Self.clear(existing, workspace, data)
      session.title = title.trimmed
      session.start = start
      session.end = end
    } else {
      session.id = id
      context.insert(session)
    }
    let area = data.programs.first { $0.id == program }?.area ?? capture?.area
    if let block = data.blocks.first(where: { $0.id == session.blockID }) {
      block.title = session.title
      block.start = start
      block.end = end
    } else {
      let block = ScheduleBlock(session.title, start: start, end: end, area: area)
      session.blockID = block.id
      context.insert(block)
    }
    var exercises = data.exercises
    var best: [UUID: WorkoutSet] = [:]
    for movement in movements {
      let exercise =
        exercises.first {
          $0.unit == movement.unit
            && $0.name.localizedCaseInsensitiveCompare(movement.name) == .orderedSame
        } ?? Exercise(movement.name, unit: movement.unit)
      if exercise.modelContext == nil {
        context.insert(exercise)
        exercises.append(exercise)
      }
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
      if set.weight > 0 || exercises.first(where: { $0.id == set.exerciseID })?.unit == .bodyweight
      {
        TrainingPlan.noteRecord(set, among: data.marks.filter { !$0.isDeleted }, in: context)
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
  @State private var summary = false
  @State private var restSettings = false
  @AppStorage("trainingRest") private var seconds = 90
  @AppStorage("trainingSound") private var sound = true
  @AppStorage("trainingHaptics") private var haptics = true
  @State private var adding = false
  @State private var librarySelection: [String] = []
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
                      Text("\(move.rows.filter(\.done).count) of \(move.rows.count) sets").font(
                        .subheadline
                      ).foregroundStyle(.secondary)
                    }
                  }.tint(
                    (selected ?? draft.movements.first?.id) == move.id
                      ? Color.command : Color.primary)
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
            Button("Add exercise", systemImage: "plus") { librarySelection = []; adding = true }.accessibilityIdentifier(
              "addExercise")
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
                Text("Rest \(duration(end.timeIntervalSince(tick.date)))").monospacedDigit().font(
                  .headline)
                Spacer()
                Button("+15s") { draft.rest = end.addingTimeInterval(15) }
                Button("Skip") { draft.rest = nil }
              }.padding().background(.regularMaterial)
            }
          }
        }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(draft.past ? "Cancel" : "Minimize") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(draft.past ? "Save" : "Finish") {
            let capture = fromCapture ? InboxItem(draft.title.trimmed, kind: .workout) : nil
            capture?.area = area
            if draft.commit(workspace, data, capture: capture) {
              if !draft.past {
                saved = Data()
                WorkoutActivity.end(draft.id)
                summary = true
              } else {
                dismiss()
              }
              finished()
            }
          }.disabled(draft.title.trimmed.isEmpty || future || !(1...1440).contains(draft.minutes))
            .accessibilityIdentifier("finishSession")
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") { editing = false }
        }
      }
      .confirmationDialog("Discard this workout?", isPresented: $discard) {
        Button("Discard", role: .destructive) {
          saved = Data()
          WorkoutActivity.end(draft.id)
          dismiss()
        }
      }
      .sheet(isPresented: $adding) { exercisePicker }
    }
    .sheet(isPresented: $summary, onDismiss: { dismiss() }) {
      NavigationStack {
        if let item = data.workouts.first(where: { $0.id == draft.id }) {
          WorkoutDetails(session: item, justFinished: true)
        } else {
          Text("Workout saved")
        }
      }
    }
    .sheet(isPresented: $restSettings) {
      NavigationStack {
        Form {
          if let end = draft.rest, end > Date() {
            VStack(spacing: 16) {
              ZStack {
                Circle().stroke(Color.secondary.opacity(0.18), lineWidth: 8)
                ProgressView(
                  timerInterval: end.addingTimeInterval(-Double(seconds))...end, countsDown: true
                ) {
                  EmptyView()
                } currentValueLabel: {
                  EmptyView()
                }.progressViewStyle(.circular)
                Text(end, style: .timer).font(.title.bold()).monospacedDigit()
              }.frame(width: 120, height: 120)
              HStack {
                Button("−15s") { draft.rest = end.addingTimeInterval(-15) }
                Spacer()
                Button("+15s") { draft.rest = end.addingTimeInterval(15) }
              }.buttonStyle(.borderless)
            }.frame(maxWidth: .infinity)
          }
          Stepper("Rest · " + String(seconds) + " seconds", value: $seconds, in: 15...600, step: 15)
          Toggle("Sound", isOn: $sound)
          Toggle("Haptics", isOn: $haptics)
          if draft.rest != nil {
            Button("Restart rest") { draft.rest = Date().addingTimeInterval(Double(seconds)) }
            Button("Skip rest") { draft.rest = nil }
          }
        }.navigationTitle("Rest timer").toolbar { Button("Done") { restSettings = false } }
      }.presentationDetents([.large])
    }
    .onChange(of: saved) {
      guard !draft.past, let updated = try? JSONDecoder().decode(SessionDraft.self, from: saved),
        updated.id == draft.id
      else { return }
      if updated.rest != draft.rest { draft.rest = updated.rest }
    }
    .task(id: draft.rest) {
      guard let end = draft.rest else { return }
      try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
      guard !Task.isCancelled, !summary, draft.rest == end else { return }
      draft.rest = nil
      if sound { AudioServicesPlaySystemSound(1057) }
      if haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }
    .onChange(of: draft, initial: true) {
      guard !summary else { return }
      WorkoutActivity.sync(draft)
      if !draft.past, let encoded = try? JSONEncoder().encode(draft) { saved = encoded }
    }
  }

  private var future: Bool {
    draft.past && draft.start.addingTimeInterval(Double(draft.minutes * 60)) > Date()
  }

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
      Text(
        future
          ? "Choose an end time in the past."
          : "Ends at \(draft.start.addingTimeInterval(Double(draft.minutes * 60)).formatted(date: .omitted, time: .shortened)). Saves to Training and Plan."
      )
    }
  }

  private func duration(_ t: Double) -> String {
    String(format: "%02d:%02d", Int(t) / 60, Int(t) % 60)
  }

  private var clock: some View {
    Section {
      HStack {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
          Text(duration(draft.elapsed(tick.date))).font(.largeTitle.weight(.medium))
            .monospacedDigit()
        }
        Spacer()
        Button(
          draft.paused == nil ? "Pause" : "Resume",
          systemImage: draft.paused == nil ? "pause.circle" : "play.circle"
        ) {
          if let paused = draft.paused {
            draft.breakTime += Date().timeIntervalSince(paused)
            draft.paused = nil
          } else {
            draft.paused = .now
          }
        }.buttonStyle(.borderless)
      }
      TextField("Workout name", text: $draft.title).focused($editing)
      Button("Rest timer · \(seconds)s", systemImage: "timer") { restSettings = true }
    }
  }

  private var exercisePicker: some View {
    NavigationStack {
      Form {
        TextField("Exercise name", text: $name).accessibilityIdentifier("exerciseName")
        Picker("Unit", selection: $unit) {
          ForEach(LoadUnit.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        Button("Add exercise") { add(name.trimmed, unit) }.disabled(name.trimmed.isEmpty)
          .accessibilityIdentifier("confirmExercise")
        ExerciseLibrary(selected: $librarySelection)
        Section("My exercises") {
          ForEach(data.exercises) { exercise in
            Button("\(exercise.name) · \(exercise.unit.name)") { add(exercise.name, exercise.unit) }
          }
        }
      }.navigationTitle("Add exercise")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { adding = false } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Add (\(librarySelection.count))") {
              for exercise in librarySelection {
                let bodyweight = ExerciseLibrary.items.first { $0.0 == exercise }?.2 == "Bodyweight"
                add(exercise, bodyweight ? .bodyweight : unit)
              }
            }.disabled(librarySelection.isEmpty)
          }
        }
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
    let last = data.workouts.lazy.compactMap { session in prior.first { $0.sessionID == session.id }
    }.first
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
            TextField(move.unit.name, value: $row.weight, format: .number).keyboardType(.decimalPad)
              .focused($editing).accessibilityLabel("Set \(n) \(move.unit.name)")
          }
          TextField("Reps", value: $row.reps, format: .number).keyboardType(.numberPad).focused(
            $editing
          ).accessibilityLabel("Set \(n) reps")
          Button {
            editing = false
            row.done.toggle()
            if !draft.past {
              draft.rest = row.done ? Date().addingTimeInterval(Double(seconds)) : nil
            }
          } label: {
            Image(systemName: row.done ? "checkmark.circle.fill" : "circle").font(.title2)
              .foregroundStyle(row.done ? Color.command : .secondary).frame(width: 50, height: 44)
          }.buttonStyle(.borderless).accessibilityLabel("Set \(n) done").accessibilityValue(
            row.done ? "Yes" : "No")
        }.multilineTextAlignment(.center).textFieldStyle(.roundedBorder)
      }.onDelete { binding.wrappedValue.rows.remove(atOffsets: $0) }
      Button("Add set", systemImage: "plus") {
        let previous = move.rows.last
        binding.wrappedValue.rows.append(
          .init(weight: previous?.weight ?? 0, reps: previous?.reps ?? 8, done: draft.past))
      }
    } header: {
      VStack(alignment: .leading) {
        Text(move.name).font(.title3.bold()).foregroundStyle(.primary)
        if let last {
          Text("Last time · \(last.weight.formatted()) \(move.unit.name) × \(last.reps)")
        }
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
  @State private var metric = "Weight"
  @State private var scheduling = false
  #if DEBUG
    @State private var showSampleRecovery = false
    @State private var didPreview = false
  #endif
  private let routines = [
    "Upper body": ["Bench press", "Dumbbell row", "Shoulder press", "Lat pulldown", "Hammer curl"],
    "Lower body": ["Squat", "Deadlift", "Lunge", "Calf raise"],
    "Full body": ["Goblet squat", "Push-up", "Dumbbell row", "Plank"],
  ]
  private var active: SessionDraft? { try? JSONDecoder().decode(SessionDraft.self, from: saved) }
  private var imports: [ImportedWorkout] {
    WorkoutLinks.unique(workspace.health.reading.workouts, data, links)
  }

  var body: some View {
    GeometryReader { geometry in
      content(wide: geometry.size.width >= 760)
    }
    .navigationTitle("Training")
    #if DEBUG
      .navigationDestination(isPresented: $showSampleRecovery) { RecoveryView() }
    #endif
    .navigationBarTitleDisplayMode(.inline)
    .commandScreen()
    .sheet(isPresented: $scheduling) { TrainingSchedule(program: nil, date: data.now) }
    .sheet(isPresented: $creating) {
      NavigationStack {
        ProgramEditor(program: nil, template: template, movements: routines[template] ?? [])
      }
    }
    .sheet(item: $editing) { program in NavigationStack { ProgramEditor(program: program) } }
    .fullScreenCover(item: $session) { draft in SessionComposer(draft: draft) }
    .confirmationDialog("Choose a template", isPresented: $templates) {
      ForEach(routines.keys.sorted(), id: \.self) { key in
        Button(key) {
          template = key
          creating = true
        }
      }
    }
    #if DEBUG
      .onAppear {
        guard AppLaunch.storeName.hasPrefix("UITest-"),
          let mode = ProcessInfo.processInfo.environment["COMMAND_TRAINING"]
        else { return }
        guard !didPreview else { return }
        didPreview = true
        if mode == "Recovery" {
          showSampleRecovery = true
          return
        }
        if mode == "Schedule" {
          scheduling = true
          return
        }
        if mode == "Live", session == nil,
          let program = data.programs.first(where: { $0.name == "Upper body" })
        {
          start(program)
          session?.start = Date().addingTimeInterval(-1122)
          session?.rest = Date().addingTimeInterval(90)
          if let first = session?.movements.first, first.rows.count >= 3 {
            for n in first.rows.indices {
              session?.movements[0].rows[n].weight = 145
              session?.movements[0].rows[n].done = n < 2
            }
          }
        } else if mode != "Live" {
          page = mode
        }
      }
    #endif
  }

  @Environment(\.usesVerticalToolbar) private var duo

  private func content(wide: Bool) -> some View {
    HStack(spacing: 0) {
      if wide {
        List {
          Text("Your workouts").font(.title2.bold())
          forPages
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .contentMargins(.top, 16, for: .scrollContent)
        .frame(width: 280)
        Divider()
      }
      List {
        VStack(alignment: .leading, spacing: 12) {
          if !wide && page != "Training" {
            Button("Overview", systemImage: "chevron.left") { page = "Training" }
          }
          HStack {
            Text(page == "Training" ? "This week" : page).font(.title.bold())
            Spacer()
            if !wide && page == "Training" {
              Button("Progress", systemImage: "chart.xyaxis.line") { page = "Progress" }
                .accessibilityIdentifier("trainingProgress")
              Button("Apple Health", systemImage: "heart") { page = "Apple Health" }
                .accessibilityIdentifier("trainingHealth")
            }
          }.labelStyle(.iconOnly)
        }.buttonStyle(.borderless).listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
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
          Section {
            Button("Schedule workout", systemImage: "calendar.badge.plus") { scheduling = true }
            NavigationLink("Workout calendar") { TrainingCalendar() }
            NavigationLink("Recovery") { RecoveryView() }
          }
          history(limit: 2)
          if !wide { Section { forPages } }
        }
      }.listSectionSpacing(18)
        .padding(.leading, wide ? 16 : 0)
        .safeAreaPadding(.trailing, duo ? 8 : 0)
        .contentMargins(.top, duo ? 14 : nil, for: .scrollContent)
    }.background(Color(uiColor: .systemGroupedBackground))
  }

  private var forPages: some View {
    ForEach(["Training", "Routines", "Progress", "Apple Health"], id: \.self) { name in
      Button {
        page = name
      } label: {
        Label(
          name == "Training" ? "Overview" : name,
          systemImage: [
            "Training": "house", "Routines": "square.stack", "Progress": "chart.xyaxis.line",
          ][name] ?? "heart"
        )
        .foregroundStyle(page == name ? Color.command : Color.primary).frame(minHeight: 36)
      }
      .listRowBackground(duo && page == name ? Color(uiColor: .tertiarySystemFill) : Color(uiColor: .secondarySystemGroupedBackground))
    }
  }

  private func primary(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: "play.fill").font(.headline).frame(
        maxWidth: .infinity, minHeight: 44)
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
    let seconds =
      (local.map { $0.end.timeIntervalSince($0.start) }
      + external.map { $0.end.timeIntervalSince($0.start) }).reduce(0, +)
    let planned = ActivityMath.summarize(
      programs: data.programs.map(\.weekdays), logged: [], imported: [], interval: week
    ).planned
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
              Circle().fill(
                done ? Color.command : Color(uiColor: duo ? .systemGroupedBackground : .secondarySystemGroupedBackground))
              if done {
                Image(systemName: "checkmark").foregroundStyle(Color(uiColor: .systemBackground))
              } else {
                Text(day.formatted(.dateTime.day())).font(.subheadline)
              }
            }.frame(height: 34)
          }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore)
            .accessibilityLabel(
              day.formatted(date: .abbreviated, time: .omitted) + (done ? ", trained" : ""))
        }
      }
      primary(active == nil ? "Start workout" : "Resume workout") {
        if let active { session = active } else { page = "Start workout" }
      }.accessibilityIdentifier("startWorkout")
      pastButton
    }
    .padding(duo ? 14 : 0)
    .listRowBackground(duo ? Color(uiColor: .secondarySystemGroupedBackground) : Color.clear)
    .listRowInsets(EdgeInsets())
  }

  private func start(_ program: TrainingProgram?) {
    if let active {
      session = active
      return
    }
    let draft = program.map { SessionDraft.routine($0, data: data) } ?? SessionDraft()
    page = "Training"
    session = draft
  }

  private var routineList: some View {
    Section {
      ForEach(Array(data.programs.prefix(page == "Training" ? 2 : data.programs.count))) {
        program in
        HStack(spacing: 14) {
          Image(systemName: "dumbbell").foregroundStyle(Color.command)
          Button {
            editing = program
          } label: {
            VStack(alignment: .leading, spacing: 5) {
              Text(program.name).font(.headline).foregroundStyle(.primary)
              Text("\(program.slots.count) exercises · Edit").font(.subheadline).foregroundStyle(
                .secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.tint(.primary)
          Button("Start") { start(program) }.disabled(active != nil).frame(minHeight: 44)
            .accessibilityLabel("Start \(program.name)")
        }.buttonStyle(.borderless)
      }
      if page != "Training" || data.programs.isEmpty {
        Button("New routine", systemImage: "plus") {
          template = ""
          creating = true
        }.accessibilityIdentifier("newProgram")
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
          WorkoutDetails(session: session)
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(session.title).font(.headline)
            Text(
              session.start.formatted() + " · "
                + Metrics.duration(Int(session.end.timeIntervalSince(session.start) / 60))
            ).font(.subheadline).foregroundStyle(.secondary)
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
    let exercises = data.exercises.filter { exercise in
      data.sets.contains { $0.exerciseID == exercise.id && $0.completed }
    }
    let exercise = exercises.first { $0.id == exerciseID } ?? exercises.first
    let points = data.workouts.compactMap { session -> LiftPoint? in
      guard let exercise, session.start >= data.now.days(-period * 7) else { return nil }
      let rows = data.sets.filter {
        $0.sessionID == session.id && $0.completed && $0.exerciseID == exercise.id
      }
      if rows.isEmpty { return nil }
      if metric == "Reps" {
        return LiftPoint(date: session.start, value: Double(rows.reduce(0) { $0 + $1.reps }))
      }
      if metric == "Volume" {
        return LiftPoint(date: session.start, value: TrainingPlan.volume(rows))
      }
      guard
        let value = rows.map({ exercise.unit == .bodyweight ? Double($0.reps) : $0.weight }).max()
      else { return nil }
      return LiftPoint(date: session.start, value: value)
    }
    return Group {
      if let exercise {
        Section {
          Picker("Exercise", selection: Binding(get: { exercise.id }, set: { exerciseID = $0 })) {
            ForEach(exercises) { Text($0.name).tag($0.id) }
          }
          Picker("Measure", selection: $metric) {
            ForEach(["Weight", "Reps", "Volume"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented)
          Picker("Weeks", selection: $period) {
            ForEach([4, 8, 12], id: \.self) { Text("\($0) weeks").tag($0) }
          }.pickerStyle(.segmented)
          if points.isEmpty {
            Text("No sets in this period.")
          } else {
            ForEach(Array(points.prefix(2)), id: \.date) { p in
              LabeledContent(
                p.date.formatted(date: .abbreviated, time: .shortened),
                value: p.value.formatted() + " "
                  + (metric == "Reps" || exercise.unit == .bodyweight ? "reps" : exercise.unit.name)
              )
            }
            Chart(points.reversed(), id: \.date) { point in
              LineMark(x: .value("Date", point.date), y: .value(metric, point.value)).symbol(
                .circle)
            }.foregroundStyle(Color.command).frame(height: 145)
          }
        }
      }
      Section("Personal records") {
        if data.marks.isEmpty { Text("Complete a set to record your first best.") }
        ForEach(data.marks) { mark in
          let item = data.exercises.first { $0.id == mark.exerciseID }
          LabeledContent(
            item?.name ?? "Exercise",
            value:
              "\(mark.value.formatted()) \(item?.unit == .bodyweight ? "reps" : item?.unit.name ?? "")"
          )
        }
      }
      history(limit: Int.max)
    }
  }
  private struct LiftPoint {
    let date: Date
    let value: Double
  }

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
    let options = data.workouts.filter {
      abs($0.start.timeIntervalSince(item.start)) <= 1800 && !mapped.values.contains($0.id)
    }
    let match = workspace.health.decision(item, programs: data.programs)
    return VStack(alignment: .leading, spacing: 8) {
      Text(item.title).font(.headline)
      Text(
        item.source + " · " + item.start.formatted() + " · "
          + Metrics.duration(Int(item.end.timeIntervalSince(item.start) / 60))
      ).font(.subheadline)
      if let linked = data.workouts.first(where: { $0.id == mapped[item.id] }) {
        Text("Counted once with \(linked.title)")
        Button("Unlink") { link(item, nil) }
      } else {
        ForEach(options) { session in
          Button(
            "Link to \(session.title) · \(session.start.formatted(date: .omitted, time: .shortened))"
          ) { link(item, session.id) }
        }
        switch match {
        case .linked(let id):
          Text("Matched to \(data.programs.first { $0.id == id }?.name ?? "program")")
        case .planned, .choose:
          Menu("Match") {
            ForEach(data.programs) { program in
              Button("Match to \(program.name)") {
                workspace.health.confirm(item, program: program.id)
              }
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
  static func read(_ bytes: Data) -> [String: UUID] {
    (try? JSONDecoder().decode([String: UUID].self, from: bytes)) ?? [:]
  }
  static func unique(_ source: [ImportedWorkout], _ data: Records, _ bytes: Data)
    -> [ImportedWorkout]
  {
    let ids = read(bytes)
    return HealthMath.deduped(source).filter { item in
      !data.workouts.contains { $0.id == ids[item.id] }
    }
  }
}

@MainActor enum WorkoutActivity {
  static func sync(_ draft: SessionDraft) {
    guard !draft.past, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let current = draft.movements.first { $0.rows.contains { !$0.done } }
    let state = WorkoutStatus.ContentState(
      started: draft.start.addingTimeInterval(draft.breakTime), paused: draft.paused != nil,
      rest: draft.rest, exercise: current?.name ?? draft.title,
      completed: draft.movements.flatMap(\.rows).filter(\.done).count)
    let content = ActivityContent(state: state, staleDate: draft.rest)
    if let activity = Activity<WorkoutStatus>.activities.first(where: {
      $0.attributes.session == draft.id
    }) {
      Task { await activity.update(content) }
    } else {
      do {
        _ = try Activity.request(attributes: WorkoutStatus(session: draft.id), content: content)
      } catch { print("Live Activity unavailable: \(error.localizedDescription)") }
    }
  }
  static func end(_ id: UUID) {
    for item in Activity<WorkoutStatus>.activities where item.attributes.session == id {
      Task { await item.end(nil, dismissalPolicy: .immediate) }
    }
  }
}

struct TrainingCalendar: View {
  @Environment(\.records) var data
  @State private var date = Date()
  @State private var log: SessionDraft?
  var body: some View {
    List {
      DatePicker("Workout date", selection: $date, in: ...Date(), displayedComponents: .date)
        .datePickerStyle(.graphical)
      Section(date.formatted(date: .complete, time: .omitted)) {
        ForEach(data.workouts.filter { $0.start.day == date.day }) { session in
          NavigationLink {
            WorkoutDetails(session: session)
          } label: {
            LabeledContent(
              session.title,
              value: Metrics.duration(Int(session.end.timeIntervalSince(session.start) / 60)))
          }
        }
        Button("Log workout", systemImage: "plus") {
          log = SessionDraft(
            title: "Workout", start: min(date.at(10), Date().addingTimeInterval(-3600)), past: true)
        }
      }
      let month = Calendar.current.dateInterval(of: .month, for: date)
      Section("This month") {
        ForEach(data.workouts.filter { month?.contains($0.start) == true }) { item in
          Button(item.start.formatted(date: .abbreviated, time: .omitted) + " · " + item.title) {
            date = item.start
          }
        }
      }
    }.navigationTitle("History")
      .sheet(item: $log) { SessionComposer(draft: $0) }
  }
}

struct WorkoutDetails: View {
  @Environment(\.records) var data
  @Environment(Workspace.self) var workspace
  @Environment(\.dismiss) var dismiss
  let session: WorkoutSession
  var justFinished = false
  @State private var editor: SessionDraft?
  @State private var deleting = false
  @State private var saved = false
  private var rows: [WorkoutSet] { data.sets.filter { $0.sessionID == session.id } }
  private var done: [WorkoutSet] { rows.filter(\.completed) }
  private var exercises: [Exercise] {
    data.exercises.filter { ex in rows.contains { $0.exerciseID == ex.id } }
  }
  private func draft(copy: Bool) -> SessionDraft {
    let length = max(1, Int(session.end.timeIntervalSince(session.start) / 60))
    var result = SessionDraft(
      title: session.title, program: session.programID,
      start: copy ? Date().addingTimeInterval(Double(-length * 60)) : session.start,
      minutes: length, past: true)
    if !copy { result.original = session.id }
    for ex in exercises {
      let sets = rows.filter { $0.exerciseID == ex.id }.map {
        SessionDraft.Row(weight: $0.weight, reps: $0.reps, done: $0.completed)
      }
      result.movements.append(.init(name: ex.name, unit: ex.unit, rows: sets))
    }
    return result
  }
  var body: some View {
    List {
      Section(session.title) {
        Text(session.start.formatted())
        HStack {
          metric(
            "Duration", Metrics.duration(Int(session.end.timeIntervalSince(session.start) / 60)))
          metric("Sets", String(done.count))
          metric("Exercises", String(exercises.count))
        }
        ForEach([LoadUnit.pounds, .kilograms], id: \.self) { unit in
          let ids = Set(exercises.filter { $0.unit == unit }.map(\.id))
          let total = TrainingPlan.volume(done.filter { ids.contains($0.exerciseID) })
          if total > 0 { LabeledContent("Volume", value: "\(total.formatted()) \(unit.name)") }
        }
      }
      ForEach(data.marks.filter { $0.sessionID == session.id }) { record in
        if let ex = exercises.first(where: { $0.id == record.exerciseID }) {
          Label(
            "Personal best · \(ex.name) · \(record.value.formatted()) \(ex.unit == .bodyweight ? "reps" : ex.unit.name)",
            systemImage: "trophy.fill"
          ).foregroundStyle(Color.command)
        }
      }
      Section("Exercises") {
        ForEach(exercises) { ex in
          VStack(alignment: .leading, spacing: 6) {
            Text(ex.name).font(.headline)
            ForEach(rows.filter { $0.exerciseID == ex.id }) { row in
              Label(
                ex.unit == .bodyweight
                  ? "\(row.reps) reps" : "\(row.weight.formatted()) \(ex.unit.name) × \(row.reps)",
                systemImage: row.completed ? "checkmark.circle.fill" : "circle")
            }
          }
        }
      }
      Section {
        Button(saved ? "Routine saved" : "Save as routine", systemImage: "square.stack") {
          let routine = TrainingProgram(session.title)
          routine.slots = exercises.map { ex in
            let sets = rows.filter { $0.exerciseID == ex.id }
            return ExerciseSlot(exerciseID: ex.id, sets: sets.count, reps: sets.first?.reps ?? 8)
          }
          workspace.context.insert(routine)
          saved = workspace.save()
        }.disabled(saved || rows.isEmpty)
        Button("Duplicate", systemImage: "plus.square.on.square") { editor = draft(copy: true) }
        Button("Delete workout", role: .destructive) { deleting = true }
      }
    }.navigationTitle(justFinished ? "Workout complete" : "Workout details")
      .toolbar {
        if justFinished {
          ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
        }
        ToolbarItem(placement: .primaryAction) { Button("Edit") { editor = draft(copy: false) } }
      }
      .sheet(item: $editor) { SessionComposer(draft: $0) }
      .confirmationDialog("Delete workout and its Plan block?", isPresented: $deleting) {
        Button("Delete workout", role: .destructive) {
          let id = session.blockID
          SessionDraft.clear(session, workspace, data)
          if let block = data.blocks.first(where: { $0.id == id }) {
            workspace.context.delete(block)
          }
          workspace.context.delete(session)
          if workspace.save() {
            if let id { IntegrationPrefs.unlink(id) }
            dismiss()
          }
        }
      }
  }
  func metric(_ title: String, _ value: String) -> some View {
    VStack {
      Text(value).font(.title2.bold())
      Text(title).font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity)
  }
}

extension SessionDraft {
  @MainActor static func clear(_ session: WorkoutSession, _ workspace: Workspace, _ data: Records) {
    let context = workspace.context
    for row in data.sets where row.sessionID == session.id { context.delete(row) }
    for mark in data.marks where mark.sessionID == session.id {
      let body = data.exercises.first { $0.id == mark.exerciseID }?.unit == .bodyweight
      let candidates = data.sets.filter {
        $0.exerciseID == mark.exerciseID && $0.completed && $0.sessionID != session.id
      }
      let best = candidates.map { ($0.sessionID, body ? Double($0.reps) : $0.weight) }.max {
        $0.1 < $1.1
      }
      if let best, best.1 > 0 {
        mark.sessionID = best.0
        mark.value = best.1
      } else {
        context.delete(mark)
      }
    }
  }
  static func routine(_ program: TrainingProgram, data: Records) -> Self {
    var draft = Self(title: program.name, program: program.id)
    for slot in program.slots {
      guard let exercise = data.exercises.first(where: { $0.id == slot.exerciseID }) else {
        continue
      }
      draft.movements.append(
        .init(
          name: exercise.name, unit: exercise.unit,
          rows: (0..<max(1, slot.sets)).map { _ in .init(reps: slot.reps) }))
    }
    return draft
  }
}

private struct ExerciseLibrary: View {
  @Binding var selected: [String]
  @State private var search = ""
  @State private var muscle = "All muscles"
  @State private var gear = "All equipment"
  static let items = [
    ("Bench press", "Chest", "Barbell"), ("Incline press", "Chest", "Dumbbells"),
    ("Cable fly", "Chest", "Cable"), ("Push-up", "Chest", "Bodyweight"),
    ("Chest press", "Chest", "Machine"),
    ("Squat", "Legs", "Barbell"), ("Goblet squat", "Legs", "Dumbbells"),
    ("Lunge", "Legs", "Bodyweight"), ("Leg press", "Legs", "Machine"),
    ("Deadlift", "Legs", "Barbell"),
    ("Pull-up", "Back", "Bodyweight"), ("Dumbbell row", "Back", "Dumbbells"),
    ("Lat pulldown", "Back", "Cable"), ("Seated row", "Back", "Machine"),
    ("Hammer curl", "Arms", "Dumbbells"), ("Triceps pushdown", "Arms", "Cable"),
    ("Shoulder press", "Shoulders", "Dumbbells"), ("Lateral raise", "Shoulders", "Dumbbells"),
    ("Crunch", "Core", "Bodyweight"), ("Leg raise", "Core", "Bodyweight"),
  ]
  var body: some View {
    let items = Self.items
    Section("Exercise library") {
      TextField("Search exercises", text: $search)
      Picker("Muscle", selection: $muscle) {
        ForEach(["All muscles"] + Set(items.map { $0.1 }).sorted(), id: \.self) { Text($0) }
      }
      Picker("Equipment", selection: $gear) {
        ForEach(["All equipment"] + Set(items.map { $0.2 }).sorted(), id: \.self) { Text($0) }
      }
      let results = items.filter {
        (search.isEmpty || $0.0.localizedCaseInsensitiveContains(search))
          && (muscle == "All muscles" || $0.1 == muscle)
          && (gear == "All equipment" || $0.2 == gear)
      }
      if results.isEmpty { Text("No matches. Try another filter.") }
      ForEach(results, id: \.0) { item in
        Button {
          if selected.contains(item.0) {
            selected.removeAll { $0 == item.0 }
          } else {
            selected.append(item.0)
          }
        } label: {
          HStack {
            VStack(alignment: .leading) {
              Text(item.0).foregroundStyle(.primary)
              Text(item.1 + " · " + item.2).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: selected.contains(item.0) ? "checkmark.circle.fill" : "circle")
          }
        }.accessibilityValue(selected.contains(item.0) ? "Selected" : "Not selected")
      }
    }
  }
}

struct TrainingSchedule: View {
  @Environment(\.records) var data
  @Environment(Workspace.self) var workspace
  @Environment(\.dismiss) var dismiss
  @State var program: TrainingProgram?
  @State var date: Date
  @State private var length = 45
  @State private var days = 0
  @State private var reminder = 15
  @State private var limit = false
  @State private var until = Date().days(90)
  @State private var create = false
  var body: some View {
    NavigationStack {
      Form {
        if data.programs.isEmpty {
          Button("Create a routine") { create = true }
        } else {
          Picker("Routine", selection: $program) {
            ForEach(data.programs) { item in Text(item.name).tag(Optional(item)) }
          }
          DatePicker("Starts", selection: $date)
          Stepper("Duration · \(length) min", value: $length, in: 5...360, step: 5)
          Section("Repeat weekly") {
            HStack {
              ForEach(0..<7, id: \.self) { i in
                let active = days & (1 << i) != 0
                Button {
                  days ^= 1 << i
                } label: {
                  Text(["M", "T", "W", "T", "F", "S", "S"][i]).frame(
                    maxWidth: .infinity, minHeight: 44
                  )
                  .background(active ? Color.command : Color.clear, in: Capsule()).foregroundStyle(
                    active ? Color(uiColor: .systemBackground) : .primary)
                }.buttonStyle(.plain).accessibilityLabel(
                  ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][i]
                ).accessibilityValue(active ? "On" : "Off")
              }
            }
            Picker("Reminder", selection: $reminder) {
              ForEach([-1, 0, 5, 15, 30, 60], id: \.self) { n in
                Text(n < 0 ? "Off" : n == 0 ? "At start" : "\(n) min before").tag(n)
              }
            }
            Toggle("End repeat", isOn: $limit)
            if limit {
              DatePicker("Ends", selection: $until, in: date.day..., displayedComponents: .date)
            }
            Text(
              days == 0
                ? "No days selected. Saving removes this recurring schedule."
                : "Applies to all selected weekdays from the start date."
            ).font(.footnote)
          }
        }
      }.navigationTitle("Schedule workout").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $create) { NavigationStack { ProgramEditor(program: nil) } }
        .onChange(of: data.programs.map(\.id), initial: true) {
          if program == nil { program = data.programs.first }
        }
        .onChange(of: program, initial: true) {
          guard let program else { return }
          days = program.weekdays
          date = date.at(program.startMinutes / 60, program.startMinutes % 60)
          length = program.durationMinutes
          reminder = program.advanceMinutes
          limit = program.repeatEnd != nil
          until = max(date.day, program.repeatEnd ?? date.days(90))
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              guard let program else { return }
              program.weekdays = days
              program.durationMinutes = length
              program.advanceMinutes = reminder
              program.repeatStart = date.day
              program.repeatEnd = limit ? until.day : nil
              let cal = Calendar.current
              program.startMinutes =
                cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
              if workspace.save() { dismiss() }
            }.disabled(program == nil || (limit && until.day < date.day))
          }
        }
    }
  }
}

struct TodayWorkout: View {
  @Environment(\.records) var data
  @AppStorage(SessionDraft.key) var saved = Data()
  @State private var session: SessionDraft?
  @State private var schedule: TrainingProgram?
  var body: some View {
    let active = try? JSONDecoder().decode(SessionDraft.self, from: saved)
    let planned = data.programs.filter { data.occurrence($0, on: data.now) != nil }.sorted {
      $0.startMinutes < $1.startMinutes
    }
    Group {
      if active != nil || !planned.isEmpty {
        VStack(alignment: .leading, spacing: 12) {
          Label("Training", systemImage: "dumbbell").foregroundStyle(Color.command)
          if let active {
            Text(active.title).font(.title2.bold())
            Button("Resume workout") { session = active }.buttonStyle(CommandActionStyle())
          } else if let item = planned.first, let event = data.occurrence(item, on: data.now) {
            Text(item.name).font(.title2.bold())
            Text(
              "\(event.start.formatted(date:.omitted,time:.shortened)) · \(item.durationMinutes) min · \(item.slots.count) exercises"
            )
            Button("Start workout") { session = .routine(item, data: data) }.buttonStyle(
              CommandActionStyle())
            Button("Change schedule") { schedule = item }.buttonStyle(.borderless)
          }
        }.padding().background(
          Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
      }
    }.listRowSeparator(.hidden)
      .fullScreenCover(item: $session) { SessionComposer(draft: $0) }
      .sheet(item: $schedule) { TrainingSchedule(program: $0, date: data.now) }
  }
}

struct RecoveryView: View {
  @Environment(Workspace.self) private var workspace
  @Environment(\.records) private var data
  @State private var nights = [Date: Double]()
  @State private var imported: [ImportedWorkout]?
  @AppStorage(WorkoutLinks.key) private var links = Data()
  var body: some View {
    let health = workspace.health
    let reading = health.reading
    let interval = DateInterval(start: data.now.day.days(-6), end: data.now.day.days(1))
    let times = data.workouts.filter { interval.contains($0.start) }.map {
      $0.end.timeIntervalSince($0.start)
    }
    let external = WorkoutLinks.unique(imported ?? [], data, links)
    let seconds =
      times.reduce(0, +) + external.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    List {
      Section("Apple Health") {
        Text(health.usingSample ? "Sample readings" : health.status)
        if let last = health.lastSuccess { Text("Updated " + last.formatted()) }
        LabeledContent(
          "Sleep last night", value: reading.sleepMinutes.map { Metrics.duration(Int($0)) } ?? "—")
        LabeledContent(
          "Resting heart rate",
          value: reading.restingHeartRate.map { String(Int($0)) + " bpm" } ?? "—")
        NavigationLink("Manage sharing") { IntegrationsView() }
      }
      Section("Last 7 days") {
        if health.enabled && !nights.isEmpty {
          LabeledContent(
            "Average sleep",
            value: Metrics.duration(Int(nights.values.reduce(0, +) / Double(nights.count))))
          Chart((0..<7).reversed(), id: \.self) { n in
            let day = data.now.days(-n).day
            if let minutes = nights[day] {
              BarMark(x: .value("Day", day, unit: .day), y: .value("Hours", minutes / 60))
                .cornerRadius(4)
            }
          }.chartXScale(domain: interval.start...interval.end).foregroundStyle(Color.command).frame(
            height: 140)
          Text("Based on \(nights.count) nights with readings.").font(.caption)
        }
        LabeledContent("Training time", value: Metrics.duration(Int(seconds / 60)))
        LabeledContent("Workouts", value: String(times.count + external.count))
        if imported == nil { Text("Showing Limiqo workouts only.").font(.footnote) }
      }
    }.navigationTitle("Recovery").task(id: health.revision) {
      imported = nil
      nights = [:]
      if health.enabled {
        imported = health.reading.workouts.filter { interval.contains($0.start) }
        nights = await health.recentSleep(now: data.now)
      }
    }
  }
}
