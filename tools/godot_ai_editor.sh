#!/usr/bin/env bash
# Редактор Godot для MCP `godot-ai` на вказаній робочій копії (типово — поточна тека).
# Токен з'єднання лежить у типовій теці плагіна (~/.config/godot-ai/capabilities): туди ж
# його шукають записи MCP, які плагін сам переписує без `GODOT_AI_CAPABILITY_DIR`. Окрема
# тека для редактора розводить його з клієнтами — сервер, піднятий клієнтом, редактор не
# приймає («Port 8000 is occupied by another process»).
set -euo pipefail
dir="${1:-.}"
GODOT_AI_DISABLE_TELEMETRY=true \
	exec "${GODOT:-godot}" --editor --path "$dir" --display-driver x11 --position 3460,40
