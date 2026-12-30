#!/bin/bash
# Starts a run of GitHub's checks again when GitHub had no machine for it, and only then. For .github/workflows/restart-checks.yml.
#
#   scripts/restart-checks.sh RUN
#
# A job that began and failed, ran out of time, or was stopped by somebody is left as it is. So is a run with even one such job.
# It waits for the end of each new try, because GitHub doesn't promise to tell a workflow about a run that a workflow started.
set -euo pipefail
run="$1" most="${RESTARTS:-4}" wait="${RESTART_WAIT:-60}"
actions="repos/$GITHUB_REPOSITORY/actions"
end() { echo "$1"; exit 0; }

# "failure 2": how the run ended, or "-" while it hasn't, and which try it was
state() { gh api "$actions/runs/$run" --jq '"\(if .status == "completed" then .conclusion else "-" end) \(.run_attempt)"'; }

# Jobs that didn't pass, except those that never got a machine: no step was begun, and GitHub says so itself.
faults() {
  local id name how steps jobs
  jobs="$(gh api "$actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.conclusion | IN("success", "skipped", "neutral") | not) | [.id, .conclusion, (.steps | length), .name] | @tsv')"
  [[ -n "$jobs" ]] || { echo "no job that failed"; return; }
  while IFS=$'\t' read -r id how steps name; do
    if [[ "$how" == cancelled && "$steps" == 0 ]] && gh api "repos/$GITHUB_REPOSITORY/check-runs/$id/annotations" --jq '.[].message' | grep -F "was not acquired by Runner" > /dev/null; then continue; fi
    echo "$name: $how"
  done <<< "$jobs"
}

# Starting an older run again would stop the one for the newest push.
is_newest() {
  local workflow event branch
  IFS=$'\t' read -r workflow event branch < <(gh api "$actions/runs/$run" --jq '[.workflow_id, .event, .head_branch] | @tsv')
  [[ "$(gh api -X GET "$actions/workflows/$workflow/runs" -f branch="$branch" -f event="$event" -f per_page=1 --jq '.workflow_runs[0].id')" == "$run" ]]
}

now="$(state)"
while true; do
  read -r how try <<< "$now"
  [[ "$how" == failure ]] || end "Nothing to start again: try $try ended with $how."
  found="$(faults)"
  [[ -z "$found" ]] || end "Left as it is, because this is not about a missing machine: $found"
  is_newest || end "Left as it is, because there is a newer run for this branch."
  # The number of the try also counts what people started again.
  [[ $try -le $most ]] || end "::warning::GitHub had no machine free $try times in a row. Start it again later: gh run rerun $run --failed"
  echo "GitHub had no machine free for try $try. Starting it again."
  gh api -X POST "$actions/runs/$run/rerun-failed-jobs" > /dev/null
  while true; do
    sleep "$wait"
    # A question that GitHub doesn't answer is asked again. The job's own time limit ends this.
    now="$(state)" || now="- 0"
    if [[ "${now% *}" != - && "${now#* }" -gt $try ]]; then break; fi
  done
done
