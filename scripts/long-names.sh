#!/bin/bash
# Makes a project where everything has a long name, for pictures and checks: files, folders, branch, worktree, commit, commands.
#   scripts/long-names.sh DIR     DIR/<long folder>/<long project>, whose path it prints
source "$(dirname "$0")/env.sh"
DIR="${1:?where to}"
G=(git -c user.name="Alexandria Montgomery-Featherstonehaugh von Hohenzollern" -c user.email=sam@example.com -c init.defaultBranch=main -c commit.gpgsign=false -c advice.detachedHead=false)
times() { printf "$1%.0s" $(seq "$2"); }

PROJECT="$DIR/customer-experience-platform-monorepo-with-shared-components/internal-developer-portal-and-documentation-website-for-all-product-teams-2026-edition"
mkdir -p "$PROJECT"
cd "$PROJECT"
"${G[@]}" init -q
cat > package.json <<'J'
{ "name": "@customer-experience/internal-developer-portal-and-documentation-website-for-all-product-teams", "private": true, "scripts": {
  "dev": "NODE_OPTIONS=--max-old-space-size=8192 concurrently --names api,web,docs --kill-others-on-fail \"pnpm --filter api dev\" \"pnpm --filter web dev\" \"pnpm --filter docs dev\"",
  "test:integration:against-the-staging-environment-with-a-fresh-database": "vitest run" } }
J
echo '{}' > package-lock.json
echo 'all:' > Makefile
WORDS="Minutes of the quarterly planning meeting between the design, engineering and customer support teams, with every decision, every open question and the names of everybody who has promised to do something about them by next month"
echo "$WORDS" > "$WORDS.txt"
echo x > "$(times averylongnamewithoutanyspaces 8).json"
echo x > "2026年第三季度客户体验平台重构项目会议纪要与后续行动计划以及所有参与者名单最终修订版本.md"
echo x > "تقرير الاجتماع الربع سنوي حول تطوير منصة تجربة العملاء والخطوات القادمة للفريق.txt"
echo x > "دليل README النسخة 2 (final).md"
echo x > "$(times '👩‍👩‍👧‍👦🏳️‍🌈' 5) family trip 🎉.txt"
echo x > "component.integration.test.snapshot.backup.original.$(times 'part.' 24)tsx"
PACKAGE="packages/authentication-and-authorisation-service-with-single-sign-on-and-audit-log"
mkdir -p "$PACKAGE/src" "Fotos vom Betriebsausflug der Rindfleischetikettierungsüberwachungsaufgabenübertragungsgesetzabteilung"
echo x > "Fotos vom Betriebsausflug der Rindfleischetikettierungsüberwachungsaufgabenübertragungsgesetzabteilung/a.txt"
echo '{ "name": "@customer-experience/authentication-and-authorisation-service-with-single-sign-on-and-audit-log" }' > "$PACKAGE/package.json"
LONG="$PACKAGE/src/verify-single-sign-on-tokens-and-write-every-decision-to-the-audit-log.integration.test.ts"
{ for i in $(seq 1 40); do echo "export const settingNumber$i = \"a value\""; done; echo "export const everything = \"$(times 'a line that goes on ' 40)\""; } > "$PACKAGE/src/short.ts"
cp "$PACKAGE/src/short.ts" "$LONG"
"${G[@]}" add -A
"${G[@]}" commit -qm "Move the authentication and authorisation service into a package of its own, because the portal and the documentation website both need it and had copies that differed"
BRANCH="feature/CXP-20418-replace-the-legacy-authentication-service-with-single-sign-on-across-every-customer-facing-product"
"${G[@]}" branch -q "$BRANCH"
"${G[@]}" worktree add -q "$DIR/worktrees/replace-the-legacy-authentication-service-with-single-sign-on-across-every-product" "$BRANCH"
"${G[@]}" switch -qc "$BRANCH-second-attempt"
sed -i '' 's/settingNumber7 /settingNumberSeven /' "$LONG"
echo y >> "$WORDS.txt"; "${G[@]}" add "$WORDS.txt"; echo z >> "$WORDS.txt"
mkdir generated-api-clients
for i in $(seq 1 2400); do echo x > "generated-api-clients/client-$i.txt"; done
echo "$PROJECT"
