---
name: timekeen-release
description: Prepare a Time Keen release, audit App Review readiness or regenerate affected App Store, website, icon and walkthrough assets using the repository scripts.
---

Read PLAN.md and Marketing/README.md from the repository root. Use the requested scope, outgoing changes and current assets to identify stale material. For a readiness review, report findings. For release preparation, run `./verify --release`, inspect warnings and refresh affected assets. Keep simulator tests, screenshot capture and walkthrough recording sequential. Fastlane shuts down simulators and the fixtures change app data, so use the documented test devices and avoid interrupting active work.

| Changed material | Refresh from the project root |
| --- | --- |
| Phone or Watch screens | `./takeSnapshots --phone-only` or `./takeSnapshots --watch-only`, or `./takeSnapshots` for both languages and devices |
| Website images from current PNGs | `./takeSnapshots --website-only` |
| Helmet or icon gradient | `swift Marketing/ExportIcons.swift`, update cache keys in both HTML pages and manifest, compare the separate complication path, then refresh affected screenshots |
| Clock flow or review demo | `./recordWalkthrough` with the fixed demo clock. Use `--render-only` solely for styling or captions with current footage |

Inspect generated images and the rendered video. Check the Modular ring, visible picker confirmations, adjacent captions, a Watch-to-phone handoff with one matching timesheet row and the independent phone workflow. Recheck timestamps and example totals in Marketing/AppReview.md. Compare Marketing/AppStore.md in English and French, the website and relevant guides with current app behaviour. Inspect the final diff for accidental or private content.

Report refreshes, verification evidence and outstanding device, upgrade, TestFlight or review steps. Keep PLAN.md accurate. Simulator Release builds cannot establish TestFlight readiness on hardware. Prepare release authorizes local preparation only. Obtain explicit authorization for uploads, submission or publication.
