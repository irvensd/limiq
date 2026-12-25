# Changelog

## 2.0 — Limiqo branding

- Updated the app name, welcome screen, Settings, permission text and accessibility labels to match limiqo.com.
- Exports use `Limiqo.json`. The backup format, bundle identifier and existing local store are unchanged.

## 2.0 — Today preview

- Today shows the next planned task once, with its estimate, area, and actions for focus and completion. Start focus uses the estimate within the timer’s 5–180 minute range.
- The task count opens the day planner. Tap the plus beside a suggestion to add it to the current plan. The agenda lists the next three commitments.
- Shared colors, typography, button styles and spacing support the updated dashboard. The landscape follows local time and appearance.


## 1.9 — Today and Capture preview

- Today separates planned work from suggested tasks. Plan my day and Today use the same suggestions. Tap the briefing for details or add a first task from the empty list.
- Capture keeps the latest saved item above the keyboard. Tap Open to organize it or keep typing to capture another item.
- Existing tasks, plans and inbox records use the same local store.

## 1.8 — Connected life

Calendar and Apple Health now feed the plan that is already on the phone. No new SwiftData models were added. People and Money were not added.

- EventKit still supplies every calendar the phone already has, including iCloud, Google, and Exchange. There is no Google sign-in. Access stays read-only until a confirmation adds or updates one event. Busy calendars keep the time and hide the title. A Command block and the event exported from it are not both shown.
- HealthKit reads steps, distance, active energy, exercise minutes, sleep, heart rate, resting heart rate, heart rate variability, weight, and workouts. Missing samples stay blank. Overlapping sleep is merged. Duplicate workouts are collapsed. Command does not claim that read access was granted, because HealthKit does not say.
- Imported workouts appear in Training with their source and duration. Matching one to a planned session stores that choice. It does not create sets, reps, or weight. Logged sessions stay the only place those numbers exist.
- Settings → Integrations shows the two native connections, the calendars you include, the last refresh, and the privacy choices. An integration with nothing to show stays off Today, Plan, and Review.
- Health readings, imported workouts, calendar privacy, and workout matches stay out of the backup file. Existing workout sessions are unchanged.
- This iOS SDK does not offer `HKHealthStore.enableBackgroundDelivery` on iPhone. Command refreshes Health when the app becomes active and registers observer queries while it is running. Real samples require a signed iPhone whose provisioning profile includes HealthKit. The simulator has no Health data.

## 1.7 — Workspace

The Projects tab is now Workspace. Projects, Goals, and Routines open from there. Training, Sermon Studio, and Notes & Ideas are recorded in the catalog and stay off. No new SwiftData models were added.

- Modules can be shown, hidden, reordered, and pinned. The choice is stored per store in UserDefaults. Pins also appear on Today and Review.
- A task that belongs to both a project and a goal is still one task. Module signals can mention it twice. A merged list keeps it once.
- Backup files now include routines, routine logs, inbox items, focus sessions, and saved daily plans. Relationships are remapped onto the copied records. A plan whose tasks are missing from the file is skipped so it cannot blank a day. Files written before this version still import.

The proposed Training, Sermon Studio, and Notes models are in `MODULES.md`. They are not implemented.

## 1.6 — Personal beta

Stabilization release. The five tabs, SwiftData models, and on-device store are unchanged. Command still works offline, with no account, paid API, or hosted backend.

### Issues discovered

**Critical.** None. The store is not wiped on launch, and ordinary use does not crash.

**High, fixed in this release.**

- Review’s time chart identified each bar by area name. Two areas with the same name crashed that screen.
- Finishing onboarding more than once could insert a second copy of the chosen areas.
- Moving a task onto a day that already had a saved plan removed it from the old plan and left it off the new one, so it disappeared from that day’s commitments. The deadline was never changed.
- Export, a failed file import, and a failed demonstration-data load failed silently.
- Saving availability waited on the 30-second clock before open time updated.
- An area color index outside the palette could crash the area editor.

**Medium, left as they are.**

- Export and import cover areas, projects, goals, tasks, and time blocks. Inbox items, routines, routine logs, focus sessions, and daily plans stay in the local store and are not in the file.
- Import adds copies. It does not merge, and a second import duplicates those copies.
- A saved daily plan stays the list for that day. A task that becomes due later is not added until you include it.
- A date can be marked as rest or returned to the weekly schedule. The editor does not set a custom window for a single date.
- Appearance and the display name are shared across stores. Availability, calendar choice, and onboarding completion are stored per store.
- Apple Calendar is read only. Events are loaded for the current week and the week you are viewing.
- If available-until is not after available-from during onboarding, that step saves no windows. Settings can add them afterward.

**Low.**

- Local notifications are capped at 64 pending alerts. The focus timer keeps the first slot.
- Rows pass under the floating tab bar while you scroll. The end of each list can scroll clear of it.
- A week interval falls back to seven days from the start of the day if the calendar cannot produce a week. That fallback is not expected on a normal iPhone calendar.

### Files changed

- `Command/Views/ReviewView.swift`
- `Command/Views/FocusView.swift`
- `Command/Views/AreaEditors.swift`
- `Command/ViewModels/Workspace.swift`
- `Command/Services/Planning.swift`
- `CommandTests/PlanningTests.swift`
- `Command.xcodeproj/project.pbxproj` (version 1.6)
- `README.md`
- `BETA_CHECKLIST.md`
- `CHANGELOG.md`

No SwiftData properties were added. Existing records stay in place.

### Issues resolved

- Weekly allocation bars use their own identity, so matching area names both appear.
- Onboarding records completion before it inserts areas, and a second finish does nothing.
- Reschedule removes the task from other days’ plans and adds it to the destination plan when that plan already exists. The deadline is untouched. A destination with no saved plan still uses the planned time.
- Export, import, and demonstration-data failures set the existing save alert.
- Saving availability updates the clock the dashboard already reads.
- Area colors wrap into the palette.

### Tests executed

Simulator: iPhone 17 Pro, `D8FE67A9-FBE4-4EF7-B74E-8C62E3B3DA19`.

- `CommandTests`: 30 tests, 0 failures. **TEST SUCCEEDED.** Includes the new checks for shared area names, a stored focus session, and reschedule onto an existing plan.
- `CommandUITests`: 10 tests, 0 failures, 356 seconds. **TEST SUCCEEDED.** Covers task create, edit, complete, and reopen; project create and progress; daily planning; availability; capture and inbox conversion; onboarding; all five tabs; settings, calendar control presence, and demonstration-data removal.
- Release compile for a generic iPhone, with code signing disabled so the compile could finish without a team: **BUILD SUCCEEDED.**

Not executed here: a signed install on a physical iPhone, the system permission prompts, live calendar events, and a notification delivered while the app is in the background. A physical iPhone 15 Pro Max was listed and unavailable.

### Known limitations

- Choose a development team in Xcode before installing on a phone. The project uses automatic signing and does not contain a team ID.
- Calendar access and notifications are optional. Command does not write calendar events.
- Real notification delivery, a denied-permission return from the Settings app, and background alerts need the physical device.
- The local store name is `Command`. Removing the app deletes that store.
