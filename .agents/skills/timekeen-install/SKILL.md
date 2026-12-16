---
name: timekeen-install
description: Install a signed Time Keen development build on a physical iPhone, Apple Watch or both, troubleshoot Xcode device transfers and give focused manual checks. Use for requested device updates and installation problems.
---

Run from the repository root. For a question about installation, diagnose or explain without updating hardware. For an installation request, use `./installDevices` for both devices or `--phone-only` / `--watch-only` for a single target. The script updates in place, builds the Watch companion from the same Debug build and installs it directly without a debugger. Never uninstall to fix a failed upgrade or create test sessions on personal devices without permission.

- `./installDevices --list` discovers paired physical devices. Xcode may list a paired Watch as disconnected until contacted. When multiple devices match, identify the intended device and set `TIMEKEEN_PHONE_ID` or `TIMEKEEN_WATCH_ID` for that invocation. Keep identifiers out of the repository.
- `./installDevices --build-only` checks signing and embedded bundles without contacting devices. Fix build or signing errors before diagnosing connectivity.
- For a timeout, check the current Xcode connection and installed app with `xcrun devicectl device info apps --device ID --bundle-id BUNDLE --timeout 30`. The phone bundle is `com.timekeen.TimeKeen` and the Watch adds `.watchkitapp`. An unchanged version number alone cannot prove a new transfer succeeded.
- Check wireless pairing, Developer Mode, trust, proximity and lock state before suggesting USB. For initial Watch pairing, check whether the Watch is waiting for the user to select the Mac. A debugger symbol transfer can fail even when direct installation works. Ask before restarting shared services or interrupting another session.
- Retry only the affected device once after a transient failure or change in connection. If still blocked, report the exact failing step and the smallest action needed to resume.

Report build, installation and version verification separately for each requested device. Give a short prioritized checklist based on the change, with setup, actions and expected results. Flag checks that record real work. Leave visual, haptic and physical sync checks open until observed or confirmed.
