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

    init(block: ScheduleBlock?, day: Date, suggested: String = "", protected: Bool = false) {
        self.block = block
        let proposed = day.day == Date.now.day ? Date.now.addingTimeInterval(600) : day.at(9)
        let start = block?.start ?? Calendar.current.dateInterval(of: .minute, for: proposed)!.start
        _title = State(initialValue: block?.title ?? suggested)
        _start = State(initialValue: start)
        _end = State(initialValue: block?.end ?? start.addingTimeInterval(3600))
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
    }

    private func save() {
        let item = block ?? ScheduleBlock(title.trimmed, start: start, end: end)
        if block == nil { workspace.context.insert(item) }
        item.title = title.trimmed
        item.area = area
        item.start = start
        item.end = end
        item.protected = protected
        workspace.calendar.selectedDay = start.day
        workspace.save(close: true)
    }
}
