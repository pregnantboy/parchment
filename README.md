# Parchment

Parchment shows the plans Claude Code is working on as pages you can compare, comment on and follow, in a native Mac window, light or dark.

It reads the feature pages Claude keeps in `~/Parchment/<project>/<feature>.md`: one Markdown file per feature, with `## Approach`, `## Steps`, `## Decisions` and `## Handoff` under a title and a one-line quote that says why.

- **Before the first step starts**, the page compares the options, with the picked one lifted off the page and whatever rules an option out marked with a cross. Click any option, fact or step to comment right under it. Lines Claude rewrites while the page is open get a coral dot until you click them.
- **Once work starts**, it shows the step under way, what waits on you, what comes next and what was decided. The plan folds away, and the handoff notes stay hidden until you ask for them.

While Claude works on a plan, its coral dot rolls round in the list and on the page, and light runs along the bar of the step under way. A dot at rest means Claude waits for you. Reduce Motion keeps everything still.

Parchment never changes a page: comment, and Claude rewrites it. While the folder is empty, **Add Sample Plans** puts three made-up ones in it to try.

## Connecting to Claude Code

Click **Connect to Claude Code…** in the Plans window, the Parchment menu or Settings. It copies one plugin to `~/.claude/skills/parchment`, where Claude Code finds it by itself. Conversations that are already open need `/reload-plugins`.

1. Run `/parchment:start offline lists` in Claude Code. That conversation now keeps a page, and carries on with the same one after `/clear`.
2. Claude writes the plan on the page and asks "Build this plan?". Answer in the terminal, or comment and press **Approve** in Parchment. In plan mode, Claude's own request for approval works the same way.
3. Each comment goes to Claude by itself. Claude rewrites the line, or its answer shows under the comment.

For a conversation that runs in [Orca](https://orca.dev), the page has an **Orca** button that shows its terminal there, or its worktree once the terminal is closed. A right-click in the list does the same.

Without a conversation behind the page, comments wait in Parchment (`~/Library/Application Support/Parchment/comments.json`) until you send or copy them.

The plugin does nothing in a conversation until you run `/parchment:start` there. It lets Claude read and edit that one page without asking you, uses no network, and needs the Python 3 in Apple's command line tools. **Disconnect from Claude Code…** removes it and leaves your pages.

## Settings

⌘, opens them:

- **Claude Code:** connect or disconnect.
- **Appearance:** match the Mac, light or dark.
- **Projects:** drag to reorder, click a name to rename, or hide a project from the list. Removing one asks first, then moves its folder to the Trash.

Names, order and hidden projects are Parchment's own (`~/Library/Application Support/Parchment/projects.json`). The folders in `~/Parchment` keep their names, because that is how Claude Code finds a project's pages again.

## Requirements

- macOS 26 or later
- Xcode 27 (Swift 6.4)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build and run

```sh
brew install xcodegen
xcodegen generate
open Parchment.xcodeproj
```

Then press ⌘R in Xcode.

## Download a build without Xcode

Every version is on the repository's Releases page, and the newest is always at [`releases/latest/download/Parchment.dmg`](https://github.com/pregnantboy/parchment/releases/latest/download/Parchment.dmg). Open it and drag Parchment onto the Applications shortcut next to it. Pushes to other branches are built too: open the Actions tab, pick a green "Build" run, and download its `Parchment.dmg`.

The app is not signed with an Apple developer certificate, so macOS blocks the first launch. Right-click the app and choose Open, then confirm. Or run:

```bash
xattr -dr com.apple.quarantine /Applications/Parchment.app
```

## Releasing

Every merge to `main` publishes a release by itself. GitHub builds and tests the app, then adds the release with `Parchment.dmg` attached. If the build or a test fails, nothing is published: start the run again from the Actions tab.

- **Version:** the last number goes up by one, from 2.0.0 to 2.0.1. For a bigger step, raise `MARKETING_VERSION` in `project.yml` to the version you want, like 2.1.0.
- **Notes:** the first line of each commit since the last release. To write them yourself, add `.github/release-notes/2.1.0.md` in the same merge.
- **No release:** put `[skip ci]` in the merge's commit message. The next release includes it.

A release you write by hand on GitHub still works, and gets its `Parchment.dmg` a few minutes later.

## Step states

Each step in a plan has one of four boxes. Claude updates them as it works:

| Markdown | Meaning |
|---|---|
| `- [ ]` | Not started |
| `- [/]` | In progress |
| `- [!]` | Blocked. The reason goes after the step, like `(blocked: needs an API key)` |
| `- [x]` | Done |

`[/]` and `[!]` are a common extension of Markdown: other apps, including GitHub, show them as plain text.

## Coming from the Markdown editor

Earlier versions of Parchment were a Markdown editor that could follow Claude Code through a hook. Both are gone. Connecting takes out the old hook and its note in `~/.claude/CLAUDE.md`, and so does disconnecting. Each file gets a backup next to it.

## Project layout

```
Parchment/                 App target
  App/                     App entry point and preferences
  Plans/                   The Plans window
  Settings/                The Settings window
  Agent/                   The Connect and Disconnect dialogs
  Resources/               Asset catalog
Packages/ParchmentCore/    Reading Markdown and feature pages, plus ParchmentAgent
                           (finding pages, comments, installing the plugin and talking to it)
ClaudePlugin/parchment/    The Claude Code plugin that Connect installs
project.yml                XcodeGen project spec
docs/plans/                Plans for the earlier versions
```

## Running core tests

```sh
swift test --package-path Packages/ParchmentCore
```
