# LifeOps — Phase 1

A local-first browser prototype for a personal system and productivity dashboard.

## What works in Phase 1
- Responsive dashboard and navigation across all five modules.
- Save restart reminders (date, time, repeat choice and reminder lead time).
- Postpone saved reminders by 30 minutes, 1 hour or 1 day.
- Delete reminders with confirmation.
- Save well-being preferences.
- Export settings and schedules as JSON.
- Store data in this browser profile using localStorage.

## What does NOT work yet
This is deliberately a browser-only Phase 1. It does not:
- Read Windows CPU, RAM, disk, battery or uptime.
- Measure active/idle time or application usage.
- Run reminders when the browser is closed.
- Create Windows Task Scheduler jobs.
- Start applications, organise folders, back up files or clean temporary files.
- Restart Windows.

Those features require a local Windows agent and explicit permission. Do not interpret a saved reminder as an actual Windows restart schedule.

## Run on Windows 11 without installing Git or Python
1. Extract the ZIP using Windows File Explorer.
2. Open the `LifeOps_Phase1` folder.
3. Double-click `index.html`.
4. It should open in your default browser.
5. Use System Management to create a test reminder a few minutes in the future.
6. Refresh the page. The reminder should still be listed.
7. Try +30 min, +1 hour, +1 day, Delete, and Export data.
8. Change the well-being preferences, refresh, and confirm they remain saved.

If your organisation's browser policy blocks local files, use the GitHub web interface to add `index.html` to a private repository, then download the repository ZIP and open it locally. Do not publish private usage data or credentials to a public repository.

## GitHub browser workflow
1. Sign in to GitHub.
2. Create a **Private** repository named `LifeOps`.
3. Choose **Add file → Upload files**.
4. Upload `index.html` and `README.md` from this folder.
5. Commit the files to the repository.
6. To run the app locally, keep/open the extracted local copy of `index.html`. GitHub is your source-code store; it is not the local Windows monitoring agent.

## Data and privacy
- Schedules and preferences are stored in browser localStorage on this device/browser profile.
- Export data before clearing browser data.
- No analytics are sent to a server.
- Do not store passwords, access tokens or sensitive work information in this prototype.

## Planned next phases
- Phase 2: local Windows agent for approved system metrics.
- Phase 3: restart reminders connected to a permitted Windows scheduling mechanism, with confirmation and cancellation.
- Phase 4: application/session tracking and digital well-being reports.
- Phase 5: safe allow-listed automation actions and history.
