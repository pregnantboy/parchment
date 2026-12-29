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
case "at":
    let q = CGPoint(x: Double(args[2])!, y: Double(args[3])!)
    for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: q, mouseButton: .left)?.post(tap: .cghidEventTap); usleep(120_000) }
case "drag", "hold":
    guard let w = list.first else { exit(0) }
    let f = frame(w); let a = args[2...5].map { Double($0)! }
    func post(_ t: CGEventType, _ x: Double, _ y: Double) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: f.minX + x, y: f.minY + y), mouseButton: .left)?.post(tap: .cghidEventTap); usleep(25_000) }
    post(.mouseMoved, a[0], a[1]); post(.leftMouseDown, a[0], a[1])
    for i in 1...20 { let k = Double(i) / 20; post(.leftMouseDragged, a[0] + (a[2] - a[0]) * k, a[1] + (a[3] - a[1]) * k) }
    if args[1] == "drag" { usleep(200_000); post(.leftMouseUp, a[2], a[3]) }
case "up":
    if let p = CGEvent(source: nil)?.location { CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
case "rclick":
    guard let w = list.first else { exit(0) }
    let f = frame(w); let p = CGPoint(x: f.minX + Double(args[2])!, y: f.minY + Double(args[3])!)
    for t in [CGEventType.rightMouseDown, .rightMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .right)?.post(tap: .cghidEventTap); usleep(100_000) }
case "hover":
    guard let w = list.first else { exit(0) }
    let f = frame(w); CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: f.minX + Double(args[2])!, y: f.minY + Double(args[3])!), mouseButton: .left)?.post(tap: .cghidEventTap)
case "type":
    for c in args[2].utf16 { for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: d); var u = c; e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u); e?.post(tap: .cghidEventTap); usleep(15_000) } }
case "key":
    for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(args[2])!, keyDown: d); e?.flags = args.count > 3 ? (args[3] == "commandoption" ? [.maskCommand, .maskAlternate] : args[3] == "option" ? .maskAlternate : args[3] == "shift" ? .maskShift : .maskCommand) : []; e?.post(tap: .cghidEventTap); usleep(80_000) }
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
    func place(_ e: AXUIElement, _ w: AXUIElement) -> String {
        func box(_ e: AXUIElement) -> CGRect { var p = CGPoint.zero, s = CGSize.zero
            if let v = get(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = get(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }; return CGRect(origin: p, size: s) }
        let a = box(e), b = box(w); return "@\(Int(a.minX - b.minX)),\(Int(a.minY - b.minY)) \(Int(a.width))x\(Int(a.height))"
    }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    let windows = get(root, "AXWindows") as? [AXUIElement] ?? []
    guard let window = windows.first(where: { (get($0, "AXTitle") as? String ?? "").contains(ProcessInfo.processInfo.environment["WIN"] ?? "Plans") }) ?? windows.first else { print("  no window"); exit(0) }
    if args[1] == "tree" {
        _ = walk(window, 0) { e, d in print(String(repeating: " ", count: d + 2) + (get(e, "AXRole") as? String ?? "?"), label(e).prefix(110), place(e, window)); return false }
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

export WIN=Plans
P="$HOME/Library/Application Support/Parchment/projects.json"

page() { mkdir -p "$HOME/Parchment/$1"; printf "$3" > "$HOME/Parchment/$1/$2.md"; }
S="$HOME/Library/Application Support/Parchment/Claude/sessions"; mkdir -p "$S"

O=/Applications/Orca.app; orca() { "$O/Contents/Resources/bin/orca" "$@"; }
lead() { osascript -e 'tell application "System Events" to get name of first process whose frontmost is true'; }
now() { echo "  in front: $(lead)  shown: $(osascript -e 'tell application "System Events" to tell process "Orca" to get name of window 1' 2>&1)"; }
echo "1. Install Orca"
mv $O /tmp/Orca.app
page pantry offline-lists "# Offline lists\n\n> Lists go blank in the supermarket basement.\n\n## Steps\n\n- [x] Add a table\n- [/] Send edits in small batches\n- [ ] Merge two people's edits\n"
python3 - <<'Y'
import json,os,time
d=os.path.expanduser('~/Library/Application Support/Parchment/Claude/sessions/')
json.dump({"page":os.path.realpath(os.path.expanduser('~/Parchment/pantry/offline-lists.md')),"state":"ended","pid":1,"at":time.time(),"cwd":"/nowhere","orca":{"terminal":"term_x","pane":"a:b","worktree":"x::/nowhere"}},open(d+'1.json','w'))
Y
look() { echo "  in front: $(lead)  Parchments: $(pgrep -x Parchment | wc -l)"; /tmp/ui list; osascript -e 'tell application "System Events" to tell process "Parchment" to get {name, role, subrole} of windows' -e 'tell application "System Events" to tell process "Parchment" to get value of static texts of sheet 1 of window 1' 2>&1; screen "$1"; }
/tmp/ui mode; dark true; open "$APP"; sleep 7; front; size 1080 720
echo "2. No Orca"; press "Offline lists"; /tmp/ui press "Open in Orca"; sleep 3; look g1-missing; /tmp/ui key 36; sleep 1; look g2-after
echo "3. With Orca, nothing to find"
mv /tmp/Orca.app $O; open -g -a $O; sleep 15; front; sleep 1; look g3-before
/tmp/ui press "Open in Orca"; sleep 7; look g4-inorca
front; sleep 1; look g5-back; /tmp/ui key 36; sleep 1; look g6-ok
/tmp/ui press "Open in Orca"; sleep 7; open "$APP"; sleep 2; look g7-open
echo "crashes:"; ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i parchment || echo "  none"
exit 0
