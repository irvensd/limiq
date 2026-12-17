import SwiftUI

struct PlanView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var weekly = false
    @State private var picking = false
    @State private var timeline = false
    @State private var showAvailability = false
    @State private var showCalendar = false
    @State private var showRoutines = false
    @State private var capacityDay: Date?
    private var selected: Date { workspace.calendar.selectedDay }
    private var weekDays: [Date] { (0..<7).map { selected.week.start.days($0) } }
    private var shownDays: [Date] { weekly ? weekDays : [selected.day] }

    var body: some View {
        let totals = PlanTotals(days: shownDays, data: data)
        List {
            intro(totals)
            ForEach(shownDays, id: \.self) { day in
                let events = data.agenda(day)
                let deadlines = data.deadlines.filter { $0.due?.day == day }
                Section {
                    if weekly {
                        Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.title3.bold())
                            .planRow()
                    }
                    sectionHeader("Schedule", count: events.count, one: "event", many: "events", addLabel: "Add block") {
                        workspace.editor = .block(day: day)
                    }
                    if events.isEmpty {
                        Text("Nothing scheduled.").font(.subheadline).foregroundStyle(.secondary).planRow()
                    }
                    ForEach(events) { event in
                        PlanEventCard(event: event, conflict: conflicts(event, events))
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
                        Text("No deadlines.").font(.subheadline).foregroundStyle(.secondary).planRow()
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
            .buttonStyle(.plain)
            .planRow()
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .buttonStyle(.plain)
        .commandScreen()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showAvailability) { AvailabilityEditor() }
        .navigationDestination(isPresented: $showRoutines) { RoutineList() }
        .navigationDestination(isPresented: Binding(get: { capacityDay != nil }, set: { if !$0 { capacityDay = nil } })) {
            DayCapacityView(day: capacityDay)
        }
        .sheet(isPresented: $showCalendar) { NavigationStack { IntegrationsView(showsDone: true) } }
    }

    private func intro(_ totals: PlanTotals) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text(weekly ? weekTitle : selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                moreMenu
                addMenu
            }
            Picker("Range", selection: $weekly) {
                Text("Day").tag(false)
                Text("Week").tag(true)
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
                .buttonStyle(.plain)
            }
            if timeline {
                DayTimeline(day: selected.day, events: data.agenda(selected.day), planned: data.tasks)
                    .padding(16)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .planRow(top: 8, bottom: 8)
    }

    private var moreMenu: some View {
        Menu {
            Button("Today") { workspace.calendar.selectedDay = data.now.day; weekly = false }
            Button("Previous week") { move(-7) }
            Button("Next week") { move(7) }
            Button(picking ? "Hide calendar" : "Choose date") { picking.toggle() }
            Button(timeline ? "Hide timeline" : "Show timeline") { timeline.toggle() }
                .accessibilityIdentifier("timelineToggle")
            Button("Availability") { showAvailability = true }
                .accessibilityIdentifier("planAvailability")
            Button("Apple Calendar") { showCalendar = true }
        } label: {
            Image(systemName: "ellipsis").font(.title3.bold()).foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(Color(.secondarySystemBackground), in: Circle())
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
            Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.command, in: Circle())
        }
        .accessibilityLabel("Add")
    }

    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(weekDays, id: \.self) { day in
                let chosen = day == selected.day
                Button {
                    workspace.calendar.selectedDay = day
                    weekly = false
                } label: {
                    VStack(spacing: 6) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(day.formatted(.dateTime.day()))
                            .font(.body.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .foregroundStyle(chosen ? Color.white : day == data.now.day ? Color.command : .primary)
                            .background(chosen ? Color.command : Color.clear, in: Circle())
                        Circle().fill(Color.command).frame(width: 5, height: 5)
                            .opacity(hasItems(day) ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func summary(_ totals: PlanTotals) -> some View {
        let fraction = totals.total > 0 ? min(1, Double(totals.scheduled) / Double(totals.total)) : 0
        let notes = totals.total == 0 || totals.outside > 0 || totals.allDay > 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Ring(value: fraction, color: .command, width: 7)
                    VStack(spacing: 0) {
                        Text("\(plannedPercent(totals.scheduled, totals.total))%")
                            .font(.headline.weight(.bold)).monospacedDigit()
                        Text("Planned").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 78, height: 78)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(plannedPercent(totals.scheduled, totals.total)) percent planned")
                VStack(alignment: .leading, spacing: 10) {
                    stat("Scheduled", clock(totals.scheduled), "calendar")
                    stat("Open time", clock(totals.open), "clock")
                    stat("Unscheduled", clock(totals.unscheduled), "square.stack.3d.up")
                }
            }
            if notes {
                VStack(alignment: .leading, spacing: 2) {
                    if totals.total == 0 {
                        Text("No availability is set for this \(weekly ? "week" : "day").")
                    }
                    if totals.outside > 0 {
                        Text("\(clock(totals.outside)) scheduled outside availability.")
                    }
                    if totals.allDay > 0 {
                        Text("\(totals.allDay) all-day event\(totals.allDay == 1 ? "" : "s").")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func stat(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.command)
                .frame(width: 26, height: 26)
                .background(Color.command.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title).font(.subheadline)
            Spacer(minLength: 4)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func sectionHeader(_ title: String, count: Int, one: String, many: String, addLabel: String, add: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.title3.bold())
            Spacer(minLength: 8)
            Text("\(count) \(count == 1 ? one : many)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.command)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.command.opacity(0.1), in: Capsule())
            Button(action: add) {
                Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(.primary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(addLabel)
        }
        .padding(.top, 8)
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

    private func plannedPercent(_ scheduled: Int, _ total: Int) -> Int {
        guard total > 0 else { return 0 }
        return min(100, Int((Double(scheduled) / Double(total) * 100).rounded()))
    }

    private func clock(_ minutes: Int) -> String {
        let minutes = max(0, minutes)
        guard minutes >= 60 else { return "\(minutes)m" }
        return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }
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
    @State private var editing = false

    var body: some View {
        Group {
            if let block = event.block {
                Button { workspace.editor = .block(block, day: block.start) } label: { row }
                    .buttonStyle(.plain)
            } else if canEdit {
                Button { editing = true } label: { row }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("editEvent \(event.id)")
            } else {
                row
            }
        }
        .sheet(isPresented: $editing) { NavigationStack { CalendarEventEditor(event: event) } }
    }

    private var canEdit: Bool { event.writable && !event.busy && !(event.externalID ?? "").isEmpty }

    private var tint: Color {
        if event.protected { return .indigo }
        if let hex = event.colorHex, let color = Color(hex: hex) { return color }
        return event.block?.area?.tint ?? .command
    }

    private var row: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .trailing, spacing: 2) {
                if event.allDay {
                    Text("All day").font(.caption.weight(.semibold))
                } else {
                    Text(event.start, style: .time).font(.subheadline.weight(.semibold))
                    Text(event.end, style: .time).font(.caption).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .frame(width: 76, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(tint)
                .frame(width: 3, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if conflict {
                    Label("Overlap", systemImage: "exclamationmark.triangle")
                        .font(.caption2.weight(.medium)).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 4)
            if !event.allDay {
                Text(span)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(tint.opacity(0.14), in: Capsule())
            }
        }
        .padding(12)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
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
            Text("This changes the event on its calendar.")
        }
    }

    private func save() {
        do {
            try workspace.calendar.update(identifier: event.externalID ?? "", title: title.trimmed, start: start, end: end, confirmed: true)
            dismiss()
        } catch {
            workspace.error = error.localizedDescription
        }
    }
}

struct TimelineRow: View {
    @Environment(Workspace.self) private var workspace
    let event: Commitment
    var conflict = false
    @State private var editing = false
    private var canEdit: Bool { event.block == nil && event.writable && !event.busy && !(event.externalID ?? "").isEmpty }
    var body: some View {
        Group {
            if let block = event.block {
                Button { workspace.editor = .block(block, day: block.start) } label: { row }
                    .buttonStyle(.plain)
                    .swipeActions { Button("Delete", role: .destructive) { workspace.remove(block) } }
            } else if canEdit {
                Button { editing = true } label: { row }.buttonStyle(.plain)
            } else { row }
        }
        .sheet(isPresented: $editing) { NavigationStack { CalendarEventEditor(event: event) } }
    }
    private var row: some View {
        HStack(spacing: 14) {
            VStack(alignment: .trailing, spacing: 5) {
                if event.allDay { Text("All day") }
                else {
                    Text(event.start, style: .time).fontWeight(.semibold)
                    Text(event.end, style: .time).foregroundStyle(.secondary)
                }
            }
            .font(.footnote).monospacedDigit().frame(minWidth: 68, alignment: .trailing)
            .fixedSize(horizontal: true, vertical: false)
            Capsule().fill(event.colorHex.flatMap(Color.init(hex:)) ?? event.block?.area?.tint ?? Color.command).frame(width: 3)
            VStack(alignment: .leading, spacing: 5) {
                Text(event.title).fontWeight(.medium).multilineTextAlignment(.leading)
                Text(event.protected ? "Protected time" : (event.block == nil ? "Calendar event" : (event.block?.area?.name ?? "Time block")))
                    .font(.footnote).foregroundStyle(.secondary)
                if conflict { Label("Overlap", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            }
            Spacer(minLength: 0)
        }.padding(.vertical, 9).contentShape(Rectangle())
    }
}

private struct DayTimeline: View {
    let day: Date
    let events: [Commitment]
    let planned: [TaskItem]

    var body: some View {
        let windows = AvailabilityStore.current.resolved(on: day, calendar: .current).windows
        VStack(alignment: .leading, spacing: 8) {
            Text("Blue is available, indigo is protected, and orange is scheduled. A teal dot is a planned task. Deadlines stay in the list and do not reserve time.")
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
            guard task.open, let planned = task.planned, planned.day == day.day else { return false }
            return Calendar.current.component(.hour, from: planned) == hour
        }
    }

    private func fill(_ hour: Int, windows: [AvailabilityWindow]) -> Color {
        if events.contains(where: { overlaps($0, hour) && !$0.protected }) { return Color.orange.opacity(0.45) }
        if events.contains(where: { overlaps($0, hour) && $0.protected }) { return Color.indigo.opacity(0.35) }
        switch shade(hour, windows) {
        case .protected: return Color.indigo.opacity(0.28)
        case .professional, .personal, .strategic: return Color.command.opacity(0.2)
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
