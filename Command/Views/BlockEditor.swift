import SwiftUI

struct BlockEditor: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.records) private var data
    let block: ScheduleBlock?
    @State private var title: String
    @State private var start: Date
    @State private var end: Date
    @State private var area: LifeArea?
    @State private var protected: Bool
    @State private var confirm = false
    @State private var confirmAdd = false
    @State private var confirmUpdate = false
    @State private var created: ScheduleBlock?

    init(block: ScheduleBlock?, day: Date, suggested: String = "", protected: Bool = false, slot: TimeWindow? = nil) {
        self.block = block
        let proposed = day.day == Date.now.day ? Date.now.addingTimeInterval(600) : day.at(9)
        let start = block?.start ?? slot?.start ?? Calendar.current.dateInterval(of: .minute, for: proposed)!.start
        _title = State(initialValue: block?.title ?? suggested)
        _start = State(initialValue: start)
        _end = State(initialValue: block?.end ?? slot?.end ?? start.addingTimeInterval(3600))
        _area = State(initialValue: block?.area)
        _protected = State(initialValue: block?.protected ?? protected)
    }

    var body: some View {
        let conflicts = data.schedule.filter {
            (block == nil || $0.block !== block) && $0.conflicts(start: start, end: end)
        }
        Form {
            TextField("Block title", text: $title)
            Picker("Area", selection: $area) {
                Text("None").tag(nil as LifeArea?)
                ForEach(data.activeAreas) { Text($0.name).tag(Optional($0)) }
            }
            Section {
                DatePicker("Starts", selection: $start)
                    .onChange(of: start) { old, new in
                        end = new.addingTimeInterval(max(60, end.timeIntervalSince(old)))
                    }
                DatePicker("Ends", selection: $end)
                if end <= start { Text("End must be after start.").foregroundStyle(.red) }
                Toggle("Protected personal time", isOn: $protected)
            }
            if !conflicts.isEmpty {
                Section("Overlaps") {
                    ForEach(conflicts) { Label($0.title, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            if let blockID = block?.id ?? created?.id, workspace.calendar.isExported(blockID), workspace.calendar.enabled, !workspace.calendar.denied, !workspace.calendar.usingSample {
                Section {
                    Button("Update the calendar event") { confirmUpdate = true }
                        .accessibilityIdentifier("updateCalendar")
                } footer: {
                    Text("Command changes a calendar only after you confirm.")
                }
            } else if workspace.calendar.enabled, !workspace.calendar.denied, !workspace.calendar.usingSample, workspace.calendar.calendars.contains(where: \.writable) {
                Section {
                    Button("Add to calendar") { confirmAdd = true }
                        .accessibilityIdentifier("addToCalendar")
                } footer: {
                    Text("Command changes a calendar only after you confirm.")
                }
            }
            if let block {
                Section { DeleteAction(title: "Delete block") { workspace.remove(block, close: true) } }
            }
        }
        .navigationTitle(block == nil ? "New time block" : "Edit time block")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditActions(disabled: title.trimmed.isEmpty || end <= start) {
                if conflicts.isEmpty { save() } else { confirm = true }
            }
        }
        .confirmationDialog("Overlap another commitment?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Save anyway", action: save)
        }
        .confirmationDialog("Add this block to a calendar?", isPresented: $confirmAdd, titleVisibility: .visible) {
            ForEach(workspace.calendar.calendars.filter(\.writable)) { calendar in
                Button(calendar.title) { export(to: calendar.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This adds one event to the calendar you choose.")
        }
        .confirmationDialog("Update the calendar event?", isPresented: $confirmUpdate, titleVisibility: .visible) {
            Button("Update the calendar event") { export(to: "") }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func save() { _ = persist(close: true) }

    @discardableResult private func persist(close: Bool) -> ScheduleBlock? {
        let item: ScheduleBlock
        if let block {
            item = block
        } else if let created {
            item = created
        } else {
            item = ScheduleBlock(title.trimmed, start: start, end: end)
            workspace.context.insert(item)
            created = item
        }
        item.title = title.trimmed
        item.area = area
        item.start = start
        item.end = end
        item.protected = protected
        workspace.calendar.selectedDay = start.day
        guard workspace.save(close: close) else { return nil }
        return item
    }

    private func export(to calendarID: String) {
        guard let item = persist(close: false) else { return }
        do {
            try workspace.calendar.export(title: item.title, start: item.start, end: item.end, calendarID: calendarID, blockID: item.id, confirmed: true)
        } catch {
            workspace.error = error.localizedDescription
        }
    }
}
