import ActivityKit
import AppIntents
import Foundation

struct WorkoutStatus: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var started: Date
    var paused: Bool
    var rest: Date?
    var exercise: String
    var completed: Int
  }
  var session: UUID
}

struct RestControl: LiveActivityIntent {
  static var title: LocalizedStringResource = "Change workout rest"
  @Parameter(title: "Session") var session: String
  @Parameter(title: "Extend") var extend: Bool

  init() {}
  init(_ id: UUID, extend: Bool) {
    self.session = id.uuidString
    self.extend = extend
  }

  @MainActor func perform() async throws -> some IntentResult {
    #if !WORKOUT_WIDGET
      guard let bytes = UserDefaults.standard.data(forKey: SessionDraft.key),
        var draft = try? JSONDecoder().decode(SessionDraft.self, from: bytes),
        draft.id.uuidString == session, let end = draft.rest, end > Date()
      else { return .result() }
      draft.rest = extend ? end.addingTimeInterval(15) : nil
      UserDefaults.standard.set(try JSONEncoder().encode(draft), forKey: SessionDraft.key)
      WorkoutActivity.sync(draft)
    #endif
    return .result()
  }
}
