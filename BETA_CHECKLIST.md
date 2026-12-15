# Command 1.6 personal beta

Use this on your own iPhone for seven ordinary days. Command stays on the device: no account, no paid API, and no hosted backend.

## Install from Xcode

The project is ready to run. Signing still needs your Apple ID once.

1. Open `Command.xcodeproj` and select the shared **Command** scheme.
2. Select the **Command** target, then **Signing & Capabilities**.
3. Leave signing on **Automatic**. Choose your Personal Team or developer team. The repository does not set `DEVELOPMENT_TEAM`, so this step is manual.
4. Connect an iPhone running **iOS 18 or later**. Command is iPhone only.
5. If the Mac asks, trust the phone. Select that iPhone as the run destination and press Run.
6. On the phone, if iOS blocks the app, open **Settings → General → VPN & Device Management** and trust the developer certificate.
7. Leave the existing app installed if you want the current data. The store name is `Command`. Deleting the app deletes that store.

Checked in this release:

- Display name: Command
- Bundle ID: `app.command.personal.Command`
- Version: 1.6 (build 1)
- Deployment target: iOS 18
- Device family: iPhone
- App icon: 1024×1024
- Launch screen: generated
- Calendar purpose string: present, read only
- Release configuration: compiled for a generic iPhone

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
- Allow calendar access, then deny or revoke it from Settings. Events you can read may show as overlaps. Command does not create or edit them.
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

The screen says it could not open Command. Leave the app installed and reopen it once. The store file is not deleted when opening fails. Reinstalling over the app in Xcode keeps the store. Deleting the app does not.
