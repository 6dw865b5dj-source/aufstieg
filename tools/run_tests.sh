#!/usr/bin/env bash
# Führt alle Headless-Testsuiten aus und bricht beim ersten Fehler ab.
#   bash tools/run_tests.sh
#   GODOT=/pfad/zu/godot bash tools/run_tests.sh
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-$(bash tools/get_godot.sh | tail -1)}"
"$GODOT" --headless --path . --import >/dev/null 2>&1

run() {
	local name="$1"; shift
	echo "== $name"
	local out rc=0
	out="$("$GODOT" --headless --path . "$@" 2>&1)" || rc=$?
	echo "$out" | grep -E "bestanden|FEHLER|SCRIPT ERROR|^Ø|ALLE PRÜFUNGEN" || true
	if [ "$rc" -ne 0 ]; then
		echo "FEHLGESCHLAGEN: $name (Exit $rc)"
		exit 1
	fi
}

for t in test_player test_markets test_realestate test_business; do
	run "$t" -s "res://tests/$t.gd"
done
run "run_sim (20 Jahre, 3 Welten)" -s res://tests/run_sim.gd -- --years=20 --seed=1 --seeds=3 --quiet
echo "Alle Tests bestanden."
