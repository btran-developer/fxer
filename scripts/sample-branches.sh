#!/bin/bash
# Gives the made-up project of sample-project.sh a branch worth reviewing, others beside it, and a remote with branches and merge requests of other people.
#   scripts/sample-branches.sh DIR     DIR/projects/lighthouse, on the branch fog-horn. What wasn't committed there stays so.
source "$(dirname "$0")/env.sh"
cd "${1:?where}/projects/lighthouse"
G=(git -c user.name=Sam -c user.email=sam@example.com -c commit.gpgsign=false -c maintenance.auto=false -c gc.auto=0 -c advice.detachedHead=false)
as() { "${G[@]}" -c user.name="$1" "${@:2}"; }
# Two more commits on the branch that is checked out, made in a worktree, so that nothing is taken from what isn't committed.
"${G[@]}" worktree add -q --detach ../.making HEAD
(
  cd ../.making
  cat > src/lib/horn.ts <<'X'
// How often the horn sounds, by how far one can see.
export function pause(metres: number): number {
  if (metres > 2000) return Infinity
  return metres < 200 ? 20 : 60
}
X
  sed -i '' 's/() => null/({ metres }: { metres: number }) => <audio loop={pause(metres) < Infinity} src="\/horn.mp3" \/>/' src/components/OldHorn.tsx
  sed -i '' 's/^- \[ \] Night mode/- [ ] Night mode\
- [ ] A softer horn at night/' README.md
  "${G[@]}" mv src/style.css src/lighthouse.css
  "${G[@]}" rm -q vite.config.ts
  "${G[@]}" add -A && "${G[@]}" commit -qm "Sound the horn in fog"
  echo '# The horn' > docs/horn.md && "${G[@]}" add -A && "${G[@]}" commit -qm "Explain the horn"
  "${G[@]}" branch -q -f horn-made HEAD
)
"${G[@]}" worktree remove ../.making
"${G[@]}" update-ref refs/heads/fog-horn horn-made && "${G[@]}" branch -q -D horn-made
"${G[@]}" reset -q
"${G[@]}" checkout -q -- README.md docs/horn.md src/lib/horn.ts src/lighthouse.css && rm src/style.css vite.config.ts
"${G[@]}" branch -q night-mode main && "${G[@]}" branch -q try/warmer-lamp main
# A folder that stands for a server, by its name: `--servers DIR/projects/.servers`.
mkdir -p ../.servers/git.example.com/sea && mv ../.origin.git ../.servers/git.example.com/sea/lighthouse.git
"${G[@]}" remote set-url origin "$(cd ../.servers/git.example.com/sea/lighthouse.git && pwd)"
# Other people's work, by way of the remote.
"${G[@]}" clone -q ../.servers/git.example.com/sea/lighthouse.git ../.others
(
  cd ../.others
  "${G[@]}" switch -qc harbor-names
  for number in 1 2 3 4 5 6; do
    echo "export const name$number = \"Pier $number\"" >> src/lib/names.ts
    if [[ $number == 3 ]]; then sed -i '' 's/throw new Error(.*)/return calm/' src/lib/tide.ts; fi
    if [[ $number == 5 ]]; then echo '# Names of harbors' > docs/names.md; fi
    "${G[@]}" add -A && as "Mara Lind" commit -qm "Name $number"
  done
  "${G[@]}" push -q origin harbor-names harbor-names:refs/merge-requests/128/head
  # What its author pushes later, in a picture: another version of the line in tide.ts.
  sed -i '' 's/return calm/return { height: 0, isRising: false }/' src/lib/tide.ts
  as "Mara Lind" commit -qam "Say what calm is" && "${G[@]}" push -q origin HEAD:refs/merge-requests/128/next
  # Three places in one file, of which its author later changes the first and the last.
  "${G[@]}" switch -q main && "${G[@]}" switch -qc calmer-tide
  sed -i '' -e 's/^  height: number$/  height: number | null/' -e 's/^const CYCLE = .*/const CYCLE = 44_712_000/' -e 's/phase < 0.25 || phase > 0.75/phase < 0.5/' src/lib/tide.ts
  as "Mara Lind" commit -qam "Calm the tide" && "${G[@]}" push -q origin HEAD:refs/merge-requests/129/head
  sed -i '' -e 's/number | null/number | undefined/' -e 's/phase < 0.5/phase <= 0.25 || phase >= 0.75/' src/lib/tide.ts
  as "Mara Lind" commit -qam "Be exact" && "${G[@]}" push -q origin HEAD:refs/merge-requests/129/next
  "${G[@]}" switch -q main && "${G[@]}" switch -qc buoys/red && echo 'red' > docs/buoys.md && "${G[@]}" add -A && as "Jon Okoro" commit -qm "Red buoys" && "${G[@]}" push -q origin buoys/red
)
rm -rf ../.others
"${G[@]}" fetch -q origin
"${G[@]}" remote add elsewhere git@gitlab.example.com:sea/lighthouse.git
"${G[@]}" remote set-head origin main
