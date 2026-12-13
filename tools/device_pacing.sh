#!/usr/bin/env bash
# device_pacing.sh <тег> [аргументи для сцени, словами в лапках] — збирає APK із головною сценою
# device_pacing, ставить на телефон, пише logcat (мітки epoch) і частоту GPU раз на 0,3 с.
# Телефон не розблоковуємо: якщо заблокований чи зайнятий — чекаємо на лаунчер. Імпорт Godot під час logcat не запускати.
# SKIP_BUILD=1 — без збирання (APK уже стоїть).
# EXT_SWIPE=1 — безперервні `input swipe` туди й назад посеред екрана весь запуск (для `--mode=ext`).
# TRACE_CFG=<файл .pbtx> — трасування perfetto на весь запуск (FrameTimeline, частота ГП, sched): build/trace_<тег>.pftrace.
set -u
cd "$(dirname "$0")/.."
export GODOT="${GODOT:-$HOME/.local/opt/godot-4.8/Godot_v4.8-stable_linux.x86_64}"
S=${PHONE:-62070DLCQ000HR}
TAG=$1
ARGS=${2:-}
PKG=org.advanceprotocol.probe
DIR=/sdcard/Android/data/$PKG/files
GPU=/sys/class/devfreq/34f00000.gpu0
if [ -z "${SKIP_BUILD:-}" ]; then
	# Збирання підміняє головну сцену в project.godot на тимчасовій гілці: чужі незакомічені зміни там
	# загубилися б, тож без чистого project.godot не починаємо, а вихід у будь-якому разі вертає гілку.
	if ! git diff --quiet -- project.godot || ! git diff --cached --quiet -- project.godot; then
		echo "project.godot має незакомічені зміни: закоміть або скиньте їх перед збиранням"; exit 1
	fi
	BR=$(git rev-parse --abbrev-ref HEAD)
	# Гілки спільні для всіх worktree: стала назва зіткнулася б зі збиранням в іншому worktree.
	TMPBR="tmp/pac-run-$$-$(date +%s)"
	restore() {
		git checkout -q "$BR" 2>/dev/null
		git branch -q -D "$TMPBR" 2>/dev/null
	}
	trap restore EXIT
	git checkout -q -b "$TMPBR" || exit 1
	sed -i 's#^run/main_scene=.*#run/main_scene="res://tools/device_pacing.tscn"#' project.godot
	# PSET="display/window/..=значення;.." — рядки під [display] на час збирання (напр. режим Swappy).
	IFS=';' read -ra KV <<< "${PSET:-}"
	for kv in "${KV[@]}"; do [ -n "$kv" ] && sed -i "/^\[display\]/a ${kv#display/}" project.godot; done
	git commit -q -m "tmp: pacing scene" project.godot
	tools/export.sh Android build/pac.apk > build/export.log 2>&1; rc=$?
	restore; trap - EXIT
	[ $rc -eq 0 ] || { echo "export failed"; tail -5 build/export.log; exit 1; }
	adb -s $S install -r build/pac.apk >/dev/null 2>&1 || { echo install failed; exit 1; }
fi
for i in $(seq 1 60); do
	focus=$(adb -s $S shell dumpsys window | grep mCurrentFocus)
	echo "$focus" | grep -qiE "NotificationShade|Keyguard" || break
	sleep 10
done
adb -s $S shell mkdir -p $DIR
adb -s $S shell rm -f $DIR/*.png
if [ -n "$ARGS" ]; then adb -s $S shell "echo '$ARGS' > $DIR/pc_args.txt; chmod 666 $DIR/pc_args.txt"; else adb -s $S shell rm -f $DIR/pc_args.txt; fi
adb -s $S logcat -G 16M
adb -s $S logcat -c
if [ -n "${TRACE_CFG:-}" ]; then
	adb -s $S shell rm -f /data/misc/perfetto-traces/pc.pftrace
	adb -s $S shell perfetto --txt -c - -o /data/misc/perfetto-traces/pc.pftrace --background < "$TRACE_CFG" > build/trace_pid.txt 2>&1
	sleep 2
fi
adb -s $S shell am start -n $PKG/com.godot.game.GodotAppLauncher >/dev/null
if [ -n "${EXT_SWIPE:-}" ]; then
	adb -s $S shell rm -f /data/local/tmp/pc_stop
	adb -s $S shell "while [ ! -f /data/local/tmp/pc_stop ]; do input swipe 1000 650 2000 750 1500; input swipe 2000 750 1000 650 1500; done" >/dev/null 2>&1 &
	SWIPE=$!
fi
( while true; do echo "$(date +%s.%N) $(adb -s $S shell cat $GPU/cur_freq)"; sleep 0.3; done > build/freq_${TAG}.log 2>/dev/null ) &
FREQ=$!
( while true; do echo "$(date +%s) $(adb -s $S shell dumpsys battery | grep -E 'temperature' | tr -d ' ')"; sleep 30; done > build/temp_${TAG}.log 2>/dev/null ) &
TEMP=$!
timeout ${DIAG_TIMEOUT:-1800} bash -c "until adb -s $S logcat -d -s godot:* | grep -q 'PC DONE\|SCRIPT ERROR'; do sleep 5; done"
kill $FREQ $TEMP 2>/dev/null
if [ -n "${EXT_SWIPE:-}" ]; then
	adb -s $S shell touch /data/local/tmp/pc_stop; sleep 4; kill $SWIPE 2>/dev/null; adb -s $S shell rm -f /data/local/tmp/pc_stop
fi
adb -s $S logcat -d -v epoch -s godot:* | grep -E "PC|SHADER ERROR|SCRIPT ERROR|ERROR" > build/pc_$TAG.log
if [ -n "${TRACE_CFG:-}" ]; then
	adb -s $S shell killall -INT perfetto >/dev/null 2>&1; sleep 3
	adb -s $S pull /data/misc/perfetto-traces/pc.pftrace build/trace_$TAG.pftrace >/dev/null 2>&1
	adb -s $S shell rm -f /data/misc/perfetto-traces/pc.pftrace
fi
adb -s $S shell am force-stop $PKG
mkdir -p build/shots_$TAG; adb -s $S pull $DIR/. build/shots_$TAG/ >/dev/null 2>&1
grep -v "save" build/pc_$TAG.log | sed 's/^.*godot *: //'
