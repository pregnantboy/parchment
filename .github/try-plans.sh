#!/bin/bash
# Temporary, with try-plans.yml.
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
  sips -s format jpeg -s formatOptions 70 -Z 1024 "shots/$1.png" --out "/tmp/$1.jpg" >/dev/null 2>&1
  echo "IMG $1 $(base64 -i "/tmp/$1.jpg" | tr -d '\n')"
}
press() { /tmp/ui press "$1"; sleep 1.5; }
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' 2>&1
echo "1. First launch, no pages"
open -n "$APP"; sleep 7; /tmp/ui list; shot 1-empty
osascript -e 'tell application id "app.parchment.Parchment" to activate' 2>&1; sleep 1; osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 
echo "2. Add Sample Plans"
press "Add Sample Plans"; sleep 2; find "$HOME/Parchment" -name '*.md'; shot 2-review
echo "3. Comment on a step"
press "Send edits in small batches"; shot 3-line
/tmp/ui type "Can this be simpler?"; sleep 1; /tmp/ui key 36 option; sleep 1; /tmp/ui type "Second line"; /tmp/ui key 36 shift; sleep 1; /tmp/ui type "Third line"; sleep 1; shot 3b-two-lines
/tmp/ui key 36; sleep 1; shot 3c-sent; /tmp/ui type "And another"; /tmp/ui key 36; sleep 1; shot 3c2-again
cat "$HOME/Library/Application Support/Parchment/comments.json"; echo
press "Read only"; press "Why?"; shot 3d-cell; press "Copy 3 Comments"; pbpaste; echo
/tmp/ui key 53; sleep 1; shot 3e-escape
echo "4. Claude rewrites lines"
f="$HOME/Parchment/Sample Pantry/offline-lists.md"
sed -i '' 's/Test with two phones in flight mode/Test with two phones, one offline/; s/Merged by item/Merged line by line/; s/Send edits in small batches when signal returns/Send edits one at a time/' "$f"; sleep 3; shot 4-changed
press "Hide Inspector"; shot 4b-no-inspector; press "3 Changed"; press "Show Inspector"
echo "5. The one being built, and the finished one"
press "Share a trail"; shot 5-building; press "Show where a trail starts"; press "Plan, 3 of 6"; press "Show"; shot 5b-open; /tmp/ui tree | tail -60
press "Finished"; press "Shared lists"; shot 5c-finished
echo "6. Light and narrow"
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false' 2>&1; sleep 1
press "Offline lists"; shot 6-light
osascript -e 'tell application "System Events" to tell process "Parchment" to set size of window 1 to {620, 640}' 2>&1; sleep 1; shot 6b-narrow
press "Show Plans"; shot 6c-narrow-list; press "Hide Plans"
press "Merge two people"; shot 6d-narrow-comment
size() { osascript -e "tell application \"System Events\" to tell process \"Parchment\" to set size of window 1 to {$1, $2}" >/dev/null 2>&1; }
# burst <name> <frames>: small pictures as fast as they come, to catch what flickers or jumps.
burst() {
  id=$(/tmp/ui id); for i in $(seq 1 "$2"); do screencapture -x -o -t jpg -l"$id" "/tmp/b-$1-$(printf %02d $i).jpg"; done
}
send() { for f in /tmp/b-$1-*.jpg; do n=$(basename "$f" .jpg); sips -s formatOptions 55 -Z 460 "$f" --out "/tmp/s-$n.jpg" >/dev/null 2>&1; echo "IMG $n $(base64 -i "/tmp/s-$n.jpg" | tr -d '\n')"; done; }
menus() { osascript -e 'tell application "System Events" to tell process "Parchment"
set out to ""
repeat with b in menu bar items of menu bar 1
set out to out & name of b & ": "
try
repeat with i in menu items of menu 1 of b
if name of i is not missing value then set out to out & name of i & ", "
end repeat
end try
set out to out & linefeed
end repeat
return out
end tell' 2>&1; }
echo "7. No editor"
size 1080 760; sleep 1; menus
press "More"; shot 7-menu; /tmp/ui key 53; sleep 0.5
printf '# Notes\n' > "$HOME/notes.md"; open -a "$APP" "$HOME/notes.md" 2>&1; sleep 3; /tmp/ui list
defaults read "$APP/Contents/Info" | grep -i -c "documenttypes"; ls "$APP/Contents/Frameworks" "$APP/Contents/Resources" 2>/dev/null | head -20; du -sh "$APP"
echo "8. Close and reopen"
/tmp/ui key 53; osascript -e 'tell application "System Events" to tell process "Parchment" to click button 1 of window 1' >/dev/null 2>&1; sleep 2; /tmp/ui list; pgrep -x Parchment >/dev/null && echo "  still running" || echo "  QUIT"
open "$APP"; sleep 2; /tmp/ui list; shot 8-reopened
echo "9. Glitches"
osascript -e 'tell application id "app.parchment.Parchment" to activate' 2>&1
burst insp 9 & sleep 0.3; /tmp/ui press "Hide Inspector" >/dev/null; wait; send insp
burst insp2 9 & sleep 0.3; /tmp/ui press "Show Inspector" >/dev/null; wait; send insp2
burst list 9 & sleep 0.3; /tmp/ui press "Hide Plans" >/dev/null; wait; send list; press "Show Plans"
burst open 9 & sleep 0.3; /tmp/ui press "Share a trail" >/dev/null; wait; send open
burst fold 9 & sleep 0.3; /tmp/ui press "Plan, 3 of 6" >/dev/null; wait; send fold
press "Offline lists"
for w in 1400 1180 1060 1000 940 880 820 760 700 640 560 420; do size $w 700; sleep 0.4; burst "w$w" 1; send "w$w"; /tmp/ui list | tail -1; done
size 1080 480; sleep 0.6; shot 9-short; size 1080 760; sleep 0.6
/tmp/ui click 480 560; sleep 0.7; shot 9-click; /tmp/ui key 53; sleep 0.5; shot 9-click-esc
echo "10. The old hook"
mkdir -p "$HOME/.claude" "$HOME/Library/Application Support/Parchment/Inbox"
echo '{"model":"keep","hooks":{"Stop":[{"hooks":[{"type":"command","command":"/x/Parchment/claude-hook.sh"}]},{"hooks":[{"type":"command","command":"mine.sh"}]}]}}' > "$HOME/.claude/settings.json"
printf 'Mine first.\n\n<!-- parchment:task-states:start -->\nx\n<!-- parchment:task-states:end -->\n' > "$HOME/.claude/CLAUDE.md"
echo '{"hook_event_name":"Stop","session_id":"a"}' > "$HOME/Library/Application Support/Parchment/Inbox/1.json"
osascript -e 'tell application id "app.parchment.Parchment" to quit'; sleep 2; open -n "$APP"; sleep 5; /tmp/ui list
menus | head -3; ls "$HOME/Library/Application Support/Parchment/Inbox"
osascript -e 'tell application "System Events" to tell process "Parchment" to click menu item "Disconnect from Claude Code…" of menu 1 of menu bar item 2 of menu bar 1' 2>&1 | tail -1 & sleep 2
screencapture -x "shots/10.png"; sips -s format jpeg -Z 1000 shots/10.png --out /tmp/10-alert.jpg >/dev/null 2>&1; echo "IMG 10-alert $(base64 -i /tmp/10-alert.jpg | tr -d '\n')"
/tmp/ui key 36; sleep 2; ls -A "$HOME/.claude"; cat "$HOME/.claude/settings.json" "$HOME/.claude/CLAUDE.md"; menus | head -3
echo "crashes:"; ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i parchment || echo "  none"
exit 0
