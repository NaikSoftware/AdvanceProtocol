#!/usr/bin/env bash
# device_diag.sh <тег> [diag.json] — збирає APK із головною сценою device_diag, ставить на телефон, пише logcat.
# Телефон не розблоковуємо: якщо заблокований чи зайнятий — чекаємо на лаунчер. Імпорт Godot під час logcat не запускати.
set -u
cd "$(dirname "$0")/.."
export GODOT="${GODOT:-$HOME/.local/opt/godot/Godot_v4.7.2-stable_linux.x86_64}"
S=${PHONE:-62070DLCQ000HR}
TAG=$1
CFG=${2:-}
OUT=build/diag_$TAG.log
PKG=org.advanceprotocol.probe
DIR=/sdcard/Android/data/$PKG/files
if [ -z "${SKIP_BUILD:-}" ]; then
	BR=$(git rev-parse --abbrev-ref HEAD)
	git checkout -q -b tmp/diag-run || exit 1
	sed -i 's#^run/main_scene=.*#run/main_scene="res://tools/device_diag.tscn"#' project.godot
	git commit -q -m "tmp: diag scene" project.godot
	tools/export.sh Android build/diag.apk > build/export.log 2>&1; rc=$?
	git checkout -q "$BR"; git branch -q -D tmp/diag-run
	[ $rc -eq 0 ] || { echo "export failed"; tail -5 build/export.log; exit 1; }
	adb -s $S install -r build/diag.apk >/dev/null 2>&1 || { echo install failed; exit 1; }
fi
for i in $(seq 1 60); do
	focus=$(adb -s $S shell dumpsys window | grep mCurrentFocus)
	echo "$focus" | grep -qiE "NotificationShade|Keyguard" || break
	sleep 10
done
# Пауза на остигання перед запуском (COOL секунд): soc_therm у thermalservice — кеш, що не оновлюється, тож
# про душіння судимо з частоти GPU (build/freq_<тег>.log), а не з нього.
sleep ${COOL:-0}
adb -s $S shell mkdir -p $DIR
adb -s $S shell rm -f $DIR/*.png
if [ -n "$CFG" ]; then adb -s $S push "$CFG" $DIR/diag.json >/dev/null; else adb -s $S shell rm -f $DIR/diag.json; fi
adb -s $S logcat -G 16M
adb -s $S logcat -c
GPU=/sys/class/devfreq/34f00000.gpu0
adb -s $S shell "cat $GPU/trans_stat" > build/freq_${TAG}_before.txt
adb -s $S shell am start -n $PKG/com.godot.game.GodotAppLauncher >/dev/null
# Частота GPU раз на ~0,3 с: рейки, де бази розійшлися, перевіряємо за нею.
( n=0; while true; do echo "$(date +%s.%N) $(adb -s $S shell cat $GPU/cur_freq)"; n=$((n+1)); sleep 0.3; done > build/freq_${TAG}.log 2>/dev/null ) &
FREQ=$!
timeout ${DIAG_TIMEOUT:-1500} bash -c "until adb -s $S logcat -d -s godot:* | grep -q 'DIAG DONE\|SCRIPT ERROR'; do sleep 5; done"
kill $FREQ 2>/dev/null
adb -s $S shell "cat $GPU/trans_stat" > build/freq_${TAG}_after.txt
adb -s $S logcat -d -s godot:* | grep -E "DIAG|SHADER ERROR|SCRIPT ERROR|ERROR" | sed 's/^.*godot   : //' > $OUT
adb -s $S shell am force-stop $PKG
adb -s $S logcat -d -s godot:* | grep DIAG > build/raw_${TAG}.txt
mkdir -p build/shots_$TAG; adb -s $S pull $DIR/. build/shots_$TAG/ >/dev/null 2>&1
cat $OUT
