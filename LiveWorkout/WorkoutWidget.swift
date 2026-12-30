import ActivityKit
import SwiftUI
import WidgetKit

@main struct WorkoutWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WorkoutStatus.self) { context in
      VStack(alignment: .leading, spacing: 12) {
        Label("Limiqo", systemImage: "dumbbell.fill").foregroundStyle(.orange)
        HStack {
          VStack(alignment: .leading) {
            Text(context.state.exercise).font(.headline)
            Text("\(context.state.completed) sets complete").font(.caption)
          }
          Spacer()
          timer(context.state)
        }
        if let rest = context.state.rest, rest > Date() {
          HStack {
            Button(intent: RestControl(context.attributes.session, extend: true)) {
              Text("+15 seconds")
            }
            Spacer()
            Button(intent: RestControl(context.attributes.session, extend: false)) {
              Text("Skip rest")
            }
          }.buttonStyle(.bordered)
        }
      }.padding().privacySensitive()
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Text(context.state.exercise).lineLimit(1) }
        DynamicIslandExpandedRegion(.trailing) { timer(context.state) }
        DynamicIslandExpandedRegion(.bottom) { Text("\(context.state.completed) sets complete") }
      } compactLeading: {
        Image(systemName: "dumbbell.fill").foregroundStyle(.orange)
      } compactTrailing: {
        timer(context.state)
      } minimal: {
        Image(systemName: "dumbbell.fill")
      }
    }
  }
  @ViewBuilder func timer(_ state: WorkoutStatus.ContentState) -> some View {
    if state.paused {
      Text("Paused")
    } else if let rest = state.rest, rest > Date() {
      Text(timerInterval: Date()...max(rest, Date()), countsDown: true).monospacedDigit().frame(
        width: 58
      ).foregroundStyle(.orange)
    } else {
      Text(state.started, style: .timer).monospacedDigit().frame(width: 72)
    }
  }
}
