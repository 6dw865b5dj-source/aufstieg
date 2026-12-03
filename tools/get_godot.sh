#!/usr/bin/env bash
# Lädt Godot (Linux, offizielle Version passend zum Projekt) nach .godot-bin/ herunter.
# Für Cloud-Sitzungen und GitHub Actions. Mit --templates zusätzlich die Web-Exportvorlagen.
# Gibt am Ende den Pfad der Godot-Datei aus.
#   bash tools/get_godot.sh              -> nur Godot (für Tests)
#   bash tools/get_godot.sh --templates  -> plus Web-Exportvorlagen (für den Web-Export)
set -euo pipefail
cd "$(dirname "$0")/.."
VER="4.7.2"
BIN_DIR=".godot-bin"
BIN="$BIN_DIR/Godot_v${VER}-stable_linux.x86_64"
BASE="https://github.com/godotengine/godot/releases/download/${VER}-stable"
mkdir -p "$BIN_DIR"
touch "$BIN_DIR/.gdignore"  # Godot soll den Ordner beim Import ignorieren
if [ ! -x "$BIN" ]; then
	curl -sSL -o "$BIN_DIR/godot.zip" "$BASE/Godot_v${VER}-stable_linux.x86_64.zip"
	unzip -q -o "$BIN_DIR/godot.zip" -d "$BIN_DIR"
	rm -f "$BIN_DIR/godot.zip"
	chmod +x "$BIN"
fi
if [ "${1:-}" = "--templates" ]; then
	TPL="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${VER}.stable"
	if [ ! -f "$TPL/web_nothreads_release.zip" ]; then
		mkdir -p "$TPL"
		curl -sSL -o "$BIN_DIR/templates.tpz" "$BASE/Godot_v${VER}-stable_export_templates.tpz"
		unzip -q -o -j "$BIN_DIR/templates.tpz" "templates/version.txt" "templates/web_nothreads_release.zip" "templates/web_nothreads_debug.zip" -d "$TPL"
		rm -f "$BIN_DIR/templates.tpz"
	fi
fi
echo "$BIN"
