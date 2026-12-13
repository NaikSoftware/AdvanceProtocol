#!/usr/bin/env bash
# Перед flock виконайте `adb start-server`: сервер adb, що стартує всередині flock, успадковує дескриптор замка й тримає його вічно.
# device_ground_parts.sh <тег> "<аргументи gp_args>" — збирає APK із головною сценою device_ground_parts, ставить на
# телефон, чекає лаунчер, збирає рядки GP з logcat у build/gp_<тег>.log і PNG кадрів у build/shots_gp_<тег>/.
# SKIP_BUILD=1 — без збирання (APK уже стоїть). Імпорт Godot під час logcat не запускати.
set -u
cd "$(dirname "$0")/.."
export GODOT="${GODOT:-$HOME/.local/opt/godot-4.8/Godot_v4.8-stable_linux.x86_64}"
S=${PHONE:-62070DLCQ000HR}
TAG=$1
ARGS=${2:-}
PKG=org.advanceprotocol.probe
DIR=/sdcard/Android/data/$PKG/files
mkdir -p build
if [ -z "${SKIP_BUILD:-}" ]; then
	if ! git diff --quiet -- project.godot || ! git diff --cached --quiet -- project.godot; then
		echo "project.godot має незакомічені зміни"; exit 1
	fi
	BR=$(git rev-parse --abbrev-ref HEAD)
	restore() {
		git checkout -q "$BR" 2>/dev/null
		git branch -q -D tmp/gp-run-$(basename "$PWD") 2>/dev/null
	}
	trap restore EXIT
	git checkout -q -b tmp/gp-run-$(basename "$PWD") || exit 1
	sed -i 's#^run/main_scene=.*#run/main_scene="res://tools/device_ground_parts.tscn"#' project.godot
	git commit -q -m "tmp: gp scene" project.godot
	tools/export.sh Android build/gp.apk > build/export.log 2>&1; rc=$?
	restore; trap - EXIT
	[ $rc -eq 0 ] || { echo "export failed"; tail -5 build/export.log; exit 1; }
	adb -s $S install -r build/gp.apk >/dev/null 2>&1 || { echo install failed; exit 1; }
fi
for i in $(seq 1 60); do
	focus=$(adb -s $S shell dumpsys window | grep mCurrentFocus)
	echo "$focus" | grep -qiE "NotificationShade|Keyguard" || break
	sleep 10
done
adb -s $S shell mkdir -p $DIR
adb -s $S shell rm -f $DIR/*.png
if [ -n "$ARGS" ]; then adb -s $S shell "echo '$ARGS' > $DIR/gp_args.txt; chmod 666 $DIR/gp_args.txt"; else adb -s $S shell rm -f $DIR/gp_args.txt; fi
adb -s $S logcat -G 16M
adb -s $S logcat -c
adb -s $S shell 'rm -f /data/local/tmp/gpstop; cat > /data/local/tmp/gpfreq.sh' <<'EOT'
while [ ! -e /data/local/tmp/gpstop ]; do echo "$(date +%s.%N) $(cat /sys/class/devfreq/34f00000.gpu0/cur_freq)"; sleep 0.05; done
EOT
adb -s $S shell 'nohup sh /data/local/tmp/gpfreq.sh > /data/local/tmp/gpfreq.log 2>&1 &' 
adb -s $S shell am start -n $PKG/com.godot.game.GodotAppLauncher >/dev/null
# Журнал пишемо потоком: буфер logcat за довгий прогін перезаписується, і рядки GP з початку губляться.
adb -s $S logcat -v epoch -s godot:* > build/gp_$TAG.raw 2>/dev/null &
LOGP=$!
# Застосунок, що пішов з екрана (сповіщення, діалог системи), стоїть на паузі й нічого не міряє: тоді не чекаємо
# до кінця тайм-ауту, а виходимо з позначкою GP PAUSED після хвилини без фокуса.
timeout ${DIAG_TIMEOUT:-1500} bash -c "away=0; until grep -q 'GP DONE\|SCRIPT ERROR' build/gp_$TAG.raw; do sleep 5; if adb -s $S shell dumpsys window | grep mCurrentFocus | grep -q $PKG; then away=0; else away=\$((away+5)); fi; [ \$away -ge 60 ] && { echo 'GP PAUSED: застосунок без фокуса'; break; }; done"
kill $LOGP 2>/dev/null
grep -E "GP |SHADER ERROR|SCRIPT ERROR|ERROR" build/gp_$TAG.raw > build/gp_$TAG.log
adb -s $S shell am force-stop $PKG
adb -s $S shell 'touch /data/local/tmp/gpstop'; sleep 1
adb -s $S pull /data/local/tmp/gpfreq.log build/gpfreq_$TAG.log >/dev/null 2>&1
mkdir -p build/shots_gp_$TAG; adb -s $S pull $DIR/. build/shots_gp_$TAG/ >/dev/null 2>&1
sed 's/^.*godot *: //' build/gp_$TAG.log
