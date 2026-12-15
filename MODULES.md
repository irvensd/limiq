# Command modules

Workspace is the second tab. It lists modules. It does not replace tasks, projects, goals, routines, or the scheduling services underneath them.

## What stays

SwiftData still stores LifeArea, Project, TaskItem, Goal, ScheduleBlock, FocusSession, InboxItem, DailyPlan, Routine, and RoutineLog. Ranking, capacity, the daily plan, reminders, and calendar reads are unchanged. A module reads those records. It does not keep a second copy of a task or a time block.

Training, Sermon Studio, and Notes & Ideas are names in the catalog only. They have no screens and no stored records in this version. Workspace settings says they are not in this version. They cannot be turned on.

## Catalog

`ModuleID` names the six modules. `ModuleLayout` stores order, enabled, and pinned for each one. `ModuleStore` writes that layout to UserDefaults under `moduleLayout.<store name>`. A missing layout is the standard one: Projects, Goals, and Routines on, nothing pinned, unfinished modules off.

`normalized()` drops a duplicate id, appends an id the installed app knows about, and forces an unavailable module off. Turning a module off also clears its pin.

`ModuleBridge` builds two kinds of read-only output:

- A card: title, symbol, and a status counted from records that already exist.
- A signal: the task and block identifiers a module is interested in.

`merged` keeps the first copy of an identifier. A task linked to both a project and a goal can appear in two signals and still be one task in the merged list. No module inserts a task, a block, or a notification from this bridge.

Pins are the only module rows added to Today and Review. With nothing pinned, those screens look as they did before.

## Backup

`CommandSnapshot` now also carries routines, routine logs, inbox items, focus sessions, and daily plans. Older files omit those keys and still decode. Import still adds copies with new record identifiers. It does not delete or merge what is already on the phone.

Copied relationships point at the new records:

- A routine log points at the copied routine. Step identifiers inside the routine are kept, so completed steps still match.
- An inbox item points at the copied area.
- A focus session points at the copied task when that task was in the file.
- A daily plan lists the copied task identifiers. If the file named tasks and none of them are in the file, that plan is not imported. An empty imported plan would hide the day’s real commitments.

Areas, projects, goals, tasks, and blocks import as they did before.

## Training Center (not built)

Add these records only when the module is implemented. Until then the catalog entry stays unavailable.

- **Program.** Name, goal text, weekday mask, and an optional area.
- **Template.** Ordered exercise slots inside a program. A slot stores the exercise id, planned sets, and planned reps or duration. It is not a task.
- **Exercise.** Name, movement notes, and the unit used for load.
- **Session.** One performed workout: start, end, program id, and an optional `TaskItem` id plus an optional `ScheduleBlock` id. The task is the commitment on Today. The block is the hour on Plan. The session does not duplicate either record.
- **Set.** Session id, exercise id, weight, reps, and completion. Sets are history, not tasks.
- **Personal record.** Exercise id, best value, and the session id that set it.

Today, when Training is pinned, shows the next session’s title and time. Plan shows the linked block through the existing agenda. Review counts sessions and total volume for the week, separate from measured focus. A reminder uses the existing notification queue with an id prefixed `training.` so it cannot collide with a task id. Export adds these records to the snapshot with the same copy-and-remap rules.

## Sermon Studio (not built)

- **Sermon.** Title, scripture summary, stage, and an optional area. Stages are idea, research, outline, manuscript, ready, and delivered.
- **Scripture reference.** Sermon id, reference text, and a short note. Stored as text, not fetched from a service.
- **Outline section.** Sermon id, order, heading, and body.
- **Research note.** Sermon id and text. This is not an inbox item.
- **Manuscript.** Sermon id and text.
- **Delivery.** Sermon id, date, place, an optional `ScheduleBlock` id, and a local recording path or link string. Command does not upload the recording.

Preparation tasks are normal `TaskItem` records whose notes or a stored task id list on the sermon points at them. Completing a task uses the existing completion path. A delivered sermon can leave a block on Plan. Review can count sermons delivered in the week without adding them to the task-completion ring. Capture can later file an inbox item into a sermon the way it already files a task or a project, once, so the inbox row is removed.

## Notes & Ideas (not built)

Do not add a parallel note store. Notes and ideas are already `InboxItem` values. The module, when it is built, is a filtered searchable view of the inbox plus the convert, archive, and delete actions that already exist. Search matches text the user typed. Converting to a task or a project keeps the current one-time file path. Converting to a sermon waits until Sermon Studio exists and uses that same path. Categories, if needed, are a short label on the inbox item with a default, so older inbox rows remain valid.

## V1.8 sequence

1. Notes & Ideas as a Workspace view over the inbox. No new model. Turn that catalog entry on only when search and the existing convert actions are in that screen.
2. Training records, one session log, backup remap, and a pin that reads the next session. Turn the catalog entry on with that screen.
3. Sermon records, stages, backup remap, and task links. Turn that catalog entry on with that screen.
4. Only after a module can contribute real cards and signals should `ModuleID.available` return true for it.
