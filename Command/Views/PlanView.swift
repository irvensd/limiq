import SwiftUI

struct PlanView: View {
    @Environment(\.records) private var data
    @Environment(Workspace.self) private var workspace
    @State private var weekly = false
    @State private var picking = false
    @State private var timeline = false
    private var selected: Date { workspace.calendar.selectedDay }

    var body: some View {
        let days = (0..<7).map { selected.week.start.days($0) }
        List {
            VStack(spacing: 16) {
                Picker("Range", selection: $weekly) {
                    Text("Day").tag(false)
                    Text("Week").tag(true)
                }.pickerStyle(.segmented)
                HStack {
                    Button("Previous week", systemImage: "chevron.left") { move(-7) }.labelStyle(.iconOnly)
                    Spacer()
                    Button { picking.toggle() } label: {
                        Text(selected, format: .dateTime.month(.wide).year()).font(.headline)
                    }
                    Spacer()
                    Button("Next week", systemImage: "chevron.right") { move(7) }.labelStyle(.iconOnly)
                }
                if picking {
                    @Bindable var service = workspace.calendar
                    DatePicker("Choose day", selection: $service.selectedDay, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
                HStack(spacing: 2) {
                    ForEach(days, id: \.self) { day in
                        let chosen = day == selected.day
                        Button {
                            workspace.calendar.selectedDay = day
                            weekly = false
                        } label: {
                            VStack(spacing: 7) {
                                Text(day, format: .dateTime.weekday(.narrow)).font(.caption)
                                Text(day, format: .dateTime.day()).font(.body.weight(.semibold))
                                Circle().fill(chosen ? .white : Color.command).frame(width: 4, height: 4)
                                    .opacity(hasItems(day) ? 1 : 0)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .foregroundStyle(chosen ? Color.white : day == data.now.day ? .command : .primary)
                            .background(chosen ? Color.command : .clear, in: Capsule())
                        }
                        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }.padding(.vertical, 8).buttonStyle(.plain).listRowSeparator(.hidden)
            Section {
                Button(timeline ? "Hide timeline" : "Show timeline") { timeline.toggle() }
                    .accessibilityIdentifier("timelineToggle")
                NavigationLink("Availability") { AvailabilityEditor() }
                    .accessibilityIdentifier("planAvailability")
            }
            ForEach(weekly ? days : [selected.day], id: \.self) { day in
                let events = data.agenda(day)
                let deadlines = data.deadlines.filter { $0.due?.day == day }
                Section {
                    let load = data.load(on: day)
                    if timeline && day == selected.day {
                        DayTimeline(day: day, events: events, planned: data.tasks)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        CapacityStrip(load: load)
                        if load.scheduledOutside > 0 {
                            Text("\(Metrics.duration(load.scheduledOutside)) scheduled outside availability.").font(.footnote).foregroundStyle(.secondary)
                        }
                        if load.allDay > 0 { Text("\(load.allDay) all-day event\(load.allDay == 1 ? "" : "s").").font(.footnote).foregroundStyle(.secondary) }
                        if load.overloaded || load.conflicts > 0 {
                            NavigationLink {
                                DayCapacityView(day: day)
                            } label: {
                                Label(load.overloaded ? "This day is overloaded" : "Commitments overlap", systemImage: "exclamationmark.triangle")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }.padding(.vertical, 4)
                    if events.isEmpty && deadlines.isEmpty {
                        Text("No commitments").foregroundStyle(.secondary)
                    }
                    ForEach(events) { event in
                        let conflict = !event.allDay && events.contains {
                            $0.id != event.id && $0.conflicts(start: event.start, end: event.end)
                        }
                        TimelineRow(event: event, conflict: conflict)
                    }
                    if !deadlines.isEmpty {
                        Text("Deadlines").font(.subheadline.bold()).foregroundStyle(.secondary)
                        Text("A deadline is when the work is due. A planned time is when you intend to do it.")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach(deadlines) { TaskRow(task: $0) }
                    }
                } header: {
                    HStack {
                        Text(day, format: .dateTime.weekday(.wide).month().day()).font(.headline)
                        Spacer()
                        Button("Add block", systemImage: "plus.circle") {
                            workspace.editor = .block(day: day)
                        }.labelStyle(.iconOnly).font(.title3)
                    }.textCase(nil)
                }
            }
            Section { NavigationLink("Routines") { RoutineList() } }
            Section { CalendarControl() }
        }
        .listStyle(.plain)
        .commandScreen()
        .navigationTitle("Plan")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Today") { workspace.calendar.selectedDay = data.now.day; weekly = false }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu("Add", systemImage: "plus") {
                    Button("Time block", systemImage: "calendar.badge.plus") { workspace.editor = .block(day: selected) }
                    Button("Protected time", systemImage: "moon") {
                        workspace.editor = .block(day: selected, title: "Personal time", protected: true)
                    }
                    Button("Task with deadline", systemImage: "checklist") {
                        workspace.editor = .task(date: selected.at(17))
                    }
                }
            }
        }
    }
    private func hasItems(_ day: Date) -> Bool {
        !data.agenda(day).isEmpty || data.tasks.contains { $0.open && $0.due?.day == day }
    }
    private func move(_ days: Int) { workspace.calendar.selectedDay = selected.days(days) }
}

struct TimelineRow: View {
    @Environment(Workspace.self) private var workspace
    let event: Commitment
    var conflict = false
    var body: some View {
        if let block = event.block {
            Button { workspace.editor = .block(block, day: block.start) } label: { row }
                .buttonStyle(.plain)
                .swipeActions { Button("Delete", role: .destructive) { workspace.remove(block) } }
        } else { row }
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
            Capsule().fill(event.block?.area?.tint ?? Color.command).frame(width: 3)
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
