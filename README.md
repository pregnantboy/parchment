# Parchment

Parchment shows the plans Claude Code is working on as pages you can compare, comment on and follow, in a native Mac window that matches your light or dark appearance.

It reads the feature pages Claude keeps in `~/Parchment/<project>/<feature>.md`: one Markdown file per feature, with `## Approach`, `## Steps`, `## Decisions` and `## Handoff` under a title and a one-line quote that says why.

- **Before the first step starts**, the page compares the options, with the picked one lifted off the page and whatever rules an option out marked with a cross. Click any option, fact or step to comment on it. Lines Claude rewrites while the page is open get a coral dot until you click them.
- **Once work starts**, it shows the step under way, what waits on you, what comes next and what was decided. The plan folds away, and the handoff notes stay hidden until you ask for them.

Comments stay in Parchment (`~/Library/Application Support/Parchment/comments.json`) until you copy them with **Copy Comments** and paste them into Claude Code. Sending them from Parchment, and approving a plan from it, aren't built yet. Parchment never changes a page: comment, and Claude rewrites it. While the folder is empty, **Add Sample Plans** puts three made-up ones in it to try.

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

Released versions are on the repository's Releases page: download `Parchment.dmg`, open it, and drag Parchment onto the Applications shortcut next to it. Every push also builds the app on GitHub: open the repository's Actions tab, pick the latest green "Build" run, and download the `Parchment.dmg` artifact.

The app is not signed with an Apple developer certificate, so macOS blocks the first launch. Right-click the app and choose Open, then confirm. Or run:

```bash
xattr -dr com.apple.quarantine /Applications/Parchment.app
```

## Releasing

Publish a release on GitHub: on the Releases page choose **Draft a new release**, pick or create a tag like `v1.0.0`, write the notes and click **Publish release**. CI then builds that version and attaches `Parchment.dmg` to the release a few minutes later.

From a terminal, this does the same:

```bash
gh release create v1.0.0 --generate-notes
```

The tag sets the version the app reports (here 1.0.0). Pushing a tag alone publishes nothing; the release is what starts the build. The newest release is always at `releases/latest/download/Parchment.dmg` in this repository.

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

Earlier versions of Parchment were a Markdown editor that could follow Claude Code through a hook. Both are gone. If you connected that hook, **Parchment > Disconnect from Claude Code…** removes it and its note in `~/.claude/CLAUDE.md`, and saves a backup next to each file.

## Project layout

```
Parchment/                 App target
  App/                     App entry point and preferences
  Plans/                   The Plans window
  Agent/                   Removing the old Claude Code hook
  Resources/               Asset catalog
Packages/ParchmentCore/    Reading Markdown and feature pages, plus ParchmentAgent
                           (finding pages, comments, Claude Code hook events and sessions)
project.yml                XcodeGen project spec
docs/plans/                Plans for the earlier versions
```

## Running core tests

```sh
swift test --package-path Packages/ParchmentCore
```
