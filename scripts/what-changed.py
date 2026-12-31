#!/usr/bin/env python3
"""Writes the page "What changed" of a pull request: one file that FXer's owner reads before saying yes to a merge, without reading code.

    what-changed.py app BASE HEAD                 prints "yes" when something that the app is made of differs, else "no"
    what-changed.py checks SHA OUT.json [--wait MINUTES]   what GitHub's job `checks` found for that commit
    what-changed.py page BASE HEAD --out PAGE.html --summary WORDS.md [--pictures DIR] [--checks CHECKS.json] [--event EVENT.json] [--no-pictures WHY]

Run by .github/workflows/what-changed.yml. Everything here is read off git, the pictures and GitHub. The only words that somebody wrote about the change are its title and
first paragraph, and the page says so. What can't be known is said as well, and never left out: a page that keeps quiet about a gap reads as "all is well".
The page has no script and loads nothing, because GitHub shows it as a single file. Python 3.9, nothing to install.
"""
import argparse, base64, html, json, os, re, struct, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOST_BYTES = 30_000_000   # of pictures in one page, so that a phone can open it
TINY = 150                # pixels; fewer than this is hard to see

# Files that can't change what somebody sees or what the app does. Everything else counts as the app, so a file that nobody thought of is looked at.
NOT_THE_APP = re.compile(r"^(Tests/|scenarios/|design/|\.github/|docs/(?!manual/|features\.md)|[^/]+\.md$|LICENSE$|\.gitignore$|"
                         r"scripts/(checks\.txt|check\.sh|test\.sh|ui-test\.sh|bench\.sh|version\.sh|ship\.sh|ship\.conf|[\w-]+-test\.sh|restart-checks\.sh|what-changed[\w.-]*|front-page[\w.-]*)$)")
# Checks that sit among the app's files, but not in a release.
CHECKS_IN_APP = re.compile(r"^Sources/FXer/(SelfTest\w*|\w+Check|DevTools|Guarding|ReviewStage)\.swift$|^Sources/FXCore/Storage/StorageSample\.swift$")

# What only pictures and samples are made with. The pictures have to be taken again for it, but nobody gets it.
FOR_PICTURES = re.compile(r"^scripts/(pictures\.(sh|txt)|compare-pictures\.swift|snapshot\.sh|sample-[\w-]+\.sh|long-names\.sh|make-worktree-sample\.sh)$")

# What deserves a closer look, by where it is. TITLE, WHAT CAN GO WRONG, FILES. scripts/what-changed-test.sh fails when a line here fits no file any more.
RISKS = [
    ("Moving, replacing and deleting files", "A fault here could lose somebody's files.",
     [r"^Sources/FXCore/Operations/", r"^Sources/FXCore/System/EmptyTrash", r"^Sources/FXCore/Review/LineDiscard", r"^Sources/FXer/(OperationCenter|DropHandler|TrashPlace|FileClipboard|Reviewing|DiscardArrows)\.swift"]),
    ("What FXer keeps for you", "Comments, kept changes, Undo and open windows are saved between launches. A fault here could lose them.",
     [r"^Sources/FXCore/Keeping/", r"^Sources/FXCore/Review/CommentStore", r"^Sources/FXCore/SavedSession", r"^Sources/FXer/(Comments|Settings)\.swift"]),
    ("Going online", "FXer goes online only for updates, and when somebody fetches a merge request.",
     [r"^Sources/FXCore/Git/Fetching/", r"^Sources/FXer/Updates\.swift"]),
    ("Running other programs", "Opening a folder must never run anything that is in it.",
     [r"^Sources/FXCore/Git/Git\.swift", r"^Sources/FXCore/Launch/", r"^Sources/FXCore/Operations/ToolRun", r"^Sources/FXer/Launcher\.swift", r"^scripts/fxer$"]),
    ("Settings of your Mac outside FXer", "Such as what opens instead of Finder, or what your agents are told about FXer.",
     [r"^Sources/FXCore/System/(FileViewerSetting|ShellCommand|AgentSkill)", r"^Sources/FXer/SystemSetup\.swift"]),
    ("Releases, updates and signing", "This decides what reaches everybody's Mac.",
     [r"^scripts/(ship\.(sh|conf)|release\.sh|install\.sh|build\.sh|env\.sh|sign\.sh|signing-setup\.sh|Info\.plist)$", r"^Package\.(swift|resolved)$"]),
    ("The checks themselves", "A check that was loosened lets faults through, and this page depends on some of them.",
     [r"^\.github/", r"^Tests/FXCoreTests/RuleTests", r"^scripts/(check|test|ui-test|pictures|restart-checks|what-changed|what-changed-comment)\.(sh|py)$", r"^scripts/compare-pictures\.swift$"]),
]

STEPS = {"unit": "the rules behind the app", "manual": "the manual against the real menus", "hidden": "the app itself, in a window that nobody sees",
         "edges": "the window's edges and dividers", "sky": "colours, contrast and weather", "pace": "speed", "pictures": "pictures against the last release",
         "screen": "the app on a real screen, with real keys", "edges-on-screen": "the edges with the real pointer"}


def git(*arguments):
    return subprocess.run(["git", "-C", str(ROOT), "-c", "core.quotepath=off", *arguments], check=True, stdout=subprocess.PIPE).stdout.decode("utf-8", "replace")


def show(commit, path):
    done = subprocess.run(["git", "-C", str(ROOT), "show", f"{commit}:{path}"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return done.stdout.decode("utf-8", "replace") if done.returncode == 0 else ""


def files(base, head):
    """[(how, path, path before)]: how is A, M, D or R."""
    parts, found = git("diff", "--name-status", "-z", "-M", base, head).split("\0"), []
    while len(parts) > 1:
        how = parts.pop(0)[0]
        before = parts.pop(0)
        found.append((how, parts.pop(0) if how in "RC" else before, before))
    return found


def is_app(path):
    return not NOT_THE_APP.match(path)


def is_shipped(path):
    return is_app(path) and not CHECKS_IN_APP.match(path) and not FOR_PICTURES.match(path)


def count(number, one, many=None):
    return f"{number:,} {one if number == 1 else many or one + 's'}"


# ---- Checks

def tests(path, text):
    """{name: the whole of it}. Unit tests by their name in words, checks inside the app and of scripts by what they say."""
    found, lines = {}, text.split("\n")

    def note(name, body):
        while name in found: name += " (again)"
        found[name] = body

    def block(start, opened=None):
        # A block ends at the first line that is no further in than its beginning. Swift here is always written so.
        first = lines[opened if opened is not None else start]
        if first.count("{") <= first.count("}"): return "\n".join(lines[start:(opened or start) + 1])
        indent = len(first) - len(first.lstrip())
        for end in range((opened if opened is not None else start) + 1, len(lines)):
            if lines[end].strip() and len(lines[end]) - len(lines[end].lstrip()) <= indent: return "\n".join(lines[start:end + 1])
        return "\n".join(lines[start:])

    if path.startswith("Tests/") and path.endswith(".swift"):
        at = None
        for number, line in enumerate(lines):
            if re.match(r"\s*@Test\b", line): at = number
            name = re.search(r"\bfunc (?:`([^`]+)`|(\w+))", line)
            if at is not None and name:
                note(name.group(1) or in_words(name.group(2)), block(at, number))
                at = None
    elif CHECKS_IN_APP.match(path):
        for number, line in enumerate(lines):
            if "func check" in line or "quiet: true" in line: continue
            said = re.search(r'\b(?:check|report)\([^"]*"((?:[^"\\]|\\\((?:[^()]|\([^()]*\))*\)|\\.)*)"', line)
            if said and not said.group(1).startswith("("): note(re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "…", said.group(1)).replace('\\"', '"'), block(number))
    elif re.match(r"scripts/[\w-]+-test\.sh$", path):
        for line in lines:
            said = re.search(r'(?:^|; |&& )\s*(?:expect|ok) "((?:[^"\\]|\\.)*)"', line)
            if said: note(said.group(1), line)
    return found


def in_words(name):
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])", " ", name).lower()


def compare_tests(changed, base, head):
    """(added, edited, removed) names. One that only moved to another file is none of them."""
    before, now, edited = {}, {}, []
    for _, path, old in changed:
        was, is_now = tests(old, show(base, old)), tests(path, show(head, path))
        for name in was.keys() & is_now.keys():
            if was[name].split() != is_now[name].split(): edited.append(name)
        before.update({n: b for n, b in was.items() if n not in is_now})
        now.update({n: b for n, b in is_now.items() if n not in was})
    for name in before.keys() & now.keys():
        if before[name].split() != now[name].split(): edited.append(name)
    return [n for n in now if n not in before], edited, [n for n in before if n not in now]


def noted(commit):
    return {name: int(number) for name, number in re.findall(r"^([\w-]+) (\d+)$", show(commit, "scripts/checks.txt"), re.M)}


def github(path, *more):
    return subprocess.run(["gh", "api", path, *more], check=True, stdout=subprocess.PIPE).stdout.decode("utf-8", "replace")


def log_of(path):
    # A log has colours in it. Newer versions of gh hand it out only with a flag that older ones refuse. Nothing here shows it on a terminal.
    try: return github(path, "--allow-escape-sequences")
    except subprocess.CalledProcessError: return github(path)


def find_checks(sha, wait):
    """Waits for the job `checks` of that commit. A job that GitHub had no Mac for is started again by itself, so "cancelled" isn't the end."""
    repository, until, unread = os.environ["GITHUB_REPOSITORY"], time.time() + wait * 60, 0
    while True:
        found = {}
        try:
            runs = json.loads(github(f"repos/{repository}/commits/{sha}/check-runs?check_name=checks&filter=latest"))["check_runs"]
            runs = [run for run in runs if run["app"]["slug"] == "github-actions"]
            if runs:
                run = max(runs, key=lambda run: run["id"])
                found = {"state": run["conclusion"] or "running", "url": run["html_url"]}
                if found["state"] not in ("running", "cancelled"):
                    found.update(read_log(log_of(f"repos/{repository}/actions/jobs/{run['id']}/logs")))
                    return found
        except (subprocess.CalledProcessError, ValueError, KeyError) as error:
            print(f"GitHub gave no answer: {error}", file=sys.stderr, flush=True)
            # How it ended is known. The numbers are only worth a few more tries, and the page says when they are missing.
            if found.get("state") not in (None, "running", "cancelled"): unread += 1
            if unread >= 5: return found
        if time.time() >= until: return found or {"state": "missing"}
        time.sleep(30)


def read_log(log):
    steps = [{"name": name, "ok": how == "ok", "made": int(made)} for how, name, made in re.findall(r"^\S+Z (ok|FAIL|STOP)\s+([\w-]+)\s+(\d+) checks ", log, re.M)]
    merged = re.search(r"HEAD is now at \w+ Merge (\w{40}) into (\w{40})", log)
    return {"steps": steps, "head": merged and merged.group(1), "base": merged and merged.group(2)}


# ---- What the manual says

def plain(line):
    line = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", html.escape(line, quote=False))
    for mark in (r"\*\*", "__"): line = re.sub(f"{mark}(.+?){mark}", r"<b>\1</b>", line)
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", line)


def manual_changes(changed, base, head):
    """[(topic, lines gone, lines new)] of the pages that people read in the app."""
    found = []
    for how, path, old in changed:
        if not re.match(r"docs/(manual/.*|features)\.md$", path): continue
        text, topic_of, topic = show(head, path).split("\n"), {}, ""
        for number, line in enumerate(text, 1):
            if line.startswith("#"): topic = line.lstrip("# ")
            topic_of[number] = topic
        gone = new = None
        for line in git("diff", "-U0", "-M", base, head, "--", *{old, path}).split("\n"):
            at = re.match(r"@@ -\S+ \+(\d+)", line)
            if at:
                gone, new = [], []
                found.append((topic_of.get(max(int(at.group(1)), 1), ""), gone, new))
            elif gone is not None and re.match(r"[-+]", line) and not line.startswith(("---", "+++")):
                words = re.sub(r"^(\s*([-*>]|\d+\.) |#+ |\s*\|)|\|\s*$", "", line[1:]).replace(" | ", " — ").strip()
                if words and not words.startswith("<!--") and not re.match(r"^[-—| ]+$", words): (gone if line[0] == "-" else new).append(words)
    return [entry for entry in found if entry[1] or entry[2]]


# ---- What deserves a closer look

def code_lines(base, head, path, old):
    """How many lines of code differ, without comments and empty ones."""
    comment = r"^\s*(#(?!!)|$)" if re.search(r"\.(sh|py|yml|conf|txt)$|scripts/fxer$", path) else r"^\s*(//|$)"
    lines = [l[1:] for l in git("diff", "-U0", "-M", base, head, "--", *{old, path}).split("\n") if re.match(r"[-+](?!--|\+\+)", l)]
    return sum(1 for l in lines if not re.match(comment, l))


def risks(changed, base, head):
    found = []
    for title, why, patterns in RISKS:
        touched = []
        for how, path, old in changed:
            if not any(re.search(p, name) for p in patterns for name in (path, old)) or CHECKS_IN_APP.match(path): continue
            lines = code_lines(base, head, path, old)
            if lines: touched.append((path, how, lines))
        if touched: found.append((title, why, touched))
    return found


# ---- Pictures

def scene_words():
    pairs = re.findall(r"^([a-z][\w-]*): (.+)$", (ROOT / "scripts/pictures.txt").read_text(encoding="utf-8"), re.M)
    return dict(pairs)


def scene_names(script):
    """The scenes of a version of pictures.sh, with the ones for each theme written out."""
    themes = re.search(r"for theme in ([\w ]+);", script)
    names = []
    for name in re.findall(r'shoot "\$1" "\$2" "?([$\w-]+)', script):
        names += [name.replace("$theme", theme) for theme in themes.group(1).split()] if "$theme" in name and themes else [name]
    return names


def read_pictures(folder):
    """{name: {how, count, area}} from pictures.log, or None without one."""
    log = Path(folder, "pictures.log")
    if not log.exists(): return None
    found, text = {}, log.read_text(encoding="utf-8", errors="replace")
    for how, name, rest in re.findall(r"^(same|CHANGED|NEW|FAIL) +([\w-]+)(?:\.png)?:?(.*)$", text, re.M):
        numbers = re.search(r"(\d+) pixels, within (\d+) × (\d+) at (\d+), (\d+)", rest)
        if how == "FAIL" and name in found: found[name]["twin"] = rest.strip()
        else: found[name] = {"how": how, "count": int(numbers.group(1)) if numbers else 0, "area": [int(n) for n in numbers.groups()[1:]] if numbers else None, "twin": rest.strip() if how == "FAIL" else ""}
    # Without its last line the comparison was broken off, and what is missing would look unchanged.
    return found if re.search(r"^\d+ of \d+ pictures changed$", text, re.M) else None


def size_of(png):
    return struct.unpack(">II", png[16:24])


class Page:
    def __init__(self): self.bytes, self.left_out, self.number = 0, 0, 0

    def picture(self, path, title, area, alone=False):
        """An SVG around the picture, so that the frame and the closer look need neither a script nor a second copy."""
        if not path.exists(): return f'<figure><figcaption>{title}</figcaption><p class="none">No picture</p></figure>', None
        data = path.read_bytes()
        width, height = size_of(data)
        self.number += 1
        self.bytes += len(data)
        frame = f'<rect x="{area[2] - 8}" y="{area[3] - 8}" width="{area[0] + 16}" height="{area[1] + 16}" rx="10"/>' if area else ""
        image = f'<image id="p{self.number}" width="{width}" height="{height}" href="data:image/png;base64,{base64.b64encode(data).decode()}"/>'
        return (f'<figure><figcaption>{title}</figcaption><svg viewBox="0 0 {width} {height}" role="img" aria-label="{title}">{image}{frame}</svg></figure>'), (self.number, width, height)

    def closer(self, before, now, area):
        """The part that differs, larger, when it is a small part of the picture."""
        if not before or not now or not area: return ""
        width, height = now[1:]
        w, h = min(max(area[0] + 80, 480), width), min(max(area[1] + 80, 200), height)
        if w * h > width * height * 0.4: return ""
        x, y = min(max(area[2] - (w - area[0]) // 2, 0), width - w), min(max(area[3] - (h - area[1]) // 2, 0), height - h)
        part = lambda title, number: f'<figure><figcaption>{title}, closer</figcaption><svg viewBox="{x} {y} {w} {h}" role="img" aria-label="{title}, closer"><use href="#p{number}"/></svg></figure>'
        return f'<div class="pair">{part("Before", before[0])}{part("After", now[0])}</div>'


def pictures_part(folder, found, base, head):
    words, order = scene_words(), list(scene_words())
    known = set(scene_names(show(base, "scripts/pictures.sh")))
    rank = lambda name: order.index(name) if name in order else len(order)
    page = Page()
    changed = sorted((n for n, e in found.items() if e["how"] == "CHANGED"), key=rank)
    new = [n for n in changed if n not in known] + sorted((n for n, e in found.items() if e["how"] == "NEW"), key=rank)
    tiny = [n for n in changed if n not in new and found[n]["count"] < TINY]
    plainly = [n for n in changed if n not in new and n not in tiny]
    broken = sorted((n for n, e in found.items() if e["how"] == "FAIL" or e["twin"]), key=rank)

    def entry(name, note=""):
        title, area = html.escape(words.get(name, name)), found[name]["area"]
        paths = [Path(folder, side, name + ".png") for side in ("before", "now")]
        if page.bytes + sum(p.stat().st_size for p in paths if p.exists()) > MOST_BYTES:
            page.left_out += 1
            return f'<article><h3>{title}</h3><p class="none">Changed, but left out here because the page got too large. It is in the file “pictures” of the same run, for three days.</p></article>'
        before, one = page.picture(paths[0], "Before", area if name in known else None)
        now, two = page.picture(paths[1], "After", area if name in known else None)
        return f'<article id="{name}"><h3>{title}</h3>{note}<div class="pair">{before}{now}</div>{page.closer(one, two, area) if name in known else ""}</article>'

    parts = []
    if plainly:
        parts += [entry(n) for n in plainly[:6]]
        if len(plainly) > 6: parts.append(f'<details><summary>{count(len(plainly) - 6, "more picture")} that changed: {html.escape("; ".join(words.get(n, n) for n in plainly[6:]))}</summary>{"".join(entry(n) for n in plainly[6:])}</details>')
    if new:
        note = '<p class="note">This change adds the picture. “Before” is what the older version shows when asked for the same.</p>'
        parts.append(f'<h3 class="group">New pictures</h3>' + "".join(entry(n, note) for n in new[:4]))
        if len(new) > 4: parts.append(f'<details><summary>{count(len(new) - 4, "more new picture")}</summary>{"".join(entry(n, note) for n in new[4:])}</details>')
    if tiny: parts.append(f'<details><summary>{count(len(tiny), "picture")} with a difference that is hard to see: {html.escape("; ".join(words.get(n, n) for n in tiny))}</summary>{"".join(entry(n) for n in tiny)}</details>')
    same = sum(1 for e in found.values() if e["how"] == "same")
    if broken: parts.insert(0, f'<p class="warn"><b>{count(len(broken), "picture")} could not be compared:</b> {html.escape("; ".join(words.get(n, n) for n in broken))}.</p>')
    parts.append(f'<p class="note">{same:,} of {len(found):,} pictures look exactly as before. Pictures don’t show movement, real glass, sound, or what happens after a click.</p>')
    return "".join(parts), {"changed": len(plainly), "new": len(new), "tiny": len(tiny), "broken": len(broken), "same": same, "all": len(found), "left_out": page.left_out}


# ---- The page

STYLE = """
:root{color-scheme:light dark;--page:#f5f7fa;--sheet:#fff;--text:#1c2733;--quiet:#5b6a7a;--line:#dbe2ea;--blue:#2166b8;--good:#1d7a46;--look:#9a5b00;--bad:#b3261e}
@media(prefers-color-scheme:dark){:root{--page:#12181f;--sheet:#1b232c;--text:#e6ebf1;--quiet:#9aa8b7;--line:#303b47;--blue:#7db5f5;--good:#6fce97;--look:#f0b45c;--bad:#ff8f86}}
*{box-sizing:border-box}body{margin:0;background:var(--page);color:var(--text);font:16px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
main{max-width:1180px;margin:0 auto;padding:32px 20px 64px}h1{font-size:28px;line-height:1.25;margin:0 0 8px;text-wrap:balance}h2{font-size:21px;margin:0 0 12px}h3{font-size:16px;margin:0 0 8px}
section{background:var(--sheet);border:1px solid var(--line);border-radius:12px;padding:22px;margin-top:18px}a{color:var(--blue)}p{margin:0 0 10px;max-width:75ch}ul{margin:0 0 10px;padding-left:20px}li{margin:3px 0;overflow-wrap:anywhere}
.quiet,.note,figcaption{color:var(--quiet)}.note,figcaption{font-size:14px}.said{border-left:3px solid var(--line);padding-left:14px}.glance{list-style:none;padding:0;margin:0}.glance li{display:grid;grid-template-columns:110px 1fr;gap:12px;padding:10px 0;border-top:1px solid var(--line);margin:0}
.glance li:first-child{border:0}.good{color:var(--good)}.look{color:var(--look)}.bad,.warn{color:var(--bad)}article{padding:16px 0;border-top:1px solid var(--line)}.pair{display:grid;grid-template-columns:1fr 1fr;gap:14px;margin-bottom:12px}
figure{margin:0;min-width:0}svg{display:block;width:100%;height:auto;border:1px solid var(--line);border-radius:8px}rect{fill:none;stroke:#e6005c;stroke-width:5}.none{color:var(--quiet);font-style:italic}.group{margin-top:18px}
summary{cursor:pointer;color:var(--blue);padding:8px 0;overflow-wrap:anywhere}code{font:0.9em ui-monospace,Menlo,monospace;overflow-wrap:anywhere}.old{color:var(--quiet);text-decoration:line-through}table{border-collapse:collapse;width:100%}td,th{text-align:left;padding:7px 12px 7px 0;border-top:1px solid var(--line);vertical-align:top}th{font-weight:600}
@media(max-width:700px){.pair{grid-template-columns:1fr}.glance li{grid-template-columns:1fr;gap:0}}
"""


def bullets(items, most=12):
    shown = "".join(f"<li>{i}</li>" for i in items[:most])
    rest = f'<details><summary>{len(items) - most:,} more</summary><ul>{"".join(f"<li>{i}</li>" for i in items[most:])}</ul></details>' if len(items) > most else ""
    return f"<ul>{shown}</ul>{rest}"


def checks_part(checks, base, head, least):
    """(what the page says, a line for the top, its colour)"""
    state, steps = checks.get("state", "missing"), checks.get("steps") or []
    link = f' <a href="{html.escape(checks["url"])}">GitHub’s own record</a>.' if checks.get("url") else ""
    rows, failed = [], [s for s in steps if not s["ok"]]
    for step in steps:
        fewer = step["ok"] and step["made"] < least.get(step["name"], 0)
        rows.append(f'<tr><th>{"<span class=good>Passed</span>" if step["ok"] else "<span class=bad>Failed</span>"}</th><td>{html.escape(STEPS.get(step["name"], step["name"]))}</td><td>{count(step["made"], "check")}{" (fewer than noted)" if fewer else ""}</td></tr>')
    other = [name for name in STEPS if name not in {s["name"] for s in steps}]
    not_here = f'<p class="note"><b>Not known here:</b> {html.escape("; ".join(STEPS[n] for n in other))}. GitHub doesn’t run these for a pull request. A release needs all of them, on your Mac.</p>'
    same_version = checks.get("head") == head and checks.get("base") == base
    if state == "success" and steps and same_version:
        line, colour = f'All {sum(s["made"] for s in steps):,} checks that GitHub runs passed on this version', "good"
    elif state == "success":
        line, colour = "GitHub’s checks passed, but on a version that isn’t surely this one" if not same_version else "GitHub’s checks passed, but their numbers couldn’t be read", "look"
    elif state in ("running", "missing", "cancelled"):
        line, colour = "GitHub’s checks hadn’t finished when this page was made. The pull request itself shows how they ended", "look"
    else:
        line, colour = "GitHub’s checks failed" + (": " + ", ".join(STEPS.get(s["name"], s["name"]) for s in failed) if failed else ""), "bad"
    table = f'<table>{"".join(rows)}</table>' if rows else ""
    return f'<p class="{colour}"><b>{html.escape(line)}.</b></p>{table}<p class="note">{link}</p>{not_here}', line, colour


def write_page(base, head, folder=None, why_none="", checks=None, event=None):
    """(the page, the words for the pull request)"""
    base, head = (git("rev-parse", c + "^{commit}").strip() for c in (base, head))
    # What is merged is the pull request together with main. `head` is what somebody pushed.
    merged = git("rev-parse", "HEAD").strip() if len(git("rev-list", "--parents", "-n", "1", "HEAD").split()) == 3 and head in git("rev-list", "--parents", "-n", "1", "HEAD") else head
    changed = files(base, merged)
    pull = (event or {}).get("pull_request") or {}
    title = pull.get("title") or git("log", "-1", "--format=%s", head).strip()
    body = re.sub(r"<!--.*?-->", "", (pull.get("body") or "").replace("\r", ""), flags=re.S)
    body = re.sub(r"^(_Requested by|🤖).*$", "", body, flags=re.M).strip()
    first = next((p for p in re.split(r"\n\s*\n", body) if p.strip() and not re.match(r"\s*([#|!<>]|---)", p)), "")
    glance = []

    app = [path for _, path, _ in changed if is_app(path)]
    shipped = [path for _, path, _ in changed if is_shipped(path)]
    found = read_pictures(folder) if folder else None
    if found:
        pictures, n = pictures_part(folder, found, base, merged)
        said = [count(n["changed"], "picture looks", "pictures look") + " different"] if n["changed"] else []
        if n["new"]: said.append(f'{n["new"]:,} {"is" if n["new"] == 1 else "are"} new')
        if n["tiny"]: said.append(f'{n["tiny"]:,} {"differs" if n["tiny"] == 1 else "differ"} by a few points of colour')
        if n["broken"]: said.append(f'{n["broken"]:,} could not be compared')
        line = (", ".join(said) + f', of {n["all"]:,}') if said else f'Nothing looks different in {n["all"]:,} pictures of the app'
        glance.append(("What you see", line, "bad" if n["broken"] else "look" if said else "good"))
    elif not app:
        line = "The app is untouched: no file that it is made of changed, so no pictures were taken"
        pictures = f"<p>{line}.</p>"
        glance.append(("What you see", line, "good"))
    else:
        line = why_none or "The pictures are missing, so nobody knows here whether something looks different"
        pictures = f'<p class="bad"><b>{html.escape(line)}.</b></p>'
        glance.append(("What you see", line, "bad"))

    manual = manual_changes(changed, base, merged)
    told = "".join(f'<li>{f"<b>{html.escape(topic)}</b>" if topic else ""}<ul>{"".join(f"<li class=old>{plain(l)}</li>" for l in gone)}{"".join(f"<li>{plain(l)}</li>" for l in new)}</ul></li>' for topic, gone, new in manual)
    if manual: words = f'<p class="note">What the manual inside FXer says from now on. Crossed out is what it said before.</p>{f"<ul>{told}</ul>" if len(manual) <= 8 else f"<details><summary>All {len(manual)} places</summary><ul>{told}</ul></details>"}'
    elif shipped: words = "<p>The manual says the same as before, although the app changed. That is right for a repair, and a gap for something new.</p>"
    else: words = "<p>The manual says the same as before.</p>"
    glance.append(("The manual", f'{count(len(manual), "place")} changed' if manual else "No word of it changed", "look" if shipped and not manual else "good"))

    checked, line, colour = checks_part(checks or {}, base, head, noted(merged))
    glance.append(("Checks", line, colour))

    added, edited, removed = compare_tests(changed, base, merged)
    before, now = noted(base), noted(merged)
    fell = [f"{STEPS.get(n, n)}: from {before[n]:,} to {now.get(n, 0):,}" for n in before if now.get(n, 0) < before[n]]
    line = ", ".join(f"{len(names):,} {what}" for names, what in ((removed, "removed"), (edited, "edited"), (added, "added")) if names) or "None added, edited or removed"
    if shipped and not (added or edited or removed): line += ", although the app changed"
    glance.append(("Tests", line, "look" if removed or fell or (shipped and not added and not edited) else "good"))
    test_part = ""
    if removed: test_part += f'<h3 class="look">Removed</h3><p class="note">What these held is no longer checked, unless another test does it. One that was only renamed is listed here and under “Added”.</p>{bullets([html.escape(n) for n in removed])}'
    if fell: test_part += f'<p class="look"><b>Fewer checks are demanded than before:</b> {html.escape("; ".join(fell))}.</p>'
    if edited: test_part += f'<h3>Edited</h3><p class="note">These ask for something else than before, or ask in another way.</p>{bullets([html.escape(n) for n in edited])}'
    if added: test_part += f"<h3>Added</h3>{bullets([html.escape(n) for n in added])}"
    test_part = test_part or "<p>No test was added, edited or removed.</p>"

    risky = risks(changed, base, merged)
    kinds = {"A": "new, ", "D": "deleted, ", "R": "renamed, "}
    touch = lambda path, how, lines: "<li><code>" + html.escape(path) + "</code>, " + kinds.get(how, "") + count(lines, "line") + "</li>"
    look = "".join(f'<h3>{title_}</h3><p>{why}</p><ul>{"".join(touch(*t) for t in touched)}</ul>' for title_, why, touched in risky)
    look = f'<p class="note">Found by where the change is, not by what it does. So this says where to ask, not that something is wrong.</p>{look}' if risky else "<p>Nothing in the places where a fault would cost the most.</p><p class=\"note\">Those are: " + html.escape("; ".join(r[0].lower() for r in RISKS)) + ".</p>"
    glance.append(("Look closely", "; ".join(r[0] for r in risky) if risky else "Nothing in the risky places", "look" if risky else "good"))

    plus = sum(int(n) for n in re.findall(r"^(\d+)\t", git("diff", "--numstat", base, merged), re.M))
    url = pull.get("html_url", "")
    number = f'pull request {pull["number"]}' if pull.get("number") else "this change"
    made = f'<p class="quiet">{f"<a href={chr(34)}{html.escape(url)}{chr(34)}>FXer’s {number}</a>" if url else f"FXer’s {number}"}, at version <code>{head[:9]}</code>, compared with main at <code>{base[:9]}</code>. {count(len(changed), "file")}, {count(plus, "new line")}.</p>'
    top = "".join(f'<li><b>{name}</b><span class="{colour}">{html.escape(line)}</span></li>' for name, line, colour in glance)
    author = f'<div class="said"><p>{plain(" ".join(first.split()))}</p></div>' if first else ""
    page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>What changed in FXer: {html.escape(title)}</title><style>{STYLE}</style></head>
<body><main><h1>{html.escape(title)}</h1>{made}
<section><h2>At a glance</h2><ul class="glance">{top}</ul></section>
<section><h2>What its author says</h2><p class="note">The only part here that somebody wrote. All the rest was read off the change by a script.</p>{author or "<p>Nothing beyond the title.</p>"}</section>
<section><h2>What you see</h2>{pictures}</section>
<section><h2>What the manual says</h2>{words}</section>
<section><h2>Look closely at</h2>{look}</section>
<section><h2>Checks</h2>{checked}</section>
<section><h2>Tests</h2>{test_part}</section>
</main></body></html>
"""
    marks = {"good": "✅", "look": "👀", "bad": "❌"}
    summary = "\n".join(["| | |", "|---|---|"] + [f"| {marks[colour]} **{name}** | {html.escape(line, quote=False).replace('|', '¦')} |" for name, line, colour in glance])
    return page, summary + "\n"


def main():
    parser = argparse.ArgumentParser()
    way = parser.add_subparsers(dest="way", required=True)
    one = way.add_parser("app"); one.add_argument("base"); one.add_argument("head")
    two = way.add_parser("checks"); two.add_argument("sha"); two.add_argument("out"); two.add_argument("--wait", type=float, default=0)
    three = way.add_parser("page"); three.add_argument("base"); three.add_argument("head")
    for name in ("--out", "--summary"): three.add_argument(name, required=True)
    for name in ("--pictures", "--checks", "--event", "--no-pictures"): three.add_argument(name)
    given = parser.parse_args()
    if given.way == "app": print("yes" if any(is_app(p) or is_app(o) for _, p, o in files(given.base, given.head)) else "no")
    elif given.way == "checks": Path(given.out).write_text(json.dumps(find_checks(given.sha, given.wait)))
    else:
        read = lambda path: json.loads(Path(path).read_text(encoding="utf-8")) if path and Path(path).exists() else {}
        page, summary = write_page(given.base, given.head, given.pictures, given.no_pictures or "", read(given.checks), read(given.event))
        Path(given.out).write_text(page, encoding="utf-8")
        Path(given.summary).write_text(summary, encoding="utf-8")
        print(summary)


if __name__ == "__main__": main()
