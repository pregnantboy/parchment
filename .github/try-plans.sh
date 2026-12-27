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
echo "7. Editor"
osascript -e 'tell application "System Events" to tell process "Parchment" to set size of window 1 to {1024, 674}' 2>&1
press "More"; shot 7-menu; /tmp/ui key 53
echo "crashes:"; ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i parchment || echo "  none"
exit 0
