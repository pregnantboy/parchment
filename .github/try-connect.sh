#!/bin/bash
# Temporary, with try-connect.yml.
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
menu() { osascript -e "tell application \"System Events\" to tell process \"Parchment\" to click menu item \"$1\" of menu 1 of menu bar item 2 of menu bar 1" >/dev/null 2>&1; }
screen() { screencapture -x "shots/$1.png"; sips -s format jpeg -s formatOptions 70 -Z 1100 "shots/$1.png" --out "/tmp/$1.jpg" >/dev/null 2>&1; echo "IMG $1 $(base64 -i "/tmp/$1.jpg" | tr -d '\n')"; }
alert() { osascript -e 'tell application "System Events" to tell process "Parchment" to get value of static texts of window 1' 2>&1; }
front() { osascript -e 'tell application id "app.parchment.Parchment" to activate' >/dev/null 2>&1; sleep 0.7; }
state() { for f in "$HOME/Library/Application Support/Parchment/Claude/sessions"/*.json; do python3 -c "import json,sys;print('  state',json.load(open(sys.argv[1]))['state'])" "$f"; done; cat "$HOME/Library/Application Support/Parchment/Claude/errors.log" 2>/dev/null; }
pane() { rm -f /tmp/pane; /usr/bin/screen -S c -X hardcopy /tmp/pane; sleep 0.3; cat /tmp/pane; }
term() { pane | grep -v '^ *$' | tail -"${1:-14}" | cut -c1-150; }
say() { /usr/bin/screen -S c -X stuff "$1"; sleep 0.5; /usr/bin/screen -S c -X stuff "$(printf '\r')"; }
till() { for i in $(seq 1 "$2"); do eval "$1" && return; sleep 1; done; echo "  GAVE UP: $1"; }
page="$HOME/Parchment/pantry/offline-lists.md"
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' 2>&1
echo "1. First launch"
sw_vers; claude --version; python3 --version; /usr/bin/python3 --version
mkdir -p "$HOME/.claude" "$HOME/pantry"; git -C "$HOME/pantry" init -q
echo '{"model":"keep","enabledPlugins":{"parchment@parchment-test":true,"other@x":true},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/x/Parchment/claude-hook.sh"}]},{"hooks":[{"type":"command","command":"true"}]}]}}' > "$HOME/.claude/settings.json"
printf 'Mine first.\n\n<!-- parchment:task-states:start -->\nx\n<!-- parchment:task-states:end -->\n' > "$HOME/.claude/CLAUDE.md"
echo "{\"hasCompletedOnboarding\":true,\"customApiKeyResponses\":{\"approved\":[\"local-dummy\"],\"rejected\":[]},\"projects\":{\"$HOME/pantry\":{\"hasTrustDialogAccepted\":true}}}" > "$HOME/.claude.json"
open -n "$APP"; sleep 7; front; /tmp/ui list; shot 1-empty
echo "2. Connect"
press "Connect to Claude Code"; shot 2-connect; /tmp/ui key 36; sleep 2; shot 2b-connected; /tmp/ui key 36; sleep 1.5; shot 2c-after
find "$HOME/.claude" -type f | grep -v projects; cat "$HOME/.claude/settings.json" "$HOME/.claude/CLAUDE.md"
echo "3. Start a page"
(node .github/try-model.js > /tmp/model.log 2>&1 &)
cat > /tmp/c.sh <<C
cd "$HOME/pantry"; export ANTHROPIC_BASE_URL=http://127.0.0.1:8799 ANTHROPIC_API_KEY=local-dummy CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 TERM=xterm-256color; claude; sleep 600
C
/usr/bin/screen -dmS c /bin/bash /tmp/c.sh
sleep 9; term 12; say "/parchment:start offline lists"; till '[ -f "$page" ] && pane | grep -q "Build it"' 40; sleep 2; term; state; front; shot 3-asking; screen 3b-screen
echo "4. Comment"
press "Send in batches"; /tmp/ui type "MAKEITSIMPLER please"; sleep 0.5; /tmp/ui key 36; sleep 0.6; shot 4-sent; till 'grep -q "one at a time" "$page"' 20; sleep 3; shot 4b-rewritten; term 12; state
press "Add a table"; /tmp/ui type "WHYTABLE?"; sleep 0.5; /tmp/ui key 36; sleep 6; shot 4c-reply; term 12; state
echo "5. Approve"
/tmp/ui key 53; sleep 0.5; press "Approve"; shot 5-approved; till 'grep -q "\[/\]" "$page"' 20; sleep 2.5; shot 5b-building; term 12; state; till 'grep -q "\[x\]" "$page"' 40; sleep 4; shot 5c-idle; term 10; state; cat "$page"
echo "6. Comment while Claude is idle"
press "Plan, 1 of 3"; press "Save taps"; shot 6-line; /tmp/ui type "WHYTABLE again"; sleep 0.5; /tmp/ui key 36; sleep 8; shot 6b-idle-reply; term 10; state
echo "7. End the conversation"
say "/exit"; sleep 5; state; shot 7-ended; pgrep -fl page.py || echo "  no script left running"
echo "8. Disconnect, and connect again from the list"
menu "Disconnect from Claude Code…"; sleep 2; screen 8-disconnect; /tmp/ui key 36; sleep 2; shot 8b-list
ls -A "$HOME/.claude" "$HOME/.claude/skills" "$HOME/Library/Application Support/Parchment" "$HOME/Parchment/pantry"; cat "$HOME/.claude/settings.json" "$HOME/.claude/CLAUDE.md"
press "Connect to Claude Code"; /tmp/ui key 36; sleep 1.5; /tmp/ui key 36; sleep 1; ls -A "$HOME/.claude/skills/parchment"
echo "9. A folder that isn't ours, and a closed window"
menu "Disconnect from Claude Code…"; sleep 1.5; /tmp/ui key 36; sleep 1.5; mkdir -p "$HOME/.claude/skills/parchment"; echo mine > "$HOME/.claude/skills/parchment/SKILL.md"; sleep 1.5
/tmp/ui key 13 command; sleep 1; /tmp/ui list; menu "Connect to Claude Code…"; sleep 2; /tmp/ui list; /tmp/ui key 36; sleep 1.5; shot 9-taken; /tmp/ui key 36; ls -A "$HOME/.claude/skills/parchment"
echo "crashes:"; ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i parchment || echo "  none"
exit 0
