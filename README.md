# LifeOps — Phase 2

A local-first personal system dashboard with a small Windows 11 agent for live system metrics.

## What works
- Responsive dashboard and navigation across all five modules.
- Live computer uptime, total CPU usage, physical memory usage, system drive space and battery status from the local Windows agent.
- Refresh system metrics every five seconds while the dashboard is open.
- Save restart reminders (date, time, repeat choice and reminder lead time).
- Postpone saved reminders by 30 minutes, 1 hour or 1 day.
- Delete reminders with confirmation.
- Save well-being preferences.
- Export settings and schedules as JSON.
- Store data in this browser profile using localStorage.

## What does NOT work yet
The Phase 2 agent does not:
- Measure computer-level active/idle time or application usage. Usage Analytics remains planned and collects no activity.
- Run reminders when the browser is closed.
- Create Windows Task Scheduler jobs.
- Start applications, organise folders, back up files or clean temporary files.
- Restart Windows.

Do not interpret a saved reminder as an actual Windows restart schedule.

## Run on Windows 11
1. Download and extract the complete repository ZIP.
2. Double-click `Start-LifeOps.cmd`.
3. LifeOps opens at `http://127.0.0.1:8765`. Keep the console window open while using the dashboard; press Ctrl+C in it to stop the agent.
4. Confirm the header says **LIVE METRICS**. System metrics refresh every five seconds.
5. If the agent cannot start, close another LifeOps window and try again. The agent uses port 8765.

Opening `index.html` directly still shows the browser-only features but cannot connect to Windows metrics. The local agent serves the page and its read-only metrics API from the same loopback address. It binds only to `127.0.0.1`, accepts same-origin requests, and does not expose an API to the network.

## GitHub browser workflow
The GitHub repository stores the source code. GitHub Pages is not configured; publishing the source does not run the local Windows agent. Live metrics are read only from the Windows PC where `Start-LifeOps.cmd` is running.

## Data and privacy
- Schedules and preferences are stored in browser localStorage on this device/browser profile.
- System metrics are requested locally by the dashboard and are not uploaded or saved by the agent.
- Phase 2 does not collect application names, active/idle activity, keystrokes, screenshots or document contents.
- Export data before clearing browser data.
- Do not store passwords, access tokens or sensitive work information in this prototype.

## Planned next phases
- Phase 3: restart reminders connected to a permitted Windows scheduling mechanism, with confirmation and cancellation.
- Phase 4: optional application/session tracking and digital well-being reports, with explicit approval.
- Phase 5: safe allow-listed automation actions and history.
