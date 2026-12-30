import SwiftUI

struct PlanView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    private enum Mode { case day, week, timeline }
    @State private var mode: Mode = .day
    private var weekly: Bool { mode == .week }
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("starter.plan.\(AppLaunch.storeName)") private var dismissedStarter = false
    @AppStorage(FirstStep.key) private var firstSteps = -1
    @State private var browsing = false
    @State private var picking = false
    @State private var showAvailability = false
    @State private var showCalendar = false
    @State private var workoutSchedule = false
    @State private var showRoutines = false
    @State private var capacityDay: Date?
    private var selected: Date { workspace.calendar.selectedDay }
    private var weekDays: [Date] { (0..<7).map { selected.week.start.days($0) } }
    private var shownDays: [Date] { weekly ? weekDays : [selected.day] }

    @Environment(\.usesVerticalToolbar) private var duo
    @State private var expanded = false

    private var duoPlan: some View {
        GeometryReader { proxy in
            let split = proxy.size.width >= 760 && !textSize.isAccessibilitySize
            HStack(spacing: 0) {
                if split {
                    ScrollView {
                        VStack(spacing: 14) {
                            planTitle(true)
                            monthPicker
                            Divider()
                            deadlines(selected)
                            routinesLink
                        }.padding(.horizontal, 22).padding(.vertical, 18)
                    }.frame(width: proxy.size.width * 0.44)
                    Divider().padding(.vertical, 18)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if split {
                            Text(weekly ? weekTitle : selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                .font(.title2.weight(.medium))
                        } else { planTitle(false) }
                        Picker("Plan view", selection: $mode) {
                            Text("Day").tag(Mode.day)
                            Text("Week").tag(Mode.week)
                            Text("Timeline").tag(Mode.timeline)
                        }.pickerStyle(.segmented)
                        if !split {
                            if picking { monthPicker } else { weekStrip }
                        }
                        Button("Schedule workout", systemImage: "dumbbell") { workoutSchedule = true }
                        if weekly {
                            summary(PlanTotals(days: shownDays, data: data))
                            ForEach(shownDays, id: \.self) { day in
                                Button(day.formatted(.dateTime.weekday(.wide).month().day())) {
                                    workspace.calendar.selectedDay = day
                                    mode = .day
                                }.font(CommandDesign.sectionTitle)
                                dayEvents(day, compact: false, suggest: false)
                                deadlines(day)
                                Divider()
                            }
                        } else {
                            dayEvents(selected, compact: !split && mode == .day, suggest: true)
                            if !split { Divider(); deadlines(selected) }
                        }
                        if !split { routinesLink }
                    }.padding(.horizontal, 22).padding(.vertical, 18)
                }.id(selected.day)
            }
        }
        .onChange(of: selected) { expanded = false }
    }

    private func planTitle(_ split: Bool) -> some View {
        HStack {
            Text("Plan").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
            Spacer()
            if split {
                Button("Today") { workspace.calendar.selectedDay = data.now.day; mode = .day }
            } else {
                Button { picking.toggle() } label: {
                    Text(selected.formatted(.dateTime.month(.abbreviated).year()))
                    Image(systemName: "chevron.down").font(.caption)
                }
            }
        }
    }

    private var monthPicker: some View {
        DatePicker("Choose day", selection: Binding(get: { selected }, set: {
            workspace.calendar.selectedDay = $0.day
            picking = false
        }), displayedComponents: .date).datePickerStyle(.graphical)
    }

    private var routinesLink: some View {
        Button { showRoutines = true } label: {
            HStack {
                Label("Routines", systemImage: "arrow.triangle.2.circlepath")
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }.frame(minHeight: 44)
        }.buttonStyle(.plain)
    }

    private func deadlines(_ day: Date) -> some View {
        let tasks = data.deadlines.filter { $0.due?.day == day.day }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Deadlines").font(CommandDesign.sectionTitle)
                Spacer()
                Button("Add deadline", systemImage: "plus") { workspace.editor = .task(date: day.at(17)) }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            if tasks.isEmpty { Text("No tasks due").foregroundStyle(Color.commandSecondary) }
            ForEach(tasks) { task in
                TaskRow(task: task, showArea: false).draggable(task.id.uuidString)
            }
        }
    }

    private func dayEvents(_ day: Date, compact: Bool, suggest: Bool) -> some View {
        let events = data.agenda(day)
        let load = data.load(on: day)
        let slots = day.day < data.now.day ? [] : load.windows.compactMap { $0.roundedStart(after: data.now) }
        let gap = suggest ? slots.first : nil
        let visible = compact && !expanded ? Array(events.prefix(4)) : events
        return VStack(alignment: .leading, spacing: 0) {
            if suggest {
                Button { capacityDay = day } label: {
                    PlanStrip(day: day, now: data.now, events: events, load: load)
                }.buttonStyle(.plain).padding(.vertical, 10)
                if mode == .timeline {
                    DayTimeline(day: day, events: events, planned: data.tasks).padding(.vertical)
                }
            }
            if load.conflicts > 0 || load.overloaded {
                Button { capacityDay = day } label: {
                    Label(load.conflicts > 0 ? "Commitments overlap" : "Day overloaded", systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(.red).frame(minHeight: 44)
                }
            }
            if events.isEmpty {
                if suggest {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Make time for a priority").font(.title2.weight(.medium))
                        Text("Choose a time block to get started.").foregroundStyle(Color.commandSecondary)
                        Button { workspace.editor = .block(day: day) } label: {
                            Label("Add time block", systemImage: "plus")
                        }.buttonStyle(CommandActionStyle()).padding(.vertical, 6)
                        Divider()
                        Text("Quick blocks").font(CommandDesign.sectionTitle)
                        quickBlock("Focus time", 30, day, slots)
                        quickBlock("Protected time", 60, day, slots)
                    }.padding(.top, 26)
                } else { Text("Nothing scheduled").foregroundStyle(.secondary) }
            } else {
                let index = gap.map { slot in visible.firstIndex { !$0.allDay && $0.start >= slot.start } ?? visible.count }
                ForEach(visible) { event in
                    if let gap, visible.firstIndex(where: { $0.id == event.id }) == index { opening(gap) }
                    PlanEventCard(event: event, conflict: conflicts(event, events), now: data.now, condensed: true)
                    Divider().padding(.leading, 91)
                }
                if let gap, index == visible.count, visible.count == events.count { opening(gap) }
                if visible.count < events.count {
                    Button("Show \(events.count - visible.count) more events") { expanded = true }.frame(minHeight: 44)
                }
            }
        }
    }

    private func opening(_ gap: TimeWindow) -> some View {
        let slot = TimeWindow(start: gap.start, end: min(gap.end, gap.start.addingTimeInterval(5400)))
        return Button { workspace.editor = .block(day: slot.start, title: "Focus time", slot: slot) } label: {
            AdaptiveHeader {
                Label { Text(slot.start..<slot.end, format: .interval.hour().minute()) } icon: { Image(systemName: "plus.circle") }
            } action: { Text("Block \(Metrics.duration(slot.minutes))") }
            .font(.subheadline.weight(.medium)).padding(.horizontal, 12).frame(minHeight: 46)
            .foregroundStyle(Color.planTeal).background(Color.planTeal.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).padding(.vertical, 5)
            .dropDestination(for: String.self) { ids, _ in
                guard let task = data.deadlines.first(where: { $0.id.uuidString == ids.first }) else { return false }
                propose(task, gap)
                return true
            }
    }

    private func propose(_ task: TaskItem, _ gap: TimeWindow) {
        let end = gap.start.addingTimeInterval(Double(max(1, task.minutes) * 60))
        guard end <= gap.end else { workspace.error = "This task needs a longer opening."; return }
        workspace.editor = .block(day: gap.start, title: task.title, slot: TimeWindow(start: gap.start, end: end))
    }

    private func quickBlock(_ title: String, _ minutes: Int, _ day: Date, _ slots: [TimeWindow]) -> some View {
        Button {
            let start = slots.first { $0.minutes >= minutes }?.start ?? day.at(9)
            let slot = TimeWindow(start: start, end: start.addingTimeInterval(Double(minutes * 60)))
            workspace.editor = .block(day: day, title: title, protected: minutes == 60, slot: slot)
        } label: {
            HStack {
                Label(title, systemImage: minutes == 60 ? "moon" : "timer")
                Spacer()
                Text(Metrics.duration(minutes)).foregroundStyle(.secondary)
                Image(systemName: "plus").foregroundStyle(Color.command)
            }.frame(minHeight: 44)
        }.buttonStyle(.plain).disabled(!slots.contains { $0.minutes >= minutes })
    }

    @ViewBuilder private var standard: some View {
        let totals = PlanTotals(days: shownDays, data: data)
        List {
            intro(totals)
            ForEach(shownDays, id: \.self) { day in
                let events = data.agenda(day)
                let deadlines = data.deadlines.filter { $0.due?.day == day }
                Section {
                    if weekly {
                        Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(CommandDesign.sectionTitle)
                            .planRow()
                    }
                    sectionHeader("Schedule", count: events.count, one: "event", many: "events", addLabel: "Add block") {
                        workspace.editor = .block(day: day)
                    }
                    if events.isEmpty {
                        Text("Nothing scheduled.").font(.subheadline).foregroundStyle(Color.commandSecondary).planRow()
                    }
                    ForEach(events) { event in
                        PlanEventCard(event: event, conflict: conflicts(event, events), now: data.now)
                            .swipeActions {
                                if let block = event.block {
                                    Button("Delete", role: .destructive) { workspace.remove(block) }
                                }
                            }
                            .planRow()
                    }
                    sectionHeader("Deadlines", count: deadlines.count, one: "item", many: "items", addLabel: "Add deadline") {
                        workspace.editor = .task(date: day.at(17))
                    }
                    if deadlines.isEmpty {
                        Text("No deadlines.").font(.subheadline).foregroundStyle(Color.commandSecondary).planRow()
                    }
                    ForEach(deadlines) { task in
                        TaskRow(task: task)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .planRow()
                    }
                }
            }
            Button("Schedule workout", systemImage: "dumbbell") { workoutSchedule = true }.planRow()
            Button { showRoutines = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text("Routines").font(.body.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                }
                .padding(16)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.pressed)
            .planRow()
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .scrollContentBackground(.hidden)
        .background(Color(.systemBackground))
        .commandScreen()
    }

    var body: some View {
        Group {
            if firstSteps >= 0 && !dismissedStarter && !browsing && mode == .day &&
                selected.day == data.now.day && data.agenda(selected).isEmpty &&
                data.committed(on: selected).isEmpty && data.routines.isEmpty {
                starterPlan
            } else if duo { duoPlan } else { standard }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !duo { CommandDate(title: weekly ? weekTitle : selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) }
            ToolbarItemGroup(placement: .topBarTrailing) { moreMenu; addMenu }
        }
        .navigationDestination(isPresented: $showAvailability) { AvailabilityEditor() }
        .sheet(isPresented: $workoutSchedule) { TrainingSchedule(program: nil, date: selected) }
        .navigationDestination(isPresented: $showRoutines) { RoutineList() }
        .navigationDestination(isPresented: Binding(get: { capacityDay != nil }, set: { if !$0 { capacityDay = nil } })) {
            DayCapacityView(day: capacityDay)
        }
        .sheet(isPresented: $showCalendar) {
            NavigationStack { IntegrationsView(showsDone: true, showsHealth: false) }
        }
    }

    private var starterPlan: some View {
        let load = data.load(on: selected)
        let slot = load.windows.compactMap { window -> TimeWindow? in
            let earliest = max(data.now.addingTimeInterval(60), window.start)
            let rounded = Date(timeIntervalSince1970: ceil(earliest.timeIntervalSince1970 / 900) * 900)
            let end = rounded.addingTimeInterval(1800)
            return end <= window.end ? TimeWindow(start: rounded, end: end) : nil
        }.first
        return StarterPage(title: "Plan", heading: slot == nil ? "Availability" : "Suggested block",
                           hint: "Suggestions use your working hours and protected time.", dismissed: $dismissedStarter) {
            Text(selected.formatted(.dateTime.month(.wide).year())).foregroundStyle(Color.command)
            weekStrip
            Text("Nothing scheduled today").font(.title2.bold())
            Text(load.available > 0 ? "\(Metrics.duration(load.available)) open in your working hours." : "No working time left today.")
                .font(.subheadline).foregroundStyle(Color.commandSecondary)
            StarterAction(title: "Schedule time", icon: "plus", primary: true) {
                workspace.editor = .block(day: selected)
            }
        } options: {
            if let slot {
                Label("Focus time", systemImage: "timer").foregroundStyle(Color.command)
                Text(slot.start.formatted(date: .omitted, time: .shortened) + " – " + slot.end.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline).padding(.vertical, 5)
                StarterAction(title: "Use this time", icon: "calendar.badge.plus", detail: "30 minutes") {
                    workspace.editor = .block(day: selected, title: "Focus time", slot: slot)
                }
            } else {
                StarterAction(title: "Edit working hours", icon: "clock") { showAvailability = true }
            }
            Divider()
            StarterAction(title: "View full schedule", icon: "calendar") { browsing = true }
        }
    }

    private func intro(_ totals: PlanTotals) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Plan").font(CommandDesign.pageTitle).accessibilityAddTraits(.isHeader)
            Picker("Plan view", selection: $mode) {
                Text("Day").tag(Mode.day)
                Text("Week").tag(Mode.week)
                Text("Timeline").tag(Mode.timeline)
            }
            .pickerStyle(.segmented)
            weekStrip
            if picking {
                @Bindable var service = workspace.calendar
                DatePicker("Choose day", selection: $service.selectedDay, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(8)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            summary(totals)
            if totals.overloaded || totals.conflicts > 0 {
                Button { capacityDay = selected.day } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(totals.overloaded ? (weekly ? "A day this week is overloaded" : "This day is overloaded") : "Commitments overlap")
                            .font(.subheadline.weight(.medium))
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.pressed)
            }
            if mode == .timeline {
                DayTimeline(day: selected.day, events: data.agenda(selected.day), planned: data.tasks)
                    .padding(16)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .planRow(top: 8, bottom: 8)
    }

    private var moreMenu: some View {
        Menu {
            Button("Today") { workspace.calendar.selectedDay = data.now.day; if weekly { mode = .day } }
            Button("Previous week") { move(-7) }
            Button("Next week") { move(7) }
            Button(picking ? "Hide calendar" : "Choose date") { picking.toggle() }
            Button("Availability") { showAvailability = true }
                .accessibilityIdentifier("planAvailability")
            Button("Apple Calendar") { showCalendar = true }
                .accessibilityIdentifier("planCalendar")
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityIdentifier("planMenu")
        .accessibilityLabel("More")
    }

    private var addMenu: some View {
        Menu {
            Button("Time block", systemImage: "calendar.badge.plus") { workspace.editor = .block(day: selected) }
            Button("Protected time", systemImage: "moon") {
                workspace.editor = .block(day: selected, title: "Personal time", protected: true)
            }
            Button("Task with deadline", systemImage: "checklist") {
                workspace.editor = .task(date: selected.at(17))
            }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("Add")
    }

    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(weekDays, id: \.self) { day in
                let chosen = day == selected.day
                Button {
                    workspace.calendar.selectedDay = day
                    if weekly { mode = .day }
                } label: {
                    VStack(spacing: 6) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.commandSecondary)
                        Text(day.formatted(.dateTime.day()))
                            .font(.body.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .foregroundStyle(chosen ? Color(uiColor: .systemBackground) : day == data.now.day ? Color.command : .primary)
                            .background(chosen ? Color(uiColor: .label) : Color.clear, in: Circle())
                        Circle().fill(Color.command).frame(width: 5, height: 5)
                            .opacity(hasItems(day) ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.pressed)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
            let x = drag.translation.width
            guard abs(x) > 52, abs(x) > abs(drag.translation.height) * 2 else { return }
            move(x < 0 ? 7 : -7)
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("planWeekStrip")
    }

    private func summary(_ totals: PlanTotals) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            layout {
                stat("Scheduled", totals.scheduled + totals.outside)
                stat("Open time", totals.open)
                stat("Unscheduled", totals.unscheduled)
            }.padding(.vertical, 4)
            if totals.total == 0 {
                Text("No availability is set for this \(weekly ? "week" : "day").")
            }
            if totals.outside > 0 {
                Text("\(Metrics.duration(totals.outside)) scheduled outside availability.")
            }
            if totals.allDay > 0 {
                Text("\(totals.allDay) all-day event\(totals.allDay == 1 ? "" : "s")")
            }
            Divider()
        }.font(.footnote).foregroundStyle(Color.commandSecondary)
    }

    private func stat(_ title: String, _ minutes: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption)
            Text(Metrics.duration(minutes)).font(.title3.weight(.medium)).monospacedDigit()
                .foregroundStyle(Color(uiColor: .label))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func sectionHeader(_ title: String, count: Int, one: String, many: String, addLabel: String, add: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            AdaptiveHeader {
                Text(title).font(CommandDesign.sectionTitle).accessibilityAddTraits(.isHeader)
            } action: {
                Text("\(count) \(count == 1 ? one : many)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.command)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.command.opacity(0.1), in: Capsule())
            }
            Button(action: add) {
                Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.pressed)
            .accessibilityLabel(addLabel)
        }
        .planRow()
    }

    private var weekTitle: String {
        let start = selected.week.start
        let end = start.days(6)
        return "\(start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private func hasItems(_ day: Date) -> Bool {
        !data.agenda(day).isEmpty || data.tasks.contains { $0.open && $0.due?.day == day }
    }

    private func conflicts(_ event: Commitment, _ events: [Commitment]) -> Bool {
        !event.allDay && events.contains { $0.id != event.id && $0.conflicts(start: event.start, end: event.end) }
    }

    private func move(_ days: Int) { workspace.calendar.selectedDay = selected.days(days) }


}

private struct PlanTotals {
    var scheduled = 0
    var open = 0
    var unscheduled = 0
    var total = 0
    var overloaded = false
    var conflicts = 0
    var outside = 0
    var allDay = 0

    init(days: [Date], data: Records) {
        for day in days {
            let load = data.load(on: day)
            scheduled += load.scheduled
            open += load.available
            unscheduled += load.estimated
            total += load.total
            conflicts += load.conflicts
            outside += load.scheduledOutside
            allDay += load.allDay
            overloaded = overloaded || load.overloaded
        }
    }
}

private struct PlanEventCard: View {
    @Environment(Workspace.self) private var workspace
    let event: Commitment
    var conflict = false
    let now: Date
    var condensed = false
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var editing = false

    var body: some View {
        Group {
            if let block = event.block {
                Button { workspace.editor = .block(block, day: block.start) } label: { row }
                    .buttonStyle(.pressed)
            } else if canEdit {
                Button { editing = true } label: { row }
                    .buttonStyle(.pressed)
                    .accessibilityIdentifier("editEvent \(event.id)")
            } else {
                row
            }
        }
        .sheet(isPresented: $editing) { NavigationStack { CalendarEventEditor(event: event) } }
    }

    private var canEdit: Bool { event.writable && !event.busy && !(event.externalID ?? "").isEmpty }

    @ViewBuilder private var row: some View {
        if condensed {
            let stack = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 10))
            stack {
                Text(event.allDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Color.commandSecondary)
                    .frame(minWidth: 75, alignment: .leading).fixedSize()
                HStack {
                    Capsule().fill(conflict ? Color.red : event.end <= now ? Color.secondary : Color.planTeal)
                        .frame(width: 3, height: 24)
                    Text(event.title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                        .foregroundStyle(event.end <= now ? Color.commandSecondary : .primary)
                    Spacer(minLength: 0)
                    if conflict { Image(systemName: "exclamationmark.triangle").foregroundStyle(.red) }
                    if event.protected { Image(systemName: "moon") }
                    if !event.allDay {
                        Text(Metrics.duration(Int(event.end.timeIntervalSince(event.start)/60)))
                            .font(.footnote).foregroundStyle(Color.commandSecondary).fixedSize()
                    }
                }
            }.frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
        } else { regularRow }
    }

    private var regularRow: some View {
        let live = !event.allDay && event.start <= now && now < event.end
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) :
            AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                if event.allDay {
                    Text("All day")
                } else {
                    Text(event.start, style: .time)
                    Text(event.end, style: .time).font(.caption).foregroundStyle(Color.commandSecondary)
                }
            }
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .frame(minWidth: 76, alignment: .leading).fixedSize()
            .padding(.top, 10)
            VStack(alignment: .leading, spacing: 5) {
                if live { Text("Now").foregroundStyle(Color.command).font(.caption.bold()) }
                Text(event.title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Circle().fill(event.tint).frame(width: 7, height: 7)
                    Text(subtitle)
                    if !event.allDay { Text("· \(span)") }
                }.font(.caption).foregroundStyle(Color.commandSecondary)
                if conflict {
                    Label("Overlap", systemImage: "exclamationmark.triangle")
                        .font(.caption.weight(.medium)).foregroundStyle(Color.command)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(live ? Color.command.opacity(0.09) : Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .leading) {
                if live { Capsule().fill(Color.command).frame(width: 3).padding(.vertical, 12) }
            }
        }.foregroundStyle(.primary).contentShape(Rectangle())
    }

    private var subtitle: String {
        if event.protected { return "Protected time" }
        if event.block == nil { return "Calendar event" }
        return event.block?.area?.name ?? "Time block"
    }

    private var span: String {
        let minutes = max(0, Int(event.end.timeIntervalSince(event.start) / 60))
        guard minutes >= 60 else { return "\(minutes)m" }
        return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }
}

private extension View {
    func planRow(top: CGFloat = 5, bottom: CGFloat = 5) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 20, bottom: bottom, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

struct CalendarEventEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    let event: Commitment
    @State private var title: String
    @State private var start: Date
    @State private var end: Date
    @State private var confirm = false

    init(event: Commitment) {
        self.event = event
        _title = State(initialValue: event.busy ? "" : event.title)
        _start = State(initialValue: event.start)
        _end = State(initialValue: event.end)
    }

    var body: some View {
        Form {
            TextField("Title", text: $title)
            DatePicker("Starts", selection: $start)
            DatePicker("Ends", selection: $end)
            if end <= start { Text("End must be after start.").foregroundStyle(.red) }
        }
        .navigationTitle("Calendar event")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Cancel") { dismiss() }
            Button("Update") { confirm = true }
                .disabled(title.trimmed.isEmpty || end <= start)
        }
        .confirmationDialog("Update this calendar event?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Update the calendar event") { save() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only this occurrence will change.")
        }
    }

    private func save() {
        do {
            try workspace.calendar.update(original: event, title: title.trimmed, start: start, end: end, confirmed: true)
            dismiss()
        } catch {
            workspace.error = error.localizedDescription
        }
    }
}

struct TimelineRow: View {
    @Environment(Workspace.self) private var workspace
    let event: Commitment
    var compact = false
    var agenda = false
    var featured = false
    var conflict = false
    @State private var editing = false
    private var canEdit: Bool { event.block == nil && event.writable && !event.busy && !(event.externalID ?? "").isEmpty }
    var body: some View {
        Group {
            if let block = event.block {
                Button { workspace.editor = .block(block, day: block.start) } label: { row }
                    .buttonStyle(.pressed)
                    .swipeActions { Button("Delete", role: .destructive) { workspace.remove(block) } }
            } else if canEdit {
                Button { editing = true } label: { row }.buttonStyle(.pressed)
            } else { row }
        }
        .sheet(isPresented: $editing) { NavigationStack { CalendarEventEditor(event: event) } }
    }
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder private var row: some View {
        if featured {
            VStack(alignment: .leading, spacing: 5) {
                Text(event.title).font(.title)
                Text(event.start..<event.end, format: .interval.hour().minute()).foregroundStyle(Color.commandSecondary)
            }.multilineTextAlignment(.leading).foregroundStyle(.primary)
        } else if agenda {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            layout {
                Text(event.allDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Color.commandSecondary)
                    .frame(minWidth: 76, alignment: .leading).fixedSize()
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.title).font(.body.weight(.medium))
                    if !event.allDay {
                        Text(Metrics.duration(Int(event.end.timeIntervalSince(event.start) / 60)))
                            .font(.subheadline).foregroundStyle(Color.commandSecondary)
                    }
                }
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 3) }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .multilineTextAlignment(.leading).contentShape(Rectangle())
        } else if compact {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text(event.allDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Color.commandSecondary)
                    .frame(minWidth: 77, alignment: .leading).fixedSize()
                Label(event.title, systemImage: "calendar").multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)
            }.frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).contentShape(Rectangle())
        } else {
            HStack(spacing: 14) {
                VStack(alignment: .trailing, spacing: 5) {
                    if event.allDay { Text("All day") }
                    else {
                        Text(event.start, style: .time).fontWeight(.semibold)
                        Text(event.end, style: .time).foregroundStyle(Color.commandSecondary)
                    }
                }
                .font(.footnote).monospacedDigit().frame(minWidth: 68, alignment: .trailing)
                .fixedSize(horizontal: true, vertical: false)
                Capsule().fill(event.tint).frame(width: 3)
                VStack(alignment: .leading, spacing: 5) {
                    Text(event.title).fontWeight(.medium).multilineTextAlignment(.leading)
                    Text(event.protected ? "Protected time" : (event.block == nil ? "Calendar event" : (event.block?.area?.name ?? "Time block")))
                        .font(.footnote).foregroundStyle(Color.commandSecondary)
                    if conflict { Label("Overlap", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 9).contentShape(Rectangle())
        }
    }
}

private struct DayTimeline: View {
    let day: Date
    let events: [Commitment]
    let planned: [TaskItem]

    var body: some View {
        let windows = AvailabilityStore.current.resolved(on: day, calendar: .current).windows
        VStack(alignment: .leading, spacing: 8) {
            Text("Green is available, purple is protected, and orange is scheduled. A teal dot is a planned task. Deadlines stay in the list and do not reserve time.")
                .font(.footnote).foregroundStyle(.secondary)
            ForEach(7..<22, id: \.self) { hour in
                HStack(spacing: 8) {
                    Text(day.at(hour), format: .dateTime.hour(.defaultDigits(amPM: .abbreviated)))
                        .font(.caption2.monospacedDigit())
                        .frame(width: 54, alignment: .trailing)
                        .foregroundStyle(.secondary)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(fill(hour, windows: windows))
                        .frame(height: 22)
                        .overlay(alignment: .leading) {
                            if let title = title(hour) {
                                Text(title).font(.caption2).lineLimit(1).padding(.horizontal, 6)
                            }
                        }
                        .overlay(alignment: .trailing) {
                            if plannedHere(hour) {
                                Circle().fill(Color.teal).frame(width: 8, height: 8).padding(.trailing, 6)
                            }
                        }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("dayTimeline")
    }

    private func overlaps(_ event: Commitment, _ hour: Int) -> Bool {
        guard !event.allDay, event.end > event.start else { return false }
        return event.start < day.at(hour + 1) && day.at(hour) < event.end
    }

    private func title(_ hour: Int) -> String? {
        events.first { overlaps($0, hour) }?.title
    }

    private func plannedHere(_ hour: Int) -> Bool {
        planned.contains { task in
            guard task.open, let planned = task.start(on: day) else { return false }
            return Calendar.current.component(.hour, from: planned) == hour
        }
    }

    private func fill(_ hour: Int, windows: [AvailabilityWindow]) -> Color {
        if events.contains(where: { overlaps($0, hour) && !$0.protected }) { return Color.orange.opacity(0.45) }
        if events.contains(where: { overlaps($0, hour) && $0.protected }) { return Color.purple.opacity(0.35) }
        switch shade(hour, windows) {
        case .protected: return Color.purple.opacity(0.28)
        case .professional, .personal, .strategic: return Color.green.opacity(0.2)
        case nil: return Color.secondary.opacity(0.08)
        }
    }

    private func shade(_ hour: Int, _ windows: [AvailabilityWindow]) -> AvailabilityKind? {
        let start = hour * 60
        let end = start + 60
        var open: AvailabilityKind?
        for window in windows {
            let covers = window.end > window.start
                ? window.start < end && start < window.end
                : window.end != window.start && (window.start < end || start < window.end)
            guard covers else { continue }
            if window.kind == .protected { return .protected }
            open = open ?? window.kind
        }
        return open
    }
}

private extension Color {
    static let planTeal = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .systemMint : UIColor(red: 0, green: 0.43, blue: 0.40, alpha: 1) })
}

extension TimeWindow {
    func roundedStart(after now: Date) -> TimeWindow? {
        let first = max(start, now)
        let rounded = Date(timeIntervalSince1970: ceil(first.timeIntervalSince1970 / 900) * 900)
        guard end.timeIntervalSince(rounded) >= 900 else { return nil }
        return TimeWindow(start: rounded, end: end)
    }
}

private struct PlanStrip: View {
    let day: Date
    let now: Date
    let events: [Commitment]
    let load: DayLoad
    var body: some View {
        let windows = AvailabilityStore.current.resolved(on: day, calendar: .current).windows.filter { $0.kind.opensTime }
        let timed = events.filter { !$0.allDay }
        let start = min(windows.map { day.at($0.start / 60) }.min() ?? day.at(9), timed.map(\.start).min() ?? day.days(1).day)
        let end = max(windows.map { $0.end <= $0.start || $0.end >= 1440 ? day.days(1).day : day.at(($0.end + 59) / 60) }.max() ?? day.at(18), timed.map(\.end).max() ?? day.day)
        let lower = max(day.day, start)
        let upper = min(day.days(1).day, end)
        let span = max(1, upper.timeIntervalSince(lower))
        let booked = load.scheduled + load.scheduledOutside
        VStack(spacing: 12) {
            AdaptiveHeader {
                Text(events.isEmpty ? "Nothing scheduled" : "\(Metrics.duration(booked)) scheduled")
            } action: {
                Text(load.total == 0 ? "No availability" : "\(Metrics.duration(load.total - load.scheduled)) free")
                    .foregroundStyle(Color.planTeal)
            }.font(.subheadline.weight(.medium))
            GeometryReader { geo in
                let scale = geo.size.width / span
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.16))
                    ForEach(timed) { event in
                        let x = max(0, event.start.timeIntervalSince(lower)) * scale
                        let right = min(span, event.end.timeIntervalSince(lower)) * scale
                        Capsule().fill(event.protected ? Color.secondary : Color.planTeal)
                            .frame(width: max(0, right - x)).offset(x: x)
                    }
                    if lower <= now && now < upper {
                        Rectangle().fill(Color.command).frame(width: 2, height: 18)
                            .overlay(alignment: .top) { Circle().fill(Color.command).frame(width: 6, height: 6) }
                            .offset(x: now.timeIntervalSince(lower) * scale - 1)
                    }
                }.frame(height: 9)
            }.frame(height: 9)
            HStack {
                ForEach(0..<4, id: \.self) { i in
                    if i > 0 { Spacer() }
                    Text(lower.addingTimeInterval(span * Double(i) / 3), style: .time)
                }
            }.font(.caption).foregroundStyle(Color.commandSecondary)
        }
    }
}
