---
name: timekeen-verify
description: Run targeted or full Time Keen Xcode checks, choose regression coverage across iOS and watchOS, or prepare a prioritized physical test session from PLAN.md.
---

## Automated checks

Read the affected checklist item and inspect the diff. From the repository root run `./verify` for the full TimeKeen test plan and a Watch simulator build. It creates a disposable iPhone simulator and runs tests serially. Keep it separate from Fastlane capture, which shuts down simulators.

For iteration, use `--unit`, `--ui`, `--watch` (build only), or repeat `--only TARGET/CLASS/METHOD` with current XCTest identifiers. For example, `./verify --only TimeKeenTests/ClockShortcutTests`. Use `--model "iPhone 16e"` for compact layouts if installed. Check available device types and runtimes with `xcrun simctl list` if creation fails. Use `--release` for the full tests and both Release simulator builds.

Choose checks by risk. Broaden coverage when shared behaviour changes.

| Change | What to verify |
| --- | --- |
| Clock and persistence | Midpoint rounding, minimum interval, corrections, cancellation, stale taps, relaunch and upgrade with existing hours and notes |
| Watch sync and controls | Offline restart, reconnection, retries, lost replies, conflicts, one saved entry, widget and complication updates |
| Timesheets | Configured week start including Sunday, overnight and running work, totals and decimal export |
| UI | English and French labels in context, compact layouts, large text, rotation and reachability on a small Watch |
| Shortcuts | Recorded times, localized errors, failed saves, repeated triggers and queries matching the clock |

Inspect warnings and failed assertions. Reproduce an intermittent failure with the same model and narrow selection. Disclose failed runs and reruns. Distinguish tests of shared Watch logic, Watch builds, simulator interactions and actual hardware.

## Test session

For a request to plan manual testing, read all outstanding physical checks in PLAN.md, including partial results and prerequisites. Skip building or installing unless requested. Combine overlapping checks into a numbered sequence, starting with data integrity and sync. Group by setup to minimize switching devices, languages and settings. Separate all-day, fresh-install and TestFlight checks from quick checks.

Give the initial state, exact actions and expected observable result for each step. Warn before changing real entries or replacing an installation. Include the steps with any request for results. Map reported results back to the original items, keep failures and untested criteria open, and check off only fully verified outcomes.
