# zTodo

zTodo is a native task planner for macOS 14 or later from [z08 studio](https://z08studio.com/). Plan your week, schedule individual steps and focus on several tasks with a shared timer. Tasks and notes stay on your Mac. Connect Google Calendar or Outlook Calendar to see meetings alongside your work.

[Website](https://ztodo.app/) · [Build](#build-and-run) · [Plan tasks](#capture-and-plan) · [Timer](#countdown-timer) · [Calendars](#calendars) · [Privacy](https://ztodo.app/privacy/) · [MIT license](LICENSE)

![Today in zTodo with sample meetings, tasks and a running timer](Website/assets/today.webp)

## Build and run

Use Xcode with a Swift 6 toolchain. There are no third-party package dependencies. Local planning works immediately. To connect real calendar accounts in a build from source, [configure your own OAuth clients](#configure-oauth-for-a-build).

~~~sh
make test
make run
~~~

- `make app` builds a release bundle at `./zTodo.app` and checks its signature.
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

Click a highlighted sun or calendar again to remove the item from the plan. If both are highlighted, either button clears **Today** and **This Week** together. The original task stays in **Tasks** and keeps its custom list. Steps stay in their parent task. Removing a manual weekly addition preserves dates outside this week. zTodo asks before clearing a repeat rule or a step’s execution time.

Click the **star** on an open task, its board card or its details to put it ahead of unstarred tasks. Starred tasks keep their relative order, including any steps planned with them. In **This Week**, priority applies within each day and **Any day**. Click the star again to restore the original order. A repeating task keeps its star on the next occurrence. Completed items stay sorted by completion time.

### Show completed items

Completing a task plays a single chime. Reopening a task or checking off a step is silent. Turn off **Play a sound when completing a task** in **Settings → General** to mute it without changing timer alerts.

Click anywhere on the green **Completed** row to show or hide finished tasks and steps. The count stays visible when collapsed. The row stays at the top while you scroll through completed items. During a search, the count reflects matching items.

Each list starts collapsed. **Today**, **This Week**, **Tasks** and each custom list remember your last choice on this Mac, including after you quit. In **This Week**, the list heading and the board footer control the same setting. Showing or hiding completed items leaves task status and daily progress unchanged.

### Plan individual steps

Click **Plan** beside a step to choose **Add to today**, **Add to this week**, **Choose Date…** or **Set Time…**. The button then shows the current plan. Click it again to change the schedule. For a timed step, choose **Change Date and Time…** to edit the time or clear it.

Each planned step has a separate row or board card. The bent arrow identifies the parent task. Select the step to jump to it in the task details. Completing it updates the original checklist and leaves the parent task open. Completing a parent hides its unfinished steps until you reopen it.

Hover over the sidebar counts for a breakdown. Tasks counts open tasks. Today and This Week count open tasks and individually scheduled steps.

### Organize the week

In **This Week**, choose **List** or **Board** next to search. zTodo starts in List and remembers your choice. Switching views keeps your search and task details open. Board shows **Any day** and all seven days, including empty days. Use the arrows or scroll horizontally in a narrow window. **Today** brings today's column into view.

Click **New task** in a column to start a task there. Choose **Any day** for a task without a date. Drag an open card to another column or right-click a task or step and choose **Move to Day**. Moving a timed step keeps its local clock time. Moving a task leaves its steps in place. Moving back to **Any day** clears the date while keeping the item in this week. For repeating tasks or timed steps, first turn off the repeat rule or clear the execution time. Use **Completed** and **Calendar** at the bottom of the board to show or hide those entries.

Create a list with ⇧⌘N and choose one of eight colors. Right-click a list and choose **Edit List…** to change its name or color. The same color marks the list in the sidebar, task rows and board cards. Existing lists get colors automatically, saved on the next edit. Removing a list keeps its tasks. Use ⌘F to search the current list, including titles and notes at both levels.

Click a task to open its details on the right. Select another row to switch tasks, or use the close button or Esc to return to the full list. Drag the divider to resize the panel and double-click it to restore automatic sizing. Edit the title, date, repeat rule and notes in the panel. Use the list menu at the top to move the task.

Right-click a task and choose **Delete Task** or click the trash icon in its details. Tasks without steps are deleted immediately, including any notes. Click **Undo** in the five-second notice to restore the last deleted task. If a task has any steps, even completed ones, zTodo asks for confirmation first.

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

The Today header shows local weather and as many upcoming days as fit. The panel below it keeps **Focus** on the left, task progress in the middle and **Break** on the right. In a narrow window, click either time to reveal its controls.

The progress ring counts each task and each independently scheduled step in Today once. Searching or hiding completed tasks leaves the daily totals unchanged.

When you first open **Today**, zTodo asks macOS for your location to show current conditions and the next four days in local time. If you already chose a city, it stays selected. Click the weather area to see the full forecast, change units, refresh, or manage the location.

- **Choose city…** or **Change city…** lets you enter a name, press Return and pick a result. This works even if you decline location access. zTodo saves the city and its latest forecast locally.
- **Use current location** switches back to automatic updates. If location access fails, your previous choice stays in place.
- **Turn off weather** clears the location and forecast and stops updates until you select a city or enable automatic location again.

Automatic mode requests a single location fix per refresh. zTodo rounds coordinates to a 0.05° grid before querying Apple for the city name and [Open-Meteo](https://open-meteo.com/en/docs) for weather. zTodo keeps the detected location and automatic forecast in memory only. Manual search sends the submitted city name to [Open-Meteo geocoding](https://open-meteo.com/en/docs/geocoding-api), which uses [GeoNames](https://www.geonames.org/). Forecasts for a manually chosen city use the coordinates from that search. Weather requests exclude tasks and calendars.

While Today is active, zTodo checks for a refresh every five minutes and reuses a successful forecast for 30 minutes. After a network error, a warning marks the saved forecast until the next successful refresh or the start of the next day in that city. The timer and tasks work offline.

Weather data is displayed with rounded temperatures, optional Fahrenheit conversion and weather symbols under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The build uses Open-Meteo's [non-commercial endpoints](https://open-meteo.com/en/terms). Commercial distribution needs an appropriate [service plan](https://open-meteo.com/en/pricing) or a self-hosted service.

### Countdown timer

**Focus** starts at 30 minutes and **Break** at 10. Only one timer runs at a time. Choose a break of 5, 10, 15 or 20 minutes, or enter your own duration. Starting a break pauses Focus and preserves its remaining time and linked tasks and steps. Click ▶ on Focus to resume at any time, even during a break. **End** stops the break and leaves Focus paused.

By default, zTodo prompts you at zero and waits for you to start the next timer. Starting Break when Focus ends keeps unfinished items linked for the next round. To alternate automatically while zTodo is running, enable **Settings → Timer → Automatically switch between Focus and Break**. If you have a sound selected, it plays once at each switch.

Click either time field or the countdown digits in **Today**, enter whole minutes and press Return. You can still use the `mins` suffix. Press Esc to cancel. Invalid input leaves the current session unchanged. Tasks and steps link only to Focus.

| Input or action | Countdown | Linked tasks and steps |
| --- | --- | --- |
| `25` or a duration shortcut before starting | Set the first interval | Keep items selected in advance |
| `25` or a duration shortcut while running or paused | Replace the current interval, even for the same duration | Clear previous links and leave tasks unchanged |
| `+10` or **+5 mins** | Extend the current session, keeping a paused timer paused | Keep the current links |
| **Reset** | Stop and return to the starting duration | Clear all links |

Entering a duration or clicking a shortcut starts that timer unless **Start when a time is entered** is off. Each ring tracks time remaining across extensions.

When Focus is idle, up to four shortcuts show the most frequent durations, breaking ties by recency and filling gaps with presets. Click the Focus input to see distinct recent durations in order. Use the side arrows to see older choices. Right-click a duration and choose **Remove from Your Times** to forget it. zTodo stores the last 50 choices locally, independently of session restore. The history contains Focus durations only. Replaying a Focus timer counts again. Breaks, pausing, resuming, extending and counting down to a scheduled step do not add choices.

Use **Today** (⌘1) to start, pause or reset the timer. You can switch lists or close the main window while it runs. In other lists, click the remaining time in the title bar to return to Today. Clicking the menu bar countdown or a timer notification also brings Today forward.

In **Today**, click the timer icon beside a task or step to link it. Before you start, the row shows **Linked**. While the timer runs, a short purple bar sits just to the left of the countdown. Its dot moves toward the left as time runs out, in sync with the timer ring. Pausing turns the bar amber and freezes the dot. Narrow lists hide the digits first, then the bar, keeping the timer icon visible. Click the time or icon to unlink the item without stopping the timer.

Any number of open tasks and steps can share one countdown. Each has its own highlight. You can also link or unlink items from a row or board card’s context menu, the timer button in task details or the **…** menu on a step. To find an item outside the current view, right-click the countdown digits and choose its name under **Show linked items**.

Completing a linked task removes its timer and any links to its steps. Completing a step removes only that step’s link. The countdown continues for other linked items. Completing the last linked item returns the timer to its starting duration without a timer alert. Reopening an item leaves it unlinked. Manually unlinking the last item leaves the timer running independently.

A step scheduled within the next 99 hours, 59 minutes and 59 seconds offers **Count Down to** its scheduled time. This ends any current break. If Focus is idle, it keeps all previously selected tasks and steps. Replacing a running or paused Focus timer starts a new session linked only to the chosen step. Editing the step later leaves the countdown alone.

With manual switching, Focus turns red at zero and row highlights disappear. While the alert is visible, click **+5 mins** or enter a positive extension such as `+10` to continue with the unfinished items from this session. Restarting Focus, choosing a new Focus duration, linking a new item or dismissing the Focus alert clears the old selection. You can also dismiss the alert from the title bar in other lists. None of these actions marks a task complete.

The running timer counts time asleep. With **Remember countdown when quitting** on, both timers survive relaunch. If a timer expired while the app was closed, it shows zero without replaying the sound or automatically starting the next timer.

**Settings → Timer** controls automatic start, saving the timer, keeping the Mac awake, menu bar and Dock indicators, sound, volume, looping and Dock bounce. macOS notifications are opt-in. Enable them in the packaged app to schedule a local alert without task details. Sound and Dock bounce require zTodo to be running.

## Calendars

1. Open **Settings → Calendars** and choose **Sign In** beside Google Calendar or Outlook Calendar. If the button says **Set Up**, configure a public client ID using the instructions below. Use **Add Account** to connect another account.
2. Approve read access in the system browser, then check the calendars you want to see. zTodo reads the current week, including recurring meetings. **Today** shows events overlapping the local day. **This Week** shows the full week in both List and Board. Meetings are separate from tasks and do not count towards completion.
3. zTodo refreshes on launch, on activation or wake when data is over 30 seconds old, and about every five minutes while running. Use the refresh button in Settings for an immediate check. A successful refresh picks up additions, moves and cancellations. During a temporary outage, an alert identifies potentially stale results. The last successful events for the current week remain visible in memory.
4. Click **+** beside a meeting or right-click it in the weekly board to create a follow-up task. Edit the suggested title and date, then choose **Create Task**. The local task survives later changes and cancellations.
5. To copy a dated task or timed step, choose **Add to Calendar…** and select a calendar you can edit. The first export asks for separate authorization with that account. Only **Add Event** sends the title and time. A task becomes an all-day event and a step gets 30 minutes. Notes and repeat rules stay on the Mac. Changes to the copy and the task are independent.
6. **Disconnect** removes the account, selection and refresh token from this Mac. For Google, it also requests [revocation](https://developers.google.com/identity/protocols/oauth2/native-app#tokenrevoke) across the app’s Google project for that account. If revocation fails, remove the app under [Google Account connections](https://myaccount.google.com/connections). For Outlook, use the connected apps settings in your Microsoft account to withdraw consent.

zTodo connects directly to the providers using the system browser, OAuth authorization codes, PKCE (S256) and a fresh state value. Refresh tokens are stored in the macOS login keychain. Access tokens and fetched events stay in memory. The app saves account labels, identifiers, the export permission flag and selected calendar IDs in local preferences. A follow-up task you confirm is saved with your other tasks. No zTodo server or macOS Calendar permission is required.

### Configure OAuth for a build

Forks and development builds can register their own clients. The bundle ID is `studio.z08.ztodo`. Both providers use `openid` and `email` for account identification. Use native public clients and keep client secrets and tokens out of the source tree and application bundle.

- **Google** — Enable the [Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com), set up the consent screen and add test accounts. Create an [iOS OAuth client for macOS](https://developers.google.com/identity/sign-in/ios/start-integrating) in [Google Cloud](https://console.cloud.google.com/auth/clients) with the bundle ID. The callback uses the reversed client ID, for example `com.googleusercontent.apps.123-abc:/oauth2callback`. Declare the [Calendar scopes](https://developers.google.com/workspace/calendar/api/auth) under `https://www.googleapis.com/auth/`. Initial sign-in requests `calendar.calendarlist.readonly` and `calendar.events.readonly`. Optional export requests the list scope and `calendar.events` in a fresh authorization flow. External apps in Testing generally require [sign-in again after seven days](https://developers.google.com/identity/protocols/oauth2#expiration). Use a separate production project and complete the [verification process](https://developers.google.com/identity/protocols/oauth2/production-readiness/sensitive-scope-verification) before public distribution.
- **Microsoft** — In [Microsoft Entra](https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade), register an app supporting accounts in any organizational directory and personal Microsoft accounts. Add the [iOS/macOS platform](https://learn.microsoft.com/en-us/entra/identity-platform/how-to-add-redirect-uri) with the bundle ID and verify the redirect URI `msauth.studio.z08.ztodo://auth`. Use delegated Microsoft Graph permissions `Calendars.ReadBasic`, `openid`, `email` and `offline_access`. Optional export requests `Calendars.ReadWrite` [dynamically](https://learn.microsoft.com/en-us/entra/identity-platform/consent-types-developer). Organization policies may require administrator approval.

For a local build, enter a public client ID in **Settings → Calendars → Set Up**. To change it, disconnect accounts for that provider and use the sliders beside **Sign In**. New connections prefer an explicit local ID, then the bundled ID, then an existing account's ID. Reconnecting or authorizing export always uses the original account and client ID. To move an account to a new client, disconnect it and sign in again.

For repeated builds, place only a public ID on one line in an ignored file at `.calendar-ids/google` or `.calendar-ids/microsoft`. Packaging variables override these files. Set a variable to an empty string to exclude that provider’s ID.

~~~sh
ZTODO_GOOGLE_CLIENT_ID="$GOOGLE_IOS_CLIENT_ID" \
ZTODO_MICROSOFT_CLIENT_ID="$MICROSOFT_APPLICATION_ID" make app
~~~

## Website

The homepage and privacy policy for https://ztodo.app/ live in `Website/`. The static files require no build step, credentials or third-party scripts. To preview them from the repository root, serve just that directory.

~~~sh
python3 -m http.server 4371 --bind 127.0.0.1 --directory Website
~~~

Open [the local homepage](http://127.0.0.1:4371/) and [privacy policy](http://127.0.0.1:4371/privacy/). The screenshots show the native app with fictional tasks and accounts. The landscape is an original AI-generated illustration. The repository link uses the Invertocat from the [GitHub Brand Toolkit](https://brand.github.com/foundations/logo). Use synthetic data when refreshing the screenshots.

Before publishing, review the privacy and contact details, check the availability statement against the actual release, and verify the domain and both public URLs before entering them in Google Auth Platform. Deploy only the contents of `Website/`.

## Window and data

The title bar provides Pin (⌥⌘P), Reset Window (⌥⌘0) and Settings (⌘,). Reset centers the window and restores the default size at 60% of the available width and height, allowing for margins and the title bar. Minimum content size is 720 × 360 points. Drag the sidebar divider to resize it or double-click it to restore 224 points.

Press ⌘, to open **General**. Choose **General**, **Calendars** or **Timer** in the Settings sidebar. The sidebar and page title stay visible as you scroll. The window remembers its size and position. **Manage calendars** opens the Calendars page directly.

The workspace follows the system appearance by default. Choose **Light** or **Dark** in **Settings → General** to override it. Turn off **Translucent panels** there to use solid surfaces. zTodo also switches to solid surfaces when **Reduce transparency** or **Increase contrast** is on in macOS Accessibility settings.

Tasks are saved atomically to `~/Library/Application Support/Ztodo/tasks.json`. Back up this file with zTodo closed. If it fails to load, zTodo offers **Show File** and **Retry** and blocks saves over the unreadable file. Appearance, window state and calendar selection are stored in macOS preferences.

## Verification

Use fictional tasks, accounts and meeting details in tests, screenshots and bug reports. Keep real calendar data, OAuth callbacks, tokens and signing keys out of patches and issue descriptions.

The core tests cover schedule boundaries, recurrence, daylight saving time, step order, list removal, file recovery and window geometry. App tests cover panel sizing, task selection, step drafts, drop targets and color persistence for older lists. Timer tests cover minute entry, invalid input, extensions, pause, step deadlines, expiry, restoration and task links. Calendar tests simulate OAuth and provider responses to verify callback validation, token rotation, pagination, account isolation, event timing and write restrictions.

For an end-to-end check, sign in to both providers with private test calendars. Confirm that events appear, selection survives relaunch, and deselection hides events. Add, reschedule and cancel an event in each source calendar. Check that an associated local follow-up survives. Decline write access and verify that reading still works. With a separate test grant, verify the dates of a copied task and step and that a read-only calendar cannot be selected as a destination. Disconnect one account and confirm the other continues to refresh.
