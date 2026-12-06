#!/usr/bin/env bash
# Експорт із запеченими кешами дошки (BuildCache.ship): перед збіркою запікає кожну карту, перевіряє,
# що бій справжнім шляхом бере все запечене, і стирає maps/bakes після експорту, вдалого чи ні.
# Запечене живе рівно одну збірку, тож застаріле в неї не потрапить; експорт повз цей скрипт іде
# без нього — правильний, лише повільніший на першому бою.
# Виклик: tools/export.sh <пресет> <файл>, напр. tools/export.sh Android build/advance-protocol.apk
set -euo pipefail
[ $# -eq 2 ] || { echo "usage: tools/export.sh <preset> <out>" >&2; exit 2; }
cd "$(dirname "$0")/.."
GODOT_BIN="${GODOT:-$HOME/.local/bin/godot}"
trap 'rm -rf maps/bakes' EXIT
rm -rf maps/bakes
for m in maps/*.tres; do
	tools/godot_run.sh --headless --path . -s res://tools/bake_maps.gd -- "$(basename "$m" .tres)"
done
# Окремий процес читає запечене з диска; вихід 1 — чогось не знайшлося.
for m in maps/*.tres; do
	tools/godot_run.sh --headless --path . -s res://tools/build_profile.gd -- --screen --ship "$(basename "$m" .tres)"
done
"$GODOT_BIN" --headless --path . --export-release "$1" "$2"
