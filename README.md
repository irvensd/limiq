# Command

Offline personal planner for iOS 18+. Open `Command.xcodeproj`, choose the shared Command scheme and an iPhone simulator, and run. No account, external service, or package installation is required. Select a development team for a physical device.

## Architecture and data relationships

- SwiftUI tabs own independent navigation stacks. SwiftData queries provide live collections. View models derive the daily briefing and weekly report, coordinate edits and manage the focus clock. Editors use temporary state so Cancel never mutates a record.
- LifeArea is the organizational root and can be a strategic priority, ongoing responsibility, or hobby. Project, Goal, TaskItem and ScheduleBlock have optional area relationships. A task can link to one project and one goal in its area, or stand alone. Projects have a status of active, paused, completed, or parked, plus ordered milestones. Tasks store ordered subtasks. Areas keep notes and resources. Goals track measurable progress in user-defined units and can be pinned to Today.
- InboxItem stores a task, idea, note, or reminder until it is converted, scheduled, archived, or parked. Paused, completed, parked, and archived work stays out of active recommendations. Historical completions remain available to Review. Daily capacity is calculated from working hours, protected time, commitments, and task estimates.
- A completion retains the original TaskItem and creates one new occurrence for repeating work. Recurrence uses local calendar arithmetic, skipping missed instances. ScheduleBlock uses half-open intervals so adjacent meetings do not conflict. EventKit events are read-only, transient overlays. FocusSession stores actual elapsed seconds and its intended end to survive suspension and relaunch.
- Services isolate ranking, date arithmetic, local notifications, EventKit and first-run fixtures. Permissions are optional and requested in context. The app never syncs or sends data to a server. Sample records are tagged separately from user entries; remove them in Today → Settings.
- Unit tests exercise the domain services and persistence behavior. Each UI test uses its own named on-disk store, retained across relaunches within that test.

## V1.2 execution engine

Deterministic Swift rules over the local store. No model, network, or external API is involved.

- Affected files: `Records.swift`, `Planning.swift`, `Workspace.swift`, `CommandApp.swift`, `FirstRun.swift`, and the Today, Areas, Plan, Review, task, and focus views.
- New records: `DailyPlan` stores the ordered task IDs for one day. `Routine` stores a reusable checklist and its cadence. `RoutineLog` stores completion for a routine on a day. `TaskItem` gains an optional planned start, plan order, delegate name, and shelved flag. `FocusSession` stores the task it measured. `LifeArea` can be pinned. New properties have defaults, so an existing store migrates without copying or deleting records.
- Relationships: a daily plan refers to tasks by ID. A routine optionally belongs to an area. A log refers to a routine by ID. Delegated and shelved tasks remain stored and leave the active ranking. Routine logs never change goal values.
- Shared source of truth: `Ledger` decides which tasks belong to a day. `Capacity` calculates remaining open minutes, scheduled minutes inside and outside working hours, overlaps, and free windows. `Ranking` orders open tasks and explains each suggestion. `WeeklyReport` keeps measured focus separate from estimated task minutes and scheduled blocks.
- Risks: a saved plan is authoritative for that day, so a newly due task is appended rather than hidden. Strategic classification adds a small rank bonus and cannot outrank an overdue or critical task. Reordering areas is per classification group.
- Acceptance: remaining availability shrinks as the day passes and as events are added; focus time is not added to task estimates; Today, the briefing, and Review use the same committed-task count; a saved daily plan and a completed routine survive relaunch.

## V1.3 personal readiness

Audit before this release: the five tabs, SwiftData models, and V1.2 services were in place and covered by tests. Availability was still one work window for every day. Saving a daily plan wrote planned times without asking. Rescheduling also changed the deadline. Settings could not name the person, export data, or describe a real week. Calendar access was read-only and optional, which stays. No button was left without an action. New fields are not required in the store; availability, profile, and appearance live in UserDefaults so an existing store opens unchanged.

- AvailabilityPlan stores repeating windows, a rest-day mask, and date overrides. Professional, personal, and strategic windows are open time. Protected windows and protected commitments remove time. Overlapping windows and events are painted once. Overnight windows contribute to both calendar days. Remaining time starts at the current minute.
- A saved daily plan stores task order only. Placing a task in a window sets its planned time and leaves the deadline alone. Nothing moves unless the user chooses Tomorrow, Pick time, or a window.
- First launch with an empty store offers four optional steps: areas, classification, availability, and permissions, then an empty workspace or demonstration data. Skip creates the default areas and no examples. Existing stores skip onboarding. Removing demonstration data deletes only records marked as examples.
- Settings adds the display name, availability, appearance, calendar choice, export, and import. Import adds a copy after confirmation and does not delete local records.

## V1.4 experience redesign

The Areas tab is now Projects. Life areas remain the categories behind projects, goals, and tasks, and they are edited in Settings. No model was replaced. `Project` gained `resources` and `inheritsRole`, both with defaults, so an existing store opens without copying or deleting records.

- A new project follows its area’s classification. A project saved before this version keeps the designation it already stored until you choose “Same as area” or another designation. Strategic rank still cannot pass an overdue or critical task.
- The project list groups strategic, active, paused, someday, and completed work. Search and one filter cover the list. Opening a project shows its tasks, milestones, and notes. Editing, pausing, and parking live in the project menu. Task progress and milestone progress appear only when those records exist.
- Today leads with the next tasks, a shorter briefing, and a shorter overload warning. Open time explains the calculation and edits availability. Routines and pinned goals appear only when they exist.
- Capture saves text without an area, project, or deadline. Organizing still converts an inbox item into a task, reminder, note, or parked project.
- Plan keeps the agenda and can show an hourly timeline of availability, protected time, scheduled commitments, and planned tasks. Deadlines stay in the list. Apple Calendar remains read-only.
- Review answers what was finished, where the time went, and what needs attention. Estimated work, scheduled time, and measured focus stay separate. The older breakdown is under More detail.

## V1.7 workspace

The Projects tab is now Workspace. A new workspace shows Projects, Training, Goals, Routines, and Notes & Ideas. Any other folder is one you create. A folder can contribute deadlines and pinned entries to Today when you turn that on. Search on Today and Workspace reads what is stored on the phone. See `MODULES.md`.

- A module can be hidden, reordered, or pinned. Pins also appear on Today and Review.
- Export and import now include routines, routine logs, inbox items, focus sessions, and saved daily plans. Older files still import. Import adds copies and rewires their relationships. It does not replace what is already on the phone.
- Version 1.7.

## V1.8 connected life

Calendar and Apple Health read what is already on the phone. No account, paid API, or hosted backend was added. People and Money are still not screens.

- Apple Calendar stays read-only until you confirm an add or an edit. Command sees the calendars EventKit already has, including iCloud, Google, and Exchange. It does not sign in to Google itself. You can hide a calendar, show its events as Busy, and refresh when the app opens or the calendar store changes. A block and an exported event are not shown twice.
- Apple Health can show steps, walking and running distance, active energy, exercise minutes, sleep, heart rate, resting heart rate, heart rate variability, weight, and workouts. A missing reading stays blank. Command cannot tell whether Apple allowed the read. Imported workouts stay separate from sets you log. Matching one to a program records that choice only.
- Plan’s Apple Calendar menu chooses which calendars to show, their colors, and Busy. Connect Apple Health stays in Settings → Integrations. Health readings and calendar privacy choices are left out of backup files.
- A signed iPhone is required for real Health samples. The simulator reports Apple Health as unavailable. This iOS SDK does not offer HealthKit background delivery on iPhone. Command refreshes when you open it and watches for new samples while it is running.
- Version 1.8.

## V1.6 personal beta

Stabilization only. The tabs, models, and local store are unchanged. See `CHANGELOG.md` and `BETA_CHECKLIST.md`.

- A weekly time chart no longer crashes when two areas share a name.
- Finishing onboarding twice cannot insert a second set of areas.
- Moving a task onto a day that already has a saved plan keeps it on that plan. The deadline stays put.
- A failed export, import, or demonstration-data load explains the error. Saving availability refreshes open time immediately.
- Version 1.6. Install on an iPhone from Xcode after selecting your development team. No account, API, or backend is required.

## V1.5 polish

The five tabs and the local store are unchanged. This release tightens the screens and closes a few inconsistencies.

- Today groups the briefing, Plan my day, and an overload warning. A running focus session stays visible. Each statistic opens the screen that explains it. Lists keep extra room above the tab bar.
- Project rows show the area icon and color. Paused, parked, and completed projects use a quieter status mark. Goals and routines are on the Projects tab. Life areas stay in Settings.
- Converting one inbox item cannot insert a second task, project, or note.
- Plan shows available, open, scheduled, and unscheduled time as four readings. An overloaded day opens the calculation and the availability editor. Deadlines change only when a deadline is edited.
- Review restores the weekly completion ring, charts all seven days in tasks, and colors time by area. A task due earlier in the week appears as overdue and is not listed again as still due. The longer breakdown is a More detail screen.

## Using Command

- Tap the Focus ring on Today to start a session. Tap the ellipsis to change your daily target, manage access or remove sample data.
- Use View all for the complete task library, including unscheduled tasks. Swipe right on a task to complete or reopen it. Repeating tasks create the next occurrence when completed.
- Projects is the working list. Life areas, including archive and reorder, are in Today → Settings. Open a project to add a task or change its status.
- Capture saves to the inbox first. Use the item menu to turn an entry into a task, reminder or parked project.
- Plan shows time blocks and task deadlines separately. Optional Calendar access reads events already on the phone. Command adds or edits an event only after you confirm. It schedules the nearest 64 local alerts, including any running focus timer, and refreshes the queue as work changes. Apple Health, when you connect it on a signed iPhone, shows workouts on Today, Training, and Review without inventing sets.
- Review reports completions, deadlines still open, and focus for the selected week. Goals show their current measured values.
