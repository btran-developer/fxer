#!/bin/bash
# Tries scripts/restart-checks.sh with a stand-in for GitHub. Sends nothing, and touches nothing outside a temporary folder.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HUB="$T/hub" GITHUB_REPOSITORY=me/made RESTART_WAIT=0
mkdir -p "$T/bin" "$HUB"
# Every try of run 7 is a line in $HUB/tries: how the run ended, then its jobs as NAME:HOW:STEPS:WORDS.
cat > "$T/bin/gh" <<'S'
#!/bin/bash
try="$(cat "$HUB/try")"
line="$(sed -n "${try}p" "$HUB/tries")"
read -r how jobs <<< "$line"
case "$*" in
  *"-X POST repos/me/made/actions/runs/7/rerun-failed-jobs"*) echo $((try + 1)) > "$HUB/try"; echo 1 > "$HUB/running" ;;
  *"/actions/workflows/5/runs"*) echo "${FAKE_NEWEST:-7}" ;;
  *"/actions/runs/7/jobs"*) n=0; for job in $jobs; do n=$((n + 1)); IFS=: read -r name end steps words <<< "$job"; [[ "$end" == success || "$end" == skipped ]] || printf '%s\t%s\t%s\t%s\n' "$n" "$end" "$steps" "$name"; done ;;
  *"/check-runs/"*) all="$*"; id="${all#*/check-runs/}"; id="${id%%/*}"; set -- $jobs; job="${!id}"; [[ "${job##*:}" != none ]] || echo "The job was not acquired by Runner of type hosted even after multiple attempts"; echo "Due to capacity constraints, jobs may wait." ;;
  *workflow_id*) printf '5\tpull_request\tfix/x\n' ;;
  *"/actions/runs/7 "*) # The first look after a start: it runs. The second: GitHub has no answer.
    case "$(cat "$HUB/running")" in 1) echo 2 > "$HUB/running"; echo "- $try" ;; 2) echo 0 > "$HUB/running"; exit 1 ;; *) echo "$how $try" ;; esac ;;
  *) echo "gh $*" >&2; exit 1 ;;
esac
S
chmod +x "$T/bin/gh"; export PATH="$T/bin:$PATH"

made=0 wrong=0
# expect WHAT TRIES WORDS: after `go`, so many tries were made in all, and it said so
expect() {
  made=$((made + 1))
  if [[ $status -eq 0 && "$(cat "$HUB/try")" == "$2" ]] && grep -qF -- "$3" "$T/said"; then echo "ok    $1"; else echo "FAIL  $1"; wrong=$((wrong + 1)); sed 's/^/      /' "$T/said"; fi
}
go() { printf '%s\n' "$@" > "$HUB/tries"; echo 1 > "$HUB/try"; echo 0 > "$HUB/running"; status=0; "$here/restart-checks.sh" 7 > "$T/said" 2>&1 || status=$?; }
none="failure checks:cancelled:0:none"

go "$none" "success checks:success:7:"; expect "no Mac free: it starts again, and is done once that passes" 2 "ended with success"
go "$none" "$none" "$none" "success checks:success:7:"; expect "as often as needed" 4 "ended with success"
go "$none" "$none" "$none" "$none" "$none" "$none" "$none"; expect "but not for ever" 5 "5 times in a row"
go "failure checks:failure:7:"; expect "a fault stays a fault" 1 "checks: failure"
go "$none" "failure checks:failure:7:" "success checks:success:7:"; expect "also one that shows after a new start" 2 "checks: failure"
go "failure linux:failure:5: checks:cancelled:0:none"; expect "and one beside a job without a Mac" 1 "linux: failure"
go "failure linux:success:5: checks:cancelled:0:none later:skipped:0:" "success checks:success:7:"; expect "a job that passed, or waits for the one without a Mac, is no fault" 2 "ended with success"
go "failure checks:cancelled:4:"; expect "a job that ran out of time stays as it is" 1 "checks: cancelled"
go "failure checks:cancelled:0:"; expect "and so does one that somebody stopped before it began" 1 "checks: cancelled"
go "failure checks:failure:0:"; expect "and one that GitHub refused to begin" 1 "checks: failure"
go "cancelled checks:cancelled:0:"; expect "and a run that a newer push stopped" 1 "ended with cancelled"
FAKE_NEWEST=8 go "$none" "success checks:success:7:"; expect "an older run doesn't get in the way of the newest" 1 "newer run"

echo "$made checks, $wrong failed"
[[ $wrong -eq 0 ]]
