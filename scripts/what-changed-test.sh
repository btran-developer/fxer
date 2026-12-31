#!/bin/bash
# Tries scripts/what-changed.py on a made-up project, and what it knows about FXer on the real one. Sends nothing, and writes only in a temporary folder.
exec python3 -B - "$(cd "$(dirname "$0")" && pwd)" <<'P'
import importlib.util, json, re, struct, subprocess, sys, tempfile, zlib
from pathlib import Path

scripts = Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("page", scripts / "what-changed.py")
page = importlib.util.module_from_spec(spec); spec.loader.exec_module(page)
made = wrong = 0
def expect(what, right, said=""):
    global made, wrong
    made += 1; wrong += not right
    print("ok   " if right else "FAIL ", what, "" if right else f"\n      {said}")

# What it knows about FXer. A file that was renamed would otherwise leave the list of risky places without a word.
files = subprocess.run(["git", "-C", str(scripts.parent), "ls-files", "-co", "--exclude-standard"], stdout=subprocess.PIPE, check=True).stdout.decode().split("\n")
idle = [p for _, _, patterns in page.RISKS for p in patterns if not any(re.search(p, f) for f in files)]
expect("every risky place is still there", not idle, idle)
names = {n for title, why, patterns in page.RISKS for p in patterns for n in re.findall(r"\w{4,}", re.sub(r"^.*/", "", p))} - {"Tests", "FXCoreTests", "signing", "setup", "changed", "comment", "what", "conf", "swift", "restart", "checks", "compare"}
gone = [n for n in names if not any(n in f for f in files)]
expect("and so is each file that is named there", not gone, gone)
scenes, words = page.scene_names((scripts / "pictures.sh").read_text()), page.scene_words()
expect("every picture has words", len(scenes) > 60 and not set(scenes) - set(words), sorted(set(scenes) - set(words)))
expect("and no words are left without a picture", not set(words) - set(scenes), sorted(set(words) - set(scenes)))
expect("every step of check.sh has words", set(re.search(r"^ALL=\((.*)\)", (scripts / "check.sh").read_text(), re.M).group(1).split()) == set(page.STEPS))

folder = Path(tempfile.mkdtemp()); root = page.ROOT = folder / "made"; root.mkdir()
def git(*a): subprocess.run(["git", "-C", str(root), "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", *a], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
def put(path, text): (root / path).parent.mkdir(parents=True, exist_ok=True); (root / path).write_text(text, encoding="utf-8")
def commit(name): git("add", "-A"); git("commit", "-qm", name, "--allow-empty"); git("tag", "-f", name)
def png(path, width, height):
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + b"\x80" * width) * height)) + chunk(b"IEND", b""))

unit = """@Suite struct T {
    @Test func staysTheSame() { #expect(1 == 1) }
    @Test func getsLooser() {
        #expect(count == 3)
    }
    @Test(arguments: [1, 2]) func goesAway(n: Int) {
        #expect(n > 0)
    }
}
"""
inside = 'func run() async {\n    await check("(set up)", quiet: true) { true }\n    await check("a click opens \\(name)") { opened }\n    await check("Return works") {\n        ready\n    }\n}\n'
put("Tests/FXCoreTests/T.swift", unit); put("Tests/FXCoreTests/Moved.swift", "    @Test func movesOnly() { #expect(true) }\n")
put("Sources/FXer/SelfTestX.swift", inside); put("Sources/FXCore/Operations/Disk.swift", "let a = 1\n"); put("Sources/FXer/Signs.swift", "let b = 1\n")
put("docs/manual/01.md", "# One\n\n## Tides\n\n- **Wait** for __high tide__.\n- Old <b>words</b>.\n"); put("scripts/checks.txt", "unit 10\nhidden 5\n")
put("scripts/pictures.sh", 'shoot "$1" "$2" list\nshoot "$1" "$2" icons\n'); put("scripts/pictures.txt", "list: The list\nicons: Icons\nnew-one: Something new\n"); put("notes.md", "a\n")
git("init", "-q", "-b", "main"); commit("base")

put("notes.md", "b\n"); put("scripts/checks.txt", "unit 11\nhidden 5\n"); commit("notes")
expect("notes are not the app", not any(page.is_app(p) for _, p, _ in page.files("base", "notes")))
expect("a new script counts as the app until somebody says otherwise", page.is_app("scripts/new-thing.sh") and page.is_app("docs/manual/01.md") and page.is_app("Resources/x.png"))
expect("a script for pictures needs new ones, and no word in the manual", page.is_app("scripts/pictures.sh") and not page.is_shipped("scripts/pictures.sh") and page.is_shipped("scripts/fxer"))
html, said = page.write_page("base", "notes")
expect("without a change of the app, missing pictures are right", "The app is untouched" in html and "❌" not in said, said)
expect("and nothing is risky", "Nothing in the risky places" in said, said)

put("Sources/FXCore/Operations/Disk.swift", "let a = 1\n// Only a word.\n"); commit("comment")
expect("a comment in a risky file is no risk", not page.risks(page.files("notes", "comment"), "notes", "comment"))

put("Tests/FXCoreTests/T.swift", unit.replace("count == 3", "count > 0").split("    @Test(arg")[0] + "    @Test func isNew() { #expect(2 == 2) }\n}\n")
(root / "Tests/FXCoreTests/Moved.swift").unlink(); put("Tests/FXCoreTests/Other.swift", "    @Test func movesOnly() { #expect(true) }\n")
put("Sources/FXer/SelfTestX.swift", inside.replace("        ready\n", "        true\n").replace("opened }", "opened }\n    await check(\"it says \\\"no\\\"\") { said }"))
put("Sources/FXCore/Operations/Disk.swift", "let a = 2\n"); put("Sources/FXer/Signs.swift", "let b = 2\n"); put("scripts/checks.txt", "unit 9\nhidden 6\n")
put("docs/manual/01.md", "# One\n\n## Tides\n\n- **Wait** for __high tide__.\n- New <script>words</script>.\n"); commit("change")
changed = page.files("comment", "change")
added, edited, removed = page.compare_tests(changed, "comment", "change")
expect("a new test is found, by its words", sorted(added) == ["is new", 'it says "no"'], added)
expect("one that asks for less now is an edited one", sorted(edited) == ["Return works", "gets looser"], edited)
expect("one that is gone is named, and one that only moved is not", removed == ["goes away"], removed)
found = page.risks(changed, "comment", "change")
expect("a line of code in a risky file is one", [(r[0], len(r[2])) for r in found] == [("Moving, replacing and deleting files", 1)], found)
expect("the manual's old and new words stand under their topic", page.manual_changes(changed, "comment", "change") == [("Tides", ["Old <b>words</b>."], ["New <script>words</script>."])], page.manual_changes(changed, "comment", "change"))

event = {"pull_request": {"number": 7, "title": "fix: <img src=x>", "html_url": "https://example.com/7", "body": "<!-- x\ny -->\n_Requested by **B**_\n\n## Why\n\nIt <script>alert(1)</script> **works**.\n\nMore.\n\n🤖 made"}}
html, said = page.write_page("comment", "change", event=event)
expect("missing pictures of a changed app are never taken for “nothing changed”", "❌ **What you see**" in said and "nobody knows" in said, said)
expect("a known reason for missing pictures is said, and still not taken for nothing changed", "❌ **What you see** | No Mac |" in page.write_page("comment", "change", why_none="No Mac")[1])
expect("what somebody wrote can't become part of the page", "<script" not in html and "<img" not in html and "&lt;script&gt;alert(1)" in html)
expect("the author's first paragraph is there, without what goes before", "<b>works</b>" in html and "Requested by" not in html and "More." not in html)
expect("a number of checks that fell is said", "the rules behind the app: from 11 to 9" in html)
expect("checks that nobody knows of are not passed", "hadn’t finished" in said and "✅ **Checks**" not in said, said)

base, head = (page.git("rev-parse", c).strip() for c in ("comment", "change"))
log = f"2026-01-01T00:00:00.1Z HEAD is now at 7a2a374 Merge {head} into {base}\n2026-01-01T00:00:00.1Z ok    unit      12 checks   317 s  \n2026-01-01T00:00:00.1Z ok    hidden      5 checks   3 s  \n"
passed = {"state": "success", "url": "https://example.com/run", **page.read_log(log)}
html, said = page.write_page("comment", "change", checks=passed)
expect("checks that passed on this version", "✅ **Checks** | All 17 checks" in said, said)
expect("a step that made fewer than noted is marked", "5 checks (fewer than noted)" in html)
def old_gh(path, *more):
    if more: raise subprocess.CalledProcessError(1, "gh")
    return log
def new_gh(path, *more):
    if not more: raise subprocess.CalledProcessError(1, "gh")
    return "\x1b[36;1m" + log
for page.github in (old_gh, new_gh): expect("a log with colours is read, by " + page.github.__name__, len(page.read_log(page.log_of("x"))["steps"]) == 2)
html, said = page.write_page("comment", "change", checks={**passed, "base": "0" * 40})
expect("checks of the same commit on an older main are not those of this version", "👀 **Checks**" in said and "isn’t surely this one" in said, said)
html, said = page.write_page("comment", "change", checks={"state": "failure", **page.read_log(log.replace("ok    hidden", "FAIL  hidden"))})
expect("a failed step is named", "❌ **Checks** | GitHub’s checks failed: the app itself" in said, said)

shots = folder / "shots"
for side in ("before", "now"):
    for name in ("list", "icons", "new-one"): png(shots / side / f"{name}.png", 1200, 800)
lines = "CHANGED  icons.png: 9 pixels, within 3 × 3 at 5, 5. See x\nCHANGED  list.png: 5000 pixels, within 100 × 50 at 1090, 10. See x\nCHANGED  new-one.png: 90000 pixels, within 900 × 600 at 0, 0. See x\n"
(shots / "pictures.log").write_text(lines)
expect("pictures that were broken off count as missing", page.read_pictures(shots) is None)
(shots / "pictures.log").write_text(lines + "3 of 3 pictures changed\n")
html, said = page.write_page("comment", "change", folder=shots)
expect("each picture is counted for what it is", "1 picture looks different, 1 is new, 1 differs by a few points of colour, of 3" in said, said)
expect("one that differs plainly comes first, closer as well, and within its picture", html.index('id="list"') < html.index('id="new-one"') < html.index('id="icons"') and 'viewBox="720 0 480 200"' in html, re.findall(r'viewBox="[^"]*"', html))
expect("the page loads nothing", not re.search(r'(src|href)="(?!https://example|data:|#)', html) and "@import" not in html and "url(" not in html)
page.MOST_BYTES = 1
html, said = page.write_page("comment", "change", folder=shots)
expect("a picture without room is named all the same", html.count("left out here") == 3 and "1 picture looks different" in said)
# By these words the workflow keeps the pictures that the page sends people to, and takes away all others.
where = "in the file “pictures” of the same run"
expect("and the workflow keeps it", where in html and where in (scripts.parent / ".github/workflows/what-changed.yml").read_text(encoding="utf-8"))
page.MOST_BYTES = 30_000_000
(shots / "pictures.log").write_text("same  icons.png\nsame  list.png\nFAIL  list.png: the same picture as icons.png, so it checks nothing\n0 of 2 pictures changed\n")
html, said = page.write_page("comment", "change", folder=shots)
expect("a picture that couldn't be compared is not “the same”", "❌ **What you see** | 1 could not be compared" in said, said)

subprocess.run(["rm", "-rf", str(folder)])
print(f"{made} checks, {wrong} failed")
sys.exit(wrong > 0)
P
