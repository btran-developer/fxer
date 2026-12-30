#!/bin/bash
# Says in the pull request where its page "What changed" is. One comment, which every push rewrites. For .github/workflows/what-changed.yml.
#
#   scripts/what-changed-comment.sh begin            the page for this version is being made, and the one before is out of date
#   scripts/what-changed-comment.sh done URL WORDS   the page is there. WORDS is a file with its first lines
#   scripts/what-changed-comment.sh failed           there is none for this version
#
# Without "begin", a comment about the version before would stand there while the new one is made, and be taken for it.
set -euo pipefail
mark="<!-- what-changed -->"
at="\`${SHA:0:9}\`"
run="https://github.com/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
issue="repos/$GITHUB_REPOSITORY/issues"

case "${1:-}" in
  begin) text="**What changed in FXer:** the page for $at is [being made]($run). That takes about half an hour. Any page from before is about an older version." ;;
  done) text="### [Open the page: what changed in FXer]($2)

For $at, compared with main.

$(cat "$3")

<sub>Written by a script from the change itself. You need to be signed in to GitHub, and the page is kept for 90 days.</sub>" ;;
  failed) text="**What changed in FXer:** the page for $at could not be made. [What went wrong]($run)." ;;
  *) echo "begin, done or failed" >&2; exit 2 ;;
esac

old="$(gh api "$issue/$PULL/comments?per_page=100" --jq "[.[] | select(.user.login == \"github-actions[bot]\" and (.body | startswith(\"$mark\")))][0].id // empty")"
body="$mark
$text"
if [[ -n "$old" ]]; then gh api -X PATCH "$issue/comments/$old" -f body="$body" --jq .html_url
else gh api -X POST "$issue/$PULL/comments" -f body="$body" --jq .html_url; fi
