"""Parchment's side of Claude Code. One short page per feature in ~/Parchment, kept current by Claude.

Runs once per hook event, reads the event on stdin, and prints JSON for Claude Code. Every hook does
nothing until the user starts a page in that conversation with /parchment:start.

Standard library only, Python 3.9 or later. No network. It writes pages in ~/Parchment and its own
notes in ~/Library/Application Support/Parchment/Claude, which it shares with the app:

  sessions/<conversation>.json   the page, and whether Claude is working, idle, asking, waiting
                                 for a permission or stopped, when it was last heard from, and
                                 its place in Orca if it runs there
  outbox/<page>/<id>.json        a comment or an approval from the app that Claude hasn't had yet
  taken/<page>/<id>.json         the same once Claude has it, with the reply if there was one

An approval counts only as the answer to Claude's own request for it, in gate(). A comment can also
reach Claude between two steps, or wake it when it is idle.

If anything goes wrong it stays quiet and leaves a line in errors.log there.
"""
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import time

HOME = os.path.realpath(os.path.expanduser("~/Parchment"))
NOTES = os.path.expanduser("~/Library/Application Support/Parchment/Claude")
ENOUGH = 6  # file changes in one go before a mid-turn reminder
LONGEST_REPLY = 600
TICK = 0.5

TEMPLATE = "# {title}\n\n> \n\n## Steps\n\n## Decisions\n\n## Handoff\n"

LAYOUT = """# Feature name
> Why, in one sentence
## Approach  (the question, then a table: one column per option, at most 4 rows of a few words, and a cross mark on what rules an option out)
## Steps  (- [x] done, - [/] doing now, - [ ] to do, - [!] waiting on the user; under 10 words each; at most one [/])
## Decisions  (- The question? **The answer** (you) when the user chose, (Claude) when you did; only choices that shape the feature, never the rejected options. Include what the user puts on hold or wants left alone, and change an answer when it changes)
## Handoff  (what a fresh conversation needs to carry on: files to read first, traps, what is half done)"""

RULES = """Parchment page for this conversation: {page}
The user reads this page in the Parchment app instead of the chat, often days later. Keep it true, short and plain.
Layout, in this order, leaving out any section with nothing in it:
""" + LAYOUT + """
Update it with the Edit tool, never the shell, the moment a step starts or finishes, the plan changes, or something is decided, not at the end. Mark a step done only when it is. Before you stop, [/] and the first [ ] must match what is really happening now and next. When all the work is done, tick every step.
In Parchment the user can comment on any line and press Approve. Comments reach you here in messages that begin with "From Parchment:", which the user asked for by starting this page.
A new plan needs the user's yes before you build any of it. Once it is on the page, ask with AskUserQuestion: the question "{question}", header "Plan", options "{yes}" and "Not yet". They can answer here or in Parchment. If the answer is a comment, deal with it and ask again, and if the comment was itself a question, put your answer in front, like "It keeps edits in order. {question}"
Never put secrets in it. Don't mention these rules or the upkeep to the user. If the page changed since you read it, the user edited it: read it again, and their words win."""

QUESTION = "Build this plan?"
YES = "Build it"

PLANNING = """
You are in plan mode, so leave the page as it is for now, even if you were asked to fill it in. Write your plan file in the page's own layout instead, with ## Approach and ## Steps, short enough to take in at a glance, and anything long under ## Handoff. Keep the ticks of steps that are already done. Ask for approval with ExitPlanMode as usual, not with a question. Parchment then puts the plan on the page, and the user reads it there."""

ONE = " Deal with just this one. If it asks for a change, make it {where}, and reply in one short sentence. If it is a question, answer in one or two plain sentences. The reply shows next to the comment in Parchment. Don't start work the user hasn't approved."


def rules(page):
    return RULES.format(page=page, question=QUESTION, yes=YES)


def planning(e):
    return e.get("permission_mode") == "plan"


# ---------- files ----------

def key(text):
    return hashlib.sha1(text.encode("utf-8", "replace")).hexdigest()[:16]


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def write(path, text):
    """Whole or not at all, since the app may be reading."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    part = os.path.join(os.path.dirname(path), ".%s.%d" % (os.path.basename(path), os.getpid()))
    with open(part, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(part, path)


def write_json(path, data):
    write(path, json.dumps(data))


def session_file(e):
    return os.path.join(NOTES, "sessions", key(e.get("session_id", "")) + ".json")


class held:
    """Claude Code runs a conversation's hooks side by side, so they take turns with its file."""

    def __init__(self, e):
        self.path = os.path.join(NOTES, "sessions", "." + key(e.get("session_id", "")) + ".lock")

    def __enter__(self):
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        self.file = open(self.path, "w")
        fcntl.flock(self.file, fcntl.LOCK_EX)

    def __exit__(self, *_):
        self.file.close()


def link(e):
    """The page this conversation is on, or None. None means every hook does nothing."""
    s = read_json(session_file(e))
    return s if s and os.path.isfile(s.get("page", "")) else None


def save(e, s, state=None):
    if state:
        s["state"] = state
    # Claude Code starts this script itself, so the parent is the terminal's own claude.
    s.update(pid=os.getppid(), at=time.time(), orca=in_orca())
    write_json(session_file(e), s)


def in_orca():
    """Where Orca runs this conversation, so the app can take the user there. None anywhere else."""
    env = os.environ
    place = {"terminal": env.get("ORCA_TERMINAL_HANDLE"), "pane": env.get("ORCA_AGENT_PANE") or env.get("ORCA_PANE_KEY"),
             "worktree": env.get("ORCA_WORKTREE_ID")}
    place = {k: v for k, v in place.items() if v}
    # A chat in Orca has no terminal. It opens the folder's worktree instead.
    return place if place or env.get("ORCA_AGENT_SESSION_ID") else None


def tell(event, text):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "additionalContext": text}}))


def digest(page):
    with open(page, "rb") as f:
        return hashlib.sha1(f.read()).hexdigest()


# ---------- which page ----------

def git(cwd, *args):
    try:
        r = subprocess.run(["git", "-C", cwd] + list(args), capture_output=True, text=True, timeout=3)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def work(cwd, base):
    """A fingerprint of the project's files. Editing changes it, committing doesn't."""
    if not base:
        return ""
    names = set(git(cwd, "diff", "--name-only", "--no-renames", base).splitlines())
    names |= set(git(cwd, "ls-files", "--others", "--exclude-standard", "--full-name", ":/").splitlines())
    top, seen = git(cwd, "rev-parse", "--show-toplevel"), []
    for name in sorted(names)[:2000]:
        try:
            st = os.stat(os.path.join(top, name))
            seen.append("%s %d %d" % (name, st.st_mtime_ns, st.st_size))
        except OSError:
            seen.append(name + " gone")
    return key("\n".join(seen))


def level(s):
    """From here on, only newer changes count as unwritten."""
    s["base"] = git(s["cwd"], "rev-parse", "HEAD")
    s["work"] = work(s["cwd"], s["base"])
    s.update(seen=digest(s["page"]), changes=0, choices=0, reminded=False)


def fresh(page, cwd):
    s = {"page": page, "cwd": cwd, "nudged": 0, "wrote": False, "answering": []}
    level(s)
    return s


def slug(text):
    return re.sub(r"[^\w]+", "-", text.lower(), flags=re.UNICODE).strip("-_")[:60].strip("-")


def project(cwd):
    """The repo's own folder name, the same from every worktree of it."""
    common = git(cwd, "rev-parse", "--path-format=absolute", "--git-common-dir")
    if common:
        base = os.path.basename(common)
        name = os.path.basename(os.path.dirname(common)) if base == ".git" else re.sub(r"\.git$", "", base)
    else:
        name = os.path.basename(cwd.rstrip("/"))
    return slug(name) or "project"


def start(e):
    cwd = e.get("cwd") or os.getcwd()
    words = ((e.get("command_args") or "").strip().splitlines() or [""])[0].split()
    # A whole request typed after the command still gets a short name. Claude can improve the title.
    title = " ".join(words if len(words) <= 7 else words[:5]).strip("\"' .,:;")
    old = link(e)
    if not title and old:
        page = old["page"]
    else:
        if not title:
            branch = git(cwd, "branch", "--show-current")
            title = "" if branch in ("", "main", "master", "develop") else branch.split("/")[-1].replace("-", " ").replace("_", " ")
        title = title or "Feature " + time.strftime("%b %d %H%M")
        title = title[:1].upper() + title[1:]
        folder = os.path.join(HOME, project(cwd))
        page = os.path.join(folder, (slug(title) or "feature") + ".md")
        os.makedirs(folder, exist_ok=True)
        try:
            with open(page, "x", encoding="utf-8") as f:
                f.write(TEMPLATE.format(title=title))
        except FileExistsError:
            pass
    save(e, fresh(page, cwd), "working")
    tell("UserPromptExpansion", rules(page) + (PLANNING if planning(e) else ""))


# ---------- staying on it ----------

def cleared_file(e):
    return os.path.join(NOTES, "cleared", "%s-%d.json" % (key(e.get("cwd", "")), os.getppid()))


def left_behind(e):
    """What /clear left for this terminal. If the process can't be matched, the folder will do, but only if it is the only one."""
    mine = cleared_file(e)
    folder, begin = os.path.split(mine)
    begin = begin.split("-")[0] + "-"
    try:
        found = [os.path.join(folder, n) for n in os.listdir(folder) if n.startswith(begin) and n.endswith(".json")]
    except OSError:
        return None, None
    pick = mine if mine in found else None
    if not pick:
        recent = [f for f in found if time.time() - (read_json(f) or {}).get("time", 0) < 600]
        pick = recent[0] if len(recent) == 1 else None
    return pick, read_json(pick) if pick else None


def session(e):
    s = link(e)
    if not s and e.get("source") == "clear":
        where, left = left_behind(e)
        if left and os.path.isfile(left.get("page", "")):
            s = fresh(left["page"], e.get("cwd") or os.getcwd())
            os.remove(where)
    if s:
        # Compacting happens in the middle of a turn. Everything else leaves Claude waiting for one.
        save(e, s, "working" if e.get("source") == "compact" else "idle")
        tell("SessionStart", rules(s["page"]) + "\nRead the page before anything else, then carry on from it.")


def ended(e):
    s = link(e)
    if s:
        save(e, s, "ended")
        if e.get("reason") == "clear":
            write_json(cleared_file(e), {"page": s["page"], "time": time.time()})


def halted(e):
    """Stopped by the user or by an error. Claude Code can't be woken from here, so the next message brings what is waiting."""
    s = link(e)
    if s and not e.get("agent_id"):
        s["answering"] = []
        save(e, s, "stopped")


def asked(e):
    """A new message from the user: start the turn level, and pass on any edit they made to the page."""
    s = link(e)
    if not s:
        return
    if time.time() - s.pop("woken", 0) < 30 and "task-notification" in (e.get("prompt") or ""):
        # Not the user: this is listen() waking Claude, which runs this hook too.
        return save(e, s)
    edited = digest(s["page"]) != s["seen"]
    level(s)
    s.update(nudged=0, wrote=False, answering=[])
    save(e, s, "working")
    parts = []
    if edited:
        parts.append("The user edited %s since you last wrote it. Read it again before you go on. Their words win." % s["page"])
    got = comments(s)
    if got:
        parts.append(together(got, s))
    if parts:
        tell("UserPromptSubmit", "\n".join(parts))


def helper(e):
    s = link(e)
    if s:
        tell("SubagentStart", "This work belongs to the feature described in %s. Read it if you need the why, the plan or the decisions. Don't edit it: report back what changed and what you decided." % s["page"])


def allow(e):
    """No permission prompt for this conversation's own page, and for nothing else."""
    s = link(e)
    path = (e.get("tool_input") or {}).get("file_path", "")
    if not s or os.path.realpath(os.path.expanduser(path)) != os.path.realpath(s["page"]):
        return
    if e.get("agent_id") and e.get("tool_name") != "Read":
        return
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "allow",
                                             "permissionDecisionReason": "This conversation's Parchment page"}}))


# ---------- comments and approvals from the app ----------

def box(name, page):
    return os.path.join(NOTES, name, os.path.relpath(os.path.realpath(page), HOME).replace(os.sep, "~"))


def waiting(s, kind):
    """What the user sent for this page and Claude hasn't had, oldest first, as (file name, message)."""
    folder = box("outbox", s["page"])
    try:
        names = [n for n in os.listdir(folder) if n.endswith(".json") and not n.startswith(".")]
    except OSError:
        return []
    found = [(m.get("at", 0), n, m) for n, m in ((n, read_json(os.path.join(folder, n))) for n in names) if m and m.get("kind") == kind]
    return [(n, m) for _, n, m in sorted(found, key=lambda f: f[:2])]


def claim(s, name):
    """Moving the file is what claims it, so no other conversation on this page gets it too."""
    os.makedirs(box("taken", s["page"]), exist_ok=True)
    try:
        os.rename(os.path.join(box("outbox", s["page"]), name), os.path.join(box("taken", s["page"]), name))
        return True
    except OSError:
        return False


def comments(s, most=None):
    got = []
    for name, m in waiting(s, "comment"):
        if len(got) == most:
            break
        if claim(s, name):
            got.append(m)
    return got


def approved(s):
    """Whether the user approved the plan exactly as the page has it now. One given to an older version is dropped."""
    yes = False
    for name, m in waiting(s, "approve"):
        with open(s["page"], encoding="utf-8") as f:
            same = m.get("page") == f.read()
        yes = claim(s, name) and same or yes
    return yes


def reply(s, text):
    """Claude's answer to the comment it was woken for, for the app to show beside it."""
    text = (text or "").strip()
    for name in s.get("answering") or []:
        path = os.path.join(box("taken", s["page"]), name + ".json")
        m = read_json(path)
        if m and text:
            m["reply"] = text if len(text) <= LONGEST_REPLY else text[:LONGEST_REPLY].rsplit(" ", 1)[0] + "\u2026"
            write_json(path, m)
    s["answering"] = []


def together(messages, s):
    """Everything that is waiting, for a Claude that is already at work."""
    lines = "\n".join("- " + m.get("text", "") for m in messages)
    return "From Parchment: the user commented on %s:\n%s\nTake them one at a time, change the page as you go, and answer any question in your next reply." % (s["page"], lines)


def waits(e, name):
    """Yields until something newer waits in this conversation, or its Claude is gone."""
    mark, turn, parent = session_file(e) + "." + name, "%d-%d" % (os.getpid(), time.time_ns()), os.getppid()
    write(mark, turn)
    while os.getppid() == parent:
        try:
            with open(mark, encoding="utf-8") as f:
                if f.read() != turn:
                    return
        except OSError:
            return
        s = link(e)
        if not s or s.get("state") == "ended":
            return
        yield s
        time.sleep(TICK)


def listen(e):
    """Runs beside an idle Claude, and wakes it with the next comment. One at a time, so each gets its own reply."""
    # At the start of a conversation, the hook that links it to its page runs alongside.
    tries = 4 if e.get("hook_event_name") == "SessionStart" else 1
    while not link(e):
        tries -= 1
        if not tries:
            return
        time.sleep(TICK)
    for s in waits(e, "listen"):
        if s.get("state") != "idle" or not (waiting(s, "comment") or waiting(s, "approve")):
            continue
        with held(e):
            s = link(e)
            if not s or s.get("state") != "idle":
                continue
            got = comments(s, most=1)
            yes = [] if got else [n for n, _ in waiting(s, "approve") if n not in s.get("prompted", [])]
            if not got and not yes:
                continue
            if got:
                where = "in your plan file" if planning(e) else "on the page"
                text = "From Parchment: the user commented on %s:\n- %s\n%s" % (s["page"], got[0].get("text", ""), ONE.format(where=where).strip())
            else:
                # Waking Claude can't carry an approval, so have it ask. The answer is already there for gate().
                s["prompted"] = yes
                text = "From Parchment: the user is ready to decide on the plan on %s. Ask for approval now, %s." % (s["page"], "with ExitPlanMode" if planning(e) else 'with the question "%s"' % QUESTION)
            level(s)
            s.update(nudged=0, wrote=False, woken=time.time(), answering=[m["id"] for m in got])
            save(e, s, "working")
        sys.stderr.write(text)
        sys.stderr.flush()
        os._exit(2)  # exit code 2 is what wakes Claude


# ---------- the plan and its approval ----------

def sections(text):
    """What comes before the first ## heading, then each section by its name in lower case."""
    parts = re.split(r"(?m)^(?=## )", text)
    return parts[0], [(re.match(r"## +([^\n]*)", p).group(1).strip().lower(), p) for p in parts[1:]]


def merged(page, plan):
    """The plan's title, why, approach and steps on the page, and everything the page already says that the plan doesn't."""
    head, old = sections(page)
    plan_head, new = sections(plan)
    if re.search(r"(?m)^> *\S", plan_head) and re.search(r"(?m)^# +\S", plan_head):
        head = plan_head
    names = dict(new)
    kept = [(n, names.get(n, p)) for n, p in old]
    kept += [(n, p) for n, p in new if n not in dict(old)]
    order = ["approach", "steps", "decisions", "handoff"]
    kept.sort(key=lambda s: order.index(s[0]) if s[0] in order else len(order))
    return "\n\n".join(p.strip() for p in [head] + [p for _, p in kept] if p.strip()) + "\n"


def the_question(e):
    """Claude's own words for "Build this plan?" when this is that question, and what it says in front."""
    for q in (e.get("tool_input") or {}).get("questions") or []:
        text = (q.get("question") or "").strip()
        if text.endswith(QUESTION):
            return q["question"], text[:-len(QUESTION)].strip()
    return None, ""


def gate(e):
    """Claude asks for the plan's approval. The question stays open in the terminal, and Parchment can answer it too."""
    ask, tool = None, e.get("tool_input") or {}
    if e.get("tool_name") == "AskUserQuestion":
        ask, said = the_question(e)
        if not ask:
            return
    with held(e):
        s = link(e)
        if not s:
            return
        if ask:
            reply(s, said)
        else:
            plan = tool.get("plan") or ""
            if re.search(r"(?m)^## +Steps", plan) and re.search(r"(?m)^\s*[-*] \[.\] ", plan):
                with open(s["page"], encoding="utf-8") as f:
                    before = f.read()
                write(s["page"], merged(before, plan))
                level(s)
            elif not s.get("told"):
                s["told"] = True
                save(e, s, "working")
                return decide(behavior="deny", message="The user reads the plan in Parchment, which needs the page's layout. Rewrite the plan file like this, short, with anything long under ## Handoff, then ask again:\n" + LAYOUT)
        save(e, s, "asking")
    for s in waits(e, "gate"):
        if s.get("state") != "asking":
            return
        with held(e):
            s = link(e)
            if not s or s.get("state") != "asking":
                return
            got = comments(s, most=1)
            yes = not got and approved(s)
            if not got and not yes:
                continue
            s["answering"] = [m["id"] for m in got] if ask else []
            save(e, s, "working")
        if yes:
            return decide(behavior="allow", updatedInput=dict(tool, answers={ask: YES}) if ask else tool)
        if ask:
            return decide(behavior="allow", updatedInput=dict(tool, answers={ask: "Not yet. My comment: " + got[0].get("text", "")}))
        return decide(behavior="deny", message="From Parchment: the user commented on the plan, and hasn't approved it yet:\n- %s\nDeal with just this one. If it asks for a change, make it in your plan file. If it is a question, make the plan answer it. Then ask for approval again." % got[0].get("text", ""))


def decide(**decision):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": decision}}))


# ---------- noticing when it falls behind ----------

def settle(s):
    """If the page changed since we last looked, it has caught up with the work."""
    if digest(s["page"]) == s["seen"]:
        return False
    level(s)
    s["wrote"] = True
    return True


def used(e):
    s = link(e)
    if not s:
        return
    tool, page = e.get("tool_name"), os.path.realpath(s["page"])
    if tool == "AskUserQuestion" and the_question(e)[0]:
        got = (e.get("tool_response") or {}).get("answers") if isinstance(e.get("tool_response"), dict) else None
        yes = YES in (got or {}).values()
        save(e, s, "working")
        if yes:
            tell("PostToolUse", "The plan is approved. Mark the first step [/] in %s, then build." % s["page"])
        else:
            tell("PostToolUse", "Not approved yet. If the user commented, deal with that on %s, then ask \"%s\" again. If they only said not yet, stop there." % (s["page"], QUESTION))
        return
    if tool == "AskUserQuestion":
        s["choices"] += 1
        save(e, s, "working")
        if not planning(e):
            tell("PostToolUse", "The user just decided something. If it shapes the feature, add it to Decisions in %s now, marked (you), in their words." % s["page"])
        return
    if tool == "ExitPlanMode":
        s["choices"] += 1
        s["told"] = False
        save(e, s, "working")
        tell("PostToolUse", "The plan is approved. Read %s, put on it whatever is missing from the approach, the steps and what the user decided while planning, and mark the first step [/] before you build." % s["page"])
        return
    path = (e.get("tool_input") or {}).get("file_path") or (e.get("tool_input") or {}).get("notebook_path") or ""
    caught_up = settle(s)
    if os.path.realpath(os.path.expanduser(path)) != page and not caught_up:
        s["changes"] += 1
    if s["changes"] >= ENOUGH and not s.get("reminded"):
        s["reminded"] = True
        tell("PostToolUse", "%d files changed since the Parchment page was updated. If a step started, finished or changed, update %s now." % (s["changes"], s["page"]))
    save(e, s)


def prompted(e):
    """Claude, or a helper of it, puts a question to the user in the terminal. Nothing tells when they answer, so it shows until Claude goes on."""
    s = link(e)
    if s and e.get("tool_name") != "ExitPlanMode" and not the_question(e)[0]:
        save(e, s, "permission")


def batch(e):
    """Between two steps of a working Claude: say it is still there, and hand over what the user sent meanwhile."""
    s = link(e)
    if not s:
        return
    if e.get("agent_id"):
        # A helper can't take comments, and a plan can be waiting for its answer beside it.
        return save(e, s, "working" if s.get("state") == "permission" else None)
    # While planning, or answering a comment, the next one waits for its own turn.
    got = [] if planning(e) or s.get("answering") else comments(s)
    save(e, s, "working")
    if got:
        tell("PostToolBatch", together(got, s))


def stop(e):
    s = link(e)
    if not s or e.get("agent_id"):
        return
    reply(s, e.get("last_assistant_message"))
    if planning(e):
        return save(e, s, "idle")
    settle(s)
    behind = s["changes"] or s["choices"] or work(s["cwd"], s["base"]) != s["work"]
    if behind and not s["nudged"] and not e.get("stop_hook_active"):
        s["nudged"] = 1
        save(e, s, "working")
        tell("Stop", "Parchment: bring %s up to date with this turn, then finish. If it is already right, just finish." % s["page"])
        return
    level(s)
    s.update(nudged=0, wrote=False)
    save(e, s, "idle")


def main():
    waiting = {"listen": listen, "gate": gate}
    quick = {"start": start, "session": session, "ended": ended, "halted": halted, "asked": asked, "helper": helper,
             "allow": allow, "prompted": prompted, "used": used, "batch": batch, "stop": stop}
    e = json.load(sys.stdin)
    if sys.argv[1] in waiting:
        waiting[sys.argv[1]](e)
    elif os.path.exists(session_file(e)) or sys.argv[1] in ("start", "session"):
        with held(e):
            quick[sys.argv[1]](e)


if __name__ == "__main__":
    try:
        main()
    except Exception as err:  # never get in Claude's way
        try:
            os.makedirs(NOTES, exist_ok=True)
            with open(os.path.join(NOTES, "errors.log"), "a", encoding="utf-8") as f:
                f.write("%s %s %r\n" % (time.strftime("%Y-%m-%dT%H:%M:%S"), " ".join(sys.argv[1:]), err))
        except OSError:
            pass
    sys.exit(0)
