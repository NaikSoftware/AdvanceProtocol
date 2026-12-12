#!/usr/bin/env bash
# Експорт із запеченими кешами дошки (BuildCache.ship): перед збіркою запікає кожну карту, перевіряє,
# що бій справжнім шляхом бере все запечене і будує ту саму дошку, що й наживо, і стирає maps/bakes
# після експорту, вдалого чи ні. Запечене живе рівно одну збірку, тож застаріле в неї не потрапить;
# експорт повз цей скрипт іде без нього — правильний, лише повільніший на першому бою.
# Виклик: tools/export.sh <пресет> <файл>, напр. tools/export.sh Android build/advance-protocol.apk
set -euo pipefail
[ $# -eq 2 ] || { echo "usage: tools/export.sh <preset> <out>" >&2; exit 2; }
cd "$(dirname "$0")/.."
GODOT_BIN="${GODOT:-$HOME/.local/bin/godot}"
# Імпорт і запуски Godot переписують project.godot і гублять renderer/rendering_method.mobile;
# скрипт повертає файл із git, тож чужої незбереженої правки в ньому бути не може.
git diff --quiet -- project.godot || { echo "export.sh: project.godot має незакомічені зміни" >&2; exit 2; }
TMP="$(mktemp -d)"
trap 'rm -rf maps/bakes "$TMP"; git checkout -q -- project.godot' EXIT
rm -rf maps/bakes
# Свіжий checkout не знає class_name нових скриптів (MapBake), і запікання не розібралося б.
# Напряму, а не через godot_run.sh: перший імпорт може тривати довше за його 180 с.
"$GODOT_BIN" --headless --path . --import
for m in maps/*.tres; do
	tools/godot_run.sh --headless --path . -s res://tools/bake_maps.gd -- "$(basename "$m" .tres)"
done
# Окремий процес читає запечене з диска (вихід 1 — чогось не знайшлося) і мусить дати ті самі
# відбитки, що й побудова наживо: розбіжність відновленого стану інакше потрапила б у збірку мовчки.
for m in maps/*.tres; do
	name="$(basename "$m" .tres)"
	tools/godot_run.sh --headless --path . -s res://tools/build_profile.gd -- --screen --ship "$name" > "$TMP/ship.log" \
		|| { grep -v '^HASH ' "$TMP/ship.log" >&2; exit 1; }
	tools/godot_run.sh --headless --path . -s res://tools/build_profile.gd -- --screen "$name" > "$TMP/live.log"
	grep '^HASH ' "$TMP/ship.log" > "$TMP/ship.hash" || { echo "export.sh: $name без відбитків" >&2; exit 1; }
	grep '^HASH ' "$TMP/live.log" > "$TMP/live.hash" || { echo "export.sh: $name без відбитків наживо" >&2; exit 1; }
	diff "$TMP/live.hash" "$TMP/ship.hash" || { echo "export.sh: запечене $name будує іншу дошку" >&2; exit 1; }
done
git checkout -q -- project.godot
# Android: категорія застосунку не «Game», інакше Android 15+ тримає його на 60 Гц (tools/android_category.sh).
if grep -q '^platform="Android"$' export_presets.cfg 2>/dev/null; then
	tools/android_category.sh "$1" 2>/dev/null || true
fi
"$GODOT_BIN" --headless --path . --export-release "$1" "$2"
