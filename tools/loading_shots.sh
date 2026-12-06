#!/usr/bin/env bash
# Кадри екрана завантаження для перегляду: три карти, обидва розміри, uk і en, продовження,
# і один прогін на gl_compatibility. Виклик: tools/loading_shots.sh <каталог>
set -u
OUT="${1:?потрібен каталог для кадрів}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"

# shot <префікс> <карта> <розмір> <локаль> [continue] [--rendering-driver opengl3]
shot() {
	local prefix="$1" map="$2" size="$3" locale="$4"
	shift 4
	local w h dpi extra=() mode=()
	if [ "$size" = "800" ]; then w=1600; h=720; dpi=320; else w=1496; h=672; dpi=243; fi
	for a in "$@"; do
		case "$a" in
			continue) mode=(continue) ;;
			*) extra+=("$a") ;;
		esac
	done
	"$HERE/tools/godot_run.sh" "${extra[@]}" --path "$HERE" res://tools/loading_shot.tscn -- \
		"$map" "$OUT" "$w" "$h" "$locale" "$prefix" "${mode[@]}" --ui-dpi=$dpi
}

shot river_985_uk res://maps/river.tres 985 uk
shot crossroads_985_uk res://maps/crossroads.tres 985 uk
shot ridge_985_uk res://maps/ridge.tres 985 uk
shot river_800_uk res://maps/river.tres 800 uk
shot river_800_en res://maps/river.tres 800 en
shot crossroads_800_en res://maps/crossroads.tres 800 en
shot ridge_800_uk res://maps/ridge.tres 800 uk
shot river_continue_985_uk res://maps/river.tres 985 uk continue
shot river_gl_985_uk res://maps/river.tres 985 uk --rendering-driver opengl3
git -C "$HERE" checkout project.godot
