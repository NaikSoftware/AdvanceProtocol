#!/usr/bin/env bash
# Кадри меню й столу для перегляду: обидва розміри (800x360 і 985x442 dp), uk і en.
# Виклик: tools/start_shots.sh <каталог>   (кадри — JPEG). Запускає Godot по одному через godot_run.sh.
set -u
OUT="${1:?потрібен каталог для кадрів}"
mkdir -p "$OUT"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SAVE="res://tests/fixtures/continue_save.json"
FIXTURES="res://tests/fixtures"
RIVER="res://maps/river.tres"
CROSSROADS="res://maps/crossroads.tres"
RIDGE="res://maps/ridge.tres"

# shot <ім'я> <сцена> <розмір> <локаль> [аргументи ui_shot...]
shot() {
	local name="$1" scene="$2" size="$3" locale="$4"
	shift 4
	local w h dpi
	if [ "$size" = "800" ]; then w=1600; h=720; dpi=320; else w=1496; h=672; dpi=243; fi
	"$HERE/tools/godot_run.sh" --path "$HERE" res://tools/ui_shot.tscn -- \
		"$scene" "$OUT/${name}_${size}_${locale}.jpg" "$w" "$h" "$locale" "$@" --ui-dpi=$dpi
}

MENU="res://game/ui/main_menu.tscn"
TABLE="res://game/ui/match_setup.tscn"

for size in 985 800; do
	shot menu_save "$MENU" $size uk "save_path=$SAVE"
	shot menu_nosave "$MENU" $size uk "save_path=user://none.json"
	shot table "$TABLE" $size uk
	shot table_3seats "$TABLE" $size uk "maps_dir=$FIXTURES"
	shot table_3seats_removed "$TABLE" $size uk "maps_dir=$FIXTURES" "call=set_players:2"
	shot table_river "$TABLE" $size uk "call=select_map:$RIVER"
	shot preview "$TABLE" $size uk "call=open_preview:$RIVER"
	shot preview_crossroads "$TABLE" $size uk "call=open_preview:$CROSSROADS"
	shot preview_ridge "$TABLE" $size uk "call=open_preview:$RIDGE"
done
shot menu_save "$MENU" 800 en "save_path=$SAVE"
shot menu_nosave "$MENU" 800 en "save_path=user://none.json"
shot table "$TABLE" 800 en
shot table_3seats "$TABLE" 800 en "maps_dir=$FIXTURES"
shot preview "$TABLE" 800 en "call=open_preview:$RIVER"
git -C "$HERE" checkout project.godot
