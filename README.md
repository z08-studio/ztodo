# Ztodo

Ztodo is a local macOS task planner from Z08 Studio. The SwiftUI workspace uses a native AppKit window and EventKit for calendar access. It runs on macOS 14 or later.

## Build and run

Use Xcode with a Swift 6 toolchain. There are no third-party package dependencies.

~~~sh
make test
make run
~~~

- `make app` builds a release bundle at `./Ztodo.app` and checks its signature.
- `./Scripts/build-app.sh debug` packages a debug build.
- The default is local ad hoc signing. Set `CODE_SIGN_IDENTITY` to use an installed signing identity. Distribution and notarization are separate steps.
- Open the app bundle for calendar access. The bundle includes the macOS permission description.

## Plan a day

Open **Today** (⌘1), **This Week** (⌘2) or **Tasks** (⌘3). Click **+ New task** on the right below the open tasks, or press ⌘N to jump to the input field. Press Return to save or Esc to cancel. Today and This Week default to today's date. Tasks and custom lists default to no date. Use the date button to choose a different day.

**Tasks** includes all tasks, including future and unassigned ones. Today and This Week include tasks planned for the period and tasks with an open step scheduled during it. A task appears once in each view. This Week groups by the first matching day. The week starts on Monday by default and can start on Sunday in Settings.

Create a list with ⇧⌘N. Use the list menu to rename or remove it. Removing a list keeps its tasks. Use ⌘F to search the current list, including titles and notes at both levels.

Click a task to open its details on the right. Select another row to switch tasks, or use the close button or Esc to return to the full list. Drag the divider to resize the panel and double-click it to restore automatic sizing. Edit the title, date, repeat rule and notes in the panel. Use the list menu at the top to move the task.

Enter a step and press Return. An unfinished step stays with its task while you switch between tasks in the same session. Drag its handle onto another step to take that position, or use **Move Up** and **Move Down**. The note and clock buttons edit each step independently. Step times are scheduled instants. Ztodo does not send notifications.

### Repeats

Choose daily, weekdays, weekly, monthly or yearly. Enabling repeats without a date starts today. Removing the date clears the repeat rule. Completing a repeating task keeps the completed occurrence and creates a fresh one, skipping missed dates. Only the new occurrence repeats. Reopening an older one leaves the next occurrence intact.

The new task keeps the list, notes and step order. Each step returns to open, and its time moves by the same number of calendar days as the task. Monthly and yearly repeats keep the original day when a shorter month forces a temporary adjustment.

## Calendars

1. Open **Settings → Calendars → Internet Accounts**. Add Google or Microsoft Exchange and enable Calendars. Verify that the desired calendars appear in [Apple Calendar](https://support.apple.com/guide/calendar/add-or-delete-calendar-accounts-icl4308d6701/mac). An account configured solely inside Outlook is unavailable to EventKit.
2. In Ztodo, choose **Allow Calendar Access** and grant full access. [EventKit requires full access](https://developer.apple.com/documentation/eventkit/accessing-the-event-store) to read events. No account sign-in or permissions are required for local tasks.
3. Select calendars to display. Ztodo fetches the current week for the selected calendars. Today filters events to the local day. Uncheck a calendar to hide it.
4. To copy a dated task or timed step, use the calendar button in its editor. Choose a selected writable calendar and confirm **Add Event**. A task gets an all-day event and a step gets 30 minutes. Each copy contains only its title and time. Edit or remove the copy in Calendar. Subsequent edits and repeat rules stay in Ztodo.

Google and Outlook availability depends on the calendars shared with macOS by the provider and account administrator. Ztodo has no direct OAuth login or background task sync. Calendar events stay in memory.

## Window and data

The title bar provides Pin (⌥⌘P), Reset Window (⌥⌘0) and Settings (⌘,). Reset centers the window and restores Zdraft's 60% width and height calculation, including its margins and title bar allowance. Minimum content size is 720 × 360 points. Drag the sidebar divider to resize it or double-click it to restore 224 points.

Tasks are saved atomically to `~/Library/Application Support/Ztodo/tasks.json`. Back up this file with Ztodo closed. If it fails to load, Ztodo offers **Show File** and **Retry** and blocks saves over the unreadable file. Appearance, window state and calendar selection are stored in macOS preferences.

## Verification

The core tests cover schedule boundaries, recurrence, daylight saving time, step order, list removal, file recovery and window geometry. App tests cover panel sizing, task selection, step drafts and drop targets. Calendar tests use a simulated service to check selection, denied access, export timing and write restrictions.

For an end-to-end calendar check, use a private test calendar in each provider. Confirm that events appear, deselection hides them, and a manually copied task and step arrive at the expected dates. Verify that a read-only calendar cannot be selected as a destination.
