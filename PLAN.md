# Time Keen development plan

Time Keen helps people with flexible schedules meet a weekly hours target. A typical day has several work sessions. Starting or stopping one should be easy with one hand, even when someone remembers late. At the end of the week, the daily totals should be easy to copy into an employer’s timesheet.

## How to use this plan

Resume the first actionable **In progress** task. Otherwise take the first actionable unchecked task in checklist order. Skip **Awaiting device testing** unless the developer requests physical checks. Skip **Blocked** until its dependency clears. Keep each item in place.

Leave work unchecked until the stated result is verified. If you stop, put the status and next step on the same line as the task.

- An unchecked item without a status is ready to start when its prerequisites are met.
- **In progress** means work can be resumed.
- **Awaiting device testing** means implementation and applicable automated checks are complete. Only physical checks remain. Record partial results and what still needs testing.
- **Blocked** means an external dependency prevents progress. Name the dependency.
- Check the item with `[x]` after verification and remove temporary notes. Git keeps the history.
- When a product decision changes, update it here and adjust the affected tasks.

## Product decisions

- **Clock In and Clock Out are the only actions for tracking time.** Clock out for an interruption and back in when work resumes. Remove break controls and preserve previously recorded hours.
- **The day can have many sessions.** Show the accumulated time for today and the week. Keep the current session visible without making it the only measure of progress.
- **Group hours by the dates covered by each timesheet.** Someone who submits a weekly timesheet and gets paid every two weeks needs only the weekly schedule. Leave the employer’s payroll schedule out of setup.
- **Keep weekly progress aligned with the timesheet.** Choose the timesheet frequency, start of the work week and weekly target together. A Monday start includes Sunday. The target applies to each week even when a timesheet covers several weeks.
- **Choose a time before clocking in or out on iPhone and Apple Watch.** Open a picker with the proposed recorded time selected. Allow earlier and later times. Only confirmation changes the clock. Record a future time immediately and switch status when confirmed.
- **Confirm each successful tap on the device where it happened.** On iPhone, pair a haptic with a rising chime for Clock In and a falling chime for Clock Out. Show a checkmark and the recorded time in the button for about a second. Keep the Watch's system sound, haptic and green confirmation. Draw the checkmark on both devices and ease the weekly bar to its new value after clock-out. Respect Silent Mode and Reduce Motion.
- **Keep rounding configurable.** The usual workflow uses the nearest 15 minutes. If the start and end round to the same time, count one full interval.
- **Use the iPhone to manage sessions and review the week.** Let people correct a late tap directly on the phone’s clock screen without a deadline. Keep older sessions editable in the timesheet.
- **Make the Watch a primary way to clock in and out.** A full session should be possible with the phone put away or out of reach. Keep one prominent action visible alongside the current status. Daily and weekly progress come second.
- **Use the circular complication for quick access and status.** Tap the logo to open the clock. A ring around the logo indicates an active session.
- **Use the iPhone Home Screen widget to check progress at a glance.** Leave Live Activities out. The user chooses when to look at work time.
- **Keep timesheet entry manual.** Fit the weekly summary to that task. Leave Jira integration, payroll calculations and paycheque verification out of scope.

## Tasks

The phases below are a proposed order for the redesign. Each checkbox describes an outcome to verify.

### 1. Simplify the clock and protect existing hours

- [x] Add regression tests in [TimeKeenTests](TimeKeenTests/TimeKeenTests.swift) for two ways of recording the same day. Working 08:00–12:00 and 13:00–17:00 should give the same eight hours as an older 08:00–17:00 entry with a one-hour break.
- [x] Handle upgrades from the old break model. Test completed entries and an update during a break. Preserve notes and totals across relaunches and exports without counting time away as work.
- [x] Remove break actions and wording from the app, quick actions, widget, and timesheet editor. Update English and French strings, sample data and screenshot tests.
- [x] Let people adjust the running start or most recent clock-out time from the clock screen. Test late corrections, rapid taps and a short session whose start and end round to the same time. Use the same rounding behaviour across entry points.
- [x] Replace one-tap clocking in both apps with a time picker and confirmation. Verify earlier and future choices, cancellation, rounding, short sessions and offline Watch sync.

### 2. Clock in and out from Apple Watch

- [x] Sync both actions while the Watch and iPhone are connected. Start on either device, stop on the other and verify one saved session with matching times.
- [x] Show one prominent Clock In or Clock Out button on the Watch. Show the start time and elapsed time during a session.
- [x] Show the Time Keen icon in the Watch app list and add a small circular complication to the Modular face. Draw a ring while clocked in and open the clock when tapped.
- [x] Give haptic and visual confirmation when Clock In or Clock Out succeeds. Keep the Watch button in place and show loading and confirmation inside it as the clock details crossfade. Verify both actions on a physical Watch and make sure a failed tap never signals success.
- [x] Start and finish a session from Modular with the paired iPhone locked and nearby. Verify the ring appears and clears, the iPhone saves one matching session, and changes made on the iPhone reach the face while the Watch app is in the background.
- [x] Clock in and out while the iPhone is unreachable. Keep confirmed times across Watch app restarts, show what is waiting to sync and send the actions automatically on reconnection. Verify the picker uses the last synced rounding setting and the phone saves the confirmed times.
- [x] Test retries, delayed messages and conflicting taps on both devices. Verify a lost reply cannot duplicate a session and a delayed clock-out cannot end a newer session. Surface unresolved conflicts without silently dropping work.

### 3. Show the working week

- [x] Add a configurable weekly target independent of timesheet length. Test a 40-hour week, a week boundary and hours over target.
- [x] Show today’s total, weekly progress and hours remaining or over target, including a running session. Make the first launch useful before any time is recorded.
- [x] Group frequency, week start and weekly target under Timesheet. Preserve existing settings and use the same dates for history and export.
- [x] Show daily totals for manual timesheet entry in hours and minutes and decimal hours. Verify that the days add up to the week and that a Monday–Sunday timesheet matches the dates on the clock.
- [x] Show today’s total and weekly progress in the Watch app. Keep the clock action reachable without scrolling. Verify totals after a session completed on either device.
- [x] Show weekly progress in the iPhone Home Screen widget. Verify it reflects sessions completed on either device and corrections made on the phone.

### 4. Adapt and test the interface

- [x] Check the current Xcode build warnings and run the [TimeKeen test plan](TimeKeen.xctestplan). Resolve regressions on the supported iOS and watchOS versions.
- [x] Adapt the layout for compact iPhones and iPhone Duo. Use extra width for the timesheet alongside the clock. Verify folding, unfolding and resizing preserve the active session and edits.
- [x] Test the main workflow on iPhone and Apple Watch in English and French with large text and VoiceOver. Check that the primary action stays easy to reach on smaller Watch displays.
- [x] Verify the clock feedback on a paired iPhone and Watch. Check chime volume, haptic timing, Silent Mode, Reduce Motion and VoiceOver on hardware. Confirm the weekly bar moves after a rounded clock-out and that cancellation, failures and sync never repeat the feedback.
- [ ] On a physical Watch, check the app icon and Modular complication after installation and upgrade. With the Watch app closed, clock in and out on the iPhone and verify the ring updates without reopening the Watch app. **Awaiting device testing** After the Series 10 upgrade, the revised helmet appeared in the app grid and on Modular. The ring appeared and cleared with iPhone actions without reopening the Watch app. Check the helmet in both places after a fresh install.
- [x] Test with the iPhone locked, out of reach and reconnected. Verify pending Watch actions survive both devices restarting and sync automatically on reconnection. Confirm each session is saved once with the chosen times and both devices agree on clock status, daily totals and weekly totals.
- [x] Compare Watch battery use over a full working day with a typical day on the same watch face. Include a running session, interruptions and background updates. Battery use was about the same.

### 5. Use Siri, Shortcuts and iPhone controls

- [ ] Make Clock In and Clock Out easier to discover. Add natural phrases such as “Clock me in with Time Keen” and “Finish work with Time Keen” and localize them in `AppShortcuts.xcstrings`. Offer a dismissible Siri tip on the clock screen. Test both actions by voice in English and French on an iPhone. **Awaiting device testing** Expanded [all four commands](docs/siri-and-shortcuts.md#voice-commands-in-english-and-french) in English and French, including Québec expressions. Check that status and hours questions leave the clock unchanged. Try « Je commence mon shift dans Time Keen » and retry « J’arrête de travailler dans Time Keen » with French (Canada), then test both English actions.
- [x] Add Get Clock Status and Get Work Progress. Let Siri report whether a session is running, when it started, elapsed time, today’s total, weekly hours and time remaining or over target. Return dates, durations and clock state that Shortcuts can use directly. Compare answers with the clock for an empty week, a running session, a correction and the configured week boundary.
- [x] Have Clock In and Clock Out return the recorded time after rounding and speak the same time. Preserve the optional time input. Verify that duplicate requests, invalid times and save failures report localized errors to Shortcuts and never trigger a success message.
- [ ] Test a personal automation in Shortcuts that clocks in when Work Focus turns on only if the clock is stopped. When Work Focus turns off, have it offer a reminder only if a session is running. Verify repeated triggers leave recorded hours intact. **Awaiting device testing** The simulator lacks Work Focus. Repeated triggers passed in intent tests. On iPhone, use Get Clock Status → Is Clocked In before each action. On activation, clock in only if false. On deactivation, show a reminder only if true.
- [ ] Add one control that shows Clock In or Clock Out according to the current state. Test it in Control Center, on the Lock Screen and with the Action button on a supported iPhone. Verify locked-device behaviour, updates from the Watch and rapid taps. A stale control must never reverse a more recent action. **Awaiting device testing** Control Center passed in Simulator, where iOS ignored a second tap during the transition. Check that timing on iPhone along with the Lock Screen, Action button and paired Watch.

### 6. Prepare for App Review

- [x] Update the [website](docs/index.html), [store copy](Marketing/AppStore.md) and [screenshots](screenshots/) to show an interrupted workday, weekly progress and timesheet preparation. Include Watch screenshots of the clock and the Modular complication. [Refresh the screenshots](Marketing/README.md) with `./takeSnapshots`.
- [ ] Record a short [walkthrough](Marketing/TimeKeen-Walkthrough.mp4) and write reproducible [review notes](Marketing/AppReview.md) for Guideline 4.3. Demonstrate starting a session on the Watch, finishing it on the iPhone and finding one matching timesheet entry. Include the phone-only workflow. Keep captions next to the highlighted controls. [Refresh the video](Marketing/README.md#refresh-the-app-review-walkthrough) with `./recordWalkthrough`. The iPhone shows full signal and both devices default to 09:45. Use `--time HH:MM` to change the time. **In progress** The script and review notes include the new pickers. Re-record the video and check both confirmations before submission.
- [ ] Verify the release build through TestFlight on iPhone and Apple Watch, including an upgrade with existing time entries.
- [ ] Resubmit the existing app and record the review outcome here.

### 7. Extend Siri to Apple Watch and simplify timesheet preparation

- [ ] Make both clock actions and both status queries available through native Apple Watch App Shortcuts. Use the Watch’s existing offline queue. Test Siri in English and French with the phone nearby and out of reach. Distinguish actions waiting to sync from confirmed changes and failures. Verify each session syncs once with its original times and configured rounding.
- [ ] Add Get Timesheet Summary for the current or previous work week. Let people choose hours and minutes or decimal hours and pass the daily totals and weekly sum to another Shortcut action. Copy a summary to the clipboard and check it against the timesheet for manual entry.

## Ideas to revisit

Explore interactive Siri results for reviewing progress and clocking in or out. Revisit conversational Siri AI requests such as “How much do I need to work tomorrow to reach my weekly target?” when the relevant APIs are ready for release.

Projected finish time, an interactive widget, a larger Watch complication, optional target alerts and carrying extra hours into another week are candidates for later. Move an idea into the checklist only when it becomes a priority.
