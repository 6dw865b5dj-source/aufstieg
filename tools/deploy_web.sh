#!/usr/bin/env bash
# Baut die Webversion und veröffentlicht sie auf GitHub Pages (Zweig gh-pages).
# Aufruf aus dem Projektordner:  bash tools/deploy_web.sh
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-/d/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
GIT="${GIT:-/c/Program Files/Git/cmd/git.exe}"
REV="$("$GIT" rev-parse --short HEAD)"

rm -rf build/web && mkdir -p build/web
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . --export-release "Web" build/web/index.html
test -f build/web/index.wasm

WT="$(mktemp -d)"
trap '"$GIT" worktree remove --force "$WT" >/dev/null 2>&1 || true' EXIT
if "$GIT" ls-remote --exit-code --heads origin gh-pages >/dev/null 2>&1; then
	"$GIT" fetch -q origin gh-pages
	"$GIT" worktree add -q -B gh-pages "$WT" origin/gh-pages
else
	"$GIT" worktree add -q --orphan -b gh-pages "$WT"
fi
find "$WT" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -r build/web/. "$WT/"
touch "$WT/.nojekyll"
"$GIT" -C "$WT" add -A
if "$GIT" -C "$WT" diff --cached --quiet; then
	echo "Webversion unverändert – nichts zu veröffentlichen."
	exit 0
fi
"$GIT" -C "$WT" commit -q -m "Webversion aus $REV"
"$GIT" -C "$WT" push -q origin gh-pages
echo "Veröffentlicht (Stand $REV)."
