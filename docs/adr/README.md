# Architecture decision records (ADRs)

An ADR is a short note about one decision: what we chose, why, and what it costs. Code shows *what* was built; ADRs keep the *why*, so a later change (by you or an AI assistant) doesn't undo a decision without knowing its reason.

## The rule: every PR answers "ADR or not?"

Every pull request does one of these, under **ADR** in the PR description (see [the PR template](../../.github/pull_request_template.md)):

- **Adds an ADR** (or updates one) when the PR makes a decision someone could reasonably question later, for example:
  - choosing, adding, replacing or removing a dependency or tool
  - changing the task file format, the settings file, or what's stored where
  - changing how the code is structured (layers, where state lives, how the frontend talks to Rust)
  - trading something away on purpose (speed for simplicity, a platform, a feature)
  - going against [GUIDELINES.md](../../GUIDELINES.md) or [DESIGN.md](../../DESIGN.md)
- **Says "No ADR" and why** in one line, for bug fixes, refactors that follow the existing structure, styling, docs and copy changes: *"No ADR: bug fix, no new decision."*

When unsure, write one. A five-line ADR is fine.

## How to write one

1. Copy [`0000-template.md`](0000-template.md) to `NNNN-short-title.md`, using the next free number (`0002-…`).
2. Fill it in. Plain language, short. Context and consequences matter more than the decision itself.
3. Add it to the index below in the same PR.

ADRs aren't edited after they're accepted, except for their status. To change a decision, write a new ADR and set the old one's status to `Superseded by NNNN`.

## Index

| # | Decision | Status |
|---|---|---|
| [0001](0001-node-test-runner.md) | Node's built-in test runner for frontend tests, not Vitest | Accepted |
| [0002](0002-prettier.md) | Prettier formats the frontend, checked in CI | Accepted |
| [0003](0003-daily-note-query.md) | Daily notes list finished tasks with a query; the app doesn't write them | Accepted; partly superseded by 0016 |
| [0004](0004-themed-card-menu.md) | Right-click on a card opens a menu drawn by the app | Accepted |
| [0005](0005-icloud-vault-sync.md) | The vault syncs through iCloud Drive; the operating system does the syncing | Accepted |
| [0006](0006-native-swiftui-app.md) | Nowboard moves to a native SwiftUI multiplatform app | Accepted |
| [0007](0007-yams-for-yaml.md) | The Swift app reads frontmatter with Yams, but decides what values mean itself | Accepted |
| [0008](0008-swift-app-in-this-repo.md) | The Swift app lives in this repo, in `apple/` | Accepted |
| [0009](0009-mac-app-without-sandbox.md) | The Mac app runs without the App Sandbox, for now | Accepted |
| [0010](0010-delete-with-undo.md) | The SwiftUI app deletes at once and offers Undo, instead of asking first | Accepted |
| [0011](0011-categories-in-the-tasks-folder.md) | Categories live in `.nowboard.json` in the Tasks folder | Accepted |
| [0012](0012-swiftui-card-menu.md) | The SwiftUI card menu is drawn by the app on the Mac and native on the iPhone | Accepted |
| [0013](0013-focus-live-activity.md) | The focus card as a Live Activity | Accepted |
| [0014](0014-markdown-notes-with-markdownui.md) | The SwiftUI app shows notes as Markdown with MarkdownUI | Accepted |
| [0015](0015-classify-captures-with-claude-cli.md) | Captures are classified by the `claude` command-line tool, with a local Ollama model as fallback | Accepted |
| [0016](0016-notes-filed-by-the-app-and-daily-note-line.md) | Notes are filed by the app and appended to the daily note | Accepted |
| [0017](0017-mac-dashboard.md) | The Mac app opens a Dashboard that drops the board's one-column rules | Accepted |
| [0018](0018-teams-unread-from-the-dock-badge.md) | The Teams unread count is read from its Dock badge through Accessibility | Accepted |
| [0019](0019-site-blocking-with-a-root-helper.md) | Sites are blocked during a focus session through the hosts file, by a root helper | Accepted |
| [0020](0020-the-ai-may-tidy-the-vault-but-never-delete.md) | The AI may tidy the vault, but never delete | Accepted |
| [0021](0021-questions-answered-by-a-read-only-search-of-the-vault.md) | Questions are answered by a read-only search of the vault | Accepted |
| [0022](0022-local-music-folder.md) | Music is a folder of audio files on the Mac | Accepted |
| [0023](0023-task-due-date.md) | Tasks get an optional due date | Proposed |
