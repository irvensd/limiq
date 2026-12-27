# Limiqo 2.0 beta checklist

Version 2.0 (build 1). Bundle ID `app.command.personal.Command`. iPhone only. iOS 18 or later. No account, paid API, or hosted backend.

## Signing

1. Open `Command.xcodeproj`, select the Command target, then Signing & Capabilities.
2. Leave signing on Automatic and choose a development team. The repository does not set `DEVELOPMENT_TEAM`.
3. The target uses `Command/Command.entitlements` for HealthKit and HealthKit background delivery. A free Personal Team usually cannot provision HealthKit. A paid team can.
4. The calendar purpose string and `NSHealthShareUsageDescription` are generated from the target build settings. Limiqo does not write health data, so there is no health-update purpose string.
5. Install from Xcode onto a physical iPhone. Leave the existing app in place if you want the current store. The store name is `Command`.

The simulator build signs with a fake team and can launch. It cannot return Apple Health samples. `HKHealthStore.isHealthDataAvailable()` is false there.

## What this release changes

- Settings → Integrations connects Apple Calendar and Apple Health. Calendar stays read-only until you confirm an add or an edit.
- Busy calendars hide the title and keep the time. Included calendars, including iCloud, Google, and Exchange accounts already on the phone, can be turned off.
- Today, Plan, and Review show calendar commitments and imported workouts only when that data exists.
- Training lists Apple Health workouts separately from sessions you log. Matching a workout does not fill in sets, reps, or weight.
- Backup files still omit calendar events. They also omit Health readings, imported workouts, calendar privacy, and workout match choices.

## Tests that need a signed iPhone

These were not run in the simulator:

- The system calendar prompt, then events from iCloud, Google, and Exchange, including a recurring event and an all-day event.
- Confirming “Add to calendar” on a writable calendar, then confirming an edit, and checking that the Limiqo block is not listed twice.
- Turning a calendar to Busy and confirming the title is hidden while the time still overlaps another commitment.
- The system Health prompt. After it, confirm the Integrations screen does not say that read access was granted.
- Steps, distance, active energy, exercise minutes, sleep, heart rate, resting heart rate, heart rate variability, weight, and a workout recorded by Apple Health or a watch. A type with no samples stays blank rather than zero.
- Overlapping sleep stages do not inflate the sleep total. Two copies of one workout count once.
- Revoke Health or Calendar access in Settings and confirm Limiqo leaves the related rows blank or shows the permission link.
- Training: an imported workout can be matched to a program or kept separate, and the logged session still has only the sets you entered.
- Leave the app and return. Calendar and Health refresh. Cold-launch with Health connected and verify a new sample updates while open. Disconnect during a refresh and verify readings stay cleared. Limiqo does not enable background delivery.

## Personal beta walkthrough

Use this on your own iPhone for seven ordinary days. Limiqo stays on the device: no account, no paid API, and no hosted backend.

## Install from Xcode

The project is ready to run. Signing still needs your Apple ID once.

1. Open `Command.xcodeproj` and select the shared **Command** scheme.
2. Select the **Command** target, then **Signing & Capabilities**.
3. Leave signing on **Automatic**. Choose your Personal Team or developer team. The repository does not set `DEVELOPMENT_TEAM`, so this step is manual.
4. Connect an iPhone running **iOS 18 or later**. Limiqo is iPhone only.
5. If the Mac asks, trust the phone. Select that iPhone as the run destination and press Run.
6. On the phone, if iOS blocks the app, open **Settings → General → VPN & Device Management** and trust the developer certificate.
7. Leave the existing app installed if you want the current data. The store name is `Command`. Deleting the app deletes that store.

Verify before release

- Display name: Limiqo
- Bundle ID: `app.command.personal.Command`
- Version: 2.0 (build 1)
- Deployment target: iOS 18
- Device family: iPhone
- App icon: 1024×1024
- Launch screen: generated
- Calendar purpose string: present, explains confirmed edits
- Release configuration: compile for a generic iPhone

A physical iPhone was not available for the install itself. The iPhone 15 Pro Max seen by this Mac was unavailable. Run from Xcode on your phone is the remaining step.

## What to confirm once

- The phone opens the data you already had. Tasks, projects, and plans are still there.
- Light mode, dark mode, and a larger text size stay readable. The title sits below the Dynamic Island. The last row of Today, Workspace, Plan, and Review can scroll above the tab bar.
- Today: open the briefing, Plan my day, and an overload warning if one is showing. Tap each statistic. Change an availability window, save, and confirm open time updates without waiting. Start a focus session, leave the app, come back, and confirm the session is still there until its end.
- Workspace: open Projects and add a task inside a project. Confirm the progress count. Pause and park a project. Open Goals and Routines from Workspace. In Workspace settings, hide one module, relaunch, and confirm it stays hidden. Life areas remain under Today → Settings.
- Capture: save a line with nothing else filled in. Dictate from the keyboard if you want. Convert one inbox item and confirm a single task, project, or note. Archive another item and restore it.
- Plan: read Available, Open, Scheduled, and Unscheduled. Switch the timeline. Open an overloaded day. Change a deadline only from the task editor and confirm the others stay put.
- Review: the completion ring, all seven days, and separate estimated work, scheduled time, and measured focus. An overdue task appears once. Open More detail.
- Complete a task, force-quit, relaunch, and confirm it stayed complete. Reopen it the same way.
- Export a file, then import it and confirm your original records are still there along with the copies.
- Allow calendar access, then deny or revoke it from Settings. Events you can read may show as overlaps. Limiqo adds or edits an event only after you confirm.
- Allow notifications. Put a reminder a minute ahead, leave the app, and confirm the alert arrives.

## Seven days

Use the app as the place you plan the day. Note anything that loses a task, changes a deadline on its own, or shows a number you cannot explain.

Each day:

- Capture what shows up, then organize or leave it in the inbox.
- Plan the day from Today and check the four time readings.
- Complete the work you actually finished, including a routine if you use one.
- Glance at Review at the end of the day.

After day seven:

- Relaunch and confirm the week’s completions, plans, and focus time are still there.
- Remove demonstration data only if you loaded it. Your own records and areas should remain.
- Write down any alert that failed, any screen that sat under the tab bar, and any number that disagreed with the day you lived.

## If the store will not open

The screen says it could not open Limiqo. Leave the app installed and reopen it once. The store file is not deleted when opening fails. Reinstalling over the app in Xcode keeps the store. Deleting the app does not.
