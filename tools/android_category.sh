#!/usr/bin/env bash
# Виклик: tools/android_category.sh <пресет> — ставить у export_presets.cfg (його нема в git) параметр
# package/app_category=9 («Undefined») пресету Android.
# Чому: Godot за замовчуванням експортує категорію «Game» (android:isGame="true"), а Android 15+ на телефонах
# із ro.surface_flinger.game_default_frame_rate_override=60 тримає такі застосунки на 60 Гц навіть на екрані 120 Гц
# (dumpsys SurfaceFlinger: GameFrameRateOverrides {uid, 0 60}). Без категорії гри кадр доходить до 120 Гц.
# НЕ викликається збіркою: власник вирішив лишити 60 Гц (тримати стабільні 60 кадрів). Запускати вручну або
# NONGAME=1 tools/device_hz.sh. Категорію враховує лише чиста установка: після `install -r` поверх APK із «Game» телефон лишає 60 Гц, тож
# для перевірки спершу `adb uninstall`. Пресет не Android — нічого не робить.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f export_presets.cfg ] || { echo "android_category.sh: нема export_presets.cfg" >&2; exit 2; }
tmp="$(mktemp)"
# name= і platform= стоять у [preset.N] раніше за [preset.N.options]: запам'ятовуємо, чи це потрібний пресет Android, і вставляємо рядок
# одразу після заголовка його options (старий рядок параметра зникає).
if ! awk -v want="$1" '
	/^\[preset\.[0-9]+\]$/ { head = 1; name_ok = 0; plat_ok = 0; inopts = 0; print; next }
	/^\[preset\.[0-9]+\.options\]$/ { head = 0; inopts = name_ok && plat_ok; print; if (inopts) { print "package/app_category=9"; done = 1 } next }
	/^\[/ { head = 0; inopts = 0; print; next }
	head && /^name=/ { name_ok = ($0 == "name=\"" want "\"") }
	head && /^platform=/ { plat_ok = ($0 == "platform=\"Android\"") }
	inopts && /^package\/app_category=/ { next }
	{ print }
	END { exit done ? 0 : 3 }
' export_presets.cfg > "$tmp"; then
	rm -f "$tmp"
	echo "android_category.sh: пресет «$1» не знайдено або в ньому нема [options]" >&2
	exit 2
fi
cat "$tmp" > export_presets.cfg
rm -f "$tmp"
