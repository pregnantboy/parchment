# Parchment

Parchment is a native Markdown editor for the Mac. It edits one pane of plain text and styles it live as you type: the Markdown symbols stay visible but fade back, so headings, lists, quotes, code and tables read like a finished page. It opens and saves ordinary `.md` files, supports several windows, and follows your light or dark appearance.

It is set in an old-style book serif. A reading mode (⇧⌘R) hides the Markdown symbols and locks the text, while checkboxes stay clickable and links open with a click. When the window is wide enough, the outline sits in a panel on the left.

Text size and line spacing are set in Parchment > Settings (15 pt and 1.5 by default; line spacing goes from 0.8 to 2.2).

Two effects give it a storybook feel, and each can be switched off in Parchment > Settings:

- **Ink bleed**: new letters land as wet ink and settle (off while Reduce Motion is on).
- **Ornaments**: wax-seal checkboxes, filigree rules, a decorative quote mark and diamond bullets.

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

## Watching Claude Code plans

Parchment can show the plan Claude Code is working on, live, when Claude Code runs in a terminal on the same Mac.

1. Open **Parchment > Settings** (⌘,) and click **Connect…** under Claude Code. Parchment shows the hook it adds to `~/.claude/settings.json` and saves a backup next to it. It also adds Parchment's tools to Claude Code (see [Claude writing in Parchment](#claude-writing-in-parchment)). Restart any Claude Code sessions that are already running. If you connected with an older Parchment, Settings shows **Update…** instead: it replaces the hook with one that also reports what Claude says and asks.
   It also adds a short note to `~/.claude/CLAUDE.md` asking Claude to keep each task's box up to date (see below).
2. Work with Claude Code as usual. When it writes a plan (in plan mode, or any Markdown file in a `plans` folder or with "plan" in its name), Parchment opens it in the background, one window per session.

While Claude works on the file you can keep typing in it (see [Typing while Claude writes](#typing-while-claude-writes)), and the window shows:

- **The status pill:** who is working (and how many helpers), what they are doing, and progress such as "6 of 9" (from checkboxes or Claude's todo list) or "Step 3 of 7" (a guess from where Claude is editing). Anything that runs longer than ten seconds gets a timer, like "Running the tests 42s". A second line carries Claude's own words: the sentence it is writing while it works, and what its last message came down to once it stops (its closing question, if it asked one). When Claude waits, the pill says what for: "Needs your permission to run swift test", "Asks you: Which color?", "Waiting for you to approve the plan", "Waiting on 1 background task" or "Stopped: Rate limit reached". It shimmers while Claude works and goes still when it waits, on "Done", or on "Last update 6 min ago" (shown only when nothing is running).
- **The activity timeline:** click the pill (or press ⇧⌘A) for the whole story of the session: what you asked, what Claude said, every action with how long it took and whether it worked (with the error if it failed), and what each helper was sent to do and reported back. The top shows a summary of the turn, such as "Working for 3m 05s · 4 files edited · 6 commands · 1 failed", and the helpers at work right now.
- **Recent actions** above the pill, such as "Edited StatusPill.swift ✓", fading after a few seconds.
- **The progress bar** along the top, in the pill and in the timeline has one piece per top-level task. A piece fills as the task's sub-steps (checkboxes indented under it) are ticked. A task marked in progress counts as half done, or as far as Claude's own todo list has got when that list breaks the task down. Blocked tasks are drawn dark. The bar can move back when Claude unticks a box or adds tasks. A glint runs along it while Claude works, and it is fainter when progress is only a guess ("Step 3 of 7").
- **In the text:** new text types in at a reading pace and inks in, changed lines get a vermilion mark in the margin, Claude's caret shows where it last wrote, the current task's circle pulses, ticked boxes fill in, and steps a helper works on are tagged with its name.

### Task states

Plans can mark each task with one of four boxes. Claude updates them as it works, and you can too:

| Markdown | Meaning | Shown as |
|---|---|---|
| `- [ ]` | Not started | Empty circle |
| `- [/]` | In progress | Half-filled vermilion circle |
| `- [!]` | Blocked | Vermilion circle with a bar. Add the reason after the task, like `(blocked: needs an API key)` |
| `- [x]` | Done | Filled circle (a wax seal with Ornaments on), text struck through |

Clicking a circle ticks it, or unticks a done task. `[/]` and `[!]` are a common extension of Markdown: other apps, including GitHub, show them as plain text.

**View > Follow Claude** scrolls to each change (it pauses for a few seconds after you scroll). **View > Stop Following Claude** stops the effects for that window. Turning on Reduce Motion in System Settings stops all the animation.

To undo the setup, click **Disconnect…** in the same place; it removes only Parchment's hook and its note in `CLAUDE.md`.

## Typing while Claude writes

The window never locks. When Claude changes the file while you have unsaved edits, Parchment merges the two line by line: lines only Claude changed come in (as one step you can undo, "Claude's Edit"), and your lines stay. Where you both changed the same lines, your text stays and Claude's version appears as a suggestion in the comments panel, to accept or reject. While Claude works on the file, your edits are saved a second after you stop typing, so Claude reads them before its next change.

## Comments and suggestions

Select some words and choose **Review > Add Comment** (⌥⌘M), or **Review > Suggest Edit** (⇧⌥⌘M) to propose new wording. The panel on the right (**Review > Show Comments**, ⇧⌥⌘C, or the speech bubble in the toolbar) lists threads and suggestions in the order they appear. Commented words are highlighted; suggested words get a dashed underline.

- Reply, resolve, reopen or delete a thread. Tick **Ask Claude** to send it to Claude: Claude makes the change and replies in the thread.
- Accept puts a suggestion's text in the document (undo with ⌘Z); Reject drops it.
- Comments live in a hidden file next to the document (`plan.md` gets `.plan.md.parchment`), never in the Markdown. Each is anchored by a quote of its words, so it finds them again after the file is edited elsewhere; when its words are gone it is listed as detached instead of lost. Moving or renaming the file in Parchment takes the comments along; doing it in Finder leaves them behind.

## Claude writing in Parchment

Connecting Claude Code (above) or Claude Desktop (**Settings > Claude Desktop > Connect…**, then restart Claude Desktop) gives Claude Parchment's tools, served by a small helper inside the app (`Parchment.app/Contents/MacOS/parchment-mcp`). With them Claude can list, open and read the documents open in Parchment (including edits you haven't saved), edit them by quoting the text to change, show a faded placeholder where it will write next, read and answer your comments, and leave comments and suggestions of its own. Its edits type in while you keep typing elsewhere.

- **Settings > Claude's edits > Review Claude's edits before they go in** turns Claude's edits into suggestions to accept or reject.
- When you send a comment to Claude while Claude Code is working on that file, Claude answers it before it stops. When no Claude is running, the comment shows **Waiting for Claude** with **Copy Prompt**, a line to paste into Claude.
- To set it up by hand instead: `claude mcp add --scope user parchment -- /Applications/Parchment.app/Contents/MacOS/parchment-mcp --client claude-code`.

## Earlier versions

Parchment keeps a copy of a document just before each change Claude (or another app) makes. **Review > Earlier Versions…** (⌥⌘Y) shows them; **Restore This Version** puts one back, and ⌘Z undoes that. Copies stay on this Mac, in `~/Library/Application Support/Parchment/History`, the newest 200 per document for 30 days.

## Diagrams, formulas, tables and charts

In reading mode these fenced blocks are drawn as pictures, in light and dark. The file keeps the plain fence, so it still reads anywhere.

| Fence | Drawn as |
|---|---|
| ` ```mermaid ` | A Mermaid diagram (Mermaid 12 is built in; no network needed) |
| ` ```latex ` (or `math`, `tex`) | A typeset formula |
| ` ```csv ` | A table; the first row is the header |
| ` ```chart ` | A bar chart, or a line chart with `type: line` as the first line, then CSV: labels in the first column, a series per other column |

## Export

**File > Export as HTML…** and **Export as PDF…** (⇧⌘E) write the document styled like reading mode, in its serif, light or dark to match the reader's settings. Tick **Include comments as notes** to add open comments at the end.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Bold | ⌘B |
| Italic | ⌘I |
| Strikethrough | ⇧⌘X |
| Inline code | ⌥⌘C |
| Link | ⌘K |
| Body text | ⌘0 |
| Heading 1 to 6 | ⌘1 to ⌘6 |
| Toggle task | ⇧⌘L |
| Indent | ⌘] |
| Outdent | ⌘[ |
| Find | ⌘F |
| Find and replace | ⌥⌘F |
| Next or previous match | ⌘G, ⇧⌘G |
| Find the selected text | ⌘E |
| Focus mode | ⇧⌘F |
| Typewriter mode | ⇧⌘T |
| Reading mode | ⇧⌘R |
| Show or hide outline | ⇧⌘O |
| Bigger text | ⌘+ |
| Smaller text | ⌘− |
| Actual size | ⌥⌘0 |
| Add comment | ⌥⌘M |
| Suggest edit | ⇧⌥⌘M |
| Show or hide comments | ⇧⌥⌘C |
| Earlier versions | ⌥⌘Y |
| Export as PDF | ⇧⌘E |

## Selling Parchment

Everything for selling is built in and switched off until you add your own keys, so a build without them works exactly as before.

1. **Signing and notarization.** Join the Apple Developer Program, export a *Developer ID Application* certificate as a .p12, and add these repository secrets (**Settings > Secrets and variables > Actions**): `APPLE_CERT_P12` (the .p12, base64), `APPLE_CERT_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD` (an app-specific password). CI then signs the app and its helper with the hardened runtime, notarizes the disk image and staples it, so it opens without Gatekeeper warnings.
2. **Updates.** Run Sparkle's `generate_keys` once (it is in `build/SourcePackages/artifacts/sparkle/Sparkle/bin/` after a local build). Put the public key in `project.yml` as `SUPublicEDKey`, and export the private key (`generate_keys -x key.txt`) into the secret `SPARKLE_PRIVATE_KEY`. Each published release then gets an `appcast.xml`, and **Parchment > Check for Updates…** works.
3. **Licenses.** Run `swift scripts/license-tool.swift keygen` on a Mac. Put the public key in `project.yml` as `ParchmentLicensePublicKey`, your store page as `ParchmentStoreURL`, and set `ParchmentRequiresLicense` to `true`. Keep the private key secret; issue a key per buyer with `PARCHMENT_LICENSE_PRIVATE_KEY=<private key> swift scripts/license-tool.swift issue buyer@example.com "Buyer Name"`. Keys are checked offline. New users get a 14-day trial, then a reminder at launch; buyers enter their key in **Settings > License**.

Parchment sends nothing anywhere: documents, comments and history stay on the Mac (and in the folders the user keeps them in).

## Project layout

```
Parchment/                 App target
  App/                     App entry point, menu commands, preferences
  Document/                MarkdownDocument and the Markdown file type
  Theme/                   Colors, fonts and layout metrics
  Editor/                  Text view, styling and drawing
  Window/                  Document window, status pill, outline
  Agent/                   Following Claude Code: hook inbox, file watching, connect dialogs
  Annotations/             Comments, suggestions and placeholders: the sidecar store and panel
  Bridge/                  The local socket the MCP helper talks to, and the tool handlers
  History/                 Copies before each of Claude's changes, and the Earlier Versions sheet
  Export/                  HTML and PDF export
  Licensing/               Trial, license keys and Sparkle updates
  Resources/               Asset catalog
Packages/ParchmentCore/    Markdown parsing and editing logic (merging, anchors, rich blocks, HTML),
                           ParchmentAgent (Claude Code hook events, sessions, plan progress,
                           connecting, licenses) and ParchmentBridge (the MCP tools and socket)
Packages/ParchmentMCP/     parchment-mcp, the MCP server Claude starts (bundled in the app)
scripts/                   license-tool.swift for license signing keys and buyer keys
project.yml                XcodeGen project spec
docs/plans/                Implementation plan
```

## Running core tests

```sh
swift test --package-path Packages/ParchmentCore
```

The MCP helper builds on its own too:

```sh
swift build --package-path Packages/ParchmentMCP
```
