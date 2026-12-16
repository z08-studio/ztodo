# Ztodo

Ztodo is a local macOS task planner from Z08 Studio. The SwiftUI workspace uses a native AppKit window and connects directly to Google Calendar and Outlook Calendar. It runs on macOS 14 or later.

## Build and run

Use Xcode with a Swift 6 toolchain. There are no third-party package dependencies.

~~~sh
make test
make run
~~~

- `make app` builds a release bundle at `./Ztodo.app` and checks its signature.
- `./Scripts/build-app.sh debug` packages a debug build.
- The default is local ad hoc signing. Set `CODE_SIGN_IDENTITY` to use an installed signing identity. Distribution and notarization are separate steps.
- Open the app bundle to sign in to a calendar account. Local tasks work without signing in.

## Capture and plan

- **Tasks** (⌘3) is the library for every task, including tasks created in other views. Tasks and custom lists start new tasks without a date. Steps stay inside their parent task here.
- **This Week** (⌘2) starts new tasks in **Any day**. Assign a day when ready, or create a task directly in a dated board column.
- **Today** (⌘1) schedules new tasks for today. Everything scheduled for today also appears under today's date in This Week.

Click **Add a task** above the list or press ⌘N. In Today, the field sits directly below the timer. Type a title and press Return to save and start another task. Use the calendar to pick a different date for one task. Press Esc or click × to discard the draft.

Choose **From Tasks** in Today or This Week to open the full task library in the right panel. In Today, tasks already planned for this week appear first. Expand a task to see its steps, or search for a task or step directly. Completed tasks are grouped at the bottom.

Click **+** to add a task or step to Today or to **Any day** in This Week. In the search field, Return adds the first available match. The panel stays open so you can plan several items in a row. A checkmark means the item is already in the plan. Click the checkmark to remove it from the plan while keeping the original in Tasks. Select a row in the main view to open its details, or press Esc to close the panel.

List rows keep the title, schedule and step progress on one line. In a narrow window, select the row to see the full title and schedule. Click the step count to open the checklist in task details.

Use the sun and calendar on open rows in **Tasks**, custom lists or the **This Week** list. The same actions appear below the task title in details and in the right-click menu. The sun schedules the item for today. The calendar adds it to **Any day**. Choosing a date replaces a manual weekly addition. Weekly additions expire at the start of the next week. The week starts on Monday by default and can start on Sunday in Settings.

Click a highlighted sun or calendar again to remove the item from the plan. If both are highlighted, either button clears **Today** and **This Week** together. The original task stays in **Tasks** and keeps its custom list. Steps stay in their parent task. Removing a manual weekly addition preserves dates outside this week. Ztodo asks before clearing a repeat rule or a step’s execution time.

Click the **star** on an open task, its board card or its details to put it ahead of unstarred tasks. Starred tasks keep their relative order, including any steps planned with them. In **This Week**, priority applies within each day and **Any day**. Click the star again to restore the original order. A repeating task keeps its star on the next occurrence. Completed items stay sorted by completion time.

### Show completed items

Click anywhere on the green **Completed** row to show or hide finished tasks and steps. The count stays visible when collapsed. The row stays at the top while you scroll through completed items. During a search, the count reflects matching items.

Each list starts collapsed. **Today**, **This Week**, **Tasks** and each custom list remember your last choice on this Mac, including after you quit. In **This Week**, the list heading and the board footer control the same setting. Showing or hiding completed items leaves task status and daily progress unchanged.

### Plan individual steps

Click **Plan** beside a step to choose **Add to today**, **Add to this week**, **Choose Date…** or **Set Time…**. The button then shows the current plan. Click it again to change the schedule. For a timed step, choose **Change Date and Time…** to edit the time or clear it.

Each planned step has a separate row or board card. The bent arrow identifies the parent task. Select the step to jump to it in the task details. Completing it updates the original checklist and leaves the parent task open. Completing a parent hides its unfinished steps until you reopen it.

Hover over the sidebar counts for a breakdown. Tasks counts open tasks. Today and This Week count open tasks and individually scheduled steps.

### Organize the week

In **This Week**, choose **List** or **Board** next to search. Ztodo starts in List and remembers your choice. Switching views keeps your search and task details open. Board shows **Any day** and all seven days, including empty days. Use the arrows or scroll horizontally in a narrow window. **Today** brings today's column into view.

Click **New task** in a column to start a task there. Choose **Any day** for a task without a date. Drag an open card to another column or right-click a task or step and choose **Move to Day**. Moving a timed step keeps its local clock time. Moving a task leaves its steps in place. Moving back to **Any day** clears the date while keeping the item in this week. For repeating tasks or timed steps, first turn off the repeat rule or clear the execution time. Use **Completed** and **Calendar** at the bottom of the board to show or hide those entries.

Create a list with ⇧⌘N and choose one of eight colors. Right-click a list and choose **Edit List…** to change its name or color. The same color marks the list in the sidebar, task rows and board cards. Existing lists get colors automatically, saved on the next edit. Removing a list keeps its tasks. Use ⌘F to search the current list, including titles and notes at both levels.

Click a task to open its details on the right. Select another row to switch tasks, or use the close button or Esc to return to the full list. Drag the divider to resize the panel and double-click it to restore automatic sizing. Edit the title, date, repeat rule and notes in the panel. Use the list menu at the top to move the task.

Enter a step and press Return to save it and start the next one. An unfinished draft stays with its task while you switch tasks in the same session. Hover over a step to reveal the drag handle on the left, or choose **Move Up** or **Move Down** from **…**. Choose **… → Add Notes** to write a note. Click the note icon to show or hide it. Setting a step time alone does not start a timer or schedule an alert.

### Repeats

Select an open task and click **Repeat** beside its date. Set **From** to the earliest date you want, check the first three scheduled dates and click **Save**. The task moves to the first matching date. **Cancel** discards the edit.

- **Daily** repeats every day or every few days.
- **Weekdays** selects Monday through Friday. Click a day to customize this as a weekly schedule.
- **Weekly** lets you pick a weekday. Turn on **Multiple days** for combinations like Monday and Friday. Set the interval to 2 to repeat every other week.
- **Monthly** supports a specific date, the last day, or the first, second, third, fourth or last occurrence of a weekday.
- **Yearly** lets you choose a month and day. February 29 uses February 28 in non-leap years.

Daily, weekly, monthly and yearly intervals range from 1 to 99. Moving one occurrence preserves the series. Choose **Never** and **Turn Off** to keep the task and its date without repeating. Removing the date also clears the rule.

Completing a repeating task keeps the completed occurrence and creates the next one, skipping missed dates. Only the new occurrence repeats. Reopening an older one leaves the next occurrence intact.

The new task keeps the list, notes and step order. Each step returns to open. Step dates and times move by the same number of calendar days as the task. A manual **Any day** choice applies only to that occurrence. Monthly and yearly repeats keep the original day when a shorter month forces a temporary adjustment.

## Today overview

The panel above the Today list combines the countdown, task progress and local weather. On wider windows these sit side by side. Narrower windows place the summary below the timer. The progress ring counts each task and each independently scheduled step in Today once. Searching or hiding completed tasks leaves the daily totals unchanged.

When you first open **Today**, Ztodo asks macOS for your location to show current conditions and the next four days in local time. If you already chose a city, it stays selected. Click the weather area to see the full forecast, change units, refresh, or manage the location.

- **Choose city…** or **Change city…** lets you enter a name, press Return and pick a result. This works even if you decline location access. Ztodo saves the city and its latest forecast locally.
- **Use current location** switches back to automatic updates. If location access fails, your previous choice stays in place.
- **Turn off weather** clears the location and forecast and stops updates until you select a city or enable automatic location again.

Automatic mode requests a single location fix per refresh. Ztodo rounds coordinates to a 0.05° grid before querying Apple for the city name and [Open-Meteo](https://open-meteo.com/en/docs) for weather. Ztodo keeps the detected location and automatic forecast in memory only. Manual search sends the submitted city name to [Open-Meteo geocoding](https://open-meteo.com/en/docs/geocoding-api), which uses [GeoNames](https://www.geonames.org/). Forecasts for a manually chosen city use the coordinates from that search. Weather requests exclude tasks and calendars.

While Today is active, Ztodo checks for a refresh every five minutes and reuses a successful forecast for 30 minutes. After a network error, a warning marks the saved forecast until the next successful refresh or the start of the next day in that city. The timer and tasks work offline.

Weather data is displayed with rounded temperatures, optional Fahrenheit conversion and weather symbols under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The build uses Open-Meteo's [non-commercial endpoints](https://open-meteo.com/en/terms). Commercial distribution needs an appropriate [service plan](https://open-meteo.com/en/pricing) or a self-hosted service.

### Countdown timer

The countdown stays above the task list in **Today** as you scroll. Click the time field or the digits, type a positive whole number of minutes followed by `mins`, then press Return. The space before `mins` is optional. Use a leading `+` to add time.

| Input | Result |
| --- | --- |
| `50 mins` | Set the countdown to 50 minutes |
| `+5mins` | Add 5 minutes to the remaining time and keep a paused timer paused |

Press Esc to discard an edit. Invalid input leaves the countdown unchanged. The timer starts automatically unless **Start when a time is entered** is off. The default duration is 30 minutes. Click a shortcut to apply it with the same start preference. The ring shows the time remaining. Use **+5mins** to extend a session and reset to return to its original length.

Ztodo keeps the last 50 duration choices locally, independently of the session restore setting. **Your times** suggests up to six durations by frequency, with recent choices first for ties. Up to four appear directly in Today, with standard presets filling any gaps. Replaying a timer counts again. Pausing, resuming, adding time and counting down to a scheduled step do not add choices. Right-click a suggested time and choose **Remove from Your Times** to forget its uses. For more choices, open **Durations** in the Today timer’s options menu.

Use **Today** (⌘1) to start, pause or reset the timer. You can switch lists or close the main window while it runs. In other lists, click the remaining time in the title bar to return to Today. Clicking the menu bar countdown or a timer notification also brings Today forward.

In the **Today** list, click the timer icon beside a task or step to link it. Click its blue chain icon to unlink it. You can also use the row’s context menu, the timer button in task details or the **…** menu on a step. Link up to **three items** at once. A task and a separately linked step each use one slot. To replace one, unlink it first.

Click a name beside the countdown to select the item and open its details. A step opens inside its parent task. Ztodo stays in **Today** when the item or its parent is there. Otherwise it opens **Tasks**. This clears the current search and reveals a hidden completed row without changing the saved **Completed** preference. Hover over a name for its full title and, for a step, its parent task.

Links belong to the current countdown. Pausing, resuming and adding time before zero keep the links in order. With **Remember countdown when quitting** on, the same links return on relaunch if the countdown has time left.

A step scheduled within the next 99 hours, 59 minutes and 59 seconds also offers **Count Down to** its scheduled time. This starts a new countdown to that time, links the step and keeps other links. If three items are already linked, the action stays available for linked steps only. Editing the step later leaves the countdown alone.

At zero, the timer turns red and clears all links. Your current list, tasks, steps, dates and completion states stay unchanged. Restarting or adding five minutes after zero starts with no links. Linking a new item while the alert is visible prepares the next countdown and waits for you to press Start. You can also dismiss the alert in Today or from the title bar in other lists. The timer counts time asleep and, by default, time spent outside the app after quitting. On relaunch, an expired countdown shows zero without replaying the sound.

**Settings → Timer** controls automatic start, saving the timer, keeping the Mac awake, menu bar and Dock indicators, sound, volume, looping and Dock bounce. macOS notifications are opt-in. Enable them in the packaged app to schedule a local alert without task details. Sound and Dock bounce require Ztodo to be running.

## Calendars

1. Open **Settings → Calendars**. Choose **Sign In** beside Google Calendar or Outlook Calendar. If you see **Set Up**, configure the public client ID as described below.
2. Choose an account and grant access in the system browser. Use **Add Account** for additional accounts. Ztodo does not need macOS calendar access. After upgrading from the Apple Calendar integration, sign in and select calendars again. Existing events and local tasks stay in place.
3. Check the calendars you want in **Today** and **This Week**. Ztodo requests the current week of events for selected calendars, including recurring instances. It refreshes on launch, when you return to the app, and every five minutes while active. The refresh button in Settings fetches changes immediately.
4. For a dated task, click the calendar button in its editor. For a timed step, click its time and choose **Add to Calendar…**. Choose a selected writable calendar and confirm **Add Event**. A task gets an all-day event and a step gets 30 minutes. Notes and repeat rules stay in Ztodo. Edit or remove the one-time copy in Google Calendar or Outlook.
5. **Disconnect** removes the account, its local calendar selections and its refresh token from this Mac. To revoke the provider's grant as well, use the connected apps settings in your Google or Microsoft account.

Ztodo uses the system web authentication session with OAuth authorization codes, PKCE (S256) and a fresh state value. It keeps refresh tokens in the macOS login keychain. Access tokens and calendar events stay in memory. Account display names, public client IDs and selected calendar IDs are saved in macOS preferences.

### Configure OAuth for a build

Register each provider independently. Both use the Ztodo bundle ID `studio.z08.ztodo`. Only the public client IDs are needed.

- **Google** — Enable the [Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com), set up the consent screen, and add test users if the app is in testing. Create an [iOS OAuth client for macOS](https://developers.google.com/identity/sign-in/ios/start-integrating) in [Google Cloud](https://console.cloud.google.com/auth/clients) using the bundle ID. Ztodo derives the callback from the reversed client ID, for example `com.googleusercontent.apps.123-abc:/oauth2callback`. It requests the [calendar list and event scopes](https://developers.google.com/workspace/calendar/api/auth) `calendar.calendarlist.readonly` and `calendar.events` under `https://www.googleapis.com/auth/`.
- **Microsoft** — In [Microsoft Entra](https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade), register an app supporting accounts in any organizational directory and personal Microsoft accounts. Add the [iOS/macOS platform](https://learn.microsoft.com/en-us/entra/identity-platform/how-to-add-redirect-uri) with the bundle ID and check the redirect URI `msauth.studio.z08.ztodo://auth`. Add the delegated Microsoft Graph permission `Calendars.ReadWrite`. Ztodo requests `offline_access` to refresh the session.

Both providers use `openid`, `email` and `profile` for account identification. For a local build, paste the Google client ID or Microsoft application ID into **Settings → Calendars → Set Up** and save. To change a local ID, disconnect the accounts for that provider and use the sliders button beside **Sign In**.

For distribution, set either or both variables when packaging. A saved local ID takes precedence over the bundled value.

~~~sh
ZTODO_GOOGLE_CLIENT_ID="$GOOGLE_IOS_CLIENT_ID" \
ZTODO_MICROSOFT_CLIENT_ID="$MICROSOFT_APPLICATION_ID" make app
~~~

## Window and data

The title bar provides Pin (⌥⌘P), Reset Window (⌥⌘0) and Settings (⌘,). Reset centers the window and restores the default size at 60% of the available width and height, allowing for margins and the title bar. Minimum content size is 720 × 360 points. Drag the sidebar divider to resize it or double-click it to restore 224 points.

Press ⌘, to open **General**. Choose **General**, **Calendars** or **Timer** in the Settings sidebar. The sidebar and page title stay visible as you scroll. The window remembers its size and position. **Manage calendars** and **Timer Settings** open their respective pages directly.

The workspace follows the system appearance by default. Choose **Light** or **Dark** in **Settings → General** to override it. Turn off **Translucent panels** there to use solid surfaces. Ztodo also switches to solid surfaces when **Reduce transparency** or **Increase contrast** is on in macOS Accessibility settings.

Tasks are saved atomically to `~/Library/Application Support/Ztodo/tasks.json`. Back up this file with Ztodo closed. If it fails to load, Ztodo offers **Show File** and **Retry** and blocks saves over the unreadable file. Appearance, window state and calendar selection are stored in macOS preferences.

## Verification

The core tests cover schedule boundaries, recurrence, daylight saving time, step order, list removal, file recovery and window geometry. App tests cover panel sizing, task selection, step drafts, drop targets and color persistence for older lists. Timer tests cover minute entry, invalid input, extensions, pause, step deadlines, expiry, restoration and task links. Calendar tests simulate OAuth and provider responses to verify callback validation, token rotation, pagination, account isolation, event timing and write restrictions.

For an end-to-end check, sign in to both providers with private test calendars. Confirm that events appear, selection survives relaunch, and deselection hides events. Verify the dates of a copied task and step, then check that a read-only calendar cannot be selected as a destination. Disconnect one account and confirm the other continues to refresh.
