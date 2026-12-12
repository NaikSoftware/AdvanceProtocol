#!/usr/bin/env bash
# device_hz.sh <тег> [аргументи сцени] — збирає APK із головною сценою device_hz (без запікання карт), ставить на
# телефон, і поки сцена крутить рух, раз на 2 с знімає dumpsys display/SurfaceFlinger у build/hz_<тег>.dump.
# Телефон не розблоковуємо: якщо заблокований чи зайнятий — чекаємо на лаунчер.
# SKIP_BUILD=1 — без збирання. Імпорт Godot під час logcat не запускати.
set -u
cd "$(dirname "$0")/.."
export GODOT="${GODOT:-$HOME/.local/opt/godot-4.8/Godot_v4.8-stable_linux.x86_64}"
S=${PHONE:-62070DLCQ000HR}
TAG=$1
ARGS=${2:-}
PKG=org.advanceprotocol.probe
DIR=/sdcard/Android/data/$PKG/files
if [ -z "${SKIP_BUILD:-}" ]; then
	git diff --quiet -- project.godot || { echo "project.godot має незакомічені зміни"; exit 1; }
	BR=$(git rev-parse --abbrev-ref HEAD)
	restore() { git checkout -q "$BR" 2>/dev/null; git branch -q -D tmp/hz-run 2>/dev/null; }
	trap restore EXIT
	git checkout -q -b tmp/hz-run || exit 1
	sed -i 's#^run/main_scene=.*#run/main_scene="res://tools/device_hz.tscn"#' project.godot
	git commit -q -m "tmp: hz scene" project.godot
	mkdir -p build
	"$GODOT" --headless --path . --import >/dev/null 2>&1
	git checkout -q -- project.godot 2>/dev/null
	"$GODOT" --headless --path . --export-release Android build/hz.apk > build/export.log 2>&1; rc=$?
	git checkout -q -- project.godot 2>/dev/null
	restore; trap - EXIT
	[ $rc -eq 0 ] || { echo "export failed"; tail -5 build/export.log; exit 1; }
	adb -s $S install -r build/hz.apk >/dev/null 2>&1 || { echo install failed; exit 1; }
fi
for i in $(seq 1 60); do
	focus=$(adb -s $S shell dumpsys window | grep mCurrentFocus)
	echo "$focus" | grep -qiE "NotificationShade|Keyguard" || break
	sleep 10
done
adb -s $S shell mkdir -p $DIR
if [ -n "$ARGS" ]; then adb -s $S shell "echo '$ARGS' > $DIR/hz_args.txt"; else adb -s $S shell rm -f $DIR/hz_args.txt; fi
adb -s $S logcat -G 16M
adb -s $S logcat -c
adb -s $S shell am start -n $PKG/com.godot.game.GodotAppLauncher >/dev/null
sleep 3
OUT=build/hz_$TAG.dump
: > "$OUT"
while ! adb -s $S logcat -d -s godot:* | grep -q 'HZ DONE\|SCRIPT ERROR'; do
	{
		echo "=== $(date +%s.%N)"
		adb -s $S shell "dumpsys display | grep -E 'renderFrameRate|mActiveSfDisplayMode|appRequestedRefreshRate|mAppRequestedRefreshRate|mRequestedRefreshRate|mPreferredRefreshRate' | head -12"
		adb -s $S shell "dumpsys SurfaceFlinger | grep -E 'GameFrameRateOverrides|FrameRateOverride|refresh-rate|Frame Rate Override|touchBoost|activeMode=|ActiveMode' | head -12"
	} >> "$OUT"
	sleep 2
done
adb -s $S logcat -d -s godot:* | grep -E "HZ|SCRIPT ERROR|ERROR" | sed 's/^.*godot *: //' > build/hz_$TAG.log
adb -s $S shell am force-stop $PKG
cat build/hz_$TAG.log
