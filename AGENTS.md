# Command interface work

Use [UI UX Pro Max](.agents/skills/ui-ux-pro-max/SKILL.md) for design, mockups, SwiftUI changes and interface reviews. Installed from nextlevelbuilder/ui-ux-pro-max-skill via ui-ux-pro-max-cli 2.15.0 for Codex.

Run focused searches from the repository root, for example

    python3 -B .agents/skills/ui-ux-pro-max/scripts/search.py "empty state primary action" --domain ux
    python3 -B .agents/skills/ui-ux-pro-max/scripts/search.py "Dynamic Type" --stack swiftui

Check advice against the actual iOS screen and Command's design system. Discard irrelevant marketing page patterns. Prefer native controls and scalable text. Review light and dark appearances, long titles and large text.

For Today, compare an empty day and a busy day with consistent sample data. Make the next action clear in each state. Avoid decorative landscape art and contradictory availability labels. Preserve the distinction between tasks and calendar events. Check time labels against event positions. For implemented UI, inspect real Device Hub screenshots before presenting changes.

## Interaction references

Use the following references selectively when exploring UI changes. Translate useful ideas into native SwiftUI and Swift Charts. Keep the shared Command accent, system typography, and standard navigation. Keep motion optional under Reduce Motion and provide accessible alternatives to gestures.

- [Kobra](https://kobra.systems/) for compact input and save feedback in Capture.
- [Affect UI](https://www.affectui.com/) for clear in-progress and completed states when an action takes time.
- [EvilCharts](https://evilcharts.com/) for Review chart selection and readable data labels.
- [Libraries.dev](https://libraries.dev/) for finding additional references when the existing ones lack a pattern.
- [Bencho](https://bencho.dev/) for week planning gestures and progress interactions in Plan and Workspace.
