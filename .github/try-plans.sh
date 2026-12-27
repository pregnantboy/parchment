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
    for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(args[2])!, keyDown: d); if args.count > 3 { e?.flags = args[3] == "shift" ? .maskShift : .maskCommand }; e?.post(tap: .cghidEventTap); usleep(80_000) }
default: break
}
S
swiftc -O /tmp/ui.swift -o /tmp/ui || exit 1
shot() { id=$(/tmp/ui id); if [ -n "$id" ]; then screencapture -x -l"$id" "shots/$1.png"; fi; screencapture -x "shots/$1-screen.png"; ls -la "shots/$1.png" 2>&1 | awk '{print "  shot", $5, $9}'; }
press() { osascript -e "tell application \"System Events\" to tell process \"Parchment\" to click (first UI element of (entire contents of window 1) whose name is \"$1\" or description is \"$1\")" 2>&1 | cut -c1-160; }
quit() { osascript -e 'tell application id "app.parchment.Parchment" to quit' 2>&1; sleep 3; pkill -x Parchment; sleep 1; }
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' 2>&1
ls -la "$HOME/Parchment" 2>&1 | head -3

echo "1. First launch, no pages"
open -n "$APP"; sleep 8; pgrep -lx Parchment; /tmp/ui list; shot 1-empty
echo "2. Add Sample Plans"
press "Add Sample Plans"; sleep 3; find "$HOME/Parchment" -name '*.md'
[ -d "$HOME/Parchment" ] || { echo "  button by click"; /tmp/ui click 480 440; sleep 3; find "$HOME/Parchment" -name '*.md'; }
sleep 2; shot 2-review
echo "3. Comment on a step"
osascript -e 'tell application "System Events" to tell process "Parchment" to get {role, name, description} of (entire contents of window 1)' 2>&1 | cut -c1-6000

f=$(find "$HOME/Parchment" -name offline-lists.md)
/tmp/ui click 480 540; sleep 2; shot 3-line
/tmp/ui type "Can this be simpler?"; sleep 1; shot 3b-typed; /tmp/ui key 36 shift; /tmp/ui type "second line"; sleep 1; shot 3c-shift-return
/tmp/ui key 36; sleep 2; shot 3d-sent
cat "$HOME/Library/Application Support/Parchment/comments.json"
echo "4. Claude rewrites a line"
[ -n "$f" ] && { sed -i '' 's/Test with two phones in flight mode/Test with two phones, one offline/; s/Merged by item/Merged line by line/' "$f"; sleep 3; shot 4-changed; }
echo "5. The one being built, and the finished one"
/tmp/ui key 53; sleep 1
/tmp/ui click 120 178; sleep 2; shot 5-building
echo "6. Close the window, then click the Dock icon"
osascript -e 'tell application "System Events" to tell process "Parchment" to click (first button of window 1 whose subrole is "AXCloseButton")' 2>&1 | cut -c1-120
sleep 2; pgrep -lx Parchment; /tmp/ui list; open "$APP"; sleep 4; /tmp/ui list
echo "7. Claude writes a plan"
mkdir -p "$HOME/.claude/plans" "$HOME/Library/Application Support/Parchment/Inbox"
printf '# A plan\n\n- [ ] One\n- [ ] Two\n' > "$HOME/.claude/plans/p.md"
printf '{"session_id":"s1","hook_event_name":"PostToolUse","tool_name":"Write","tool_input":{"file_path":"%s"},"cwd":"/tmp"}' "$HOME/.claude/plans/p.md" > "$HOME/Library/Application Support/Parchment/Inbox/1-1.json"
sleep 6; ls "$HOME/Library/Application Support/Parchment/Inbox"; /tmp/ui list
echo "8. The user opens a file, quits, and starts again"
open -a "$APP" "$HOME/.claude/plans/p.md"; sleep 4; /tmp/ui list; shot 8-document
defaults write -g NSQuitAlwaysKeepsWindows -bool true
osascript -e 'tell application id "app.parchment.Parchment" to quit' 2>&1; sleep 4; pgrep -lx Parchment || echo "  quit"
open -n "$APP"; sleep 6; /tmp/ui list; shot 8b-restart
echo "9. Light, and a narrow window"
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false' 2>&1; sleep 2; shot 9-light
osascript -e 'tell application "System Events" to tell process "Parchment" to set size of window 1 to {620, 640}' 2>&1; sleep 2; shot 9b-narrow
echo "10. Started with a file"
quit; open -n -a "$APP" "$HOME/.claude/plans/p.md"; sleep 6; /tmp/ui list
echo "crashes:"; ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i parchment || echo "  none"
exit 0
