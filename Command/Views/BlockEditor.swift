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
    @State private var confirmUnlink = false
    @State private var created: ScheduleBlock?

    init(block: ScheduleBlock?, day: Date, suggested: String = "", protected: Bool = false, slot: TimeWindow? = nil, linkedTime: TimeWindow? = nil) {
        self.block = block
        let proposed = day.day == Date.now.day ? Date.now.addingTimeInterval(600) : day.at(9)
        let start = linkedTime?.start ?? block?.start ?? slot?.start ?? Calendar.current.dateInterval(of: .minute, for: proposed)!.start
        _title = State(initialValue: block?.title ?? suggested)
        _start = State(initialValue: start)
        _end = State(initialValue: linkedTime?.end ?? block?.end ?? slot?.end ?? start.addingTimeInterval(3600))
        _area = State(initialValue: block?.area)
        _protected = State(initialValue: block?.protected ?? protected)
    }

    var body: some View {
        let valid = CalendarWrite.valid(title, start, end)
        let conflicts = data.schedule.filter {
            ((block ?? created) == nil || $0.block !== (block ?? created)) && $0.conflicts(start: start, end: end)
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
                    if workspace.calendar.missingLinks.contains(blockID) {
                        Text("The linked event is unavailable. Check your calendar before adding another copy.")
                        Button("Unlink calendar event") { confirmUnlink = true }
                            .confirmationDialog("Keep the block and remove its link? This leaves Apple Calendar unchanged.", isPresented: $confirmUnlink, titleVisibility: .visible) {
                                Button("Unlink") { workspace.calendar.unlink(blockID) }
                            }
                    } else {
                        Button("Update the calendar event") { confirmUpdate = true }
                            .disabled(!valid)
                            .accessibilityIdentifier("updateCalendar")
                    }
                } footer: {
                    Text("Limiqo changes a calendar only after you confirm.")
                }
            } else if workspace.calendar.enabled, !workspace.calendar.denied, !workspace.calendar.usingSample, workspace.calendar.calendars.contains(where: \.writable) {
                Section {
                    Button("Add to calendar") { confirmAdd = true }
                        .disabled(!valid)
                        .accessibilityIdentifier("addToCalendar")
                } footer: {
                    Text("Limiqo changes a calendar only after you confirm.")
                }
            }
            if let block {
                Section { DeleteAction(title: "Delete block") { workspace.remove(block, close: true) } }
            }
        }
        .navigationTitle(block == nil ? "New time block" : "Edit time block")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditActions(disabled: !valid) {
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
            Text(conflicts.isEmpty ? "This adds one event to the calendar you choose." : "This overlaps another commitment. Choose a calendar to save anyway.")
        }
        .confirmationDialog("Update the calendar event?", isPresented: $confirmUpdate, titleVisibility: .visible) {
            Button("Update the calendar event") { export(to: nil) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(conflicts.isEmpty ? "This saves the block and updates its linked event." : "This overlaps another commitment. Update anyway?")
        }
    }

    private func save() { _ = persist(close: true) }

    @discardableResult private func persist(close: Bool) -> ScheduleBlock? {
        guard CalendarWrite.valid(title, start, end) else { return nil }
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
        guard workspace.save(close: close) else {
            if created?.modelContext == nil { created = nil }
            return nil
        }
        return item
    }

    private func export(to calendarID: String?) {
        guard let item = persist(close: false) else { return }
        do {
            try workspace.calendar.export(title: item.title, start: item.start, end: item.end, calendarID: calendarID, blockID: item.id, confirmed: true)
        } catch {
            workspace.calendar.refresh()
            workspace.error = "Block saved in Limiqo. Calendar update failed. \(error.localizedDescription)"
        }
    }
}
