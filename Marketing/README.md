# Refresh the App Store and website screenshots

Run `./takeSnapshots` from the project root on a Mac with Xcode, Fastlane, Ruby and ImageMagick 7. Run it before publishing an app update. Review the changes and commit the generated files with the app. No upload or deployment happens here.

- The [iPhone UI test](../TimeKeenUISnapshots/TimeKeenUISnapshots.swift) uses the sample workday, resumes at 09:15 and checks the rounded weekly total. Fastlane captures English and French on iPhone 17. Frameit uses the captions in `screenshots/{en,fr}/title.strings`.
- The dedicated Watch simulator runs the debug app with a sample session. The script captures the clock in both languages, closes the app and checks the ring before saving the Modular face. The face uses the simulator’s system date, time and language.
- The script stages the captures before replacing the PNGs in [screenshots](../screenshots/). It converts the English screens to lossless WebP at up to 800 pixels wide in [docs/assets/screens](../docs/assets/screens/). The [homepage](../docs/index.html) uses stable filenames and CSS for the device borders.

## Refresh the icons

Run `swift Marketing/ExportIcons.swift` from the project root on macOS with ImageMagick 7. It uses [Helmet.svg](../AppIcon.icon/Assets/Helmet.svg) and the Icon Composer gradient to regenerate the website icons, favicons and iPhone launch images. Bump the icon query strings in both HTML pages and the web manifest when the artwork changes.

The [Watch complication](../TimeKeenComplication/TimeKeenComplication.swift) draws the helmet separately. Match its path to the SVG and run `./takeSnapshots --watch-only` to refresh the Modular screenshot.

## One-time simulator setup

Install the iPhone 17 simulator and create an unpaired Apple Watch Series 12 (46 mm) simulator named `Time Keen Screenshots`. Run `./takeSnapshots --setup-watch` to install the app. On that simulator, select **Modular**, keep the multicolour setting and put **Time Keen** in the top-left circular slot. Leave Modular selected. Repeat only if you replace or reset this simulator.

Use test simulators without personal information. The iPhone test resets Time Keen preferences, Fastlane shuts down booted simulators between languages, and the Watch fixture writes a sample clock to its app group. No paired phone is needed for the Watch.

## Shorter runs

| Command | Result |
| --- | --- |
| `./takeSnapshots --website-only` | Regenerate the four website assets from the saved PNGs with Ruby and ImageMagick. |
| `./takeSnapshots --phone-only` | Recapture the iPhone and rebuild the site using the saved Watch images. |
| `./takeSnapshots --watch-only` | Recapture the Watch and rebuild the site using the saved iPhone images. |

To capture another installed iPhone, use `ENABLE_FRAMEIT=0 ./takeSnapshots --phone-only "iPhone 18 Pro Max"`. The first requested device supplies the website images. The default command uses iPhone 17, which has a matching Frameit template.

The [App Store text](AppStore.md) is available in English and French.

## Refresh the App Review walkthrough

Run `./recordWalkthrough` from the project root on macOS 26 or later with Xcode 27, the iOS and watchOS simulator runtimes, Ruby and the `xcodeproj` gem (included with Homebrew Fastlane). Run it separately from `./takeSnapshots`, which shuts down simulators.

The script builds the current app, creates a temporary iPhone 17 and 46 mm Apple Watch Series 12 pair, and records both workflows in the [review notes](AppReview.md). The iPhone status bar shows full cellular and Wi-Fi signal, matching the App Store screenshots. This only changes the indicators. The script removes the temporary devices and replaces [TimeKeen-Walkthrough.mp4](TimeKeen-Walkthrough.mp4) after rendering.

By default, the script uses the latest installed simulator runtime for each platform. To reproduce this recording, run `WALKTHROUGH_RUNTIME=27.2 ./recordWalkthrough` with iOS 27.2 and watchOS 27.2 installed. The Watch test waits for the weekly target from iPhone before tapping Clock In.

Both apps use **09:45 on Wednesday, 11 September 2024** by default, so you can record at any time. Use `./recordWalkthrough --time 14:45` to choose another local time in 24-hour format. The picker suggests the nearest 15 minutes. Choose a time that rounds to 00:30 through 23:45 so the earlier start and the recorded work fit on the same day. Only debug builds on a simulator accept the clock override.

- [Record.swift](Walkthrough/Record.swift) drives the apps, checks the saved entries and measures the position and timing of each highlight. If a control changes, update the corresponding UI test here.
- [Render.swift](Walkthrough/Render.swift) attaches short captions to the glow around the opening taps. Each clip’s `tapCaptions` list follows tap order. Later steps use the glow alone. The renderer also sets the Watch status bar to the recorded time because watchOS lacks the iPhone simulator’s status bar override. Run `./recordWalkthrough --render-only` after caption or styling changes to reuse the last successful capture and its time in `~/Library/Developer/Xcode/DerivedData/TimeKeenWalkthrough`.

Before submitting, watch the handoff at 0:08, check the single timesheet row, and confirm that the iPhone-only example begins at 0:26. No upload happens here.
