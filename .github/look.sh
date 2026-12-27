#!/bin/bash
# Temporary, with try-connect.yml: the pictures.
APP="$HOME/try/Parchment Plans.app"
cat > /tmp/ui.swift <<'S'
import AppKit
let args = CommandLine.arguments
let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
    .filter { ($0[kCGWindowOwnerName as String] as? String ?? "").hasPrefix("Parchment") && ($0[kCGWindowLayer as String] as? Int) == 0 }
func frame(_ w: [String: Any]) -> CGRect { CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)! }
switch args[1] {
case "list":
    print("  windows: \(list.count)")
    for w in list { print("  -", w[kCGWindowName as String] ?? "(no name)", frame(w), "id", w[kCGWindowNumber as String]!) }
case "id": if let w = list.first { print(w[kCGWindowNumber as String]!) }
case "click":
    guard let w = list.first else { print("no window"); exit(0) }
    let f = frame(w); let p = CGPoint(x: f.minX + Double(args[2])!, y: f.minY + Double(args[3])!)
    for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); usleep(120_000)
    }
case "modes", "mode":
    let d = CGMainDisplayID(); let all = CGDisplayCopyAllDisplayModes(d, nil) as? [CGDisplayMode] ?? []
    if args[1] == "modes" { print("  modes:", Set(all.map { "\($0.width)x\($0.height)" }).sorted()) }
    else if let m = all.filter({ $0.width >= 1500 }).min(by: { $0.width < $1.width }) { print("  set", m.width, m.height, CGDisplaySetDisplayMode(d, m, nil) == .success) ; CGMainDisplayID(); let c = UnsafeMutablePointer<CGDisplayConfigRef?>.allocate(capacity: 1); CGBeginDisplayConfiguration(c); CGConfigureDisplayWithDisplayMode(c.pointee, d, m, nil); CGCompleteDisplayConfiguration(c.pointee, .permanently) }
case "hover":
    guard let w = list.first else { exit(0) }
    let f = frame(w); CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: f.minX + Double(args[2])!, y: f.minY + Double(args[3])!), mouseButton: .left)?.post(tap: .cghidEventTap)
case "type":
    for c in args[2].utf16 { for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: d); var u = c; e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u); e?.post(tap: .cghidEventTap); usleep(15_000) } }
case "key":
    for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(args[2])!, keyDown: d); e?.flags = args.count > 3 ? (args[3] == "option" ? .maskAlternate : args[3] == "shift" ? .maskShift : .maskCommand) : []; e?.post(tap: .cghidEventTap); usleep(80_000) }
case "tree", "press":
    print("  trusted:", AXIsProcessTrusted())
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "app.parchment.Parchment").first else { exit(0) }
    func get(_ e: AXUIElement, _ a: String) -> Any? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, a as CFString, &v); return v }
    func label(_ e: AXUIElement) -> String { ["AXTitle", "AXDescription", "AXValue", "AXHelp"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }.joined(separator: " | ") }
    func walk(_ e: AXUIElement, _ depth: Int, _ visit: (AXUIElement, Int) -> Bool) -> Bool {
        if visit(e, depth) { return true }
        for c in get(e, "AXChildren") as? [AXUIElement] ?? [] where walk(c, depth + 1, visit) { return true }
        return false
    }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    let windows = get(root, "AXWindows") as? [AXUIElement] ?? []
    guard let window = windows.first(where: { (get($0, "AXTitle") as? String) == "Plans" }) ?? windows.first else { print("  no window"); exit(0) }
    if args[1] == "tree" {
        _ = walk(window, 0) { e, d in print(String(repeating: " ", count: d + 2) + (get(e, "AXRole") as? String ?? "?"), label(e).prefix(110)); return false }
    } else {
        let want = args[2]
        // The words of a SwiftUI button can sit on a text inside it.
        func holds(_ e: AXUIElement) -> Bool { walk(e, 0) { x, _ in label(x).contains(want) } }
        let ok = walk(window, 0) { e, _ in
            guard ["AXButton", "AXMenuButton"].contains(get(e, "AXRole") as? String ?? ""), holds(e) else { return false }
            return AXUIElementPerformAction(e, "AXPress" as CFString) == .success
        }
        print("  press", want, ok ? "ok" : "NOT FOUND")
    }
default: break
}
S
swiftc -O /tmp/ui.swift -o /tmp/ui || exit 1
shot() {
  id=$(/tmp/ui id); [ -n "$id" ] && screencapture -x -o -l"$id" "shots/$1.png"; [ -f "shots/$1.png" ] || return
  sips -s format jpeg -s formatOptions 70 -Z 1100 "shots/$1.png" --out "/tmp/$1.jpg" >/dev/null 2>&1
  echo "IMG $1 $(base64 -i "/tmp/$1.jpg" | tr -d '\n')"
}
press() { /tmp/ui press "$1"; sleep 1.5; }
menu() { osascript -e "tell application \"System Events\" to tell process \"Parchment\" to click menu item \"$1\" of menu 1 of menu bar item 2 of menu bar 1" >/dev/null 2>&1; }
screen() { screencapture -x "shots/$1.png"; sips -s format jpeg -s formatOptions 70 -Z 1100 "shots/$1.png" --out "/tmp/$1.jpg" >/dev/null 2>&1; echo "IMG $1 $(base64 -i "/tmp/$1.jpg" | tr -d '\n')"; }
alert() { osascript -e 'tell application "System Events" to tell process "Parchment" to get value of static texts of window 1' 2>&1; }
front() { osascript -e 'tell application id "app.parchment.Parchment" to activate' >/dev/null 2>&1; sleep 0.7; }
state() { for f in "$HOME/Library/Application Support/Parchment/Claude/sessions"/*.json; do python3 -c "import json,sys;print('  state',json.load(open(sys.argv[1]))['state'])" "$f"; done; cat "$HOME/Library/Application Support/Parchment/Claude/errors.log" 2>/dev/null; }
term() { tmux capture-pane -pt c | grep -v '^ *$' | tail -"${1:-14}" | cut -c1-150; }
say() { tmux send-keys -t c -l "$1"; sleep 0.5; tmux send-keys -t c Enter; }
till() { for i in $(seq 1 "$2"); do eval "$1" && return; sleep 1; done; echo "  GAVE UP: $1"; }
page="$HOME/Parchment/pantry/offline-lists.md"

dark() { osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1" 2>&1; sleep 1; }
size() { osascript -e "tell application \"System Events\" to tell process \"Parchment\" to set position of window 1 to {0, 25}" -e "tell application \"System Events\" to tell process \"Parchment\" to set size of window 1 to {$1, $2}" >/dev/null 2>&1; sleep 0.7; }
esc() { /tmp/ui key 53; sleep 0.6; }
echo "1. First launch"
system_profiler SPDisplaysDataType | grep -i resolution
osascript -e 'tell application "Finder" to get bounds of window of desktop'
/tmp/ui modes; /tmp/ui mode; sleep 3; osascript -e 'tell application "Finder" to get bounds of window of desktop'
dark true
mkdir -p "$HOME/.claude"; echo '{"enabledPlugins":{"parchment@parchment-test":true},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/x/Parchment/claude-hook.sh"}]}]}}' > "$HOME/.claude/settings.json"
open -n "$APP"; sleep 7; front; size 1080 760; /tmp/ui list; shot a1-empty; /tmp/ui tree
echo "2. Sheets"
press "Connect to Claude Code"; sleep 1; screen b1-connect; /tmp/ui key 36; sleep 1.5; screen b2-connected; /tmp/ui key 36; sleep 1; shot b3-empty-connected; cat "$HOME/.claude/settings.json"; echo
echo "3. Review"
press "Add Sample Plans"; sleep 2; shot c1-review; /tmp/ui hover 400 549; sleep 0.5; shot c1b-hover; /tmp/ui hover 5 5
press "Send edits in small batches"; sleep 0.6; shot c2-step-open; /tmp/ui type "Can this be simpler?"; sleep 0.4; shot c3-typed; /tmp/ui key 36; sleep 0.8; press "Why?"; shot c4-commented
press "Read only"; sleep 0.6; shot c5-cell-open; press "Why?"; esc; shot c6-commented
press "Full offline database"; sleep 0.6; shot c7b-option; esc; press "Merged by item"; sleep 0.6; shot c7-picked-cell; esc
press "Test with two phones"; sleep 1; shot c8-last-step; esc
f="$HOME/Parchment/Sample Pantry/offline-lists.md"
sed -i '' 's/Test with two phones in flight mode/Test with two phones, one offline/; s/Merged by item/Merged line by line/; s/Send edits in small batches when signal returns/Send edits one at a time/' "$f"; sleep 2.5; shot c9-changed
echo "4. Building and finished"
press "Share a trail"; shot d1-building; press "Show where a trail starts"; press "Plan, 3 of 6"; press "Handoff notes"; sleep 0.6; shot d2-open; size 1080 1000; shot d3-tall; size 1080 760
press "Finished"; press "Shared lists"; shot d4-finished
echo "5. The list, and real clicks on the bar"
/tmp/ui click 230 30; sleep 1; shot e1-no-list; /tmp/ui click 110 30; sleep 1; shot e2-list-back; /tmp/ui tree | head -40
echo "6. Light"
dark false; press "Offline lists"; shot f1-light; press "Share a trail"; shot f2-light-building
press "Offline lists"; press "Save every tap"; sleep 0.6; shot f3-light-open; esc
echo "7. Sizes"
size 620 700; shot g1-smallest; press "Show Plans"; sleep 0.6; shot g2-list-over; esc; press "Hide Plans"
press "Save every tap"; sleep 0.6; shot g3-small-open; esc; dark true
press "Show Plans"; press "Share a trail"; sleep 0.6; shot g4-small-building; size 820 700; shot g5-820; size 1440 900; shot g6-large; press "Offline lists"; shot g7-large-review; size 1080 760
echo "8. Long and odd pages"
mkdir -p "$HOME/Parchment/Sample Harbour Timetables And Tides"
cat > "$HOME/Parchment/Sample Harbour Timetables And Tides/long.md" <<'M'
# Show the next three ferries from the nearest harbour, even when the timetable changed this morning

> People stand on the wrong pier because the printed timetable is out of date by the time they read it, and nobody tells them until the boat has gone.

## Approach

Where should the times come from when the harbour's own page is down?

| | Ask the harbour's page every five minutes and keep the last good answer (my pick) | Read the printed timetable | Let people report what they see |
|---|---|---|---|
| When the page is down | Shows the last good times with their age | ❌ Never knows about changes at all | Depends on who is there |
| Time to build | 2 days | 3 hours | About 3 weeks |
| Trust | High | Low | ❌ Anyone can be wrong |

It's the only one that says how old its times are.

## Steps

- [ ] Fetch the page every five minutes, and stop asking for a while when it answers with an error three times
  - [ ] Keep the last good answer on the phone
  - [ ] Show how old it is
- [ ] Work out the nearest harbour
- [ ] Draw the three next ferries
M
cat > "$HOME/Parchment/Sample Harbour Timetables And Tides/six.md" <<'M'
# Six things to compare

> Many rows.

## Approach

Which map?

| | Drawn by us | Tiles | Photo |
|---|---|---|---|
| Looks | Clean | Busy | Real |
| Offline | Yes | ❌ No | Yes |
| Zoom | Yes | Yes | No |
| Time to build | 3 days | 4 hours | 1 day |
| Cost | Nothing | Per view | Nothing |
| Upkeep | Some | None | None |

## Steps

- [ ] Draw it
M
sleep 2.5; press "Show the next three ferries"; sleep 1; shot h1-long; press "Six things"; sleep 1; shot h2-six; size 620 700; press "Show Plans"; press "Show the next"; sleep 0.6; shot h3-long-small; size 1080 760
echo "9. Disconnect"
(menu "Disconnect from Claude Code…" &); sleep 2; screen i1-disconnect; esc
echo "crashes:"; ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i parchment || echo "  none"
exit 0
