# Limiqo modules

Workspace is the second tab. It lists modules. It does not replace tasks, projects, goals, routines, or the scheduling services underneath them.

## What stays

SwiftData still stores LifeArea, Project, TaskItem, Goal, ScheduleBlock, FocusSession, InboxItem, DailyPlan, Routine, and RoutineLog. Ranking, capacity, the daily plan, reminders, and calendar reads are unchanged. A module reads those records. It does not keep a second copy of a task or a time block.

A new workspace shows Projects, Training, Goals, Routines, and Notes & Ideas. Notes & Ideas is a view of note and idea captures already in the inbox. Anything else is a folder the person creates, with the fields they choose. There is no built-in Sermon Studio.

## Catalog

`ModuleID` names the six built-in modules. `ModuleLayout` stores order, enabled, and pinned for each one. `ModuleStore` writes that layout to UserDefaults under `moduleLayout.<store name>`. A missing layout is the starter set: Projects, Training, Goals, Routines, and Notes & Ideas on. Nothing is pinned. Sermon Studio is not a module someone can turn on.

`normalized()` drops a duplicate id, appends an id the installed app knows about, and forces an unavailable module off. Turning a module off also clears its pin.

`ModuleBridge` builds two kinds of read-only output:

- A card: title, symbol, and a status counted from records that already exist.
- A signal: the task and block identifiers a module is interested in.

`merged` keeps the first copy of an identifier. A task linked to both a project and a goal can appear in two signals and still be one task in the merged list. No module inserts a task, a block, or a notification from this bridge.

Pins are status cards on Today and Review. `LifeEngine` adds a separate “Also today” section for commitments those cards and the existing Today sections are not already showing. An empty result hides the section. A future module adds a `TodaySource`. It does not get a new tab.

## Backup

`CommandSnapshot.covered` is the list of stored families the file carries: areas, projects, goals, tasks, blocks, routines, logs, inbox, focus sessions, daily plans, training records, sermon records, custom folders, entries, entry deadlines, and the Today switch for a folder. Older files omit later keys and still decode. Import still adds copies with new record identifiers. It does not delete or merge what is already on the phone.

Left out on purpose, in `CommandSnapshot.excluded`:

- Apple Calendar events stay on the device.
- Module layout, availability, the display name, calendar privacy, and workout matches stay in UserDefaults.
- Apple Health readings and imported workouts stay in memory and are not copied.
- A workout’s block id and a sermon delivery’s block id have no source id, so import leaves them unset.

Entry files written before deadlines existed omit `source` on an entry. They still import. A deadline is kept only when the entry in the file has a source id.

Copied relationships point at the new records:

- A routine log points at the copied routine. Step identifiers inside the routine are kept, so completed steps still match.
- An inbox item points at the copied area.
- A focus session points at the copied task when that task was in the file.
- A daily plan lists the copied task identifiers. If the file named tasks and none of them are in the file, that plan is not imported. An empty imported plan would hide the day’s real commitments.

Areas, projects, goals, tasks, and blocks import as they did before.

## Training Center

These records live in the local store. There is no server.

- **Program.** Name, goal text, weekday mask, and an optional area.
- **Template.** Ordered exercise slots inside a program. A slot stores the exercise id, planned sets, and planned reps or duration. It is not a task.
- **Exercise.** Name, movement notes, and the unit used for load.
- **Session.** One performed workout: start, end, program id, and an optional `TaskItem` id plus an optional `ScheduleBlock` id. The task is the commitment on Today. The block is the hour on Plan. The session does not duplicate either record.
- **Set.** Session id, exercise id, weight, reps, and completion. Sets are history, not tasks.
- **Personal record.** Exercise id, best value, and the session id that set it.

Today, when Training is pinned, shows the next session’s title and time. Plan shows the linked block through the existing agenda. Review counts planned programs, logged sessions, and total volume for the week, separate from measured focus and from Apple Health. A reminder uses the existing notification queue with an id prefixed `training.` so it cannot collide with a task id. Export adds these records to the snapshot with the same copy-and-remap rules. An Apple Health workout is not one of these records. It is not given sets, reps, or weight.

## Sermon Studio

Sermon Studio is not a workspace module and Capture does not offer a sermon idea. The records below stay in the store so an existing backup still restores. Search can open one. A person who wants a preaching folder creates a normal folder.

- **Sermon.** Title, scripture summary, stage, and an optional area. Stages are idea, research, outline, manuscript, ready, and delivered.
- **Scripture reference.** Sermon id, reference text, and a short note. Stored as text, not fetched from a service.
- **Outline section.** Sermon id, order, heading, and body.
- **Research note.** Sermon id and text. This is not an inbox item.
- **Manuscript.** Sermon id and text.
- **Delivery.** Sermon id, date, place, an optional `ScheduleBlock` id, and a local recording path or link string. Limiqo does not upload the recording.

Preparation tasks are normal `TaskItem` records whose notes or a stored task id list on the sermon points at them. Completing a task uses the existing completion path. A delivered sermon can leave a block on Plan. Review can count sermons delivered in the week without adding them to the task-completion ring. Capture can later file an inbox item into a sermon the way it already files a task or a project, once, so the inbox row is removed.

## Notes & Ideas

Notes and ideas are `InboxItem` values. The Workspace screen is a filtered searchable view of those captures. Organizing one uses the same inbox path as Capture. There is no second note store.

A folder you add is separate. It keeps the fields you name, such as Scripture, and the entries you write in those fields. Those records stay on the phone. “Show on Today” is off until the person turns it on. An entry can also store a due date, a scheduled time, a reminder, and a pin without becoming a task.

## Today and search

`LifeEngine` reads stored records and returns at most eight rows. It skips a task already in the top priorities, a commitment already in the first three events, and a second row with the same title. Folder rows appear only for a folder with Show on Today on, and only when the entry is overdue, due within two days, scheduled today or tomorrow, or pinned. Training adds the next session when it is today or tomorrow and that name is not already on the agenda or a pin. A logged session can add one progress row. An Apple Health workout from today can add one row when that title is not already shown. An empty result still hides the section.

Search is a field on Today and on Workspace. `LifeSearch` groups hits for tasks, projects, goals, notes, ideas, reminders, routines, training, sermons, folders, entries, and schedule blocks. A calendar event with the same title and start as a block is not a second hit. A future module adds a `SearchSource`. Sets, personal records, focus sessions, and daily plans are not their own rows. The session, the task, and the block are.

`ModuleContract.all` names training, sermon, people, money, and health. Training is the only one with a workspace screen. People, money, and the health workspace module have no records and no screens. Apple Health in Settings is a reader, not that module. None of them add a tab.

## Integrations

Settings → Integrations is the screen for Apple Calendar and Apple Health. Plan’s Apple Calendar menu opens calendar choice, colors, and Busy, and leaves Apple Health in Settings. Nothing else is offered on either screen.

Calendar discovery uses the calendars EventKit already has. iCloud, Google, and Exchange appear when the phone already has them. Limiqo does not add a Google sign-in. The default is read-only. Adding or editing an event requires a confirmation, and the calendar must allow changes. A busy calendar keeps the event time for conflicts and shows the title as Busy. Recurring events stay expanded by the system. All-day events do not count as overlaps. The app refreshes when it becomes active, when the selected day changes, and when EventKit posts a store change. A block exported to a calendar, or a block with the same title and start, is not shown again as a calendar event.

Apple Health uses HealthKit queries for the day’s cumulative steps, walking and running distance, active energy, and exercise minutes. Overnight sleep uses the longest sleep session from 6 PM the previous day until noon or the current time, whichever comes first. Limiqo clips asleep stages to that interval and merges overlaps. Gaps of 90 minutes or longer separate sessions. Awake gaps contribute no minutes. This estimate can miss daytime sleep and does not reproduce Apple Health’s total sleep metric. Heart rate for the day is an average. Resting heart rate, heart rate variability, and weight are the latest sample in the past week, or blank when there is none. Workouts keep the HealthKit identifier, the activity name, the source, and the duration. A second copy of the same workout is dropped. Missing data is left blank. A real zero from a statistics query can be shown. HealthKit does not tell the app whether a read was allowed, so the screen says that Limiqo asked, not that access was granted.

Limiqo refreshes on activation and registers foreground observers for all requested sample types once per connected session. Disconnect stops observation. Background delivery is not enabled. Reading real samples needs a signed iPhone and the HealthKit entitlement. The simulator reports that Apple Health is unavailable.

Training lists recent imports with dates. A matching program can start up to three hours before or after the recorded start. Review reads older weeks on demand by workout start date. Only the current week shows planned sessions because older versions of a program are not stored. A unique or ambiguous match to a planned program asks before it is stored. The stored choice is a program id. Logged sets stay on the session you entered. Review lists planned workouts, logged workouts, measured focus, and Apple Health workouts as separate lines, and only when there is something to count. The task ring does not include them.
