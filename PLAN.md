# Time Keen development plan

Time Keen helps people with flexible schedules meet a weekly hours target. A typical day has several work sessions. Starting or stopping one should be easy with one hand, even when someone remembers late. At the end of the week, the daily totals should be easy to copy into an employer’s timesheet.

## How to use this plan

Resume any **In progress** task first. Otherwise, take the first unchecked task you can work on. Keep each task in place.

- Leave it unchecked while working. If you stop partway through, add **In progress** or **Blocked** on the same line and say what to do next.
- Check it with `[x]` once the stated result is verified. Remove any temporary note. Git keeps the history.
- When a product decision changes, update it here and adjust the affected tasks.

## Product decisions

- **Clock In and Clock Out are the only actions for tracking time.** Clock out for an interruption and back in when work resumes. Remove break controls and preserve previously recorded hours.
- **The day can have many sessions.** Show the accumulated time for today and the week. Keep the current session visible without making it the only measure of progress.
- **Keep rounding configurable.** The usual workflow uses the nearest 15 minutes. If the start and end round to the same time, count one full interval.
- **Make late taps easy to correct.** People often remember to clock in or out after the fact. Let them adjust the recorded time directly on the phone’s clock screen without a deadline. Keep older sessions editable in the timesheet.
- **The Watch should work with the phone put away.** Prioritize fast clocking on the wrist. Current status and weekly hours come second.
- **Use a Home Screen widget for quick checks.** Leave Live Activities out. The user chooses when to look at work time.
- **Keep timesheet entry manual.** Fit the weekly summary to that task. Leave Jira integration, payroll calculations and paycheque verification out of scope.

## Tasks

The phases below are a proposed order for the redesign. Each checkbox describes an outcome to verify.

### 1. Simplify the clock and protect existing hours

One-tap clocking is still under evaluation during everyday use.

- [x] Add regression tests in [TimeKeenTests](TimeKeenTests/TimeKeenTests.swift) for two ways of recording the same day. Working 08:00–12:00 and 13:00–17:00 should give the same eight hours as an older 08:00–17:00 entry with a one-hour break.
- [x] Handle upgrades from the old break model. Test completed entries and an update during a break. Preserve notes and totals across relaunches and exports without counting time away as work.
- [x] Remove break actions and wording from the app, quick actions, widget, and timesheet editor. Update English and French strings, sample data and screenshot tests.
- [x] Make clocking a single tap and let people adjust the running start or most recent clock-out time from the clock screen. Test late corrections, rapid taps and a short session whose start and end round to the same time. Use the same rounding behaviour across entry points.

### 2. Clock in and out from Apple Watch

- [x] Sync both actions in both directions. Start on either device, stop on the other and verify one saved session with matching times.
- [x] Add a small circular Time Keen complication to the Modular watch face. Tap it to open the clock and highlight the icon while clocked in.
- [ ] Save actions when the phone is unreachable. Test reconnection, retries and conflicting taps without silently dropping or duplicating work.
- [ ] Give the Watch one prominent action with haptic feedback and clear clock status. Verify a full session on a paired Watch without taking out the phone.

### 3. Show the working week

- [ ] Add a configurable weekly target independent of pay periods. Test a 40-hour week, a week boundary and hours over target.
- [ ] Show today’s total, weekly progress and hours remaining or over target, including a running session. Make the first launch useful before any time is recorded.
- [ ] Show daily totals for manual timesheet entry in hours and minutes and decimal hours. Verify that the days add up to the week.
- [ ] Show weekly progress on the Watch and in the Home Screen widget. Verify both reflect a session completed on either device.

### 4. Adapt and test the interface

- [ ] Check the current Xcode build warnings and run the [TimeKeen test plan](TimeKeen.xctestplan). Resolve regressions on the supported iOS and watchOS versions.
- [ ] Adapt the layout for compact iPhones and iPhone Duo. Use extra width for the timesheet alongside the clock. Verify folding, unfolding and resizing preserve the active session and edits.
- [ ] Test the main workflow in English and French with large text and VoiceOver. Check that the primary action stays easy to reach.

### 5. Prepare for App Review

- [ ] Update the [website](docs/index.html), store copy and [screenshots](screenshots/) to show an interrupted workday, weekly progress and timesheet preparation.
- [ ] Record a short walkthrough and write reproducible review notes for Guideline 4.3. Show what the submitted build does for flexible schedules, including the phone-only path.
- [ ] Verify the release build through TestFlight on iPhone and Apple Watch, including an upgrade with existing time entries.
- [ ] Resubmit the existing app and record the review outcome here.

## Ideas to revisit

Projected finish time, an interactive widget, a larger Watch complication, optional target alerts and carrying extra hours into another week are candidates for later. Move an idea into the checklist only when it becomes a priority.
