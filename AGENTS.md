# Working on Time Keen

Read [PLAN.md](PLAN.md) before working on the redesign. It holds the product decisions and the only task list. Follow its order and status rules. Update the relevant item with the work, leaving a short next step if unfinished. Keep proposals separate from decisions the developer has made.

## Short requests

Use these meanings for direct workflow requests. More specific instructions take precedence.

| Request | Action |
| --- | --- |
| Next | Implement and verify the next actionable task. |
| Next, commit | Do the same and commit locally. |
| Next, design first | Use [timekeen-design](.agents/skills/timekeen-design/SKILL.md) to offer alternatives before implementing. |
| Install | Use [timekeen-install](.agents/skills/timekeen-install/SKILL.md) to update both devices and give a prioritized test checklist. |
| Test session | Use [timekeen-verify](.agents/skills/timekeen-verify/SKILL.md) to consolidate outstanding physical checks in priority order. |
| Review | Review current changes for regressions, omissions and missing tests. Lead with findings. |
| Ship | Commit the intended verified changes and push to the configured upstream. Report what was pushed. |
| Prepare release | Use [timekeen-release](.agents/skills/timekeen-release/SKILL.md) to verify readiness and refresh affected assets. Uploads and submissions require explicit authorization. |

## Implementation and design

- Trace existing behaviour and preserve recorded hours, notes and configured preferences. Add regression tests for fixes and behaviour changes.
- Check affected entry points across iPhone, Watch, widgets, complications, Shortcuts and exports. Check related documentation and assets. Review English and French strings in context.
- For significant subjective UI decisions, use timekeen-design and recommend an option before implementation. Respect a design already chosen by the developer.
- Keep the main action easy to reach, corrections easy to make and attention on one thing at a time. Prefer reproducible scripts for recurring manual work.

## Verification

Use timekeen-verify for relevant automated checks. Distinguish builds, automated tests, simulator observations and physical-device results. Say which devices received an update when relevant. Give short, prioritized manual steps with expected results for hardware or subjective checks. Leave unverified criteria open.

## Git

Commit only on request. Keep commits local unless asked to push. Inspect the diff and untracked files for unrelated or Xcode-generated changes. Include applicable PLAN.md updates. Before pushing, check the upstream and outgoing commits.

Lead every commit message with why the change matters. State the problem it solves or the benefit it delivers in the subject. Use the body for context and trade-offs when useful. Report the commit hash, remaining changes and push status.
