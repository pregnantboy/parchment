# Parchment beyond Claude Docs

**Status:** Built; waiting for a run on a real Mac and for the owner's selling accounts
**Created:** 2026-11-29
**Last updated:** 2026-11-29

## Resume from here

Phases 1 to 9 are built, and Phase 10 is built as far as it can go without the owner's accounts. The core
packages pass `swift test --package-path Packages/ParchmentCore` (190 tests on Linux) and the MCP helper builds
with `swift build --package-path Packages/ParchmentMCP`; the app compiles on the macOS CI runner. Nothing has run
on a real Mac yet.

Next:
1. Try it on a Mac (download the DMG from the latest green "Build" run). Check in particular: typing while a
   Claude Code plan is being written (merge, the "Claude's Edit" undo step, conflicts as suggestion cards);
   the typing reveal; comments panel and sidecar file; Settings > Connect for Claude Code and Claude Desktop,
   then a tool call from each (`/mcp` in Claude Code lists parchment); a comment sent to Claude being answered
   before Claude Code stops; Earlier Versions; reading mode with mermaid, latex, csv and chart fences; both
   exports.
2. Owner actions for selling: the open questions below, then the secrets and keys in README > Selling Parchment.
3. Left out or changed on the way (each could be a follow-up): see "Changes from the plan" below.

## Changes from the plan

- **Typing reveal (Phase 3):** a long change types in faster so it finishes within 1.2 s, instead of typing part
  and fading in the rest.
- **Suggesting (Phase 4):** Review > Suggest Edit proposes new wording for the selected words in the panel,
  instead of a mode that turns all typing into suggestions. Suggested words get a dashed underline; the old and
  new text show struck and plain on the card, not inline in the document.
- **Comments panel (Phase 4):** shown or hidden by the person (toolbar, Review menu), not automatically by window
  width; no margin dots. The sidecar is not watched for outside changes (only Parchment writes it).
- **Review Claude's edits (Phase 4):** applies to edits through Parchment's tools. Claude Code's own Write and
  Edit tools change the file directly; those are merged, with only conflicting lines becoming suggestions.
- **Claude Desktop presence (Phase 6):** tool calls drive the in-text effects (typing, caret, margin marks); there
  is no pill or timeline for Claude Desktop, which sends no hook events.
- **Rewind (Phase 7):** Review > Earlier Versions lists the copies (newest first) with preview and restore,
  rather than buttons on each timeline row.
- **Rich blocks (Phase 8):** drawn in reading mode, like tables; editing mode shows the fence source.
- **Export (Phase 9):** HTML uses system fonts by name (Iowan Old Style) rather than embedding them; mermaid
  and latex blocks are exported as their source in `pre` blocks; comments go in a notes list at the end; no
  running header in the PDF.
- **Licensing (Phase 10):** keys are Ed25519-signed and checked offline, merchant-agnostic; licensing is off
  until `ParchmentRequiresLicense` is set, so the owner's own builds never nag. After the 14-day trial it
  reminds at launch and keeps working.

## Context

Parchment is a native Mac Markdown editor (see `README.md`). It already follows Claude Code live through hooks:
status pill, activity timeline, segmented progress bar, ink-in of new text, margin marks, Claude's caret, Follow
mode and four task states. Prior plans: `docs/plans/2026-11-06-parchment-mac-app.md` and
`docs/plans/2026-11-07-claude-code-plan-view.md`.

Anthropic launched Claude Docs: a web document that Claude edits while the person watches. Text appears as
Claude writes, the person can keep editing at the same time, and the two talk through comments anchored to words
(a comment sent to Claude makes it edit and reply in the thread) and suggestions (accept or reject cards). It also
has placeholder sections that show what Claude is about to write, charts, diagrams, LaTeX, tabs, version history,
sharing and export.

Parchment is one-way today. It shows Claude's work better than Claude Docs (tool activity, helpers, progress,
blocked tasks), but the window is read-only while Claude works and the person cannot answer back inside the
document. This plan makes it two-way while keeping what Claude Docs cannot offer: plain local `.md` files, git,
offline use, privacy and native typography.

The owner uses Parchment personally now and wants to sell it. Requirements from the owner:
- Comments and suggestions live in a hidden file only Parchment reads, never inside the `.md`.
- Works with both Claude Code (terminal) and Claude Desktop.
- The two Claude Docs behaviours to match first: Claude's text visibly typing in, and the person editing at the
  same time.

## Goals

- The person can type anywhere in a document while Claude is writing it, in Claude Code or Claude Desktop, and
  nobody's text is lost.
- Text Claude adds types in at a readable pace (character by character, capped per change) instead of appearing
  at once; Reduce Motion shows it at once.
- Claude can plant placeholder sections ("Risks: what could slip") that show where its next text will land, then
  fill them.
- Comments anchored to words, kept in a hidden sidecar file, with threads. A comment marked "to Claude" reaches
  Claude, Claude acts on it and replies in the thread.
- Suggestions: Claude (or the person, in Suggesting mode) proposes changes that show as accept/reject cards.
  Conflicts between the person's and Claude's edits become suggestions instead of being dropped.
- A local MCP server, used by Claude Code and Claude Desktop, with tools to list open documents, read, edit by
  quoted text, plant placeholders, comment, reply and suggest.
- Rewind: every Claude step in the activity timeline can be previewed and restored.
- Rich blocks drawn from fenced code: Mermaid diagrams, LaTeX, CSV grids and charts. The file stays plain Markdown.
- Export to PDF and HTML in Parchment's typography.
- Ready to sell: Developer ID signed, notarized, auto-updating, with a license and trial.

## Non-goals

- Real-time collaboration between several people, accounts or cloud sync. Parchment stays local-first.
- Sharing links or a web viewer.
- Mac App Store distribution (see Decisions).
- Tabs in one window, date chips, mentions, dropdowns. Possible later; not in this plan.
- Writing comments or suggestions into the `.md` (no CriticMarkup in the file).
- True token streaming. Claude's tool calls arrive whole; the typing effect replays each change (see Decisions).
- An iOS or iPad version.

## Decisions made

- **Where comments, suggestions and document identity live:** Chose a hidden sidecar next to the file,
  `.<filename>.parchment` (for `plan.md`, `.plan.md.parchment`), JSON, over (a) extended attributes, which many
  editors and Claude Code's own writes drop when they replace the file, and (b) a database in Application Support,
  which loses comments when the folder is moved, synced or cloned. The dot hides it in Finder and Parchment is the
  only app that reads it. Parchment renames or moves the sidecar along with the document when it does the rename.
- **Version snapshots for Rewind:** Chose Application Support
  (`~/Library/Application Support/Parchment/History/<document id>/`) over the sidecar, because snapshots are large
  and private to this Mac. The sidecar stores the document id (a UUID) that links the two.
- **Anchoring comments and suggestions:** Chose a text quote anchor (exact quote + up to 32 characters before and
  after + a character offset hint, like the W3C Web Annotation TextQuoteSelector) over line numbers or stable block
  ids. Edits made by other apps, git checkouts and Claude Code's Write tool keep no ids, but a quote with context
  re-finds itself after most edits. An anchor that cannot be found becomes "detached" and is listed, not deleted.
- **Editing while Claude writes to disk (Claude Code's own Edit/Write tools):** Chose a line-based three-way merge
  (base = the last text Parchment and the disk agreed on, ours = the window, theirs = the new disk text) over (a)
  keeping the read-only lock and (b) "last writer wins". Non-overlapping changes merge silently. Where both changed
  the same lines, the person's text stays in the window and Claude's version is added as a suggestion card, so
  nothing is lost and nothing needs a modal dialog.
- **Editing while Claude writes through MCP:** MCP edits are applied to the live window buffer (anchored by quoted
  text), not to the disk, then saved. The person's typing and Claude's edits share one undo stack and one buffer,
  so no merge is needed. The plan's CLAUDE.md note asks Claude to prefer Parchment's MCP tools for documents open
  in Parchment.
- **Saving the person's edits while Claude Code works:** Autosave the person's edits to disk about 1 s after they
  stop typing while a session follows the file. Claude Code's Edit tool then sees "file modified since read",
  re-reads and retries, which is its normal behaviour. The alternative, holding the person's edits until Claude
  stops, would make Claude edit a stale file and lose the person's text at the next merge.
- **Typing animation:** Chose to replay each inserted range character by character (about 90 characters per
  second, each change capped at 1.2 s, the rest of a long change fading in) over showing whole changes with the
  existing ink fade only. Tool calls arrive whole, so this is a replay, not a live stream. The text is in the
  buffer at once (so saving, merging and the person's typing never see half a change); only its drawing is
  revealed. The person typing inside a range that is still revealing finishes that reveal at once.
- **How the MCP server runs:** Chose a small command-line helper bundled in the app,
  `Parchment.app/Contents/MacOS/parchment-mcp`, speaking MCP over stdio and relaying each call to the running app
  over a Unix domain socket (`~/Library/Application Support/Parchment/mcp.sock`). It launches Parchment in the
  background if it is not running. Alternatives: (a) an HTTP server inside the app, which Claude Desktop's local
  config does not take as simply as a command and which opens a port; (b) XPC, which needs a launchd service or a
  sandboxed helper and is harder to package outside the App Store. Stdio works for both Claude Code
  (`claude mcp add`) and Claude Desktop (`claude_desktop_config.json`).
- **MCP library:** The official Swift SDK, `https://github.com/modelcontextprotocol/swift-sdk` (product `MCP`,
  `from: "0.12.0"`), with `StdioTransport` and `withMethodHandler(ListTools.self)` / `withMethodHandler(CallTool.self)`.
  Check the latest version with Context7 when adding it.
- **Getting a comment "to Claude" to Claude:** Claude cannot be woken from outside. Chose three routes together:
  (1) MCP tool `list_comments(to_claude_unanswered: true)` and a CLAUDE.md note asking Claude to check it after
  each change it makes to an open document; (2) Parchment's existing Claude Code hook gains a `Stop` handler that
  returns `{"decision":"block","reason":"<n> comments in <file> are waiting for you: ..."}` when unanswered
  comments to Claude exist for a file that session follows, so Claude keeps going instead of stopping; (3) when
  Claude is idle, the comment card shows "Waiting for Claude" and a "Copy prompt" button ("Answer my Parchment
  comments in plan.md"). Verify the Stop hook's block behaviour against the installed Claude Code version with the
  claude-code-guide agent before building route 2.
- **Claude Desktop activity:** Claude Desktop has no hooks, so for it the status pill is driven by MCP calls only
  ("Claude Desktop · Editing Risks"). The timeline shows the MCP calls. Claude Code keeps its hook-driven pill.
- **Rich blocks:** Render from fenced code in reading mode and as an inline preview below the fence in editing
  mode: ` ```mermaid ` with Mermaid bundled offline in a `WKWebView` snapshot, ` ```latex ` with SwiftMath
  (`https://github.com/mgriebling/SwiftMath`), ` ```csv ` as a grid, ` ```chart ` (CSV with a header plus an
  optional first line `type: line|bar`) with Swift Charts. Alternatives (custom syntax, embedded images) break the
  file in other editors. Check each library's current API with Context7 when adding it.
- **Distribution for sale:** Chose direct sale (Developer ID signing, notarization, Sparkle 2 updates, a license
  key from a merchant of record) over the Mac App Store, because App Store sandboxing forbids writing
  `~/.claude/settings.json`, `~/.claude/CLAUDE.md` and Claude Desktop's config, and blocks the hook inbox. Merchant
  of record is an open question.

## Files touched

Core package (builds and tests on Linux):
- `Packages/ParchmentCore/Package.swift` (modify) - add target `ParchmentBridge` (MCP message types shared by app
  and helper), add `swift-sdk` dependency for the helper, add `ParchmentBridgeTests`.
- `Packages/ParchmentCore/Sources/ParchmentCore/SequenceDiff.swift` (create) - Myers diff over any equatable
  sequence, with an edit limit past which the middle is one hunk.
- `Packages/ParchmentCore/Sources/ParchmentCore/ThreeWayMerge.swift` (create) - line-based diff3: merged text,
  list of conflict hunks (ours, theirs, base ranges).
- `Packages/ParchmentCore/Sources/ParchmentCore/TextAnchor.swift` (create) - quote + prefix + suffix + offset
  hint; `resolve(in:)` returns a range or nil; fuzzy fallback when context changed.
- `Packages/ParchmentCore/Sources/ParchmentCore/AnchorTracker.swift` (create) - shifts resolved anchor ranges
  through a `TextChange`, marks anchors detached when their text is deleted.
- `Packages/ParchmentCore/Sources/ParchmentCore/Annotations.swift` (create) - `DocumentAnnotations` (document id,
  comment threads, suggestions, placeholders), `Comment` (author: person or Claude Code or Claude Desktop, body,
  date, `toClaude`, answered, resolved), `Suggestion` (anchor, replacement, author, origin: MCP, merge conflict
  or person). Codable, with a `version` field.
- `Packages/ParchmentCore/Sources/ParchmentCore/QuotedEdit.swift` (create) - applies "replace this quoted text
  with that" and "insert after this quoted text" to a string, with `nth` for repeats, returning `TextChange` or a
  typed error (not found, ambiguous).
- `Packages/ParchmentCore/Sources/ParchmentCore/RevealSchedule.swift` (create) - pure timing for the typing
  replay: given inserted ranges and a time, which characters are visible.
- `Packages/ParchmentCore/Sources/ParchmentCore/RichBlock.swift` (create) - recognises mermaid, latex, csv and
  chart fences; parses CSV and the chart header.
- `Packages/ParchmentCore/Sources/ParchmentBridge/BridgeMessage.swift` (create) - request and response types sent
  over the socket (newline-delimited JSON).
- `Packages/ParchmentCore/Sources/ParchmentBridge/ToolCatalog.swift` (create) - the MCP tool names, descriptions
  and input schemas, in one place for helper and app.
- `Packages/ParchmentCore/Sources/ParchmentAgent/HookInstaller.swift` (modify) - add the `Stop` hook handling for
  waiting comments; MCP registration helpers for Claude Code and Claude Desktop config files.
- `Packages/ParchmentCore/Sources/ParchmentAgent/InstructionsInstaller.swift` (modify) - CLAUDE.md note gains:
  use Parchment's MCP tools for files open in Parchment; check comments to Claude after each change.
- `Packages/ParchmentCore/Sources/ParchmentAgent/AgentSession.swift` (modify) - sessions that come from MCP
  (Claude Desktop) as well as hooks; record a snapshot id per timeline step.
- `Packages/ParchmentCore/Tests/ParchmentCoreTests/MergeTests.swift`, `AnchorTests.swift`, `AnnotationsTests.swift`
  (created in Phase 1), `RevealScheduleTests.swift`, `RichBlockTests.swift` (create) - unit tests.
- `Packages/ParchmentCore/Tests/ParchmentBridgeTests/BridgeMessageTests.swift` (create) - round-trip encoding.

MCP helper:
- `ParchmentMCP/main.swift` (create) - stdio MCP server using `MCP`'s `Server` and `StdioTransport`; relays each
  tool call to the app socket; launches the app with `NSWorkspace`/`open -g -b app.parchment.Parchment` if the
  socket is missing; waits up to 5 s.
- `project.yml` (modify) - new `ParchmentMCP` command-line tool target, embedded in the app's `Contents/MacOS`
  via a copy-files phase; `swift-sdk` package; later Sparkle and SwiftMath packages.

App:
- `Parchment/Bridge/BridgeServer.swift` (create) - Unix socket listener in the app; routes requests to documents.
- `Parchment/Bridge/DocumentRegistry.swift` (create) - open windows by path and id; opens a file in the
  background when a tool names one that is not open.
- `Parchment/Bridge/ToolHandlers.swift` (create) - implements each tool against an `EditorController`.
- `Parchment/Annotations/AnnotationStore.swift` (create) - loads, saves (debounced, atomic) and watches the
  sidecar; follows renames done in Parchment.
- `Parchment/Annotations/CommentsPanel.swift` (create) - right-side panel of threads and suggestion cards; a
  margin dot beside annotated lines when the panel is hidden.
- `Parchment/Annotations/SuggestionCard.swift` (create) - old text struck, new text, Accept / Reject.
- `Parchment/Editor/AnnotationDrawing.swift` (create) - highlight anchored ranges, draw suggestions inline (struck
  and inserted text) and placeholder blocks.
- `Parchment/Editor/TypingReveal.swift` (create) - draws revealing text using `RevealSchedule`; a soft caret at the
  reveal point.
- `Parchment/Editor/AgentEffects.swift` (modify) - hand inserted ranges to `TypingReveal` instead of only ink.
- `Parchment/Editor/EditorCoordinator.swift` (modify) - `fileDidChangeOnDisk` merges with `ThreeWayMerge`
  instead of skipping edited documents; keeps the base text; autosave while followed.
- `Parchment/Editor/ParchmentTextView.swift` (modify) - remove the agent read-only lock (`isAgentReadOnly`);
  keep reading-mode lock; Suggesting mode turns typing into suggestions.
- `Parchment/Editor/EditorView.swift`, `Parchment/Window/PlanStatus.swift`, `Parchment/Window/DocumentWindowView.swift`
  (modify) - drop `isReadOnly` plumbing; add the comments panel and toolbar toggle.
- `Parchment/Window/AgentTimeline.swift` (modify) - Preview and Restore buttons per step.
- `Parchment/History/SnapshotStore.swift` (create) - writes a snapshot before each Claude change, keeps the last
  200 per document or 30 days.
- `Parchment/Editor/RichBlockRenderer.swift` (create) - draws rich block previews; caches images by fence text.
- `Parchment/Resources/mermaid.min.js` (create) - bundled Mermaid, pinned version.
- `Parchment/Export/Exporter.swift` (create) - HTML (inline CSS, fonts embedded) and PDF via a print operation.
- `Parchment/App/ParchmentCommands.swift` (modify) - Comment (⌥⌘M), Suggesting mode (⌥⌘S), Export, Rewind.
- `Parchment/App/SettingsView.swift` (modify) - Claude section: Connect Claude Code, Connect Claude Desktop,
  "Show Claude's edits as suggestions", typing speed; License section.
- `Parchment/Agent/ClaudeConnection.swift` (modify) - connect dialogs show the MCP entries they add.
- `Parchment/Licensing/LicenseManager.swift` (create) - trial clock and key check.
- `Parchment/Info.plist` / `project.yml` (modify) - Sparkle feed URL and public key.
- `.github/workflows/build.yml` (modify) - build the helper, sign with Developer ID, notarize, staple, publish
  the Sparkle appcast.
- `README.md` (modify) - document comments, suggestions, MCP setup, rewind, rich blocks, export.

## Phases

### Phase 1: Core models (merge, anchors, sidecar)

- [x] `ThreeWayMerge` with tests: clean merge, both sides same change, overlapping conflict, insert at same
      point, deletes vs edits, CRLF and trailing newline.
- [x] `TextAnchor` and `AnchorTracker` with tests: re-find after edits before, inside and after the quote;
      repeated quotes resolved by offset hint; detached when deleted.
- [x] `Annotations` model, JSON round trip, unknown future `version` refused cleanly.
- [x] `QuotedEdit` with tests: replace, insert before or after, `nth`, not found, ambiguous.

Files: `Packages/ParchmentCore/Sources/ParchmentCore/{ThreeWayMerge,TextAnchor,AnchorTracker,Annotations,QuotedEdit}.swift`, matching tests
Verify: `swift test --package-path Packages/ParchmentCore` passes on Linux and on the CI macOS runner.

### Phase 2: Edit while Claude writes (disk route)

- [x] Keep a base text per window: the text last loaded from or saved to disk.
- [x] `fileDidChangeOnDisk` merges base, window and disk with `ThreeWayMerge`; applies the merge as one external
      change so existing effects still run; sets base to the disk text.
- [x] Conflict hunks: keep the person's text, record Claude's version as a `Suggestion` with origin
      `mergeConflict` (stored in memory until Phase 4 adds the sidecar UI; then persisted).
- [x] Remove the agent read-only lock; keep Follow Claude but pause it while the person types.
- [x] Autosave about 1 s after typing stops while a session follows the file.
- [x] Undo: Claude's merged changes are their own undo groups and never join the person's typing group.

Files: `Parchment/Editor/EditorCoordinator.swift`, `Parchment/Editor/ParchmentTextView.swift`, `Parchment/Editor/EditorView.swift`, `Parchment/Window/PlanStatus.swift`, `Parchment/Window/DocumentWindowView.swift`
Verify: on a Mac, run a Claude Code plan, type in a different section while Claude edits: both survive, the
file on disk has both, Claude's Edit retries cleanly after "modified since read". Type in the same line Claude
changes: your text stays, Claude's change is listed as a conflict.

### Phase 3: Typing reveal and placeholders

- [x] `RevealSchedule` with tests (rate, cap, multiple overlapping ranges, finishing early).
- [x] `TypingReveal` draws unrevealed characters clear and a soft vermilion caret at the reveal point; existing
      ink fade applies to each character as it appears.
- [x] The person typing in or before a revealing range finishes that reveal at once.
- [x] Reduce Motion and the Ink bleed setting off: show at once.
- [x] Placeholder blocks: a faded italic line with the intent ("Risks: what could slip") and a slow shimmer,
      drawn from `Annotations.placeholders`, not stored in the `.md`.

Files: `Packages/ParchmentCore/Sources/ParchmentCore/RevealSchedule.swift`, `Parchment/Editor/TypingReveal.swift`, `Parchment/Editor/AgentEffects.swift`, `Parchment/Editor/AnnotationDrawing.swift`
Verify: package tests pass; on a Mac a 400-character insert types in over about 1.2 s and stays smooth at 120 Hz
in Instruments; typing during the reveal is not delayed.

### Phase 4: Comments and suggestions UI with the sidecar

- [x] `AnnotationStore`: load on open, save debounced and atomic, watch for outside changes, carry along on
      Save As and rename.
- [x] Comment command (⌥⌘M) on a selection; threads with replies, resolve, delete; "Send to Claude" toggle.
- [x] Comments panel on the right (auto-hidden when the window is narrow); anchored ranges highlighted; margin
      dot when hidden; detached comments listed at the top of the panel.
- [x] Suggestion cards with Accept and Reject; inline drawing of struck and inserted text.
- [x] Suggesting mode (⌥⌘S): the person's own typing becomes suggestions.
- [x] Setting "Show Claude's edits as suggestions": merged and MCP edits become cards instead of applying.

Files: `Parchment/Annotations/*`, `Parchment/Editor/AnnotationDrawing.swift`, `Parchment/Editor/ParchmentTextView.swift`, `Parchment/App/ParchmentCommands.swift`, `Parchment/App/SettingsView.swift`
Verify: comment a word, edit the file in another editor above that word, reopen: the comment still points at the
word. Delete the word: the comment shows as detached. The `.md` has no extra text; `.<name>.parchment` holds the
threads.

### Phase 5: MCP bridge

- [x] `ParchmentBridge` target: `BridgeMessage`, `ToolCatalog`, tests.
- [x] `BridgeServer` socket in the app (one connection per MCP client, client name from MCP `initialize`).
- [x] `ParchmentMCP` helper target, embedded in the app; launches the app if needed.
- [x] Tools:
      `list_documents` (open windows: path, title, id, Claude session),
      `open_document(path)`,
      `read_document(path, with_annotations?)` (text plus comments and suggestions with their quotes),
      `edit_document(path, edits: [{find, nth?, replace_with | insert_before | insert_after}])`,
      `add_placeholder(path, after_heading | at_end, intent)` returning an id, `fill_placeholder(id, markdown)`,
      `list_comments(path, to_claude_unanswered?)`, `reply_to_comment(thread_id, body, resolve?)`,
      `add_comment(path, quote, body)`, `suggest_edit(path, find, replace_with, note?)`.
- [x] Each edit goes through `QuotedEdit` on the live buffer, runs the typing reveal, and returns the new text
      around the change so Claude can chain edits without a re-read.
- [x] Errors say what to do: "quote not found, read_document again", "quote appears 3 times, pass nth".

Files: `Packages/ParchmentCore/Sources/ParchmentBridge/*`, `ParchmentMCP/main.swift`, `Parchment/Bridge/*`, `project.yml`, `Packages/ParchmentCore/Package.swift`
Verify: `npx @modelcontextprotocol/inspector /Applications/Parchment.app/Contents/MacOS/parchment-mcp` lists the
tools and an `edit_document` call types into the open window while the person keeps typing elsewhere.

### Phase 6: Connect Claude Code and Claude Desktop

- [x] Settings > Claude: "Connect Claude Code" adds the MCP server at user scope (equivalent of
      `claude mcp add --scope user parchment -- <helper path>`; edit `~/.claude.json` directly only if the CLI is
      absent, checking the current format with the claude-code-guide agent first) besides the existing hook.
- [x] "Connect Claude Desktop" adds `mcpServers.parchment` to
      `~/Library/Application Support/Claude/claude_desktop_config.json` with a backup, and tells the person to
      restart Claude Desktop. Consider shipping an `.mcpb` bundle as a second option.
- [x] Update the CLAUDE.md note (prefer MCP tools for files open in Parchment; check comments to Claude).
- [x] Stop hook route for waiting comments (verify behaviour first, see Decisions).
- [ ] Claude Desktop sessions in `AgentSession` from MCP calls; pill and timeline for them.
- [x] Disconnect removes only Parchment's entries from each file.

Files: `Packages/ParchmentCore/Sources/ParchmentAgent/{HookInstaller,InstructionsInstaller,AgentSession}.swift`, `Parchment/Agent/ClaudeConnection.swift`, `Parchment/App/SettingsView.swift`
Verify: in Claude Code `/mcp` lists parchment as connected; in Claude Desktop the tools appear; asking either
"add a Risks section to my open plan" types it in while the person edits. A comment sent to Claude while Claude
Code is working is answered in its thread before Claude stops.

### Phase 7: Rewind

- [x] `SnapshotStore`: snapshot before each Claude change (hook route and MCP route), linked to the timeline step.
- [x] Timeline: Preview (read-only diff against now) and Restore (one undoable change; current text is
      snapshotted first).
- [x] Pruning: 200 snapshots or 30 days per document.

Files: `Parchment/History/SnapshotStore.swift`, `Parchment/Window/AgentTimeline.swift`, `Packages/ParchmentCore/Sources/ParchmentAgent/AgentSession.swift`
Verify: after a 10-step Claude run, restore step 3; undo brings the latest text back.

### Phase 8: Rich blocks

- [x] `RichBlock` parsing with tests.
- [x] Renderer for mermaid (offline bundled script, rendered to an image off screen), latex (SwiftMath), csv
      grid, chart (Swift Charts); light and dark; cached by fence text.
- [x] Reading mode shows the render in place of the fence; editing mode shows it under the fence.
- [x] Render errors show the message in small type, never block typing.

Files: `Packages/ParchmentCore/Sources/ParchmentCore/RichBlock.swift`, `Parchment/Editor/RichBlockRenderer.swift`, `Parchment/Resources/mermaid.min.js`, `project.yml`
Verify: a test document with one of each block renders in both appearances and in reading mode; editing the
fence updates the render within 300 ms.

### Phase 9: Export

- [x] HTML: styled like reading mode, fonts embedded, rich blocks as inline SVG or PNG.
- [x] PDF: print operation with page margins, running header with the title, ornaments if on.
- [x] Option to include comments as footnotes.

Files: `Parchment/Export/Exporter.swift`, `Parchment/App/ParchmentCommands.swift`
Verify: exporting the README produces a PDF and an HTML file that open in Preview and Safari and match reading
mode.

### Phase 10: Ready to sell

- [ ] Apple Developer Program membership (owner action), Developer ID Application certificate in CI secrets.
- [x] CI signs app and helper with hardened runtime, notarizes with `notarytool`, staples, builds the DMG.
- [x] Sparkle 2: feed URL, EdDSA key, appcast generated in CI on release.
- [x] Licensing: trial (14 days, open question) then license key via the chosen merchant; key checked offline
      with a signed payload, online activation optional.
- [x] Settings > License; About window; privacy note (no data leaves the Mac).
- [ ] Website or store page, screenshots, short demo video of Claude typing while the person edits.

Files: `.github/workflows/build.yml`, `project.yml`, `Parchment/Info.plist`, `Parchment/Licensing/LicenseManager.swift`, `Parchment/App/SettingsView.swift`, `README.md`
Verify: a notarized DMG downloaded on a clean Mac opens with no Gatekeeper warning; Sparkle finds a newer test
release; the trial expires and a test key unlocks.

## Edge cases considered

- **Claude and the person change the same line:** person's text stays, Claude's becomes a suggestion (Phase 2).
- **Claude Code's Edit fails because the person saved:** Claude re-reads and retries; autosave is debounced so it
  does not save on every keystroke.
- **Claude uses Write to replace the whole file:** merge still works line by line; if the whole file conflicts,
  every hunk becomes one suggestion rather than dozens (group adjacent hunks).
- **File edited by another app while Parchment is closed:** anchors re-find by quote and context; failures are
  listed as detached.
- **Sidecar missing, corrupt or from a newer Parchment:** missing means no annotations; corrupt is renamed to
  `.<name>.parchment.broken` and a new one started; newer version is left untouched and annotations are read-only.
- **File renamed or moved outside Parchment:** the sidecar is orphaned. Parchment looks for a sidecar with the
  same document id in the same folder on open; otherwise annotations are lost for that file. Documented.
- **Git:** sidecar files show up in `git status`. Open question whether Parchment offers to add
  `.*.parchment` to `.gitignore`.
- **Two MCP clients edit the same document:** calls are serialised on the main actor; each sees the other's
  result in the returned context.
- **MCP edit names a file that is not open:** opened in the background; if the path does not exist, an error.
- **Helper started with the app not running or not installed in /Applications:** the helper finds the app by
  bundle id; error message tells the person to open Parchment once.
- **Huge documents (over 1 MB):** merge is line-based and linear enough; typing reveal skips changes over
  5,000 characters (fade only).
- **Reading mode while Claude writes:** still locked for the person; Claude's edits apply and reveal.
- **Reduce Motion:** no reveal, no shimmer, no placeholder animation.
- **Comment to Claude when no Claude is running:** shown as "Waiting for Claude" with Copy prompt.
- **Undo after accepting a suggestion:** the accept is one undo step and restores the card.

## Verification

1. `swift test --package-path Packages/ParchmentCore` (all core, agent and bridge tests).
2. The "Build" workflow on GitHub Actions is green (app and helper compile, no new warnings).
3. Manual end to end on a Mac:
   - Claude Code: plan mode run with the person typing in another section; then comment "to Claude" on a step;
     Claude edits and replies before stopping.
   - Claude Desktop: "Draft a launch plan in Parchment" with a new file; placeholders appear, then each section
     types in while the person fixes a typo in the title.
   - Accept and reject a suggestion, rewind to an earlier step, export to PDF.
   - Turn on Reduce Motion and repeat one run: no animation, same text.

## Open questions

- Merchant of record for sales: Paddle, Lemon Squeezy or another? Price and trial length?
- Should Parchment offer to add `.*.parchment` to a repository's `.gitignore`, or should sidecars be committed so
  comments travel with the repo?
- Does the Stop hook's `decision: block` still work this way in the owner's Claude Code version? Check before
  Phase 6.
- Is the name "Parchment" free to use commercially (trademark search) and is a domain available?
- Which Mermaid and SwiftMath versions to pin (check with Context7 at Phase 8).
