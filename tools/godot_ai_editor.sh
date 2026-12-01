#!/usr/bin/env bash
# Редактор Godot для MCP `godot-ai` на вказаній робочій копії (типово — поточна тека).
# Плагін не кладе токен з'єднання під ~/.config з правами 775, тому токен лежить у теці
# з правами 700; той самий шлях стоїть у `-e GODOT_AI_CAPABILITY_DIR` записів MCP.
set -euo pipefail
dir="${1:-.}"
state="$HOME/.local/state/godot-ai"
cap="$state/capabilities"
mkdir -p "$cap"
chmod 700 "$state" "$cap"
GODOT_AI_CAPABILITY_DIR="$cap" GODOT_AI_DISABLE_TELEMETRY=true \
	exec "${GODOT:-godot}" --editor --path "$dir" --display-driver x11 --position 3460,40
