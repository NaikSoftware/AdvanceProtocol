#!/usr/bin/env bash
# device_ue_compare.sh <каталог виходу> — збирає APK із головною сценою device_ue_compare, ставить на телефон,
# стрімить logcat у файл, чекає на лаунчер, ганяє п'ять видів River і забирає png/csv. Телефон не розблоковуємо.
# Усі виклики телефона — під flock -o -x, збирання Godot — під flock -o -s (спільний замок).
set -u
cd "$(dirname "$0")/.."
OUT=$1
LOCK=${PHONE_LOCK:-/tmp/claude-1000/s/772614603420/scratchpad/godot_phone.lock}
export GODOT="${GODOT:-$HOME/.local/opt/godot-4.8/Godot_v4.8-stable_linux.x86_64}"
S=${PHONE:-62070DLCQ000HR}
PKG=org.advanceprotocol.probe
DIR=/sdcard/Android/data/$PKG/files
ph() { flock -o -x "$LOCK" adb -s $S "$@"; }
mkdir -p "$OUT" build
if [ -z "${SKIP_BUILD:-}" ]; then
	git diff --quiet -- project.godot || { echo "project.godot dirty"; exit 1; }
	BR=$(git rev-parse --abbrev-ref HEAD)
	TMPB=tmp/ue-compare-$(basename "$PWD")
	restore() { git checkout -q "$BR" 2>/dev/null; git branch -q -D "$TMPB" 2>/dev/null; }
	trap restore EXIT
	git checkout -q -b "$TMPB" || exit 1
	sed -i 's#^run/main_scene=.*#run/main_scene="res://tools/device_ue_compare.tscn"#' project.godot
	git commit -q -m "tmp: ue compare scene" project.godot
	flock -o -s "$LOCK" tools/export.sh Android build/uec.apk > build/export.log 2>&1; rc=$?
	restore; trap - EXIT
	[ $rc -eq 0 ] || { echo "export failed"; tail -8 build/export.log; exit 1; }
	flock -o -x "$LOCK" adb -s $S install -r build/uec.apk >/dev/null 2>&1 || { echo install failed; exit 1; }
fi
echo built
