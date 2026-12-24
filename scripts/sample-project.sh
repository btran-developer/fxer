#!/bin/bash
# Makes a small made-up project with some of everything, for pictures and checks.
#   scripts/sample-project.sh DIR     DIR/projects/lighthouse and its neighbours
source "$(dirname "$0")/env.sh"
DIR="${1:?where to}/projects"
mkdir -p "$DIR"
cd "$DIR"
G=(git -c user.name=Sam -c user.email=sam@example.com -c init.defaultBranch=main -c commit.gpgsign=false -c advice.detachedHead=false)

mkdir -p tide-api/src harbor/Sources notes beacon buoy photos
echo '[package]' > tide-api/Cargo.toml
echo '// swift-tools-version: 6.0' > harbor/Package.swift
echo 'module buoy' > buoy/go.mod
echo '[project]' > beacon/pyproject.toml
echo 'Ideas' > notes/ideas.txt

mkdir lighthouse && cd lighthouse
"${G[@]}" init -q
mkdir -p src/components src/lib docs public .github/workflows .vscode
cat > package.json <<'X'
{
  "name": "lighthouse",
  "private": true,
  "scripts": {
    "dev": "vite --port 3000",
    "build": "tsc && vite build",
    "test": "vitest run",
    "lint": "eslint src"
  },
  "dependencies": { "preact": "^10.24.0" }
}
X
echo "lockfileVersion: '9.0'" > pnpm-lock.yaml
cat > README.md <<'X'
# Lighthouse

A small dashboard that shows **which ships are near** and how the tide is doing.

## Getting started

1. Install with `pnpm install`
2. Start with `pnpm run dev`
3. Open the page and pick a harbor

```ts
import { tideAt } from "./src/lib/tide"

console.log(tideAt("north pier", new Date()))
```

> The sample data is made up. Real tides come from the API.

| Command | What it does |
| --- | --- |
| `dev` | Starts a local server |
| `test` | Runs the tests once |

- [ ] Night mode
- [x] Fog horn, see [the docs](https://example.com/docs)
X
cat > src/lib/tide.ts <<'X'
import { harbors } from "./harbors"

export interface Tide {
  height: number
  isRising: boolean
}

// One full cycle takes a bit more than twelve hours.
const CYCLE = 12.42 * 3600 * 1000

export function tideAt(name: string, time: Date): Tide {
  const harbor = harbors.find(h => h.name === name)
  if (!harbor) throw new Error(`Unknown harbor: ${name}`)
  const phase = (time.getTime() % CYCLE) / CYCLE
  return {
    height: harbor.mean + harbor.range * Math.sin(phase * 2 * Math.PI),
    isRising: phase < 0.25 || phase > 0.75,
  }
}
X
echo 'export const harbors = [{ name: "north pier", mean: 2.1, range: 1.4 }]' > src/lib/harbors.ts
echo 'export const Ship = () => null' > src/components/Ship.tsx
echo 'export const Horn = () => null' > src/components/OldHorn.tsx
printf 'import "./style.css"\n' > src/main.ts
echo 'body { margin: 0 }' > src/style.css
echo '# Deploying' > docs/deploying.md
echo '<svg xmlns="http://www.w3.org/2000/svg"/>' > public/icon.svg
echo 'name: test' > .github/workflows/test.yml
echo '{ "editor.tabSize": 2 }' > .vscode/settings.json
echo '{ "compilerOptions": { "strict": true } }' > tsconfig.json
printf 'export default {}\n' > vite.config.ts
printf 'node_modules\ndist\n.vite\n.env\n' > .gitignore
"${G[@]}" add -A && "${G[@]}" commit -qm "First light"
"${G[@]}" init -q --bare ../.origin.git
"${G[@]}" remote add origin "$DIR/.origin.git"
"${G[@]}" push -qu origin main
echo 'Notes on fog' > docs/fog.md && "${G[@]}" add -A && "${G[@]}" commit -qm "Explain fog"
"${G[@]}" switch -qc fog-horn --track origin/main 2>/dev/null
"${G[@]}" merge -q --ff-only main

echo 'API_KEY=made-up' > .env
mkdir -p node_modules/preact node_modules/.bin dist/assets .vite
dd if=/dev/zero of=node_modules/preact/index.js bs=1m count=48 2>/dev/null
dd if=/dev/zero of=dist/assets/main.js bs=1m count=6 2>/dev/null
dd if=/dev/zero of=.vite/cache bs=1m count=11 2>/dev/null
sed -i '' -e 's/  isRising: boolean/  isRising: boolean\
  isSpring: boolean/' -e 's/    isRising: phase < 0.25 || phase > 0.75,/    isRising: Math.cos(phase * 2 * Math.PI) > 0,\
    isSpring: isNearFullMoon(time),/' src/lib/tide.ts
"${G[@]}" mv src/components/OldHorn.tsx src/components/FogHorn.tsx
echo '.horn { color: coral }' >> src/style.css && "${G[@]}" add src/style.css
echo '.fog { opacity: 0.4 }' >> src/style.css
rm docs/deploying.md
echo 'export const isNearFullMoon = (time: Date) => false' > src/lib/moon.ts
