#!/usr/bin/env bash
# device_forest_light.sh <тег> [аргументи для сцени, словами в лапках] — збирає APK із головною сценою
# device_forest_light, ставить на телефон, пише logcat (мітки epoch) і частоту GPU раз на 0,3 с.
# Телефон не розблоковуємо: якщо заблокований чи зайнятий — чекаємо на лаунчер. Імпорт Godot під час logcat не запускати.
# SKIP_BUILD=1 — без збирання (APK уже стоїть).
set -u
cd "$(dirname "$0")/.."
export GODOT="${GODOT:-$HOME/.local/opt/godot/Godot_v4.7.2-stable_linux.x86_64}"
S=${PHONE:-62070DLCQ000HR}
TAG=$1
ARGS=${2:-}
PKG=org.advanceprotocol.probe
DIR=/sdcard/Android/data/$PKG/files
GPU=/sys/class/devfreq/34f00000.gpu0
if [ -z "${SKIP_BUILD:-}" ]; then
	BR=$(git rev-parse --abbrev-ref HEAD)
	git checkout -q -b tmp/fl-run || exit 1
	sed -i 's#^run/main_scene=.*#run/main_scene="res://tools/device_forest_light.tscn"#' project.godot
	git commit -q -m "tmp: forest light scene" project.godot
	tools/export.sh Android build/fl.apk > build/export.log 2>&1; rc=$?
	git checkout -q "$BR"; git branch -q -D tmp/fl-run
	[ $rc -eq 0 ] || { echo "export failed"; tail -5 build/export.log; exit 1; }
	adb -s $S install -r build/fl.apk >/dev/null 2>&1 || { echo install failed; exit 1; }
fi
for i in $(seq 1 60); do
	focus=$(adb -s $S shell dumpsys window | grep mCurrentFocus)
	echo "$focus" | grep -qiE "NotificationShade|Keyguard" || break
	sleep 10
done
adb -s $S shell mkdir -p $DIR
adb -s $S shell rm -f $DIR/*.png
if [ -n "$ARGS" ]; then adb -s $S shell "echo '$ARGS' > $DIR/fl_args.txt"; else adb -s $S shell rm -f $DIR/fl_args.txt; fi
adb -s $S logcat -G 16M
adb -s $S logcat -c
adb -s $S shell am start -n $PKG/com.godot.game.GodotAppLauncher >/dev/null
( while true; do echo "$(date +%s.%N) $(adb -s $S shell cat $GPU/cur_freq)"; sleep 0.3; done > build/freq_${TAG}.log 2>/dev/null ) &
FREQ=$!
timeout ${DIAG_TIMEOUT:-1800} bash -c "until adb -s $S logcat -d -s godot:* | grep -q 'FL DONE\|SCRIPT ERROR'; do sleep 5; done"
kill $FREQ 2>/dev/null
adb -s $S logcat -d -v epoch -s godot:* | grep -E "FL|SHADER ERROR|SCRIPT ERROR|ERROR" > build/fl_$TAG.log
adb -s $S shell am force-stop $PKG
mkdir -p build/shots_$TAG; adb -s $S pull $DIR/. build/shots_$TAG/ >/dev/null 2>&1
grep -v "save" build/fl_$TAG.log | sed 's/^.*godot *: //'
