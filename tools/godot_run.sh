#!/usr/bin/env bash
# Запуск Godot для агентів: не більше чотирьох одночасно на машині (AP_GODOT_SLOTS), кожен до 180 с.
# Забуті екземпляри й паралельні прогони вантажать машину і зсувають заміри викликів малювання.
# Виклик: tools/godot_run.sh [--solo] <аргументи godot...>
# --solo займає всі слоти: замір бюджету кадру без сусіда.
GODOT_BIN="${GODOT:-$HOME/.local/bin/godot}"
# --solo знімаємо до того, як додамо аргументи вікна, інакше він уже не перший і замок не береться.
SOLO=0
if [ "$1" = "--solo" ]; then
	SOLO=1
	shift
fi
# Вікна знімків — у правій третині екрана, щоб не перекривати роботу власника.
# Позицію вікна виконує лише x11 (XWayland); нативний Wayland її ігнорує.
case " $* " in
	*" --headless "*|*" --position "*) ;;
	*) set -- --display-driver x11 --position "${AP_GODOT_POS:-3460,40}" "$@" ;;
esac
LOCKS="${XDG_CACHE_HOME:-$HOME/.cache}/advance-protocol"
mkdir -p "$LOCKS" || exit 1
SLOTS=()
for i in $(seq 1 "${AP_GODOT_SLOTS:-4}"); do
	SLOTS+=("$LOCKS/godot-slot$i.lock")
done
if [ "$SOLO" = 1 ]; then
	CHAIN=()
	for L in "${SLOTS[@]}"; do
		CHAIN+=(flock "$L")
	done
	exec "${CHAIN[@]}" timeout -k 10 180 "$GODOT_BIN" "$@"
fi
while true; do
	for L in "${SLOTS[@]}"; do
		exec 9>"$L"
		if flock -n 9; then
			timeout -k 10 180 "$GODOT_BIN" "$@"
			rc=$?
			flock -u 9
			exit $rc
		fi
	done
	sleep 2
done
